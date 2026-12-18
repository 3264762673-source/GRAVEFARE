class_name CollisionFrame2D
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Borrowed, callback-scoped view. No SceneTree, native RIDs or history to manage.
var tick: int:
	get: return _tick
var delta: float:
	get: return _delta
var source: EntityRef:
	get: return _source.copy() if _source != null else null
var _tick := -1
var _delta := 0.0
var _source: EntityRef
var _active := true
var _current: Callable
var _collect: Callable
var _sample: Array[CollisionCollider2D] = []
var _sampled := false
var _error := ""

func colliders() -> Array[CollisionCollider2D]:
	if not _valid(): return []
	if not _sampled:
		_sample = _collect.call()
		_sampled = true
	var result: Array[CollisionCollider2D] = []
	for collider: CollisionCollider2D in _sample: result.append(collider.copy())
	return result

func _valid() -> bool:
	if not _active or not _current.is_valid() or not _current.call():
		_error = "SYNC_COLLISION_FRAME_RETIRED"
		return false
	return true

func _close() -> void:
	_active = false
	_current = Callable()
	_collect = Callable()
	_sample.clear()

func _resolve_contact(value: PhysicsContact2D, solid: bool) -> PhysicsContact2D:
	if value == null or not value.position.is_finite() or not value.normal.is_finite() \
			or (solid and not value.normal.is_normalized()) or value.is_volume and solid \
			or (not solid and value.normal != Vector2.ZERO and not value.normal.is_normalized()) \
			or (value.entity == null and value.shape_index < 0) \
			or value.contents < 0 or value.contents > 4294967295 \
			or value.surface_flags < 0 or value.surface_flags > 4294967295: return null
	var result := _copy_contact(value)
	if value.entity != null:
		var found := false
		for collider: CollisionCollider2D in colliders():
			if collider.contact.entity.equals(value.entity):
				result = _copy_contact(collider.contact)
				result.position = value.position
				result.normal = value.normal
				found = true
				break
		if not found: return null
	elif value.surface_id.is_empty(): return null
	if not result.transform.is_finite() \
			or is_zero_approx(result.transform.determinant()) \
			or not result.linear_velocity.is_finite() or not is_finite(result.angular_velocity): return null
	return result

static func _copy_contact(value: PhysicsContact2D) -> PhysicsContact2D:
	var result := PhysicsContact2D.new()
	result.entity = value.entity.copy() if value.entity != null else null
	result.surface_id = value.surface_id
	result.shape_index = value.shape_index
	result.surface_flags = value.surface_flags
	result.contents = value.contents
	result.is_volume = value.is_volume
	result.position = value.position
	result.normal = value.normal
	result.transform = value.transform
	result.linear_velocity = value.linear_velocity
	result.angular_velocity = value.angular_velocity
	result._convex = value._convex
	return result
