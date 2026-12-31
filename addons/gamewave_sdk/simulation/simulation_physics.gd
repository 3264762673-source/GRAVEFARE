class_name SimulationPhysics
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Engine queries bound to one immutable Q0/Q1 projection and one callback.
## The displayed node is never used as an input to collision detection.
const MARGIN := 0.001
const MAX_INITIAL_RECOVERY := 0.05
const MAX_MOTION_REFINEMENTS := 16
const MAX_RECOVERY_STEPS := 4
const FRACTION_TOLERANCE := 0.000001
const MAX_SWEEP_CONTACTS := 256
const _MAX_SUPPORT_WITNESSES := 4
const _FEATURE_PLANE_STEPS := 16
const CONTACT_RECOVERY_STEPS := 3
const TRACE_CLEARANCE_REFINEMENTS := 16
const _MAX_CAPSULE_HULL_VERTICES := 128
const _MAX_CONVEX_CONTACT_VERTICES := 32
const _MAX_CONVEX_SEPARATION_VERTICES := 8
# Supplementary geometry work is shared by every candidate/refinement in a trace.
# Box separation spends at most 1024 units, retaining 3072 for contact recovery.
# Capsule queries charge one unit per hull vertex, including repeated attempts.
const _MAX_CONVEX_WORK := 4096
const _CONVEX_CONTACT_RESERVE := 3072
const _CONTACT_INVALID_LOG_INTERVAL_MSEC := 5000
const _CONTACT_INVALID_LOG_BURST := 5
static var _contact_invalid_log_times: Dictionary[String, int] = {}
static var _contact_invalid_suppressed: Dictionary[String, int] = {}
static var _contact_invalid_log_total := 0

var _body: RID
var _query_space: RID
var _space_3d: PhysicsDirectSpaceState3D
var _space_2d: PhysicsDirectSpaceState2D
var _shape_3d: Shape3D
var _shape_2d: Shape2D
var _transform_3d: Transform3D
var _transform_2d: Transform2D
var _orientation := Quaternion.IDENTITY
var _rotation := 0.0
var _mask := 1
var _prediction_excluded_layers := 0
var _prepare_prediction: Callable
var _floor := Vector3.UP
var _floor_angle := PI / 4.0
var _slides := 4
var _entity_recovery_distance := MAX_INITIAL_RECOVERY
var _is_moving_entity: Callable
var _prepare_reservations: Callable
var _reservation_peers: Array[RID] = []
var _reservation_start := Vector3.ZERO
var _reservation_limit := INF
var _reservation_pruned := false
var _excluded: Array[RID] = []
var _references: Dictionary[RID, EntityRef] = {}
var _failed: Callable
var _active := true
var _allow_local_motion := true
var _native_position_limit := INF
var _native_discovery_limit := INF
var _profiles: Array[CollisionProfile3D] = []
var _collider_contact: Callable
var _shape_query: PhysicsShapeQueryParameters3D
var _boxes: Dictionary[Vector3, BoxShape3D] = {}
var _contact_space: RID
var _contact_body: RID
var _backend: CollisionBackend3D
var _backend_error := ""
var _frame: CollisionFrame3D
var _shape_query_2d: PhysicsShapeQueryParameters2D
var _boxes_2d: Dictionary[Vector2, RectangleShape2D] = {}
var _collider_contact_2d: Callable
var _source_current_2d: Callable
var _foreign_bodies_2d: Callable
var _profiles_2d: Array[CollisionProfile2D] = []
var _backend_2d: CollisionBackend2D
var _frame_2d: CollisionFrame2D
var _contact_space_2d: RID
var _contact_body_2d: RID
var _clearance_query: PhysicsShapeQueryParameters3D
var _swept_box_query: PhysicsShapeQueryParameters3D
var _box_bound_query: PhysicsShapeQueryParameters3D
var _convex_work_left := _MAX_CONVEX_WORK
var _convex_path_error := Vector3.ZERO


func _close() -> void:
	if _frame_2d != null: _frame_2d._close()
	_frame_2d = null
	_backend_2d = null
	if _contact_body_2d.is_valid(): PhysicsServer2D.free_rid(_contact_body_2d)
	if _contact_space_2d.is_valid(): PhysicsServer2D.free_rid(_contact_space_2d)
	_contact_body_2d = RID()
	_contact_space_2d = RID()
	_profiles_2d = []
	if _frame != null: _frame._close()
	_frame = null
	_backend = null
	_custom_move = Callable()
	if _contact_body.is_valid(): PhysicsServer3D.free_rid(_contact_body)
	if _contact_space.is_valid(): PhysicsServer3D.free_rid(_contact_space)
	_contact_body = RID()
	_contact_space = RID()
	_active = false
	_prepare_prediction = Callable()
	_failed = Callable()
	_space_3d = null
	_space_2d = null
	_collider_contact = Callable()
	_is_moving_entity = Callable()
	_prepare_reservations = Callable()
	_reservation_peers.clear()
	_shape_query = null
	_boxes.clear()
	_shape_query_2d = null
	_boxes_2d.clear()
	_collider_contact_2d = Callable()
	_source_current_2d = Callable()
	_foreign_bodies_2d = Callable()
	_profiles = []
	_clearance_query = null
	_swept_box_query = null
	_box_bound_query = null
	_convex_work_left = 0
	_convex_path_error = Vector3.ZERO


func _error(reason: String) -> void:
	if _frame_2d != null and _frame_2d._error.is_empty(): _frame_2d._error = reason
	if _frame != null and _frame._error.is_empty(): _frame._error = reason
	if _active and _failed.is_valid(): _failed.call(reason)


static func _shape_type_name(shape_type: int) -> String:
	match shape_type:
		PhysicsServer3D.SHAPE_WORLD_BOUNDARY: return "WorldBoundary"
		PhysicsServer3D.SHAPE_SEPARATION_RAY: return "SeparationRay"
		PhysicsServer3D.SHAPE_SPHERE: return "Sphere"
		PhysicsServer3D.SHAPE_BOX: return "Box"
		PhysicsServer3D.SHAPE_CAPSULE: return "Capsule"
		PhysicsServer3D.SHAPE_CYLINDER: return "Cylinder"
		PhysicsServer3D.SHAPE_CONVEX_POLYGON: return "ConvexPolygon"
		PhysicsServer3D.SHAPE_CONCAVE_POLYGON: return "ConcavePolygon"
		PhysicsServer3D.SHAPE_HEIGHTMAP: return "HeightMap"
		_: return "Type_%d" % shape_type


func _log_contact_invalid(site: String, shape: Resource = null, from: Variant = null,
		motion: Variant = null, fractions: PackedFloat32Array = PackedFloat32Array(),
		probe: PhysicsShapeQueryParameters3D = null) -> void:
	var now := Time.get_ticks_msec()
	var last: int = int(_contact_invalid_log_times.get(site, -1))
	if _contact_invalid_log_total >= _CONTACT_INVALID_LOG_BURST and last >= 0 \
			and now - last < _CONTACT_INVALID_LOG_INTERVAL_MSEC:
		_contact_invalid_suppressed[site] = int(_contact_invalid_suppressed.get(site, 0)) + 1
		return
	var suppressed: int = int(_contact_invalid_suppressed.get(site, 0))
	_contact_invalid_suppressed[site] = 0
	_contact_invalid_log_times[site] = now
	_contact_invalid_log_total += 1
	var record: Dictionary = {
		"event": "sync_physics_contact_invalid",
		"site": site,
		"mask": _mask,
		"suppressed": suppressed,
	}
	if shape != null:
		record["shape"] = shape.get_class()
	if from is Vector3 and from.is_finite():
		record["from"] = [snappedf(from.x, 0.0001), snappedf(from.y, 0.0001), snappedf(from.z, 0.0001)]
	elif from is Vector2 and from.is_finite():
		record["from"] = [snappedf(from.x, 0.0001), snappedf(from.y, 0.0001)]
	if motion is Vector3 and motion.is_finite():
		record["motion"] = [snappedf(motion.x, 0.0001), snappedf(motion.y, 0.0001), snappedf(motion.z, 0.0001)]
	elif motion is Vector2 and motion.is_finite():
		record["motion"] = [snappedf(motion.x, 0.0001), snappedf(motion.y, 0.0001)]
	if fractions.size() == 2 and is_finite(fractions[0]) and is_finite(fractions[1]):
		record["fractions"] = [fractions[0], fractions[1]]
	if probe != null and _space_3d != null:
		var saved_margin := probe.margin
		var saved_motion := probe.motion
		probe.motion = Vector3.ZERO
		probe.margin = maxf(saved_margin, MARGIN * 8.0)
		var hits := _space_3d.intersect_shape(probe, 4)
		probe.margin = saved_margin
		probe.motion = saved_motion
		var candidates: Array[Dictionary] = []
		for hit: Dictionary in hits:
			var rid: RID = hit.get("rid", RID())
			var shape_index: int = int(hit.get("shape", -1))
			var shape_name := "Unknown"
			if rid.is_valid() and shape_index >= 0 and shape_index < PhysicsServer3D.body_get_shape_count(rid):
				shape_name = _shape_type_name(PhysicsServer3D.shape_get_type(PhysicsServer3D.body_get_shape(rid, shape_index)))
			candidates.append({
				"key": _contact_key(hit),
				"shape_type": shape_name,
				"shape_index": shape_index,
			})
		record["candidates"] = candidates
	GameWaveLog.event(GameWaveLog.Level.WARN, "simulation_physics", record)


func move_3d(position: Vector3, velocity: Vector3, delta: float) -> MotionResult3D:
	return _move_with_mask(position, velocity, delta, false)


## Use bounded depenetration for a walking character. When the starting pose
## cannot be separated, hold it with zero velocity and retry on the next tick.
func move_character_3d(position: Vector3, velocity: Vector3, delta: float) -> MotionResult3D:
	return _move_with_mask(position, velocity, delta, true)


func _move_with_mask(position: Vector3, velocity: Vector3, delta: float, hold_on_overlap: bool) -> MotionResult3D:
	if not _active: return null
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(_prediction_excluded_layers): return null
	if _prediction_excluded_layers == 0 or not _body.is_valid():
		return _move_3d(position, velocity, delta, hold_on_overlap)
	var original_mask := _mask
	_mask &= ~_prediction_excluded_layers
	PhysicsServer3D.body_set_collision_mask(_body, _mask)
	var result := _move_3d(position, velocity, delta, hold_on_overlap)
	PhysicsServer3D.body_set_collision_mask(_body, original_mask)
	_mask = original_mask
	return result

func _move_3d(position: Vector3, velocity: Vector3, delta: float, hold_on_overlap: bool, allow_distance: bool = true) -> MotionResult3D:
	if not _active: return null
	if _frame != null:
		if not _backend_ready(): return null
		_error("SYNC_COLLISION_UNSUPPORTED")
		return null
	if _space_3d == null or _shape_3d == null or not _body.is_valid() or not position.is_finite() or not velocity.is_finite() or not is_finite(delta) or delta <= 0.0:
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	_convex_work_left = _MAX_CONVEX_WORK
	var result := MotionResult3D.new()
	result.position = position
	result.velocity = velocity
	var initial := PhysicsShapeQueryParameters3D.new()
	initial.shape = _shape_3d
	initial.transform = Transform3D(Basis(_orientation), position) * _transform_3d
	initial.collision_mask = _mask
	initial.exclude = _excluded
	initial.margin = 0.0
	# Native capsule sweeps may leave a shallow resting overlap. Recover only
	# within this fixed profile budget; deep or unresolved containment fails.
	var separated := false
	for recovery: int in MAX_RECOVERY_STEPS + 1:
		initial.transform = Transform3D(Basis(_orientation), result.position) * _transform_3d
		if _space_3d.intersect_shape(initial, 1).is_empty():
			separated = true
			break
		if recovery == MAX_RECOVERY_STEPS: break
		var parameters := PhysicsTestMotionParameters3D.new()
		parameters.from = Transform3D(Basis(_orientation), result.position)
		parameters.margin = MARGIN
		parameters.exclude_bodies = _excluded
		parameters.recovery_as_collision = true
		var contact := PhysicsTestMotionResult3D.new()
		var collided := PhysicsServer3D.body_test_motion(_body, parameters, contact)
		var native_travel := contact.get_travel()
		var native_needs_path: bool = _is_moving_entity.is_valid() and (not collided \
				or (contact.get_collision_count() > 0 and _is_moving_entity.call(contact.get_collider_rid())))
		# A successful zero-motion recovery can be reported without a collision.
		# Keep that native separation only after the unchanged budget/occupancy checks.
		if native_travel.is_finite() and (not collided or (contact.get_collision_count() > 0 \
				and contact.get_collision_normal().is_finite() and contact.get_collision_normal().is_normalized() \
				and is_finite(contact.get_collision_depth()))):
			var native_end := result.position + native_travel
			if native_end.distance_to(position) <= MAX_INITIAL_RECOVERY:
				initial.transform = Transform3D(Basis(_orientation), native_end) * _transform_3d
				if _space_3d.intersect_shape(initial, 1).is_empty() \
						and (not native_needs_path or _recovery_path_clear(result.position, native_end)):
					result.position = native_end
					separated = true
					break
		if not collided or contact.get_collision_count() <= 0: break
		var normal := contact.get_collision_normal()
		var depth := contact.get_collision_depth()
		var travel := contact.get_travel()
		if not normal.is_finite() or not normal.is_normalized() or not is_finite(depth) or not travel.is_finite(): break
		var recovered := result.position + travel + normal * (maxf(0.0, depth) + MARGIN)
		# Simultaneous Q1 motion can leave two moving bodies overlapping on
		# commit. Only these canonical contacts may use the authored allowance;
		# map walls, fixed typed geometry and unresolved containment stay strict.
		var dynamic_contact: bool = _is_moving_entity.is_valid() and _is_moving_entity.call(contact.get_collider_rid())
		var allowance := _entity_recovery_distance if dynamic_contact else MAX_INITIAL_RECOVERY
		if recovered.distance_to(position) > allowance: break
		# Even dynamic separation must not move through unrelated map geometry.
		if dynamic_contact and not _recovery_path_clear(result.position, recovered): break
		result.position = recovered
		result.grounded = result.grounded or normal.dot(_floor) >= cos(_floor_angle)
		if result.velocity.dot(normal) < 0.0: result.velocity = result.velocity.slide(normal)
	if not separated:
		if hold_on_overlap:
			var held := MotionResult3D.new()
			held.position = position
			return held
		# Failure-only native pose evidence; exclude credentials and record payloads.
		var reference: EntityRef = _references.get(_body)
		print("SIMULATION_PHYSICS_OVERLAP entity=%s position=%s recovered=%s velocity=%s contacts=%s" % [
			reference._key() if reference != null else "unbound", position, result.position, velocity,
			_space_3d.intersect_shape(initial, 8)])
		_error("SYNC_PHYSICS_INITIAL_OVERLAP")
		return null
	result.recovery = result.position - position
	var stalled := false
	var remainder := result.velocity * delta
	_reservation_start = position
	_reservation_limit = INF
	_reservation_pruned = false
	# Q1 and the effective mask are immutable for this move only.
	if _prepare_reservations.is_valid() and remainder.length_squared() >= 1.0e-12:
		if allow_distance:
			_reservation_limit = result.recovery.length() + remainder.length() + MAX_INITIAL_RECOVERY * (_slides + 1)
		_prepare_reservations.call(self)
	var reserved_rids: Array[RID] = []
	var reserved_points: Array[Vector3] = []
	var reserved_normals: Array[Vector3] = []
	for index: int in _slides:
		if remainder.length_squared() < 1.0e-12: break
		var parameters := PhysicsTestMotionParameters3D.new()
		parameters.from = Transform3D(Basis(_orientation), result.position)
		# Reserve only the normal approach to another moving body. Keep the
		# original remainder so the slide loop can still consume its tangent.
		var reserved := _reserve_entity_motion(result.position, remainder, reserved_rids)
		if reserved != null:
			if reserved.get_collision_count() <= 0: return null
			reserved_rids.append(reserved.get_collider_rid())
			reserved_points.append(result.position + remainder * reserved.get_collision_safe_fraction())
			var plane_normal := _reservation_start_normal(result.position, remainder, reserved)
			# A local retry must not accept a terrain-rotated reservation witness.
			if not plane_normal.is_normalized() or (not _allow_local_motion \
					and plane_normal.dot(remainder) >= -FRACTION_TOLERANCE):
				_log_contact_invalid("move_3d_reservation_normal", _shape_3d, result.position, remainder)
				_error("SYNC_PHYSICS_CONTACT_INVALID")
				return null
			reserved_normals.append(plane_normal)
		# These planes last for this callback. A floor slide must not spend
		# half of the same peer clearance again on the next iteration.
		var fraction := 1.0
		var reserved_normal := Vector3.ZERO
		for plane: int in reserved_rids.size():
			var approach := -remainder.dot(reserved_normals[plane])
			if approach <= FRACTION_TOLERANCE: continue
			var clearance := (result.position - reserved_points[plane]).dot(reserved_normals[plane])
			var allowed := clampf(clearance / approach, 0.0, 1.0)
			if allowed < fraction:
				fraction = allowed
				reserved_normal = reserved_normals[plane]
		parameters.motion = remainder * fraction
		parameters.margin = MARGIN
		parameters.exclude_bodies = _excluded
		parameters.recovery_as_collision = true
		var contact := PhysicsTestMotionResult3D.new()
		var collided := PhysicsServer3D.body_test_motion(_body, parameters, contact)
		var travel := contact.get_travel()
		if not travel.is_finite():
			_error("SYNC_PHYSICS_QUERY_FAILED")
			return null
		var previous := result.position
		var native_end := previous + travel
		if not native_end.is_finite() or native_end.length() > _native_position_limit:
			_error("SYNC_PHYSICS_QUERY_FAILED")
			return null
		# Recovery precedes the native cast. Check its actual displacement
		# plus the full remaining motion before accepting any pruned move.
		# Retry from the original input at most once, without distance culling.
		if _reservation_pruned:
			var correction := travel - parameters.motion * contact.get_collision_safe_fraction()
			if not (previous.distance_to(position) + correction.length() + remainder.length() <= _reservation_limit):
				return _move_3d(position, velocity, delta, hold_on_overlap, false)
		result.position = _refine_motion_end(previous, travel, initial)
		if collided and contact.get_collision_count() > 0 \
				and (result.position - previous).dot(parameters.motion) <= FRACTION_TOLERANCE * parameters.motion.length() \
				and parameters.motion.dot(contact.get_collision_normal()) >= -FRACTION_TOLERANCE:
			stalled = true
		var normal := Vector3.ZERO
		if not collided:
			if result.position != native_end:
				# A shallow sweep can miss a floor contact detected at the end.
				normal = _motion_endpoint_normal(native_end, initial)
				if normal != Vector3.ZERO or _missing_contact_can_recover(native_end, result.position, initial):
					var refined := result.position
					var prefix := refined - previous
					for witness: int in _MAX_SUPPORT_WITNESSES:
						# Native occupancy and exact support can disagree within float
						# skin. Try only checked earlier points on the same prefix.
						var retreat := 0.0 if witness == 0 else MARGIN * pow(2.0, witness)
						var point := previous + prefix * maxf(0.0, 1.0 - retreat / maxf(prefix.length(), 1.0e-12))
						initial.transform = Transform3D(Basis(_orientation), point) * _transform_3d
						if not _space_3d.intersect_shape(initial, 1).is_empty(): continue
						var support := _motion_box_support_normal(native_end, point, initial)
						if support == Vector3.ZERO: continue
						normal = support
						result.position = point
						# Quantization can block even a tangent after a floor slide.
						# Let the existing low-progress guard judge the whole move.
						if parameters.motion.length_squared() >= 1.0e-12 \
								and parameters.motion.dot(normal) >= -FRACTION_TOLERANCE:
							stalled = true
						# Reserve up to 0.002 normal clearance along this prefix;
						# its path distance can be longer at a glancing angle.
						var incoming := result.position - previous
						var approach := -incoming.dot(normal)
						if approach > FRACTION_TOLERANCE:
							var retained := previous + incoming * maxf(0.0, 1.0 - MARGIN * 2.0 / approach)
							initial.transform = Transform3D(Basis(_orientation), retained) * _transform_3d
							if _space_3d.intersect_shape(initial, 1).is_empty(): result.position = retained
						break
					# Only empty rest data and a checked free prefix reach this
					# branch without a normal. Replay the whole move once, before
					# reporting failure. The partial slide has no valid contact,
					# so compare progress against the clear start, not the prefix.
					if normal == Vector3.ZERO and _allow_local_motion:
						var start := MotionResult3D.new()
						start.position = position
						var retry := _retry_local_motion(position, velocity, delta, start)
						if retry != null: return retry
			elif reserved_normal != Vector3.ZERO:
				# Treat the shared-clearance boundary as a contact plane, even
				# though the ordinary sweep has not reached the peer's surface.
				normal = reserved_normal
			else:
				break
		else:
			if contact.get_collision_count() <= 0:
				_log_contact_invalid("move_3d_empty_collision", _shape_3d, previous, parameters.motion, PackedFloat32Array(), initial)
				_error("SYNC_PHYSICS_CONTACT_INVALID")
				return null
			normal = contact.get_collision_normal()
		if not normal.is_finite() or not normal.is_normalized():
			_log_contact_invalid("move_3d_invalid_normal", _shape_3d, previous, parameters.motion, PackedFloat32Array(), initial)
			_error("SYNC_PHYSICS_CONTACT_INVALID")
			return null
		result.grounded = result.grounded or normal.dot(_floor) >= cos(_floor_angle)
		result.velocity = result.velocity.slide(normal)
		remainder = (remainder - (result.position - previous)).slide(normal)
		# Native recovery can report a floor contact even at a zero-length
		# reserved sweep. Consume the reached reservation plane as well;
		# otherwise repeated floor recovery exhausts every slide iteration.
		if reserved_normal != Vector3.ZERO and (parameters.motion - (result.position - previous)).dot(reserved_normal) >= -FRACTION_TOLERANCE:
			result.grounded = result.grounded or reserved_normal.dot(_floor) >= cos(_floor_angle)
			result.velocity = result.velocity.slide(reserved_normal)
			remainder = remainder.slide(reserved_normal)
	var requested := velocity * delta
	if stalled and _allow_local_motion \
			and (not result.grounded or requested.slide(_floor).length_squared() > 1.0e-12) \
			and (result.position - position).dot(requested) <= maxf(FRACTION_TOLERANCE, requested.length() * 0.05) * requested.length():
		var local_result := _retry_local_motion(position, velocity, delta, result)
		if local_result != null: return local_result
	return result


func _sort_motion_contacts(candidates: Array[Dictionary]) -> void:
	if candidates.size() < 2: return
	# These dictionaries belong to one intersect_shape result. Resolve paths
	# and entity identities once, keeping the same comparison even for ties.
	for candidate: Dictionary in candidates:
		candidate._motion_key = _contact_key(candidate)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a._motion_key < b._motion_key)


func _retry_local_motion(position: Vector3, velocity: Vector3, delta: float,
		original: MotionResult3D) -> MotionResult3D:
	# Rebase only a private native-query copy. The borrowed map is never mutated.
	if not _shape_3d is CapsuleShape3D: return null
	var pose := Transform3D(Basis(_orientation), position) * _transform_3d
	if not _upright_trace_basis(pose.basis): return null
	var occupancy := PhysicsShapeQueryParameters3D.new()
	occupancy.shape = _shape_3d
	occupancy.transform = pose
	occupancy.collision_mask = _mask
	occupancy.exclude = _excluded
	occupancy.margin = 0.0
	if not _space_3d.intersect_shape(occupancy, 1).is_empty(): return null
	var motion := velocity * delta
	var travel_limit := motion.length() + MAX_INITIAL_RECOVERY * float(_slides + 1)
	# A slide can start anywhere inside the endpoint budget and reserve twice
	# its remaining motion. Discovery must include that lookahead and its skin;
	# the larger copy does not increase the allowed committed displacement.
	var discovery_limit := travel_limit * 3.0 + MARGIN
	if not is_finite(discovery_limit): return null
	var bounds := BoxShape3D.new()
	bounds.size = Vector3(_shape_3d.radius * 2.0, _shape_3d.height, _shape_3d.radius * 2.0) \
			+ Vector3.ONE * discovery_limit * 2.0
	var discovery := PhysicsShapeQueryParameters3D.new()
	discovery.shape = bounds
	discovery.transform = Transform3D(Basis.IDENTITY, pose.origin)
	discovery.collision_mask = _mask
	discovery.exclude = _excluded
	discovery.margin = MARGIN
	var candidates := _space_3d.intersect_shape(discovery, MAX_SWEEP_CONTACTS + 1)
	if candidates.is_empty() or candidates.size() > MAX_SWEEP_CONTACTS: return null
	_sort_motion_contacts(candidates)
	var originals: Array[RID] = []
	var shape_indices: Dictionary[RID, Array] = {}
	for candidate: Dictionary in candidates:
		var rid: RID = candidate.get("rid", RID())
		if not rid.is_valid() or rid in _excluded: return null
		var index := int(candidate.get("shape", -1))
		if index < 0 or index >= PhysicsServer3D.body_get_shape_count(rid): return null
		if not shape_indices.has(rid):
			originals.append(rid)
			shape_indices[rid] = []
		if index not in shape_indices[rid]: shape_indices[rid].append(index)
	var space := PhysicsServer3D.space_create()
	if not space.is_valid(): return null
	var bodies: Array[RID] = []
	var local_to_original: Dictionary[RID, RID] = {}
	var context := SimulationPhysics.new()
	context._allow_local_motion = false
	context._native_position_limit = travel_limit
	context._native_discovery_limit = discovery_limit
	context._shape_3d = _shape_3d
	context._transform_3d = _transform_3d
	context._orientation = _orientation
	context._mask = 1
	context._floor = _floor
	context._floor_angle = _floor_angle
	context._slides = _slides
	context._entity_recovery_distance = _entity_recovery_distance
	var local_errors: Array[String] = []
	context._failed = func(code: String) -> void: local_errors.append(code)
	var valid := true
	for rid: RID in originals:
		var transform: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
		if not transform.is_finite():
			valid = false
			break
		var body := PhysicsServer3D.body_create()
		bodies.append(body)
		local_to_original[body] = rid
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(body, 1)
		PhysicsServer3D.body_set_collision_mask(body, 0)
		PhysicsServer3D.body_set_space(body, space)
		transform.origin -= position
		PhysicsServer3D.body_set_state(body, PhysicsServer3D.BODY_STATE_TRANSFORM, transform)
		# Discovery covers the full allowed path and reports enabled shapes.
		# Do not reactivate disabled siblings when copying a matching body.
		shape_indices[rid].sort()
		for index: int in shape_indices[rid]:
			var shape := PhysicsServer3D.body_get_shape(rid, index)
			var local := PhysicsServer3D.body_get_shape_transform(rid, index)
			if not shape.is_valid() or not local.is_finite():
				valid = false
				break
			PhysicsServer3D.body_add_shape(body, shape, local)
		if not valid: break
		if _references.has(rid): context._references[body] = _references[rid]
	var source := PhysicsServer3D.body_create()
	bodies.append(source)
	PhysicsServer3D.body_set_mode(source, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(source, 2)
	PhysicsServer3D.body_set_collision_mask(source, 1)
	PhysicsServer3D.body_set_space(source, space)
	PhysicsServer3D.body_add_shape(source, _shape_3d.get_rid(), _transform_3d)
	context._body = source
	context._excluded.assign([source])
	context._space_3d = PhysicsServer3D.space_get_direct_state(space)
	if _references.has(_body): context._references[source] = _references[_body]
	if _is_moving_entity.is_valid():
		context._is_moving_entity = func(rid: RID) -> bool:
			return local_to_original.has(rid) and _is_moving_entity.call(local_to_original[rid])
	var result: MotionResult3D
	if valid and context._space_3d != null:
		result = context._move_3d(Vector3.ZERO, velocity, delta, false)
	if result != null and local_errors.is_empty() and result.position.is_finite() and result.velocity.is_finite() \
			and result.position.length() <= travel_limit:
		var proposed := position + result.position
		var accepted := _refine_motion_end(position, result.position, occupancy)
		# A retracted endpoint must not inherit support from a different local pose.
		if result.grounded and accepted.distance_to(proposed) > FRACTION_TOLERANCE:
			var local_pose := accepted - position
			var probe := PhysicsTestMotionParameters3D.new()
			probe.from = Transform3D(Basis(_orientation), local_pose)
			probe.motion = -_floor * MARGIN * 8.0
			probe.margin = MARGIN
			probe.exclude_bodies = [source]
			probe.recovery_as_collision = true
			var contact := PhysicsTestMotionResult3D.new()
			occupancy.transform = probe.from * _transform_3d
			occupancy.collision_mask = 1
			occupancy.exclude = [source]
			if not context._space_3d.intersect_shape(occupancy, 1).is_empty() \
					or not PhysicsServer3D.body_test_motion(source, probe, contact) \
					or contact.get_collision_count() <= 0 \
					or not contact.get_collision_normal().is_finite() \
					or not contact.get_collision_normal().is_normalized() \
					or contact.get_collision_normal().dot(_floor) < cos(_floor_angle) \
					or not contact.get_travel().is_finite() \
					or contact.get_travel().length() > MARGIN * 9.0 \
					or not is_finite(contact.get_collision_depth()):
				result = null
		if result != null: result.position = accepted
	else: result = null
	context._close()
	for body: RID in bodies: PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(space)
	if result == null or not local_errors.is_empty() or not result.position.is_finite() \
			or not result.velocity.is_finite(): return null
	# The caller may apply recovery separately while stopping idle slope drift.
	# Retain only the separation already checked in the original world.
	result.recovery = original.recovery
	if (result.position - position).dot(motion) <= (original.position - position).dot(motion) \
			+ FRACTION_TOLERANCE * motion.length() and not (result.grounded and not original.grounded): return null
	return result


func _missing_contact_can_recover(endpoint: Vector3, accepted: Vector3, query: PhysicsShapeQueryParameters3D) -> bool:
	if not endpoint.is_finite() or not accepted.is_finite(): return false
	query.transform = Transform3D(Basis(_orientation), endpoint) * _transform_3d
	# Nonempty malformed metadata remains a failure, including invalid normals.
	if not _space_3d.get_rest_info(query).is_empty(): return false
	var contacts := _space_3d.intersect_shape(query, 1)
	if contacts.is_empty(): return false
	var rid: Variant = contacts[0].get("rid")
	if not rid is RID or not rid.is_valid() or _excluded.has(rid): return false
	query.transform = Transform3D(Basis(_orientation), accepted) * _transform_3d
	return _space_3d.intersect_shape(query, 1).is_empty()


func _motion_box_support_normal(endpoint: Vector3, accepted: Vector3, query: PhysicsShapeQueryParameters3D) -> Vector3:
	if not _shape_3d is CapsuleShape3D: return Vector3.ZERO
	var capsule_pose := Transform3D(Basis(_orientation), accepted) * _transform_3d
	if not capsule_pose.is_finite() or not capsule_pose.basis.is_equal_approx(capsule_pose.basis.orthonormalized()): return Vector3.ZERO
	var end_pose := Transform3D(Basis(_orientation), endpoint) * _transform_3d
	query.transform = end_pose
	var candidates := _space_3d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
	if candidates.size() > MAX_SWEEP_CONTACTS: return Vector3.ZERO
	_sort_motion_contacts(candidates)
	for candidate: Dictionary in candidates:
		var rid: RID = candidate.get("rid", RID())
		var shape_index := int(candidate.get("shape", -1))
		if not rid.is_valid() or rid in _excluded or shape_index < 0: continue
		var shape := PhysicsServer3D.body_get_shape(rid, shape_index)
		if not shape.is_valid(): continue
		if PhysicsServer3D.shape_get_type(shape) == PhysicsServer3D.SHAPE_CONVEX_POLYGON:
			var hull: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
				* PhysicsServer3D.body_get_shape_transform(rid, shape_index)
			var remaining := endpoint - accepted
			var vertical := remaining.y if remaining.x == 0.0 and remaining.z == 0.0 else 0.0
			var side := _capsule_hull_side(shape, hull, _shape_3d, capsule_pose, MARGIN * 8.0, vertical)
			if side != null and (side.touches_axis or is_finite(side.rim_travel)) \
					and side.gap >= side.guard and side.gap <= MARGIN * 8.0 \
					and side.gap + remaining.dot(side.normal) < -FRACTION_TOLERANCE:
				return side.normal
			continue
		if PhysicsServer3D.shape_get_type(shape) == PhysicsServer3D.SHAPE_CYLINDER:
			var cyl: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
				* PhysicsServer3D.body_get_shape_transform(rid, shape_index)
			var plane := _capsule_cylinder_contact_plane(shape, cyl, _shape_3d, capsule_pose, end_pose)
			if not plane.is_empty():
				var cyl_normal: Vector3 = plane.normal
				var safe_gap: float = plane.safe_gap
				var unsafe_gap: float = plane.unsafe_gap
				var guard: float = plane.guard
				if safe_gap >= guard and safe_gap <= MARGIN * 8.0 and unsafe_gap < -FRACTION_TOLERANCE:
					return cyl_normal
			continue
		if PhysicsServer3D.shape_get_type(shape) != PhysicsServer3D.SHAPE_BOX: continue
		var half: Variant = PhysicsServer3D.shape_get_data(shape)
		if not half is Vector3 or not half.is_finite() or half.x <= 0.0 or half.y <= 0.0 or half.z <= 0.0: continue
		var box_pose: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
			* PhysicsServer3D.body_get_shape_transform(rid, shape_index)
		if not box_pose.is_finite() or not box_pose.basis.is_equal_approx(box_pose.basis.orthonormalized()): continue
		# A box face is a real supporting plane. The capsule's support extent
		# proves separation at the retained pose, independent of native rest data.
		for axis: int in 3:
			for side: float in [-1.0, 1.0]:
				var normal: Vector3 = box_pose.basis[axis].normalized() * side
				var extent: float = _shape_3d.radius + (_shape_3d.height * 0.5 - _shape_3d.radius) * absf(normal.dot(capsule_pose.basis.y))
				var clearance: float = (capsule_pose.origin - box_pose.origin).dot(normal) - half[axis] - extent
				var end_clearance: float = (end_pose.origin - box_pose.origin).dot(normal) - half[axis] - extent
				if clearance >= 0.0 and clearance <= MARGIN * 8.0 and end_clearance < -FRACTION_TOLERANCE:
					return normal
		# Rounded capsule edges can be separated from a box while crossing
		# every extended face plane. Derive a candidate from the closest
		# segment/box feature, then independently check full support extents.
		# Subtract before rotating. At distant coordinates the two large
		# rotated terms of an affine inverse can erase a sub-millimetre
		# approach to the surface, even when both poses are representable.
		var inverse := box_pose.basis.inverse()
		var center := inverse * (capsule_pose.origin - box_pose.origin)
		var capsule_axis := inverse * capsule_pose.basis.y
		var half_segment: float = _shape_3d.height * 0.5 - _shape_3d.radius
		var local_normal := _segment_box_normal(center - capsule_axis * half_segment,
			center + capsule_axis * half_segment, half)
		if local_normal == Vector3.ZERO: continue
		local_normal = _feature_separating_normal(center, inverse * (end_pose.origin - box_pose.origin),
			capsule_axis, half, local_normal)
		if local_normal != Vector3.ZERO:
			return (box_pose.basis * local_normal).normalized()
	return Vector3.ZERO


# Internal support plane of a projected convex edge. Contact requires a
# finite witness on the side or on a horizontal rim reached by a cap.
class _HullSide:
	var normal: Vector3
	var point: Vector3
	var touches_axis := false
	var rim_travel := INF
	var gap: float
	var guard: float


# Recover a finite point when the XZ outline dropped a peak or valley.
# Native hull construction can move those vertices slightly behind the
# supporting edge. Keep the original 3D positions when slicing its profile.
func _capsule_face_point(heights: Dictionary[Vector2, Vector2], a: Vector2, b: Vector2,
		closest: Vector2, span: Vector2, axis: Vector2, allowance: float) -> Vector3:
	var direction := (b - a).normalized()
	var length := a.distance_to(b)
	var at := (closest - a).dot(direction)
	if allowance <= 0.0 or at <= 0.0 or at >= length: return Vector3.INF
	var profile: Dictionary[Vector2, Vector2] = {}
	for p: Vector2 in heights:
		var offset := p - a
		var along := offset.dot(direction)
		if p == a: along = 0.0
		elif p == b: along = length
		elif along <= 0.0 or along >= length or absf(offset.cross(direction)) > allowance:
			continue
		var interval := heights[p]
		profile[Vector2(along, interval.x)] = p
		profile[Vector2(along, interval.y)] = p
	var outline := Geometry2D.convex_hull(PackedVector2Array(profile.keys()))
	# Each crossing is a convex combination of real vertices. Join it to
	# the original edge at the same station to intersect the capsule axis.
	var base := span.y if span.y < axis.x else span.x
	for i: int in outline.size() - 1:
		var start := outline[i]
		var end := outline[i + 1]
		if start.x == end.x or at < minf(start.x, end.x) or at > maxf(start.x, end.x): continue
		var t := (at - start.x) / (end.x - start.x)
		var y := lerpf(start.y, end.y, t)
		var low := maxf(minf(y, base), axis.x)
		var high := minf(maxf(y, base), axis.y)
		if low > high or y == base: continue
		var height := (low + high) * 0.5
		var xz := closest.lerp(profile[start].lerp(profile[end], t), (height - base) / (y - base))
		if xz.distance_to(closest) <= allowance: return Vector3(xz.x, height, xz.y)
	return Vector3.INF


func _capsule_hull_side(source: RID, hull: Transform3D, shape: CapsuleShape3D,
		pose: Transform3D, contact_limit: float = MARGIN, vertical: float = 0.0) -> _HullSide:
	if not _active or _convex_work_left <= 0 or not _upright_trace_basis(pose.basis) or not pose.is_finite() \
			or not hull.is_finite() or is_zero_approx(hull.basis.determinant()): return null
	var vertices: Variant = PhysicsServer3D.shape_get_data(source)
	if not vertices is PackedVector3Array or vertices.size() < 4 or vertices.size() > _MAX_CAPSULE_HULL_VERTICES: return null
	if not _spend_convex_work(vertices.size()): return null
	# The silhouette gives a candidate side in O(n log n). Keep the vertical
	# intervals of the original points so projection alone cannot invent a hit.
	var heights: Dictionary[Vector2, Vector2] = {}
	var projected := PackedVector2Array()
	var scale := maxf(1.0, pose.origin.length() + hull.origin.length() + shape.radius)
	for vertex: Vector3 in vertices:
		var p := hull.basis * vertex
		if not p.is_finite(): return null
		scale = maxf(scale, (hull.basis.x * vertex.x).length()
			+ (hull.basis.y * vertex.y).length() + (hull.basis.z * vertex.z).length())
		var key := Vector2(p.x, p.z)
		if heights.has(key):
			var interval := heights[key]
			heights[key] = Vector2(minf(interval.x, p.y), maxf(interval.y, p.y))
		else:
			projected.append(key)
			heights[key] = Vector2(p.y, p.y)
	if projected.size() < 3: return null
	var polygon := Geometry2D.convex_hull(projected)
	if polygon.size() < 4: return null
	var center := pose.origin - hull.origin
	var axis := Vector2(center.x, center.z)
	var best := INF
	var closest := Vector2.ZERO
	var edge_index := 0
	var edge_fraction := 0.0
	var span := Vector2.ZERO
	for i: int in polygon.size() - 1:
		var a := polygon[i]
		var b := polygon[i + 1]
		var edge := b - a
		if edge.length_squared() <= 1.0e-12: continue
		var t := clampf((axis - a).dot(edge) / edge.length_squared(), 0.0, 1.0)
		var point := a.lerp(b, t)
		var d := axis.distance_squared_to(point)
		if d >= best: continue
		best = d
		closest = point
		edge_index = i
		edge_fraction = t
		span = heights[a].lerp(heights[b], t)
	if not is_finite(best) or best <= 1.0e-12: return null
	var side := _HullSide.new()
	var n := (axis - closest).normalized()
	if not n.is_normalized(): return null
	side.normal = Vector3(n.x, 0, n.y)
	side.guard = FRACTION_TOLERANCE + scale * 0.0000005
	if not is_finite(side.guard) or side.guard > MARGIN: return null
	# Check the actual maximum over ALL vertices, including those omitted by
	# the 2D hull. The nearest edge must be on the outward support plane.
	var support := -INF
	for v: Vector2 in projected: support = maxf(support, v.dot(n))
	if absf(support - closest.dot(n)) > side.guard: return null
	# The upright tolerance allows tiny basis scale errors. Use the actual
	# directional extent even for a nearly orthonormal transform.
	var radius := shape.radius * (pose.basis.transposed() * side.normal).length()
	side.gap = axis.dot(n) - support - radius
	if not is_finite(side.gap): return null
	var half := shape.height * 0.5 - shape.radius
	var low := maxf(span.x, center.y - half)
	var high := minf(span.y, center.y + half)
	if vertical != 0.0:
		# A vertical sweep can reach a rounded cap before the axis overlaps
		# the wall. Only an actual top/bottom extremum supports both the
		# horizontal normal and the vertical component of the rim normal.
		if not is_finite(vertical): return null
		var up := -signf(vertical)
		var bound := 1 if up > 0.0 else 0
		var a := polygon[edge_index]
		var b := polygon[edge_index + 1]
		var rim := span[bound]
		if edge_fraction < 1.0 and heights[a][bound] != rim: return null
		if edge_fraction > 0.0 and heights[b][bound] != rim: return null
		for interval: Vector2 in heights.values():
			if up * (interval[bound] - rim) > 0.0: return null
		# Reconstruct a point on the original segment in scalar precision.
		# Without a basis transform there is no float32 rotation error in
		# this distance, even if the projected gap is smaller than the guard.
		var dx := pose.origin.x - hull.origin.x - lerpf(a.x, b.x, edge_fraction)
		var dz := pose.origin.z - hull.origin.z - lerpf(a.y, b.y, edge_fraction)
		var squared := dx * dx + dz * dz
		var distance := sqrt(squared)
		var translated_only := hull.basis == Basis.IDENTITY and pose.basis == Basis.IDENTITY
		var uncertainty := scale * 1.0e-12 if translated_only else side.guard
		if distance + uncertainty >= minf(radius, shape.radius) or absf(radius - shape.radius) > side.guard: return null
		var rise := sqrt(shape.radius * shape.radius - squared)
		var height := up * (pose.origin.y - hull.origin.y - rim) - half
		if height <= rise or height - absf(vertical) > rise: return null
		var normal := (side.normal * distance + Vector3.UP * (up * rise)).normalized()
		if not normal.is_normalized(): return null
		# Bound support using the entire outline, including discarded points.
		var extent := shape.radius * (pose.basis.transposed() * normal).length()
		var lateral := axis.dot(n) - support
		if lateral <= side.guard or absf(distance - lateral) > side.guard: return null
		side.gap = lateral * normal.dot(side.normal) + height * absf(normal.y) - extent
		if not is_finite(side.gap) or side.gap <= side.guard: return null
		side.point = hull.origin + Vector3(closest.x, rim, closest.y)
		side.normal = normal
		if not side.point.is_finite(): return null
		# Stop at the inflated cap, not a margin divided by a near-zero
		# approach speed. The two orthogonal supports bound the entire hull.
		var skin := maxf(radius, shape.radius) + MARGIN + side.guard
		side.rim_travel = maxf(0.0, height - sqrt(skin * skin - lateral * lateral))
	elif low <= high:
		side.point = hull.origin + Vector3(closest.x, (low + high) * 0.5, closest.y)
		side.touches_axis = side.point.is_finite()
	elif contact_limit > 0.0 and polygon.size() - 1 < projected.size():
		# Spend only the remaining clearance. The support plane itself
		# still controls separation and the upper bound on travel.
		var allowance := minf(MARGIN, contact_limit - side.gap) - side.guard
		var point := _capsule_face_point(heights, polygon[edge_index], polygon[edge_index + 1],
			closest, span, Vector2(center.y - half, center.y + half), allowance)
		side.point = hull.origin + point
		side.touches_axis = side.point.is_finite()
	return side


func _capsule_hull_trace_contact(source: RID, hull: Transform3D, shape: CapsuleShape3D,
		pose: Transform3D, motion: Vector3, fractions: PackedFloat32Array, initial_skin: bool) -> Dictionary:
	if not initial_skin and motion.x == 0.0 and motion.z == 0.0:
		var rim := _capsule_hull_side(source, hull, shape, pose, MARGIN, motion.y * fractions[1])
		if rim == null or not is_finite(rim.rim_travel) or -motion.dot(rim.normal) <= FRACTION_TOLERANCE: return {}
		var safe := maxf(0.0, rim.rim_travel / absf(motion.y) - FRACTION_TOLERANCE)
		return {"normal": rim.normal, "point": rim.point, "safe_fraction": minf(fractions[0], safe)}
	var occupied := pose.translated(motion * fractions[1])
	var side := _capsule_hull_side(source, hull, shape, occupied)
	if side == null or not side.touches_axis or side.gap > MARGIN: return {}
	if initial_skin and side.gap < -MARGIN: return {}
	var safe := float(fractions[0])
	if not initial_skin:
		var approach := -motion.dot(side.normal)
		if not is_finite(approach) or approach <= FRACTION_TOLERANCE: return {}
		var start_gap := side.gap + (pose.origin - occupied.origin).dot(side.normal)
		if not is_finite(start_gap) or start_gap <= side.guard: return {}
		# Even a native safe fraction can lie inside. Check a finite
		# feature at the actual crossing before accepting a deeper endpoint.
		if side.gap < -MARGIN:
			var crossing := pose.translated(motion * (start_gap / approach))
			var witness := _capsule_hull_side(source, hull, shape, crossing)
			if witness == null or not witness.touches_axis or absf(witness.gap) > witness.guard \
					or witness.normal.dot(side.normal) < 1.0 - FRACTION_TOLERANCE: return {}
			side.point = witness.point
		# A certified plane can only shorten the original safe fraction.
		safe = minf(safe, maxf(0.0, (start_gap - MARGIN - side.guard) / approach - FRACTION_TOLERANCE))
	return {"normal": side.normal, "point": side.point, "safe_fraction": safe}


func _capsule_box_support_gap(center: Vector3, axis: Vector3, half: Vector3, normal: Vector3) -> float:
	var half_segment: float = _shape_3d.height * 0.5 - _shape_3d.radius
	return center.dot(normal) - half.dot(normal.abs()) - _shape_3d.radius \
		- half_segment * absf(normal.dot(axis))


func _feature_separating_normal(center: Vector3, endpoint: Vector3, axis: Vector3,
		half: Vector3, closest: Vector3) -> Vector3:
	var gap := _capsule_box_support_gap(center, axis, half, closest)
	if gap < 0.0: return Vector3.ZERO
	if gap <= MARGIN * 8.0 and (center - endpoint).dot(closest) > FRACTION_TOLERANCE:
		return closest
	# A box edge/corner has a cone of real support normals. Conservative
	# native occupancy can precede closest-feature contact on a tilted beam.
	# Search that cone, retaining the same independent full-support gap and
	# approach checks; never enlarge the accepted clearance or guess a plane.
	var target_gap := minf(MARGIN * 2.0, gap * 0.5)
	if target_gap <= 0.0: return Vector3.ZERO
	for component: int in 3:
		if absf(closest[component]) <= FRACTION_TOLERANCE: continue
		var face := Vector3.ZERO
		face[component] = signf(closest[component])
		if _capsule_box_support_gap(center, axis, half, face) >= target_gap: continue
		var low := 0.0
		var high := 1.0
		for iteration: int in _FEATURE_PLANE_STEPS:
			var fraction := (low + high) * 0.5
			var normal := face.lerp(closest, fraction).normalized()
			if _capsule_box_support_gap(center, axis, half, normal) >= target_gap: high = fraction
			else: low = fraction
		var normal := face.lerp(closest, high).normalized()
		var clearance := _capsule_box_support_gap(center, axis, half, normal)
		if clearance >= 0.0 and clearance <= MARGIN * 8.0 \
				and (center - endpoint).dot(normal) > FRACTION_TOLERANCE:
			return normal
	return Vector3.ZERO


func _segment_box_normal(a: Vector3, b: Vector3, half: Vector3) -> Vector3:
	var point := _segment_box_point(a, b, half)
	if not point.is_finite(): return Vector3.ZERO
	var offset := point - point.clamp(-half, half)
	var squared := offset.length_squared()
	return offset.normalized() if squared > 1.0e-12 and is_finite(squared) else Vector3.ZERO


func _segment_box_point(a: Vector3, b: Vector3, half: Vector3) -> Vector3:
	# Squared segment/AABB distance is quadratic between the six slab
	# crossings. At most eight bounds and seven interval minima suffice.
	var direction := b - a
	var bounds: Array[float] = [0.0, 1.0]
	for axis: int in 3:
		if absf(direction[axis]) < 1.0e-12: continue
		for side: float in [-1.0, 1.0]:
			var t: float = (half[axis] * side - a[axis]) / direction[axis]
			if t > 0.0 and t < 1.0: bounds.append(t)
	bounds.sort()
	var best := INF
	var result := Vector3.ZERO
	for interval: int in bounds.size() - 1:
		var low := bounds[interval]
		var high := bounds[interval + 1]
		var middle := a + direction * ((low + high) * 0.5)
		var quadratic := 0.0
		var linear := 0.0
		for axis: int in 3:
			if absf(middle[axis]) <= half[axis]: continue
			var edge: float = half[axis] * signf(middle[axis])
			quadratic += direction[axis] * direction[axis]
			linear += direction[axis] * (a[axis] - edge)
		var t := clampf(-linear / quadratic, low, high) if quadratic > 0.0 else low
		var point := a + direction * t
		var delta := point - point.clamp(-half, half)
		var squared := delta.length_squared()
		if squared < best:
			best = squared
			result = point
	return result if is_finite(best) else Vector3.INF


func _motion_endpoint_normal(endpoint: Vector3, query: PhysicsShapeQueryParameters3D) -> Vector3:
	query.transform = Transform3D(Basis(_orientation), endpoint) * _transform_3d
	var rest := _space_3d.get_rest_info(query)
	# Empty metadata may use a separately verified geometric support plane.
	# Malformed nonempty metadata still fails closed in move_3d.
	var rid: Variant = rest.get("rid")
	var point: Variant = rest.get("point")
	var normal: Variant = rest.get("normal")
	if not rid is RID or not rid.is_valid() or _excluded.has(rid): return Vector3.ZERO
	if not point is Vector3 or not point.is_finite(): return Vector3.ZERO
	if not normal is Vector3 or not normal.is_finite() or not normal.is_normalized(): return Vector3.ZERO
	return normal


func _has_reservation_peer(held: Array[RID]) -> bool:
	if held.is_empty(): return not _reservation_peers.is_empty()
	for rid: RID in _reservation_peers:
		if not held.has(rid): return true
	return false


func _reserve_entity_motion(position: Vector3, motion: Vector3, reserved_rids: Array[RID]) -> PhysicsTestMotionResult3D:
	# Every continuous callback sees the same immutable Q1. A double-length
	# sweep reserves half the approach clearance. The caller retains the
	# unconsumed tangent and rechecks it against all peers and static geometry.
	if not _is_moving_entity.is_valid(): return null
	# The optional local world must contain every reservation witness, including
	# after a previous slide/recovery changed the remaining motion. Refuse that
	# optional result rather than querying an incomplete private projection.
	if is_finite(_native_discovery_limit) \
			and position.length() + motion.length() * 2.0 + MARGIN > _native_discovery_limit:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return PhysicsTestMotionResult3D.new()
	# Only the extra peer sweep can be elided. Use the effective movement
	# mask here, after prediction exclusions. Private retry worlds remap
	# layers and have no registry, so they retain the full native path.
	if _prepare_reservations.is_valid() and not _has_reservation_peer(reserved_rids): return null
	var parameters := PhysicsTestMotionParameters3D.new()
	parameters.from = Transform3D(Basis(_orientation), position)
	parameters.motion = motion * 2.0
	parameters.margin = MARGIN
	var excluded := _excluded.duplicate()
	excluded.append_array(reserved_rids)
	for index: int in MAX_SWEEP_CONTACTS:
		parameters.exclude_bodies = excluded
		var contact := PhysicsTestMotionResult3D.new()
		if not PhysicsServer3D.body_test_motion(_body, parameters, contact): return null
		if contact.get_collision_count() <= 0: break
		var rid := contact.get_collider_rid()
		if not rid.is_valid() or excluded.has(rid): break
		if _is_moving_entity.call(rid):
			var normal := contact.get_collision_normal()
			var fraction := contact.get_collision_safe_fraction()
			if not normal.is_finite() or not normal.is_normalized() or not is_finite(fraction) or fraction < 0.0 or fraction > 1.0: break
			if motion.dot(normal) < -FRACTION_TOLERANCE: return contact
		# Nonapproaching contacts must not pin a tangent or a separating move.
		excluded.append(rid)
	_log_contact_invalid("move_3d_reservation_exhausted", _shape_3d, position, motion)
	_error("SYNC_PHYSICS_CONTACT_INVALID")
	return PhysicsTestMotionResult3D.new()


func _reservation_start_normal(position: Vector3, motion: Vector3, target: PhysicsTestMotionResult3D) -> Vector3:
	# Use the separating plane at Q1, not the rotated normal at a future
	# capsule impact. Two peers sharing the same tangent must share that plane.
	var capsule_normal := _capsule_reservation_normal(position, target)
	if capsule_normal != Vector3.ZERO: return capsule_normal
	var parameters := PhysicsTestMotionParameters3D.new()
	parameters.from = Transform3D(Basis(_orientation), position)
	parameters.margin = motion.length() * 2.0 + MARGIN
	parameters.recovery_as_collision = true
	parameters.max_collisions = 32
	var excluded := _excluded.duplicate()
	for index: int in MAX_SWEEP_CONTACTS:
		parameters.exclude_bodies = excluded
		var contact := PhysicsTestMotionResult3D.new()
		if not PhysicsServer3D.body_test_motion(_body, parameters, contact) or contact.get_collision_count() <= 0: break
		var normal := Vector3.ZERO
		var retry := false
		for collision: int in contact.get_collision_count():
			var rid := contact.get_collider_rid(collision)
			if rid == target.get_collider_rid():
				normal = contact.get_collision_normal(collision)
			elif rid.is_valid() and not excluded.has(rid):
				excluded.append(rid)
				retry = true
		# The margin probe must isolate this peer: recovery against a nearby
		# floor/wall would rotate its normal away from the original Q1 pose.
		if not retry: return normal
	return Vector3.ZERO


func _capsule_reservation_normal(position: Vector3, target: PhysicsTestMotionResult3D) -> Vector3:
	# A large native recovery margin can rotate a peer normal through nearby
	# terrain even when that terrain is absent from the reported contacts.
	# Upright capsules have an exact Q1 separating plane from their axial segments.
	if not _shape_3d is CapsuleShape3D: return Vector3.ZERO
	var source := Transform3D(Basis(_orientation), position) * _transform_3d
	var rid := target.get_collider_rid()
	var index := target.get_collider_shape()
	if not rid.is_valid() or index < 0 or index >= PhysicsServer3D.body_get_shape_count(rid): return Vector3.ZERO
	var shape := PhysicsServer3D.body_get_shape(rid, index)
	if not shape.is_valid() or PhysicsServer3D.shape_get_type(shape) != PhysicsServer3D.SHAPE_CAPSULE: return Vector3.ZERO
	var data: Variant = PhysicsServer3D.shape_get_data(shape)
	if not data is Dictionary or not data.has("radius") or not data.has("height"): return Vector3.ZERO
	var radius := float(data.radius)
	var height := float(data.height)
	var other: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
			* PhysicsServer3D.body_get_shape_transform(rid, index)
	if not source.is_finite() or not other.is_finite() or not _upright_trace_basis(source.basis) \
			or not _upright_trace_basis(other.basis) or not is_finite(radius) or not is_finite(height) \
			or radius <= 0.0 or height < radius * 2.0: return Vector3.ZERO
	var half_segments: float = (_shape_3d.height + height) * .5 - _shape_3d.radius - radius
	var separation := source.origin - other.origin
	var closest := separation - Vector3.UP * clampf(separation.y, -half_segments, half_segments)
	var distance := closest.length()
	if not is_finite(distance) or distance <= 0.0 or distance < _shape_3d.radius + radius: return Vector3.ZERO
	return closest / distance


func _recovery_path_clear(start: Vector3, end: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _shape_3d
	query.transform = Transform3D(Basis(_orientation), start) * _transform_3d
	query.motion = end - start
	query.collision_mask = _mask
	query.margin = 0.0
	var excluded := _excluded.duplicate()
	for rid: RID in _references:
		if _is_moving_entity.call(rid): excluded.append(rid)
	query.exclude = excluded
	# A resting floor may be shallowly touching at the start. The existing
	# static recovery budget handles it; never authorize deeper containment.
	var fractions := _space_3d.cast_motion(query)
	if fractions.size() != 2 or fractions[0] < 1.0: return false
	query.transform.origin += query.motion
	query.motion = Vector3.ZERO
	return _space_3d.intersect_shape(query, 1).is_empty()


func _refine_motion_end(position: Vector3, travel: Vector3,
		query: PhysicsShapeQueryParameters3D) -> Vector3:
	# Native swept contact can report a travel endpoint inside the floor (for
	# example y=0.742602 for a 1.6-high capsule). Never commit that penetration.
	# Keep the last checked free pose; refinement cannot exceed native travel
	# or enlarge the separate initial-overlap recovery budget.
	var basis := Basis(_orientation)
	var endpoint := position + travel
	query.transform = Transform3D(basis, endpoint) * _transform_3d
	var hits := _space_3d.intersect_shape(query, 1)
	if hits.is_empty(): return endpoint
	var safe := position
	var low := 0.0
	var high := 1.0
	var remaining := MAX_MOTION_REFINEMENTS
	# On downward slides, try one dyadic sample about a skin width below
	# the start. This is only a hint, never a free pose or a new tolerance.
	if travel.y <= -8.0 * MARGIN and query.shape is CapsuleShape3D and hits[0].collider is StaticBody3D:
		var levels := clampi(floori(log(-travel.y / MARGIN) / log(2.0)), 3, 6)
		var fraction := 1.0 / (1 << levels)
		var sample := position + travel * fraction
		query.transform = Transform3D(basis, sample) * _transform_3d
		var near := _space_3d.intersect_shape(query, 1)
		if not near.is_empty() and near[0].rid == hits[0].rid and near[0].shape == hits[0].shape:
			var shape := PhysicsServer3D.body_get_shape(hits[0].rid, hits[0].shape)
			# Under fixed translation the overlap set of two convex shapes is
			# an interval. Only skip blocked midpoints inside that same box.
			if shape.is_valid() and PhysicsServer3D.shape_get_type(shape) == PhysicsServer3D.SHAPE_BOX:
				high = fraction
				remaining -= levels
	for iteration: int in remaining:
		var middle := (low + high) * 0.5
		var candidate := position + travel * middle
		query.transform = Transform3D(basis, candidate) * _transform_3d
		if candidate.is_finite() and _space_3d.intersect_shape(query, 1).is_empty():
			low = middle
			safe = candidate
		else: high = middle
	return safe


func move_2d(position: Vector2, velocity: Vector2, delta: float) -> MotionResult2D:
	if not _active: return null
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(_prediction_excluded_layers): return null
	if _prediction_excluded_layers == 0:
		return _move_2d(position, velocity, delta)
	var original_mask := _mask
	_mask &= ~_prediction_excluded_layers
	var result := _move_2d(position, velocity, delta)
	_mask = original_mask
	return result

func _move_2d(position: Vector2, velocity: Vector2, delta: float) -> MotionResult2D:
	if not _active: return null
	if _frame_2d != null:
		if not _backend_ready_2d(): return null
		_error("SYNC_COLLISION_UNSUPPORTED")
		return null
	if _frame != null:
		if not _backend_ready(): return null
		_error("SYNC_COLLISION_UNSUPPORTED")
		return null
	if _space_2d == null or _shape_2d == null or not position.is_finite() or not velocity.is_finite() or not is_finite(delta) or delta <= 0.0:
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var result := MotionResult2D.new()
	result.position = position
	result.velocity = velocity
	var initial := PhysicsShapeQueryParameters2D.new()
	initial.shape = _shape_2d
	initial.transform = Transform2D(_rotation, position) * _transform_2d
	initial.collision_mask = _mask
	initial.exclude = _excluded
	initial.margin = 0.0
	if not _space_2d.intersect_shape(initial, 1).is_empty():
		_error("SYNC_PHYSICS_INITIAL_OVERLAP")
		return null
	var remainder := velocity * delta
	for index: int in _slides:
		if remainder.length_squared() < 1.0e-12: break
		var query := PhysicsShapeQueryParameters2D.new()
		query.shape = _shape_2d
		query.transform = Transform2D(_rotation, result.position) * _transform_2d
		query.motion = remainder
		query.margin = MARGIN
		query.collision_mask = _mask
		query.exclude = _excluded
		var fractions := _space_2d.cast_motion(query)
		if fractions.size() != 2:
			_error("SYNC_PHYSICS_QUERY_FAILED")
			return null
		result.position += remainder * fractions[0]
		if fractions[0] >= 1.0: break
		query.transform.origin += remainder * fractions[1]
		query.motion = Vector2.ZERO
		var contact := _space_2d.get_rest_info(query)
		if not contact.get("normal") is Vector2:
			_error("SYNC_PHYSICS_CONTACT_INVALID")
			return null
		var normal: Vector2 = contact["normal"]
		result.grounded = result.grounded or normal.dot(Vector2.UP) >= cos(_floor_angle)
		result.velocity = result.velocity.slide(normal)
		remainder = (remainder * (1.0 - fractions[0])).slide(normal)
	return result


func sweep_3d(from: Vector3, to: Vector3, radius: float) -> SweepHit3D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _active: return null
	if _frame != null:
		if not is_finite(radius) or radius <= 0.0:
			_error("SYNC_COLLISION_UNSUPPORTED")
			return null
		var profile := CollisionProfile3D.new()
		profile.shape = SphereShape3D.new()
		profile.shape.radius = radius
		var trace := _backend_trace(profile, Transform3D(Basis.IDENTITY, from), to - from)
		if trace == null: return null
		var hit := SweepHit3D.new()
		hit.hit = trace.hit
		hit.fraction = trace.fraction
		hit.position = trace.end_position
		if trace.contact != null:
			hit.normal = trace.contact.normal
			hit.entity = trace.contact.entity
		return hit
	if _space_3d == null or not from.is_finite() or not to.is_finite() or not is_finite(radius) or radius < 0.0:
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	_convex_work_left = _MAX_CONVEX_WORK
	var result := SweepHit3D.new()
	result.position = to
	var excluded := _excluded.duplicate()
	var contacts: Array[Dictionary] = []
	# Query each hit body once. Choosing the backend's first contact makes equal
	# fractions depend on insertion order, which is not a protocol identity.
	for index: int in MAX_SWEEP_CONTACTS + 1:
		var candidate := _sweep_contact(from, to, radius, excluded)
		if candidate.has("error"):
			_error(str(candidate.error))
			return null
		if candidate.is_empty(): break
		if index == MAX_SWEEP_CONTACTS:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		var rid: Variant = candidate.get("rid")
		if not rid is RID or not rid.is_valid() or rid in excluded:
			_error("SYNC_PHYSICS_CONTACT_INVALID")
			return null
		var key := _contact_key(candidate)
		if key.is_empty():
			_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
			return null
		candidate["stable_key"] = key
		contacts.append(candidate)
		excluded.append(rid)
	if contacts.is_empty(): return result
	var first_fraction := 1.0
	for candidate: Dictionary in contacts:
		first_fraction = minf(first_fraction, float(candidate.fraction))
	var contact: Dictionary = {}
	for candidate: Dictionary in contacts:
		if float(candidate.fraction) > first_fraction + FRACTION_TOLERANCE: continue
		if contact.is_empty() or str(candidate.stable_key) < str(contact.stable_key):
			contact = candidate
	result.hit = true
	result.fraction = float(contact.fraction)
	result.normal = contact["normal"]
	result.position = contact.get("position", contact.get("point", from.lerp(to, result.fraction)))
	var reference: EntityRef = _references.get(contact.get("rid", RID()))
	result.entity = reference.copy() if reference != null else null
	return result


func _sweep_contact(from: Vector3, to: Vector3, radius: float, excluded: Array[RID]) -> Dictionary:
	var contact: Dictionary
	var fraction := 0.0
	if radius == 0.0:
		var ray := PhysicsRayQueryParameters3D.create(from, to, _mask, excluded)
		ray.hit_from_inside = true
		contact = _space_3d.intersect_ray(ray)
		if contact.is_empty(): return {}
		fraction = from.distance_to(contact["position"]) / maxf(from.distance_to(to), 1.0e-12)
	else:
		var sphere := SphereShape3D.new()
		sphere.radius = radius
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = sphere
		query.transform.origin = from
		query.motion = to - from
		query.collision_mask = _mask
		query.exclude = excluded
		query.margin = MARGIN
		var overlap := _space_3d.get_rest_info(query)
		if overlap.is_empty():
			# Deep containment can have no separating normal. It is still a hit;
			# the same zero-normal convention as a ray starting inside is explicit.
			var contained := _space_3d.intersect_shape(query, 1)
			if not contained.is_empty():
				overlap = contained[0].duplicate()
				overlap["normal"] = Vector3.ZERO
				overlap["point"] = from
		if not overlap.is_empty():
			contact = overlap
			fraction = 0.0
		else:
			var local_excluded := excluded.duplicate()
			var sphere_recovery_checked := false
			var pose := Transform3D(Basis.IDENTITY, from)
			var motion := to - from
			var last_fractions := PackedFloat32Array()
			for attempt: int in 2:
				query.transform = pose
				query.motion = motion
				query.exclude = local_excluded
				query.margin = MARGIN
				var fractions := _sweep_cast_motion(query)
				if fractions.size() != 2 or not is_finite(fractions[0]) or not is_finite(fractions[1]) \
						or fractions[0] < 0.0 or fractions[0] > fractions[1] or fractions[1] > 1.0:
					return {"error": "SYNC_PHYSICS_QUERY_FAILED"}
				if fractions[0] >= 1.0: return {}
				last_fractions = fractions
				fraction = fractions[0]
				query.transform.origin = from.lerp(to, fractions[1])
				query.motion = Vector3.ZERO
				contact = _sweep_rest_info(query)
				if contact.is_empty():
					contact = _recover_trace_contact(query, pose, motion, fractions)
				if contact.has("error"):
					if contact.error == "SYNC_PHYSICS_CONTACT_INVALID":
						_log_contact_invalid("sweep_3d_recovery_invalid", sphere, from, motion, fractions, query)
					return contact
				if contact.has("safe_fraction"):
					var certified: float = contact.safe_fraction
					if not is_finite(certified) or certified < 0.0 or certified > fraction:
						_log_contact_invalid("sweep_3d_invalid_safe_fraction", sphere, from, motion, fractions, query)
						return {"error": "SYNC_PHYSICS_CONTACT_INVALID"}
					fraction = certified
				if contact.is_empty() and not sphere_recovery_checked:
					sphere_recovery_checked = true
					var equivalent := CapsuleShape3D.new()
					equivalent.radius = radius
					equivalent.height = radius * 2.0
					var separated := _capsule_separated_bodies(equivalent, pose, motion, local_excluded)
					if not separated.is_empty():
						local_excluded.append_array(separated)
						continue
				if contact.is_empty():
					# Match the starting-containment convention in sweep_3d when a real
					# overlapping collider at the unsafe pose has no static rest manifold.
					var unsafe_hits := _space_3d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
					if unsafe_hits.size() > MAX_SWEEP_CONTACTS:
						return {"error": "SYNC_PHYSICS_QUERY_BUDGET"}
					if not unsafe_hits.is_empty():
						unsafe_hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
						for candidate: Dictionary in unsafe_hits:
							var cand_rid: Variant = candidate.get("rid")
							if not cand_rid is RID or not cand_rid.is_valid() or cand_rid in local_excluded: continue
							if _contact_key(candidate).is_empty(): continue
							contact = candidate.duplicate()
							contact["normal"] = Vector3.ZERO
							contact["point"] = from.lerp(to, fraction)
							break
				break
			if contact.is_empty():
				_log_contact_invalid("sweep_3d_no_contact", sphere, from, motion, last_fractions, query)
				return {"error": "SYNC_PHYSICS_CONTACT_INVALID"}
	if contact.is_empty() or not contact.get("normal") is Vector3 or not (contact.get("normal") as Vector3).is_finite():
		_log_contact_invalid("sweep_3d_invalid_contact", null, from, to - from)
		return {"error": "SYNC_PHYSICS_CONTACT_INVALID"}
	contact["fraction"] = fraction
	return contact


func _sweep_cast_motion(query: PhysicsShapeQueryParameters3D) -> PackedFloat32Array:
	return _space_3d.cast_motion(query)


func _sweep_rest_info(query: PhysicsShapeQueryParameters3D) -> Dictionary:
	return _space_3d.get_rest_info(query)


func _contact_key(contact: Dictionary) -> String:
	var reference: EntityRef = _references.get(contact.get("rid", RID()))
	var shape: int = int(contact.get("shape", 0))
	if reference != null:
		return "entity:%s:shape:%010d" % [reference._key(), shape]
	var collider: Variant = contact.get("collider")
	if collider == null and contact.get("collider_id") is int:
		collider = instance_from_id(contact.collider_id)
	if collider is Node and collider.is_inside_tree():
		return "scenery:%s:shape:%010d" % [str(collider.get_path()), shape]
	return ""


## Trace the selected authored shape without applying a movement algorithm.
## profile=-1 uses the Step's selected collider; another index tests clearance.
func trace_3d(from: Vector3, to: Vector3, profile: int = -1) -> PhysicsTrace3D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _active: return null
	var shape := _profile_shape(profile)
	if shape == null: return null
	var offset := _profile_transform(profile)
	if _frame != null:
		var selected := CollisionProfile3D.new()
		selected.shape = shape
		selected.transform = offset
		return _backend_trace(selected, Transform3D(Basis(_orientation), from), to - from)
	return _trace_shape(from, to, shape, Transform3D(Basis(_orientation), from) * offset,
		Basis(_orientation) * offset.origin)


## Axis-aligned asymmetric bounds, relative to the model's position.
func trace_box_3d(from: Vector3, to: Vector3, minimum: Vector3, maximum: Vector3) -> PhysicsTrace3D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _active: return null
	var shape := _box(minimum, maximum)
	if shape == null: return null
	if _frame != null:
		var profile := CollisionProfile3D.new()
		profile.shape = shape
		profile.transform.origin = (minimum + maximum) * 0.5
		return _backend_trace(profile, Transform3D(Basis.IDENTITY, from), to - from)
	var offset := (minimum + maximum) * 0.5
	return _trace_shape(from, to, shape, Transform3D(Basis.IDENTITY, from + offset), offset)


## Test the configured 2D shape using the callback-entry rotation/local offset.
func trace_2d(from: Vector2, to: Vector2, profile: int = -1) -> PhysicsTrace2D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _ready_2d(): return null
	var shape := _profile_shape_2d(profile)
	if shape == null: return null
	var offset := _profile_transform_2d(profile)
	if _frame_2d != null:
		var selected := CollisionProfile2D.new()
		selected.shape = shape
		selected.transform = offset
		return _backend_trace_2d(selected, Transform2D(_rotation, from), to - from)
	return _trace_shape_2d(from, to, shape, Transform2D(_rotation, from) * offset)


func trace_box_2d(from: Vector2, to: Vector2, minimum: Vector2, maximum: Vector2) -> PhysicsTrace2D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _ready_2d(): return null
	var shape := _rectangle_2d(minimum, maximum)
	if shape == null: return null
	var offset := minimum + (maximum - minimum) * 0.5
	if _frame_2d != null:
		var selected := CollisionProfile2D.new()
		selected.shape = shape
		selected.transform.origin = offset
		return _backend_trace_2d(selected, Transform2D(0.0, from), to - from)
	return _trace_shape_2d(from, to, shape, Transform2D(0.0, from + offset))


func sweep_2d(from: Vector2, to: Vector2, radius: float) -> SweepHit2D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _ready_2d(): return null
	if not from.is_finite() or not to.is_finite() or not (to - from).is_finite() or not is_finite(radius) or radius < 0.0:
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if radius == 0.0:
		if _frame_2d != null:
			_error("SYNC_COLLISION_UNSUPPORTED")
			return null
		return _ray_2d(from, to)
	var profile := CollisionProfile2D.new()
	profile.shape = CircleShape2D.new()
	profile.shape.radius = radius
	var trace := _backend_trace_2d(profile, Transform2D(0.0, from), to - from) if _frame_2d != null \
		else _trace_shape_2d(from, to, profile.shape, Transform2D(0.0, from))
	if trace == null: return null
	var result := SweepHit2D.new()
	result.hit = trace.hit
	result.fraction = trace.fraction
	result.position = trace.end_position
	if trace.contact != null:
		result.normal = trace.contact.normal
		result.entity = trace.contact.entity
	return result


func _ray_2d(from: Vector2, to: Vector2) -> SweepHit2D:
	_ensure_scope_2d()
	var result := SweepHit2D.new()
	result.position = to
	var point := PhysicsPointQueryParameters2D.new()
	point.position = from
	point.collision_mask = _mask
	point.exclude = _excluded
	var initial := _space_2d.intersect_point(point, MAX_SWEEP_CONTACTS + 1)
	if initial.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return null
	if not initial.is_empty():
		initial.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
		var contact := _decode_contact_2d(initial[0])
		if contact == null: return null
		result.hit = true
		result.fraction = 0.0
		result.position = from
		result.entity = contact.entity
		return result
	if from == to: return result
	var ray := PhysicsRayQueryParameters2D.create(from, to, _mask, _excluded.duplicate())
	ray.hit_from_inside = true
	var best_key := ""
	for index: int in MAX_SWEEP_CONTACTS + 1:
		var native := _space_2d.intersect_ray(ray)
		if native.is_empty(): break
		if index == MAX_SWEEP_CONTACTS:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		var contact := _decode_contact_2d(native)
		var rid: RID = native.get("rid", RID())
		if contact == null: return null
		if not rid.is_valid() or rid in ray.exclude:
			_error("SYNC_PHYSICS_CONTACT_INVALID")
			return null
		var fraction := from.distance_to(contact.position) / from.distance_to(to)
		var key := _contact_key(native)
		if not result.hit or fraction < result.fraction - FRACTION_TOLERANCE \
				or absf(fraction - result.fraction) <= FRACTION_TOLERANCE and key < best_key:
			result.hit = true
			result.fraction = fraction
			result.position = contact.position
			result.normal = contact.normal
			result.entity = contact.entity
			best_key = key
		var excluded := ray.exclude
		excluded.append(rid)
		ray.exclude = excluded
	return result


func contents_2d(position: Vector2) -> int:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return -1
	if not _ready_2d(): return -1
	if not position.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return -1
	if _frame_2d != null:
		var value: Variant = _backend_2d.call("contents", position, _frame_2d)
		if not _backend_ready_2d(): return -1
		if not value is int or value < 0 or value > 4294967295:
			_error("SYNC_COLLISION_RESULT_INVALID")
			return -1
		return value
	_ensure_scope_2d()
	var point := PhysicsPointQueryParameters2D.new()
	point.position = position
	point.collision_mask = _mask
	point.exclude = _excluded
	point.collide_with_areas = true
	var contacts := _space_2d.intersect_point(point, MAX_SWEEP_CONTACTS + 1)
	if contacts.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return -1
	var result := 0
	for native: Dictionary in contacts:
		var contact := _decode_contact_2d(native)
		if contact == null: return -1
		result |= contact.contents
	return result


func carrier_2d(reference: EntityRef) -> PhysicsContact2D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _ready_2d() or reference == null: return null
	if _frame_2d != null:
		for collider: CollisionCollider2D in _frame_2d.colliders():
			if collider.contact.entity.equals(reference): return collider.contact
		return null
	_ensure_scope_2d()
	for rid: RID in _references:
		if not _references[rid].equals(reference) or rid in _excluded: continue
		var contact: PhysicsContact2D = _collider_contact_2d.call(rid) if _collider_contact_2d.is_valid() else null
		if contact == null: return null
		if PhysicsServer2D.body_get_space(rid) != _query_space \
				or (PhysicsServer2D.body_get_collision_layer(rid) & _mask) == 0: return null
		return contact
	return null


func _profile_shape_2d(profile: int) -> Shape2D:
	if profile == -1 and CollisionProfile2D._supported(_shape_2d): return _shape_2d
	if profile >= 0 and profile < _profiles_2d.size(): return _profiles_2d[profile].shape
	_error("SYNC_PHYSICS_PROFILE_INVALID")
	return null


func _profile_transform_2d(profile: int) -> Transform2D:
	return _transform_2d if profile == -1 else _profiles_2d[profile].transform


func overlap_2d(position: Vector2, profile: int = -1) -> PhysicsOverlap2D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _ready_2d(): return null
	var shape := _profile_shape_2d(profile)
	if shape == null: return null
	var offset := _profile_transform_2d(profile)
	if _frame_2d != null:
		var selected := CollisionProfile2D.new()
		selected.shape = shape
		selected.transform = offset
		return _backend_overlap_2d(selected, Transform2D(_rotation, position))
	return _overlap_shape_2d(shape, Transform2D(_rotation, position) * offset)


## World-axis-aligned bounds relative to position; independent of entity rotation.
func overlap_box_2d(position: Vector2, minimum: Vector2, maximum: Vector2) -> PhysicsOverlap2D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _ready_2d(): return null
	var shape := _rectangle_2d(minimum, maximum)
	if shape == null: return null
	var centre := minimum + (maximum - minimum) * 0.5
	if _frame_2d != null:
		var selected := CollisionProfile2D.new()
		selected.shape = shape
		selected.transform.origin = centre
		return _backend_overlap_2d(selected, Transform2D(0.0, position))
	return _overlap_shape_2d(shape, Transform2D(0.0, position + centre))


func _rectangle_2d(minimum: Vector2, maximum: Vector2) -> RectangleShape2D:
	if not minimum.is_finite() or not maximum.is_finite() or minimum.x >= maximum.x or minimum.y >= maximum.y:
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var size := maximum - minimum
	if not size.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if not _boxes_2d.has(size):
		if _boxes_2d.size() >= 16:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		var rectangle := RectangleShape2D.new()
		rectangle.size = size
		_boxes_2d[size] = rectangle
	return _boxes_2d[size]


func _ready_2d() -> bool:
	if not _active: return false
	if _frame_2d != null: return _backend_ready_2d()
	if _source_current_2d.is_valid() and not _source_current_2d.call():
		_error("SYNC_PHYSICS_FRAME_RETIRED")
		return false
	if _space_2d == null:
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return false
	return true


func _overlap_shape_2d(shape: Shape2D, pose: Transform2D) -> PhysicsOverlap2D:
	var query := _prepare_shape_query_2d(shape, pose)
	if query == null: return null
	query.collide_with_areas = true
	var contacts := _space_2d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
	if contacts.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return null
	contacts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
	var result := PhysicsOverlap2D.new()
	for native: Dictionary in contacts:
		var contact := _decode_contact_2d(native)
		if contact == null: return null
		result.contacts.append(contact)
		result.contents |= contact.contents
		result.blocked = result.blocked or not contact.is_volume
	return result if _ready_2d() else null


func _prepare_shape_query_2d(shape: Shape2D, pose: Transform2D) -> PhysicsShapeQueryParameters2D:
	if not _ready_2d(): return null
	if shape == null or not pose.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	_ensure_scope_2d()
	if _shape_query_2d == null: _shape_query_2d = PhysicsShapeQueryParameters2D.new()
	_shape_query_2d.shape = shape
	_shape_query_2d.transform = pose
	_shape_query_2d.motion = Vector2.ZERO
	_shape_query_2d.margin = 0.0
	_shape_query_2d.collision_mask = _mask
	_shape_query_2d.exclude = _excluded
	_shape_query_2d.collide_with_bodies = true
	_shape_query_2d.collide_with_areas = false
	return _shape_query_2d


func _ensure_scope_2d() -> void:
	if _foreign_bodies_2d.is_valid():
		_excluded.append_array(_foreign_bodies_2d.call())
		_foreign_bodies_2d = Callable()


func _decode_contact_2d(native: Dictionary) -> PhysicsContact2D:
	var key := _contact_key(native)
	if key.is_empty():
		_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
		return null
	var rid: RID = native.get("rid", RID())
	var result: PhysicsContact2D = _collider_contact_2d.call(rid) if _collider_contact_2d.is_valid() else null
	if result == null:
		if _references.has(rid):
			_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
			return null
		var collider: Object = native.get("collider")
		if collider == null and native.get("collider_id") is int: collider = instance_from_id(native.collider_id)
		if not collider is CollisionObject2D or not collider.is_inside_tree():
			_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
			return null
		result = PhysicsContact2D.new()
		result.transform = collider.global_transform
		result.is_volume = collider is Area2D
		result.surface_id = StringName(key)
		var surface: Variant = collider.get_meta("gamewave_surface") if collider.has_meta("gamewave_surface") else null
		if surface != null:
			if not surface is PhysicsSurface2D or not surface.is_valid():
				_error("SYNC_PHYSICS_SURFACE_INVALID")
				return null
			if not surface.id.is_empty(): result.surface_id = surface.id
			result.surface_flags = surface.flags
			result.contents = surface.contents
	result.shape_index = int(native.get("shape", 0))
	result.position = native.get("point", native.get("position", Vector2.ZERO))
	result.normal = native.get("normal", Vector2.ZERO)
	if not result.transform.is_finite() or not result.linear_velocity.is_finite() or not is_finite(result.angular_velocity):
		_error("SYNC_PHYSICS_CONTACT_INVALID")
		return null
	if not result.position.is_finite() or not result.normal.is_finite():
		_log_contact_invalid("decode_contact_non_finite")
		_error("SYNC_PHYSICS_CONTACT_INVALID")
		return null
	return result


func overlap_3d(position: Vector3, profile: int = -1) -> PhysicsOverlap3D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _active: return null
	var shape := _profile_shape(profile)
	if shape == null: return null
	if _frame != null:
		var selected := CollisionProfile3D.new()
		selected.shape = shape
		selected.transform = _profile_transform(profile)
		return _backend_overlap(selected, Transform3D(Basis(_orientation), position))
	return _overlap_shape(shape, Transform3D(Basis(_orientation), position) * _profile_transform(profile))


func overlap_box_3d(position: Vector3, minimum: Vector3, maximum: Vector3) -> PhysicsOverlap3D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if not _active: return null
	var shape := _box(minimum, maximum)
	if shape == null: return null
	if _frame != null:
		var profile := CollisionProfile3D.new()
		profile.shape = shape
		profile.transform.origin = (minimum + maximum) * 0.5
		return _backend_overlap(profile, Transform3D(Basis.IDENTITY, position))
	return _overlap_shape(shape, Transform3D(Basis.IDENTITY, position + (minimum + maximum) * 0.5))


## Bitwise union of game-authored contents at a point, including Area3D volumes.
## -1 denotes failure; valid masks occupy only the unsigned low 32 bits.
func contents_3d(position: Vector3) -> int:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return -1
	if not _active: return -1
	if _frame != null:
		if not position.is_finite():
			_error("SYNC_PHYSICS_QUERY_FAILED")
			return -1
		if not _backend_ready(): return -1
		var flags: Variant = _backend.call("contents", position, _frame)
		if not _backend_ready(): return -1
		if not flags is int or flags < 0 or flags > 4294967295:
			_error("SYNC_COLLISION_RESULT_INVALID")
			return -1
		return flags
	if _space_3d == null or not position.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return -1
	var query := PhysicsPointQueryParameters3D.new()
	query.position = position
	query.collision_mask = _mask
	query.exclude = _excluded
	query.collide_with_areas = true
	var contacts := _space_3d.intersect_point(query, MAX_SWEEP_CONTACTS + 1)
	if contacts.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return -1
	var contents := 0
	for native: Dictionary in contacts:
		var contact := _decode_contact(native)
		if contact == null: return -1
		contents |= contact.contents
	return contents


## Resolve a retained ground reference against this Step's query projection.
## Absent/retired references return null; RID/Node identity never reaches games.
func carrier(reference: EntityRef) -> PhysicsContact3D:
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if _frame != null:
		if not _active or not _backend_ready(): return null
		for collider: CollisionCollider3D in _frame.colliders():
			if collider.contact.entity.equals(reference): return collider.contact
		return null
	if not _active or reference == null or not _collider_contact.is_valid(): return null
	for rid: RID in _references:
		if not _references[rid].equals(reference) or rid in _excluded: continue
		# Resolve current ownership before touching a possibly retired native RID.
		var contact: PhysicsContact3D = _collider_contact.call(rid)
		if contact == null: return null
		if PhysicsServer3D.body_get_space(rid) != _query_space \
				or (PhysicsServer3D.body_get_collision_layer(rid) & _mask) == 0: return null
		return contact
	return null


func _profile_shape(profile: int) -> Shape3D:
	if profile == -1 and CollisionProfile3D._supported(_shape_3d): return _shape_3d
	if profile >= 0 and profile < _profiles.size(): return _profiles[profile].shape
	_error("SYNC_PHYSICS_PROFILE_INVALID")
	return null


func _profile_transform(profile: int) -> Transform3D:
	return _transform_3d if profile == -1 else _profiles[profile].transform


func _box(minimum: Vector3, maximum: Vector3) -> BoxShape3D:
	if not minimum.is_finite() or not maximum.is_finite() or minimum.x >= maximum.x \
			or minimum.y >= maximum.y or minimum.z >= maximum.z:
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var size := maximum - minimum
	if not size.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if not _boxes.has(size):
		if _boxes.size() >= 16:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		var shape := BoxShape3D.new()
		shape.margin = 0.0
		shape.size = size
		_boxes[size] = shape
	return _boxes[size]


func _prepare_shape_query(shape: Shape3D, pose: Transform3D) -> PhysicsShapeQueryParameters3D:
	if _space_3d == null or shape == null or not pose.origin.is_finite() or not pose.basis.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if _shape_query == null: _shape_query = PhysicsShapeQueryParameters3D.new()
	_shape_query.shape = shape
	_shape_query.transform = pose
	_shape_query.motion = Vector3.ZERO
	_shape_query.collision_mask = _mask
	_shape_query.exclude = _excluded
	_shape_query.margin = 0.0
	_shape_query.collide_with_bodies = true
	_shape_query.collide_with_areas = false
	return _shape_query


func _overlap_shape(shape: Shape3D, pose: Transform3D) -> PhysicsOverlap3D:
	var query := _prepare_shape_query(shape, pose)
	if query == null: return null
	query.collide_with_areas = true
	var contacts := _space_3d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
	if contacts.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return null
	contacts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
	var result := PhysicsOverlap3D.new()
	for native: Dictionary in contacts:
		var contact := _decode_contact(native)
		if contact == null: return null
		result.contacts.append(contact)
		result.contents |= contact.contents
		result.blocked = result.blocked or not contact.is_volume
	return result


func _trace_shape(from: Vector3, to: Vector3, shape: Shape3D, pose: Transform3D,
		origin_offset: Vector3 = Vector3.ZERO) -> PhysicsTrace3D:
	if not from.is_finite() or not to.is_finite() or not (to - from).is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var query := _prepare_shape_query(shape, pose)
	if query == null: return null
	_convex_work_left = _MAX_CONVEX_WORK
	var result := PhysicsTrace3D.new()
	result.end_position = to
	var initial := _space_3d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
	if initial.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return null
	if not initial.is_empty():
		initial.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
		result.hit = true
		result.start_solid = true
		result.fraction = 0.0
		result.end_position = from
		result.contact = _decode_contact(initial[0])
		if result.contact == null: return null
		# A convex blocker overlapping both endpoints covers the whole linear
		# sweep. Never claim this for a concave triangle mesh or an Area3D.
		query.transform.origin += to - from
		var ending := _space_3d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
		if ending.size() > MAX_SWEEP_CONTACTS:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		for first: Dictionary in initial:
			for last: Dictionary in ending:
				if _contact_key(first) == _contact_key(last) and _convex_contact(first): result.all_solid = true
		return result
	if from == to: return result
	var excluded := _excluded.duplicate()
	var best_key := ""
	var capsule_recovery_checked := false
	for index: int in MAX_SWEEP_CONTACTS + 1:
		query.transform = pose
		query.exclude = excluded
		query.motion = to - from
		query.margin = MARGIN
		var fractions := _space_3d.cast_motion(query)
		if fractions.size() != 2 or not is_finite(fractions[0]) or not is_finite(fractions[1]) \
				or fractions[0] < 0.0 or fractions[0] > fractions[1] or fractions[1] > 1.0:
			_error("SYNC_PHYSICS_QUERY_FAILED")
			return null
		if fractions[0] >= 1.0: break
		if index == MAX_SWEEP_CONTACTS:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		query.transform.origin += (to - from) * fractions[1]
		query.motion = Vector3.ZERO
		var native := _space_3d.get_rest_info(query)
		if native.is_empty():
			native = _recover_trace_contact(query, pose, to - from, fractions)
		if native.is_empty() and shape is CapsuleShape3D and not capsule_recovery_checked:
			capsule_recovery_checked = true
			# Retry the original sweep, not just its unconfirmed prefix. Removing
			# a proven-disjoint body must not hide a later wall or ceiling.
			var separated := _capsule_separated_bodies(shape, pose, to - from, excluded)
			if not separated.is_empty():
				excluded.append_array(separated)
				continue
		var held_at_start := false
		if native.is_empty() and shape is CapsuleShape3D:
			# A sub-pixel initial contact can be missed by the zero-margin
			# overlap query. Keep the pose only with a real native skin witness.
			native = _capsule_start_contact(shape, pose, excluded)
			if not native.is_empty():
				fractions = PackedFloat32Array([0.0, 0.0])
				held_at_start = true
		if native.has("error"):
			_error(native.error)
			return null
		if native.has("safe_fraction"):
			var certified: float = native.safe_fraction
			if not is_finite(certified) or certified < 0.0 or certified > fractions[0]:
				_log_contact_invalid("trace_3d_invalid_safe_fraction", shape, from, to - from, fractions, query)
				_error("SYNC_PHYSICS_CONTACT_INVALID")
				return null
			fractions[0] = certified
		if native.is_empty() and shape is BoxShape3D:
			# A sweep without a contact can be a false positive. Verify the
			# whole path up to any confirmed hit, including the suffix
			# beyond this unconfirmed fraction.
			break
		var rid: Variant = native.get("rid")
		if not rid is RID or not rid.is_valid() or rid in excluded or not native.get("normal") is Vector3 \
				or not native.normal.is_finite() or not native.normal.is_normalized():
			_log_contact_invalid("trace_3d_no_contact", shape, from, to - from, fractions, query)
			_error("SYNC_PHYSICS_CONTACT_INVALID")
			return null
		var key := _contact_key(native)
		if key.is_empty():
			_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
			return null
		if not result.hit or fractions[0] < result.fraction - FRACTION_TOLERANCE \
				or (absf(fractions[0] - result.fraction) <= FRACTION_TOLERANCE and key < best_key):
			result.hit = true
			result.fraction = fractions[0]
			result.end_position = from.lerp(to, result.fraction)
			result.contact = _decode_contact(native)
			if result.contact == null: return null
			best_key = key
		if held_at_start: return result
		excluded.append(rid)
	if shape is BoxShape3D:
		# A later native hit does not exclude an ignored near-start thin wall.
		# Verify the entire prefix even when that later hit's endpoint is clear.
		return _recover_box_trace(from, to, shape, pose, origin_offset, result if result.hit else null)
	return result


func _capsule_start_contact(shape: CapsuleShape3D, pose: Transform3D, excluded: Array[RID]) -> Dictionary:
	if not _upright_trace_basis(pose.basis): return {}
	# Increasing radius and full height by r and 2r preserves the capsule's
	# axis segment: this is exactly the existing MARGIN skin, not extra travel.
	var skin := CapsuleShape3D.new()
	skin.radius = shape.radius + MARGIN
	skin.height = shape.height + MARGIN * 2.0
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = skin
	probe.transform = pose
	probe.collision_mask = _mask
	probe.exclude = excluded
	probe.margin = 0.0
	var candidates := _space_3d.intersect_shape(probe, MAX_SWEEP_CONTACTS + 1)
	if candidates.size() > MAX_SWEEP_CONTACTS: return {}
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
	probe.collision_mask = 1
	probe.exclude = []
	for candidate: Dictionary in candidates:
		var isolated := _isolate_trace_candidate(candidate)
		if isolated == null: continue
		var rest := isolated.get_rest_info(probe)
		if rest.is_empty() and not isolated.intersect_shape(probe, 1).is_empty():
			rest = _capsule_box_trace_contact(candidate, shape, pose, Vector3.ZERO,
				PackedFloat32Array([0.0, 0.0]), true)
		if rest.is_empty(): continue
		if not rest.get("point") is Vector3 or not rest.point.is_finite() \
				or not rest.get("normal") is Vector3 or not rest.normal.is_finite() \
				or not rest.normal.is_normalized(): return {"error": "SYNC_PHYSICS_CONTACT_INVALID"}
		var contact := candidate.duplicate()
		contact["point"] = rest.get("point")
		contact["normal"] = rest.get("normal")
		return contact
	return {}


func _capsule_separated_bodies(shape: CapsuleShape3D, pose: Transform3D,
		motion: Vector3, excluded: Array[RID]) -> Array[RID]:
	var separated: Array[RID] = []
	# Deliberately narrow certificate: an upright capsule and finite boxes or convex hulls
	# separated on a supporting axis for the WHOLE translation. Other geometry stays on
	# the existing fail-closed path. Exact axis checks avoid tilted support loss.
	if not _upright_trace_basis(pose.basis): return separated
	var probe_shape := BoxShape3D.new()
	probe_shape.size = Vector3(shape.radius * 2.0, shape.height, shape.radius * 2.0) \
		+ motion.abs() + Vector3.ONE * MARGIN * 16.0
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = probe_shape
	probe.transform = Transform3D(Basis.IDENTITY, pose.origin + motion * 0.5)
	if not probe_shape.size.is_finite() or not probe.transform.is_finite(): return separated
	probe.collision_mask = _mask
	probe.exclude = excluded
	probe.margin = 0.0
	# Discovery need not be complete: only certified bodies are ever excluded.
	# Swept bounds also find floors reached during horizontal motion. They
	# do not certify clearance by sampling the endpoints or the false fraction.
	var candidates := _space_3d.intersect_shape(probe, MAX_SWEEP_CONTACTS + 1)
	if candidates.size() > MAX_SWEEP_CONTACTS: return separated
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
	var visited: Array[RID] = []
	var work := 0
	for candidate: Dictionary in candidates:
		var rid: RID = candidate.get("rid", RID())
		if not rid.is_valid() or rid in excluded or rid in visited or _contact_key(candidate).is_empty(): continue
		visited.append(rid)
		var count := PhysicsServer3D.body_get_shape_count(rid)
		work += count
		if work > MAX_SWEEP_CONTACTS: break
		var body: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
		if not body.is_finite() or is_zero_approx(body.basis.determinant()): continue
		var clear := count > 0
		# Native exclusion is per BODY, so every sibling must pass (including
		# disabled shapes: the server API exposes no disabled-state getter).
		for index: int in count:
			var source := PhysicsServer3D.body_get_shape(rid, index)
			var local := PhysicsServer3D.body_get_shape_transform(rid, index)
			var shape_type := PhysicsServer3D.shape_get_type(source)
			if shape_type == PhysicsServer3D.SHAPE_CONVEX_POLYGON:
				if body != Transform3D.IDENTITY and local.origin != Vector3.ZERO:
					clear = false
					break
				var side := _capsule_hull_side(source, body * local, shape, pose, 0.0)
				# A single support plane must clear both ends and every
				# interpolated pose, including rounding along a diagonal.
				if side == null or not (side.gap + minf(0.0, motion.dot(side.normal)) \
						> side.guard + motion.length() * 0.0000005):
					clear = false
					break
				continue
			if shape_type == PhysicsServer3D.SHAPE_CYLINDER:
				if not local.is_finite() or is_zero_approx(local.basis.determinant()) \
						or not _capsule_cylinder_separated(shape, pose, motion, body, local, source):
					clear = false
					break
				continue
			if shape_type != PhysicsServer3D.SHAPE_BOX \
					or not local.is_finite() or is_zero_approx(local.basis.determinant()):
				clear = false
				break
			var half: Vector3 = PhysicsServer3D.shape_get_data(source)
			# Scalar arithmetic stays double precision: a float32 composed
			# transform at a large origin can manufacture a tiny positive gap.
			if not half.is_finite() or half.x <= 0.0 or half.y <= 0.0 or half.z <= 0.0 \
					or not _capsule_box_axis_separated(shape, pose, motion, body, local, half):
				clear = false
				break
		if clear: separated.append(rid)
	return separated


func _capsule_cylinder_separated(shape: CapsuleShape3D, pose: Transform3D, motion: Vector3,
		body: Transform3D, local: Transform3D, source: RID) -> bool:
	var data: Variant = PhysicsServer3D.shape_get_data(source)
	if not data is Dictionary: return false
	var cyl_r: float = float(data.get("radius", -1.0))
	var cyl_h: float = float(data.get("height", -1.0))
	if not is_finite(cyl_r) or not is_finite(cyl_h) or cyl_r <= 0.0 or cyl_h <= 0.0: return false
	var cyl_basis := body.basis * local.basis
	if not cyl_basis.is_finite(): return false
	var sx := cyl_basis.x.length()
	var sy := cyl_basis.y.length()
	var sz := cyl_basis.z.length()
	if not is_finite(sx) or not is_finite(sy) or not is_finite(sz) or sx <= 0.0 or sy <= 0.0 or sz <= 0.0: return false
	var ux := cyl_basis.x / sx
	var uy := cyl_basis.y / sy
	var uz := cyl_basis.z / sz
	var unit_basis := Basis(ux, uy, uz)
	if not unit_basis.is_equal_approx(unit_basis.orthonormalized()): return false
	# Restrict to upright cylinders so vertical slab and XZ disk separation are exact.
	var tilt := maxf(absf(uy.x), absf(uy.z))
	if tilt > 1.0e-5 or absf(absf(uy.y) - 1.0) > 1.0e-5: return false
	var ox := float(body.origin.x) + float(body.basis.x.x) * float(local.origin.x) \
		+ float(body.basis.y.x) * float(local.origin.y) + float(body.basis.z.x) * float(local.origin.z)
	var oy := float(body.origin.y) + float(body.basis.x.y) * float(local.origin.x) \
		+ float(body.basis.y.y) * float(local.origin.y) + float(body.basis.z.y) * float(local.origin.z)
	var oz := float(body.origin.z) + float(body.basis.x.z) * float(local.origin.x) \
		+ float(body.basis.y.z) * float(local.origin.y) + float(body.basis.z.z) * float(local.origin.z)
	var endpoint := pose.origin + motion
	if not endpoint.is_finite() or not is_finite(ox) or not is_finite(oy) or not is_finite(oz): return false
	var eff_r := cyl_r * maxf(sx, sz)
	var eff_half_h := cyl_h * 0.5 * sy
	var cap_r := float(shape.radius) * maxf(pose.basis.x.length(), pose.basis.z.length())
	var cap_half_h := float(shape.height) * 0.5
	var max_scale := maxf(sx, maxf(sy, sz))
	var max_coord := maxf(
		maxf(absf(pose.origin.x), maxf(absf(pose.origin.y), absf(pose.origin.z))),
		maxf(absf(endpoint.x), maxf(absf(endpoint.y), absf(endpoint.z))))
	max_coord = maxf(max_coord, maxf(absf(ox), maxf(absf(oy), absf(oz))))
	var body_mag := 0.0 if body == Transform3D.IDENTITY else maxf(absf(body.origin.x), maxf(absf(body.origin.y), absf(body.origin.z)))
	var local_mag := 0.0 if body == Transform3D.IDENTITY else (absf(local.origin.x) + absf(local.origin.y) + absf(local.origin.z)) * max_scale
	var mag := maxf(max_coord, body_mag) + local_mag + eff_r + eff_half_h + cap_r + cap_half_h + 1.0
	var guard := FRACTION_TOLERANCE + mag * 0.0000005
	if not is_finite(guard): return false
	var guard_y := guard + eff_r * tilt
	var y0 := float(pose.origin.y) - oy
	var y1 := float(endpoint.y) - oy
	if minf(y0, y1) > cap_half_h + eff_half_h + guard_y \
			or maxf(y0, y1) < -(cap_half_h + eff_half_h + guard_y):
		return true
	var guard_xz := guard + eff_half_h * tilt
	var x0 := float(pose.origin.x) - ox
	var z0 := float(pose.origin.z) - oz
	var dx := float(endpoint.x) - float(pose.origin.x)
	var dz := float(endpoint.z) - float(pose.origin.z)
	var len_sq := dx * dx + dz * dz
	var t := 0.0
	if len_sq > 1.0e-18:
		t = clampf(-(x0 * dx + z0 * dz) / len_sq, 0.0, 1.0)
	var cx := x0 + t * dx
	var cz := z0 + t * dz
	var dist := sqrt(cx * cx + cz * cz)
	return is_finite(dist) and dist > cap_r + eff_r + guard_xz


func _capsule_box_axis_separated(shape: CapsuleShape3D, pose: Transform3D, motion: Vector3,
		body: Transform3D, local: Transform3D, half: Vector3) -> bool:
	# A translated local origin would introduce float32 cancellation before
	# certification. Keep one original translation and the native composed basis.
	if body != Transform3D.IDENTITY and local.origin != Vector3.ZERO: return false
	var box := body * local
	var endpoint := pose.origin + motion
	var axes: Array[Vector3] = [Vector3.RIGHT, Vector3.UP, Vector3.BACK,
		box.basis.x.normalized(), box.basis.y.normalized(), box.basis.z.normalized()]
	var inverse := box.affine_inverse()
	var segment := inverse.basis * pose.basis.y * (shape.height * 0.5 - shape.radius)
	# These float32 features only propose axes. Each proposal must independently
	# separate the complete translated capsule using the scalar support bounds.
	for position: Vector3 in [pose.origin, endpoint, pose.origin.lerp(endpoint, 0.5)]:
		var center := inverse * position
		var normal := _segment_box_normal(center - segment, center + segment, half)
		if normal != Vector3.ZERO: axes.append((inverse.basis.transposed() * normal).normalized())
	for axis: Vector3 in axes:
		if not axis.is_finite() or not axis.is_normalized(): continue
		var extent := 0.0
		var capsule_squared := 0.0
		var capsule_axis := 0.0
		for column: int in 3:
			var box_component := 0.0
			var capsule_component := 0.0
			for row: int in 3:
				box_component += float(box.basis[column][row]) * float(axis[row])
				capsule_component += float(pose.basis[column][row]) * float(axis[row])
			extent += absf(box_component) * float(half[column])
			capsule_squared += capsule_component * capsule_component
			if column == 1: capsule_axis = capsule_component
		var support := shape.radius * sqrt(capsule_squared) \
			+ (shape.height * 0.5 - shape.radius) * absf(capsule_axis)
		var first := 0.0
		var last := 0.0
		var magnitude := extent + support + 1.0
		var rounding := 0.0
		var increasing := false
		var decreasing := false
		for row: int in 3:
			var direction: float = float(motion[row]) * float(axis[row])
			increasing = increasing or direction > 0.0
			decreasing = decreasing or direction < 0.0
		for row: int in 3:
			first += (float(pose.origin[row]) - float(box.origin[row])) * float(axis[row])
			last += (float(endpoint[row]) - float(box.origin[row])) * float(axis[row])
			var inputs := absf(pose.origin[row]) + absf(endpoint[row]) + absf(box.origin[row])
			magnitude += inputs * absf(axis[row])
			if increasing and decreasing and motion[row] != 0.0:
				rounding += inputs * absf(axis[row]) * 0.0000002
		# Same-direction projected components are monotone between the float32
		# endpoints. Opposing components need an intermediate rounding enclosure.
		var guard := magnitude * 0.000000000001 + rounding
		if is_finite(guard) and is_finite(first) and is_finite(last) \
				and (minf(first, last) > extent + support + guard \
				or maxf(first, last) < -extent - support - guard): return true
	return false


func _upright_trace_basis(basis: Basis) -> bool:
	return basis.is_finite() and basis.x.y == 0.0 and basis.z.y == 0.0 \
		and basis.y == Vector3.UP and basis.is_equal_approx(basis.orthonormalized())


func _box_clearance_query(shape: BoxShape3D, pose: Transform3D) -> PhysicsShapeQueryParameters3D:
	if _clearance_query == null: _clearance_query = PhysicsShapeQueryParameters3D.new()
	_clearance_query.shape = shape
	_clearance_query.transform = pose
	_clearance_query.motion = Vector3.ZERO
	_clearance_query.margin = 0.0
	_clearance_query.collision_mask = _mask
	_clearance_query.exclude = _excluded
	return _clearance_query


func _set_box_prefix(points: PackedVector3Array, motion: Vector3) -> void:
	var vertices := points.duplicate()
	for point: Vector3 in points: vertices.append(point + motion)
	_swept_box_query.shape.points = vertices


func _box_trace_candidates(endpoint: PhysicsShapeQueryParameters3D, candidates: Array[Dictionary],
		box: BoxShape3D, start: Transform3D, end: Transform3D, separated: Dictionary[String, bool]) -> Error:
	# Static hull and primitive SAT can round differently at a touching face.
	# Preserve candidates from both observations instead of trusting either alone.
	candidates.assign(_space_3d.intersect_shape(_swept_box_query, MAX_SWEEP_CONTACTS + 1))
	var ending := _space_3d.intersect_shape(endpoint, MAX_SWEEP_CONTACTS + 1)
	if candidates.size() > MAX_SWEEP_CONTACTS or ending.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return ERR_INVALID_DATA
	var keys: Dictionary[String, bool] = {}
	var occupied: Dictionary[String, bool] = {}
	for candidate: Dictionary in candidates: keys[_contact_key(candidate)] = true
	for candidate: Dictionary in ending:
		occupied[_contact_key(candidate)] = true
		var key := _contact_key(candidate)
		if not keys.has(key):
			candidates.append(candidate)
			keys[key] = true
	if candidates.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return ERR_INVALID_DATA
	# Hull construction can protrude across a tangentially separated face.
	# A strict separating axis proves the entire translated box is clear
	# of that original shape, including intermediate positions.
	for index: int in range(candidates.size() - 1, -1, -1):
		var key := _contact_key(candidates[index])
		if key.is_empty(): continue
		if not separated.has(key):
			if separated.size() >= MAX_SWEEP_CONTACTS:
				_error("SYNC_PHYSICS_QUERY_BUDGET")
				return ERR_INVALID_DATA
			separated[key] = not occupied.has(key) and (_axis_aligned_box_separated(candidates[index], box, start, end) \
				or _convex_box_separated(candidates[index], box, start, end))
		elif occupied.has(key):
			# An original primitive hit anywhere on this trace invalidates a
			# whole-path separation certificate and its future speculative work.
			separated[key] = false
		if separated[key]: candidates.remove_at(index)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
	return OK


func _axis_aligned_box_separated(candidate: Dictionary, box: BoxShape3D, start: Transform3D, end: Transform3D) -> bool:
	if start.basis != Basis.IDENTITY or end.basis != Basis.IDENTITY: return false
	var rid: RID = candidate.get("rid", RID())
	var index := int(candidate.get("shape", -1))
	if not rid.is_valid() or index < 0 or rid in _excluded: return false
	var source := PhysicsServer3D.body_get_shape(rid, index)
	if not source.is_valid() or PhysicsServer3D.shape_get_type(source) != PhysicsServer3D.SHAPE_BOX: return false
	var pose: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
	if pose.basis != Basis.IDENTITY or PhysicsServer3D.body_get_shape_transform(rid, index) != Transform3D.IDENTITY: return false
	var half: Vector3 = PhysicsServer3D.shape_get_data(source)
	if not pose.is_finite() or not half.is_finite() or half[half.min_axis_index()] <= 0.0: return false
	for axis: int in 3:
		# World axis coordinates are monotone along the sweep. Keep the gap
		# arithmetic in scalar float64: a float32 Vector3 subtraction can round
		# a genuine sub-micrometre gap down to contact, or vice versa.
		var first: float = float(start.origin[axis])
		var last: float = float(end.origin[axis])
		var center: float = float(pose.origin[axis])
		var extent: float = float(half[axis]) + float(box.size[axis]) * 0.5
		var guard: float = (absf(first) + absf(last) + absf(center) + extent + 1.0) * (64.0 * 2.220446049250313e-16)
		if is_finite(guard) and (minf(first, last) - center - extent > guard \
				or center - maxf(first, last) - extent > guard): return true
	return false


func _convex_box_separated(candidate: Dictionary, box: BoxShape3D, start: Transform3D, end: Transform3D) -> bool:
	if not _active or _convex_work_left <= _CONVEX_CONTACT_RESERVE: return false
	var rid: RID = candidate.get("rid", RID())
	var index := int(candidate.get("shape", -1))
	if not rid.is_valid() or index < 0 or rid in _excluded: return false
	var source := PhysicsServer3D.body_get_shape(rid, index)
	if not source.is_valid() or PhysicsServer3D.shape_get_type(source) != PhysicsServer3D.SHAPE_CONVEX_POLYGON: return false
	var vertices: Variant = PhysicsServer3D.shape_get_data(source)
	if not vertices is PackedVector3Array: return false
	var read_work := mini(vertices.size(), _MAX_CONVEX_CONTACT_VERTICES)
	if _convex_work_left - read_work < _CONVEX_CONTACT_RESERVE:
		_convex_work_left = _CONVEX_CONTACT_RESERVE
		return false
	_convex_work_left -= read_work
	if vertices.size() < 4 or vertices.size() > _MAX_CONVEX_SEPARATION_VERTICES: return false
	# Do not certify a float32 relative transform. Cancellation after rotating or
	# translating a collider at a large world origin can fabricate a positive gap.
	if PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) != Transform3D.IDENTITY \
			or PhysicsServer3D.body_get_shape_transform(rid, index) != Transform3D.IDENTITY \
			or start.basis != Basis.IDENTITY or end.basis != Basis.IDENTITY \
			or not start.is_finite() or not end.is_finite(): return false
	for point: Vector3 in vertices:
		if not point.is_finite(): return false
	var half := box.size * .5
	var axes := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	for axis: Vector3 in axes:
		if _box_axis_separates(vertices, half, start.origin, end.origin, axis): return true
	for a: int in vertices.size() - 1:
		for b: int in range(a + 1, vertices.size()):
			if _convex_work_left <= _CONVEX_CONTACT_RESERVE: return false
			var edge: Vector3 = vertices[b] - vertices[a]
			for axis: Vector3 in axes:
				if _box_axis_separates(vertices, half, start.origin, end.origin, edge.cross(axis)): return true
			for c: int in range(b + 1, vertices.size()):
				if _convex_work_left <= _CONVEX_CONTACT_RESERVE: return false
				if _box_axis_separates(vertices, half, start.origin, end.origin, edge.cross(vertices[c] - vertices[a])): return true
	return false


func _box_axis_separates(points: PackedVector3Array, half: Vector3, start: Vector3, end: Vector3, axis: Vector3) -> bool:
	if not axis.is_finite() or axis.length_squared() < 1.0e-12: return false
	if _convex_work_left - points.size() < _CONVEX_CONTACT_RESERVE:
		_convex_work_left = _CONVEX_CONTACT_RESERVE
		return false
	_convex_work_left -= points.size()
	# Every multiply/add below is scalar float64. Do not replace these with a
	# Vector3 transform/dot, whose float32 cancellation motivated this recovery.
	var extent: float = float(half.x) * absf(axis.x) + float(half.y) * absf(axis.y) + float(half.z) * absf(axis.z)
	var displacement: float = (float(end.x) - float(start.x)) * axis.x \
		+ (float(end.y) - float(start.y)) * axis.y + (float(end.z) - float(start.z)) * axis.z
	var mixed := int(axis.x != 0.0) + int(axis.y != 0.0) + int(axis.z != 0.0) > 1
	# A single component of lerp+offset is monotone between its checked endpoint
	# coordinates. Mixed axes also need an enclosure of float32 path rounding.
	var uncertainty: float = float(_convex_path_error.x) * absf(axis.x) \
		+ float(_convex_path_error.y) * absf(axis.y) + float(_convex_path_error.z) * absf(axis.z) if mixed else 0.0
	var low := minf(0.0, displacement) - extent - uncertainty
	var high := maxf(0.0, displacement) + extent + uncertainty
	var magnitude := absf(extent) + absf(displacement) + absf(uncertainty) + 1.0
	var minimum := INF
	var maximum := -INF
	for point: Vector3 in points:
		var projection: float = (float(point.x) - float(start.x)) * axis.x \
			+ (float(point.y) - float(start.y)) * axis.y + (float(point.z) - float(start.z)) * axis.z
		if not is_finite(projection): return false
		minimum = minf(minimum, projection)
		maximum = maxf(maximum, projection)
		magnitude = maxf(magnitude, (absf(point.x) + absf(start.x)) * absf(axis.x) \
			+ (absf(point.y) + absf(start.y)) * absf(axis.y) + (absf(point.z) + absf(start.z)) * absf(axis.z))
	# Outward allowance for scalar projection arithmetic, including cancellation.
	var arithmetic_error := magnitude * (64.0 * 2.220446049250313e-16)
	if not is_finite(low) or not is_finite(high) or not is_finite(arithmetic_error): return false
	return low - maximum > arithmetic_error or minimum - high > arithmetic_error


func _recover_box_trace(from: Vector3, to: Vector3, box: BoxShape3D, pose: Transform3D,
		origin_offset: Vector3, original: PhysicsTrace3D = null) -> PhysicsTrace3D:
	_convex_work_left = _MAX_CONVEX_WORK
	# Four float32 path operations plus endpoint conversion; use a wider envelope
	# for mixed-axis projections. Axis-only ranges use endpoint monotonicity.
	_convex_path_error = (from.abs() + to.abs() + origin_offset.abs() + Vector3.ONE) * (16.0 * 5.960464477539063e-8)
	# A translating box sweeps exactly the convex hull of its endpoint boxes.
	# Native static queries avoid cast_motion's near-start distance shortcut.
	# Keep vertices local and the original transform: world-baked hull vertices
	# introduce another rounding path near slanted resting surfaces.
	var determinant := pose.basis.determinant()
	if not is_finite(determinant) or is_zero_approx(determinant):
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var inverse := pose.basis.inverse()
	var endpoint := _box_clearance_query(box, pose)
	var limit := original.fraction if original != null else 1.0
	endpoint.transform.origin = from.lerp(to, limit) + origin_offset
	var local_motion := inverse * (endpoint.transform.origin - pose.origin)
	var bound_size := box.size + local_motion.abs()
	if not inverse.is_finite() or not endpoint.transform.origin.is_finite() \
			or not local_motion.is_finite() or not bound_size.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	# This local-axis bounding box contains the entire swept box, including
	# thin obstacles missed by an endpoint-only check. Empty open space
	# needs no convex-hull construction or scratch contact world.
	if _box_bound_query == null:
		_box_bound_query = PhysicsShapeQueryParameters3D.new()
		_box_bound_query.shape = BoxShape3D.new()
		_box_bound_query.shape.margin = 0.0
	_box_bound_query.shape.size = bound_size
	_box_bound_query.transform = pose
	_box_bound_query.transform.origin += pose.basis * (local_motion * 0.5)
	_box_bound_query.margin = MARGIN
	_box_bound_query.collision_mask = _mask
	_box_bound_query.exclude = _excluded
	if _space_3d.intersect_shape(_box_bound_query, 1).is_empty() \
			and _space_3d.intersect_shape(endpoint, 1).is_empty():
		if original != null: return _finish_box_trace(original, from, to, pose, origin_offset)
		var clear := PhysicsTrace3D.new()
		clear.end_position = to
		return clear
	if _swept_box_query == null:
		_swept_box_query = PhysicsShapeQueryParameters3D.new()
		_swept_box_query.shape = ConvexPolygonShape3D.new()
		_swept_box_query.shape.margin = 0.0
	_swept_box_query.transform = pose
	_swept_box_query.collision_mask = _mask
	_swept_box_query.exclude = _excluded
	var points := PackedVector3Array()
	for x: int in [-1, 1]:
		for y: int in [-1, 1]:
			for z: int in [-1, 1]: points.append(Vector3(x, y, z) * box.size * 0.5)
	_set_box_prefix(points, inverse * (endpoint.transform.origin - pose.origin))
	var candidates: Array[Dictionary] = []
	var separated: Dictionary[String, bool] = {}
	var full_endpoint := endpoint.transform
	if _box_trace_candidates(endpoint, candidates, box, pose, full_endpoint, separated) != OK or not _active: return null
	if candidates.is_empty():
		if original != null: return _finish_box_trace(original, from, to, pose, origin_offset)
		var clear := PhysicsTrace3D.new()
		clear.end_position = to
		return clear
	var low := 0.0
	var high := limit
	for iteration: int in TRACE_CLEARANCE_REFINEMENTS:
		var middle := (low + high) * 0.5
		endpoint.transform.origin = from.lerp(to, middle) + origin_offset
		_set_box_prefix(points, inverse * (endpoint.transform.origin - pose.origin))
		var occupied := _space_3d.intersect_shape(_swept_box_query, 1)
		if occupied.is_empty(): occupied = _space_3d.intersect_shape(endpoint, 1)
		if occupied.is_empty():
			low = middle
		else:
			var key := _contact_key(occupied[0])
			if separated.has(key) and not separated[key]:
				# One already-retained source suffices to block this prefix.
				high = middle
			else:
				# Quantized hulls can expose a source only at a shorter prefix.
				# Certify it before bracketing, not only after the final fraction.
				if _box_trace_candidates(endpoint, candidates, box, pose, full_endpoint, separated) != OK or not _active: return null
				if candidates.is_empty(): low = middle
				else: high = middle
	endpoint.transform.origin = from.lerp(to, high) + origin_offset
	_set_box_prefix(points, inverse * (endpoint.transform.origin - pose.origin))
	if _box_trace_candidates(endpoint, candidates, box, pose, full_endpoint, separated) != OK or not _active: return null
	for candidate: Dictionary in candidates:
		var isolated := _isolate_trace_candidate(candidate)
		if isolated == null: continue
		var witness := PhysicsShapeQueryParameters3D.new()
		witness.shape = box
		witness.transform = endpoint.transform
		witness.collision_mask = 1
		for attempt: int in CONTACT_RECOVERY_STEPS + 1:
			var original_sweep_contact := false
			witness.margin = MARGIN * float(1 << attempt)
			var rest := isolated.get_rest_info(witness)
			if rest.is_empty():
				witness.shape = _swept_box_query.shape
				witness.transform = pose
				rest = isolated.get_rest_info(witness)
				witness.shape = box
				witness.transform = endpoint.transform
			if attempt == CONTACT_RECOVERY_STEPS and not _valid_box_contact(rest, to - from):
				var accepted := pose
				accepted.origin = from.lerp(to, low) + origin_offset
				rest = _convex_box_contact(candidate, box, accepted, endpoint.transform, to - from)
				if not _valid_box_contact(rest, to - from):
					# A native free-prefix hull can miss a near-start finite corner.
					# A verified crossing over the original sweep may supply its
					# real contact, but cannot authorize advancing to that prefix.
					var sweep_endpoint := pose
					sweep_endpoint.origin = to + origin_offset
					rest = _convex_box_contact(candidate, box, pose, sweep_endpoint, to - from)
					if _valid_box_contact(rest, to - from): original_sweep_contact = true
			if not _valid_box_contact(rest, to - from): continue
			var observed := candidate.duplicate()
			observed["normal"] = rest.normal
			observed["point"] = rest.point
			var result := PhysicsTrace3D.new()
			result.hit = true
			result.fraction = 0.0 if original_sweep_contact else low
			result.end_position = from.lerp(to, result.fraction)
			result.contact = _decode_contact(observed)
			if result.contact == null: return null
			return _finish_box_trace(result, from, to, pose, origin_offset)
	if _convex_work_left != 0:
		_log_contact_invalid("trace_box_3d_no_contact", box, from, to - from)
	_error("SYNC_PHYSICS_QUERY_BUDGET" if _convex_work_left == 0 else "SYNC_PHYSICS_CONTACT_INVALID")
	return null


func _valid_box_contact(contact: Dictionary, motion: Vector3) -> bool:
	return contact.get("normal") is Vector3 and contact.normal.is_finite() \
		and contact.normal.is_normalized() and contact.get("point") is Vector3 \
		and contact.point.is_finite() and motion.dot(contact.normal) < 0.0


func _convex_box_contact(candidate: Dictionary, box: BoxShape3D, accepted: Transform3D,
		occupied: Transform3D, motion: Vector3) -> Dictionary:
	# Native SAT may report occupancy but clip against an adjacent, almost
	# coplanar support face and produce no manifold. Recover only a real convex
	# supporting triangle crossed by the box, retaining the checked free prefix.
	if not _active or _convex_work_left <= 0: return {}
	var rid: RID = candidate.get("rid", RID())
	var index := int(candidate.get("shape", -1))
	if not rid.is_valid() or index < 0 or rid in _excluded: return {}
	var source := PhysicsServer3D.body_get_shape(rid, index)
	if not source.is_valid() or PhysicsServer3D.shape_get_type(source) != PhysicsServer3D.SHAPE_CONVEX_POLYGON: return {}
	var vertices: Variant = PhysicsServer3D.shape_get_data(source)
	if not vertices is PackedVector3Array or vertices.size() < 4 or vertices.size() > _MAX_CONVEX_CONTACT_VERTICES: return {}
	var transform: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
		* PhysicsServer3D.body_get_shape_transform(rid, index)
	if not transform.is_finite() or not accepted.is_finite() or not occupied.is_finite() \
			or not accepted.basis.is_equal_approx(occupied.basis) \
			or not occupied.basis.is_equal_approx(occupied.basis.orthonormalized()): return {}
	var points := PackedVector3Array()
	var center := Vector3.ZERO
	if not _spend_convex_work(vertices.size()): return {}
	for vertex: Vector3 in vertices:
		var point := transform * vertex
		if not point.is_finite(): return {}
		points.append(point)
		center += point / float(vertices.size())
	var half := box.size * 0.5
	for a: int in points.size() - 2:
		for b: int in range(a + 1, points.size() - 1):
			for c: int in range(b + 1, points.size()):
				if not _spend_convex_work(1 + points.size()): return {}
				var normal := (points[b] - points[a]).cross(points[c] - points[a])
				if not normal.is_finite() or normal.length_squared() < 1.0e-12: continue
				normal = normal.normalized()
				if not normal.is_normalized(): continue
				if normal.dot(center - points[a]) > 0.0: normal = -normal
				if motion.dot(normal) >= 0.0: continue
				var plane := Plane(normal, points[a])
				var supporting := true
				for point: Vector3 in points:
					if plane.distance_to(point) > FRACTION_TOLERANCE:
						supporting = false
						break
				if not supporting: continue
				var extent := half.dot((occupied.basis.transposed() * normal).abs())
				var gap := plane.distance_to(accepted.origin) - extent
				var penetration := plane.distance_to(occupied.origin) - extent
				if not is_finite(gap) or not is_finite(penetration) or gap < -FRACTION_TOLERANCE \
						or gap > MARGIN * 8.0 or penetration > FRACTION_TOLERANCE: continue
				# A support plane alone is insufficient: clip its finite triangle
				# at the occupied pose, then at the actual plane-crossing pose.
				# This also observes a thin corner passed before the final pose.
				var poses: Array[Transform3D] = [occupied]
				var advance := -(occupied.origin - accepted.origin).dot(normal)
				if is_finite(advance) and advance > 0.0:
					var crossing := occupied
					crossing.origin = accepted.origin.lerp(occupied.origin, clampf(gap / advance, 0.0, 1.0))
					poses.append(crossing)
				for witness: Transform3D in poses:
					var inverse := witness.affine_inverse()
					var polygon := PackedVector3Array([inverse * points[a], inverse * points[b], inverse * points[c]])
					for axis: int in 3:
						for side: float in [-1.0, 1.0]:
							var direction := Vector3.ZERO
							direction[axis] = side
							if not _spend_convex_work(polygon.size()): return {}
							polygon = Geometry3D.clip_polygon(polygon, Plane(direction, half[axis] + MARGIN))
							if polygon.is_empty(): break
						if polygon.is_empty(): break
					if polygon.is_empty(): continue
					var contact := Vector3.ZERO
					for point: Vector3 in polygon: contact += witness * point / float(polygon.size())
					if contact.is_finite(): return {"normal": normal, "point": contact}
	return {}


func _spend_convex_work(amount: int) -> bool:
	if amount < 0 or amount > _convex_work_left:
		_convex_work_left = 0
		return false
	_convex_work_left -= amount
	return true


func _isolate_trace_candidate(candidate: Dictionary) -> PhysicsDirectSpaceState3D:
	var rid: RID = candidate.get("rid", RID())
	var shape_index := int(candidate.get("shape", -1))
	if not rid.is_valid() or rid in _excluded or shape_index < 0 or _contact_key(candidate).is_empty(): return null
	if not _contact_space.is_valid():
		_contact_space = PhysicsServer3D.space_create()
		_contact_body = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(_contact_body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(_contact_body, 1)
		PhysicsServer3D.body_set_collision_mask(_contact_body, 0)
		PhysicsServer3D.body_set_space(_contact_body, _contact_space)
	PhysicsServer3D.body_clear_shapes(_contact_body)
	PhysicsServer3D.body_add_shape(_contact_body, PhysicsServer3D.body_get_shape(rid, shape_index))
	PhysicsServer3D.body_set_state(_contact_body, PhysicsServer3D.BODY_STATE_TRANSFORM,
		PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
		* PhysicsServer3D.body_get_shape_transform(rid, shape_index))
	return PhysicsServer3D.space_get_direct_state(_contact_space)


func _finish_box_trace(result: PhysicsTrace3D, from: Vector3, to: Vector3, pose: Transform3D,
		origin_offset: Vector3) -> PhysicsTrace3D:
	# Leave the existing contact skin along the approach direction. A merely
	# touching endpoint can become penetrating on the next tangential float step.
	var approach := -(to - from).dot(result.contact.normal)
	if approach > 0.0: result.fraction = maxf(0.0, result.fraction - MARGIN / approach)
	var low := 0.0
	var high := result.fraction
	var query := _clearance_query
	query.transform = pose
	query.transform.origin = from.lerp(to, high) + origin_offset
	if not _space_3d.intersect_shape(query, 1).is_empty():
		for iteration: int in TRACE_CLEARANCE_REFINEMENTS:
			var middle := (low + high) * 0.5
			query.transform.origin = from.lerp(to, middle) + origin_offset
			if _space_3d.intersect_shape(query, 1).is_empty(): low = middle
			else: high = middle
		result.fraction = low
	result.end_position = from.lerp(to, result.fraction)
	return result


func _recover_trace_contact(query: PhysicsShapeQueryParameters3D, pose: Transform3D,
		motion: Vector3, fractions: PackedFloat32Array) -> Dictionary:
	# A swept GJK result need not have a static manifold at its unsafe pose.
	# Enlarging the skin alone can select a nearby floor instead of that sweep's
	# wall. Recast each candidate shape in isolation before accepting its plane.
	# Never advance the pose/fraction, mutate the borrowed world or invent a hit.
	var candidates: Array[Dictionary] = []
	for attempt: int in CONTACT_RECOVERY_STEPS:
		query.margin = MARGIN * float(1 << (attempt + 1))
		candidates = _space_3d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
		if candidates.size() > MAX_SWEEP_CONTACTS:
			query.margin = MARGIN
			return {"error": "SYNC_PHYSICS_QUERY_BUDGET"}
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
		for candidate: Dictionary in candidates:
			var rid: RID = candidate.get("rid", RID())
			var shape_index := int(candidate.get("shape", -1))
			if not rid.is_valid() or rid in query.exclude or shape_index < 0: continue
			if _contact_key(candidate).is_empty(): continue
			var isolated := _isolate_trace_candidate(candidate)
			if isolated == null: continue
			var test := PhysicsShapeQueryParameters3D.new()
			test.shape = query.shape
			test.transform = pose
			test.motion = motion
			test.margin = MARGIN
			test.collision_mask = 1
			var checked := isolated.cast_motion(test)
			if checked.size() != 2 or not is_finite(checked[0]) or not is_finite(checked[1]) \
					or absf(checked[0] - fractions[0]) > FRACTION_TOLERANCE \
					or absf(checked[1] - fractions[1]) > FRACTION_TOLERANCE: continue
			test.transform = query.transform
			test.motion = Vector3.ZERO
			test.margin = query.margin
			var rest := isolated.get_rest_info(test)
			if rest.is_empty() and (query.shape is CapsuleShape3D or query.shape is SphereShape3D) \
					and not isolated.intersect_shape(test, 1).is_empty():
				var capsule_shape: CapsuleShape3D
				if query.shape is CapsuleShape3D:
					capsule_shape = query.shape
				else:
					var sphere_shape := query.shape as SphereShape3D
					capsule_shape = CapsuleShape3D.new()
					capsule_shape.radius = sphere_shape.radius
					capsule_shape.height = sphere_shape.radius * 2.0
				rest = _capsule_box_trace_contact(candidate, capsule_shape, pose, motion, fractions)
			if rest.is_empty(): continue
			if not rest.get("point") is Vector3 or not rest.point.is_finite() \
					or not rest.get("normal") is Vector3 or not rest.normal.is_finite() \
					or not rest.normal.is_normalized():
				query.margin = MARGIN
				return {"error": "SYNC_PHYSICS_CONTACT_INVALID"}
			var recovered := candidate.duplicate()
			recovered["normal"] = rest.get("normal")
			recovered["point"] = rest.get("point")
			if rest.has("safe_fraction"): recovered["safe_fraction"] = rest.safe_fraction
			query.margin = MARGIN
			return recovered
	query.margin = MARGIN
	return {}


func _capsule_box_trace_contact(candidate: Dictionary, capsule: CapsuleShape3D,
		pose: Transform3D, motion: Vector3, fractions: PackedFloat32Array, initial_skin: bool = false) -> Dictionary:
	# Called only after an isolated cast reproduces the original fractions and
	# occupancy, or native occupancy confirms the fixed initial contact skin.
	# Recover a finite surface witness, never a guessed normal.
	if not _upright_trace_basis(pose.basis): return {}
	var rid: RID = candidate.rid
	var index: int = candidate.shape
	var source := PhysicsServer3D.body_get_shape(rid, index)
	if PhysicsServer3D.shape_get_type(source) == PhysicsServer3D.SHAPE_CONVEX_POLYGON:
		var hull: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
			* PhysicsServer3D.body_get_shape_transform(rid, index)
		return _capsule_hull_trace_contact(source, hull, capsule, pose, motion, fractions, initial_skin)
	if PhysicsServer3D.shape_get_type(source) == PhysicsServer3D.SHAPE_CYLINDER:
		var cyl: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
			* PhysicsServer3D.body_get_shape_transform(rid, index)
		return _capsule_cylinder_trace_contact(source, cyl, capsule, pose, motion, fractions, initial_skin)
	if PhysicsServer3D.shape_get_type(source) != PhysicsServer3D.SHAPE_BOX: return {}
	var box: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM) \
		* PhysicsServer3D.body_get_shape_transform(rid, index)
	if not box.is_finite(): return {}
	var half: Vector3 = PhysicsServer3D.shape_get_data(source)
	if not half.is_finite() or half.x <= 0.0 or half.y <= 0.0 or half.z <= 0.0: return {}
	var scale := Vector3(box.basis.x.length(), box.basis.y.length(), box.basis.z.length())
	if not scale.is_finite() or scale.x <= 0.0 or scale.y <= 0.0 or scale.z <= 0.0: return {}
	box.basis = Basis(box.basis.x / scale.x, box.basis.y / scale.y, box.basis.z / scale.z)
	if not box.basis.is_equal_approx(box.basis.orthonormalized()): return {}
	half *= scale
	if not half.is_finite(): return {}
	var inverse := box.affine_inverse()
	var accepted := inverse * (pose.origin + motion * fractions[0])
	var occupied := inverse * (pose.origin + motion * fractions[1])
	var half_segment := capsule.height * 0.5 - capsule.radius
	var capsule_axis := inverse.basis * pose.basis.y
	var segment := _segment_box_point(occupied - capsule_axis * half_segment,
		occupied + capsule_axis * half_segment, half)
	if not segment.is_finite(): return {}
	var point := segment.clamp(-half, half)
	var offset := segment - point
	var distance := offset.length()
	if not is_finite(distance) or distance <= FRACTION_TOLERANCE or distance > capsule.radius + MARGIN: return {}
	var normal := offset / distance
	var extent := capsule.radius + half_segment * absf(normal.dot(capsule_axis))
	var safe_gap := accepted.dot(normal) - half.dot(normal.abs()) - extent
	var unsafe_gap := occupied.dot(normal) - half.dot(normal.abs()) - extent
	# Retain or shorten native travel. Uncertain/large-coordinate transforms cannot
	# justify a reconstructed contact; regular native contacts remain usable.
	var guard := FRACTION_TOLERANCE + 0.0000004 * maxf(pose.origin.abs()[pose.origin.abs().max_axis_index()],
		box.origin.abs()[box.origin.abs().max_axis_index()])
	if guard > MARGIN or not is_finite(safe_gap) or not is_finite(unsafe_gap) or unsafe_gap > MARGIN: return {}
	var safe_fraction := float(fractions[0])
	if safe_gap < (-MARGIN if initial_skin else -guard):
		if initial_skin: return {}
		# Native GJK can place even its safe fraction inside a long tilted box.
		# A supporting plane may only shorten that fraction, never advance it.
		# Prove the original capsule is outside the plane before retaining travel.
		var approach := (inverse.basis * motion).dot(normal)
		var origin := inverse * pose.origin
		var origin_gap := origin.dot(normal) - half.dot(normal.abs()) - extent
		if not is_finite(approach) or approach >= -FRACTION_TOLERANCE \
				or not is_finite(origin_gap) or origin_gap <= guard: return {}
		safe_fraction = minf(safe_fraction, maxf(0.0, origin_gap - MARGIN - guard) / -approach)
		# Round toward the original pose before storing a float32 trace fraction.
		safe_fraction = maxf(0.0, safe_fraction - FRACTION_TOLERANCE)
	normal = (box.basis * normal).normalized()
	point = box * point
	if not normal.is_finite() or not normal.is_normalized() or not point.is_finite() \
			or (not initial_skin and motion.dot(normal) >= -FRACTION_TOLERANCE): return {}
	return {"normal": normal, "point": point, "safe_fraction": safe_fraction}


func _capsule_cylinder_contact_plane(source: RID, cyl: Transform3D, capsule: CapsuleShape3D,
		accepted_pose: Transform3D, occupied_pose: Transform3D) -> Dictionary:
	if not _upright_trace_basis(accepted_pose.basis) or not cyl.is_finite(): return {}
	var data: Variant = PhysicsServer3D.shape_get_data(source)
	if not data is Dictionary: return {}
	var cyl_r: float = float(data.get("radius", -1.0))
	var cyl_h: float = float(data.get("height", -1.0))
	if not is_finite(cyl_r) or not is_finite(cyl_h) or cyl_r <= 0.0 or cyl_h <= 0.0: return {}
	var sx := cyl.basis.x.length()
	var sy := cyl.basis.y.length()
	var sz := cyl.basis.z.length()
	if not is_finite(sx) or not is_finite(sy) or not is_finite(sz) or sx <= 0.0 or sy <= 0.0 or sz <= 0.0: return {}
	if absf(sx - sz) > 1.0e-4 * maxf(sx, sz): return {}
	var ux := cyl.basis.x / sx
	var uy := cyl.basis.y / sy
	var uz := cyl.basis.z / sz
	var unit_basis := Basis(ux, uy, uz)
	if not unit_basis.is_equal_approx(unit_basis.orthonormalized()): return {}
	if absf(uy.x) > 1.0e-5 or absf(uy.z) > 1.0e-5 or absf(absf(uy.y) - 1.0) > 1.0e-5: return {}
	var eff_r := cyl_r * (sx + sz) * 0.5
	var eff_half_h := cyl_h * 0.5 * sy
	var cap_half_seg := maxf(0.0, capsule.height * 0.5 - capsule.radius)
	var acc := accepted_pose.origin - cyl.origin
	var occ := occupied_pose.origin - cyl.origin
	if not acc.is_finite() or not occ.is_finite(): return {}
	var rho := sqrt(occ.x * occ.x + occ.z * occ.z)
	var normal := Vector3.ZERO
	var point := Vector3.ZERO
	if occ.y - cap_half_seg > eff_half_h:
		var seg_y := occ.y - cap_half_seg
		var clamped_rho := minf(rho, eff_r)
		var off_r := rho - clamped_rho
		var off_y := seg_y - eff_half_h
		var dist := sqrt(off_r * off_r + off_y * off_y)
		if not is_finite(dist) or dist <= FRACTION_TOLERANCE or dist > capsule.radius + MARGIN * 8.0: return {}
		var r_dir := Vector3(occ.x / rho, 0.0, occ.z / rho) if rho > FRACTION_TOLERANCE else Vector3.ZERO
		normal = (r_dir * (off_r / dist) + Vector3.UP * (off_y / dist)).normalized()
		point = cyl.origin + r_dir * clamped_rho + Vector3.UP * eff_half_h
	elif occ.y + cap_half_seg < -eff_half_h:
		var seg_y := occ.y + cap_half_seg
		var clamped_rho := minf(rho, eff_r)
		var off_r := rho - clamped_rho
		var off_y := seg_y + eff_half_h
		var dist := sqrt(off_r * off_r + off_y * off_y)
		if not is_finite(dist) or dist <= FRACTION_TOLERANCE or dist > capsule.radius + MARGIN * 8.0: return {}
		var r_dir := Vector3(occ.x / rho, 0.0, occ.z / rho) if rho > FRACTION_TOLERANCE else Vector3.ZERO
		normal = (r_dir * (off_r / dist) + Vector3.UP * (off_y / dist)).normalized()
		point = cyl.origin + r_dir * clamped_rho - Vector3.UP * eff_half_h
	elif rho > eff_r + FRACTION_TOLERANCE:
		var dist := rho - eff_r
		if dist > capsule.radius + MARGIN * 8.0: return {}
		var r_dir := Vector3(occ.x / rho, 0.0, occ.z / rho)
		normal = r_dir
		point = cyl.origin + r_dir * eff_r + Vector3.UP * clampf(occ.y, -eff_half_h, eff_half_h)
	elif acc.y >= eff_half_h:
		normal = Vector3.UP
		point = cyl.origin + Vector3(occ.x, eff_half_h, occ.z)
	elif acc.y <= -eff_half_h:
		normal = Vector3.DOWN
		point = cyl.origin + Vector3(occ.x, -eff_half_h, occ.z)
	else:
		return {}
	if not normal.is_finite() or not normal.is_normalized() or not point.is_finite(): return {}
	var cyl_ext := eff_half_h * absf(normal.y) + eff_r * sqrt(maxf(0.0, 1.0 - normal.y * normal.y))
	var cap_ext := capsule.radius + cap_half_seg * absf(normal.y)
	var safe_gap := acc.dot(normal) - cyl_ext - cap_ext
	var unsafe_gap := occ.dot(normal) - cyl_ext - cap_ext
	var guard := FRACTION_TOLERANCE + 0.0000004 * maxf(
		accepted_pose.origin.abs()[accepted_pose.origin.abs().max_axis_index()],
		cyl.origin.abs()[cyl.origin.abs().max_axis_index()])
	if guard > MARGIN or not is_finite(safe_gap) or not is_finite(unsafe_gap): return {}
	return {
		"normal": normal,
		"point": point,
		"safe_gap": safe_gap,
		"unsafe_gap": unsafe_gap,
		"extent": cyl_ext + cap_ext,
		"guard": guard,
	}


func _capsule_cylinder_trace_contact(source: RID, cyl: Transform3D, capsule: CapsuleShape3D,
		pose: Transform3D, motion: Vector3, fractions: PackedFloat32Array, initial_skin: bool = false) -> Dictionary:
	var accepted_pose := pose
	accepted_pose.origin = pose.origin + motion * fractions[0]
	var occupied_pose := pose
	occupied_pose.origin = pose.origin + motion * fractions[1]
	var plane := _capsule_cylinder_contact_plane(source, cyl, capsule, accepted_pose, occupied_pose)
	if plane.is_empty(): return {}
	var normal: Vector3 = plane.normal
	var point: Vector3 = plane.point
	var safe_gap: float = plane.safe_gap
	var unsafe_gap: float = plane.unsafe_gap
	var guard: float = plane.guard
	var extent: float = plane.extent
	if unsafe_gap > MARGIN: return {}
	var safe_fraction := float(fractions[0])
	if safe_gap < (-MARGIN if initial_skin else -guard):
		if initial_skin: return {}
		var approach := motion.dot(normal)
		var origin_gap := (pose.origin - cyl.origin).dot(normal) - extent
		if not is_finite(approach) or approach >= -FRACTION_TOLERANCE \
				or not is_finite(origin_gap) or origin_gap <= guard: return {}
		safe_fraction = minf(safe_fraction, maxf(0.0, origin_gap - MARGIN - guard) / -approach)
		safe_fraction = maxf(0.0, safe_fraction - FRACTION_TOLERANCE)
	if not initial_skin and motion.dot(normal) >= -FRACTION_TOLERANCE: return {}
	return {"normal": normal, "point": point, "safe_fraction": safe_fraction}


func _decode_contact(native: Dictionary) -> PhysicsContact3D:
	var key := _contact_key(native)
	if key.is_empty():
		_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
		return null
	var rid: RID = native.get("rid", RID())
	var result: PhysicsContact3D = _collider_contact.call(rid) if _collider_contact.is_valid() else null
	if result == null: result = PhysicsContact3D.new()
	result.shape_index = int(native.get("shape", 0))
	result.position = native.get("point", native.get("position", Vector3.ZERO))
	result.normal = native.get("normal", Vector3.ZERO)
	if not result.position.is_finite() or not result.normal.is_finite():
		_log_contact_invalid("decode_contact_non_finite")
		_error("SYNC_PHYSICS_CONTACT_INVALID")
		return null
	if result.entity == null:
		var collider: Object = native.get("collider")
		if collider == null and native.get("collider_id") is int: collider = instance_from_id(native.collider_id)
		if not collider is CollisionObject3D:
			_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
			return null
		result.transform = collider.global_transform
		result.is_volume = collider is Area3D
		result.surface_id = StringName(key)
		var surface: Variant = collider.get_meta("gamewave_surface") if collider.has_meta("gamewave_surface") else null
		if surface != null:
			if not surface is PhysicsSurface3D or not surface.is_valid():
				_error("SYNC_PHYSICS_SURFACE_INVALID")
				return null
			if not surface.id.is_empty(): result.surface_id = surface.id
			result.surface_flags = surface.flags
			result.contents = surface.contents
	return result


func _convex_contact(native: Dictionary) -> bool:
	if _references.has(native.get("rid", RID())):
		var contact: PhysicsContact3D = _collider_contact.call(native.rid) if _collider_contact.is_valid() else null
		return contact != null and contact._convex
	var collider: Object = native.get("collider")
	if collider == null and native.get("collider_id") is int: collider = instance_from_id(native.collider_id)
	if not collider is PhysicsBody3D: return false
	var index := int(native.get("shape", -1))
	if index < 0: return false
	var owner: int = collider.shape_find_owner(index)
	for shape_index: int in collider.shape_owner_get_shape_count(owner):
		if collider.shape_owner_get_shape_index(owner, shape_index) == index:
			var shape: Shape3D = collider.shape_owner_get_shape(owner, shape_index)
			return CollisionProfile3D._supported(shape) or shape is WorldBoundaryShape3D
	return false


func _backend_ready() -> bool:
	if not _active: return false
	if not _backend_error.is_empty():
		_error(_backend_error)
		return false
	if _frame == null or not _frame._valid():
		_error("SYNC_COLLISION_FRAME_RETIRED")
		return false
	if not _frame._error.is_empty():
		_error(_frame._error)
		return false
	return true

func _backend_trace(profile: CollisionProfile3D, from: Transform3D, motion: Vector3) -> PhysicsTrace3D:
	if not from.origin.is_finite() or not from.basis.is_finite() or not motion.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if not _backend_ready(): return null
	var value: Variant = _backend.call("trace", profile.copy(), from, motion, _frame)
	if not _backend_ready(): return null
	if not value is PhysicsTrace3D or not is_finite(value.fraction) or value.fraction < 0.0 or value.fraction > 1.0 \
			or (value.start_solid and (not value.hit or value.fraction != 0.0)) \
			or (value.all_solid and not value.start_solid) \
			or (not value.hit and (value.fraction != 1.0 or value.contact != null)):
		_error("SYNC_COLLISION_RESULT_INVALID")
		return null
	var result := PhysicsTrace3D.new()
	result.hit = value.hit
	result.fraction = value.fraction
	result.start_solid = value.start_solid
	result.all_solid = value.all_solid
	result.end_position = from.origin + motion * value.fraction
	if not result.end_position.is_finite():
		_error("SYNC_COLLISION_RESULT_INVALID")
		return null
	if value.hit:
		result.contact = _frame._resolve_contact(value.contact, not value.start_solid)
		if result.contact == null:
			_error("SYNC_COLLISION_RESULT_INVALID")
			return null
	return result if _backend_ready() else null

func _backend_overlap(profile: CollisionProfile3D, pose: Transform3D) -> PhysicsOverlap3D:
	if not pose.origin.is_finite() or not pose.basis.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if not _backend_ready(): return null
	var value: Variant = _backend.call("overlap", profile.copy(), pose, _frame)
	if not _backend_ready(): return null
	if not value is PhysicsOverlap3D or value.contacts.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_COLLISION_RESULT_INVALID")
		return null
	var result := PhysicsOverlap3D.new()
	var seen: Dictionary[String, bool] = {}
	for contact: PhysicsContact3D in value.contacts:
		var detached := _frame._resolve_contact(contact, false)
		if detached == null:
			_error("SYNC_COLLISION_RESULT_INVALID")
			return null
		var key := (detached.entity._key() if detached.entity != null else str(detached.surface_id)) + ":%d" % detached.shape_index
		if seen.has(key):
			_error("SYNC_COLLISION_RESULT_INVALID")
			return null
		seen[key] = true
		result.contacts.append(detached)
		result.contents |= detached.contents
		result.blocked = result.blocked or not detached.is_volume
	result.contacts.sort_custom(func(a: PhysicsContact3D, b: PhysicsContact3D) -> bool:
		return (a.entity._key() if a.entity != null else str(a.surface_id)) + ":%d" % a.shape_index < \
			(b.entity._key() if b.entity != null else str(b.surface_id)) + ":%d" % b.shape_index)
	return result if _backend_ready() else null


func _trace_shape_2d(from: Vector2, to: Vector2, shape: Shape2D, pose: Transform2D) -> PhysicsTrace2D:
	if not from.is_finite() or not to.is_finite() or not (to - from).is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var query := _prepare_shape_query_2d(shape, pose)
	if query == null: return null
	var result := PhysicsTrace2D.new()
	result.end_position = to
	var initial := _space_2d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
	if initial.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_PHYSICS_QUERY_BUDGET")
		return null
	if not initial.is_empty():
		initial.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
		result.hit = true
		result.start_solid = true
		result.fraction = 0.0
		result.end_position = from
		result.contact = _decode_contact_2d(initial[0])
		if result.contact == null: return null
		# A convex blocker overlapping both endpoints covers the whole linear
		# sweep. Never claim this for a concave triangle mesh or an Area2D.
		query.transform.origin += to - from
		var ending := _space_2d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
		if ending.size() > MAX_SWEEP_CONTACTS:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		for first: Dictionary in initial:
			for last: Dictionary in ending:
				if _contact_key(first) == _contact_key(last) and _convex_contact_2d(first): result.all_solid = true
		return result
	var excluded := _excluded.duplicate()
	var best_key := ""
	for index: int in MAX_SWEEP_CONTACTS + 1:
		query.transform = pose
		query.exclude = excluded
		query.motion = to - from
		query.margin = MARGIN
		var fractions := _space_2d.cast_motion(query)
		if fractions.size() != 2 or not is_finite(fractions[0]) or not is_finite(fractions[1]) \
				or fractions[0] < 0.0 or fractions[0] > fractions[1] or fractions[1] > 1.0:
			_error("SYNC_PHYSICS_QUERY_FAILED")
			return null
		if fractions[0] >= 1.0: break
		if index == MAX_SWEEP_CONTACTS:
			_error("SYNC_PHYSICS_QUERY_BUDGET")
			return null
		query.transform.origin += (to - from) * fractions[1]
		query.motion = Vector2.ZERO
		var native := _space_2d.get_rest_info(query)
		if native.is_empty():
			native = _recover_trace_contact_2d(query, pose, to - from, fractions)
		if native.has("error"):
			_error(native.error)
			return null
		var rid: Variant = native.get("rid")
		if not rid is RID or not rid.is_valid() or rid in excluded or not native.get("normal") is Vector2 \
				or not native.normal.is_finite() or not native.normal.is_normalized():
			_log_contact_invalid("trace_2d_no_contact", shape, from, to - from, fractions)
			_error("SYNC_PHYSICS_CONTACT_INVALID")
			return null
		var key := _contact_key(native)
		if key.is_empty():
			_error("SYNC_PHYSICS_CONTACT_IDENTITY_INVALID")
			return null
		if not result.hit or fractions[0] < result.fraction - FRACTION_TOLERANCE \
				or (absf(fractions[0] - result.fraction) <= FRACTION_TOLERANCE and key < best_key):
			result.hit = true
			result.fraction = fractions[0]
			result.end_position = from.lerp(to, result.fraction)
			result.contact = _decode_contact_2d(native)
			if result.contact == null: return null
			best_key = key
		excluded.append(rid)
	return result


func _recover_trace_contact_2d(query: PhysicsShapeQueryParameters2D, pose: Transform2D,
		motion: Vector2, fractions: PackedFloat32Array) -> Dictionary:
	# A swept GJK result need not have a static manifold at its unsafe pose.
	# Enlarging the skin alone can select a nearby floor instead of that sweep's
	# wall. Recast each candidate shape in isolation before accepting its plane.
	# Never advance the pose/fraction, mutate the borrowed world or invent a hit.
	var candidates: Array[Dictionary] = []
	for attempt: int in CONTACT_RECOVERY_STEPS:
		query.margin = MARGIN * float(1 << (attempt + 1))
		candidates = _space_2d.intersect_shape(query, MAX_SWEEP_CONTACTS + 1)
		if candidates.size() > MAX_SWEEP_CONTACTS:
			query.margin = MARGIN
			return {"error": "SYNC_PHYSICS_QUERY_BUDGET"}
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _contact_key(a) < _contact_key(b))
		for candidate: Dictionary in candidates:
			var rid: RID = candidate.get("rid", RID())
			var shape_index := int(candidate.get("shape", -1))
			if not rid.is_valid() or rid in query.exclude or shape_index < 0: continue
			if _contact_key(candidate).is_empty(): continue
			if not _contact_space_2d.is_valid():
				_contact_space_2d = PhysicsServer2D.space_create()
				_contact_body_2d = PhysicsServer2D.body_create()
				PhysicsServer2D.body_set_mode(_contact_body_2d, PhysicsServer2D.BODY_MODE_STATIC)
				PhysicsServer2D.body_set_collision_layer(_contact_body_2d, 1)
				PhysicsServer2D.body_set_collision_mask(_contact_body_2d, 0)
				PhysicsServer2D.body_set_space(_contact_body_2d, _contact_space_2d)
			PhysicsServer2D.body_clear_shapes(_contact_body_2d)
			PhysicsServer2D.body_add_shape(_contact_body_2d, PhysicsServer2D.body_get_shape(rid, shape_index))
			var body_pose: Transform2D = PhysicsServer2D.body_get_state(rid, PhysicsServer2D.BODY_STATE_TRANSFORM)
			PhysicsServer2D.body_set_state(_contact_body_2d, PhysicsServer2D.BODY_STATE_TRANSFORM,
				body_pose * PhysicsServer2D.body_get_shape_transform(rid, shape_index))
			var isolated := PhysicsServer2D.space_get_direct_state(_contact_space_2d)
			var test := PhysicsShapeQueryParameters2D.new()
			test.shape = query.shape
			test.transform = pose
			test.motion = motion
			test.margin = MARGIN
			test.collision_mask = 1
			var checked := isolated.cast_motion(test)
			if checked.size() != 2 or not is_finite(checked[0]) or not is_finite(checked[1]) \
					or absf(checked[0] - fractions[0]) > FRACTION_TOLERANCE \
					or absf(checked[1] - fractions[1]) > FRACTION_TOLERANCE: continue
			test.transform = query.transform
			test.motion = Vector2.ZERO
			test.margin = query.margin
			var rest := isolated.get_rest_info(test)
			if rest.is_empty(): continue
			if not rest.get("point") is Vector2 or not rest.point.is_finite() \
					or not rest.get("normal") is Vector2 or not rest.normal.is_finite() \
					or not rest.normal.is_normalized():
				query.margin = MARGIN
				return {"error": "SYNC_PHYSICS_CONTACT_INVALID"}
			var recovered := candidate.duplicate()
			recovered["normal"] = rest.get("normal")
			recovered["point"] = rest.get("point")
			query.margin = MARGIN
			return recovered
	query.margin = MARGIN
	return {}


func _convex_contact_2d(native: Dictionary) -> bool:
	if _references.has(native.get("rid", RID())):
		var contact: PhysicsContact2D = _collider_contact_2d.call(native.rid) if _collider_contact_2d.is_valid() else null
		return contact != null and contact._convex
	var collider: Object = native.get("collider")
	if collider == null and native.get("collider_id") is int: collider = instance_from_id(native.collider_id)
	if not collider is PhysicsBody2D: return false
	var index := int(native.get("shape", -1))
	if index < 0: return false
	var owner: int = collider.shape_find_owner(index)
	for shape_index: int in collider.shape_owner_get_shape_count(owner):
		if collider.shape_owner_get_shape_index(owner, shape_index) == index:
			var shape: Shape2D = collider.shape_owner_get_shape(owner, shape_index)
			return CollisionProfile2D._supported(shape) or shape is WorldBoundaryShape2D
	return false


func _backend_ready_2d() -> bool:
	if not _active: return false
	if not _backend_error.is_empty():
		_error(_backend_error)
		return false
	if _frame_2d == null or not _frame_2d._valid():
		_error("SYNC_COLLISION_FRAME_RETIRED")
		return false
	if not _frame_2d._error.is_empty():
		_error(_frame_2d._error)
		return false
	return true


func _backend_trace_2d(profile: CollisionProfile2D, from: Transform2D, motion: Vector2) -> PhysicsTrace2D:
	if not from.is_finite() or not motion.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if not _backend_ready_2d(): return null
	var value: Variant = _backend_2d.call("trace", profile.copy(), from, motion, _frame_2d)
	if not _backend_ready_2d(): return null
	if not value is PhysicsTrace2D or not is_finite(value.fraction) or value.fraction < 0.0 or value.fraction > 1.0 \
			or (value.start_solid and (not value.hit or value.fraction != 0.0)) \
			or (value.all_solid and not value.start_solid) \
			or (not value.hit and (value.fraction != 1.0 or value.contact != null)):
		_error("SYNC_COLLISION_RESULT_INVALID")
		return null
	var result := PhysicsTrace2D.new()
	result.hit = value.hit
	result.fraction = value.fraction
	result.start_solid = value.start_solid
	result.all_solid = value.all_solid
	result.end_position = from.origin + motion * value.fraction
	if not result.end_position.is_finite():
		_error("SYNC_COLLISION_RESULT_INVALID")
		return null
	if value.hit:
		result.contact = _frame_2d._resolve_contact(value.contact, not value.start_solid)
		if result.contact == null:
			_error("SYNC_COLLISION_RESULT_INVALID")
			return null
	return result if _backend_ready_2d() else null


func _backend_overlap_2d(profile: CollisionProfile2D, pose: Transform2D) -> PhysicsOverlap2D:
	if not pose.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if not _backend_ready_2d(): return null
	var value: Variant = _backend_2d.call("overlap", profile.copy(), pose, _frame_2d)
	if not _backend_ready_2d(): return null
	if not value is PhysicsOverlap2D or value.contacts.size() > MAX_SWEEP_CONTACTS:
		_error("SYNC_COLLISION_RESULT_INVALID")
		return null
	var result := PhysicsOverlap2D.new()
	var seen: Dictionary[String, bool] = {}
	for contact: PhysicsContact2D in value.contacts:
		var detached := _frame_2d._resolve_contact(contact, false)
		if detached == null:
			_error("SYNC_COLLISION_RESULT_INVALID")
			return null
		var key := (detached.entity._key() if detached.entity != null else str(detached.surface_id)) + ":%d" % detached.shape_index
		if seen.has(key):
			_error("SYNC_COLLISION_RESULT_INVALID")
			return null
		seen[key] = true
		result.contacts.append(detached)
		result.contents |= detached.contents
		result.blocked = result.blocked or not detached.is_volume
	result.contacts.sort_custom(func(a: PhysicsContact2D, b: PhysicsContact2D) -> bool:
		return (a.entity._key() if a.entity != null else str(a.surface_id)) + ":%d" % a.shape_index < \
			(b.entity._key() if b.entity != null else str(b.surface_id)) + ":%d" % b.shape_index)
	return result if _backend_ready_2d() else null


var _custom_moving := false
var _custom_move: Callable

## Evaluate one opt-in custom backend movement using the frame's fixed delta.
## Native move_3d and individual trace/overlap calls retain their old behavior.
## Grounding is a game-owned input to the selected rule.
## The source primitive is passed as detached values; the movement is detached too.
## Unsupported sources/providers fail explicitly rather than using native motion.
func move_custom_3d(position: Vector3, velocity: Vector3, grounded: bool = false) -> MotionResult3D:
	if not _active: return null
	if _custom_moving:
		_error("SYNC_COLLISION_QUERY_REENTRANT")
		return null
	if not position.is_finite() or not velocity.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	if _prepare_prediction.is_valid() and not _prepare_prediction.call(0): return null
	if _frame == null:
		_error("SYNC_COLLISION_UNSUPPORTED")
		return null
	if not _backend_ready(): return null
	if not _custom_move.is_valid():
		_error("SYNC_COLLISION_UNSUPPORTED")
		return null
	var shape := _shape_3d
	if shape == null or shape.get_script() != null or not shape.get_meta_list().is_empty() \
			or shape.get_class() not in [&"SphereShape3D", &"CapsuleShape3D"]:
		_error("SYNC_COLLISION_UNSUPPORTED")
		return null
	if not CollisionProfile3D._supported(shape) or not _transform_3d.origin.is_finite() or not _transform_3d.basis.is_finite() \
			or is_zero_approx(_transform_3d.basis.determinant()):
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var from := Transform3D(Basis(_orientation), position)
	if not from.basis.is_finite():
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	var source := CollisionMotionSource3D.new()
	source.entity_id = _frame._source.id
	source.kind = CollisionMotionSource3D.Kind.CAPSULE if shape is CapsuleShape3D else CollisionMotionSource3D.Kind.SPHERE
	source.radius = shape.radius
	source.height = shape.height if shape is CapsuleShape3D else 2.0 * shape.radius
	source.margin = shape.margin
	source.custom_solver_bias = shape.custom_solver_bias
	source.transform = _transform_3d
	if not is_finite(source.custom_solver_bias):
		_error("SYNC_PHYSICS_QUERY_FAILED")
		return null
	_custom_moving = true
	var value: Variant = _custom_move.call(source, from, velocity, grounded, _frame)
	_custom_moving = false
	if not _backend_ready(): return null
	if not value is MotionResult3D or not value.position.is_finite() or not value.velocity.is_finite() or not value.recovery.is_finite():
		_error("SYNC_COLLISION_RESULT_INVALID")
		return null
	var result := MotionResult3D.new()
	result.position = value.position
	result.velocity = value.velocity
	result.grounded = value.grounded
	result.recovery = value.recovery
	return result
