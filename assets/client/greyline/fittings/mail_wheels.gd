extends MultiMeshInstance3D
## One instanced wheel face per existing iron wheel. Distance along the rail
## fixes the roll angle even after braking, a teleport or a checkpoint load.

@export_node_path("AnimatableBody3D") var cart_path: NodePath
@export_range(0.05, 2.0, 0.005, "suffix:m") var radius: float = 0.42

var _axles: Array[Transform3D] = []
var _last_distance: float = INF
@onready var _cart: Node = get_node_or_null(cart_path)


func _ready() -> void:
	if not _cart is AnimatableBody3D:
		set_physics_process(false)
		return
	for i in multimesh.instance_count:
		_axles.append(multimesh.get_instance_transform(i))
	_roll()


func _physics_process(_delta: float) -> void:
	_roll()


func _roll() -> void:
	var distance: float = _cart.progress_m
	if distance == _last_distance or not is_visible_in_tree():
		return
	_last_distance = distance
	# The carriage travels along -Z. A uniform rotation about its -X axis
	# moves both contact patches opposite to that direction.
	var rotation_x := Basis(Vector3.RIGHT, -distance / radius)
	for i in _axles.size():
		var pivot: Transform3D = _axles[i]
		multimesh.set_instance_transform(i, Transform3D(rotation_x * pivot.basis, pivot.origin))
