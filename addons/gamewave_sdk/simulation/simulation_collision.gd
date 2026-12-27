extends RefCounted
## Owns canonical query proxies. Original visual colliders are excluded from
## queries; only these proxies and static map geometry enter Q0/Q1.
const Maps := preload("../move_sync/move_sync_maps.gd")
const _ROUND_SURFACE_SCRIPT := preload("physics_surface_3d.gd")
class BackendBinding extends RefCounted:
	var motion: Callable
	var provider: CollisionBackend3D
	var provider_2d: CollisionBackend2D
	var dimensions: int = 3
	var implementation: Script
	var geometry: Resource
	var generation := 0
	var custom := false
	var error := ""
const BACKEND_CELL_SIZE := 4.0
const BACKEND_MAX_CELLS := 512

class Proxy extends RefCounted:
	var backend_cells: Array[Vector3i] = []
	var backend_bounds := AABB()
	var backend_bounded := false
	var retired := false
	func retire() -> void: retired = true
	var backend: BackendBinding
	var body: RID
	var is_3d: bool
	var entity: SimulationEntity
	var shape_3d: Shape3D
	var shape_2d: Shape2D
	var transform_3d: Transform3D
	var transform_2d: Transform2D
	var mask: int
	var layer: int
	var floor: Vector3
	var floor_angle: float
	var slides: int
	var entity_recovery_distance: float
	var authored_3d: Transform3D
	var authored_2d: Transform2D
	var visual_rids: Array[RID] = []
	var profiles: Array[CollisionProfile3D] = []
	var profiles_2d: Array[CollisionProfile2D] = []
	var profile: int = 0
	var pose: Transform3D = Transform3D.IDENTITY
	var pose_2d: Transform2D = Transform2D.IDENTITY
	var velocity_2d: Vector2
	var velocity: Vector3
	var angular_velocity: Vector3
	var surface: PhysicsSurface3D
	var surface_2d: PhysicsSurface2D
	var active: bool = true
	var fixed_reservation_radius := INF
	var reservation_radius := INF
	var space: RID
	var has_angular_velocity: bool = false

var _backend_grid_ready := false
var _backend_grid: Dictionary[Vector3i, Dictionary] = {}
var _backend_unbounded: Dictionary[String, Proxy] = {}

var catalog: SimulationCatalog
var _backends: Dictionary[String, BackendBinding] = {}
var _proxies: Dictionary[String, Proxy] = {}
var _visual_rids: Array[RID] = []
var _references: Dictionary[RID, EntityRef] = {}
# Registered layers are immutable until detach. Count even disabled and
# stationary bodies so projection changes cannot invalidate a negative result.
var _layers_dirty_3d := true
var _body_layers_3d := 0
var _shared_layers_3d := 0
var _reservation_bodies_3d: Array[Proxy] = []


func can_project_remote_state(entity: SimulationEntity) -> bool:
	var proxy: Proxy = _proxies.get(entity.reference._key())
	return proxy != null and not proxy.retired and not proxy.body.is_valid() \
		and proxy.shape_3d == null and proxy.shape_2d == null \
		and proxy.profiles.is_empty() and proxy.profiles_2d.is_empty() \
		and not entity.model_kind.historical_collision and not has_backend(entity) \
		and catalog != null and catalog.valid and catalog.collision_backends.is_empty()


func has_body(entity: SimulationEntity) -> bool:
	var proxy: Proxy = _proxies.get(entity.reference._key())
	return proxy != null and proxy.body.is_valid()


func queried_by(source: SimulationEntity, target: SimulationEntity, excluded_layers: int = 0) -> bool:
	var observer: Proxy = _proxies.get(source.reference._key())
	var collider: Proxy = _proxies.get(target.reference._key())
	return observer != null and collider != null and observer.is_3d == collider.is_3d and collider.body.is_valid() \
		and _same_scope(source.reference, target.reference) \
		and observer.space == collider.space and (observer.mask & ~excluded_layers & collider.layer) != 0


# Unknown declarations fail closed. This inspects trusted catalog metadata, not
# a packet-supplied collidable flag or a currently missing replica.
func kind_queried_by(source: SimulationEntity, kind: SimulationKind, excluded_layers: int = 0) -> bool:
	var observer: Proxy = _proxies.get(source.reference._key())
	if observer == null or kind == null or not kind.valid or kind.collision_descriptor.is_empty(): return true
	var layer := _declared_layer(kind)
	if layer < 0: return true
	if (layer & observer.mask & ~excluded_layers) == 0: return false
	var shape_seen := false
	for item: Variant in kind.collision_descriptor:
		if not item is Array or item.size() < 2: continue
		if item[0] in ["collision_shape", "collision_shape_2d"]:
			shape_seen = true
			if item[1] != null: return true
		if item[0] in ["collision_profiles", "collision_profiles_2d"] and item[1] is Array and not item[1].is_empty(): return true
		# Auto-discovered collision child descriptors carry more than two fields.
		if item.size() > 2 and item[1] is Array and not item[1].is_empty() \
				and item[1][0] is String and str(item[1][0]).ends_with("Shape3D"): return true
		if item.size() > 2 and item[1] is Array and not item[1].is_empty() \
				and item[1][0] is String and str(item[1][0]).ends_with("Shape2D"): return true
	return not shape_seen


func requires_entity_dependencies(source: SimulationEntity, excluded_layers: int = 0) -> bool:
	var observer: Proxy = _proxies.get(source.reference._key())
	if observer == null or has_backend(source) or catalog == null or not catalog.valid or catalog.kinds.is_empty():
		return true
	# Include unspawned kinds. Share each descriptor read only within this
	# query so changes to the catalog or a declaration are visible next time.
	var mask := observer.mask & ~excluded_layers
	var layers: Dictionary[SimulationKind, int] = {}
	for kind: SimulationKind in catalog.kinds:
		var layer := _declared_layer(kind)
		if layer < 0 or (mask & layer) != 0: return true
		layers[kind] = layer
	# Missing kinds return null, distinct from every runtime layer (including 0).
	for proxy: Proxy in _proxies.values():
		if layers.get(proxy.entity.model_kind) != proxy.layer: return true
	return false


static func _declared_layer(kind: SimulationKind) -> int:
	if kind == null: return -1
	for item: Variant in kind.collision_descriptor:
		if item is Array and item.size() == 2 and item[0] == "collision_layer" and item[1] is int:
			return int(item[1])
	return -1


func set_angular_velocity(key: String, value: Vector3) -> void:
	var proxy: Proxy = _proxies.get(key)
	if proxy != null: proxy.angular_velocity = value


func attach(entity: SimulationEntity) -> Error:
	var binding := entity.binding
	if binding == null or not is_instance_valid(entity.node) or not entity.node.is_inside_tree(): return ERR_INVALID_DATA
	var world_3d: World3D = (entity.node as Node3D).get_world_3d() if entity.node is Node3D else null
	if entity.node is Node3D and world_3d == null: return ERR_INVALID_DATA
	var world_2d: World2D = (entity.node as Node2D).get_world_2d() if entity.node is Node2D else null
	if entity.node is Node2D and world_2d == null: return ERR_INVALID_DATA
	var proxy := Proxy.new()
	proxy.entity = entity
	# Query dimension belongs to the entity root, including shape-less sources
	# that use an explicit rectangle/box or projectile query.
	proxy.is_3d = entity.node is Node3D
	proxy.backend = _backend_binding(entity)
	var angular_key := EntitySync.STATE_PREFIX + "angular_velocity"
	proxy.has_angular_velocity = binding._state_fields.has(angular_key) \
		and binding._state_fields[angular_key].variant_type == (TYPE_FLOAT if entity.node is Node2D else TYPE_VECTOR3)
	if entity.node.has_meta("gamewave_surface"):
		var surface: Variant = entity.node.get_meta("gamewave_surface")
		if entity.node is Node2D:
			if not surface is PhysicsSurface2D or not surface.is_valid(): return ERR_INVALID_DATA
			proxy.surface_2d = surface.duplicate()
		else:
			if not surface is PhysicsSurface3D or not surface.is_valid(): return ERR_INVALID_DATA
			proxy.surface = surface.duplicate()
	proxy.shape_3d = binding.collision_shape.duplicate() if binding.collision_shape != null else null
	proxy.shape_2d = binding.collision_shape_2d.duplicate() if binding.collision_shape_2d != null else null
	proxy.transform_3d = binding.shape_transform
	proxy.transform_2d = binding.shape_transform_2d
	for profile: CollisionProfile3D in binding.collision_profiles:
		if profile == null or not profile.is_valid(): return ERR_INVALID_DATA
		proxy.profiles.append(profile.copy())
	for profile: CollisionProfile2D in binding.collision_profiles_2d:
		if profile == null or not profile.is_valid(): return ERR_INVALID_DATA
		proxy.profiles_2d.append(profile.copy())
	if not proxy.profiles.is_empty():
		proxy.shape_3d = proxy.profiles[0].shape
		proxy.transform_3d = proxy.profiles[0].transform
	if not proxy.profiles_2d.is_empty():
		proxy.shape_2d = proxy.profiles_2d[0].shape
		proxy.transform_2d = proxy.profiles_2d[0].transform
	proxy.mask = binding.collision_mask
	proxy.layer = binding.collision_layer
	proxy.floor = binding.floor_normal
	proxy.floor_angle = binding.floor_max_angle
	proxy.slides = binding.max_slides
	if not is_finite(binding.entity_recovery_distance) or binding.entity_recovery_distance < 0.05 or binding.entity_recovery_distance > 10.0:
		return ERR_INVALID_DATA
	proxy.entity_recovery_distance = binding.entity_recovery_distance
	_collect_visual_colliders(entity.node, proxy.visual_rids)
	_visual_rids.append_array(proxy.visual_rids)
	if entity.node is Node3D:
		proxy.authored_3d = entity.node.global_transform
		proxy.space = world_3d.space
	if entity.node is Node2D:
		proxy.authored_2d = entity.node.global_transform
		proxy.space = world_2d.space
	if proxy.shape_3d != null and entity.node is Node3D:
		proxy.is_3d = true
		# The copied capsule and its local offset are fixed until detach.
		# Profile switches must keep native discovery for every shape.
		if proxy.layer != 0 and proxy.profiles.is_empty() and proxy.shape_3d is CapsuleShape3D \
				and proxy.transform_3d.basis == Basis.IDENTITY:
			proxy.fixed_reservation_radius = proxy.transform_3d.origin.length() + proxy.shape_3d.height * 0.5
		proxy.body = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(proxy.body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_add_shape(proxy.body, proxy.shape_3d.get_rid(), proxy.transform_3d)
		PhysicsServer3D.body_set_space(proxy.body, proxy.space)
		PhysicsServer3D.body_set_collision_layer(proxy.body, proxy.layer)
		PhysicsServer3D.body_set_collision_mask(proxy.body, proxy.mask)
	elif proxy.shape_2d != null and entity.node is Node2D:
		proxy.body = PhysicsServer2D.body_create()
		PhysicsServer2D.body_set_mode(proxy.body, PhysicsServer2D.BODY_MODE_STATIC)
		PhysicsServer2D.body_add_shape(proxy.body, proxy.shape_2d.get_rid(), proxy.transform_2d)
		PhysicsServer2D.body_set_space(proxy.body, proxy.space)
		PhysicsServer2D.body_set_collision_layer(proxy.body, proxy.layer)
	_proxies[entity.reference._key()] = proxy
	_layers_dirty_3d = true
	if _backend_grid_ready: _update_backend_index(proxy)
	if proxy.backend.custom or entity.node is Node2D: binding.tree_exiting.connect(proxy.retire, CONNECT_ONE_SHOT)
	if proxy.body.is_valid(): _references[proxy.body] = entity.reference.copy()
	return OK


func detach(entity: SimulationEntity) -> void:
	var key := entity.reference._key()
	var proxy: Proxy = _proxies.get(key)
	if proxy == null: return
	_remove_backend_index(proxy)
	_proxies.erase(key)
	_layers_dirty_3d = true
	_reservation_bodies_3d.clear()
	if is_instance_valid(entity.binding) and entity.binding.tree_exiting.is_connected(proxy.retire):
		entity.binding.tree_exiting.disconnect(proxy.retire)
	var occupied := false
	for other: Proxy in _proxies.values():
		if other.backend == proxy.backend: occupied = true; break
	if not occupied: _backends.erase(_backend_key(entity.reference, proxy.backend.dimensions))
	_references.erase(proxy.body)
	for visual: RID in proxy.visual_rids: _visual_rids.erase(visual)
	if proxy.body.is_valid():
		if proxy.is_3d: PhysicsServer3D.free_rid(proxy.body)
		else: PhysicsServer2D.free_rid(proxy.body)


func clear() -> void:
	for proxy: Proxy in _proxies.values(): detach(proxy.entity)
	_backends.clear()
	_visual_rids.clear()
	_backend_grid.clear()
	_backend_unbounded.clear()
	_backend_grid_ready = false


func project(states: Dictionary[String, SimState], enabled: Dictionary[String, bool], profiles: Dictionary[String, int] = {}) -> void:
	# The existing RID-to-reference index contains exactly the real query
	# bodies. Shape-less entities still contribute visual exclusions, but no
	# physics projection is required for them.
	for reference: EntityRef in _references.values():
		var key := reference._key()
		_project_proxy(_proxies[key], states.get(key), enabled.get(key, true), profiles.get(key, 0))


func project_one(key: String, state: SimState, enabled: bool, profile: int = 0) -> void:
	var proxy: Proxy = _proxies.get(key)
	if proxy != null: _project_proxy(proxy, state, enabled, profile)


func _project_proxy(proxy: Proxy, value: SimState, enabled: bool, profile: int = 0) -> void:
	if not proxy.body.is_valid(): return
	var active: bool = value != null and enabled
	proxy.active = active
	if proxy.is_3d:
		if not proxy.profiles.is_empty() and profile >= 0 and profile < proxy.profiles.size() and profile != proxy.profile:
			proxy.profile = profile
			proxy.shape_3d = proxy.profiles[profile].shape
			proxy.transform_3d = proxy.profiles[profile].transform
			PhysicsServer3D.body_set_shape(proxy.body, 0, proxy.shape_3d.get_rid())
			PhysicsServer3D.body_set_shape_transform(proxy.body, 0, proxy.transform_3d)
		PhysicsServer3D.body_set_shape_disabled(proxy.body, 0, not active)
		if active:
			var pose := proxy.authored_3d
			if _has_field(value, "position"): pose.origin = proxy.entity.position_3d(value)
			if value is MotionState3D:
				pose.basis = Basis(value.orientation)
				proxy.velocity = value.velocity
				if is_finite(proxy.fixed_reservation_radius):
					proxy.reservation_radius = proxy.fixed_reservation_radius if value.orientation.is_normalized() \
							and pose.origin.length_squared() < 16384.0 * 16384.0 else INF
			else:
				proxy.velocity = Vector3.ZERO
				proxy.reservation_radius = INF
			proxy.pose = pose
			proxy.angular_velocity = value.get("angular_velocity") if proxy.has_angular_velocity else Vector3.ZERO
			PhysicsServer3D.body_set_state(proxy.body, PhysicsServer3D.BODY_STATE_TRANSFORM, pose)
	else:
		if not proxy.profiles_2d.is_empty() and profile >= 0 and profile < proxy.profiles_2d.size() and profile != proxy.profile:
			proxy.profile = profile
			proxy.shape_2d = proxy.profiles_2d[profile].shape
			proxy.transform_2d = proxy.profiles_2d[profile].transform
			PhysicsServer2D.body_set_shape(proxy.body, 0, proxy.shape_2d.get_rid())
			PhysicsServer2D.body_set_shape_transform(proxy.body, 0, proxy.transform_2d)
		PhysicsServer2D.body_set_shape_disabled(proxy.body, 0, not active)
		if active:
			var pose := proxy.authored_2d
			if _has_field(value, "position"):
				var position := proxy.entity.position_3d(value)
				pose.origin = Vector2(position.x, position.z)
			if value is MotionState2D: pose = Transform2D(value.rotation, pose.origin)
			proxy.pose_2d = pose
			proxy.velocity_2d = value.velocity if value is MotionState2D else Vector2.ZERO
			proxy.angular_velocity = Vector3(0.0, 0.0, value.get("angular_velocity")) if proxy.has_angular_velocity else Vector3.ZERO
			PhysicsServer2D.body_set_state(proxy.body, PhysicsServer2D.BODY_STATE_TRANSFORM, pose)

	if _backend_grid_ready: _update_backend_index(proxy)


func context(entity: SimulationEntity, state: SimState, failed: Callable, tick: int = -1, delta: float = 0.0) -> SimulationPhysics:
	return _context(entity, state.orientation if state is MotionState3D else Quaternion.IDENTITY,
		state.rotation if state is MotionState2D else 0.0, failed, tick, delta)


func deferred_context(entity: SimulationEntity, state: SimState, failed: Callable, tick: int = -1, delta: float = 0.0) -> Callable:
	# Capture pose before the model borrows State. A first query after rotation
	# must use exactly the same frame as an eagerly created query context.
	return _context.bind(entity, state.orientation if state is MotionState3D else Quaternion.IDENTITY,
		state.rotation if state is MotionState2D else 0.0, failed, tick, delta)


func _context(entity: SimulationEntity, orientation: Quaternion, rotation: float, failed: Callable, tick: int, delta: float) -> SimulationPhysics:
	var query := SimulationPhysics.new()
	var proxy: Proxy = _proxies.get(entity.reference._key())
	query._failed = failed
	if proxy == null: return query
	var custom_3d := proxy.is_3d and proxy.backend.custom
	if is_instance_valid(entity.node) and entity.node.is_inside_tree():
		if entity.node is Node3D and not custom_3d:
			var world_3d := (entity.node as Node3D).get_world_3d()
			if world_3d != null: query._space_3d = world_3d.direct_space_state
		if entity.node is Node2D:
			var world_2d := (entity.node as Node2D).get_world_2d()
			if world_2d != null: query._space_2d = world_2d.direct_space_state
	query._body = proxy.body
	query._query_space = proxy.space
	query._shape_3d = proxy.shape_3d
	query._shape_2d = proxy.shape_2d
	query._transform_3d = proxy.transform_3d
	query._transform_2d = proxy.transform_2d
	query._mask = proxy.mask
	query._floor = proxy.floor
	query._floor_angle = proxy.floor_angle
	query._slides = proxy.slides
	query._entity_recovery_distance = proxy.entity_recovery_distance
	query._is_moving_entity = _is_moving_entity
	if proxy.is_3d and proxy.body.is_valid() and not custom_3d:
		query._prepare_reservations = _prepare_reservations_3d.bind(proxy)
	if not custom_3d:
		query._excluded = _visual_rids.duplicate()
		if proxy.body.is_valid(): query._excluded.append(proxy.body)
		query._references = _references.duplicate()
	query._orientation = orientation
	query._rotation = rotation
	query._profiles = proxy.profiles
	query._profiles_2d = proxy.profiles_2d
	query._collider_contact = _contact
	if (is_instance_valid(entity.node) and entity.node is Node2D) or (not proxy.is_3d and proxy.backend.dimensions == 2):
		query._collider_contact_2d = _contact_2d
		query._source_current_2d = _current_2d.bind(proxy)
		query._foreign_bodies_2d = _foreign_bodies_2d.bind(proxy)
	if proxy.backend.custom or not proxy.backend.error.is_empty():
		query._backend_error = proxy.backend.error
		if proxy.backend.dimensions == 2:
			query._backend_2d = proxy.backend.provider_2d
			query._frame_2d = CollisionFrame2D.new()
			query._frame_2d._tick = tick
			query._frame_2d._delta = delta
			query._frame_2d._source = entity.reference.copy()
			query._frame_2d._current = _backend_current_2d.bind(proxy)
			query._frame_2d._collect = _backend_colliders_2d.bind(proxy)
		else:
			query._custom_move = proxy.backend.motion
			query._backend = proxy.backend.provider
			query._frame = CollisionFrame3D.new()
			query._frame._tick = tick
			query._frame._delta = delta
			# Private immutable identity; frame.source still returns a detached copy.
			query._frame._source = entity.reference
			query._frame._current = _backend_current.bind(proxy)
			query._frame._collect = _backend_colliders.bind(proxy)
			query._frame._query = _backend_query_colliders.bind(proxy)
			query._frame._query_round = _backend_query_round_colliders.bind(proxy)
		if tick < 0 or not is_finite(delta) or delta <= 0.0: query._backend_error = "SYNC_COLLISION_FRAME_INVALID"
	return query


func _foreign_bodies_2d(source: Proxy) -> Array[RID]:
	# Only the first overlap query scans foreign-map exclusions. The existing
	# move_2d path and unused physics contexts do not pay for this new capability.
	var result: Array[RID] = []
	for other: Proxy in _proxies.values():
		if not other.is_3d and other.space == source.space and other.body.is_valid() \
				and not _same_scope(other.entity.reference, source.entity.reference):
			result.append(other.body)
	return result


static func _same_scope(a: EntityRef, b: EntityRef) -> bool:
	return a._session_scope == b._session_scope and a._runtime_scope == b._runtime_scope and a._map_scope == b._map_scope


func _current_2d(proxy: Proxy) -> bool:
	if proxy.retired or _proxies.get(proxy.entity.reference._key()) != proxy \
			or not is_instance_valid(proxy.entity.node) or not is_instance_valid(proxy.entity.binding) \
			or not proxy.entity.node.is_inside_tree() or not proxy.entity.binding.is_inside_tree(): return false
	var world_2d := (proxy.entity.node as Node2D).get_world_2d() if proxy.entity.node is Node2D else null
	if world_2d == null or world_2d.space != proxy.space: return false
	var cursor: Node = proxy.entity.binding
	while cursor != null:
		if cursor.is_queued_for_deletion(): return false
		cursor = cursor.get_parent()
	return true


func _contact_2d(rid: RID) -> PhysicsContact2D:
	var reference: EntityRef = _references.get(rid)
	if reference == null: return null
	var proxy: Proxy = _proxies.get(reference._key())
	if proxy == null or proxy.is_3d or not proxy.active or not _current_2d(proxy): return null
	var result := PhysicsContact2D.new()
	result.entity = reference.copy()
	result.shape_index = 0
	result.surface_id = StringName(reference._key())
	if proxy.surface_2d != null:
		if not proxy.surface_2d.id.is_empty(): result.surface_id = proxy.surface_2d.id
		result.surface_flags = proxy.surface_2d.flags
		result.contents = proxy.surface_2d.contents
	result.transform = proxy.pose_2d
	result.linear_velocity = proxy.velocity_2d
	result.angular_velocity = proxy.angular_velocity.z
	result._convex = CollisionProfile2D._supported(proxy.shape_2d) or proxy.shape_2d is WorldBoundaryShape2D
	return result


func _prepare_reservations_3d(query: SimulationPhysics, source: Proxy) -> void:
	query._reservation_peers.clear()
	var mask := query._mask
	if _layers_dirty_3d:
		_body_layers_3d = 0
		_shared_layers_3d = 0
		_reservation_bodies_3d.clear()
		for proxy: Proxy in _proxies.values():
			if not proxy.is_3d or not proxy.body.is_valid(): continue
			if proxy.layer == 0: continue
			_reservation_bodies_3d.append(proxy)
			_shared_layers_3d |= _body_layers_3d & proxy.layer
			_body_layers_3d |= proxy.layer
		_layers_dirty_3d = false
	# The source cannot hit itself. A bit on its own layer is eligible
	# only if another registered body carries the same bit.
	if (mask & ((_body_layers_3d & ~source.layer) | _shared_layers_3d)) == 0: return
	# Both players can consume clearance from the same immutable projection.
	# Include any offset from that projection and twice the entire move budget.
	var reach := INF
	if source.active and is_finite(source.reservation_radius) and is_finite(query._reservation_limit) \
			and query._orientation.is_normalized():
		reach = source.reservation_radius + 2.0 * (query._reservation_limit \
				+ query._reservation_start.distance_to(source.pose.origin)) + SimulationPhysics.MAX_INITIAL_RECOVERY
	for other: Proxy in _reservation_bodies_3d:
		if other == source or not other.active or (other.layer & mask) == 0: continue
		var bound := reach + other.reservation_radius
		if source.pose.origin.distance_squared_to(other.pose.origin) > bound * bound:
			query._reservation_pruned = true
		else:
			query._reservation_peers.append(other.body)


func _is_moving_entity(rid: RID) -> bool:
	var reference: EntityRef = _references.get(rid)
	if reference == null: return false
	var proxy: Proxy = _proxies.get(reference._key())
	return proxy != null and proxy.active and proxy.entity.binding._state is MotionState3D


func _contact(rid: RID) -> PhysicsContact3D:
	var reference: EntityRef = _references.get(rid)
	if reference == null: return null
	var proxy: Proxy = _proxies.get(reference._key())
	if proxy == null or not proxy.is_3d or not proxy.active: return null
	var result := PhysicsContact3D.new()
	result.entity = reference.copy()
	result.shape_index = 0  # SDK dynamic proxies contain one selected shape.
	result.surface_id = StringName(reference._key())
	if proxy.surface != null:
		if not proxy.surface.id.is_empty(): result.surface_id = proxy.surface.id
		result.surface_flags = proxy.surface.flags
		result.contents = proxy.surface.contents
	result.transform = proxy.pose
	result.linear_velocity = proxy.velocity
	result.angular_velocity = proxy.angular_velocity
	result._convex = CollisionProfile3D._supported(proxy.shape_3d) or proxy.shape_3d is WorldBoundaryShape3D
	return result


static func _collect_visual_colliders(node: Node, result: Array[RID]) -> void:
	if node is CollisionObject3D or node is CollisionObject2D:
		result.append(node.get_rid())
	for child: Node in node.get_children():
		_collect_visual_colliders(child, result)


static func _has_field(state: SimState, name: String) -> bool:
	# Motion records guarantee this inherited field. Avoid allocating and
	# scanning a full property list for every collider on every replay step.
	# Discrete custom records keep the reflective fallback below.
	if name == "position" and (state is MotionState3D or state is MotionState2D): return true
	for property: Dictionary in state.get_property_list():
		if str(property.name) == name: return true
	return false


func has_backend(entity: SimulationEntity) -> bool:
	var proxy: Proxy = _proxies.get(entity.reference._key())
	return proxy != null and (proxy.backend.custom or not proxy.backend.error.is_empty())

func _backend_binding(entity: SimulationEntity) -> BackendBinding:
	var dimensions := 2 if entity.node is Node2D else 3
	var scope := _backend_key(entity.reference, dimensions)
	if _backends.has(scope): return _backends[scope]
	var binding := BackendBinding.new()
	binding.dimensions = dimensions
	var tree := entity.node.get_tree() if is_instance_valid(entity.node) and entity.node.is_inside_tree() else null
	if tree == null: return binding
	_backends[scope] = binding
	if dimensions == 2:
		for candidate: Node in tree.get_nodes_in_group(CollisionBackend2D._GROUP):
			if not candidate is CollisionBackend2D or not _backend_in_map_2d(candidate, entity): continue
			if binding.custom:
				binding.error = "SYNC_COLLISION_BACKEND_INVALID"
				return binding
			binding.custom = true
			binding.provider_2d = candidate
			binding.implementation = candidate.get_script()
			binding.geometry = candidate.geometry
			binding.generation = candidate._generation
			if catalog == null or not catalog.valid or not catalog.accepts_backend_2d(candidate):
				binding.error = "SYNC_COLLISION_BACKEND_INVALID"
		return binding
	for candidate: Node in tree.get_nodes_in_group(CollisionBackend3D._GROUP):
		if not candidate is CollisionBackend3D or not _backend_in_map(candidate, entity): continue
		if binding.custom:
			binding.error = "SYNC_COLLISION_BACKEND_INVALID"
			return binding
		binding.custom = true
		binding.provider = candidate
		binding.motion = _motion_callback(candidate)
		binding.implementation = candidate.get_script()
		binding.geometry = candidate.geometry
		binding.generation = candidate._generation
		if catalog == null or not catalog.valid or not catalog.accepts_backend(candidate):
			binding.error = "SYNC_COLLISION_BACKEND_INVALID"
	return binding

static func _backend_key(reference: EntityRef, dimensions: int) -> String:
	return JSON.stringify([dimensions, reference._session_scope, reference._runtime_scope, reference._map_scope])

func _backend_in_map_2d(backend: CollisionBackend2D, entity: SimulationEntity) -> bool:
	if not backend.is_inside_tree() or not is_instance_valid(entity.node) or not entity.node is Node2D \
			or not entity.node.is_inside_tree(): return false
	var backend_viewport := backend.get_viewport()
	var backend_world := backend_viewport.find_world_2d() if backend_viewport != null else null
	var entity_world := (entity.node as Node2D).get_world_2d()
	if backend_world == null or entity_world == null or backend_world.space != entity_world.space: return false
	var registry := Maps.find(entity.node)
	if registry != null:
		for host: RefCounted in registry.hosts():
			if host.node == backend or host.node.is_ancestor_of(backend): return host.name == entity.map_name
	return entity.map_name == "main"

func _backend_current_2d(proxy: Proxy) -> bool:
	if not _current_2d(proxy): return false
	var binding := proxy.backend
	if not binding.error.is_empty() or not is_instance_valid(binding.provider_2d) \
			or binding.provider_2d._generation != binding.generation \
			or binding.provider_2d.get_script() != binding.implementation or binding.provider_2d.geometry != binding.geometry \
			or not _backend_in_map_2d(binding.provider_2d, proxy.entity): return false
	var cursor: Node = binding.provider_2d
	while cursor != null:
		if cursor.is_queued_for_deletion(): return false
		cursor = cursor.get_parent()
	var count := 0
	for candidate: Node in proxy.entity.node.get_tree().get_nodes_in_group(CollisionBackend2D._GROUP):
		if candidate is CollisionBackend2D and _backend_in_map_2d(candidate, proxy.entity): count += 1
	return count == 1

func _backend_colliders_2d(source: Proxy) -> Array[CollisionCollider2D]:
	var result: Array[CollisionCollider2D] = []
	var keys := _proxies.keys()
	keys.sort()
	for key: String in keys:
		var proxy := _proxies[key]
		if proxy == source or not proxy.active or proxy.is_3d or not proxy.body.is_valid() \
				or not _same_scope(proxy.entity.reference, source.entity.reference) \
				or proxy.space != source.space or (proxy.layer & source.mask) == 0: continue
		var contact := _contact_2d(proxy.body)
		if contact == null: continue
		var collider := CollisionCollider2D.new()
		collider.profile = CollisionProfile2D.new()
		collider.profile.shape = proxy.shape_2d.duplicate()
		collider.profile.transform = proxy.transform_2d
		collider.contact = contact
		result.append(collider)
	return result

func _backend_in_map(backend: CollisionBackend3D, entity: SimulationEntity) -> bool:
	if not backend.is_inside_tree() or not is_instance_valid(entity.node) or not entity.node is Node3D \
			or not entity.node.is_inside_tree(): return false
	var backend_viewport := backend.get_viewport()
	var backend_world := backend_viewport.find_world_3d() if backend_viewport != null else null
	var entity_world := (entity.node as Node3D).get_world_3d()
	if backend_world == null or entity_world == null or backend_world.space != entity_world.space: return false
	var registry := Maps.find(entity.node)
	if registry != null:
		for host: RefCounted in registry.hosts():
			if host.node == backend or host.node.is_ancestor_of(backend): return host.name == entity.map_name
	return entity.map_name == "main"

func _backend_current(proxy: Proxy) -> bool:
	if proxy.retired or _proxies.get(proxy.entity.reference._key()) != proxy \
			or not is_instance_valid(proxy.entity.node) or not is_instance_valid(proxy.entity.binding): return false
	var binding := proxy.backend
	if not binding.error.is_empty() or not is_instance_valid(binding.provider) \
			or binding.provider._generation != binding.generation \
			or binding.provider.get_script() != binding.implementation or binding.provider.geometry != binding.geometry \
			or not _backend_in_map(binding.provider, proxy.entity): return false
	for branch: Node in [binding.provider, proxy.entity.binding]:
		var cursor := branch
		while cursor != null:
			if cursor.is_queued_for_deletion(): return false
			cursor = cursor.get_parent()
	var count := 0
	for candidate: Node in proxy.entity.node.get_tree().get_nodes_in_group(CollisionBackend3D._GROUP):
		if candidate is CollisionBackend3D and _backend_in_map(candidate, proxy.entity): count += 1
	return count == 1

func _backend_colliders(source: Proxy) -> Array[CollisionCollider3D]:
	return _backend_candidates(_proxies.keys(), source)


func _backend_candidates(keys: Array, source: Proxy) -> Array[CollisionCollider3D]:
	var result: Array[CollisionCollider3D] = []
	keys.sort()
	for key: String in keys:
		var proxy := _proxies[key]
		if proxy == source or not proxy.active or not proxy.is_3d or not proxy.body.is_valid() \
				or not _same_scope(proxy.entity.reference, source.entity.reference) \
				or proxy.space != source.space or (proxy.layer & source.mask) == 0: continue
		var collider := CollisionCollider3D.new()
		collider.profile = CollisionProfile3D.new()
		collider.profile.shape = proxy.shape_3d.duplicate()
		collider.profile.transform = proxy.transform_3d
		collider.contact = _contact(proxy.body)
		result.append(collider)
	return result


func _remove_backend_index(proxy: Proxy) -> void:
	var key := proxy.entity.reference._key()
	for cell: Vector3i in proxy.backend_cells:
		var bucket: Dictionary = _backend_grid[cell]
		bucket.erase(key)
		if bucket.is_empty(): _backend_grid.erase(cell)
	proxy.backend_cells.clear()
	proxy.backend_bounded = false
	_backend_unbounded.erase(key)


func _backend_cells(bounds: AABB) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	# Excessive ranges use the complete candidate path, never truncated cells.
	if not bounds.position.is_finite() or not bounds.end.is_finite(): return result
	var low := (bounds.position / BACKEND_CELL_SIZE).floor()
	var high := (bounds.end / BACKEND_CELL_SIZE).floor()
	var span := high - low + Vector3.ONE
	if span.x * span.y * span.z > BACKEND_MAX_CELLS: return result
	if low.abs().length_squared() > 1e16 or high.abs().length_squared() > 1e16: return result
	for x in range(int(low.x), int(high.x) + 1):
		for y in range(int(low.y), int(high.y) + 1):
			for z in range(int(low.z), int(high.z) + 1): result.append(Vector3i(x, y, z))
	return result


func _update_backend_index(proxy: Proxy) -> void:
	if not proxy.active or not proxy.is_3d or not proxy.body.is_valid():
		_remove_backend_index(proxy)
		return
	var shape := proxy.shape_3d
	var half := Vector3.ZERO
	if shape is SphereShape3D: half = Vector3.ONE * shape.radius
	elif shape is BoxShape3D: half = shape.size * 0.5
	elif shape is CapsuleShape3D or shape is CylinderShape3D:
		half = Vector3(shape.radius, shape.height * 0.5, shape.radius)
	# Unsupported/unbounded geometry remains in every candidate set.
	if half == Vector3.ZERO:
		_remove_backend_index(proxy)
		_backend_unbounded[proxy.entity.reference._key()] = proxy
		return
	var bounds: AABB = (proxy.pose * proxy.transform_3d) * AABB(-half, half * 2.0)
	bounds = bounds.grow(0.001)
	var cells := _backend_cells(bounds)
	if cells.is_empty():
		_remove_backend_index(proxy)
		_backend_unbounded[proxy.entity.reference._key()] = proxy
		return
	proxy.backend_bounds = bounds
	if proxy.backend_bounded and proxy.backend_cells == cells: return
	_remove_backend_index(proxy)
	proxy.backend_bounds = bounds
	proxy.backend_bounded = true
	proxy.backend_cells = cells
	var key := proxy.entity.reference._key()
	for cell: Vector3i in cells:
		if not _backend_grid.has(cell): _backend_grid[cell] = {}
		_backend_grid[cell][key] = proxy


func _backend_query_colliders(bounds: AABB, source: Proxy) -> Array[CollisionCollider3D]:
	return _backend_candidates(_backend_query_keys(bounds), source)


func _backend_query_round_colliders(bounds: AABB, source: Proxy) -> CollisionRoundBatch3D:
	var batch := CollisionRoundBatch3D.new()
	var keys := _backend_query_keys(bounds)
	keys.sort()
	var selected: Array[Proxy] = []
	# Establish the closed primitive/metadata case before constructing anything
	# that an ordinary scripted-shape fallback may observe.
	for key: String in keys:
		var proxy := _proxies[key]
		if proxy == source or not proxy.active or not proxy.is_3d or not proxy.body.is_valid() \
				or not _same_scope(proxy.entity.reference, source.entity.reference) \
				or proxy.space != source.space or (proxy.layer & source.mask) == 0: continue
		var shape := proxy.shape_3d
		if shape.get_script() != null or shape.get_class() not in [&"SphereShape3D", &"CapsuleShape3D"] \
				or (proxy.surface != null and (proxy.surface.get_script() != _ROUND_SURFACE_SCRIPT or proxy.surface.get_class() != &"Resource")):
			batch._complete = false
			return batch
		selected.append(proxy)
	for proxy: Proxy in selected:
		var contact := _contact(proxy.body)
		if contact == null:
			batch = CollisionRoundBatch3D.new();batch._complete = false
			return batch
		var radius: float
		if proxy.shape_3d is SphereShape3D: radius = (proxy.shape_3d as SphereShape3D).radius
		else: radius = (proxy.shape_3d as CapsuleShape3D).radius
		batch._centers.append((proxy.pose * proxy.transform_3d).origin)
		batch._radii.append(radius)
		batch._contacts.append(contact)
	return batch


func _backend_query_keys(bounds: AABB) -> Array:
	if not _backend_grid_ready:
		_backend_grid_ready = true
		for proxy: Proxy in _proxies.values(): _update_backend_index(proxy)
	var cells := _backend_cells(bounds.grow(0.001))
	if cells.is_empty(): return _proxies.keys()
	var candidates: Dictionary[String, bool] = {}
	for key: String in _backend_unbounded: candidates[key] = true
	for cell: Vector3i in cells:
		var bucket: Dictionary = _backend_grid.get(cell, {})
		for key: String in bucket:
			var proxy: Proxy = bucket[key]
			if bounds.intersects(proxy.backend_bounds): candidates[key] = true
	return candidates.keys()


static func _motion_callback(provider: CollisionBackend3D) -> Callable:
	# Trusted compiled metadata, once per existing binding. An unrelated method
	# named move_round does not affect legacy queries and is never invoked as motion.
	for method: Dictionary in provider.get_method_list():
		if method.name != &"move_round": continue
		if (int(method.flags) & (METHOD_FLAG_STATIC | METHOD_FLAG_VARARG)) != 0 or method.args.size() != 5 or not method.default_args.is_empty(): return Callable()
		var types := [TYPE_OBJECT, TYPE_TRANSFORM3D, TYPE_VECTOR3, TYPE_BOOL, TYPE_OBJECT]
		var names := [&"CollisionMotionSource3D", &"", &"", &"", &"CollisionFrame3D"]
		for index: int in types.size():
			if int(method.args[index].type) != types[index] or str(method.args[index].class_name) != str(names[index]): return Callable()
		if int(method["return"].type) != TYPE_OBJECT or method["return"].class_name != &"MotionResult3D": return Callable()
		return Callable(provider, &"move_round")
	return Callable()
