extends SceneTree
## Static bench for close inspection. Arbitrary readings are confined to
## this unbound fixture. terminal_relay and terminal_valves use live values.

const Util = preload("res://tests/doom/check_util.gd")

var _u: Object
var _face: ShaderMaterial
var _areas: Dictionary[String, int] = {}
var _outer: float
var _inner: float


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/terminal/inspection")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	root.size = Vector2i(844, 390)
	var room: Node3D = load("res://tests/seven/terminal_inspection.tscn").instantiate()
	root.add_child(room)
	var reader: MeshInstance3D = room.get_node("Face")
	var back: MeshInstance3D = room.get_node("Other")
	_face = reader.material_override as ShaderMaterial
	_u.check(not reader.is_processing(), "unbound inspection leaves authored uniforms alone")
	_u.check(reader.mesh == back.mesh, "one mechanical casting")
	_u.check(reader.mesh.get_surface_count() == 1, "one opaque pass")
	_u.check(_face != back.material_override, "unique uniforms")
	_u.check(reader.find_children("*", "Light3D", true, false).is_empty(), "no onboard light")
	var uniforms: Array[StringName] = []
	for uniform: Dictionary in _face.shader.get_shader_uniform_list():
		uniforms.append(uniform.name)
	for parameter: StringName in [&"indicator", &"progress", &"convergence", &"alloy_preview"]:
		_u.check(uniforms.has(parameter), "compiled uniform %s" % parameter)
	_face.set_shader_parameter(&"progress", 0.32)
	_u.check(back.material_override.get_shader_parameter(&"progress") == 0.0, "separate readings")
	_face.set_shader_parameter(&"progress", 0.0)
	if DisplayServer.get_name() != "headless":
		await _sweep()
		_u.data["white_pixels"] = _areas
	_u.data["rendered"] = DisplayServer.get_name() != "headless"
	room.queue_free()
	await process_frame
	_u.finish("TERMINAL_INSPECT_RESULT")


func _sweep() -> void:
	await process_frame
	await _photo("01_standby")
	_face.set_shader_parameter(&"indicator", 1)
	_face.set_shader_parameter(&"convergence", 0.28)
	await _photo("02_outer")
	_face.set_shader_parameter(&"convergence", 0.68)
	await _photo("03_inner")
	_face.set_shader_parameter(&"indicator", 2)
	await _photo("04_latched")
	_face.set_shader_parameter(&"progress", 0.56)
	await _photo("05_running")
	for mode: int in [1, 2, 4, 5]:
		_face.set_shader_parameter(&"alloy_preview", mode)
		await _photo("06_mask_%d" % mode, true)
		_u.check(_areas["06_mask_%d" % mode] > 80, "visible mask %d" % mode)
	var full: int = _areas["06_mask_2"]
	_face.set_shader_parameter(&"alloy_preview", 3)
	for q: int in [0, 25, 50, 75, 100]:
		var label: String = "07_fill_%03d" % q
		var rate: float = q * 0.01
		_face.set_shader_parameter(&"progress", rate)
		await _photo(label, true)
		var actual: int = _areas[label]
		_u.check(absf(rate - float(actual) / maxf(1.0, full)) < 0.025, "UV fill %d" % q)
	_u.check(_areas["07_fill_000"] == 0, "dark endpoint")
	_u.check(_areas["07_fill_100"] == full, "full endpoint")


func _photo(label: String, count: bool = false) -> void:
	await RenderingServer.frame_post_draw
	var snap: Image = root.get_texture().get_image()
	_u.check(snap.save_png(_u.out_dir.path_join(label + ".png")) == OK, "saved " + label)
	if count:
		var total: int = 0
		for y: int in snap.get_height():
			for x: int in snap.get_width():
				total += int(snap.get_pixel(x, y).r > 0.5)
		_areas[label] = total
	else:
		_shape(snap, label)


func _shape(snap: Image, label: String) -> void:
	# Test the silhouettes with luminance alone, independent of hue and HUD.
	var middle: float = _gray(snap, Vector2(0, 0.067))
	var top: float = _gray(snap, Vector2(0, 0.383))
	var left: float = _gray(snap, Vector2(-0.55, 0.067))
	var right: float = _gray(snap, Vector2(0.55, 0.067))
	var sides: float = minf(left, right)
	var other: float = maxf(left, right)
	_u.data[label] = { "center": middle, "top": top, "left": left, "right": right }
	if label == "01_standby":
		_u.check(middle > maxf(top, other) + 0.20, "single groove")
	elif label in ["02_outer", "03_inner"]:
		_u.check(sides > maxf(top, middle) + 0.20, "paired vanes " + label)
		var outer: float = _gray(snap, Vector2(0.736, 0.21))
		var inner: float = _gray(snap, Vector2(0.438, 0.098))
		if label == "02_outer":
			_outer = outer
			_inner = inner
		else:
			_u.check(_outer > outer + 0.08 and _inner + 0.08 < inner, "light moves inward")
	else:
		_u.check(top > maxf(middle, other) + 0.20, "latched at the top " + label)


func _gray(snap: Image, local: Vector2) -> float:
	var lens: Camera3D = root.get_camera_3d()
	var screen: Vector2 = lens.unproject_position(Vector3(local.x, local.y, 0.122))
	var point := Vector2i(screen * Vector2(snap.get_size()) / root.get_visible_rect().size)
	var sum: float = 0.0
	for y: int in range(point.y - 2, point.y + 3):
		for x: int in range(point.x - 2, point.x + 3):
			sum += snap.get_pixel(x, y).get_luminance()
	return sum / 25.0
