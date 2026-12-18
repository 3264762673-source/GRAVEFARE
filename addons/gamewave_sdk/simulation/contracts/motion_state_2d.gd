class_name MotionState2D
extends SimState

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.

## Canonical two-dimensional motion fields, independent of displayed transforms.
var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var rotation: float = 0.0
