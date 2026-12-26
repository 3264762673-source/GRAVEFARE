class_name FoundryMission
extends Node
## M4 "Forge Sanctum" (docs/design_v2.md §18.1): a Doom-style loop hub with three SM2-style machine
## rooms. Lives as the `Mission` child of V2Foundry.tscn and implements the mission contract in
## docs/plan.md (D-40 任务合约扩展): start_mission / objective_info / completed / stats, plus
## checkpoints. The objective is derived from real state on every read:
##   enter the foundry cloister -> open the three furnace valves in any order (E engages a valve;
##   it turns for `valve_seconds` while the marine stays in reach, pausing when he leaves; a guard
##   arena spawns in the room; each opened valve unseals a shortcut door back to the cloister)
##   -> the core lift rises out of the molten pit -> board it -> hold while it climbs to the exit
##   gallery (30 s of riding) -> walk into the evac column.
## First furnace room: the winged xeno debuts alone at a safe distance (parry teaching, plus the
## Mk.IV dodge hint when the game root has armour tiers); spitters, bloaters and an elite follow in
## later rooms. Monster scenes fall back to Xeno.tscn until D40-MONSTERS lands.
## Checkpoints: after each valve (inside that room's shortcut door) and before the hold.

signal phase_changed(phase: StringName)
signal completed(stats: Dictionary)
signal checkpoint_reached(id: StringName)
signal monster_debut(kind: StringName, enemy: Node3D)

const Tuning := preload("res://game/v2/v2_tuning.gd")
const XENO_PATH := "res://game/v2/enemies/Xeno.tscn"
const KIND_PATHS: Dictionary = {
	&"xeno": "res://game/v2/enemies/Xeno.tscn",
	&"winged": "res://game/v2/enemies/XenoWinged.tscn",
	&"spitter": "res://game/v2/enemies/XenoSpitter.tscn",
	&"bloater": "res://game/v2/enemies/XenoBloater.tscn",
	&"elite": "res://game/v2/enemies/XenoBrute.tscn",
}
const DEBUT_TEXT: Dictionary = {
	&"winged": ["v2.monster.winged", "Winged xeno: circles high and dives — parry the blue dive with Q to knock it down, then F to execute"],
	&"spitter": ["v2.monster.spitter", "Spitter: lobs green acid from range — strafe out of the way or hold Q to block"],
	&"bloater": ["v2.monster.bloater", "Bloater: rushes in, swells red and explodes — shoot it from afar or press Space to dodge (blocking won't work)"],
}
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"
const HOLD_AMMO_PATH := "res://game/level/PickupAmmo9.tscn"
const ROOMS: Array[StringName] = [&"west", &"north", &"east"]
## Cloister ring and entrance hall rectangles (x/z metres).
const HUB_RECT := Rect2(33.0, 24.0, 27.0, 27.0)
const LIFT_BOTTOM := -2.0
const LIFT_FLOOR := 0.0
const LIFT_TOP := 10.8

@export var seed_value: int = 44
@export var alive_cap: int = 26
@export var spawn_stagger: float = 0.35
@export_group("Valves")
@export var valve_seconds: float = 6.0
## Extra guards trickle in while a valve turns (seconds between spawns).
@export var valve_trickle: float = 2.2
## Guard waves by valve order (first, second, third room opened): kind -> count.
@export var guard_waves: Array[Dictionary] = [
	{ &"xeno": 6, &"winged": 2 },
	{ &"xeno": 6, &"spitter": 2, &"winged": 1 },
	{ &"xeno": 5, &"bloater": 2, &"elite": 1, &"winged": 1 },
]
## The winged debut keeps at least this distance from the marine.
@export var debut_distance: float = 10.0
@export_group("Lift")
@export var lift_rise_seconds: float = 3.0
@export var hold_seconds: float = 30.0
@export var hold_spawn_interval: float = 1.6
## D40-M4HOLD: hold spawns pause while this many hold-phase enemies are alive.
@export var hold_alive_cap: int = 14
## Spawn interval at the end of the climb, as a share of `hold_spawn_interval` (linear in ratio).
@export var hold_spawn_end_scale: float = 0.6
## Cooldown of the "back onto the platform" notice.
@export var hold_leave_notice_cooldown: float = 6.0
@export_group("Armour")
@export var melee_kill_armor: float = 6.0

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
var hub_entered: bool = false
## Valve ids in the order they were opened.
var opened_order: Array[StringName] = []
## Valve currently turning (engaged, not open); &"" when none.
var active_valve: StringName = &""
var rooms_entered: Dictionary = {}
var winged_debuted: bool = false
## &"down" -> &"rising" -> &"ready" -> &"holding" -> &"top"; &"won" after the evac column.
var lift_state: StringName = &"down"
var hold_ratio: float = 0.0
var checkpoint_id: StringName = &""
var debuts: Dictionary = {}

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _queue: Array[Dictionary] = []
var _trickle: float = 0.0
var _lift_t: float = 0.0
var _spawn_timer: float = 0.0
var _spawn_index: int = 0
var _checkpoint: Dictionary = {}
var _melee_hint_shown: bool = false
var _scene_cache: Dictionary = {}
var _prewarm_started: bool = false
var _on_lift: bool = false
var _leave_notice_t: float = -100.0
## Next 25 % climb milestone (0..3) that refills the ammo crate on the deck; 4 when done.
var _ammo_stage: int = 0
## Number of hold-phase ammo crates placed (name suffix and checks).
var hold_ammo_placed: int = 0

@onready var valves: Dictionary = {
	&"west": get_node("../Machines/Valve_west") as FoundryValve,
	&"north": get_node("../Machines/Valve_north") as FoundryValve,
	&"east": get_node("../Machines/Valve_east") as FoundryValve,
}
@onready var shortcuts: Dictionary = {
	&"west": get_node("../Generated/Doors/Door_8_10") as Node3D,
	&"north": get_node("../Generated/Doors/Door_15_6") as Node3D,
	&"east": get_node("../Generated/Doors/Door_22_10") as Node3D,
}
@onready var core_door: Node3D = get_node("../Generated/Doors/Door_15_14") as Node3D
@onready var lift: FoundryLift = get_node("../Machines/Lift") as FoundryLift
@onready var evac: Node3D = get_node("../Machines/Evac") as Node3D
@onready var landmark: Node3D = get_node("../Waypoints/CoreFace") as Node3D
@onready var encounters: Node3D = get_node("../Encounters") as Node3D


func _ready() -> void:
	add_to_group(&"v2f_mission")
	# Menus look the running mission up through this group (no IntroShot here: plain scrim).
	add_to_group(&"v2_mission")
	for id in valves:
		(valves[id] as FoundryValve).engaged.connect(_on_valve_engaged.bind(id))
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
		"mission_id": &"v2_foundry",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"secrets_found": 0,
		"secrets_total": level.call(&"members", &"secret").size(),
		"valves_opened": 0,
	}
	# Spread the first draw of machines, statues and pickups over the first frames (load timing).
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	for id in shortcuts:
		_seal_door(shortcuts[id], true)
		_set_link(shortcuts[id], false)
	_seal_door(core_door, true)
	_set_link(core_door, false)
	for id in valves:
		(valves[id] as FoundryValve).reset_valve()
	lift.set_height(LIFT_BOTTOM)
	lift.set_lamps(false)
	evac.call(&"set_state", &"hidden")
	_spawn_packs()
	_set_phase(&"explore")


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	var info := _info(id, "", null)
	match id:
		&"m4_hub":
			info = _info(id, GameText.text("v2.m4.obj.hub", "Enter the foundry cloister", {}), landmark)
		&"m4_valves":
			info = _info(
					id,
					GameText.text(
							"v2.m4.obj.valves",
							"Open the three forge valves ({count}/3)",
							{ "count": opened_order.size() }
					),
					nearest_closed_valve()
			)
		&"m4_valve":
			info = _valve_info(id)
		&"m4_lift":
			info = _info(id, GameText.text("v2.m4.obj.lift", "Board the central forge lift", {}), lift)
		&"m4_hold":
			var left := (1.0 - hold_ratio) * _hold_seconds()
			info = _info(
					id,
					GameText.text(
							"v2.m4.obj.hold",
							"Stand on the platform and hold it ({time})",
							{ "time": clock_text(left) }
					),
					lift
			)
			# Off the deck the bar blinks (hidden 0.25 s of every 0.5 s) and stops growing.
			var blink_off := not _on_lift and fmod(_clock, 0.5) >= 0.25
			info["progress"] = -1.0 if blink_off else hold_ratio
			info["on_lift"] = _on_lift
		&"m4_evac":
			info = _info(id, GameText.text("v2.m4.obj.evac", "Evacuate! Step into the evac beam", {}), evac)
		_:
			info = _info(&"done", GameText.text("v2.m4.obj.done", "Mission complete", {}), null)
	return info


func _valve_info(id: StringName) -> Dictionary:
	var valve := valves[active_valve] as FoundryValve
	var text: String = GameText.text(
			"v2.m4.obj.valve",
			"Turn the {name} valve ({percent}%)",
			{ "name": valve.room_label(), "percent": int(floor(valve.progress * 100.0)) }
	)
	if valve.paused:
		(
				text
		) = GameText.text(
				"v2.m4.obj.valve_paused",
				"Get back to the {name} valve! ({percent}%)",
				{ "name": valve.room_label(), "percent": int(floor(valve.progress * 100.0)) }
		)
	var info := _info(id, text, valve)
	info["progress"] = valve.progress
	return info


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


static func clock_text(seconds: float) -> String:
	var s := maxi(0, int(ceil(seconds)))
	return "%02d:%02d" % [s / 60, s % 60]


## Current step id, derived from real state (no stored step index).
func current_step() -> StringName:
	if lift_state == &"won":
		return &"done"
	if lift_state == &"top":
		return &"m4_evac"
	if lift_state == &"holding":
		return &"m4_hold"
	if lift_state == &"rising" or lift_state == &"ready":
		return &"m4_lift"
	if active_valve != &"":
		return &"m4_valve"
	if hub_entered:
		return &"m4_valves"
	return &"m4_hub"


func step_ids() -> Array[StringName]:
	return [&"m4_hub", &"m4_valves", &"m4_valve", &"m4_lift", &"m4_hold", &"m4_evac", &"done"]


## Closest valve still closed (flat distance from the marine); the "open the valves" target.
func nearest_closed_valve() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for id in ROOMS:
		var valve := valves[id] as FoundryValve
		if valve.opened:
			continue
		var d := (
				INF if player == null
				else valve.global_position.distance_to(player.global_position)
		)
		if d < best_d:
			best_d = d
			best = valve
	return best


# ---------- Flow ----------


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done" or not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	stats["secrets_found"] = GameState.secrets
	var flat := Vector2(player.global_position.x, player.global_position.z)
	if not hub_entered and HUB_RECT.has_point(flat):
		hub_entered = true
	_check_rooms()
	if not _prewarm_started:
		var stager := get_node_or_null("../LoadStager")
		if stager == null or bool(stager.call(&"is_done")):
			_prewarm_started = true
			var prewarm := get_node_or_null("../MonsterPrewarm")
			if prewarm != null:
				prewarm.call(&"begin")
	# Safety: a marine who drops into the molten shaft pit is put back at the core door; during the
	# hold he goes back onto the deck centre (spawns use the deck's z = +-3.6 edges).
	if player.global_position.y < -1.5:
		if lift_state == &"holding":
			player.global_position = lift.global_position + Vector3(0, 0.3, 0)
		else:
			var spot := level.get_node("Checkpoints/CP_lift") as Node3D
			player.global_position = spot.global_position
		player.velocity = Vector3.ZERO
	if active_valve != &"":
		_update_valve(delta)
	match lift_state:
		&"rising":
			_lift_t += delta
			lift.set_height(
					lerpf(LIFT_BOTTOM, LIFT_FLOOR, clampf(_lift_t / lift_rise_seconds, 0.0, 1.0))
			)
			if _lift_t >= lift_rise_seconds:
				lift_state = &"ready"
		&"ready":
			if lift.rider_on(player):
				_start_hold()
		&"holding":
			_update_hold(delta)
	_run_queue()


func _check_rooms() -> void:
	for marker in level.call(&"members", &"v2f_room"):
		var id: StringName = marker.get_meta(&"room", &"")
		if rooms_entered.has(id):
			continue
		var rect: Rect2 = marker.get_meta(&"rect", Rect2())
		if rect.has_point(Vector2(player.global_position.x, player.global_position.z)):
			rooms_entered[id] = true
			_on_room_entered(id)


func _on_room_entered(id: StringName) -> void:
	if not winged_debuted:
		_winged_debut(id)
		return
	if (valves[id] as FoundryValve).opened:
		return
	var points := _room_points(id)
	for i in 3:
		_queue_spawn(points[i % points.size()], &"xeno", id, 0.3 * float(i))


## First furnace room: one winged xeno, alone, at a safe distance (design §18.1 teaching rule).
func _winged_debut(id: StringName) -> void:
	winged_debuted = true
	var best := Vector3.ZERO
	var best_d := -1.0
	for p in _room_points(id):
		var d := p.distance_to(player.global_position)
		if d > best_d:
			best_d = d
			best = p
	_queue_spawn(best, &"winged", id, 0.0)
	var tier_root := _armor_root()
	if tier_root != null:
		GameState.notify(&"v2.m4.mk4", "Armour Tier IV: longer dodges — melee damage doubles after a perfect dodge", {})


func _armor_root() -> Node:
	var node: Node = get_parent()
	while node != null:
		if node.has_method(&"current_armor_tier"):
			return node
		node = node.get_parent()
	return null


func _on_valve_engaged(id: StringName) -> void:
	if active_valve != &"" or (valves[id] as FoundryValve).opened or lift_state != &"down":
		(valves[id] as FoundryValve).reset_valve()
		return
	active_valve = id
	_trickle = valve_trickle
	if not winged_debuted:
		_winged_debut(id)
	var wave: Dictionary = guard_waves[mini(opened_order.size(), guard_waves.size() - 1)]
	var points := _room_points(id)
	var i := 0
	for kind in wave:
		for n in int(wave[kind]):
			# Winged guards wait until the debut has had its moment alone.
			var delay := spawn_stagger * float(i) + (4.0 if kind == &"winged" else 0.6)
			_queue_spawn(points[i % points.size()], kind, id, delay)
			i += 1
	GameState.notify(&"v2.m4.valve", "Valve turning: stay by it!", {})
	_set_phase(&"valve")


func _update_valve(delta: float) -> void:
	var valve := valves[active_valve] as FoundryValve
	var inside := valve.in_hold_range(player)
	var progress := valve.progress
	if inside:
		progress = minf(1.0, progress + delta / maxf(valve_seconds, 0.01))
	valve.set_state(progress, not inside)
	_trickle -= delta
	if _trickle <= 0.0:
		_trickle = valve_trickle
		var points := _room_points(active_valve)
		_queue_spawn(points[_spawn_index % points.size()], &"xeno", active_valve, 0.0)
		_spawn_index += 1
	if progress >= 1.0:
		_open_valve(active_valve)


func _open_valve(id: StringName) -> void:
	var valve := valves[id] as FoundryValve
	valve.mark_open()
	active_valve = &""
	opened_order.append(id)
	stats["valves_opened"] = opened_order.size()
	_clear_queue_trickle(id)
	var door := shortcuts[id] as Node3D
	_seal_door(door, false)
	door.set(&"auto_close_delay", 0.0)
	door.call(&"open_door")
	_set_link(door, true)
	_save_checkpoint(StringName("m4_valve_%s" % id), "Checkpoints/CP_%s" % id)
	if opened_order.size() >= ROOMS.size():
		_start_lift()
	else:
		GameState.notify(
				&"v2.m4.valve_open",
				"{name} valve open! The shortcut door leads back to the cloister ({count}/3)",
				{ "name": valve.room_label(), "count": opened_order.size() }
		)
		_set_phase(&"explore")


func _start_lift() -> void:
	lift_state = &"rising"
	_lift_t = 0.0
	lift.set_lamps(true)
	_seal_door(core_door, false)
	core_door.set(&"auto_close_delay", 0.0)
	core_door.call(&"open_door")
	_set_link(core_door, true)
	_save_checkpoint(&"m4_lift", "Checkpoints/CP_lift")
	GameState.notify(&"v2.m4.lift", "All three valves open! The central forge lift is rising", {})
	_set_phase(&"lift")


func _start_hold() -> void:
	lift_state = &"holding"
	hold_ratio = 0.0
	_spawn_timer = 1.0
	_on_lift = true
	_ammo_stage = 0
	GameState.notify(&"v2.m4.hold", "The platform is rising! Hold it until the exit", {})
	_set_phase(&"hold")


func _hold_seconds() -> float:
	return Tuning.number(self, &"v2.m4.hold_seconds", hold_seconds)


func _hold_cap() -> int:
	return int(Tuning.number(self, &"v2.m4.hold_alive_cap", float(hold_alive_cap)))


## Spawn interval at the current climb: from the base interval down to `hold_spawn_end_scale` of it.
func hold_interval_now() -> float:
	var base := Tuning.number(self, &"v2.m4.hold_spawn_interval", hold_spawn_interval)
	return base * lerpf(1.0, hold_spawn_end_scale, hold_ratio)


func hold_alive() -> int:
	var n := 0
	for node in encounters.get_children():
		if (
				node.get_meta(&"segment", &"") == &"hold"
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
		):
			n += 1
	return n


## Ammo crate on the deck: one at the start and one at every further 25 % of the climb, placed only
## when the previous crate was taken (no pile-up). Children of the lift so they ride with it.
func _update_hold_ammo() -> void:
	if _ammo_stage >= 4 or hold_ratio < 0.25 * float(_ammo_stage):
		return
	_ammo_stage += 1
	for child in lift.get_children():
		if String(child.name).begins_with("HoldAmmo") and not child.is_queued_for_deletion():
			return
	var scene := load(HOLD_AMMO_PATH) as PackedScene
	if scene == null:
		return
	var crate := scene.instantiate() as Node3D
	hold_ammo_placed += 1
	crate.name = "HoldAmmo_%d" % hold_ammo_placed
	lift.add_child(crate)
	# Off-centre on the x axis, away from the z = +-3.6 spawn edges and the deck centre.
	crate.position = Vector3(2.6 if hold_ammo_placed % 2 == 1 else -2.6, 0.0, 0.0)


func _clear_hold_ammo() -> void:
	for child in lift.get_children():
		if String(child.name).begins_with("HoldAmmo"):
			child.queue_free()


func _update_hold(delta: float) -> void:
	# The lift only climbs while the marine rides it.
	var riding := lift.rider_on(player)
	if riding:
		hold_ratio = minf(1.0, hold_ratio + delta / maxf(_hold_seconds(), 0.01))
	elif _on_lift and _clock - _leave_notice_t >= hold_leave_notice_cooldown:
		_leave_notice_t = _clock
		GameState.notify(&"v2.m4.hold_leave", "Get back on the platform — it stops rising while you are off it", {})
	_on_lift = riding
	lift.set_height(lerpf(LIFT_FLOOR, LIFT_TOP, hold_ratio))
	_update_hold_ammo()
	_spawn_timer -= delta
	if _spawn_timer <= 0.0 and hold_ratio < 0.95 and hold_alive() < _hold_cap():
		_spawn_timer = hold_interval_now()
		var kinds: Array[StringName] = [
			&"xeno",
			&"xeno",
			&"winged",
			&"xeno",
			&"spitter",
			&"bloater",
		]
		var kind := kinds[_spawn_index % kinds.size()]
		_spawn_index += 1
		var corner := Vector3(
				_rng.randf_range(-3.6, 3.6),
				0.4,
				-3.6 if _spawn_index % 2 == 0 else 3.6
		)
		var at := (
				lift.global_position
				+ corner
				+ (Vector3(0, 3.0, 0) if kind == &"winged" else Vector3.ZERO)
		)
		_spawn_enemy(at, kind, &"hold")
	if hold_ratio >= 1.0:
		lift_state = &"top"
		_on_lift = false
		evac.call(&"set_state", &"open")
		GameState.notify(&"v2.m4.evac", "Exit gallery reached! Step into the evac beam", {})
		_set_phase(&"evac")


func _on_evac_reached() -> void:
	if lift_state != &"top":
		return
	lift_state = &"won"
	_set_phase(&"done")
	stats["time"] = _clock
	stats["secrets_found"] = GameState.secrets
	completed.emit(stats.duplicate())


## The navigation link through a door cell (Generated door "Door_c_r" -> NavLinks/Link_c_r).
func _set_link(door: Node3D, on: bool) -> void:
	var link := (
			get_node_or_null(
					"../NavLinks/" + String(door.name).replace("Door_", "Link_")
			) as NavigationLink3D
	)
	if link != null:
		link.enabled = on


## Sealed doors take a key nobody holds and leave the interactable group (no prompt, enemies blocked).
func _seal_door(door: Node3D, sealed: bool) -> void:
	if sealed:
		door.set(&"required_key", &"sealed")
		door.remove_from_group(&"interactable")
		if bool(door.get(&"is_open")):
			door.call(&"close_door")
	else:
		door.set(&"required_key", &"")
		door.add_to_group(&"interactable")


# ---------- Spawning ----------


func _spawn_packs() -> void:
	for marker in level.call(&"members", &"v2f_pack"):
		var base := (marker as Node3D).global_position
		for i in int(marker.get_meta(&"count", 3)):
			var offset := Vector3(_rng.randf_range(-2.0, 2.0), 0.0, _rng.randf_range(-1.5, 1.5))
			var xeno := _spawn_enemy(base + offset, &"xeno", &"pack", false)
			if xeno.has_method(&"setup_feeding"):
				xeno.call(&"setup_feeding", float(marker.get_meta(&"wake", 9.0)))


func _room_points(id: StringName) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for node in level.call(&"members", &"v2f_spawn"):
		if node.get_meta(&"room", &"") == id:
			out.append((node as Node3D).global_position)
	return out


func _queue_spawn(pos: Vector3, kind: StringName, segment: StringName, delay: float) -> void:
	_queue.append({ "at": _clock + delay, "pos": pos, "kind": kind, "segment": segment })


func _clear_queue_trickle(segment: StringName) -> void:
	_queue = _queue.filter(
			func(
					item: Dictionary
			) -> bool: return item["segment"] != segment or item["kind"] != &"xeno"
	)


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
		var pos: Vector3 = (
				item["pos"]
				+ Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
		)
		_spawn_enemy(pos, item["kind"], item["segment"])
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


## True when `kind` has its own scene in this build (not the Xeno fallback).
func has_own_scene(kind: StringName) -> bool:
	return ResourceLoader.exists(String(KIND_PATHS.get(kind, XENO_PATH)))


func _spawn_enemy(
		pos: Vector3,
		kind: StringName,
		segment: StringName,
		aggro: bool = true
) -> Node3D:
	var same_kind_before := _alive_of(kind)
	var enemy := _scene_for(kind).instantiate() as Node3D
	enemy.name = "%s_%d" % [String(kind).capitalize(), _rng.randi() % 100000]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", kind)
	if kind == &"elite":
		enemy.set_meta(&"elite", true)
	encounters.add_child(enemy)
	enemy.global_position = pos
	# D40-LIGHT: Compatibility draws at most 32 positional lights per view; far enemies' silhouette
	# fills fade out so the level's key lights near the marine keep their slots.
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
	if DEBUT_TEXT.has(kind) and not debuts.has(kind):
		(
				debuts[kind]
		) = {
			"time": _clock,
			"alive_same_kind": same_kind_before,
			"distance": pos.distance_to(player.global_position),
		}
		# The introduction line only fits the real monster (not the Xeno fallback); the shared
		# MonsterIntro (D40-MONSTERS) shows each line once per session.
		if has_own_scene(kind) and ResourceLoader.exists(INTRO_PATH):
			(load(INTRO_PATH) as Script).call(&"announce", self, kind)
		elif has_own_scene(kind):
			var line: Array = DEBUT_TEXT[kind]
			GameState.notify(StringName(line[0]), String(line[1]), {})
		monster_debut.emit(kind, enemy)
	stats["peak_alive"] = maxi(int(stats["peak_alive"]), alive_count())
	return enemy


func _alive_of(kind: StringName) -> int:
	var n := 0
	for node in encounters.get_children():
		if (
				node.get_meta(&"kind", &"") == kind
				and node.has_method(&"is_alive")
				and bool(node.call(&"is_alive"))
		):
			n += 1
	return n


func alive_count() -> int:
	var count := 0
	for node in encounters.get_children():
		if node.has_method(&"is_alive") and bool(node.call(&"is_alive")):
			count += 1
	return count


# ---------- Checkpoints ----------


func _save_checkpoint(id: StringName, path: String) -> void:
	var spot := level.get_node_or_null(path) as Node3D
	if spot == null:
		return
	checkpoint_id = id
	(
			_checkpoint
	) = { "id": id, "transform": spot.global_transform, "opened": opened_order.duplicate() }
	checkpoint_reached.emit(id)
	GameState.notify(&"v2.m4.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Back to the last checkpoint: every enemy is removed, a valve that was turning is reset (closed,
## not engaged), opened valves and their shortcut doors stay open, and the lift goes back to the
## cloister floor when the lift checkpoint is restored (hold and evac reset).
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
	if active_valve != &"":
		(valves[active_valve] as FoundryValve).reset_valve()
		active_valve = &""
	if lift_state != &"down":
		lift_state = &"ready"
		hold_ratio = 0.0
		_clear_hold_ammo()
		_on_lift = false
		lift.set_height(LIFT_FLOOR)
		evac.call(&"set_state", &"hidden")
		_set_phase(&"lift")
	else:
		_set_phase(&"explore")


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
	# A parry kill already grants its own armour (D40-DEFENCE, v2.defence.parry_armor).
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
