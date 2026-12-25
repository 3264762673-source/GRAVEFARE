extends SceneTree
## CG-TRANSIT. Photograph the rail insert and the field scenes before starting missions.
## Only the test viewport owns this camera. No menu, player or saved progress is needed.

const SCENES := {
	1: "res://game/induction/last_train/LastTrain.tscn",
	2: "res://game/greyline/foundry/FieldFoundry.tscn",
	3: "res://game/greyline/yard/FieldRailyard.tscn",
	4: "res://game/greyline/archive/FieldReliquary.tscn",
	5: "res://game/greyline/dawn/FieldDawn.tscn",
}
const VIEWS := {
	1: {
		"greyline-coach": [Vector3(-4.8, 1.6, -21.7), Vector3(-0.38, 2.2, -14.9), 40.0],
		"lowbank-steel": [Vector3(5.41, 1.8, -2.35), Vector3(2.6, 1.64, -11.9), 43.0],
	},
	2: {
		"mercer-kiln": [Vector3(23.2, 1.05, 24), Vector3(18, 8.5, 14), 52.0],
		"mercer-pipe": [Vector3(10.9, 2.5, 8.5), Vector3(12.5, 3.35, 6.8), 35.0],
		"mercer-brace": [Vector3(10.54, 2.44, 5.34), Vector3(12.9, 3.33, 7.66), 40.0],
	},
	3: {
		"yard-mail": [Vector3(-4.87, 1.11, 58.91), Vector3(0.1, 1.8, 65.28), 40.0],
		"yard-apron": [Vector3(3.7, 0.44, 60), Vector3(0, 1.0, 63.4), 36.0],
		"yard-points": [Vector3(-1.3, 0.55, 36.75), Vector3(0, 0.21, 34.1), 32.0],
		"yard-tip": [Vector3(1.5, 0.78, 32.32), Vector3(-0.22, 0.22, 34.9), 26.0],
		"yard-wall": [Vector3(-6.8, 1.37, -37), Vector3(-11.08, 2.6, -44.5), 41.0],
	},
	4: {
		"archive-wall": [Vector3(6.43, 6.25, 8.4), Vector3(0.32, 5.46, 6.7), 31.0],
		"archive-wire": [Vector3(6.44, 6.42, 8.73), Vector3(0.1, 5.5, 5.8), 28.0],
		"archive-approach": [Vector3(5.67, 6.56, 11.48), Vector3(2.97, 6.24, 5.13), 37.0],
	},
	5: {
		"dawn-bridge": [Vector3(-3.25, 10.35, 1.9), Vector3(0, 10.66, -24), 46.5],
		"dawn-leaf": [Vector3(2.85, 2.1, -13.78), Vector3(0, 4.85, -24), 56.0],
	},
}
const SIZE := Vector2i(1920, 1080)

var _out: String = OS.get_environment("CHECK_OUT")
var _photos: Dictionary = {}
var _errors: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	seed(261226)
	if not _out.is_absolute_path():
		push_error("CHECK_OUT must be an absolute path.")
		quit(2)
		return
	if DisplayServer.get_name() == "headless":
		_errors.append("Use a rendered check run with isolated CHECK_OUT.")
	else:
		var chapters: PackedStringArray = OS.get_cmdline_user_args()
		for id: int in VIEWS:
			if chapters.is_empty() or chapters.has(str(id)):
				await _shoot(id)
		if _photos.is_empty():
			_errors.append("No photos taken.")
	var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	if file != null:
		var data := { "shots": _photos, "failures": _errors }
		file.store_string(JSON.stringify({ "ok": _errors.is_empty(), "data": data }))
		file.close()
	print("TRANSIT_PLATES_RESULT shots=", _photos.size(), " failures=", _errors.size())
	quit(0 if _errors.is_empty() else 1)


func _shoot(id: int) -> void:
	var scene: PackedScene = load(SCENES[id])
	if scene == null:
		_errors.append("Missing field %d" % id)
		return
	var view := SubViewport.new()
	view.own_world_3d = true
	view.canvas_cull_mask = 0
	view.size = SIZE
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var eye := Camera3D.new()
	view.add_child(eye)
	eye.make_current()
	var field: Node = scene.instantiate()
	view.add_child(field)
	for tag: String in VIEWS[id]:
		if id == 1:
			# Two distinct story instants in this set. The coach never appears in the yard.
			if tag.begins_with("greyline-"):
				field.frame(eye, 0, 0.0)
			else:
				field.frame(eye, 12, 1.0)
		var pose: Array = VIEWS[id][tag]
		eye.look_at_from_position(pose[0], pose[1])
		eye.fov = pose[2]
		for frame in 18:
			await RenderingServer.frame_post_draw
		if not _initial_state(field, id, tag):
			_errors.append("Unexpected field state for %s" % tag)
			continue
		var pic: Image = view.get_texture().get_image()
		if view.get_camera_3d() != eye or pic == null or pic.get_size() != SIZE:
			_errors.append("Capture unavailable for %s" % tag)
			continue
		var path: String = _out.path_join(tag + ".png")
		if pic.save_png(path) != OK:
			_errors.append("PNG write failed for %s" % tag)
			continue
		_photos[tag] = {
			"scene": field.scene_file_path,
			"eye": str(eye.global_position),
			"aim": str(pose[1]),
			"fov": eye.fov,
		}
		print("TRANSIT_PLATE ", tag, " ", _photos[tag])
	view.queue_free()
	await process_frame
	await process_frame


func _initial_state(field: Node, id: int, tag: String) -> bool:
	if id == 1:
		var coach: Node3D = field.get_node("Coach")
		var expected: float = 0.0
		if not tag.begins_with("greyline-"):
			expected = field.initial_travel + field.exit_travel
		return is_equal_approx(coach.position.z, expected)
	var mission: Node = field.get_node("Mission")
	match id:
		2:
			return mission.shut_order.is_empty() and mission.core_state == &"hot"
		3:
			var cart: Node3D = field.get_node("Track/Cart")
			return (
					not mission.s1_thrown
					and not mission.s2_thrown
					and not cart.is_running()
					and is_zero_approx(cart.current_speed)
					and is_equal_approx(cart.progress_m, cart.start_progress_m)
			)
		4:
			var lift: Node3D = field.get_node("Machines/LiftCar")
			return mission.stage == &"descend" and is_zero_approx(lift.progress())
		5:
			var bridge: Node3D = field.get_node("Bridge")
			return (
					not mission.lever_pulled
					and not mission.bridge_down
					and not mission.departed
					and absf(bridge.global_basis.z.normalized().y) > 0.99
			)
	return false
