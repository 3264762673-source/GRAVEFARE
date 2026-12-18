extends SceneTree
## Compile the shared shader in isolation. A rendered run also reads a
## full-width sample row above and below the inset slot at each position.

const Util = preload("res://tests/doom/check_util.gd")
var _u: RefCounted


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/alloy/masks")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	var chart: ColorRect = load("res://tests/seven/alloy_masks.tscn").instantiate()
	root.add_child(chart)
	var sample: ShaderMaterial = chart.material as ShaderMaterial
	var controls: Array[StringName] = []
	for item: Dictionary in sample.shader.get_shader_uniform_list():
		controls.append(item.name)
	_u.check(controls.has(&"progress"), "progress parameter compiled")
	_u.check(controls.has(&"strength"), "wear parameter compiled")
	_u.check(controls.size() == 2, "the include adds no shared uniforms")
	var draw: bool = DisplayServer.get_name() != "headless"
	_u.data["rendered"] = draw
	if draw:
		await process_frame
		for q: float in [-0.1, 0.0, 0.18, 0.5, 0.82, 1.0, 1.1]:
			await _read_ramp(sample, q, 1.0)
		await _read_ramp(sample, 0.5, 0.0)
		await _read_ramp(sample, 0.5, 0.6)
	chart.queue_free()
	await process_frame
	_u.finish("ALLOY_MASKS_RESULT")


func _read_ramp(sample: ShaderMaterial, q: float, wear: float) -> void:
	sample.set_shader_parameter(&"progress", q)
	sample.set_shader_parameter(&"strength", wear)
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	var width: int = frame.get_width()
	var upper: int = frame.get_height() / 4
	var extent: float = 0.0
	var drift: float = 0.0
	var spill: float = 0.0
	for i in width:
		var u: float = (i + 0.5) / float(width)
		var above: Color = frame.get_pixel(i, upper)
		var below: Color = frame.get_pixel(i, 3 * upper)
		var expected: float = smoothstep(0.32, 0.68, u * wear)
		var front: float = 1.0 - smoothstep(q - 0.02, q + 0.02, u)
		if q <= 0.0 or q >= 1.0:
			front = clampf(q, 0.0, 1.0)
		spill = maxf(spill, above.b)
		extent += below.b
		drift = maxf(drift, absf(above.r - expected))
		drift = maxf(drift, maxf(absf(above.g - front), absf(below.b - front)))
	var label: String = "fill_%.2f_wear_%.2f" % [q, wear]
	var area: float = extent / float(width)
	_u.data[label] = { "area": area, "drift": drift, "spill": spill }
	_u.check(spill < 0.005, "slot isolation " + label)
	_u.check(drift < 0.02, "linear masks " + label)
	_u.check(absf(area - clampf(q, 0.0, 1.0)) < 0.003, "visible fill " + label)
	if q == 0.5 and wear == 1.0:
		frame.save_png(_u.out_dir.path_join("masks.png"))
