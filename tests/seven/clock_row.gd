extends "res://tests/seven/line_fittings.gd"
## Render the old solid horizon, the empty sightline and the finished
## roofline without advancing the world. The dial probes below correspond
## to 844 x 390. Run with CHECK_OUT, tier=medium or tier=low and images.

const CLOCK_VIEWS: Dictionary = {
	"plaza": [Vector3(1.1701, 5.6315, 24.4354), Vector3(0.5726, -0.0037, -0.8198), 65.702],
	"inward": [Vector3(-11.021, 5.646, 24.792), Vector3(0.845, 0.117, -0.568), 63.0],
	"stacks": [Vector3(0.114, 5.631, 25.017), Vector3(0.899, 0.204, -0.359), 63.0],
	"light": [Vector3(4.748, 3.716, 16.439), Vector3(0.987, 0.284, -0.137), 63.0],
	"high": [Vector3(-16.441, 5.602, 4.361), Vector3(0.919, 0.183, 0.332), 63.0],
	"south": [Vector3(10.812, 1.654, -11.946), Vector3(0.49, 0.119, 0.90), 66.594],
	"eaves": [Vector3(12.456, 2.173, 7.256), Vector3(0.842, 0.531, -0.171), 63.0],
	"throat": [Vector3(15.436, 1.651, -3.941), Vector3(0.812, 0.486, -0.263), 63.0],
	"ledge": [Vector3(9.137, 1.716, -19.439), Vector3(0.713, 0.513, -0.592), 63.0],
}
const DIALS: Dictionary = {
	"plaza": Vector3i(625, 85, 12),
	"inward": Vector3i(491, 136, 9),
	"stacks": Vector3i(423, 169, 10),
	"high": Vector3i(154, 133, 11),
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
			await _inspect_roofs()
		game.open_main_menu()
		await u.frames(6)
	u.finish("CLOCK_ROW_RESULT")


func _inspect_roofs() -> void:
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
	var row: Node3D = level.get_node_or_null("SignalHouse/ClockRow")
	u.check(is_instance_valid(row) and row.is_visible_in_tree(), "east gables present")
	if not released or not is_instance_valid(row):
		return
	var left: MeshInstance3D = level.get_node("Backdrop/Block_0")
	var rear: MeshInstance3D = level.get_node("Backdrop/Block_6")
	u.check(not left.visible and not rear.visible, "empty sky beyond the sheds")
	_inspect_model(row)
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	var dials: Dictionary = {}
	for label: String in CLOCK_VIEWS:
		var view: Array = CLOCK_VIEWS[label]
		var eye: Vector3 = view[0]
		var heading: Vector3 = view[1]
		camera.fov = view[2]
		camera.look_at_from_position(eye, eye + heading)
		await _pair(row, camera, label)
		if DIALS.has(label):
			dials[label] = _compare(row, left, rear, label)
	u.data["dials"] = dials
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(camera.is_current() and row.is_visible_in_tree(), "roof camera restored")


func _inspect_model(row: Node3D) -> void:
	u.check(row.get_child_count() == 1 and row.get_script() == null, "one static batch")
	var trim: MeshInstance3D = row.get_node("Lattice")
	u.check(trim.get_child_count() == 0 and trim.get_script() == null, "passive surface")
	u.check(trim.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadows")
	u.check(trim.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(trim.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "paint")
	u.check(trim.mesh.resource_path == FITTINGS_ROOT + "ClockRow.tres", "authored lattice")
	u.check(trim.mesh.get_surface_count() == 1, "one surface")
	var arrays: Array = trim.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var finishes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var triangles: int = roundi(float(indices.size()) / 3.0)
	u.check(triangles > 0 and triangles <= 7000, "roof budget")
	var clear: bool = true
	for v: Vector3 in vertices:
		var p: Vector3 = trim.to_global(v)
		if p.z < -31:
			clear = clear and p.y > 12.0 and p.z > -44.8
		else:
			clear = clear and p.y > 4.58 and p.y < 12.77 and p.x > 21.20
	for uv: Vector2 in finishes:
		clear = clear and uv.x >= 0.0 and uv.x <= 10.0
	u.check(clear, "live lamps and gate openings reserved")
	u.data["ClockRow"] = { "triangles": triangles, "batches": 1 }


func _compare(row: Node3D, left: Node3D, rear: Node3D, label: String) -> Dictionary:
	var p: Vector3i = DIALS[label]
	row.hide()
	RenderingServer.force_draw(false)
	var clear: Image = root.get_texture().get_image()
	left.show()
	rear.show()
	RenderingServer.force_draw(false)
	var old: Image = root.get_texture().get_image()
	var counts: Vector2i = _counts()
	left.hide()
	rear.hide()
	row.show()
	RenderingServer.force_draw(false)
	var now: Image = root.get_texture().get_image()
	u.check(now.get_size() == Vector2i(844, 390), "matched dial resolution")
	if now.get_size() != Vector2i(844, 390):
		return {}
	var uncovered: int = 0
	var obscured: int = 0
	for x in range(p.x - p.z, p.x + p.z):
		for y in range(p.y - p.z, p.y + p.z):
			if (x - p.x) ** 2 + (y - p.y) ** 2 > p.z ** 2:
				continue
			var bare: Color = clear.get_pixel(x, y)
			var before: Color = old.get_pixel(x, y) - bare
			var after: Color = now.get_pixel(x, y) - bare
			if absf(before.r) + absf(before.g) + absf(before.b) > 0.15:
				uncovered += 1
			if absf(after.r) + absf(after.g) + absf(after.b) > 0.048:
				obscured += 1
	u.check(obscured == 0, label + " dial sightline intact")
	if label == "plaza" or label == "stacks":
		u.check(uncovered > 100, label + " previously obscured face")
	if _record:
		var path: String = u.out_dir.path_join(label + "_old.jpg")
		u.check(old.save_jpg(path, 0.94) == OK, label + " original roofline")
	return {
		"clear": uncovered,
		"blocked": obscured,
		"old_calls": counts.x,
		"old_primitives": counts.y,
	}
