## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached result of one canonical motion query.
class_name MotionResult3D
extends RefCounted
## Resulting physics-world position.
var position: Vector3
## Resulting movement velocity.
var velocity: Vector3
## Grounding state computed by the selected movement rule.
var grounded: bool = false
## Initial collision separation, independent of requested locomotion.
var recovery: Vector3 = Vector3.ZERO
