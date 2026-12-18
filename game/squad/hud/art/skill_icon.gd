@tool
extends Control
## Round skill icon with a clockwise radial cooldown sweep (SQ-UIART, HUD downgrade 7).
##
## Cooldown mode: the icon dims and a dark wedge covers the remaining fraction, starting at 12
## o'clock and shrinking clockwise as the skill recovers; a bright arc traces the recovered part and
## the remaining seconds are drawn in the centre only while more than one second is left.
## Charge mode (burst): a ring fills clockwise with the charge and glows when full.
## Presentation only; SquadHudBinder feeds it through set_icon / set_cooldown / set_charge.

enum Mode { COOLDOWN, CHARGE, STATIC }

@export var icon: Texture2D:
	set(value):
		icon = value
		queue_redraw()
@export var mode: Mode = Mode.COOLDOWN
## Draw the dark disc behind the icon (off when the parent button already draws one).
@export var draw_base: bool = true
@export var base_color: Color = Color(0.04, 0.05, 0.07, 0.86)
@export var ring_color: Color = Color(1, 1, 1, 0.55)
@export var ready_color: Color = Color("#46d8ff")
@export var charge_color: Color = Color("#fcd01b")
@export var wedge_color: Color = Color(0, 0, 0, 0.62)
@export var ring_width: float = 3.0
@export_range(0.2, 1.0) var icon_scale: float = 0.6
@export var seconds_size_ratio: float = 0.36

var _ratio: float = 0.0
var _remaining: float = 0.0
var _charge: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_icon(tex: Texture2D) -> void:
	if tex != icon:
		icon = tex


## remaining / duration in seconds; duration <= 0 means ready.
func set_cooldown(remaining: float, duration: float) -> void:
	var ratio: float = clampf(remaining / duration, 0.0, 1.0) if duration > 0.0 else 0.0
	if absf(ratio - _ratio) < 0.002 and absf(remaining - _remaining) < 0.05:
		return
	_ratio = ratio
	_remaining = maxf(remaining, 0.0) if ratio > 0.0 else 0.0
	queue_redraw()


## 0..1 burst charge.
func set_charge(value: float) -> void:
	var v: float = clampf(value, 0.0, 1.0)
	if absf(v - _charge) < 0.002:
		return
	_charge = v
	queue_redraw()


func cooldown_ratio() -> float:
	return _ratio


func charge() -> float:
	return _charge


## Seconds label drawn in the centre ("" when ready or with at most one second left).
func seconds_text() -> String:
	if mode != Mode.COOLDOWN or _ratio <= 0.0 or _remaining <= 1.0:
		return ""
	return "%d" % int(ceil(_remaining))


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.5 - ring_width * 0.5 - 1.0
	if radius <= 2.0:
		return
	if draw_base:
		draw_circle(center, radius, base_color)
	var cooling: bool = mode == Mode.COOLDOWN and _ratio > 0.0
	var charging: bool = mode == Mode.CHARGE and _charge < 1.0
	if icon != null:
		var side: float = radius * 2.0 * icon_scale
		var tint: Color = Color(1, 1, 1, 0.42) if cooling or charging else Color.WHITE
		draw_texture_rect(icon, Rect2(center - Vector2(side, side) * 0.5, Vector2(side, side)), false, tint)
	match mode:
		Mode.COOLDOWN:
			if cooling:
				_draw_wedge(center, radius, _ratio)
				var done: float = 1.0 - _ratio
				if done > 0.001:
					draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * done, 48, ready_color, ring_width, true)
				var text: String = seconds_text()
				if text != "":
					_draw_center_text(center, text, int(radius * 2.0 * seconds_size_ratio))
			elif draw_base:
				draw_arc(center, radius, 0.0, TAU, 48, ring_color, maxf(ring_width - 1.0, 1.0), true)
		Mode.CHARGE:
			draw_arc(center, radius, 0.0, TAU, 48, Color(1, 1, 1, 0.14), ring_width, true)
			if _charge > 0.001:
				draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * _charge, 64, charge_color, ring_width + 1.0, true)
			if _charge >= 1.0:
				draw_arc(center, radius + ring_width, 0.0, TAU, 64, Color(charge_color, 0.45), ring_width, true)
		_:
			if draw_base:
				draw_arc(center, radius, 0.0, TAU, 48, ring_color, maxf(ring_width - 1.0, 1.0), true)


## Dark wedge from 12 o'clock covering the remaining fraction; its leading edge moves clockwise.
func _draw_wedge(center: Vector2, radius: float, ratio: float) -> void:
	var start: float = -PI * 0.5 + TAU * (1.0 - ratio)
	var steps: int = maxi(8, int(48.0 * ratio))
	var points := PackedVector2Array([center])
	for i in steps + 1:
		var a: float = start + TAU * ratio * float(i) / float(steps)
		points.append(center + Vector2(cos(a), sin(a)) * radius)
	draw_colored_polygon(points, wedge_color)


func _draw_center_text(center: Vector2, text: String, font_size: int) -> void:
	var font: Font = get_theme_font(&"font", &"Label")
	if font == null:
		return
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var pos := Vector2(center.x - w * 0.5, center.y + font.get_ascent(font_size) * 0.5 - font.get_descent(font_size) * 0.4)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0, 0, 0, 0.9))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
