extends Node3D
## SUDO's snare: lands at a point, arms after a short delay, roots the first enemy that steps
## within `radius` for `root_time` seconds (enemy.apply_root(seconds), duck-typed), then breaks.

const Combat := preload("res://game/squad/heroes/squad_combat.gd")

@export var radius: float = 1.6
@export var root_time: float = 3.0
@export var arm_delay: float = 0.25
@export var lifetime: float = 25.0
@export var skill_id: StringName = &"sudo_trap"

var hero: Node3D
var caught: Node3D
var _age: float = 0.0


func setup(owner_hero: Node3D) -> void:
	hero = owner_hero
	add_to_group(&"squad_deployable")


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	if _age < arm_delay or caught != null:
		return
	for e in Combat.enemies_near(get_tree(), global_position, radius):
		if e.has_method(&"apply_root"):
			e.call(&"apply_root", root_time)
		caught = e
		CombatEvents.enemy_cue.emit(e, &"trapped")
		queue_free()
		return
