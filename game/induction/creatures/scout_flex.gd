extends "res://game/induction/creatures/shell_motion.gd"
## The hunter comb cocks to one side before the claw crosses the body.
## The spitter unfolds both gills and folds them back on the release.

@export var gills: bool = false


func _shape(pose: StringName, phase: float, near: float) -> Vector3:
	match pose:
		&"coil":
			_pressure = smoothstep(0.12, 0.89, phase)
			var gather: float = smoothstep(0.0, 0.57, phase)
			return Vector3(0.16 * gather, -0.21 * _pressure, -0.17 * gather)
		&"strike":
			var across: float = smoothstep(0.0, 0.85, phase)
			return Vector3(-0.12, 0.27, 0.18) * across
		&"draw_spit":
			_pressure = smoothstep(0.12, 0.97, phase)
			var unfold: float = smoothstep(0.0, 0.69, phase)
			return Vector3(0.36 * unfold, 0.0, -0.24 * _pressure)
		&"release":
			return Vector3(-0.18, 0.0, 0.29)
		&"recover":
			var settle: float = 1.0 - smoothstep(0.0, 0.82, phase)
			var held: Vector3 = Vector3(-0.12, 0.27, 0.18)
			if gills:
				held = Vector3(-0.18, 0.0, 0.29)
			return held * settle
		&"withdraw":
			return Vector3(0.09, 0.0, -0.18) * near
		&"gather", &"pursue":
			return Vector3(-0.12, 0.0, 0.12) * near
		&"spent", &"execution":
			return Vector3(-0.22 if gills else -0.14, 0.06, 0.23) * near
		&"watch":
			var breath: float = sin(phase * TAU)
			return Vector3(0.046 * breath, 0.02 * cos(phase * TAU), 0.03 * breath) * near
	return Vector3.ZERO
