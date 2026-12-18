extends SceneTree
## Isolate the primary burst. Compare coverage against a blank frame at a
## fixed cadence. The real shared camera response is checked in a second test.
const Util = preload("res://tests/doom/check_util.gd")
const PROBE: String = "res://tests/induction/field_blast_lab.tscn"
const FRAMES: Array[int] = [2, 6, 12, 21, 36, 49]
var u: Object
var _lab: Node3D
var _empty: Image
var _near: bool
var _readings: Array[Dictionary] = []
var _lens: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	_lab = load(PROBE).instantiate()
	root.add_child(_lab)
	_lens = _lab.get_node("Camera")
	var jet: Node3D = _lab.get_node("Pressure")
	var mat: ShaderMaterial = jet.get_node("Sheet").material_override
	var uniforms: Array = mat.shader.get_shader_uniform_list()
	var names: Array[String] = []
	for row: Dictionary in uniforms:
		names.append(String(row.name))
	for entry: String in ["burst", "salts", "copper", "convection"]:
		u.check(names.has(entry), "compiled uniform " + entry)
	u.check(mat.get_shader_parameter(&"convection") != null, "turbulence source")
	for tier: String in ["low", "medium", "high"]:
		jet.quality(StringName(tier))
		jet.play(Vector3.ZERO, 3.5, 1.1, 0.34, 4559)
		u.check(jet.is_active() and jet.visible, "active burst")
		u.check(jet.get_node("Pulse").visible == (tier != "low"), "tier light")
		jet.set_speed(0.0)
		jet._process(0.1)
		u.check(jet._age == 0.0, "hold freezes visual clock")
		jet.set_speed(1.0)
		jet._process(0.19)
		u.check(not jet.get_node("Pulse").visible, "no lingering light")
		jet._process(0.6)
		u.check(not jet.visible and not jet.is_processing(), "slot retires")
	if DisplayServer.get_name() == "headless":
		u.finish("FIELD_BLAST_LOGIC_RESULT")
		return
	await process_frame
	u.check(is_equal_approx(root.get_process_delta_time(), 1.0 / 60.0), "run at 60 Hz fixed")
	for distance: float in [1.87, 5.0]:
		_near = distance < 2.0
		_lens.position.z = distance
		_lens.look_at(Vector3.ZERO)
		await u.frames(4)
		await RenderingServer.frame_post_draw
		_empty = root.get_texture().get_image()
		for tier: String in ["classic", "low", "medium", "high"]:
			await _measure(tier)
	await _cross()
	if OS.get_cmdline_user_args().has("angles"):
		await _angles()
	u.data["sample_size"] = str(_empty.get_size())
	u.data["samples"] = _readings
	u.finish("FIELD_BLAST_LAB_RESULT")


func _measure(tier: String) -> void:
	var baseline: bool = tier == "classic"
	var jet: Node3D = _lab.get_node("Legacy" if baseline else "Pressure")
	if not baseline:
		jet.quality(StringName(tier))
	jet.play(Vector3.ZERO, 3.5, 1.1, 0.34, 4559)
	jet.set_process(false)
	var frame: int = 0
	var prefix: String = ("near" if _near else "far") + "_" + tier
	for to: int in FRAMES:
		while frame < to:
			jet._process(1.0 / 60.0)
			frame += 1
			await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		var name: String = "%s_%02d" % [prefix, frame]
		if not OS.get_cmdline_user_args().has("no_images"):
			image.save_png(u.out_dir.path_join(name + ".png"))
		var changed: Dictionary = _coverage(image)
		changed["name"] = name
		changed["calls"] = _calls()
		_readings.append(changed)
		if not baseline:
			u.check(changed.calls == int(frame < 49), "one active surface " + name)
			if frame in [2, 6]:
				u.check(changed.hit > 48, "readable burst " + name)
			if frame >= 6:
				u.check(changed.axis == 0, "clear sight line " + name)
			if frame >= 49:
				u.check(changed.hit == 0 and not jet.visible, "no residue " + name)
			if _near and frame >= 12:
				u.check(changed.area < 0.14, "sight clear for second attack " + name)
	jet.stop()
	await u.frames(3)


func _calls() -> int:
	return root.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	)


func _cross() -> void:
	# Eye-level release. Move directly through it and beyond the far cutoff.
	var jet: Node3D = _lab.get_node("Pressure")
	_lens.rotation = Vector3.ZERO
	_lens.position = Vector3.ZERO
	jet.quality(&"high")
	jet.play(Vector3.ZERO, 3.5, 1.1, 0.34, 1226)
	jet.set_process(false)
	jet._process(0.152)
	for distance: float in [1.0, 0.35, 0.04, -0.05, -0.8, 36.0]:
		_lens.position.z = distance
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		var name: String = "cross_%d" % int(round(distance * 100))
		var changed: Dictionary = _coverage(image)
		changed["name"] = name
		changed["calls"] = _calls()
		_readings.append(changed)
		u.check(changed.axis == 0 and changed.area < 0.14, "no wash at eye level " + name)
		if distance > 35.0:
			u.check(changed.hit == 0, "fades out of range")
		if not OS.get_cmdline_user_args().has("no_images"):
			image.save_png(u.out_dir.path_join(name + ".png"))
	jet.stop()


func _angles() -> void:
	# A broad sweep catches plumes that only obscure the view at one rotation.
	var jet: Node3D = _lab.get_node("Pressure")
	jet.quality(&"high")
	_lens.rotation = Vector3.ZERO
	for step: int in 12:
		for distance: float in [1.0, 1.3, 1.5, 1.8, 2.1, 2.5]:
			_lens.position = Vector3(0.0, 0.0, distance)
			for t: float in [0.10, 0.15, 0.2]:
				jet.play(Vector3.ZERO, 3.5, 1.1, 0.34, 1021 + step * 5481)
				jet.set_process(false)
				jet._process(t)
				await RenderingServer.frame_post_draw
				var name: String = "step_%d_%.2f_%.2f" % [step, distance, t]
				var changed: Dictionary = _coverage(root.get_texture().get_image())
				changed["name"] = name
				_readings.append(changed)
				u.check(changed.axis == 0 and changed.area < 0.14, "shield centre " + name)
	jet.stop()


func _coverage(image: Image) -> Dictionary:
	var dim: Vector2i = image.get_size()
	var total: int = 0
	var mask: int = 0
	var axis: int = 0
	var peak: int = 0
	var radius: float = dim.y * 0.09
	var middle: Vector2 = Vector2(dim) * 0.5 - Vector2(0.5, 0.5)
	for y: int in dim.y:
		for x: int in dim.x:
			var step_colour: Color = image.get_pixel(x, y) - _empty.get_pixel(x, y)
			var error: float = maxf(
					absf(step_colour.r),
					maxf(absf(step_colour.g), absf(step_colour.b))
			)
			if error < 0.035:
				continue
			total += 1
			if error > 0.55:
				peak += 1
			var d: float = middle.distance_to(Vector2(x, y))
			if d < radius:
				mask += 1
			if d <= dim.y * 0.022:
				axis += 1
	return {
		"hit": total,
		"area": float(total) / float(dim.x * dim.y),
		"inner": mask,
		"axis": axis,
		"bright": peak,
	}
