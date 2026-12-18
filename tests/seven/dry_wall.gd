extends "res://tests/seven/throw_lantern.gd"
## One static draw in the lower well. Sample the real handover camera, doorway
## and glazed returns with and without the mesh. Pass images for paired JPEGs.

const BAYS: Array[Vector2] = [Vector2(1.89, 3.15), Vector2(3.67, 6.56), Vector2(7.08, 9.44)]
const WALL_VIEWS: Dictionary = {
	"Register1": [Vector3(-7.12, -3.36, 2.5), Vector3(-10.36, -4.8, 2.94)],
	"Trap": [Vector3(-8.75, -3.36, 2.25), Vector3(-9.958, -3.66, 2.52)],
	"Intake": [Vector3(-7.21, -3.36, 8.03), Vector3(-10.0, -3.81, 8.26)],
	"Reeds": [Vector3(-7.65, -3.36, 4.55), Vector3(-10.0, -3.53, 5.115)],
	"Gate": [Vector3(-6.51, -3.36, 1.36), Vector3(-10.0, -3.36, 0.15)],
}


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Use a rendered viewport with CHECK_OUT")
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
		var low: bool = _grade == &"low"
		var width: int = _arg("width", "640" if low else "844").to_int()
		var height: int = _arg("height", "360" if low else "390").to_int()
		root.size = Vector2i(width, height)
		u.data["tier"] = _grade
		u.data["viewport"] = str(root.size)
		await game.start_induction(4)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 4
		u.check(live, "registry loaded")
		if live:
			await _inspect_wall()
		game.open_main_menu()
		for i in 5:
			await RenderingServer.frame_post_draw
			await process_frame
	u.finish("DRY_WALL_RESULT")


func _inspect_wall() -> void:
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
	var ready: bool = camera.is_current() and not orders.active and not paused
	u.check(ready and game.graphics.tier == _grade, "field handover")
	u.check(stager.is_done(), "staging complete")
	var wall := level.get_node_or_null("ArchiveVault/DryWall") as MeshInstance3D
	u.check(wall != null and wall.is_visible_in_tree(), "illuminated wall attached")
	if not ready or wall == null:
		return
	_check_bays(wall)
	var pose: Transform3D = camera.global_transform
	var gate: Node3D = level.get_node("Machines/SideDoor")
	var parked: Transform3D = gate.global_transform
	paused = true
	for key: String in WALL_VIEWS:
		await _sight(camera, level, WALL_VIEWS[key][0], WALL_VIEWS[key][1])
		_single_surface(camera, wall, key)
	await _parallax(camera)
	await _reach(camera, wall)
	camera.global_transform = pose
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	paused = false
	u.check(gate.global_transform.is_equal_approx(parked), "reserve gate unchanged")
	u.check(camera.is_current() and camera.global_transform.is_equal_approx(pose), "view restored")


func _single_surface(camera: Camera3D, wall: MeshInstance3D, key: String) -> void:
	# The wall is a single mesh, unlike the assemblies in line_fittings.
	var pose: Transform3D = camera.global_transform
	wall.hide()
	RenderingServer.force_draw(false)
	var off: Vector2i = _counts()
	var before: Image = root.get_texture().get_image()
	wall.show()
	RenderingServer.force_draw(false)
	var on: Vector2i = _counts()
	var after: Image = root.get_texture().get_image()
	var cost: Vector2i = on - off
	var lights: Array = _lights_in_view(camera)
	u.check(camera.global_transform.is_equal_approx(pose), key + " fixed view")
	u.check(lights[0] <= 32, key + " light budget")
	u.check(cost.x == 1, key + " one draw")
	u.check(cost.y > 0 and cost.y <= 4200, key + " detail limit")
	var changed: int = 0
	var mean: float = 0.0
	for y in range(0, after.get_height(), 2):
		for x in range(0, after.get_width(), 2):
			var pixel: Color = after.get_pixel(x, y)
			var delta: Color = pixel - before.get_pixel(x, y)
			if absf(delta.r) + absf(delta.g) + absf(delta.b) > 0.048:
				mean += pixel.get_luminance()
				changed += 1
	mean /= maxi(1, changed)
	u.check(changed > 250, key + " clear view")
	u.check(mean > 0.052 and mean < 0.53, key + " readable in shade")
	u.data[key] = {
		"calls": [off.x, on.x],
		"primitives": [off.y, on.y],
		"changed_samples": changed,
		"luminance": mean,
		"lights": lights,
	}
	_keep(before, key + "_off")
	_keep(after, key + "_on")


func _check_bays(wall: MeshInstance3D) -> void:
	var metal := wall.material_override as ShaderMaterial
	u.check(metal.shader.resource_path == FITTINGS_ROOT + "livery.gdshader", "coach enamel")
	u.check(metal.get_shader_parameter(&"lamp_gain") == 0.0, "no new signal lamps")
	u.check(wall.get_child_count() == 0 and wall.get_script() == null, "visual only")
	u.check(wall.mesh.get_surface_count() == 1 and wall.cast_shadow == 0, "one casting")
	u.check(wall.visibility_range_end <= 12.0, "near range only")
	u.check(wall.global_transform.is_equal_approx(level.global_transform), "well origin")
	var data: Array = wall.mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var grades: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var inside: bool = true
	var palette: Dictionary = {}
	var counts: Array[int] = [0, 0, 0]
	for i in positions.size():
		var p: Vector3 = positions[i]
		inside = inside and p.x >= -10.0 and p.x <= -9.948 and p.y > -4.94 and p.y < -2.18
		inside = inside and normals[i].is_normalized() and grades[i].x < 10.5
		palette[roundi(grades[i].x)] = true
		for j in BAYS.size():
			if p.z > BAYS[j].x and p.z < BAYS[j].y:
				counts[j] += 1
	u.check(inside, "52 mm relief above the floor")
	var total: int = counts[0] + counts[1] + counts[2]
	u.check(counts.min() > 0 and total == positions.size(), "three safe bays")
	u.check(palette.has_all([0, 1, 2, 3, 4, 5, 6, 8, 10]), "iron, ceramic, wax and brass")


func _reach(camera: Camera3D, wall: MeshInstance3D) -> void:
	var center: Vector3 = wall.mesh.get_aabb().get_center()
	var cost: Array[int] = []
	for distance: float in [2.6, 9.8, 13.6]:
		await _sight(camera, level, center + Vector3.RIGHT * distance, center)
		wall.hide()
		RenderingServer.force_draw(false)
		var base: Vector2i = _counts()
		wall.show()
		RenderingServer.force_draw(false)
		var delta: Vector2i = _counts() - base
		cost.append(delta.y)
		u.check(delta.x == int(distance < 12.0), "cull at %s m" % distance)
	u.check(cost[0] > 1400 and cost[1] > 0 and cost[2] == 0, "visible range")
	if root.size.y <= 420:
		u.check(cost[1] <= 1400, "phone distance reduction")
	u.data["lod"] = cost


func _parallax(camera: Camera3D) -> void:
	# Align the wax port across small sideways steps. Limit isolated bright
	# changes after compensating for real travel in screen space.
	var anchor := Vector3(-9.96, -3.66, 2.52)
	var previous: Image
	var origin: Vector2i
	var peaks: Array[float] = []
	for i in 8:
		var eye := Vector3(-7.82, -3.36, 2.432 + i * 0.027)
		# The neutral aim projects the moving glove onto the bottom of the
		# sample. Keep the whole seal between the mission strip and reticle.
		await _sight(camera, level, eye, eye + Vector3(-1.0, -0.364, 0.0))
		RenderingServer.force_draw(false)
		var frame: Image = root.get_texture().get_image()
		var p: Vector2i = _pixel(camera, frame, level.to_global(anchor))
		if i == 0 or i == 7:
			_keep(frame, "Slide%d" % i)
		if previous != null:
			var n: int = roundi(frame.get_height() * 0.105)
			var spikes: int = 0
			for y in range(-n, n):
				for x in range(-n, n):
					var now: Color = frame.get_pixel(p.x + x, p.y + y)
					var prior: Color = previous.get_pixel(origin.x + x, origin.y + y)
					if absf(now.get_luminance() - prior.get_luminance()) > 0.14:
						spikes += 1
			peaks.append(float(spikes) / (4 * n * n))
		previous = frame
		origin = p
	u.check(peaks.size() == 7 and peaks.max() < 0.055, "steady seal and rim in motion")
	u.data["travel"] = peaks
