class_name CollisionCollider2D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached, enabled, mask-filtered dynamic geometry from one collision frame.
## contact.transform is the model pose; profile.transform is the local offset.
var profile: CollisionProfile2D
var contact: PhysicsContact2D

func copy() -> CollisionCollider2D:
	var result := CollisionCollider2D.new()
	result.profile = profile.copy()
	result.contact = CollisionFrame2D._copy_contact(contact)
	return result
