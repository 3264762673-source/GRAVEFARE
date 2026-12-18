extends "res://tests/seven/keeper.gd"
## Inspect the strip between the overlook and the pressure hall in chapter 5.
## Movement across the seam uses the live touch stick in both directions.

const DECK := ^"Generated/Navigation/Geometry/Ground/ServiceYard"
const LANES: Array[float] = [18.0, 11.0, 21.0]

var _draw: bool
var _routes: Dictionary = {}


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	_draw = DisplayServer.get_name() != "headless" and _arg("images", "off") == "on"
	await load("res://tests/seven/night_ticket.gd").open(game)
	if await _arrive(5):
		await u.frames(6)
		var floor_piece: MeshInstance3D = level.get_node_or_null(DECK)
		u.check(floor_piece != null and floor_piece.is_visible_in_tree(), "service paving in view")
		_supports()
		if _draw:
			_drainage(floor_piece)
		_paths()
		for lane: float in LANES:
			await _walk(lane)
		await _pursuit()
		u.data["routes"] = _routes
		game.open_main_menu()
		await u.frames(4)
	u.finish("SERVICE_YARD_RESULT")


func _drainage(floor_piece: MeshInstance3D) -> void:
	var drain: MultiMeshInstance3D = floor_piece.get_node("Grates")
	var batch: MultiMesh = drain.multimesh
	var mesh: Mesh = batch.mesh
	var count: int = batch.instance_count
	var cost: int = mesh.get_faces().size() * count
	u.check(drain.is_visible_in_tree() and count == 32, "both gutters and collector")
	u.check(mesh.get_surface_count() == 1 and cost <= 3 * 5600, "one drain batch")
	u.check(drain.cast_shadow == 0, "flush grates skip real-time shadows")
	var extents: AABB = mesh.get_aabb()
	var total: AABB
	for i in count:
		var mount: Transform3D = drain.global_transform * batch.get_instance_transform(i)
		var box: AABB = mount * extents
		var inside: bool = box.position.x > 8.0 and box.end.x < 22.0
		inside = inside and box.position.z > 22.0 and box.end.z < 30.0
		u.check(inside and box.position.y >= -0.001 and box.end.y < 0.035, "flush unit %d" % i)
		total = box if i == 0 else total.merge(box)
	u.check(total.size.z > 7.0 and total.size.x > 12.9, "rows span three sides")
	u.data["drain_extent"] = str(total)


func _ground_at(at: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(at, at - Vector3.UP * 6.0, 1)
	return player.get_world_3d().direct_space_state.intersect_ray(query)


func _supports() -> void:
	var hits: int = 0
	for x in range(8, 22):
		for z in range(22, 30):
			var hit: Dictionary = _ground_at(Vector3(x + 0.5, 1, z + 0.5))
			var flat: bool = not hit.is_empty() and absf(hit.position.y) <= 0.001
			(
					flat
			) = (
					flat
					and hit.normal.y >= 0.999
					and hit.collider.get_parent() == level.get_node_or_null(DECK)
			)
			u.check(flat, "supported cell (%d,%d)" % [x, z])
			hits += int(flat)
	u.data["flat_metres"] = hits
	# The far exit is a drawbridge. A blind extension of the main floor
	# would make the player walk across the moat before lowering it.
	u.check(_ground_at(Vector3(0, 1, -29)).is_empty(), "moat clear before bridge opens")


func _paths() -> void:
	var nav: RID = player.get_world_3d().navigation_map
	for lane: float in LANES:
		var a := Vector3(lane, 0, 19.5)
		var b := Vector3(lane, 0, 28.6)
		_route(nav, a, b, "arrive_%d" % lane)
		_route(nav, b, a, "return_%d" % lane)
	_route(nav, Vector3(0, 0, -19.6), Vector3(0, 0, -38), "lowered_bridge")


func _route(nav: RID, a: Vector3, b: Vector3, tag: String) -> void:
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, a, b, true)
	u.check(path.size() > 1, tag + " connected")
	if path.size() <= 1:
		return
	var distance: float = 0.0
	for i in range(1, path.size()):
		distance += path[i - 1].distance_to(path[i])
	u.check(path[0].distance_to(a) < 0.56 and path[-1].distance_to(b) < 0.56, tag + " endpoints")
	u.check(distance < a.distance_to(b) + 1.5, tag + " no detour")
	_routes[tag] = [str(path[0]), str(path[-1]), distance]


func _walk(x: float) -> void:
	player.global_position = Vector3(x, 0.016, 20)
	player.velocity = Vector3.ZERO
	await u.frames(4)
	var low: float = 0.0
	var high: float = 0.0
	var stops: Array[float] = []
	for forward: bool in [true, false]:
		_face(Vector3(x, 1.55, 29.3 if forward else 18.2))
		await u.frames(4)
		if _draw and x == 18.0:
			await u.screenshot("courtyard" if forward else "return")
		var first: Vector2 = pad.size * Vector2(0.18, 0.78)
		var swipe: Vector2 = Vector2.UP * pad.size.y * 0.25
		_tap(0, first, true)
		_drag(0, first + swipe, swipe)
		for step in 165:
			await physics_frame
			var p: Vector3 = player.global_position
			low = minf(low, p.y)
			high = maxf(high, p.y)
			if low < -0.25 or (p.z >= 28.6 if forward else p.z <= 20.0):
				break
		var z: float = player.global_position.z
		stops.append(z)
		u.check(z >= 28.5 if forward else z <= 20.1, "cross lane %d %s" % [x, forward])
		_tap(0, first + swipe, false)
		await u.frames(6)
		if low < -0.25:
			break
	u.check(low > -0.015 and high < 0.05, "level at seam %d" % x)
	u.data["lane%d" % x] = [stops, low, high]


func _pursuit() -> void:
	player.global_position = Vector3(18.0, 0.012, 28.5)
	player.velocity = Vector3.ZERO
	await u.frames(4)
	_face(Vector3(18.0, 1.5, 19.0))
	var foe: Node3D = mission._spawn_enemy(Vector3(18.0, 0.012, 19.0), &"xeno", &"yard", true)
	var near: float = INF
	var low: float = 0.0
	for step in 320:
		await physics_frame
		if not is_instance_valid(foe):
			break
		near = minf(near, foe.global_position.distance_to(player.global_position))
		low = minf(low, foe.global_position.y)
		if near < 2.1:
			break
	u.check(near < 2.1 and low > -0.07, "yard patrol follows the runner over the old edge")
	if _draw:
		await u.screenshot("pursuit")
	if is_instance_valid(foe):
		u.data["patrol"] = [str(foe.global_position), near, low]
		foe.queue_free()
