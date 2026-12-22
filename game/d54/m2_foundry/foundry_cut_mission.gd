class_name D54FoundryCutMission
extends Node
## D54-M2 "炉心截流" (docs/design_d54.md §4 M2, docs/execution/D54-M2.md). `Mission` child of
## D54Foundry.tscn; implements the mission contract of docs/plan.md (D-40 任务合约扩展):
## start_mission / objective_info / completed / stats + checkpoint_reached / has_checkpoint /
## restore_checkpoint. The objective is derived from real state on every read:
##   shut either coolant valve (E engages it; it turns for `valve_seconds` while the marine stays in
##   reach, pausing when he leaves; guards spawn) ->
##     HIGH valve (catwalk) shut: the steam wall across the ground stops (damage zone off, nav links
##       across the strip on) -> the ground pass is open.
##     LOW valve (pump house) shut: the maintenance deck swings down (D54Mover) -> ground north <->
##       gallery side link.
##   -> shut the other valve -> both coolant flows run into the core (pipe flow sleeves, core turns
##   from orange to blue-white, steam plume, sound) -> the central maintenance door slides up ->
##   walk into the exit inside the core = completed.
## Checkpoints after each valve. Restore: marine back at that valve, shut valves and their effects
## kept, a valve that was turning reset, every live enemy removed, triggers fired after the
## checkpoint re-armed (triggers fired before it never repeat).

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
const VALVES: Array[StringName] = [&"high", &"low"]
const COLD_CORE := "res://game/d54/m2_foundry/materials/m2_core_cold.tres"
const TUNE_VALVE_SECONDS: StringName = &"v2.d54.m2.valve_seconds"
const TUNE_VALVE_TRICKLE: StringName = &"v2.d54.m2.valve_trickle"
## Steam strip across the ground (x/z rectangle, height below `STEAM_TOP`).
const STEAM_RECT := Rect2(0.0, 26.0, 32.0, 3.0)
const STEAM_TOP := 4.5

@export var seed_value: int = 54
@export var alive_cap: int = 22
@export var spawn_stagger: float = 0.3
## Seconds between a spawn cue (light + sound at the entry point) and the enemies stepping in.
@export var cue_lead: float = 1.0
@export_group("Valves")
@export var valve_seconds: float = 5.0
@export var valve_trickle: float = 3.0
@export_group("Steam")
@export var steam_damage: float = 6.0
@export var steam_tick: float = 0.3
@export var steam_shove: float = 2.2
@export_group("Core")
@export var deck_seconds: float = 3.0
@export var core_cool_seconds: float = 2.5
@export var door_seconds: float = 2.0
@export var cold_light_color: Color = Color(0.62, 0.82, 1.0)
@export_group("Armour")
@export var melee_kill_armor: float = 6.0

var phase: StringName = &"idle"
var stats: Dictionary = {}
var player: FpsPlayer
var level: Node3D
## Valve ids in the order they were shut.
var shut_order: Array[StringName] = []
var active_valve: StringName = &""
var steam_on: bool = true
## &"hot" -> &"cooling" -> &"open" (door open, exit live) -> &"won".
var core_state: StringName = &"hot"
var checkpoint_id: StringName = &""
## Trigger ids already fired (zone entries, valve guards, set pieces).
var fired: Dictionary = {}

var _rng := RandomNumberGenerator.new()
var _clock: float = 0.0
var _queue: Array[Dictionary] = []
var _trickle: float = 0.0
var _active_valve_seconds: float = 5.0
var _active_valve_trickle: float = 3.0
var _steam_t: float = 0.0
var _core_t: float = 0.0
var _checkpoint: Dictionary = {}
var _scene_cache: Dictionary = {}
var _prewarm_started: bool = false
var _steam_hint: bool = false
var _melee_hint_shown: bool = false
var _debuts: Dictionary = {}
var _start_spawned: bool = false
var _low_first_deck_seen: bool = false
var _deck_route_target: Node3D

@onready var valves: Dictionary = {
	&"high": get_node("../Machines/Valve_high") as FoundryValve,
	&"low": get_node("../Machines/Valve_low") as FoundryValve,
}
@onready var deck: Node3D = get_node("../Machines/MaintDeck") as Node3D
@onready var core_door: Node3D = get_node("../Machines/CoreDoor") as Node3D
@onready var exit_zone: Node3D = get_node("../Machines/Exit") as Node3D
@onready var steam_wall: Node3D = get_node("../Machines/SteamWall") as Node3D
@onready var core_glow: Node3D = get_node("../Machines/CoreGlow") as Node3D
@onready var core_plume: CPUParticles3D = get_node("../Machines/CorePlume") as CPUParticles3D
@onready var cue_light: OmniLight3D = get_node("../Machines/CueLight") as OmniLight3D
@onready var cue_sound: AudioStreamPlayer3D = (
		get_node("../Machines/CueSound") as AudioStreamPlayer3D
)
@onready var event_sound: AudioStreamPlayer3D = (
		get_node("../Machines/EventSound") as AudioStreamPlayer3D
)
@onready var encounters: Node3D = get_node("../Encounters") as Node3D


func _ready() -> void:
	add_to_group(&"v2_mission")
	add_to_group(&"d54m2_mission")
	_deck_route_target = Node3D.new()
	_deck_route_target.name = "LowFirstDeckRouteTarget"
	_deck_route_target.position = Vector3(-5.25, 0.35, 0.0)
	deck.add_child(_deck_route_target)
	for id in valves:
		(valves[id] as FoundryValve).engaged.connect(_on_valve_engaged.bind(id))
	exit_zone.connect(&"reached", _on_exit_reached)
	core_door.connect(&"finished", _on_door_finished)
	deck.connect(&"finished", _on_deck_finished)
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
		"mission_id": &"d54_foundry",
		"time": 0.0,
		"kills": 0,
		"melee_kills": 0,
		"damage_taken": 0.0,
		"armor_gained": 0.0,
		"peak_alive": 0,
		"seed": seed_value,
		"valves_shut": 0,
		"valve_order": "",
	}
	var stager := get_node_or_null("../LoadStager")
	if stager != null:
		stager.call(&"begin")
	for id in valves:
		(valves[id] as FoundryValve).reset_valve()
	_set_steam(true)
	deck.call(&"snap_closed")
	_set_link("DeckLink", false)
	_low_first_deck_seen = false
	core_door.call(&"snap_closed")
	exit_zone.call(&"set_state", &"hidden")
	_start_spawned = false
	_set_phase(&"explore")


func _set_phase(next: StringName) -> void:
	phase = next
	phase_changed.emit(next)


# ---------- Objective (read by ObjectiveState) ----------


func objective_info() -> Dictionary:
	var id := current_step()
	match id:
		&"d54_m2_valves":
			return _info(
					id,
					GameText.text("d54.m2.obj.valves", "Shut a coolant valve: high (gantry) or low (pump house)", {}),
					nearest_open_valve()
			)
		&"d54_m2_valve":
			var valve: D54CoolantValve = valves[active_valve] as D54CoolantValve
			var percent := int(floor(valve.progress * 100.0))
			var valve_name: String = valve.localized_name()
			var text: String = GameText.text(
					"d54.m2.obj.valve",
					"Turning the {name} ({percent}%)",
					{ "name": valve_name, "percent": percent }
			)
			if valve.paused:
				(
						text
				) = GameText.text(
						"d54.m2.obj.valve_paused",
						"Get back to the {name}! ({percent}%)",
						{ "name": valve_name, "percent": percent }
				)
			var info := _info(id, text, valve)
			info["progress"] = valve.progress
			return info
		&"d54_m2_second":
			var other := nearest_open_valve() as FoundryValve
			var key := (
					"d54.m2.obj.second_low" if other == valves[&"low"]
					else "d54.m2.obj.second_high"
			)
			var fallback := (
					"Shut the low valve: the steam is off, cross the lower floor to the pump house" if other == valves[&"low"]
					else "Shut the high valve: the deck is down, climb onto the gantry from the side"
			)
			return _info(id, GameText.text(key, fallback, {}), second_route_target())
		&"d54_m2_core":
			return _info(id, GameText.text("d54.m2.obj.core", "Coolant is flowing into the core…", {}), core_door)
		&"d54_m2_exit":
			return _info(id, GameText.text("d54.m2.obj.exit", "Enter the core service door", {}), exit_zone)
	return _info(&"done", GameText.text("d54.m2.obj.done", "Mission complete", {}), null)


func _info(id: StringName, text: String, target: Node3D) -> Dictionary:
	return { "id": id, "text": text, "target": target, "progress": -1.0 }


## Current step id, derived from real state.
func current_step() -> StringName:
	if core_state == &"won":
		return &"done"
	if core_state == &"open":
		return &"d54_m2_exit"
	if core_state == &"cooling":
		return &"d54_m2_core"
	if active_valve != &"":
		return &"d54_m2_valve"
	if shut_order.size() == 1:
		return &"d54_m2_second"
	return &"d54_m2_valves"


func step_ids() -> Array[StringName]:
	return [
		&"d54_m2_valves",
		&"d54_m2_valve",
		&"d54_m2_second",
		&"d54_m2_core",
		&"d54_m2_exit",
		&"done",
	]


## Closest valve not yet shut (flat distance from the marine).
func nearest_open_valve() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	for id in VALVES:
		var valve := valves[id] as FoundryValve
		if valve.opened:
			continue
		var d := (
				INF if player == null
				else valve.global_position.distance_to(player.global_position)
		)
		if best == null or d < best_d:
			best_d = d
			best = valve
	return best


## Low-first must use the opened maintenance deck before the high valve becomes the target.
func second_route_target() -> Node3D:
	var other := nearest_open_valve()
	if (
			other == valves[&"high"]
			and shut_order.size() == 1
			and shut_order[0] == &"low"
			and not _low_first_deck_seen
	):
		return _deck_route_target
	return other


func second_route_reached() -> bool:
	return _low_first_deck_seen


## Route zone label of a world point (priority order of the Zones markers); &"" outside all.
func zone_of(p: Vector3) -> StringName:
	for marker in level.call(&"members", &"d54m2_zone"):
		var rect: Rect2 = marker.get_meta(&"rect", Rect2())
		var yr: Vector2 = marker.get_meta(&"y_range", Vector2(-10, 10))
		if rect.has_point(Vector2(p.x, p.z)) and p.y >= yr.x and p.y <= yr.y:
			return marker.get_meta(&"zone", &"")
	return &""


# ---------- Flow ----------


func _physics_process(delta: float) -> void:
	if player == null or phase == &"idle" or phase == &"done" or not player.alive:
		return
	_clock += delta
	stats["time"] = _clock
	if not _start_spawned:
		var staged := get_node_or_null("../LoadStager")
		if staged == null or bool(staged.call(&"is_done")):
			# First draw of the monster scenes after the structure, spread over frames (cold entry).
			_start_spawned = true
			_spawn_start()
	if not _prewarm_started and _start_spawned:
		var stager := get_node_or_null("../LoadStager")
		if stager == null or bool(stager.call(&"is_done")):
			_prewarm_started = true
			var prewarm := get_node_or_null("../MonsterPrewarm")
			if prewarm != null:
				prewarm.call(&"begin")
	var zone := zone_of(player.global_position)
	if (
			shut_order.size() == 1
			and shut_order[0] == &"low"
			and not _low_first_deck_seen
			and zone == &"deck"
	):
		_low_first_deck_seen = true
	_check_zone_triggers()
	if steam_on:
		_update_steam(delta)
	if active_valve != &"":
		_update_valve(delta)
	if core_state == &"cooling":
		_core_t += delta
		_update_core_colour(clampf(_core_t / maxf(core_cool_seconds, 0.01), 0.0, 1.0))
		if (
				_core_t >= core_cool_seconds
				and not bool(core_door.call(&"is_moving"))
				and not bool(core_door.call(&"is_open"))
		):
			core_door.call(&"move_to_open", door_seconds)
			_play_event("res://audio/sfx/world/door_open_02.wav", core_door.global_position)
	_run_queue()


## Steam strip: damage ticks plus a shove back to the side the marine came from (blocks the pass).
func _update_steam(delta: float) -> void:
	var p := player.global_position
	var inside := STEAM_RECT.has_point(Vector2(p.x, p.z)) and p.y < STEAM_TOP
	if not inside:
		_steam_t = 0.0
		return
	_steam_t -= delta
	if _steam_t > 0.0:
		return
	_steam_t = steam_tick
	var centre_z := STEAM_RECT.get_center().y
	var from_north := p.z < centre_z
	var origin := Vector3(p.x, p.y, centre_z + (2.0 if from_north else -2.0))
	player.take_damage(steam_damage, origin, &"d54_steam")
	player.shove_from(origin, steam_shove)
	if not _steam_hint:
		_steam_hint = true
		GameState.notify(&"d54.m2.steam", "Scalding steam! Shut the high valve to pass here", {})


## Zone-entry set pieces. Second-leg pieces depend on the valve already shut, so the route the
## marine opened leads into its own fight; a checkpoint restore re-arms the ones not yet fired.
func _check_zone_triggers() -> void:
	var zone := zone_of(player.global_position)
	var high_shut := (valves[&"high"] as FoundryValve).opened
	var low_shut := (valves[&"low"] as FoundryValve).opened
	match zone:
		&"tunnel":
			_fire(&"tunnel", func() -> void: _wave(&"tunnel", { &"xeno": 2 }, [1]))
		&"pump":
			if not low_shut:
				_fire(
						&"pump",
						func() -> void: _wave(&"pump", { &"bloater": 1, &"xeno": 2 }, [0, 1, 2])
				)
		&"gallery":
			if low_shut and not high_shut:
				# The broad gallery zone also covers the east-side approach that can
				# bypass the maintenance deck. Stage the second-valve fight on entry,
				# not at the valve fallback, so every low-first approach meets it first.
				_start_second_guard(&"high")
				_fire(
						&"second_gallery",
						func() -> void: _wave(&"gallery", { &"spitter": 2, &"xeno": 1 }, [2, 3, 1])
				)
			elif not high_shut and not low_shut:
				_fire(&"gallery", func() -> void: _wave(&"high", { &"xeno": 2 }, [1, 2]))
		&"low_pass", &"ground_north":
			if high_shut and not low_shut:
				_start_second_guard(&"low")
				_fire(
						&"second_ground",
						func() -> void: _wave(
								&"ground",
								{ &"xeno": 3, &"bloater": 1 },
								[0, 1, 2, 4]
						)
				)
		&"deck":
			if low_shut and not high_shut:
				_start_second_guard(&"high")
				_fire(
						&"second_gallery",
						func() -> void: _wave(&"gallery", { &"spitter": 2, &"xeno": 1 }, [2, 3, 1])
				)


## Runs `action` once per trigger id (until a checkpoint restore re-arms later triggers).
func _fire(id: StringName, action: Callable) -> void:
	if fired.has(id):
		return
	fired[id] = true
	action.call()


func _on_valve_engaged(id: StringName) -> void:
	var valve := valves[id] as FoundryValve
	if active_valve != &"" or valve.opened or core_state != &"hot":
		valve.reset_valve()
		return
	if (
			id == &"high"
			and shut_order.size() == 1
			and shut_order[0] == &"low"
			and not _low_first_deck_seen
	):
		valve.reset_valve()
		GameState.notify(&"d54.m2.route", "Cross the deck before you shut the high valve.", {})
		return
	active_valve = id
	# Tune values are next-use settings: snapshot them when the interaction starts so a
	# mid-turn edit cannot change the feel of a valve already in progress.
	_active_valve_seconds = maxf(Tuning.number(self, TUNE_VALVE_SECONDS, valve_seconds), 0.1)
	_active_valve_trickle = maxf(Tuning.number(self, TUNE_VALVE_TRICKLE, valve_trickle), 0.1)
	_trickle = _active_valve_trickle
	var guard_id := StringName("guard_%s" % id)
	if shut_order.is_empty():
		if id == &"high":
			_fire(
					guard_id,
					func() -> void: _wave(&"high", { &"xeno": 3, &"spitter": 1 }, [0, 1, 2, 3])
			)
		else:
			_fire(
					guard_id,
					func() -> void: _wave(&"pump", { &"xeno": 3, &"bloater": 1 }, [0, 1, 2, 3])
			)
	else:
		# The second-valve guard is staged at the route entrance before the player
		# reaches the valve. Keep this fallback for alternate valid approaches.
		_start_second_guard(id)
	GameState.notify(&"d54.m2.valve", "Valve turning: stay next to it!", {})
	_set_phase(&"valve")


func _update_valve(delta: float) -> void:
	var valve := valves[active_valve] as FoundryValve
	var inside := valve.in_hold_range(player)
	var progress := valve.progress
	if inside:
		progress = minf(1.0, progress + delta / _active_valve_seconds)
	valve.set_state(progress, not inside)
	_trickle -= delta
	if _trickle <= 0.0:
		_trickle = _active_valve_trickle
		var room := &"high" if active_valve == &"high" else &"pump"
		var points := _points(room)
		if not points.is_empty():
			_queue_spawn(
					points[_rng.randi() % points.size()],
					&"xeno",
					StringName("trickle_%s" % active_valve),
					0.0
			)
	if progress >= 1.0:
		_shut_valve(active_valve)


## The second-valve guard arrives through the route opened by the first valve.
## Its cue and spawn points come from existing, visible route markers in the level.
func _start_second_guard(valve_id: StringName) -> void:
	var guard_id := StringName("second_guard_%s" % valve_id)
	if valve_id == &"low":
		_fire(
				guard_id,
				func() -> void:
					_wave(
							&"pump",
							{ &"elite": 1, &"xeno": 3 },
							[2, 0, 1, 3],
							guard_id
					)
		)
	else:
		_fire(
				guard_id,
				func() -> void:
					_wave(
							&"gallery",
							{ &"elite": 1, &"xeno": 3 },
							[1, 0, 2, 3],
							guard_id
					)
		)


func _shut_valve(id: StringName) -> void:
	var valve := valves[id] as FoundryValve
	valve.mark_open()
	active_valve = &""
	shut_order.append(id)
	stats["valves_shut"] = shut_order.size()
	var names := PackedStringArray()
	for v in shut_order:
		names.append(String(v))
	stats["valve_order"] = ",".join(names)
	(
			_queue
	) = _queue.filter(
			func(
					item: Dictionary
			) -> bool: return not String(item["segment"]).begins_with("trickle_")
	)
	_apply_valve_effect(id, true)
	_save_checkpoint(StringName("m2_valve_%s" % id), "Checkpoints/CP_%s" % id)
	if shut_order.size() >= VALVES.size():
		_start_core()
	else:
		if id == &"high":
			GameState.notify(&"d54.m2.high_shut", "High valve shut: the steam across the floor stops, the lower route opens", {})
		else:
			GameState.notify(&"d54.m2.low_shut", "Low valve shut: the deck lowers, reach the gantry from the side", {})
		_set_phase(&"explore")


## World change of a shut valve. `animate` false = checkpoint snap (no sound, no tween).
func _apply_valve_effect(id: StringName, animate: bool) -> void:
	(get_node("../Pipes/%s/Flow" % ("High" if id == &"high" else "Low")) as Node3D).visible = true
	if id == &"high":
		_set_steam(false)
		if animate:
			_play_event("res://audio/sfx/world/door_close_02.wav", steam_wall.global_position)
	else:
		if animate:
			deck.call(&"move_to_open", deck_seconds)
			_play_event("res://audio/sfx/world/elevator_01.wav", deck.global_position)
		else:
			deck.call(&"snap_open")
			_set_link("DeckLink", true)


func _on_deck_finished() -> void:
	if bool(deck.call(&"is_open")):
		_set_link("DeckLink", true)


func _set_steam(on: bool) -> void:
	steam_on = on
	for child in steam_wall.get_children():
		if child is CPUParticles3D:
			(child as CPUParticles3D).emitting = on
		elif child is Light3D:
			(child as Light3D).visible = on
	for i in 3:
		_set_link("SteamLink_%d" % i, not on)


func _set_link(link_name: String, on: bool) -> void:
	var link := get_node_or_null("../NavLinks/" + link_name) as NavigationLink3D
	if link != null:
		link.enabled = on


func _start_core() -> void:
	core_state = &"cooling"
	_core_t = 0.0
	core_plume.restart()
	core_plume.emitting = true
	for mesh in core_glow.find_children("*", "MeshInstance3D", true, false):
		(mesh as MeshInstance3D).material_override = load(COLD_CORE)
	_play_event("res://audio/sfx/world/door_close_01.wav", core_glow.global_position)
	GameState.notify(&"d54.m2.core", "Both coolant lines reach the core! The service door is opening", {})
	_fire(&"core_wave", func() -> void: _wave(&"ground", { &"xeno": 3 }, [3, 4, 0]))
	_set_phase(&"core")


## Core lights from molten orange to the cold blue-white (t 0..1).
func _update_core_colour(t: float) -> void:
	for light_name in ["CoreGlow", "CoreHigh", "CoreNorth"]:
		var light := get_node_or_null("../Lights/" + light_name) as OmniLight3D
		if light != null:
			light.light_color = Color(1.0, 0.4, 0.1).lerp(cold_light_color, t)


func _on_door_finished() -> void:
	if bool(core_door.call(&"is_open")) and core_state == &"cooling":
		core_state = &"open"
		exit_zone.call(&"set_state", &"open")
		GameState.notify(&"d54.m2.door", "Service door open: enter the core", {})
		_set_phase(&"exit")


func _on_exit_reached() -> void:
	if core_state != &"open":
		return
	core_state = &"won"
	_set_phase(&"done")
	stats["time"] = _clock
	completed.emit(stats.duplicate())


func _play_event(path: String, at: Vector3) -> void:
	if not ResourceLoader.exists(path):
		return
	event_sound.stream = load(path)
	event_sound.global_position = at
	event_sound.play()


# ---------- Spawning ----------

## Opening population (feeding xenos below the entry and north of the steam, two spitters on the
## gallery), queued 0.15 s apart so no frame draws several new monster scenes at once.
func _spawn_start() -> void:
	var south := _points(&"south")
	var ground := _points(&"ground")
	var gallery := _points(&"gallery")
	var plan: Array = []
	for i in 3:
		plan.append([south[i % south.size()], &"xeno", 8.0])
	for i in 4:
		plan.append([ground[i % ground.size()], &"xeno", 9.0])
	for i in 2:
		plan.append([gallery[i], &"spitter", 0.0])
	for i in plan.size():
		_queue.append(
				{
					"at": _clock + 0.15 * float(i + 1),
					"pos": plan[i][0],
					"kind": plan[i][1],
					"segment": &"start",
					"wake": plan[i][2],
				}
		)


func _points(room: StringName) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for node in level.call(&"members", &"d54m2_spawn"):
		if node.get_meta(&"room", &"") == room:
			out.append((node as Node3D).global_position)
	return out


## A cued wave: the cue light and sound go off at the first point, enemies step in `cue_lead` later.
func _wave(
		room: StringName,
		wave: Dictionary,
		point_ids: Array,
		segment: StringName = &""
) -> void:
	var points := _points(room)
	if points.is_empty():
		return
	var first: Vector3 = points[int(point_ids[0]) % points.size()]
	_cue(first)
	var i := 0
	for kind in wave:
		for n in int(wave[kind]):
			var at: Vector3 = points[int(point_ids[i % point_ids.size()]) % points.size()]
			var spawn_segment := room if segment == &"" else segment
			_queue_spawn(at, kind, spawn_segment, cue_lead + spawn_stagger * float(i))
			i += 1


func _cue(at: Vector3) -> void:
	cue_light.global_position = at + Vector3(0, 2.6, 0)
	cue_light.visible = true
	cue_light.light_energy = 3.0
	var tween := create_tween()
	tween.tween_property(cue_light, "light_energy", 0.0, cue_lead + 0.6)
	tween.tween_callback(func() -> void: cue_light.visible = false)
	cue_sound.global_position = at + Vector3(0, 1.5, 0)
	cue_sound.play()


func _queue_spawn(pos: Vector3, kind: StringName, segment: StringName, delay: float) -> void:
	_queue.append({ "at": _clock + delay, "pos": pos, "kind": kind, "segment": segment })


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
				+ Vector3(_rng.randf_range(-0.8, 0.8), 0.0, _rng.randf_range(-0.8, 0.8))
		)
		if item["segment"] == &"start":
			var idle := _spawn_enemy(pos, item["kind"], &"start", false)
			if float(item.get("wake", 0.0)) > 0.0 and idle.has_method(&"setup_feeding"):
				idle.call(&"setup_feeding", float(item["wake"]))
			# One new monster per frame for the opening population.
			break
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


func _spawn_enemy(
		pos: Vector3,
		kind: StringName,
		segment: StringName,
		aggro: bool = true
) -> Node3D:
	var enemy := _scene_for(kind).instantiate() as Node3D
	enemy.name = "%s_%d" % [String(kind).capitalize(), _rng.randi() % 100000]
	enemy.set_meta(&"segment", segment)
	enemy.set_meta(&"kind", kind)
	if String(segment).begins_with("second_guard_"):
		enemy.set_meta(&"d54_m2_second_guard", true)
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
	_checkpoint = {
		"id": id,
		"transform": spot.global_transform,
		"fired": fired.duplicate(),
		"low_first_deck_seen": _low_first_deck_seen,
	}
	checkpoint_reached.emit(id)
	GameState.notify(&"d54.m2.checkpoint", "Checkpoint saved", {})


func has_checkpoint() -> bool:
	return not _checkpoint.is_empty()


## Back to the last checkpoint (see the header). Valve states and their world effects are kept.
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
	fired = (_checkpoint["fired"] as Dictionary).duplicate()
	_low_first_deck_seen = bool(_checkpoint.get("low_first_deck_seen", false))
	for id in shut_order:
		_apply_valve_effect(id, false)
	if core_state == &"cooling" and bool(core_door.call(&"is_moving")):
		core_door.call(&"snap_open")
		_on_door_finished()
	if core_state != &"hot":
		# The core rush came after the last checkpoint: it comes back once.
		_fire(&"core_wave", func() -> void: _wave(&"ground", { &"xeno": 3 }, [3, 4, 0]))
	_set_phase(&"explore" if core_state == &"hot" else phase)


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
