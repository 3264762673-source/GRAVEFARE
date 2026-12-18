extends Node2D
## A disposable local ring. Its manager owns lifetime updates and retirement.

@export_range(0.05, 5.0) var lifetime_seconds := 0.75
var age_seconds := 0.0


func advance(delta: float) -> bool:
	age_seconds += delta
	queue_redraw()
	return age_seconds >= lifetime_seconds


func _draw() -> void:
	var progress := clampf(age_seconds / lifetime_seconds, 0.0, 1.0)
	draw_arc(Vector2.ZERO, lerpf(4.0, 28.0, progress), 0.0, TAU, 24,
		Color(0.3, 0.8, 1.0, 1.0 - progress), 2.0, true)
