extends SceneTree
## Render with --script, optionally against an exported --main-pack.
## Every shader is submitted alone, twice. Check engine stderr as well:
## driver compilation failures can fall through to a fallback draw.
## -- --all-layers additionally exercises each exported selector value.
## -- --chapter-plan draws every chapter with cold and revisited program sets.

const VIEW := "res://game/greyline/quality/SurfaceWarm.tscn"
var _paths: Array[String] = []
var _failed := 0
var _totals := {"spatial": 0, "canvas": 0, "sky": 0}
var _held: Array[ShaderMaterial] = []


func _initialize() -> void:
	_run.call_deferred()


func _catalog(folder: String) -> void:
	for name in ResourceLoader.list_directory(folder):
		if name.begins_with("."):
			continue
		var path := folder.path_join(name)
		if name.ends_with("/"):
			# Loose editor runs can see whole nested release copies in tmp/.
			if path in ["res://tmp/", "res://export/", "res://release/"]:
				continue
			_catalog(path)
		elif name.ends_with(".gdshader"):
			_paths.append(path)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("A rendering device is required")
		quit(2)
		return
	var stage := load(VIEW) as PackedScene
	if "--chapter-plan" in OS.get_cmdline_user_args():
		await _check_chapters(stage)
		return
	var selectors := RegEx.create_from_string(r"\bfield_layer\s*==\s*(\d+)")
	var all_layers := "--all-layers" in OS.get_cmdline_user_args()
	_catalog("res://")
	_paths.sort()
	print("WARM_INVENTORY ", _paths.size())
	for path in _paths:
		var shader := load(path) as Shader
		if shader == null:
			push_error("Missing shader " + path)
			_failed += 1
			continue
		var layers: Array[int] = [0]
		if all_layers:
			for match_info in selectors.search_all(shader.code):
				var selection := match_info.get_string(1).to_int()
				if selection not in layers:
					layers.append(selection)
			layers.sort()
		for layer in layers:
			var material := ShaderMaterial.new()
			material.shader = shader
			if layer > 0:
				material.set_shader_parameter(&"field_layer", layer)
			_held.append(material)
			var record := {"path": path, "layer": layer, "draws": [], "ms": []}
			for lap in 2:
				var sample: SubViewport = stage.instantiate()
				root.add_child(sample)
				var start := Time.get_ticks_usec()
				var submitted := await _submit(sample, material, record)
				record.ms.append(snappedf((Time.get_ticks_usec() - start) / 1000.0, 0.01))
				record.draws.append(submitted)
				sample.free()
				if submitted < (4 if shader.get_mode() == Shader.MODE_SPATIAL else 1):
					_failed += 1
			if layer == 0:
				_totals[record.kind] += 1
			print("WARM_ITEM ", JSON.stringify(record))
	print("WARM_RESULT ", JSON.stringify({"files": _paths.size(), "layers": _held.size(), "failures": _failed, "kinds": _totals}))
	_held.clear()
	await process_frame
	quit(0 if _failed == 0 and not _paths.is_empty() else 1)


func _check_chapters(stage: PackedScene) -> void:
	var plan := load("res://game/greyline/quality/field_shaders.gd") as Script
	var warm := load("res://game/greyline/quality/surface_warm.gd") as Script
	for chapter in range(1, 6):
		var needed := {}
		for group: String in plan.CHAPTERS:
			if str(chapter) in group:
				for path: String in plan.CHAPTERS[group]:
					needed[path] = 3 if path in plan.INSTANCED else 1
		warm._warmed.clear()
		for lap in 2:
			var view: SubViewport = stage.instantiate()
			root.add_child(view)
			view.begin_chapter(&"medium")
			view.collect_cached(chapter)
			await view.run(null)
			for path: String in needed:
				var bits := int(warm._warmed.get(path, 0))
				if (bits & int(needed[path])) != needed[path]:
					push_error("Missing submitted variant: " + path)
					_failed += 1
			if needed.is_empty() or view.pending != 0 or view._remaining() != 0:
				_failed += 1
			if (lap == 0 and (view.draws == 0 or view.canvas_draws == 0)) or (lap == 1 and view.variants != 0):
				_failed += 1
			print("CHAPTER_WARM ", chapter, " lap=", lap, " files=", needed.size(), " variants=", view.variants,
					" draws=", view.draws, " canvas=", view.canvas_draws, " sky=", view.sky_draws)
			view.free()
	print("CHAPTER_WARM_RESULT failures=", _failed)
	quit(0 if _failed == 0 else 1)


func _submit(view: SubViewport, material: ShaderMaterial, record: Dictionary) -> int:
	var mode := material.shader.get_mode()
	if mode == Shader.MODE_SPATIAL:
		record.kind = "spatial"
		# RD builds a half-resolution copy for screen readers. A 2x2
		# viewport leaves this copy without a second mip.
		if "hint_screen_texture" in material.shader.code:
			view.size = Vector2i(16, 16)
		view._include(material, false)
		view._include(material, true)
		await view.run(null)
		return view.draws
	view.size = Vector2i(16, 16)
	if mode == Shader.MODE_CANVAS_ITEM:
		record.kind = "canvas"
		view.place_canvas(material)
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
	elif mode == Shader.MODE_SKY:
		record.kind = "sky"
		await view.draw_sky(material)
	else:
		push_error("Unsupported shader mode " + str(mode))
		record.kind = "other"
		_totals.other = 0
		return 0
	if mode == Shader.MODE_CANVAS_ITEM:
		return view.get_render_info(Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	# The sky is a background pass, not a geometry draw. Check the actual
	# horizon against the zenith instead of accepting a blank clear.
	var photo := view.get_texture().get_image()
	if photo == null or photo.is_empty():
		return 0
	for y in photo.get_height():
		if not photo.get_pixel(8, y).is_equal_approx(photo.get_pixel(8, 0)):
			return 1
	return 0
