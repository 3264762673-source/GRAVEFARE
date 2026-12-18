extends StaticBody3D
## DAEMON's deployable turret: shoots the nearest visible enemy (8 shots/s x 30 %) for 20 s.
## Friendly deployable layer 9: blocks enemy projectiles (layer 8) only. Hits are attributed to
## the deploying hero (weapon_id daemon_turret).

const Combat := preload("res://game/squad/heroes/squad_combat.gd")

@export var fire_rate: float = 8.0
@export var damage_mult: float = 0.3
@export var lifetime: float = 20.0
@export var reach: float = 30.0
@export var spread_deg: float = 1.5
@export var skill_id: StringName = &"daemon_turret"

var hero: SquadHero
var _left: float = 0.0
var _cooldown: float = 0.0
var _target: Node3D

@onready var _muzzle: Node3D = get_node_or_null(^"Head/Muzzle") as Node3D
@onready var _head: Node3D = get_node_or_null(^"Head") as Node3D


func setup(owner_hero: SquadHero) -> void:
	hero = owner_hero
	_left = lifetime
	add_to_group(&"squad_deployable")


func time_left() -> float:
	return _left


func _physics_process(delta: float) -> void:
	if hero == null or not is_instance_valid(hero):
		queue_free()
		return
	_left -= delta
	if _left <= 0.0:
		queue_free()
		return
	_cooldown -= delta
	if _target == null or not Combat.enemy_alive(_target) or not _visible(_target):
		_target = _find_target()
	if _target == null:
		return
	var origin: Vector3 = _muzzle.global_position if _muzzle != null else global_position + Vector3.UP
	var aim: Vector3 = Combat.enemy_point(_target)
	if _head != null:
		var flat := Vector3(aim.x - global_position.x, 0.0, aim.z - global_position.z)
		if flat.length() > 0.01:
			_head.global_basis = Basis.looking_at(flat.normalized(), Vector3.UP)
	while _cooldown <= 0.0:
		_cooldown += 1.0 / fire_rate
		_shoot(origin, aim)


func _shoot(origin: Vector3, aim: Vector3) -> void:
	var dir: Vector3 = (aim - origin).normalized()
	if spread_deg > 0.0:
		var side: Vector3 = dir.cross(Vector3.UP).normalized()
		if side.length() < 0.5:
			side = Vector3.RIGHT
		var up: Vector3 = side.cross(dir).normalized()
		var r: float = tan(deg_to_rad(spread_deg)) * sqrt(hero.rng.randf())
		var a: float = hero.rng.randf() * TAU
		dir = (dir + (side * cos(a) + up * sin(a)) * r).normalized()
	CombatEvents.weapon_fired.emit(skill_id, Transform3D(Basis.looking_at(dir, Vector3.UP), origin))
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var exclude: Array[RID] = [get_rid()]
	var hit: Dictionary = Combat.ray(space, origin, origin + dir * reach, exclude)
	if hit.is_empty():
		return
	var collider: Object = hit["collider"]
	var enemy: Node3D = CombatRules.enemy_of(collider)
	if enemy != null and Combat.enemy_alive(enemy):
		Combat.hit(hero, enemy, damage_mult, skill_id, hit["position"], dir, false, collider)
	else:
		Combat.surface(hit["position"], hit["normal"], skill_id, collider)


func _find_target() -> Node3D:
	var best: Node3D = null
	var best_d: float = reach
	for e in Combat.enemies(get_tree()):
		var d: float = e.global_position.distance_to(global_position)
		if d < best_d and _visible(e):
			best_d = d
			best = e
	return best


func _visible(e: Node3D) -> bool:
	var origin: Vector3 = _muzzle.global_position if _muzzle != null else global_position + Vector3.UP
	return Combat.line_clear(get_world_3d().direct_space_state, origin, Combat.enemy_point(e))
