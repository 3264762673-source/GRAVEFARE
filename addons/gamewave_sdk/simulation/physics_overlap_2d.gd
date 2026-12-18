class_name PhysicsOverlap2D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached contacts ordered by scoped entity/scene identity, then shape index.
var contacts: Array[PhysicsContact2D] = []
var contents: int = 0
var blocked: bool = false


func is_empty() -> bool:
	return contacts.is_empty()
