extends SceneTree
## Run with g2-test game_language in an isolated user directory.
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("GAME_LANGUAGE_FAIL ", label)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--expect="):
			check(GameText.language() == arg.trim_prefix("--expect="), "launch " + arg)
			_finish()
			return
	const OLD_PREFS := "user://game_language.cfg"
	if args.has("legacy-preference") or args.has("early-overlay"):
		if FileAccess.file_exists(OLD_PREFS):
			quit(2)
			return
		var seed := ConfigFile.new()
		seed.set_value("ui", "language", "zh-TW")
		check(seed.save(OLD_PREFS) == OK, "seed legacy preference")
		var previous := FileAccess.get_file_as_bytes(OLD_PREFS)
		i18n._receive_language("id")
		check(GameText.language() == "id", "legacy preference ignored")
		check(i18n.set_language("ja") and GameText.language() == "ja", "early overlay")
		check(FileAccess.get_file_as_bytes(OLD_PREFS) == previous, "old file untouched")
		_finish()
		return
	var placeholder := RegEx.create_from_string("\\{[a-zA-Z0-9_]+\\}")
	var main = load("res://game/v2/menu/V2MainMenu.tscn").instantiate()
	root.add_child(main)
	var loading: CanvasLayer = load("res://game/v2/menu/BootVeil.tscn").instantiate()
	root.add_child(loading)
	var loading_title: Label = loading.get_node("%Title")
	var menu_title: Label = main.get_node("%Title")
	var capture := args.has("title-shots") and DisplayServer.get_name() != "headless"
	if capture:
		loading.set_progress(0.5)
	var pause_menu := preload("res://game/hud/pause_menu.gd").new()
	root.add_child(pause_menu)
	var settings := GameSettings.new()
	settings.can_save = false
	pause_menu.bind(settings)
	pause_menu.open_settings()
	await process_frame
	check(not pause_menu._controls.has(&"language"), "no game picker")
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json")).game
	check(manifest.supported_languages.size() == 15 and not manifest.supported_languages.has("ro"), "World languages")
	var messages: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json")).messages
	for code: String in manifest.supported_languages:
		check(i18n.set_language(code) and GameText.language() == code, "overlay " + code)
		await process_frame
		var name: String = manifest.translations[code].name
		check(root.title == name, "live window title " + code)
		check(loading_title.text == name.to_upper(), "loading title " + code)
		check(menu_title.text == name.to_upper(), "menu title " + code)
		for label: Label in [loading_title, menu_title]:
			var face: Font = label.label_settings.font
			var size: int = label.label_settings.font_size
			var measured := face.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
			check(measured.x <= label.size.x + 1.0, "title fits " + code)
			for ch: int in label.text.length():
				check(face.has_char(label.text.unicode_at(ch)), "title glyph " + code + str(ch))
		if capture and code in ["en", "zh", "zh-hant"]:
			await RenderingServer.frame_post_draw
			var file := OS.get_environment("CHECK_OUT").path_join("boot_" + code + ".png")
			var bounds := loading_title.get_global_rect()
			check(root.get_visible_rect().encloses(bounds), "boot bounds " + code)
			check(root.get_texture().get_image().save_png(file) == OK, "boot screenshot " + code)
		check(main.settings_button.text == messages["v2.menu.settings"].translations[code], "main " + code)
		check(pause_menu._captions[&"settings"].text == messages["settings.title"].translations[code], "pause " + code)
		check(pause_menu.settings_open(), "settings retained " + code)
		for key: String in messages:
			var value: String = messages[key].translations.get(code, "")
			var source: String = messages[key].translations.en
			check(not value.strip_edges().is_empty() and ("{" in source or GameText.text(key, source) == value), key + "/" + code)
			if "{" in source or "{" in value:
				check(_tokens(placeholder, value) == _tokens(placeholder, source), "tokens " + key + "/" + code)
	check(GameText.text("missing.test", "Fallback") == "Fallback", "unknown key fallback")
	loading.queue_free()
	main.queue_free()
	pause_menu.queue_free()
	settings.free()
	await process_frame
	_finish()


func _finish() -> void:
	print("GAME_LANGUAGE_RESULT checks=%d failures=%d" % [checks, failures])
	var output := OS.get_environment("CHECK_OUT")
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": failures == 0, "checks": checks, "failures": failures}))
		file.close()
	quit(0 if failures == 0 else 1)

func _tokens(pattern: RegEx, value: String) -> Array[String]:
	var tokens: Array[String] = []
	for found: RegExMatch in pattern.search_all(value):
		tokens.append(found.get_string())
	tokens.sort()
	return tokens
