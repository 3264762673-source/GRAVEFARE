extends "res://tests/induction/field_foundry_checkpoint.gd"
## Follow the last live touches, the death delay and the first usable draw
## after Continue. Use the two real valve orders and the two Belfry saves.

var _pad: Control
var _glass: CanvasLayer
var _cast: Node
var _chapter: int
var _flip: bool
var _images: bool
var _down_events: int
var _fired_count: int
var _projected: int
var _calls: int
var _observations: Array[Dictionary] = []
var _left: Vector2
var _right: Vector2
var _key: StringName
var _place: String
var _quiet: bool


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	var home: String = OS.get_environment("HOME")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
	):
		push_error("Use a rendered isolated profile.")
		quit(2)
		return
	_chapter = _arg("chapter", "1").to_int()
	_images = "images" in OS.get_cmdline_user_args()
	_flip = "rotate" in OS.get_cmdline_user_args()
	_quiet = "quiet" in OS.get_cmdline_user_args()
	await super._run()


func _result_marker() -> String:
	return "DAY_CROSSING_RESULT"


func _enter(timed: bool) -> void:
	game.settings.can_save = false
	if _quiet:
		game.settings.set_value(&"impact_detail", false)
		game.settings.set_value(&"flash_strength", 0.0)
	root.size = Vector2i(844, 390)
	_pad = game.touch
	_pad.force_visible = "detect" not in OS.get_cmdline_user_args()
	_pad.easy_fire = false
	_pad.safe_insets_override = Vector4(68, 0, 68, 24)
	if _chapter == 2:
		await super._enter(timed)
	else:
		game.start_induction(1)
		level = game.level
		mission = level.get_node("Mission")
		orders = level.get_node("Orders")
		player = game.player
		intent = player.intent
	_glass = orders.get_node("HudLayer/FieldOptic")
	_cast = game.get_node("RelayCast")
	_cast.released.connect(func(_at: Vector3) -> void: _projected += 1)
	menus.checkpoint_requested.connect(func() -> void: _calls += 1)
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_fired.connect(func(_id: StringName, _m: Transform3D) -> void: _fired_count += 1)
	bus.player_died.connect(func(_id: StringName) -> void: _down_events += 1)
	u.data["chapter"] = _chapter
	u.data["tier"] = game.graphics.tier
	u.data["order"] = order
	u.data["rotation"] = _flip
	u.data["forced"] = _pad.force_visible
	u.data["quiet"] = _quiet
	u.check(game.graphics.tier == StringName(_arg("tier", "")), "profile matches")


func _journey() -> void:
	if _chapter == 2:
		await super._journey()
	else:
		player.invulnerable = true
		await _skip_cut(0)
		mission.call(&"_on_lever_pulled")
		for tick: int in 520:
			await physics_frame
			if orders.active:
				orders.skip()
			elif mission.phase == &"relay":
				break
		u.check(mission.checkpoint_id == &"bridge", "bridge checkpoint available")
		await _die_at_station(&"bridge")
		u.check(
				mission.phase == &"relay" and mission.bridge_down and mission.step == 6,
				"crossing restored"
		)
		mission.call(&"_ring_bell")
		for tick: int in 300:
			await physics_frame
			if orders.active:
				orders.skip()
			elif mission.phase == &"bell":
				break
		u.check(mission.bell_rung and mission.has_checkpoint(), "bell checkpoint available")
		await _die_at_station(&"bell")
		u.check(
				mission.phase == &"bell" and mission.bell_rung and mission.step == 9,
				"bell restored"
		)
	u.data["recovery"] = _observations
	u.check(
			_down_events == 2 and _calls == 2 and _fired_count == 2 and _projected == 0,
			"two deaths, two real resumes and one accepted tap each"
	)
	game.open_main_menu()
	await u.frames(5)


func _point(id: StringName) -> Vector2:
	return _pad.button(id).get_global_rect().get_center()


func _touch(index: int, at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = down
	root.push_input(event, true)


func _move(index: int, at: Vector2, shift: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = at + shift
	event.relative = shift
	event.screen_relative = shift
	root.push_input(event, true)


func _hit_button(index: int, id: StringName) -> void:
	var point: Vector2 = _point(id)
	_touch(index, point, true)
	_touch(index, point, false)


func _photo(id: String) -> void:
	if _images:
		var frame: Image = root.get_texture().get_image()
		u.check(
				frame.save_png(u.out_dir.path_join(_place + "_" + id + ".png")) == OK,
				"saved " + id
		)


func _die_at_station(id: StringName) -> void:
	_place = String(id)
	_key = &"aim" if _down_events == 0 else &"throw"
	_left = _pad._resting_stick_center()
	player.invulnerable = true
	await u.frames(6)
	if not _pad.visible and not _pad.force_visible:
		var start: Vector2 = _pad.size * Vector2(0.55, 0.21)
		_touch(7, start, true)
		_touch(7, start, false)
		await u.frames(3)
		u.check(_pad.visible and _pad._touch_seen, "touch detected without forcing the pad")
	if _key == &"aim":
		_hit_button(1, &"swap")
		await u.frames(19)
		u.check(player.can_use_scope(), "sniper selected by touch")
		player.weapons.magazine[player.weapons.current.id] = 2
		_hit_button(1, &"reload")
	_right = _point(_key)
	_touch(1, _right, true)
	await u.frames(18)
	_touch(0, _left, true)
	_move(0, _left, Vector2.LEFT * 29.0)
	_move(1, _right, Vector2.RIGHT * 5.0)
	await u.frames(3)
	await RenderingServer.frame_post_draw
	u.check(
			_pad._stick_index == 0 and intent.move.x < 0 and _pad._fingers.get(1) == _key,
			"two held contacts " + id
	)
	if _key == &"aim":
		u.check(
				_glass.visible and intent.aim and player.weapons.reloading,
				"optical view and unfinished reload"
		)
	else:
		u.check(_cast.hand.holding and _cast._owner == &"pad", "uncommitted relay")
	_photo("before")
	_hit_button(2, &"swap")
	u.check(intent.weapon_cycle == 1, "edge before the next sample")
	if _chapter == 2:
		await super._die_at_station(id)
	else:
		player.invulnerable = false
		player.take_damage(9999.0, player.global_position + Vector3.RIGHT, &"test")
		u.check(await _on_death(), "Belfry checkpoint reached")
		player.invulnerable = true


func _on_death() -> bool:
	var prior: int = _fired_count
	var row: Dictionary = {
		"station": _place,
		"held": _key,
		"draws": 0,
		"usable": 0,
		"loading": 0,
		"stale": 0,
		"samples": [],
		"intervals": [],
	}
	var sample: int = 0
	var last: int = Time.get_ticks_usec()
	u.check(not player.alive, "lethal damage " + _place)
	for step: int in 350:
		await RenderingServer.frame_post_draw
		if menus.v2_end_visible():
			break
		var now: int = Time.get_ticks_usec()
		row.intervals.append((now - last) / 1000.0)
		last = now
		row.draws += 1
		var age: float = 1.0 - game._death_timer / game.death_screen_delay
		if sample < 4 and age >= [0.28, 0.56, 0.80, 0.94][sample]:
			row.samples.append([step, age])
			_photo("phase%d" % sample)
			sample += 1
		if _pad.visible and not _pad.button(&"fire").is_dimmed():
			row.usable += 1
		if _pad.visible and _pad.button(&"reload")._field_status == &"loading":
			row.loading += 1
		if not _pad._contacts.is_empty() or _glass.visible or _cast.hand.holding:
			row.stale += 1
		if step == 0:
			_photo("down")
			_hit_button(3, &"fire")
			row["accepted"] = intent.fire_pressed
			u.check(
					not intent.fire_pressed and not _pad._pulse_enabled(),
					"no action or vibration armed after death"
			)
		if _flip and step == 2:
			root.size = Vector2i(390, 844)
		if _flip and step == 6:
			root.size = Vector2i(844, 390)
	u.check(
			row.draws > 0 and row.usable == 0 and row.loading == 0,
			"unavailable buttons retired " + _place
	)
	u.check(
			row.stale == 0 and _projected == 0 and prior == _fired_count,
			"no held effects or action replay"
	)
	u.check(menus.v2_end_visible() and not _pad.visible, "checkpoint menu owns input")
	await u.frames(5)
	await RenderingServer.frame_post_draw
	_photo("menu")
	var prompt: String = menus.v2_end_text()
	row["touch_hint"] = prompt.contains("Tap Melee") and not prompt.contains("press F")
	u.check(row.touch_hint, "retry hint matches the active touch controls")
	var button: Button = menus.v2_end_button(&"checkpoint")
	var at: Vector2 = root.get_final_transform() * button.get_global_rect().get_center()
	row["center"] = str(at)
	u.check(
			button.is_visible_in_tree() and Rect2(Vector2.ZERO, root.size).has_point(at),
			"checkpoint reachable"
	)
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = at
		event.pressed = down
		Input.parse_input_event(event)
		await RenderingServer.frame_post_draw
	for i: int in 10:
		if player.alive:
			break
		await RenderingServer.frame_post_draw
	row["touch"] = player.alive and _calls == _down_events
	u.check(row.touch, "real checkpoint button by touch")
	if not player.alive:
		game.continue_from_checkpoint()
		await RenderingServer.frame_post_draw
	_photo("back")
	deaths.append({ "resume": button.name, "station": _place })
	_observations.append(row)
	await _after_resume(prior, row)
	player.set_input_owner(&"script")
	return player.alive


func _after_resume(prior: int, row: Dictionary) -> void:
	player.invulnerable = true
	var gun: Node = player.weapons
	var yaw: float = player.rotation.y
	row["item"] = gun.current.id
	row["preview"] = _pad._preview
	row["ammo"] = gun.rounds()
	u.check(
			player.alive
			and not paused
			and not orders.active
			and _pad.visible
			and not menus.is_open(),
			"play restored"
	)
	u.check(
			_pad._contacts.is_empty()
			and _pad._pending_edges.is_empty()
			and _pad._stick_index < 0
			and intent.move.is_zero_approx(),
			"no inherited gesture"
	)
	u.check(
			_pad._preview == gun.cycle_target().id
			and _pad.button(&"aim").visible == player.can_use_scope(),
			"first preview and aim"
	)
	u.check(
			not _glass.visible
			and is_zero_approx(player.camera.aim_amount())
			and not gun.reloading
			and not _cast.hand.holding,
			"clear view and hands"
	)
	_move(1, _right, Vector2.RIGHT * 44.0)
	_touch(1, _right, false)
	_touch(0, _left, false)
	u.check(intent.look.is_zero_approx() and not _pad._pulse_enabled(), "old releases inert")
	_touch(0, _left, true)
	_move(0, _left, Vector2.RIGHT * 30.0)
	_touch(1, _point(&"fire"), true)
	_move(1, _point(&"fire"), Vector2.RIGHT * 6.0)
	_touch(1, _point(&"fire") + Vector2.RIGHT * 6.0, false)
	var tick: int = Engine.get_physics_frames()
	for i: int in 16:
		await RenderingServer.frame_post_draw
		if Engine.get_physics_frames() != tick:
			break
	row["turn"] = rad_to_deg(angle_difference(player.rotation.y, yaw))
	row["after"] = gun.rounds()
	u.check(
			_fired_count == prior + 1 and row.after == row.ammo - 1,
			"one fresh action on the first sampled draw"
	)
	u.check(
			_pad._stick_index == 0 and intent.move.x > 0 and row.turn > 0.0,
			"recycled fingers move and turn"
	)
	_touch(0, _left, false)
	await u.frames(6)
	u.check(
			not intent.fire and intent.move.is_zero_approx() and _fired_count == prior + 1,
			"lift ends the request"
	)
