extends "res://tests/seven/line_fittings.gd"
## Verify the First Light route centrepiece with the original collision,
## glowing ring and route markers. Run rendered with CHECK_OUT and images.

const FOUNTAIN_VIEWS: Dictionary = {
	"ramp": [Vector3(2.4958, 4.9295, 19.8115), Vector3(2.179, 4.6681, 18.8997), 63.027],
	"crossing": [Vector3(4.2118, 1.6433, 9.9541), Vector3(3.6994, 1.5951, 9.0967), 63.0],
	"meridian": [Vector3(2.32, 3.98, 7.61), Vector3(2.87, 3.921, 4.0), 63.0],
	"axis": [Vector3(0.872, 1.721, 7.55), Vector3(2.475, 3.55, 4.0), 63.0],
	"reverse": [Vector3(2.539, 1.68, -0.631), Vector3(1.421, 3.09, 4.0), 63.0],
	"stand": [Vector3(4.81, 1.76, 7.08), Vector3(2.857, 1.323, 4.004), 63.0],
	"drain": [Vector3(1.21, 1.66, 7.8), Vector3(2.124, 0.63, 6.322), 63.0],
	"west": [Vector3(-2.2, 1.63, 8.5), Vector3(2.501, 1.836, 4.0), 63.0],
	"east": [Vector3(6.4, 1.63, 8.5), Vector3(2.784, 1.991, 4.0), 63.0],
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
			await _inspect_fountain()
		game.open_main_menu()
		await u.frames(6)
	u.finish("STATION_ORRERY_RESULT")


func _inspect_fountain() -> void:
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
	var gear: Node3D = level.get_node_or_null("SignalHouse/StationOrrery")
	u.check(is_instance_valid(gear) and gear.is_visible_in_tree(), "orrery staged")
	if not released or not is_instance_valid(gear):
		return
	_inspect_orrery(gear)
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	await _check_distance(camera, gear)
	for label: String in FOUNTAIN_VIEWS:
		var view: Array = FOUNTAIN_VIEWS[label]
		camera.fov = view[2]
		camera.look_at_from_position(view[0], view[1])
		await _pair(gear, camera, label)
		if label == "meridian":
			_compare_scale(gear, camera)
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(gear.is_visible_in_tree() and camera.is_current(), "handover restored")


func _inspect_orrery(gear: Node3D) -> void:
	u.check(gear.get_child_count() == 1 and gear.get_script() == null, "passive mount")
	var mesh: MeshInstance3D = gear.get_node("Instrument")
	u.check(mesh.get_script() == null and mesh.get_child_count() == 0, "static mesh")
	u.check(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadows")
	u.check(mesh.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
	u.check(mesh.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "enamel")
	u.check(
			mesh.visibility_range_end == 18.0 and mesh.visibility_range_end_margin > 1.5,
			"close detail"
	)
	u.check(mesh.visibility_range_fade_mode == 0, "opaque transition")
	u.check(mesh.mesh.get_surface_count() == 1, "one draw")
	var data: Array = mesh.mesh.surface_get_arrays(0)
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var finishes: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var valid: bool = finishes.size() == points.size()
	for uv: Vector2 in finishes:
		valid = valid and uv.x >= 0 and uv.x <= 10 and uv.y > 0 and uv.y <= 1.201
	u.check(valid, "no added lamps")
	var triangles: int = roundi(indices.size() / 3.0)
	u.check(triangles > 0 and triangles <= 7000, "triangle budget")
	u.data["StationOrrery"] = { "triangles": triangles, "batches": 1 }
	var cover: Node3D = level.get_node("Generated/Navigation/Geometry/Cover")
	var base: CollisionShape3D = cover.get_node("FountainBlock/Shape")
	var post: CollisionShape3D = cover.get_node("FountainColumn/Collision/Shape")
	var axis: Vector3 = mesh.global_position
	for blocker: CollisionShape3D in [base, post]:
		u.check(not blocker.disabled and blocker.shape is BoxShape3D, "original collision")
		var centre: Vector3 = blocker.global_position
		centre.y = axis.y
		u.check(centre.is_equal_approx(axis), "structural axis aligned")
	var west: Node3D = level.get_node("DawnMarks/FountainLeft")
	var east: Node3D = level.get_node("DawnMarks/FountainRight")
	var clear: bool = true
	var rim: float = 0
	for p: Vector3 in points:
		var x: float = mesh.to_global(p).x
		clear = clear and x > west.global_position.x + 1.0 and x < east.global_position.x - 1.0
		if Vector2(p.x, p.z).length() > 1.56:
			rim = maxf(rim, p.y)
	u.check(clear and rim > 0 and rim < 1.017, "route and low rim unchanged")


func _compare_scale(gear: Node3D, camera: Camera3D) -> void:
	# Sample the original luminous facets, skipping the existing axle where
	# it masks two ticks. No added detail may interrupt the orange scale.
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	var mesh: MeshInstance3D = gear.get_node("Instrument")
	gear.hide()
	RenderingServer.force_draw(false)
	var off: Image = root.get_texture().get_image()
	gear.show()
	RenderingServer.force_draw(false)
	var on: Image = root.get_texture().get_image()
	var illuminated: int = 0
	var changed: int = 0
	for i in 16:
		var t: float = TAU * (i + 0.5) / 16.0
		var point := Vector3(0.6235 * cos(t), 4.02 + 0.6235 * sin(t), 0.033)
		var uv: Vector2 = camera.unproject_position(mesh.to_global(point)) / size
		var x: int = roundi(uv.x * on.get_width())
		var y: int = roundi(uv.y * on.get_height())
		var inside: bool = Rect2i(Vector2i.ZERO, on.get_size()).has_point(Vector2i(x, y))
		u.check(inside, "scale in frame")
		if not inside:
			continue
		var c: Color = off.get_pixel(x, y)
		if c.r > 0.6 and c.r > c.g + 0.08 and c.g > c.b + 0.07:
			illuminated += 1
			var d: Color = on.get_pixel(x, y) - c
			if absf(d.r) + absf(d.g) + absf(d.b) > 0.048:
				changed += 1
	u.check(illuminated >= 12 and changed == 0, "old signal retained")
	u.data["ring"] = { "lit": illuminated, "blocked": changed }


func _check_distance(camera: Camera3D, gear: Node3D) -> void:
	var model: MeshInstance3D = gear.get_node("Instrument")
	var pivot: Vector3 = model.to_global(model.get_aabb().get_center())
	var readings: Array[Vector2i] = []
	for distance: float in [22.0, 18.0, 10.0, 18.0, 22.0]:
		camera.look_at_from_position(pivot + Vector3.BACK * distance, pivot)
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		RenderingServer.force_draw(false)
		readings.append(_counts())
	var delta: Vector2i = readings[3] - readings[1]
	u.data["range"] = str(readings)
	u.check(delta.x == 1 and delta.y > 0, "detail hysteresis at eighteen metres")
	gear.hide()
	RenderingServer.force_draw(false)
	u.check(readings[4] == _counts(), "no distant draws")
	gear.show()
