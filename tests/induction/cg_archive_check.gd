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
	if shot != "D04":
		return false
	count = 99
	width = int(_arg("width", "2560"))
	views = _arg("view", "beauty").split(",")
	if width < 320 or width % 16 != 0 or width > 5120:
		return false
	for name: String in views:
		if not VIEWS.has(name):
			return false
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
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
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
	var focal: float = 10.125 / tan(deg_to_rad(camera.fov) * 0.5)
	u.check(absf(focal - 70.0) < 0.001, "70 mm lens")
	u.data["gate_mm"] = [36, 20.25]
	u.data["focal_length_mm"] = focal
	u.data["fov_y_degrees"] = camera.fov
	u.data["shot"] = shot
	u.data["count"] = count
	u.data["size"] = [vp.size.x, vp.size.y]
	u.data["scale"] = vp.scaling_3d_scale
	u.data["views"] = views
	u.data["frames"] = frames
	u.data["fps"] = 30
	u.data["phase"] = "(n+0.5)/30"
	u.data["controls"] = "independent local study"
	_hardware()
	_motion()
	var actual := DisplayServer.get_name() != "headless"
	u.data["rendered"] = actual
	if actual:
		for view: String in views:
			await _render(view)
	vp.queue_free()
	await process_frame
	u.finish(MARKER)


func _hardware() -> void:
	var centre: Node3D = stage.spanner.get_node("WorkTip")
	var heel: Node3D = stage.spanner.get_node("Bearing")
	var toe: Node3D = stage.spanner.get_node("Toe")
	var wheel: MeshInstance3D = stage.wheel
	var stop: MeshInstance3D = stage.stop
	var jaw: MeshInstance3D = stage.spanner.get_node("Forging")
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
	u.check(drift < 0.000001, "locked train and cylinder stay still")
	u.check(short > 3.0 and is_finite(short), "never grabs the tool")
	u.check(low >= 0.0 and last.tip_gap_mm < 3.0, "real rim contact")
	stage.sample(0.0)
	stage.sample(last.time_s)
	var back: Dictionary = stage.contact_snapshot()
	u.check(last.tip_m == back.tip_m and back.eye_m == last.eye_m, "repeatable seeks")


func _render(view: String) -> void:
	var clay := view == "clay" or view == "front" or view == "side"
	var residue := view != "no_fx"
	var fill := view != "no_rim"
	stage.review_mode(view, clay, residue, fill)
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
