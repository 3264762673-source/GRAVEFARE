extends SquadEnemy
## 键盘侠 (design.md §5): medium 2 m. Chest charge ring glows for the telegraph time (0.8 s),
## then three laser bolts (3 x damage, projectile layer 8) at the target. A hero inside
## `slam_radius` gets a ground slam instead: same 0.8 s wind-up with a red circle of that radius.

@export var laser_scene: PackedScene = preload("res://game/squad/enemies/EnemyLaser.tscn")
@export var laser_speed: float = 34.0
@export var laser_count: int = 3
@export var laser_interval: float = 0.18
@export var max_fire_distance: float = 28.0
@export var slam_radius: float = 3.0
## Laser bolt half-width used for the telegraph aim line.
@export var laser_radius: float = 0.25

const ATTACK_LASER := &"keyboard_laser"
const ATTACK_SLAM := &"keyboard_slam"

var _shots_left: int = 0
var _next_shot: float = 0.0


func _try_attack(distance: float) -> bool:
	if distance <= slam_radius - 0.5 and cooldown_ready(ATTACK_SLAM):
		set_cooldown(ATTACK_SLAM, def.attack_cooldown * 1.5)
		start_attack(ATTACK_SLAM, def.telegraph_time, 0.15, ATTACK_SLAM, global_position, slam_radius)
		return true
	if distance <= max_fire_distance and target_visible and cooldown_ready(ATTACK_LASER):
		set_cooldown(ATTACK_LASER, def.attack_cooldown)
		var chest: Vector3 = aim_point()
		start_attack(ATTACK_LASER, def.telegraph_time, laser_interval * float(laser_count) + 0.05,
				ATTACK_LASER, chest, laser_radius)
		return true
	return false


func _chase_motion(delta: float) -> Vector3:
	# Ranged: stop and shoot when the target is visible and in range, otherwise close in.
	if target_visible and _target_distance() <= max_fire_distance * 0.7:
		_face_target(delta)
		return Vector3.ZERO
	return super._chase_motion(delta)


func _attack_fire(id: StringName) -> void:
	if id == ATTACK_SLAM:
		damage_heroes_in_radius(global_position, slam_radius, def.secondary_damage, ATTACK_SLAM, 6.0, 0.0, 2.0)
		return
	_shots_left = laser_count
	_next_shot = 0.0


func _attack_motion(id: StringName, delta: float) -> Vector3:
	if id != ATTACK_LASER or target == null:
		return Vector3.ZERO
	_face_target(delta)
	_next_shot -= delta
	if _shots_left > 0 and _next_shot <= 0.0:
		_shots_left -= 1
		_next_shot = laser_interval
		var muzzle: Vector3 = aim_point() + _flat_dir_to(target.global_position) * (def.radius + 0.3)
		fire_projectile(laser_scene, muzzle, _hero_aim(target), laser_speed, def.damage)
	return Vector3.ZERO


func _on_attack_end(_id: StringName) -> void:
	_shots_left = 0
