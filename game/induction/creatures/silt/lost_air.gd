extends Node
## The existing rigid body carries the flight, and the original death clip
## carries the collapse. Only pressure trapped in the valves is simulated here.

@export var shell: MeshInstance3D
@export var scales: MeshInstance3D
@export var insignia: MeshInstance3D
@export_range(0.0, 2.0, 0.01) var landing_seconds: float = 0.0
@export_range(0.05, 0.5, 0.01) var fold: float = 0.25

var _time: float = 0.0
var _landing: float = -1.0
var _plates: Array[ShaderMaterial]
@onready var _body: RigidBody3D = get_parent()
@onready var _film: AnimationPlayer = $"../Model/AnimationPlayer"
@onready var _lamp: ShaderMaterial = $"../Model/PressureMask/Valve".material_override


func _ready() -> void:
	_plates.append(shell.material_override as ShaderMaterial)
	if scales != null:
		_plates.append(scales.material_override as ShaderMaterial)
	if insignia != null:
		_plates.append(insignia.material_override as ShaderMaterial)
	_sample()


func _process(delta: float) -> void:
	_time += delta
	if _landing < 0.0:
		if landing_seconds > 0.0:
			if (
					_film.current_animation == &"death"
					and _film.current_animation_position >= landing_seconds
			):
				_landing = _time
		elif absf(_body.global_basis.y.y) < 0.37 or _body.sleeping:
			# The runner has no baked fall. It turns with the rigid body.
			_landing = _time
		if _time >= 2.3:
			# An airborne body can leave the level without touching down.
			_landing = _time - 0.61
	_sample()
	if _landing >= 0.0 and _time - _landing > 0.60:
		set_process(false)


func _sample() -> void:
	var spent: float = smoothstep(0.02, 0.37, _time)
	var shake: float = 0.0
	if _landing >= 0.0:
		var age: float = _time - _landing
		shake = exp(-8.7 * age) * sin(32.0 * age) * (1.0 - smoothstep(0.37, 0.57, age))
	var side: float = clampf(_body.global_basis.x.y, -1.0, 1.0)
	var hinge: Vector4
	hinge.x = -fold * spent + 0.21 * shake
	hinge.y = 0.088 * side * spent
	hinge.z = -0.17 * spent - 0.18 * shake
	for skin: ShaderMaterial in _plates:
		skin.set_shader_parameter(&"hinge", hinge)
	var lamp: float = 1.0 - smoothstep(0.0, 0.26, _time)
	_lamp.set_shader_parameter(&"bellows", Vector4(0.0, 0.14 * shake - 0.079 * spent, 0.0, lamp))
