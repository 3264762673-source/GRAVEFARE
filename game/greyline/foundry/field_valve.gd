extends "res://game/d54/m2_foundry/coolant_valve.gd"
## Proximity targeting in the shared player uses floor distance. The catwalk
## is directly above a walkable floor here, so also gate the prompt and use
## against the active operator's level and the deck route requirement.

@onready var _mission: D54FoundryCutMission = $"../../Mission"


func _available() -> bool:
	if started or opened or not is_instance_valid(_mission.player):
		return false
	if (
			_mission.active_valve != &""
			or not _mission.player.alive
			or not in_hold_range(_mission.player)
	):
		return false
	if (
			room_id == &"high"
			and _mission.shut_order.has(&"low")
			and not _mission.second_route_reached()
	):
		return false
	return not get_tree().paused and _mission.core_state == &"hot"


func interact_prompt() -> String:
	return super.interact_prompt() if _available() else ""


func interact(actor: Node) -> bool:
	if actor != _mission.player or not _available():
		return false
	return super.interact(actor)
