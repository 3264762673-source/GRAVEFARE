extends "res://game/greyline/dials/meter.gd"
## Reuse the loss timer, fracture joints, and exact normalized values.
## Separate cold shield cells from the continuous life strip by silhouette.

const Visor = preload("res://game/hud/visor/visor_ink.gd")


var dial: Control


func _draw() -> void:
	if dial != null:
		dial.paint(self)
		return
	if ratio < 0.0 or size.x < 12.0:
		return
	var plate := kind == Kind.PLATE
	var life := kind == Kind.LIFE
	var vital := plate or life
	var pad := RIM if vital else 0.5
	var well := Rect2(Vector2.ZERO, size).grow(-pad)
	var ink := Visor.ICE
	if life:
		ink = Visor.ALERT if ratio <= 0.3 else Visor.LIGHT
	elif kind == Kind.BOSS:
		ink = Visor.ALERT
	elif kind == Kind.CAR:
		ink = Visor.AMBER
	var start := well.position.x
	var top := well.position.y
	var extent := well.size
	var filled := extent.x * ratio
	draw_rect(Rect2(Vector2.ZERO, size), Color(Visor.INK, 0.87))
	draw_rect(well, Color(ink, 0.17))
	if tail > ratio:
		draw_rect(Rect2(start + filled, top, extent.x * (tail - ratio), extent.y), Visor.AMBER)
	if filled > 0.0:
		draw_rect(Rect2(start, top, filled, extent.y), ink)
		if vital:
			draw_rect(Rect2(start, top, filled, 1.6), Color(Color.WHITE, 0.65))
	if plate:
		for i in range(1, PLATE_CELLS):
			var x := plate_joint(size.x, i)
			draw_rect(Rect2(x - 2.0, 0.0, 4.0, size.y), Visor.INK)
		if ratio <= 0.0:
			for i in PLATE_CELLS:
				var x := plate_joint(size.x, i)
				draw_line(Vector2(x + 3, well.end.y), Vector2(x + 9, top), Color(Visor.AMBER, 0.76), 1.8, true)
	if life and ratio <= 0.3:
		draw_line(Vector2(start, well.end.y + 1), well.end + Vector2.DOWN, Visor.ALERT, 2.0)
