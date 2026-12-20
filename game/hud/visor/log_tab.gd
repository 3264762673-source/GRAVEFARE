extends "res://game/seven/quest/quest_tab.gd"
## Keep the journal's original hit testing, signals and passenger count.

const Ink = preload("res://game/hud/visor/visor_ink.gd")


func _draw_watch(c: Vector2, light: float) -> void:
	var tint := Ink.ICE.lerp(Ink.LIGHT, light)
	var mark := Ink.Batch.new()
	mark.stroke(PackedVector2Array([c + Vector2(-17, -4), c + Vector2(-13, -13),
			c + Vector2(16, -13), c + Vector2(12, -4)]), tint, 2.0)
	mark.stroke(PackedVector2Array([c + Vector2(-7, -6), c + Vector2(7, -6),
			c + Vector2(-3, 12)]), tint, 3.6)
	mark.submit(self)


func _draw_signal(divider: float) -> void:
	var end := lerpf(67.0, divider, smoothstep(0.0, 0.78, _sweep))
	var fade := 1.0 - smoothstep(0.55, 1.0, _sweep)
	draw_line(Vector2(maxf(67, end - 36), 2), Vector2(end, 2), Color(Ink.ICE, fade), 2.0)
