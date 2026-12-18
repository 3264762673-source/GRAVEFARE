extends "res://game/d54/m4_reliquary/relic_core.gd"
## A continuously turning spindle. Keep extraction speed changes continuous
## and pause the drive if the operator leaves the ring.

@onready var _mission: Node = $"../../Mission"


func _available() -> bool:
	var actor: Node3D = _mission.player
	if not is_instance_valid(actor) or not actor.alive or actor.locked or get_tree().paused:
		return false
	return _mission.stage == &"descend" and absf(actor.global_position.y - global_position.y) < 1.0


func interact(actor: Node) -> bool:
	return actor == _mission.player and _available() and super.interact(actor)


func interact_prompt() -> String:
	return super.interact_prompt() if _available() else ""


func _process(delta: float) -> void:
	if taken_flag or _crystal == null or (extracting and _mission.extract_paused):
		return
	_t = fmod(_t + delta * spin_speed * (4.0 if extracting else 1.0), TAU)
	_crystal.rotation.y = _t
