extends Node3D
## Fake teleporter for bot tests, matching the SQ-RUN contract the bots read: group
## `squad_teleporter`, charge_radius, is_charging(). The test toggles `charging`.

@export var charge_radius: float = 18.0
@export var charging: bool = false


func _ready() -> void:
	add_to_group(&"squad_teleporter")


func is_charging() -> bool:
	return charging
