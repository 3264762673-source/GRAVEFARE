extends Node2D

func _draw() -> void:
	draw_style_box(_panel(), Rect2(25, 160, 900, 350))
	for x in range(40, 920, 40): draw_line(Vector2(x, 180), Vector2(x, 490), Color(0.2, 0.25, 0.4))
	for y in range(180, 510, 40): draw_line(Vector2(40, y), Vector2(900, y), Color(0.2, 0.25, 0.4))
func _panel() -> StyleBoxFlat:
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.09, 0.12, 0.22)
	panel.border_color = Color(0.35, 0.65, 0.95)
	panel.set_border_width_all(2)
	return panel
