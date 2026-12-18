class_name HeroKit
extends Node
## Class-specific skills of one SquadHero (child node "Kit"). The hero owns charges, cooldowns,
## burst and overclock; the kit performs the skills and reports class passives. Subclasses:
## skills/root_kit.gd, sudo_kit.gd, daemon_kit.gd, patch_kit.gd. Damage always goes through
## SquadCombat.hit() -> HitInfo -> CombatRules.resolve().

const Combat := preload("res://game/squad/heroes/squad_combat.gd")

## Seconds between the start of a melee swing and its hit frame.
@export var swing_hit_delay: float = 0.12

var hero: SquadHero
## Rounds in the magazine (classes with HeroData.magazine > 0).
var ammo: int = 0
## Seconds of reload left; 0 when not reloading.
var reload_left: float = 0.0
## Seconds the primary has not been held (idle auto-reload of partial magazines).
var primary_idle: float = 0.0
## Seconds without primary input before a partial magazine reloads by itself.
@export var idle_reload_delay: float = 1.5
## Delayed actions: [{"t": seconds_left, "fn": Callable, "keep": bool}]. Ticked every physics
## frame by the hero (also while downed); entries without "keep" are dropped when downed.
var _pending: Array[Dictionary] = []

# Melee combo state (ROOT sword, PATCH hammer).
## Index of the next combo step (0-based).
var combo_step: int = 0
var _swing_cd: float = 0.0
var _combo_idle: float = 0.0
var _swing_left: float = 0.0
## Seconds without swinging before the combo restarts at step 0.
@export var combo_reset_time: float = 0.9


func setup(owner_hero: SquadHero) -> void:
	hero = owner_hero
	if hero.data != null:
		ammo = hero.data.magazine


func data() -> HeroData:
	return hero.data


func skill_id(slot: StringName) -> StringName:
	return hero.data.skill_id(slot) if hero.data != null else &""


func max_charges(_slot: StringName) -> int:
	return 1


func cooldown(slot: StringName) -> float:
	return hero.data.cooldown(slot) if hero.data != null else 0.0


## Perform `slot` (secondary, mobility, utility, burst). Return false to refuse (no charge spent).
func activate(_slot: StringName) -> bool:
	return false


## Every physics tick while standing: `held` = intent.primary.
func primary_tick(_delta: float, _held: bool) -> void:
	pass


## Every physics tick while standing, after primary_tick. Subclasses call super.tick(delta).
func tick(delta: float) -> void:
	_tick_reload(delta)
	if hero.intent.primary:
		primary_idle = 0.0
	else:
		primary_idle += delta
		if primary_idle >= idle_reload_delay and hero.data != null and hero.data.magazine > 0 and ammo < hero.data.magazine:
			request_reload()


## Every physics tick, standing or downed: runs delayed actions.
func tick_pending(delta: float) -> void:
	var i: int = 0
	while i < _pending.size():
		var entry: Dictionary = _pending[i]
		var left: float = float(entry["t"]) - delta
		if left <= 0.0:
			_pending.remove_at(i)
			var fn: Callable = entry["fn"]
			if fn.is_valid():
				fn.call()
		else:
			entry["t"] = left
			i += 1


## Return true while a skill drives the body (dashes, leaps); the hero then skips normal moves.
func movement_override(_delta: float) -> bool:
	return false


## True while an attack animation/aim should keep the body on the crosshair.
func is_attacking() -> bool:
	return _swing_left > 0.0


func bonus_armor() -> float:
	return 0.0


## Extra multiplier on incoming damage (passives, guards). 1 = unchanged.
func incoming_scale(_from_position: Vector3) -> float:
	return 1.0


## Class passive contribution to SquadHero.stat() (e.g. SUDO crit +0.25).
func passive_stat(_stat_name: StringName) -> float:
	return 0.0


## Movement speed multiplier from the class (DAEMON firing x0.7).
func speed_scale() -> float:
	return 1.0


func on_hit_dealt(_info: HitInfo) -> void:
	pass


func on_overclock_started() -> void:
	# Overclock: no reloads. Refill and stop any reload in progress.
	if hero.data != null and hero.data.magazine > 0:
		if reload_left > 0.0:
			reload_left = 0.0
			CombatEvents.reload_finished.emit(hero.data.primary_id)
		ammo = hero.data.magazine


func on_downed() -> void:
	var kept: Array[Dictionary] = []
	for entry in _pending:
		if bool(entry.get("keep", false)):
			kept.append(entry)
	_pending = kept


## Run `fn` after `seconds` of game time. `keep` survives the hero going down (bombardments).
func after(seconds: float, fn: Callable, keep: bool = false) -> void:
	_pending.append({"t": seconds, "fn": fn, "keep": keep})


# --- Melee combo --------------------------------------------------------------------------------

## Swing while `held`: each swing takes `interval` / attack speed, hits `swing_hit_delay` later
## in a planar cone and advances the combo. `knock_last` > 0 knocks enemies back on the final step.
func melee_tick(delta: float, held: bool, mults: PackedFloat32Array, reach: float, angle_deg: float, interval: float, id: StringName, knock_last: float) -> void:
	_swing_cd -= delta
	if _swing_left > 0.0:
		_swing_left -= delta
	if not held or _swing_cd > 0.0001:
		if _swing_cd <= 0.0001:
			_combo_idle += delta
			if _combo_idle >= combo_reset_time:
				combo_step = 0
		return
	var steps: int = maxi(mults.size(), 1)
	if combo_step >= steps:
		combo_step = 0
	var step: int = combo_step
	var mult: float = mults[step] if step < mults.size() else 1.0
	var scale: float = hero.attack_speed_scale()
	_swing_cd = interval / scale
	_swing_left = _swing_cd
	_combo_idle = 0.0
	combo_step = (step + 1) % steps
	var dir: Vector3 = melee_direction(angle_deg, reach)
	hero.face_point(hero.global_position + dir)
	hero.notify_primary(id)
	var knock: float = knock_last if step == steps - 1 else 0.0
	after(swing_hit_delay / scale, _melee_hit.bind(dir, reach, angle_deg, mult, id, knock))


func _melee_hit(dir: Vector3, reach: float, angle_deg: float, mult: float, id: StringName, knock: float) -> void:
	var origin: Vector3 = hero.global_position
	for e in Combat.enemies_in_cone(hero.get_tree(), origin, dir, reach, angle_deg):
		var p: Vector3 = Combat.enemy_point(e)
		Combat.hit(hero, e, mult, id, p, p - hero.aim_origin(), true)
		if knock > 0.0 and e.has_method(&"apply_knockback") and Combat.enemy_alive(e):
			e.call(&"apply_knockback", SquadHero._flat(e.global_position - origin) * knock)


# --- Ammo ---------------------------------------------------------------------------------------

func is_reloading() -> bool:
	return reload_left > 0.0


## Takes one round. Overclock fires for free. Returns false when the shot cannot be fired.
func consume_ammo() -> bool:
	if hero.data == null or hero.data.magazine <= 0:
		return true
	if hero.is_overclocked():
		return true
	if reload_left > 0.0:
		return false
	if ammo <= 0:
		request_reload()
		return false
	ammo -= 1
	if ammo <= 0:
		request_reload()
	return true


func request_reload() -> void:
	if hero.data == null or hero.data.magazine <= 0 or reload_left > 0.0:
		return
	if ammo >= hero.data.magazine or hero.is_overclocked():
		return
	reload_left = hero.data.reload_time
	CombatEvents.reload_started.emit(hero.data.primary_id, ammo <= 0)


func _tick_reload(delta: float) -> void:
	if reload_left <= 0.0:
		return
	reload_left -= delta
	if reload_left <= 0.0:
		reload_left = 0.0
		ammo = hero.data.magazine
		CombatEvents.reload_finished.emit(hero.data.primary_id)


# --- Helpers ------------------------------------------------------------------------------------

## Where shots leave the hero: the right-hand mount if present.
func muzzle() -> Vector3:
	var hand: Node3D = hero.get_node_or_null(^"hand_r") as Node3D
	return hand.global_position if hand != null else hero.aim_origin()


func muzzle_transform(from: Vector3, dir: Vector3) -> Transform3D:
	var up: Vector3 = Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.98 else Vector3.BACK
	return Transform3D(Basis.looking_at(dir, up), from)


## `base` rotated randomly inside a cone of half-angle `deg` (hero.rng).
func spread_dir(base: Vector3, deg: float) -> Vector3:
	if deg <= 0.0:
		return base.normalized()
	var b: Vector3 = base.normalized()
	var side: Vector3 = b.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up: Vector3 = side.cross(b).normalized()
	var r: float = deg_to_rad(deg) * sqrt(hero.rng.randf())
	var a: float = hero.rng.randf() * TAU
	return (b + (side * cos(a) + up * sin(a)) * tan(r)).normalized()


## Instant-hit ray (bullets, pellets). Returns the HitInfo on an enemy, or null.
func hitscan(from: Vector3, dir: Vector3, reach: float, mult: float, id: StringName) -> HitInfo:
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var exclude: Array[RID] = [hero.get_rid()]
	var hit: Dictionary = Combat.ray(space, from, from + dir * reach, exclude)
	if hit.is_empty():
		return null
	var collider: Object = hit["collider"]
	var enemy: Node3D = CombatRules.enemy_of(collider)
	if enemy != null and Combat.enemy_alive(enemy):
		return Combat.hit(hero, enemy, mult, id, hit["position"], dir, false, collider)
	Combat.surface(hit["position"], hit["normal"], id, collider)
	return null


## Spawn and launch a SquadProjectile scene from `from` toward `dir`.
func launch(scene: PackedScene, from: Vector3, dir: Vector3, mult: float, id: StringName, homing: Node3D = null) -> Node3D:
	var node: Node3D = spawn(scene, Transform3D(Basis.IDENTITY, from))
	if node.has_method(&"launch"):
		node.call(&"launch", hero, dir, mult, id, homing)
	return node


## Planar direction for dashes: the move input if any, else toward the aim point.
func dash_direction() -> Vector3:
	var move: Vector2 = hero.intent.move
	if move.length() > 0.2:
		var b: Basis = hero.camera_basis
		var d: Vector3 = SquadHero._flat(b.x) * move.x + SquadHero._flat(-b.z) * move.y
		if d != Vector3.ZERO:
			return d.normalized()
	var a: Vector3 = SquadHero._flat(hero.aim_point - hero.global_position)
	return a if a != Vector3.ZERO else SquadHero._flat(hero.facing_direction())


## Planar direction from the hero toward the crosshair, used for melee cones.
func melee_direction(max_angle_deg: float, reach: float) -> Vector3:
	var dir: Vector3 = SquadHero._flat(hero.aim_point - hero.global_position)
	if dir == Vector3.ZERO:
		dir = SquadHero._flat(hero.facing_direction())
	if hero.aim_assist:
		var target: Node3D = Combat.nearest_in_cone(hero, hero.global_position, dir, reach + 1.5, max_angle_deg)
		if target != null:
			var to_t: Vector3 = SquadHero._flat(target.global_position - hero.global_position)
			if to_t != Vector3.ZERO:
				dir = to_t
	return dir


## Ground point below `point` (ray down on the world layer), or `point` itself.
func ground_at(point: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = hero.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 3.0, point + Vector3.DOWN * 30.0, 1)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return point
	return hit["position"]


## The aim point clamped to `max_range` from the hero, projected to the ground.
func target_ground(max_range: float) -> Vector3:
	var p: Vector3 = hero.aim_point
	var flat: Vector3 = p - hero.global_position
	flat.y = 0.0
	if flat.length() > max_range:
		p = hero.global_position + flat.normalized() * max_range + Vector3.UP * (p.y - hero.global_position.y)
	return ground_at(p)


## Instantiate a projectile / deployable scene into the hero's world.
func spawn(scene: PackedScene, at: Transform3D) -> Node3D:
	var node: Node3D = scene.instantiate() as Node3D
	var parent: Node = hero.get_parent() if hero.get_parent() != null else hero.get_tree().current_scene
	parent.add_child(node)
	node.global_transform = at
	return node
