extends MeshInstance3D
## FX-03 pooled laser-axe swing fan: world-space flat sector that sweeps once and fades.

var _t: float = -1.0
var _sweep_time: float = 0.2


func _ready() -> void:
	top_level = true
	visible = false
	set_process(false)


func play(xf: Transform3D, radius: float, degrees: float, sweep_time: float, side: float) -> void:
	global_transform = xf
	_sweep_time = maxf(sweep_time, 0.02)
	var m := material_override as ShaderMaterial
	m.set_shader_parameter(&"outer_radius", radius)
	m.set_shader_parameter(&"arc_degrees", degrees)
	m.set_shader_parameter(&"direction", side)
	m.set_shader_parameter(&"sweep", 0.0)
	_t = 0.0
	visible = true
	set_process(true)


func stop() -> void:
	_t = -1.0
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	_t += delta
	var m := material_override as ShaderMaterial
	if m == null:
		stop()
		return
	# Headless / dummy renderers do not provide shader uniforms; degrade to the default tail.
	var tail_raw: Variant = m.get_shader_parameter(&"tail")
	var tail: float = float(tail_raw) if tail_raw != null else 0.35
	var sweep := _t / _sweep_time
	m.set_shader_parameter(&"sweep", sweep)
	if sweep > 1.0 + tail + 0.1:
		stop()
