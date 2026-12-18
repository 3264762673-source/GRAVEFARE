extends Node3D
## AUD-03 demo stand-in for an enemy: carries only what EnemyVoices reads
## (`data.id`, `state`, `target`, `is_alive()`, `aim_point()`). No gameplay.

## Enemy data id: scroller, keyboard or colossus.
@export var enemy_id: StringName = &"scroller"

var data: Resource
var state: StringName = &"idle"
var target: Node3D
var _alive: bool = true


func _ready() -> void:
	var enemy_data: Resource = load("res://game/data/enemy_data.gd").new() as Resource
	enemy_data.set(&"id", enemy_id)
	data = enemy_data


func is_alive() -> bool:
	return _alive


func set_alive(value: bool) -> void:
	_alive = value


func aim_point() -> Vector3:
	return global_position + Vector3.UP * (2.6 if enemy_id == &"colossus" else 1.6)
