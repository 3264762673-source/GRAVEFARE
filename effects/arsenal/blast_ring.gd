extends Node3D
## Pooled shockwave: a flat ring that expands and fades, plus a short flash light. Presentation only.

@onready var _ring: MeshInstance3D = $Ring
@onready var _dome: MeshInstance3D = $Dome
@onready var _light: OmniLight3D = $Light

var _t: float = -1.0
var _duration: float = 0.45
var _radius: float = 3.0
var _peak: float = 6.0


func _ready() -> void:
	top_level = true
	stop()


func play(pos: Vector3, radius: float, color: Color, duration: float, light_peak: float) -> void:
	global_position = pos
	_radius = maxf(radius, 0.5)
	_duration = maxf(duration, 0.1)
	_peak = light_peak
	(_ring.material_override as StandardMaterial3D).albedo_color = Color(color, 0.8)
	var dome_mat := _dome.material_override as ShaderMaterial
	dome_mat.set_shader_parameter(&"tint", color)
	dome_mat.set_shader_parameter(&"progress", 0.0)
	_light.light_color = color.lerp(Color.WHITE, 0.35)
	_light.omni_range = _radius * 2.2
	_t = 0.0
	visible = true
	set_process(true)


func stop() -> void:
	_t = -1.0
	visible = false
	if _light != null:
		_light.light_energy = 0.0
	set_process(false)


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	_t += delta / maxf(Engine.time_scale, 0.05)
	var k := clampf(_t / _duration, 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - k, 3.0)
	_ring.scale = Vector3(_radius * ease_out, 1.0, _radius * ease_out) * 1.1
	_dome.scale = Vector3.ONE * _radius * lerpf(0.2, 0.85, ease_out)
	(_ring.material_override as StandardMaterial3D).albedo_color.a = 0.8 * (1.0 - k)
	(_dome.material_override as ShaderMaterial).set_shader_parameter(&"progress", k)
	_light.light_energy = _peak * pow(1.0 - k, 2.0)
	if k >= 1.0:
		stop()
