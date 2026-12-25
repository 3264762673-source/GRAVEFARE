extends SceneTree
## Run externally against the isolated, imported paid client. No access or purchase requests.

const OLD_PREFS := "user://game_language.cfg"
var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("PAID_LANGUAGE_FAIL ", message)


func _run() -> void:
	if (
			not OS.get_cmdline_user_args().has("isolated-profile")
			or not ProjectSettings.get_setting("gamewave/offer_platform_plus", false)
			or FileAccess.file_exists(OLD_PREFS)
	):
		printerr("Use a new paid test profile and pass -- isolated-profile")
		quit(2)
		return
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "language", "zh-TW")
	if cfg.save(OLD_PREFS) != OK:
		printerr("Cannot prepare the isolated profile")
		quit(2)
		return
	var original: PackedByteArray = FileAccess.get_file_as_bytes(OLD_PREFS)
	i18n._receive_language("id")
	_check(
			GameText.language() == "id" and GameText.preference == "",
			"ignore old editable language"
	)
	_check(GameText.OPTIONS.is_empty(), "Host owns selection")
	GameText.select("ja")
	_check(GameText.language() == "id", "no local override")
	var editor_preview: Script = load("res://game/greyline/ticket/editor_preview.gd") as Script
	_check(not editor_preview.call(&"allowed"), "paid source never grants editor access")

	var menu := preload("res://game/hud/pause_menu.gd").new()
	root.add_child(menu)
	var settings := GameSettings.new()
	settings.can_save = false
	menu.bind(settings)
	menu.open_settings()
	menu.select_tab(&"game")
	await process_frame
	_check(
			not menu._controls.has(&"language") and not menu._captions.has(&"language"),
			"no game language picker"
	)
	_check(
			menu._controls.has(&"aim_toggle") and menu._controls.has(&"quality"),
			"other settings retained"
	)
	var data: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://localization/messages.json")
	)
	var labels: Dictionary = data.messages["settings.title"].translations
	_check(labels.size() == 15 and not labels.has("ru") and not labels.has("ro"), "paid locales")
	for code: String in labels:
		_check(i18n.set_language(code) and i18n.language() == code, "host accepts " + code)
		await process_frame
		var expected := "en" if code in ["zh", "zh-hant"] else code
		_check(GameText.language() == expected, "Host fallback " + code)
		_check(menu._captions[&"settings"].text == labels[expected], "live UI " + code)
		_check(menu.settings_open() and menu._selected_tab == &"game", "retain active page " + code)
	_check(i18n.set_language("zh-TW") and i18n.language() == "zh-hant", "legacy host alias")
	_check(not i18n.set_language("ro") and i18n.language() == "zh-hant", "unsupported host code")
	_check(
			GameText.preference == "" and FileAccess.get_file_as_bytes(OLD_PREFS) == original,
			"preserve editor file"
	)
	_check(
			DirAccess.remove_absolute(ProjectSettings.globalize_path(OLD_PREFS)) == OK,
			"remove temporary fixture"
	)
	menu.queue_free()
	settings.free()
	await process_frame
	print("PAID_LANGUAGE_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)
