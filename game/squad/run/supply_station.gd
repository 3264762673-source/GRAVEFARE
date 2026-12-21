extends SquadRunObject
## Supply station: free, heals every living standing hero by supply_heal of max health, once.
## D36-TUNE: the share comes from the tuning panel key push.supply_heal (percent) when declared,
## else from RunTuning.supply_heal (0.4).

var used: bool = false


func _ready() -> void:
	add_to_group(&"squad_supply")


func can_interact(_hero: Node3D) -> bool:
	return not used


func interact(_hero: Node3D) -> bool:
	if used:
		return false
	used = true
	var ratio: float = heal_ratio()
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as SquadHero
		if hero != null and hero.is_alive() and not hero.is_downed():
			hero.heal(hero.max_health() * ratio, &"supply_station")
	_set_lid_open(^"Lid", true)
	return true


func prompt_text() -> String:
	if used:
		return ""
	return GameText.text("squad.prompt.supply", "Use supply station · restore {pct}% HP to the squad", {"pct": int(round(heal_ratio() * 100.0))})


## Share of max health one use heals (0..1).
func heal_ratio() -> float:
	var eco: SquadRunEconomy = economy()
	var ratio: float = eco.tuning.supply_heal if eco != null else 0.4
	var drops: Node = get_tree().get_first_node_in_group(&"push_drops") if is_inside_tree() else null
	if drops != null and drops.has_method(&"tuned"):
		ratio = float(drops.call(&"tuned", &"push.supply_heal", ratio * 100.0)) / 100.0
	return clampf(ratio, 0.0, 1.0)
