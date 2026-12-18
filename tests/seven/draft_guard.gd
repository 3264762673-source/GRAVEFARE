extends "res://tests/seven/draft_room.gd"
## Compare the cast guards and the three-part warning light in the original
## level. Use the live gate warning circuit for both versions of the lens.

const INSPECTION: Dictionary = {
	"Clamps": [Vector3(20.62, 1.92, -8.29), Vector3(21.43, 1.95, -8.36)],
	"Stamp": [Vector3(20.61, 1.36, -4.18), Vector3(21.4, 1.48, -3.64)],
	"Side": [Vector3(21.07, 2.10, -5.61), Vector3(21.38, 2.32, -8.36)],
	"Corner": [Vector3(20.27, 2.37, -4.04), Vector3(21.31, 3.17, -3.64)],
	"Beam": [Vector3(19.49, 2.81, -7.29), Vector3(21.35, 4.12, -6.0)],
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
		var low: bool = _grade == &"low"
		var width: int = _arg("width", "640" if low else "844").to_int()
		var height: int = _arg("height", "360" if low else "390").to_int()
		root.size = Vector2i(width, height)
		u.data["viewport"] = str(root.size)
		game.settings.can_save = false
		game.graphics.apply(_grade)
		u.data["tier"] = _grade
		await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(5)
		level = game.level
		u.check(game.field_chapter() == 5, "dawn loaded")
		if game.field_chapter() == 5:
			await _inspect_exterior()
		game.open_main_menu()
		for i in 5:
			await RenderingServer.frame_post_draw
			await process_frame
	u.finish("DRAFT_GUARD_RESULT")


func _inspect_exterior() -> void:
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
	await u.frames(8)
	u.check(stager.is_done() and not paused and not orders.active, "active courtyard")
	u.check(game.graphics.tier == _grade, "requested quality")
	mission = level.get_node("Mission")
	mission.set_physics_process(false)
	mission.set_process(false)
	var lens_rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(lens_rig)
	var camera: Camera3D = lens_rig.get_node("Camera")
	camera.fov = 65.0
	camera.make_current()
	game._set_gameplay_hud_visible(false)
	paused = true
	_source = (load(MAP) as PackedScene).get_state()
	await process_frame
	var hall: MultiMeshInstance3D = level.get_node("SignalHouse/PowerHall")
	u.check(hall.multimesh.instance_count == 430, "source columns and patina preserved")
	await _inspect_guard(camera, "GateE", "GateSE", -6.0)
	await _inspect_guard(camera, "GateSE", "GateE", 14.0)
	u.check(_family.size() == 2, "two intakes from a single pair of meshes")
	paused = false
	game.player.camera.make_current()
	lens_rig.queue_free()


func _register_guard(gate: Node3D) -> void:
	var guard: MeshInstance3D = gate.get_node("DraftGuard")
	var light: MeshInstance3D = gate.get_node("Lamp")
	var source: Dictionary = _inherited("Gates/" + String(gate.name) + "/Lamp")
	var original: BoxMesh = source[&"mesh"]
	u.check(guard.transform.is_equal_approx(Transform3D.IDENTITY), "upright axes")
	u.check(guard.is_in_group(&"scene_surface"), "surface filters")
	u.check(guard.cast_shadow == 0 and guard.gi_mode == 0, "no new shadow caster")
	u.check(guard.visibility_range_end == 0.0, "all distances covered")
	u.check(guard.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "shared brass")
	u.check(guard.get_child_count() == 0, "passive casting")
	u.check(light.transform.is_equal_approx(source[&"transform"]), "warning centre")
	u.check(light.is_in_group(&"scene_surface_exempt"), "warning stays readable")
	u.check(light.material_override is StandardMaterial3D, "live bulb material")
	var live := light.material_override as StandardMaterial3D
	u.check(live.resource_local_to_scene and live.vertex_color_use_as_albedo, "local glass tint")
	var lamp_data: Array = light.mesh.surface_get_arrays(0)
	var shades: PackedColorArray = lamp_data[Mesh.ARRAY_COLOR]
	var low: float = 1.0
	var high: float = 0.0
	for shade: Color in shades:
		low = minf(low, shade.r)
		high = maxf(high, shade.r)
	u.check(low < 0.38 and high > 0.96, "shaded lens with a clear core")
	u.check(original.get_aabb().encloses(light.mesh.get_aabb()), "within hot glass")
	for piece: MeshInstance3D in [guard, light]:
		var key: String = "Guard" if piece == guard else "Lens"
		u.check(piece.is_visible_in_tree() and piece.mesh is ArrayMesh, key + " staged")
		u.check(piece.mesh.get_surface_count() == 1, key + " single surface")
		u.check(piece.mesh.resource_path == FITTINGS_ROOT + "Draft" + key + ".tres", key + " asset")
		if _family.has(key):
			u.check(piece.mesh == _family[key], key + " shared")
		_family[key] = piece.mesh
	var arrays: Array = guard.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var clear: bool = true
	for p: Vector3 in points:
		clear = clear and (p.y > 3.61 or absf(p.x) > 2.065)
		clear = clear and p.z >= (-1.27 if p.y >= 3.91 else -1.218) and p.z <= -0.49
	u.check(clear, "shoes and hood clear the opening and the entire shutter stroke")
	_faces[light] = [original, light.mesh]


func _inspect_guard(camera: Camera3D, key: String, sibling: String, z: float) -> void:
	var gate: Node3D = level.get_node("Gates/" + key)
	var other: MeshInstance3D = level.get_node("Gates/" + sibling + "/Lamp")
	var guard: MeshInstance3D = gate.get_node("DraftGuard")
	var lamp: MeshInstance3D = gate.get_node("Lamp")
	var shutter: Node3D = gate.get_node("Shutter")
	var front := Vector3(17.79, 1.54, z - 0.235)
	var sight := Vector3(22.5, 1.91, z)
	var up := Vector3(20.16, 2.77, z - 0.052)
	var bulb := Vector3(21.9, 3.784, z)
	_register_guard(gate)
	u.check(lamp.material_override != other.material_override, key + " separate circuits")
	u.check(_lamp_gain(lamp) == 1.0 and not shutter.is_open(), key + " cold start")
	if z < 0:
		await _range_test(camera, guard)
		for label: String in INSPECTION:
			await _sight(camera, level, INSPECTION[label][0], INSPECTION[label][1])
			_compare(camera, guard, lamp, label)
	await _sight(camera, level, front, sight)
	_compare(camera, guard, lamp, key + "_closed")
	await _sight(camera, level, up, bulb)
	_compare(camera, guard, lamp, key + "_cold")
	var cold: Color = _cell(camera, root.get_texture().get_image(), lamp, 0.007)
	var start: Transform3D = guard.global_transform
	var original: Transform3D = lamp.global_transform
	mission._send_gate(&"lever", "../Gates/" + key, 1, &"elite", 0.0)
	u.check(_lamp_gain(lamp) == 4.0 and _lamp_gain(other) == 1.0, key + " single live signal")
	u.check(shutter.get_node("Body").collision_layer == 0, key + " gate released")
	var ticket: Dictionary = mission._queue[-1]
	u.check(is_equal_approx(ticket["at"] - mission._clock, 1.25), key + " warning duration")
	_compare(camera, guard, lamp, key + "_hot", true)
	var photo: Image = root.get_texture().get_image()
	var hot: Color = _cell(camera, photo, lamp, 0.007)
	var lip: Color = _cell(camera, photo, lamp, -0.051)
	u.data[key + "_transmission"] = [cold.r, hot.r, lip.r]
	u.check(hot.r > lip.r + 0.045, key + " bright core and dim shoulder")
	u.check(hot.r > 0.62 and hot.r > cold.r + 0.25 and hot.r > hot.g * 2, key + " red rise")
	var ticks: int = 0
	var fixed: bool = true
	while ticks < 90 and shutter.is_moving():
		shutter._physics_process(1.0 / 60.0)
		ticks += 1
		fixed = fixed and guard.global_transform.is_equal_approx(start)
		fixed = fixed and lamp.global_transform.is_equal_approx(original)
		if ticks == 38:
			shutter.reset_physics_interpolation()
			await _sight(camera, level, front, sight)
			_compare(camera, guard, lamp, key + "_half", true)
	u.check(fixed and shutter.is_open() and absi(ticks - 75) <= 1, key + " fixed through lift")
	shutter.reset_physics_interpolation()
	await _sight(camera, level, front, sight)
	_compare(camera, guard, lamp, key + "_open", true)
	mission._reset_gates()
	u.check(_lamp_gain(lamp) == 1.0 and not shutter.is_open(), key + " restored signal")
	u.check(shutter.get_node("Body").collision_layer == 1, key + " restored barrier")


func _range_test(camera: Camera3D, guard: MeshInstance3D) -> void:
	var costs: Array[int] = []
	var p: Vector3 = guard.global_transform * guard.mesh.get_aabb().get_center()
	for metres: float in [2.8, 13.8, 37.0]:
		await _sight(camera, level, p + Vector3.LEFT * metres, p)
		RenderingServer.force_draw(false)
		guard.hide()
		RenderingServer.force_draw(false)
		var before: Vector2i = _counts()
		guard.show()
		RenderingServer.force_draw(false)
		var cost: Vector2i = _counts() - before
		costs.append(cost.y)
		u.check(cost.x == 1 and cost.y > 0, "single draw at %s m" % metres)
	u.data["guards"] = costs
	u.check(costs[0] >= costs[1] and costs[1] >= costs[2], "monotone detail")
	if root.size.y <= 420:
		u.check(costs[0] > 1500 and costs[1] < 530 and costs[2] < 150, "mobile guard budget")


func _cell(camera: Camera3D, frame: Image, lamp: MeshInstance3D, offset: float) -> Color:
	var p: Vector2i = _pixel(camera, frame, lamp.to_global(Vector3(offset, -0.028, -0.122)))
	if not Rect2i(Vector2i.ZERO, frame.get_size()).grow(-2).has_point(p):
		return Color.BLACK
	var sum := Color(0, 0, 0, 0)
	for x in range(p.x - 1, p.x + 2):
		for y in range(p.y - 1, p.y + 2):
			sum += frame.get_pixel(x, y)
	return sum / 9.0


func _hot_area(camera: Camera3D, frame: Image, lamp: MeshInstance3D) -> int:
	var centre: Vector2i = _pixel(camera, frame, lamp.global_position)
	var half_size: int = roundi(frame.get_height() * 0.19)
	var zone := Rect2i(centre - Vector2i.ONE * half_size, Vector2i.ONE * half_size * 2)
	zone = zone.intersection(Rect2i(Vector2i.ZERO, frame.get_size()))
	var amount: int = 0
	for y in range(zone.position.y, zone.end.y):
		for x in range(zone.position.x, zone.end.x):
			var c: Color = frame.get_pixel(x, y)
			if c.r > 0.62 and c.r > c.g * 2 and c.r > c.b * 2:
				amount += 1
	return amount


func _compare(
		camera: Camera3D,
		guard: MeshInstance3D,
		lamp: MeshInstance3D,
		label: String,
		live: bool = false
) -> void:
	var pair: Array = _faces[lamp]
	RenderingServer.force_draw(false)
	guard.hide()
	lamp.mesh = pair[0]
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	lamp.mesh = pair[1]
	# At the edge of the view, the smaller lens can drop out of the
	# frustum before the original box. Count the jamb separately.
	RenderingServer.force_draw(false)
	var glass: Vector2i = _counts()
	guard.show()
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	var changed: int = 0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var delta: Color = before.get_pixel(x, y) - after.get_pixel(x, y)
			if absf(delta.r) + absf(delta.g) + absf(delta.b) > 0.047:
				changed += 1
	u.check(changed > 100, label + " visible detail")
	u.check(glass.x <= off.x and glass.y - off.y <= 276, label + " lens cost")
	u.check(on.x == glass.x + 1 and on.y - off.y <= 2650, label + " single extra draw")
	var original: int = _hot_area(camera, before, lamp) if live else 0
	var red: int = _hot_area(camera, after, lamp) if live else 0
	if live:
		u.check(
				red > 40 and red > original * 0.16 and red < original * 0.72,
				label + " controlled red area"
		)
	u.data[label] = {
		"calls": [off.x, glass.x, on.x],
		"primitives": [off.y, on.y],
		"changed": changed,
		"red": [original, red],
	}
	_keep(before, label + "_old")
	_keep(after, label)
