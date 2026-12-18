extends SceneTree
## SQ-VIS skeleton check: main menu -> 英雄小队 -> (SQ-INT) background load -> hero select 开始清理 ->
## SquadRoot with map, shoulder camera following the player hero, both HUD slot skeletons, map
## markers. Then (SQ-VIS-2) the map itself:
## navigation paths from every squad start to every teleporter site, the player hero walking
## one representative route with real physics, the jump pad launch onto the plateau, the kill_y
## marker below every walkable top, a ground close-up and a runtime window resize. The menu ->
## map entry is timed per frame (load measurement). Rendered runs save screenshots.
## Since SQ-INT the hero is a real SquadHero: the check hands it to input owner &"script" and
## drives its HeroIntent (move along a world direction, view yaw / pitch). Once the run is playing
## the spawn director is stopped and its enemies cleared so the walk is not interrupted.
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_vis_check.gd --label sq-vis --realtime
##   (add --resolution 2560x1080 / 1024x768 / 844x390 for the other shots; `-- quick` skips the walk)
## Prints SQ_VIS_RESULT checks=N failures=M.

## Hero navigation layer and the agent the hero mesh was baked for.
const HERO_NAV_LAYER := 1
## Max allowed straight-line gap between a path end and its requested point (m).
const PATH_END_TOLERANCE := 1.5
## Seconds the walk may take before it counts as stuck.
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


## Frame-to-frame wall time while `_frame_watch` is on (load measurement).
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
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(4)
	var classic: Node = current_scene.get_node_or_null("GameRoot")
	_check(classic != null, "classic GameRoot loads under Main")
	if classic == null:
		_finish()
		return
	var menus: Node = classic.get_node("MenuLayer/Menus")
	_check(bool(menus.call(&"main_menu_visible")), "main menu shows at launch")
	var squad_button: Button = menus.call(&"squad_button") as Button
	_check(squad_button != null and squad_button.is_visible_in_tree(), "英雄小队 button visible")
	# Load measurement: the synchronous press (load + instantiate + add SquadRoot), then the wall
	# time of every frame until the map's staged reveal has drawn every part (plus two frames).
	await _frames(2)
	_frame_log.clear()
	_frame_last_us = Time.get_ticks_usec()
	_frame_watch = true
	var t0: int = Time.get_ticks_usec()
	squad_button.pressed.emit()
	_data["enter_sync_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	# SquadRoot loads in the background (SquadEntry.enter_async), then shows the hero select;
	# 开始清理 with the default hero loads map 1 through RunFlow.
	var select_after: int = -1
	for i in 900:
		await process_frame
		var waiting: Node = current_scene.get_node_or_null("SquadRoot")
		if waiting != null:
			select_after = i + 1
			await _frames(2)
			var start_button: Button = waiting.get_node("MenuLayer/HeroSelect").get_node("%StartButton") as Button
			start_button.pressed.emit()
			break
	_data["menu_to_select_frames"] = select_after
	_check(select_after > 0, "hero select appears after the background load")
	var revealed_after: int = -1
	for i in 600:
		await RenderingServer.frame_post_draw
		var entered: Node = current_scene.get_node_or_null("SquadRoot")
		var entered_map: Node = entered.call(&"current_map") as Node if entered != null else null
		if entered_map != null and bool(entered_map.call(&"is_revealed")):
			revealed_after = i + 1
			break
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	_frame_watch = false
	_data["reveal_frames"] = revealed_after
	_check(revealed_after > 0, "map staged reveal finishes")
	_record_load()
	var squad: Node = current_scene.get_node_or_null("SquadRoot")
	_check(squad != null, "SquadRoot replaces the classic root")
	_check(current_scene.get_node_or_null("GameRoot") == null, "classic root removed")
	if squad == null:
		_finish()
		return
	for path in ["World", "Heroes", "Enemies", "Run", "Camera", "HudLayer", "Effects", "Audio",
			"HudLayer/SquadHudMobile", "HudLayer/SquadHudPc"]:
		_check(squad.get_node_or_null(path) != null, "SquadRoot has " + path)
	var map: Node = squad.call(&"current_map") as Node
	_check(map != null, "map instanced under World")
	if map != null:
		for child in ["Terrain", "Props", "NavigationRegion3D", "Markers", "WorldEnvironment", "Sun"]:
			_check(map.get_node_or_null(child) != null, "map has " + child)
		_check((map.call(&"squad_starts") as Array).size() == 3, "3 squad starts")
		_check((map.call(&"teleporter_sites") as Array).size() == 3, "3 teleporter sites")
		_check(float(map.call(&"kill_y")) < -5.0, "kill_y marker set")
	var camera: Node3D = squad.get_node("Camera") as Node3D
	var hero: Node3D = squad.call(&"followed_hero") as Node3D
	_check(hero != null and camera.call(&"target") == hero, "camera follows the hero")
	await _settle_run(squad, hero)
	var cam3d: Camera3D = camera.get_node("Yaw/Pitch/SpringArm3D/Camera3D") as Camera3D
	_check(cam3d == root.get_viewport().get_camera_3d(), "shoulder camera is current")
	if hero != null:
		var to_hero: Vector3 = hero.global_position - cam3d.global_position
		_data["camera_offset"] = [to_hero.x, to_hero.y, to_hero.z]
		_check(to_hero.length() > 2.5 and to_hero.length() < 6.0, "camera 2.5-6 m from hero")
	await _frames(2)
	await _shot("squad_1280x720")
	if map != null and hero != null:
		await _check_routes(map as Node3D)
		await _check_jump_pad(map as Node3D, hero as CharacterBody3D)
		_check_kill_y(map as Node3D)
		if not "quick" in _args:
			await _walk_route(map as Node3D, hero as CharacterBody3D, camera)
		await _close_up(map as Node3D, hero as CharacterBody3D, camera)
		await _resize_shot(hero as CharacterBody3D, camera, map as Node3D)
	_finish()


func _record_load() -> void:
	var worst: float = 0.0
	var over: int = 0
	for ms in _frame_log:
		worst = maxf(worst, ms)
		if ms > 500.0:
			over += 1
	_data["load"] = {
		"path": "main menu 英雄小队 button -> background load -> hero select 开始清理 -> RunFlow Map01Neon + heroes + HUD drawn",
		"enter_sync_ms": _data.get("enter_sync_ms", 0.0),
		"frame_ms": _frame_log,
		"max_frame_ms": worst,
		"frames_over_500ms": over,
		"realtime": not DisplayServer.get_name() == "headless",
	}
	_check(over == 0, "no load frame over 500 ms (worst %.1f ms)" % worst)


## Wait for the landing to end, stop the spawn director and clear its enemies, and hand the player
## hero to the check (input owner &"script").
func _settle_run(squad: Node, hero: Node3D) -> void:
	var run: Node = squad.get_node("Run")
	for i in 600:
		if int(run.get(&"state")) == 3:
			break
		await physics_frame
	var director: Node = run.get_node("SpawnDirector")
	director.set(&"active", false)
	director.call(&"clear_enemies")
	# The walk / jump-pad / close-up parts test the map itself: remove the run objects RunFlow placed
	# on the markers (a chest on ChestSpot_02 stands on the SquadStart_1 -> TeleporterSite_1 path;
	# the baked navmesh does not know run objects, recorded in SQ-INT-2 results).
	var objects: Node = run.get_node("Objects")
	_data["run_objects_removed"] = objects.get_child_count()
	for child in objects.get_children():
		child.queue_free()
	if hero != null:
		hero.call(&"set_input_owner", &"script")
	await _physics(2)


## Drive the SquadHero along a world direction (ZERO stops): view yaw turns to it, intent.move forward.
func _drive(hero: Node3D, dir: Vector3) -> void:
	var intent: Object = hero.get(&"intent")
	if dir == Vector3.ZERO:
		intent.set(&"move", Vector2.ZERO)
		return
	_face(hero, dir)
	intent.set(&"move", hero.call(&"world_to_move", dir))


## Turn the hero's view (the shoulder camera mirrors it) along a world direction.
func _face(hero: Node3D, dir: Vector3) -> void:
	hero.set(&"view_yaw", atan2(-dir.x, -dir.z))


## Look down by `amount` radians (negative looks up), like the camera's apply_look(0, amount).
func _look_down(hero: Node3D, amount: float) -> void:
	hero.set(&"view_pitch", float(hero.get(&"view_pitch")) - amount)


## Every squad start reaches every teleporter site on the hero navigation mesh.
func _check_routes(map: Node3D) -> void:
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	_check(region != null and region.navigation_mesh != null, "hero navigation region present")
	if region == null:
		return
	var nav_map: RID = region.get_navigation_map()
	# Wait until the region is synced into the map (first physics frames after entering).
	for i in 30:
		if NavigationServer3D.map_get_iteration_id(nav_map) > 0:
			break
		await physics_frame
	var routes: Array = []
	var all_ok: bool = true
	for start: Marker3D in map.call(&"squad_starts") as Array:
		for site: Marker3D in map.call(&"teleporter_sites") as Array:
			var from: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, start.global_position)
			var to: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, site.global_position)
			var path: PackedVector3Array = NavigationServer3D.map_get_path(
					nav_map, from, to, true, HERO_NAV_LAYER
			)
			var length: float = 0.0
			for k in range(1, path.size()):
				length += path[k].distance_to(path[k - 1])
			var reached: bool = (
					path.size() >= 2
					and path[path.size() - 1].distance_to(site.global_position) < PATH_END_TOLERANCE + 2.5
					and from.distance_to(start.global_position) < PATH_END_TOLERANCE + 2.5
			)
			all_ok = all_ok and reached
			routes.append({"from": String(start.name), "to": String(site.name), "points": path.size(),
					"length_m": snappedf(length, 0.1), "reached": reached})
	_data["routes"] = routes
	_check(routes.size() == 9 and all_ok, "3 starts x 3 teleporter sites all have hero nav paths")


## The player hero walks the path from SquadStart_1 to TeleporterSite_1 with real physics.
func _walk_route(map: Node3D, hero: CharacterBody3D, camera: Node) -> void:
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	var nav_map: RID = region.get_navigation_map()
	var start: Marker3D = (map.call(&"squad_starts") as Array)[0] as Marker3D
	var site: Marker3D = (map.call(&"teleporter_sites") as Array)[0] as Marker3D
	hero.call(&"teleport_to", start.global_position + Vector3.UP * 0.2)
	await _physics(10)
	var path: PackedVector3Array = NavigationServer3D.map_get_path(
			nav_map, NavigationServer3D.map_get_closest_point(nav_map, hero.global_position),
			NavigationServer3D.map_get_closest_point(nav_map, site.global_position), true, HERO_NAV_LAYER
	)
	var index: int = 1
	var elapsed: float = 0.0
	var min_y: float = hero.global_position.y
	var max_slope_deg: float = 0.0
	var floor_frames: int = 0
	var frames: int = 0
	var trace: Array = []
	var shot_taken: bool = false
	var step: float = 1.0 / float(Engine.physics_ticks_per_second)
	while index < path.size() and elapsed < WALK_TIMEOUT_S:
		var to_point: Vector3 = path[index] - hero.global_position
		to_point.y = 0.0
		if to_point.length() < 0.6:
			index += 1
			continue
		var dir: Vector3 = to_point.normalized()
		_drive(hero, dir)
		await physics_frame
		elapsed += step
		frames += 1
		min_y = minf(min_y, hero.global_position.y)
		if hero.is_on_floor():
			floor_frames += 1
			max_slope_deg = maxf(max_slope_deg, rad_to_deg(hero.get_floor_angle()))
		if frames % 60 == 0:
			trace.append([snappedf(hero.global_position.x, 0.1), snappedf(hero.global_position.y, 0.1),
					snappedf(hero.global_position.z, 0.1)])
		if not shot_taken and hero.global_position.distance_to(site.global_position) < 45.0:
			shot_taken = true
			await _shot("walk_bridge_north")
	_drive(hero, Vector3.ZERO)
	await _physics(5)
	var end_gap: float = Vector2(hero.global_position.x - site.global_position.x,
			hero.global_position.z - site.global_position.z).length()
	_data["walk"] = {
		"from": String(start.name), "to": String(site.name), "path_points": path.size(),
		"seconds": snappedf(elapsed, 0.01), "end_gap_m": snappedf(end_gap, 0.01),
		"min_y": snappedf(min_y, 0.01), "max_floor_slope_deg": snappedf(max_slope_deg, 0.1),
		"floor_ratio": snappedf(float(floor_frames) / maxf(float(frames), 1.0), 0.01), "trace": trace,
	}
	_check(end_gap < 2.5, "player hero walks SquadStart_1 -> TeleporterSite_1 (gap %.2f m)" % end_gap)
	_check(min_y > float(map.call(&"kill_y")) + 10.0, "walk never falls toward kill_y")
	_check(max_slope_deg <= 35.5, "walked floor slope <= 35 deg (max %.1f)" % max_slope_deg)


## The jump pad launches the hero onto the plateau top.
func _check_jump_pad(map: Node3D, hero: CharacterBody3D) -> void:
	var pad: Area3D = map.get_node_or_null(^"Props/JumpPad_Plateau") as Area3D
	_check(pad != null, "plateau jump pad present")
	if pad == null:
		return
	var goal: Vector3 = pad.call(&"target_point") as Vector3
	_drive(hero, Vector3.ZERO)
	# Stand 3 m in front of the pad and step onto it.
	var approach: Vector3 = pad.global_position + Vector3(0, 0.2, 3.0)
	hero.call(&"teleport_to", approach)
	await _physics(20)
	var to_pad: Vector3 = pad.global_position - hero.global_position
	to_pad.y = 0.0
	var launched: bool = false
	var peak: float = hero.global_position.y
	for i in 360:
		if not launched:
			var d: Vector3 = to_pad.normalized()
			_drive(hero, d)
		else:
			_drive(hero, Vector3.ZERO)
		await physics_frame
		peak = maxf(peak, hero.global_position.y)
		if bool(hero.call(&"is_launched")):
			launched = true
		elif launched and hero.is_on_floor():
			break
	await _physics(10)
	var land: Vector3 = hero.global_position
	_data["jump_pad"] = {
		"pad": [pad.global_position.x, pad.global_position.y, pad.global_position.z],
		"target": [goal.x, goal.y, goal.z], "landed": [land.x, land.y, land.z],
		"rise_m": snappedf(land.y - pad.global_position.y, 0.01), "peak_y": snappedf(peak, 0.01),
		"landing_gap_m": snappedf(Vector2(land.x - goal.x, land.z - goal.z).length(), 0.01),
	}
	_check(launched, "jump pad launches the hero")
	_check(land.y > goal.y - 0.6 and Vector2(land.x - goal.x, land.z - goal.z).length() < 3.0,
			"jump pad lands the hero on the plateau (y %.2f, target %.2f)" % [land.y, goal.y])


## kill_y sits below every walkable top and under the deepest island underside.
func _check_kill_y(map: Node3D) -> void:
	var kill_y: float = float(map.call(&"kill_y"))
	var lowest_marker: float = INF
	for child in (map.call(&"markers") as Node3D).get_children():
		if child is Marker3D and String(child.name) != "KillZ":
			lowest_marker = minf(lowest_marker, (child as Marker3D).global_position.y)
	_data["kill_y"] = {"kill_y": kill_y, "lowest_marker_y": lowest_marker}
	_check(kill_y < lowest_marker - 15.0, "kill_y is at least 15 m below every marker")


## Close-up of the paving and grass from a low angle at the central plaza (ground texture proof).
func _close_up(map: Node3D, hero: CharacterBody3D, camera: Node) -> void:
	var start: Marker3D = (map.call(&"squad_starts") as Array)[0] as Marker3D
	hero.call(&"teleport_to", start.global_position + Vector3(0, 0.2, -6.0))
	_drive(hero, Vector3.ZERO)
	_face(hero, Vector3(0.4, 0.0, -1.0))
	_look_down(hero, 0.45)
	await _physics(20)
	await _frames(3)
	await _shot("ground_closeup")
	_look_down(hero, -0.45)


## Runtime window resize: the root viewport changes size and the camera keeps its horizontal
## coverage (FOV widens on narrower windows).
func _resize_shot(hero: CharacterBody3D, camera: Node, map: Node3D) -> void:
	var start: Transform3D = map.call(&"start_transform", 0) as Transform3D
	hero.call(&"teleport_to", start.origin + Vector3.UP * 0.2)
	_face(hero, -start.basis.z)
	await _physics(10)
	var cam3d: Camera3D = camera.get_node("Yaw/Pitch/SpringArm3D/Camera3D") as Camera3D
	var before_fov: float = cam3d.fov
	var before: Vector2i = root.size
	root.size = Vector2i(900, 900)
	await _frames(4)
	var after_fov: float = cam3d.fov
	_data["resize"] = {"before": [before.x, before.y], "after": [root.size.x, root.size.y],
			"fov_before": before_fov, "fov_after": after_fov}
	_check(after_fov > before_fov + 1.0, "narrower runtime window widens the vertical FOV")
	await _shot("resize_900x900")
	root.size = before
	await _frames(2)


func _finish() -> void:
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	print("SQ_VIS_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	quit(0 if _failures.is_empty() else 1)
