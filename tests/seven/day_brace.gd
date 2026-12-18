extends "res://tests/seven/weight.gd"
## Use confirmed damage on the field rig. Compare the translated shoulder
## against the authored pose before each manual skeleton update.

var _rest_position: Vector3
var _travel: Vector3


func _run() -> void:
	var stage: Node3D = await _enter_weight_rig()
	_feedback.field_mode = true
	_camera.field_mode = true
	_camera.make_current()
	_player.invulnerable = false
	_u.check(_system.current.id == &"bolter", "begin in the first ranged pose")
	_player.set_armor_capacity(100.0)
	_damage(5.0)
	await _tick()
	_u.check(_player.armor > 0.0 and _motion._fracture_age < 0.0, "absorbed hit")
	await _advance(0.35)
	await _trace()
	await _interruptions()
	_u.data["step_s"] = _dt
	_u.data["frames"] = _count
	_motion.modification_processed.disconnect(_observe)
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish("DAY_BRACE_RESULT")


func _damage(loss: float) -> void:
	_player.take_damage(loss, _player.global_position - Vector3.RIGHT, &"study")


func _break_plate() -> void:
	_player.add_armor(_player.max_armor)
	_damage(_player.armor)
	_u.check(_player.shell_broken and _player.health_loss == 0.0, "only the plate broke")


func _observe() -> void:
	super()
	var shift: Vector3 = _rig.get_bone_pose_position(_motion._right) - _rest_position
	var to_rig: Transform3D = _motion._reference_to_rig()
	_travel = to_rig.basis.inverse() * shift


func _trace() -> void:
	_break_plate()
	_u.check(_motion._fracture_age == 0.0, "receipt starts the recovery")
	var peak: float = 0.0
	var peak_at: float = 0.0
	var crossing: float = 0.0
	var retired: float = -1.0
	var second_hit: bool = false
	for index: int in ceili(1.05 / _dt):
		var at: float = (index + 1) * _dt
		if not second_hit and at >= 0.23:
			var age: float = _motion._fracture_age
			_damage(3.0)
			_u.check(
					not _player.shell_broken and _motion._fracture_age == age,
					"no replay on health loss"
			)
			second_hit = true
		_rest_position = _rig.get_bone_pose_position(_motion._right)
		await _tick()
		var down: float = -_travel.y
		if down > peak:
			peak = down
			peak_at = at
		if at + 0.00001 >= 0.6 and crossing == 0.0:
			crossing = down
		_u.check(down >= -0.0001 and down <= _motion.fracture_drop + 0.0001, "bounded movement")
		_u.check(
				_travel.x >= -0.0001 and _travel.x <= 0.030 and absf(_travel.z) < 0.009,
				"bounded lateral and rear travel"
		)
		if _motion._fracture_age < 0.0:
			if retired < 0.0:
				retired = at
			_u.check(_travel.length() < 0.0001, "authored grip restored")
	_u.check(peak > 0.057 and peak_at >= 0.09 and peak_at <= 0.15, "peak grip drop")
	_u.check(crossing > 0.042 and crossing < 0.051, "sight line through step")
	_u.check(retired >= 0.839 and retired <= 0.841 + _dt, "settled by first sample after 840 ms")
	_u.data["trace"] = { "peak": peak, "at": peak_at, "crossing": crossing, "retired": retired }


func _interruptions() -> void:
	_settings.impact_detail = false
	_break_plate()
	await _tick()
	_u.check(_motion._fracture_age < 0.0, "no detail")
	_settings.impact_detail = true
	await _tick()
	_u.check(_motion._fracture_age < 0.0, "reenabling does not replay")

	_break_plate()
	await _tick()
	_settings.impact_detail = false
	await _tick()
	_u.check(_motion._fracture_age < 0.0, "drop the pose when detail is disabled")
	_settings.impact_detail = true

	_break_plate()
	await _tick()
	paused = true
	_u.check(_motion._fracture_age < 0.0, "pause releases the pose")
	paused = false
	await _tick()
	_u.check(_motion._fracture_age < 0.0, "no stale reaction on resume")

	_break_plate()
	await _tick()
	_motion.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_u.check(_motion._fracture_age < 0.0, "focus loss clears the reaction")

	_break_plate()
	await _tick()
	_motion.set_relay_lift(0.45)
	await _tick()
	_motion.set_relay_lift(0.0)
	_u.check(_motion._fracture_age < 0.0, "no second wrist on relay preview")

	await _rest()
	_break_plate()
	await _advance(0.13)
	var before: int = _system.rounds()
	_system._try_fire()
	await _tick()
	_u.check(_system.rounds() == before - 1 and _motion.action == &"burst", "one immediate report")
	_u.check(_motion._fracture_age < 0.0, "report takes the grip")
	await _rest()
	_u.check(_motion._fracture_age < 0.0, "no return of the earlier brace")

	_break_plate()
	await _tick()
	_u.check(_system.select_weapon_id(&"rail"), "switch accepted")
	_u.check(_motion._fracture_age < 0.0, "switch clears before first draw")
	await _rest()
	_player.intent.aim = true
	_camera.aim_blend = 1.0
	_break_plate()
	await _tick()
	_u.check(_motion.action == &"focus" and _motion._fracture_age < 0.0, "scope keeps its view")
	_player.intent.clear()
	_camera.aim_blend = 0.0
	_u.check(_system.select_weapon_id(&"chainsword"), "select melee")
	await _rest()
	_break_plate()
	await _tick()
	_u.check(_motion._fracture_age < 0.0, "preserve blade grip")
	_u.check(_system.select_weapon_id(&"bolter"), "restore the ranged pose")
	await _rest()
	_break_plate()
	await _tick()
	_u.check(_motion._fracture_age > 0.0, "new receipt after switch")
	_damage(_player.health)
	await _tick()
	_u.check(not _player.alive and _motion._fracture_age < 0.0, "no brace on death")
