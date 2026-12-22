class_name V2Mission
extends Node
## V2 single mission "Restart the monastery relay and evacuate" (docs/design_v2.md §2, §4, §7).
## Lives as the `Mission` child of the V2 level. Owns the phase chain and the seeded swarm spawner;
## ObjectiveState reads `objective_info()` (HUD line, world marker, edge arrow all follow it).
##   approach -> press E on the relay -> defend (relay countdown, gates rattle/deform/burst, waves
##   from both sides) -> evac (door unlocks when relay is full and <= evac_alive_max alive, or
##   evac_timeout after full) -> walk into the door -> `completed(stats)`.
## Melee (chainsword) kills grant armour. All numbers are exported for tuning.
##
## D-47 M1 pacing (docs/execution/D47-DESIGN.md §1-§2): the creator's 80% cut is measured
## against the D-43 peak of 24 (not the older tuning table's 30). 19 alive cap, 6 feeding xenos,
## 44 gate-wave xenos total (10 / 10 / 16 / 8, W3 as two 8-strong beats 2.5 s apart) and 2 heavy
## xenos = 52. The D-43 top-up is disabled (`peak_refill_target = 0`, `_refill_peak_lanes` is not
## called): pressure comes only from the waves. A wave opens when the previous one's last spawn
## beat is cleared to <= 3 alive (then a 2.5 s no-spawn pickup window) or 8 s after that last beat;
## W1 opens with the 6.5 s gate burst. The gate rattle/deform/burst three beats stay on their own
## 1.5/4.0/6.5 s clock, decoupled from the wave clock. Elite 1 enters alone 2.5 s after W2 opens;
## elite 2 joins W4 once elite 1 is down. Evac still cancels the pending wave backlog so the last
## phase reads as a trickle.
##
## D-48 wave composition (`wave_mix`): the 44 minor xenos keep their W1/10, W2/10, W3/16, W4/8
## budget and these same beats; only the kind at some spawn slots is replaced. W1 is pure Xeno
## (teaching); W2 adds one XenoSpitter per lane; W3 adds one XenoSpitter (beat 1) and one
## XenoBloater (beat 2) per lane; W4 mixes a left-lane spitter and a right-lane bloater with the
## xenos. Specials use the same spawn path and `alive_cap`, so totals (44 + 2 elites) and the 19
## peak are unchanged; a short first-appearance notice marks ranged / self-destruct priority.
## Gameplay abilities now arrive from combat milestones: the left-wing
## armour core (V2Hall ArmorCore, D-47) opens on elite 1's first death and grants Mk.II once.
## Notices are short, one per key. This mission script is M1-only.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)

const XENO_SCENE := preload("res://game/v2/enemies/Xeno.tscn")
const BRUTE_PATH := "res://game/v2/enemies/XenoBrute.tscn"
## D-48: minor-xeno kinds the wave table can place in a normal spawn slot. Same `XenoEnemy` base
## (setup_swarm) and their own drop/tuning data; a missing scene falls back to Xeno.tscn.
const MINOR_PATHS: Dictionary = {
	&"xeno": "res://game/v2/enemies/Xeno.tscn",
	&"spitter": "res://game/v2/enemies/XenoSpitter.tscn",
	&"bloater": "res://game/v2/enemies/XenoBloater.tscn",
}
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"
const Tuning := preload("res://game/v2/v2_tuning.gd")

@export var seed_value: int = 37
@export_group("Relay")
@export var relay_seconds: float = 20.0
@export var relay_radius: float = 6.0
@export_group("Swarm")
## Opening pack in the far nave (approach phase).
@export var opening_pack: int = 6
## The opening pack keeps feeding until the marine is this close (or shoots one of them).
@export var opening_wake_radius: float = 13.0
## Seconds after the relay starts: gate rattle, deform, burst. Decoupled from the wave clock.
@export var gate_times: PackedFloat32Array = PackedFloat32Array([1.5, 4.0, 6.5])
## D-47 wave budget: xenos per gate lane for W1..W4 (10 / 10 / 16 / 8 total) and beats per wave.
## W3 is two 4-per-lane beats 2.5 s apart, so the peak (16 + <=3 cleared leftovers) reaches 19.
@export var wave_count: int = 4
@export var wave_first_delay: float = 6.5
@export var wave_sizes: PackedInt32Array = PackedInt32Array([5, 5, 8, 4])
@export var wave_beats: PackedInt32Array = PackedInt32Array([1, 1, 2, 1])
@export var wave_beat_gap: float = 2.5
## D-48 wave composition, one entry per wave: `[left_lane, right_lane]`, each lane a list of minor
## kinds in spawn order. A lane list is chunked into the wave's beats by `wave_beats`; each slot is
## one of MINOR_PATHS (xeno / spitter / bloater). Lists must keep the lane count (5/5/8/4); a
## shorter/absent list falls back to xeno slots, so the 44 budget cannot grow. Only the kind is
## replaced, never the count: W1 pure xeno, W2 +1 spitter/lane, W3 +1 spitter and +1 bloater/lane
## (one per beat), W4 3 xenos + a spitter (left) or bloater (right) per lane.
@export var wave_mix: Array = [
	[[&"xeno", &"xeno", &"xeno", &"xeno", &"xeno"],
		[&"xeno", &"xeno", &"xeno", &"xeno", &"xeno"]],
	[[&"spitter", &"xeno", &"xeno", &"xeno", &"xeno"],
		[&"spitter", &"xeno", &"xeno", &"xeno", &"xeno"]],
	[[&"xeno", &"xeno", &"xeno", &"spitter", &"xeno", &"xeno", &"xeno", &"bloater"],
		[&"xeno", &"xeno", &"xeno", &"spitter", &"xeno", &"xeno", &"xeno", &"bloater"]],
	[[&"xeno", &"xeno", &"xeno", &"spitter"],
		[&"xeno", &"xeno", &"xeno", &"bloater"]],
]
## Gate rule from the previous wave's last spawn beat: open early at <= this alive count after the
## pickup window, or force the door open after the hard fallback. `wave_size` is the legacy
## uniform size, still tuned by v2.wave_size and used when `wave_sizes` is empty.
@export var wave_clear_threshold: int = 3
@export var wave_clear_window: float = 2.5
@export var wave_max_gap: float = 8.0
@export var wave_size: int = 5
@export var spawn_stagger: float = 0.35
@export_range(0.0, 1.0) var flanker_ratio: float = 0.3
## D-43 M1 hard same-screen ceiling, cut to 80% of the D-43 peak for D-47 (24 -> 19). The older
## tuning table declares v2.alive_cap=30; `start_mission` clamps the tuned value to this ceiling and
## to the tuned value when that is lower.
@export var alive_cap: int = 19
@export var alive_cap_ceiling: int = 19
@export_group("Evac")
@export var evac_alive_max: int = 9
@export var evac_timeout: float = 20.0
@export var evac_trickle_interval: float = 6.0
@export var evac_trickle_cap: int = 8
@export_group("Armour")
@export var melee_kill_armor: float = 6.0
@export_group("Elite")
## D40-ROSTER (design §18.1): D-47 moves the first heavy xeno to 2.5 s after W2 opens, entering
## alone from a side gate; the second joins W4 once the first is down. `elite_debut_time > 0`
## keeps the old time-based debut path for other modes; M1 uses `elite_w2_delay`.
@export var elite_enabled: bool = true
@export var elite_debut_time: float = 0.0
@export var elite_w2_delay: float = 2.5
@export var elite_debut_side: int = 1
## Wave index (0-based) the second elite joins; D-47: index 3 = W4.
@export var elite_repeat_wave: int = 3
@export_group("Pressure")
## D-43 peak top-up fields kept for compatibility, DISABLED in D-47: the target is 0 and
## `_update_defend` never calls `_refill_peak_lanes`. Pressure must come from the 44 wave xenos,
## not from a refill that would push the total back over the 52 budget and stall the clear gate.
@export var peak_refill_from: float = 10.0
@export var peak_refill_until: float = 30.0
@export var peak_refill_interval: float = 1.6
@export var peak_refill_target: int = 0
@export var peak_refill_per_side: int = 2

## First appearance record of the elite (checks): {"time", "alive_same_kind", "distance"}.
var elite_debut: Dictionary = {}
## First elite kill (checks): {"time"} once; the armour core opens on this milestone.
var elite_first_death: Dictionary = {}
## D-47 read-only victory hook: the per-run armour core was collected (the mission itself does
## not re-award Mk.II on completion when this is true).
var core_granted: bool = false
var _elite_debut_queued: bool = false
var _elite1_queued: bool = false

var phase: StringName = &"idle"
var relay_progress: float = 0.0
var relay_paused: bool = false
var stats: Dictionary = {}

var player: FpsPlayer
var level: Node3D
## Kit ledger (docs/doom_kit/doom-production-kit/tools/check_run.py contract): one record per
## real settlement in order. Nodes: "relay" (restarted with E) and "uplink" (countdown full);
## gate_open = evac unlock; finish = evac reached; restart = a new attempt with a fresh run id.
## `ammo` is the bolter reserve + magazine; resource records are written on reloads and refills
## only (the kit's ammo-balance invariant). Written to `ledger_path` when set (--v2-ledger=PATH).
## Session-wide (static): a restart builds a new level and mission node, the ledger continues.
static var ledger: Array[Dictionary] = []
static var ledger_path: String = ""
static var _attempt_serial: int = 0
static var _open_run: String = ""
var _run_id: String = ""
var _ledger_ammo: int = 0
var _rng := RandomNumberGenerator.new()
var _defend_time: float = 0.0
var _full_time: float = -1.0
var _gate_stage: int = 0
var _wave_index: int = 0
## Defence time of the previous wave's LAST spawn beat (D-47 clear-gate clock).
var _last_wave_beat_at: float = 0.0
var _trickle_left: float = 0.0
var _refill_left: float = 0.0
## Pending spawns: {"at": seconds (mission clock), "side": 0 left / 1 right / 2 nave, "pos": Vector3}
var _queue: Array[Dictionary] = []
var _clock: float = 0.0
var _melee_hint_shown: bool = false
var _armor_hint_shown: bool = false
var _away_hint_shown: bool = false
## D-43 one-shot notice flags (reset by start_mission; a restart is a fresh run).
var _gate_left_hint_shown: bool = false
var _gate_right_hint_shown: bool = false
var _pressure_hint_shown: bool = false
## D-48 first-appearance priority notices for the ranged / self-destruct xenos (once per run).
var _spitter_hint_shown: bool = false
var _bloater_hint_shown: bool = false
## D-48 minor-kind scene cache (xeno/spitter/bloater), filled on first use.
var _minor_scenes: Dictionary = {}

@onready var relay: RelayConsole = get_parent().find_child("Relay", true, false) as RelayConsole
@onready var gate_left: SiegeGate = get_node("../GateLeft") as SiegeGate
@onready var gate_right: SiegeGate = get_node("../GateRight") as SiegeGate
@onready var evac: EvacDoor = get_node("../Evac") as EvacDoor
@onready var enemies: Node3D = get_node("../Enemies") as Node3D
@onready var opening_area: Marker3D = get_node("../OpeningPack") as Marker3D
@onready var flank_left: Marker3D = get_node("../FlankLeft") as Marker3D
@onready var flank_right: Marker3D = get_node("../FlankRight") as Marker3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	relay.activated.connect(_on_relay_activated)
	evac.reached.connect(_on_evac_reached)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)
	CombatEvents.player_damaged.connect(_on_player_damaged)


## Called by the game root once the player is placed (also on restart, same seed).
func start_mission(new_player: FpsPlayer) -> void:
	player = new_player
	level = get_parent() as Node3D
	# 数值调试 (V2 突围战): read at mission start; melee armour is read live on each kill.
	relay_seconds = Tuning.number(self, &"v2.relay_seconds", relay_seconds)
	wave_size = int(Tuning.number(self, &"v2.wave_size", float(wave_size)))
	# D-47: the tuning table may still declare an older cap; M1 clamps it to the 19 ceiling. A lower
	# tuning value still wins, and the refill target always leaves 4 slots for a natural wave crest.
	var tuned_cap := int(Tuning.number(self, &"v2.alive_cap", float(alive_cap)))
	alive_cap = clampi(mini(tuned_cap, alive_cap_ceiling), 1, 64)
	peak_refill_target = clampi(peak_refill_target, 0, maxi(0, alive_cap - 4))
	evac_alive_max = int(Tuning.number(self, &"v2.evac_alive_max", float(evac_alive_max)))
	_ledger_begin()
	_rng.seed = seed_value
	_clock = 0.0
	_defend_time = 0.0
	_full_time = -1.0
	_gate_stage = 0
	_wave_index = 0
	_last_wave_beat_at = 0.0
	_queue.clear()
	elite_debut = {}
	elite_first_death = {}
	core_granted = false
	_elite_debut_queued = false
	_elite1_queued = false
	relay_progress = 0.0
	relay_paused = false
	_refill_left = peak_refill_interval
	_melee_hint_shown = false
	_armor_hint_shown = false
	_away_hint_shown = false
	_gate_left_hint_shown = false
	_gate_right_hint_shown = false
	_pressure_hint_shown = false
	_spitter_hint_shown = false
	_bloater_hint_shown = false
	# D-48: cache the special xeno scenes at mission start (after the level is ready) so the W2/W3
	# first special never stalls its wave on a scene load.
	_minor_scene(&"spitter")
	_minor_scene(&"bloater")
	stats = {
		"time": 0.0, "kills": 0, "melee_kills": 0, "damage_taken": 0.0,
		"armor_gained": 0.0, "peak_alive": 0, "spawned": 0, "seed": seed_value,
	}
	_spawn_opening_pack()
	_set_phase(&"approach")
	GameState.notify(&"v2.d43.opening", "Movement ahead.", {})


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------

func objective_info() -> Dictionary:
	match phase:
		&"approach":
			if player != null and relay.in_reach(player):
				return {"id": &"v2_relay", "text": GameText.text("v2.obj.relay_press", "Press E to restart the relay", {}), "target": relay, "progress": -1.0}
			return {"id": &"v2_relay", "text": GameText.text("v2.d43.obj.relay", "The relay is on the altar.", {}), "target": relay, "progress": -1.0}
		&"defend":
			if relay_progress >= 1.0:
				return {"id": &"v2_hold", "text": GameText.text("v2.d47.clear_gate", "Clear the area to open the gate · {count} left", {"count": alive_count()}), "target": evac, "progress": 1.0}
			if relay_paused:
				return {"id": &"v2_return", "text": GameText.text("v2.d43.obj.return", "Get back to the relay.", {}), "target": relay, "progress": relay_progress}
			return {"id": &"v2_hold", "text": GameText.text("v2.obj.hold", "Hold the relay", {}), "target": relay, "progress": relay_progress}
		&"evac":
			return {"id": &"v2_evac", "text": GameText.text("v2.d43.obj.evac", "Head to the evac door.", {}), "target": evac, "progress": -1.0}
		&"done":
			return {"id": &"done", "text": GameText.text("v2.obj.done", "Mission complete", {}), "target": null, "progress": -1.0}
	return {"id": &"v2_idle", "text": "", "target": null, "progress": -1.0}


# ---------- Flow ----------

func _on_relay_activated() -> void:
	if phase != &"approach":
		return
	_defend_time = 0.0
	_set_phase(&"defend")
	_ledger_write({"event": "activate", "node": "relay"})
	GameState.notify(&"v2.d43.relay_started", "Stay by the altar.", {})


func _on_evac_reached() -> void:
	if phase != &"evac":
		return
	_set_phase(&"done")
	stats["time"] = _clock
	_ledger_write({"event": "finish"})
	_open_run = ""
	_ledger_flush()
	completed.emit(stats.duplicate())


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done":
		return
	if not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	_run_queue()
	var alive := alive_count()
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive)
	match phase:
		&"defend":
			_update_defend(delta)
		&"evac":
			_update_evac(delta)


func _update_defend(delta: float) -> void:
	_defend_time += delta
	# Relay progress only advances while the marine stays close (design §4).
	var near := player.global_position.distance_to(relay.global_position) <= relay_radius
	if relay_progress < 1.0:
		relay_paused = not near
		if near:
			relay_progress = minf(1.0, relay_progress + delta / maxf(relay_seconds, 0.1))
			if relay_progress >= 1.0:
				_full_time = _defend_time
				_ledger_write({"event": "activate", "node": "uplink"})
				GameState.notify(&"v2.d43.relay_done", "Relay restarted.", {})
		elif not _away_hint_shown:
			_away_hint_shown = true
			GameState.notify(&"v2.d43.relay_paused", "Get back to the relay.", {})
	else:
		relay_paused = false
	relay.set_state(relay_progress, relay_paused)
	# Gate three-beat performance stays on its own 1.5/4.0/6.5 s clock (D-47: decoupled from the
	# wave clock; later waves come from the already-broken gates and never re-deform).
	while _gate_stage < gate_times.size() and _defend_time >= gate_times[_gate_stage]:
		_advance_gate_stage(_gate_stage + 1)
	# D-47 wave clock: W1 opens with the burst; each next wave opens on a cleared hall after the
	# 2.5 s pickup window, or is forced after 8 s from the previous wave's last spawn beat.
	if _wave_due():
		_open_wave(_wave_index)
		_wave_index += 1
	# Fallback timed debut for modes that still set elite_debut_time; M1 keeps it 0 and uses W2.
	if elite_enabled and not _elite_debut_queued and elite_debut_time > 0.0 \
			and _defend_time >= elite_debut_time:
		_elite_debut_queued = true
		_queue.append({"at": _clock, "side": elite_debut_side, "kind": &"elite", "debut": true})
	# D-47: the D-43 peak top-up is disabled (target 0, `_refill_peak_lanes` not called).
	if relay_progress >= 1.0:
		var waited := _defend_time - _full_time
		var waves_done := _wave_index >= wave_count and _queue.is_empty()
		if (waves_done and alive_count() <= evac_alive_max) or waited >= evac_timeout:
			_open_evac()


## D-47: the next gate opens when the previous wave's last spawn beat was cleared to the
## threshold (after the pickup window) or when the hard fallback elapses. W1 is on the gate break.
func _wave_due() -> bool:
	if _wave_index >= wave_count:
		return false
	if _wave_index == 0:
		return _defend_time >= wave_first_delay
	var since := _defend_time - _last_wave_beat_at
	if since >= wave_max_gap:
		return true
	return since >= wave_clear_window and alive_count() <= wave_clear_threshold


## Queue one gate wave, record its last spawn beat, and hook W2's elite and W4's second elite.
func _open_wave(index: int) -> void:
	_queue_wave(index)
	# W2 opens -> elite 1 enters alone after `elite_w2_delay` seconds.
	if elite_enabled and index == 1 and not _elite1_queued:
		_elite1_queued = true
		_queue.append({"at": _clock + elite_w2_delay, "side": elite_debut_side,
			"kind": &"elite", "debut": true})


## Advance the shared gate stage by one (both gates). Notices fire once per stage.
func _advance_gate_stage(next: int) -> void:
	while _gate_stage < next:
		_gate_stage += 1
		gate_left.set_stage(_gate_stage)
		gate_right.set_stage(_gate_stage)
		if _gate_stage == 2 and not _gate_left_hint_shown:
			_gate_left_hint_shown = true
			GameState.notify(&"v2.d43.gate_left", "The left gate is warping.", {})
		elif _gate_stage == 3 and not _gate_right_hint_shown:
			_gate_right_hint_shown = true
			GameState.notify(&"v2.d43.gate_right", "The right gate is down!", {})


func _open_evac() -> void:
	evac.unlock()
	# D-41: cancel the pending gate-wave backlog. The timeout path could otherwise open the door
	# with a full cap still queued and read as a flood instead of the design's evac trickle.
	_queue.clear()
	_trickle_left = evac_trickle_interval
	_set_phase(&"evac")
	_ledger_write({"event": "gate_open"})
	GameState.notify(&"v2.d43.evac", "Evac door is open. Move.", {})


# ---------- Kit ledger ----------

func _ledger_begin() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--v2-ledger="):
			ledger_path = arg.trim_prefix("--v2-ledger=")
	if not _open_run.is_empty():
		# Restart: close the previous unfinished attempt (death or a menu restart).
		ledger.append({"event": "restart", "run": _open_run})
	elif not ledger.is_empty() and String(ledger[ledger.size() - 1].get("event", "")) == "finish":
		# A finished session starts a new ledger (the kit checker allows one finish per file).
		ledger.clear()
	_attempt_serial += 1
	_run_id = "v2-%d-%02d" % [seed_value, _attempt_serial]
	_open_run = _run_id
	_ledger_ammo = _player_ammo()
	_ledger_write({"event": "start", "nodes": ["relay", "uplink"], "ammo": _ledger_ammo})
	var weapons: Node = player.get(&"weapons") if player != null else null
	if weapons != null and not weapons.is_connected(&"ammo_changed", _on_ammo_changed):
		weapons.connect(&"ammo_changed", _on_ammo_changed)


func _player_ammo() -> int:
	var weapons: Node = player.get(&"weapons") if player != null else null
	if weapons == null:
		return 0
	var mags: Dictionary = weapons.get(&"magazine")
	return int(weapons.call(&"reserve_for", &"bolt")) + int(mags.get(&"bolter", 0))


## Shots, reloads and refills all change magazine + reserve; record each settled change.
func _on_ammo_changed() -> void:
	if _run_id.is_empty() or phase == &"done":
		return
	var now := _player_ammo()
	if now != _ledger_ammo:
		_ledger_write({"event": "resource", "delta": now - _ledger_ammo, "balance": now})
		_ledger_ammo = now


func _ledger_write(record: Dictionary) -> void:
	if _run_id.is_empty():
		return
	record["run"] = _run_id
	ledger.append(record)


func _ledger_flush() -> void:
	if ledger_path.is_empty():
		return
	var file := FileAccess.open(ledger_path, FileAccess.WRITE)
	if file == null:
		push_warning("V2Mission: cannot write ledger %s" % ledger_path)
		return
	for record in ledger:
		file.store_line(JSON.stringify(record))
	file.close()


## Ledger as JSONL text (checks).
func ledger_jsonl() -> String:
	var lines: PackedStringArray = []
	for record in ledger:
		lines.append(JSON.stringify(record))
	return "\n".join(lines)


func _update_evac(delta: float) -> void:
	_trickle_left -= delta
	if _trickle_left <= 0.0:
		_trickle_left = evac_trickle_interval
		if alive_count() < evac_trickle_cap:
			_queue_spawn(0, _clock)
			_queue_spawn(1, _clock + 0.4)


# ---------- Spawning ----------

func _spawn_opening_pack() -> void:
	var base := opening_area.global_position
	for i in opening_pack:
		var offset := Vector3(_rng.randf_range(-4.0, 4.0), 0.0, _rng.randf_range(-2.0, 2.0))
		var xeno := _spawn_xeno(base + offset, false, Vector3.INF, false)
		xeno.setup_feeding(opening_wake_radius)
		# Feeding pose: face the floor ahead (the carcass), away from the entrance.
		xeno.rotation.y = _rng.randf_range(-0.6, 0.6)


## D-43 M1: queue up to one pair per gate lane while the hall is under the 15 peak target. The
## per-tick cap keeps a nearly empty hall from jumping straight to the 19 ceiling in one frame.
func _refill_peak_lanes() -> void:
	var need := peak_refill_target - alive_count()
	if need <= 0:
		return
	var per_side := mini(peak_refill_per_side, int(ceil(float(need) * 0.5)))
	for side in 2:
		for i in per_side:
			_queue_spawn(side, _clock + 0.22 * float(i) + 0.11 * float(side))


func _queue_wave(index: int) -> void:
	var per_side := wave_size
	if index < wave_sizes.size() and wave_sizes[index] > 0:
		per_side = wave_sizes[index]
	var beats := 1
	if index < wave_beats.size() and wave_beats[index] > 0:
		beats = wave_beats[index]
	# D-48: keep the D-47 beat shape (W3 = 4 per lane at +0 s and +2.5 s) and only pick each slot's
	# kind from `wave_mix`. The lane list is chunked by the same per-beat size, so slot counts are
	# unchanged even if the table is shorter (extra slots fall back to xeno).
	var per_beat := int(ceil(float(per_side) / float(beats)))
	var start := _clock
	var last_at := start
	var queued := 0
	for b in beats:
		var beat_at := start + wave_beat_gap * float(b)
		var offset := b * per_beat
		var this_beat := mini(per_beat, per_side - offset)
		for side in 2:
			var lane := _wave_lane(index, side)
			for i in this_beat:
				var slot := offset + i
				var kind: StringName = &"xeno"
				if slot < lane.size():
					kind = StringName(lane[slot])
				var at := beat_at + spawn_stagger * float(i) + (0.17 if side == 1 else 0.0)
				_queue_spawn(side, at, kind)
				queued += 1
		if this_beat > 0:
			last_at = beat_at + spawn_stagger * float(this_beat - 1) + 0.17
	# The clear-gate clock starts on the wave's last actual spawn beat (W3: +2.5 s second beat).
	if queued > 0:
		_last_wave_beat_at = _defend_time + (last_at - start)
	if elite_enabled and index == elite_repeat_wave:
		_queue.append({"at": start + 1.0, "side": 0, "kind": &"elite"})


## D-48: the per-lane composition list for a wave (empty when the table or lane is missing).
func _wave_lane(index: int, side: int) -> Array:
	if index < wave_mix.size():
		var wave: Array = wave_mix[index] as Array
		if side < wave.size():
			return wave[side] as Array
	return []


func _queue_spawn(side: int, at: float, kind: StringName = &"xeno") -> void:
	_queue.append({"at": at, "side": side, "kind": kind})


func _run_queue() -> void:
	var i := 0
	while i < _queue.size():
		var item: Dictionary = _queue[i]
		if float(item["at"]) > _clock:
			i += 1
			continue
		if alive_count() >= alive_cap:
			# Hold the spawn until the swarm thins out.
			item["at"] = _clock + 0.5
			i += 1
			continue
		var kind: StringName = item.get("kind", &"xeno")
		if kind == &"elite" and _elite_alive() > 0:
			# Never two heavy xenos at once in M1: the second waits for the first to fall.
			item["at"] = _clock + 1.0
			i += 1
			continue
		_queue.remove_at(i)
		var side: int = int(item["side"])
		var gate: SiegeGate = gate_left if side == 0 else gate_right
		var pos := gate.spawn_point() + Vector3(_rng.randf_range(-1.2, 1.2), 0.0, _rng.randf_range(-1.0, 1.0))
		if kind == &"elite":
			_spawn_elite(pos, bool(item.get("debut", false)))
			continue
		# D-48: flank routes stay a xeno trait; the ranged spitter holds its distance band and the
		# bloater rushes straight in, so they spawn as non-flankers.
		var is_flanker := kind == &"xeno" and _rng.randf() < flanker_ratio
		var flank: Vector3 = (flank_left if side == 0 else flank_right).global_position
		_spawn_minor(kind, pos, is_flanker, flank, true)


## D-48: spawn one minor kind (xeno / spitter / bloater) through the same budgeted path.
func _spawn_minor(
		kind: StringName, pos: Vector3, is_flanker: bool, flank: Vector3, aggro: bool
) -> XenoEnemy:
	var enemy := _minor_scene(kind).instantiate() as XenoEnemy
	enemy.name = "%s_%d" % [String(kind).capitalize(), int(stats["spawned"])]
	enemies.add_child(enemy)
	enemy.global_position = pos
	enemy.rotation.y = _rng.randf_range(-PI, PI)
	stats["spawned"] = int(stats["spawned"]) + 1
	GameState.register_enemies(1)
	if aggro and enemy.has_method(&"setup_swarm"):
		enemy.call(&"setup_swarm", player, is_flanker, flank)
	_notify_minor_kind(kind)
	return enemy


## Cached scene for a minor kind; a missing scene falls back to the plain xeno.
func _minor_scene(kind: StringName) -> PackedScene:
	if _minor_scenes.has(kind):
		return _minor_scenes[kind] as PackedScene
	var path: String = String(MINOR_PATHS.get(kind, MINOR_PATHS[&"xeno"]))
	var scene: PackedScene = XENO_SCENE
	if ResourceLoader.exists(path):
		scene = load(path) as PackedScene
	_minor_scenes[kind] = scene
	return scene


## D-48 priority hint, at most once per run: a short line when the first spitter / bloater enters
## (the bloater keeps its own in-enemy swell telegraph; this only points at it).
func _notify_minor_kind(kind: StringName) -> void:
	match kind:
		&"spitter":
			if not _spitter_hint_shown:
				_spitter_hint_shown = true
				GameState.notify(&"v2.d48.spitter", "Spitters attack from afar. Take them out first.", {})
		&"bloater":
			if not _bloater_hint_shown:
				_bloater_hint_shown = true
				GameState.notify(&"v2.d48.bloater", "Bloaters explode. Keep your distance.", {})


func _spawn_xeno(pos: Vector3, is_flanker: bool, flank: Vector3, aggro: bool) -> XenoEnemy:
	return _spawn_minor(&"xeno", pos, is_flanker, flank, aggro)


func alive_count() -> int:
	var count := 0
	for node in enemies.get_children():
		if node is Enemy and (node as Enemy).is_alive():
			count += 1
	return count


## Heavy xeno from a side gate (XenoBrute; a plain xeno when the scene is missing).
func _spawn_elite(pos: Vector3, debut: bool) -> Node3D:
	var scene: PackedScene = load(BRUTE_PATH) as PackedScene if ResourceLoader.exists(BRUTE_PATH) else XENO_SCENE
	var same_kind := _elite_alive()
	var enemy := scene.instantiate() as Node3D
	enemy.name = "Brute_%d" % int(stats["spawned"])
	enemy.set_meta(&"elite", true)
	enemies.add_child(enemy)
	enemy.global_position = pos
	var to := player.global_position - pos
	enemy.rotation.y = atan2(-to.x, -to.z)
	stats["spawned"] = int(stats["spawned"]) + 1
	GameState.register_enemies(1)
	if enemy.has_method(&"setup_swarm"):
		enemy.call(&"setup_swarm", player, false, Vector3.INF)
	if debut:
		elite_debut = {
			"time": _clock,
			"alive_same_kind": same_kind,
			"distance": pos.distance_to(player.global_position),
		}
	if ResourceLoader.exists(INTRO_PATH):
		(load(INTRO_PATH) as Script).call(&"announce", self, &"brute")
	return enemy


func _elite_alive() -> int:
	var count := 0
	for node in enemies.get_children():
		if node.has_meta(&"elite") and node is Enemy and (node as Enemy).is_alive():
			count += 1
	return count


# ---------- Combat hooks ----------

func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if player == null or phase == &"idle" or enemy == null or not enemies.is_ancestor_of(enemy):
		return
	stats["kills"] = int(stats["kills"]) + 1
	# D-47 combat milestone: the armour core cache opens on the first heavy kill too.
	if enemy.has_meta(&"elite") and elite_first_death.is_empty():
		elite_first_death = {"time": _clock}
	# A parry kill already grants its own armour (D40-DEFENCE, v2.defence.parry_armor).
	if info != null and info.is_melee and info.weapon_id != &"parry":
		stats["melee_kills"] = int(stats["melee_kills"]) + 1
		var gained := player.add_armor(player.melee_kill_armor)
		stats["armor_gained"] = float(stats["armor_gained"]) + gained
		if not _armor_hint_shown:
			_armor_hint_shown = true
			GameState.notify(&"v2.d43.armor", "Melee kills restore armour.", {})


func _on_player_damaged(amount: float, _from: Vector3, _source: StringName) -> void:
	if phase == &"idle" or phase == &"done":
		return
	stats["damage_taken"] = float(stats["damage_taken"]) + amount
	if not _melee_hint_shown and alive_count() > 0:
		_melee_hint_shown = true
		GameState.notify(&"v2.d43.melee", "F: chainblade melee.", {})
