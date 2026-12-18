extends Node3D
## Mirror clone ghost: follows its hero at a side offset while the clone is active. Presentation
## only; the copied primary hits are dealt by SquadUpgradeEffects.

@export var side_offset: Vector3 = Vector3(1.2, 0.0, 0.6)
@export var follow_sharpness: float = 10.0

var hero: Node3D


func follow(target: Node3D) -> void:
	hero = target
	top_level = true
	if hero != null:
		global_transform = Transform3D(hero.global_basis, hero.global_transform * side_offset)


func _process(delta: float) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	var goal := Transform3D(hero.global_basis, hero.global_transform * side_offset)
	global_transform = global_transform.interpolate_with(goal, clampf(follow_sharpness * delta, 0.0, 1.0))
