extends Control
## The bridge lamp moves onto Seven's chest at the end of each transition.
## The dial advances on rendered steps, even at low frame rates.

const Mark = preload("res://game/seven/insignia/spanwatch.gd")
const BRASS: Color = Color("c09c74")
const GOLD: Color = Color("ffcb85")
const RUST: Color = Color("786877")
const NEEDLE: float = -PI * 0.5

@export_range(0.5, 0.8, 0.01) var title_x: float = 0.685
@export_range(0.12, 0.3, 0.01) var radius_ratio: float = 0.219
var _progress: float
var _fold: float
var _pin: Vector2
var _closing: bool


func wind(progress: float, fold: float, pin: Vector2, closing: bool = false) -> void:
	_progress = clampf(progress, 0.0, 1.0)
	_fold = clampf(fold, 0.0, 1.0)
	_pin = pin
	_closing = closing
	modulate.a = 1.0 - smoothstep(0.6, 1.0, _fold)
	visible = _fold < 1.0 and size.x >= size.y
	if visible:
		queue_redraw()


func _draw() -> void:
	var radius: float = minf(size.y * radius_ratio, size.x * 0.142)
	var at: Vector2 = (size * Vector2(title_x, 0.477)).lerp(_pin, _fold)
	var unit: float = maxf(0.01, radius / 160.0 * lerpf(1.0, 0.125, _fold))
	draw_set_transform(at, 0.0, Vector2.ONE * unit)
	var progress: float = smoothstep(0.0, 1.0, _progress)
	var drift: float = 0.50 * (1.0 - progress)
	var ink: Color = Color(0.205, 0.34, 0.45, 0.058)
	for i in 9:
		draw_circle(Vector2.ZERO, 215.0 - i * 16.0, ink, true, -1.0, true)
	_lancets(drift)
	_dial(drift)
	var light: float = 1.0 if _closing else smoothstep(0.51, 0.94, _progress)
	draw_circle(Vector2.ZERO, 123, Color("101e27e0"), true, -1, true)
	draw_circle(Vector2.ZERO, 117, Color("174649"), false, 2.4, true)
	for i in 5:
		draw_circle(Vector2(-19, -3), 57.0 - i * 7.0, Color(Mark.LAMP, 0.035 * light))
	Mark.imprint(self, at, 242.0 * unit, progress, light)


func _lancets(drift: float) -> void:
	var outer: Color = Color(BRASS, 0.28)
	for k in 4:
		var axis: Vector2 = Vector2.RIGHT.rotated(k * PI * 0.5)
		var across: Vector2 = axis.orthogonal()
		var ray: Vector2 = axis * 193.0
		draw_line(ray, axis * 240.0, outer, 1.6, true)
		_gem(ray, axis, 9.0, 4.0, GOLD)
		draw_arc(Vector2.ZERO, 174.0, k * PI * 0.5 + 0.075 - drift,
				(k + 1) * PI * 0.5 - 0.075 - drift, 32, outer, 1.6, true)
		for side: int in [-1, 1]:
			draw_line(axis * 181.0 + side * across * 9.0, axis * 126.0 + side * across * 79.0, outer, 1.6, true)


func _dial(drift: float) -> void:
	# Each tooth lights as another real draw completes, also at low frame rates.
	for k in 14:
		var start: float = NEEDLE + k * TAU / 14.0
		var end: float = NEEDLE + (k + 1) * TAU / 14.0
		var lit: bool = _progress * 14.0 + 0.001 >= k + 1
		draw_arc(Vector2.ZERO, 155.0, start + 0.026, end - 0.026, 12,
				GOLD if lit else RUST, 3.0 if lit else 2.0, true)
		for j in 4:
			var axis: Vector2 = Vector2.RIGHT.rotated(lerpf(start, end, j / 4.0) + drift)
			draw_line(axis * (130.0 if j == 0 else 138.0), axis * 146.0, BRASS if lit else RUST, 2.4, true)


func _gem(center: Vector2, axis: Vector2, length: float, width: float, color: Color) -> void:
	var tip: Vector2 = axis * length
	var edge: Vector2 = axis.orthogonal() * width
	draw_colored_polygon(PackedVector2Array([center + tip, center + edge, center - tip, center - edge]), color)
