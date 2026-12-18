extends "res://tests/seven/line_fittings.gd"
## The upper archive hall, before entry into the well. Keep the selector,
## route marks, old drawer lamps and live drum intact. Run rendered with
## CHECK_OUT, tier=medium or tier=low and images.

const NAVE_VIEWS: Dictionary = {
	"nave": [Vector3(-3, 1.636, 15.5), Vector3(0, 2.6, 23.5)],
	"steps": [Vector3(1.3143, 1.6598, 19.7311), Vector3(2.1079, 1.6549, 20.3396)],
	"cases": [Vector3(-2.977, 1.758, 18.786), Vector3(-6.681, 1.977, 19.439)],
	"wall": [Vector3(-4.953, 1.651, 21.997), Vector3(-6.629, 1.79, 22.871)],
	"reader": [Vector3(-0.651, 1.682, 21.161), Vector3(-0.438, 2.095, 23.481)],
	"spindle": [Vector3(0.449, 2.002, 21.722), Vector3(-1.168, 0.416, 23.461)],
	"pocket": [Vector3(5.02, 1.676, 24.08), Vector3(6.64, 2.34, 24.36)],
	"stairway": [Vector3(5.5, 1.645, 25.1), Vector3(5.859, 4.398, 20.022)],
	"rail": [Vector3(5.443, 3.981, 20.34), Vector3(6.762, 4.958, 18.711)],
	"upper": [Vector3(5.446, 6.627, 14.423), Vector3(6.417, 5.942, 13.743)],
	"choir": [Vector3(4.489, 6.597, 15.159), Vector3(-2.143, 2.605, 21.34)],
	"arrival": [Vector3(0.161, 1.604, 12.215), Vector3(-1.554, 2.334, 23.733)],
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
		await game.start_induction(4)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 4
		u.check(live, "Registry loaded")
		if live:
			await _inspect_nave()
		game.open_main_menu()
		await u.frames(6)
	u.finish("ARCHIVE_NAVE_RESULT")


func _inspect_nave() -> void:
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
	u.check(released and game.graphics.tier == _grade, "Registry handover")
	u.check(stager.is_done(), "station staging complete")
	var trim: Node3D = level.get_node_or_null("ArchiveVault/ArchiveNave")
	u.check(is_instance_valid(trim) and trim.is_visible_in_tree(), "gallery staged")
	if not released or not is_instance_valid(trim):
		return
	var marks: Node3D = level.get_node("ArchiveMarks")
	var drum: Node3D = level.get_node("Landmark/Statue/ArchiveReader/Drum")
	var contacts: MultiMeshInstance3D = marks.get_node("Selector/Reeds")
	var route: MultiMeshInstance3D = marks.get_node("DownMarks")
	var files: MultiMeshInstance3D = marks.get_node("WallFiles/Lamps")
	u.check(route.is_visible_in_tree() and route.multimesh.instance_count == 120, "route active")
	u.check(files.multimesh.instance_count == 7, "old file lamps")
	u.check(contacts.multimesh.instance_count == 47, "all voice channels")
	u.check(drum.is_visible_in_tree(), "live reader")
	_check_gallery(trim)
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	for label: String in NAVE_VIEWS:
		var view: Array = NAVE_VIEWS[label]
		camera.look_at_from_position(view[0], view[1])
		await _pair(trim, camera, label)
		if label == "spindle":
			_compare_reader(trim, camera, drum)
	await _check_far(trim, camera)
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(trim.is_visible_in_tree() and camera.is_current(), "handover restored")


func _check_gallery(trim: Node3D) -> void:
	u.check(trim.get_child_count() == 2 and trim.get_script() == null, "passive mount")
	var triangles: int = 0
	for part: GeometryInstance3D in trim.get_children():
		u.check(part.get_child_count() == 0 and part.get_script() == null, "passive detail")
		u.check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
		u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
		u.check(part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "enamel")
		u.check(part.visibility_range_end < 18.0 and part.visibility_range_end_margin > 1, "range")
		u.check(part.visibility_range_fade_mode == 0, "opaque transition")
		var mesh: Mesh
		var copies: int = 1
		if part is MultiMeshInstance3D:
			var bay: MultiMesh = part.multimesh
			copies = bay.instance_count
			mesh = bay.mesh
			u.check(copies == 6, "six register bays")
			for index in copies:
				var xform: Transform3D = bay.get_instance_transform(index)
				var bounds: AABB = xform * mesh.get_aabb()
				var west: bool = bounds.end.x < -6.54
				var east: bool = bounds.position.x > 6.71
				u.check(west or east, "cabinet aligned with wall")
				u.check(bounds.position.z > 13.1 and bounds.end.z < 24.65, "clear of door")
				u.check(bounds.end.y < 6.0, "below the rib and file lamps")
		else:
			mesh = (part as MeshInstance3D).mesh
			u.check(mesh.get_aabb().position.z > 13.1, "outside the well")
		u.check(mesh.get_surface_count() == 1, "one material")
		var data: Array = mesh.surface_get_arrays(0)
		var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var finishes: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
		var valid: bool = finishes.size() > 0
		for uv: Vector2 in finishes:
			valid = valid and uv.x >= 0 and uv.x <= 10 and uv.y > 0 and uv.y <= 1.201
		u.check(valid, "matte tags, no live lamps")
		triangles += copies * roundi(indices.size() / 3.0)
	u.check(triangles > 0 and triangles <= 12000, "level budget")
	u.data["ArchiveNave"] = { "triangles": triangles, "batches": 2 }


func _compare_reader(trim: Node3D, camera: Camera3D, drum: Node3D) -> void:
	# The cylinder is a separate driven mesh. Sample its moving tape and
	# both embossed rims through the assembled reader from the aisle.
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	trim.hide()
	RenderingServer.force_draw(false)
	var off: Image = root.get_texture().get_image()
	trim.show()
	RenderingServer.force_draw(false)
	var on: Image = root.get_texture().get_image()
	var clear: int = 0
	for y: float in [-0.229, -0.13, 0.0, 0.13, 0.229]:
		for angle: float in [-0.34, 0.28]:
			var r: float = 0.254 if absf(y) > 0.2 else 0.235
			var sample := Vector3(r * sin(angle), y, -r * cos(angle)) * drum.scale
			var pixel: Vector2 = camera.unproject_position(drum.global_position + sample)
			var uv: Vector2 = pixel / size
			var column: int = roundi(uv.x * on.get_width())
			var row: int = roundi(uv.y * on.get_height())
			if Rect2i(Vector2i.ZERO, on.get_size()).has_point(Vector2i(column, row)):
				var d: Color = on.get_pixel(column, row) - off.get_pixel(column, row)
				if absf(d.r) + absf(d.g) + absf(d.b) <= 0.048:
					clear += 1
	u.check(clear == 10, "drum and rims unobstructed")
	u.data["drum_clear"] = clear


func _check_far(trim: Node3D, camera: Camera3D) -> void:
	camera.look_at_from_position(Vector3(0.0, -3.34, -6.5), Vector3(0, 0.6, 13.2))
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	RenderingServer.force_draw(false)
	var before: Vector2i = _counts()
	trim.hide()
	RenderingServer.force_draw(false)
	u.check(before == _counts(), "no distant draws from below")
	trim.show()
