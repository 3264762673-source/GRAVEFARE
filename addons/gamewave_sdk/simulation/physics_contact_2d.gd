class_name PhysicsContact2D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached identity, contact plane and motion from the current Step projection.
var entity: EntityRef
var surface_id: StringName
var shape_index: int = -1
var surface_flags: int = 0
var contents: int = 0
var is_volume: bool = false
var position: Vector2
var normal: Vector2
var transform: Transform2D = Transform2D.IDENTITY
var linear_velocity: Vector2
var angular_velocity: float = 0.0
var _convex: bool = false


func velocity_at(point: Vector2) -> Vector2:
	var offset := point - transform.origin
	return linear_velocity + Vector2(-offset.y, offset.x) * angular_velocity
