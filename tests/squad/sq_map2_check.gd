extends SceneTree
## SQ-MAP2 check for the second big map "工业数据港" (Map02Dataport.tscn).
##
## Verifies the map contract (SquadMap API, direct children, marker names + meta counts), both
## baked navigation meshes, all nine hero nav paths from every squad start to every teleporter site,
## a real player walk across one boardwalk, the crane-deck jump pad landing (the map's
## height-difference route) with a physics body, and the frame-split staged reveal load.
## Rendered runs save screenshots.
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_map2_check.gd --label sq-map2
##   (add -- quick to skip the walk; add --resolution WxH for the shots)
## Prints SQ_MAP2_RESULT checks=N failures=M.

const MAP_PATH := "res://game/squad/maps/map02_dataport/Map02Dataport.tscn"
const HERO_NAV_LAYER := 1
const PATH_END_TOLERANCE := 1.5
const WALK_TIMEOUT_S := 90.0

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []
var _args: PackedStringArray = OS.get_cmdline_user_args()
var _frame_log: Array[float] = []
var _frame_watch: bool = false
var _frame_last_us: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _physics(count: int) -> void:
	for i in count:
		await physics_frame


func _process(_delta: float) -> bool:
	if _frame_watch:
		var now: int = Time.get_ticks_usec()
		if _frame_last_us > 0:
			_frame_log.append(float(now - _frame_last_us) / 1000.0)
		_frame_last_us = now
	return false


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless" or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _run() -> void:
	# --- direct instantiation, the way RunFlow loads a map scene
	_check(ResourceLoader.exists(MAP_PATH), "Map02Dataport.tscn exists")
	var packed: PackedScene = load(MAP_PATH) as PackedScene
	_check(packed != null, "Map02Dataport.tscn loads as a PackedScene")
	if packed == null:
		_finish()
		return
	var map: Node3D = packed.instantiate() as Node3D
	_check(map != null and map.get_script() != null, "map root is a SquadMap script node")
	if map == null:
		_finish()
		return
	# --- load measurement: the map's own staged reveal (stage_reveal) splits material compilation
	_frame_last_us = Time.get_ticks_usec()
	_frame_watch = true
	root.add_child(map)
	for i in 2:
		await process_frame
	map.call(&"stage_reveal")
	var revealed_after: int = -1
	for i in 600:
		await RenderingServer.frame_post_draw
		if bool(map.call(&"is_revealed")):
			revealed_after = i + 1
			break
	await RenderingServer.frame_post_draw
	_frame_watch = false
	_record_load(revealed_after)
	_check(revealed_after > 0, "staged reveal finishes")
	# --- contract
	_check(map.get(&"map_id") == &"data_port", "map_id is data_port")
	_check(String(map.get(&"display_key")) == "squad.map02", "display_key is squad.map02")
	_check(String(map.get(&"display_default")) == "工业数据港", "display_default is 工业数据港")
	# RunFlow reads the map list from the run sequence; index 2 must be this scene with this id.
	var seq: Resource = load("res://game/squad/data/run/map_sequence.tres")
	_check(seq != null, "run map sequence loads")
	if seq != null:
		var paths: PackedStringArray = seq.get("map_paths")
		var ids: PackedStringArray = seq.get("map_ids")
		_check(paths.size() >= 2 and paths[1] == MAP_PATH, "sequence second map is Map02Dataport.tscn")
		_check(ids.size() >= 2 and ids[1] == "data_port", "sequence second map id is data_port")
	for child in ["Terrain", "Props", "Markers", "NavigationRegion3D", "NavigationRegionBoss",
			"Background", "WorldEnvironment", "Sun"]:
		_check(map.get_node_or_null(child) != null, "map has " + child)
	_check_markers(map)
	await _check_nav(map)
	await _check_routes(map)
	if not "quick" in _args:
		await _walk_boardwalk(map)
	await _check_jump_pad(map)
	await _capture_shots(map)
	_finish()


func _record_load(revealed_after: int) -> void:
	var worst: float = 0.0
	var over: int = 0
	for ms in _frame_log:
		worst = maxf(worst, ms)
		if ms > 500.0:
			over += 1
	_data["load"] = {
		"path": "add Map02Dataport to the tree -> stage_reveal() splits first-draw shader/geometry cost",
		"frame_ms": _frame_log, "max_frame_ms": worst, "frames_over_500ms": over,
		"reveal_frames": revealed_after,
	}
	_check(over == 0, "no load frame over 500 ms (worst %.1f ms)" % worst)


func _check_markers(map: Node3D) -> void:
	var chests: Array = map.call(&"chest_spots") as Array
	var small: Array = map.call(&"chest_spots", &"small") as Array
	var large: Array = map.call(&"chest_spots", &"large") as Array
	var chance: Array = map.call(&"shrine_spots", &"chance") as Array
	var combat: Array = map.call(&"shrine_spots", &"combat") as Array
	var zones: Array = map.call(&"spawn_zones") as Array
	_data["markers"] = {
		"starts": (map.call(&"squad_starts") as Array).size(),
		"sites": (map.call(&"teleporter_sites") as Array).size(),
		"chests": chests.size(), "chests_small": small.size(), "chests_large": large.size(),
		"shrines_chance": chance.size(), "shrines_combat": combat.size(),
		"supplies": (map.call(&"supply_spots") as Array).size(), "spawn_zones": zones.size(),
		"kill_y": float(map.call(&"kill_y")),
	}
	_check((map.call(&"squad_starts") as Array).size() == 3, "3 SquadStart_*")
	_check((map.call(&"teleporter_sites") as Array).size() == 3, "3 TeleporterSite_*")
	_check(chests.size() == 15 and small.size() == 12 and large.size() == 3, "15 ChestSpot_* (12 small / 3 large)")
	_check((map.call(&"shrine_spots") as Array).size() == 4 and chance.size() == 2 and combat.size() == 2,
			"4 ShrineSpot_* (2 chance / 2 combat)")
	_check((map.call(&"supply_spots") as Array).size() == 3, "3 SupplySpot_*")
	_check(zones.size() == 8, "8 SpawnZone_*")
	var all_radius: bool = true
	for z: Marker3D in zones:
		all_radius = all_radius and z.has_meta(&"radius") and float(z.get_meta(&"radius")) > 0.0
	_check(all_radius, "every SpawnZone_* has a positive radius meta")
	var kill: Node = map.get_node_or_null(^"Markers/KillZ")
	_check(kill != null and kill.has_meta(&"kill_y") and float(map.call(&"kill_y")) < -5.0, "KillZ has kill_y below the quays")


func _check_nav(map: Node3D) -> void:
	var hero: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	var boss: NavigationRegion3D = map.call(&"navigation_region", true) as NavigationRegion3D
	var hero_polys: int = hero.navigation_mesh.get_polygon_count() if hero != null and hero.navigation_mesh != null else 0
	var boss_polys: int = boss.navigation_mesh.get_polygon_count() if boss != null and boss.navigation_mesh != null else 0
	var boss_radius: float = boss.navigation_mesh.agent_radius if boss != null and boss.navigation_mesh != null else 0.0
	_data["nav"] = {"hero_polygons": hero_polys, "boss_polygons": boss_polys, "boss_radius": boss_radius}
	_check(hero_polys > 0, "hero navigation mesh has polygons (%d)" % hero_polys)
	_check(boss_polys > 0, "boss navigation mesh has polygons (%d)" % boss_polys)
	_check(absf(boss_radius - 4.0) < 0.01, "boss navigation mesh agent radius is 4 m")
	var nav_map: RID = hero.get_navigation_map()
	for i in 60:
		if NavigationServer3D.map_get_iteration_id(nav_map) > 0:
			break
		await physics_frame


## Every squad start reaches every teleporter site on the hero navigation mesh.
func _check_routes(map: Node3D) -> void:
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	var nav_map: RID = region.get_navigation_map()
	var routes: Array = []
	var all_ok: bool = true
	for start: Marker3D in map.call(&"squad_starts") as Array:
		for site: Marker3D in map.call(&"teleporter_sites") as Array:
			var from: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, start.global_position)
			var to: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, site.global_position)
			var path: PackedVector3Array = NavigationServer3D.map_get_path(nav_map, from, to, true, HERO_NAV_LAYER)
			var length: float = 0.0
			for k in range(1, path.size()):
				length += path[k].distance_to(path[k - 1])
			var reached: bool = (path.size() >= 2
					and path[path.size() - 1].distance_to(site.global_position) < PATH_END_TOLERANCE + 2.5
					and from.distance_to(start.global_position) < PATH_END_TOLERANCE + 2.5)
			all_ok = all_ok and reached
			routes.append({"from": String(start.name), "to": String(site.name), "points": path.size(),
					"length_m": snappedf(length, 0.1), "reached": reached})
	_data["routes"] = routes
	_check(routes.size() == 9 and all_ok, "3 starts x 3 teleporter sites all have hero nav paths")


## A physics body walks SquadStart_1 -> TeleporterSite_3 across the main<->west-pier boardwalk.
func _walk_boardwalk(map: Node3D) -> void:
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	var nav_map: RID = region.get_navigation_map()
	var start: Marker3D = (map.call(&"squad_starts") as Array)[0] as Marker3D
	var site: Marker3D = (map.call(&"teleporter_sites") as Array)[2] as Marker3D
	var walker := _make_walker(map, start.global_position + Vector3.UP * 1.0)
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
			nav_map, NavigationServer3D.map_get_closest_point(nav_map, walker.global_position),
			NavigationServer3D.map_get_closest_point(nav_map, site.global_position), true, HERO_NAV_LAYER)
	var index: int = 1
	var elapsed: float = 0.0
	var min_y: float = walker.global_position.y
	var max_slope: float = 0.0
	var step: float = 1.0 / float(Engine.physics_ticks_per_second)
	var g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	while index < path.size() and elapsed < WALK_TIMEOUT_S:
		var to_point: Vector3 = path[index] - walker.global_position
		to_point.y = 0.0
		if to_point.length() < 0.6:
			index += 1
			continue
		var dir: Vector3 = to_point.normalized()
		walker.velocity.x = dir.x * 5.0
		walker.velocity.z = dir.z * 5.0
		walker.velocity.y = 0.0 if walker.is_on_floor() else walker.velocity.y - g * step
		walker.move_and_slide()
		await physics_frame
		elapsed += step
		min_y = minf(min_y, walker.global_position.y)
		if walker.is_on_floor():
			max_slope = maxf(max_slope, rad_to_deg(walker.get_floor_angle()))
	var end_gap: float = Vector2(walker.global_position.x - site.global_position.x,
			walker.global_position.z - site.global_position.z).length()
	_data["walk"] = {"from": "SquadStart_1", "to": "TeleporterSite_3", "path_points": path.size(),
			"seconds": snappedf(elapsed, 0.01), "end_gap_m": snappedf(end_gap, 0.01),
			"min_y": snappedf(min_y, 0.01), "max_floor_slope_deg": snappedf(max_slope, 0.1)}
	_check(end_gap < 3.0, "walker crosses the boardwalk to the west pier (gap %.2f m)" % end_gap)
	_check(min_y > float(map.call(&"kill_y")) + 10.0, "walk never falls toward kill_y")
	_check(max_slope <= 35.5, "walked floor slope <= 35 deg (max %.1f)" % max_slope)
	walker.queue_free()


func _make_walker(map: Node3D, at: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.8
	shape.shape = cap
	body.add_child(shape)
	map.add_child(body)
	body.global_position = at
	return body


## The crane-deck jump pad launches a physics body that lands on the raised container deck.
func _check_jump_pad(map: Node3D) -> void:
	var pad: Area3D = map.get_node_or_null(^"Props/JumpPad_CraneDeck") as Area3D
	_check(pad != null, "crane-deck jump pad present")
	if pad == null:
		return
	var goal: Vector3 = pad.call(&"target_point") as Vector3
	var body := _make_walker(map, pad.global_position + Vector3(0.0, 1.0, 3.0))
	var launched: bool = false
	var peak: float = body.global_position.y
	var step: float = 1.0 / float(Engine.physics_ticks_per_second)
	var g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	for i in 360:
		# The pad sets the ballistic velocity during a physics step; read it at the top of the next.
		if not launched and body.velocity.y > 3.0:
			launched = true
		if not launched:
			var d: Vector3 = pad.global_position - body.global_position
			d.y = 0.0
			var dir: Vector3 = d.normalized()
			body.velocity.x = dir.x * 4.0
			body.velocity.z = dir.z * 4.0
			body.velocity.y = 0.0 if body.is_on_floor() else body.velocity.y - g * step
		else:
			body.velocity.y -= g * step
		body.move_and_slide()
		peak = maxf(peak, body.global_position.y)
		if launched and body.is_on_floor():
			break
		await physics_frame
	await _physics(10)
	var land: Vector3 = body.global_position
	_data["jump_pad"] = {"pad": [pad.global_position.x, pad.global_position.y, pad.global_position.z],
			"target": [goal.x, goal.y, goal.z], "landed": [land.x, land.y, land.z],
			"rise_m": snappedf(land.y - pad.global_position.y, 0.01), "peak_y": snappedf(peak, 0.01),
			"landing_gap_m": snappedf(Vector2(land.x - goal.x, land.z - goal.z).length(), 0.01)}
	_check(launched, "jump pad launches the body")
	_check(land.y > goal.y - 0.8 and Vector2(land.x - goal.x, land.z - goal.z).length() < 3.5,
			"body lands on the raised container deck (y %.2f, target %.2f)" % [land.y, goal.y])
	body.queue_free()


func _capture_shots(map: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var start: Marker3D = (map.call(&"squad_starts") as Array)[0] as Marker3D
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.current = true
	map.add_child(cam)
	# Shoulder-style "actual gameplay" view: right 0.7 m, up 1.7 m, back 3.6 m of the start marker.
	var xf: Transform3D = start.global_transform
	var forward: Vector3 = -xf.basis.z
	var right: Vector3 = xf.basis.x
	cam.global_position = start.global_position + right * 0.7 + Vector3.UP * 1.7 - forward * 3.6
	cam.look_at(start.global_position + forward * 14.0 + Vector3.UP * 0.6, Vector3.UP)
	await _frames(3)
	await _shot("map2_gameplay")
	cam.global_position = start.global_position + Vector3(6.0, 16.0, 22.0)
	cam.look_at(start.global_position + Vector3(-14.0, 4.0, -46.0), Vector3.UP)
	await _frames(3)
	await _shot("map2_overview")
	cam.global_position = start.global_position + Vector3(2.0, 2.4, 7.0)
	cam.look_at(start.global_position + Vector3(-6.0, 0.4, -14.0), Vector3.UP)
	await _frames(3)
	await _shot("map2_ground_closeup")
	map.remove_child(cam)
	cam.free()


func _finish() -> void:
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	print("SQ_MAP2_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	quit(0 if _failures.is_empty() else 1)
