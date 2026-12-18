extends SceneTree
## Render the real exterior cameras without Seven, so the complete walk
## and the cut against the sky can be inspected independently of the actor.

const Util = preload("res://tests/doom/check_util.gd")
const STORM: Array[StringName] = [&"call", &"promise", &"asking", &"window"]
const DAWN: Array[StringName] = [&"correction", &"terminus", &"returning", &"late"]
var u: RefCounted
var director: Node3D
var walk: Node3D
var camera: Camera3D
var signal_arm: Node3D
var sheave: Node3D
var surface: ShaderMaterial
var glow: ShaderMaterial


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "rendered check and CHECK_OUT required")
		u.finish("SEVEN_QUAY_RESULT")
		return
	var rig: Node3D = load("res://tests/seven/quay_rig.tscn").instantiate()
	root.add_child(rig)
	var cut: Node3D = rig.get_node("Orders")
	cut.set_process(false)
	cut.get_node("HudLayer").hide()
	cut.get_node("Stage").hide()
	camera = cut.get_node("Camera")
	camera.make_current()
	director = cut.get_node("RailDrama")
	walk = director.get_node("Quay/MaintenanceWalk")
	signal_arm = walk.get_node("Keeper/Semaphore")
	sheave = walk.get_node("Sheave")
	surface = walk.get_node("SolePlates").material_override
	glow = walk.get_node("Keeper/Glass").material_override
	_model_check()
	for key: StringName in STORM + DAWN:
		await _shot(key)
	director.frame(&"heat", 0.4, false, 0.0)
	u.check(not walk.is_visible_in_tree(), "walk hidden at the furnace")
	director.frame(&"call", 0.4, false, 0.0)
	director.reset()
	u.check(not walk.is_visible_in_tree(), "walk clears after a skip")
	rig.queue_free()
	await process_frame
	u.finish("SEVEN_QUAY_RESULT")


func _model_check() -> void:
	var count: int = 0
	var faces: int = 0
	for part: MeshInstance3D in walk.find_children("*", "MeshInstance3D", true, false):
		count += part.mesh.get_surface_count()
		u.check(
				part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
				"single pass " + part.name
		)
		if part.mesh is ArrayMesh:
			u.check(part.material_override == surface, "shared finish " + part.name)
			faces += part.mesh.surface_get_array_index_len(0) / 3
		else:
			faces += part.mesh.get_faces().size() / 3
	u.check(count <= 8 and faces > 0 and faces < 28000, "geometry budget")
	u.check(walk.find_children("*", "Viewport", true, false).is_empty(), "main camera only")
	var deck: AABB = walk.get_node("SolePlates").get_aabb()
	u.check(
			deck.has_point(Vector3(0.0, 0.0, -1.0)) and deck.has_point(Vector3.BACK),
			"deck under both marks"
	)
	u.data["surfaces"] = count
	u.data["triangles"] = faces


func _pose() -> Array:
	return [
		signal_arm.transform,
		sheave.transform,
		surface.get_shader_parameter(&"seconds"),
		surface.get_shader_parameter(&"reply"),
		glow.get_shader_parameter(&"brightness"),
	]


func _shot(key: StringName) -> void:
	director.frame(key, 0.48, false, 0.0)
	u.check(walk.is_visible_in_tree(), "exterior visible " + key)
	var finish: float = surface.get_shader_parameter(&"morning")
	u.check(finish == (1.0 if key in DAWN else 0.0), "correct finish " + key)
	var point: Vector2 = (
			camera.unproject_position(signal_arm.global_position)
			/ root.get_visible_rect().size
	)
	u.check(
			point.x > 0.05 and point.x < 0.47 and point.y > 0.19 and point.y < 0.65,
			"signal framing " + key
	)
	var mark: Array = _pose()
	await process_frame
	await RenderingServer.frame_post_draw
	var picture: Image = root.get_texture().get_image()
	picture.save_jpg(u.out_dir.path_join(String(key) + ".jpg"), 0.94)
	walk.hide()
	await RenderingServer.frame_post_draw
	var empty: Image = root.get_texture().get_image()
	walk.show()
	var changed: float = _visible_area(picture, empty)
	u.data[key] = changed
	u.check(changed > 0.036, "steelwork visible " + key)
	u.check(_pose() == mark, "paused " + key)
	director.frame(key, 0.84, false, 0.0)
	var moved: Array = _pose()
	u.check(
			mark[0] != moved[0] and mark[1] != moved[1] and mark[2] != moved[2],
			"mechanical motion " + key
	)
	director.frame(key, 0.48, false, 0.0)
	u.check(_pose() == mark, "seek reproduces arm, wheel, light and rain " + key)


func _visible_area(picture: Image, empty: Image) -> float:
	var hits: int = 0
	var n: int = 0
	for y: int in range(0, picture.get_height(), 5):
		for x: int in range(0, picture.get_width(), 5):
			var diff: Color = picture.get_pixel(x, y) - empty.get_pixel(x, y)
			if absf(diff.r) + absf(diff.g) + absf(diff.b) > 0.13:
				hits += 1
			n += 1
	return float(hits) / float(n)
