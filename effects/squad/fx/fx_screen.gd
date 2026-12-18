class_name SquadFxScreen
extends CanvasLayer
## Overclock screen border (SQ-FX-B, FX-SQ-05). Gold edge bands with a heartbeat pulse and a short
## start flash. CanvasLayer 0 so it sits above the 3D view and below the HUD (layer 1).

@export var flash_time: float = 0.25
@export var fade_in_time: float = 0.2
@export var fade_out_time: float = 0.45
@export var pulse_rate_hz: float = 1.7

var active: bool = false
var level: float = 0.0
var _t: float = 0.0
var _flash_t: float = 99.0
var _mat: ShaderMaterial


func _ready() -> void:
	var rect: ColorRect = get_node_or_null(^"Effect") as ColorRect
	if rect != null:
		_mat = rect.material as ShaderMaterial
		rect.visible = false


func start() -> void:
	active = true
	_flash_t = 0.0
	if _mat != null:
		_mat.set_shader_parameter(&"time_seed", randf() * 100.0)
	var rect: ColorRect = get_node_or_null(^"Effect") as ColorRect
	if rect != null:
		rect.visible = true


func stop() -> void:
	active = false


func reset() -> void:
	active = false
	level = 0.0
	_flash_t = 99.0
	var rect: ColorRect = get_node_or_null(^"Effect") as ColorRect
	if rect != null:
		rect.visible = false


func _process(delta: float) -> void:
	var rect: ColorRect = get_node_or_null(^"Effect") as ColorRect
	if rect == null or not rect.visible:
		return
	_t += delta
	var target: float = 1.0 if active else 0.0
	var rate: float = 1.0 / maxf(fade_in_time if active else fade_out_time, 0.02)
	level = move_toward(level, target, delta * rate)
	_flash_t += delta
	var flash: float = 1.0 if _flash_t < 0.04 else clampf(1.0 - (_flash_t - 0.04) / flash_time, 0.0, 1.0)
	flash = flash * flash * 0.7
	var pulse: float = pow(0.5 + 0.5 * sin(_t * TAU * pulse_rate_hz), 3.0)
	if _mat != null:
		_mat.set_shader_parameter(&"level", level)
		_mat.set_shader_parameter(&"flash", flash)
		_mat.set_shader_parameter(&"pulse", pulse)
	if not active and level <= 0.0 and flash <= 0.0:
		rect.visible = false
