extends Node3D
## Friendly deployable that only exists for a while: DAEMON cover wall, ROOT firewall shield.
## Its StaticBody3D child sits on layer 9 (blocks enemy projectiles on layer 8 only).

@export var lifetime: float = 12.0

var hero: Node3D
var _left: float = 0.0


func setup(owner_hero: Node3D) -> void:
	hero = owner_hero
	_left = lifetime
	add_to_group(&"squad_deployable")


func time_left() -> float:
	return _left


func _physics_process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		queue_free()
