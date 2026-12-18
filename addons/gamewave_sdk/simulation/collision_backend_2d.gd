@tool
class_name CollisionBackend2D
extends Node

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Optional map-owned query implementation. Save as a standalone scene and
## instance it under the map. The SDK owns query time, scope and retirement.
const _GROUP := &"_gamewave_collision_backends_2d"
## Immutable game-defined geometry. Set it in the backend scene, not an instance.
@export var geometry: Resource
var _generation := 0

func _enter_tree() -> void:
	_generation += 1
	add_to_group(_GROUP)

## Return fraction/solid flags/contact; SDK derives the returned end_position.
func trace(_profile: CollisionProfile2D, _from: Transform2D, _motion: Vector2,
		frame: CollisionFrame2D) -> PhysicsTrace2D:
	frame._error = "SYNC_COLLISION_UNSUPPORTED"
	return null

## Return contacts; SDK derives blocked/contents and stable ordering.
func overlap(_profile: CollisionProfile2D, _pose: Transform2D,
		frame: CollisionFrame2D) -> PhysicsOverlap2D:
	frame._error = "SYNC_COLLISION_UNSUPPORTED"
	return null

func contents(_point: Vector2, frame: CollisionFrame2D) -> int:
	frame._error = "SYNC_COLLISION_UNSUPPORTED"
	return -1
