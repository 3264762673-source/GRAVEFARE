extends Node3D
## Homing player projectile: segment raycasts prevent tunnelling through walls or enemies.

@export var speed: float = 14.0
@export var homing_strength: float = 7.5
@export var lifetime: float = 3.2

var system: OccultSystem
var target: Enemy
var damage: float = 18.0
var pierce_left: int = 0
var _direction := Vector3.FORWARD
var _life: float = 0.0
var _hit_ids: Dictionary = {}


func configure(owner_system: OccultSystem, victim: Enemy, hit_damage: float, pierces: int) -> void:
	system = owner_system
	target = victim
	damage = hit_damage
	pierce_left = pierces
	if is_instance_valid(target):
		_direction = (target.aim_point() - global_position).normalized()
	_life = lifetime


func _ready() -> void:
	add_to_group(&"occult_projectile")


func _physics_process(delta: float) -> void:
	if system == null or not is_instance_valid(system.player) or not system.player.alive:
		queue_free()
		return
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return
	if is_instance_valid(target) and target.is_hittable():
		var desired := (target.aim_point() - global_position).normalized()
		(
				_direction
		) = _direction.lerp(desired, clampf(homing_strength * delta, 0.0, 1.0)).normalized()
	var from := global_position
	var to := from + _direction * speed * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 4 | 8, [system.player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
		rotation.y = atan2(-_direction.x, -_direction.z)
		return
	var collider: Object = hit.get("collider")
	var enemy := CombatRules.enemy_of(collider) as Enemy
	if enemy == null:
		queue_free()
		return
	var target_id := enemy.get_instance_id()
	if _hit_ids.has(target_id):
		global_position = to
		return
	_hit_ids[target_id] = true
	system.deal_hit(enemy, Vector3(hit.get("position", to)), &"holy_bolt", damage, _direction)
	if pierce_left <= 0:
		queue_free()
		return
	pierce_left -= 1
	global_position = to + _direction * 0.15
	target = null


func _exit_tree() -> void:
	if is_instance_valid(system):
		system.prune_transients()
