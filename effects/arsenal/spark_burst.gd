extends CPUParticles3D
## Pooled one-shot spark burst (chain bite, plasma splash, grenade bounce). Presentation only.

func _ready() -> void:
	top_level = true
	one_shot = true
	emitting = false


func play(pos: Vector3, normal: Vector3, color: Color, strength: float) -> void:
	global_position = pos
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.RIGHT
	global_basis = Basis.looking_at(-n, up) * Basis(Vector3.RIGHT, deg_to_rad(90.0))
	color_ramp.set_color(0, color.lerp(Color.WHITE, 0.6))
	color_ramp.set_color(1, Color(color, 0.0))
	amount = maxi(4, int(round(20.0 * clampf(strength, 0.2, 2.0))))
	restart()
	emitting = true
