extends Node3D
## FX-03 pooled surface impact: one-frame star flash, hard spark streaks and chunky debris.
## Oriented so local +Y follows the surface normal.

@onready var _sparks: CPUParticles3D = $Sparks
@onready var _debris: CPUParticles3D = $Debris
@onready var _flash: MeshInstance3D = $Flash

@export var spark_color: Color = Color(1.0, 0.86, 0.45)

var _flash_frame: int = -1
var _spark_base: int = 0
var _debris_base: int = 0


func _ready() -> void:
	top_level = true
	_spark_base = _sparks.amount
	_debris_base = _debris.amount
	_sparks.emitting = false
	_debris.emitting = false
	_flash.visible = false
	set_process(false)


func play(pos: Vector3, normal: Vector3, strength: float, melee: bool, melee_color: Color, debris_color: Color) -> void:
	var up := normal.normalized()
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	global_transform = Transform3D(Basis(x, up, z), pos + up * 0.01)
	_sparks.color = melee_color if melee else spark_color
	_set_amount(_sparks, _spark_base, clampf(strength, 0.2, 1.0))
	_sparks.restart()
	_sparks.emitting = true
	_debris.color = debris_color
	_set_amount(_debris, _debris_base, clampf(strength, 0.2, 1.0) * (0.5 if melee else 1.0))
	_debris.restart()
	_debris.emitting = true
	var s := 0.12 * lerpf(0.6, 1.0, strength)
	_flash.scale = Vector3(s, s, s)
	var m := _flash.material_override as ShaderMaterial
	m.set_shader_parameter(&"seed", randf())
	_flash.visible = true
	_flash_frame = Engine.get_frames_drawn()
	set_process(true)


func stop() -> void:
	_sparks.emitting = false
	_debris.emitting = false
	_flash.visible = false
	set_process(false)


func set_speed(value: float) -> void:
	_sparks.speed_scale = value
	_debris.speed_scale = value


func _process(_delta: float) -> void:
	if Engine.get_frames_drawn() - _flash_frame >= 1:
		_flash.visible = false
		set_process(false)


func _set_amount(p: CPUParticles3D, base: int, ratio: float) -> void:
	var n := maxi(1, int(round(base * ratio)))
	if p.amount != n:
		p.amount = n
