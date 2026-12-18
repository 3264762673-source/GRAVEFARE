extends "res://tests/induction/field_phone.gd"
## Run one real tap, then sample the same presentation scripts at controlled
## display intervals. No synthetic event, timer or frame consumes ammunition.

var _lens: Camera3D
var _hands: Node3D
var _light: Resource
var _heavy: Resource
var _samples: Array[Dictionary] = []


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"camera_strength", 1.0)
	_lens = player.camera
	_hands = player.view_model
	_light = player.weapons.current
	_heavy = game.induction_sniper
	u.check(_light.id == &"bolter" and _heavy.sniper_scope and _lens.field_mode, "field kit")
	var before: int = player.weapons.rounds()
	_press(&"fire")
	await u.frames(40)
	u.check(player.weapons.rounds() == before - 1, "one accepted tap")
	u.check(_hands._kick_pos.is_zero_approx() and _lens.rotation.is_zero_approx(), "tap settled")
	var angles: Vector2 = Vector2(player.rotation.y, player.pitch)
	for data: Resource in [_light, _heavy]:
		var reference: Vector3 = _stroke(data, 60)
		for rate: int in [15, 30, 120]:
			var match_point: Vector3 = _stroke(data, rate)
			u.check(match_point.distance_to(reference) < 0.00001, "200 ms pose at %d Hz" % rate)
	_rate_transition()
	_continuous()
	_quiet()
	u.check(Vector2(player.rotation.y, player.pitch).is_equal_approx(angles), "no input drift")
	u.check(player.weapons.rounds() == before - 1, "presentation leaves inventory alone")
	_boundary()
	u.data["samples"] = _samples
	print("SHOULDER ", JSON.stringify(_samples))
	game.open_main_menu()
	await u.frames(3)
	u.finish("SHOULDER_RETURN_RESULT")


func _fresh() -> void:
	_lens.reset_view()
	_hands.reset_pose()


func _report(data: Resource) -> void:
	var strength: Vector2 = Vector2(data.recoil_horizontal * 0.4, data.recoil_vertical)
	player.apply_weapon_camera_kick(strength, data)
	_hands.play_fire(data)
	_hands.add_recoil(strength, data)


func _sample(dt: float) -> Vector3:
	_lens._process(dt)
	_hands._process(dt)
	return Vector3(_hands._kick_pos.z, _hands._kick_rot.y, _lens.rotation.x)


func _stroke(data: Resource, hz: int) -> Vector3:
	_fresh()
	_lens.add_landing(1.0)
	_report(data)
	var peak: float = 0.0
	var lens_peak: float = 0.0
	var checkpoint: Vector3
	var prior: float = INF
	var return_jump: float = 0.0
	var opening: float = 0.0
	for i: int in hz:
		var pose: Vector3 = _sample(1.0 / hz)
		if i == 0:
			opening = pose.x
		if (i + 1) * 5 == hz:
			checkpoint = Vector3(pose.x, pose.y, _lens.position.y)
		if float(i) / hz >= 0.1:
			return_jump = maxf(return_jump, pose.x - prior)
		prior = pose.x
		peak = maxf(peak, pose.x)
		lens_peak = maxf(lens_peak, rad_to_deg(_lens.rotation.length()))
	var heavy: bool = data == _heavy
	u.check(opening > (0.015 if heavy else 0.004), "first frame carries weight")
	u.check(peak < (0.04 if heavy else 0.012), "bounded parent travel")
	u.check(absf(lens_peak - (0.45 if heavy else 0.15)) < 0.0001, "one original peak")
	u.check(return_jump < 0.00001, "no second shoulder throw")
	u.check(_hands._kick_pos == Vector3.ZERO and _hands._kick_rot == Vector2.ZERO, "fully docked")
	u.check(_lens.rotation.is_zero_approx() and _lens.position.is_zero_approx(), "no optical tail")
	_samples.append({"id": data.id, "hz": hz, "first_mm": opening * 1000.0,
			"peak_mm": peak * 1000.0, "lens_deg": lens_peak, "at_200ms": str(checkpoint)})
	return checkpoint


func _rate_transition() -> void:
	_fresh()
	var dt: float = 1.0 / 60.0
	_report(_light)
	var first: Vector3 = _sample(dt)
	var second: Vector3 = _sample(dt)
	var third: Vector3 = _sample(dt)
	var prior: float = Engine.time_scale
	_fresh()
	_report(_light)
	Engine.time_scale = 0.25
	var entering: Vector3 = _sample(dt)
	var inside: Vector3 = _sample(dt * 0.25)
	Engine.time_scale = prior
	var leaving: Vector3 = _sample(dt * 0.25)
	u.check(first.is_equal_approx(entering) and second.is_equal_approx(inside), "same onset across stop")
	u.check(third.is_equal_approx(leaving), "same release across speed change")
	_fresh()
	_report(_light)
	u.check(_sample(0.24).x > 0.004, "one visible pose on hitch")
	u.check(_sample(dt).x < 0.0002 and _lens.rotation.is_zero_approx(), "hitch debt paid next draw")


func _continuous() -> void:
	_fresh()
	var fast: Resource = load("res://game/v2/weapons/heavy_minigun.tres")
	var peak: float = 0.0
	var angle: float = 0.0
	for i: int in 24:
		_report(fast)
		for half: int in 2:
			peak = maxf(peak, _sample(0.02).x)
			angle = maxf(angle, rad_to_deg(_lens.rotation.length()))
	u.check(_lens.field_pulse.bursts == 12 and _lens.field_pulse.merged == 12, "80 ms grouping")
	u.check(peak > 0.004 and peak < 0.013 and angle <= 0.4501, "bounded held burst")
	# The pulse presents the opening sample of each draw. Keep the same
	# 50 Hz display cadence through release and measure its actual tail.
	var released: float = -1.0
	for frame: int in 15:
		_sample(0.02)
		if released < 0.0 and _hands._kick_pos == Vector3.ZERO and _lens.rotation.is_zero_approx():
			released = 0.02 * (frame + 1)
	u.check(released > 0.0 and released <= 0.24, "held release")
	u.check(_hands._kick_rot == Vector2.ZERO and _lens.rotation.is_zero_approx(), "stays released")
	u.data["held"] = {"peak_mm": peak * 1000.0, "lens_deg": angle}
	u.data["held"]["release_seconds"] = released


func _quiet() -> void:
	_fresh()
	var hip: float = _lens.fov
	_lens.set_sprint(true)
	_sample(0.5)
	_lens.add_landing(1.5)
	_lens.add_landing(1.5)
	_report(_heavy)
	_lens.field_pulse.request(Vector2(0.2, -1.0), 0.6, 0.17)
	_sample(0.02)
	u.check(_lens.fov > hip and _lens.position.y >= -0.0951, "sprint and landing room")
	u.check(absf(rad_to_deg(_lens.rotation.length()) - 0.6) < 0.0001, "strongest wins while sprinting")
	game.settings.set_value(&"camera_strength", 0.25)
	_sample(0.01)
	u.check(rad_to_deg(_lens.rotation.length()) <= 0.1501 and absf(_lens.position.y) <= 0.024,
			"reduced strength attenuates in-flight motion")
	game.settings.set_value(&"camera_strength", 0.0)
	u.check(_lens.rotation.is_zero_approx() and _lens.position.is_zero_approx() and is_equal_approx(_lens.fov, hip),
			"zero slider takes effect without waiting a draw")
	_report(_heavy)
	_lens.add_landing(1.0)
	_sample(0.02)
	u.check(_hands._kick_pos.z > 0.01 and _lens.rotation.is_zero_approx(), "quiet keeps tactile hands")
	_lens.set_sprint(false)
	_lens.set_aim(true, _heavy.aim_fov_degrees, _heavy.aim_time)
	_sample(_heavy.aim_time + 0.01)
	u.check(_lens.aim_amount() > 0.999 and _lens.fov < hip * 0.8, "quiet keeps focus control")
	game.settings.set_value(&"camera_strength", 1.0)
	_sample(0.01)
	u.check(_lens.rotation.is_zero_approx() and _lens.position.is_zero_approx(), "no delayed jolt")


func _boundary() -> void:
	_fresh()
	var arms: Node = _hands.hands.get_node("Model/Skeleton3D/Performance")
	_report(_light)
	_sample(0.02)
	player.weapons._equip(_heavy, false)
	u.check(_hands._kick_pos == Vector3.ZERO and _hands._slide_t == 1.0, "clean weapon handoff")
	_report(_heavy)
	arms._shot(_heavy.id, Transform3D.IDENTITY)
	u.check(arms._fire > 0.0 and arms._report_live, "heavy action reaches the field rig")
	_hands.play_reload(1.5, false, _heavy)
	_sample(0.025)
	var reload_at: float = _hands._reload_t
	mission.staging.emit(true)
	u.check(paused and _lens.rotation.is_zero_approx() and _hands._kick_pos == Vector3.ZERO,
			"film takes a clean view")
	u.check(not arms._report_live and arms._fire == 0.0 and arms._report_age == 0.0,
			"no residual action on the entering rig")
	_lens.field_pulse.request(Vector2.DOWN, 0.55, 0.21)
	arms._shot(_light.id, Transform3D.IDENTITY)
	mission.staging.emit(false)
	u.check(arms._fire == 0.0 and not arms._report_live and arms._squeeze == 0.0,
			"discard hand events queued while another camera was in control")
	u.check(not paused and is_equal_approx(_hands._reload_t, reload_at), "reload clock preserved")
	_sample(0.02)
	u.check(_lens.rotation.is_zero_approx() and _hands._kick_rot == Vector2.ZERO, "no spill from film")
	_hands.stop_reload()
	_report(_heavy)
	arms._shot(_heavy.id, Transform3D.IDENTITY)
	_sample(0.025)
	player.invulnerable = false
	player.take_damage(5000.0, player.global_position + Vector3.LEFT, &"test")
	u.check(not player.alive and _lens.rotation.is_zero_approx() and _hands._kick_pos == Vector3.ZERO,
			"death clears the stroke on contact")
	u.check(not arms._report_live and arms._fire == 0.0, "death clears the rig on contact")
	_lens.field_pulse.request(Vector2.UP, 0.55, 0.21)
	_sample(0.02)
	u.check(_lens.rotation.is_zero_approx() and _lens.position.is_zero_approx(), "late event after death")
