class_name PhysicsTrace2D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## No sliding, stepping or depenetration. A failed query returns null.
var hit: bool = false
var fraction: float = 1.0
var end_position: Vector2
var start_solid: bool = false
var all_solid: bool = false
var contact: PhysicsContact2D
