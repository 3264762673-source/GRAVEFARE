extends SquadEnemy
## 刷屏小鬼 (design.md §5): small 0.8 m pack charger. Groups of 4-6 rush the target; the first
## one to notice a hero alerts the pack. Bite: forehead glitch flashes red for the telegraph
## time (0.5 s), then every hero within `bite_radius` in front takes the bite.

@export var bite_radius: float = 1.4
## Imps within this distance join the hunt when one notices a hero.
@export var pack_alert_radius: float = 14.0
## Small forward hop while biting (m/s during the attack frames).
@export var hop_speed: float = 5.0

const ATTACK_BITE := &"imp_bite"


func _try_attack(distance: float) -> bool:
	if distance > def.attack_range or not cooldown_ready(ATTACK_BITE):
		return false
	set_cooldown(ATTACK_BITE, def.attack_cooldown)
	start_attack(ATTACK_BITE, def.telegraph_time, 0.2, ATTACK_BITE, _bite_center(), bite_radius)
	return true


func _bite_center() -> Vector3:
	return global_position + _flat_dir_to(target.global_position) * def.radius if target != null else global_position


func _windup_motion(_id: StringName, _delta: float) -> Vector3:
	# Keep the locked judgment centre on the imp: telegraph and bite use the same circle.
	_attack_pos = global_position + _attack_dir * def.radius
	return Vector3.ZERO


func _attack_fire(_id: StringName) -> void:
	damage_heroes_in_radius(_attack_pos, bite_radius, def.damage, ATTACK_BITE, 0.0, 0.0, 1.5)


func _attack_motion(_id: StringName, _delta: float) -> Vector3:
	return _attack_dir * hop_speed


func _on_target_acquired() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"squad_enemy"):
		var other: SquadEnemy = node as SquadEnemy
		if other == null or other == self or other.target != null or other.def == null:
			continue
		if other.def.id == def.id and other.global_position.distance_to(global_position) <= pack_alert_radius:
			other.alert(target)
