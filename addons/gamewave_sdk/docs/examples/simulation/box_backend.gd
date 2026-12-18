@tool
extends CollisionBackend3D
## Game-owned slab clipping for axis-aligned boxes. Not a general physics engine.
## Other shape/orientation combinations fail explicitly; no native fallback.
const Geometry := preload("box_geometry.gd")
const SKIN := 0.0001

func trace(profile: CollisionProfile3D, from: Transform3D, motion: Vector3, frame: CollisionFrame3D) -> PhysicsTrace3D:
	if not geometry is Geometry or not _box(profile, from): return null
	var best := PhysicsTrace3D.new()
	var centre := (from * profile.transform).origin
	var half: Vector3 = profile.shape.size * 0.5
	for index: int in geometry.walls.size():
		var hit := _clip(centre, half, motion, geometry.walls[index])
		if hit.hit and (not best.hit or hit.fraction < best.fraction):
			hit.contact.surface_id = StringName("wall/%d" % index)
			hit.contact.shape_index = index
			best = hit
	for collider: CollisionCollider3D in frame.colliders():
		if not _box(collider.profile, collider.contact.transform): return null
		var size: Vector3 = collider.profile.shape.size
		var pose := collider.contact.transform * collider.profile.transform
		var hit := _clip(centre, half, motion, AABB(pose.origin - size * .5, size))
		if hit.hit and (not best.hit or hit.fraction < best.fraction):
			hit.contact.entity = collider.contact.entity
			best = hit
	return best

func overlap(profile: CollisionProfile3D, pose: Transform3D, frame: CollisionFrame3D) -> PhysicsOverlap3D:
	if not geometry is Geometry or not _box(profile, pose): return null
	var result := PhysicsOverlap3D.new()
	var centre := (pose * profile.transform).origin
	var size: Vector3 = profile.shape.size
	var bounds := AABB(centre - size * .5, size)
	for index: int in geometry.walls.size():
		if not bounds.intersects(geometry.walls[index]): continue
		var contact := PhysicsContact3D.new()
		contact.surface_id = StringName("wall/%d" % index)
		contact.shape_index = index
		contact.contents = 1
		result.contacts.append(contact)
	for collider: CollisionCollider3D in frame.colliders():
		if not _box(collider.profile, collider.contact.transform): return null
		var other_size: Vector3 = collider.profile.shape.size
		var other := collider.contact.transform * collider.profile.transform
		if bounds.intersects(AABB(other.origin - other_size * .5, other_size)):
			result.contacts.append(collider.contact)
	return result

func contents(point: Vector3, frame: CollisionFrame3D) -> int:
	if not geometry is Geometry: return -1
	var flags := 0
	for wall: AABB in geometry.walls:
		if wall.has_point(point): flags |= 1
	for collider: CollisionCollider3D in frame.colliders():
		if not _box(collider.profile, collider.contact.transform): return -1
		var size: Vector3 = collider.profile.shape.size
		var pose := collider.contact.transform * collider.profile.transform
		if AABB(pose.origin - size * .5, size).has_point(point): flags |= collider.contact.contents
	return flags

static func _box(profile: CollisionProfile3D, pose: Transform3D) -> bool:
	return profile.shape is BoxShape3D and pose.basis == Basis.IDENTITY and profile.transform.basis == Basis.IDENTITY

static func _clip(centre: Vector3, half: Vector3, motion: Vector3, target: AABB) -> PhysicsTrace3D:
	var result := PhysicsTrace3D.new()
	var minimum := target.position - half
	var maximum := target.end + half
	var inside := _inside(centre, minimum, maximum)
	if inside:
		result.hit = true
		result.start_solid = true
		result.all_solid = _inside(centre + motion, minimum, maximum)
		result.fraction = 0.0
		result.contact = PhysicsContact3D.new()
		result.contact.contents = 1
		return result
	var near := -INF
	var far := INF
	var normal := Vector3.ZERO
	for axis: int in 3:
		if motion[axis] == 0.0:
			if centre[axis] <= minimum[axis] or centre[axis] >= maximum[axis]: return result
			continue
		var entry := (minimum[axis] - centre[axis]) / motion[axis]
		var exit := (maximum[axis] - centre[axis]) / motion[axis]
		if entry > exit:
			var swap := entry
			entry = exit
			exit = swap
		if entry > near:
			near = entry
			normal = Vector3.ZERO
			normal[axis] = -signf(motion[axis])
		far = minf(far, exit)
		if near > far: return result
	if near < 0.0 or near > 1.0 or far < 0.0: return result
	result.hit = true
	result.fraction = maxf(0.0, near - SKIN / maxf(absf(motion.dot(normal)), SKIN))
	result.contact = PhysicsContact3D.new()
	result.contact.normal = normal
	result.contact.position = (centre + motion * near - normal * half).clamp(target.position, target.end)
	result.contact.contents = 1
	return result

static func _inside(point: Vector3, minimum: Vector3, maximum: Vector3) -> bool:
	return point.x > minimum.x and point.y > minimum.y and point.z > minimum.z \
		and point.x < maximum.x and point.y < maximum.y and point.z < maximum.z
