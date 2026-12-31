class_name D54DawnMission
extends Node
## D54-M5 "黎明撤离" mission (docs/execution/D54-M5.md, docs/design_d54.md §4 M5).
## Three beats:
##   1. From the overlook the marine picks a way down: the west wing gallery (spitters and a winged
##      xeno up high) or straight through the courtyard (the feeding pack round the fountain).
##   2. E at the cradle on the boarding platform loads the core (checkpoint CP_Core): the cart's
##      lights come on (new landmark) and an east-gate squad comes for the bridge-gate lever; the
##      lever unlocks once that squad is down. The lever (checkpoint CP_Bridge) lowers the drawbridge; once it lands the horde (xenos,
##      bloaters, one brute) crosses it and a flank squad opens the south-east gate.
##   3. Standing on the cart rear deck for `board_hold` seconds starts the cart, whatever is still
##      alive. Riding is safe (marine invulnerable, enemies drop him as a target); the bridge leaf
##      drops into the moat behind the cart, the cutting hides the belfry, and once the cart has run
##      to the Exit marker the mission completes. Leaving the deck mid-ride brakes the cart.
## Contract (docs/plan.md "任务合约扩展"): start_mission / objective_info / completed / stats,
## checkpoint_reached / has_checkpoint / restore_checkpoint.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

const XENO_PATH := "res://game/v2/enemies/Xeno.tscn"
const SPITTER_PATH := "res://game/v2/enemies/XenoSpitter.tscn"
const WINGED_PATH := "res://game/v2/enemies/XenoWinged.tscn"
const BLOATER_PATH := "res://game/v2/enemies/XenoBloater.tscn"
const BRUTE_PATH := "res://game/v2/enemies/XenoBrute.tscn"
const PREWARM_SCRIPT := "res://game/v2/foundry/monster_prewarm.gd"
const PREWARM_PATHS: PackedStringArray = [
	"res://game/v2/enemies/Xeno.tscn",
	"res://game/v2/enemies/XenoSpitter.tscn",
	"res://game/v2/enemies/XenoWinged.tscn",
	"res://game/v2/enemies/XenoBloater.tscn",
	"res://game/v2/enemies/XenoBrute.tscn",
]
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"

@export var seed_value: int = 55
@export var prewarm_delay: float = 1.0
@export var alive_cap: int = 22
## Seconds the drawbridge takes to come down after the lever.
@export var bridge_seconds: float = 14.0
## Seconds the marine must stand on the rear deck before the cart departs.
@export var board_hold: float = 2.5
@export var ride_speed: float = 2.4
@export var leaf_fall_seconds: float = 1.3
## Lead time of a gate opening before the first enemy steps out (design §5: 0.8-1.5 s).
@export var warn_seconds: float = 1.2
@export var feeding_wake_radius: float = 12.0
@export_group("Encounters")
@export var east_xenos: int = 5
@export var east_spitters: int = 1
@export var flank_xenos: int = 3
## Seconds after the bridge lands before the south-east flank gate opens.
@export var flank_delay: float = 6.0
## The wing flyer joins when the marine is on the wing roof, or after this many seconds.
@export var flyer_delay: float = 45.0
## Safety: the bridge lever unlocks this many seconds after the core even if a squad member is
## stuck somewhere out of reach (the lever never stays locked forever).
@export var lever_guard_max: float = 60.0

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
var core_loaded: bool = false
var lever_pulled: bool = false
var bridge_down: bool = false
var departed: bool = false
var bridge_fallen: bool = false
var finished_run: bool = false
var checkpoint_id: StringName = &""
## Live enemies when the cart departed (the promise: any number may be left behind).
var alive_at_departure: int = -1
var board_time: float = 0.0

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _queue: Array[Dictionary] = []
var _fired: Dictionary = {}
var _checkpoint: Dictionary = {}
var _scenes: Dictionary = {}
var _melee_hint_shown: bool = false
var _bridge_down_at: float = -1.0
var _bridge_fall_m: float = 0.0
var _exit_m: float = 0.0
var _start_m: float = 0.0
var _core_at: float = 0.0

@onready var cart: D54TransportCart = get_node("../Track/Cart") as D54TransportCart
@onready var board_point: Node3D = get_node("../Track/Cart/BoardPoint") as Node3D
@onready var headlights: Node3D = get_node("../Track/Cart/Headlights") as Node3D
@onready var socket: D54CoreSocket = get_node("../Interact/CoreSocket") as D54CoreSocket
@onready var lever: D54LeverSwitch = get_node("../Interact/BridgeLever") as D54LeverSwitch
@onready var bridge: D54Mover = get_node("../Bridge") as D54Mover
@onready var leaf: D54Mover = get_node("../Bridge/Leaf") as D54Mover
@onready var encounters: Node3D = get_node("../Encounters") as Node3D
@onready var belfry: Node3D = get_node("../Belfry") as Node3D
@onready var exit_marker: Node3D = get_node("../Track/Exit") as Node3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"d54_mission")
	socket.delivered.connect(_on_core_delivered)
	lever.pulled.connect(_on_lever)
	bridge.finished.connect(_on_bridge_finished)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	var track := get_node("../Track")
	_bridge_fall_m = float(track.get_node("BridgeFall").get_meta(&"progress_m"))
	_exit_m = float(track.get_node("Exit").get_meta(&"progress_m"))
	_start_m = float(cart.start_progress_m)


## Called by the game root once the player is placed (fresh level instance on every entry).
func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	level = get_parent() as Node3D
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--v2-seed="):
			seed_value = int(arg.trim_prefix("--v2-seed="))
	_rng.seed = seed_value
	_clock = 0.0
	stats = {
		"mission_id": &"d54_dawn",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"alive_at_departure": -1,
	}
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	if get_node_or_null("../RuntimeMonsterPrewarm") == null:
		(load(PREWARM_SCRIPT) as Script).call(&"run_for", level, PREWARM_PATHS, prewarm_delay)
	core_loaded = false
	lever_pulled = false
	bridge_down = false
	departed = false
	bridge_fallen = false
	finished_run = false
	alive_at_departure = -1
	board_time = 0.0
	_fired.clear()
	_queue.clear()
	socket.reset_socket()
	lever.reset_lever()
	lever.set_enabled(false)
	bridge.snap_closed()
	leaf.snap_closed()
	headlights.visible = false
	cart.speed = ride_speed
	cart.restore_state(_start_m, false)
	_reset_gates()
	_spawn_opening()
	_set_phase(&"core")


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	var info: Dictionary
	match id:
		&"m5_core":
			info = _info(id, GameText.text("d54.m5.obj.core", "Load the core onto the transport (rear)", {}), socket)
		&"m5_lever":
			if lever.enabled:
				info = _info(id, GameText.text("d54.m5.obj.lever", "Pull the bridge lever to lower the drawbridge", {}), lever)
			else:
				info = _info(id, GameText.text("d54.m5.obj.lever_guards", "Clear the xenos at the bridge lever", {}), lever)
		&"m5_bridge":
			info = _info(id, GameText.text("d54.m5.obj.bridge", "The drawbridge is lowering: guard the transport", {}), leaf)
			info["progress"] = bridge.progress()
		&"m5_board":
			info = _info(id, GameText.text("d54.m5.obj.board", "Board the rear of the transport to evacuate", {}), cart)
			if board_time > 0.0:
				info["progress"] = clampf(board_time / board_hold, 0.0, 1.0)
		&"m5_ride":
			info = _info(id, GameText.text("d54.m5.obj.ride", "Evacuating: stay aboard", {}), exit_marker)
			info["progress"] = ride_ratio()
		_:
			return _info(&"done", GameText.text("d54.m5.obj.done", "Evacuation complete", {}), null)
	return info


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


## Current step id, derived from real state (no stored step index).
func current_step() -> StringName:
	if finished_run:
		return &"done"
	if departed:
		return &"m5_ride"
	if bridge_down:
		return &"m5_board"
	if lever_pulled:
		return &"m5_bridge"
	if core_loaded:
		return &"m5_lever"
	return &"m5_core"


## Ordered step ids (checks iterate them).
func step_ids() -> Array[StringName]:
	return [&"m5_core", &"m5_lever", &"m5_bridge", &"m5_board", &"m5_ride", &"done"]


## 0..1 of the departure run (cart start -> exit).
func ride_ratio() -> float:
	return clampf((cart.progress_m - _start_m) / maxf(_exit_m - _start_m, 0.01), 0.0, 1.0)


## True while the marine stands on the cart's rear deck (cart-local box above the deck).
func is_aboard() -> bool:
	if player == null or not player.alive:
		return false
	var local := cart.global_transform.affine_inverse() * player.global_position
	return absf(local.x) <= 1.35 and local.z >= -1.2 and local.z <= 3.25 and local.y >= 0.7 and local.y <= 2.6


# ---------- Flow ----------


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done":
		return
	_clock += delta
	stats["time"] = _clock
	if _on_wing(player.global_position):
		stats["visited_wing"] = true
	if not _fired.has(&"flyer") and (_clock >= flyer_delay or _on_wing(player.global_position)):
		_fired[&"flyer"] = true
		_spawn_group(&"d54m5_wing_flyer", &"winged", &"wing", 0.0)
	if core_loaded and not lever_pulled:
		lever.set_enabled(lever_clear())
	if bridge_down and not _fired.has(&"flank") and _clock >= _bridge_down_at + flank_delay:
		_fired[&"flank"] = true
		_send_gate(&"horde", "../Gates/GateSE", flank_xenos, &"xeno", 0.0)
	if bridge_down and not departed:
		if is_aboard():
			board_time += delta
			if board_time >= board_hold:
				_depart()
		else:
			board_time = 0.0
	if departed and not finished_run:
		_update_ride()
	_run_queue()
	_cull_fallen()
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())


## Safety net: an enemy that left the world (fell below the moat floor) is removed.
func _cull_fallen() -> void:
	for node in encounters.get_children():
		var e := node as Node3D
		if e != null and e.global_position.y < -12.0 and e.has_method(&"is_alive"):
			stats["culled"] = int(stats.get("culled", 0)) + 1
			e.queue_free()


func _on_wing(p: Vector3) -> bool:
	return p.y > 3.0 and p.x < -13.5 and p.z < 22.0


func _on_core_delivered() -> void:
	if core_loaded:
		return
	core_loaded = true
	_core_at = _clock
	stats["core_at"] = snappedf(_clock, 0.1)
	stats["core_route"] = "wing" if bool(stats.get("visited_wing", false)) else "yard"
	headlights.visible = true
	GameState.notify(&"d54.m5.core_loaded", "Core loaded, the lights are on. Clear the east gate and pull the bridge lever", {})
	_save_checkpoint(&"core", "Checkpoints/CP_Core")
	_arm_east_wave()
	_set_phase(&"lever")


## The bridge gate can be pulled once the east-gate squad is down (none alive, none still queued).
func lever_clear() -> bool:
	if _clock - _core_at >= lever_guard_max:
		return true
	if segment_alive(&"lever") > 0:
		return false
	return not _queue.any(func(q: Dictionary) -> bool: return q["segment"] == &"lever")


func _arm_east_wave() -> void:
	if _fired.has(&"east"):
		return
	_fired[&"east"] = true
	_send_gate(&"lever", "../Gates/GateE", east_xenos, &"xeno", 0.0)
	_send_gate(&"lever", "../Gates/GateE", east_spitters, &"spitter", 0.45 * float(east_xenos))


func _on_lever() -> void:
	if lever_pulled:
		return
	lever_pulled = true
	stats["lever_at"] = snappedf(_clock, 0.1)
	_save_checkpoint(&"bridge", "Checkpoints/CP_Bridge")
	bridge.move_to_open(bridge_seconds)
	GameState.notify(&"d54.m5.bridge", "The drawbridge is lowering. The horde is coming across", {})
	_set_phase(&"bridge")


func _on_bridge_finished() -> void:
	if not lever_pulled or bridge_down or not bridge.is_open():
		return
	bridge_down = true
	_bridge_down_at = _clock
	_release_horde()
	GameState.notify(&"d54.m5.board_hint", "Board the rear deck: it leaves once you're aboard", {})
	_set_phase(&"board")


func _release_horde() -> void:
	if _fired.has(&"horde"):
		return
	_fired[&"horde"] = true
	_spawn_group(&"d54m5_horde", &"xeno", &"horde", 0.0)
	_spawn_group(&"d54m5_horde_bloater", &"bloater", &"horde", 1.0)
	_spawn_group(&"d54m5_horde_brute", &"elite", &"horde", 2.0)


func _depart() -> void:
	departed = true
	alive_at_departure = alive_count()
	stats["alive_at_departure"] = alive_at_departure
	stats["depart_at"] = snappedf(_clock, 0.1)
	player.invulnerable = true
	cart.speed = ride_speed
	cart.start()
	_calm_enemies()
	GameState.notify(&"d54.m5.depart", "The transport is moving!", {})
	_set_phase(&"ride")


## Riding is safe: enemies drop the marine as a target and stay put (no chase after the cart).
func _calm_enemies() -> void:
	for node in encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			node.set(&"target", null)
			if node.has_method(&"_set_state"):
				node.call(&"_set_state", &"idle")


func _update_ride() -> void:
	if is_aboard():
		if not cart.is_running() and cart.progress_m < cart.track_length() - 0.05:
			cart.resume()
	elif cart.is_running():
		cart.halt()
		stats["ride_holds"] = int(stats.get("ride_holds", 0)) + 1
	# Enemies re-noticing the rider are calmed again (riding stays a safe zone).
	for node in encounters.get_children():
		if node.get(&"target") != null and node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			node.set(&"target", null)
			if node.has_method(&"_set_state"):
				node.call(&"_set_state", &"idle")
	if not bridge_fallen and cart.progress_m >= _bridge_fall_m:
		bridge_fallen = true
		leaf.move_to_open(leaf_fall_seconds)
		(leaf as Node as CollisionObject3D).collision_layer = 0
	if cart.progress_m >= _exit_m - 0.05 and is_aboard():
		_finish()


func _finish() -> void:
	finished_run = true
	stats["time"] = _clock
	stats["belfry_hidden"] = not belfry_visible_from(player.eye_position())
	_set_phase(&"done")
	player.invulnerable = false
	completed.emit(stats.duplicate())


## Ray test: can the distant belfry's bell chamber be seen from `eye` (world collision only)?
func belfry_visible_from(eye: Vector3) -> bool:
	var space := level.get_world_3d().direct_space_state
	for local in [Vector3(0, 28.6, 0), Vector3(0, 36.0, 0)]:
		var to: Vector3 = belfry.global_transform * local
		var q := PhysicsRayQueryParameters3D.create(eye, to, 1)
		if player != null:
			q.exclude = [player.get_rid()]
		if space.intersect_ray(q).is_empty():
			return true
	return false


# ---------- Spawning ----------


func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) if ResourceLoader.exists(path) else load(XENO_PATH)
	return _scenes[path] as PackedScene


## Opening: the fountain pack feeds in the yard, spitters hold the wing gallery (queued one per
## frame after the load stager; nothing is instanced in the cold first frame).
func _spawn_opening() -> void:
	if _fired.has(&"opening"):
		return
	_fired[&"opening"] = true
	var i := 0
	for node in level.call(&"members", &"d54m5_yard_pack"):
		_queue.append({ "at": 0.5 + 0.05 * float(i), "pos": (node as Node3D).global_position, "kind": &"xeno", "segment": &"yard", "feed": true, "notice": false })
		i += 1
	for node in level.call(&"members", &"d54m5_wing_spitter"):
		_queue.append({ "at": 0.8 + 0.05 * float(i), "pos": (node as Node3D).global_position, "kind": &"spitter", "segment": &"wing", "notice": false })
		i += 1


func _spawn_group(group: StringName, kind: StringName, segment: StringName, delay: float) -> void:
	var i := 0
	for node in level.call(&"members", group):
		_queue.append(
				{
					"at": _clock + delay + 0.25 * float(i),
					"pos": (node as Node3D).global_position,
					"kind": kind,
					"segment": segment,
					"notice": true,
				}
		)
		i += 1


## A side gate opens (shutter up, lamp red) `warn_seconds` before its first enemy steps out.
func _send_gate(segment: StringName, gate_path: String, count: int, kind: StringName, delay: float) -> void:
	var gate := get_node_or_null(gate_path) as Node3D
	if gate == null or count <= 0:
		return
	var shutter := gate.get_node("Shutter")
	if not bool(shutter.call(&"is_open")) and not bool(shutter.call(&"is_moving")):
		shutter.call(&"move_to_open", warn_seconds)
	var body := shutter.get_node_or_null("Body") as CollisionObject3D
	if body != null:
		body.collision_layer = 0
	_set_gate_lamp(gate, true)
	var spawn := gate.get_node("Spawn") as Node3D
	for i in count:
		_queue.append(
				{
					"at": _clock + delay + warn_seconds + 0.45 * float(i),
					"pos": spawn.global_position,
					"kind": kind,
					"segment": segment,
					"notice": true,
					"jitter": true,
				}
		)


func _set_gate_lamp(gate: Node3D, hot: bool) -> void:
	var lamp := gate.get_node_or_null("Lamp") as MeshInstance3D
	if lamp == null or not lamp.material_override is StandardMaterial3D:
		return
	var mat := lamp.material_override as StandardMaterial3D
	var color := Color(1.0, 0.15, 0.08) if hot else Color(0.25, 0.08, 0.05)
	mat.albedo_color = color
	mat.emission = color
	mat.emission_energy_multiplier = 4.0 if hot else 1.0


func _reset_gates() -> void:
	for gate in get_node("../Gates").get_children():
		var shutter := gate.get_node_or_null("Shutter")
		if shutter == null:
			continue
		shutter.call(&"snap_closed")
		var body := shutter.get_node_or_null("Body") as CollisionObject3D
		if body != null:
			body.collision_layer = 1
		_set_gate_lamp(gate as Node3D, false)


func _run_queue() -> void:
	var i := 0
	while i < _queue.size():
		var item: Dictionary = _queue[i]
		if float(item["at"]) > _clock:
			i += 1
			continue
		if alive_count() >= alive_cap:
			item["at"] = _clock + 0.4
			i += 1
			continue
		_queue.remove_at(i)
		var pos: Vector3 = item["pos"]
		if bool(item.get("jitter", false)):
			pos += Vector3(_rng.randf_range(-0.8, 0.8), 0.0, _rng.randf_range(-0.8, 0.8))
		var notice: bool = bool(item.get("notice", true)) and not departed
		var enemy := _spawn_enemy(pos, item["kind"], item["segment"], notice)
		if enemy != null and bool(item.get("feed", false)) and enemy.has_method(&"setup_feeding"):
			enemy.call(&"setup_feeding", feeding_wake_radius)
		# One spawn per physics frame (no instancing spikes when a wave opens).
		break


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName, notice: bool) -> Node3D:
	var path := XENO_PATH
	match kind:
		&"spitter":
			path = SPITTER_PATH
		&"winged":
			path = WINGED_PATH
		&"bloater":
			path = BLOATER_PATH
		&"elite":
			path = BRUTE_PATH
	var enemy := _scene(path).instantiate() as Node3D
	enemy.name = "%s_%d" % [String(kind).capitalize(), _rng.randi() % 100000]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", kind)
	if kind == &"elite":
		enemy.set_meta(&"elite", true)
	encounters.add_child(enemy)
	enemy.global_position = pos
	var to := player.global_position - pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	GameState.register_enemies(1)
	if notice:
		if enemy.has_method(&"setup_swarm"):
			enemy.call(&"setup_swarm", player, false, Vector3.INF)
		else:
			enemy.call(&"_notice", player)
	if notice and ResourceLoader.exists(INTRO_PATH):
		var intro: StringName = &""
		match kind:
			&"elite":
				intro = &"brute"
			&"bloater", &"winged":
				intro = kind
		if intro != &"":
			(load(INTRO_PATH) as Script).call(&"announce", self, intro)
	return enemy


func alive_count() -> int:
	var count := 0
	for node in encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func segment_alive(segment: StringName) -> int:
	var count := 0
	for node in encounters.get_children():
		if (
				node.get_meta(&"segment", &"") == segment
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
		):
			count += 1
	return count


## Spawns still waiting in the queue (checks).
func queued_count() -> int:
	return _queue.size()


# ---------- Checkpoints ----------


func _save_checkpoint(id: StringName, path: String) -> void:
	var spot := level.get_node_or_null(path) as Node3D
	if spot == null:
		return
	checkpoint_id = id
	_checkpoint = { "id": id, "transform": spot.global_transform, "fired": _fired.duplicate() }
	checkpoint_reached.emit(id)
	GameState.notify(&"d54.m5.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Back to the last checkpoint: every enemy is removed, the core stays aboard, a pulled lever stays
## down and the bridge stays lowered; the cart waits at the platform. Encounters fired before the
## checkpoint stay spent (opening pack, flyer); the beat after it is re-armed once: CP_Core
## re-sends the east-gate squad, CP_Bridge re-releases the horde (the bridge is down again at once).
func restore_checkpoint(new_player: FpsPlayer) -> void:
	if _checkpoint.is_empty():
		return
	player = new_player
	player.invulnerable = false
	var xform: Transform3D = _checkpoint["transform"]
	player.global_transform = Transform3D(Basis(Vector3.UP, xform.basis.get_euler().y), xform.origin)
	player.velocity = Vector3.ZERO
	for node in encounters.get_children():
		if node.has_method(&"is_alive"):
			node.queue_free()
	_queue.clear()
	_reset_gates()
	_fired = (_checkpoint["fired"] as Dictionary).duplicate()
	finished_run = false
	departed = false
	bridge_fallen = false
	board_time = 0.0
	alive_at_departure = -1
	socket.mark_used()
	headlights.visible = true
	cart.restore_state(_start_m, false)
	leaf.snap_closed()
	(leaf as Node as CollisionObject3D).collision_layer = 1
	if lever_pulled:
		lever.mark_used()
		bridge.snap_open()
		bridge_down = true
		_bridge_down_at = _clock
		_release_horde()
		_set_phase(&"board")
	else:
		lever.reset_lever()
		_core_at = _clock
		bridge.snap_closed()
		bridge_down = false
		_arm_east_wave()
		_set_phase(&"lever")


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
