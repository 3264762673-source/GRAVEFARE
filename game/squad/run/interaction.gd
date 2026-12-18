class_name SquadInteraction
extends Node
## Hero interaction with run objects (chests, shrines, supply stations, teleporters).
## Runs before the heroes each physics tick (negative priority) and triggers on the rising edge of
## HeroIntent.interact (or interact_pressed). Holding interact next to a downed ally is the
## hero's own revive and takes precedence: no object is used then.
## Interactables: group `squad_interactable`, property `interact_radius`, methods
## can_interact(hero) -> bool, interact(hero) -> bool, prompt_text() -> String.

## Heroes at most this far (metres, horizontal) from a downed ally revive instead of interacting.
@export var revive_range: float = 2.5
## Facing bonus: objects in front of the hero win ties within this many metres.
@export var facing_bias: float = 1.0

var _held: Dictionary = {}


func _ready() -> void:
	process_physics_priority = -20


func _physics_process(_delta: float) -> void:
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as SquadHero
		if hero == null:
			continue
		var id: int = hero.get_instance_id()
		var held: bool = hero.intent.interact
		var edge: bool = hero.intent.interact_pressed or (held and not bool(_held.get(id, false)))
		_held[id] = held
		if edge and hero.is_alive() and not hero.is_downed():
			try_interact(hero)


## Nearest usable interactable for `hero`, or null (HUD prompt reads this too).
func focus_of(hero: SquadHero) -> Node3D:
	var best: Node3D = null
	var best_score: float = INF
	var forward: Vector3 = hero.facing_direction() if hero.has_method(&"facing_direction") else Vector3.FORWARD
	for node in get_tree().get_nodes_in_group(&"squad_interactable"):
		var obj := node as Node3D
		if obj == null or not obj.is_inside_tree():
			continue
		var offset: Vector3 = obj.global_position - hero.global_position
		offset.y = 0.0
		var d: float = offset.length()
		if d > float(obj.get(&"interact_radius")):
			continue
		if not bool(obj.call(&"can_interact", hero)):
			continue
		var score: float = d
		if d > 0.01 and offset.normalized().dot(forward) > 0.5:
			score -= facing_bias
		if score < best_score:
			best_score = score
			best = obj
	return best


func try_interact(hero: SquadHero) -> bool:
	if _ally_downed_near(hero):
		return false
	var obj: Node3D = focus_of(hero)
	if obj == null:
		return false
	return bool(obj.call(&"interact", hero))


func _ally_downed_near(hero: SquadHero) -> bool:
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var other := node as SquadHero
		if other != null and other != hero and other.is_downed() \
				and other.global_position.distance_to(hero.global_position) <= revive_range:
			return true
	return false
