extends Button
## Extend the touch surface over the printed rail icons and both tips of the
## selection plate without changing the text area measured by the container.

const Dials = preload("res://game/greyline/dials/phone_dial.gd")

@export var ticket_mark: bool
@export var gear: bool
@export_range(0.0, 100.0) var leading: float = 80.0
@export_range(0.0, 100.0) var trailing: float = 37.0

var _lit: bool


func _ready() -> void:
	if ticket_mark:
		# Keep the lock readable but let the open chapters lead the eye.
		add_theme_color_override(&"font_color", Color("afa797"))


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
	if text.length() > 2 and text.left(2).is_valid_int():
		var x := size.x - 96.0 if is_layout_rtl() else 96.0
		var mid := size.y * 0.5
		var brass := Color("ffd790") if _lit else Color("ae926681")
		draw_line(Vector2(x, mid - 15), Vector2(x, mid + 15), brass, 1.0, true)
		if _lit:
			draw_line(Vector2(x - 3, mid), Vector2(x + 3, mid), brass, 2.0, true)
	if ticket_mark:
		var slot: Vector2 = Vector2(69.0 if is_layout_rtl() else size.x - 69.0, size.y * 0.48)
		Dials.stamp(self, Dials.Glyph.LOCK, slot, 25.0, tone)
	elif gear:
		var tooth: Vector2 = Vector2(size.x - 48.0 if is_layout_rtl() else 48.0, size.y * 0.50)
		Dials.stamp(self, Dials.Glyph.SETTINGS, tooth, 26.0, tone)
