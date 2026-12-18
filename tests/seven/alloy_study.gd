extends SceneTree
## Same camera, light and exposure across the standard and coated casting.
## Pass cost after -- in a separate real-time run to avoid capture stalls.

const Util = preload("res://tests/doom/check_util.gd")
const SAMPLE_COUNT: int = 240
const CARD_NAMES: Array[StringName] = [&"Dark", &"Grey", &"Metal", &"White"]

var _u: RefCounted
var _stage: Node3D
var _camera: Camera3D
var _casting: MeshInstance3D
var _standard: MeshInstance3D
var _finish: ShaderMaterial
var _key: DirectionalLight3D
var _cards: Node3D
var _captures: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/alloy/study")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	_stage = load("res://tests/seven/alloy_study.tscn").instantiate()
	root.add_child(_stage)
	_camera = _stage.get_node("Eye")
	_key = _stage.get_node("Key")
	_cards = _stage.get_node("Cards")
	_casting = _stage.get_node("Cast")
	_standard = _stage.get_node("Reference")
	_finish = _casting.material_override as ShaderMaterial
	_validate()
	var draw: bool = DisplayServer.get_name() != "headless"
	_u.data["rendered"] = draw
	_u.data["size"] = [root.size.x, root.size.y]
	_u.data["msaa"] = root.msaa_3d
	_u.data["rendering_method"] = RenderingServer.get_current_rendering_method()
	_u.data["device"] = RenderingServer.get_video_adapter_name()
	if draw and _u.failures.is_empty():
		await process_frame
		if OS.get_cmdline_user_args().has("cost"):
			await _compare()
		else:
			await _inspect()
	_stage.queue_free()
	await process_frame
	_u.finish("ALLOY_STUDY_RESULT")


func _validate() -> void:
	var env: Environment = _stage.get_node("Exposure").environment
	_u.check(not env.glow_enabled and not env.fog_enabled, "neutral comparison")
	_u.check(is_equal_approx(env.tonemap_exposure, 1.0), "fixed exposure")
	_u.check(_standard.mesh == _casting.mesh, "geometry unchanged")
	_u.check(_finish.shader.get_shader_uniform_list().size() >= 10, "coating compiled")
	var arrays: Array = _casting.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var flags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var marks: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var parts: Array[int] = [0, 0, 0, 0]
	var bare: int = 0
	var turned: int = 0
	var flipped: int = 0
	var degenerate: int = 0
	for i in vertices.size():
		var part: int = roundi(flags[i].x)
		parts[part] += 1
		if part == 0 and marks[i].r * marks[i].g > 0.68:
			bare += 1
		if absf(normals[i].z) > 0.16 and absf(normals[i].z) < 0.90:
			turned += 1
	for i in range(0, indices.size(), 3):
		var a: int = indices[i]
		var b: int = indices[i + 1]
		var c: int = indices[i + 2]
		var cross: Vector3 = (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a])
		if cross.length_squared() < 0.00000000000001:
			degenerate += 1
		elif cross.dot(normals[a] + normals[b] + normals[c]) <= 0.0:
			flipped += 1
	_u.data["mesh"] = {
		"surfaces": _casting.mesh.get_surface_count(),
		"triangles": indices.size() / 3,
		"materials": parts,
		"turned": turned,
		"bare": bare,
		"flipped": flipped,
		"degenerate": degenerate,
	}
	_u.check(_casting.mesh.get_surface_count() == 1, "one opaque surface")
	_u.check(indices.size() <= 27000 and indices.size() > 0, "triangle limit")
	_u.check(turned > 200 and bare >= 12 and bare < parts[0] / 2, "interrupted rolled edge")
	_u.check(parts.min() > 0, "four distinct surface classes")
	_u.check(flipped == 0 and degenerate == 0, "valid face winding")
	for name in CARD_NAMES:
		var node: MeshInstance3D = _cards.get_node(NodePath(name))
		var p: Vector3 = node.global_position
		_u.check(absf(p.z + (p.x - 18.0) * 0.52 - 40.06) < 0.001, "same light band " + name)


func _inspect() -> void:
	_casting.hide()
	_standard.show()
	_key.light_energy = 0.81
	await _capture("native")
	_standard.hide()
	_casting.show()
	_finish.set_shader_parameter(&"alloy_region", 0)
	await _capture("coating")
	_casting.hide()
	_cards.show()
	_key.light_energy = 0.0
	await _capture("cards")
	for name in CARD_NAMES:
		var card: ShaderMaterial = _cards.get_node(NodePath(name)).material_override
		card.set_shader_parameter(&"relay_window", false)
	await _capture("cards_shadow")
	_cards.hide()
	_casting.show()
	_finish.set_shader_parameter(&"alloy_region", 1)
	await _capture("split")
	_finish.set_shader_parameter(&"relay_window", false)
	await _capture("shadow")
	_finish.set_shader_parameter(&"relay_window", true)
	_finish.set_shader_parameter(&"alloy_gray", true)
	await _capture("same_grey")
	_finish.set_shader_parameter(&"alloy_gray", false)
	_finish.set_shader_parameter(&"finish_detail", 1.0)
	await _capture("grain")
	var masks: Dictionary = {
		1: "wear",
		4: "metal",
		5: "rough",
		6: "edge",
		7: "rub",
		8: "band",
		9: "occlusion",
	}
	for id: int in masks:
		_finish.set_shader_parameter(&"alloy_preview", id)
		await _capture(masks[id])
	_finish.set_shader_parameter(&"alloy_preview", 0)
	var pivot: Vector3 = _casting.global_position
	var arm: Vector3 = _camera.global_position - pivot
	for yaw: int in [-32, -16, 0, 16, 32]:
		_camera.global_position = pivot + arm.rotated(Vector3.UP, deg_to_rad(float(yaw)))
		_camera.look_at(pivot)
		await _capture("yaw_%d" % yaw)
		_finish.set_shader_parameter(&"alloy_preview", 1)
		await _capture("wear_%d" % yaw)
		_finish.set_shader_parameter(&"alloy_preview", 0)
	_u.data["captures"] = _captures
	_u.check(_captures.size() == 25, "all controls sampled")


func _capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	var file: String = _u.out_dir.path_join(label + ".png")
	_u.check(frame.save_png(file) == OK, "capture " + label)
	var scale: Vector2 = Vector2(frame.get_size()) / root.get_visible_rect().size
	var points: Dictionary = {}
	if _cards.visible:
		for name in CARD_NAMES:
			var card: Node3D = _cards.get_node(NodePath(name))
			var at: Vector2 = _camera.unproject_position(card.global_position) * scale
			var top: Vector2 = _camera.unproject_position(card.global_position + Vector3.UP * 0.39)
			points[String(name)] = [at.x, at.y, at.y - top.y * scale.y]
	else:
		for x in [-0.76, 0.0, 0.76]:
			var anchor: Vector3 = _casting.global_transform * Vector3(x, 0.0, 0.19)
			var projected: Vector2 = _camera.unproject_position(anchor) * scale
			points[str(x)] = [projected.x, projected.y]
	_captures[label] = points


func _compare() -> void:
	var view: RID = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var readings: Dictionary = {}
	_key.light_energy = 0.81
	for mode in ["native", "coated", "window", "native_repeat"]:
		var stock: bool = mode.begins_with("native")
		_standard.visible = stock
		_casting.visible = not stock
		_finish.set_shader_parameter(&"alloy_region", 1 if mode == "window" else 0)
		for warm in 18:
			await RenderingServer.frame_post_draw
		var wall: Array[float] = []
		var gpu: Array[float] = []
		var cpu: Array[float] = []
		var last: int = Time.get_ticks_usec()
		for sample in SAMPLE_COUNT:
			await RenderingServer.frame_post_draw
			var now: int = Time.get_ticks_usec()
			wall.append((now - last) * 0.001)
			last = now
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view))
		readings[mode] = {
			"wall_ms": _stats(wall),
			"cpu_ms": _stats(cpu),
			"gpu_ms": _stats(gpu) if gpu.max() > 0 else null,
			"calls": root.get_render_info(
					Viewport.RENDER_INFO_TYPE_VISIBLE,
					Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
			),
		}
		_u.check(wall.size() == SAMPLE_COUNT and wall.max() > 0.0, "timing " + mode)
	RenderingServer.viewport_set_measure_render_time(view, false)
	_u.data["timing"] = readings


func _stats(values: Array[float]) -> Dictionary:
	values.sort()
	var last: int = values.size() - 1
	return {
		"median": values[roundi(last * 0.5)],
		"p95": values[roundi(last * 0.95)],
		"p99": values[roundi(last * 0.99)],
		"max": values[last],
	}
