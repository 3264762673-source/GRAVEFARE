extends Control
## A station clock around the ferryman badge. Its hand and lit ticks show
## real asset progress even on the first cold launch.

@export var gold: Color = Color("f4bc6e")
@export var ivory: Color = Color("ffeed4")
@export var blue: Color = Color("77efe2")

@onready var _progress: ProgressBar = %Bar


func _ready() -> void:
	_progress.value_changed.connect(_report)


func _report(_value: float) -> void:
	queue_redraw()


func _line(a: Vector2, b: Vector2, ink: Color, width: float = 1.0) -> void:
	draw_line(a, b, ink, width, true)


func _draw() -> void:
	if not is_node_ready():
		return
	var centre: Vector2 = size * 0.5 + Vector2.UP * minf(size.y * 0.265, 165.0)
	var v: float = _progress.ratio
	var scale_factor: float = clampf(size.y / 690.0, 0.56, 1.12)
	draw_set_transform(centre, 0.0, Vector2.ONE * scale_factor)
	var low: Color = Color(gold, 0.31)
	var steel: Color = Color("0b1824")
	draw_circle(Vector2.ZERO, 55.0, Color(steel, 0.8))
	draw_arc(Vector2.ZERO, 58.0, 0, TAU, 96, low, 1.5, true)
	draw_arc(Vector2.ZERO, 64.0, 0, TAU, 96, Color(gold, 0.18), 1.0, true)
	if v > 0.001:
		draw_arc(Vector2.ZERO, 63.0, -PI * 0.5, TAU * v - PI * 0.5, 96, ivory, 2.5, true)
	for i: int in 60:
		var n: Vector2 = Vector2.UP.rotated(i * TAU / 60.0)
		var major: bool = i % 5 == 0
		_line(
				n * (45 if major else 50),
				n * 54,
				gold if v > i / 60.0 else low,
				2.7 if major else 1.65
		)
	for dir: float in [-1.0, 1.0]:
		for i: int in 3:
			var a: Vector2 = Vector2(dir * (107.0 - i * 21.0), -19.0 + i * 13.0)
			var b: Vector2 = Vector2(dir * (18.0 - i * 3.0), 3.0 + i * 7.0)
			var trim: Vector2 = Vector2(-dir * 12.0, 10.0)
			var inner: Vector2 = Vector2(-dir * 2.0, 6.0)
			draw_colored_polygon(
					PackedVector2Array([a, b, b + inner, a + trim]),
					[ivory, gold, Color("ba7341")][i]
			)
		_line(Vector2(115 * dir, -18), Vector2(188 * dir, -18), low, 1.25)
		_line(Vector2(115 * dir, -15), Vector2(144 * dir, -15), gold, 1.2)
		var tip: Vector2 = Vector2(194 * dir, -18)
		draw_circle(tip, 2.85, gold)
	var edge: PackedVector2Array = PackedVector2Array(
			[
				Vector2(0, -40),
				Vector2(22, 3),
				Vector2(0, 38),
				Vector2(-22, 3),
			]
	)
	draw_colored_polygon(edge, gold)
	var inset: PackedVector2Array
	for p: Vector2 in edge:
		inset.append(p * 0.74)
	draw_colored_polygon(inset, steel)
	draw_circle(Vector2(0, 2), 7.2, blue, true, -1.0, true)
	draw_circle(Vector2(0, 2), 3.9, ivory, true, -1.0, true)
	var dial: Vector2 = Vector2.UP.rotated(v * TAU)
	draw_circle(dial * 63.0, 5.0, gold, true, -1.0, true)
	draw_circle(dial * 63.0, 2.4, ivory, true, -1.0, true)
