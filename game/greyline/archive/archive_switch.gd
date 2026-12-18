extends "res://game/d54/common/lever_switch.gd"
## The proximity scan is planar. The gallery crosses directly above this brake.

@onready var _mission: Node = $"../../Mission"


func _available() -> bool:
	var actor: Node3D = _mission.player
	if not is_instance_valid(actor) or not actor.alive or actor.locked or get_tree().paused:
		return false
	if absf(actor.global_position.y - global_position.y) > 1.15:
		return false
	if self == _mission.brake:
		return _mission.stage == &"descend" and _mission.extract_progress < 0.0
	return _mission.stage == &"lever"


func interact(actor: Node) -> bool:
	return actor == _mission.player and _available() and super.interact(actor)


func interact_prompt() -> String:
	return super.interact_prompt() if _available() else ""
