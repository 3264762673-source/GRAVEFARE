class_name SquadRunFlow
extends Node
## Run flow of the squad mode (docs/design.md §6, §7): landing (1 of 3 starts) → spawning, coins,
## chests → teleporter (1 of 3 sites) → teleport to the next map (enemies cleared, downed heroes
## back at 50 %) → after map 4 the final arena → ending; all heroes down → failure; falling below
## kill_y costs 10 % max health and returns the hero to recent ground. Difficulty keeps growing
## across maps through SquadRunState (elapsed carries over, map_index raises the map factor).
## Root of RunSystems.tscn; siblings it drives are its children. RunState is found by group.
## Missing map scenes fall back to MapSequence.fallback_path (the run test field).
## Attempts (D-36): every start_run() writes a fresh SquadRunState.run_id ("r<unix s>_<n>", never
## reused within the session) and run_seed (--squad-seed=<int>, else forced_seed, else 0 = random).
## The landing / teleporter site rolls use run_seed ^ FLOW_SALT; the economy seeds its own stream.

enum State { IDLE, LOADING, LANDING, PLAYING, TELEPORTING, ARENA, WON, FAILED }

## Salt of this node's own random stream (start and teleporter site choice), "FLOW".
const FLOW_SALT: int = 0x464C4F57
## Command-line argument that fixes the seed of every attempt in this session.
const SEED_ARG: String = "--squad-seed="

## Attempts started in this session (static: SquadRoot is rebuilt after each main-menu visit).
static var _attempt_serial: int = 0

@export var tuning: SquadRunTuning
@export var sequence: SquadMapSequence
@export var chest_scene: PackedScene
@export var large_chest_scene: PackedScene
@export var chance_shrine_scene: PackedScene
@export var combat_shrine_scene: PackedScene
@export var supply_scene: PackedScene
@export var teleporter_scene: PackedScene
## Parent of map instances (SquadRoot/World); defaults to the Objects child.
@export var world_path: NodePath
## Spacing of heroes around the landing marker.
@export var landing_spread: float = 2.5
## Seconds between recorded safe ground positions per hero (fall return).
@export var safe_sample_seconds: float = 0.5
## Start teleporter loads of the next map as soon as a teleporter is activated.
@export var preload_next_map: bool = true
## Longest wait (ms) for a background map load before collecting it synchronously. Headless runs
## with a fixed frame step can leave a threaded load "in progress" until it is collected.
@export var map_load_wait_ms: int = 4000
## Seed of the next attempts when no --squad-seed argument is given (checks set it); 0 = random.
@export var forced_seed: int = 0

@onready var economy: SquadRunEconomy = $RunEconomy
@onready var director: SquadSpawnDirector = $SpawnDirector
@onready var objective: SquadObjectiveState = $ObjectiveState
@onready var effects: SquadUpgradeEffects = $UpgradeEffects
@onready var stats: SquadRunStats = $RunStats
@onready var objects: Node3D = $Objects

var state: State = State.IDLE
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var hero_ids: Array[StringName] = []
var map_root: Node3D
var map_id: StringName = &""
var teleporter: SquadTeleporter
var final_boss: Node3D
var start_point: Vector3 = Vector3.ZERO
var start_facing: Vector3 = Vector3.FORWARD
var kill_y: float = -30.0
## Index of the chosen start / teleporter marker on the current map (1-based).
var start_choice: int = 0
var site_choice: int = 0
var falls: int = 0
var _state_time: float = 0.0
var _safe: Dictionary = {}
var _safe_left: float = 0.0
var _requested_path: String = ""
var _run_state: SquadRunState


func _enter_tree() -> void:
	add_to_group(&"run_flow")


func _ready() -> void:
	if tuning == null:
		tuning = SquadRunTuning.new()
	rng.randomize()
	SquadEvents.hero_downed.connect(_on_hero_downed)
	SquadEvents.hero_revived.connect(_on_hero_back)
	SquadEvents.hero_died.connect(_on_hero_died)
	SquadEvents.boss_defeated.connect(_on_boss_defeated)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)


func run_state() -> SquadRunState:
	if _run_state == null or not is_instance_valid(_run_state):
		_run_state = get_tree().get_first_node_in_group(&"run_state") as SquadRunState
	return _run_state


func heroes() -> Array[SquadHero]:
	var out: Array[SquadHero] = []
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		var hero := node as SquadHero
		if hero != null:
			out.append(hero)
	return out


func player_hero() -> SquadHero:
	for hero in heroes():
		if not hero.is_bot:
			return hero
	return null


func world_parent() -> Node:
	var parent: Node = get_node_or_null(world_path) if not world_path.is_empty() else null
	return parent if parent != null else objects


func in_arena() -> bool:
	var rs: SquadRunState = run_state()
	return sequence != null and rs != null and rs.map_index > sequence.map_count()


# --- Run lifecycle -----------------------------------------------------------------------------

## Start a new run on map 1. The heroes must already be in group `squad_hero`.
func start_run(ids: Array[StringName], difficulty: StringName) -> void:
	var rs: SquadRunState = run_state()
	if rs == null:
		push_error("SquadRunFlow: no SquadRunState in group run_state")
		return
	_leave_map()
	hero_ids = ids
	_begin_attempt(rs)
	# One source for the difficulty curve: the run tuning resource.
	rs.difficulty_slope = tuning.coeff_slope_per_minute
	rs.map_growth = tuning.map_growth
	rs.coins = 0
	rs.level = 1
	rs.xp = 0.0
	rs.upgrades = {}
	rs.difficulty = difficulty
	rs.map_index = 1
	rs.elapsed = 0.0
	rs.running = false
	economy.kills = 0
	economy.active = true
	stats.reset()
	falls = 0
	for hero in heroes():
		hero.bot_upgrades = {}
		if not hero.is_alive() or hero.is_downed():
			hero.revive_full(1.0)
	SquadEvents.run_started.emit(ids, difficulty)
	_enter_map(1)


## Clears what a finished attempt leaves behind before start_run() begins the next one (「再来一次」):
## enemies, projectiles, coins still in flight (dropped without crediting: the next wallet starts
## at 0 and the old attempt's ledger is closed), upgrade clones and pending bursts, the map and its
## objects. Heroes are rebuilt by SquadRoot.start_squad(), the same path as a new run.
func clear_for_retry() -> void:
	_set_state(State.IDLE)
	var rs: SquadRunState = run_state()
	if rs != null:
		rs.running = false
		# Heroes of the next attempt read the squad level when they spawn (max health); start_run()
		# resets the rest of the run state through the same path as a new run.
		rs.level = 1
		rs.xp = 0.0
		rs.upgrades = {}
	economy.active = false
	for node in get_tree().get_nodes_in_group(&"data_coin"):
		node.remove_from_group(&"data_coin")
		node.queue_free()
	economy.pending_coins = 0
	effects.reset()
	_leave_map()


## Seed of the next attempt: --squad-seed=<int> (user args after "--" or engine args), else
## forced_seed, else 0 (random).
func resolve_seed() -> int:
	var from_args: int = seed_from_args(OS.get_cmdline_user_args())
	if from_args == 0:
		from_args = seed_from_args(OS.get_cmdline_args())
	return from_args if from_args != 0 else forced_seed


## The integer after --squad-seed= in `args`, or 0 when absent or not an integer.
static func seed_from_args(args: PackedStringArray) -> int:
	for arg in args:
		if arg.begins_with(SEED_ARG):
			var value: String = arg.substr(SEED_ARG.length())
			if value.is_valid_int():
				return value.to_int()
	return 0


func _begin_attempt(rs: SquadRunState) -> void:
	_attempt_serial += 1
	rs.run_id = StringName("r%d_%d" % [int(Time.get_unix_time_from_system()), _attempt_serial])
	rs.run_seed = resolve_seed()
	if rs.run_seed != 0:
		rng.seed = rs.run_seed ^ FLOW_SALT
	else:
		rng.randomize()


## Jump to a map directly (debug and checks). Keeps run time and upgrades.
func goto_map(index: int) -> void:
	_leave_map()
	_enter_map(index)


## Called by the teleporter when a hero uses a charged node.
func teleport_requested(tp: Node3D, _hero: Node3D) -> void:
	if state != State.PLAYING or tp != teleporter:
		return
	var rs: SquadRunState = run_state()
	_set_state(State.TELEPORTING)
	rs.running = false
	SquadEvents.map_cleared.emit(rs.map_index)
	stats.end_map(rs.map_index, map_id, rs.elapsed)
	_request_map(rs.map_index + 1)
	_teleport_after.call_deferred(rs.map_index + 1)


func _teleport_after(next_index: int) -> void:
	await get_tree().create_timer(tuning.teleport_seconds, false, true).timeout
	if state != State.TELEPORTING:
		return
	_leave_map()
	for hero in heroes():
		if not hero.is_alive() or hero.is_downed():
			hero.revive_full(tuning.revive_health)
	economy.grant_bot_whites(tuning.bot_whites_per_map)
	_enter_map(next_index)


func _leave_map() -> void:
	director.active = false
	director.clear_enemies()
	for node in get_tree().get_nodes_in_group(&"enemy_projectile"):
		node.queue_free()
	economy.flush_coins()
	if teleporter != null and is_instance_valid(teleporter):
		teleporter.queue_free()
	teleporter = null
	final_boss = null
	for child in objects.get_children():
		child.queue_free()
	if map_root != null and is_instance_valid(map_root):
		map_root.queue_free()
	map_root = null


func _enter_map(index: int) -> void:
	var rs: SquadRunState = run_state()
	rs.map_index = index
	_set_state(State.LOADING)
	objective.reset_map()
	objective.set_step(SquadObjectiveState.STEP_LANDING, null)
	var scene: PackedScene = await _take_map(index)
	if scene == null:
		push_error("SquadRunFlow: map %d failed to load" % index)
		return
	map_root = scene.instantiate() as Node3D
	world_parent().add_child(map_root)
	# Spread the map's first-draw shader compilation over several frames (SquadMap, SQ-VIS-2).
	if map_root.has_method(&"stage_reveal"):
		map_root.call(&"stage_reveal")
	map_id = StringName(str(map_root.get(&"map_id"))) if map_root.get(&"map_id") != null else sequence.id_for(index)
	if map_id == &"" or sequence.uses_fallback(index):
		map_id = sequence.id_for(index)
	kill_y = _read_kill_y()
	_place_heroes()
	_place_objects(index)
	stats.begin_map(rs.elapsed)
	rs.running = true
	SquadEvents.map_started.emit(index, map_id)
	_set_state(State.LANDING)


func _finish_landing() -> void:
	var rs: SquadRunState = run_state()
	var zones: Array[Node3D] = _markers("SpawnZone_")
	director.arena = in_arena()
	director.begin_map(rs.map_index == 1, zones)
	if in_arena():
		final_boss = director.spawn_final_boss(_boss_spot())
		objective.set_step(SquadObjectiveState.STEP_ALGORITHM, final_boss)
		_set_state(State.ARENA)
		return
	if rs.map_index == 1:
		director.spawn_intro_pack(start_point, start_facing)
	objective.set_step(SquadObjectiveState.STEP_FIND, teleporter)
	_set_state(State.PLAYING)


func _physics_process(delta: float) -> void:
	_state_time += delta
	match state:
		State.LANDING:
			if _state_time >= tuning.landing_seconds:
				_finish_landing()
		State.PLAYING, State.ARENA:
			_check_failure()
	if state in [State.LANDING, State.PLAYING, State.ARENA]:
		_track_falls(delta)


func _set_state(value: State) -> void:
	state = value
	_state_time = 0.0


# --- Failure and ending ------------------------------------------------------------------------

func _check_failure() -> void:
	var list: Array[SquadHero] = heroes()
	if list.is_empty():
		return
	for hero in list:
		if hero.is_alive() and not hero.is_downed():
			return
	_fail()


func _fail() -> void:
	var rs: SquadRunState = run_state()
	var phase: StringName = objective.main_step()
	_end_run(State.FAILED)
	objective.set_step(SquadObjectiveState.STEP_FAILED, null)
	var result: Dictionary = _summary()
	result["phase"] = phase
	result["killer_id"] = stats.killer_id
	result["killer_name"] = stats.killer_name
	result["advice"] = stats.advice(phase, rs.map_index, _upgrade_count())
	SquadEvents.run_failed.emit(result)


func _win() -> void:
	_end_run(State.WON)
	var rs: SquadRunState = run_state()
	stats.end_map(rs.map_index, map_id, rs.elapsed)
	objective.set_step(SquadObjectiveState.STEP_VICTORY, null)
	var result: Dictionary = _summary()
	result["mvp_hero"] = stats.mvp_hero()
	SquadEvents.run_won.emit(result)


func _end_run(final_state: State) -> void:
	_set_state(final_state)
	run_state().running = false
	director.active = false
	economy.active = false


func _summary() -> Dictionary:
	var rs: SquadRunState = run_state()
	return {
		"map_index": rs.map_index, "map_id": map_id, "elapsed": rs.elapsed, "kills": economy.kills,
		"level": rs.level, "coins": rs.coins, "upgrades": rs.upgrades.duplicate(),
		"upgrade_count": _upgrade_count(), "chests": stats.chests_opened, "maps": stats.maps.duplicate(true),
		"hero_ids": hero_ids.duplicate(), "difficulty": rs.difficulty, "falls": falls,
	}


func _upgrade_count() -> int:
	var total: int = 0
	for id in run_state().upgrades.keys():
		total += int(run_state().upgrades[id])
	return total


func _on_boss_defeated(boss: Node3D) -> void:
	if state == State.ARENA and boss == final_boss:
		_win()


func _on_enemy_killed(enemy: Node3D, _info: HitInfo) -> void:
	if state == State.ARENA and enemy == final_boss:
		_win()


# --- Downed teammates in the objective ---------------------------------------------------------

func _on_hero_downed(hero: Node3D) -> void:
	var squad_hero := hero as SquadHero
	if squad_hero == null or not squad_hero.is_bot:
		return
	var player: SquadHero = player_hero()
	if player != null and player.is_alive() and not player.is_downed():
		objective.begin_revive(hero)


func _on_hero_back(hero: Node3D, _by: Node3D) -> void:
	objective.end_revive(hero, _next_downed_bot(hero))


func _on_hero_died(hero: Node3D) -> void:
	objective.end_revive(hero, _next_downed_bot(hero))


func _next_downed_bot(except: Node3D) -> Node3D:
	for hero in heroes():
		if hero != except and hero.is_bot and hero.is_downed():
			return hero
	return null


# --- Falling -----------------------------------------------------------------------------------

func _track_falls(delta: float) -> void:
	_safe_left -= delta
	var sample: bool = _safe_left <= 0.0
	if sample:
		_safe_left = safe_sample_seconds
	for hero in heroes():
		var id: int = hero.get_instance_id()
		if hero.global_position.y < kill_y:
			_return_from_fall(hero)
			continue
		if sample and hero.is_on_floor():
			var ring: Array = _safe.get(id, [])
			ring.append(hero.global_position)
			if ring.size() > 6:
				ring.pop_front()
			_safe[id] = ring


## Costs fall_damage of max health (after armor, so the loss is exact) and returns the hero to the
## oldest recent ground sample (about 3 s back) or the landing point.
func _return_from_fall(hero: SquadHero) -> void:
	falls += 1
	var ring: Array = _safe.get(hero.get_instance_id(), [])
	var back: Vector3 = start_point
	if not ring.is_empty():
		back = ring[0]
	_safe[hero.get_instance_id()] = []
	hero.teleport_to(back + Vector3.UP * 0.3)
	if hero.is_alive() and not hero.is_downed():
		var loss: float = hero.max_health() * tuning.fall_damage
		var scale: float = maxf(hero.incoming_scale(back), 0.01)
		hero.take_damage(loss / scale, back, &"fall")


# --- Map content -------------------------------------------------------------------------------

func _request_map(index: int) -> void:
	if sequence == null:
		return
	var path: String = sequence.path_for(index)
	if path == "" or path == _requested_path:
		return
	if not ResourceLoader.has_cached(path):
		if ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
			_requested_path = path


## Loads the map scene in the background (requested earlier when possible) and waits for it.
## Every threaded request is collected with load_threaded_get so its load token is released.
func _take_map(index: int) -> PackedScene:
	var path: String = sequence.path_for(index) if sequence != null else ""
	if path == "":
		return null
	if path != _requested_path:
		if _requested_path != "":
			# A different map was requested earlier; collect it so its token is freed.
			ResourceLoader.load_threaded_get(_requested_path)
			_requested_path = ""
		if ResourceLoader.has_cached(path):
			return ResourceLoader.load(path) as PackedScene
		_request_map(index)
		if path != _requested_path:
			return ResourceLoader.load(path) as PackedScene
	var started: int = Time.get_ticks_msec()
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS \
			and Time.get_ticks_msec() - started < map_load_wait_ms:
		await get_tree().process_frame
	_requested_path = ""
	var scene: PackedScene = ResourceLoader.load_threaded_get(path) as PackedScene
	return scene if scene != null else ResourceLoader.load(path) as PackedScene


func _markers(prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var markers: Node = map_root.get_node_or_null(^"Markers") if map_root != null else null
	if markers == null:
		return out
	for child in markers.get_children():
		if child is Node3D and String(child.name).begins_with(prefix):
			out.append(child as Node3D)
	return out


func _read_kill_y() -> float:
	if map_root.has_meta(&"kill_y"):
		return float(map_root.get_meta(&"kill_y"))
	var kill_node: Node3D = map_root.get_node_or_null(^"Markers/KillZ") as Node3D
	if kill_node != null:
		return float(kill_node.get_meta(&"kill_y", kill_node.global_position.y))
	return tuning.default_kill_y


func _place_heroes() -> void:
	var starts: Array[Node3D] = _markers("SquadStart_")
	start_choice = 0
	start_point = Vector3.ZERO
	start_facing = Vector3.FORWARD
	if not starts.is_empty():
		start_choice = rng.randi_range(0, starts.size() - 1)
		var marker: Node3D = starts[start_choice]
		start_point = marker.global_position
		start_facing = -marker.global_basis.z
		start_choice += 1
	_safe.clear()
	var list: Array[SquadHero] = heroes()
	var side: Vector3 = start_facing.cross(Vector3.UP).normalized()
	for i in list.size():
		var offset: Vector3 = side * (float(i) - float(list.size() - 1) * 0.5) * landing_spread
		list[i].teleport_to(start_point + offset + Vector3.UP * 0.2)
		list[i].view_yaw = atan2(-start_facing.x, -start_facing.z)
		list[i].rotation.y = list[i].view_yaw


func _place_objects(index: int) -> void:
	teleporter = null
	if index > sequence.map_count():
		return
	var sites: Array[Node3D] = _markers("TeleporterSite_")
	if not sites.is_empty() and teleporter_scene != null:
		site_choice = rng.randi_range(0, sites.size() - 1)
		teleporter = teleporter_scene.instantiate() as SquadTeleporter
		teleporter.tuning = tuning
		objects.add_child(teleporter)
		teleporter.global_transform = sites[site_choice].global_transform
		site_choice += 1
		if preload_next_map and not SquadEvents.teleporter_activated.is_connected(_on_teleporter_activated):
			SquadEvents.teleporter_activated.connect(_on_teleporter_activated, CONNECT_ONE_SHOT)
	for marker in _markers("ChestSpot_"):
		var kind: String = str(marker.get_meta(&"kind", "normal"))
		_spawn_object(large_chest_scene if kind == "large" else chest_scene, marker)
	for marker in _markers("ShrineSpot_"):
		var kind2: String = str(marker.get_meta(&"kind", "chance"))
		_spawn_object(combat_shrine_scene if kind2 == "combat" else chance_shrine_scene, marker)
	for marker in _markers("SupplySpot_"):
		_spawn_object(supply_scene, marker)


func _on_teleporter_activated(_tp: Node3D) -> void:
	var rs: SquadRunState = run_state()
	if rs != null:
		_request_map(rs.map_index + 1)


func _spawn_object(scene: PackedScene, marker: Node3D) -> Node3D:
	if scene == null:
		return null
	var obj: Node3D = scene.instantiate() as Node3D
	objects.add_child(obj)
	obj.global_transform = marker.global_transform
	return obj


func _boss_spot() -> Vector3:
	var spots: Array[Node3D] = _markers("BossSpawn")
	if spots.is_empty():
		spots = _markers("BossSpot")
	if spots.is_empty():
		spots = _markers("TeleporterSite_")
	if not spots.is_empty():
		return spots[0].global_position
	return start_point + start_facing * 25.0
