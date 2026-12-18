class_name SecretWall
extends Node3D
## Push-wall secret occupying one map cell. Looks like a normal wall from both sides (two secret
## wall faces). On interact both faces slide along the wall line into a solid neighbour cell,
## leaving the cell open permanently. Counts as a found secret.

@export var secret_index: int = 0
## Slide offset in this node's local space (the generator points it into a solid neighbour).
@export var slide_offset: Vector3 = Vector3(3.2, 0.0, 0.0)
@export var slide_time: float = 1.4
## Short shake before sliding, so the player sees the wall react.
@export var rumble_time: float = 0.25

var found: bool = false
var _blocks: Array[Node3D] = []
var _starts: Array[Vector3] = []
var _t: float = 0.0


func _ready() -> void:
	add_to_group(&"secret")
	add_to_group(&"interactable")
	for node in find_children("Block", "AnimatableBody3D", true, false):
		_blocks.append(node as Node3D)
		_starts.append((node as Node3D).global_position)
	set_physics_process(false)


func interact(_actor: Node) -> bool:
	if found:
		return false
	found = true
	set_physics_process(true)
	GameState.add_secret()
	CombatEvents.secret_found.emit(secret_index)
	GameState.notify(&"secret.found", "Secret found!", {})
	return true


func interact_prompt() -> String:
	return ""


func _physics_process(delta: float) -> void:
	_t += delta
	var world_offset: Vector3 = global_basis * slide_offset
	var shake := Vector3.ZERO
	if _t < rumble_time:
		shake = world_offset.normalized().cross(Vector3.UP) * sin(_t * 90.0) * 0.03
	var slide: float = clampf((_t - rumble_time) / slide_time, 0.0, 1.0)
	slide = slide * slide * (3.0 - 2.0 * slide)
	for i in _blocks.size():
		_blocks[i].global_position = _starts[i] + world_offset * slide + shake
	if _t >= rumble_time + slide_time:
		# Fully inside the neighbour wall: hide and stop colliding to avoid coplanar flicker.
		for block in _blocks:
			block.visible = false
			(block as CollisionObject3D).collision_layer = 0
		set_physics_process(false)
