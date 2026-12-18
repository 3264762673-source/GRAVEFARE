@tool
extends Control
## Small "AI teammate" badge (SQ-HUD2 party rows): a drawn robot head, or a blue diamond. The icon set has
## no robot glyph, so the head is drawn: rounded head plate, two eye dots and an antenna. The binder
## toggles visibility through the `party_badge_<i>` field. Presentation only.

enum Shape { ROBOT, DIAMOND, SHIELD, GEAR, NONE }

## Shape currently drawn. SquadHudBinder calls show_for() which picks bot_shape / player_shape.
@export var shape: Shape = Shape.ROBOT
## Shape for AI teammate rows (mobile target: blue GEAR; PC: ROBOT).
@export var bot_shape: Shape = Shape.ROBOT
## Shape for the player's own row (mobile target: white SHIELD; NONE hides the badge).
@export var player_shape: Shape = Shape.NONE
@export var shield_color: Color = Color(1, 1, 1, 1)
@export var plate: Color = Color("#1b1f2a")
@export var rim: Color = Color("#46d8ff")
@export var ink: Color = Color("#d9f4f6")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Show the badge for a party row: bot rows use bot_shape, the player's row uses player_shape,
## other human rows (and NONE) hide it.
func show_for(is_bot: bool, is_player: bool) -> void:
	var want: Shape = bot_shape if is_bot else (player_shape if is_player else Shape.NONE)
	visible = want != Shape.NONE
	if want != shape:
		shape = want
		queue_redraw()


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.5 - 1.0
	if r < 3.0:
		return
	if shape == Shape.SHIELD:
		_draw_shield(c, r)
		return
	if shape == Shape.GEAR:
		_draw_gear(c, r)
		return
	if shape == Shape.DIAMOND:
		var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.8, 0), c + Vector2(0, r), c + Vector2(-r * 0.8, 0)])
		var shadow := PackedVector2Array()
		for q in pts:
			shadow.append(q + Vector2(0, 1.5))
		draw_colored_polygon(shadow, Color(0, 0, 0, 0.45))
		draw_colored_polygon(pts, rim)
		draw_colored_polygon(PackedVector2Array([pts[0], pts[1], c, pts[3]]), rim.lightened(0.35))
		var loop := pts.duplicate()
		loop.append(pts[0])
		draw_polyline(loop, Color(0.02, 0.05, 0.1, 0.9), 1.0, true)
		return
	draw_circle(c + Vector2(0, 1), r, Color(0, 0, 0, 0.4))
	draw_circle(c, r, plate)
	draw_arc(c, r - 0.5, 0.0, TAU, 32, rim, 1.5, true)
	var w: float = r * 1.05
	var h: float = r * 0.78
	var head := Rect2(c.x - w * 0.5, c.y - h * 0.32, w, h)
	draw_rect(head, ink)
	draw_circle(head.position + Vector2(w * 0.3, h * 0.45), r * 0.13, plate)
	draw_circle(head.position + Vector2(w * 0.7, h * 0.45), r * 0.13, plate)
	draw_line(Vector2(c.x, head.position.y), Vector2(c.x, head.position.y - r * 0.32), ink, maxf(1.0, r * 0.12))
	draw_circle(Vector2(c.x, head.position.y - r * 0.38), r * 0.12, rim)


func _draw_shield(c: Vector2, r: float) -> void:
	var pts := PackedVector2Array([c + Vector2(-r * 0.8, -r * 0.75), c + Vector2(0, -r), c + Vector2(r * 0.8, -r * 0.75),
		c + Vector2(r * 0.7, r * 0.15), c + Vector2(0, r), c + Vector2(-r * 0.7, r * 0.15)])
	var shadow := PackedVector2Array()
	for q in pts:
		shadow.append(q + Vector2(0, 1.5))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.5))
	draw_colored_polygon(pts, shield_color)
	draw_line(c + Vector2(0, -r * 0.7), c + Vector2(0, r * 0.7), Color(0.55, 0.6, 0.7, 0.9), 1.0)


func _draw_gear(c: Vector2, r: float) -> void:
	var teeth: int = 8
	var pts := PackedVector2Array()
	for k in teeth * 2:
		var a: float = TAU * float(k) / float(teeth * 2)
		var rr: float = r if k % 2 == 0 else r * 0.72
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	var shadow := PackedVector2Array()
	for q in pts:
		shadow.append(q + Vector2(0, 1.5))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.5))
	draw_colored_polygon(pts, rim)
	draw_circle(c, r * 0.55, rim.lightened(0.3))
	draw_circle(c, r * 0.28, Color(0.03, 0.06, 0.12, 1))
