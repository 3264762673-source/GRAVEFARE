class_name GoreBloodArc
extends MeshInstance3D
## Melee blood arc: a curved band revealed along the swing, then dissolved in pixel
## blocks (blood_arc.gdshader). Pooled by GoreFX; plays in game time.

## Seconds from first reveal to fully dissolved.
@export var duration: float = 0.45

var serial: int = 0
var _t: float = -1.0
var _held: bool = false
var _material: ShaderMaterial = null


func _ready() -> void:
	var base: ShaderMaterial = material_override as ShaderMaterial
	if base != null:
		_material = base.duplicate() as ShaderMaterial
		material_override = _material
	visible = false
	set_process(false)


func is_active() -> bool:
	return _t >= 0.0


## xform: arc centre (the attacker side) with -Z toward the hit point, already scaled.
func play(xform: Transform3D, sweep_sign: float, brightness: float, play_serial: int) -> void:
	serial = play_serial
	global_transform = xform
	_t = 0.0
	visible = true
	if _material != null:
		_material.set_shader_parameter(&"progress", 0.0)
		_material.set_shader_parameter(&"sweep", sweep_sign)
		_material.set_shader_parameter(&"brightness", brightness)
	set_process(true)


func kill() -> void:
	_t = -1.0
	visible = false
	set_process(false)


func set_held(value: bool) -> void:
	_held = value


func _process(delta: float) -> void:
	if _held:
		return
	_t += delta
	var k: float = _t / maxf(duration, 0.01)
	if _material != null:
		_material.set_shader_parameter(&"progress", minf(k, 1.0))
	if k >= 1.0:
		kill()
