extends "res://tests/seven/day_masks.gd"
## Compare the two installed valve assemblies at a fixed eye, including
## their original moving handwheel, pressure reader and gauge needle.

const BENCH: String = "res://tmp/seven/day24/shadeStudies/"

var _hall: Node3D
var _casting: MeshInstance3D
var _earlier: Mesh
var _later: Mesh
var _triangles: int
var _reference: Shader


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	_images = OS.get_cmdline_user_args().has("images")
	if (
			DisplayServer.get_name() == "headless"
			or not out.is_absolute_path()
			or not OS.get_user_data_dir().begins_with(out.path_join("home") + "/")
			or (not _images and (Engine.max_fps != 0 or OS.get_cmdline_args().has("--write-movie")))
	):
		push_error("Use an isolated, rendered field profile. Time without capture or cap.")
		quit(2)
		return
	u = Util.new(self)
	_draw = true
	_viewport = root.get_viewport_rid()
	await u.enter_main(false)
	game = u.game_root()
	for tick: int in 1500:
		if not game.boot_loading():
			break
		await process_frame
	var tier: StringName = _arg("tier", "low")
	u.check(not game.boot_loading() and game.graphics.tier == tier, "requested tier")
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	var layers: int = root.canvas_cull_mask
	if not await _enter_field(2):
		u.finish("DAY_VALVES_RESULT")
		return
	_hall = level.get_node("PressureHall")
	_casting = _hall.get_node("Valves")
	if (
			not FileAccess.file_exists(BENCH + "Base.res")
			or not FileAccess.file_exists(BENCH + "base.gdshader")
	):
		push_error("Prepare the reference casting under " + BENCH)
		quit(2)
		return
	_reference = Shader.new()
	_reference.code = FileAccess.get_file_as_string(BENCH + "base.gdshader")
	_earlier = load(BENCH + "Base.res")
	_later = _casting.mesh
	u.check(_earlier.get_surface_count() == 1, "reference surface")
	u.check(_later.get_surface_count() == 1, "single surface")
	u.check(_later.get_aabb().is_equal_approx(_earlier.get_aabb()), "same bounds")
	(
			_triangles
	) = (_later.surface_get_array_index_len(0) - _earlier.surface_get_array_index_len(0)) / 3
	u.check(_triangles > 0 and _triangles <= 5700, "combined budget")
	if not _images:
		RenderingServer.viewport_set_measure_render_time(_viewport, true)
	for id: StringName in [&"high", &"low"]:
		await _views(id)
	RenderingServer.viewport_set_measure_render_time(_viewport, false)
	_lens.environment = null
	root.canvas_cull_mask = layers
	game.open_main_menu()
	await u.frames(6)
	u.data["pictures"] = _images
	u.data["stations"] = _pairs
	u.data["tier"] = tier
	u.data["scale"] = root.scaling_3d_scale
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["size"] = [root.size.x, root.size.y]
	u.data["samples"] = 0 if _images else SAMPLES
	u.data["extra"] = _triangles
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.check(_pairs.size() == 8, "four stations on each route")
	u.finish("DAY_VALVES_RESULT")


func _views(id: StringName) -> void:
	var machine: Node3D = mission.valves[id]
	var p: Vector3 = machine.global_position
	var side: String = "Upper" if id == &"high" else "Lower"
	var dial: Node3D = _hall.get_node(side + "Dial")
	var wheel: Node3D = _hall.get_node(side + "Wheel")
	await _teleport(p + Vector3(0, 0, 3.6), p + Vector3(0, 1.04, 0))
	await u.frames(12)
	await _compare(id + "_walk", dial, wheel)
	await _teleport(p + Vector3(-0.16, 0, 1.81), p + Vector3(0, 0.41, 0.40))
	await u.frames(10)
	await _compare(id + "_foot", dial, wheel)
	await _teleport(p + Vector3(0.97, 0, 1.32), dial.global_position)
	machine.set_state(0.46, true)
	await u.frames(10)
	var partial: Vector2 = _hall._last_pair
	u.check(is_equal_approx(partial.x if id == &"high" else partial.y, 0.46), "partial turn")
	u.check(is_equal_approx(dial.rotation.z, lerpf(PI * 1.22, PI * -0.22, 0.46)), "dial angle")
	await _compare(id + "_gauge", dial, wheel)
	machine.mark_open()
	await _teleport(p + Vector3(0, 0, 3.6), p + Vector3(0, 1.04, 0))
	await u.frames(12)
	var complete: Vector2 = _hall._last_pair
	u.check(is_equal_approx(complete.x if id == &"high" else complete.y, 1.0), "full turn")
	u.check(is_equal_approx(dial.rotation.z, PI * -0.22), "stop angle")
	await _compare(id + "_done", dial, wheel)


func _compare(label: String, dial: Node3D, wheel: Node3D) -> void:
	paused = true
	var lens: Transform3D = _lens.global_transform
	var hand: Transform3D = wheel.global_transform
	var needle: Transform3D = dial.global_transform
	var coat: ShaderMaterial = _casting.material_override
	u.check(coat == _hall._cast, "same shader material across the whole hall")
	var shader: Shader = coat.shader
	var parameters: Dictionary[StringName, Variant] = {}
	for info: Dictionary in shader.get_shader_uniform_list():
		var parameter: StringName = info.name
		parameters[parameter] = coat.get_shader_parameter(parameter)
	var progress: Vector2 = _hall._last_pair
	u.check(_casting.is_visible_in_tree(), label + " visible plant")
	var blocks: Array[Dictionary] = []
	for enabled: bool in [false, true, true, false]:
		_casting.mesh = _later if enabled else _earlier
		coat.shader = shader if enabled else _reference
		for key: StringName in parameters:
			coat.set_shader_parameter(key, parameters[key])
		u.check(coat.get_shader_parameter(&"opened") == progress, label + " registered")
		if _images:
			await _picture(label + ("_new" if enabled else "_old"))
			if enabled:
				break
		else:
			var data: Dictionary = await _batch(enabled)
			u.check(data.calls > 0 and data.wall_ms.median > 0, label + " measured")
			blocks.append(data)
	for b: Dictionary in blocks:
		u.check(b.calls == blocks[0].calls, label + " same draws")
		var delta_faces: int = _triangles if b.active else 0
		u.check(b.faces == blocks[0].faces + delta_faces, label + " triangles")
	_casting.mesh = _later
	coat.shader = shader
	for key: StringName in parameters:
		coat.set_shader_parameter(key, parameters[key])
	u.check(_lens.global_transform.is_equal_approx(lens), label + " eye fixed")
	u.check(wheel.global_transform.is_equal_approx(hand), label + " wheel fixed")
	u.check(dial.global_transform.is_equal_approx(needle), label + " needle fixed")
	u.check(_hall._last_pair == progress and _casting.material_override == coat, "same signal")
	_pairs[label] = {
		"eye": _xyz(lens.origin),
		"dial": _xyz(needle.origin),
		"progress": [progress.x, progress.y],
		"blocks": blocks,
	}
	paused = false
