class_name D54SurfaceImpact
extends Node3D
## D54-VFX surface impact at the real contact point (SurfaceImpact.tscn): a one-frame burst sprite,
## spark streaks and stone dust, all CPUParticles3D on effects/d54/textures/impact_fx.png. Local +Y
## follows the surface normal. Surface kinds change the mix: &"metal" (sparks, little dust),
## &"stone" (dust and chips, few sparks), &"flesh" (handled by GoreFX; not used here).

var serial: int = 0
var _base: Dictionary = {}
var _busy_until_msec: int = 0
var _light: float = 1.0

@onready var flash: CPUParticles3D = $Flash
@onready var sparks: CPUParticles3D = $Sparks
@onready var dust: CPUParticles3D = $Dust
@onready var _flash_color: Color = flash.color
@onready var _spark_color: Color = sparks.color


func _ready() -> void:
	top_level = true
	for p: CPUParticles3D in [flash, sparks, dust]:
		_base[p.name] = p.amount
		p.emitting = false
	visible = false


## strength 0..1 (pellet 0.3, bullet 1.0, melee 0.8); budget = EffectsDirector.budget_scale.
func play(pos: Vector3, normal: Vector3, kind: StringName, strength: float, budget: float,
		play_serial: int) -> void:
	if _light < 1.0:
		_set_light(1.0)
	serial = play_serial
	var up: Vector3 = normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var ref: Vector3 = Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x: Vector3 = ref.cross(up).normalized()
	var z: Vector3 = x.cross(up).normalized()
	global_transform = Transform3D(Basis(x, up, z), pos + up * 0.02)
	visible = true
	var s: float = clampf(strength, 0.2, 1.0)
	var keep: float = clampf(budget, 0.25, 1.0)
	var metal: bool = kind == &"metal"
	sparks.amount = maxi(2, int(round(float(_base["Sparks"]) * s * keep * (1.0 if metal else 0.45))))
	dust.amount = maxi(1, int(round(float(_base["Dust"]) * s * keep * (0.4 if metal else 1.0))))
	flash.scale_amount_min = 0.22 * lerpf(0.6, 1.0, s)
	flash.scale_amount_max = 0.3 * lerpf(0.6, 1.0, s)
	for p: CPUParticles3D in [flash, sparks, dust]:
		p.restart()
		p.emitting = true
	_busy_until_msec = Time.get_ticks_msec() + 1000


## Keep the dust cue when the two additive layers are reduced.
## The next play, including a return to campaign, restores authored values.
func limit_flash(value: float) -> void:
	if visible and value < _light:
		_set_light(clampf(value, 0.0, 1.0))


func _set_light(value: float) -> void:
	_light = value
	flash.color = Color(_flash_color, _flash_color.a * value)
	sparks.color = Color(_spark_color, _spark_color.a * value)
	flash.visible = value > 0.0
	sparks.visible = value > 0.0
	if value <= 0.0:
		flash.emitting = false
		sparks.emitting = false


func is_active() -> bool:
	return visible and Time.get_ticks_msec() < _busy_until_msec


func stop() -> void:
	for p: CPUParticles3D in [flash, sparks, dust]:
		p.emitting = false
	visible = false


func set_speed(value: float) -> void:
	for p: CPUParticles3D in [flash, sparks, dust]:
		p.speed_scale = value
