extends SceneTree
## SQ-MAP34 check: the two new themed maps (storybook garden, wasteland junkyard) and the finished
## Algorithm-core arena. For each map it asserts the root contract, marker counts and meta, both
## navigation meshes, the 9 start -> teleporter routes (arena: 3 routes to BossSpawn after every
## tile restore()), the arena tile contract (warn/drop/restore/is_dropped/tile_radius) and the
## staged reveal with its worst frame interval, and takes a play-view screenshot plus a ground
## close-up. Rendered run (not --headless):
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_map34_check.gd --label sq-map34
## Prints SQ_MAP34_RESULT checks=N failures=M.

const MAPS: Array[Dictionary] = [
	{"scene": "res://game/squad/maps/map03_garden/Map03Garden.tscn", "id": "garden",
		"key": "squad.map03", "label": "map03", "arena": false},
	{"scene": "res://game/squad/maps/map04_junkyard/Map04Junkyard.tscn", "id": "junkyard",
		"key": "squad.map04", "label": "map04", "arena": false},
	{"scene": "res://game/squad/maps/arena_core/ArenaCore.tscn", "id": "arena_core",
		"key": "squad.arena", "label": "arena", "arena": true},
]
const ROOT_CHILDREN: Array[String] = ["Terrain", "Props", "Markers", "NavigationRegion3D",
	"NavigationRegionBoss", "Background", "WorldEnvironment", "Sun"]
const HERO_NAV_LAYER := 1

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		printerr("FAIL: " + label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _physics(count: int) -> void:
	for i in count:
		await physics_frame


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _run() -> void:
	for cfg: Dictionary in MAPS:
		await _check_map(cfg)
	print("SQ_MAP34_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	quit(0 if _failures.is_empty() else 1)


func _check_map(cfg: Dictionary) -> void:
	var label: String = String(cfg["label"])
	var scene_path: String = String(cfg["scene"])
	var arena: bool = bool(cfg["arena"])
	_check(ResourceLoader.exists(scene_path), label + ": scene exists")
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		_check(false, label + ": scene loads")
		return
	var map: Node3D = packed.instantiate() as Node3D
	root.add_child(map)
	await _physics(4)
	_check(map.get_script() != null, label + ": root has a script")
	_check(String(map.get(&"map_id")) == String(cfg["id"]), label + ": map_id is " + String(cfg["id"]))
	_check(String(map.get(&"display_key")) == String(cfg["key"]), label + ": display_key is " + String(cfg["key"]))
	_check(String(map.get(&"display_default")) != "", label + ": display_default set")
	for child in ROOT_CHILDREN:
		_check(map.get_node_or_null(NodePath(child)) != null, label + ": root child " + child)
	# markers
	_check((map.call(&"squad_starts") as Array).size() == 3, label + ": 3 squad starts")
	if not arena:
		_check((map.call(&"teleporter_sites") as Array).size() == 3, label + ": 3 teleporter sites")
		_check((map.call(&"supply_spots") as Array).size() == 3, label + ": 3 supply spots")
		_check((map.call(&"spawn_zones") as Array).size() == 8, label + ": 8 spawn zones")
		var chests: Array = map.call(&"chest_spots") as Array
		var large: Array = map.call(&"chest_spots", &"large") as Array
		_check(chests.size() == 15 and large.size() == 3, label + ": 15 chest spots (3 large)")
		var shrines: Array = map.call(&"shrine_spots") as Array
		_check(shrines.size() == 4, label + ": 4 shrine spots")
		_check((map.call(&"shrine_spots", &"chance") as Array).size() == 2, label + ": 2 chance shrines")
		_check((map.call(&"shrine_spots", &"combat") as Array).size() == 2, label + ": 2 combat shrines")
		var radii_ok: bool = true
		for zone: Node in map.call(&"spawn_zones") as Array:
			if float((zone as Node).get_meta(&"radius", 0.0)) <= 0.0:
				radii_ok = false
		_check(radii_ok, label + ": every spawn zone has a positive radius meta")
	_check(float(map.call(&"kill_y")) < -5.0, label + ": KillZ kill_y set")
	# nav meshes
	var hero_region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	var boss_region: NavigationRegion3D = map.call(&"navigation_region", true) as NavigationRegion3D
	_check(hero_region != null and hero_region.navigation_mesh != null
			and hero_region.navigation_mesh.get_polygon_count() > 0, label + ": hero navmesh non-empty")
	_check(boss_region != null and boss_region.navigation_mesh != null
			and boss_region.navigation_mesh.get_polygon_count() > 0, label + ": boss navmesh non-empty")
	if boss_region != null and boss_region.navigation_mesh != null:
		_check(is_equal_approx(boss_region.navigation_mesh.agent_radius, 4.0),
				label + ": boss navmesh agent_radius 4")
	# arena tiles
	if bool(cfg["arena"]):
		await _check_arena_tiles(map, label)
	# staged reveal + worst frame interval
	var reveal: Dictionary = await _reveal(map)
	_data[label + "_reveal"] = reveal
	_check(int(reveal["frames"]) > 0, label + ": staged reveal finishes")
	# play-view screenshots + route queries
	await _shoot_views(map, label, bool(cfg["arena"]))
	var starts: Array = map.call(&"squad_starts") as Array
	var targets: Array = []
	if bool(cfg["arena"]):
		targets = [map.get_node_or_null(^"Markers/BossSpawn")]
	else:
		targets = map.call(&"teleporter_sites") as Array
	var routes: Dictionary = await _nav_routes(map, starts, targets)
	_data[label + "_nav_mode"] = "boss_spawn" if bool(cfg["arena"]) else "teleporter_sites"
	_data[label + "_paths"] = routes["paths"]
	_check(int(routes["reached"]) == int(routes["total"]),
			label + ": %d/%d nav routes reach (restore included)" % [int(routes["reached"]), int(routes["total"])])
	root.remove_child(map)
	map.free()
	await _frames(2)


## The 16 drop tiles keep the SQ-ENEMY contract; restore() returns them and leaves the floor usable.
func _check_arena_tiles(map: Node3D, label: String) -> void:
	var tiles: Array = get_nodes_in_group(&"arena_tile")
	_check(tiles.size() == 16, label + ": 16 arena tiles in group arena_tile")
	var meta_ok: bool = true
	var methods_ok: bool = true
	for node: Node in tiles:
		if not node.has_meta(&"ring") or not node.has_meta(&"index"):
			meta_ok = false
		for m: StringName in [&"warn", &"drop", &"restore", &"is_dropped"]:
			if not node.has_method(m):
				methods_ok = false
	_check(meta_ok, label + ": every tile has ring/index meta")
	_check(methods_ok, label + ": every tile implements warn/drop/restore/is_dropped")
	if tiles.is_empty():
		return
	var first: Node = tiles[0]
	_check(float(first.get(&"tile_radius")) > 0.0, label + ": tile exposes tile_radius")
	first.call(&"warn", 0.5)
	first.call(&"drop")
	await _physics(2)
	_check(bool(first.call(&"is_dropped")), label + ": tile drop() reports dropped")
	first.call(&"restore")
	_check(not bool(first.call(&"is_dropped")), label + ": tile restore() clears dropped")
	for node: Node in tiles:
		node.call(&"restore")
	await _physics(2)


func _reveal(map: Node3D) -> Dictionary:
	var frames: int = 0
	var worst: float = 0.0
	var last: int = Time.get_ticks_usec()
	map.call(&"stage_reveal")
	for i in 600:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		worst = maxf(worst, float(now - last) / 1000.0)
		last = now
		frames += 1
		if bool(map.call(&"is_revealed")):
			break
	return {"frames": frames, "max_frame_ms": snappedf(worst, 0.1)}


## Play view (shoulder-style, behind a squad start) plus a ground close-up.
func _shoot_views(map: Node3D, label: String, arena: bool) -> void:
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 3000.0
	map.add_child(cam)
	cam.make_current()
	if arena:
		cam.global_position = Vector3(0.0, 9.0, 30.0)
		cam.look_at(Vector3(0.0, 1.0, 0.0), Vector3.UP)
	else:
		var start: Node3D = (map.call(&"squad_starts") as Array)[0] as Node3D
		var base: Vector3 = start.global_position
		cam.global_position = base + Vector3(3.0, 2.0, 8.0)
		cam.look_at(base + Vector3(-6.0, 1.0, -22.0), Vector3.UP)
	await _frames(4)
	await _shot("view_" + label)
	if arena:
		cam.global_position = Vector3(6.0, 3.2, 14.0)
		cam.look_at(Vector3(2.0, 0.0, 6.0), Vector3.UP)
	else:
		var point: Node3D = (map.call(&"squad_starts") as Array)[0] as Node3D
		var b: Vector3 = point.global_position
		cam.global_position = b + Vector3(0.0, 1.6, -3.0)
		cam.look_at(b + Vector3(0.4, -0.6, 4.0), Vector3.UP)
	await _frames(4)
	await _shot("closeup_" + label)
	cam.queue_free()


func _nav_routes(map: Node3D, starts: Array, targets: Array) -> Dictionary:
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	var nav_map: RID = region.get_navigation_map()
	for i in 60:
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(nav_map) > 0 and i > 10:
			break
	var paths: Array = []
	var reached: int = 0
	for s in starts:
		for t in targets:
			if s == null or t == null:
				continue
			var from: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, (s as Node3D).global_position)
			var to: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, (t as Node3D).global_position)
			var path: PackedVector3Array = NavigationServer3D.map_get_path(nav_map, from, to, true, HERO_NAV_LAYER)
			var length: float = 0.0
			for k in range(1, path.size()):
				length += path[k].distance_to(path[k - 1])
			var end_gap: float = 999.0
			if path.size() > 0:
				end_gap = path[path.size() - 1].distance_to(to)
			var ok: bool = path.size() >= 2 and end_gap < 3.0 and from.distance_to((s as Node3D).global_position) < 3.0
			if ok:
				reached += 1
			paths.append({"from": String((s as Node3D).name), "to": String((t as Node3D).name),
					"points": path.size(), "length_m": snappedf(length, 0.1), "end_gap_m": snappedf(end_gap, 0.01),
					"reached": ok})
	return {"paths": paths, "reached": reached, "total": starts.size() * targets.size()}
