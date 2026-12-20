extends RefCounted
## Strokes get a dark keyline for bright backgrounds. No backing surfaces.
## Distances use the project's 720-high UI coordinates.

const Batch = preload("res://game/hud/visor/stroke_batch.gd")
const BODY: Font = preload("res://game/hud/visor/instrument.tres")
const FIGURES: Font = preload("res://game/hud/visor/numerals.tres")
const ICE := Color("8ceafa")
const LIGHT := Color("f1fbff")
const AMBER := Color("ffbc66")
const ALERT := Color("ff6856")
const INK := Color("06121e")
const SHADE := Color("020a12c9")


# A small feathered shadow separates transient deltas from the lit rail.
static func change(canvas: CanvasItem, text: String, at: Vector2, tint: Color) -> void:
	var center := at.round()
	var shade := Color(INK, 0.86 * tint.a)
	var clear := Color(INK, 0.0)
	for dir: float in [-1.0, 1.0]:
		var edge := Vector2(0, dir * 17.0)
		var span := Vector2(17, 0)
		canvas.draw_polygon(PackedVector2Array([center - span, center + span, center + span + edge, center - span + edge]),
				PackedColorArray([shade, shade, clear, clear]))
	caption(canvas, FIGURES, text, center, 19, tint, 4)


static func caption(canvas: CanvasItem, font: Font, text: String, at: Vector2,
		px: int, tint: Color, edge: int = 4) -> void:
	var extent := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	var start := (at + Vector2(-extent.x * 0.5, font.get_ascent(px) - extent.y * 0.5)).round()
	if edge > 0:
		canvas.draw_string_outline(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, edge, Color(SHADE, tint.a * 0.84))
	canvas.draw_string(font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, tint)


static func stick(canvas: CanvasItem, center: Vector2, axis: Vector2, radius: float, live: bool) -> void:
	var lines := Batch.new()
	var arm := radius * (0.94 if live else 0.66)
	var thumb := center + radius * axis
	var bright := ICE if axis.length() < 0.9 else AMBER
	var ink := Color(bright, 0.8 if live else 0.4)
	for i in 4:
		var a := i * PI * 0.5
		lines.arc(center, arm, a - 0.58, a + 0.58, ink, 2.1)
		var ray := Vector2.from_angle(a)
		lines.rail(center + ray * (arm - 8), center + ray * (arm - 3), ink, 2.0)
	if live and axis.length() > 0.08:
		var angle := axis.angle()
		lines.arc(center, arm, angle - 0.34, angle + 0.34, bright, 5.0)
		lines.rail(center, thumb, Color(bright, 0.36), 3.0)
	var cap := radius * (0.36 if live else 0.26)
	lines.arc(thumb, cap, 0, TAU, Color(LIGHT, 0.85 if live else 0.48), 2.0)
	lines.submit(canvas)
