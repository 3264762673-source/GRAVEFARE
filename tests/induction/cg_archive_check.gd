extends SceneTree
## Render the private dispatch studies exclusively. No session or user save.
## A direct take must receive an isolated CHECK_OUT. Frame zero is 1/60 s.
const Util = preload("res://tests/doom/check_util.gd")
const MARKER := "CG_ARCHIVE_RESULT"
const PATH := "res://tests/cinematics/dispatch/Archive.tscn"
const VIEWS: Array[String] = [
	"beauty",
	"clay",
	"front",
	"wide",
	"side",
	"tool",
	"rear",
	"edge",
	"contact",
	"jaw",
	"no_fx",
	"no_rim",
	"body",
	"cylinder",
	"tool_layer",
	"hand",
	"fx",
	"reverse",
]

var u: RefCounted
var stage: Node3D
var vp: SubViewport
var output: String
var frames: Array[int] = []
var shot: String
var views: PackedStringArray
var width: int
var count: int


func _initialize() -> void:
	_run.call_deferred()


func _arg(name: String, fallback: String = "") -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with(name + "="):
			return arg.substr(name.length() + 1)
	return fallback


func _arguments() -> bool:
	shot = _arg("shot", "D04")
	if shot not in ["D04", "D06"]:
		return false
	count = 99 if shot == "D04" else 126
	if _arg("reading", "off") not in ["on", "off"] or _arg("held", "on") not in ["on", "off"]:
		return false
	width = int(_arg("width", "2560"))
	views = _arg("view", "beauty").split(",")
	if width < 320 or width % 16 != 0 or width > 5120:
		return false
	return _views_allowed() and _read_frames()


func _views_allowed() -> bool:
	for name: String in views:
		if not VIEWS.has(name):
			return false
		if shot == "D04" and name == "reverse":
			return false
		if shot == "D06" and name in ["tool", "tool_layer", "edge", "rear", "jaw", "fx", "no_fx"]:
			return false
	return not views.is_empty()


func _read_frames() -> bool:
	if _arg("frames").is_empty():
		for i: int in count:
			frames.append(i)
	else:
		for token: String in _arg("frames").split(","):
			if not token.is_valid_int():
				return false
			var n := int(token)
			if n < -8 or n >= count + 8 or frames.has(n):
				return false
			frames.append(n)
	return not frames.is_empty()


func _run() -> void:
	u = Util.new(self)
	output = u.out_dir
	if output.is_empty():
		push_error("A private CHECK_OUT is required")
		quit(1)
		return
	if not _arguments():
		u.check(false, "invalid view, frame range, size or shot")
		u.finish(MARKER)
		return
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(width, int(width * 9.0 / 16.0))
	vp.scaling_3d_scale = 1.0
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	stage = load(PATH).instantiate()
	vp.add_child(stage)
	await process_frame
	var camera: Camera3D = stage.lens
	camera.make_current()
	u.check(vp.get_camera_3d() == camera, "private gate active")
	u.check(stage.palm.get_bone_count() == 16, "Ward original glove")
	u.check(stage.wheel.get_parent().get_script() == null, "no live lift driver")
	u.check(stage.find_children("Grooves", "MeshInstance3D", true, false).size() == 1, "one drum")
	u.check(vp.size.x * 9 == vp.size.y * 16 and vp.scaling_3d_scale == 1.0, "native frame")
	u.data["controls"] = "independent local study"
	if shot == "D06":
		_reader_setup()
	var focal: float = 10.125 / tan(deg_to_rad(camera.fov) * 0.5)
	var expected := 70.0 if shot == "D04" else 65.0
	u.check(absf(focal - expected) < 0.001, "physical close-up lens")
	u.data["gate_mm"] = [36, 20.25]
	u.data["focal_length_mm"] = focal
	u.data["fov_y_degrees"] = camera.fov
	u.data["shot"] = shot
	u.data["count"] = count
	u.data["size"] = [vp.size.x, vp.size.y]
	u.data["scale"] = vp.scaling_3d_scale
	u.data["views"] = views
	u.data["visibility"] = {}
	u.data["frames"] = frames
	u.data["fps"] = 30
	u.data["phase"] = "(n+0.5)/30"
	var permitted: bool = shot == "D04" or stage.is_reading()
	if shot == "D04":
		_hardware()
		_motion()
	elif permitted:
		_grip_motion()
	var actual := DisplayServer.get_name() != "headless" and permitted
	u.data["rendered"] = actual
	if actual:
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for view: String in views:
			await _render(view)
	if shot == "D06":
		stage.close_journal()
		u.check(not stage.is_reading(), "no residual reaction")
	if not permitted and DisplayServer.get_name() != "headless":
		# No shot is drawn. Allow the driver to settle queued uploads.
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
	vp.queue_free()
	await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await process_frame
	u.finish(MARKER)


func _hardware() -> void:
	var centre: Node3D = stage.spanner.get_node("WorkTip")
	var heel: Node3D = stage.spanner.get_node("Bearing")
	var toe: Node3D = stage.spanner.get_node("Toe")
	var wheel: MeshInstance3D = stage.wheel
	var stop: MeshInstance3D = stage.stop
	var jaw: MeshInstance3D = stage.spanner.get_node("Forging")
	var die: ShaderMaterial = jaw.material_override
	var collar: ShaderMaterial = stop.material_override
	var saved_age: float = die.get_shader_parameter("age")
	var prior: float = collar.get_shader_parameter("age")
	die.set_shader_parameter("age", 0.21)
	u.check(
			is_equal_approx(prior, collar.get_shader_parameter("age"))
			and not is_equal_approx(prior, die.get_shader_parameter("age")),
			"independent wear controls"
	)
	die.set_shader_parameter("age", saved_age)
	var tx: Transform3D = stage.spanner.global_transform.affine_inverse()
	var tip: Vector3 = tx * centre.global_position
	var points: PackedVector3Array = wheel.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var hull := AABB()
	var teeth: int = 0
	for v: Vector3 in points:
		var p := tx * (wheel.global_transform * v)
		if absf(p.x) < 0.016 and absf(p.y - tip.y) < 0.0252 and absf(p.z - tip.z) < 0.0132:
			hull = AABB(p, Vector3.ZERO) if teeth == 0 else hull.expand(p)
			teeth += 1
	var checks: PackedVector3Array = jaw.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var mouth: float = INF
	var throat: float = -INF
	var inner: float = INF
	for v: Vector3 in checks:
		if v.y > tip.y - 0.024 and v.z < tip.z + 0.011:
			mouth = minf(mouth, absf(v.x))
		if absf(v.x) < 0.016 and v.y < tip.y and v.z < tip.z + 0.011:
			throat = maxf(throat, v.y)
		inner = minf(inner, Vector2(v.x - heel.position.x, v.y - heel.position.y).length())
	var pin: float = 0.0
	var stop_points: PackedVector3Array = stop.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v: Vector3 in stop_points:
		var p := tx * (stop.global_transform * v) - heel.position
		if p.z > 0.010 and p.z < 0.0225:
			pin = maxf(pin, Vector2(p.x, p.y).length())
	var side_mm: float = (mouth - hull.size.x * 0.5) * 1000.0
	var end_mm: float = (hull.position.y - throat) * 1000.0
	var axle_mm := (inner - pin) * 1000.0
	var seat_mm: float = (
			stage
			.spindle
			.global_position
			.distance_to(
					stage.drum.get_node("CrownLock").global_position + Vector3.UP * 0.037
			)
			* 1000.0
	)
	u.data["hardware"] = {
		"tooth_ordinal": 24,
		"pitch_radius_m": 0.45,
		"tooth_vertices": teeth,
		"tooth_mm": [hull.size.x * 1000, hull.size.y * 1000, hull.size.z * 1000],
		"mouth_mm": mouth * 2000.0,
		"cheek_mm": side_mm,
		"end_mm": end_mm,
		"pin_radius_mm": pin * 1000,
		"axle_gap_mm": axle_mm,
		"crown_seat_mm": seat_mm,
		"spindle_xyz_m": [
			stage.spindle.position.x,
			stage.spindle.position.y,
			stage.spindle.position.z,
		],
	}
	u.check(teeth >= 8 and absf(hull.size.x - 0.030) < 0.0001, "measured original tooth")
	u.check((hull.get_center() - tip).length() < 0.0001, "tooth seated in jaw")
	u.check(absf(throat - toe.position.y) < 0.0001, "cast throat aligns")
	u.check(
			side_mm >= 0 and side_mm < 0.3 and end_mm >= 0 and end_mm < 0.3,
			"locked tooth clearance"
	)
	u.check(pin > 0.015 and axle_mm >= 0 and axle_mm < 0.3, "loaded fixed pin")
	u.check(seat_mm < 0.1, "return seats on crown key")


func _motion() -> void:
	var wheel: Transform3D = stage.wheel.global_transform
	var tool: Transform3D = stage.spanner.global_transform
	var pin: Transform3D = stage.stop.global_transform
	var before: Transform3D = stage.drum.global_transform
	var drift: float = 0.0
	var track: Array[Dictionary] = []
	var low := INF
	var short := INF
	for n: int in count * 2:
		stage.sample(n / 60.0)
		drift = maxf(drift, stage.wheel.global_transform.origin.distance_to(wheel.origin))
		drift = maxf(drift, stage.wheel.global_basis.z.distance_to(wheel.basis.z))
		drift = maxf(drift, stage.wheel.global_basis.x.distance_to(wheel.basis.x))
		drift = maxf(drift, stage.spanner.global_position.distance_to(tool.origin))
		drift = maxf(drift, stage.stop.global_position.distance_to(pin.origin))
		drift = maxf(drift, stage.drum.global_position.distance_to(before.origin))
		var item: Dictionary = stage.contact_snapshot()
		if item.covered_tool_clearance_mm != null:
			short = minf(short, item.covered_tool_clearance_mm)
		low = minf(low, item.drum_envelope_mm)
		if n % 2 == 1:
			track.append(item)
	var last: Dictionary = track.back()
	u.data["path"] = track
	u.data["gear_max_change"] = drift
	u.data["hand_min_drum_envelope_mm"] = low
	u.data["hand_min_tool_depth_mm"] = short if is_finite(short) else null
	u.data["contact_frame"] = count - 1
	var ends: Array[Dictionary] = []
	for frame: int in range(count - 3, count + 2):
		stage.sample((frame + 0.5) / 30.0)
		ends.append(stage.contact_snapshot())
	u.data["contact_handles"] = ends
	stage.sample(0.5 / 30.0)
	var lens: Camera3D = stage.lens
	var crown: MeshInstance3D = stage.drum.get_node("Crown")
	var projection := (
			lens.unproject_position(crown.global_position + Vector3.LEFT * 0.21)
			/ Vector2(vp.size)
	)
	u.data["first_crown_uv"] = [projection.x, projection.y]
	u.check(Rect2(0.0, 0.0, 1.0, 1.0).has_point(projection), "brass shoulder in opening field")
	u.check(drift < 0.000001, "locked train and cylinder stay still")
	u.check(short > 3.0 and is_finite(short), "never grabs the tool")
	u.check(low >= 0.0 and last.tip_gap_mm < 3.0, "real rim contact")
	stage.sample(0.0)
	stage.sample(last.time_s)
	var back: Dictionary = stage.contact_snapshot()
	u.check(last.tip_m == back.tip_m and back.eye_m == last.eye_m, "repeatable seeks")


# Distance to actual finite mesh triangles. Each point is measured in the
# local, unit-scale crown frame. No depth or image approximation is used.
func _faces(path: String) -> PackedVector3Array:
	var part: MeshInstance3D = stage.get_node(path)
	var key: Node3D = stage.get_node("Held")
	var tx := key.global_transform.affine_inverse() * part.global_transform
	return tx * part.mesh.get_faces()


func _gap_to_target(point: Vector3, faces: PackedVector3Array) -> float:
	var low := INF
	for i: int in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		var normal := (b - a).cross(c - a)
		if normal.length_squared() < 1e-19:
			continue
		normal = normal.normalized()
		var height := (point - a).dot(normal)
		if absf(height) > low:
			continue
		var p := point - normal * height
		if (
				(b - a).cross(p - a).dot(normal) >= 0.0
				and (c - b).cross(p - b).dot(normal) >= 0.0
				and (a - c).cross(p - c).dot(normal) >= 0.0
		):
			low = minf(low, absf(height))
		else:
			low = minf(low, point.distance_to(Geometry3D.get_closest_point_to_segment(point, a, b)))
			low = minf(low, point.distance_to(Geometry3D.get_closest_point_to_segment(point, b, c)))
			low = minf(low, point.distance_to(Geometry3D.get_closest_point_to_segment(point, c, a)))
	return low * 1000.0


func _reader_setup() -> void:
	stage.enter_study(false)
	stage.sample(2.7)
	u.check(not stage.is_reading() and not stage.drum.visible, "absent before pickup")
	u.check(not stage.open_journal() and not stage.is_reading(), "no read without cylinder")
	stage.enter_study(true)
	var rest: Dictionary = stage.grip_snapshot()
	var eye: Transform3D = stage.lens.transform
	var held_transform: Transform3D = stage.drum.transform
	stage.sample(2.7)
	u.check(not stage.is_reading() and stage.grip_snapshot() == rest, "carry alone is neutral")
	u.check(stage.drum.visible and stage.wrist.visible, "one carried cylinder and one glove")
	u.check(not stage.spanner.visible, "no spanner in the journal insert")
	u.check(is_equal_approx(stage.drum.scale.x, 0.64), "original carried scale")
	u.data["reading_requested"] = _arg("reading") == "on"
	u.data["held_requested"] = _arg("held", "on") == "on"
	u.data["controls"] = ["no_cylinder", "read_refused", "carry_neutral"]
	if not u.data.held_requested:
		stage.enter_study(false)
		return
	if not u.data.reading_requested:
		return
	u.check(stage.open_journal() and stage.is_reading(), "explicit read allowed")
	stage.sample(2.69)
	var peak: Dictionary = stage.grip_snapshot()
	u.check(
			peak.probes != rest.probes and stage.lens.transform == eye,
			"articulated response, fixed camera"
	)
	u.check(not stage.open_journal() and stage.grip_snapshot() == peak, "repeat open cannot rewind")
	stage.close_journal()
	u.check(not stage.is_reading() and stage.grip_snapshot() == rest, "mid-read close is immediate")
	u.check(
			stage.lens.transform == eye
			and stage.drum.transform == held_transform
			and stage.drum.visible,
			"close still held"
	)
	u.check(stage.open_journal(), "explicit reopen allowed")
	stage.sample(2.69)
	u.check(stage.grip_snapshot() == peak, "reopen repeatable")
	stage.enter_study(false)
	stage.sample(2.69)
	u.check(not stage.is_reading() and not stage.drum.visible, "exit while reading cancels")
	stage.enter_study(true)
	u.check(not stage.is_reading() and stage.grip_snapshot() == rest, "return does not reopen")
	u.check(stage.open_journal(), "manual action after return")
	stage.sample(4.2)
	var finished: Dictionary = stage.grip_snapshot()
	stage.sample(76.0)
	u.check(stage.is_reading() and stage.grip_snapshot() == finished, "no read timer, no replay")
	stage.close_journal()
	u.check(not stage.is_reading() and stage.grip_snapshot() == rest, "close after finish")
	u.check(stage.open_journal(), "new explicit read for this study")
	(
			u
			.data
			.controls
			.append_array(
					[
						"manual_read",
						"duplicate_ignored",
						"close_mid",
						"reopen",
						"leave_mid",
						"return_neutral",
						"complete",
						"wait",
						"close",
					]
			)
	)


func _grip_motion() -> void:
	var key := _faces("Cylinder/CrownLock")
	var ring := _faces("Cylinder/LiveSeal")
	var neutral: Array = stage.grip_snapshot().probes
	var eye: Transform3D = stage.lens.transform
	var held: Transform3D = stage.drum.transform
	var clearance := INF
	var slip := 0.0
	var worst := 0.0
	var seat := INF
	var travel := 0.0
	var fixed := true
	var trace: Array[Dictionary] = []
	for n: int in count * 2 + 1:
		stage.sample(n / 60.0)
		fixed = fixed and stage.lens.transform == eye and stage.drum.transform == held
		var item: Dictionary = stage.grip_snapshot(true)
		var probes: Array = item.probes
		var gaps: Array[float] = []
		var coords: Array[Array] = []
		var drift := 0.0
		var latch := 0.0
		for k: int in probes.size():
			var p: Vector3 = probes[k]
			var gap := _gap_to_target(p, key if k < 3 else ring)
			gaps.append(gap)
			coords.append([p.x * 1000, p.y * 1000, p.z * 1000])
			if k < 3:
				drift = maxf(drift, p.distance_to(neutral[k]) * 1000)
				worst = maxf(worst, gap)
			else:
				latch = maxf(latch, gap)
				travel = maxf(travel, p.distance_to(neutral[k]) * 1000)
		clearance = minf(clearance, item.clearance_mm)
		slip = maxf(slip, drift)
		if n % 2 == 1:
			seat = minf(seat, latch)
			trace.append(
					{
						"time_s": item.time_s,
						"local_mm": coords,
						"gap_mm": gaps,
						"drift_mm": drift,
						"envelope_mm": item.clearance_mm,
					}
			)
	u.data["path"] = trace
	u.data["key_contacts"] = ["palm", "little", "thumb"]
	u.data["ring_landings"] = ["index", "middle", "ring"]
	u.data["max_contact_gap_mm"] = worst
	u.data["max_drift_mm"] = slip
	u.data["max_stroke_mm"] = travel
	u.data["min_combined_ring_gap_mm"] = seat
	u.data["min_hand_envelope_mm"] = clearance
	u.data["eye_m"] = [eye.origin.x, eye.origin.y, eye.origin.z]
	u.data["axis"] = [-eye.basis.z.x, -eye.basis.z.y, -eye.basis.z.z]
	u.data["carried_scale"] = stage.drum.scale.x
	u.check(fixed, "clock cannot move the camera or the cylinder")
	u.check(clearance >= 0.0, "all skin vertices outside crown envelope")
	u.check(worst < 3.0 and slip < 5.0, "key grasp remains seated")
	u.check(seat < 3.0 and travel > 8.0, "recognition closes the remaining fingers")
	stage.sample(0.0)


func _render(view: String) -> void:
	var clay := view == "clay" or view == "front" or view == "side"
	var residue := view != "no_fx"
	var fill := view != "no_rim"
	stage.review_mode(view, clay, residue, fill)
	(
			u.data.visibility[view]
	) = {
		"clay": clay,
		"glove": stage.wrist.is_visible_in_tree(),
		"wrench": stage.spanner.is_visible_in_tree(),
		"drive": stage.wheel.is_visible_in_tree(),
		"drum": stage.drum.is_visible_in_tree(),
		"residue": stage.get_node("Coupling/Filings").is_visible_in_tree(),
		"rim": stage.get_node("Fixtures/Rim").is_visible_in_tree()
		or stage.get_node("Journal/Backlight").is_visible_in_tree(),
	}
	var folder := output.path_join(view)
	u.check(DirAccess.make_dir_recursive_absolute(folder) == OK, "capture directory " + view)
	stage.sample((frames.front() + 0.5) / 30.0)
	await RenderingServer.frame_post_draw
	for frame: int in frames:
		stage.sample((frame + 0.5) / 30.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var image := vp.get_texture().get_image()
		if image.get_format() != Image.FORMAT_RGB8:
			image.convert(Image.FORMAT_RGB8)
		var path := folder.path_join("%06d.png" % frame)
		u.check(
				image.get_size() == vp.size and image.save_png(path) == OK,
				"save " + view + " " + str(frame)
		)
