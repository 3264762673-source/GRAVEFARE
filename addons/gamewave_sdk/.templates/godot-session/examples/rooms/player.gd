extends Node2D

func _move_state() -> Array[String]:
	return ["position"]
func _move_input() -> Dictionary:
	return {"move": Vector2.ZERO}
func _move_input_constraints() -> Dictionary:
	return {"move": {"max_length": 1.001}}
func _move_tick(delta: float, input: Dictionary) -> void:
	position += input.move * 160.0 * delta
	position = position.clamp(Vector2(40, 180), Vector2(900, 490))
func _draw() -> void:
	var color := Color.from_hsv(float(MoveSync.peer_of(self) % 17) / 17.0, 0.65, 1.0)
	draw_circle(Vector2.ZERO, 12.0, color)
