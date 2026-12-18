@tool
extends Control
## A single stamped fare. The forty-seven tally marks belong to the journey.
## The small brass disc under the punch is Seven's and remains intact.
@export var loading: bool = false
@export var light: Color = Color("ffdfa0")
@export var bronze: Color = Color("a96c38")
@export var enamel: Color = Color("103338")

const INK: Color = Color("061419")
const CUT: Color = Color("452717")
const MINT: Color = Color("87ead7")
const PASSENGERS: int = 47

var _bar: ProgressBar


func _ready() -> void:
	resized.connect(queue_redraw)
	if loading:
		_bar = get_node_or_null("%Bar") as ProgressBar
		if _bar != null:
			_bar.value_changed.connect(_travel)


func _travel(_value: float) -> void:
	queue_redraw()


func _draw() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	var centre: Vector2 = size * .5
	var unit: float = clampf(size.y / 100.0, .5, 1.18)
	var half: float = size.x * .5 / unit + 22.0
	var progress: float = 1.0
	if loading:
		unit = minf(minf(size.x / 490.0, size.y / 644.0), 1.24)
		centre.y -= minf(size.y * .242, 191.0)
		half = 116.0
		centre.x -= 45.0 * unit
		progress = _bar.ratio if _bar != null else 0.0
	draw_set_transform(centre, 0.0, Vector2.ONE * unit)
	_plate(half, progress)
	if loading:
		_terminus()
		_wings(half)
	_seal(Vector2(half + 44.0, 0.0), progress)
	draw_set_transform(Vector2.ZERO)


func _edge(left: float, right: float, height: float) -> PackedVector2Array:
	var corner: float = 10.0
	var outline: PackedVector2Array = PackedVector2Array([
		Vector2(left + corner, -height), Vector2(right - corner, -height),
		Vector2(right, -height + corner), Vector2(right, -10),
		Vector2(right - 6, -6), Vector2(right - 8, 0), Vector2(right - 6, 6),
		Vector2(right, 10), Vector2(right, height - corner),
		Vector2(right - corner, height), Vector2(left + corner, height),
		Vector2(left, height - corner), Vector2(left, 10), Vector2(left + 6, 6),
		Vector2(left + 8, 0), Vector2(left + 6, -6), Vector2(left, -10),
		Vector2(left, -height + corner),
	])
	return outline


func _metal(points: PackedVector2Array, top: Color, bottom: Color) -> void:
	var colors: PackedColorArray = PackedColorArray()
	for p: Vector2 in points:
		colors.append(top.lerp(bottom, (p.y + 50.0) * .01))
	draw_polygon(points, colors)


func _plate(half: float, progress: float) -> void:
	var left: float = -half
	var right: float = half + 88.0
	var shell: PackedVector2Array = _edge(left, right, 50.0)
	var shadow: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in shell:
		shadow.append(p + Vector2(1, 5))
	draw_colored_polygon(shadow, Color("03080bd6"))
	_metal(shell, light, bronze.darkened(.24))
	draw_colored_polygon(_edge(left + 2, right - 2, 48), CUT)
	_metal(_edge(left + 4, right - 4, 46), light, bronze)
	_metal(_edge(left + 6, right - 6, 44), enamel, INK)
	# The short end is solid, with a scored break rather than a punched hole.
	_metal(_edge(half - 1, right - 6, 44), light, bronze)
	# Cut lines and burnished ridges run across only the brass stub.
	for i: int in 12:
		var y: float = -39.0 + i * 7.0
		var inset: float = 14.0 + float((i * 11) % 7)
		draw_line(Vector2(half + inset, y), Vector2(right - inset, y), Color(CUT, .21), 1.1, true)
	draw_line(Vector2(left + 10, -49), Vector2(right - 10, -49), Color("fff0c6"), 1.4, true)
	draw_line(Vector2(left + 11, 48), Vector2(right - 11, 48), CUT, 1.3, true)
	draw_line(Vector2(half + 3, -33), Vector2(half + 3, 33), Color(light, .76), 1.3, true)
	for i: int in range(-4, 5):
		var p: Vector2 = Vector2(half, i * 9)
		draw_line(p - Vector2(0, 2.3), p + Vector2(0, 2.3), INK, 2.3, true)
	for sign_x: float in [-1.0, 1.0]:
		for sign_y: float in [-1.0, 1.0]:
			var p: Vector2 = Vector2(sign_x * (half - 14), sign_y * 34)
			draw_circle(p, 3.4, CUT, true, -1.0, true)
			draw_circle(p, 2.1, bronze, true, -1.0, true)
			draw_line(p + Vector2(-1, 0), p + Vector2(1, -1), light, 1.1, true)
	# Narrow die marks stay away from the title's descenders.
	for i: int in PASSENGERS:
		var x: float = lerpf(left + 24.0, half - 24.0, float(i) / (PASSENGERS - 1))
		var tick: Color = light if i < int(progress * PASSENGERS) else bronze.darkened(.36)
		var length_px: float = 6.0 if i % 5 == 3 else 3.0
		draw_line(Vector2(x, -43), Vector2(x, -43 + length_px), tick, 1.6, true)
	for side: float in [-1.0, 1.0]:
		draw_line(Vector2(side * 11, 39), Vector2(side * (half - 23), 39), bronze, 1.1, true)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-8, 39), Vector2(0, 36), Vector2(8, 39), Vector2(0, 42)
	]), light)


func _seal(at: Vector2, progress: float) -> void:
	draw_arc(at, 33, PI, TAU, 36, Color(CUT, .78), 1.3, true)
	draw_arc(at, 33, 0, PI, 36, light, 1.6, true)
	draw_circle(at, 31, CUT, true, -1.0, true)
	draw_circle(at, 29.4, light, true, -1.0, true)
	draw_circle(at, 27.7, INK, true, -1.0, true)
	draw_arc(at, 24, -.35, PI + .35, 28, bronze, 1.3, true)
	for side: float in [-1.0, 1.0]:
		# The hooked jaws approach the disc as the loading bar fills.
		var gap: float = 3.0 * (1.0 - progress)
		var jaw: PackedVector2Array = PackedVector2Array()
		for p: Vector2 in [
			Vector2(3 + gap, -15), Vector2(10 + gap, -18), Vector2(17, -8),
			Vector2(15, -1), Vector2(3, 6), Vector2(-11, 19), Vector2(-15, 14),
			Vector2(9, -4), Vector2(10, -9), Vector2(3 + gap, -10),
		]:
			jaw.append(at + Vector2(side * p.x, p.y))
		draw_colored_polygon(jaw, light if side > 0.0 else bronze)
	draw_circle(at + Vector2(0, 4), 4.7, CUT, true, -1.0, true)
	draw_circle(at + Vector2(0, 4), 2.6, light, true, -1.0, true)
	draw_circle(at + Vector2(0, -7), 4.5, MINT, true, -1.0, true)
	draw_circle(at + Vector2(0, -7), 2.2, Color.WHITE, true, -1.0, true)


func _terminus() -> void:
	# A pointed terminus over two converging tracks, engraved into the plate.
	for side: float in [-1.0, 1.0]:
		for i: int in 4:
			var x: float = side * (19.0 + 6.0 * i)
			var y: float = -34.0 + 6.0 * i
			draw_polyline(PackedVector2Array([
				Vector2(0, y), Vector2(x, y + 15), Vector2(x, 14), Vector2(side * 9, 14)
			]), light.lerp(bronze, i * .28), 2.5, true)
			draw_line(Vector2(x + side * 7, y + 14), Vector2(side * (94 - i * 11), y + 14), bronze, 2, true)
		draw_line(Vector2(side * 5, 11), Vector2(side * 48, 33), light, 3, true)
	for i: int in 4:
		var extent: float = 8.0 + i * 8.0
		draw_line(Vector2(-extent, 14 + 5 * i), Vector2(extent, 14 + 5 * i), bronze, 1.5, true)
	draw_circle(Vector2(0, -8), 9.0, bronze, true, -1.0, true)
	draw_circle(Vector2(0, -8), 6.0, MINT, true, -1.0, true)
	draw_circle(Vector2(0, -8), 3.0, Color.WHITE, true, -1.0, true)


func _wings(half: float) -> void:
	for side: float in [-1.0, 1.0]:
		var x: float = 44.0 + side * (half + 54)
		for i: int in 3:
			var y: float = -7 + 7 * i
			draw_line(Vector2(x, y), Vector2(x + side * (58 - i * 18), y), bronze, 1.7, true)
