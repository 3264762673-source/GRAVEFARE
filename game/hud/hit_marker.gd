extends Control
## Crosshair hit marker (design.md HUD v2): a short "×" for 0.12 s. Weak-point hits use the
## chapter accent; kills grow it 1.4x and flash once. Reads CombatEvents.hit_landed only for
## hits whose attacker is the local player; never writes gameplay state.

## Seconds the marker stays visible (design: 0.12 s; rendered checks may hold it longer).
@export var hit_time: float = 0.12

var _player: FpsPlayer
var _accent: Color = Color("#45e6fa")
var _left: float = 0.0
var _base_scale: float = 1.0
var _pop: float = 0.0
var _weak: bool = false
var _killed: bool = false
var _last_hit_seconds: float = -10.0
var _combo: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	CombatEvents.hit_landed.connect(_on_hit_landed)


func bind(new_player: FpsPlayer) -> void:
	_player = new_player


func set_accent(color: Color) -> void:
	_accent = color


func _accepts_hit(info: HitInfo) -> bool:
	return _player != null and info != null and info.attacker == _player and (
			info.damage > 0.0 or info.killed
	)


func _on_hit_landed(info: HitInfo) -> void:
	if not _accepts_hit(info):
		return
	var now := float(Time.get_ticks_msec()) / 1000.0
	if now - _last_hit_seconds < 0.09:
		_combo = mini(_combo + 1, 3)
	else:
		_combo = 0
	_last_hit_seconds = now
	_left = hit_time
	_weak = info.is_weakpoint
	_killed = info.killed
	_base_scale = maxf(_base_scale if _left > 0.0 and _killed else 1.0, 1.4 if _killed else 1.0)
	# Repeated hits in the same burst add a little energy but never stack up a huge marker.
	_pop = minf(1.0 + 0.18 * float(_combo), 1.35)
	queue_redraw()


## Retire the confirmed hit on a field cut. The aiming reticle is independent.
func dismiss() -> void:
	_left = 0.0
	_base_scale = 1.0
	_pop = 0.0
	_weak = false
	_killed = false
	_last_hit_seconds = -10.0
	_combo = 0
	queue_redraw()


func hit_visible() -> bool:
	return _left > 0.0


func marker_scale() -> float:
	return _base_scale


func marker_draw_scale() -> float:
	return _base_scale * (1.0 + 0.30 * _pop)


func marker_alpha() -> float:
	return clampf(_left / maxf(hit_time, 0.001), 0.0, 1.0)


func marker_is_weakpoint() -> bool:
	return _weak


func marker_color() -> Color:
	return _accent if _weak else Color(0.96, 0.97, 0.97, 1.0)


func _process(delta: float) -> void:
	if _left <= 0.0:
		return
	_left = maxf(0.0, _left - delta)
	_pop = maxf(0.0, _pop - delta * 14.0)
	queue_redraw()


func _draw() -> void:
	if _left <= 0.0:
		return
	var center := size * 0.5
	var alpha := marker_alpha()
	var color := marker_color()
	color.a = alpha
	var draw_scale := marker_draw_scale()
	var inner := 6.0 * draw_scale
	var outer := 15.0 * draw_scale
	var width := 2.6 * (1.2 if _killed else 1.0)
	for dir in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		var d := (dir as Vector2).normalized()
		draw_line(center + d * inner, center + d * outer, Color(0, 0, 0, alpha * 0.8), width + 2.0, true)
	for dir in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		var d := (dir as Vector2).normalized()
		draw_line(center + d * inner, center + d * outer, color, width, true)
	if _killed:
		draw_arc(center, outer + 6.0, 0.0, TAU, 24, Color(color, alpha * 0.45), 1.4, true)
