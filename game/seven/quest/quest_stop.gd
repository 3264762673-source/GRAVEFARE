extends HBoxContainer
## A two-state railway sign. The silhouette identifies the mechanism and
## a separate tick marks completion even when the colours are indistinct.

const GOLD := Color("ffd491")
const TEAL := Color("86e7f4")
const INK := Color("0c202a")

var _icon: StringName
var _done: bool


func _ready() -> void:
	$Mark.draw.connect(_sign)


func describe(icon: StringName, title: String, state: String, done: bool) -> void:
	_icon = icon
	_done = done
	$Label/Name.text = title
	$Label/State.text = state
	$Label/State.add_theme_color_override("font_color", TEAL if done else GOLD)
	$Mark.queue_redraw()


func _sign() -> void:
	var mark: Control = $Mark
	var c: Vector2 = mark.size * 0.5
	var ink: Color = TEAL if _done else GOLD
	mark.draw_circle(c, 27, INK)
	mark.draw_arc(c, 26, 0.0, TAU, 48, Color(ink, 0.72), 1.7, true)
	match _icon:
		&"bridge":
			for side: int in [-1, 1]:
				var post: Vector2 = c + Vector2(12 * side, 0)
				mark.draw_line(post + Vector2(0, -13), post + Vector2(0, 12), ink, 3.0, true)
				mark.draw_line(c + Vector2(0, 2), post + Vector2(0, -10), ink, 2.4, true)
				mark.draw_line(
						c + Vector2(6 * side, 4),
						post + Vector2(-6 * side, -4),
						ink,
						2.2,
						true
				)
			mark.draw_line(c + Vector2(-18, 5), c + Vector2(18, 5), ink, 3.0, true)
		&"bell":
			mark.draw_arc(c, 9, PI, TAU, 22, ink, 2.8, true)
			for side: int in [-1, 1]:
				mark.draw_line(c + Vector2(9 * side, -1), c + Vector2(13 * side, 9), ink, 2.8, true)
				mark.draw_line(
						c + Vector2(13 * side, -8),
						c + Vector2(17 * side, -12),
						ink,
						2.8,
						true
				)
			mark.draw_line(c + Vector2(-14, 8), c + Vector2(14, 8), ink, 3.4, true)
			mark.draw_circle(c + Vector2(0, 13), 3, ink)
			mark.draw_circle(c + Vector2(0, -13), 2.5, ink)
		_:
			var side: int = 1 if _icon == &"high" else -1
			var wheel: Vector2 = c + Vector2(0, side * 4)
			mark.draw_arc(wheel, 13, 0.0, TAU, 32, ink, 3.0, true)
			mark.draw_circle(wheel, 4, ink)
			for i in 3:
				var ray: Vector2 = (Vector2.UP * side).rotated(TAU * i / 3.0)
				mark.draw_line(wheel + ray * 2, wheel + ray * 13, ink, 2.7, true)
			mark.draw_polyline(
					PackedVector2Array(
							[
								c + Vector2(-7, -13 * side),
								c + Vector2(0, -18 * side),
								c + Vector2(7, -13 * side),
							]
					),
					ink,
					2.6,
					true
			)
	if _done:
		var tick: Vector2 = c + Vector2(17, 15)
		mark.draw_circle(tick, 14, INK)
		mark.draw_circle(tick, 11, TEAL)
		mark.draw_polyline(
				PackedVector2Array(
						[tick + Vector2(-6, 0), tick + Vector2(-2, 4), tick + Vector2(6, -4)]
				),
				INK,
				3.0,
				true
		)
