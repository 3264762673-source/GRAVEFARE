class_name SweepHit3D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## A scenery hit has hit=true and entity=null. An error returns no record.
var hit: bool = false
var position: Vector3
var normal: Vector3
var fraction: float = 1.0
var entity: EntityRef
