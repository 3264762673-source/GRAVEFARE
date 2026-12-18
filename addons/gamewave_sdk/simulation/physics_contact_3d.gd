class_name PhysicsContact3D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached identity and motion from the current Step's collision projection.
var entity: EntityRef
var surface_id: StringName
var shape_index: int = -1
var surface_flags: int = 0
var contents: int = 0
var is_volume: bool = false
var position: Vector3
var normal: Vector3
var transform: Transform3D = Transform3D.IDENTITY
var linear_velocity: Vector3
var angular_velocity: Vector3
var _convex: bool = false


func velocity_at(point: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(point - transform.origin)
