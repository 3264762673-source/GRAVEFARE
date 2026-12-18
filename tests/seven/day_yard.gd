extends "res://tests/seven/alloy_budget.gd"
## Compare original and current mechanisms in the same paused field view.
## Capture pairs separately. A timing run never reads the colour buffer.

const REFERENCE: String = "res://tmp/seven/day24/yardOriginal/mesh/"
const YARD: String = "res://game/induction/yard/"
const STATIONS: Array[String] = [
	"RouteFlip",
	"StrandedTrunk",
	"MouthFuse",
	"LiftingHook",
	"PierDial",
	"PierImpeller",
]
var _pictures: bool
var _parts: Array[MeshInstance3D] = []
var _factory: Array[Mesh] = []
var _stock: Array[Mesh] = []
var _polished: Array[ShaderMaterial] = []
var _control: Array[ShaderMaterial] = []


func _run() -> void:
	_pictures = OS.get_cmdline_user_args().has("images")
	var args: PackedStringArray = OS.get_cmdline_args()
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			DisplayServer.get_name() == "headless"
			or (not _pictures and (args.has("--fixed-fps") or args.has("--write-movie")))
			or out.is_empty()
			or not out.is_absolute_path()
			or not OS.get_user_data_dir().begins_with(out.path_join("home") + "/")
	):
		push_error("Use a rendered isolated profile and a real clock for timing.")
		quit(2)
		return
	u = Util.new(self)
	_draw = true
	_viewport = root.get_viewport_rid()
	await u.enter_main(false)
	game = u.game_root()
	for i: int in 1500:
		if not game.boot_loading():
			break
		await process_frame
	var tier: StringName = _arg("tier", "low")
	u.check(not game.boot_loading() and game.graphics.tier == tier, "ready on requested tier")
	game.settings.camera_strength = 0.0
	game.settings.changed.emit(&"camera_strength")
	var canvas: int = root.canvas_cull_mask
	if await _enter_field(1):
		_bind_parts()
		if u.failures.is_empty():
			_check_well()
			if not _pictures:
				RenderingServer.viewport_set_measure_render_time(_viewport, true)
			for station: String in STATIONS:
				await _compare(station)
			RenderingServer.viewport_set_measure_render_time(_viewport, false)
		_lens.environment = null
		root.canvas_cull_mask = canvas
		game.open_main_menu()
		await u.frames(5)
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["size"] = [root.size.x, root.size.y]
	u.data["tier"] = tier
	u.data["scale"] = root.scaling_3d_scale
	u.data["pictures"] = _pictures
	u.data["stations"] = _budget
	u.data["samples"] = 0 if _pictures else SAMPLES
	u.data["warmup"] = WARM
	u.data["cap"] = Engine.max_fps
	u.data["vsync"] = DisplayServer.window_get_vsync_mode()
	u.check(_budget.size() == STATIONS.size(), "all field stations")
	u.finish("DAY_YARD_RESULT")


func _bind_parts() -> void:
	var old: Shader = Shader.new()
	old.code = FileAccess.get_file_as_string(REFERENCE + "yard.gdshader")
	u.check(not old.code.is_empty(), "frozen finish available")
	var yard: Node = level.get_node("ReactiveYard")
	var unique: Dictionary[String, int] = {}
	var current_total: int = 0
	var previous_total: int = 0
	for item: MeshInstance3D in yard.units:
		var source: ShaderMaterial = item.material_override
		if source.shader.resource_path != YARD + "yard.gdshader":
			continue
		var file: String = item.mesh.resource_path.get_file()
		var prior: Mesh = load(REFERENCE + file)
		u.check(prior != null and prior.get_surface_count() == 1, file + " original mesh")
		if prior == null:
			return
		u.check(item.mesh.get_surface_count() == 1, file + " one current surface")
		var control: ShaderMaterial = ShaderMaterial.new()
		control.shader = old
		_control.append(control)
		_polished.append(source)
		_parts.append(item)
		_factory.append(item.mesh)
		_stock.append(prior)
		var faces: int = item.mesh.surface_get_array_index_len(0) / 3
		unique[file] = faces
		current_total += faces
		previous_total += prior.surface_get_array_index_len(0) / 3
	u.check(_parts.size() == 25 and unique.size() == 12, "all solid mechanisms")
	u.data["unique"] = unique
	u.data["instances"] = [previous_total, current_total]


func _check_well() -> void:
	var rotor: MeshInstance3D = level.get_node("ReactiveYard/PierImpeller")
	var pipes: MeshInstance3D = level.get_node("GlassHall/Ironwork/Conduit")
	var to_pier: Transform3D = rotor.global_transform.affine_inverse() * pipes.global_transform
	var end: float = -INF
	var vertices: PackedVector3Array = pipes.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v: Vector3 in vertices:
		var local: Vector3 = to_pier * v
		var axis := Vector2(local.x, local.y - 1.68)
		if local.z < 0.6 and axis.length_squared() < 0.81:
			end = maxf(end, local.z)
	var samples: Array[float] = []
	for mesh: Mesh in [_stock[_parts.find(rotor)], rotor.mesh]:
		var arrays: Array = mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var part: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var rear: float = INF
		for i: int in points.size():
			if part[i].x > 0.5:
				rear = minf(rear, points[i].z)
		samples.append(rear)
	u.data["clearance"] = [end, samples[0], samples[1]]
	u.check(is_finite(end) and samples[0] < end, "reference reveals conduit overlap")
	u.check(is_finite(samples[1]) and samples[1] > end + 0.05, "rotor clears service pipes")


func _compare(label: String) -> void:
	var item: MeshInstance3D = level.get_node("ReactiveYard/" + label)
	var aim: Vector3 = item.global_position + Vector3.UP * item.sight_height
	var spacing: float = 1.78 if label == "StrandedTrunk" else 2.16
	var feet: Vector3 = item.global_position + item.global_basis.z * spacing
	if label == "RouteFlip":
		feet = Vector3(28.5, 0, 43.5)
	if label == "MouthFuse":
		feet = Vector3(25.0, 0, 39.46)
	await _teleport(feet, aim)
	await u.frames(14)
	paused = true
	var camera: Transform3D = _lens.global_transform
	for i: int in _parts.size():
		for key: StringName in [&"wear", &"kind", &"motion", &"force", &"reverse_signal"]:
			_control[i].set_shader_parameter(key, _polished[i].get_shader_parameter(key))
	var readings: Array[Dictionary] = []
	var passes: Array = [false, true] if _pictures else [false, true, true, false]
	for on: bool in passes:
		_select(on)
		if _pictures:
			for j: int in WARM:
				await RenderingServer.frame_post_draw
			var name: String = label + ("_new" if on else "_old")
			var frame: Image = root.get_texture().get_image()
			u.check(frame.save_png(u.out_dir.path_join(name + ".png")) == OK, name)
		else:
			var block: Dictionary = await _batch(on)
			u.check(block.wall_ms.median > 0.0 and block.calls > 0, label + " timed")
			readings.append(block)
		u.check(_lens.global_transform.is_equal_approx(camera), label + " fixed lens")
		u.check(item.mesh == (_factory if on else _stock)[_parts.find(item)], label + " surface")
	_select(true)
	if not _pictures:
		for block: Dictionary in readings:
			u.check(block.calls == readings[0].calls, label + " no additional draw")
		u.check(readings[1].faces > readings[0].faces, label + " bevels in viewport")
	_budget[label] = { "eye": _xyz(camera.origin), "blocks": readings }
	paused = false


func _select(on: bool) -> void:
	for i: int in _parts.size():
		_parts[i].mesh = _factory[i] if on else _stock[i]
		_parts[i].material_override = _polished[i] if on else _control[i]
