extends Node3D
## PATCH's judgment pillar: marks a point, strikes after `delay` for `mult` x damage in `radius`
## and heals allies inside by `heal_ratio` of their max health.

const Combat := preload("res://game/squad/heroes/squad_combat.gd")

@export var delay: float = 0.6
@export var radius: float = 4.0
@export var heal_ratio: float = 0.15
@export var linger: float = 0.4
@export var skill_id: StringName = &"patch_judgment"

var hero: SquadHero
var mult: float = 5.0
var struck: bool = false
var _age: float = 0.0


func setup(owner_hero: SquadHero, damage_mult: float) -> void:
	hero = owner_hero
	mult = damage_mult


func _physics_process(delta: float) -> void:
	_age += delta
	if not struck and _age >= delay:
		struck = true
		if hero != null and is_instance_valid(hero):
			Combat.explode(hero, global_position, radius, mult, skill_id, [], false)
			for ally in Combat.allies_near(get_tree(), global_position, radius + 0.4):
				ally.heal(ally.max_health() * heal_ratio, skill_id)
	if _age >= delay + linger:
		queue_free()
