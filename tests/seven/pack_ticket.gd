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
	u.check(_panel.policy.get_script() == policy.get_script(), "ticket uses the shipped policy")
	if u.failures.is_empty():
		if offline:
			await _continue_preview()
		else:
			await _absent_host()
	game.open_main_menu()
	await _draws(6)
	u.finish(MARKER)


func _inventory() -> void:
	var path: String = u.out_dir.path_join("inventory.txt")
	u.check(FileAccess.file_exists(path), "provided edition inventory")
	if not FileAccess.file_exists(path):
		return
	var names: PackedStringArray = FileAccess.get_file_as_string(path).split("\n", false)
	var voices: Dictionary = {}
	var listed_voices := 0
	for item: String in names:
		var resource: String = "res://" + item
		if resource.ends_with(".json"):
			u.check(FileAccess.file_exists(resource), "catalog " + item)
		else:
			u.check(ResourceLoader.exists(resource), "resource " + item)
		if item.begins_with("audio/rail_english/"):
			listed_voices += 1
			var stream: AudioStream = load(resource) as AudioStream
			u.check(stream != null and stream.get_length() > 0.0, "recorded line " + item)
			if stream != null:
				voices[item.get_file().get_basename()] = stream.get_length()
	# The inventory includes the four additional South Bank calls.
	# Require at least that full set and a distinct recording for every entry.
	u.check(listed_voices >= 68 and voices.size() == listed_voices, "complete English cast")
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
		u.check(state.text in ["Offline preview. No charge.", "离线演示，不会扣费。"], "preview disclosure")
		u.check(_panel.proceed.text in ["Continue preview", "继续离线演示"], "explicit preview action")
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
