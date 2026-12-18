extends Node3D
## Hero projectile (crossbow bolt, kunai, rocket, holy bolt, homing mark bolt). Moves by code and
## sweeps a ray each physics tick (world + enemy body + enemy hitbox; never friendly layer 9), so
## fast shots do not tunnel. Damage goes through SquadCombat.hit() -> CombatRules.resolve().
## Configured per scene with @export; the firing kit calls launch().

const Combat := preload("res://game/squad/heroes/squad_combat.gd")

@export var speed: float = 60.0
@export var max_range: float = 60.0
## Enemies passed through before stopping (0 = stops at the first enemy).
@export var pierce: int = 0
## > 0: explodes on impact. Damage `splash_mult` (or the direct mult if 0) to enemies in radius.
@export var splash_radius: float = 0.0
## Splash multiplier; 0 means "same as the direct hit" (holy bolt).
@export var splash_mult: float = 0.0
## True: the directly hit enemy also takes the splash (rocket: 600 % + 300 %); false: the splash
## only reaches the others (holy bolt: 140 % direct, 140 % to enemies around it).
@export var splash_hits_direct: bool = false
## Steering rate toward a homing target, radians per second.
@export var homing_turn: float = 12.0
## Announce the splash on CombatEvents.explosion (rockets yes, holy-bolt splash no).
@export var announce_explosion: bool = true
## Downward pull in m/s^2 (0 = straight flight).
@export var gravity: float = 0.0

var hero: Node3D
var mult: float = 1.0
var skill_id: StringName = &""
var direction: Vector3 = Vector3.FORWARD
var homing_target: Node3D
var _travelled: float = 0.0
var _hit: Array = []
var _done: bool = false


func launch(owner_hero: Node3D, dir: Vector3, damage_mult: float, id: StringName, homing: Node3D = null) -> void:
	hero = owner_hero
	direction = dir.normalized() if dir.length() > 0.001 else Vector3.FORWARD
	mult = damage_mult
	skill_id = id
	homing_target = homing
	_orient()


func _physics_process(delta: float) -> void:
	if _done or hero == null or not is_instance_valid(hero):
		queue_free()
		return
	if homing_target != null:
		if Combat.enemy_alive(homing_target):
			var want: Vector3 = (Combat.enemy_point(homing_target) - global_position).normalized()
			var angle: float = direction.angle_to(want)
			if angle > 0.0001:
				var t: float = minf(1.0, homing_turn * delta / angle)
				direction = direction.slerp(want, t).normalized()
		else:
			homing_target = null
	if gravity > 0.0:
		direction = (direction * speed + Vector3.DOWN * gravity * delta).normalized()
	var step: float = speed * delta
	var from: Vector3 = global_position
	var to: Vector3 = from + direction * step
	_sweep(from, to)
	if _done:
		return
	global_position = to
	_orient()
	_travelled += step
	if _travelled >= max_range:
		queue_free()


func _sweep(from: Vector3, to: Vector3) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	if hero is CollisionObject3D:
		exclude.append((hero as CollisionObject3D).get_rid())
	var start: Vector3 = from
	for i in 8:
		var hit: Dictionary = Combat.ray(space, start, to, exclude)
		if hit.is_empty():
			return
		var collider: Object = hit["collider"]
		var pos: Vector3 = hit["position"]
		var enemy: Node3D = CombatRules.enemy_of(collider)
		if enemy != null:
			if _hit.has(enemy) or not Combat.enemy_alive(enemy):
				exclude.append(hit["rid"])
				start = pos
				continue
			_hit.append(enemy)
			Combat.hit(hero as SquadHero, enemy, mult, skill_id, pos, direction, false, collider)
			if splash_radius > 0.0:
				_explode(pos, null if splash_hits_direct else enemy)
				_finish()
				return
			if _hit.size() > pierce:
				_finish()
				return
			exclude.append(hit["rid"])
			start = pos
			continue
		# World geometry (or a damageable prop routed through CombatRules).
		Combat.surface(pos, hit["normal"], skill_id, collider)
		if splash_radius > 0.0:
			_explode(pos, null)
		_finish()
		return


func _explode(pos: Vector3, skip: Node3D) -> void:
	var m: float = splash_mult if splash_mult > 0.0 else mult
	var skip_list: Array = []
	if skip != null:
		skip_list.append(skip)
	Combat.explode(hero as SquadHero, pos, splash_radius, m, skill_id, skip_list, announce_explosion)


func _finish() -> void:
	_done = true
	queue_free()


func _orient() -> void:
	if direction.length() < 0.001:
		return
	var up: Vector3 = Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.98 else Vector3.BACK
	global_basis = Basis.looking_at(direction, up)
