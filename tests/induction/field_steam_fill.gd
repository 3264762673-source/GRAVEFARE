extends SceneTree
## Count projected transparent layers, not elapsed time. The engine's generic
## debug material need not preserve displacement in a custom vertex stage.
## Isolate the steam surfaces, keep each original vertex shader and replace
## its fragment stage with calibrated constant additive output. Solid objects
## are excluded, so occlusion can only reduce the real-world cost.
## Run rendered at 844x390, --fixed-fps 60. Set save_fill=on for all 84 masks.

const Util = preload("res://tests/doom/check_util.gd")
const MASK: int = 1 << 18
const POSES: Dictionary = {
	"platform": [Vector3(20, 3.8, 46), Vector3(17, 4.2, 14)],
	"deck": [Vector3(22.5, 2.6, 30), Vector3(27, 2.7, 22)],
	"vent": [Vector3(20.5, 3.3, 34), Vector3(14.6, 1.15, 25)],
	"mouth": [Vector3(17, 1.7, 30.6), Vector3(16, 1.5, 24)],
	"along": [Vector3(14, 1.6, 27.5), Vector3(20, 1.6, 27.5)],
	"core": [Vector3(15.6, 3.1, 31), Vector3(18, 5.4, 15)],
	"nozzle": [Vector3(14, 2.5, 22), Vector3(13.4, 3.6, 18.8)],
}
const FRAGMENT: String = """
void fragment() {
	ALBEDO = vec3(1.);
	ALPHA = 8. / 255.;
}
"""

var u: RefCounted
var level: Node3D
var mission: Node
var lens: Camera3D
var veil: Node3D
var unit: float
var save_masks: bool


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/steam/fill")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "fill requires a renderer")
		u.finish("FIELD_STEAM_FILL_RESULT")
		return
	save_masks = OS.get_cmdline_user_args().has("save_fill=on")
	level = load("res://game/greyline/foundry/FieldFoundry.tscn").instantiate()
	root.add_child(level)
	mission = level.get_node("Mission")
	lens = level.get_node("Orders/Camera")
	veil = level.get_node("SteamVeil")
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	lens.environment = env
	lens.cull_mask = MASK
	lens.make_current()
	lens.fov = 48
	lens.look_at_from_position(POSES.platform[0], POSES.platform[1])
	veil.set_process(false)
	for i in 5:
		await process_frame
	await _calibrate()
	if unit < 1.0:
		level.free()
		u.finish("FIELD_STEAM_FILL_RESULT")
		return
	_isolate()
	u.data["unit"] = unit
	for pose: String in POSES:
		lens.look_at_from_position(POSES[pose][0], POSES[pose][1])
		var cooling: bool = pose in ["core", "nozzle"]
		mission.steam_on = not cooling
		mission.core_state = &"cooling" if cooling else &"hot"
		veil._release = 1.5 if cooling else -1.0
		var low: float = await _probe(pose, &"low", cooling)
		var high: float = await _probe(pose, &"high", cooling)
		u.check(low <= high + 0.005, "low tier cannot add layers " + pose)
	level.free()
	await process_frame
	u.finish("FIELD_STEAM_FILL_RESULT")


func _calibrate() -> void:
	# Measure a single additive draw under this renderer's colour path.
	var tile: MeshInstance3D = veil.get_node("Grates")
	var mesh: Mesh = tile.mesh
	var mat: Material = tile.material_override
	var meter: ShaderMaterial = ShaderMaterial.new()
	meter.shader = Shader.new()
	meter.shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;
void vertex() { POSITION = vec4(VERTEX.xy, 0., 1.); }
""" + FRAGMENT
	tile.mesh = QuadMesh.new()
	tile.position = Vector3(20.0, 3.8, 38.0)
	tile.material_override = meter
	tile.layers = MASK
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var center: Vector2i = image.get_size() / 2
	unit = roundf(image.get_pixelv(center).r * 255.0)
	u.check(unit >= 4.0 and unit < 25.0, "countable additive unit")
	u.check(is_zero_approx(image.get_pixel(0, 0).r), "isolated background")
	tile.layers = 1
	tile.mesh = mesh
	tile.position = Vector3.ZERO
	tile.material_override = mat


func _isolate() -> void:
	var clones: Dictionary[ShaderMaterial, ShaderMaterial] = {}
	for layer: MeshInstance3D in veil.get_children():
		if layer.name == &"Grates":
			continue
		layer.layers = MASK
		var source: ShaderMaterial = layer.material_override
		if not clones.has(source):
			var clone: ShaderMaterial = source.duplicate()
			var shader: Shader = Shader.new()
			var code: String = source.shader.code.split("void fragment")[0]
			code = code.replace("render_mode unshaded,", "render_mode unshaded, fog_disabled,")
			if not code.contains("blend_add"):
				code = code.replace("render_mode unshaded,", "render_mode unshaded, blend_add,")
			shader.code = code + FRAGMENT
			clone.shader = shader
			clones[source] = clone
		layer.material_override = clones[source]


func _probe(pose: String, tier: StringName, cooling: bool) -> float:
	veil._quality(tier, 1.0)
	var mean: float = 0.0
	var worst: float = 0.0
	var peak: float = 0.0
	var label: String = pose + "_" + String(tier)
	for tick in 6:
		veil._elapsed = 1.3 + tick * 0.22
		mission._core_t = 0.62 + tick * 0.22 if cooling else 0.0
		veil._process(0.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image()
		if save_masks:
			image.save_png(u.out_dir.path_join("%s_%d.png" % [label, tick]))
		var reading: Vector3 = _histogram(image)
		mean += reading.x / 6.0
		worst = maxf(worst, reading.y)
		peak = maxf(peak, reading.z)
	u.data[label] = { "mean": mean, "max_p99": worst, "peak": peak }
	u.check(mean > 0.08, "actual layer geometry " + label)
	u.check(worst <= 8.0 and peak < 14.0, "bounded transparent coverage " + label)
	return mean


func _histogram(image: Image) -> Vector3:
	image.convert(Image.FORMAT_RGB8)
	var pixels: PackedByteArray = image.get_data()
	var counts: PackedInt32Array = []
	counts.resize(256)
	for i in range(0, pixels.size(), 3):
		counts[pixels[i]] += 1
	var total: int = image.get_width() * image.get_height()
	var sum: int = 0
	var peak: int = 0
	var p99: int = 0
	var cumulative: int = 0
	for i in 256:
		if counts[i] == 0:
			continue
		peak = i
		sum += i * counts[i]
		if cumulative < total * 0.99:
			p99 = i
		cumulative += counts[i]
	return Vector3(float(sum) / total, p99, peak) / unit
