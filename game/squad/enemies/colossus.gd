extends SquadEnemy
## 流量巨像 (design.md §5, §8): large 5 m. Raises its fists for the telegraph time (1.2 s) with a
## red ground circle of `slam_radius` (8 m), then the shock wave hits every hero inside for
## def.damage (35) plus outward knockback. At range it telegraphs a straight charge (a red lane
## of half-width `charge_radius`) and rushes `charge_distance`, knocking aside heroes in the lane.
## Shoves heroes out of its way (push_heroes) and is barely moved by hero knockback.

@export var slam_radius: float = 8.0
@export var slam_knockback: float = 11.0
@export var charge_radius: float = 2.6
@export var charge_distance: float = 18.0
@export var charge_speed: float = 15.0
@export var charge_min_distance: float = 10.0
@export var charge_max_distance: float = 24.0
@export var charge_cooldown: float = 7.0
@export var charge_knockback: float = 13.0

const ATTACK_SLAM := &"colossus_slam"
const ATTACK_CHARGE := &"colossus_charge"

var _charge_travelled: float = 0.0


func _try_attack(distance: float) -> bool:
	if distance <= def.attack_range and cooldown_ready(ATTACK_SLAM):
		set_cooldown(ATTACK_SLAM, def.attack_cooldown)
		start_attack(ATTACK_SLAM, def.telegraph_time, 0.2, ATTACK_SLAM, global_position, slam_radius)
		return true
	if distance >= charge_min_distance and distance <= charge_max_distance and target_visible \
			and cooldown_ready(ATTACK_CHARGE):
		set_cooldown(ATTACK_CHARGE, charge_cooldown)
		start_attack(ATTACK_CHARGE, def.telegraph_time, charge_distance / charge_speed, ATTACK_CHARGE,
				global_position, charge_radius)
		return true
	return false


func _windup_motion(id: StringName, _delta: float) -> Vector3:
	if id == ATTACK_SLAM:
		_attack_pos = global_position
	return Vector3.ZERO


func _attack_fire(id: StringName) -> void:
	if id == ATTACK_SLAM:
		damage_heroes_in_radius(_attack_pos, slam_radius, def.damage, ATTACK_SLAM, slam_knockback, 0.0, 3.0)
	else:
		_charge_travelled = 0.0


func _attack_motion(id: StringName, delta: float) -> Vector3:
	if id != ATTACK_CHARGE:
		return Vector3.ZERO
	_charge_travelled += charge_speed * delta
	_charge_hits()
	return _attack_dir * charge_speed


## Heroes in the lane around the colossus (same half-width as the telegraphed lane).
func _charge_hits() -> void:
	for hero: Node3D in _heroes:
		if _attack_hit.has(hero) or not _damageable(hero):
			continue
		var off: Vector3 = hero.global_position - global_position
		off.y = 0.0
		var lateral: float = (off - _attack_dir * off.dot(_attack_dir)).length()
		if off.dot(_attack_dir) < -1.0 or off.length() > charge_radius + def.radius or lateral > charge_radius:
			continue
		_attack_hit[hero] = true
		_log_judgment(ATTACK_CHARGE, charge_radius)
		if hit_hero(hero, def.secondary_damage, ATTACK_CHARGE):
			var side: Vector3 = _attack_dir.cross(Vector3.UP)
			if side.dot(off) < 0.0:
				side = -side
			knock_hero(hero, (side + _attack_dir).normalized() * charge_knockback + Vector3.UP * 4.0)
