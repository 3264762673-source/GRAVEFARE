extends Node
## Camera see-through for large enemies (D36-READ item 4, PT-D36 shot r7_adv-4: the spring arm only
## collides with layer 1, so the camera slides into a Colossus / Trending Beast on layer 4 and the
## whole screen turns into one purple surface). Each frame a sphere of `clearance` metres around the
## camera is tested against the enemy layer; every large or boss SquadEnemy it touches (camera inside
## the body or closer than `clearance` to its surface) fades its toon meshes to `fade_amount` through
## the `camera_fade` instance parameter (SquadToonFx); it fades back once the camera is clear.
## Enemy collision and the spring arm's layers are untouched. Presentation only.

@export var enabled: bool = true
## Camera3D whose position is tested. Empty: the viewport's current camera.
@export var camera_path: NodePath
## Metres from the body surface at which the fade starts.
@export var clearance: float = 0.5
## Physics layers of enemy bodies (layer 3 = value 4).
@export_flags_3d_physics var enemy_mask: int = 4
## Dither share dropped while faded (0..1).
@export var fade_amount: float = 0.72
## Fade speed (amount per second) in and out.
@export var fade_speed: float = 6.0

## Enemy instance id -> {"node": Node3D, "value": float}.
var _faded: Dictionary = {}
var _shape: SphereShape3D = SphereShape3D.new()


func _ready() -> void:
	process_priority = 100


## Current fade of an enemy (0 when it is not faded), for checks.
func fade_of(enemy: Node) -> float:
	if enemy == null:
		return 0.0
	var entry: Dictionary = _faded.get(enemy.get_instance_id(), {})
	return float(entry.get("value", 0.0))


func _process(delta: float) -> void:
	var wanted: Dictionary = {}
	var cam: Camera3D = _camera()
	if enabled and cam != null and cam.is_inside_tree():
		for enemy in _touching(cam):
			wanted[enemy.get_instance_id()] = enemy
	for id in wanted.keys():
		if not _faded.has(id):
			_faded[id] = { "node": wanted[id], "value": 0.0 }
	var step: float = fade_speed * delta
	for id in _faded.keys():
		var entry: Dictionary = _faded[id]
		var node: Node3D = entry["node"] as Node3D
		if node == null or not is_instance_valid(node):
			_faded.erase(id)
			continue
		var goal: float = fade_amount if wanted.has(id) else 0.0
		var value: float = move_toward(float(entry["value"]), goal, step)
		if value != float(entry["value"]):
			entry["value"] = value
			SquadToonFx.set_param(node, SquadToonFx.PARAM_CAMERA_FADE, value)
		if value <= 0.0 and not wanted.has(id):
			_faded.erase(id)


func _touching(cam: Camera3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	_shape.radius = clearance
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _shape
	query.transform = Transform3D(Basis.IDENTITY, cam.global_position)
	query.collision_mask = enemy_mask
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hits: Array[Dictionary] = cam.get_world_3d().direct_space_state.intersect_shape(query, 16)
	for hit in hits:
		var body: Node3D = hit.get("collider") as Node3D
		if body == null or not body.is_in_group(&"squad_enemy") or out.has(body):
			continue
		var size_class: StringName = StringName(str(body.get(&"size_class")))
		if size_class == &"large" or size_class == &"boss":
			out.append(body)
	return out


func _camera() -> Camera3D:
	if not camera_path.is_empty():
		var node: Camera3D = get_node_or_null(camera_path) as Camera3D
		if node != null:
			return node
	return get_viewport().get_camera_3d()
