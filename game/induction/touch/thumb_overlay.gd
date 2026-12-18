extends Control
## In play this node draws only the temporary cancel target. The diagnostic
## rings explicitly show actual contacts rather than inferred button state.

const Grip := preload("res://game/induction/touch/grip.gd")
const GUIDE := Color("a4e9ff")
const WARNING := Color("ff9274")
const OCCLUSION: float = 82.0

var layout: Grip
var contacts: Dictionary[int, Vector2]
var active: bool = false
var cancelled: bool = false


func _ready() -> void:
	i18n.language_changed.connect(queue_redraw)


func update_preview(held: bool, cancel: bool) -> void:
	active = held
	cancelled = cancel
	queue_redraw()


func _draw() -> void:
	if layout == null:
		return
	if layout.trace:
		draw_rect(layout.safe.grow(-2.0), Color(GUIDE, 0.7), false, 2.0)
		draw_arc(size * 0.5, size.y * 0.09, 0.0, TAU, 56, Color(GUIDE, 0.7), 2.0, true)
		for finger: int in contacts:
			var center: Vector2 = contacts[finger]
			var color: Color = GUIDE if finger % 2 == 0 else Color("ffd399")
			draw_circle(center, OCCLUSION, Color(color, 0.25))
			draw_arc(center, OCCLUSION, 0.0, TAU, 64, color, 2.0, true)
			draw_circle(center, 6.0, color)
			draw_string(
					get_theme_font("font", "Label"),
					center + Vector2(12, -10),
					str(finger),
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					23,
					color
			)
	if not active:
		return
	if cancelled:
		var center: Vector2 = size * 0.5 + Vector2.RIGHT * (size.y * 0.09 + 21.0)
		for side: int in [-1, 1]:
			var diagonal := Vector2(9, 9 * side)
			draw_line(center - diagonal, center + diagonal, Color("251516"), 8.0, true)
			draw_line(center - diagonal, center + diagonal, WARNING, 4.0, true)
	var at: Vector2 = layout.cancel_center
	var r: float = layout.cancel_radius
	var pen: Color = Color.WHITE if cancelled else WARNING
	var fill: Color = Color("9e342a") if cancelled else Color("1f1719eb")
	draw_circle(at, r, fill)
	draw_arc(at, r, 0, TAU, 54, pen, 3.0, true)
	for side: int in [-1, 1]:
		var ray := Vector2(16, 16 * side)
		draw_line(at - ray + Vector2.UP * 11, at + ray + Vector2.UP * 11, pen, 4.0, true)
	draw_string(
			get_theme_font("font", "Label"),
			at + Vector2(-r, 34),
			i18n.text("field.grip.cancel", "Cancel", {}),
			HORIZONTAL_ALIGNMENT_CENTER,
			r * 2,
			21,
			pen
	)
