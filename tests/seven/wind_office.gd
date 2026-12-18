extends "res://tests/seven/line_fittings.gd"
## Inspect both First Light routes on the actual phone HUD. The first two
## lenses mirror the overlook guard fixture. Use CHECK_OUT, tier and images.

const VIEWS: Dictionary = {
	"dawn": [Vector3(0, 5.65, 26), Vector3(-4.4, 5.16, 24.2), 56.0],
	"tower": [Vector3(0, 5.65, 26), Vector3(4.4, 5.16, 24.2), 56.0],
	"walk": [Vector3(-7.46, 5.65, 25.53), Vector3(-22, 6.41, 26), 65.0],
	"receiver": [Vector3(-18.11, 5.65, 25.47), Vector3(-21.84, 5.998, 26.19), 57.0],
	"letter": [Vector3(-20.336, 5.65, 26.467), Vector3(-21.74, 5.779, 26), 58.0],
	"rail": [Vector3(5.67, 5.65, 24.73), Vector3(7.59, 4.579, 26.482), 61.0],
	"pump": [Vector3(6.128, 5.65, 26.17), Vector3(22, 6.633, 27.871), 45.0],
	"crown": [Vector3(-5.8, 5.65, 24.48), Vector3(-46, 13.682, 30.5), 42.0],
}
const PARTS: Dictionary[String, String] = {
	"WestCounter": "WindHall",
	"DropFlap": "WindHatch",
	"GasHolder": "WindReservoir",
	"EastRail": "WindRail",
	"PumpReturn": "WindReturn",
}


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("A rendered viewport and CHECK_OUT are required")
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
	u.check(not game.boot_loading(), "boot completed")
	if not game.boot_loading():
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await load("res://tests/seven/night_ticket.gd").open(game)
		root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(5)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 5
		u.check(live, "First Light loaded")
		if live:
			await _overlook()
		game.open_main_menu()
		await u.frames(6)
	u.finish("WIND_OFFICE_RESULT")


func _overlook() -> void:
	var orders: Node = level.get_node(^"Orders")
	for frame in 600:
		await process_frame
		if orders.active and not orders.preparing:
			orders.skip()
			if not orders.active:
				break
	var stager: Node = level.get_node(^"LoadStager")
	for frame in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	var camera: Camera3D = game.player.camera
	var live: bool = camera.is_current() and not orders.active and not paused
	u.check(live and game.graphics.tier == _grade, "camera released")
	u.check(stager.is_done(), "station staged")
	var office: Node3D = level.get_node_or_null(^"Backdrop/WindOffice")
	u.check(is_instance_valid(office) and office.is_visible_in_tree(), "return visible")
	if not live or not is_instance_valid(office):
		return
	_check_castings(office)
	var eye: Transform3D = camera.global_transform
	var angle: float = camera.fov
	paused = true
	for label: String in VIEWS:
		var lens: Array = VIEWS[label]
		camera.fov = lens[2]
		camera.look_at_from_position(lens[0], lens[1])
		await _pair(office, camera, label)
		var shot: Dictionary = u.data[label]
		var calls: Array = shot["calls"]
		var primitives: Array = shot["primitives"]
		u.check(calls[1] - calls[0] <= 4, label + " active surfaces")
		u.check(primitives[1] - primitives[0] <= 9000, label + " visible budget")
		if label in ["dawn", "tower"]:
			_check_fork(office, camera, label)
	await _check_distance(camera, office.get_node(^"DropFlap"))
	await _check_distance(camera, office.get_node(^"EastRail"))
	camera.global_transform = eye
	camera.fov = angle
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(camera.is_current() and office.is_visible_in_tree(), "gameplay restored")


func _check_castings(office: Node3D) -> void:
	u.check(
			office.get_script() == null and office.get_child_count() == PARTS.size(),
			"static shell"
	)
	var triangles: int = 0
	var finishes: Material
	for label: String in PARTS:
		var part: MeshInstance3D = office.get_node_or_null(NodePath(label))
		u.check(part != null and part.get_child_count() == 0, label + " visual only")
		if part == null:
			continue
		u.check(part.get_script() == null and part.is_visible_in_tree(), label + " no processing")
		u.check(
				part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				label + " no shadow"
		)
		u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, label + " no GI")
		if finishes == null:
			finishes = part.material_override
		u.check(part.material_override == finishes, label + " shared livery")
		u.check(
				part.mesh.resource_path == FITTINGS_ROOT + PARTS[label] + ".tres",
				label + " casting"
		)
		u.check(part.mesh.get_surface_count() == 1, label + " one batch")
		u.check(
				part.visibility_range_end_margin > 0 and part.visibility_range_end <= 118,
				label + " range"
		)
		triangles += _inspect_mesh(part)
	u.check(finishes.resource_path == FITTINGS_ROOT + "Livery.tres", "imported material")
	u.check(triangles > 0 and triangles <= 11000, "overlook budget")
	var flap: MeshInstance3D = office.get_node(^"DropFlap")
	var rail: MeshInstance3D = office.get_node(^"EastRail")
	var reach: float = flap.visibility_range_end + flap.visibility_range_end_margin
	reach += rail.visibility_range_end + rail.visibility_range_end_margin
	var west: Vector3 = flap.to_global(flap.get_aabb().get_center())
	var east: Vector3 = rail.to_global(rail.get_aabb().get_center())
	u.check(west.distance_to(east) > reach, "detail ranges do not overlap")
	u.data["triangles"] = triangles


func _inspect_mesh(part: MeshInstance3D) -> int:
	var arrays: Array = part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var bases: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var paint: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var label := String(part.name)
	u.check(points.size() == paint.size() and points.size() == bases.size(), label + " attributes")
	var clear: bool = true
	for v: Vector3 in points:
		var p: Vector3 = part.to_global(v)
		match label:
			"WestCounter", "DropFlap":
				clear = clear and p.z > 22.0 and p.z < 30.0 and p.y >= 4.0
				clear = clear and p.x < (-21.58 if p.y > 7.4 else -21.66)
			"GasHolder":
				clear = clear and p.x < -42.0 and p.z > 12.0 and p.y < 22.0
			"PumpReturn", "EastRail":
				if label == "PumpReturn" and p.x > 20.0:
					clear = clear and p.z > 25.5 and p.z < 30.0 and p.x > 21.51 and p.y < 8.17
				else:
					clear = clear and p.x > 7.37 and p.x < 8.06 and p.y < 5.07 and p.y > 4.0
					clear = clear and p.z > 22.61 and p.z < 29.79
	u.check(clear, label + " inside architecture and clear of routes")
	var nearest: float = 1.0
	var valid: bool = true
	for i in range(0, faces.size(), 3):
		var a: int = faces[i]
		var b: int = faces[i + 1]
		var c: int = faces[i + 2]
		var n: Vector3 = (points[c] - points[a]).cross(points[b] - points[a]).normalized()
		nearest = minf(nearest, minf(n.dot(bases[a]), minf(n.dot(bases[b]), n.dot(bases[c]))))
		valid = valid and paint[a].x == paint[b].x and paint[b].x == paint[c].x
		valid = valid and paint[a].x >= 0.0 and paint[a].x <= 11.0
	u.check(nearest > 0.1 and valid, label + " bevel normals and enamel")
	return roundi(float(faces.size()) / 3.0)


func _check_distance(camera: Camera3D, part: MeshInstance3D) -> void:
	var pivot: Vector3 = part.to_global(part.get_aabb().get_center())
	var axis: Vector3 = part.global_basis.z
	var readings: Array[int] = []
	for distance: float in [2.0, 26.0]:
		camera.look_at_from_position(pivot + axis * distance, pivot)
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		part.hide()
		RenderingServer.force_draw(false)
		var base: Vector2i = _counts()
		part.show()
		RenderingServer.force_draw(false)
		readings.append(_counts().x - base.x)
	u.check(readings == [1, 0], String(part.name) + " close detail culled")
	u.data[String(part.name) + "_ranges"] = readings


func _check_fork(office: Node3D, camera: Camera3D, label: String) -> void:
	var fork: Node3D = level.get_node(^"DepartureRoad/Fork")
	var marker: Node3D = fork.get_node(^"Wing" if label == "dawn" else ^"Yard")
	u.check(marker.is_visible_in_tree(), label + " live direction strip")
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	var center: Vector2 = camera.unproject_position(marker.global_position) / size
	office.hide()
	RenderingServer.force_draw(false)
	var before: Image = root.get_texture().get_image()
	office.show()
	RenderingServer.force_draw(false)
	var after: Image = root.get_texture().get_image()
	var pixel := Vector2i(center * Vector2(before.get_size()))
	var wide: int = roundi(before.get_width() * 0.083)
	var area := Rect2i(pixel - Vector2i(wide, wide), Vector2i(wide * 2, wide * 2))
	area = area.intersection(Rect2i(Vector2i.ZERO, before.get_size()))
	var seen: int = 0
	var lost: int = 0
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var ink: Color = before.get_pixel(x, y)
			if ink.b < 0.71 or ink.g < 0.72 or ink.r + 0.08 > ink.b:
				continue
			seen += 1
			var delta: Color = after.get_pixel(x, y) - ink
			if absf(delta.r) + absf(delta.g) + absf(delta.b) > 0.06:
				lost += 1
	u.check(seen >= 8 and lost == 0, label + " cyan guidance unobstructed")
	u.data[label + "_cue"] = [seen, lost]
