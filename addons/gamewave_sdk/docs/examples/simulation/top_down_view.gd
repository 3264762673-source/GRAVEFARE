extends Node2D
const Model := preload("top_down_model.gd")
## Presentation observes restored State; simulation never reads this Node.
@export var target := false
func _process(_delta: float) -> void:
	queue_redraw()
func _draw() -> void:
	draw_circle(Vector2.ZERO, 16.0, Color.CORAL if target else Color.DODGER_BLUE)
	if not target:
		var state := $EntitySync.presented_state() as Model.State
		if state != null: draw_line(Vector2.ZERO, state.aim * 28, Color.WHITE, 3)
