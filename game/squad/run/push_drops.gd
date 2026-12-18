class_name SquadPushDrops
extends Node
## Push-forward drops (D-36, docs/design.md §6 "推进式掉落与遭遇脉冲"): kills drop 修复芯 (health)
## and 超频芯 (burst) cores near the kill; a hero walking over one takes it; untaken cores blink
## and expire. Judgement only: this node rolls drops, credits heroes and emits the SquadEvents
## pickup_* signals. PushCore scenes only animate and report contact / expiry back here.
## Child of RunSystems (the RunFlow root). It acts only while RunFlow is on a map (landing,
## playing, arena) and the economy counts kills, so RunFlow needs no extra switch.
## Values come from the "推进与节奏（小队）" tuning group (push.*), read at each use.
## Random streams derive from SquadRunState.run_seed (0 = random) with fixed salts; drop rolls
## and scatter use separate streams so the push.auto_credit control condition (no scatter) rolls
## exactly the same drops as the contact condition for the same seed and kill order.

const SALT: int = 0x5055_5348
const SCATTER_SALT: int = 0x5343_4154
const KIND_HEALTH: StringName = &"health"
const KIND_BURST: StringName = &"burst"
const BURST_MAX: float = 100.0

@export var core_scene: PackedScene
## Node that holds dropped cores (RunSystems/Objects, cleared by RunFlow on map change).
@export var core_parent_path: NodePath
## Health cores a boss drops on each phase change (guardian and algorithm).
@export var boss_phase_cores: int = 2
## Upper bound of the small-enemy drop chance.
@export var small_chance_cap: float = 0.9
## Horizontal distance of a single core from the kill point (m).
@export var single_scatter: Vector2 = Vector2(0.3, 0.9)
## Horizontal distance of each core of a multi-core drop from the kill point (m).
@export var multi_scatter: Vector2 = Vector2(0.8, 1.7)
## Boss phase-change cores land this far (m) beyond the boss body radius, in an arc that faces
## the player hero (D36-TUNE: inside the 4 m guardian body 0 of 60 cores were ever reachable).
@export var boss_ring_margin: Vector2 = Vector2(1.5, 3.5)
## Half-width (radians) of the arc toward the player in which boss phase cores land.
@export var boss_ring_arc: float = 0.9
## Body radius (m) used when the boss has no CollisionShape3D named Body with a radius.
@export var boss_body_fallback: float = 4.0
## push.bot_yield: the hurt player (below this health ratio) has first claim on 修复芯 within
## `yield_distance` metres; AI teammates leave those cores alone.
@export var yield_health: float = 0.6
@export var yield_distance: float = 12.0
## When true (game), drops need the parent RunFlow on a map. Bare check fields switch it off.
@export var require_flow: bool = true

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var scatter_rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Pickup counter of the current run attempt (reset by run_started).
var counter: int = 0
## Seed the streams were derived from (0 when randomized).
var seed_used: int = 0
## Source of the core being spawned right now (&"kill_small", &"kill_medium", &"kill_large",
## &"boss_phase"). Set before pickup_spawned is emitted, so a subscriber can read it when the
## pickup node is null (push.auto_credit control condition). Ground cores also carry `source`.
var last_source: StringName = &""
var _run_state: Node


func _enter_tree() -> void:
	add_to_group(&"push_drops")


func _ready() -> void:
	reseed(0)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	SquadEvents.boss_phase.connect(_on_boss_phase)
	SquadEvents.run_started.connect(_on_run_started)
	SquadEvents.map_started.connect(_on_map_started)
	SquadEvents.run_failed.connect(_on_run_end)
	SquadEvents.run_won.connect(_on_run_end)


# --- State --------------------------------------------------------------------------------------


func run_state() -> Node:
	if _run_state == null or not is_instance_valid(_run_state):
		_run_state = get_tree().get_first_node_in_group(&"run_state") if is_inside_tree() else null
	return _run_state


## Derive both random streams from a run seed; 0 randomizes them.
func reseed(run_seed: int) -> void:
	seed_used = run_seed
	if run_seed == 0:
		rng.randomize()
		scatter_rng.randomize()
	else:
		rng.seed = run_seed ^ SALT
		scatter_rng.seed = run_seed ^ SCATTER_SALT


## "<run_id>:p<n>", with "local" while the run has no id. Unique within one run attempt.
func next_id() -> StringName:
	counter += 1
	return StringName("%s:p%d" % [run_prefix(), counter])


func run_prefix() -> String:
	var rs: Node = run_state()
	var id: String = str(rs.get(&"run_id")) if rs != null and rs.get(&"run_id") != null else ""
	return id if not id.is_empty() else "local"


## True while kills may drop cores: RunFlow is on a map and the economy counts kills.
func is_live() -> bool:
	if not require_flow:
		return true
	var flow: SquadRunFlow = get_parent() as SquadRunFlow
	if flow == null:
		return true
	if flow.economy != null and not flow.economy.active:
		return false
	return (
			flow.state
			in [SquadRunFlow.State.LANDING, SquadRunFlow.State.PLAYING, SquadRunFlow.State.ARENA]
	)


func enabled() -> bool:
	return tuned(&"push.enabled", 1.0) >= 0.5


func auto_credit() -> bool:
	return tuned(&"push.auto_credit", 0.0) >= 0.5


func pickup_radius() -> float:
	return tuned(&"push.pickup_radius", 1.3)


func core_value(kind: StringName) -> float:
	if kind == KIND_BURST:
		return tuned(&"push.burst_core_value", 12.0)
	return tuned(&"push.health_core_value", 8.0)


## The player hero (non-bot), or null.
func player_hero() -> SquadHero:
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero: SquadHero = node as SquadHero
		if hero != null and not hero.is_bot:
			return hero
	return null


## Missing health of the player hero as a 0..1 ratio (0 without a player hero).
func player_missing_ratio() -> float:
	var hero: SquadHero = player_hero()
	if hero == null:
		return 0.0
	return clampf(1.0 - hero.health / maxf(hero.max_health(), 1.0), 0.0, 1.0)


# --- Drop rules ---------------------------------------------------------------------------------

## Small enemy: base + need × missing ratio, × melee bonus on melee kills, capped.
func small_chance(missing_ratio: float, melee: bool) -> float:
	var p: float = (
			tuned(&"push.small_drop_base", 0.1)
			+ tuned(&"push.small_drop_need", 0.5) * clampf(missing_ratio, 0.0, 1.0)
	)
	if melee:
		p *= tuned(&"push.melee_drop_bonus", 1.5)
	return clampf(p, 0.0, small_chance_cap)


## Cores a kill drops: {"health": n, "burst": m}. Small kills roll the drop stream once.
func drops_for(size_class: StringName, melee: bool, missing_ratio: float) -> Dictionary:
	var health: int = 0
	var burst: int = 0
	match size_class:
		&"small":
			if rng.randf() < small_chance(missing_ratio, melee):
				health = 1
		&"medium":
			health = maxi(int(round(tuned(&"push.medium_cores", 1.0))), 0)
			burst = 1 if melee else 0
		&"large":
			health = maxi(int(round(tuned(&"push.large_cores", 3.0))), 0)
			burst = 1
	return { "health": health, "burst": burst }


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	# SquadEnemy leaves its groups before enemy_killed; squad enemies carry spawn_cost.
	if enemy == null or not is_instance_valid(enemy) or enemy.get(&"spawn_cost") == null:
		return
	if not is_live() or not enabled():
		return
	var size_class: StringName = StringName(str(enemy.get(&"size_class")))
	if size_class == &"boss":
		return # Bosses drop on phase changes; their kill ends the node or the run.
	var melee: bool = info != null and info.is_melee
	var plan: Dictionary = drops_for(size_class, melee, player_missing_ratio())
	spawn_set(
			int(plan["health"]),
			int(plan["burst"]),
			enemy.global_position,
			StringName("kill_%s" % size_class)
	)


func _on_boss_phase(boss: Node3D, _phase: int) -> void:
	if boss == null or not is_instance_valid(boss) or not is_live() or not enabled():
		return
	if tuned(&"push.boss_ring", 1.0) < 0.5:
		# Control condition: the pre-D36-TUNE scatter around the boss centre.
		spawn_set(boss_phase_cores, 0, boss.global_position, &"boss_phase")
		return
	for offset in boss_ring_offsets(boss, boss_phase_cores):
		spawn_drop(KIND_HEALTH, boss.global_position, offset, &"boss_phase")


## Landing offsets (from the boss origin) for `count` phase cores: outside the boss body, spread
## over an arc that faces the player hero (any direction without one), snapped onto the boss
## map's navigation mesh when the current map has one so the spot is walkable.
func boss_ring_offsets(boss: Node3D, count: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if count <= 0:
		return out
	var centre: Vector3 = boss.global_position
	var body: float = boss_body_radius(boss)
	var facing: float = scatter_rng.randf() * TAU
	var hero: SquadHero = player_hero()
	if hero != null and is_instance_valid(hero):
		var to_hero: Vector3 = hero.global_position - centre
		if Vector2(to_hero.x, to_hero.z).length() > 0.1:
			facing = atan2(to_hero.z, to_hero.x)
	var nav: RID = _nav_map()
	for i in count:
		var k: float = 0.0 if count == 1 else float(i) / float(count - 1) * 2.0 - 1.0
		var angle: float = facing + k * boss_ring_arc + scatter_rng.randf_range(-0.15, 0.15)
		var dist: float = body + scatter_rng.randf_range(boss_ring_margin.x, boss_ring_margin.y)
		var spot: Vector3 = centre + Vector3(cos(angle), 0.0, sin(angle)) * dist
		if nav.is_valid() and NavigationServer3D.map_get_iteration_id(nav) > 0:
			var snapped: Vector3 = NavigationServer3D.map_get_closest_point(nav, spot)
			# Keep the snap only if it stays clear of the body; otherwise trust the ring spot.
			if Vector2(snapped.x - centre.x, snapped.z - centre.z).length() >= body + 0.5:
				spot = snapped
		out.append(spot - centre)
	return out


## Horizontal body radius (m) of a boss: its Body capsule / cylinder / sphere, else the fallback.
func boss_body_radius(boss: Node3D) -> float:
	var shape_node: CollisionShape3D = boss.get_node_or_null(^"Body") as CollisionShape3D
	if shape_node != null and shape_node.shape != null:
		var r: Variant = shape_node.shape.get(&"radius")
		if typeof(r) == TYPE_FLOAT or typeof(r) == TYPE_INT:
			return float(r)
	return boss_body_fallback


## Navigation map of the current squad map's regular region (invalid RID when there is none).
func _nav_map() -> RID:
	var flow: Node = get_parent()
	var map: Node = flow.get(&"map_root") as Node if flow != null and flow.get(&"map_root") != null else null
	if map == null or not map.has_method(&"navigation_region"):
		return RID()
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D
	return region.get_navigation_map() if region != null else RID()


## Spawn `health` + `burst` cores around `at` (the kill point).
func spawn_set(health: int, burst: int, at: Vector3, source: StringName) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var total: int = health + burst
	if total <= 0:
		return out
	var start_angle: float = scatter_rng.randf() * TAU
	for i in total:
		var kind: StringName = KIND_HEALTH if i < health else KIND_BURST
		var span: Vector2 = single_scatter if total == 1 else multi_scatter
		var angle: float = (
				start_angle
				+ TAU * float(i) / float(total)
				+ scatter_rng.randf_range(-0.3, 0.3)
		)
		var dist: float = scatter_rng.randf_range(span.x, span.y)
		var offset: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * dist
		var core: Node3D = spawn_drop(kind, at, offset, source)
		if core != null:
			out.append(core)
	return out


## One core of `kind` from `at` toward `at + offset`. With push.auto_credit it credits the player
## hero at once (spawned + taken, mode auto) and returns null.
func spawn_drop(kind: StringName, at: Vector3, offset: Vector3, source: StringName) -> Node3D:
	var value: float = core_value(kind)
	var id: StringName = next_id()
	last_source = source
	if auto_credit() or core_scene == null:
		SquadEvents.pickup_spawned.emit(null, id, kind, value, at)
		var hero: SquadHero = player_hero()
		var got: float = credit(hero, kind, value) if hero != null else 0.0
		SquadEvents.pickup_taken.emit(id, kind, hero, got, &"auto")
		return null
	var core: Node3D = core_scene.instantiate() as Node3D
	core.set(&"kind", String(kind))
	core.set(&"value", value)
	core.set(&"pickup_id", id)
	core.set(&"source", source)
	core.set(&"lifetime", tuned(&"push.core_lifetime", 6.0))
	core.set(&"drops", self)
	var parent: Node = (
			get_node_or_null(core_parent_path) if not core_parent_path.is_empty()
			else null
	)
	if parent == null:
		parent = self
	parent.add_child(core)
	core.global_position = at
	core.call(&"launch", at + offset)
	SquadEvents.pickup_spawned.emit(core, id, kind, value, core.get(&"land_position") as Vector3)
	return core


# --- Taking and expiry --------------------------------------------------------------------------

## Apply a core to a hero; returns the amount actually applied (0 = the core stays).
## Health: heal value % of max health. Burst: add_burst(value) unless full or overclocked.
func credit(hero: SquadHero, kind: StringName, value: float) -> float:
	if hero == null or not is_instance_valid(hero) or not hero.is_alive() or hero.is_downed():
		return 0.0
	if kind == KIND_HEALTH:
		return hero.heal(hero.max_health() * value / 100.0, &"push_core")
	if hero.is_overclocked() or hero.burst_value() >= BURST_MAX:
		return 0.0
	var before: float = hero.burst_value()
	hero.add_burst(value)
	return hero.burst_value() - before


## A PushCore reports a hero in reach; true when the hero took it (pickup_taken emitted).
func try_take(core: Node3D, hero: Node3D) -> bool:
	if core == null or not is_instance_valid(core) or not bool(core.call(&"is_available")):
		return false
	if reserved_for_player(core, hero):
		return false
	var kind: StringName = StringName(str(core.get(&"kind")))
	var got: float = credit(hero as SquadHero, kind, float(core.get(&"value")))
	if got <= 0.0:
		return false
	SquadEvents.pickup_taken.emit(
			StringName(str(core.get(&"pickup_id"))),
			kind,
			hero,
			got,
			&"contact"
	)
	return true


## D36-TUNE (push.bot_yield, X3): while the player hero is below `yield_health` and within
## `yield_distance` of a 修复芯, that core is reserved for the player: AI teammates neither walk to
## it nor consume it on contact. Burst cores and the player's own pickups are never reserved.
func reserved_for_player(core: Node3D, hero: Node3D) -> bool:
	if core == null or not is_instance_valid(core) or StringName(str(core.get(&"kind"))) != KIND_HEALTH:
		return false
	var taker: SquadHero = hero as SquadHero
	if taker == null or not taker.is_bot or tuned(&"push.bot_yield", 1.0) < 0.5:
		return false
	var player: SquadHero = player_hero()
	if player == null or not is_instance_valid(player) or not player.is_alive() or player.is_downed():
		return false
	if player.health >= player.max_health() * yield_health:
		return false
	var d: Vector3 = player.global_position - core.global_position
	return Vector2(d.x, d.z).length() <= yield_distance


## A PushCore ran out of time.
func core_expired(core: Node3D) -> void:
	if core == null or not is_instance_valid(core):
		return
	SquadEvents.pickup_expired.emit(
			StringName(str(core.get(&"pickup_id"))),
			StringName(str(core.get(&"kind"))),
			core.global_position
	)


## Remove every core still on the ground without pickup_expired: a map change or the end of the
## run is not a missed chance, and the encounter trace would otherwise log it as an expiry.
func clear_cores() -> void:
	for node in get_tree().get_nodes_in_group(&"push_core"):
		if node.has_method(&"retire"):
			node.call(&"retire")


func _on_run_started(_ids: Array[StringName], _difficulty: StringName) -> void:
	counter = 0
	var rs: Node = run_state()
	reseed(int(rs.get(&"run_seed")) if rs != null and rs.get(&"run_seed") != null else 0)
	clear_cores()


func _on_map_started(_index: int, _map_id: StringName) -> void:
	clear_cores()


func _on_run_end(_stats: Dictionary) -> void:
	clear_cores()


# --- Tuning -------------------------------------------------------------------------------------

## GameTuning value of `key` (marked applied), or `fallback` when the table does not declare it:
## the generated GameTuning has no has_key() and returns 0 for undeclared keys.
## Integer fields (push.enabled, push.auto_credit, push.*_cores) are read with int_value().
func tuned(key: StringName, fallback: float) -> float:
	var tuning: Node = get_node_or_null(^"/root/GameTuning")
	var type: String = _declared_type(key)
	if tuning == null or not tuning.has_method(&"number_value") or type.is_empty():
		return fallback
	var v: Variant = tuning.call(&"int_value" if type == "integer" else &"number_value", key)
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return fallback
	if tuning.has_method(&"value_token") and tuning.has_method(&"mark_applied"):
		tuning.call(&"mark_applied", key, tuning.call(&"value_token", key))
	return float(v)


static var _types: Dictionary = {}
static var _types_loaded: bool = false


## Declared type ("number" / "integer") of a key in res://tuning/gameplay.json, "" if undeclared.
static func _declared_type(key: StringName) -> String:
	if not _types_loaded:
		_types_loaded = true
		var table: JSON = (
				load(
						"res://tuning/gameplay.json"
				) as JSON if ResourceLoader.exists("res://tuning/gameplay.json")
				else null
		)
		if table != null and table.data is Dictionary:
			var fields: Variant = (table.data as Dictionary).get("fields")
			if fields is Array:
				for field: Variant in fields as Array:
					if field is Dictionary and (field as Dictionary).has("key"):
						(
								_types[StringName(str((field as Dictionary)["key"]))]
						) = str((field as Dictionary).get("type", "number"))
	return str(_types.get(key, ""))
