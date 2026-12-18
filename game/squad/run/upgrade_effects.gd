class_name SquadUpgradeEffects
extends Node
## Trigger-type upgrade effects (docs/design.md §6): repair script, chain lightning, burst pack and
## mirror clone. Stat upgrades (attack speed, crit, move speed, shield, jumps, leech, cooldown,
## burst rate) are read by SquadHero.stat() through UpgradeCatalog.modifier().
## Subscribes to CombatEvents.hit_landed / enemy_killed. Every extra hit builds a HitInfo with
## the hero as attacker and goes through CombatRules.resolve(); hits from these effects never
## trigger chain lightning, burst pack or clone copies again.

const CHAIN_ID := &"chain_lightning"
const BURST_ID := &"burst_pack"
const CLONE_ID := &"mirror_clone"
const EFFECT_WEAPONS: Array[StringName] = [CHAIN_ID, BURST_ID, CLONE_ID]

## Ghost that follows the hero while a mirror clone is active (presentation only).
@export var clone_scene: PackedScene
@export var enabled: bool = true

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Checks only: when >= 0 every proc roll returns this value instead of rng.randf().
var forced_roll: float = -1.0
## Effect clock in seconds (advanced in _physics_process; tests may call tick()).
var now: float = 0.0
## hero instance id -> time of the next clone.
var _next_clone: Dictionary = {}
## hero instance id -> time the active clone ends.
var _clone_until: Dictionary = {}
var _clone_nodes: Dictionary = {}
## Burst pack explosions queued by kills: [hero, center, radius].
var _pending_bursts: Array = []


func _ready() -> void:
	CombatEvents.hit_landed.connect(_on_hit_landed)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)


func _physics_process(delta: float) -> void:
	tick(delta)


## Drops the clones, clone timers and pending bursts of a finished attempt (RunFlow.clear_for_retry).
func reset() -> void:
	_pending_bursts = []
	for ghost: Variant in _clone_nodes.values():
		if ghost is Node and is_instance_valid(ghost):
			(ghost as Node).queue_free()
	_clone_nodes.clear()
	_clone_until.clear()
	_next_clone.clear()


func tick(delta: float) -> void:
	now += delta
	if not _pending_bursts.is_empty():
		var queue: Array = _pending_bursts
		_pending_bursts = []
		for item in queue:
			_explode(item[0] as SquadHero, item[1] as Vector3, float(item[2]))
	if not enabled or not is_inside_tree():
		return
	var t: SquadUpgradeTable = UpgradeCatalog.table()
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as SquadHero
		if hero == null:
			continue
		var id: int = hero.get_instance_id()
		var clones: int = int(UpgradeCatalog.modifier(stacks_of(hero), &"clone_count"))
		if clones <= 0 or not hero.is_alive() or hero.is_downed():
			_next_clone.erase(id)
			continue
		if not _next_clone.has(id):
			_next_clone[id] = now + t.clone_interval
		if now >= float(_next_clone[id]):
			_next_clone[id] = now + t.clone_interval
			_start_clone(hero, t.clone_duration)
	for id in _clone_until.keys():
		if now >= float(_clone_until[id]):
			_clone_until.erase(id)
			var ghost: Node = _clone_nodes.get(id) as Node
			_clone_nodes.erase(id)
			if ghost != null and is_instance_valid(ghost):
				ghost.queue_free()


static func stacks_of(hero: Node) -> Dictionary:
	if hero != null and hero.has_method(&"upgrade_stacks_dict"):
		return hero.call(&"upgrade_stacks_dict")
	return {}


func clone_active(hero: Node) -> bool:
	return hero != null and _clone_until.has(hero.get_instance_id())


## Seconds until the hero's next clone (HUD); -1 without the upgrade.
func clone_wait(hero: Node) -> float:
	if hero == null or not _next_clone.has(hero.get_instance_id()):
		return -1.0
	return maxf(float(_next_clone[hero.get_instance_id()]) - now, 0.0)


func _start_clone(hero: SquadHero, duration: float) -> void:
	var id: int = hero.get_instance_id()
	_clone_until[id] = now + duration
	if clone_scene == null or _clone_nodes.has(id):
		return
	var ghost: Node3D = clone_scene.instantiate() as Node3D
	if ghost == null:
		return
	add_child(ghost)
	if ghost.has_method(&"follow"):
		ghost.call(&"follow", hero)
	_clone_nodes[id] = ghost


func _on_hit_landed(info: HitInfo) -> void:
	if not enabled or info == null:
		return
	var hero := info.attacker as SquadHero
	if hero == null or EFFECT_WEAPONS.has(info.weapon_id):
		return
	var stacks: Dictionary = stacks_of(hero)
	if stacks.is_empty():
		return
	var t: SquadUpgradeTable = UpgradeCatalog.table()
	var chance: float = UpgradeCatalog.modifier(stacks, &"chain_chance")
	if chance > 0.0 and _roll() < chance:
		var bounces: int = int(UpgradeCatalog.modifier(stacks, &"chain_bounces"))
		_chain(hero, info, bounces, hero.current_damage() * t.chain_damage, t.chain_range)
	if clone_active(hero) and hero.data != null and info.weapon_id == hero.data.primary_id \
			and not info.killed and SquadCombat.enemy_alive(info.target):
		var copies: float = UpgradeCatalog.modifier(stacks, &"clone_count")
		deal(hero, info.target, info.damage * t.clone_damage * copies, CLONE_ID, info.position)


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if not enabled or info == null:
		return
	var hero := info.attacker as SquadHero
	if hero == null:
		return
	var stacks: Dictionary = stacks_of(hero)
	if stacks.is_empty():
		return
	var repair: float = UpgradeCatalog.modifier(stacks, &"repair")
	if repair > 0.0:
		hero.heal(hero.max_health() * repair, &"repair_script")
	var radius: float = UpgradeCatalog.modifier(stacks, &"burst_radius")
	if radius > 0.0 and info.weapon_id != BURST_ID:
		var center: Vector3 = enemy.global_position if is_instance_valid(enemy) else info.position
		_pending_bursts.append([hero, center, radius])


func _chain(hero: SquadHero, info: HitInfo, bounces: int, damage: float, reach: float) -> void:
	var from: Vector3 = info.position
	var hit_list: Array[Node3D] = [info.target]
	for i in bounces:
		var best: Node3D = null
		var best_d: float = reach
		for e in SquadCombat.enemies(hero.get_tree()):
			if hit_list.has(e):
				continue
			var d: float = SquadCombat.enemy_point(e).distance_to(from)
			if d <= best_d:
				best_d = d
				best = e
		if best == null:
			return
		hit_list.append(best)
		var p: Vector3 = SquadCombat.enemy_point(best)
		deal(hero, best, damage, CHAIN_ID, p, p - from)
		from = p


func _explode(hero: SquadHero, center: Vector3, radius: float) -> void:
	if hero == null or not is_instance_valid(hero) or not hero.is_inside_tree():
		return
	var damage: float = hero.current_damage() * UpgradeCatalog.table().burst_damage
	CombatEvents.explosion.emit(center, radius)
	for e in SquadCombat.enemies_near(hero.get_tree(), center, radius):
		var p: Vector3 = SquadCombat.enemy_point(e)
		deal(hero, e, damage, BURST_ID, p, p - center)


func _roll() -> float:
	return forced_roll if forced_roll >= 0.0 else rng.randf()


## One effect hit: no crit roll, straight through CombatRules.resolve().
func deal(hero: SquadHero, target: Node3D, damage: float, weapon_id: StringName, position: Vector3, direction: Vector3 = Vector3.ZERO) -> HitInfo:
	var info := HitInfo.new()
	info.attacker = hero
	info.target = target
	info.position = position
	var dir: Vector3 = direction if direction.length() > 0.001 else position - hero.global_position
	info.direction = dir.normalized() if dir.length() > 0.001 else Vector3.FORWARD
	info.normal = -info.direction
	info.damage = damage
	info.weapon_id = weapon_id
	info.distance = hero.global_position.distance_to(position)
	return CombatRules.resolve(info, false, hero.is_overclocked())
