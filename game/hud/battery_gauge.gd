extends Control
## Overclock battery (design.md HUD v2). Chapter 1: a vertical white line-art battery in the
## bottom-left corner, charging with the overclock gauge, pulsing sparks when full and draining
## with the countdown while overclock runs. Chapter 2: a horizontal 12-segment red-to-amber cell.
## Presentation only: the HUD hands in the current value/timer.

@export var vertical: bool = true
@export var show_frame: bool = true
@export var segments: int = 12
@export var line_color: Color = Color("#f5f3f4")
@export var fill_color: Color = Color("#f602cf")
@export var fill_bright: Color = Color("#fb04f3")
@export var segment_low: Color = Color("#d04b2f")
@export var segment_high: Color = Color("#f3ba3a")
@export var base_color: Color = Color("#06090d")
@export var dark_segment_color: Color = Color("#17141b")
@export var ready_color: Color = Color("#ffb8f6")
@export var vertical_segment_count: int = 7

var _ratio: float = 0.0
var _active: bool = false
var _full: bool = false
var _pulse: float = 0.0
var _flow: float = 0.0
var _charge_flash: float = 0.0
var _ready_label: Label


func _ready() -> void:
	_ready_label = get_node_or_null("ReadyLabel") as Label
	if _ready_label != null:
		_ready_label.text = GameText.text("hud.ready", "Ready", {})
		_ready_label.visible = false


func set_level(value: float, maximum: float, active: bool, time_left: float, time_cap: float) -> void:
	var ratio := 0.0
	if active and time_cap > 0.001:
		ratio = clampf(time_left / time_cap, 0.0, 1.0)
	elif maximum > 0.001:
		ratio = clampf(value / maximum, 0.0, 1.0)
	var changed := not is_equal_approx(ratio, _ratio) or active != _active
	if ratio > _ratio + 0.002:
		_charge_flash = 0.24
	_ratio = ratio
	_active = active
	_full = ratio >= 0.999 and not active
	_update_ready_label()
	if changed:
		queue_redraw()


func fill_ratio() -> float:
	return _ratio


func is_active() -> bool:
	return _active


func is_full() -> bool:
	return _full


func flow_phase() -> float:
	return _flow


func charge_flash_left() -> float:
	return _charge_flash


func base_is_opaque() -> bool:
	return base_color.a >= 0.95


func vertical_segments() -> int:
	return vertical_segment_count


func _update_ready_label() -> void:
	if _ready_label == null:
		return
	_ready_label.visible = _full
	_ready_label.add_theme_color_override("font_color", ready_color)


## Lit segments shown by the chapter-2 battery (12 segments; a non-zero charge lights one).
func lit_segments() -> int:
	if _ratio <= 0.001:
		return 0
	return clampi(ceili(_ratio * float(segments)), 1, segments)


func _process(delta: float) -> void:
	_charge_flash = maxf(0.0, _charge_flash - delta)
	var animate := _ratio > 0.001 or _active or _full
	if animate:
		_flow = fmod(_flow + delta * (1.35 if _active else 0.75), 1.0)
	if _full:
		_pulse += delta
		if _ready_label != null:
			_ready_label.modulate.a = 0.62 + 0.38 * absf(sin(_pulse * 4.0))
	if animate or _charge_flash > 0.0:
		queue_redraw()


func _draw() -> void:
	if vertical:
		_draw_vertical()
	else:
		_draw_segmented()


func _draw_vertical() -> void:
	var w := size.x
	var h := size.y
	# Opaque case: no scene detail bleeds through an empty battery.
	draw_rect(Rect2(0.0, 9.0, w, h - 11.0), Color(0, 0, 0, 0.28))
	var case_rect := Rect2(2.0, 9.0, w - 4.0, h - 11.0)
	draw_rect(case_rect, base_color)
	draw_rect(case_rect, line_color, false, 2.2)
	draw_rect(Rect2(w * 0.36, 1.0, w * 0.28, 9.0), base_color)
	draw_rect(Rect2(w * 0.36, 1.0, w * 0.28, 9.0), line_color, false, 2.0)
	draw_rect(Rect2(w * 0.18, h - 5.0, w * 0.64, 3.0), line_color)
	draw_line(Vector2(5.0, 12.0), Vector2(5.0, h - 5.0), Color(1, 1, 1, 0.12), 1.0)
	var inner := Rect2(7.0, 15.0, w - 14.0, h - 24.0)
	draw_rect(inner, base_color.darkened(0.25))
	var count := maxi(vertical_segment_count, 1)
	var gap := 1.6
	var seg_h := (inner.size.y - gap * float(count - 1)) / float(count)
	var lit := 0
	if _ratio > 0.001:
		lit = clampi(ceili(_ratio * float(count)), 1, count)
	for i in count:
		var y := inner.position.y + inner.size.y - float(i + 1) * seg_h - float(i) * gap
		var rect := Rect2(inner.position.x, y, inner.size.x, seg_h)
		var color := dark_segment_color
		if i < lit:
			color = fill_color.lerp(fill_bright, 0.18 + 0.62 * float(i) / float(maxi(count - 1, 1)))
			if i == lit - 1:
				color = color.lightened(0.22)
		draw_rect(rect, color)
		draw_rect(rect, Color(0, 0, 0, 0.36), false, 1.0)
	if _ratio > 0.001:
		var lit_top := inner.position.y + inner.size.y * (1.0 - _ratio)
		var flow_from := _flow if not _active else 1.0 - _flow
		var flow_y := lerpf(inner.end.y - 2.0, lit_top + 2.0, flow_from)
		var sheen := 0.26 + 0.28 * absf(sin(_pulse * 2.0 + _flow * TAU))
		draw_line(Vector2(inner.position.x + 1.0, flow_y), Vector2(inner.end.x - 1.0, flow_y), Color(fill_bright, sheen), 1.4, true)
	if _charge_flash > 0.0:
		var flash := _charge_flash / 0.24
		draw_rect(Rect2(3.0, 10.0, w - 6.0, h - 13.0), Color(1, 1, 1, 0.12 * flash), false, 1.4)
	if _full:
		var spark := absf(sin(_pulse * 7.0))
		var top := inner.position.y
		draw_line(Vector2(w + 1.0, top + 8.0), Vector2(w + 7.0 + 4.0 * spark, top + 2.0), Color(ready_color, 0.9), 1.8)
		draw_line(Vector2(w + 1.0, top + 18.0), Vector2(w + 9.0, top + 23.0), Color(ready_color, 0.55), 1.3)
		draw_line(Vector2(1.0, top + 28.0), Vector2(-5.0 - 3.0 * spark, top + 22.0), Color(ready_color, 0.6), 1.3)
		draw_rect(Rect2(3.0, 10.0, w - 6.0, h - 13.0), Color(ready_color, 0.10 + 0.12 * spark), false, 1.0)


func _draw_segmented() -> void:
	var count := maxi(segments, 1)
	var gap := 2.2
	var margin := 2.0
	var seg_w := (size.x - margin * 2.0 - gap * float(count - 1)) / float(count)
	var lit := lit_segments()
	var seg_h := size.y - margin * 2.0
	draw_rect(Rect2(0.0, 0.0, size.x, size.y), base_color)
	draw_rect(Rect2(0.0, 0.0, size.x, size.y), Color(0, 0, 0, 0.55), false, 1.0)
	draw_line(Vector2(2.0, 1.0), Vector2(size.x - 2.0, 1.0), Color(1, 1, 1, 0.12), 1.0)
	for i in count:
		var color := dark_segment_color
		if i < lit:
			color = segment_low.lerp(segment_high, float(i) / float(maxi(count - 1, 1)))
			color = color.lightened(0.06) if i == lit - 1 else color
		var rect := Rect2(margin + float(i) * (seg_w + gap), margin, seg_w, seg_h)
		draw_rect(rect, color)
		draw_rect(rect, Color(0, 0, 0, 0.62), false, 1.0)
		draw_line(Vector2(rect.position.x + 1.0, rect.position.y + 1.0), Vector2(rect.end.x - 1.0, rect.position.y + 1.0), Color(1, 1, 1, 0.10), 1.0)
	if lit > 0:
		var glow_index := clampi(int(_flow * float(lit)), 0, lit - 1)
		var glow_rect := Rect2(margin + float(glow_index) * (seg_w + gap), margin, seg_w, seg_h)
		var sheen_alpha := 0.16 + 0.20 * absf(sin(_pulse * 3.0 + _flow * TAU))
		draw_rect(glow_rect, Color(segment_high, sheen_alpha))
	draw_line(Vector2(margin, size.y - 1.0), Vector2(size.x - margin, size.y - 1.0), Color(0, 0, 0, 0.75), 1.0)
