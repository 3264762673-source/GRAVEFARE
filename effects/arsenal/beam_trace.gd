extends Node3D
## Pooled tracer / beam: a stretched box between two points that fades. Presentation only.

@onready var _outer: MeshInstance3D = $Outer
@onready var _core: MeshInstance3D = $Core

var _t: float = -1.0
var _duration: float = 0.12
var _width: float = 0.05
var _local_frame: int = -1
var _prior_scale: float = 1.0
var _settings: Node


func _ready() -> void:
	top_level = true
	stop()


## `from`/`to` world points; `width` metres; colours tint the glow and the white-hot core.
func play(from: Vector3, to: Vector3, width: float, color_edge: Color, color_core: Color,
		duration: float, field_amount: float = -1.0) -> void:
	if is_zero_approx(field_amount):
		stop()
		return
	var delta := to - from
	var length := delta.length()
	if length < 0.05:
		return
	var up := Vector3.UP if absf(delta.normalized().y) < 0.95 else Vector3.RIGHT
	global_transform = Transform3D(Basis.looking_at(delta.normalized(), up), from + delta * 0.5)
	var local_glint: bool = field_amount > 0.0
	_local_frame = Engine.get_process_frames() if local_glint else -1
	if local_glint:
		_prior_scale = Engine.time_scale
		if _settings == null:
			var game: Node = find_parent("GameRoot")
			if game != null:
				_settings = game.get_node_or_null(^"GameSettings")
				if _settings != null:
					_settings.changed.connect(_changed)
	_width = minf(width, 0.022) if local_glint else width
	_duration = 0.105 if local_glint else maxf(duration, 0.02)
	_core.visible = not local_glint
	var outer_mat := _outer.material_override as ShaderMaterial
	outer_mat.set_shader_parameter(&"field_strength", field_amount)
	if local_glint:
		outer_mat.set_shader_parameter(&"alpha", 0.9)
	outer_mat.set_shader_parameter(&"color_edge", color_edge)
	outer_mat.set_shader_parameter(&"color_core", color_core)
	outer_mat.set_shader_parameter(&"ripples", maxf(length * 1.4, 6.0))
	var core_mat := _core.material_override as ShaderMaterial
	core_mat.set_shader_parameter(&"color_edge", color_core)
	core_mat.set_shader_parameter(&"color_core", Color.WHITE)
	_outer.scale = Vector3(_width, _width, length)
	_core.scale = Vector3(width * 0.34, width * 0.34, length)
	_t = 0.0
	visible = true
	set_process(true)


func stop() -> void:
	_local_frame = -1
	_t = -1.0
	visible = false
	set_process(false)


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	if _local_frame >= 0:
		if _settings != null and _settings.flash_strength <= 0.0:
			stop()
			return
		if _local_frame != Engine.get_process_frames():
			_t += delta / maxf(_prior_scale, 0.001)
		_prior_scale = Engine.time_scale
	else:
		_t += delta / maxf(Engine.time_scale, 0.05)
	var k := clampf(_t / _duration, 0.0, 1.0)
	var fade := 1.0 - k * k
	var squeeze := lerpf(1.0, 0.25, k)
	var outer_mat := _outer.material_override as ShaderMaterial
	var core_mat := _core.material_override as ShaderMaterial
	outer_mat.set_shader_parameter(&"alpha", 0.9 * fade)
	outer_mat.set_shader_parameter(&"scroll", _t * 14.0)
	core_mat.set_shader_parameter(&"alpha", fade)
	_outer.scale.x = _width * squeeze
	_outer.scale.y = _width * squeeze
	_core.scale.x = _width * 0.34 * squeeze
	_core.scale.y = _width * 0.34 * squeeze
	if k >= 1.0:
		stop()


func _changed(key: StringName) -> void:
	if _local_frame < 0 or key != &"flash_strength":
		return
	if _settings.flash_strength <= 0.0:
		stop()
		return
	var surface: ShaderMaterial = _outer.material_override
	var previous: float = surface.get_shader_parameter(&"field_strength")
	surface.set_shader_parameter(&"field_strength", minf(previous, _settings.flash_strength))


func _notification(what: int) -> void:
	if _local_frame >= 0 and what in [
		NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
	]:
		stop()
