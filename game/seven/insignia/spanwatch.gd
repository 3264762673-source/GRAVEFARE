extends Control
## The broken decks come together around an off-axis signal lamp.
## Coordinates match the relief on Seven's armour in a 40 x 18 drawing.

const ENAMEL := Color("174649")
const BACK := Color("101e27")
const METAL := Color("65596b")
const BONE := Color("e4d9bf")
const LAMP := Color("ffb465")


static func imprint(
		canvas: CanvasItem,
		at: Vector2,
		width: float,
		joined: float = 1.0,
		power: float = 1.0
) -> void:
	var unit: float = width / 40.0
	var k: Vector2 = Vector2.ONE * unit
	var start: Vector2 = at - Vector2(20, 9) * unit
	var reach: float = 1.0 - smoothstep(0.06, 0.84, joined)
	var detail: bool = width > 65.0
	canvas.draw_set_transform(start - Vector2(6, 2.5) * unit * reach, 0, k)
	if detail:
		canvas.draw_line(Vector2(5, 5), Vector2(5, 14), ENAMEL, 2.6, true)
		canvas.draw_line(Vector2(5, 6), Vector2(5, 14), BONE.darkened(0.28), 1.65, true)
		canvas.draw_line(Vector2(5.6, 11.4), Vector2(10, 7), BONE.darkened(0.3), 1.1, true)
	var near := PackedVector2Array(
			[
				Vector2(2, 4),
				Vector2(15, 4),
				Vector2(12, 7),
				Vector2(2, 7),
			]
	)
	_deck(canvas, near, detail)
	canvas.draw_set_transform(start + Vector2(5, 2.5) * unit * reach, 0, k)
	if detail:
		canvas.draw_line(Vector2(34, 12), Vector2(34, 16), ENAMEL, 2.6, true)
		canvas.draw_line(Vector2(34, 12), Vector2(34, 16), BONE.darkened(0.28), 1.65, true)
	var far := PackedVector2Array(
			[
				Vector2(22, 10),
				Vector2(38, 10),
				Vector2(38, 13),
				Vector2(19, 13),
			]
	)
	_deck(canvas, far, detail)
	var hub := Vector2(17, 8.5)
	canvas.draw_set_transform(start, 0, k)
	canvas.draw_circle(hub, 4.42, BACK, true, -1, true)
	canvas.draw_circle(hub, 4.05, METAL, true, -1, true)
	if detail:
		canvas.draw_arc(hub, 3.91, PI, TAU - 0.34, 23, BONE, 0.33, true)
		canvas.draw_circle(hub, 3.08, BACK, true, -1, true)
	canvas.draw_circle(hub, 2.23, METAL.lerp(LAMP, power), true, -1, true)
	if detail:
		canvas.draw_circle(hub, 1.16, LAMP.lerp(Color.WHITE, power), true, -1, true)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func _deck(canvas: CanvasItem, points: PackedVector2Array, detail: bool) -> void:
	canvas.draw_colored_polygon(points, BONE)
	if not detail:
		return
	canvas.draw_line(points[0], points[1], Color.WHITE, 0.33, true)
	canvas.draw_line(points[2], points[3], ENAMEL, 0.68, true)
	var end: float = maxf(points[1].x, points[2].x)
	for x in range(int(points[0].x) + 2, int(end) - 3, 4):
		canvas.draw_circle(Vector2(x, points[0].y + 1.5), 0.26, METAL, true, -1, true)


func _draw() -> void:
	imprint(self, size * 0.5, minf(size.x, size.y * 2.2))
