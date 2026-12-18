extends SquadEnemy
## 弹窗飞虫 (design.md §5): small 0.8 m, hovers 3 m above the ground and keeps about 15 m
## from its target, strafing. Red eye charges for the telegraph time (0.6 s), then a slow orb
## (projectile layer 8) flies at the target. The scene root stays on the ground projection; the
## body shapes sit at `hover_height` so the asset origin convention holds.

@export var keep_distance: float = 15.0
## Within this distance of keep_distance the radial speed eases to zero.
@export var keep_band: float = 2.0
@export var max_fire_distance: float = 26.0
@export var orb_speed: float = 7.0
## Radius of the orb collision sphere (EnemyOrb.tscn); also the aim-line telegraph radius.
@export var orb_radius: float = 0.35
@export var orb_scene: PackedScene = preload("res://game/squad/enemies/EnemyOrb.tscn")
@export var strafe_speed: float = 2.0
## Vertical speed used to follow the ground below.
@export var climb_speed: float = 6.0

const ATTACK_ORB := &"flyer_orb"

var _ground_y: float = 0.0
var _strafe_sign: float = 1.0
var _strafe_left: float = 0.0


func _on_ready() -> void:
	flying = true
	_ground_y = global_position.y


func _think() -> void:
	super._think()
	_sample_ground()


func _sample_ground() -> void:
	var from: Vector3 = global_position + Vector3.UP * 4.0
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 40.0, MASK_WORLD)
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_ground_y = (hit["position"] as Vector3).y


func _vertical() -> float:
	return clampf((_ground_y - global_position.y) * 4.0, -climb_speed, climb_speed)


func _try_attack(distance: float) -> bool:
	if not target_visible or distance > max_fire_distance or not cooldown_ready(ATTACK_ORB):
		return false
	set_cooldown(ATTACK_ORB, def.attack_cooldown)
	var eye: Vector3 = head_anchor.global_position if head_anchor != null else aim_point()
	start_attack(ATTACK_ORB, def.telegraph_time, 0.1, ATTACK_ORB, eye, orb_radius)
	return true


func _attack_fire(_id: StringName) -> void:
	if target == null:
		return
	var eye: Vector3 = head_anchor.global_position if head_anchor != null else aim_point()
	fire_projectile(orb_scene, eye + _attack_dir * 0.6, _hero_aim(target), orb_speed, def.damage)


func _windup_motion(_id: StringName, delta: float) -> Vector3:
	_face_target(delta)
	return Vector3(0.0, _vertical(), 0.0)


func _attack_motion(_id: StringName, _delta: float) -> Vector3:
	return Vector3(0.0, _vertical(), 0.0)


func _idle_motion(_delta: float) -> Vector3:
	return Vector3(0.0, _vertical(), 0.0)


func _chase_motion(delta: float) -> Vector3:
	var goal: Vector3 = _chase_goal()
	var to: Vector3 = goal - global_position
	to.y = 0.0
	var distance: float = to.length()
	var dir: Vector3 = to.normalized() if distance > 0.01 else Vector3.ZERO
	var desired: Vector3 = Vector3.ZERO
	if not target_sensed:
		desired = dir * _move_speed()
	else:
		# Radial speed eases towards keep_distance; tangential strafe keeps it a moving target.
		var radial: float = clampf((distance - keep_distance) / keep_band, -1.0, 1.0)
		desired = dir * radial * _move_speed()
		_strafe_left -= delta
		if _strafe_left <= 0.0:
			_strafe_left = _rng.randf_range(1.5, 3.0)
			_strafe_sign = -_strafe_sign
		desired += dir.cross(Vector3.UP) * strafe_speed * _strafe_sign * (1.0 - absf(radial) * 0.5)
	_face_target(delta)
	desired.y = _vertical()
	return desired


func _model_bob(_delta: float) -> void:
	pass


func _update_shake(delta: float) -> void:
	super._update_shake(delta)
	if model_root != null and _shake_left <= 0.0 and animator == null:
		model_root.position = _model_rest + Vector3.UP * sin(Time.get_ticks_msec() * 0.004 + float(get_instance_id() % 97)) * 0.12
