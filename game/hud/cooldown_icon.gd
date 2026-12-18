extends Control
## Circular line-art cooldown icon (melee / kick, design.md HUD v2). The icon greys out while on
## cooldown and a dark wedge sweeps clockwise; presentation only.

const UiKit = preload("res://ui/ui_kit.gd")

@export var icon_name: String = "wpn_axe"
@export var icon_color: Color = Color("#f5f3f4")
@export var cooldown_color: Color = Color(0, 0, 0, 0.62)
@export var base_color: Color = Color(0.02, 0.03, 0.04, 0.72)
@export var inner_ring_color: Color = Color(1, 1, 1, 0.16)

var _remaining: float = 0.0
var _duration: float = 0.0


func set_cooldown(remaining: float, duration: float) -> void:
	var changed := not is_equal_approx(remaining, _remaining)
	_remaining = maxf(0.0, remaining)
	_duration = maxf(duration, 0.001)
	if changed:
		queue_redraw()


func cooldown_ratio() -> float:
	return clampf(_remaining / _duration, 0.0, 1.0)


func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 2.0
	draw_circle(center, radius, base_color)
	draw_arc(center, radius, 0.0, TAU, 44, icon_color, 1.9, true)
	draw_arc(center, radius - 4.0, 0.0, TAU, 40, inner_ring_color, 1.0, true)
	for i in 4:
		var a := TAU * float(i) / 4.0 - PI * 0.5
		var d := Vector2(cos(a), sin(a))
		draw_line(center + d * (radius - 7.0), center + d * (radius - 3.0), Color(icon_color, 0.45), 1.2, true)
	var ratio := cooldown_ratio()
	if ratio > 0.001:
		var points := PackedVector2Array([center])
		var steps := maxi(10, int(30.0 * ratio))
		for i in range(steps + 1):
			var angle := -PI * 0.5 + TAU * ratio * float(i) / float(steps)
			points.append(center + Vector2(cos(angle), sin(angle)) * radius)
		draw_colored_polygon(points, cooldown_color)
	var texture := UiKit.icon(icon_name, int(radius * 1.28), icon_color)
	if texture != null:
		var icon_size := Vector2(radius * 1.28, radius * 1.28)
		var tint := Color(1, 1, 1, 0.38) if ratio > 0.001 else Color.WHITE
		draw_texture_rect(texture, Rect2(center - icon_size * 0.5, icon_size), false, tint)
