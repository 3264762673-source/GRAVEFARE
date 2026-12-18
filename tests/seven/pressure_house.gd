extends "res://tests/seven/line_fittings.gd"
## Inspect the windward side of the last station against the bare wall from
## the very same frame. Each lens keeps the actual yard, doors and lamps.

const VIEWS: Dictionary = {
	"lever": [Vector3(12.72, 1.19, -14.12), Vector3(15.67, 1.19, -16.53), 63.0],
	"corner": [Vector3(16.63, 1.55, -12.41), Vector3(20.7, 2.64, -21.82), 62.0],
	"rotor": [Vector3(15.47, 1.58, -18.34), Vector3(15.30, 2.65, -21.86), 64.0],
	"glass": [Vector3(18.66, 1.56, -18.07), Vector3(19.56, 2.6, -21.93), 57.0],
	"edges": [Vector3(13.39, 1.59, -21.23), Vector3(15.5, 1.744, -21.93), 66.0],
	"drain": [Vector3(19.92, 1.46, -9.58), Vector3(21.99, 2.17, -9.46), 65.0],
	"east": [Vector3(13.82, 1.56, -5.55), Vector3(22, 2.72, -6.09), 56.0],
	"south": [Vector3(12.72, 1.56, 11.56), Vector3(21.99, 2.88, 14.07), 62.0],
	"sacks": [Vector3(13.71, 1.46, 2.36), Vector3(16.67, 1.46, 4.17), 64.0],
	"clock": [Vector3(15.17, 1.46, 22.86), Vector3(21.77, 2.79, 25.08), 59.0],
	"far": [Vector3(-11.41, 5.71, 23.31), Vector3(21.85, 2.74, -3.43), 59.0],
	"brake": [Vector3(8.63, 1.52, -9.46), Vector3(14.59, 1.88, -22.0), 56.0],
	"away": [Vector3(2.61, 2.91, -41.8), Vector3(0, 3.15, -62.01), 58.0],
}
var _wing: Node3D


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Use a rendered viewport and CHECK_OUT to inspect the pressure house.")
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
		root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
		game.settings.can_save = false
		game.graphics.apply(_grade)
		game.touch.force_visible = true
		await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(5)
		level = game.level
		u.check(game.field_chapter() == 5, "dawn loaded")
		await _inspect()
		game.open_main_menu()
		await u.frames(6)
	u.finish("PRESSURE_HOUSE_RESULT")


func _inspect() -> void:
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
	u.check(stager.is_done() and not paused and not orders.active, "active platform")
	_wing = level.get_node("PressureHouse")
	var count: int = 0
	var faces: int = 0
	var pieces: Dictionary = {}
	for part: MultiMeshInstance3D in _wing.get_children():
		var batch: MultiMesh = part.multimesh
		var mesh: ArrayMesh = batch.mesh
		var label: String = part.name
		u.check(
				part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				label + " baked occlusion"
		)
		u.check(
				batch.instance_count in [1, 2] and mesh.get_surface_count() == 1,
				label + " shared batch"
		)
		u.check(
				part.material_override != null and part.get_child_count() == 0,
				label + " purely decorative"
		)
		pieces[mesh.resource_path] = true
		count += batch.instance_count
		faces += int(float(mesh.surface_get_array_index_len(0)) / 3.0) * batch.instance_count
		for i in batch.instance_count:
			var pose: Transform3D = batch.get_instance_transform(i)
			var box: AABB = pose * mesh.get_aabb()
			u.check(box.position.y > 0.01 and box.end.y < 5.43, label + " below original sills")
			if pose.basis.z.z > 0.9:
				u.check(box.position.x > 13.14 and box.end.x < 21.73, label + " intake clear")
				u.check(box.end.z < -21.66, label + " seated above north foot")
			else:
				u.check(
						box.position.x > 21.66 and box.end.z < 28.86,
						label + " seated against east return"
				)
				for opening in [-6, 14]:
					u.check(
							box.end.z < opening - 2.76 or box.position.z > opening + 2.76,
							label + " door lamp clear"
					)
	u.check(pieces.size() == 3 and count == 13, "three casting patterns on thirteen clear panels")
	u.check(faces < 33900 and _wing.get_child_count() <= 9, "aggregate full detail budget")
	u.data["tier"] = _grade
	u.data["viewport"] = str(root.size)
	var lens_rig: Node3D = load("res://tests/induction/field_visual.tscn").instantiate()
	level.add_child(lens_rig)
	var camera: Camera3D = lens_rig.get_node("Camera")
	camera.make_current()
	game._set_gameplay_hud_visible(false)
	paused = true
	await process_frame
	var changed: int = 0
	for tag: String in VIEWS:
		var shot: Array = VIEWS[tag]
		camera.fov = shot[2]
		camera.look_at_from_position(shot[0], shot[1])
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		changed += _same_view(tag, camera)
	u.check(changed >= 10, "visible along the station")
	await _run_motors(camera)
	paused = false
	game.player.camera.make_current()
	lens_rig.queue_free()
	await u.frames(5)


func _same_view(tag: String, camera: Camera3D) -> int:
	var frame: Transform3D = camera.global_transform
	_wing.hide()
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	var off := _counts()
	var before: Image = root.get_texture().get_image()
	_wing.show()
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	var live := _counts()
	var photo: Image = root.get_texture().get_image()
	u.check(frame.is_equal_approx(camera.global_transform), tag + " fixed camera")
	var moved: int = 0
	var readable: int = 0
	var light: float = 0.0
	for y in range(0, photo.get_height(), 3):
		for x in range(0, photo.get_width(), 3):
			var now: Color = photo.get_pixel(x, y)
			var then: Color = before.get_pixel(x, y)
			if absf(now.r - then.r) + absf(now.g - then.g) + absf(now.b - then.b) > 0.066:
				moved += 1
				if now.get_luminance() > 0.08:
					readable += 1
				light += now.get_luminance()
	var count: int = live.x - off.x
	var extra: int = live.y - off.y
	(
			u.data[tag]
	) = {
		"samples": moved,
		"lit": readable,
		"draws": count,
		"faces": extra,
		"mean": light / maxi(1, moved),
	}
	u.check(count <= 9 and extra < 33900, tag + " one surface per casting group")
	if tag == "away":
		u.check(count == 0 and extra == 0 and moved < 4, "entirely culled outside station")
	else:
		u.check(moved >= 64 and readable >= moved * 0.85, tag + " relief readable")
	if _record:
		var file: String = u.out_dir.path_join(tag)
		u.check(before.save_jpg(file + "_bare.jpg", 0.945) == OK, tag + " bare")
		u.check(photo.save_jpg(file + "_on.jpg", 0.945) == OK, tag + " photographed")
	return int(moved >= 100)


func _run_motors(camera: Camera3D) -> void:
	var mission: Node = level.get_node("Mission")
	var line: ShaderMaterial = _wing.get_node("Head").material_override
	var lever: Node3D = mission.brake
	var rig: PackedScene = load("res://assets/client/greyline/fittings/PressureHouse.tscn")
	var second: Node3D = rig.instantiate()
	level.add_child(second)
	second.hide()
	var sample: ShaderMaterial = second.get_node("Head").material_override
	u.check(line != sample and line.resource_local_to_scene, "separate drive per mission")
	for panel: MultiMeshInstance3D in _wing.get_children():
		u.check(panel.material_override == line, "common shaft for " + String(panel.name))
	camera.fov = 48.0
	camera.look_at_from_position(Vector3(17.11, 1.72, -15.84), Vector3(17.13, 2.85, -21.99))
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	var shut: Image = _take("waiting")
	u.check(lever.enabled and not mission.brake_used, "the counterweight is optional")
	u.check(not lever.interact(game.player) and not mission.brake_used, "pause blocks the lever")
	paused = false
	u.check(lever.interact(game.player) and mission.brake_used, "the live switch releases the line")
	u.check(not lever.interact(game.player), "one stroke only")
	paused = true
	await u.frames(3)
	u.check(is_zero_approx(_wing._elapsed), "paused shaft stays in position")
	paused = false
	var last_speed: float = 0.0
	var orderly: bool = true
	var started: bool = false
	for step in range(120):
		await process_frame
		if _wing._speed > 0.0:
			started = true
		orderly = orderly and _wing._speed >= last_speed and _wing._speed <= _wing.running_speed
		last_speed = _wing._speed
		if _wing._elapsed >= 1.14:
			break
	paused = true
	u.check(started and orderly and _wing._elapsed >= 1.1, "gradual run up in play time")
	var open: Image = _take("venting")
	var warm: Vector4 = line.get_shader_parameter(&"drive")
	u.check(
			is_equal_approx(warm.z, 1.0) and is_zero_approx(warm.w),
			"brake lights inner glass only"
	)
	var stay: float = _wing._angle
	await u.frames(5)
	u.check(is_equal_approx(_wing._angle, stay), "running shaft holds on pause")
	# Project a delivery in this paused scene. The second, unpowered instance
	# follows the direct route without a brake. Neither writes to the mission.
	for step in 75:
		_wing.pose(1.0 / 60.0, true, true)
		second.pose(1.0 / 60.0, false, true)
	var full: Image = _take("running")
	var feed: Vector4 = line.get_shader_parameter(&"drive")
	var bypass: Vector4 = sample.get_shader_parameter(&"drive")
	u.check(feed.w == 1 and bypass.w == 1 and bypass.z == 1, "direct and brake routes fully lit")
	u.check(is_equal_approx(_wing._speed, _wing.running_speed), "driven speed reached")
	u.check(not mission.core_loaded and not mission.lever_pulled, "display has no authority")
	u.check(_wing._angle > stay and second._angle < _wing._angle, "independent shaft timing")
	var after: Image = _take("held")
	var reset := Vector4(1, 0, 0, 0)
	line.set_shader_parameter(&"drive", reset)
	var rest: Image = _take("idle")
	line.set_shader_parameter(&"drive", feed)
	var swept: int = 0
	var pane: int = 0
	var outer: int = 0
	var stopped: int = 0
	var closed: int = 0
	for y in range(0, shut.get_height(), 2):
		for x in range(0, shut.get_width(), 2):
			var cold: float = shut.get_pixel(x, y).get_luminance()
			var vent: float = open.get_pixel(x, y).get_luminance()
			var final: float = full.get_pixel(x, y).get_luminance()
			if x < shut.get_width() * 0.49:
				swept += int(absf(cold - vent) > 0.044)
			else:
				pane += int(vent - cold > 0.092)
				outer += int(final - vent > 0.092)
			stopped += int(absf(final - after.get_pixel(x, y).get_luminance()) > 0.04)
			closed += int(absf(cold - rest.get_pixel(x, y).get_luminance()) > 0.04)
	(
			u.data["motor"]
	) = { "rotor": swept, "inner": pane, "outer": outer, "steady": stopped, "rest": closed }
	u.check(swept > 90 and pane > 90 and outer > 90, "moving iron and both circuits visible")
	u.check(stopped < 32, "motion stable on a still frame")
	# One complete turn returns the same bearings, including the paint.
	u.check(closed < maxf(16, swept * 0.08), "idle reference recovered")
	second.queue_free()


func _take(tag: String) -> Image:
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	var result: Image = root.get_texture().get_image()
	if _record:
		u.check(result.save_jpg(u.out_dir.path_join(tag + ".jpg"), 0.955) == OK, tag + " captured")
	return result
