extends "res://tests/induction/field_grade.gd"
## The field grade fixture already handles exposure, real valve states, the
## light budget and campaign return. Switch only the in-memory shaders for
## paired runs. Geometry, camera, environment and the paused clock stay put.

const SOURCE := "res://tmp/seven/light/base/"

var _baseline: Dictionary[Shader, Shader] = {}
var _live: Dictionary[ShaderMaterial, Shader] = {}


func _frame_at(place: String, suffix: String = "") -> void:
	await super._frame_at(place, suffix)
	if _chapter == 1 and place == "entry":
		var lamp: Node3D = _room.get_node("GlassHall/Lightwell")
		u.check(lamp.visible == (_tier != &"low"), "station shaft budget")
	elif _chapter == 2 and place == "entry" and suffix.is_empty():
		await super._frame_at("landing")
		await super._frame_at("deck")
		await super._frame_at("loft")


func _capture_materials() -> bool:
	_live.clear()
	var materials: Array[ShaderMaterial]
	if _chapter == 1:
		var station: Node3D = _room.get_node("GlassHall")
		materials.assign(
				[
					station.paving,
					station.masonry,
					station.service_lane,
					station.get_node("Roof").material_override,
					station.get_node("Lightwell").material_override,
				]
		)
	else:
		materials.assign([_hall._cast, _hall.cladding])
	for material: ShaderMaterial in materials:
		var shader: Shader = material.shader
		_live[material] = shader
		if not _baseline.has(shader):
			var path: String = SOURCE + shader.resource_path.get_file()
			if not FileAccess.file_exists(path):
				u.check(false, "Missing shader reference " + path)
				return false
			var old: Shader = Shader.new()
			old.code = FileAccess.get_file_as_string(path)
			_baseline[shader] = old
	return true


func _apply_version(earlier: bool) -> void:
	for material: ShaderMaterial in _live:
		var shader: Shader = _live[material]
		material.shader = _baseline[shader] if earlier else shader
	if _chapter == 2 and not earlier and not _hall._cheap:
		# The older wet plate has no animated reflection clock.
		_hall.cladding.set_shader_parameter(&"clock", _hall._clock)


func _compare(tag: String, row: Dictionary) -> void:
	if not _capture_materials():
		return
	var ticks: float = _hall._clock if _chapter == 2 else 0.0
	var environment: Dictionary = _snapshot()
	if _chapter == 2 and not _hall._cheap:
		var surface: float = _hall.cladding.get_shader_parameter(&"clock")
		u.check(is_equal_approx(ticks, surface), tag + " reflection in phase")
	_apply_version(true)
	await u.frames(4)
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var saved: Error = image.save_png(u.out_dir.path_join(tag + "_before.png"))
	u.check(saved == OK, tag + " stored reference")
	var grey: Array = _grey(image)
	var draws: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)
	var faces: int = root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME
	)
	row["before"] = {
		"exposure": _exposure(image),
		"mean": grey[0],
		"centre": grey[1],
		"calls": draws,
		"triangles": faces,
	}
	u.check(draws == row.calls, tag + " same number of draws")
	u.check(faces == row.triangles, tag + " same number of primitives")
	if tag in PAIR_VIEWS:
		row["pairs"] = await _measure_pairs()
	_apply_version(false)
	if _chapter == 2:
		u.check(is_equal_approx(ticks, _hall._clock), tag + " cooling paused")
	u.check(_snapshot() == environment, tag + " environment constant")
	_live.clear()


func _measure_pairs() -> Array[Dictionary]:
	var cap: int = Engine.max_fps
	Engine.max_fps = 0
	u.data["pair_max_fps"] = Engine.max_fps
	u.data["pair_vsync"] = DisplayServer.window_get_vsync_mode()
	var pairs: Array[Dictionary] = []
	for step: int in 6:
		var pair: Dictionary = {}
		for side: int in 2:
			var earlier: bool = (step + side) % 2 == 0
			_apply_version(earlier)
			pair["before" if earlier else "after"] = await _sample_window(24)
		pairs.append(pair)
	Engine.max_fps = cap
	return pairs
