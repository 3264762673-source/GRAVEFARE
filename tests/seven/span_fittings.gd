extends "res://tests/seven/line_fittings.gd"
## Same paused camera for each pair, with the real passenger glass. The
## first three poses are from the running pilot. Render with CHECK_OUT,
## tier=medium or tier=low and images. dawn_pilot.gd exercises the real ride.

const SPAN_VIEWS: Dictionary = {
	"ride_75": [Vector3(0.120702, 2.920084, -43.31918), Vector3(-0.507168, 2.920084, -44.0975)],
	"ride_125": [Vector3(25.8679, 2.920084, -49.94788), Vector3(25.24003, 2.920084, -50.7262)],
	"gables": [Vector3(0.138, 2.92, -48.72), Vector3(-13.63, 5.133, -51.14)],
	"bell": [Vector3(-0.327, 2.92, -49.099), Vector3(-15.16, 12.24, -54.13)],
	"curve": [Vector3(9.96, 2.92, -49.62), Vector3(-15.673, 8.361, -51.743)],
	"distant": [Vector3(34.71, 2.92, -49.78), Vector3(-11.4, 6.912, -56.1)],
	"bracket": [Vector3(20.32, 2.92, -50.983), Vector3(17.75, 3.68, -54.853)],
	"passage": [Vector3(31.054, 2.92, -50), Vector3(64.135, 3.71, -50.63)],
	"passenger": [Vector3(51.841, 2.955, -49.143), Vector3(52.698, 2.696, -45.075)],
	"answer": [Vector3(54.771, 2.92, -49.59), Vector3(52.698, 2.884, -45.075)],
}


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
		await game.start_induction(5)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 5
		u.check(live, "dawn loaded")
		if live:
			await _inspect_span()
		game.open_main_menu()
		await u.frames(6)
	u.finish("SPAN_FITTINGS_RESULT")


func _inspect_span() -> void:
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
	var camera: Camera3D = game.player.camera
	var released: bool = camera.is_current() and not orders.active and not paused
	u.check(released and game.graphics.tier == _grade, "first light handover")
	u.check(stager.is_done(), "station staging complete")
	var iron: Node3D = level.get_node_or_null("SignalHouse/SpanHouse")
	u.check(is_instance_valid(iron) and iron.is_visible_in_tree(), "skyline visible")
	if not released or not is_instance_valid(iron):
		return
	u.check(iron.get_child_count() == 3 and iron.get_script() == null, "three static batches")
	var triangles: int = 0
	for part: Node in iron.get_children():
		triangles += _check_batch(part)
	u.check(triangles > 0 and triangles <= 12000, "span triangle budget")
	u.data["SpanHouse"] = { "batches": iron.get_child_count(), "triangles": triangles }
	var road: Node = level.get_node("DepartureRoad")
	var glass: MultiMeshInstance3D = road.get_node("Passage/SouthGlass")
	_anchors(iron, road)
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	road.pose(true, true, true, true, true)
	u.check(
			glass.is_visible_in_tree() and glass.multimesh.visible_instance_count == 23,
			"47 aboard"
	)
	camera.fov = 63.0
	await _bridge(iron, camera)
	for label: String in SPAN_VIEWS:
		if label == "answer":
			road.confirm_seat()
			u.check(glass.multimesh.visible_instance_count == 24, "passenger forty-eight")
		var view: Array = SPAN_VIEWS[label]
		camera.look_at_from_position(view[0], view[1])
		await _pair(iron, camera, label)
	road.pose(false, false, false, false, false)
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(camera.is_current() and iron.is_visible_in_tree(), "station camera restored")
	u.check(
			not glass.is_visible_in_tree() and glass.multimesh.visible_instance_count == 23,
			"reset"
	)


func _anchors(iron: Node3D, road: Node) -> void:
	var bays: MultiMeshInstance3D = iron.get_node("WestBays")
	var belts: MultiMeshInstance3D = iron.get_node("Cornices")
	u.check(bays.multimesh.instance_count == 7, "seven west bays")
	u.check(belts.multimesh.instance_count == 24, "twenty-four window pairs")
	for i in 7:
		var pose: Transform3D = bays.global_transform * bays.multimesh.get_instance_transform(i)
		u.check(is_equal_approx(pose.origin.z, -65.2 + 5.082 * i), "bay on west pitch")
		u.check(pose.basis.z.dot(Vector3.RIGHT) > 0.99, "bay faces track")
	for i in 24:
		var lip: Transform3D = belts.global_transform * belts.multimesh.get_instance_transform(i)
		var path: String = "Passage/NorthOverhead" if i < 12 else "Passage/SouthOverhead"
		var light: MultiMeshInstance3D = road.get_node(path)
		var lamp: Transform3D = (
				light.global_transform
				* light.multimesh.get_instance_transform(i % 12)
		)
		var bounds: AABB = lip * belts.multimesh.mesh.get_aabb()
		u.check(absf(lip.origin.x - lamp.origin.x) < 0.003, "cornice centred on strip")
		u.check(bounds.position.y > 3.125 and bounds.end.y < 5.08, "windows and overhead clear")
		u.check(bounds.end.z < -54.53 or bounds.position.z > -45.47, "passenger clearance")


func _bridge(iron: Node3D, camera: Camera3D) -> void:
	# No geometry may cover the bridge exit. A pair with no changed pixels
	# here is expected, so test the opening apart from the other frames.
	camera.look_at_from_position(
			Vector3(0.197684, 2.920084, -10.18446),
			Vector3(-0.430187, 2.920084, -10.96278)
	)
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	iron.hide()
	RenderingServer.force_draw(false)
	var before: Image = root.get_texture().get_image()
	iron.show()
	RenderingServer.force_draw(false)
	var after: Image = root.get_texture().get_image()
	var covered: int = 0
	for i in 50:
		for j in 30:
			var x: int = roundi((0.48 + i * 0.002) * after.get_width())
			var y: int = roundi((0.36 + j * 0.002) * after.get_height())
			var d: Color = after.get_pixel(x, y) - before.get_pixel(x, y)
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.048:
				covered += 1
	u.check(covered == 0, "bridge opening unchanged")
	u.data["bridge_changed"] = covered
	if _record:
		var dest: String = u.out_dir.path_join("ride_16")
		u.check(before.save_jpg(dest + "_off.jpg", 0.94) == OK, "bridge baseline")
		u.check(after.save_jpg(dest + "_on.jpg", 0.94) == OK, "bridge result")
