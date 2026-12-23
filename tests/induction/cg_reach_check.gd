extends SceneTree
## Exclusive editor check. Sample the existing Orders camera on the
## original timeline. A separate option opens the prop on a neutral bench.

const Util = preload("res://tests/doom/check_util.gd")
const MARKER := "CG_REACH_RESULT"
var u: RefCounted
var args: PackedStringArray
var film: Node
var battle: Node3D
var study: Node3D
var lens: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	args = OS.get_cmdline_user_args()
	if "fitting" in args:
		await _bench()
	u.finish(MARKER)


func _bench() -> void:
	var fitting: Node3D = load("res://game/induction/cg/reach/Transmit.tscn").instantiate()
	root.add_child(fitting)
	var cast: MeshInstance3D = fitting.get_node("Housing")
	var bounds: AABB = cast.transform * cast.mesh.get_aabb()
	var slide: MeshInstance3D = fitting.shoe
	var point: Vector3 = fitting.key.position + slide.position
	var dim: AABB = slide.mesh.get_aabb()
	u.check(absf(bounds.position.y) < 0.00001, "flat mounting datum")
	u.check(absf(point.y - 0.048) < 0.00001, "rest height")
	u.check(absf(dim.end.y) < 0.00001, "contact marker on cap")
	fitting.press(1.0)
	var travel: float = point.distance_to(fitting.key.global_position)
	var floor_gap: float = (slide.transform * dim).position.y - 0.0176
	u.check(is_equal_approx(travel, 0.011), "11 mm stroke")
	u.check(floor_gap >= 0.001, "lower seat clearance")
	u.check((cast.transform * cast.mesh.get_aabb()) == bounds, "fixed housing bounds")
	fitting.press(0.0)
	u.check(fitting.key.global_position.is_equal_approx(point), "spring reset")
	u.data["travel_mm"] = travel * 1000.0
	u.data["seat_gap_mm"] = floor_gap * 1000.0
	u.data["size_mm"] = [bounds.size.x * 1000, bounds.size.y * 1000, bounds.size.z * 1000]
	if DisplayServer.get_name() != "headless":
		await _turn(fitting)
	fitting.queue_free()
	await u.frames(3)


func _turn(fitting: Node3D) -> void:
	var fixture := Node3D.new()
	root.add_child(fixture)
	var eye := Camera3D.new()
	fixture.add_child(eye)
	eye.near = 0.004
	eye.far = 3.0
	eye.fov = 25.0
	eye.make_current()
	var sweep := DirectionalLight3D.new()
	fixture.add_child(sweep)
	sweep.light_color = Color(0.98, 0.95, 0.91)
	sweep.light_energy = 1.3
	var fill := DirectionalLight3D.new()
	fixture.add_child(fill)
	fill.light_color = Color(0.53, 0.69, 0.83)
	fill.light_energy = 0.82
	fill.rotation_degrees = Vector3(26.0, -137.0, 0.0)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.14, 0.149, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.61, 0.66, 0.76)
	env.ambient_light_energy = 0.59
	eye.environment = env
	var grey: bool = "grey" in args
	fitting.review_mode(grey)
	var label: String = "grey" if grey else "paint"
	var focus := Vector3(0, 0.022, 0)
	for shot: String in ["full", "back", "edge", "rest", "down"]:
		var at := Vector3(0.087, 0.248, 0.17)
		var target: Vector3 = focus
		if shot == "back":
			at = Vector3(-0.064, -0.24, -0.163)
		if shot == "edge":
			at = Vector3(0.235, 0.043, 0.187)
		if shot in ["rest", "down"]:
			at = Vector3(0.061, 0.146, 0.123)
			target = Vector3(0, 0.035, 0)
		sweep.rotation_degrees = Vector3(-56.0, -30.0, 0.0)
		if shot == "edge":
			sweep.rotation_degrees = Vector3(-8.0, -71.0, 0.0)
		if shot == "back":
			sweep.rotation_degrees = Vector3(45.0, 140.0, 0.0)
		fitting.press(1.0 if shot == "down" else 0.0)
		eye.look_at_from_position(at, target)
		await process_frame
		await u.screenshot(label + "_" + shot)
	fixture.queue_free()
