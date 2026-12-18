class_name OccultSystem
extends Node
## Per-level automatic occult loadout. Owns acquisition, cooldowns, target selection and real
## damage; fixed meshes and transient effects only mirror the resulting positions and events.

signal inventory_changed()
signal attack_triggered(weapon_id: StringName, at: Transform3D)

const IDS: Array[StringName] = [&"garlic_aura", &"holy_water", &"orbital_tome", &"holy_bolt"]
const TOME_SCENE: PackedScene = preload("res://game/player/OrbitalTome.tscn")
const ZONE_SCENE: PackedScene = preload("res://game/player/HolyWaterZone.tscn")
const BOLT_SCENE: PackedScene = preload("res://game/player/HolyBolt.tscn")
const PULSE_SCENE: PackedScene = preload("res://effects/occult/OccultPulse.tscn")

@export var garlic_cooldown: float = 2.4
@export var garlic_radius: float = 3.6
@export var garlic_damage: float = 8.0
@export var garlic_disarm: float = 0.55
@export var water_cooldown: float = 7.0
@export var water_range: float = 10.0
@export var tome_damage: float = 12.0
@export var tome_radius: float = 1.55
@export var tome_hit_cooldown: float = 0.65
@export var bolt_cooldown: float = 1.35
@export var bolt_range: float = 18.0
@export var bolt_damage: float = 18.0
@export var overclock_cooldown_multiplier: float = 0.65
@export var max_water_zones: int = 3

var player: FpsPlayer
var levels: Dictionary = {}
var cooldowns: Dictionary = {}
var tomes: Array[Node3D] = []
var zones: Array[Node3D] = []
var projectiles: Array[Node3D] = []
var _orbit_phase: float = 0.0
var _tome_clock: float = 0.0
var _tome_last_hits: Dictionary = {}


func _ready() -> void:
	player = get_parent() as FpsPlayer
	reset_run()


func reset_run() -> void:
	levels.clear()
	cooldowns.clear()
	for id in IDS:
		levels[id] = 0
		cooldowns[id] = 0.0
	_orbit_phase = 0.0
	_tome_clock = 0.0
	_tome_last_hits.clear()
	_clear_transients()
	inventory_changed.emit()


func level_of(id: StringName) -> int:
	return int(levels.get(id, 0))


func cooldown_of(id: StringName) -> float:
	return maxf(0.0, float(cooldowns.get(id, 0.0)))


func cooldown_duration(id: StringName) -> float:
	var base := 0.65
	match id:
		&"garlic_aura":
			base = garlic_cooldown
		&"holy_water":
			base = water_cooldown
		&"holy_bolt":
			base = bolt_cooldown
	return base * (overclock_cooldown_multiplier if _overclocked() else 1.0)


## Add or upgrade one weapon. Returns the resulting level; zero means an unknown id.
func collect(id: StringName) -> int:
	if not IDS.has(id) or player == null or not player.alive:
		return 0
	var next := mini(3, level_of(id) + 1)
	var is_new := next != level_of(id)
	levels[id] = next
	if not is_new:
		return next
	cooldowns[id] = 0.12 if id != &"orbital_tome" else 0.0
	if id == &"orbital_tome":
		_rebuild_tomes()
	inventory_changed.emit()
	CombatEvents.pickup_collected.emit(StringName("occult_%s" % id), next)
	GameState.notify(StringName("occult.%s" % id), "Occult upgraded · LV{level}", { "level": next })
	return next


static func display_name(id: StringName) -> String:
	match id:
		&"garlic_aura":
			return "Garlic Aura"
		&"holy_water":
			return "Holy Water"
		&"orbital_tome":
			return "Orbital Tome"
		&"holy_bolt":
			return "Holy Bolt"
	return "Occult"


func _physics_process(delta: float) -> void:
	if player == null or not player.alive or player.locked:
		return
	for id in IDS:
		cooldowns[id] = cooldown_of(id) - delta
	_orbit_phase = fmod(_orbit_phase + delta * 2.15, TAU)
	_update_tomes(delta)
	if level_of(&"garlic_aura") > 0 and cooldown_of(&"garlic_aura") <= 0.0:
		_fire_garlic()
	if level_of(&"holy_water") > 0 and cooldown_of(&"holy_water") <= 0.0:
		_fire_water()
	if level_of(&"holy_bolt") > 0 and cooldown_of(&"holy_bolt") <= 0.0:
		_fire_bolt()


func _fire_garlic() -> void:
	var targets := _enemies_in_range(
			garlic_radius + 0.4 * float(level_of(&"garlic_aura") - 1),
			player.global_position + Vector3.UP
	)
	if targets.is_empty():
		cooldowns[&"garlic_aura"] = 0.15
		return
	cooldowns[&"garlic_aura"] = cooldown_duration(&"garlic_aura")
	var damage := garlic_damage + 3.0 * float(level_of(&"garlic_aura") - 1)
	for enemy in targets:
		deal_hit(enemy, enemy.aim_point(), &"garlic_aura", damage)
		if enemy.has_method(&"apply_disarm"):
			enemy.call(&"apply_disarm", garlic_disarm)
	_spawn_pulse(garlic_radius + 0.4 * float(level_of(&"garlic_aura") - 1), Color("70f6d0"))
	attack_triggered.emit(&"garlic_aura", Transform3D(Basis.IDENTITY, player.global_position))


func _fire_water() -> void:
	var target := _best_target(water_range, false)
	if target == null:
		cooldowns[&"holy_water"] = 0.2
		return
	cooldowns[&"holy_water"] = cooldown_duration(&"holy_water")
	var zone := ZONE_SCENE.instantiate() as Node3D
	var parent := player.get_parent()
	if parent == null:
		zone.free()
		return
	parent.add_child(zone)
	zone.global_position = Vector3(target.global_position.x, 0.06, target.global_position.z)
	zone.call(&"configure", self, level_of(&"holy_water"))
	zones.append(zone)
	while zones.size() > max_water_zones:
		var oldest: Node3D = zones.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()
	attack_triggered.emit(&"holy_water", Transform3D(Basis.IDENTITY, zone.global_position))


func _fire_bolt() -> void:
	var target := _best_target(bolt_range, true)
	if target == null:
		cooldowns[&"holy_bolt"] = 0.12
		return
	cooldowns[&"holy_bolt"] = cooldown_duration(&"holy_bolt")
	var bolt := BOLT_SCENE.instantiate() as Node3D
	var parent := player.get_parent()
	if parent == null:
		bolt.free()
		return
	parent.add_child(bolt)
	var direction := (target.aim_point() - player.eye_position()).normalized()
	bolt.global_position = player.eye_position() + direction * 0.55
	bolt.call(
			&"configure",
			self,
			target,
			bolt_damage + 5.0 * float(level_of(&"holy_bolt") - 1),
			level_of(&"holy_bolt") - 1
	)
	projectiles.append(bolt)
	attack_triggered.emit(&"holy_bolt", bolt.global_transform)


func _rebuild_tomes() -> void:
	for tome in tomes:
		if is_instance_valid(tome):
			tome.queue_free()
	tomes.clear()
	var count := 3 if level_of(&"orbital_tome") >= 3 else 2
	for index in count:
		var tome := TOME_SCENE.instantiate() as Node3D
		player.add_child(tome)
		tomes.append(tome)
	_update_tome_transforms()


func _update_tomes(delta: float) -> void:
	if tomes.is_empty():
		return
	_update_tome_transforms()
	_tome_clock += delta
	if _tome_clock < 0.1:
		return
	_tome_clock = 0.0
	var damage := tome_damage + 4.0 * float(level_of(&"orbital_tome") - 1)
	for tome in tomes:
		if not is_instance_valid(tome):
			continue
		for node in get_tree().get_nodes_in_group(&"enemy"):
			var enemy := node as Enemy
			if enemy == null or not enemy.is_hittable():
				continue
			var target_id := enemy.get_instance_id()
			var last := float(_tome_last_hits.get(target_id, -100.0))
			if (
					Time.get_ticks_msec() / 1000.0 - last
					< tome_hit_cooldown * (overclock_cooldown_multiplier if _overclocked() else 1.0)
			):
				continue
			if tome.global_position.distance_to(enemy.aim_point()) > 0.95:
				continue
			if not _clear_line(tome.global_position, enemy.aim_point()):
				continue
			_tome_last_hits[target_id] = Time.get_ticks_msec() / 1000.0
			deal_hit(enemy, enemy.aim_point(), &"orbital_tome", damage)
			attack_triggered.emit(&"orbital_tome", tome.global_transform)


func _update_tome_transforms() -> void:
	var count := tomes.size()
	for index in count:
		var tome := tomes[index]
		if not is_instance_valid(tome):
			continue
		var angle := _orbit_phase + TAU * float(index) / float(maxi(count, 1))
		(
				tome.position
		) = Vector3(
				cos(angle) * tome_radius,
				1.25 + sin(angle * 2.0) * 0.16,
				sin(angle) * tome_radius
		)
		tome.rotation = Vector3(0.12, -angle + PI * 0.5, sin(angle) * 0.18)


func _enemies_in_range(radius: float, from: Vector3) -> Array[Enemy]:
	var result: Array[Enemy] = []
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Enemy
		if enemy == null or not enemy.is_hittable():
			continue
		if from.distance_to(enemy.aim_point()) > radius:
			continue
		if _clear_line(from, enemy.aim_point()):
			result.append(enemy)
	return result


func _best_target(max_range: float, prefer_attackers: bool) -> Enemy:
	var best: Enemy = null
	var best_score := INF
	var from := player.eye_position()
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy := node as Enemy
		if enemy == null or not enemy.is_hittable() or not _clear_line(from, enemy.aim_point()):
			continue
		var distance := from.distance_to(enemy.aim_point())
		if distance > max_range:
			continue
		var score := (
				distance
				- (
						6.0 if prefer_attackers and enemy.state in [&"windup", &"attack", &"lunge"]
						else 0.0
				)
		)
		if score < best_score:
			best_score = score
			best = enemy
	return best


func _clear_line(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Shared occult damage entry for aura, zones, tomes and bolts. Presentation never calls this.
func deal_hit(
		enemy: Enemy,
		at: Vector3,
		id: StringName,
		base_damage: float,
		travel: Vector3 = Vector3.ZERO
) -> HitInfo:
	var info := HitInfo.new()
	info.attacker = player
	info.target = enemy
	info.position = at
	(
			info.direction
	) = travel.normalized() if travel.length() > 0.01 else (at - player.eye_position()).normalized()
	info.normal = -info.direction
	info.damage = base_damage * (2.0 if _overclocked() else 1.0)
	info.weapon_id = id
	info.distance = player.global_position.distance_to(at)
	info.region = &"torso"
	return CombatRules.resolve(info, false, _overclocked())


func _overclocked() -> bool:
	return (
			player != null
			and player.has_method(&"overclock_active")
			and bool(player.call(&"overclock_active"))
	)


func _spawn_pulse(radius: float, color: Color) -> void:
	var parent := player.get_parent()
	if parent == null:
		return
	var pulse := PULSE_SCENE.instantiate() as Node3D
	parent.add_child(pulse)
	pulse.global_position = player.global_position + Vector3(0, 0.05, 0)
	pulse.call(&"configure", radius, color)


func prune_transients() -> void:
	(
			zones
	) = zones.filter(
			func(
					node: Node3D
			) -> bool: return is_instance_valid(node) and not node.is_queued_for_deletion()
	)
	(
			projectiles
	) = projectiles.filter(
			func(
					node: Node3D
			) -> bool: return is_instance_valid(node) and not node.is_queued_for_deletion()
	)


func _clear_transients() -> void:
	for list in [tomes, zones, projectiles]:
		for node in list:
			if is_instance_valid(node):
				node.queue_free()
		list.clear()


func _exit_tree() -> void:
	_clear_transients()
