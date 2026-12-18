class_name D55M7Exit
extends Node3D
## Actual mission exit trigger shared by GameRoot and the mission objective contract.

signal reached()

var enabled: bool = false
var _done: bool = false

@onready var _trigger: Area3D = get_node("Trigger") as Area3D


func _ready() -> void:
	_trigger.collision_layer = 0
	_trigger.collision_mask = 2
	_trigger.monitorable = false


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		_done = false


func aim_point() -> Vector3:
	return global_position + Vector3(0.0, 1.4, -1.0)


func _physics_process(_delta: float) -> void:
	if not enabled or _done:
		return
	for body in _trigger.get_overlapping_bodies():
		if not body.is_in_group(&"player") or not bool(body.get(&"alive")):
			continue
		_done = true
		reached.emit()
		return
