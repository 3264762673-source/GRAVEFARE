class_name MotionState3D
extends SimState

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.

## Canonical three-dimensional motion fields. Orientation is a unit quaternion.
var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var orientation: Quaternion = Quaternion.IDENTITY
