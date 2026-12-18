extends Node2D

func _draw() -> void:
	draw_rect(Rect2(25, 160, 450, 350), Color(0.04, 0.12, 0.22))
	draw_rect(Rect2(475, 160, 450, 350), Color(0.22, 0.06, 0.09))
	draw_line(Vector2(475, 160), Vector2(475, 510), Color(0.8, 0.8, 0.9), 2.0)
	var font := ThemeDB.get_project_theme().default_font
	draw_string(font, Vector2(45, 185), "BLUE TEAM", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.4, 0.75, 1.0))
	draw_string(font, Vector2(675, 185), "RED TEAM", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1.0, 0.5, 0.55))
