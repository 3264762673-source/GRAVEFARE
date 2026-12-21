extends "res://game/d54/common/lever_switch.gd"

@export var optional_brake: bool = false


func interact(actor: Node) -> bool:
	if get_tree().paused or not actor is FpsPlayer or not actor.alive or actor.locked:
		return false
	return super.interact(actor)


func interact_prompt() -> String:
	if used or not enabled:
		return ""
	if optional_brake:
		return GameText.text("dawn.free", "Release brake", {})
	return GameText.text("dawn.lever", "Lower bridge", {})
