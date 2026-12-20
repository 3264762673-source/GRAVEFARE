extends Control
## Compact reload progress ring below the crosshair (design.md D-16: clear reload rhythm).
## Presentation only: the HUD hands in WeaponSystem.reloading/reload_left/_reload_total.

@export var radius: float = 14.0
@export var line_width: float = 2.2
@export var done_time: float = 0.22

## Use one timer for both displays. The field anchors this readout to
## the exact magazine line. Other modes keep their original sight ring.
var ammo_row: Control
var _active: bool = false
var _left: float = 0.0
var _total: float = 0.0
var _step_pulse: float = 0.0
var _done: float = 0.0
var _accent: Color = Color("#45e6fa")
var _motion_strength: float = 1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	visible = false


func set_accent(color: Color) -> void:
	_accent = color
	queue_redraw()


func set_state(active: bool, left: float, total: float, motion_strength: float = 1.0) -> void:
	_active = active
	_left = maxf(left, 0.0)
	_total = maxf(total, 0.0)
	_motion_strength = clampf(motion_strength, 0.0, 1.0)
	visible = _active or _done > 0.0 or _step_pulse > 0.0
	if _active:
		_done = 0.0
	queue_redraw()


func pulse_step() -> void:
	_step_pulse = 1.0
	visible = true
	queue_redraw()


func finish() -> void:
	_active = false
	_done = done_time
	_step_pulse = 1.0
	visible = true
	queue_redraw()


func cancel() -> void:
	_active = false
	_left = 0.0
	_total = 0.0
	_done = 0.0
	_step_pulse = 0.0
	visible = false
	queue_redraw()


func is_active() -> bool:
	return _active


func progress() -> float:
	if not _active or _total <= 0.001:
		return 0.0
	return clampf(1.0 - _left / _total, 0.0, 1.0)


func step_pulse() -> float:
	return _step_pulse


func _process(delta: float) -> void:
	var was_visible := visible
	_step_pulse = maxf(0.0, _step_pulse - delta * 4.5)
	_done = maxf(0.0, _done - delta)
	visible = _active or _done > 0.0 or _step_pulse > 0.0
	if visible or was_visible:
		queue_redraw()


func _draw() -> void:
	if not visible:
		return
	if is_instance_valid(ammo_row) and ammo_row.is_visible_in_tree():
		_draw_magazine_progress()
		return
	var center := size * 0.5
	var strength := maxf(_motion_strength, 0.0)
	var pulse := 1.0 + (0.16 * _step_pulse + 0.10 * (_done / maxf(done_time, 0.001))) * strength
	var r := radius * pulse
	var track_alpha := 0.20 + 0.18 * _step_pulse
	draw_arc(center, r, 0.0, TAU, 36, Color(_accent, track_alpha), maxf(1.0, line_width - 0.8), true)
	if _active and _total > 0.001:
		var p := progress()
		var start := -PI * 0.5
		draw_arc(center, r, start, start + TAU * p, 40, Color(_accent, 0.94), line_width, true)
		# The dot marks the reload head so the rhythm reads without text.
		var head := center + Vector2(cos(start + TAU * p), sin(start + TAU * p)) * r
		draw_circle(head, 2.1 + 0.8 * _step_pulse, Color(1, 1, 1, 0.92))
		var ticks: Array[float] = [0.35, 0.72]
		for tick in ticks:
			var a: float = start + TAU * tick
			var p1 := center + Vector2(cos(a), sin(a)) * (r - 3.0)
			var p2 := center + Vector2(cos(a), sin(a)) * (r + 3.0)
			draw_line(p1, p2, Color(_accent, 0.45), 1.0, true)
	elif _done > 0.0:
		var done_alpha := clampf(_done / maxf(done_time, 0.001), 0.0, 1.0)
		draw_arc(center, r + 2.0 * (1.0 - done_alpha), 0.0, TAU, 36, Color(1, 1, 1, 0.65 * done_alpha), 1.4, true)
	if _step_pulse > 0.0:
		draw_arc(center, r + 2.5, 0.0, TAU, 36, Color(_accent, 0.26 * _step_pulse), 3.0, true)


func _draw_magazine_progress() -> void:
	# Use the same baseline for firearms and blade calibration, including
	# translated names and custom safe insets. Leave the sight unobstructed.
	var row := ammo_row.get_global_rect()
	var width := minf(184.0, row.size.x)
	var start := (row.get_center() - global_position + Vector2(-width * 0.5, row.size.y * 0.5 + 1)).round()
	var head := width * (progress() if _active else 1.0)
	var fade := 1.0 if _active else clampf(_done / maxf(done_time, 0.001), 0.0, 1.0)
	var ink := _accent.lerp(Color.WHITE, _step_pulse * _motion_strength)
	draw_rect(Rect2(start - Vector2.ONE, Vector2(width + 2, 7)), Color("06121e", 0.74 * fade))
	draw_rect(Rect2(start, Vector2(head, 5)), Color(ink, fade))
	if _active:
		draw_rect(Rect2(start + Vector2(head - 1, -1), Vector2(2, 7)), Color.WHITE)
