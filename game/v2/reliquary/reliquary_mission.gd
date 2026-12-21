class_name ReliquaryMission
extends Node
## M2 "The Reliquary Vaults" (docs/design_v2.md §15.3): Doom-style hub, spokes and loop. Lives as
## the `Mission` child of V2Reliquary.tscn and implements the mission contract in docs/plan.md
## (D-40 任务合约扩展): start_mission / objective_info / completed / stats, plus checkpoints.
## The objective is derived from real state on every read (keys in GameState, doors opened, arena
## phase), so HUD line, world marker and edge arrow always follow one authority:
##   find the hub -> red door locked -> blue key (book cellar) -> blue door (water vault) -> red key
##   -> back to the hub, open the red door -> hold the seal arena (3 waves) -> evac column.
## Encounters: feeding packs (Marker3D group v2r_pack, meta count / wake), ClosetTrigger ambushes
## under Encounters (blue key, cellar walk-in, red key return, hub elite armed on the red key) and
## the locked arena waves spawned here. Elites use XenoBrute.tscn when it exists, else Xeno.tscn.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

const XENO_SCENE := preload("res://game/v2/enemies/Xeno.tscn")
const BRUTE_PATH := "res://game/v2/enemies/XenoBrute.tscn"
const SPITTER_PATH := "res://game/v2/enemies/XenoSpitter.tscn"
const PREWARM_SCRIPT := "res://game/v2/foundry/monster_prewarm.gd"
const PREWARM_PATHS: PackedStringArray = [
	"res://game/v2/enemies/XenoSpitter.tscn", "res://game/v2/enemies/XenoBrute.tscn",
	"res://game/v2/enemies/XenoAcid.tscn", "res://game/v2/enemies/XenoAcidPuddle.tscn",
	"res://game/v2/enemies/XenoSpitterCorpse.tscn", "res://game/v2/enemies/XenoBruteCorpse.tscn",
	"res://game/v2/enemies/XenoBruteWarning.tscn",
]
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"
const Tuning := preload("res://game/v2/v2_tuning.gd")
const KEY_SCENES: Dictionary = {
	&"red": "res://game/level/KeyRed.tscn",
	&"blue": "res://game/level/KeyBlue.tscn",
}
## Hub floor rectangle (x/z metres): entering it completes "find the hub".
const HUB_RECT := Rect2(27.0, 27.0, 27.0, 27.0)
## Seal arena interior past the red door threshold: entering it starts the lock-in.
const ARENA_RECT := Rect2(27.0, 6.0, 27.0, 15.0)

@export var seed_value: int = 41
## D40-CHAIN: seconds after mission start before the offscreen monster prewarm (after the load
## stager has revealed the level).
@export var prewarm_delay: float = 1.0
@export_group("Arena")
## Swarm size per wave; elites (v2_brute_spawn markers) join waves 2 and 3.
@export var wave_sizes: PackedInt32Array = PackedInt32Array([8, 10, 12])
@export var spawn_stagger: float = 0.3
@export var alive_cap: int = 22
## The next wave starts when this many (or fewer) of the current wave are left.
@export var wave_carry: int = 2
@export var wave_pause: float = 2.5
@export_group("Guidance")
## "Red door locked" stays this long before handing over to the blue key (or until the player
## walks up to / tries the red door).
@export var red_notice_seconds: float = 6.0
@export var red_notice_radius: float = 7.0
@export_group("Armour")
@export var melee_kill_armor: float = 6.0
@export_group("Spitter")
## D40-ROSTER (design §18.1): the first spitter appears alone on the water-vault walkway when the
## marine walks into the vault (safe distance), then spitters join the seal-arena waves.
@export var spitter_enabled: bool = true
@export var spitter_debut_pos: Vector3 = Vector3(7.5, 1.25, 29.5)
## Vault floor rectangle (x, z) that triggers the debut.
@export var spitter_debut_rect: Rect2 = Rect2(9.0, 27.0, 15.0, 27.0)
## The walkway spitter holds its perch and spits up to this range (the vault is 14-18 m across from
## the blue door; its normal 8-14 m band would make it walk off along the narrow deck).
@export var spitter_perch_range: float = 20.0
## Spitters added to each arena wave (index = wave - 1).
@export var arena_spitters: PackedInt32Array = PackedInt32Array([0, 1, 2])

## First appearance records (checks): kind -> {"time", "alive_same_kind", "distance"}.
var monster_debuts: Dictionary = {}

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
## Facts the objective is derived from (doors stay opened after a checkpoint restore).
var hub_entered: bool = false
var red_noticed: bool = false
var blue_door_opened: bool = false
var red_door_opened: bool = false
## &"none" -> &"fighting" -> &"cleared"; &"done" after the evac column.
var arena_state: StringName = &"none"
var wave_index: int = 0
var checkpoint_id: StringName = &""

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _hub_time: float = -1.0
var _queue: Array[Dictionary] = []
var _arena_enemies: Array[Node3D] = []
var _arena_total: int = 0
var _arena_killed: int = 0
var _wave_wait: float = -1.0
var _checkpoint: Dictionary = {}
var _melee_hint_shown: bool = false
var _brute_loading: bool = false

@onready var red_door: Node3D = get_node("../Generated/Doors/Door_13_8") as Node3D
@onready var blue_door: Node3D = get_node("../Generated/Doors/Door_8_13") as Node3D
@onready var side_door: Node3D = get_node("../Generated/Doors/Door_18_10") as Node3D
@onready var landmark: Node3D = get_parent().find_child("Landmark", true, false) as Node3D
@onready var arena_center: Node3D = get_node("../ArenaCenter") as Node3D
@onready var evac: ReliquaryEvac = get_node("../Evac") as ReliquaryEvac
@onready var encounters: Node3D = get_node("../Encounters") as Node3D
@onready var arena_spawns: Node3D = get_node("../ArenaSpawns") as Node3D


func _ready() -> void:
	add_to_group(&"v2r_mission")
	# Menus look the running mission up through this group (no IntroShot here: plain scrim).
	add_to_group(&"v2_mission")
	evac.reached.connect(_on_evac_reached)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	CombatEvents.door_opened.connect(_on_door_opened)
	CombatEvents.pickup_collected.connect(_on_pickup)
	red_door.connect(&"access_denied", _on_red_denied)


## Called by the game root once the player is placed (fresh level instance on every entry).
func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	level = get_parent() as Node3D
	# D40-LIGHT: spread the first draw of pickups, keys and dressing over the first frames.
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	# D40-CHAIN: first-use prewarm of the spitter / elite / acid (offscreen, after the load
	# staging), held for the level so the walkway debut and the arena waves do not hitch.
	if get_node_or_null("../RuntimeMonsterPrewarm") == null:
		(load(PREWARM_SCRIPT) as Script).call(&"run_for", level, PREWARM_PATHS, prewarm_delay)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--v2-seed="):
			seed_value = int(arg.trim_prefix("--v2-seed="))
	_rng.seed = seed_value
	_clock = 0.0
	stats = {
		"mission_id": &"v2_reliquary",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"secrets_found": 0,
		"secrets_total": level.call(&"members", &"secret").size(),
	}
	_seal_door(side_door, true)
	_spawn_packs()
	# The hub elite ambush waits for the red key (the "way back" ambush, design §15.3).
	var hub_elite := encounters.get_node_or_null("HubElite")
	if hub_elite != null:
		hub_elite.set_physics_process(false)
		if ResourceLoader.exists(BRUTE_PATH):
			# D40-CHAIN: a synchronous load of the elite scene cost 323 ms inside the M1 -> M2 switch
			# call (552-565 ms total). Load it on a worker thread; the closet takes it when ready
			# (long before the red key can be reached: the closet stays disabled until then).
			if ResourceLoader.has_cached(BRUTE_PATH):
				_use_hub_elite_scene(load(BRUTE_PATH) as PackedScene)
			else:
				ResourceLoader.load_threaded_request(BRUTE_PATH)
				_brute_loading = true
	_set_phase(&"explore")


func _exit_tree() -> void:
	# Collect a background elite load still in flight so it is not left in the loader's table.
	if _brute_loading:
		_brute_loading = false
		ResourceLoader.load_threaded_get(BRUTE_PATH)


func _use_hub_elite_scene(scene: PackedScene) -> void:
	var hub_elite := encounters.get_node_or_null("HubElite")
	if hub_elite == null or scene == null:
		return
	var scenes: Array[PackedScene] = hub_elite.get(&"scenes")
	scenes[0] = scene


## Poll the background elite load (start_mission); never blocks.
func _poll_brute_load() -> void:
	var status := ResourceLoader.load_threaded_get_status(BRUTE_PATH)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_brute_loading = false
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		_use_hub_elite_scene(ResourceLoader.load_threaded_get(BRUTE_PATH) as PackedScene)


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	match id:
		&"m2_hub":
			return _info(id, GameText.text("v2.m2.obj.hub", "Find the way to the ossuary", {}), landmark)
		&"m2_red_locked":
			return _info(id, GameText.text("v2.m2.obj.red_locked", "The red door is locked: find the red key", {}), red_door)
		&"m2_blue_key":
			return _info(id, GameText.text("v2.m2.obj.blue_key", "Get the blue key (east library vault)", {}), _key_node(&"blue"))
		&"m2_blue_door":
			return _info(id, GameText.text("v2.m2.obj.blue_door", "Open the blue door (west cistern)", {}), blue_door)
		&"m2_red_key":
			return _info(id, GameText.text("v2.m2.obj.red_key", "Get the red key (upper cistern walkway)", {}), _key_node(&"red"))
		&"m2_red_door":
			return _info(id, GameText.text("v2.m2.obj.red_door", "Back to the ossuary: open the red door", {}), red_door)
		&"m2_arena_enter":
			return _info(id, GameText.text("v2.m2.obj.arena_enter", "Enter the seal arena", {}), arena_center)
		&"m2_arena":
			var text: String = GameText.text(
					"v2.m2.obj.arena",
					"Hold the seal arena (wave {wave}/{waves} · {count} left)",
					{
						"wave": maxi(wave_index, 1),
						"waves": wave_sizes.size(),
						"count": arena_alive(),
					}
			)
			var info := _info(id, text, arena_center)
			(
					info["progress"]
			) = clampf(float(_arena_killed) / maxf(float(_arena_total), 1.0), 0.0, 1.0)
			return info
		&"m2_evac":
			return _info(id, GameText.text("v2.m2.obj.evac", "Evacuate! Step into the evac beam", {}), evac)
	return _info(&"done", GameText.text("v2.m2.obj.done", "Mission complete", {}), null)


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


## Current step id, derived from real state (no stored step index).
func current_step() -> StringName:
	if arena_state == &"done":
		return &"done"
	if arena_state == &"cleared":
		return &"m2_evac"
	if arena_state == &"fighting":
		return &"m2_arena"
	if red_door_opened:
		return &"m2_arena_enter"
	if GameState.has_key(&"red"):
		return &"m2_red_door"
	if blue_door_opened:
		return &"m2_red_key"
	if GameState.has_key(&"blue"):
		return &"m2_blue_door"
	if red_noticed:
		return &"m2_blue_key"
	if hub_entered:
		return &"m2_red_locked"
	return &"m2_hub"


## Ordered step ids (checks iterate them).
func step_ids() -> Array[StringName]:
	return [
		&"m2_hub",
		&"m2_red_locked",
		&"m2_blue_key",
		&"m2_blue_door",
		&"m2_red_key",
		&"m2_red_door",
		&"m2_arena_enter",
		&"m2_arena",
		&"m2_evac",
		&"done",
	]


func _key_node(color: StringName) -> Node3D:
	for node in get_tree().get_nodes_in_group(&"key_token"):
		if (
				level != null
				and level.is_ancestor_of(node)
				and node.get(&"color_id") == color
				and not node.is_queued_for_deletion()
		):
			return node as Node3D
	return null


# ---------- Flow ----------


func _physics_process(delta: float) -> void:
	if _brute_loading:
		_poll_brute_load()
	if player == null or phase == &"idle" or phase == &"done" or not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	stats["secrets_found"] = GameState.secrets
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())
	var flat := Vector2(player.global_position.x, player.global_position.z)
	if not hub_entered and HUB_RECT.has_point(flat):
		hub_entered = true
		_hub_time = _clock
	if hub_entered and not red_noticed:
		var near := (
				player.global_position.distance_to(red_door.global_position)
				<= red_notice_radius
		)
		if near or _clock - _hub_time >= red_notice_seconds or GameState.has_key(&"blue"):
			red_noticed = true
	if red_door_opened and arena_state == &"none" and ARENA_RECT.has_point(flat) and flat.y < 21.0:
		_start_arena()
	if spitter_enabled and not monster_debuts.has(&"spitter") and blue_door_opened \
			and spitter_debut_rect.has_point(flat):
		_spitter_debut()
	if arena_state == &"fighting":
		# Keep the seal shut; the door itself reopens while its doorway is occupied (never crushes).
		if bool(red_door.get(&"is_open")):
			red_door.call(&"close_door")
		_update_arena(delta)


func _on_red_denied(_key: StringName) -> void:
	if hub_entered:
		red_noticed = true


func _on_door_opened(door: Node3D) -> void:
	if door == blue_door:
		blue_door_opened = true
	elif door == red_door:
		red_door_opened = true


func _on_pickup(kind: StringName, _amount: int) -> void:
	if player == null:
		return
	if kind == &"key_blue":
		_unseal_side_door()
		_save_checkpoint(&"blue")
	elif kind == &"key_red":
		var hub_elite := encounters.get_node_or_null("HubElite")
		if hub_elite != null and not bool(hub_elite.get(&"fired")):
			if _brute_loading:
				# Arm the ambush with the elite even if the background load were still running.
				_brute_loading = false
				_use_hub_elite_scene(ResourceLoader.load_threaded_get(BRUTE_PATH) as PackedScene)
			hub_elite.set_physics_process(true)
		_save_checkpoint(&"red")


## The book-cellar side door opens toward the hub once the blue key is taken (the loop shortcut).
func _unseal_side_door() -> void:
	if side_door.get(&"required_key") != &"sealed":
		return
	_seal_door(side_door, false)
	# The shortcut stays open for the rest of the level (enemies and the marine use it freely).
	side_door.set(&"auto_close_delay", 0.0)
	side_door.call(&"open_door")
	GameState.notify(&"v2.m2.loop", "Side door open: shortcut back to the ossuary", {})


## Sealed doors take a key nobody holds and leave the interactable group (no prompt, enemies blocked).
func _seal_door(door: Node3D, sealed: bool, key: StringName = &"") -> void:
	if sealed:
		door.set_meta(&"unsealed_key", door.get(&"required_key"))
		door.set(&"required_key", &"sealed")
		door.remove_from_group(&"interactable")
	else:
		door.set(&"required_key", key if key != &"" else door.get_meta(&"unsealed_key", &""))
		door.add_to_group(&"interactable")


# ---------- Seal arena ----------


func _start_arena() -> void:
	arena_state = &"fighting"
	wave_index = 0
	_arena_total = 0
	_arena_killed = 0
	for size in wave_sizes:
		_arena_total += size
	for extra in arena_spitters:
		_arena_total += extra if spitter_enabled else 0
	(
			_arena_total
	) += (
			arena_spawns
			.get_children()
			.filter(func(n: Node) -> bool: return n.is_in_group(&"v2_brute_spawn"))
			.size()
	)
	_seal_door(red_door, true)
	red_door.set(&"auto_close_delay", 0.0)
	red_door.call(&"close_door")
	GameState.notify(&"v2.m2.arena", "The seal drops! Hold the arena", {})
	_set_phase(&"arena")
	_queue_wave()


func _queue_wave() -> void:
	wave_index += 1
	_wave_wait = -1.0
	var points: Array = arena_spawns.get_children().filter(
			func(n: Node) -> bool: return n.is_in_group(&"v2r_arena_spawn")
	)
	var count: int = wave_sizes[wave_index - 1]
	for i in count:
		var p := (points[i % points.size()] as Node3D).global_position
		_queue.append({ "at": _clock + spawn_stagger * float(i), "pos": p, "elite": false })
	var spitters: int = arena_spitters[wave_index - 1] if spitter_enabled and wave_index - 1 < arena_spitters.size() else 0
	for i in spitters:
		var p := (points[(count + i * 3) % points.size()] as Node3D).global_position
		_queue.append({ "at": _clock + 0.6 + 0.5 * float(i), "pos": p, "elite": false, "kind": &"spitter" })
	if wave_index >= 2:
		var brutes: Array = arena_spawns.get_children().filter(
				func(n: Node) -> bool: return n.is_in_group(&"v2_brute_spawn")
		)
		if wave_index - 2 < brutes.size():
			_queue.append(
					{
						"at": _clock + 0.8,
						"pos": (brutes[wave_index - 2] as Node3D).global_position,
						"elite": true,
					}
			)
	if wave_index > 1:
		GameState.notify(&"v2.m2.wave", "Wave {wave}!", { "wave": wave_index })


func _update_arena(delta: float) -> void:
	var i := 0
	while i < _queue.size():
		var item: Dictionary = _queue[i]
		if float(item["at"]) > _clock:
			i += 1
			continue
		if alive_count() >= alive_cap:
			item["at"] = _clock + 0.5
			i += 1
			continue
		_queue.remove_at(i)
		var pos: Vector3 = (
				item["pos"]
				+ Vector3(_rng.randf_range(-1.2, 1.2), 0.0, _rng.randf_range(-1.0, 1.0))
		)
		_arena_enemies.append(_spawn_enemy(pos, bool(item["elite"]), true, item.get("kind", &"")))
	if not _queue.is_empty():
		return
	var left := arena_alive()
	if wave_index < wave_sizes.size():
		if left <= wave_carry:
			if _wave_wait < 0.0:
				_wave_wait = wave_pause
			_wave_wait -= delta
			if _wave_wait <= 0.0:
				_queue_wave()
	elif left == 0:
		arena_state = &"cleared"
		_seal_door(red_door, false, &"red")
		evac.unlock()
		GameState.notify(&"v2.m2.evac", "Arena clear! The evac shaft is open", {})
		_set_phase(&"evac")


func arena_alive() -> int:
	var count := 0
	for e in _arena_enemies:
		if is_instance_valid(e) and bool(e.call(&"is_alive")):
			count += 1
	return count


func _on_evac_reached() -> void:
	if arena_state != &"cleared":
		return
	arena_state = &"done"
	_set_phase(&"done")
	stats["time"] = _clock
	stats["secrets_found"] = GameState.secrets
	completed.emit(stats.duplicate())


# ---------- Spawning ----------


func _spawn_packs() -> void:
	# D40-CHAIN: the 21 feeding xenos were instanced in the switch frame (M1 -> M2 call 552-565 ms,
	# over the 500 ms line). Every position, name and facing is drawn now in the original order (the
	# rng sequence is unchanged); the first pack (vestibule, by the spawn) is instanced now and the
	# rest one pack per frame.
	var packs: Array = []
	for marker in level.call(&"members", &"v2r_pack"):
		var base := (marker as Node3D).global_position
		var count: int = int(marker.get_meta(&"count", 4))
		var wake: float = float(marker.get_meta(&"wake", 10.0))
		var spread: Vector2 = marker.get_meta(&"spread", Vector2(2.5, 2.0))
		var rows: Array = []
		for i in count:
			var offset := Vector3(
					_rng.randf_range(-spread.x, spread.x),
					0.0,
					_rng.randf_range(-spread.y, spread.y)
			)
			# Original order per xeno: offset x, offset z, name (in _spawn_enemy), its yaw (overwritten),
			# then the feeding facing.
			var row := { "pos": base + offset, "name": _rng.randi() % 100000 }
			row["yaw"] = _rng.randf_range(-PI, PI)
			row["spin"] = _rng.randf_range(-PI, PI)
			rows.append(row)
		packs.append({ "wake": wake, "rows": rows })
	_spawn_pack(packs[0] if not packs.is_empty() else {})
	_spawn_rest.call_deferred(packs.slice(1))


func _spawn_rest(packs: Array) -> void:
	var level_now := level
	for pack: Dictionary in packs:
		await get_tree().process_frame
		if not is_inside_tree() or level != level_now:
			return
		_spawn_pack(pack)


func _spawn_pack(pack: Dictionary) -> void:
	for row: Dictionary in pack.get("rows", []):
		var xeno := _spawn_enemy(row["pos"], false, false, &"", int(row["name"]))
		if xeno.has_method(&"setup_feeding"):
			xeno.call(&"setup_feeding", float(pack["wake"]))
		xeno.rotation.y = float(row["spin"])


func _spawn_enemy(pos: Vector3, elite: bool, aggro: bool, kind: StringName = &"", name_roll: int = -1) -> Node3D:
	var scene: PackedScene = XENO_SCENE
	if elite and ResourceLoader.exists(BRUTE_PATH):
		scene = load(BRUTE_PATH) as PackedScene
	elif kind == &"spitter" and ResourceLoader.exists(SPITTER_PATH):
		scene = load(SPITTER_PATH) as PackedScene
	var enemy := scene.instantiate() as Node3D
	var roll: int = name_roll if name_roll >= 0 else _rng.randi() % 100000
	enemy.name = "%s_%d" % ["Brute" if elite else ("Spitter" if kind == &"spitter" else "Xeno"), roll]
	encounters.add_child(enemy)
	enemy.global_position = pos
	# D40-LIGHT: Compatibility draws at most 32 positional lights per view; far enemies' silhouette
	# fills fade out so the level's key lights near the marine keep their slots.
	var fill := enemy.get_node_or_null("SilhouetteFill") as Light3D
	if fill != null:
		fill.distance_fade_enabled = true
		fill.distance_fade_begin = 20.0
		fill.distance_fade_length = 4.0
	# Pre-rolled packs already drew this yaw (their own facing replaces it right after).
	enemy.rotation.y = _rng.randf_range(-PI, PI) if name_roll < 0 else 0.0
	if elite:
		enemy.set_meta(&"elite", true)
		_announce(&"brute")
	if kind != &"":
		enemy.set_meta(&"kind", kind)
	GameState.register_enemies(1)
	if aggro:
		if enemy.has_method(&"setup_swarm"):
			enemy.call(&"setup_swarm", player, false, Vector3.INF)
		else:
			enemy.call(&"_notice", player)
	return enemy


## First spitter: alone on the walkway, facing the vault, already aware of the marine.
func _spitter_debut() -> void:
	var same := _alive_of(&"spitter")
	var enemy := _spawn_enemy(spitter_debut_pos, false, true, &"spitter")
	enemy.set(&"keep_max", spitter_perch_range)
	var to := player.global_position - spitter_debut_pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	monster_debuts[&"spitter"] = {
		"time": _clock,
		"alive_same_kind": same,
		"distance": spitter_debut_pos.distance_to(player.global_position),
	}
	_announce(&"spitter")


func _alive_of(kind: StringName) -> int:
	var count := 0
	for node in encounters.get_children():
		if node.get_meta(&"kind", &"") == kind and node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func _announce(kind: StringName) -> void:
	if ResourceLoader.exists(INTRO_PATH):
		(load(INTRO_PATH) as Script).call(&"announce", self, kind)


func alive_count() -> int:
	var count := 0
	for node in encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


# ---------- Checkpoints ----------


func _save_checkpoint(color: StringName) -> void:
	var spot := level.get_node_or_null("Checkpoints/Checkpoint_%s" % color) as Node3D
	if spot == null:
		return
	# The key's own ambush springs on the same pickup (deferred); it belongs before the checkpoint.
	var fired: Array[String] = []
	for closet in level.call(&"members", &"closet"):
		var key_closet: bool = (
				int(closet.get(&"trigger_kind")) == 1
				and closet.get(&"key_color") == color
		)
		if bool(closet.get(&"fired")) or key_closet:
			fired.append(String(closet.name))
	var keys: Array[StringName] = []
	for k in GameState.keys:
		if GameState.has_key(k):
			keys.append(k)
	checkpoint_id = StringName("m2_key_%s" % color)
	(
			_checkpoint
	) = { "id": checkpoint_id, "transform": spot.global_transform, "fired": fired, "keys": keys }
	checkpoint_reached.emit(checkpoint_id)
	GameState.notify(&"v2.m2.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Put the marine back at the last checkpoint: keys taken before it stay, doors stay open, every
## encounter sprung after it is reset (its enemies removed, the closet re-armed), the arena unlocks.
func restore_checkpoint(new_player: FpsPlayer) -> void:
	if _checkpoint.is_empty():
		return
	player = new_player
	var xform: Transform3D = _checkpoint["transform"]
	(
			player.global_transform
	) = Transform3D(Basis(Vector3.UP, xform.basis.get_euler().y), xform.origin)
	player.velocity = Vector3.ZERO
	var keys: Array[StringName] = _checkpoint["keys"]
	for k in keys:
		if not GameState.has_key(k):
			GameState.give_key(k)
	for color in KEY_SCENES:
		if not keys.has(color) and _key_node(color) == null:
			_respawn_key(color)
	# Survivors of every sprung ambush are removed (the checkpoint spot must be safe); ambushes
	# sprung after the checkpoint are re-armed so they spring again on the way.
	var fired: Array[String] = _checkpoint["fired"]
	for closet in level.call(&"members", &"closet"):
		if not bool(closet.get(&"fired")):
			continue
		var spawned: Array = closet.get(&"spawned")
		for e in spawned:
			if is_instance_valid(e) and bool(e.call(&"is_alive")):
				(e as Node).queue_free()
		if not fired.has(String(closet.name)):
			spawned.clear()
			(closet.get(&"spawn_points") as Array).clear()
			closet.set(&"fired", false)
			closet.set(&"rewarded", false)
	if arena_state == &"fighting" or arena_state == &"cleared":
		for e in _arena_enemies:
			if is_instance_valid(e):
				e.queue_free()
		_arena_enemies.clear()
		_queue.clear()
		arena_state = &"none"
		wave_index = 0
		_seal_door(red_door, false, &"red")
		red_door.set(&"auto_close_delay", 3.0)
	if not keys.has(&"red"):
		var hub_elite := encounters.get_node_or_null("HubElite")
		if hub_elite != null:
			hub_elite.set_physics_process(false)
	_set_phase(&"explore")


func _respawn_key(color: StringName) -> void:
	var spot := level.get_node_or_null("KeySpots/KeySpot_%s" % color) as Node3D
	if spot == null:
		return
	var key := (load(String(KEY_SCENES[color])) as PackedScene).instantiate() as Node3D
	key.name = "Key_%s" % color
	level.get_node("KeySpots").add_child(key)
	key.global_position = spot.global_position


# ---------- Combat hooks ----------


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if (
			player == null
			or phase == &"idle"
			or enemy == null
			or level == null
			or not level.is_ancestor_of(enemy)
	):
		return
	stats["kills"] = int(stats["kills"]) + 1
	if _arena_enemies.has(enemy):
		_arena_killed += 1
	# A parry kill already grants its own armour (D40-DEFENCE, v2.defence.parry_armor).
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
		var gained := player.add_armor(player.melee_kill_armor)
		stats["armor_gained"] = float(stats["armor_gained"]) + gained


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if phase == &"idle" or phase == &"done":
		return
	stats["damage_taken"] = float(stats["damage_taken"]) + amount
	if not _melee_hint_shown and alive_count() > 0:
		_melee_hint_shown = true
		GameState.notify(&"v2.melee", "F Rift-Toothed Chainblade: sweep away enemies in your face", {})
