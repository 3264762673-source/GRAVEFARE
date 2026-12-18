class_name MotionResult2D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached result of one canonical motion query.
var position: Vector2
var velocity: Vector2
var grounded: bool = false
