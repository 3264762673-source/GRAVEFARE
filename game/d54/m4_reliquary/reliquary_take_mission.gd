class_name D54ReliquaryTakeMission
extends Node
## D54-M4 "逆取圣芯" (docs/design_d54.md §4 M4, docs/execution/D54-M4.md). `Mission` child of
## D54Reliquary.tscn; mission contract of docs/plan.md (D-40 任务合约扩展): start_mission /
## objective_info / completed / stats + checkpoint_reached / has_checkpoint / restore_checkpoint.
## Objective derived from real state on every read:
##   descend the ring ramps (route waypoints; passing the grate the marine sees the entry hall) ->
##   take the relic core at the bottom (E) -> power on: bottom lights turn electric white, hum, the
##   last ramp swings up out of reach, the side door drops (wave) and the cargo lift comes down ->
##   ride the lift (stand on the car) up behind the grate -> pull the lever (E): the grate slides up
##   -> walk into the evac ring in the entry hall = completed.
## Carrying the core changes nothing in movement or weapons: a HUD badge and a glow behind the
## marine's back. Checkpoints: the grate (first look), the core (after the take), the top (lift up).
## Restore: marine back at the checkpoint, machines kept in their state, live enemies removed,
## triggers fired after the checkpoint re-armed (triggers fired before it never repeat).

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

const Tuning := preload("res://game/v2/v2_tuning.gd")
const XENO_PATH := "res://game/v2/enemies/Xeno.tscn"
const KIND_PATHS: Dictionary = {
	&"xeno": "res://game/v2/enemies/Xeno.tscn",
	&"spitter": "res://game/v2/enemies/XenoSpitter.tscn",
	&"winged": "res://game/v2/enemies/XenoWinged.tscn",
	&"elite": "res://game/v2/enemies/XenoBrute.tscn",
}
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"

@export var seed_value: int = 54
@export var alive_cap: int = 22
@export var spawn_stagger: float = 0.35
## Seconds between a wave cue (door light + sound) and the first enemy stepping in.
@export var cue_lead: float = 1.0
@export_group("Machines")
@export var ramp_seconds: float = 2.5
## The lift comes down slowly: the bottom fight (power wave, winged) runs while it descends.
@export var lift_down_seconds: float = 54.0
@export var lift_up_seconds: float = 17.0
@export var grate_seconds: float = 1.6
@export var door_seconds: float = 1.2
@export var seal_seconds: float = 1.4
## Extraction hold at the plinth (pauses while the marine is beyond `extract_radius`).
@export var extract_seconds: float = 18.0
@export var extract_radius: float = 4.5
## Seconds after the take before the lift starts down (the power-on beat).
@export var power_delay: float = 1.5
@export var power_color: Color = Color(0.7, 0.85, 1.0)
@export var power_energy: float = 1.6
@export_group("Armour")
@export var melee_kill_armor: float = 6.0

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
## &"descend" -> &"powering" -> &"lift_down" -> &"lift_ready" -> &"lift_up" -> &"lever" -> &"open"
## -> &"won".
var stage: StringName = &"descend"
## Highest ring waypoint index reached while descending (-1 = still in the entry hall).
var route_index: int = -1
var core_taken: bool = false
## 0..1 while the core is being extracted (-1 = not started).
var extract_progress: float = -1.0
var extract_paused: bool = false
var grate_seen: bool = false
var checkpoint_id: StringName = &""
var fired: Dictionary = {}

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _stage_t: float = 0.0
var _queue: Array[Dictionary] = []
var _checkpoint: Dictionary = {}
var _scene_cache: Dictionary = {}
var _prewarm_started: bool = false
var _start_spawned: bool = false
var _melee_hint_shown: bool = false
var _debuts: Dictionary = {}
var _route: Array[Node3D] = []
var _cue_i: int = 0
var _grate_seen_at: float = 0.0
var _arrived_at: float = -1.0

@onready var core: Node3D = get_node("../Machines/RelicCore") as Node3D
@onready var last_ramp: Node3D = get_node("../Machines/LastRamp") as Node3D
@onready var lift: Node3D = get_node("../Machines/LiftCar") as Node3D
@onready var grate: Node3D = get_node("../Machines/Grate") as Node3D
@onready var lever: Node3D = get_node("../Machines/GateLever") as Node3D
@onready var side_door: Node3D = get_node("../Machines/SideDoor") as Node3D
@onready var evac: Node3D = get_node("../Machines/Evac") as Node3D
@onready var seals: Dictionary = {
	&"r2": get_node("../Machines/SealR2") as Node3D,
	&"r3": get_node("../Machines/SealR3") as Node3D,
	&"r4": get_node("../Machines/SealR4") as Node3D,
}
@onready var carried: Node3D = get_node("../Machines/CarriedCore") as Node3D
@onready var core_hud: CanvasLayer = get_node("../CoreHud") as CanvasLayer
@onready var ramp_link: NavigationLink3D = get_node("../NavLinks/RampLink") as NavigationLink3D
@onready var event_sound: AudioStreamPlayer3D = (
		get_node("../Machines/EventSound") as AudioStreamPlayer3D
)
@onready var lift_sound: AudioStreamPlayer3D = (
		get_node("../Machines/LiftCar/LiftSound") as AudioStreamPlayer3D
)
@onready var encounters: Node3D = get_node("../Encounters") as Node3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"d54m4_mission")
	GameText.language_changed.connect(_translate_badge)
	core.connect(&"engaged", _on_core_engaged)
	lever.connect(&"pulled", _on_lever_pulled)
	lift.connect(&"finished", _on_lift_finished)
	grate.connect(&"finished", _on_grate_finished)
	evac.connect(&"reached", _on_evac_reached)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)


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
		"mission_id": &"d54_reliquary",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
	}
	_route.clear()
	var nodes: Array = level.call(&"members", &"d54m4_route")
	nodes.sort_custom(func(a: Node, b: Node) -> bool: return int(a.get_meta(&"index")) < int(b.get_meta(&"index")))
	for n in nodes:
		_route.append(n as Node3D)
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	stage = &"descend"
	route_index = -1
	core_taken = false
	extract_progress = -1.0
	grate_seen = false
	fired.clear()
	_checkpoint.clear()
	core.call(&"reset_core")
	last_ramp.call(&"snap_closed")
	ramp_link.enabled = true
	lift.call(&"snap_closed")
	grate.call(&"snap_closed")
	side_door.call(&"snap_closed")
	for id in seals:
		_set_seal(id, false, false)
	lever.call(&"reset_lever")
	lever.call(&"set_enabled", false)
	evac.call(&"set_state", &"hidden")
	_apply_power(false)
	_set_carry(false)
	_start_spawned = false
	_set_phase(&"explore")


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	match id:
		&"d54_m4_clear":
			var seal_id := sealed_ahead()
			var left := _seal_left(seal_id)
			var info := _info(
					id,
					GameText.text("d54.m4.obj.clear", "Clear the attackers to open the gate ({count} left)", { "count": left }),
					seals[seal_id]
			)
			return info
		&"d54_m4_descend":
			return _info(
					id,
					GameText.text("d54.m4.obj.descend", "Take the ring ramps down the well and seize the core", {}),
					_next_waypoint()
			)
		&"d54_m4_core":
			return _info(id, GameText.text("d54.m4.obj.core", "Take the core at the bottom (E)", {}), core)
		&"d54_m4_extract":
			var pc := int(floor(extract_progress * 100.0))
			var key := "d54.m4.obj.extract_paused" if extract_paused else "d54.m4.obj.extract"
			var fallback := "Get back to the core! ({percent}%)" if extract_paused else "The core is coming loose: hold the plinth ({percent}%)"
			var ei := _info(id, GameText.text(key, fallback, { "percent": pc }), core)
			ei["progress"] = extract_progress
			return ei
		&"d54_m4_brute":
			var brute := _lift_brute()
			return _info(id, GameText.text("d54.m4.obj.brute", "Break through to the lift: kill the brute", {}), brute if brute != null else lift)
		&"d54_m4_power":
			var percent := int(floor(float(lift.call(&"progress")) * 100.0))
			var info := _info(
					id,
					GameText.text("d54.m4.obj.power", "Power's on, the cargo lift is coming down ({percent}%): hold the floor", { "percent": percent }),
					lift
			)
			info["progress"] = float(lift.call(&"progress"))
			return info
		&"d54_m4_lift":
			return _info(id, GameText.text("d54.m4.obj.lift", "Board the cargo lift below the grate", {}), lift)
		&"d54_m4_ride":
			return _info(id, GameText.text("d54.m4.obj.ride", "The lift is rising: hold on!", {}), lift)
		&"d54_m4_lever":
			return _info(id, GameText.text("d54.m4.obj.lever", "Pull the lever to open the grate (E)", {}), lever)
		&"d54_m4_evac":
			return _info(id, GameText.text("d54.m4.obj.evac", "Carry the core back to the entry hall", {}), evac)
	return _info(&"done", GameText.text("d54.m4.obj.done", "Mission complete", {}), null)


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


## Current step id, derived from real state.
func current_step() -> StringName:
	match stage:
		&"won":
			return &"done"
		&"open":
			return &"d54_m4_evac"
		&"lever":
			return &"d54_m4_lever"
		&"lift_up":
			return &"d54_m4_ride"
		&"lift_ready":
			if _segment_alive(&"lift") > 0:
				return &"d54_m4_brute"
			return &"d54_m4_lift"
		&"powering", &"lift_down":
			return &"d54_m4_power"
	if extract_progress >= 0.0:
		return &"d54_m4_extract"
	if not _route.is_empty() and route_index >= _route.size() - 1:
		return &"d54_m4_core"
	if sealed_ahead() != &"":
		return &"d54_m4_clear"
	return &"d54_m4_descend"


func step_ids() -> Array[StringName]:
	return [
		&"d54_m4_descend",
		&"d54_m4_clear",
		&"d54_m4_core",
		&"d54_m4_extract",
		&"d54_m4_power",
		&"d54_m4_brute",
		&"d54_m4_lift",
		&"d54_m4_ride",
		&"d54_m4_lever",
		&"d54_m4_evac",
		&"done",
	]


## The closed seal the marine is standing in front of (its wave fired), or &"".
func sealed_ahead() -> StringName:
	if stage != &"descend":
		return &""
	if route_index == 1 and fired.has(&"a1") and not _seal_open(&"r2"):
		return &"r2"
	if route_index >= 3 and route_index <= 4 and fired.has(&"a3") and not _seal_open(&"r3"):
		return &"r3"
	if route_index == 5 and fired.has(&"pit") and not _seal_open(&"r4"):
		return &"r4"
	return &""


## Segments each seal waits for (all must be cleared, live + queued).
func _seal_segments(id: StringName) -> Array[StringName]:
	if id == &"r2":
		return [&"start", &"a1"]
	if id == &"r4":
		return [&"a4", &"a2"]
	return [&"a2", &"a3"]


func _seal_waves(id: StringName) -> Array[StringName]:
	if id == &"r2":
		return [&"a1", &"a1b", &"a1c", &"a1d"]
	if id == &"r4":
		return [&"pit", &"pitb", &"pitc"]
	return [&"a3", &"a3b", &"a3c", &"a3d"]


func _seal_left(id: StringName) -> int:
	if id == &"":
		return 0
	var left := 0
	for seg in _seal_segments(id):
		left += _segment_alive(seg)
	return left


func _seal_open(id: StringName) -> bool:
	return bool((seals[id] as Node3D).call(&"is_open")) or bool((seals[id] as Node3D).call(&"is_moving"))


func _set_seal(id: StringName, open: bool, animate: bool) -> void:
	var seal := seals[id] as Node3D
	if open:
		if animate:
			seal.call(&"move_to_open", seal_seconds)
			_play_event("res://audio/sfx/world/door_open_01.wav", seal.global_position)
		else:
			seal.call(&"snap_open")
	else:
		seal.call(&"snap_closed")
	var color := Color(0.3, 1.0, 0.45) if open else Color(1.0, 0.2, 0.1)
	(seal.get_node("Lamp") as OmniLight3D).light_color = color
	var mat := (seal.get_node("LampMesh") as MeshInstance3D).material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = color


func _update_seals() -> void:
	for id in seals:
		if _seal_open(id):
			continue
		var armed := true
		if id == &"r4" and route_index < 5:
			armed = false
		for w in _seal_waves(id):
			armed = armed and fired.has(w)
		if armed and _seal_left(id) == 0:
			_set_seal(id, true, true)
			GameState.notify(&"d54.m4.seal", "Gate open: keep going down", {})


func _next_waypoint() -> Node3D:
	if _route.is_empty():
		return core
	return _route[mini(route_index + 1, _route.size() - 1)]


## Where on the route the marine is: rim / ring / grate walk / bottom / lift / hall.
func zone_of(p: Vector3) -> StringName:
	if p.z > 12.9:
		return &"hall"
	if absf(p.x) < 2.5 and p.z > 10.0:
		return &"lift"
	if p.y < -4.0:
		return &"bottom"
	if p.y > 4.0:
		return &"rim"
	if p.y > 1.0:
		return &"ring_high"
	if p.y > -1.0:
		if p.z > 6.5:
			return &"grate_walk"
		return &"ring_mid"
	return &"ring_low"


# ---------- Update ----------


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done":
		return
	if core_taken:
		_follow_carry()
	if not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	if not _start_spawned:
		var staged := get_node_or_null("../LoadStager")
		if staged == null or bool(staged.call(&"is_done")):
			_start_spawned = true
			_check_triggers()
	if not _prewarm_started and _start_spawned:
		_prewarm_started = true
		var prewarm := get_node_or_null("../MonsterPrewarm")
		if prewarm != null:
			prewarm.call(&"begin")
	_update_route()
	if extract_progress >= 0.0:
		_update_extract(delta)
	if _start_spawned:
		_check_triggers()
		_update_seals()
	match stage:
		&"lift_down":
			if float(lift.call(&"progress")) > 0.9:
				_brute_wave()
		&"powering":
			_stage_t += delta
			_apply_power_t(clampf(_stage_t / maxf(power_delay, 0.01), 0.0, 1.0))
			if _stage_t >= power_delay:
				stage = &"lift_down"
				lift.call(&"move_to_open", lift_down_seconds)
				lift_sound.play()
		&"lift_ready":
			if _on_car() and _segment_alive(&"lift") == 0:
				stage = &"lift_up"
				lift.call(&"move_to_closed", lift_up_seconds)
				lift_sound.play()
				GameState.notify(&"d54.m4.lift_up", "Lift rising: clear the threats above", {})
	_run_queue()


func _update_extract(delta: float) -> void:
	var p := player.global_position
	var c := core.global_position
	extract_paused = Vector2(p.x - c.x, p.z - c.z).length() > extract_radius or absf(p.y - c.y) > 2.0
	if not extract_paused:
		extract_progress = minf(1.0, extract_progress + delta / maxf(extract_seconds, 0.1))
	if extract_progress >= 1.0:
		extract_progress = -1.0
		core.call(&"mark_taken")
		_on_core_taken()


func _lift_brute() -> Node3D:
	return _first_alive(&"lift")


func _first_alive(segment: StringName) -> Node3D:
	for node in encounters.get_children():
		if node.get_meta(&"segment", &"") == segment and node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			return node as Node3D
	return null


func _update_route() -> void:
	if stage != &"descend" or _route.is_empty():
		return
	var p := player.global_position
	for i in range(route_index + 1, _route.size()):
		var w := _route[i].global_position
		if Vector2(p.x - w.x, p.z - w.z).length() < 2.6 and absf(p.y - w.y) < 1.6:
			route_index = i
	if not grate_seen and route_index >= 3:
		grate_seen = true
		_grate_seen_at = _clock
		GameState.notify(&"d54.m4.grate", "Past the grate... that's the entry hall. It's locked from the inside", {})
		_save_checkpoint(&"grate", "Checkpoints/CP_grate")


## Marine standing on the lift deck (flat footprint, within 1 m of its top).
func _on_car() -> bool:
	var p := player.global_position
	var c := lift.global_position
	return absf(p.x - c.x) < 1.45 and absf(p.z - c.z) < 0.95 and absf(p.y - c.y) < 1.0


func _follow_carry() -> void:
	var back := player.global_basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	carried.global_position = player.global_position + Vector3(0, 1.25, 0) + back * 0.55
	carried.rotation.y += 0.03


# ---------- Machines ----------


func _on_core_engaged() -> void:
	if core_taken or extract_progress >= 0.0:
		return
	extract_progress = 0.0
	route_index = _route.size() - 1
	_play_event("res://audio/sfx/world/door_locked_02.wav", core.global_position)
	GameState.notify(&"d54.m4.extract", "The core is coming loose. Hold the plinth!", {})
	_fire(&"extract", func() -> void:
		_wave(&"pit", { &"xeno": 4 }, [0, 1])
		_wave(&"a2", { &"spitter": 2 }, [0, 1], 0.5)
		_wave(&"p3", { &"xeno": 3 }, [0], 4.0)
	)


func _on_core_taken() -> void:
	if core_taken:
		return
	core_taken = true
	route_index = _route.size() - 1
	_set_carry(true)
	stage = &"powering"
	_stage_t = 0.0
	last_ramp.call(&"move_to_open", ramp_seconds)
	ramp_link.enabled = false
	_play_event("res://audio/sfx/world/door_close_02.wav", core.global_position)
	GameState.notify(&"d54.m4.taken", "Core taken! Power's on, the way back retracts, the cargo lift starts", {})
	_save_checkpoint(&"core", "Checkpoints/CP_core")
	_power_wave()
	_set_phase(&"escape")


func _power_wave() -> void:
	_fire(&"power", func() -> void:
		fired[&"power_at"] = _clock
		fired[&"power_last"] = _clock
		side_door.call(&"move_to_open", door_seconds)
		_play_event("res://audio/sfx/world/door_open_02.wav", side_door.global_position)
		_wave(&"side", { &"xeno": 6 }, [0, 1, 2, 3])
		_wave(&"air", { &"winged": 2 }, [0, 1], 2.5)
	)


## Brute riding down on the car: spawned on the deck 1 s before it arrives (cue: the car lamp, the
## lift sound); the car cannot go up until it is down (melee breakthrough at the lift mouth).
func _brute_wave() -> void:
	_fire(&"brute", func() -> void:
		_cue(lift.global_position)
		_queue_spawn(lift.global_position + Vector3(0, 0.3, -0.2), &"elite", &"lift", 0.0)
	)


func _on_lift_finished() -> void:
	if stage == &"lift_down" and bool(lift.call(&"is_open")):
		stage = &"lift_ready"
		GameState.notify(&"d54.m4.lift", "The lift is here: break through and step on", {})
	elif stage == &"lift_up" and not bool(lift.call(&"is_moving")) and not bool(lift.call(&"is_open")):
		stage = &"lever"
		lever.call(&"set_enabled", true)
		_save_checkpoint(&"top", "Checkpoints/CP_top")


func _on_lever_pulled() -> void:
	if stage != &"lever":
		return
	grate.call(&"move_to_open", grate_seconds)
	_play_event("res://audio/sfx/world/door_open_02.wav", grate.global_position)


func _on_grate_finished() -> void:
	if bool(grate.call(&"is_open")) and stage == &"lever":
		stage = &"open"
		evac.call(&"set_state", &"open")
		GameState.notify(&"d54.m4.open", "Gate open: back to the entry hall", {})
		_set_phase(&"exit")


func _on_evac_reached() -> void:
	if stage != &"open":
		return
	stage = &"won"
	_set_phase(&"done")
	stats["time"] = _clock
	completed.emit(stats.duplicate())


func _set_carry(on: bool) -> void:
	carried.visible = on
	core_hud.visible = on
	_translate_badge()


func _translate_badge() -> void:
	if core_hud.visible:
		(core_hud.get_node("Badge") as Label).text = "◆ " + GameText.text("d54.m4.hud.core", "Core", {})


func _apply_power(on: bool) -> void:
	_apply_power_t(1.0 if on else 0.0)


## Bottom lights from dim amber to electric white (t 0..1).
func _apply_power_t(t: float) -> void:
	for i in 4:
		var light := get_node_or_null("../Lights/Power_%d" % i) as OmniLight3D
		if light != null:
			light.light_color = Color(0.7, 0.32, 0.12).lerp(power_color, t)
			light.light_energy = lerpf(0.5, power_energy, t)


func _play_event(path: String, at: Vector3) -> void:
	if not ResourceLoader.exists(path):
		return
	event_sound.stream = load(path)
	event_sound.global_position = at
	event_sound.play()


# ---------- Encounters ----------


## Encounter beats (two roles each; every wave steps in from a visible entrance after a cue):
##   upper ring: xenos feeding on R1/P1 (seen from the rim) + a spitter at P1; on R1, alcove A1 wave.
##   mid ring:  on P1/R2, alcove A2 xenos + two spitters out of the rim door onto the rim (high);
##              2 s after the grate look, alcove A3 xenos behind the marine.
##   bottom:    xenos feeding round the core (seen from the rim); at P3, spitters step out of A2
##              onto the west walkway (high) and xenos climb out of the lift pit.
##   power:     side door drops -> xeno rush, two winged dive from the shaft top, a second rush with
##              a spitter on P3 once the first thins out; a brute steps out of the lift mouth when
##              the car arrives (melee breakthrough).
##   hall:      grate open -> xenos run down the hall ramp from the rim door (no need to kill them).
func _check_triggers() -> void:
	var zone := zone_of(player.global_position)
	if not core_taken:
		if route_index < 1:
			_fire(&"feed_upper", _feed_upper)
		_fire(&"feed_low", _feed_low)
	if stage == &"descend":
		# Seal R2 (P1): A1 wave, then a second A1 wave with a spitter from the rim door once it thins.
		if zone == &"ring_high" or route_index >= 1:
			_fire(&"a1", func() -> void: _wave(&"a1", { &"xeno": 3, &"spitter": 1 }, [0, 1, 2]))
		if _thinned(&"a1", [&"start", &"a1"]):
			_fire(&"a1b", func() -> void:
				_wave(&"a1", { &"xeno": 4 }, [0, 1, 2])
				_wave(&"rim", { &"spitter": 1 }, [0], 0.6)
			)
		if _thinned(&"a1b", [&"start", &"a1"]):
			_fire(&"a1c", func() -> void:
				_wave(&"a1", { &"xeno": 4, &"spitter": 1 }, [0, 1, 2])
			)
		if _thinned(&"a1c", [&"start", &"a1"]):
			_fire(&"a1d", func() -> void:
				_wave(&"a1", { &"xeno": 5 }, [0, 1, 2])
				_wave(&"rim", { &"spitter": 1 }, [1], 0.6)
			)
		# Mid ring: A2 xenos + two spitters out of the rim door (high).
		if _seal_open(&"r2") and (route_index >= 2 or zone == &"ring_mid" or player.global_position.x < 5.0):
			_fire(&"a2", func() -> void:
				_wave(&"a2", { &"xeno": 4 }, [0, 1, 2])
				_wave(&"rim", { &"spitter": 2 }, [0, 1], 0.6)
			)
		# Seal R3 (SE corner): A3 behind the marine 2 s after the grate look, then a second wave
		# out of A2 once it thins.
		if grate_seen and _clock - _grate_seen_at >= 2.0:
			_fire(&"a3", func() -> void: _wave(&"a3", { &"xeno": 4, &"spitter": 1 }, [0, 1, 2]))
		if _thinned(&"a3", [&"a2", &"a3"]):
			_fire(&"a3b", func() -> void: _wave(&"a2", { &"xeno": 4, &"spitter": 1 }, [0, 1, 2]))
		if _thinned(&"a3b", [&"a2", &"a3"]):
			_fire(&"a3c", func() -> void:
				_wave(&"a3", { &"xeno": 4 }, [0, 1, 2])
				_wave(&"rim", { &"spitter": 1 }, [1], 0.6)
			)
		if _thinned(&"a3c", [&"a2", &"a3"]):
			_fire(&"a3d", func() -> void:
				_wave(&"a2", { &"xeno": 5 }, [0, 1, 2])
				_wave(&"a3", { &"spitter": 1 }, [0], 0.6)
			)
		# Seal R4 (P3, head of the last ramp): A4 xenos + spitters on the west walkway above.
		if route_index >= 5 or zone == &"ring_low":
			_fire(&"pit", func() -> void:
				_wave(&"a4", { &"xeno": 4 }, [0, 1, 2])
				_wave(&"a2", { &"spitter": 2 }, [0, 1], 0.4)
			)
		if _thinned(&"pit", [&"a4", &"a2"]):
			_fire(&"pitb", func() -> void: _wave(&"a4", { &"xeno": 4, &"spitter": 1 }, [0, 1, 2]))
		if _thinned(&"pitb", [&"a4", &"a2"]):
			_fire(&"pitc", func() -> void:
				_wave(&"a4", { &"xeno": 5 }, [0, 1, 2])
				_wave(&"a2", { &"spitter": 1 }, [0], 0.6)
			)
	# Power hold at the bottom while the lift comes down: rushes from the side door, winged from
	# the shaft top, spitters on the ring above; each next wave once the last thins (or 10 s).
	if core_taken and fired.has(&"power") and stage in [&"powering", &"lift_down", &"lift_ready"]:
		var since := _clock - float(fired.get(&"power_last", 0.0))
		var live := _segment_alive(&"side") + _segment_alive(&"air") + _segment_alive(&"p3")
		if since > 4.0 and (live <= 2 or since > 10.0):
			if not fired.has(&"power2"):
				_fire(&"power2", func() -> void:
					fired[&"power_last"] = _clock
					_wave(&"side", { &"xeno": 5 }, [0, 1, 2, 3])
					_wave(&"p3", { &"spitter": 1 }, [0], 0.4)
				)
			elif not fired.has(&"power3"):
				_fire(&"power3", func() -> void:
					fired[&"power_last"] = _clock
					_wave(&"side", { &"xeno": 4 }, [0, 1, 2, 3])
					_wave(&"air", { &"winged": 1 }, [0], 1.5)
					_wave(&"a2", { &"spitter": 2 }, [0, 1], 0.4)
				)
			elif not fired.has(&"power4"):
				_fire(&"power4", func() -> void:
					fired[&"power_last"] = _clock
					_wave(&"side", { &"xeno": 5 }, [0, 1, 2, 3])
				)
			elif not fired.has(&"power5"):
				_fire(&"power5", func() -> void:
					fired[&"power_last"] = _clock
					_wave(&"side", { &"xeno": 4 }, [0, 1, 2, 3])
					_wave(&"air", { &"winged": 1 }, [1], 1.0)
					_wave(&"p3", { &"spitter": 1 }, [0], 0.4)
				)
	# Riding up: high threats (spitters on the west walkway, winged over the void).
	if stage == &"lift_up":
		_fire(&"ride", func() -> void:
			_wave(&"a2", { &"spitter": 2 }, [0, 1])
			_wave(&"air", { &"winged": 2 }, [0, 1], 1.0)
		)
	# Exit rush: as the grate rises, xenos pour down the hall ramp from the rim door and a spitter
	# takes the landing; the marine charges through them to the evac ring (no need to clear).
	if stage == &"open" or (stage == &"lever" and bool(lever.get(&"used"))):
		_fire(&"hall", func() -> void:
			_wave(&"door", { &"xeno": 5 }, [0, 1, 2])
			_wave(&"landing", { &"spitter": 1 }, [0], 0.8)
		)


## True once wave `id` fired at least 1.5 s ago and its segments are down to one enemy.
func _thinned(id: StringName, segments: Array) -> bool:
	if not fired.has(id) or _clock - float(fired[id]) < 1.5:
		return false
	var left := 0
	for seg in segments:
		left += _segment_alive(seg)
	return left <= 1


func _feed_upper() -> void:
	for p in _points(&"feed_up"):
		_queue_spawn(p, &"xeno", &"start", 0.15, 7.0)
	_queue_spawn(_points(&"p1")[0], &"spitter", &"start", 0.2, 7.0)


func _feed_low() -> void:
	for p in _points(&"feed"):
		_queue_spawn(p, &"xeno", &"feed", 0.2, 8.0)


func _segment_alive(segment: StringName) -> int:
	var count := 0
	for node in encounters.get_children():
		if node.get_meta(&"segment", &"") == segment and node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	for item in _queue:
		if item.get("segment", &"") == segment:
			count += 1
	return count


## Runs `action` once per trigger id (until a checkpoint restore re-arms later triggers).
func _fire(id: StringName, action: Callable) -> void:
	if fired.has(id):
		return
	fired[id] = _clock
	action.call()


func _points(room: StringName) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for node in level.call(&"members", &"d54m4_spawn"):
		if node.get_meta(&"room", &"") == room:
			out.append((node as Node3D).global_position)
	return out


## A cued wave: a cue light + sound go off at the first point, enemies step in `cue_lead` later.
func _wave(room: StringName, wave: Dictionary, point_ids: Array, extra_delay: float = 0.0) -> void:
	var points := _points(room)
	if points.is_empty():
		return
	var first: Vector3 = points[int(point_ids[0]) % points.size()]
	if extra_delay <= 0.0:
		_cue(first)
	else:
		_queue.append({ "at": _clock + extra_delay, "cue": first })
	var i := 0
	for kind in wave:
		for n in int(wave[kind]):
			var at: Vector3 = points[int(point_ids[i % point_ids.size()]) % points.size()]
			_queue_spawn(at, kind, room, cue_lead + extra_delay + spawn_stagger * float(i))
			i += 1


func _cue(at: Vector3) -> void:
	var cue_light := get_node("../Machines/CueLight_%d" % _cue_i) as OmniLight3D
	var cue_sound := get_node("../Machines/CueSound_%d" % _cue_i) as AudioStreamPlayer3D
	_cue_i = (_cue_i + 1) % 2
	cue_light.global_position = at + Vector3(0, 2.4, 0)
	cue_light.visible = true
	cue_light.light_energy = 3.0
	var tween := create_tween()
	tween.tween_property(cue_light, "light_energy", 0.0, cue_lead + 0.6)
	tween.tween_callback(func() -> void: cue_light.visible = false)
	cue_sound.global_position = at + Vector3(0, 1.5, 0)
	cue_sound.play()


func _queue_spawn(pos: Vector3, kind: StringName, segment: StringName, delay: float, wake: float = 0.0) -> void:
	_queue.append({ "at": _clock + delay, "pos": pos, "kind": kind, "segment": segment, "wake": wake })


func _run_queue() -> void:
	var i := 0
	while i < _queue.size():
		var item: Dictionary = _queue[i]
		if float(item["at"]) > _clock:
			i += 1
			continue
		if item.has("cue"):
			_queue.remove_at(i)
			_cue(item["cue"])
			continue
		if alive_count() >= alive_cap:
			item["at"] = _clock + 0.4
			i += 1
			continue
		_queue.remove_at(i)
		var jitter := 0.0 if item["kind"] == &"elite" else 0.6
		var pos: Vector3 = (
				item["pos"]
				+ Vector3(_rng.randf_range(-jitter, jitter), 0.0, _rng.randf_range(-jitter, jitter))
		)
		var wake := float(item.get("wake", 0.0))
		var enemy := _spawn_enemy(pos, item["kind"], item["segment"], wake <= 0.0)
		if wake > 0.0 and enemy.has_method(&"setup_feeding"):
			enemy.call(&"setup_feeding", wake)
		# One new monster per frame.
		break
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())


func _scene_for(kind: StringName) -> PackedScene:
	if _scene_cache.has(kind):
		return _scene_cache[kind]
	var path: String = KIND_PATHS.get(kind, XENO_PATH)
	if not ResourceLoader.exists(path):
		path = XENO_PATH
	var scene := load(path) as PackedScene
	_scene_cache[kind] = scene
	return scene


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName, aggro: bool = true) -> Node3D:
	var enemy := _scene_for(kind).instantiate() as Node3D
	enemy.name = "%s_%d" % [String(kind).capitalize(), _rng.randi() % 100000]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", kind)
	if kind == &"elite":
		enemy.set_meta(&"elite", true)
	encounters.add_child(enemy)
	enemy.global_position = pos
	var fill := enemy.get_node_or_null("SilhouetteFill") as Light3D
	if fill != null:
		fill.distance_fade_enabled = true
		fill.distance_fade_begin = 20.0
		fill.distance_fade_length = 4.0
	var to := player.global_position - pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	GameState.register_enemies(1)
	if aggro:
		if enemy.has_method(&"setup_swarm"):
			enemy.call(&"setup_swarm", player, false, Vector3.INF)
		elif enemy.has_method(&"_notice"):
			enemy.call(&"_notice", player)
	if kind != &"xeno" and not _debuts.has(kind) and ResourceLoader.exists(INTRO_PATH):
		_debuts[kind] = true
		(load(INTRO_PATH) as Script).call(&"announce", self, kind)
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())
	return enemy


func alive_count() -> int:
	var count := 0
	for node in encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


func pending_spawns() -> int:
	return _queue.size()


# ---------- Checkpoints ----------


func _save_checkpoint(id: StringName, path: String) -> void:
	var spot := level.get_node_or_null(path) as Node3D
	if spot == null:
		return
	checkpoint_id = id
	var kept := fired.duplicate()
	if not core_taken:
		# The bottom feeders are ahead of a descent checkpoint: they come back after a restore.
		kept.erase(&"feed_low")
	_checkpoint = { "id": id, "transform": spot.global_transform, "fired": kept }
	checkpoint_reached.emit(id)
	GameState.notify(&"d54.m4.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Back to the last checkpoint (see the header). Machines keep their state; a lift that was moving
## finishes its move at once (down -> waits at the bottom; up -> arrives at the top).
func restore_checkpoint(new_player: FpsPlayer) -> void:
	if _checkpoint.is_empty():
		return
	player = new_player
	var xform: Transform3D = _checkpoint["transform"]
	player.global_transform = Transform3D(Basis(Vector3.UP, xform.basis.get_euler().y), xform.origin)
	player.velocity = Vector3.ZERO
	for node in encounters.get_children():
		if node.has_method(&"is_alive"):
			node.queue_free()
	_queue.clear()
	fired = (_checkpoint["fired"] as Dictionary).duplicate()
	_grate_seen_at = _clock
	for key in fired:
		fired[key] = minf(float(fired[key]), _clock - 2.0)
	for key in [&"power_at", &"power_last"]:
		if fired.has(key):
			fired[key] = _clock
	if not core_taken and extract_progress >= 0.0:
		extract_progress = -1.0
		core.call(&"reset_core")
	for id in seals:
		_set_seal(id, _seal_open(id), false)
	if core_taken and not fired.has(&"power"):
		# The power-on rush came after the core checkpoint: it comes back once.
		_power_wave()
	if core_taken:
		last_ramp.call(&"snap_open")
		ramp_link.enabled = false
		side_door.call(&"snap_open")
		_apply_power(true)
		_set_carry(true)
		match stage:
			&"powering", &"lift_down", &"lift_ready", &"lift_up":
				# Checkpoint is the core: the car comes down again from the top, so the hold at the
				# bottom (and the brute at the lift mouth) plays once more.
				lift.call(&"snap_closed")
				stage = &"powering"
				_stage_t = power_delay
			&"lever":
				lift.call(&"snap_closed")
				lever.call(&"set_enabled", true)
				if bool(lever.get(&"used")):
					grate.call(&"snap_open")
					_on_grate_finished()
			&"open":
				grate.call(&"snap_open")
	_set_phase(&"explore" if not core_taken else (&"exit" if stage == &"open" else &"escape"))


# ---------- Combat hooks ----------


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if player == null or phase == &"idle" or enemy == null or level == null or not level.is_ancestor_of(enemy):
		return
	stats["kills"] = int(stats["kills"]) + 1
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
		var amount: Variant = player.get(&"melee_kill_armor")
		var armor := (
				float(amount) if amount != null
				else Tuning.number(self, &"v2.melee_armor", melee_kill_armor)
		)
		var gained := player.add_armor(armor)
		stats["armor_gained"] = float(stats["armor_gained"]) + gained


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if phase == &"idle" or phase == &"done":
		return
	stats["damage_taken"] = float(stats["damage_taken"]) + amount
	if not _melee_hint_shown and alive_count() > 0:
		_melee_hint_shown = true
		GameState.notify(&"v2.melee", "F Rift-Toothed Chainblade: sweep away enemies in your face", {})
