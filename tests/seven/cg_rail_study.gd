extends SceneTree
## Isolated motion study for the moving carriage. No launch, grant, game
## camera, save, input, replay or radio. All times are local to departure.

const Util = preload("res://tests/doom/check_util.gd")
const RATE := 240
const TAPS: Array[float] = [0.080, 1.090]
const COUNT := 57
var u: RefCounted
var view: SubViewport
var stage: Node3D
var options: Dictionary[String, String] = {}
var frames: Array[int] = []
var samples: Dictionary = {}
var rendered: int
var impacts: bool


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	var size: PackedStringArray = options.get("size", "2560x1440").split("x")
	var angles: PackedStringArray = options.get("views", "beauty").split(",")
	var numbers: PackedStringArray = options.get("frames", "").split(",", false)
	for i: int in COUNT:
		if numbers.is_empty() or str(i) in numbers:
			frames.append(i)
	impacts = options.get("impacts", "on") != "off"
	u.check(
			not frames.is_empty() and (numbers.is_empty() or numbers.size() == frames.size()),
			"valid frame list"
	)
	u.check(
			size.size() == 2 and int(size[0]) > 0 and int(size[0]) * 9 == int(size[1]) * 16,
			"16:9 sampling gate"
	)
	for angle: String in angles:
		u.check(angle in ["beauty", "side", "front", "clay"], "known camera")
	if not u.failures.is_empty():
		u.finish("CG_RAIL_STUDY_RESULT")
		return
	await u.frames(6)
	view = SubViewport.new()
	view.size = Vector2i(int(size[0]), int(size[1]))
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(view)
	stage = load("res://game/greyline/dawn/cg/RailStudy.tscn").instantiate()
	view.add_child(stage)
	await process_frame
	_measure()
	for angle: String in angles:
		await _capture(angle)
	_write("poses.json", samples)
	u.data["rendered"] = rendered
	u.data["size"] = [view.size.x, view.size.y]
	view.queue_free()
	for step: int in 6:
		await process_frame
	u.finish("CG_RAIL_STUDY_RESULT")


func _read(t: float, cam: Camera3D) -> Dictionary:
	stage.sample(t)
	var record: Dictionary = stage.hand.contact_snapshot()
	record["cart"] = stage.cart.position
	record["travel_m"] = stage.travel
	record["rail"] = stage.rail.global_position
	var projected: Vector2 = cam.unproject_position(record.contact_world)
	record["pixel"] = [projected.x, projected.y]
	var palm: Vector2 = cam.unproject_position(stage.rail.to_global(record.palm_local))
	record["palm_pixel"] = [palm.x, palm.y]
	return record


func _encode(record: Dictionary) -> Dictionary:
	for key: String in record:
		if record[key] is Vector3:
			var pos: Vector3 = record[key]
			record[key] = [pos.x, pos.y, pos.z]
	return record


func _measure() -> void:
	var cam: Camera3D = stage.camera_for("beauty", true)
	cam.make_current()
	u.check(
			stage.hand.glove_clay != null and stage.hand.finger_film != null,
			"P15 materials preserved"
	)
	u.check(
			absf(20.25 / (2.0 * tan(deg_to_rad(cam.fov) * 0.5)) - 65.0) < 0.05,
			"65 mm rear-facing camera"
	)
	var touches: int = 0
	var sprays: int = 0
	var pressed: bool
	var wet: bool
	var gap: float = INF
	var brace: float = INF
	var palm: float = INF
	var drift: float = 0.0
	var span: float = 0.0
	var supports: Array[Vector3] = []
	var records: Array[Dictionary] = []
	for i: int in 457:
		var t: float = float(i) / RATE
		var r: Dictionary = _read(t, cam)
		var point: Vector3 = r.plate_local
		var new_contact: bool = r.gap_mm <= 0.001
		if new_contact and not pressed:
			touches += 1
		if new_contact:
			drift = maxf(drift, point.distance_to(stage.rail.contact.position) * 1000.0)
			for previous: Vector3 in supports:
				span = maxf(span, point.distance_to(previous) * 1000.0)
			supports.append(point)
			u.check(absf(point.x) <= 0.111 and absf(point.z) <= 0.124, "tip on cap")
		if r.drops > 0 and not wet:
			sprays += 1
		wet = r.drops > 0
		pressed = new_contact
		gap = minf(gap, r.gap_mm)
		brace = minf(brace, r.brace_mm)
		palm = minf(palm, r.palm_mm)
		if t >= 1.743:
			var heel: Vector3 = r.palm_local
			u.check(
					absf(heel.x) <= 0.111 and absf(heel.z) <= 0.124 and r.palm_mm <= 3.0,
					"heel on cap"
			)
		records.append(_encode(r))
	_write("motion.json", records)
	var exact: Array[Dictionary] = []
	for hit: float in TAPS:
		var before: Dictionary = _read(hit - 0.001, cam)
		var active: Dictionary = _read(hit, cam)
		u.check(
				before.gap_mm > 0.1
				and absf(active.gap_mm) <= 0.001
				and active.finger_bone == &"Index3",
				"exact hit %.3f" % hit
		)
		exact.append(_encode(active))
	var end: Dictionary = _read(1.9, cam)
	exact.append(_encode(end))
	samples["exact"] = exact
	u.check(absf(end.travel_m - 5.054) < 0.001, "original departure acceleration")
	u.check(touches == 2 and sprays == 2, "two contacts and sprays only")
	u.check(
			gap >= -0.001 and brace > 0.0 and palm >= -0.001,
			"no glove, sleeve or seal penetration"
	)
	u.check(drift <= 5.0 and span <= 5.0, "stable finger contact")
	(
			u.data["probe"]
	) = {
		"rate": RATE,
		"touches": touches,
		"sprays": sprays,
		"gap": gap,
		"brace": brace,
		"palm": palm,
		"drift": drift,
		"span": span,
		"travel": end.travel_m,
	}


func _capture(angle: String) -> void:
	var camera: Camera3D = stage.camera_for(angle, impacts)
	camera.make_current()
	var sequence: Array[Dictionary] = []
	var path: String = u.out_dir.path_join(angle)
	var render: bool = DisplayServer.get_name() != "headless"
	if render:
		u.check(DirAccess.make_dir_recursive_absolute(path) == OK, "view folder")
	for frame: int in COUNT:
		var t: float = (float(frame) + 0.5) / 30.0
		var r: Dictionary = _read(t, camera)
		r["frame"] = frame
		if frame in [2, 33]:
			u.check(
					absf(r.gap_mm) < 0.001 and r.finger_bone == &"Index3",
					"frame %d planted" % frame
			)
		if frame in [0, 1, 31, 32]:
			u.check(r.gap_mm > 0.2, "frame %d no early impact" % frame)
		sequence.append(_encode(r))
		if not render or frame not in frames:
			continue
		await process_frame
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var still: Image = view.get_texture().get_image()
		u.check(
				still.get_size() == view.size
				and still.save_png(path.path_join("%06d.png" % frame)) == OK,
				"rendered %s %d" % [angle, frame]
		)
		rendered += 1
	samples[angle] = sequence


func _write(name: String, value: Variant) -> void:
	var file: FileAccess = FileAccess.open(u.out_dir.path_join(name), FileAccess.WRITE)
	file.store_string(JSON.stringify(value, "", true, true))
	file.close()
