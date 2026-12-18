extends CPUParticles3D
## FX-03 pooled barrel smoke: a short world-space burst of dithered pixel puffs that drift up.
## Strength (0..1) scales density and opacity.

@export var base_color: Color = Color(0.62, 0.64, 0.7, 0.85)


func _ready() -> void:
	top_level = true
	emitting = false


func puff(muzzle: Transform3D, _follow: Node3D, strength: float, gain: float = 1.0) -> void:
	var s := clampf(strength, 0.0, 1.0)
	if s <= 0.01:
		return
	global_transform = Transform3D(muzzle.basis.orthonormalized(), muzzle.origin)
	var c := base_color
	c.a = base_color.a * lerpf(0.35, 1.0, s) * gain
	color = c
	scale_amount_min = lerpf(0.5, 0.8, s)
	scale_amount_max = lerpf(0.8, 1.4, s)
	restart()
	emitting = true
