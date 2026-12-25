extends "res://tests/induction/field_actions.gd"
## Replay touch packets through the live viewport. The same stroke must have
## the same angular travel when the OS batches or subdivides drag events.

const SWIPE := Vector2(48, 12)
var _free: Vector2


func _run() -> void:
	await _enter_phone()
	# Measure along the open spawn lane before the look tests turn toward a wall.
	await _steady_motion()
	await _angular_travel()
	await _small_corrections()
	await _cancel_gesture()
	await _handoff()
	await _aim_and_fire()
	await _interruption()
	game.open_main_menu()
	await u.frames(3)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_PHONE_RESULT")


func _enter_phone() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/phone/gestures")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 900:
			if not game.boot_loading():
				break
			await process_frame
	root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	pad = game.touch
	pad.force_visible = true
	pad.easy_fire = false
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	var chapter: int = _arg("chapter", "1").to_int()
	game.start_induction(chapter)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	film = level.get_node("Orders")
	for frame in 120:
		await process_frame
		if not film.preparing and film.elapsed > 0.22:
			break
	film.skip()
	await u.frames(5)
	u.check(not paused and pad.visible and pad.field_mode, "field input available")
	u.data["chapter"] = chapter
	u.data["viewport"] = str(root.size)
	_free = pad.size * Vector2(0.55, 0.21)


func _point(action: StringName) -> Vector2:
	return pad.button(action).get_global_rect().get_center()


func _swipe_at(id: int, origin: Vector2, packets: int, distance: Vector2 = SWIPE) -> void:
	for i in packets:
		var step: Vector2 = distance / packets
		_drag(id, origin + (i + 1) * step, step)


func _angular_travel() -> void:
	var expected: Vector2
	for count: int in [1, 4, 24]:
		var start := Vector2(player.rotation.y, player.pitch)
		_tap(2, _free, true)
		_swipe_at(2, _free, count)
		_tap(2, _free + SWIPE, false)
		await u.frames(2)
		var travel: Vector2 = start - Vector2(player.rotation.y, player.pitch)
		u.data["drag_%d" % count] = [travel.x, travel.y]
		if count == 1:
			expected = travel
			u.check(travel.x > 0.2 and travel.y > 0.05, "swipe changes both camera axes")
		else:
			u.check(travel.distance_to(expected) < 0.0001, "same travel with %d packets" % count)
	var start := Vector2(player.rotation.y, player.pitch)
	_tap(2, _free, true)
	for frame in 6:
		_swipe_at(2, _free + frame * SWIPE / 6, 4, SWIPE / 6)
		await process_frame
	_tap(2, _free + SWIPE, false)
	await u.frames(2)
	var travel: Vector2 = start - Vector2(player.rotation.y, player.pitch)
	u.data["drag_frames"] = [travel.x, travel.y]
	u.check(travel.distance_to(expected) < 0.0001, "same travel across six display frames")


func _small_corrections() -> void:
	_tap(2, _free, true)
	var tiny := Vector2(2, 0)
	_swipe_at(2, _free, 1, tiny)
	var micro: Vector2 = intent.look
	u.check(micro.x > 0.0 and micro.x < 0.65 * pad.look_sensitivity * 2, "fine initial motion")
	await u.frames(1)
	_swipe_at(2, _free + tiny, 1)
	await u.frames(1)
	_swipe_at(2, _free + tiny + SWIPE, 1, tiny)
	u.check(intent.look.x > micro.x * 1.5, "continuous stroke retains full travel")
	await u.frames(1)
	_swipe_at(2, _free + tiny * 2 + SWIPE, 1, -tiny)
	u.check(intent.look.is_equal_approx(-micro), "reverse correction restores precision")
	await u.frames(1)
	_swipe_at(2, _free + tiny + SWIPE, 1, -SWIPE)
	await u.frames(12)
	_swipe_at(2, _free + tiny, 1, -tiny)
	u.check(intent.look.is_equal_approx(-micro), "resting thumb restores precision")
	await u.frames(1)
	_swipe_at(2, _free, 1)
	var normal: float = Engine.time_scale
	Engine.time_scale = 0.25
	await u.frames(12)
	Engine.time_scale = normal
	_swipe_at(2, _free + SWIPE, 1, tiny)
	u.check(intent.look.is_equal_approx(micro), "precision returns after real rest in slow motion")
	_tap(2, _free, false)
	await u.frames(2)


func _steady_motion() -> void:
	var origin := Vector2(180, 420)
	var previous := Vector2.ZERO
	var expected: float = player.balance.sprint_speed * 0.5
	var speeds: Array[float] = []
	_tap(0, origin, true)
	for axis: Vector2 in [Vector2.UP * 0.04, Vector2.UP * 0.12, Vector2.UP * 0.5,
			Vector2.UP, Vector2(0.6, 0.8), Vector2.LEFT * 0.3, Vector2.DOWN]:
		var offset: Vector2 = axis * pad.stick_radius
		_drag(0, origin + offset, offset - previous)
		for tick in 18:
			await physics_frame
		previous = offset
		var speed := Vector2(player.velocity.x, player.velocity.z).length()
		speeds.append(speed)
		var active: bool = axis.length() > pad.stick_deadzone
		var direction := Vector2(axis.x, -axis.y).normalized() if active else Vector2.ZERO
		u.check(not intent.sprint and intent.move.is_equal_approx(direction), "direction %s" % axis)
		u.check(absf(speed - (expected if active else 0.0)) < 0.05, "fixed speed %s at %s" % [speed, axis])
	u.data["stick_speeds"] = speeds
	_tap(0, origin + previous, false)
	_tap(0, origin, true)
	var push: Vector2 = Vector2.UP * pad.stick_radius * 0.93
	_drag(0, origin + push, push)
	await u.frames(1)
	u.check(intent.move.y > 0.5 and not intent.sprint, "new thumb starts without sprint")
	_tap(0, origin + push, false, true)
	await u.frames(2)
	u.check(not intent.sprint and intent.move.is_zero_approx(), "cancelled thumb stops movement")


func _cancel_gesture() -> void:
	var fire: Vector2 = _point(&"fire")
	var before: int = player.weapons.rounds()
	var origin := Vector2(200, 420)
	_tap(0, origin, true)
	_drag(0, origin + Vector2.UP * 40, Vector2.UP * 40)
	_tap(2, _free, true)
	_swipe_at(2, _free, 4)
	var expected: Vector2 = intent.look
	_tap(1, fire, true)
	_swipe_at(1, fire, 1, -SWIPE / 2)
	_tap(1, fire - SWIPE / 2, false, true)
	u.check(intent.look.is_equal_approx(expected), "cancel fire preserves the other finger's turn")
	_tap(2, _free + SWIPE, false)
	_tap(2, _free, true)
	_swipe_at(2, _free, 1)
	_tap(2, _free + SWIPE, false, true)
	u.check(intent.look.is_equal_approx(expected), "cancel recycled index keeps completed turn")
	await u.frames(2)
	u.check(intent.move.y > 0.0 and player.weapons.rounds() == before, "only joystick survives")
	_tap(0, origin, false)
	_tap(2, _free, true)
	_swipe_at(2, _free, 1)
	await u.frames(2)
	var yaw: float = player.rotation.y
	_swipe_at(2, _free + SWIPE, 1)
	_tap(2, _free + SWIPE * 2, false, true)
	await u.frames(2)
	u.check(is_equal_approx(player.rotation.y, yaw), "cancel drops only unsimulated travel")


func _handoff() -> void:
	var fire: Vector2 = _point(&"fire")
	_tap(1, fire, true)
	_tap(2, _free, true)
	player.set_input_owner(&"script")
	var scripted := Vector2(0.02, -0.03)
	intent.look = scripted
	_swipe_at(1, fire, 1)
	_swipe_at(2, _free, 1)
	_tap(1, fire + SWIPE, false)
	_tap(2, _free + SWIPE, false)
	u.check(player.input_owner == &"script", "old drag and lift cannot reclaim controls")
	u.check(intent.look == scripted, "stale fingers cannot modify the new writer's travel")
	await u.frames(2)
	_tap(1, _free, true)
	u.check(player.input_owner == &"touch" and pad._look_index == 1, "fresh contact reclaims touch")
	_tap(1, _free, false)
	await u.frames(2)
	_press(&"fire")
	player.set_input_owner(&"script")
	_tap(1, fire, true)
	_tap(1, fire, false, true)
	u.check(not intent.fire_pressed, "handing off drops a previous owner's pending tap")
	await u.frames(2)


func _aim_and_fire() -> void:
	_press(&"swap")
	await u.frames(20)
	u.check(player.can_use_scope() and pad.button(&"aim").visible, "scope available")
	for action: StringName in [&"aim", &"fire"]:
		var at: Vector2 = _point(action)
		var expected: Vector2
		for count: int in [1, 24]:
			_tap(1, at, true)
			_swipe_at(1, at, count)
			if count == 1:
				expected = intent.look
				u.check(expected.x > 0.2, "drag on " + action)
			else:
				u.check(intent.look.is_equal_approx(expected), "packet independence on " + action)
			_tap(1, at + SWIPE, false, true)
			u.check(intent.look.is_zero_approx(), "cancel drops turn on " + action)
			await u.frames(2)
	var aim: Vector2 = _point(&"aim")
	_tap(1, aim, true)
	await u.frames(15)
	_press_with(3, &"swap")
	await u.frames(20)
	var yaw: float = player.rotation.y
	_swipe_at(1, aim, 4)
	_tap(1, aim + SWIPE, false)
	await u.frames(2)
	u.check(not player.can_use_scope() and not intent.aim, "swap closes scope")
	u.check(is_equal_approx(player.rotation.y, yaw), "stale scope contact cannot turn")


func _press_with(finger: int, action: StringName) -> void:
	_tap(finger, _point(action), true)
	_tap(finger, _point(action), false)


func _interruption() -> void:
	var landscape: Vector2i = root.size
	var fire: Vector2 = _point(&"fire")
	_tap(2, _free, true)
	_tap(1, fire, true)
	_swipe_at(1, fire, 1)
	_swipe_at(2, _free, 1)
	root.size = Vector2i(landscape.y, landscape.x)
	await u.frames(5)
	u.check(paused and not intent.fire and intent.look.is_zero_approx(), "portrait stops contacts")
	root.size = landscape
	await u.frames(5)
	u.check(not paused and pad.visible, "landscape resumes")
	var yaw: float = player.rotation.y
	_swipe_at(1, fire + SWIPE, 2)
	_swipe_at(2, _free + SWIPE, 2)
	_tap(1, fire + SWIPE * 2, false)
	_tap(2, _free + SWIPE * 2, false)
	await u.frames(2)
	u.check(is_equal_approx(player.rotation.y, yaw) and not intent.fire, "old contacts discarded")
	_tap(1, _free, true)
	_swipe_at(1, _free, 1)
	_tap(1, _free + SWIPE, false)
	await u.frames(2)
	u.check(absf(player.rotation.y - yaw) > 0.2, "fresh drag turns after rotation")
