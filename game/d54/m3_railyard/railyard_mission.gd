class_name D54RailyardMission
extends Node
## D54-M3 "运棺铁轨" (docs/design_d54.md §4 M3, docs/execution/D54-M3.md): escort the armoured
## transport cart (game/d54/common/TransportCart.tscn) through a night railyard. Two locked switches
## (shared D54LeverSwitch, thrown in any order) block only the cart: it parks safely before an unthrown switch and waits;
## a switch thrown before the cart comes is driven through without stopping (the promise: arriving
## first and arriving late both continue). After switch 2 the cart turns back onto the main line and
## smashes the thin yard door (its leaves fall, the lift behind it lights green): the lift seen
## through the door gap on entry becomes the exit. `completed` = the cart parked at the track end in
## the lift and the marine inside the lift zone. Progress = the cart's position along the track.
## The cart has durability; xenos go for it (BastionRaider decoy), at 0 it stops and smokes and
## repairs itself once the enemies near it are dead (never a failure).
## Mission contract (docs/plan.md D-40): start_mission, objective_info, completed, checkpoint
## signals / has_checkpoint / restore_checkpoint, stats.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

const XENO_PATH := "res://game/v2/enemies/Xeno.tscn"
const RAIDER_PATH := "res://game/v2/bastion/BastionRaider.tscn"
const SPITTER_PATH := "res://game/v2/enemies/XenoSpitter.tscn"
const BRUTE_PATH := "res://game/v2/enemies/XenoBrute.tscn"
const PREWARM_SCRIPT := "res://game/v2/foundry/monster_prewarm.gd"
const PREWARM_PATHS: PackedStringArray = [
	"res://game/v2/enemies/XenoSpitter.tscn",
	"res://game/v2/enemies/XenoBrute.tscn",
]
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"

@export var seed_value: int = 54
@export var prewarm_delay: float = 1.0
## Seconds after the mission start before the cart pulls away.
@export var cart_start_delay: float = 3.0
## Hard cap of live enemies (design §5: ≤ 22 on screen).
@export var alive_cap: int = 22
## Lift zone half extents (x, z) around Waypoints/LiftCenter.
@export var lift_half_extents: Vector2 = Vector2(4.2, 5.8)
@export var door_fall_seconds: float = 0.9
## Cart cruise speed on the straights and its crawl over the points / S-curves (m/s).
@export var cruise_speed: float = 1.05
@export var points_speed: float = 0.7
## The cart holds (waits for its escort) while the marine is farther than this behind it and no
## switch has been thrown ahead of it (the shed route: an early switch lets it roll on).
@export var escort_leash: float = 26.0
## A switch stays locked while live guards of its segment stand within this radius of the lever.
@export var guard_lock_radius: float = 12.0
## Track span (metres from each stop) over which the crawl applies.
@export var points_span: float = 30.0
@export_group("Encounters")
## Raiders that come for the cart through the east gate on the start lane.
@export var lane_raiders: int = 5
## Raiders sent at the cart after switch 1 (gates E2 + W1).
@export var yard_raiders: int = 7
## Raiders sent at the cart while it waits at switch 2 / after it (gate N1).
@export var s2_raiders: int = 5
## Last push on the way to the door (gates W1 + E2), with spitters back on the stacks.
@export var door_raiders: int = 7
## Metres past switch 2 at which the last push starts.
@export var door_wave_after_s2: float = 14.0
@export var warn_seconds: float = 1.2
@export var feeding_wake_radius: float = 9.0
@export var melee_kill_armor: float = 6.0
## Raiders bite the cart within this flat distance of its centre (the cart is 2.6 x 6.6 m).
@export var raider_bite_reach: float = 2.7
@export var raider_bite_damage: float = 9.0

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
var s1_thrown: bool = false
var s2_thrown: bool = false
var door_broken: bool = false
var finished_run: bool = false
var checkpoint_id: StringName = &""
## Stop ids the cart actually parked at (checks: early switch = no stop).
var waited_at: Array[StringName] = []
var cart_disables: int = 0
var cart_repairs: int = 0

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _start_left: float = 0.0
var _queue: Array[Dictionary] = []
var _fired: Dictionary = {}
var _checkpoint: Dictionary = {}
var _melee_hint_shown: bool = false
var _scenes: Dictionary = {}
var _door_break_m: float = 0.0
var _lane_wave_m: float = 0.0
var _yard_raid_m: float = 0.0
var _stop_s1_m: float = 0.0
var _stop_s2_m: float = 0.0

@onready var cart: D54TransportCart = get_node("../Track/Cart") as D54TransportCart
@onready var lever_s1: D54LeverSwitch = get_node("../Switches/LeverS1") as D54LeverSwitch
@onready var lever_s2: D54LeverSwitch = get_node("../Switches/LeverS2") as D54LeverSwitch
@onready var points_s1: Node3D = get_node("../Track/PointsS1/Blades") as Node3D
@onready var points_s2: Node3D = get_node("../Track/PointsS2/Blades") as Node3D
@onready var encounters: Node3D = get_node("../Encounters") as Node3D
@onready var door_leaf_w: Node3D = get_node("../YardDoor/LeafW") as Node3D
@onready var door_leaf_e: Node3D = get_node("../YardDoor/LeafE") as Node3D
@onready var door_guard: StaticBody3D = get_node("../YardDoor/GapGuard") as StaticBody3D
@onready var lift_center: Node3D = get_node("../Waypoints/LiftCenter") as Node3D
@onready var lift_stand: Node3D = get_node("../Waypoints/LiftStand") as Node3D
@onready var door_target: Node3D = get_node("../Track/DoorBreak") as Node3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"d54_mission")
	lever_s1.pulled.connect(_on_lever.bind(&"s1"))
	lever_s2.pulled.connect(_on_lever.bind(&"s2"))
	cart.arrived.connect(_on_cart_arrived)
	cart.disabled.connect(_on_cart_disabled)
	cart.repaired.connect(_on_cart_repaired)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)
	var track := get_node("../Track")
	_stop_s1_m = float(track.get_node("StopS1").get_meta(&"progress_m"))
	_stop_s2_m = float(track.get_node("StopS2").get_meta(&"progress_m"))
	_door_break_m = float(track.get_node("DoorBreak").get_meta(&"progress_m"))
	_lane_wave_m = float(track.get_node("LaneWave").get_meta(&"progress_m"))
	_yard_raid_m = float(track.get_node("YardRaid").get_meta(&"progress_m"))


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
		"mission_id": &"d54_railyard",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"cart_disables": 0,
	}
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	if get_node_or_null("../RuntimeMonsterPrewarm") == null:
		(load(PREWARM_SCRIPT) as Script).call(&"run_for", level, PREWARM_PATHS, prewarm_delay)
	lever_s1.reset_lever()
	lever_s2.reset_lever()
	s1_thrown = false
	s2_thrown = false
	door_broken = false
	finished_run = false
	waited_at.clear()
	_fired.clear()
	_set_points(points_s1, false)
	_set_points(points_s2, false)
	_set_door(false)
	_set_lift_lamps(false)
	cart.restore_state(float(cart.start_progress_m), false)
	_arm_stops()
	_start_left = cart_start_delay
	_spawn_feeding_pack()
	_set_phase(&"escort")


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	var info: Dictionary
	match id:
		&"m3_escort":
			info = _info(id, GameText.text("d54.m3.obj.escort", "Escort the transport", {}), cart)
		&"m3_switch1":
			var key := (
					"d54.m3.obj.switch1_wait" if cart.waiting_at() == &"s1"
					else "d54.m3.obj.switch1"
			)
			var text := "The transport is waiting: throw the first switch" if cart.waiting_at() == &"s1" else "Throw the first switch before the transport arrives"
			if not lever_s1.enabled:
				key = "d54.m3.obj.switch1_guards"
				text = "Clear the xenos at the first switch"
			info = _info(id, GameText.text(key, text, {}), lever_s1)
		&"m3_switch2":
			var key := (
					"d54.m3.obj.switch2_wait" if cart.waiting_at() == &"s2"
					else "d54.m3.obj.switch2"
			)
			var text := "The transport is waiting: throw the second switch" if cart.waiting_at() == &"s2" else "Throw the second switch"
			if not lever_s2.enabled:
				key = "d54.m3.obj.switch2_guards"
				text = "Clear the guards at the second switch"
			info = _info(id, GameText.text(key, text, {}), lever_s2)
		&"m3_repair":
			info = _info(id, GameText.text("d54.m3.obj.repair", "The transport is down: clear nearby enemies", {}), cart)
		&"m3_door":
			info = _info(id, GameText.text("d54.m3.obj.door", "Follow the transport through the yard gate", {}), cart)
		&"m3_lift":
			info = _info(id, GameText.text("d54.m3.obj.lift", "Enter the lift", {}), lift_stand)
		_:
			return _info(&"done", GameText.text("d54.m3.obj.done", "Mission complete", {}), null)
	info["progress"] = cart.progress_ratio()
	info["secondary_progress"] = cart.health_ratio()
	return info


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


## Current step id, derived from real state (no stored step index).
func current_step() -> StringName:
	if finished_run:
		return &"done"
	if cart.is_disabled():
		return &"m3_repair"
	if door_broken:
		return &"m3_lift"
	if s1_thrown:
		if s2_thrown:
			return &"m3_door"
		return &"m3_switch2"
	# Before switch 1: once the cart rolls, the switch ahead is the objective (go first or follow).
	if cart.progress_m >= _lane_wave_m or cart.waiting_at() == &"s1":
		return &"m3_switch1"
	return &"m3_escort"


## Ordered step ids (checks iterate them; m3_repair is an interrupt, not in the chain).
func step_ids() -> Array[StringName]:
	return [&"m3_escort", &"m3_switch1", &"m3_switch2", &"m3_door", &"m3_lift", &"done"]


# ---------- Flow ----------


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done":
		return
	_clock += delta
	stats["time"] = _clock
	if _start_left > 0.0:
		_start_left -= delta
		if _start_left <= 0.0:
			cart.start()
			GameState.notify(&"d54.m3.cart_start", "The transport is moving", {})
	var m: float = cart.progress_m
	var crawl := (
			(m >= _stop_s1_m - 2.0 and m <= _stop_s1_m + points_span)
			or (m >= _stop_s2_m - 2.0 and m <= _stop_s2_m + points_span)
	)
	cart.speed = points_speed if crawl else cruise_speed
	_update_leash()
	_update_lever_locks()
	if not _fired.has(&"lane") and m >= _lane_wave_m:
		_fired[&"lane"] = true
		_send_raiders(&"lane", "../Gates/GateE1", lane_raiders, 0.0)
	if (
			not _fired.has(&"roof")
			and (
					m >= _lane_wave_m + 8.0
					or _near(player.global_position, Vector3(-10, 0, 44), 14.0)
			)
	):
		_fired[&"roof"] = true
		_spawn_group(&"d54m3_roof", &"spitter", &"roof")
	if s1_thrown and not _fired.has(&"yard") and m >= _yard_raid_m:
		_fired[&"yard"] = true
		_send_raiders(&"yard", "../Gates/GateE2", yard_raiders / 2, 0.0)
		_send_raiders(&"yard", "../Gates/GateW1", yard_raiders - yard_raiders / 2, 0.6)
		_spawn_group(&"d54m3_stack", &"spitter", &"yard")
	# Switch-2 guards feed beside the lever from switch 1 on (or once the marine runs ahead).
	if not _fired.has(&"s2_guard") and (s1_thrown or _near(player.global_position, lever_s2.global_position, 34.0)):
		_fired[&"s2_guard"] = true
		for node in level.call(&"members", &"d54m3_s2_pack"):
			_queue_feeder((node as Node3D).global_position, &"s2", 0.0)
		# The brute guards the lever with its pack (the elite melee break-through of this switch).
		_spawn_group(&"d54m3_s2_brute", &"elite", &"s2")
	if (
			not _fired.has(&"s2")
			and (
					m >= _stop_s2_m - 14.0
					or _near(player.global_position, lever_s2.global_position, 16.0)
			)
	):
		_fired[&"s2"] = true
		_send_raiders(&"s2", "../Gates/GateN1", s2_raiders, 1.0)
	if (
			s1_thrown
			and s2_thrown
			and not _fired.has(&"door")
			and m >= _stop_s2_m + door_wave_after_s2
	):
		_fired[&"door"] = true
		_send_raiders(&"door", "../Gates/GateW1", door_raiders - door_raiders / 3, 0.0)
		_send_raiders(&"door", "../Gates/GateE2", door_raiders / 3, 0.8)
		_spawn_group(&"d54m3_stack", &"spitter", &"door")
	if s1_thrown and s2_thrown and not door_broken and m >= _door_break_m:
		_break_door()
	if door_broken and not finished_run and cart.at_end() and _in_lift(player.global_position):
		_finish()
	_run_queue()
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())


## Escort leash: the cart rolls while the marine keeps up (or has gone ahead); it holds when he is
## far behind. Uses halt()/resume() only, so the switch stops and waits are untouched.
func _update_leash() -> void:
	if _start_left > 0.0 or cart.at_end() or cart.is_disabled():
		return
	var to := player.global_position - cart.global_position
	var ahead: float = -to.dot(cart.global_basis.z)
	var far_behind := to.length() > escort_leash and ahead < 0.0
	if far_behind and cart.is_running():
		cart.halt()
		stats["leash_holds"] = int(stats.get("leash_holds", 0)) + 1
	elif not far_behind and not cart.is_running():
		cart.resume()


## Switch guards: a lever cannot be pulled while any of its guards lives (prompt hidden), nor while
## other enemies of its segment stand within guard_lock_radius of it.
func _update_lever_locks() -> void:
	lever_s1.set_enabled(s1_thrown or _guards_near(&"s1", lever_s1) == 0)
	lever_s2.set_enabled(s2_thrown or _guards_near(&"s2", lever_s2) == 0)


func _guards_near(segment: StringName, lever: Node3D) -> int:
	var n := 0
	for node in encounters.get_children():
		if node.get_meta(&"segment", &"") != segment or not node.has_method(&"is_alive") or not bool(node.call(&"is_alive")):
			continue
		# Guards (feeders, the brute) lock the lever wherever they are; raiders only near it.
		if bool(node.get_meta(&"guard", false)) or _near((node as Node3D).global_position, lever.global_position, guard_lock_radius):
			n += 1
	if segment == &"s2" and not _fired.has(&"s2_guard"):
		n += 1
	# Guards still queued (spawning one per frame or behind their cue) also keep the lever locked.
	if _queue.any(func(q: Dictionary) -> bool: return q["segment"] == segment and q["gate"] == ""):
		n += 1
	return n


func _near(a: Vector3, b: Vector3, r: float) -> bool:
	return Vector2(a.x - b.x, a.z - b.z).length() <= r


func _in_lift(p: Vector3) -> bool:
	var c := lift_center.global_position
	return (
			absf(p.x - c.x) <= lift_half_extents.x
			and absf(p.z - c.z) <= lift_half_extents.y
			and absf(p.y - c.y) < 2.0
	)


## Queue a stop before each unthrown switch (thrown ones are driven through).
func _arm_stops() -> void:
	cart.clear_all_stops()
	if not s1_thrown:
		cart.stop_at(_stop_s1_m, &"s1")
	if not s2_thrown:
		cart.stop_at(_stop_s2_m, &"s2")


func _on_lever(which: StringName) -> void:
	if phase == &"idle" or phase == &"done":
		return
	if which == &"s1":
		if s1_thrown:
			return
		s1_thrown = true
		_set_points(points_s1, true)
		cart.clear_stop(&"s1")
		stats["s1_cart_waiting"] = cart.waiting_at() == &"s1"
		stats["s1_at"] = snappedf(_clock, 0.1)
		stats["s1_cart_m"] = snappedf(cart.progress_m, 0.1)
		stats["s1_guards_alive"] = segment_alive(&"s1")
		stats["s1_kills"] = int(stats["kills"])
		if cart.waiting_at() == &"s1":
			cart.resume()
		GameState.notify(&"d54.m3.switch1", "First switch thrown", {})
		_save_checkpoint(&"m3_s1", "Checkpoints/CP_S1")
	elif which == &"s2":
		if s2_thrown:
			return
		s2_thrown = true
		_set_points(points_s2, true)
		cart.clear_stop(&"s2")
		stats["s2_cart_waiting"] = cart.waiting_at() == &"s2"
		stats["s2_at"] = snappedf(_clock, 0.1)
		stats["s2_cart_m"] = snappedf(cart.progress_m, 0.1)
		stats["s2_guards_alive"] = segment_alive(&"s2")
		stats["s2_kills"] = int(stats["kills"])
		if cart.waiting_at() == &"s2":
			cart.resume()
		GameState.notify(&"d54.m3.switch2", "Second switch thrown: the transport turns to the gate", {})
		_save_checkpoint(&"m3_s2", "Checkpoints/CP_S2")


func _on_cart_arrived(stop_id: StringName) -> void:
	if stop_id == &"end":
		return
	waited_at.append(stop_id)
	GameState.notify(&"d54.m3.cart_wait", "The transport stops safely at the switch and waits", {})


func _on_cart_disabled() -> void:
	cart_disables += 1
	stats["cart_disables"] = cart_disables
	GameState.notify(&"d54.m3.cart_down", "The transport is down! Clear nearby enemies to repair it", {})


func _on_cart_repaired() -> void:
	cart_repairs += 1
	GameState.notify(&"d54.m3.cart_up", "Transport repaired, moving on", {})


func _set_points(blades: Node3D, thrown: bool) -> void:
	blades.rotation.y = deg_to_rad(-4.0) if thrown else 0.0
	var lamp := blades.get_parent().get_node_or_null("Signal/Lamp") as MeshInstance3D
	if lamp != null and lamp.material_override is StandardMaterial3D:
		var c := Color(0.3, 1.0, 0.45) if thrown else Color(1.0, 0.18, 0.1)
		var mat := lamp.material_override as StandardMaterial3D
		mat.albedo_color = c
		mat.emission = c


func _break_door() -> void:
	door_broken = true
	for leaf in [door_leaf_w, door_leaf_e]:
		leaf.call(&"move_to_open", door_fall_seconds)
		var body := leaf.get_node_or_null("Body") as CollisionObject3D
		if body != null:
			body.collision_layer = 0
	door_guard.collision_layer = 0
	var dust := get_node_or_null("../YardDoor/Dust") as CPUParticles3D
	if dust != null:
		dust.restart()
	var chips := get_node_or_null("../YardDoor/Chips") as CPUParticles3D
	if chips != null:
		chips.restart()
	_set_lift_lamps(true)
	CombatEvents.explosion.emit(door_target.global_position, 0.0)
	GameState.notify(&"d54.m3.door", "The transport smashed the gate: the lift is the exit", {})
	_set_phase(&"lift")


func _set_door(open: bool) -> void:
	for leaf in [door_leaf_w, door_leaf_e]:
		leaf.call(&"snap_open" if open else &"snap_closed")
		var body := leaf.get_node_or_null("Body") as CollisionObject3D
		if body != null:
			body.collision_layer = 0 if open else 1
	door_guard.collision_layer = 0 if open else 1


func _set_lift_lamps(exit_open: bool) -> void:
	var c := Color(0.3, 1.0, 0.45) if exit_open else Color(1.0, 0.6, 0.15)
	for path in ["../Lights/Lift_0", "../Lights/Lift_1"]:
		var l := get_node_or_null(path) as OmniLight3D
		if l != null:
			l.light_color = c
	var strip := get_node_or_null("../Lights/LiftLampStrip") as MeshInstance3D
	if strip != null and strip.material_override is StandardMaterial3D:
		var mat := strip.material_override as StandardMaterial3D
		mat.albedo_color = c
		mat.emission = c


func _finish() -> void:
	finished_run = true
	_set_phase(&"done")
	stats["time"] = _clock
	stats["waited_at"] = waited_at.duplicate()
	completed.emit(stats.duplicate())


# ---------- Spawning ----------


func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) if ResourceLoader.exists(path) else load(XENO_PATH)
	return _scenes[path] as PackedScene


## The opening pack at switch 1 feeds until the marine comes close (melee them clear).
func _spawn_feeding_pack() -> void:
	if _fired.has(&"s1_pack"):
		return
	_fired[&"s1_pack"] = true
	# Queued one per frame after the load stager (no instancing in the cold first frame).
	var i := 0
	for node in level.call(&"members", &"d54m3_s1_pack"):
		_queue_feeder((node as Node3D).global_position, &"s1", 0.5 + 0.05 * float(i))
		i += 1


func _spawn_group(group: StringName, kind: StringName, segment: StringName) -> void:
	var i := 0
	for node in level.call(&"members", group):
		_queue_spawn(
				(node as Node3D).global_position,
				kind,
				segment,
				warn_seconds + 0.3 * float(i),
				""
		)
		i += 1


## Raiders come through a perimeter gate: the shutter rises and its lamp turns red `warn_seconds`
## before the first one steps out (design §5: 0.8-1.5 s direction cue).
func _send_raiders(segment: StringName, gate_path: String, count: int, delay: float) -> void:
	var gate := get_node_or_null(gate_path) as Node3D
	if gate == null or count <= 0:
		return
	var shutter := gate.get_node("Shutter")
	shutter.call(&"move_to_open", warn_seconds)
	var body := shutter.get_node_or_null("Body") as CollisionObject3D
	if body != null:
		body.collision_layer = 0
	var lamp := gate.get_node_or_null("Lamp") as MeshInstance3D
	if lamp != null and lamp.material_override is StandardMaterial3D:
		var mat := lamp.material_override as StandardMaterial3D
		mat.albedo_color = Color(1.0, 0.15, 0.08)
		mat.emission = Color(1.0, 0.15, 0.08)
		mat.emission_energy_multiplier = 4.0
	var spawn := gate.get_node("Spawn") as Node3D
	for i in count:
		_queue_spawn(
				spawn.global_position,
				&"raider",
				segment,
				delay + warn_seconds + 0.45 * float(i),
				gate_path
		)


func _reset_gates() -> void:
	for gate in get_node("../Gates").get_children():
		var shutter := gate.get_node("Shutter")
		shutter.call(&"snap_closed")
		var body := shutter.get_node_or_null("Body") as CollisionObject3D
		if body != null:
			body.collision_layer = 1
		var lamp := gate.get_node_or_null("Lamp") as MeshInstance3D
		if lamp != null and lamp.material_override is StandardMaterial3D:
			var mat := lamp.material_override as StandardMaterial3D
			mat.albedo_color = Color(0.25, 0.08, 0.05)
			mat.emission = Color(0.25, 0.08, 0.05)
			mat.emission_energy_multiplier = 1.0


func _queue_spawn(
		pos: Vector3,
		kind: StringName,
		segment: StringName,
		delay: float,
		gate: String
) -> void:
	_queue.append(
			{ "at": _clock + delay, "pos": pos, "kind": kind, "segment": segment, "gate": gate }
	)


## A feeding guard (sleeps in place until the marine comes within feeding_wake_radius).
func _queue_feeder(pos: Vector3, segment: StringName, delay: float) -> void:
	_queue.append({ "at": _clock + delay, "pos": pos, "kind": &"xeno", "segment": segment, "gate": "", "feed": true })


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
		if bool(item.get("feed", false)):
			var feeder := _spawn_enemy(item["pos"], &"xeno", item["segment"], false)
			if feeder != null:
				feeder.set_meta(&"guard", true)
			if feeder != null and feeder.has_method(&"setup_feeding"):
				feeder.call(&"setup_feeding", feeding_wake_radius)
			break
		var pos: Vector3 = (
				item["pos"]
				+ Vector3(_rng.randf_range(-0.8, 0.8), 0.0, _rng.randf_range(-0.8, 0.8))
		)
		_spawn_enemy(pos, item["kind"], item["segment"], true)
		# One spawn per physics frame (no instancing spikes when a wave opens).
		break


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName, notice: bool) -> Node3D:
	var path := XENO_PATH
	match kind:
		&"raider":
			path = RAIDER_PATH
		&"spitter":
			path = SPITTER_PATH
		&"elite":
			path = BRUTE_PATH
	var enemy := _scene(path).instantiate() as Node3D
	enemy.name = "%s_%d" % [String(kind).capitalize(), _rng.randi() % 100000]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", kind)
	if kind == &"elite":
		enemy.set_meta(&"elite", true)
		enemy.set_meta(&"guard", true)
	encounters.add_child(enemy)
	enemy.global_position = pos
	var to := (player.global_position if kind != &"raider" else cart.global_position) - pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	GameState.register_enemies(1)
	if kind == &"raider" and enemy.has_method(&"set_decoy"):
		enemy.set(&"bite_reach", raider_bite_reach)
		enemy.set(&"bite_damage", raider_bite_damage)
		enemy.call(&"set_decoy", cart)
	if notice:
		if enemy.has_method(&"setup_swarm"):
			enemy.call(&"setup_swarm", player, false, Vector3.INF)
		else:
			enemy.call(&"_notice", player)
	if kind == &"elite" and path == BRUTE_PATH and ResourceLoader.exists(INTRO_PATH):
		(load(INTRO_PATH) as Script).call(&"announce", self, &"brute")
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


# ---------- Checkpoints ----------


func _save_checkpoint(id: StringName, path: String) -> void:
	var spot := level.get_node_or_null(path) as Node3D
	if spot == null:
		return
	checkpoint_id = id
	_checkpoint = {
		"id": id,
		"transform": spot.global_transform,
		"cart_m": cart.progress_m,
		"fired": _fired.duplicate(),
	}
	checkpoint_reached.emit(id)
	GameState.notify(&"d54.m3.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Back to the last checkpoint: every enemy is removed, thrown switches stay thrown (levers used,
## points over), the cart goes back to where it was when the checkpoint was taken (full health,
## running toward the next unthrown switch), encounters already fired before the checkpoint stay
## spent; the ones after it are re-armed. The door is never locked: if it was broken it stays down.
func restore_checkpoint(new_player: FpsPlayer) -> void:
	if _checkpoint.is_empty():
		return
	player = new_player
	var xform: Transform3D = _checkpoint["transform"]
	(
			player.global_transform
	) = Transform3D(Basis(Vector3.UP, xform.basis.get_euler().y), xform.origin)
	player.velocity = Vector3.ZERO
	for node in encounters.get_children():
		if node.has_method(&"is_alive"):
			node.queue_free()
	_queue.clear()
	_reset_gates()
	_fired = (_checkpoint["fired"] as Dictionary).duplicate()
	finished_run = false
	if s1_thrown:
		lever_s1.mark_used()
	if s2_thrown:
		lever_s2.mark_used()
	_set_points(points_s1, s1_thrown)
	_set_points(points_s2, s2_thrown)
	var at: float = float(_checkpoint["cart_m"])
	if door_broken:
		at = maxf(at, cart.progress_m)
	cart.restore_state(at, true)
	_arm_stops()
	_start_left = 0.0
	_set_phase(&"lift" if door_broken else &"escort")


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
