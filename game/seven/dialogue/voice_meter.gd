extends Button
## The marker belongs to the button, above the transcript backdrop.

const Dial = preload("res://game/greyline/dials/phone_dial.gd")

var _time: float


func _ready() -> void:
	toggled.connect(_active)
	set_process(false)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _active(value: bool) -> void:
	set_process(value)
	queue_redraw()


func _draw() -> void:
	var at := Vector2(size.x - 124.0, size.y * 0.5)
	var ink := Color("ffcf7c") if button_pressed else Color("b8d6dd")
	Dial.stamp(self, Dial.Face.BRASS if button_pressed else Dial.Face.STEEL, at, 50.0, Color.WHITE)
	if button_pressed:
		for line: int in 4:
			var center: Vector2 = at + Vector2(5.0 * (line - 1.5), 0.0)
			var height := Vector2(0.0, 3.0 + 8.0 * absf(sin(line + _time * (6.0 + line))))
			draw_line(center - height, center + height, ink, 2.75, true)
	else:
		draw_colored_polygon(
				PackedVector2Array(
						[at + Vector2(-5, -10), at + Vector2(10, 0), at + Vector2(-5, 10)]
				),
				ink
		)
