extends "res://game/induction/creatures/shell_motion.gd"
## The rib tips lift off the swelling sacs. A brute tucks both shoulders
## before a charge, opens them for a sweep and rolls them during the combo.


func _shape(pose: StringName, phase: float, near: float) -> Vector3:
	match pose:
		&"inflate":
			_pressure = phase
			# Echo the inherited heartbeat without adding another light.
			var pulse: float = sin(phase * phase * 40.0)
			return Vector3(0.20 + 0.04 * pulse, 0.0, 0.19) * phase
		&"brace":
			_pressure = smoothstep(0.18, 0.96, phase)
			return Vector3(-0.28, 0.0, -0.35) * smoothstep(0.0, 0.62, phase)
		&"rush":
			_pressure = 1.0
			return Vector3(-0.19, 0.0, -0.46)
		&"load_sweep":
			_pressure = smoothstep(0.12, 0.91, phase)
			return Vector3(0.33, 0.19, 0.13) * smoothstep(0.02, 0.69, phase)
		&"release":
			# The warning disappears at contact. Rebound with the arm, then settle.
			var t: float = _actor._state_time - _actor.windup_time
			return Vector3(0.07, -0.24, -0.13) * (1.0 - smoothstep(0.12, 0.48, t))
		&"combo":
			return _flurry()
		&"spent", &"execution":
			return Vector3(0.08, 0.11, -0.28) * near
		&"watch":
			return Vector3(0.044, 0.0, 0.031) * sin(phase * TAU) * near
	return Vector3.ZERO


func _flurry() -> Vector3:
	var brute: XenoBrute = _actor as XenoBrute
	var t: float = brute._state_time
	var result: Vector3 = Vector3.ZERO
	for i in 3:
		var beat: float = t - brute.combo_hit_time(i)
		var lift: float = smoothstep(-0.30, -0.10, beat) - smoothstep(-0.09, 0.0, beat)
		var contact: float = smoothstep(-0.09, 0.01, beat) - smoothstep(0.01, 0.24, beat)
		if i == 2:
			_pressure = lift if brute.telegraph_kind() != &"" else 0.0
			result += Vector3(0.18, 0.0, 0.20) * (lift - contact)
		else:
			result.y += (0.19 if i == 0 else -0.19) * (lift - contact)
	return result
