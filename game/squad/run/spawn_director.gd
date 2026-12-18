class_name SquadSpawnDirector
extends Node3D
## Point-buy spawn director (docs/design.md §6). Earns points_per_second × coeff points per second
## (× charge_multiplier while a teleporter charges), and buys enemies from the spawn table at
## walkable points 25-45 m from the squad that no hero camera can see. Caps the number alive
## (alive_cap; low quality: alive_cap_low_quality) and per-type limits from EnemyDef. On the first
## map of a run only small enemies spawn during the first small_only_seconds.
## Spawned enemies are instantiated scenes added under `enemy_parent`; setup(coeff, map) is called
## before they enter the tree.
##
## Encounter pulse (D-36, Booth 2009: build-up, peak, relax): while a map plays and no teleporter
## charges, the director cycles build (income × build_income_mult) → peak (× pace.peak_mult) →
## relax (× relax_income_mult, no large enemies) → build. When the peak timer runs out spawning
## ends (relax income, no large enemies) but the phase stays `peak` while the player hero still
## has relax_defer_count enemies within relax_defer_radius or a pending telegraph lands there, for
## at most relax_defer_max seconds (`relax_deferred` counts up; the relax timer has not started).
## Charging (`charge`) and the final arena (`arena`) override the
## pulse with the old income rules; `idle` while inactive. pace.relax_seconds = 0 turns the pulse
## off (phase stays `peak`, income × 1.0). Every phase change and every pace_report_seconds emit
## SquadEvents.pace_changed(phase, intensity).
## Reproducible rolls: begin_map seeds `rng` (enemy types and pack sizes) with
## run_seed ^ 0x50414345 ^ map_index and `place_rng` (positions) from the same value with a second
## salt, so view-dependent spawn point searches never shift the enemy type sequence.
## run_seed 0 keeps randomize().

const PHASE_IDLE := &"idle"
const PHASE_BUILD := &"build"
const PHASE_PEAK := &"peak"
const PHASE_RELAX := &"relax"
const PHASE_CHARGE := &"charge"
const PHASE_ARENA := &"arena"
const SEED_SALT := 0x50414345
const PLACE_SALT := 0x504C4143
## Intensity = alive enemy points / (income without the pulse multiplier × this many seconds).
const INTENSITY_SECONDS := 20.0
## Fallbacks when GameTuning does not declare the pace.* keys.
const PACE_DEFAULTS := {
	&"pace.build_seconds": 25.0, &"pace.peak_seconds": 35.0,
	&"pace.relax_seconds": 14.0, &"pace.peak_mult": 1.6,
}

@export var tuning: SquadRunTuning
@export var table: SquadSpawnTable
## Parent for spawned enemies; defaults to this node.
@export var enemy_parent_path: NodePath
@export var active: bool = false
## Low-quality alive cap (25 instead of 40).
@export var low_quality: bool = false
## Physics layers that count as walkable ground for spawn probes.
@export_flags_3d_physics var ground_mask: int = 1
## Candidate spawn points tried per purchase.
@export var spawn_attempts: int = 12
@export_group("Encounter pulse")
## Income multiplier during build-up (fixed, not in the tuning panel).
@export var build_income_mult: float = 0.8
## Income multiplier during relax (fixed, not in the tuning panel).
@export var relax_income_mult: float = 0.2
## Relax waits while this many alive enemies are within relax_defer_radius of the player hero.
@export var relax_defer_count: int = 4
@export var relax_defer_radius: float = 20.0
## Longest relax deferral; relax starts after it anyway.
@export var relax_defer_max: float = 15.0
## Period of the repeated pace_changed report while the phase stays the same.
@export var pace_report_seconds: float = 2.0
@export_group("")

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Spawn positions, pack offsets and wave angles (separate stream, see the class notes).
var place_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var points: float = 0.0
## True while a teleporter charges (income × charge_multiplier, larger per-type limits).
var charging: bool = false
## True in the final arena (income × arena_multiplier).
var arena: bool = false
## Seconds since the director started on this map.
var map_time: float = 0.0
## True on the first map of the run (small-only opening window applies).
var first_map: bool = true
## Statistics for checks and HUD debugging.
var spent_points: float = 0.0
var earned_points: float = 0.0
var spawned_count: int = 0
## Enemies spawned on the current map (reset by begin_map); seeds each enemy's stream (D-36 replay).
var _map_spawns: int = 0
## Every spawn: {"time", "cost", "position", "small", "distance", "visible"}.
var spawn_log: Array[Dictionary] = []
var record_log: bool = false
## Optional Markers/SpawnZone_* nodes (Node3D, meta `radius`) that bias candidate points.
var spawn_zones: Array[Node3D] = []
## Current pace phase (PHASE_*), seconds left in a timed phase (0 while relax is deferred or the
## phase is untimed) and seconds relax has been deferred after the peak timer ran out.
var phase: StringName = PHASE_IDLE
var phase_left: float = 0.0
var relax_deferred: float = 0.0
## True while pace.relax_seconds = 0 (control condition: constant income, phase `peak`).
var pulse_off: bool = false
## Seed actually used by the last begin_map (0 = randomized).
var map_seed: int = 0

var _alive: Array[Node3D] = []
var _tick_left: float = 0.0
var _peak_mult: float = 1.6
var _report_left: float = 0.0
var _defer_check_left: float = 0.0
## Pending telegraphs seen during the peak: [enemy, until (map_time), position, radius].
var _telegraphs: Array[Array] = []
var _max_cost_table: SquadSpawnTable = null
var _max_cost_all: float = -1.0
var _max_cost_relax: float = -1.0
## Rolled pack waiting for a spawn point: a failed (view-dependent) point search keeps the roll,
## so the enemy type order only depends on the seed, time and kills.
var _pending_entry: SquadSpawnEntry = null
var _pending_count: int = 0

static var _tuning_keys: Dictionary = {}
static var _tuning_keys_loaded: bool = false


func _enter_tree() -> void:
	add_to_group(&"spawn_director")


func _ready() -> void:
	if tuning == null:
		tuning = SquadRunTuning.new()
	rng.randomize()
	place_rng.randomize()
	if not SquadEvents.telegraph.is_connected(_on_telegraph):
		SquadEvents.telegraph.connect(_on_telegraph)


func enemy_parent() -> Node:
	var parent: Node = get_node_or_null(enemy_parent_path) if not enemy_parent_path.is_empty() else null
	return parent if parent != null else self


## Start a map: clears points and the opening timer, seeds the rolls and starts the pulse (build
## from now on; `arena` when the arena flag is already set).
func begin_map(is_first_map: bool, zones: Array[Node3D] = []) -> void:
	points = 0.0
	map_time = 0.0
	charging = false
	first_map = is_first_map
	spawn_zones = zones
	_alive.clear()
	_pending_entry = null
	_map_spawns = 0
	_seed_rolls()
	_max_cost_all = -1.0
	_max_cost_relax = -1.0
	active = true
	_peak_mult = _pace(&"pace.peak_mult")
	_start_pulse()


func _seed_rolls() -> void:
	var rs: SquadRunState = _run_state()
	var run_seed: int = rs.run_seed if rs != null else 0
	if run_seed == 0:
		map_seed = 0
		rng.randomize()
		place_rng.randomize()
		return
	map_seed = run_seed ^ SEED_SALT ^ _map_index()
	rng.seed = map_seed
	place_rng.seed = map_seed ^ PLACE_SALT


func alive_cap() -> int:
	return tuning.alive_cap_low_quality if low_quality else tuning.alive_cap


func alive_count() -> int:
	_prune()
	return _alive.size()


func alive_enemies() -> Array[Node3D]:
	_prune()
	return _alive.duplicate()


func small_only() -> bool:
	return first_map and map_time < tuning.small_only_seconds


func income_per_second() -> float:
	return base_income_per_second() * pace_multiplier()


## Income under the charge / arena rules, without the pulse multiplier.
func base_income_per_second() -> float:
	var mult: float = 1.0
	if charging:
		mult = tuning.charge_multiplier
	if arena:
		mult = tuning.arena_multiplier
	return tuning.points_per_second * _coeff() * mult


## Pulse income multiplier of the current phase (1.0 outside build / peak / relax).
func pace_multiplier() -> float:
	if charging or arena or pulse_off:
		return 1.0
	match phase:
		PHASE_BUILD:
			return build_income_mult
		PHASE_PEAK:
			return relax_income_mult if peak_fading() else _peak_mult
		PHASE_RELAX:
			return relax_income_mult
	return 1.0


## True after the peak timer ran out while relax is deferred (spawning has ended).
func peak_fading() -> bool:
	return phase == PHASE_PEAK and not pulse_off and phase_left <= 0.0


## True while the director must not buy large enemies (relax and a fading peak).
func large_blocked() -> bool:
	return (phase == PHASE_RELAX or peak_fading()) and not (charging or arena or pulse_off)


## Alive enemy points / (income without the pulse × INTENSITY_SECONDS), clamped to 0..1.
func intensity() -> float:
	_prune()
	var alive_points: float = 0.0
	for e in _alive:
		var cost: Variant = e.get(&"spawn_cost")
		alive_points += float(cost) if cost != null else 0.0
	var denom: float = base_income_per_second() * INTENSITY_SECONDS
	if denom <= 0.0:
		return 1.0 if alive_points > 0.0 else 0.0
	return clampf(alive_points / denom, 0.0, 1.0)


func _physics_process(delta: float) -> void:
	if not active:
		if phase != PHASE_IDLE:
			_set_phase(PHASE_IDLE, 0.0)
		return
	map_time += delta
	_pace_step(delta)
	var income: float = income_per_second()
	var gain: float = income * delta
	points += gain
	earned_points += gain
	points = minf(points, income * tuning.max_bank_seconds + _max_cost())
	_report_left -= delta
	if _report_left <= 0.0:
		_report_left = pace_report_seconds
		if pulse_off and _pace(&"pace.relax_seconds") > 0.0 and not (charging or arena):
			pulse_off = false
			_enter_build()
		else:
			SquadEvents.pace_changed.emit(phase, intensity())
	_tick_left -= delta
	if _tick_left > 0.0:
		return
	_tick_left = tuning.director_tick_seconds
	_peak_mult = _pace(&"pace.peak_mult")
	_spend()


# --- Encounter pulse ---------------------------------------------------------------------------

func _start_pulse() -> void:
	if arena:
		_set_phase(PHASE_ARENA, 0.0)
	elif charging:
		_set_phase(PHASE_CHARGE, 0.0)
	else:
		pulse_off = false
		_enter_build()


func _pace_step(delta: float) -> void:
	if arena or charging:
		var override: StringName = PHASE_ARENA if arena else PHASE_CHARGE
		if phase != override:
			_set_phase(override, 0.0)
		return
	if phase == PHASE_CHARGE or phase == PHASE_ARENA or phase == PHASE_IDLE:
		_enter_build()
		return
	if pulse_off:
		return
	match phase:
		PHASE_BUILD:
			phase_left -= delta
			if phase_left <= 0.0:
				_enter_peak()
		PHASE_RELAX:
			phase_left -= delta
			if phase_left <= 0.0:
				_enter_build()
		PHASE_PEAK:
			if phase_left > 0.0:
				phase_left -= delta
				if phase_left > 0.0:
					return
				phase_left = 0.0
				_defer_check_left = 0.0
			else:
				relax_deferred += delta
			if relax_deferred >= relax_defer_max:
				_enter_relax()
				return
			_defer_check_left -= delta
			if _defer_check_left <= 0.0:
				_defer_check_left = tuning.director_tick_seconds
				if not relax_blocked():
					_enter_relax()


## Build-up; with pace.relax_seconds = 0 the pulse switches off instead (constant `peak`).
func _enter_build() -> void:
	if _pace(&"pace.relax_seconds") <= 0.0:
		_enter_pulse_off()
		return
	_set_phase(PHASE_BUILD, _pace(&"pace.build_seconds"))


func _enter_peak() -> void:
	_peak_mult = _pace(&"pace.peak_mult")
	_set_phase(PHASE_PEAK, _pace(&"pace.peak_seconds"))


func _enter_relax() -> void:
	var seconds: float = _pace(&"pace.relax_seconds")
	if seconds <= 0.0:
		_enter_pulse_off()
		return
	_set_phase(PHASE_RELAX, seconds)


func _enter_pulse_off() -> void:
	pulse_off = true
	_set_phase(PHASE_PEAK, 0.0)


func _set_phase(value: StringName, seconds: float) -> void:
	phase = value
	phase_left = maxf(seconds, 0.0)
	relax_deferred = 0.0
	_telegraphs.clear()
	_report_left = pace_report_seconds
	SquadEvents.pace_changed.emit(phase, intensity())


## True while relax must wait: relax_defer_count alive enemies within relax_defer_radius of the
## player hero, or a pending telegraph landing there.
func relax_blocked() -> bool:
	var hero: Node3D = _player_hero()
	if hero == null:
		return false
	var at: Vector3 = hero.global_position
	var near: int = 0
	for node in get_tree().get_nodes_in_group(&"squad_enemy"):
		var e := node as Node3D
		if e == null or not e.is_inside_tree() or not bool(e.call(&"is_alive")):
			continue
		if Vector2(e.global_position.x - at.x, e.global_position.z - at.z).length() <= relax_defer_radius:
			near += 1
			if near >= relax_defer_count:
				return true
	var i: int = _telegraphs.size() - 1
	while i >= 0:
		var t: Array = _telegraphs[i]
		var enemy: Variant = t[0]
		if float(t[1]) < map_time or not is_instance_valid(enemy) or not bool(enemy.call(&"is_alive")):
			_telegraphs.remove_at(i)
		else:
			var p: Vector3 = t[2]
			if Vector2(p.x - at.x, p.z - at.z).length() <= relax_defer_radius + float(t[3]):
				return true
		i -= 1
	return false


func _on_telegraph(enemy: Node3D, _kind: StringName, at: Vector3, radius: float, duration: float) -> void:
	if not active or phase != PHASE_PEAK or pulse_off or enemy == null:
		return
	if _telegraphs.size() >= 32:
		_telegraphs.pop_front()
	_telegraphs.append([enemy, map_time + duration, at, radius])


## The human player's hero (first non-bot alive hero), else any alive hero.
func _player_hero() -> Node3D:
	var any: Node3D = null
	for hero in _heroes():
		if not bool(hero.get(&"is_bot")):
			return hero
		if any == null:
			any = hero
	return any


## pace.* value from GameTuning (marked applied), or PACE_DEFAULTS when the key is undeclared.
func _pace(key: StringName) -> float:
	var fallback: float = float(PACE_DEFAULTS.get(key, 0.0))
	if not is_inside_tree() or not _tuning_declares(key):
		return fallback
	var game_tuning: Node = get_node_or_null(^"/root/GameTuning")
	if game_tuning == null or not game_tuning.has_method(&"number_value"):
		return fallback
	var value: float = float(game_tuning.call(&"number_value", key))
	game_tuning.call(&"mark_applied", key, int(game_tuning.call(&"value_token", key)))
	return value


## True when res://tuning/gameplay.json declares `key` (read once per session).
static func _tuning_declares(key: StringName) -> bool:
	if not _tuning_keys_loaded:
		_tuning_keys_loaded = true
		var table_json: JSON = load("res://tuning/gameplay.json") as JSON if ResourceLoader.exists("res://tuning/gameplay.json") else null
		if table_json != null and table_json.data is Dictionary:
			var fields: Variant = (table_json.data as Dictionary).get("fields")
			if fields is Array:
				for field: Variant in fields as Array:
					if field is Dictionary and (field as Dictionary).has("key"):
						_tuning_keys[StringName(str((field as Dictionary)["key"]))] = true
	return _tuning_keys.has(key)


## One purchase round: buy packs while points and caps allow (bounded per tick).
func _spend() -> void:
	_prune()
	var guard: int = 0
	var no_large: bool = large_blocked()
	while guard < 6 and _alive.size() < alive_cap():
		guard += 1
		if _pending_entry != null and (not _type_room(_pending_entry) or (no_large and _is_large(_pending_entry))
				or (small_only() and not _pending_entry.is_small())):
			_pending_entry = null
		if _pending_entry == null:
			_pending_entry = _pick_entry(no_large)
			if _pending_entry == null:
				return
			_pending_count = rng.randi_range(_pending_entry.pack_min, maxi(_pending_entry.pack_min, _pending_entry.pack_max))
		var entry: SquadSpawnEntry = _pending_entry
		var count: int = _pending_count
		if points < float(entry.cost()):
			return
		var center: Vector3 = find_spawn_point()
		if center == Vector3.INF:
			return
		_pending_entry = null
		for i in count:
			if points < float(entry.cost()) or _alive.size() >= alive_cap() or not _type_room(entry):
				break
			var offset := Vector3(place_rng.randf_range(-2.0, 2.0), 0.0, place_rng.randf_range(-2.0, 2.0)) if i > 0 else Vector3.ZERO
			var spot: Vector3 = _ground_at(center + offset)
			if spot == Vector3.INF or (i > 0 and point_visible(spot)):
				spot = center
			points -= float(entry.cost())
			spent_points += float(entry.cost())
			spawn(entry.scene, spot, entry.cost())


## Weighted pick among affordable entries; `no_large` skips large and boss entries (relax).
func _pick_entry(no_large: bool = false) -> SquadSpawnEntry:
	if table == null:
		return null
	var total: float = 0.0
	var options: Array[SquadSpawnEntry] = []
	var small_window: bool = small_only()
	for entry in table.entries:
		if entry == null or entry.scene == null or entry.weight <= 0.0:
			continue
		if float(entry.cost()) > points:
			continue
		if small_window and not entry.is_small():
			continue
		if no_large and _is_large(entry):
			continue
		if not _type_room(entry):
			continue
		options.append(entry)
		total += entry.weight
	if options.is_empty():
		return null
	var pick: float = rng.randf() * total
	for entry in options:
		pick -= entry.weight
		if pick <= 0.0:
			return entry
	return options.back()


func _type_room(entry: SquadSpawnEntry) -> bool:
	var limit: int = entry.max_alive(charging)
	if limit <= 0:
		return true
	var count: int = 0
	for e in _alive:
		if e.scene_file_path == entry.scene.resource_path:
			count += 1
	return count < limit


static func _is_large(entry: SquadSpawnEntry) -> bool:
	var size: StringName = entry.size_class()
	return size == &"large" or size == &"boss"


## Most expensive entry the current phase can buy (relax skips large ones); cached per map.
func _max_cost() -> float:
	if _max_cost_all < 0.0 or _max_cost_table != table:
		_max_cost_table = table
		var best: int = 0
		var best_relax: int = 0
		if table != null:
			for entry in table.entries:
				if entry != null and entry.scene != null:
					best = maxi(best, entry.cost())
					if not _is_large(entry):
						best_relax = maxi(best_relax, entry.cost())
		_max_cost_all = float(best)
		_max_cost_relax = float(best_relax)
	return _max_cost_relax if large_blocked() else _max_cost_all


## Instantiate an enemy scene at `at`, scaled to the current coeff. Returns the enemy.
func spawn(scene: PackedScene, at: Vector3, cost: int = 0) -> Node3D:
	var enemy: Node3D = scene.instantiate() as Node3D
	if enemy == null:
		return null
	if enemy.has_method(&"setup"):
		enemy.call(&"setup", _coeff(), _map_index())
	if cost > 0 and enemy.get(&"spawn_cost") != null and int(enemy.get(&"spawn_cost")) == 0:
		enemy.set(&"spawn_cost", cost)
	# D-36 replay: with a map seed each enemy's own stream (think / repath phase, scatter, boss move
	# picks) derives from it and the spawn counter; 0 keeps the enemy's randomize().
	_map_spawns += 1
	if map_seed != 0 and "rng_seed" in enemy:
		enemy.set(&"rng_seed", (map_seed ^ (0x454E_4D00 + _map_spawns * 7919)) & 0x7FFF_FFFF)
	enemy_parent().add_child(enemy)
	enemy.global_position = at
	_alive.append(enemy)
	spawned_count += 1
	if record_log:
		var nearest: float = _nearest_hero_distance(at)
		spawn_log.append({"time": map_time, "cost": cost, "position": at,
			"small": enemy.get(&"size_class") == &"small", "distance": nearest,
			"visible": point_visible(at), "walkable": _ground_at(at + Vector3.UP * 0.5) != Vector3.INF,
			"type": scene.resource_path.get_file().get_basename(), "size": str(enemy.get(&"size_class")), "phase": phase})
	return enemy


## Combat shrine wave: spends `seconds` of income at once on enemies around `center`.
func spawn_wave_at(center: Vector3, seconds: float) -> Array[Node3D]:
	var budget: float = tuning.points_per_second * _coeff() * seconds
	var wave: Array[Node3D] = []
	var guard: int = 0
	var saved_points: float = points
	points = budget
	while guard < 40 and _alive.size() < alive_cap():
		guard += 1
		var entry: SquadSpawnEntry = _pick_entry()
		if entry == null:
			break
		points -= float(entry.cost())
		var angle: float = place_rng.randf() * TAU
		var spot: Vector3 = _ground_at(center + Vector3(cos(angle), 0.0, sin(angle)) * place_rng.randf_range(6.0, 12.0))
		if spot == Vector3.INF:
			spot = center + Vector3(cos(angle), 0.0, sin(angle)) * 8.0
		var enemy: Node3D = spawn(entry.scene, spot, entry.cost())
		if enemy != null:
			wave.append(enemy)
	points = saved_points
	return wave


## Guardian for a teleporter: lands guardian_drop_distance from it (no points).
func spawn_guardian(tp: Node3D) -> Node3D:
	if table == null or table.guardian_scene == null:
		return null
	var angle: float = place_rng.randf() * TAU
	var spot: Vector3 = tp.global_position + Vector3(cos(angle), 0.0, sin(angle)) * tuning.guardian_drop_distance
	var ground: Vector3 = _ground_at(spot)
	return spawn(table.guardian_scene, ground if ground != Vector3.INF else spot)


func spawn_final_boss(at: Vector3) -> Node3D:
	if table == null or table.final_boss_scene == null:
		return null
	return spawn(table.final_boss_scene, at)


## Tutorial pack near the landing (first map of the run).
func spawn_intro_pack(near: Vector3, facing: Vector3) -> Array[Node3D]:
	var pack: Array[Node3D] = []
	if table == null or table.intro_scene == null:
		return pack
	var dir: Vector3 = Vector3(facing.x, 0.0, facing.z).normalized() if facing.length() > 0.01 else Vector3.FORWARD
	for i in tuning.intro_pack_count:
		var side: Vector3 = dir.cross(Vector3.UP) * (float(i) - float(tuning.intro_pack_count - 1) * 0.5) * 1.5
		var spot: Vector3 = near + dir * tuning.intro_pack_distance + side
		var ground: Vector3 = _ground_at(spot)
		var enemy: Node3D = spawn(table.intro_scene, ground if ground != Vector3.INF else spot)
		if enemy != null:
			pack.append(enemy)
	return pack


## Remove every enemy this director spawned (map change).
func clear_enemies() -> void:
	for e in _alive:
		if is_instance_valid(e):
			e.queue_free()
	_alive.clear()
	for node in enemy_parent().get_children():
		if node.is_in_group(&"enemy"):
			node.queue_free()


# --- Spawn point search ------------------------------------------------------------------------

## A walkable point 25-45 m from the squad centre that no hero camera sees; INF when none found.
func find_spawn_point() -> Vector3:
	var heroes: Array[Node3D] = _heroes()
	if heroes.is_empty():
		return Vector3.INF
	var anchor: Vector3 = heroes[place_rng.randi_range(0, heroes.size() - 1)].global_position
	for attempt in spawn_attempts:
		var base: Vector3 = anchor
		if not spawn_zones.is_empty() and attempt % 2 == 1:
			var zone: Node3D = spawn_zones[place_rng.randi_range(0, spawn_zones.size() - 1)]
			var r: float = float(zone.get_meta(&"radius", 10.0))
			var candidate_zone: Vector3 = zone.global_position + Vector3(place_rng.randf_range(-r, r), 0.0, place_rng.randf_range(-r, r))
			if _valid_distance(candidate_zone, heroes):
				var ground_zone: Vector3 = _ground_at(candidate_zone)
				if ground_zone != Vector3.INF and not point_visible(ground_zone):
					return ground_zone
			continue
		var angle: float = place_rng.randf() * TAU
		var dist: float = place_rng.randf_range(tuning.spawn_min_distance, tuning.spawn_max_distance)
		var candidate: Vector3 = base + Vector3(cos(angle), 0.0, sin(angle)) * dist
		var ground: Vector3 = _ground_at(candidate)
		if ground == Vector3.INF or not _valid_distance(ground, heroes):
			continue
		if point_visible(ground):
			continue
		return ground
	return Vector3.INF


func _valid_distance(p: Vector3, heroes: Array[Node3D]) -> bool:
	var nearest: float = INF
	for h in heroes:
		var d: float = Vector2(p.x - h.global_position.x, p.z - h.global_position.z).length()
		nearest = minf(nearest, d)
	return nearest >= tuning.spawn_min_distance and nearest <= tuning.spawn_max_distance


## True when a hero camera's view frustum contains `p` with a clear line of sight.
func point_visible(p: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for cam in _cameras():
		var probe: Vector3 = p + Vector3.UP * 1.0
		if not cam.is_position_in_frustum(probe):
			continue
		var query := PhysicsRayQueryParameters3D.create(cam.global_position, probe, ground_mask)
		if space.intersect_ray(query).is_empty():
			return true
	return false


## Ground point under `p` on the walkable mask (and on the navigation map when one exists).
func _ground_at(p: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 30.0, p + Vector3.DOWN * 60.0, ground_mask)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return Vector3.INF
	var normal: Vector3 = hit["normal"]
	if normal.y < 0.7:
		return Vector3.INF
	var point: Vector3 = hit["position"]
	var nav_map: RID = get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(nav_map) > 0 and not NavigationServer3D.map_get_regions(nav_map).is_empty():
		var snapped: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, point)
		if snapped.distance_to(point) > 1.5:
			return Vector3.INF
	return point


func _heroes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as Node3D
		if hero != null and bool(hero.call(&"is_alive")):
			out.append(hero)
	return out


func _nearest_hero_distance(p: Vector3) -> float:
	var nearest: float = INF
	for h in _heroes():
		nearest = minf(nearest, Vector2(p.x - h.global_position.x, p.z - h.global_position.z).length())
	return nearest


func _cameras() -> Array[Camera3D]:
	var out: Array[Camera3D] = []
	var viewport_cam: Camera3D = get_viewport().get_camera_3d()
	if viewport_cam != null:
		out.append(viewport_cam)
	for node in get_tree().get_nodes_in_group(&"squad_camera"):
		var cam := node as Camera3D
		if cam != null and not out.has(cam):
			out.append(cam)
	return out


func _prune() -> void:
	var i: int = _alive.size() - 1
	while i >= 0:
		var e: Node3D = _alive[i]
		if not is_instance_valid(e) or not e.is_inside_tree() or not bool(e.call(&"is_alive")):
			_alive.remove_at(i)
		i -= 1


func _run_state() -> SquadRunState:
	return get_tree().get_first_node_in_group(&"run_state") as SquadRunState


func _coeff() -> float:
	var rs: SquadRunState = _run_state()
	return rs.coeff() if rs != null else 1.0


func _map_index() -> int:
	var rs: SquadRunState = _run_state()
	return rs.map_index if rs != null else 1
