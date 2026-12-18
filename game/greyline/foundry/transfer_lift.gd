extends "res://game/v2/bastion/bastion_evac.gd"
## The mission still owns the exit volume and the once-only reached signal.
## The Grey Line lift uses glass lamps in the floor of the pressure hall.

@export_range(0.0, 2.0, 0.01) var fill: float = 0.45


func _apply() -> void:
	if not is_node_ready():
		return
	_ring.hide()
	_column.hide()
	_disc.hide()
	_light.visible = state != &"hidden"
	_light.light_color = current_color()
	_light.light_energy = fill


func _process(delta: float) -> void:
	if state == &"hidden":
		return
	_t = fmod(_t + delta, TAU)
	_light.light_energy = fill * (1.0 + 0.08 * sin(_t * 3.0))
