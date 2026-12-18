extends Node3D
## Slow tumble and bob for background data cubes (presentation only; no gameplay state).

@export var spin_speed: float = 0.25
@export var bob_height: float = 0.8
@export var bob_speed: float = 0.5

var _base_y: PackedFloat32Array
var _time: float = 0.0


func _ready() -> void:
	_base_y.resize(get_child_count())
	for i in get_child_count():
		_base_y[i] = (get_child(i) as Node3D).position.y


func _process(delta: float) -> void:
	_time += delta
	for i in mini(get_child_count(), _base_y.size()):
		var cube: Node3D = get_child(i) as Node3D
		cube.rotate_y(spin_speed * delta * (1.0 + float(i % 3) * 0.3))
		cube.position.y = _base_y[i] + sin(_time * bob_speed + float(i)) * bob_height
