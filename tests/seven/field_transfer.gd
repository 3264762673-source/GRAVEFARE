extends "res://tests/seven/through_ticket.gd"
## Rendered mobile smoke test. Open each chapter from the same menu, use
## the actual touch buttons, rotate while scoped and exit from the journal.
## The isolated ticket policy replaces the Host for this fixture only.
## Optional small=yes uses 640 x 360. Use from=3 for only the last three
## chapters or shots=on to capture each journal. No game state shortcuts.

const Line = preload("res://game/greyline/through/grey_line.gd")
const ROWS: Array = [
	["bridge", "bell"],
	["low", "high"],
	["west", "east"],
	["cylinder", "freight"],
	["cradle", "drawbridge"],
]
const HUD: Array[String] = [
	"Hud",
	"V2Hud",
	"QuestTab",
	"DefenceIndicator",
	"ImpactReadout",
	"TouchControls",
]

var _pad: Control
var _screens: Array[Dictionary] = []
var _messages: Dictionary
var _station: int = 0
var _fired: int = 0
var _landscape: Vector2i


func _run() -> void:
	u = Util.new(self)
	if not u.out_dir.is_absolute_path() or DisplayServer.get_name() == "headless":
		push_error("Render the touch fixture with an absolute CHECK_OUT directory")
		quit(2)
		return
	_draw = true
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	var catalog: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://localization/messages.json")
	)
	_messages = catalog.messages
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	menus = game.menus
	_panel = game.ticket
	_menu = menus.v2_main_menu()
	_pad = game.touch
	player = game.player
	intent = player.intent
	for frame in 1400:
		if not game.boot_loading():
			break
		await process_frame
	_policy = await load("res://tests/seven/night_ticket.gd").open(game)
	_landscape = Vector2i(640, 360) if _arg("small", "no") == "yes" else Vector2i(844, 390)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = _landscape
	_pad.force_visible = true
	_pad.safe_insets_override = Vector4(68, 0, 68, 24)
	_pad.easy_fire = false
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_fired.connect(func(_id: StringName, _muzzle: Transform3D) -> void: _fired += 1)
	await _draws(12)
	var buttons: Array[Button] = [
		_menu.induction_button,
		_menu.foundry_button,
		_menu.yard_button,
		_menu.registry_button,
		_menu.dawn_button,
	]
	var first: int = clampi(int(_arg("from", "1")), 1, 5)
	for i in range(first - 1, 5):
		_station = i + 1
		if not await _travel(buttons[i]):
			await u.screenshot("interrupted_%d" % _station)
			break
	u.data["screens"] = _screens
	u.data["requests"] = _policy.calls
	u.data["shots"] = _fired
	u.check(
			_station == 5 and menus.v2_menu_visible() and paused,
			"menu restored after last chapter"
	)
	# The fixture installs a local policy even in the editor. No Host is contacted.
	u.data["access_mode"] = "isolated test policy"
	var expected: Array[String] = []
	for chapter: int in range(maxi(first, 3), 6):
		expected.append(Line.chapter_name(chapter))
	u.check(_policy.calls == expected, "one isolated access check per paid entry in order")
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_TRANSFER_RESULT")


func _finger(id: int, point: Vector2, down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = id
	touch.pressed = down
	touch.position = point
	root.push_input(touch, true)


func _dial(id: StringName) -> Vector2:
	return _pad.button(id).get_global_rect().get_center()


func _press_dial(id: StringName) -> void:
	var where: Vector2 = _dial(id)
	_finger(1, where, true)
	_finger(1, where, false)


func _screen(label: String, visible: bool) -> void:
	var parts: Dictionary = {}
	for path: String in HUD:
		var part: Control = game.get_node_or_null("HudLayer/" + path)
		parts[path] = is_instance_valid(part) and part.is_visible_in_tree()
	var guide: Control = _cinema.get_node_or_null("HudLayer/Guidance")
	var row: Dictionary = {
		"chapter": _station,
		"screen": label,
		"hud": parts,
		"guide": is_instance_valid(guide) and guide.is_visible_in_tree(),
		"ammo": player.weapons.rounds(),
		"shots": _fired,
		"active": _cinema.active,
		"paused": paused,
		"fingers": _pad._contacts.size(),
		"actions": _pad._fingers.values().duplicate(),
		"fire": intent.fire,
		"weapon": player.weapons.current.id,
		"preview": _pad._preview,
		"input": player.input_owner,
		"aim": intent.aim,
	}
	_screens.append(row)
	var key: String = "%d %s" % [_station, label]
	u.check(not parts.values().has(not visible), "HUD visibility " + key)
	if not visible:
		u.check(not row.guide, "guide hidden " + key)
		u.check(
				not intent.fire and not intent.aim and _pad._contacts.is_empty(),
				"contact reset " + key
		)
	else:
		u.check(_pad._preview == player.weapons.cycle_target().id, "fresh swap preview " + key)
		u.check(
				_pad.button(&"aim").visible == player.can_aim(),
				"scope follows weapon " + key
		)
		u.check(
				not _pad.button(&"block").visible and _pad.button(&"dodge").visible,
				"dash replaces block " + key
		)


func _check_surfaces() -> void:
	# The first three stations share their numbers with classic chapters.
	# A cold first entry can leave the director on the same chapter number.
	var director: Node = get_first_node_in_group(&"effects_director")
	var gore: Node = director.get_node("Gore")
	var weapons: Node = director.get_node("WeaponFX")
	var key: String = "station_%d" % _station
	var row: Dictionary = {
		"profile": director.chapter,
		"body_flash": game.get_node("PlaceholderHitFx")._body_flash_allowed(),
		"contact": gore._d54(),
		"warmed": gore._d54_warmed,
		"material": (
				gore.d54_decal_material != null
				and gore._decals.material_override == gore.d54_decal_material
		),
		"screen": gore._old_look(gore.close_kill_screen_splash),
		"star": gore._old_look(gore.procedural_hit_star),
		"impacts": weapons._d54_impacts.size(),
	}
	u.data[key] = row
	u.check(row.profile == director.field_profile, key + " field effect profile")
	u.check(not row.body_flash, key + " keep contact lighting on the plate")
	u.check(row.contact and row.warmed and row.material, key + " warmed field contact")
	u.check(not row.screen and not row.star, key + " no classic overlays")
	u.check(row.impacts > 0, key + " surface impact pool")


func _travel(button: Button) -> bool:
	var start_shots: int = _fired
	print("FIELD_TRANSFER opening ", _station)
	u.check(menus.v2_menu_visible() and button.is_visible_in_tree(), "chapter option %d" % _station)
	_tap(button)
	for frame in 720:
		await process_frame
		if game.field_chapter() != _station or not is_instance_valid(game.level):
			continue
		level = game.level
		_cinema = level.get_node("Orders")
		if _station == 1:
			if _cinema.active and not _cinema.preparing and _cinema.elapsed > 0.55:
				break
		elif not paused and not _cinema.active and _cinema.index == _station * 10:
			break
	if game.field_chapter() != _station or not is_instance_valid(_cinema):
		u.check(false, "chapter not reached %d" % _station)
		return false
	if _station == 1:
		_screen("film", false)
		var skip: Vector2 = _cinema.get_node("HudLayer/Film/Skip").get_global_rect().get_center()
		_finger(0, skip, true)
		_finger(0, skip, false)
	else:
		u.check(not _cinema.active and root.get_camera_3d() == player.camera, "live chapter handoff")
	await _draws(8)
	_screen("arrival", true)
	_check_surfaces()
	u.check(
			game.field_chapter() == _station and level.chapter == _station,
			"scene chapter %d" % _station
	)
	u.check(root.get_node("GameState").chapter == _station, "run chapter %d" % _station)
	u.check(not _cinema.active and not paused and _fired == start_shots, "no stray shot on arrival")
	if _cinema.active or paused:
		return false
	var at: Vector2 = _dial(&"fire")
	_finger(1, at, true)
	await u.frames(20)
	u.check(_fired > start_shots and intent.fire, "held Fire confirms a shot")
	var count: int = _fired
	var pause_at: Vector2 = _pad.pause_button().get_global_rect().get_center()
	_finger(0, pause_at, true)
	_finger(0, pause_at, false)
	await _draws(8)
	_screen("pause", false)
	if not game.is_paused():
		u.check(false, "pause by touch")
		return false
	_tap(game.pause_menu._buttons[&"resume"])
	await _draws(5)
	_finger(1, at, false)
	await u.frames(12)
	_screen("restored", true)
	u.check(_fired == count and not intent.fire and not paused, "old contact cannot rearm fire")
	if paused:
		return false
	_press_dial(&"fire")
	await u.frames(15)
	u.check(_fired > count, "a new tap can fire")
	var next: StringName = _pad._preview
	_press_dial(&"swap")
	await u.frames(42)
	_screen("swapped", true)
	u.check(player.weapons.current.id == next, "switch matches the promised weapon")
	if _pad.button(&"aim").visible:
		_finger(2, _dial(&"aim"), true)
		await u.frames(7)
		u.check(intent.aim, "scope engaged")
		var call: Label = _cinema.transmission
		var channel: String = call.current_key()
		var remaining: float = call._remaining
		root.size = Vector2i(_landscape.y, _landscape.x)
		await _draws(8)
		_screen("portrait", false)
		u.check(paused and _cinema.get_node("HudLayer/Turn").visible, "rotation owns the view")
		u.check(not call.visible and call.current_key() == channel and absf(call._remaining - remaining) < 0.05,
				"rotation holds the same call %d" % _station)
		root.size = _landscape
		await _draws(9)
		_finger(2, _dial(&"aim"), false)
		_screen("returned", true)
		u.check(not intent.aim and not paused, "no retained scope")
		if remaining > 0.3:
			u.check(call.is_visible_in_tree() and call.current_key() == channel and call._remaining < remaining,
					"call resumes in landscape %d" % _station)
	var tab: Button = game.get_node("HudLayer/QuestTab")
	_tap(tab)
	await _draws(9)
	_screen("journal", false)
	var logbook: Control = game.pause_menu._pause.root.get_node("QuestLog/Sheet")
	u.check(game.is_paused() and logbook.is_visible_in_tree(), "journal button")
	if not game.is_paused():
		return false
	await _journal(logbook.get_node("Page"))
	_tap(game.pause_menu._buttons[&"menu"])
	await _draws(13)
	_screen("menu", false)
	var ok: bool = menus.v2_menu_visible() and paused and not game.is_paused()
	u.check(ok, "main menu by touch")
	return ok


func _journal(pane: Control) -> void:
	var head: String = pane.get_node("Header/Chapter").text
	var name_a: String = pane.get_node("Line/Stops/A/Label/Name").text
	var name_b: String = pane.get_node("Line/Stops/B/Label/Name").text
	var pair: Array = ROWS[_station - 1]
	var name_key_a: String = "quest." + String(pair[0])
	var name_key_b: String = "quest." + String(pair[1])
	u.check(head.contains("%02d" % _station), "journal identifies stop %d" % _station)
	u.check(name_a in _messages[name_key_a].translations.values(), "entry A " + name_key_a)
	u.check(name_b in _messages[name_key_b].translations.values(), "entry B " + name_key_b)
	u.check(not pane.get_node("Plan/Route").text.is_empty(), "route %d" % _station)
	u.data["titles_%d" % _station] = [head, name_a, name_b, pane.get_node("Aim").text]
	if _arg("shots", "off") == "on":
		await u.screenshot("journal_%d" % _station)
