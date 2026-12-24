extends "res://tests/induction/cg_reel.gd"
## One uninterrupted event. Recording a range still plays every preceding draw.
## engine-cli check run ... --fps 30 -- view=track event=0 width=2560 format=raw

var storage: String


func _configure() -> bool:
	if not super._configure():
		return false
	storage = _arg("format", "raw")
	u.check(views == PackedStringArray(["track"]), "Use view=track")
	u.check(storage in ["raw", "png"], "Expected format=raw or png")
	u.check(_arg("frames", "").is_empty(), "Select a contiguous range with start and end")
	return u.failures.is_empty()


func _record_sources() -> void:
	super._record_sources()
	# Cover the set files, instanced actors, runtime-loaded scripts, and their
	# serialized dependencies. Use project-relative names only.
	var queue: Array[String] = ["res://tests/induction/cg_track.gd", "res://project.godot"]
	var sets: Array[Node] = [film, film.get_node("../RailSet") if event_id == 53 else game.level]
	for scene: Node in sets:
		for node: Node in [scene] + scene.find_children("*", "Node", true, false):
			if not node.scene_file_path.is_empty():
				queue.append(node.scene_file_path)
			var script: Script = node.get_script()
			if script != null and not script.resource_path.is_empty():
				queue.append(script.resource_path)
	for filename: String in source:
		queue.append("res://" + filename)
	var seen: Dictionary = {}
	var loads: RegEx = RegEx.create_from_string('(?:preload|load)\\("([^"]+)"\\)')
	while not queue.is_empty():
		var file: String = queue.pop_back()
		if seen.has(file) or not file.begins_with("res://") or file.contains("::"):
			continue
		seen[file] = true
		if not FileAccess.file_exists(file):
			continue
		source[file.trim_prefix("res://")] = FileAccess.get_sha256(file)
		if file.get_extension() in ["tscn", "tres", "res", "scn"]:
			for dependency: String in ResourceLoader.get_dependencies(file):
				queue.append(dependency.split("::")[-1])
		elif file.ends_with(".gd") and file.begins_with("res://game/"):
			for hit: RegExMatch in loads.search_all(FileAccess.get_file_as_string(file)):
				queue.append(hit.get_string(1))


func _exposure(row: Dictionary) -> void:
	var shutter: ColorRect = film.get_node("HudLayer/Film/Shutter")
	var c: Color = shutter.color
	row["shutter_rgba"] = [c.r, c.g, c.b, c.a]
	row["alpha"] = clampf(c.a, 0.0, 1.0)
	# These material parameters are sampled by the actual sets, independently
	# of the renderer's wall time. No coast material is visible after the run cut.
	if event_id == 53:
		var coach: Node3D = film.get_node("../RailSet")
		row["rain_s"] = coach._drops.get_shader_parameter(&"clock")
		for light_name: String in ["Key", "Rim"]:
			var light: Light3D = film.get_node("Stage/" + light_name)
			row[light_name + "_energy"] = light.light_energy
			if not light.is_visible_in_tree() or light.light_energy <= 0.0:
				u.check(false, "Inactive stage light " + light_name)
	elif film.elapsed < 59.72:
		var front: Node3D = film.get_node("RailDrama/Defence")
		row["foam_s"] = front._foam.get_shader_parameter(&"clock")
		row["mist_s"] = front._fog[0].get_shader_parameter(&"clock")


func _capture(view: String) -> void:
	var path: String = u.out_dir.path_join(view)
	u.check(DirAccess.make_dir_recursive_absolute(path) == OK, "Capture folder")
	gate.size = Vector2i(width, width * 9 / 16)
	var start: int = samples.front()
	var end: int = samples.back() + 1
	var rows: Array[Dictionary] = []
	var previous: Dictionary = {}
	var output: FileAccess
	var stride: int = gate.size.x * gate.size.y * 3
	if storage == "raw":
		output = FileAccess.open(path.path_join("plate.rgb"), FileAccess.WRITE)
		if output == null:
			u.check(false, "Cannot open raw plate")
			return
	var tick: int = Time.get_ticks_usec()
	var first_draw: int = 0
	var begun: int = 0
	# The offline set starts directly on the first process tick, without the
	# boot and title draws of the prologue. Prime it at t=0 before sampling.
	var warmup: int = 8 if event_id == 53 else 1
	for frame: int in range(-warmup, end):
		await process_frame
		var clock: float = maxf(0.0, (frame + 0.5) / FPS)
		if frame == start:
			begun = Time.get_ticks_usec()
		_sample(clock)
		_sync_camera(lens)
		gate.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var draw: int = Engine.get_frames_drawn()
		if frame < 0:
			first_draw = draw + 1
			continue
		if draw != first_draw + frame or absf(root.get_process_delta_time() - 1.0 / FPS) > 0.00001:
			u.check(
					false,
					"Frame %d draw %d expected %d, delta %.7f (use --fps 30)"
					% [frame, draw, first_draw + frame, root.get_process_delta_time()]
			)
			return
		if frame < start - 1:
			continue
		var picture: Image = gate.get_texture().get_image()
		if picture == null or picture.get_size() != gate.size or gate.scaling_3d_scale != 1.0:
			u.check(false, "Incorrect native viewport at frame %d" % frame)
			return
		picture.convert(Image.FORMAT_RGB8)
		var rgb: PackedByteArray = picture.get_data()
		var digest: HashingContext = HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(rgb)
		var row: Dictionary = _lens_data(copy)
		row.merge(
				{
					"frame": frame,
					"clock_s": clock,
					"draw": draw,
					"rgb_sha256": digest.finish().hex_encode(),
				}
		)
		_exposure(row)
		if frame == start - 1:
			previous = row
			continue
		if storage == "raw":
			row["byte_offset"] = output.get_position()
			output.store_buffer(rgb)
			if output.get_error() != OK or output.get_position() != (frame - start + 1) * stride:
				u.check(false, "Incomplete raw frame %d" % frame)
				return
		else:
			var name: String = "%06d.png" % frame
			if picture.save_png(path.path_join(name)) != OK:
				u.check(false, "Cannot write " + name)
				return
			row["file"] = name
		rows.append(row)
	if output != null:
		output.close()
	var elapsed: float = (Time.get_ticks_usec() - begun) * 0.000001
	u.data["record_s"] = elapsed
	u.data["preroll_s"] = (begun - tick) * 0.000001
	u.data["frames_s"] = rows.size() / elapsed
	var data: Dictionary = {
		"view": view,
		"event": event_id,
		"fps": 30,
		"width": gate.size.x,
		"height": gate.size.y,
		"storage": storage,
		"pixel_format": "rgb24",
		"scale_3d": gate.scaling_3d_scale,
		"msaa_3d": gate.msaa_3d,
		"engine": Engine.get_version_info().string,
		"renderer": RenderingServer.get_current_rendering_method(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"source_sha256": source,
		"seed": 122315,
		"preroll_frames": start,
		"warmup_draws": warmup,
		"first_draw": first_draw,
		"previous": previous,
		"samples": rows,
		"instants": [],
	}
	_save_json(path.path_join("capture.json"), data)
	u.check(rows.size() == samples.size(), "Complete " + view)
