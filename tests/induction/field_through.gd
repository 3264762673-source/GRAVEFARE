extends "res://tests/induction/field_foundry_run.gd"
## One real Main, two victories. This tree remains the only running main loop.
## Use tools/field/greyline_through.py for an isolated user directory and restart.

const Pilot = preload("res://tests/induction/field_run.gd")
const RESULT := "FIELD_THROUGH_RESULT"
const SAVE := "user://brainrot_settings.cfg"
const ROOT_PATH := "res://tmp/answer/through/"
var _before: Dictionary
var _timeline: Array[Dictionary] = []
var _started: Array[String] = []
var _voices: Array[String] = []
var _belfry_checkpoints: Array[StringName] = []
var _old: bool
var _mouse: bool
var _rendered: bool
var _hold: bool
var _screens: bool
var _repeats: bool
var _preview_count: int


func _run() -> void:
	u = Util.new(self)
	var own: String = ProjectSettings.globalize_path(ROOT_PATH)
	var home: String = OS.get_environment("HOME")
	if (
			not home.begins_with(own)
			or not OS.get_user_data_dir().begins_with(home + "/")
			or not u.out_dir.begins_with(own)
	):
		push_error("Use greyline_through.py with a new isolated HOME and CHECK_OUT")
		quit(2)
		return
	_old = _arg("profile", "fresh") == "legacy"
	_mouse = _arg("pointer", "touch") == "mouse"
	_rendered = DisplayServer.get_name() != "headless"
	_hold = _arg("film_hold", "off") == "on"
	_screens = _rendered and _arg("shots", "on") == "on"
	_repeats = _arg("repeat", "off") == "on"
	_film = _arg("cuts", "watch") == "watch"
	_guide = true
	order.assign(
			[&"low", &"high"] if _arg("order", "high_low") == "low_high" else [&"high", &"low"]
	)
	rng.seed = int(_arg("seed", "5402"))
	var phase: String = _arg("phase", "play")
	if phase == "seed":
		_seed()
		u.finish(RESULT)
		return
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	objective = game.objective
	if not _rendered:
		game.open_main_menu()
	for tick in 1800:
		if not _rendered or not game.boot_loading():
			break
		await process_frame
	game.touch.force_visible = not _mouse
	if not _mouse:
		game.touch.safe_insets_override = Vector4(68.0, 0.0, 68.0, 24.0)
	await u.frames(36)
	if phase == "play":
		# A real trip writes and then clears the furnace bookmark. Take the
		# byte comparison from the normalised file in this isolated HOME.
		game.settings.save_settings()
		u.check(FileAccess.file_exists(SAVE), "profile saved before travel")
		if not game.ticket.policy.rehearsal():
			await load("res://tests/seven/night_ticket.gd").open(game)
	_before = _snapshot()
	u.data["profiles"] = { "launch": _before }
	u.data["phase"] = phase
	u.data["pointer"] = _arg("pointer", "touch")
	u.data["viewport"] = [root.size.x, root.size.y]
	u.data["timeline"] = _timeline
	u.data["levels"] = _started
	u.data["voices"] = _voices
	u.check(menus.v2_menu_visible() and paused, "boot to paused main menu")
	u.check(
			_before.training == _old and _before.unlocked == (3 if _old else 1),
			"known starting progress"
	)
	if _old:
		u.check(
				_before.best == { "d54_belfry": 287.25, "d54_foundry": 340.5 }
				and _before.tier == 3
				and _before.read == 3,
				"seeded best times and armour loaded"
		)
	else:
		u.check(
				_before.best.is_empty() and _before.tier == 1 and _before.read == 1,
				"new profile defaults"
		)
	_mark("menu")
	if _screens:
		await u.screenshot(phase + "_menu")
	if phase == "play":
		await _play()
	u.finish(RESULT)


func _play() -> void:
	if _old and not await _legacy():
		return
	root.get_node("CombatEvents").level_started.connect(_started_level)
	if _hold:
		await u.frames(64)
	_tap(menus.v2_main_menu().induction_button)
	if not await _wait_level(game.induction_path):
		return
	if not await _station():
		return
	await _report(1)
	var first: WeakRef = weakref(level)
	var next: Button = menus.v2_end_button(&"next")
	var point: Vector2 = next.get_global_rect().get_center()
	_tap(next)
	# A second tap on the same screen position must not skip station two.
	_send(point)
	if not await _wait_level(game.foundry_path):
		return
	await _enter(true)
	await u.frames(3)
	u.check(first.get_ref() == null, "station released after the chapter change")
	u.check(
			_started.size() == 2 and _started.back() == "field_foundry",
			"one level replacement despite double tap"
	)
	u.check(not menus.v2_end_visible() and game.last_results.is_empty(), "no inherited end screen")
	u.check(
			not intent.fire and intent.move.is_zero_approx(),
			"double tap does not bleed into controls"
	)
	_compare("transfer")
	u.check(game.settings.route_stamps in [1, 3], "only Belfry has a stamp")
	var offline: bool = game.ticket.policy.rehearsal()
	if offline:
		process_frame.connect(_answer_preview)
	await _journey()
	if offline:
		process_frame.disconnect(_answer_preview)
		u.check(_preview_count == 1, "one explicit preview after the second wheel")
	u.data["preview_actions"] = _preview_count
	if victories == 1:
		await _report(2)
		var marks: int = game.settings.route_stamps
		u.check((marks & 3) in [1, 3] and (marks >> 2) == (1 if order[0] == &"high" else 2), "Foundry stamp matches the first valve")
		if _repeats:
			await _replay()
		else:
			_tap(menus.v2_end_button(&"menu"))
		await u.frames(40)
		u.check(
				menus.v2_menu_visible() and paused and not menus.v2_end_visible(),
				"back at the quay"
		)
		u.check(
				not game.touch.visible and not game.pause_menu.is_open(),
				"no combat controls over menu"
		)
		if _rendered:
			var quay: Node3D = menus.menu_backdrop()
			u.check(
					quay != null and root.get_camera_3d() == quay.get_node("Camera"),
					"quay camera restored"
			)
			u.check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "mouse released to menu")
		_compare("menu")
		_mark("returned")
		if _screens:
			await u.screenshot("returned")
		if _old and menus.v2_menu_visible():
			await _legacy()
			_compare("legacy_return")
	if _hold:
		await u.frames(60)


func _answer_preview() -> void:
	var ticket: Control = game.ticket
	if not ticket.visible or ticket.proceed.disabled or _preview_count > 0:
		return
	u.check(mission.gate_held and paused and mission.shut_order == order, "both valves before entry")
	u.check(game.settings.furnace_first == order[0], "first wheel remembered")
	u.check(ticket.policy.rehearsal() and not ticket._tried, "offline check only on explicit tap")
	_preview_count += 1
	_tap(ticket.proceed)


func _seed() -> void:
	# No runtime game state is changed. Only a never-used fixture HOME is writable.
	if not _old or FileAccess.file_exists(SAVE):
		u.check(false, "profile creation requires a blank temporary HOME")
		return
	var fixture := ConfigFile.new()
	fixture.set_value("meta", "version", 1)
	fixture.set_value("progress", "training_done", true)
	fixture.set_value("progress", "campaign_unlocked", 3)
	fixture.set_value("progress", "armor_tier", 3)
	fixture.set_value("progress", "armor_tier_seen", 3)
	fixture.set_value("progress", "campaign_best", { "d54_belfry": 287.25, "d54_foundry": 340.5 })
	fixture.set_value("input", "touch_sensitivity", 1.2)
	fixture.set_value("input", "mouse_sensitivity", 0.9)
	fixture.set_value("video", "fov", 67.0)
	fixture.set_value("audio", "Music", 0.7)
	fixture.set_value("graphics", "quality", "medium")
	u.check(fixture.save(SAVE) == OK, "isolated legacy fixture written")


## Only the five stamped stops may change. Verify the corresponding disk
## value separately and hash every other byte of the normalized profile.
func _profile_digest() -> String:
	if not FileAccess.file_exists(SAVE):
		return ""
	var record: ConfigFile = ConfigFile.new()
	u.check(record.load(SAVE) == OK, "profile remains readable")
	var earned: int = game.settings.route_stamps
	u.check(record.get_value("progress", "greyline_v1", 0) == earned, "stamps match disk")
	var raw: String = FileAccess.get_file_as_string(SAVE)
	return raw.replace("\ngreyline_v1=%d\n" % earned, "\ngreyline_v1=0\n").sha256_text()


func _snapshot() -> Dictionary:
	var s: Node = game.settings
	return {
		"furnace": String(s.furnace_first),
		"training": s.training_done,
		"unlocked": s.campaign_unlocked,
		"best": s.campaign_best.duplicate(true),
		"tier": s.armor_tier,
		"read": s.armor_tier_seen,
		"volume": s.volume.duplicate(),
		"quality": s.quality,
		"fov": s.fov,
		"touch": s.touch_sensitivity,
		"mouse": s.mouse_sensitivity,
		"feedback": s.camera_strength,
		"easy": s.easy_fire,
		"sha256": _profile_digest(),
	}


func _compare(label: String) -> void:
	var now: Dictionary = _snapshot()
	u.data.profiles[label] = now
	u.check(now == _before, "unchanged campaign and settings at " + label)


func _started_level(id: StringName, _number: int) -> void:
	_started.append(String(id))
	_mark("entered " + String(id))


func _mark(event: String) -> void:
	var row: Dictionary = {
		"event": event,
		"physics": Engine.get_physics_frames(),
		"render": Engine.get_frames_drawn(),
		"ms": Time.get_ticks_msec(),
	}
	_timeline.append(row)
	print("THROUGH ", JSON.stringify(row))


func _send(point: Vector2) -> void:
	if _mouse:
		var motion := InputEventMouseMotion.new()
		motion.position = point
		motion.global_position = point
		motion.relative = Vector2(2.0, 0.0)
		root.push_input(motion, true)
		for down: bool in [true, false]:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = point
			click.global_position = point
			click.pressed = down
			root.push_input(click, true)
		return
	for down: bool in [true, false]:
		var tap := InputEventScreenTouch.new()
		tap.index = 0
		tap.pressed = down
		tap.position = point
		root.push_input(tap, true)


func _tap(button: Button) -> void:
	var point: Vector2 = button.get_global_rect().get_center()
	var ready: bool = (
			button.is_visible_in_tree()
			and not button.disabled
			and button.get_viewport_rect().has_point(point)
	)
	u.check(ready, "touchable " + String(button.name))
	if ready:
		_mark("tap " + String(button.name))
		_send(point)


func _wait_level(path: String) -> bool:
	for frame: int in 600:
		if game.level_path == path and not menus.v2_menu_visible():
			return true
		await process_frame
	u.check(false, "selection timed out for " + path)
	return false


func _pause_to_menu() -> bool:
	if _mouse:
		for down: bool in [true, false]:
			var event := InputEventKey.new()
			event.keycode = KEY_ESCAPE
			event.physical_keycode = KEY_ESCAPE
			event.pressed = down
			root.push_input(event, true)
	else:
		_pause_action()
	await u.frames(6)
	if not game.pause_menu.is_open():
		u.check(false, "pause action opens menu")
		return false
	var body: Control = game.pause_menu._pause.body
	var last: Button = body.get_child(-1) as Button
	_tap(last)
	await u.frames(30)
	u.check(menus.v2_menu_visible(), "pause to main menu")
	return menus.v2_menu_visible()


func _pause_action() -> void:
	var key := InputEventAction.new()
	key.action = &"pause"
	key.pressed = true
	root.push_input(key, true)
	var up := InputEventAction.new()
	up.action = &"pause"
	up.pressed = false
	root.push_input(up, true)


func _legacy() -> bool:
	# This save-compatibility probe deliberately enters by code. Earlier
	# chapters and the old mission selector have no player-facing entry.
	var main: Control = menus.v2_main_menu()
	u.check(not main.select_button.is_visible_in_tree(), "campaign chooser retired")
	u.check(not main.start_button.is_visible_in_tree(), "old entry absent on an existing profile")
	game.start_campaign_mission(1)
	if not await _wait_level(game.campaign.mission(1).scene_path):
		return false
	await u.frames(24)
	u.check(game.campaign_index == 1 and not game.is_field_level(), "original foundry available")
	u.check(
			not game.player.field_mode and not game.level.has_node("Orders"),
			"legacy controls and stage"
	)
	_compare("legacy_%d" % _started.size())
	return await _pause_to_menu()


func _replay() -> void:
	var previous: int = game.level.get_instance_id()
	_tap(menus.v2_end_button(&"retry"))
	await u.frames(36)
	var stage: Node = game.level.get_node("Orders")
	u.check(
			game.level_path == game.foundry_path and previous != game.level.get_instance_id(),
			"retry rebuilds second chapter"
	)
	u.check(
			not game.level.get_node("Mission").has_checkpoint()
			and stage.active
			and stage.index == 20,
			"replay starts at arrival"
	)
	for frame: int in 240:
		if not stage.preparing and stage.elapsed >= 0.4:
			break
		await process_frame
	_tap(stage.get_node("HudLayer/Film/Skip"))
	await u.frames(8)
	u.check(not stage.active, "replay can skip the intro")
	await _pause_to_menu()


func _from_menu() -> void:
	# The inherited _enter() binds the pilot to the already running second level.
	u.check(game.level_path == game.foundry_path, "next button loaded the foundry")


func _report(chapter: int) -> void:
	await u.frames(20)
	var report: Control = menus.v2_end_panel()
	u.check(menus.v2_end_visible() and report.name == &"FieldEpilogue", "field report")
	u.check(paused and not game.touch.visible and not orders.active, "result suspends the game")
	var next: Button = menus.v2_end_button(&"next")
	var retry: Button = menus.v2_end_button(&"retry")
	u.check(next.is_visible_in_tree() and not next.disabled, "next chapter available")
	u.check(
			retry.is_visible_in_tree() and menus.v2_end_button(&"menu").is_visible_in_tree(),
			"replay and return available"
	)
	u.check(next.has_focus(), "focus follows the route")
	u.check(
			not orders.get_node("Dialogue").playing and not level.get_node("FieldScore").playing,
			"film audio retired"
	)
	u.check(
			menus.v2_end_data().stats.mission_id == mission.stats.mission_id,
			"report matches actual mission"
	)
	_compare("report%d" % chapter)
	_mark("report%d" % chapter)
	if _screens:
		await u.screenshot("report%d" % chapter)
	if _hold:
		await u.frames(144)


func _belfry_save(id: StringName) -> void:
	_belfry_checkpoints.append(id)
	_mark("checkpoint " + String(id))


func _station() -> bool:
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	orders = level.get_node("Orders")
	u.check(game.campaign_index == -1 and _started == ["field_belfry"], "independent first level")
	u.check(
			mission.stats.mission_id == &"field_belfry" and orders.active,
			"first mission and opening"
	)
	# The standalone M1 check is a SceneTree script. Use only its synchronous
	# strategy functions here. Never initialize it, add nodes or run a second loop.
	var first: Pilot = Pilot.new()
	first.u = u
	first.game = game
	first.level = level
	first.mission = mission
	first.player = player
	first.intent = intent
	first.menus = menus
	first.objective = objective
	first.rng.seed = int(_arg("station_seed", "5401"))
	if not _screens:
		first._shots = { "final_contact": -1, "final_plus_250ms": -1 }
	var bus: Node = root.get_node("CombatEvents")
	bus.enemy_killed.connect(first._observe_kill)
	mission.completed.connect(first._on_pilot_completed)
	mission.phase_changed.connect(first._on_pilot_phase)
	mission.checkpoint_reached.connect(_belfry_save)
	player.set_input_owner(&"script")
	var itinerary: Array[int] = []
	var awake: int = -1
	var peak: int = 0
	for tick: int in 18000:
		await physics_frame
		if first._pilot_done or not player.alive:
			break
		if orders.active:
			var idx: int = orders.index
			if not itinerary.has(idx):
				itinerary.append(idx)
				_mark("cut %d" % idx)
				u.check(
						paused and not intent.fire and game.desktop_input.blocked,
						"paused cut %d" % idx
				)
				u.check(
						root.get_camera_3d() == orders.get_node("Camera"),
						"chapter camera %d" % idx
				)
				first._check_devices(idx)
			_observe_cut()
			if not _film and orders.elapsed > 0.34:
				_tap(orders.get_node("HudLayer/Film/Skip"))
			continue
		if awake != orders.index:
			awake = orders.index
			_mark("play %d" % awake)
			u.check(
					not paused
					and game.touch.visible != _mouse
					and root.get_camera_3d() == player.camera,
					"released cut %d" % awake
			)
			if _screens:
				_shot("station_%02d" % awake)
		var dt: float = 1.0 / float(Engine.physics_ticks_per_second)
		first._game_t += dt
		peak = maxi(peak, mission.alive_count())
		first._pilot(dt)
		intent.block = false
		if intent.melee and player.weapons.fire_execution_target() != null:
			intent.melee = false
			intent.fire = true
			intent.fire_pressed = true
		if mission.step == 3 and not mission.spawned_segments.has(&"gallery3"):
			intent.reload = true
	intent.clear()
	var won: bool = first._pilot_done and game.last_results.get("won", false)
	u.data["station"] = {
		"orders": itinerary,
		"checkpoints": _belfry_checkpoints,
		"phases": first.phase_times,
		"stats": mission.stats.duplicate(true),
		"peak": peak,
		"position": str(player.position),
		"last_phase": mission.phase,
		"alive": player.alive,
	}
	bus.enemy_killed.disconnect(first._observe_kill)
	mission.completed.disconnect(first._on_pilot_completed)
	mission.phase_changed.disconnect(first._on_pilot_phase)
	first.free()
	u.check(won, "survived and evacuated")
	u.check(peak > 0 and peak <= mission.alive_cap, "station live cap")
	u.check(itinerary == range(13), "all thirteen station orders")
	u.check(_belfry_checkpoints == [&"bridge", &"relay"], "bridge and relay saved once")
	return won


func _observe_cut() -> void:
	if orders.preparing:
		return
	if _screens and orders.elapsed >= 0.25:
		_shot("cut_%02d" % orders.index)
	if orders._beat == null or not orders._voice.playing:
		return
	var voice: String = orders._beat.id
	if not _voices.has(voice):
		_voices.append(voice)
		_mark("voice " + voice)
		var caption: Label = orders.get_node("HudLayer/Film/Caption/Line")
		var matte: Control = orders.get_node("HudLayer/Film")
		var ribbon: Control = matte.get_node("Radio")
		# Control roots can lose their anchors when converted to binary
		# packed scenes. Render the same checks from each real client PCK.
		u.check(
				matte.size.x > 0.0 and ribbon.get_global_rect().is_equal_approx(matte.get_global_rect()),
				"full film area for " + voice
		)
		var safe: Vector4 = game.touch.safe_insets()
		var mid: float = 0.5 * (matte.size.x + safe.x - safe.z)
		var column: Rect2 = matte.get_node("Caption").get_rect()
		u.check(
				absf(column.get_center().x - mid) <= 1.0 and column.size.x > matte.size.x * 0.35,
				"dialogue inside the safe centre for " + voice
		)
		u.check(
				not caption.text.is_empty() and orders._voice.stream == orders._beat.stream,
				"caption and voice assigned for " + voice
		)
	if _screens and _film and orders.elapsed > 0.9:
		_shot("voice_" + voice)


func _watch() -> void:
	if not seen.has(orders.index):
		_mark("cut %d" % orders.index)
	_observe_cut()
	# Keep the existing timing and camera checks while using real UI for skips.
	if not _film and orders.elapsed > 0.34:
		_tap(orders.get_node("HudLayer/Film/Skip"))
		return
	if _film or orders.elapsed <= 0.2:
		super._watch()
