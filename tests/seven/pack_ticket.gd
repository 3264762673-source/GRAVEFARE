extends "res://tests/seven/through_ticket.gd"
## Check the actual policy shipped in a mounted client. The offline wrappers
## use inventory_only before wrapping. The release gate then exercises the
## real buttons. No ticket double, platform call or save is needed to audit.

const MARKER := "PACK_TICKET_RESULT"


func _run() -> void:
	u = Util.new(self)
	if not u.out_dir.is_absolute_path():
		push_error("Use a fresh absolute CHECK_OUT directory")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var channel: String = _arg("channel", "host")
	var policy: RefCounted = load("res://game/greyline/ticket/access_policy.gd").new()
	var offline: bool = policy.rehearsal()
	u.check(channel in ["host", "offline"], "known distribution")
	u.check(offline == (channel == "offline"), "pack uses expected ticket policy")
	u.data["channel"] = "offline" if offline else "host"
	if OS.get_cmdline_user_args().has("inventory"):
		_inventory()
	if OS.get_cmdline_user_args().has("inventory_only") or not u.failures.is_empty():
		u.finish(MARKER)
		return
	_draw = DisplayServer.get_name() != "headless"
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	menus = game.menus
	_panel = game.ticket
	_menu = menus.v2_main_menu()
	if not _draw:
		game.open_main_menu()
	else:
		for frame in 1200:
			if not game.boot_loading():
				break
			await process_frame
	root.size = Vector2i(640, 360)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await _draws(8)
	u.check(menus.v2_menu_visible() and paused, "fresh menu")
	_check_language()
	u.check(_panel.policy.get_script() == policy.get_script(), "ticket uses the shipped policy")
	if u.failures.is_empty():
		if offline:
			await _continue_preview()
		else:
			await _absent_host()
	game.open_main_menu()
	await _draws(6)
	u.finish(MARKER)


func _check_language() -> void:
	var raw: String = _arg("--language", "en")
	var expected: String = "en" if raw in ["zh", "zh-TW", "fil"] else raw
	var file: String = FileAccess.get_file_as_string("res://localization/messages.json")
	var catalog: Variant = JSON.parse_string(file)
	u.check(catalog is Dictionary and catalog.get("source_language") == "en", "packaged English source")
	if not catalog is Dictionary:
		return
	var messages: Dictionary = catalog.get("messages", {})
	var labels: Dictionary = messages.get("menu.start", {}).get("translations", {})
	u.check(labels.size() == 13 and labels.get("en") == "Play", "packaged Play translations")
	u.check(GameText.language() == expected, "effective game language for " + raw)
	u.check(_menu.get_node("%TagLabel").text == labels.get(expected), "first action matches the packaged language")
	u.data["language"] = GameText.language()


func _inventory() -> void:
	var path: String = u.out_dir.path_join("inventory.txt")
	u.check(FileAccess.file_exists(path), "provided edition inventory")
	if not FileAccess.file_exists(path):
		return
	var names: PackedStringArray = FileAccess.get_file_as_string(path).split("\n", false)
	var voices: Dictionary = {}
	for item: String in names:
		var resource: String = "res://" + item
		if resource.ends_with(".json"):
			u.check(FileAccess.file_exists(resource), "catalog " + item)
		else:
			u.check(ResourceLoader.exists(resource), "resource " + item)
		if item.begins_with("audio/rail_english/"):
			var stream: AudioStream = load(resource) as AudioStream
			u.check(stream != null and stream.get_length() > 0.0, "recorded line " + item)
			if stream != null:
				# The prologue shares four filenames with earlier takes.
				voices[item.trim_prefix("audio/rail_english/").get_basename()] = stream.get_length()
	u.check(voices.size() == 75, "complete English cast with South Bank prologue")
	u.data["resources"] = names.size()
	u.data["voices"] = voices


func _continue_preview() -> void:
	var chapter: int = 3
	var entered: Array[int] = []
	for button: Button in [_menu.yard_button, _menu.registry_button, _menu.dawn_button]:
		var before: Node = game.level
		_tap(button)
		if not await _wait_panel():
			return
		u.check(game.level == before and not _panel._tried, "entry waits for explicit consent")
		var state: Label = _panel.get_node("%State")
		u.check(state.text == GameText.text("ticket.preview", "Offline preview. No charge."), "preview disclosure")
		u.check(_panel.proceed.text == GameText.text("ticket.demo", "Continue preview"), "explicit preview action")
		_tap(_panel.leave)
		await _draws(6)
		u.check(not _panel.visible and menus.v2_menu_visible() and before == game.level, "cancel")
		_tap(button)
		if not await _wait_panel():
			return
		if _arg("shots", "off") == "on":
			await u.screenshot("offline_%d" % chapter)
		_tap(_panel.proceed)
		if not await _reach_play(chapter):
			return
		u.check(_panel._tried and level.chapter == chapter, "one local ticket")
		entered.append(chapter)
		game.open_main_menu()
		await _draws(8)
		chapter += 1
	u.check(entered == [3, 4, 5], "three offline destinations")
	u.data["entered"] = entered
