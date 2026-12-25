extends "res://tests/induction/field_phone.gd"
## Exercise the live camera at phone scale. Send the first pixel in window
## coordinates so the viewport, not the fixture, scales the relative motion.

var _pixel: float


func _run() -> void:
	if DisplayServer.get_name() == "headless" or OS.get_environment("CHECK_OUT").is_empty():
		push_error("Supply CHECK_OUT and a rendered viewport")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	game.settings.set_value(&"aim_toggle", false)
	mission.set_physics_process(false)
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.queue_free()
	await u.frames(3)
	_pixel = pad.size.y / float(root.size.y)
	await u.screenshot("controls")
	var safe_width: float = pad._grip.safe.size.x
	u.data["safe_width"] = safe_width
	u.check(absf(safe_width - (pad.size.x - 136.0)) < 0.01, "both cutouts applied")
	await _precision(48.0, safe_width, false)
	await _precision(safe_width * 48.0 / 1280.0, safe_width, true)
	await _overlap()
	await _margins()
	await _scope_trim()
	game.open_main_menu()
	await u.frames(4)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("SEVEN_FEEL_RESULT")


func _precision(travel: float, width: float, proportional: bool) -> void:
	var start: float = player.rotation.y
	_tap(1, _free, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.relative = Vector2.RIGHT
	drag.screen_relative = Vector2.RIGHT
	drag.position = root.get_final_transform() * _free + Vector2.RIGHT
	root.push_input(drag, false)
	var first: float = intent.look.x
	var gain: float = first / (pad.look_sensitivity * _pixel)
	u.data["first_pixel_gain"] = gain
	u.check(gain > 0.0 and gain < 0.43, "one window pixel moves immediately at fine gain")
	await u.frames(2)
	u.check(is_equal_approx(start - player.rotation.y, first), "first turn reaches camera once")
	var from: Vector2 = _free + Vector2.RIGHT * _pixel
	_swipe_at(1, from, 8, Vector2.RIGHT * travel)
	await u.frames(2)
	var sweep: float = start - player.rotation.y
	# The 12-unit gain ramp removes 2.76 units of angular travel at full speed.
	var distance: float = (travel + _pixel) * 1280.0 / width
	var expected: float = 0.006 * (0.92 * distance - 2.76)
	u.check(absf(sweep - expected) < 0.00001, "stroke follows the reference sensitivity")
	if proportional:
		u.data["fraction_radians"] = sweep
		u.check(sweep > 0.24, "full stroke retains fast turning")
	else:
		u.data["sweep_radians"] = sweep
	var corner: Vector2 = from + Vector2.RIGHT * travel
	_drag(1, corner + Vector2.DOWN * _pixel, Vector2.DOWN * _pixel)
	u.data["corner_gain"] = intent.look.y / (pad.look_sensitivity * _pixel)
	u.check(is_equal_approx(first, intent.look.y), "vertical trim after a pan starts fine")
	_tap(1, corner + Vector2.DOWN * _pixel, false)
	await u.frames(2)
	var rest := Vector2(player.rotation.y, player.pitch)
	_drag(1, corner + Vector2.DOWN * 30, Vector2.DOWN * 30)
	await u.frames(12)
	u.check(rest.is_equal_approx(Vector2(player.rotation.y, player.pitch)), "no drift after lift")


func _overlap() -> void:
	var stick: Vector2 = pad._resting_stick_center()
	var push := Vector2.UP * 104
	var incoming: Vector2 = _free + Vector2.RIGHT * 42
	var fire: Vector2 = _point(&"fire")
	_tap(0, stick, true)
	_drag(0, stick + push, push)
	_tap(1, _free, true)
	_swipe_at(1, _free, 1)
	_tap(2, incoming, true)
	var travel: Vector2 = intent.look
	_drag(2, fire, fire - incoming)
	u.check(intent.look == travel and not intent.fire, "overlap cannot double-turn or press fire")
	_tap(1, _free + SWIPE, false)
	await u.frames(2)
	var yaw: float = player.rotation.y
	var trim: Vector2 = Vector2.RIGHT * _pixel
	_drag(2, fire + trim, trim)
	var shift: float = intent.look.x
	u.data["handoff_radians"] = shift
	u.check(
			shift > 0.0 and shift < pad.look_sensitivity * _pixel * 0.43,
			"fresh trim after handoff"
	)
	await u.frames(2)
	u.check(is_equal_approx(yaw - player.rotation.y, shift), "handoff has no queued jump")
	u.check(
			not intent.sprint and intent.move.is_normalized() and not intent.fire and not intent.fire_pressed,
			"other thumb keeps moving"
	)
	_tap(2, fire + trim, false)
	for gate: String in ["cancel", "focus", "pause"]:
		_tap(1, _free, true)
		_tap(2, incoming, true)
		match gate:
			"cancel":
				_tap(2, incoming, false, true)
			"focus":
				pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
			"pause":
				game.pause()
				game.resume()
		_tap(1, _free, false)
		_swipe_at(2, incoming, 1)
		u.check(intent.look.is_zero_approx(), "old contact cannot return after " + gate)
		_tap(2, incoming, false)
	_tap(0, stick + push, false)
	await u.frames(2)


func _margins() -> void:
	var edge := Vector2(pad.size.x - 2, pad.size.y * 0.55)
	var bottom := Vector2(160, pad.size.y - 2)
	_tap(1, edge, true)
	_tap(0, bottom, true)
	_drag(1, _free, _free - edge)
	_drag(0, bottom + Vector2.UP * 130, Vector2.UP * 130)
	await u.frames(2)
	u.check(pad._look_index == -1 and pad._stick_index == -1, "system edge swipes stay unclaimed")
	u.check(intent.move.is_zero_approx() and not intent.sprint, "bottom edge does not start a run")
	_tap(1, _free, false)
	_tap(0, bottom, false)
	_tap(1, _free, true)
	_drag(1, edge, edge - _free)
	u.check(
			intent.look.x > 0.1 and not intent.fire,
			"an active pan can finish beyond the safe area"
	)
	_tap(1, edge, false, true)
	await u.frames(2)


func _scope_trim() -> void:
	_press(&"swap")
	await u.frames(20)
	var aim: Vector2 = _point(&"aim")
	_tap(1, aim, true)
	await u.frames(35)
	u.check(intent.aim and player.camera.aim_amount() == 1.0, "scope settled")
	var at: Vector3 = player.global_position + Vector3.FORWARD * 6.8
	var foe: Node3D = mission._spawn_enemy(at, &"xeno", &"gallery", false)
	foe.set_physics_process(false)
	await u.frames(3)
	# Leave the target just left of the reticle, within the assist cone.
	_face(foe.aim_point())
	player.rotation.y -= deg_to_rad(5.2)
	u.check(player.weapons.aim_query().get("enemy") == null, "start off target")
	var yaw: float = player.rotation.y
	var trim: Vector2 = Vector2.RIGHT * _pixel
	_tap(2, _free, true)
	_drag(2, _free + trim, trim)
	_tap(2, _free + trim, false)
	var expected: float = intent.look.x * player.weapons.current.aim_look_multiplier
	await u.frames(1)
	var turn: float = yaw - player.rotation.y
	u.data["zoom_trim_radians"] = turn
	u.check(turn > 0.0 and is_equal_approx(turn, expected), "scope respects a one-pixel correction")
	await u.frames(12)
	u.data["zoom_drift_radians"] = yaw - player.rotation.y - turn
	u.check(is_equal_approx(turn, yaw - player.rotation.y), "scope stays put after thumb lift")
	await u.screenshot("scope")
	_tap(1, aim, false)
	_tap(1, aim, true)
	await u.frames(3)
	u.check(player.rotation.y > yaw, "fresh scope hold can assist again")
	_tap(1, aim, false)
	foe.queue_free()
	await u.frames(2)
