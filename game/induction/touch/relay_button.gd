extends "res://game/hud/circle_touch_button.gd"
## A railway lamp identifies the relay in the same enamel as the dial.


func _draw_field(center: Vector2, radius: float) -> void:
	var available: bool = not disabled
	var held: bool = _pressed_visual and available
	var pen: Color = Color("aceafa") if available else Color("88a5b4")
	var face: int = Dial.Face.CERAMIC if available else Dial.Face.MUTED
	var offset: float = radius * 0.03 if held else 0.0
	Dial.stamp(self, face, center, radius * 2.0, Color(1, 1, 1, 0.95 if available else 0.77))
	_draw_field_response(center, radius, pen)
	var stamp: Vector2 = center + Vector2(0.0, offset - radius * 0.295)
	Dial.stamp(self, Dial.Glyph.RELAY, stamp, radius * (0.66 if held else 0.72), pen)
	_draw_field_label(center, radius, offset, Color("fff9eb") if available else pen)
