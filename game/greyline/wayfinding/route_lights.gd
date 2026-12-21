extends MultiMeshInstance3D
## Short, depth-tested markings on the next walkable stretch of the route.
## They never decide mission progress or steer the player. The regular bearing
## remains available when the route is behind the camera or beyond a gap.

const LIMIT := 6
const GAP := 2.0
const LAST := 12.6
const FIRST := 1.75
const GROUND := 1
const PLANE_LIFT := 0.045

@onready var _orders: Node3D = $".."
@onready var _mission: Node = $"../../Mission"
var _time_left := 0.0
var _last_stop := 0
var _last_fork := false
var plan_version := 0
var _origin := Vector3.INF
var _end := Vector3.INF
var _branch := Vector3.INF
var _serial := 0
var _count := 0
# The visor and the camera read the very same plan as the floor lamps. A pin
# may exist without a trail (defence, a live threat or a gap in the floor).
var stops: Array[Node3D] = [null, null]
var trails: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var step_id: StringName
var fork := false
var hold := false
var _query := PhysicsRayQueryParameters3D.new()
var _space: PhysicsDirectSpaceState3D
var _map: RID
var _age := 0.0
var _gain := 0.0


func _ready() -> void:
	_query.collision_mask = GROUND
	_query.hit_from_inside = true
	multimesh.instance_count = LIMIT * 2
	multimesh.visible_instance_count = 0
	hide()


func _process(delta: float) -> void:
	var player: FpsPlayer = _orders._player
	if player == null or not player.alive or get_tree().paused or _orders.active or player.locked or not _orders._game.gameplay_hud_visible():
		hide()
		return
	if _count == 0:
		hide()
		return
	var reduced := player.intent.aim or player.intent.fire or player.weapons.swinging
	_gain = move_toward(_gain, 0.17 if reduced else 1.0, delta * 4.0)
	_age = fmod(_age + delta, 1024.0)
	material_override.set_shader_parameter(&"clock", _age)
	material_override.set_shader_parameter(&"gain", _gain)
	show()


# Between physics ticks a checkpoint can retire a target while the old
# plan is still on screen. Validate before assigning a typed node reference.
func live_stop(slot: int) -> Node3D:
	if not is_instance_valid(stops[slot]) or stops[slot].is_queued_for_deletion():
		return null
	return stops[slot]


# Shared by the live floor lamps and the optional pause map.
func waypoints(step: StringName, target: Node3D) -> Array[Node3D]:
	if step == &"d54_m2_valves" and target == null:
		return _mission.fork_exits()
	# Both yard switches are required, in either order. Never split the
	# route while the immediate problem is a stopped cart or a guard.
	if step == &"m3_switch1" and not _mission.s1_thrown and not _mission.s2_thrown:
		if target == _mission.lever_s1:
			return [target, _mission.lever_s2]
		if target == _mission.lever_s2:
			return [target, _mission.lever_s1]
	var branch: Node3D = _mission.route_branch() if _mission.has_method(&"route_branch") else null
	return [target, branch]


func equal_routes(step: StringName, points: Array[Node3D]) -> bool:
	return points[1] != null and step in [&"d54_m2_valves", &"m3_switch1"]


func holding(step: StringName, stop: Node3D) -> bool:
	if step in [&"d54_m1_hold", &"d54_m1_bell", &"d54_m1_clear", &"d54_m2_core", &"d54_m4_ride"]:
		return true
	if step == &"d54_m1_bridge":
		return stop != null and stop.name != &"GalleryMouth"
	if step == &"d54_m4_extract":
		return not _mission.extract_paused
	if step in [&"m3_escort", &"m3_switch1", &"m3_switch2", &"m3_door", &"m3_lift", &"m3_repair"]:
		return stop == _mission.cart and (step == &"m3_repair" or _mission.cart.state == &"blocked")
	return false


func _physics_process(delta: float) -> void:
	var player: FpsPlayer = _orders._player
	if player == null or get_tree().paused or _orders.active or not player.alive:
		return
	var goal: ObjectiveState = _orders._game.objective
	if goal == null or goal.level != _mission.get_parent():
		return
	step_id = goal.step_id
	stops = waypoints(step_id, goal.target if goal.has_target() else null)
	fork = equal_routes(step_id, stops)
	var stop := stops[0]
	var second := stops[1]
	# Leave moving enemies to the sights and the threat indicator. A floor
	# trail must never direct a shooter to walk straight into a target.
	hold = holding(step_id, stop)
	if stop != null and (stop.has_method(&"is_alive") or hold or step_id == &"m5_ride"):
		stop = null
	if stop == null and second == null:
		_clear()
		return
	_map = get_world_3d().navigation_map
	if not _map.is_valid() or NavigationServer3D.map_get_iteration_id(_map) == 0:
		_clear()
		return
	var id := stop.get_instance_id() if stop else 0
	var endpoint: Vector3 = stop.global_position if stop != null else Vector3.INF
	var alternative: Vector3 = second.global_position if second != null else Vector3.INF
	_time_left -= delta
	var moved := _origin.distance_squared_to(player.global_position) > 0.36
	var revision := NavigationServer3D.map_get_iteration_id(_map)
	var different := fork != _last_fork or endpoint != _end or alternative != _branch or _serial != revision
	if not different and not moved and _time_left > 0.0:
		return
	# Replan at walking speed. Moving carts do not cause a query every tick.
	if _time_left > 0.32 and _serial == revision and id == _last_stop and fork == _last_fork and alternative == _branch:
		return
	_last_fork = fork
	_last_stop = id
	_time_left = 0.44
	_serial = revision
	_origin = player.global_position
	_end = endpoint
	_branch = alternative
	_space = get_world_3d().direct_space_state
	_count = 0
	plan_version += 1
	_plan(0, endpoint)
	_plan(1, alternative)
	multimesh.visible_instance_count = _count
	_space = null


func _clear() -> void:
	if _end.is_finite() or _branch.is_finite():
		plan_version += 1
		trails[0] = PackedVector3Array()
		trails[1] = PackedVector3Array()
	if _count > 0:
		multimesh.visible_instance_count = 0
		_count = 0
	_gain = 0.0
	_end = Vector3.INF
	_branch = Vector3.INF
	_time_left = 0.0


func _ray(start: Vector3, finish: Vector3) -> Dictionary:
	_query.from = start
	_query.to = finish
	return _space.intersect_ray(_query)


func _plan(slot: int, goal: Vector3) -> void:
	trails[slot] = PackedVector3Array()
	if not goal.is_finite():
		return
	var flat := Vector2(_origin.x - goal.x, _origin.z - goal.z)
	if flat.length_squared() < 5.76:
		return
	var path := NavigationServer3D.map_get_path(_map, _origin, goal, true)
	if path.size() < 2 or path[0].distance_squared_to(_origin) > 3.24:
		return
	trails[slot] = path
	_stamp(path, slot == 1 and not fork)


func _stamp(path: PackedVector3Array, alternate: bool) -> void:
	# A disconnected nav island (a raised bridge or a moving platform)
	# cannot be approached across thin air. Stop at the last safe polygon.
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
	if total < FIRST:
		return
	# Count back from the landmark to avoid sliding arrows along the floor.
	var at := FIRST + fposmod(total - FIRST - 0.65, GAP)
	var along := 0.0
	var marks := 0
	var last := _origin
	for i in range(1, path.size()):
		var start := path[i - 1]
		var length := start.distance_to(path[i])
		if length < 0.001:
			continue
		var heading := start.direction_to(path[i])
		while at <= along + length and at < total - 0.38 and at < LAST and marks < LIMIT:
			var p := start + heading * (at - along)
			var hit := _ray(p + Vector3.UP * 0.75, p - Vector3.UP * 1.25)
			if hit.is_empty() or hit.normal.y < 0.64 or absf(hit.position.y - p.y) > 0.67:
				return
			var foot: Vector3 = hit.position
			var normal: Vector3 = hit.normal
			var facing := heading.slide(normal)
			if facing.length_squared() < 0.16:
				return
			var lift := Vector3.UP * 0.48
			if not _ray(last + lift, foot + lift).is_empty():
				return
			last = foot
			var pose := Transform3D(Basis.looking_at(facing.normalized(), normal), foot + normal * PLANE_LIFT)
			multimesh.set_instance_transform(_count, global_transform.affine_inverse() * pose)
			multimesh.set_instance_custom_data(_count, Color(at / LAST, float(alternate), 0.0, 1.0))
			_count += 1
			marks += 1
			at += GAP
		along += length
		if marks >= LIMIT or along > LAST:
			return
