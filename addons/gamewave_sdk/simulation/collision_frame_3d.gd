## @experimental: Opt-in typed simulation API.
## Borrowed, callback-scoped view without SceneTree, native RIDs or history.
class_name CollisionFrame3D
extends RefCounted

## Authoritative tick supplied to this callback.
var tick: int:
	get: return _tick
## Fixed simulation interval supplied to this callback.
var delta: float:
	get: return _delta
## Detached scoped reference of the entity making the query.
var source: EntityRef:
	get: return _source.copy() if _source != null else null
var _tick := -1
var _delta := 0.0
var _source: EntityRef
var _active := true
var _current: Callable
var _collect: Callable
var _query: Callable
var _query_round: Callable
var _contacts: Dictionary[String, PhysicsContact3D] = {}
var _sample: Array[CollisionCollider3D] = []
var _sampled := false
var _error := ""

## Return independently mutable full-frame candidates for this callback.
func colliders() -> Array[CollisionCollider3D]:
	if not _valid(): return []
	if not _sampled:
		_sample = _collect.call()
		_sampled = true
		_remember_contacts(_sample)
	var result: Array[CollisionCollider3D] = []
	for collider: CollisionCollider3D in _sample: result.append(collider.copy())
	return result


## Returns detached candidates whose projected shape bounds may overlap bounds.
## Bounds are in physics-world coordinates and must include the complete sweep.
## Unsupported shapes are conservatively included; exact geometry stays backend-owned.
func query_colliders(bounds: AABB) -> Array[CollisionCollider3D]:
	if not _valid(): return []
	if not bounds.position.is_finite() or not bounds.size.is_finite() or not bounds.end.is_finite() \
			or bounds.size.x < 0.0 or bounds.size.y < 0.0 or bounds.size.z < 0.0:
		_error = "SYNC_PHYSICS_QUERY_FAILED"
		return []
	var candidates: Array[CollisionCollider3D] = _query.call(bounds)
	_remember_contacts(candidates)
	var result: Array[CollisionCollider3D] = []
	for collider: CollisionCollider3D in candidates: result.append(collider.copy())
	return result


## Return detached packed round footprints for an opt-in custom backend.
## Uses identical bounds, scope, masks and ordering to query_colliders(). Null
## means unavailable or refused; complete=false requires generic query fallback.
## No custom shape getters or copy callbacks are specialized by this capability.
func query_round_colliders(bounds: AABB) -> CollisionRoundBatch3D:
	if not _valid(): return null
	if not bounds.position.is_finite() or not bounds.size.is_finite() or not bounds.end.is_finite() \
			or bounds.size.x < 0.0 or bounds.size.y < 0.0 or bounds.size.z < 0.0:
		_error = "SYNC_PHYSICS_QUERY_FAILED"
		return null
	if not _query_round.is_valid(): return null
	var batch: CollisionRoundBatch3D = _query_round.call(bounds)
	if batch != null and batch.complete:
		# These snapshots are private to the SDK. The batch exposes value arrays
		# and copies references; no mutable contact is lent to game code.
		for contact: PhysicsContact3D in batch._contacts:
			_contacts[contact.entity._key()] = contact
	return batch


func _remember_contacts(candidates: Array[CollisionCollider3D]) -> void:
	for collider: CollisionCollider3D in candidates:
		_contacts[collider.contact.entity._key()] = collider.contact

func _valid() -> bool:
	if not _active or not _current.is_valid() or not _current.call():
		_error = "SYNC_COLLISION_FRAME_RETIRED"
		return false
	return true

func _close() -> void:
	_active = false
	_current = Callable()
	_collect = Callable()
	_query = Callable()
	_query_round = Callable()
	_contacts.clear()
	_sample.clear()

func _resolve_contact(value: PhysicsContact3D, solid: bool) -> PhysicsContact3D:
	if value == null or not value.position.is_finite() or not value.normal.is_finite() \
			or (solid and not value.normal.is_normalized()) or value.is_volume and solid \
			or (not solid and value.normal != Vector3.ZERO and not value.normal.is_normalized()) \
			or (value.entity == null and value.shape_index < 0) \
			or value.contents < 0 or value.contents > 4294967295 \
			or value.surface_flags < 0 or value.surface_flags > 4294967295: return null
	var result := _copy_contact(value)
	if value.entity != null:
		var key := value.entity._key()
		if not _contacts.has(key):
			# Preserve full-frame contact validation for legacy backends.
			colliders()
		var contact: PhysicsContact3D = _contacts.get(key)
		if contact == null or not contact.entity.equals(value.entity): return null
		result = _copy_contact(contact)
		result.position = value.position
		result.normal = value.normal
	elif value.surface_id.is_empty(): return null
	if not result.transform.origin.is_finite() or not result.transform.basis.is_finite() \
			or is_zero_approx(result.transform.basis.determinant()) \
			or not result.linear_velocity.is_finite() or not result.angular_velocity.is_finite(): return null
	return result

static func _copy_contact(value: PhysicsContact3D) -> PhysicsContact3D:
	var result := PhysicsContact3D.new()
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
