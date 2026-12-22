class_name D54BelfryMission
extends Node
## D54-M1 "钟楼断讯" (docs/design_d54.md §4 M1, docs/execution/D54-M1.md). `Mission` child of
## D54Belfry.tscn; mission contract of docs/plan.md (D-40 任务合约扩展): start_mission /
## objective_info / completed / stats + checkpoint_reached / has_checkpoint / restore_checkpoint.
##   approach: the relay and the dark bell are in view down the carpet; the nave is cut by the
##     broken bridge, 3 spitters on the far rim (shootable from the entrance side) ->
##   gallery: entering the left maintenance gallery releases the melee pack out of the lever room
##     (wide exit back into the hall behind them); a second beat (xenos + a spitter) follows once
##     the first is thinned out; the bridge-gate lever stays locked (dark lamp, "clear the
##     gallery" prompt) until both beats are down ->
##   lever: pull the bridge-gate lever on the balcony -> the winch noise wakes a third pack in the
##     lever room while the iron span rises slowly and levels into the parapet gap (D54Mover,
##     sound), chains drop, the nav link turns on; checkpoint "bridge" ->
##   crossing: the far-rim spitters still alive plus a guard pack on the north rim hold the
##     bridgehead; the relay stays dark until the north bank is clear ->
##   relay: E on the relay; hold for `relay_seconds` (pauses when the marine leaves
##     `relay_radius`); waves from the left niche, the right corridor and over the bridge, one
##     XenoBrute as the execution opening; the bell waits for the last defender ->
##   bell: the bell tolls (swing + toll + warm light); checkpoint "relay"; a wave of xenos and
##     bloaters appears on the south bank and comes over the bridge, follow-up beats (vestibule,
##     west gallery mouth, spitters holding the south bank) come once the previous is thinned out;
##     a health pack and armour wait on the south bank, so the marine crosses the new bridge ->
##   clear: kill everything still alive -> the bell-tower back door opens -> walk in = `completed`.
## Restore: marine back at the checkpoint; pulled lever / raised bridge / tolled bell stay; every
## live enemy is removed and the stage after the checkpoint starts again; stages before the
## checkpoint never spawn again.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)

const Tuning := preload("res://game/v2/v2_tuning.gd")
const XENO_PATH := "res://game/v2/enemies/Xeno.tscn"
const KIND_PATHS: Dictionary = {
	&"xeno": "res://game/v2/enemies/Xeno.tscn",
	&"spitter": "res://game/v2/enemies/XenoSpitter.tscn",
	&"bloater": "res://game/v2/enemies/XenoBloater.tscn",
	&"elite": "res://game/v2/enemies/XenoBrute.tscn",
}
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"
## The left maintenance gallery (world XZ): entering it releases the gallery pack.
const GALLERY_RECT := Rect2(3.0, 12.0, 13.5, 33.0)
## The broken-bridge chasm (world XZ).
const CHASM_RECT := Rect2(18.0, 21.0, 24.0, 6.0)
## Below this height the marine fell into the pit: back to the nearer rim.
const PIT_Y := -1.2

@export var seed_value: int = 54
## Same-screen ceiling (design §5: M1 <= 19).
@export var alive_cap: int = 19
@export var spawn_stagger: float = 0.35
## Seconds between a wave cue (light + sound at the entry) and the enemies stepping in.
@export var cue_lead: float = 1.1
@export_group("Encounters")
@export var rim_spitters: int = 3
@export var gallery_xenos: int = 8
## Second gallery beat once the first is down to `gallery_beat2_at_alive`: {kind: count}.
@export var gallery_beat2: Dictionary = {&"xeno": 7, &"spitter": 1}
## Third gallery beat (out of the lever room again) once the second is thinned out.
@export var gallery_beat3: Dictionary = {&"xeno": 7, &"spitter": 2}
@export var gallery_beat2_at_alive: int = 3
## Third gallery pack, woken by the lever winch: {kind: count}.
@export var gallery_wake: Dictionary = {&"xeno": 7, &"spitter": 1}
## Bridgehead guard on the north rim, released when the bridge lands: {kind: count}.
@export var bridgehead: Dictionary = {&"xeno": 9, &"spitter": 3}
@export var bank_xenos: int = 8
@export var bank_bloaters: int = 2
## Second bank beat (entrance vestibule) once the first bank beat is down to this many alive,
## third beat (left gallery mouth) once the second is, fourth (spitters holding the south bank,
## the marine has to cross the bridge) once the third is.
@export var bank_beat2: Dictionary = {&"xeno": 4, &"spitter": 2}
@export var bank_beat3: Dictionary = {&"xeno": 5, &"spitter": 1}
@export var bank_beat4: Dictionary = {&"spitter": 2, &"xeno": 4}
## Fifth beat (bloater rush over the bridge from the entrance side) once the fourth is thinned.
@export var bank_beat5: Dictionary = {&"xeno": 6, &"bloater": 2}
@export var bank_beat2_at_alive: int = 3
## A follow-up beat never comes sooner than this after the previous beat (seconds).
@export var beat_min_gap: float = 12.0
@export_group("Bridge")
@export var bridge_seconds: float = 8.0
@export_group("Relay")
@export var relay_seconds: float = 15.0
@export var relay_radius: float = 6.0
## Defence waves on the relay clock: [seconds after start, entry, {kind: count}].
@export var relay_waves: Array = [
	[0.5, &"DefendLeft", {&"xeno": 5}],
	[2.5, &"DefendRight", {&"xeno": 5}],
	[5.0, &"DefendSouth", {&"xeno": 3, &"elite": 1}],
	[7.5, &"DefendLeft", {&"xeno": 4, &"spitter": 1}],
	[9.5, &"DefendRight", {&"xeno": 4, &"spitter": 1}],
	[11.5, &"DefendSouth", {&"xeno": 5}],
	[13.5, &"DefendLeft", {&"xeno": 4}],
	[15.0, &"DefendRight", {&"xeno": 4, &"spitter": 1}],
	[16.5, &"DefendLeft", {&"xeno": 4, &"elite": 1}],
]
@export_group("Exit")
@export var bell_to_bank_seconds: float = 1.6
@export_group("Armour")
@export var melee_kill_armor: float = 6.0

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
var relay_progress: float = 0.0
var relay_paused: bool = false
var bridge_down: bool = false
var bell_rung: bool = false
var gallery_entered: bool = false
var checkpoint_id: StringName = &""
## Segments whose spawns already happened: {segment: true}.
var spawned_segments: Dictionary = {}
## Relay clock when the read bar filled (checks: the 12-15 s beat), -1 before.
var relay_full_time: float = -1.0

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _relay_time: float = 0.0
var _wave_index: int = 0
var _queue: Array[Dictionary] = []
var _scene_cache: Dictionary = {}
var _debuts: Dictionary = {}
var _checkpoint: Dictionary = {}
var _bell_wait: float = -1.0
## Mission clock when each segment was spawned.
var _beat_at: Dictionary = {}
var _melee_hint_shown: bool = false

@onready var relay: Node3D = get_parent().find_child("Relay", true, false) as Node3D
@onready var bridge: Node3D = get_node("../Belfry/Bridge") as Node3D
@onready var bridge_link: NavigationLink3D = get_node("../Belfry/BridgeLink") as NavigationLink3D
@onready var lever: Node3D = get_node("../Belfry/BridgeLever") as Node3D
@onready var bell: Node3D = get_node("../Belfry/Bell") as Node3D
@onready var back_door: Node3D = get_node("../Belfry/BackDoor") as Node3D
@onready var enemies: Node3D = get_node("../Enemies") as Node3D
@onready var waypoints: Node3D = get_node("../Waypoints") as Node3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"d54_m1_mission")
	relay.connect(&"activated", _on_relay_activated)
	lever.connect(&"pulled", _on_lever_pulled)
	bridge.connect(&"finished", _on_bridge_finished)
	back_door.connect(&"reached", _on_door_reached)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)


## Called by the game root once the player is placed (fresh level instance on every entry).
func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	level = get_parent() as Node3D
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--v2-seed="):
			seed_value = int(arg.trim_prefix("--v2-seed="))
	relay_seconds = Tuning.number(self, &"v2.d54.m1.relay_seconds", relay_seconds)
	_rng.seed = seed_value
	_clock = 0.0
	_queue.clear()
	_checkpoint = {}
	checkpoint_id = &""
	spawned_segments = {}
	_debuts = {}
	relay_progress = 0.0
	relay_paused = false
	_relay_time = 0.0
	_wave_index = 0
	_bell_wait = -1.0
	gallery_entered = false
	_melee_hint_shown = false
	stats = {
		"mission_id": &"d54_belfry",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
	}
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	lever.call(&"reset_lever")
	lever.call(&"set_enabled", false)
	_set_bridge(false)
	bell.call(&"set_rung", false)
	bell_rung = false
	back_door.call(&"reset_door")
	_scene_for(&"spitter")
	_scene_for(&"elite")
	_scene_for(&"bloater")
	_spawn_segment(&"rim")
	_set_phase(&"approach")
	GameState.notify(&"d54.m1.notice.start", "The bridge is out. Find a way to the relay.", {})


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------

func objective_info() -> Dictionary:
	match phase:
		&"approach":
			if not gallery_entered:
				return _info(&"d54_m1_gallery", GameText.text("d54.m1.obj.gallery", "Take the left service gallery", {}), waypoints.get_node("GalleryMouth"))
			if not _gallery_clear():
				return _info(
						&"d54_m1_gallery_fight",
						GameText.text("d54.m1.obj.gallery_fight", "Clear the xenos in the gallery ({count} left)", {"count": _left(&"gallery") + _left(&"gallery2") + _left(&"gallery3")}),
						_nearest_of([&"gallery", &"gallery2", &"gallery3"], lever)
				)
			return _info(&"d54_m1_lever", GameText.text("d54.m1.obj.lever", "Pull the bridge lever", {}), lever)
		&"bridge":
			return _info(&"d54_m1_bridge", GameText.text("d54.m1.obj.bridge", "The bridge is lowering", {}), bridge)
		&"relay":
			if not _north_clear():
				return _info(
						&"d54_m1_cross",
						GameText.text("d54.m1.obj.cross", "Cross and clear the bridgehead ({count} left)", {"count": _north_left()}),
						_nearest_of([&"rim", &"bridgehead", &"gallery_wake"], relay)
				)
			if player != null and relay.call(&"in_reach", player):
				return _info(&"d54_m1_relay", GameText.text("d54.m1.obj.relay_press", "Press E to start the relay", {}), relay)
			return _info(&"d54_m1_relay", GameText.text("d54.m1.obj.relay", "Cross and start the relay on the altar", {}), relay)
		&"hold":
			if relay_progress >= 1.0:
				return _info(
						&"d54_m1_hold",
						GameText.text("d54.m1.obj.hold_clear", "Relay ready: clear the altar ({count} left)", {"count": _left(&"hold")}),
						_nearest_of([&"hold"], relay), 1.0
				)
			if relay_paused:
				return _info(&"d54_m1_return", GameText.text("d54.m1.obj.return", "Return to the relay", {}), relay, relay_progress)
			return _info(&"d54_m1_hold", GameText.text("d54.m1.obj.hold", "Hold the relay", {}), relay, relay_progress)
		&"bell":
			return _info(&"d54_m1_bell", GameText.text("d54.m1.obj.bell", "The bell rings", {}), bell)
		&"clear":
			return _info(
					&"d54_m1_clear",
					GameText.text("d54.m1.obj.clear", "Clear the far bank ({count} left)", {"count": alive_count() + _queued_count()}),
					_nearest_of([], waypoints.get_node("BankCenter") as Node3D)
			)
		&"exit":
			return _info(&"d54_m1_exit", GameText.text("d54.m1.obj.exit", "Enter the belfry back door", {}), back_door)
		&"done":
			return {"id": &"done", "text": GameText.text("v2.obj.done", "Mission complete", {}), "target": null, "progress": -1.0}
	return {"id": &"d54_m1_idle", "text": "", "target": null, "progress": -1.0}


func _info(id: StringName, text: String, target: Node3D, progress: float = -1.0) -> Dictionary:
	return {"id": id, "text": text, "target": target, "progress": progress}


## Ordered step ids of a full run (checks).
func step_ids() -> Array[StringName]:
	return [&"d54_m1_gallery", &"d54_m1_gallery_fight", &"d54_m1_lever", &"d54_m1_bridge", &"d54_m1_cross",
			&"d54_m1_relay", &"d54_m1_hold", &"d54_m1_bell", &"d54_m1_clear", &"d54_m1_exit"]


## Alive + still queued enemies of one segment.
func _left(segment: StringName) -> int:
	return alive_in(segment) + _queued_count(segment)


func _gallery_clear() -> bool:
	return _segment_cleared(&"gallery") and _segment_cleared(&"gallery2") and _segment_cleared(&"gallery3")


## Enemies holding the north bank (rim spitters, bridgehead guard, any lever-room straggler).
func _north_left() -> int:
	return _left(&"rim") + _left(&"bridgehead") + _left(&"gallery_wake")


func _north_clear() -> bool:
	return spawned_segments.has(&"bridgehead") and _north_left() == 0


## Nearest live enemy of the given segments (empty = any), or `fallback`.
func _nearest_of(segments: Array, fallback: Node3D) -> Node3D:
	if player == null:
		return fallback
	var best: Node3D = null
	var best_d := INF
	for node in enemies.get_children():
		if not segments.is_empty() and not segments.has(node.get_meta(&"segment", &"")):
			continue
		if _live(node):
			var d := (node as Node3D).global_position.distance_to(player.global_position)
			if d < best_d:
				best_d = d
				best = node as Node3D
	return best if best != null else fallback


# ---------- Flow ----------

func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done" or not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	if player.global_position.y < PIT_Y:
		_return_from_pit()
	_rescue_fallen()
	if not gallery_entered and GALLERY_RECT.has_point(Vector2(player.global_position.x, player.global_position.z)):
		gallery_entered = true
		_spawn_segment(&"gallery")
	if phase == &"approach" and _beat_ready(&"gallery", &"gallery2", gallery_beat2_at_alive):
		_spawn_segment(&"gallery2")
	if phase == &"approach" and _beat_ready(&"gallery2", &"gallery3", gallery_beat2_at_alive):
		_spawn_segment(&"gallery3")
	if phase == &"approach" and not bool(lever.get("enabled")) and _gallery_clear():
		lever.call(&"set_enabled", true)
		GameState.notify(&"d54.m1.notice.lever", "Gallery clear. Pull the bridge lever.", {})
	match phase:
		&"hold":
			_update_hold(delta)
		&"bell":
			_bell_wait -= delta
			if _bell_wait <= 0.0:
				_spawn_segment(&"bank")
				_set_phase(&"clear")
		&"clear":
			if _beat_ready(&"bank", &"bank2", bank_beat2_at_alive):
				_spawn_segment(&"bank2")
			if _beat_ready(&"bank2", &"bank3", bank_beat2_at_alive):
				_spawn_segment(&"bank3")
			if _beat_ready(&"bank3", &"bank4", bank_beat2_at_alive):
				_spawn_segment(&"bank4")
			if _beat_ready(&"bank4", &"bank5", bank_beat2_at_alive):
				_spawn_segment(&"bank5")
			if _segment_cleared(&"bank5") and alive_count() == 0 and _queue.is_empty():
				back_door.call(&"open")
				_set_phase(&"exit")
				GameState.notify(&"d54.m1.notice.door", "The belfry back door is open.", {})
	_run_queue()
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())


func _on_lever_pulled() -> void:
	if bridge_down or phase == &"bridge":
		return
	if not gallery_entered:
		gallery_entered = true
	_set_phase(&"bridge")
	bridge.call(&"move_to_open", bridge_seconds)
	_spawn_segment(&"gallery_wake")
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", &"elevator", bridge.global_position + Vector3(0, 2.0, 0))
	GameState.notify(&"d54.m1.notice.bridge", "Bridge lever pulled.", {})


func _on_bridge_finished() -> void:
	if not bool(bridge.call(&"is_open")):
		return
	_set_bridge(true)
	if phase == &"bridge":
		_set_phase(&"relay")
		_save_checkpoint(&"bridge", "CP_bridge")
		_spawn_segment(&"bridgehead")


## Bridge state: raised (walkable, chains gone, nav link on) or sunk in the pit.
func _set_bridge(down: bool) -> void:
	bridge_down = down
	if down:
		if not bool(bridge.call(&"is_open")):
			bridge.call(&"snap_open")
	else:
		bridge.call(&"snap_closed")
	bridge_link.enabled = down
	for chain in level.call(&"members", &"d54_gap_chain"):
		var body := chain as StaticBody3D
		body.visible = not down
		body.collision_layer = 0 if down else 1


func _on_relay_activated() -> void:
	if phase != &"relay" or not _north_clear():
		# The bridgehead is still held: the console stays waiting (prompt back on).
		relay.set(&"started", false)
		if phase == &"relay":
			GameState.notify(&"d54.m1.notice.cross", "Clear the bridgehead first.", {})
		return
	_relay_time = 0.0
	_wave_index = 0
	relay_progress = 0.0
	relay_full_time = -1.0
	_set_phase(&"hold")
	GameState.notify(&"d54.m1.notice.hold", "Stay by the relay. Enemies come from both sides and the bridge.", {})


func _update_hold(delta: float) -> void:
	_relay_time += delta
	var flat := relay.global_position - player.global_position
	flat.y = 0.0
	var near := flat.length() <= relay_radius
	relay_paused = not near
	if near:
		relay_progress = minf(1.0, relay_progress + delta / maxf(relay_seconds, 0.1))
	if relay_progress >= 1.0 and relay_full_time < 0.0:
		relay_full_time = _relay_time
		relay_paused = false
		GameState.notify(&"d54.m1.notice.relay_full", "Relay ready. Clear the last enemies.", {})
	relay.call(&"set_state", relay_progress, relay_paused)
	while _wave_index < relay_waves.size() and _relay_time >= float((relay_waves[_wave_index] as Array)[0]):
		var wave: Array = relay_waves[_wave_index]
		_wave(&"hold", StringName(wave[1]), wave[2])
		_wave_index += 1
	if relay_progress >= 1.0 and _wave_index >= relay_waves.size() and _left(&"hold") == 0:
		_ring_bell()


func _ring_bell() -> void:
	spawned_segments[&"hold"] = true
	relay.call(&"set_state", 1.0, false)
	bell.call(&"toll")
	bell_rung = true
	_bell_wait = bell_to_bank_seconds
	_set_phase(&"bell")
	_save_checkpoint(&"relay", "CP_relay")
	GameState.notify(&"d54.m1.notice.bell", "The bell rings. Something is crossing the bridge.", {})


func _on_door_reached() -> void:
	if phase != &"exit":
		return
	_set_phase(&"done")
	stats["time"] = _clock
	completed.emit(stats.duplicate())


func _return_from_pit() -> void:
	var north := player.global_position.z < 24.0
	var spot := level.get_node("Checkpoints/%s" % ("PitReturnNorth" if north else "PitReturnSouth")) as Node3D
	player.global_position = spot.global_position + Vector3(0, 0.1, 0)
	player.velocity = Vector3.ZERO


## Safety: an enemy knocked into the chasm (or off the navmesh) never blocks a clear: below the rim
## it is put back on the nearer rim; far below the map or outside the chasm it is removed.
func _rescue_fallen() -> void:
	for node in enemies.get_children():
		var e := node as Node3D
		if e == null or not _live(e) or e.global_position.y > PIT_Y:
			continue
		if e.global_position.y < -12.0 or not CHASM_RECT.has_point(Vector2(e.global_position.x, e.global_position.z)):
			e.queue_free()
			continue
		var north := e.global_position.z < 24.0
		var spot := level.get_node("Checkpoints/%s" % ("PitReturnNorth" if north else "PitReturnSouth")) as Node3D
		e.global_position = spot.global_position + Vector3(_rng.randf_range(-3.0, 3.0), 0.2, 0.0)


# ---------- Encounters ----------

func _points(entry: StringName) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var holder := level.get_node_or_null("Spawns/%s" % entry)
	if holder == null:
		return out
	for child in holder.get_children():
		out.append((child as Node3D).global_position)
	return out


## Spawn a whole segment once (rim / gallery / bank).
func _spawn_segment(segment: StringName) -> void:
	if spawned_segments.has(segment):
		return
	spawned_segments[segment] = true
	_beat_at[segment] = _clock
	match segment:
		&"rim":
			var rim := _points(&"Rim")
			for i in mini(rim_spitters, rim.size()):
				_queue_spawn(rim[i], &"spitter", &"rim", 0.05 * float(i), false)
		&"gallery":
			var pts := _points(&"Gallery")
			_cue(pts[0])
			for i in gallery_xenos:
				_queue_spawn(pts[i % pts.size()], &"xeno", &"gallery", cue_lead * 0.5 + spawn_stagger * float(i))
		&"gallery2":
			_wave(&"gallery2", &"Gallery", gallery_beat2)
		&"gallery3":
			_wave(&"gallery3", &"Gallery", gallery_beat3)
		&"gallery_wake":
			var pts := _points(&"Gallery")
			_cue(pts[0])
			var i := 0
			for kind in gallery_wake:
				for n in int(gallery_wake[kind]):
					_queue_spawn(pts[(i * 3) % pts.size()], StringName(kind), &"gallery_wake", cue_lead + spawn_stagger * float(i))
					i += 1
		&"bank":
			var pts := _points(&"Bank")
			_cue(pts[0])
			var kinds: Array[StringName] = []
			for i in bank_xenos:
				kinds.append(&"xeno")
			for i in bank_bloaters:
				kinds.insert(mini(kinds.size(), 3 + i * 3), &"bloater")
			for i in kinds.size():
				_queue_spawn(pts[i % pts.size()], kinds[i], &"bank", cue_lead + spawn_stagger * float(i))
		&"bridgehead":
			_wave(&"bridgehead", &"Bridgehead", bridgehead)
		&"bank2":
			_wave(&"bank2", &"Vestibule", bank_beat2)
		&"bank3":
			_wave(&"bank3", &"BankWest", bank_beat3)
		&"bank4":
			_wave(&"bank4", &"BankHold", bank_beat4)
		&"bank5":
			_wave(&"bank5", &"Vestibule", bank_beat5)


## True when `next` may spawn: `prev` spawned, fully released, thinned to `at_alive`, and at least
## `beat_min_gap` seconds old.
func _beat_ready(prev: StringName, next: StringName, at_alive: int) -> bool:
	if spawned_segments.has(next) or not spawned_segments.has(prev):
		return false
	if _queued_count(prev) > 0 or alive_in(prev) > at_alive:
		return false
	return _clock - float(_beat_at.get(prev, 0.0)) >= beat_min_gap


## A cued defence wave at one entry.
func _wave(segment: StringName, entry: StringName, counts: Dictionary) -> void:
	var pts := _points(entry)
	if pts.is_empty():
		return
	_cue(pts[0])
	var i := 0
	for kind in counts:
		for n in int(counts[kind]):
			_queue_spawn(pts[i % pts.size()], StringName(kind), segment, cue_lead + spawn_stagger * float(i))
			i += 1


## Direction cue 1.1 s before a wave: the shared enemy cue sound/light path through CombatEvents is
## for enemies, so the mission plays the door cue at the entry and flashes its cue light there.
func _cue(at: Vector3) -> void:
	var director := get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_method(&"play_cue"):
		director.call(&"play_cue", &"door_locked", at + Vector3(0, 1.5, 0))
	var light := get_node_or_null("../Belfry/M1Lights/CueLight") as OmniLight3D
	if light != null:
		light.global_position = at + Vector3(0, 2.6, 0)
		light.visible = true
		light.light_energy = 3.0
		var tween := create_tween()
		tween.tween_property(light, "light_energy", 0.0, cue_lead + 0.6)
		tween.tween_callback(func() -> void: light.visible = false)


func _queue_spawn(pos: Vector3, kind: StringName, segment: StringName, delay: float, aggro: bool = true) -> void:
	_queue.append({"at": _clock + delay, "pos": pos, "kind": kind, "segment": segment, "aggro": aggro})


func _queued_count(segment: StringName = &"") -> int:
	var n := 0
	for item in _queue:
		if segment == &"" or item["segment"] == segment:
			n += 1
	return n


func _run_queue() -> void:
	var i := 0
	var spawned_this_frame := 0
	while i < _queue.size():
		var item: Dictionary = _queue[i]
		if float(item["at"]) > _clock or spawned_this_frame >= 2:
			i += 1
			continue
		if alive_count() >= alive_cap:
			item["at"] = _clock + 0.4
			i += 1
			continue
		_queue.remove_at(i)
		var pos: Vector3 = item["pos"] + Vector3(_rng.randf_range(-0.6, 0.6), 0.0, _rng.randf_range(-0.6, 0.6))
		_spawn_enemy(pos, item["kind"], item["segment"], bool(item["aggro"]))
		spawned_this_frame += 1


func _scene_for(kind: StringName) -> PackedScene:
	if _scene_cache.has(kind):
		return _scene_cache[kind]
	var path: String = KIND_PATHS.get(kind, XENO_PATH)
	if not ResourceLoader.exists(path):
		path = XENO_PATH
	var scene := load(path) as PackedScene
	_scene_cache[kind] = scene
	return scene


func _spawn_enemy(pos: Vector3, kind: StringName, segment: StringName, aggro: bool) -> Node3D:
	var enemy := _scene_for(kind).instantiate() as Node3D
	enemy.name = "%s_%d" % [String(kind).capitalize(), _rng.randi() % 100000]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", kind)
	if kind == &"elite":
		enemy.set_meta(&"elite", true)
	enemies.add_child(enemy)
	enemy.global_position = pos
	enemy.set_meta(&"spawn_pos", pos)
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
		_debuts[kind] = _clock
		(load(INTRO_PATH) as Script).call(&"announce", self, kind)
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())
	return enemy


func alive_count() -> int:
	var count := 0
	for node in enemies.get_children():
		if _live(node):
			count += 1
	return count


func alive_in(segment: StringName) -> int:
	var count := 0
	for node in enemies.get_children():
		if node.get_meta(&"segment", &"") == segment and _live(node):
			count += 1
	return count


## A live enemy of this mission (not dead, not removed by a checkpoint restore).
func _live(node: Node) -> bool:
	return not node.is_queued_for_deletion() and node.has_method(&"is_alive") and bool(node.call(&"is_alive"))


func _segment_cleared(segment: StringName) -> bool:
	return spawned_segments.has(segment) and alive_in(segment) == 0 and _queued_count(segment) == 0


# ---------- Checkpoints ----------

func _save_checkpoint(id: StringName, path: String) -> void:
	var spot := level.get_node_or_null("Checkpoints/%s" % path) as Node3D
	if spot == null:
		return
	checkpoint_id = id
	_checkpoint = {"id": id, "transform": spot.global_transform, "segments": spawned_segments.duplicate()}
	checkpoint_reached.emit(id)
	GameState.notify(&"d54.m1.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Back to the last checkpoint: every live enemy removed, queue cleared; the pulled lever, raised
## bridge and tolled bell stay; the stage after the checkpoint is re-armed (relay hold restarts at
## 0 after "bridge"; the bank wave respawns after "relay"); stages before it never spawn again.
func restore_checkpoint(new_player: FpsPlayer) -> void:
	if _checkpoint.is_empty():
		return
	player = new_player
	var xform: Transform3D = _checkpoint["transform"]
	player.global_transform = Transform3D(Basis(Vector3.UP, xform.basis.get_euler().y), xform.origin)
	player.velocity = Vector3.ZERO
	for node in enemies.get_children():
		if node.has_method(&"is_alive"):
			# Freed at the end of the frame; still in the tree until then so a HUD marker that read
			# it this frame never sees a node outside the tree. _live() already ignores it.
			node.queue_free()
	_queue.clear()
	spawned_segments = (_checkpoint["segments"] as Dictionary).duplicate()
	lever.call(&"mark_used")
	_set_bridge(true)
	match StringName(_checkpoint["id"]):
		&"bridge":
			relay.set(&"started", false)
			relay_progress = 0.0
			relay_paused = false
			_relay_time = 0.0
			_wave_index = 0
			relay.call(&"set_state", 0.0, false)
			bell.call(&"set_rung", false)
			bell_rung = false
			back_door.call(&"reset_door")
			_set_phase(&"relay")
			relay_full_time = -1.0
			# The bridgehead guard is the stage after this checkpoint: it holds the rim again.
			_spawn_segment(&"bridgehead")
		&"relay":
			relay.set(&"started", true)
			relay_progress = 1.0
			relay.call(&"set_state", 1.0, false)
			bell.call(&"set_rung", true)
			bell_rung = true
			back_door.call(&"reset_door")
			spawned_segments.erase(&"bank")
			spawned_segments.erase(&"bank2")
			spawned_segments.erase(&"bank3")
			spawned_segments.erase(&"bank4")
			spawned_segments.erase(&"bank5")
			_bell_wait = bell_to_bank_seconds
			_set_phase(&"bell")


# ---------- Combat hooks ----------

func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if player == null or phase == &"idle" or enemy == null or level == null or not level.is_ancestor_of(enemy):
		return
	stats["kills"] = int(stats["kills"]) + 1
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
		var amount: Variant = player.get(&"melee_kill_armor")
		var armor := float(amount) if amount != null else Tuning.number(self, &"v2.melee_armor", melee_kill_armor)
		stats["armor_gained"] = float(stats["armor_gained"]) + player.add_armor(armor)


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if phase == &"idle" or phase == &"done":
		return
	stats["damage_taken"] = float(stats["damage_taken"]) + amount
	if not _melee_hint_shown and alive_count() > 0:
		_melee_hint_shown = true
		GameState.notify(&"v2.melee", "F Rift-Toothed Chainblade: sweep away enemies in your face", {})
