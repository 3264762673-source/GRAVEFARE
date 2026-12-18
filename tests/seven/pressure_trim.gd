extends "res://tests/seven/line_fittings.gd"
## Close-up castings in the two live valve rooms and the performed opening.

const TRIM_VIEWS: Dictionary = {
	"high": [Vector3(0.0, 1.69, 3.60), Vector3(0.0, 1.51, 0.25), 62.7],
	"bracket_high": [Vector3(1.32, 1.68, 1.58), Vector3(0.69, 1.19, -0.13), 58.4],
	"header_high": [Vector3(0.56, 1.72, 1.97), Vector3(0.70, 2.91, -0.72), 62.0],
	"read_high": [Vector3(0.2, 1.68, 1.86), Vector3(0.19, 2.03, 0.03), 58.0],
	"low": [Vector3(0.0, 1.68, 3.54), Vector3(0.0, 1.43, 0.25), 62.7],
	"bracket_low": [Vector3(-1.40, 1.70, 1.72), Vector3(-0.61, 1.32, 0.10), 57.0],
	"lamp_low": [Vector3(-1.89, 1.69, 1.22), Vector3(-2.56, 2.25, -1.20), 62.0],
	"read_low": [Vector3(0.11, 1.68, 1.88), Vector3(0.20, 2.04, 0.03), 58.0],
}


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		push_error("Run the pressure check with CHECK_OUT and a rendered viewport")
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
		await game.start_induction(2)
		level = game.level
		var live: bool = is_instance_valid(level) and game.field_chapter() == 2
		u.check(live, "foundry entered")
		if live:
			await _inspect_pressure()
		game.open_main_menu()
		await u.frames(6)
	u.finish("PRESSURE_TRIM_RESULT")


func _inspect_pressure() -> void:
	var shot: Node = level.get_node("Orders")
	for tick in 600:
		if shot.active and not shot.preparing:
			break
		await process_frame
	var ready: bool = shot.active and not shot.preparing and shot.index == 20
	u.check(ready, "foundry opening")
	if not ready:
		return
	shot.set_process(false)
	var walk: Node3D = shot.get_node("RailDrama/Quay/PressureWalk")
	var trim: Node3D = walk.get_node("WalkTrim")
	var inserts: int = 0
	var elapsed: float = 0.0
	var camera: Camera3D = shot.get_node("Camera")
	_surface_check(trim, "WalkTrim")
	for beat: RefCounted in shot._story.sequences[20]:
		if beat.id in [&"dark", &"heat", &"asks"]:
			shot.elapsed = elapsed + beat.duration * 0.48
			shot._sample_timeline(shot.elapsed, false)
			await u.frames(2)
			var key: String = beat.id
			u.check(trim.is_visible_in_tree() and camera.is_current(), key + " staged")
			for path: String in ["Regulator/Handwheel", "Regulator/Needle"]:
				var pivot: Node3D = walk.get_node(path)
				u.check(_open_ray(trim, camera, pivot), key + " clear " + path)
			await _pair(trim, camera, key)
			inserts += 1
		elapsed += beat.duration
	u.check(inserts == 3, "three pressure inserts")
	shot._finish()
	shot.set_process(true)
	_last = null
	var stager: Node = level.get_node("LoadStager")
	for tick in 420:
		if stager.is_done():
			break
		await process_frame
	await u.frames(12)
	camera = game.player.camera
	var released: bool = camera.is_current() and not shot.active and not paused
	u.check(released and game.graphics.tier == _grade, "live handover")
	u.check(stager.is_done() and not trim.is_visible_in_tree(), "catwalk leaves with the set")
	if released:
		await _valve_views(camera)


func _valve_views(camera: Camera3D) -> void:
	var eye: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	for label: String in TRIM_VIEWS:
		var high: bool = label.ends_with("high")
		var machine: Node3D = level.get_node(
				"Machines/Valve_high" if high else "Machines/Valve_low"
		)
		var trim: Node3D = machine.get_node("Trim")
		var gauge: Node3D = level.get_node(
				"PressureHall/UpperDial" if high else "PressureHall/LowerDial"
		)
		var wheel: Node3D = level.get_node(
				"PressureHall/UpperWheel" if high else "PressureHall/LowerWheel"
		)
		var reader: Node3D = machine.get_node("PressureReader")
		if label in ["high", "low"]:
			_surface_check(trim, "PressureTrimUpper" if high else "PressureTrimLower")
		var pose: Transform3D = wheel.global_transform
		var needle: Transform3D = gauge.global_transform
		var view: Array = TRIM_VIEWS[label]
		camera.fov = view[2]
		camera.look_at_from_position(machine.to_global(view[0]), machine.to_global(view[1]))
		for part: Node3D in [gauge, wheel, reader]:
			u.check(_open_ray(trim, camera, part), label + " clear " + String(part.name))
		await _pair(trim, camera, label)
		u.check(wheel.global_transform.is_equal_approx(pose), label + " stationary wheel")
		u.check(gauge.global_transform.is_equal_approx(needle), label + " stationary needle")
		if label.begins_with("read"):
			await _distant(trim, camera, label)
	camera.global_transform = eye
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(camera.is_current(), "operator view restored")


func _surface_check(trim: Node3D, nameplate: String) -> void:
	u.check(trim.get_child_count() == 1 and trim.get_script() == null, "one static assembly")
	u.check(trim.transform.is_equal_approx(Transform3D.IDENTITY), "same anchor")
	var part: MeshInstance3D = trim.get_child(0)
	u.check(part.get_child_count() == 0 and part.get_script() == null, "model only")
	u.check(part.mesh.get_surface_count() == 1, "single indexed surface")
	u.check(part.mesh.resource_path == FITTINGS_ROOT + nameplate + ".tres", "authored detail")
	u.check(part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "shared finish")
	u.check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "unshadowed")
	u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no extra GI")
	if nameplate != "WalkTrim":
		u.check(
				part.visibility_range_end == 8.5 and part.visibility_range_end_margin == 1.0,
				"near"
		)


func _open_ray(trim: Node3D, camera: Camera3D, target: Node3D) -> bool:
	var visual: MeshInstance3D = trim.get_child(0)
	var a: Vector3 = visual.to_local(camera.global_position)
	var b: Vector3 = visual.to_local(target.global_position)
	var arrays: Array = visual.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		var p: Vector3 = points[indices[i]]
		var q: Vector3 = points[indices[i + 1]]
		var r: Vector3 = points[indices[i + 2]]
		if Geometry3D.segment_intersects_triangle(a, b, p, q, r) != null:
			return false
	return true


func _distant(trim: Node3D, camera: Camera3D, key: String) -> void:
	camera.look_at_from_position(trim.to_global(Vector3(0, 1.72, 12)), trim.to_global(Vector3.UP))
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	await process_frame
	RenderingServer.force_draw(false)
	var far: Vector2i = _counts()
	trim.hide()
	RenderingServer.force_draw(false)
	u.check(far == _counts(), key + " culled at twelve metres")
	trim.show()
