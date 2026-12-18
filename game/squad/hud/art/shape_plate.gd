@tool
extends PanelContainer
## Shaped panel backgrounds for the hero-squad HUDs (SQ-UIART). The scene gives the container an
## empty StyleBox with content margins; this script draws the plate itself:
##   HEX: the mobile timer's hexagon plate with a lighter top bevel and a gold rim (downgrade 1);
##   CUT_CARD: the PC objective card with cut corners, yellow bracket corners and a left signal
##   bar (downgrade 8);
##   CAPSULE: the mobile objective capsule with a top highlight and a bottom thickness edge (4).

enum Shape { HEX, CUT_CARD, CAPSULE }

@export var shape: Shape = Shape.HEX
@export var fill: Color = Color(0.06, 0.07, 0.09, 0.86)
@export var rim: Color = Color("#fcd01b")
@export var accent: Color = Color("#fcea00")
@export var rim_width: float = 1.5
@export var cut: float = 12.0


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	match shape:
		Shape.HEX:
			_draw_hex(r)
		Shape.CUT_CARD:
			_draw_cut_card(r)
		_:
			_draw_capsule(r)


func _draw_hex(r: Rect2) -> void:
	var k: float = minf(r.size.y * 0.5, cut * 1.6)
	var pts := PackedVector2Array([
		Vector2(k, 0), Vector2(r.size.x - k, 0), Vector2(r.size.x, r.size.y * 0.5),
		Vector2(r.size.x - k, r.size.y), Vector2(k, r.size.y), Vector2(0, r.size.y * 0.5)])
	draw_colored_polygon(_offset(pts, Vector2(0, 3)), Color(0, 0, 0, 0.35))
	draw_colored_polygon(pts, fill)
	var top := PackedVector2Array([pts[0], pts[1], Vector2(r.size.x - k * 0.5, r.size.y * 0.25), Vector2(k * 0.5, r.size.y * 0.25)])
	draw_colored_polygon(top, Color(1, 1, 1, 0.07))
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, rim, rim_width, true)


func _draw_cut_card(r: Rect2) -> void:
	var c: float = cut
	var pts := PackedVector2Array([
		Vector2(0, 0), Vector2(r.size.x - c, 0), Vector2(r.size.x, c),
		Vector2(r.size.x, r.size.y), Vector2(c, r.size.y), Vector2(0, r.size.y - c)])
	draw_colored_polygon(pts, fill)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, Color(1, 1, 1, 0.14), 1.0, true)
	# Left signal bar and bracket corners (top-left, bottom-right).
	draw_rect(Rect2(0, 6, 3, r.size.y - c - 10), accent)
	var b: float = 10.0
	draw_polyline(PackedVector2Array([Vector2(-3, b), Vector2(-3, -3), Vector2(b, -3)]), accent, 2.0)
	var e := Vector2(r.size.x + 3, r.size.y + 3)
	draw_polyline(PackedVector2Array([Vector2(e.x - b, e.y), e, Vector2(e.x, e.y - b)]), accent, 2.0)


func _draw_capsule(r: Rect2) -> void:
	var rad: float = r.size.y * 0.5
	var body := StyleBoxFlat.new()
	body.bg_color = fill
	body.set_corner_radius_all(int(rad))
	body.border_color = fill.darkened(0.5)
	body.border_width_bottom = 3
	body.shadow_color = Color(0, 0, 0, 0.3)
	body.shadow_size = 4
	body.shadow_offset = Vector2(0, 2)
	body.anti_aliasing = true
	draw_style_box(body, r)
	var gloss := StyleBoxFlat.new()
	gloss.bg_color = Color(1, 1, 1, 0.07)
	gloss.corner_radius_top_left = int(rad)
	gloss.corner_radius_top_right = int(rad)
	gloss.anti_aliasing = true
	draw_style_box(gloss, Rect2(r.position + Vector2(rad * 0.4, 2), Vector2(r.size.x - rad * 0.8, r.size.y * 0.38)))
	var edge := StyleBoxFlat.new()
	edge.draw_center = false
	edge.set_corner_radius_all(int(rad))
	edge.border_color = Color(rim, 0.55)
	edge.set_border_width_all(1)
	edge.anti_aliasing = true
	draw_style_box(edge, r)


static func _offset(pts: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p + by)
	return out
