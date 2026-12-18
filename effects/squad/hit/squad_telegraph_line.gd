class_name SquadTelegraphLine
extends Node3D
## Aim line for directional attacks (SQ-FX-A, FX-SQ-03). A flat ground strip along the enemy's
## telegraph direction; a dithered band sweeps outward over `duration`.

signal expired(line: SquadTelegraphLine)

@onready var _mesh: MeshInstance3D = $Quad

var length_m: float = 12.0
var duration: float = 1.0
var _t: float = 0.0
var _fading: bool = false
var _fade: float = 0.0
var _material: ShaderMaterial


func _ready() -> void:
	if _mesh.material_override is ShaderMaterial:
		_material = (_mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		_mesh.material_override = _material
	visible = false
	set_process(false)


## `origin` is the enemy's ground position; `dir` the telegraph direction (world). The strip starts
## at the enemy and runs along `dir`; `length_m` is how far it reaches.
func show_line(origin: Vector3, dir: Vector3, length_in: float, width: float, dur: float,
		color: Color) -> void:
	length_m = maxf(length_in, 0.5)
	duration = maxf(dur, 0.05)
	_t = 0.0
	_fading = false
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z)
	if flat.length() < 0.0001:
		flat = Vector3.FORWARD
	flat = flat.normalized()
	# The quad's local +X is the sweep direction; rotate so +X points along `flat`.
	var yaw: float = atan2(-flat.z, flat.x)
	global_position = origin + Vector3.UP * 0.04 + flat * (length_m * 0.5)
	global_rotation = Vector3(0.0, yaw, 0.0)
	_mesh.scale = Vector3(length_m, maxf(width, 0.1), 1.0)
	if _material != null:
		_material.set_shader_parameter(&"color", color)
		_material.set_shader_parameter(&"progress", 0.0)
		_material.set_shader_parameter(&"alpha", 0.75)
	visible = true
	set_process(true)


func kill() -> void:
	set_process(false)
	visible = false
	expired.emit(self)
	queue_free()


func _process(delta: float) -> void:
	_t += delta
	if not _fading and _t >= duration:
		_fading = true
		_fade = 0.0
	var progress: float = clampf(_t / duration, 0.0, 1.0)
	if _material != null:
		_material.set_shader_parameter(&"progress", progress)
		if _fading:
			_fade += delta / 0.18
			_material.set_shader_parameter(&"alpha", maxf(0.0, 0.75 * (1.0 - _fade)))
	if _fading and _fade >= 1.0:
		kill()
