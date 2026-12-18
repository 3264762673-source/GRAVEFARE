class_name SquadDamageNumber
extends Label3D
## World-space damage number (SQ-FX-A): rises and fades. Critical / weak-point hits are yellow and
## larger. The value comes only from HitInfo.damage — this node never computes gameplay numbers.
## SQ-VFX2 styles (D-35 board §2.3): light = small white, heavy (weak point / heavy tier) = large
## white, crit (HitInfo meta `crit`) = large yellow with a 1.4 -> 1.0 bounce, kill = large yellow
## with a short upward pop.

signal expired(number: SquadDamageNumber)

enum Style { LIGHT, HEAVY, CRIT, KILL }

@export var normal_font_size: int = 48
@export var crit_font_size: int = 76
@export var normal_color: Color = Color(1.0, 1.0, 1.0)
@export var crit_color: Color = Color(1.0, 0.88, 0.18)
@export var outline_color: Color = Color(0.05, 0.02, 0.1, 0.95)
## Crit bounce: start scale and the seconds it takes to settle at 1.0.
@export var crit_pop_scale: float = 1.4
@export var crit_pop_time: float = 0.14
## Kill pop: extra metres of the quick upward jump in the first `kill_pop_time` seconds.
@export var kill_pop_height: float = 0.45
@export var kill_pop_time: float = 0.1

var style: int = Style.LIGHT
var _active: bool = false
var _life: float = 0.8
var _t: float = 0.0
var _rise: float = 1.3
var _from: Vector3 = Vector3.ZERO
var _to: Vector3 = Vector3.ZERO


func _ready() -> void:
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	outline_modulate = outline_color
	no_depth_test = true
	visible = false
	set_process(false)


func is_active() -> bool:
	return _active


## `offset` is a flat world offset (camera-right stair-step) so numbers from the same frame do not
## overlap. `crit` makes the number yellow and larger.
func play(text_in: String, value: float, pos: Vector3, offset: Vector3, crit: bool,
		rise: float, life: float, style_in: int = -1) -> void:
	style = style_in if style_in >= 0 else (Style.CRIT if crit else Style.LIGHT)
	var yellow: bool = style == Style.CRIT or style == Style.KILL
	text = text_in
	font_size = normal_font_size if style == Style.LIGHT else crit_font_size
	modulate = crit_color if yellow else normal_color
	_life = maxf(life, 0.2)
	_t = 0.0
	_rise = rise
	_from = pos + offset
	_to = _from + Vector3.UP * rise
	global_position = _from
	scale = Vector3.ONE * _scale_at(0.0)
	_active = true
	visible = true
	set_process(true)


## Scale at `t` seconds: crit / kill bounce from crit_pop_scale down to 1.0, then shrink to 0.85.
func _scale_at(t: float) -> float:
	var k: float = clampf(t / _life, 0.0, 1.0)
	var base: float = lerpf(1.0, 0.85, k)
	if style == Style.CRIT or style == Style.KILL:
		if t < crit_pop_time:
			# Overshoot settle: 1.4 -> ~0.95 -> 1.0 (back-out curve).
			var p: float = t / crit_pop_time
			return lerpf(crit_pop_scale, 1.0, p) - sin(p * PI) * 0.06
		return base
	return base


func kill() -> void:
	if _active:
		_active = false
		set_process(false)
		visible = false
		expired.emit(self)
	if is_inside_tree():
		queue_free()


func _process(delta: float) -> void:
	if not _active:
		return
	_t += delta
	var k: float = clampf(_t / _life, 0.0, 1.0)
	global_position = _from.lerp(_to, k)
	if style == Style.KILL:
		var pk: float = clampf(_t / kill_pop_time, 0.0, 1.0)
		global_position += Vector3.UP * kill_pop_height * (1.0 - (1.0 - pk) * (1.0 - pk))
	scale = Vector3.ONE * _scale_at(_t)
	var a: float = 1.0 if k < 0.55 else 1.0 - (k - 0.55) / 0.45
	modulate.a = clampf(a, 0.0, 1.0)
	if k >= 1.0:
		kill()
