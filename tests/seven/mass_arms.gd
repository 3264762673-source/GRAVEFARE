extends "res://tests/seven/weight.gd"
## Exercise the shared first-person rig with one held input and one unscoped
## press. The equipment clock runs at 60 Hz independently of pose sampling.

var _bends: Vector2
var _rest_l: Quaternion
var _rest_r: Quaternion
var _capture_rest: bool
var _receipts: Array[int] = []
var _physics_tick: int


func _run() -> void:
	var stage: Node3D = await _enter_weight_rig()
	_events.weapon_fired.connect(_receipt)
	_u.data["traces"] = {}
	_u.data["display_hz"] = roundi(1.0 / _dt)
	for id: StringName in [&"bolter", &"rail"]:
		if _system.current.id != id:
			await _draw(id)
		await _sample_action(id, false)
		await _sample_action(id, true)
	await _scope()
	_u.check(_bends.length() < 0.12, "no carry after sighting")
	_u.check(_feedback.time_effects_applied == 0, "no added stop")
	_u.check(is_equal_approx(Engine.time_scale, 1.0), "simulation rate unchanged")
	_motion.modification_processed.disconnect(_observe)
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish("MASS_ARMS_RESULT")


func _receipt(_id: StringName, _where: Transform3D) -> void:
	_receipts.append(_physics_tick)


func _observe() -> void:
	super._observe()
	var right: Quaternion = _rig.get_bone_pose_rotation(_motion._right_wrist)
	var left: Quaternion = _rig.get_bone_pose_rotation(_motion._wrist)
	if _capture_rest:
		_capture_rest = false
		_rest_r = right
		_rest_l = left
	_bends = Vector2(rad_to_deg(_rest_r.angle_to(right)), rad_to_deg(_rest_l.angle_to(left)))
	if _motion._optical and _motion.action == &"precision":
		_u.check(_bends.length() < 0.12, "no additional elbow bend in the scope")


func _sample_action(id: StringName, detail: bool) -> void:
	_settings.impact_detail = detail
	_player.intent.clear()
	_view.reset_pose()
	_system._cooldown = 0.0
	_system._rng.seed = 19
	_system._sway_phase = 0.0
	await _rest()
	# Capture the actual clip-relative wrist transforms before applying input.
	_capture_rest = true
	await _tick()
	var origin: Vector3 = _hand.origin
	var spacing: float = ((_hand.origin - _left_hand.origin) * _view.scale).length()
	var aim: Vector3 = _player.forward_dir()
	var count: int = 3 if id == &"bolter" else 1
	var initial: int = _system.rounds()
	var label: String = String(id) + ("_full" if detail else "_reduced")
	var samples: Array[Array] = []
	var nearest: float = INF
	var spread: float = 0.0
	var maximum: Vector2 = Vector2.ZERO
	var peaks: Vector2 = Vector2.ZERO
	var strokes: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	var path: Vector3 = Vector3.ZERO
	_receipts.clear()
	_physics_tick = 0
	for frame: int in ceili(0.88 / _dt):
		while _physics_tick <= frame * _dt * 60.0 + 0.0001:
			_player.intent.fire = _receipts.size() < count
			_player.intent.fire_pressed = _physics_tick == 0
			_system._physics_process(1.0 / 60.0)
			_physics_tick += 1
		var t: float = (frame + 1) * _dt
		var shot: String = ""
		if detail and DisplayServer.get_name() != "headless":
			for beat: float in [0.033, 0.066, 0.10, 0.134, 0.183, 0.25, 0.333, 0.466]:
				if t >= beat and t - _dt < beat:
					shot = "%s_%03d" % [label, roundi(1000.0 * t)]
		await _tick(shot)
		var offset: Vector3 = (_hand.origin - origin) * _view.scale * 1000.0
		path = path.max(offset.abs())
		nearest = minf(nearest, minf(_project(_hand.origin).length(), _project(_left_hand.origin).length()))
		var span: float = ((_hand.origin - _left_hand.origin) * _view.scale).length()
		spread = maxf(spread, absf(span - spacing))
		var index: int = _receipts.size() - 1
		if index >= 0 and index < count:
			strokes[index] = strokes[index].max(offset.abs())
		if index == 0:
			if _bends.x > maximum.x:
				peaks.x = t
			if _bends.y > maximum.y:
				peaks.y = t
		maximum = maximum.max(_bends)
		samples.append([t, _receipts.size(), offset.x, offset.y, offset.z, _bends.x, _bends.y])
		_u.check(_player.forward_dir().is_equal_approx(aim), "aim stays fixed")
		_u.check(_camera.field_pulse.step(_dt, 0.0).is_zero_approx(), "camera stays quiet")
	_u.check(_receipts.size() == count and initial - _system.rounds() == count, "paid reports")
	_u.check(nearest > 0.09, "both palms stay clear")
	_u.check(spread < (0.012 if detail else 0.030), "hands stay together")
	_u.check(_motion.action == &"ready" and _bends.length() < 0.12, "full recovery")
	if not detail:
		_u.check(maximum.length() < 0.12, "reduced motion keeps authored wrist angles")
	elif not OS.get_cmdline_user_args().has("baseline"):
		_u.check(maximum.x > 0.8 and maximum.y > 1.5, "both forearms accept the load")
		_u.check(maximum.x < 7.0 and maximum.y < 9.0, "bounded joint bends")
		_u.check(_receipts == _u.data.traces[String(id) + "_reduced"].ticks, "same event timing")
		if _dt <= 1.0 / 24.0:
			_u.check(peaks.x > 0.0 and peaks.y > peaks.x, "support elbow catches after the leading arm")
			_u.check(peaks.y - peaks.x < 0.09, "weight transfer stays on the same beat")
		if count == 3:
			_u.check(strokes[0].z > strokes[1].z + 1.0, "opening stroke has the deepest travel")
			_u.check(strokes[2].x > strokes[1].x + 1.0, "alternating lateral transfer")
			_u.check(absf(strokes[1].z - strokes[2].z) < 1.0, "no stacking on later reports")
	_u.data.traces[label] = {
		"ticks": _receipts.duplicate(), "gap": nearest, "spacing_change_m": spread,
		"travel_mm": [path.x, path.y, path.z], "bend_deg": [maximum.x, maximum.y],
		"first_bend_s": [peaks.x, peaks.y],
		"rows": samples,
	}
	print("ARM_PATH ", label, " accepted=", _receipts, " travel_mm=", path, " bends_deg=", maximum)
