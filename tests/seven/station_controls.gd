extends "res://tests/seven/line_fittings.gd"
## Fixed-camera pairs around the three live interactions in First Light.
## Run with CHECK_OUT, tier=medium or tier=low and images.

const HOSTS: Dictionary[String, String] = {
	"VoiceReel": "CoreSocket",
	"EastSwitch": "BridgeLever",
	"WestBrake": "WingBrake",
}
const CRADLE_VIEWS: Dictionary = {
	"reeds": [Vector3(-0.17, 1.58, 1.75), Vector3(0.467, 1.194, 0.364)],
	"approach": [Vector3(-1.376, 1.644, 2.267), Vector3(0.191, 0.959, 0.2)],
	"flank": [Vector3(1.81, 1.336, 0.589), Vector3(0.071, 1.101, 0.006)],
	"loaded": [Vector3(0.546, 1.683, 1.759), Vector3(0.099, 1.294, 0.359)],
	"cover": [Vector3(0.734, 1.259, -2.093), Vector3(0.11, 0.867, -0.14)],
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
			await _inspect_controls()
		game.open_main_menu()
		await u.frames(6)
	u.finish("STATION_CONTROLS_RESULT")


func _inspect_controls() -> void:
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
	var gear: Node3D = level.get_node_or_null("SignalHouse/StationControls")
	u.check(is_instance_valid(gear) and gear.is_visible_in_tree(), "controls staged")
	if not released or not is_instance_valid(gear):
		return
	_check_parts(gear)
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	paused = true
	camera.fov = 63.0
	var road: Node3D = level.get_node("DepartureRoad")
	var socket: Node3D = level.get_node("Interact/CoreSocket")
	var bridge: Node3D = level.get_node("Interact/BridgeLever")
	var brake: Node3D = level.get_node("Interact/WingBrake")
	u.check(not socket.used and not bridge.enabled and brake.enabled, "arrival interaction state")
	await _range_check(camera, gear)
	await _inspect_switch(camera, gear, brake, "brake")
	u.check(road.get_node("Load/Throat").is_visible_in_tree(), "receiver available")
	for label: String in CRADLE_VIEWS:
		var frame: Array = CRADLE_VIEWS[label]
		if label == "loaded":
			socket.mark_used()
			road.pose(true, false, false, false, false)
			u.check(socket.used and socket.interact_prompt().is_empty(), "voices received")
			u.check(not road.get_node("Load/Throat").is_visible_in_tree(), "signal off")
		camera.look_at_from_position(socket.to_global(frame[0]), socket.to_global(frame[1]))
		await _photograph(gear, camera, label)
		if label == "reeds":
			var torus: Array[Vector3] = []
			for i in 12:
				var t: float = TAU * i / 12.0
				var p := Vector3(0.322 * cos(t), 1.245 + 0.322 * sin(t), 0.458)
				torus.append(socket.to_global(p))
			_compare_marks(gear, camera, torus)
	road.pose(true, true, false, false, false)
	bridge.set_enabled(true)
	await _inspect_switch(camera, gear, bridge, "tower")
	bridge.set_enabled(false)
	socket.reset_socket()
	road.pose(false, false, false, false, false)
	u.check(not socket.used and not bridge.enabled and brake.enabled, "arrival state restored")
	camera.global_transform = original
	camera.fov = fov
	camera.reset_physics_interpolation()
	_last = null
	paused = false
	u.check(gear.is_visible_in_tree() and camera.is_current(), "handover restored")


func _check_parts(gear: Node3D) -> void:
	u.check(gear.get_child_count() == 3 and gear.get_script() == null, "passive mount")
	var triangles: int = 0
	for label: String in HOSTS:
		var host: Node3D = level.get_node("Interact/" + HOSTS[label])
		var part: MeshInstance3D = gear.get_node(label)
		u.check(host.global_transform.is_equal_approx(part.global_transform), label + " aligned")
		u.check(part.get_child_count() == 0 and part.get_script() == null, label + " static")
		u.check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
		u.check(part.gi_mode == GeometryInstance3D.GI_MODE_DISABLED, "no GI")
		u.check(part.material_override.resource_path == FITTINGS_ROOT + "Livery.tres", "enamel")
		u.check(part.visibility_range_end > 0 and part.visibility_range_end <= 16.0, "short range")
		u.check(part.visibility_range_end_margin > 1.0, "hysteresis margin")
		u.check(part.visibility_range_fade_mode == 0, "opaque transition")
		u.check(part.mesh.get_surface_count() == 1, "one material")
		var data: Array = part.mesh.surface_get_arrays(0)
		var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var finishes: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
		var valid: bool = finishes.size() > 0
		for uv: Vector2 in finishes:
			valid = valid and uv.x >= 0 and uv.x <= 10 and uv.y > 0 and uv.y <= 1.201
		u.check(valid, "physical surfaces without lamps")
		triangles += roundi(indices.size() / 3.0)
	var east: MeshInstance3D = gear.get_node("EastSwitch")
	var west: MeshInstance3D = gear.get_node("WestBrake")
	u.check(east.mesh == west.mesh, "reused lever covers")
	var reach: float = east.visibility_range_end + east.visibility_range_end_margin
	reach += west.visibility_range_end + west.visibility_range_end_margin
	u.check(east.global_position.distance_to(west.global_position) > reach, "disjoint cover ranges")
	u.check(triangles > 0 and triangles <= 8000, "raw level budget")
	u.data["StationControls"] = { "triangles": triangles, "meshes": 2, "instances": 3 }


func _photograph(gear: Node3D, camera: Camera3D, label: String) -> void:
	await _pair(gear, camera, label)
	var pair: Dictionary = u.data[label]
	var calls: Array = pair["calls"]
	var indices: Array = pair["primitives"]
	u.check(calls[1] - calls[0] <= 2, label + " draw limit")
	u.check(indices[1] - indices[0] <= 8000, label + " primitive limit")


func _inspect_switch(camera: Camera3D, gear: Node3D, lever: Node3D, label: String) -> void:
	u.check(lever.enabled and is_zero_approx(lever.arm_progress()), label + " raised")
	var light: OmniLight3D = lever.get_node("LampLight")
	u.check(light.light_color.is_equal_approx(lever.ready_color), "ready lamp")
	var eye: Vector3 = lever.to_global(Vector3(-0.267, 1.647, 1.662))
	camera.look_at_from_position(eye, lever.to_global(Vector3(0.375, 1.424, 0.122)))
	await _photograph(gear, camera, label)
	var marks: Array[Vector3] = [lever.get_node("Lamp").global_position]
	if label == "tower":
		marks.append(lever.to_global(Vector3(0.0, 2.155, -0.34)))
	_compare_marks(gear, camera, marks)
	lever.mark_used()
	u.check(lever.used and is_equal_approx(lever.arm_progress(), 1.0), label + " released")
	u.check(light.light_color.is_equal_approx(lever.used_color), "completed lamp")
	eye = lever.to_global(Vector3(1.277, 1.726, 1.476))
	camera.look_at_from_position(eye, lever.to_global(Vector3(0.057, 1.062, 0.057)))
	await _photograph(gear, camera, label + "_down")
	lever.reset_lever()
	u.check(not lever.used and is_zero_approx(lever.arm_progress()), label + " reset")


func _compare_marks(gear: Node3D, camera: Camera3D, marks: Array[Vector3]) -> void:
	var size: Vector2 = camera.get_viewport().get_visible_rect().size
	gear.hide()
	RenderingServer.force_draw(false)
	var off: Image = root.get_texture().get_image()
	gear.show()
	RenderingServer.force_draw(false)
	var on: Image = root.get_texture().get_image()
	for mark: Vector3 in marks:
		var uv: Vector2 = camera.unproject_position(mark) / size
		var x: int = roundi(uv.x * on.get_width())
		var y: int = roundi(uv.y * on.get_height())
		var inside: bool = Rect2i(Vector2i.ZERO, on.get_size()).grow(-2).has_point(Vector2i(x, y))
		u.check(inside, "cue in frame")
		if not inside:
			continue
		var light: Color = on.get_pixel(x, y)
		# A HUD plate or the player's glove could otherwise mask the same
		# pixel in both captures and make a covered cue pass by accident.
		var cyan: bool = light.g > 0.72 and light.b > 0.72 and light.b > light.r + 0.12
		u.check(cyan, "cyan signal visible at %d, %d" % [x, y])
		var largest: float = 0.0
		for row in range(y - 1, y + 2):
			for column in range(x - 1, x + 2):
				var d: Color = on.get_pixel(column, row) - off.get_pixel(column, row)
				largest = maxf(largest, absf(d.r) + absf(d.g) + absf(d.b))
		u.check(largest <= 0.048, "live cue remains uncovered")


func _range_check(camera: Camera3D, gear: Node3D) -> void:
	# Visit the same point twice, approaching from opposite distances. The
	# second visit should keep the mesh until the far threshold is crossed.
	var reel: MeshInstance3D = gear.get_node("VoiceReel")
	var pivot: Vector3 = reel.to_global(reel.get_aabb().get_center())
	var side := Vector3(0.54, 0.016, 0.8415).normalized()
	var readings: Array[Vector2i] = []
	for distance: float in [34.0, 16.0, 10.0, 16.0, 34.0]:
		camera.look_at_from_position(pivot + side * distance, pivot)
		camera.force_update_transform()
		camera.reset_physics_interpolation()
		await process_frame
		RenderingServer.force_draw(false)
		readings.append(_counts())
	var delta: Vector2i = readings[3] - readings[1]
	u.data["range"] = str(readings)
	u.check(delta.x == 1 and delta.y > 0, "receiver hysteresis")
	gear.hide()
	RenderingServer.force_draw(false)
	u.check(readings[4] == _counts(), "no distant draws")
	gear.show()
