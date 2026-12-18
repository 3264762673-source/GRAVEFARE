class_name SquadFxOutline
extends Node3D
## Hero glow outline (SQ-FX-B, FX-SQ-05). A rim-shaded shell around one hero; it follows its
## owner, fades in on overclock and fades out when the burst ends. Freed when done or when the
## hero disappears.

@export var fade_in: float = 0.12
@export var fade_out: float = 0.5
## Vertical offset of the shell centre (hero feet are the node origin).
@export var center_y: float = 0.95

var active: bool = true
var _level: float = 0.0
var _t: float = 0.0
var _target: Node3D
var _energy: float = 2.0
var _mat: ShaderMaterial


func _ready() -> void:
	_mat = (get_node_or_null(^"Shell") as MeshInstance3D).material_override as ShaderMaterial


func play(hero: Node3D, color: Color, energy: float = 2.0) -> void:
	_target = hero
	_energy = energy
	active = true
	if _mat == null:
		_mat = (get_node_or_null(^"Shell") as MeshInstance3D).material_override as ShaderMaterial
	if _mat != null:
		_mat.set_shader_parameter(&"color", color)
		_mat.set_shader_parameter(&"energy", energy)
	position = Vector3(0.0, center_y, 0.0)
	visible = true
	set_process(true)


## Fade out and free.
func stop() -> void:
	active = false


func _process(delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		queue_free()
		return
	_t += delta
	var target_level: float = 1.0 if active else 0.0
	var rate: float = 1.0 / maxf(fade_in if active else fade_out, 0.02)
	_level = move_toward(_level, target_level, delta * rate)
	if _mat != null:
		_mat.set_shader_parameter(&"level", _level)
		_mat.set_shader_parameter(&"pulse", 0.5 + 0.5 * sin(_t * 6.0))
	if _level <= 0.0 and not active:
		queue_free()
