extends "res://tests/induction/field_touch.gd"
## Real lesson, lever callback, paused insert, mover and checkpoint recovery.
## Capture only when drawing. Headless checks still exercise the exact poses.

var _machine: MeshInstance3D
var _surface: ShaderMaterial
var _body: Node3D
var _drawing: bool
var _views: Array[int] = []
var _mounted: Array[Vector3] = []


func _run() -> void:
	u = Util.new(self)
	_drawing = DisplayServer.get_name() != "headless"
	if u.out_dir.is_empty():
		var name: String = str(root.size.x) if _drawing else "headless"
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/hoist").path_join(name)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if not _drawing:
		game.open_main_menu()
	while _drawing and game.boot_loading():
		await process_frame
	pad = game.touch
	pad.force_visible = true
	game.start_induction()
	await _enter_lesson()
	_check_mesh()
	await _turn(false)
	await _die_and_continue()
	_check_open("checkpoint")
	await _deck_view()
	var prior: ShaderMaterial = _surface
	game.restart_level()
	await _enter_lesson()
	u.check(_surface != prior and prior.get_shader_parameter(&"latched"), "new surface per lesson")
	await _turn(true)
	await _enter(false)
	u.check(not level.has_node("Sanctum/Hoist"), "original campaign unaffected")
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_HOIST_RESULT")


func _enter_lesson() -> void:
	level = game.level
	player = game.player
	mission = level.get_node("Mission")
	film = level.get_node("Orders")
	_machine = level.get_node("Sanctum/Hoist")
	_surface = _machine.material_override as ShaderMaterial
	_body = mission.bridge
	for tick in 120:
		await process_frame
		if not film.active:
			break
		film.skip()
	await u.frames(3)
	u.check(not paused and not film.active and _machine.is_visible_in_tree(), "initial camera handoff")
	u.check(not _machine.is_processing() and not mission.bridge_down, "sleep at rest")
	u.check(_param(&"tension") == 0.0 and _param(&"travel") == 0.0, "resting capstans")
	u.check(not _surface.get_shader_parameter(&"latched") and not mission.bridge_link.enabled, "unlit transit seal")
	u.check(_aligned(), "initial moving deck position")


func _check_mesh() -> void:
	u.check(_machine.mesh.get_surface_count() == 1, "one opaque surface")
	u.check(not _machine.find_children("*", "Light3D", true, false).size(), "no local lights")
	u.check(not _machine.find_children("*", "CollisionObject3D", true, false).size(), "no gameplay proxies")
	var arrays: Array = _machine.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var stamps: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	u.check(indices.size() <= 3400 * 3 and indices.size() > 0, "triangle cap")
	var pieces: PackedInt32Array = [0, 0, 0, 0]
	var leads: int = 0
	for i in points.size():
		var group: int = floori(stamps[i].x * 4.0)
		pieces[group] += 1
		if group == 3 or (group == 2 and points[i].y < 0.0):
			_mounted.append(points[i])
		if group == 2 and points[i].y < 0.0:
			leads += 1
	u.check(not pieces.has(0) and leads > 0 and leads < pieces[2], "intact motion groups and split cable ends")
	u.data["triangles"] = indices.size() / 3
	u.data["parts"] = pieces


func _param(key: StringName) -> float:
	return float(_surface.get_shader_parameter(key))


func _aligned() -> bool:
	var pose: Transform3D = _surface.get_shader_parameter(&"deck_pose")
	var world: Transform3D = _machine.global_transform * pose
	if not world.is_equal_approx(_body.global_transform):
		return false
	for point: Vector3 in _mounted:
		if not _machine.custom_aabb.has_point(pose * point):
			return false
	return true


func _turn(early: bool) -> void:
	mission.call(&"_on_lever_pulled")
	var previous: float = 0.0
	var moving: int = 0
	var pulses: int = 0
	var locked_early: bool = false
	var monotonic: bool = true
	var registered: bool = true
	var frozen: bool = true
	var captured: Transform3D
	var in_shot: bool = false
	for tick in 1300:
		# Sample after the frame's actual process callbacks, including while
		# the scene tree is paused. Never advance the mechanism from the test.
		await create_timer(0.0, true, false, true).timeout
		if mission.phase == &"relay":
			break
		locked_early = locked_early or _surface.get_shader_parameter(&"latched") or mission.bridge_link.enabled
		var angle: float = _param(&"drum_angle")
		monotonic = monotonic and angle >= previous - 0.001
		previous = angle
		registered = registered and _aligned()
		if film.active and film.index == 5:
			if not in_shot:
				in_shot = true
				captured = _body.global_transform
			frozen = frozen and paused and captured.is_equal_approx(_body.global_transform)
			if early and film.elapsed >= 0.31:
				film.skip()
				u.check(not film.active and is_equal_approx(_param(&"tension"), 1.0), "early cut takes up slack")
				continue
			var t: float = film.elapsed / film.seconds
			if _param(&"tension") > 0.02 and _param(&"tension") < 0.98:
				pulses += 1
			for mark: int in [65, 71, 78, 85, 92]:
				if t * 100.0 >= mark and not _views.has(mark):
					_views.append(mark)
					if _drawing:
						u.screenshot("drive_%02d" % mark)
			continue
		if in_shot and not film.active:
			moving += 1
			registered = registered and is_equal_approx(_param(&"travel"), _body.progress())
			registered = registered and is_equal_approx(_param(&"tension"), 1.0)
	u.check(in_shot and frozen, "actor insert pauses physics")
	u.check(pulses == 0 if early else pulses >= 7, "moving drum samples")
	u.check(not locked_early, "no early transit signal")
	u.check(monotonic and moving > 20, "continuous positive drum motion")
	u.check(registered, "mesh stays on physical lift through tilt and translation")
	if not early:
		u.check(_views.size() == 5, "insert samples")
		u.data["windup_frames"] = pulses
		u.data["travel_frames"] = moving
	_check_open("skip" if early else "full")
	await _wait_for(&"relay")


func _check_open(source: String) -> void:
	u.check(mission.phase == &"relay" and mission.bridge_down and _body.is_open(), source + " landed")
	u.check(_aligned() and is_equal_approx(_param(&"travel"), 1.0), source + " end pose")
	u.check(_surface.get_shader_parameter(&"latched") and mission.bridge_link.enabled, source + " lock")
	u.check(not _machine.is_processing(), source + " no frame callback at rest")
	var turn: float = _machine.windup_radians + _body.open_offset.y / _machine.drum_radius
	u.check(is_equal_approx(_param(&"drum_angle"), turn), source + " take-up length")


func _deck_view() -> void:
	if not _drawing:
		return
	var rig: Node3D = (load("res://tests/induction/field_visual.tscn") as PackedScene).instantiate() as Node3D
	level.add_child(rig)
	var camera: Camera3D = rig.get_node("Camera")
	game._set_gameplay_hud_visible(false)
	camera.fov = 55.0
	camera.make_current()
	camera.global_position = Vector3(30.32, 3.3, 28.9)
	camera.look_at(Vector3(30, 0.14, 24.5))
	# Let the real damage overlay from the checkpoint test finish fading.
	await u.frames(55)
	await u.screenshot("secured")
