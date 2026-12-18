extends "res://tests/seven/line_fittings.gd"
## Exercise the actual bell house and bridge owner. The fixed fittings use
## hidden/shown pairs. For the two physical barriers compare the inherited
## box meshes against the cast panels on exactly the same colliders.

const BELL_VIEWS: Dictionary = {
	"lane": [Vector3(12.03, 1.68, 38.32), Vector3(11.95, 1.87, 19.02)],
	"vault": [Vector3(10.03, 1.69, 18.51), Vector3(8.67, 2.24, 12.26)],
	"fins": [Vector3(7.03, 1.69, 14.97), Vector3(7.67, 1.97, 12.11)],
	"winch": [Vector3(13.51, 1.68, 25.51), Vector3(16.89, 1.26, 25.5)],
	"north": [Vector3(30.83, 1.67, 20.04), Vector3(30, 3.35, 8.29)],
	"relay": [Vector3(30.08, 1.67, 14.08), Vector3(30.03, 1.52, 10.23)],
	"side": [Vector3(32.12, 1.74, 11.65), Vector3(30.6, 1.34, 10.0)],
}
const CROSSING_VIEWS: Dictionary = {
	"hoist": [Vector3(30.03, 1.67, 33.11), Vector3(29.97, 1.37, 23.29)],
	"lip": [Vector3(29.87, 1.67, 28.28), Vector3(30.0, -0.25, 24.03)],
	"bank": [Vector3(29.2, 1.67, 17.77), Vector3(30.09, 1.23, 31.12)],
}

var _boards: Array[MeshInstance3D] = []
var _old_meshes: Array[BoxMesh] = []
var _old_materials: Array[Material] = []


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport with CHECK_OUT is required")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_record = OS.get_cmdline_user_args().has("images")
	_grade = StringName(_arg("tier", "medium"))
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1500:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "boot complete")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(1)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 1
		u.check(live, "bell house loaded")
		if live:
			await _inspect_belfry()
		game.open_main_menu()
		await u.frames(6)
	u.finish("BELL_FITTINGS_RESULT")


func _inspect_belfry() -> void:
	var orders: Node = level.get_node("Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
			if not orders.active:
				break
	var stager: Node = level.get_node("LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	player = game.player
	mission = level.get_node("Mission")
	var camera: Camera3D = player.camera
	var released: bool = camera.is_current() and not orders.active and not paused
	u.check(released and game.graphics.tier == _grade, "live bell house handover")
	u.check(stager.is_done(), "bell house staging complete")
	var iron: Node3D = level.get_node_or_null("BelfryIron")
	u.check(is_instance_valid(iron) and iron.is_visible_in_tree(), "bell castings present")
	if not released or not is_instance_valid(iron):
		return
	var station: MeshInstance3D = iron.get_node("RelayBase")
	var console: Node3D = level.get_node("Generated/Navigation/Props/Relay")
	u.check(station.global_transform.is_equal_approx(console.global_transform), "base anchored")
	u.check(console.has_node("PressureReader"), "live pressure reader")
	u.check(iron.get_child_count() == 3 and iron.get_script() == null, "three static batches")
	var triangles: int = 0
	for part: Node in iron.get_children():
		triangles += _check_batch(part)
	for nameplate: String in ["GapChainNorth", "GapChainSouth"]:
		triangles += _inspect_board(nameplate)
	u.check(triangles > 0 and triangles <= 12000, "bell house triangle budget")
	u.data["BelfryIron"] = { "batches": iron.get_child_count(), "triangles": triangles }
	if _boards.size() != 2:
		return
	u.check(_boards[0].mesh == _boards[1].mesh, "one shared casting at both ends")
	u.check(_boards[0].material_override == _boards[1].material_override, "shared barrier finish")
	var original: Transform3D = camera.global_transform
	paused = true
	for label: String in BELL_VIEWS:
		var view: Array = BELL_VIEWS[label]
		camera.look_at_from_position(view[0], view[1])
		await _pair(iron, camera, label)
	for label: String in CROSSING_VIEWS:
		var view: Array = CROSSING_VIEWS[label]
		camera.look_at_from_position(view[0], view[1])
		await _crossing_pair(camera, label)
	camera.global_transform = original
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(iron.is_visible_in_tree() and camera.is_current(), "bell view restored")
	await _exercise_lift(orders)


func _inspect_board(nameplate: String) -> int:
	var body: StaticBody3D = level.get_node("Belfry/" + nameplate)
	var board: MeshInstance3D = body.get_node("Mesh")
	var shape: CollisionShape3D = body.get_node("Shape")
	var box: BoxShape3D = shape.shape as BoxShape3D
	var original: BoxMesh = _inherited_property(board, &"mesh") as BoxMesh
	var finish: Material = _inherited_property(board, &"material_override") as Material
	u.check(body.is_in_group(&"d54_gap_chain") and body.collision_layer == 1, nameplate + " shut")
	u.check(box != null and original != null and finish != null, nameplate + " original box")
	if box == null or original == null or finish == null:
		return 0
	u.check(box.size.is_equal_approx(original.size), nameplate + " collider unchanged")
	u.check(board.transform.is_equal_approx(shape.transform), nameplate + " centred")
	var bounds: AABB = board.get_aabb()
	u.check(bounds.get_center().length() < 0.001, nameplate + " centred bounds")
	# The serializer gives the ArrayMesh two millimetres of culling margin per side.
	var cull_margin: Vector3 = Vector3.ONE * 0.004
	u.check(bounds.size.is_equal_approx(box.size + cull_margin), nameplate + " fits box")
	_boards.append(board)
	_old_meshes.append(original)
	_old_materials.append(finish)
	return _check_batch(board)


func _inherited_property(board: MeshInstance3D, key: StringName) -> Resource:
	var source: PackedScene = load(SCENE)
	var state: SceneState = source.get_state()
	var path := String(level.get_path_to(board))
	for i in state.get_node_count():
		if String(state.get_node_path(i)).trim_prefix("./") != path:
			continue
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == key:
				return state.get_node_property_value(i, p) as Resource
	return null


func _crossing_pair(camera: Camera3D, tag: String) -> void:
	var pose: Transform3D = camera.global_transform
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	var panel: Mesh = _boards[0].mesh
	var enamel: Material = _boards[0].material_override
	for i in _boards.size():
		_boards[i].mesh = _old_meshes[i]
		_boards[i].material_override = _old_materials[i]
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	for board in _boards:
		board.mesh = panel
		board.material_override = enamel
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	var cost: Vector2i = on - off
	u.check(pose.is_equal_approx(camera.global_transform), tag + " same view")
	u.check(cost.x <= 0 and cost.x >= -1, tag + " no extra barrier draw call")
	u.check(cost.y > 0 and cost.y <= 4200, tag + " visible panel budget")
	var lights: Array = _lights_in_view(camera)
	u.check(lights[0] <= 32, tag + " local light limit")
	var samples: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var d: Color = after.get_pixel(x, y) - before.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.048:
				samples += 1
	u.check(samples > 100, tag + " visible crossing")
	u.data[tag] = {
		"calls": [off.x, on.x],
		"primitives": [off.y, on.y],
		"changed_samples": samples,
		"lights": lights,
	}
	if _record:
		var dest: String = u.out_dir.path_join(tag)
		u.check(before.save_jpg(dest + "_off.jpg", 0.94) == OK, tag + " baseline saved")
		u.check(after.save_jpg(dest + "_on.jpg", 0.94) == OK, tag + " result saved")


func _exercise_lift(orders: Node) -> void:
	# Start at the same accepted lever event as the relay fixture. The real
	# bridge mover, mission and checkpoint own every subsequent transition.
	player.invulnerable = true
	mission.call(&"_on_lever_pulled")
	for frame in 480:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
		if mission.bridge_down:
			break
	u.check(mission.bridge_down and mission.bridge_link.enabled, "walkable bridge")
	u.check(mission.checkpoint_id == &"bridge", "bridge checkpoint reached")
	for board in _boards:
		var body: StaticBody3D = board.get_parent() as StaticBody3D
		u.check(not board.is_visible_in_tree() and body.collision_layer == 0, "plate cleared")
