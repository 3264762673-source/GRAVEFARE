class_name CollisionCollider3D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Detached, enabled, mask-filtered dynamic geometry from one collision frame.
## contact.transform is the model pose; profile.transform is the local offset.
var profile: CollisionProfile3D
var contact: PhysicsContact3D

func copy() -> CollisionCollider3D:
	var result := CollisionCollider3D.new()
	result.profile = profile.copy()
	result.contact = CollisionFrame3D._copy_contact(contact)
	return result
