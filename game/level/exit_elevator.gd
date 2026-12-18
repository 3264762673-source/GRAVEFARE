class_name ExitElevator
extends Node3D
## Exit elevator (design.md 胜利): the doors slide open as the player approaches and the inner
## trigger ends the level exactly once per run. `MarkerAnchor` is the target-marker point.

signal reached()

@export var trigger_door_distance: float = 3.4
@export var open_distance: float = 0.68
@export var open_speed: float = 2.4

var doors_open: bool = false
## 0 = closed, 1 = fully open (checks and diagnostics).
var door_openness: float = 0.0

var _done: bool = false
var _door_l: Node3D
var _door_r: Node3D
var _door_l_closed: Vector3
var _door_r_closed: Vector3
var _trigger: Area3D
var _marker: Node3D


func _ready() -> void:
	add_to_group(&"exit")
	_face_open_side()
	_door_l = get_node_or_null("Model/Model/DoorL") as Node3D
	_door_r = get_node_or_null("Model/Model/DoorR") as Node3D
	if _door_l != null:
		_door_l_closed = _door_l.position
	if _door_r != null:
		_door_r_closed = _door_r.position
	# The door leaves are children of the mesh pivots the script slides. Godot's default
	# AnimatableBody3D sync keeps a body's world transform pinned to the physics server, which
	# cancels that parent motion and leaves the collision stuck in the doorway; the leaf itself
	# is still animated by this script, so the automatic sync is not wanted here.
	for body in find_children("*", "AnimatableBody3D", true, false):
		(body as AnimatableBody3D).sync_to_physics = false
	_trigger = get_node_or_null("Model/ExitTrigger") as Area3D
	if _trigger != null:
		_trigger.collision_layer = 0
		_trigger.collision_mask = 2
		_trigger.monitorable = false
		_trigger.body_entered.connect(_on_body_entered)
	_marker = get_node_or_null("Model/MarkerAnchor") as Node3D


## Bracketed levels were generated for the old placeholder, whose front was +Z. The delivered
## elevator opens along -Z, so turn it around when its front faces a wall and its back does not.
## Keep this at runtime so baked level scenes stay editable and the correction follows the map.
func _face_open_side() -> void:
	# Generated maps place actors below Generated/Actors, not directly below GameLevel.
	# Walk up to the owning level so the orientation correction also runs in baked scenes.
	var level: GameLevel = null
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is GameLevel:
			level = ancestor as GameLevel
			break
		ancestor = ancestor.get_parent()
	if level == null:
		return
	var cell := level.cell_of(global_position)
	var front := Vector2i(roundi(-global_basis.z.x), roundi(-global_basis.z.z))
	if front == Vector2i.ZERO or _open_cell(level, cell + front):
		return
	if _open_cell(level, cell - front):
		rotate_y(PI)


func _open_cell(level: GameLevel, cell: Vector2i) -> bool:
	return not "#=WDRBS".contains(level.map_char(cell))


func aim_point() -> Vector3:
	if _marker != null:
		return _marker.global_position
	return global_position + Vector3(0, 1.6, 0)


func is_open() -> bool:
	return doors_open


func _physics_process(delta: float) -> void:
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	var near := false
	if player != null:
		var door_center := global_position + global_basis * Vector3(0, 1.3, -1.33)
		near = player.global_position.distance_to(door_center) <= trigger_door_distance
	doors_open = near
	var target := 1.0 if near else 0.0
	door_openness = move_toward(door_openness, target, delta * open_speed)
	var eased := door_openness * door_openness * (3.0 - 2.0 * door_openness)
	if _door_l != null:
		_door_l.position = _door_l_closed + Vector3(-open_distance * eased, 0, 0)
	if _door_r != null:
		_door_r.position = _door_r_closed + Vector3(open_distance * eased, 0, 0)
	# A body can already be overlapping when a scene finishes loading, or a physics signal can
	# be missed during a large fall. Polling the real trigger keeps entry deterministic; the
	# one-shot guard still makes the level-completion event fire exactly once.
	if not _done and _trigger != null:
		for body in _trigger.get_overlapping_bodies():
			_try_reach_body(body)


func _on_body_entered(body: Node) -> void:
	_try_reach_body(body)


func _try_reach_body(body: Node) -> void:
	if _done or not body is FpsPlayer or not (body as FpsPlayer).alive:
		return
	_done = true
	reached.emit()
