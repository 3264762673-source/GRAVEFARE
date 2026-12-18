extends RefCounted
## A polar profile of the stationary room, and one glint attached to a
## confirmed moving mask. Never writes to the actor or to its materials.

const SPOKES := 24
const OPEN := 12.0
const REACH := 3.6
const MASK := ^"Model/PressureMask/Valve"

var cuts := PackedVector4Array()
var foot: Vector3
var normal: Vector3
var distance: float = OPEN
var actor: Node3D
var _plate: MeshInstance3D
var _safe: Vector3
var _origin: Vector3
var _face: StaticBody3D
var _shape_index: int


func _init() -> void:
	cuts.resize(6)


func clear() -> void:
	actor = null
	_plate = null
	_face = null
	distance = OPEN


## Sample once at the height of the travelling dust. The four cardinal
## probes also pick the closest face for the scorch and limit the lamp.
func measure(space: PhysicsDirectSpaceState3D, at: Vector3, radius: float) -> void:
	distance = OPEN
	_face = null
	_origin = at
	var start: Vector3 = at + Vector3.UP * 0.12
	var reach: float = minf(6.0, radius) + 0.25
	var query := PhysicsRayQueryParameters3D.create(start, start, 1)
	for i: int in SPOKES:
		var angle: float = TAU * float(i) / SPOKES
		query.to = start + Vector3(cos(angle), 0.0, sin(angle)) * reach
		var result: Dictionary = space.intersect_ray(query)
		var limit: float = OPEN
		if result.get("collider") is StaticBody3D:
			var facing: Vector3 = result["normal"]
			if absf(facing.y) < 0.25:
				var place: Vector3 = result["position"]
				limit = start.distance_to(place)
				if i % 6 == 0 and limit < distance:
					foot = place
					normal = facing
					distance = limit
					_face = result.collider
					_shape_index = result.shape
				limit = maxf(0.0, limit - 0.045)
		var bank: int = i >> 2
		var entries: Vector4 = cuts[bank]
		entries[i % 4] = limit
		cuts[bank] = entries


## Only extend the reflection on continuous upright masonry. Reuse the
## nearest spoke's box. A step, a narrow jamb or an edge keeps its old patch.
func supports_rise(centre: Vector3, width: float, rise: float) -> bool:
	if rise <= 0.0 or not is_instance_valid(_face) or absf(normal.y) > 0.001:
		return false
	var owner_id: int = _face.shape_find_owner(_shape_index)
	var shape: CollisionShape3D = _face.shape_owner_get_owner(owner_id) as CollisionShape3D
	if not is_instance_valid(shape) or not shape.shape is BoxShape3D:
		return false
	var box: BoxShape3D = shape.shape as BoxShape3D
	var bounds: AABB = AABB(-box.size * 0.5, box.size)
	var local: Transform3D = shape.global_transform.affine_inverse()
	var across: Vector3 = normal.cross(Vector3.UP) * (width * 0.44)
	var base: Vector3 = centre - normal * 0.012
	var top: Vector3 = base + Vector3.UP * (width * 0.5 + rise)
	return (
			bounds.has_point(local * (base + across))
			and bounds.has_point(local * (base - across))
			and bounds.has_point(local * (top + across))
			and bounds.has_point(local * (top - across))
	)


## Use only the local RelayCast.scanned shortlist. In a crowd we take at
## most one visible mask, even if another part of a hidden actor was scanned.
func select(camera: Camera3D, targets: Array[Node3D]) -> void:
	actor = null
	_plate = null
	if not is_instance_valid(camera):
		return
	var best: float = REACH * REACH
	for target: Node3D in targets:
		if not is_instance_valid(target) or not target.is_visible_in_tree():
			continue
		var plate: MeshInstance3D = target.get_node_or_null(MASK) as MeshInstance3D
		if not is_instance_valid(plate) or not plate.is_visible_in_tree():
			continue
		var point: Vector3 = plate.to_global(plate.get_aabb().get_center())
		var range_sq: float = _origin.distance_squared_to(point)
		if range_sq >= best or not camera.is_position_in_frustum(point):
			continue
		if _blocked(camera, camera.global_position, point) or _blocked(camera, _origin, point):
			continue
		best = range_sq
		actor = target
		_plate = plate
		_safe = point


func _blocked(camera: Camera3D, from: Vector3, to: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1)
	return not camera.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _in_light(camera: Camera3D, centre: Vector3) -> bool:
	if not _plate.is_visible_in_tree() or not actor.is_hittable():
		return false
	if _origin.distance_squared_to(centre) >= REACH * REACH:
		return false
	if centre.distance_squared_to(_safe) > 0.0001:
		if _blocked(camera, _origin, centre):
			return false
		_safe = centre
	# The eye can cross a pier edge while the mask stays in the light.
	# Recheck just the selected mask for the duration of its glint.
	return not _blocked(camera, camera.global_position, centre)


## One more instance in the existing contact batch. The small half-vector
## reflection follows the actual animated attachment. A blocked or lost actor
## permanently relinquishes the highlight, instead of handing it to a neighbour.
func glint(camera: Camera3D, batch: MultiMesh, index: int, turn: float) -> bool:
	if (
			not is_instance_valid(actor)
			or not is_instance_valid(_plate)
			or not is_instance_valid(camera)
	):
		return false
	var box: AABB = _plate.global_transform * _plate.get_aabb()
	var centre: Vector3 = box.get_center()
	if not _in_light(camera, centre):
		actor = null
		return false
	if not camera.is_position_in_frustum(centre):
		return false
	var lit: Vector3 = centre.direction_to(_origin)
	var eye: Vector3 = centre.direction_to(camera.global_position)
	var gain: float = (
			smoothstep(-0.85, 0.14, lit.dot(eye))
			* (1.0 - smoothstep(2.8, REACH, _origin.distance_to(centre)))
	)
	if gain < 0.01:
		return false
	var half: Vector3 = (lit + eye).normalized()
	var up: Vector3 = Vector3.FORWARD if absf(half.y) > 0.95 else Vector3.UP
	var span: float = clampf((box.size.x + box.size.z) * 0.34, 0.17, 0.29)
	var position: Vector3 = centre - _origin + half * span * 0.72
	var frame := Basis.looking_at(-half, up) * Basis.from_scale(Vector3(span, span * 0.52, span))
	batch.set_instance_transform(index, Transform3D(frame, position))
	batch.set_instance_custom_data(index, Color(turn, 0.0, gain, 0.0))
	return true
