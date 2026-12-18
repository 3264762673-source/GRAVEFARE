extends Button
## Extend the touch surface over the printed rail icons and both tips of the
## selection plate without changing the text area measured by the container.

const Dials = preload("res://game/greyline/dials/phone_dial.gd")

@export var ticket_mark: bool
@export var gear: bool
@export_range(0.0, 100.0) var leading: float = 80.0
@export_range(0.0, 100.0) var trailing: float = 37.0

var _lit: bool


func _has_point(point: Vector2) -> bool:
	var left: float = trailing if is_layout_rtl() else leading
	return Rect2(-left, 0.0, size.x + leading + trailing, size.y).has_point(point)


func illuminate(on: bool) -> void:
	if on == _lit:
		return
	_lit = on
	if on:
		add_theme_stylebox_override(&"normal", get_theme_stylebox(&"hover"))
	else:
		remove_theme_stylebox_override(&"normal")
	queue_redraw()


func _draw() -> void:
	var tone: Color = Color.WHITE if _lit else Color("ecd5ad")
	if ticket_mark:
		var slot: Vector2 = Vector2(69.0 if is_layout_rtl() else size.x - 69.0, size.y * 0.48)
		Dials.stamp(self, Dials.Glyph.LOCK, slot, 25.0, tone)
	elif gear:
		var tooth: Vector2 = Vector2(size.x - 48.0 if is_layout_rtl() else 48.0, size.y * 0.50)
		Dials.stamp(self, Dials.Glyph.SETTINGS, tooth, 26.0, tone)
