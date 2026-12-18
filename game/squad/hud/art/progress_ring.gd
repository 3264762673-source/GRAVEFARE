@tool
extends Control
## Circular progress ring with a centred caption ("2/3"), for the mobile objective capsule
## (SQ-UIART, HUD downgrade 4). The ring fills clockwise from 12 o'clock.

@export var groove_color: Color = Color(1, 1, 1, 0.16)
@export var fill_color: Color = Color("#46d8ff")
@export var base_color: Color = Color(0.03, 0.04, 0.06, 0.75)
@export var ring_width: float = 5.0
@export var text_size: int = 17

var ratio: float = 0.0
var caption: String = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_progress(value: float, text: String) -> void:
	var v: float = clampf(value, 0.0, 1.0)
	if absf(v - ratio) < 0.002 and text == caption:
		return
	ratio = v
	caption = text
	queue_redraw()


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.5 - ring_width * 0.5 - 1.0
	draw_circle(center, radius, base_color)
	draw_arc(center, radius, 0.0, TAU, 48, groove_color, ring_width, true)
	if ratio > 0.001:
		draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * ratio, 48, fill_color, ring_width, true)
	var font: Font = get_theme_font(&"font", &"Label")
	if font != null and caption != "":
		var w: float = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x
		var pos := Vector2(center.x - w * 0.5, center.y + font.get_ascent(text_size) * 0.5 - 1.0)
		draw_string_outline(font, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, 4, Color(0, 0, 0, 0.85))
		draw_string(font, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, Color.WHITE)
