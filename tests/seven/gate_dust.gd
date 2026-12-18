extends SceneTree
## Render the inherited yard quad with its original and field materials at
## identical depths. One test particle uses the real colour ramp. This
## fixture leaves the live door, debris and combat events to yard_pilot.

const Util = preload("res://tests/doom/check_util.gd")
const SOURCE := "res://game/greyline/yard/FieldRailyard.tscn"
const MATERIAL := "res://effects/greyline_dust/GateDust.tres"
const SIZE := Vector2i(384, 216)
const CENTRE := SIZE / 2

var _u: RefCounted
var _stage: SubViewport
var _billboard: MultiMeshInstance3D
var _ramp: Gradient
var _readings: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/gate_dust")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	if DisplayServer.get_name() == "headless":
		_u.check(false, "rendered framebuffer required")
		_u.finish("GATE_DUST_RESULT")
		return
	var yard: PackedScene = load(SOURCE)
	var level: Node3D = yard.instantiate()
	var door: Node3D = level.get_node("YardDoor")
	var dust: CPUParticles3D = door.get_node("Dust")
	var chips: CPUParticles3D = door.get_node("Chips")
	_u.check(
			dust.amount == 26 and dust.one_shot and is_equal_approx(dust.lifetime, 1.8),
			"authored burst timing"
	)
	_u.check(
			chips.amount == 18 and chips.one_shot and chips.material_override == null,
			"untouched debris"
	)
	var material: ShaderMaterial = dust.material_override
	_u.check(material != null and material.resource_path == MATERIAL, "field material on dust only")
	if material == null:
		level.free()
		_u.finish("GATE_DUST_RESULT")
		return
	_u.check(material.get_shader_parameter(&"eddies") is Texture2D, "noise bound")
	_ramp = dust.color_ramp
	_stage = SubViewport.new()
	_stage.size = SIZE
	_stage.own_world_3d = true
	_stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_stage)
	var camera := Camera3D.new()
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color(0.025, 0.035, 0.045)
	camera.fov = 65.0
	_stage.add_child(camera)
	_billboard = MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = dust.mesh
	batch.instance_count = 1
	_billboard.multimesh = batch
	_stage.add_child(_billboard)
	level.free()
	var original: Dictionary = await _capture("source", 2.2, 0.444)
	_billboard.material_override = material
	var close: Dictionary = await _capture("close", 0.32, 0.444)
	var pass_by: Dictionary = await _capture("passing", 0.92, 0.444)
	var front: Dictionary = await _capture("front", 2.2, 0.444)
	var far: Dictionary = await _capture("far", 5.0, 0.444)
	var early: Dictionary = await _capture("early", 2.2, 0.02)
	var late: Dictionary = await _capture("late", 2.2, 0.85)
	var clear: Dictionary = await _capture("clear", 2.2, 1.0)
	_u.check(original.checker > 300, "detect the original two-pixel Bayer pattern")
	_u.check(
			front.checker * 40 < original.checker,
			"suppress at least 97.5 percent of original grid"
	)
	_u.check(close.pixels == 0 and clear.pixels == 0, "near-camera and expired particles clear")
	_u.check(
			pass_by.mass < front.mass and front.mass > far.mass and far.mass > 0,
			"approach fade and distance coverage"
	)
	_u.check(
			front.width <= ceilf(SIZE.y * 0.264) + 1 and front.width > 24,
			"bounded projected diameter"
	)
	_u.check(
			early.mass > front.mass and front.mass > late.mass and late.mass > 0,
			"colour ramp survives transparent pass"
	)
	_u.check(early.peak < 115 and front.peak > 6, "readable and no bright flash")
	_u.data["readings"] = _readings
	_stage.queue_free()
	await process_frame
	_u.finish("GATE_DUST_RESULT")


func _capture(tag: String, depth: float, age: float) -> Dictionary:
	var batch: MultiMesh = _billboard.multimesh
	batch.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3.FORWARD * depth))
	batch.set_instance_color(0, _ramp.sample(age))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = _stage.get_texture().get_image()
	if "eyes" in OS.get_cmdline_user_args():
		image.save_png(_u.out_dir.path_join(tag + ".png"))
	var reading: Dictionary = _measure(image)
	print("GATE_DUST ", tag, " ", JSON.stringify(reading))
	_readings[tag] = reading
	return reading


func _measure(image: Image) -> Dictionary:
	var base: float = image.get_pixel(3, 3).get_luminance()
	var pixels: int = 0
	var peak: int = 0
	var checker: int = 0
	var mass: int = 0
	var first: int = SIZE.x
	var last: int = -1
	for y in range(CENTRE.y - 55, CENTRE.y + 55):
		for x in range(CENTRE.x - 55, CENTRE.x + 55):
			var value := roundi((image.get_pixel(x, y).get_luminance() - base) * 255.0)
			if value < 2:
				continue
			pixels += 1
			first = mini(first, x)
			last = maxi(last, x)
			mass += value
			peak = maxi(peak, value)
			if value < 12:
				continue
			var east: float = image.get_pixel(x + 2, y).get_luminance()
			var south: float = image.get_pixel(x, y + 2).get_luminance()
			var diagonal: float = image.get_pixel(x + 2, y + 2).get_luminance()
			if east <= base + 0.01 and south <= base + 0.01 and diagonal > base + 0.04:
				checker += 1
	var width := maxi(0, last - first + 1)
	return { "pixels": pixels, "peak": peak, "checker": checker, "mass": mass, "width": width }
