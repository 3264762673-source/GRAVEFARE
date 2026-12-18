class_name SquadCombat
extends RefCounted
## Shared hit helpers for squad heroes, projectiles and deployables. Every damaging hit builds a
## HitInfo (attacker = hero, weapon_id = skill id) and goes through CombatRules.resolve().

## world (1) + enemy body (3) + enemy hitbox (4). Friendly deployables (9) never block hero shots.
const HIT_MASK := 1 | 4 | 8
const CRIT_MULT := 2.0
## Short push after a non-lethal melee hit on a small / medium enemy (SQ-FEEL): m/s along the hit's
## horizontal direction, and seconds. Large enemies and bosses are not pushed.
const MELEE_PUSH_SPEED := 2.5
const MELEE_PUSH_TIME := 0.15


static func enemy_alive(enemy: Node) -> bool:
	if enemy == null or not is_instance_valid(enemy) or not enemy.is_inside_tree():
		return false
	if enemy.has_method(&"is_alive") and not bool(enemy.call(&"is_alive")):
		return false
	if enemy.has_method(&"is_hittable") and not bool(enemy.call(&"is_hittable")):
		return false
	return true


## Point to aim at / measure distances to: enemy aim_point() or its centre.
static func enemy_point(enemy: Node3D) -> Vector3:
	if enemy.has_method(&"aim_point"):
		return enemy.call(&"aim_point")
	return enemy.global_position + Vector3.UP


## Rough enemy radius by size class, so area checks reach the edge of large bodies.
static func enemy_radius(enemy: Node) -> float:
	match StringName(str(enemy.get(&"size_class"))):
		&"small":
			return 0.4
		&"medium":
			return 0.6
		&"large":
			return 1.5
		&"boss":
			return 3.0
	return 0.5


static func enemies(tree: SceneTree) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for node in tree.get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e != null and enemy_alive(e):
			out.append(e)
	return out


## Living enemies whose body reaches within `radius` of `center` (planar + vertical slack).
static func enemies_near(tree: SceneTree, center: Vector3, radius: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for e in enemies(tree):
		var p: Vector3 = e.global_position
		var flat := Vector2(p.x - center.x, p.z - center.z).length()
		if flat <= radius + enemy_radius(e) and absf(enemy_point(e).y - center.y) <= radius + 2.5:
			out.append(e)
	return out


## Living enemies in a planar cone (melee sweeps).
static func enemies_in_cone(tree: SceneTree, origin: Vector3, dir: Vector3, reach: float, angle_deg: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var cos_half: float = cos(deg_to_rad(angle_deg * 0.5))
	for e in enemies(tree):
		var to_e := e.global_position - origin
		to_e.y = 0.0
		var dist: float = to_e.length()
		if dist > reach + enemy_radius(e):
			continue
		if absf(enemy_point(e).y - origin.y) > 3.0:
			continue
		if dist < 0.6 or to_e.normalized().dot(dir) >= cos_half:
			out.append(e)
	return out


static func nearest_in_cone(hero: Node3D, origin: Vector3, dir: Vector3, reach: float, angle_deg: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = INF
	for e in enemies_in_cone(hero.get_tree(), origin, dir, reach, angle_deg):
		var d: float = e.global_position.distance_to(origin)
		if d < best_d:
			best_d = d
			best = e
	return best


## True when nothing on the world layer blocks the segment.
static func line_clear(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return space.intersect_ray(q).is_empty()


static func ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, exclude: Array[RID] = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, HIT_MASK, exclude)
	q.collide_with_areas = true
	return space.intersect_ray(q)


## Damage one enemy for `mult` x the hero's current damage. Rolls crits (x2) from hero.stat(&"crit");
## a crit marks the HitInfo with meta `crit` = true (damage numbers read it; HitInfo is frozen).
## A non-lethal melee hit then gives small and medium enemies a short push (SQ-FEEL).
static func hit(hero: SquadHero, target: Node3D, mult: float, skill_id: StringName, position: Vector3, direction: Vector3, melee: bool = false, collider: Object = null) -> HitInfo:
	var info := HitInfo.new()
	info.attacker = hero
	info.target = target
	info.position = position
	info.direction = direction.normalized() if direction.length() > 0.001 else Vector3.FORWARD
	info.normal = -info.direction
	info.weapon_id = skill_id
	info.is_melee = melee
	var dmg: float = hero.current_damage() * mult
	var crit_chance: float = hero.stat(&"crit")
	if crit_chance > 0.0 and hero.rng.randf() < crit_chance:
		dmg *= CRIT_MULT
		info.set_meta(&"crit", true)
	info.damage = dmg
	info.distance = hero.global_position.distance_to(position)
	if collider is Node:
		var c := collider as Node
		if c.has_meta(&"weakpoint"):
			info.is_weakpoint = bool(c.get_meta(&"weakpoint"))
		if c.has_meta(&"region"):
			info.region = StringName(str(c.get_meta(&"region")))
	CombatRules.resolve(info, false, hero.is_overclocked())
	if melee and not info.killed:
		_melee_push(info)
	return info


## SQ-FEEL short melee push (small / medium enemies only; the enemy keeps any stronger knockback).
static func _melee_push(info: HitInfo) -> void:
	var target: Node3D = info.target
	if not enemy_alive(target) or not target.has_method(&"apply_hit_push"):
		return
	var size: StringName = StringName(str(target.get(&"size_class")))
	if size != &"small" and size != &"medium":
		return
	var flat := Vector3(info.direction.x, 0.0, info.direction.z)
	if flat.length_squared() < 0.0001:
		return
	target.call(&"apply_hit_push", flat.normalized() * MELEE_PUSH_SPEED, MELEE_PUSH_TIME)


## Area damage at `center`; returns the enemies hit. `skip` enemies are left out (direct hits).
static func explode(hero: SquadHero, center: Vector3, radius: float, mult: float, skill_id: StringName, skip: Array = [], announce: bool = true) -> Array[Node3D]:
	var hit_list: Array[Node3D] = []
	if announce:
		CombatEvents.explosion.emit(center, radius)
	for e in enemies_near(hero.get_tree(), center, radius):
		if skip.has(e):
			continue
		var p: Vector3 = enemy_point(e)
		hit(hero, e, mult, skill_id, p, p - center)
		hit_list.append(e)
	return hit_list


## A friendly-shot impact on world geometry (sparks, holes): CombatEvents.surface_hit.
static func surface(position: Vector3, normal: Vector3, skill_id: StringName, collider: Object) -> void:
	CombatEvents.surface_hit.emit(position, normal, skill_id, collider)


## Heroes (alive, standing) within `radius` of `center`.
static func allies_near(tree: SceneTree, center: Vector3, radius: float) -> Array[SquadHero]:
	var out: Array[SquadHero] = []
	for node in tree.get_nodes_in_group(&"squad_hero"):
		var h := node as SquadHero
		if h != null and h.is_alive() and not h.is_downed() and h.global_position.distance_to(center) <= radius:
			out.append(h)
	return out
