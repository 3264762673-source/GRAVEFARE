extends "res://game/d54/m5_dawn/core_socket.gd"


func interact(actor: Node) -> bool:
	if get_tree().paused or not actor is FpsPlayer or not actor.alive or actor.locked:
		return false
	return super.interact(actor)


func interact_prompt() -> String:
	return "" if used else GameText.text("dawn.load", "Insert clearance cylinder", {})
