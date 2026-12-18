@tool
class_name CollisionBackend3D
extends Node

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Optional map-owned query implementation. Save as a standalone scene and
## instance it under the map. The SDK owns query time, scope and retirement.
const _GROUP := &"_gamewave_collision_backends_3d"
## Immutable game-defined geometry. Set it in the backend scene, not an instance.
@export var geometry: Resource
var _generation := 0

func _enter_tree() -> void:
	_generation += 1
	add_to_group(_GROUP)

## Return fraction/solid flags/contact; SDK derives the returned end_position.
func trace(_profile: CollisionProfile3D, _from: Transform3D, _motion: Vector3,
		frame: CollisionFrame3D) -> PhysicsTrace3D:
	frame._error = "SYNC_COLLISION_UNSUPPORTED"
	return null

## Return contacts; SDK derives blocked/contents and stable ordering.
func overlap(_profile: CollisionProfile3D, _pose: Transform3D,
		frame: CollisionFrame3D) -> PhysicsOverlap3D:
	frame._error = "SYNC_COLLISION_UNSUPPORTED"
	return null

func contents(_point: Vector3, frame: CollisionFrame3D) -> int:
	frame._error = "SYNC_COLLISION_UNSUPPORTED"
	return -1
