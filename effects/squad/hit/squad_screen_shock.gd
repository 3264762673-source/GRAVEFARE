class_name SquadScreenShock
extends CanvasLayer
## Full-screen expanding shock ring (SQ-VFX2 boss collapse, board §2.3 "全屏冲击环").
## Below the HUD (layer 0); real-time clock so a hit-freeze does not stall it.

@export var duration: float = 0.6

var active: bool = false
var plays: int = 0
var _start_us: int = 0
var _mat: ShaderMaterial
var _rect: ColorRect


func _ready() -> void:
	_rect = get_node_or_null(^"Effect") as ColorRect
	if _rect != null:
		_mat = _rect.material as ShaderMaterial
		_rect.visible = false
	set_process(false)


## Start the ring at `screen_uv` (0..1 viewport coordinates) in `color`.
func play(screen_uv: Vector2, color: Color) -> void:
	if _rect == null or _mat == null:
		return
	var vp: Vector2 = _rect.get_viewport_rect().size
	_mat.set_shader_parameter(&"center", screen_uv)
	_mat.set_shader_parameter(&"color", color)
	_mat.set_shader_parameter(&"aspect", vp.x / maxf(vp.y, 1.0))
	_mat.set_shader_parameter(&"progress", 0.0)
	_rect.visible = true
	active = true
	plays += 1
	_start_us = Time.get_ticks_usec()
	set_process(true)


func reset() -> void:
	active = false
	if _rect != null:
		_rect.visible = false
	set_process(false)


func _process(_delta: float) -> void:
	var k: float = float(Time.get_ticks_usec() - _start_us) / 1.0e6 / maxf(duration, 0.05)
	if k >= 1.0:
		reset()
		return
	_mat.set_shader_parameter(&"progress", k)
