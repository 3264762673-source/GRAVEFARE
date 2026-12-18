extends SceneTree
## D54-M2 "炉心截流" check (docs/execution/D54-M2.md). Rendered (no --headless), 1280x720.
##   fixture: engine-cli check run --project <wt> --script <wt>/tests/d54/m2_check.gd --label D54-M2
##            --resolution 1280x720 --timeout 600 -- mode=fixture
##     Enters D54Foundry.tscn through the real GameRoot (start_level) and checks: contract, load
##     stager, lights in view <= 32 and cold first frame, objective chain (id / HUD text / target node
##     / world marker), steam wall blocks, valve turn + guards, HIGH shut -> steam off (+ links),
##     LOW shut -> maintenance deck down (mover pose), both -> coolant flows + cold core + door open
##     -> exit = completed (stats keys); repeated E has no effect; death + restore_checkpoint keeps
##     valves / deck / steam, removes enemies, does not repeat fired waves; a valve turning at
##     death is reset; second entry with the other order. Screenshots: entry, steam, deck, core.
##     Fixtures: teleports, invulnerable marine, enemies killed through CombatRules.resolve.
##   pilot:   ... --label D54-M2-pilot-<order> -- mode=pilot order=high_low|low_high
##     Real input only (writes player.intent: move / look / fire / melee / reload / block / dodge /
##     interact; no teleports, no health edits, no completion calls). The pilot chooses the first
##     valve; afterwards it follows the objective target. Deaths: the real 从检查点继续 button
##     (max 3). Samples the position every 0.5 s with the route-zone label, splits the run into
##     legs (to the first valve / to the second valve / to the exit) and writes
##     docs/execution/D54-M2/pilot_<order>.json; when the other order's file exists, asserts the
##     second legs crossed different zone sets.
## Prints D54_M2_RESULT mode=<mode> checks=C failures=F.

const Util = preload("res://tests/doom/check_util.gd")
const TuningReader := preload("res://game/v2/v2_tuning.gd")
const SCENE := "res://game/d54/m2_foundry/D54Foundry.tscn"
const EVIDENCE := "res://docs/execution/D54-M2-PACE"
const TUNE_VALVE_SECONDS: StringName = &"v2.d54.m2.valve_seconds"
const TUNE_VALVE_TRICKLE: StringName = &"v2.d54.m2.valve_trickle"
const STAT_KEYS: Array[String] = [
	"mission_id",
	"time",
	"kills",
	"melee_kills",
	"damage_taken",
	"armor_gained",
	"peak_alive",
	"seed",
]
const STAND: Dictionary = { &"high": Vector3(27.0, 5.0, 11.6), &"low": Vector3(4.5, 0.0, 3.4) }
const REACTION_S := 0.25
const AIM_ERR_DEG := 1.5
const TURN_DEG_S := 540.0
const DEFENCE_P := 0.75
const FIRE_RANGE := 40.0
const MELEE_RANGE := 2.4
const MAX_DEATHS := 3

var u: Util
var game: Node
var menus: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var objective: Node
var hud: Control
var mode: String = "fixture"

# Pilot state.
var rng := RandomNumberGenerator.new()
var order: Array[StringName] = []
var _game_t: float = 0.0
var _target: Node3D
var _target_seen_at: float = 0.0
var _aim_offset: Vector2 = Vector2.ZERO
var _path: PackedVector3Array = PackedVector3Array()
var _path_i: int = 0
var _path_goal: Vector3 = Vector3.INF
var _path_age: float = 0.0
var _interact_cd: float = 0.0
var _stuck_t: float = 0.0
var _stuck_pos: Vector3 = Vector3.ZERO
var _unstick_left: float = 0.0
var _unstick_dir: Vector2 = Vector2.ZERO
var _tele_seen: Dictionary = {}
var _tele_done: Dictionary = {}
var _sample_t: float = 0.0
var samples: Array = []
var deaths: Array = []
var peak_alive: int = 0
var pilot_guard_visible: bool = false
var pilot_guard_engaged: bool = false
var pilot_guard_first_seen: float = -1.0
var pilot_guard_first_engaged: float = -1.0
var pilot_guard_hits: int = 0
var pilot_guard_kills: int = 0
var pilot_shut_times: Array[float] = []
var pilot_valve_records: Array[Dictionary] = []
var pilot_active_valve: StringName = &""
var pilot_active_valve_started: float = 0.0
var pilot_active_valve_peak: float = 0.0
var pilot_empty_wait: float = 0.0
var pilot_empty_wait_max: float = 0.0


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return fallback


func _run() -> void:
	u = Util.new(self)
	mode = _arg("mode", "fixture")
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	hud = game.get_node("HudLayer/Hud")
	if mode == "pilot":
		await _pilot_run()
	elif mode == "tuning":
		await _tuning_run()
	else:
		await _fixture_run()
	u.finish("D54_M2_RESULT mode=%s" % mode)


# ================================================================ entry


func _enter(timed: bool) -> void:
	menus.call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var t0 := Time.get_ticks_usec()
	game.call(&"start_level", load(SCENE), false)
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var gaps: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 30:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	if timed:
		u.data["entry_call_ms"] = snappedf(call_ms, 0.1)
		u.data["entry_first_frame_ms"] = gaps[0]
		u.data["entry_max_gap_ms"] = gaps.max()
	level = game.get("level")
	mission = level.get_node("Mission")
	player = game.get("player")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")


# ================================================================ fixture


func _fixture_run() -> void:
	await _enter(true)
	player.set(&"invulnerable", true)
	u.check(
			String(level.get("level_id")) == "d54_foundry" and int(level.get("chapter")) == 4,
			"level_id d54_foundry, chapter 4"
	)
	u.check(bool(game.get("v2_mode")), "runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	u.check(
			float(u.data["entry_first_frame_ms"]) <= 500.0
			and float(u.data["entry_max_gap_ms"]) <= 500.0,
			"cold entry frames <= 500 ms (first %.0f, max %.0f)"
			% [float(u.data["entry_first_frame_ms"]), float(u.data["entry_max_gap_ms"])]
	)
	await u.frames(40)
	u.check(
			bool(level.get_node("LoadStager").call(&"is_done")),
			"load stager revealed every staged node"
	)
	# Entry view: lights in view and the entry screenshot (spawn, facing north).
	_face(Vector3(20.0, 3.0, 20.0))
	await u.frames(4)
	var lights := _lights_in_view(player.get("camera") as Camera3D)
	u.data["entry_lights"] = lights
	u.check(int(lights[0]) <= 32, "entry view lights %d <= 32 (of %d)" % [lights[0], lights[1]])
	u.data["shot_entry"] = await _save_evidence("entry")
	u.data["entry_screen"] = await _annotate_entry()
	_kill_all()

	# Objective 1: either valve.
	_check_step(&"d54_m2_valves", mission.call(&"nearest_open_valve"))
	u.check(
			bool(mission.get("steam_on"))
			and not bool(mission.get_node("../Machines/MaintDeck").call(&"is_open")),
			"start: steam on, deck folded"
	)
	u.check(
			_path_len(Vector3(20, 0, 34), Vector3(5, 0, 9)) > 45.0,
			"before the high valve the ground route to the pump house goes round (%.1f m)"
			% _path_len(Vector3(20, 0, 34), Vector3(5, 0, 9))
	)
	u.check(
			_path_len(Vector3(5, 0, 9), STAND[&"high"]) > 70.0,
			"before the low valve the pump house -> high valve route is the long way (%.1f m)"
			% _path_len(Vector3(5, 0, 9), STAND[&"high"])
	)
	# Steam wall shoves the marine back.
	await _teleport(Vector3(16.0, 0.0, 30.2), Vector3(16.0, 1.5, 10.0))
	for i in 50:
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	u.check(
			player.global_position.z > 25.5,
			"steam wall stops a marine walking north (z %.1f)" % player.global_position.z
	)
	_face(Vector3(16.0, 2.0, 10.0))
	await _teleport(Vector3(16.0, 0.0, 36.0), Vector3(16.0, 2.0, 10.0))
	u.data["shot_steam_on"] = await _save_evidence("steam_on")

	await _teleport(Vector3(18.0, 0.0, 24.0), Vector3(18.0, 3.0, 10.0))
	u.data["shot_core_before"] = await _save_evidence("core_before")
	# HIGH valve first.
	await _do_valve(&"high")
	var fired_cp := (mission.get("fired") as Dictionary).keys()
	u.check(not bool(mission.get("steam_on")), "high valve shut -> steam wall off")
	var plume := level.get_node("Machines/SteamWall/Plume_0") as CPUParticles3D
	u.check(
			not plume.emitting
			and (level.get_node("NavLinks/SteamLink_0") as NavigationLink3D).enabled,
			"steam plumes stop, links across the strip on"
	)
	u.check(mission.get("checkpoint_id") == &"m2_valve_high", "checkpoint after the high valve")
	_check_step(&"d54_m2_second", mission.get("valves")[&"low"])
	await u.frames(5)
	u.check(
			_path_len(Vector3(20, 0, 34), Vector3(5, 0, 9)) < 40.0,
			"after the high valve the ground pass is the short route (%.1f m)"
			% _path_len(Vector3(20, 0, 34), Vector3(5, 0, 9))
	)
	await _teleport(Vector3(16.0, 0.0, 36.0), Vector3(16.0, 2.0, 10.0))
	u.data["shot_steam_off"] = await _save_evidence("steam_off")
	await _teleport(Vector3(16.0, 0.0, 30.2), Vector3(16.0, 1.5, 10.0))
	for i in 50:
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	u.check(
			player.global_position.z < 25.0,
			"after the high valve the marine walks across the strip (z %.1f)"
			% player.global_position.z
	)
	# Repeated E on the shut valve: nothing happens.
	var high: Node = mission.get("valves")[&"high"]
	var before_fired := (mission.get("fired") as Dictionary).size()
	u.check(
			not bool(high.call(&"interact", player))
			and String(high.call(&"interact_prompt")).is_empty(),
			"shut valve: E again does nothing, no prompt"
	)
	u.check(
			(mission.get("fired") as Dictionary).size() == before_fired
			and mission.get("shut_order").size() == 1,
			"repeat E: no new wave, order unchanged"
	)
	# Death + checkpoint restore.
	await u.frames(30)
	var fired_after: Array = (
			mission.get("fired") as Dictionary
	).keys().filter(func(k: Variant) -> bool: return not fired_cp.has(k))
	await _die_and_continue()
	await u.frames(5)
	u.check(
			player.global_position.distance_to(
					(level.get_node("Checkpoints/CP_high") as Node3D).global_position
			)
			< 1.0,
			"restore puts the marine at the high valve checkpoint"
	)
	u.check(
			int(mission.call(&"alive_count")) == 0 and int(mission.call(&"pending_spawns")) == 0,
			"restore: no live or queued enemies"
	)
	u.check(
			not bool(mission.get("steam_on")) and mission.get("shut_order").size() == 1,
			"restore keeps the shut valve and the steam off"
	)
	var refired := 0
	for key in fired_cp:
		if not (mission.get("fired") as Dictionary).has(key):
			refired += 1
	u.check(
			refired == 0,
			"restore: waves fired before the checkpoint stay fired (%s)" % str(fired_cp)
	)
	var rearmed := fired_after.filter(
			func(k: Variant) -> bool: return not (mission.get("fired") as Dictionary).has(k)
	)
	u.check(
			rearmed.size() == fired_after.size(),
			"restore: waves fired after the checkpoint are re-armed (%s)" % str(fired_after)
	)
	await u.frames(60)
	u.check(
			int(mission.call(&"alive_count")) == 0,
			"restore: nothing respawns at the checkpoint (%d alive)"
			% int(mission.call(&"alive_count"))
	)

	# LOW valve second; a death mid-turn resets it.
	(
			await _interact(
					STAND[&"low"],
					(mission.get("valves")[&"low"] as Node3D).global_position + Vector3(0, 1.0, 0)
			)
	)
	await u.frames(60)
	u.check(mission.get("active_valve") == &"low", "low valve engaged")
	await _die_and_continue()
	var low: Node = mission.get("valves")[&"low"]
	u.check(
			mission.get("active_valve") == &""
			and not bool(low.get("started"))
			and float(low.get("progress")) == 0.0,
			"death mid-turn resets the turning valve"
	)
	_kill_all()
	var deck := level.get_node("Machines/MaintDeck") as Node3D
	await _do_valve(&"low")
	await _teleport(Vector3(16.0, 0.0, 26.0), Vector3(28.0, 3.0, 22.0))
	u.data["shot_deck_moving"] = await _save_evidence("deck_moving")
	await u.frames(220)
	u.check(
			bool(deck.call(&"is_open")) and absf(deck.rotation_degrees.z - 28.44) < 1.0,
			"low valve -> maintenance deck down (rot %.1f)" % deck.rotation_degrees.z
	)
	u.check(mission.get("checkpoint_id") == &"m2_valve_low", "checkpoint after the low valve")
	# Core: coolant flows, colour, plume, door, exit.
	var core_flow := level.get_node("Pipes/High/Flow") as Node3D
	u.check(
			core_flow.visible and (level.get_node("Pipes/Low/Flow") as Node3D).visible,
			"both coolant flow sleeves visible"
	)
	var slit := level.get_node("Machines/CoreGlow/Slit_1_0") as MeshInstance3D
	u.check(
			slit.material_override.resource_path.ends_with("m2_core_cold.tres"),
			"core turned to the cold material"
	)
	u.check((level.get_node("Machines/CorePlume") as CPUParticles3D).emitting, "core steam plume")
	await u.frames(150)
	var door := level.get_node("Machines/CoreDoor") as Node3D
	u.check(
			bool(door.call(&"is_open")) and door.position.y > 4.5,
			"central maintenance door open (y %.1f)" % door.position.y
	)
	_check_step(&"d54_m2_exit", level.get_node("Machines/Exit"))
	_kill_all()
	await _teleport(Vector3(18.0, 0.0, 24.0), Vector3(18.0, 3.0, 10.0))
	u.data["shot_core_after"] = await _save_evidence("core_after")
	var done := [false]
	var got: Array = [{}]
	mission.connect(
			&"completed",
			func(s: Dictionary) -> void:
				done[0] = true
				got[0] = s,
	)
	await _walk_to(Vector3(18.0, 0.0, 14.0), 0.8)
	for i in 30:
		if done[0]:
			break
		await u.frames(2)
	u.check(done[0], "walking into the core exit completes the mission")
	var stats: Dictionary = got[0]
	var missing: Array = STAT_KEYS.filter(func(k: String) -> bool: return not stats.has(k))
	u.check(
			missing.is_empty() and String(stats.get("valve_order", "")) == "high,low",
			"stats keys + valve order (%s / %s)" % [str(missing), str(stats.get("valve_order"))]
	)
	u.data["stats_fixture"] = stats

	# Second entry: LOW first -> deck, steam stays on.
	await _enter(false)
	player.set(&"invulnerable", true)
	await u.frames(30)
	_kill_all()
	deck = level.get_node("Machines/MaintDeck") as Node3D
	await _teleport(Vector3(16.0, 0.0, 26.0), Vector3(30.0, 8.0, 22.0))
	u.data["shot_deck_folded"] = await _save_evidence("deck_folded")
	await _do_valve(&"low")
	await u.frames(200)
	u.check(
			bool(deck.call(&"is_open")) and bool(mission.get("steam_on")),
			"low first: deck down, steam still on"
	)
	u.check((level.get_node("NavLinks/DeckLink") as NavigationLink3D).enabled, "deck nav link on")
	u.check(
			_path_len(Vector3(5, 0, 9), STAND[&"high"]) < 60.0,
			"after the low valve the deck is the short way to the high valve (%.1f m)"
			% _path_len(Vector3(5, 0, 9), STAND[&"high"])
	)
	var low_first_route_target := mission.call(&"second_route_target") as Node3D
	u.check(
			low_first_route_target != mission.get("valves")[&"high"],
			"low first: objective stages the opened deck before the high valve"
	)
	_check_step(&"d54_m2_second", low_first_route_target)
	await _teleport(Vector3(16.0, 0.0, 26.0), Vector3(30.0, 3.0, 22.0))
	u.data["shot_deck_down"] = await _save_evidence("deck_down")
	# Walk up the deck for real (rider + slope).
	await _teleport(Vector3(21.0, 0.0, 22.0), Vector3(36.0, 6.0, 22.0))
	await _walk_to(Vector3(34.5, 5.0, 22.0), 0.6)
	u.check(
			player.global_position.y > 4.6,
			"the marine walks up the maintenance deck onto the gallery (y %.2f)"
			% player.global_position.y
	)
	u.check(
			bool(mission.call(&"second_route_reached"))
			and mission.call(&"second_route_target") == mission.get("valves")[&"high"],
			"low first: deck traversal unlocks the high valve objective"
	)
	_check_step(&"d54_m2_second", mission.get("valves")[&"high"])
	await _die_and_continue()
	u.check(
			bool(deck.call(&"is_open"))
			and player.global_position.distance_to(
					(level.get_node("Checkpoints/CP_low") as Node3D).global_position
			)
			< 1.0,
			"restore after the low valve: deck stays down, marine at CP_low"
	)
	u.data["peak_alive_fixture"] = int((mission.get("stats") as Dictionary).get("peak_alive", 0))


func _do_valve(id: StringName) -> void:
	var valve: Node3D = mission.get("valves")[id]
	var target: Node = await _interact(STAND[id], valve.global_position + Vector3(0, 1.0, 0))
	u.check(
			target == valve and mission.get("active_valve") == id,
			"%s valve engaged with E (target %s)" % [id, str(target)]
	)
	_check_step(&"d54_m2_valve", valve)
	var guard := 0
	var saw_guards := false
	while mission.get("active_valve") == id and guard < 900:
		await u.frames(1)
		guard += 1
		for e in level.get_node("Encounters").get_children():
			var seg := String(e.get_meta(&"segment", &""))
			if (
					seg in ["high", "pump", "trickle_%s" % id]
					or seg.begins_with("second_guard_")
			):
				saw_guards = true
		if guard % 30 == 0:
			_kill_all()
	u.check(saw_guards, "%s valve guards spawned" % id)
	u.check(bool(valve.get("opened")), "%s valve shut after the turn" % id)
	_kill_all()


# ================================================================ pilot


func _pilot_run() -> void:
	var order_arg := _arg("order", "high_low")
	if order_arg == "high_low":
		order = [&"high", &"low"]
	else:
		order = [&"low", &"high"]
	rng.seed = int(_arg("seed", "5402"))
	pilot_guard_visible = false
	pilot_guard_engaged = false
	pilot_guard_first_seen = -1.0
	pilot_guard_first_engaged = -1.0
	pilot_guard_hits = 0
	pilot_guard_kills = 0
	pilot_shut_times.clear()
	pilot_valve_records.clear()
	pilot_active_valve = &""
	pilot_empty_wait = 0.0
	pilot_empty_wait_max = 0.0
	var combat_events: Node = root.get_node("CombatEvents")
	combat_events.hit_landed.connect(_on_pilot_hit_landed)
	combat_events.enemy_killed.connect(_on_pilot_enemy_killed)
	await _enter(true)
	var done := [false]
	mission.connect(&"completed", func(_s: Dictionary) -> void: done[0] = true)
	var leg_of_sample := 0
	var legs: Array = [[], [], []]
	var wall0 := Time.get_ticks_msec()
	while true:
		await physics_frame
		var dt := 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		if done[0]:
			break
		if not bool(player.get("alive")) or bool(menus.call(&"v2_end_visible")):
			if not await _on_death():
				break
			continue
		if _game_t > 540.0 or float(Time.get_ticks_msec() - wall0) / 1000.0 > 560.0:
			u.data["stopped"] = "time cap (game %.0f s)" % _game_t
			break
		peak_alive = maxi(peak_alive, int(mission.call(&"alive_count")))
		leg_of_sample = mini(2, (mission.get("shut_order") as Array).size())
		_sample_t += dt
		if _sample_t >= 0.5:
			_sample_t = 0.0
			var zone: StringName = mission.call(&"zone_of", player.global_position)
			var row := [
				snappedf(_game_t, 0.1),
				player.global_position.snappedf(0.1),
				String(zone),
				leg_of_sample,
			]
			samples.append(row)
			(legs[leg_of_sample] as Array).append(String(zone))
		_pilot(dt)
		_track_pilot_metrics(dt)
	intent.set(&"move", Vector2.ZERO)
	var stats: Dictionary = mission.get("stats")
	var stage_durations := {}
	if pilot_shut_times.size() >= 2:
		stage_durations = {
			"first_valve_leg": snappedf(pilot_shut_times[0], 0.1),
			"second_valve_leg": snappedf(pilot_shut_times[1] - pilot_shut_times[0], 0.1),
			"exit_leg": snappedf(_game_t - pilot_shut_times[1], 0.1),
		}
	var second_turn_start := INF
	for turn in pilot_valve_records:
		if String(turn.get("valve", "")) == String(order[1]):
			second_turn_start = float(turn.get("start_t", INF))
	u.check(done[0], "pilot %s completed the mission with real input" % order_arg)
	u.check(
			String(stats.get("valve_order", "")) == "%s,%s" % [order[0], order[1]],
			"valve order %s (got %s)" % [order_arg, str(stats.get("valve_order"))]
	)
	u.check(peak_alive <= 22, "peak alive %d <= 22" % peak_alive)
	var sets: Array = []
	for leg in legs:
		var seen: Array = []
		for z in leg:
			if z != "" and not seen.has(z):
				seen.append(z)
		sets.append(seen)
	var expect := "low_pass" if order[0] == &"high" else "deck"
	u.check(
			(sets[1] as Array).has(expect),
			"second leg (%s) crossed the %s zone (%s)" % [order_arg, expect, str(sets[1])]
	)
	u.check(
			pilot_guard_visible
			and pilot_guard_first_seen >= 0.0
			and pilot_guard_first_seen < second_turn_start,
			"second-valve guard was visible before the second turn (t %.1f / %.1f)"
			% [pilot_guard_first_seen, second_turn_start]
	)
	u.check(
			pilot_guard_engaged and pilot_guard_hits > 0,
			"pilot engaged and hit a second-valve guard (%d hits)" % pilot_guard_hits
	)
	u.check(
			pilot_empty_wait_max <= 3.0,
			"no prolonged stationary wait for queued enemies in an empty second-leg zone (%.1f s)"
			% pilot_empty_wait_max
	)
	u.check(
			stage_durations.size() == 3
			and pilot_valve_records.size() == 2
			and int(stats.get("kills", 0)) >= 0,
			"both valve turns and all three route-leg durations were recorded"
	)
	var result := {
		"order": order_arg,
		"completed": done[0],
		"game_time": snappedf(_game_t, 0.1),
		"deaths": deaths,
		"peak_alive": peak_alive,
		"stats": stats,
		"leg_zones": sets,
		"stage_durations": stage_durations,
		"valve_turns": pilot_valve_records,
		"second_guard": {
			"visible": pilot_guard_visible,
			"first_seen_t": snappedf(pilot_guard_first_seen, 0.1),
			"engaged": pilot_guard_engaged,
			"first_engaged_t": snappedf(pilot_guard_first_engaged, 0.1),
			"hits": pilot_guard_hits,
			"kills": pilot_guard_kills,
		},
		"empty_wait_max_s": snappedf(pilot_empty_wait_max, 0.1),
		"samples": samples,
	}
	u.data["pilot"] = result.duplicate()
	u.data["pilot"].erase("samples")
	u.data["samples_count"] = samples.size()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
	var f := FileAccess.open(
			ProjectSettings.globalize_path(EVIDENCE.path_join("pilot_%s.json" % order_arg)),
			FileAccess.WRITE
	)
	f.store_string(JSON.stringify(result, " "))
	f.close()
	u.data["shot_pilot_end"] = await u.screenshot("pilot_%s_end" % order_arg)
	var other := "low_high" if order_arg == "high_low" else "high_low"
	var other_path := ProjectSettings.globalize_path(EVIDENCE.path_join("pilot_%s.json" % other))
	if FileAccess.file_exists(other_path):
		var o: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(other_path))
		var o_leg2: Array = (o.get("leg_zones", [[], [], []]) as Array)[1]
		var mine: Array = sets[1]
		var differ := false
		for z in mine:
			if not o_leg2.has(z):
				differ = true
		for z in o_leg2:
			if not mine.has(z):
				differ = true
		u.data["leg2_compare"] = { order_arg: mine, other: o_leg2 }
		u.check(
				differ and bool(o.get("completed", false)),
				"second legs of the two orders cross different zones (%s vs %s)"
				% [str(mine), str(o_leg2)]
		)


func _track_pilot_metrics(dt: float) -> void:
	var shut_order: Array = mission.get("shut_order")
	while pilot_shut_times.size() < shut_order.size():
		pilot_shut_times.append(_game_t)

	var active := StringName(mission.get("active_valve"))
	if active != &"":
		var valve: Node = mission.get("valves")[active]
		if pilot_active_valve != active:
			pilot_active_valve = active
			pilot_active_valve_started = _game_t
			pilot_active_valve_peak = float(valve.get("progress"))
		pilot_active_valve_peak = maxf(pilot_active_valve_peak, float(valve.get("progress")))
	elif pilot_active_valve != &"":
		pilot_valve_records.append(
				{
					"valve": String(pilot_active_valve),
					"start_t": snappedf(pilot_active_valve_started, 0.1),
					"end_t": snappedf(_game_t, 0.1),
					"duration_s": snappedf(_game_t - pilot_active_valve_started, 0.1),
					"max_progress": snappedf(pilot_active_valve_peak, 0.01),
					"shut": shut_order.has(pilot_active_valve),
				}
		)
		pilot_active_valve = &""

	if (
			mission.call(&"current_step") == &"d54_m2_second"
			and active == &""
			and intent.move.length() < 0.1
			and int(mission.call(&"pending_spawns")) > 0
	):
		var nearby := false
		for enemy in _alive_enemies():
			if enemy.global_position.distance_to(player.global_position) <= 18.0:
				nearby = true
				break
		if not nearby:
			pilot_empty_wait += dt
			pilot_empty_wait_max = maxf(pilot_empty_wait_max, pilot_empty_wait)
			return
	pilot_empty_wait = 0.0

	var cam := player.get("camera") as Camera3D
	for enemy in _alive_enemies():
		if not bool(enemy.get_meta(&"d54_m2_second_guard", false)):
			continue
		var aim: Vector3 = enemy.call(&"aim_point")
		var screen := cam.unproject_position(aim)
		if (
				not cam.is_position_behind(aim)
				and cam.get_viewport().get_visible_rect().has_point(screen)
		):
			pilot_guard_visible = true
			if pilot_guard_first_seen < 0.0:
				pilot_guard_first_seen = _game_t
			break
	if _target == null or not is_instance_valid(_target):
		return
	if not bool(_target.get_meta(&"d54_m2_second_guard", false)):
		return
	if bool(intent.get("fire")) or bool(intent.get("melee")):
		pilot_guard_engaged = true
		if pilot_guard_first_engaged < 0.0:
			pilot_guard_first_engaged = _game_t


func _on_pilot_hit_landed(info: Object) -> void:
	var target: Node3D = info.get("target") as Node3D
	if (
			target != null
			and is_instance_valid(target)
			and bool(target.get_meta(&"d54_m2_second_guard", false))
	):
		pilot_guard_hits += 1


func _on_pilot_enemy_killed(enemy: Node3D, _info: Object) -> void:
	if enemy != null and bool(enemy.get_meta(&"d54_m2_second_guard", false)):
		pilot_guard_kills += 1


func _tuning_run() -> void:
	var tuning: Node = root.get_node_or_null(^"/root/GameTuning")
	u.check(tuning != null, "GameTuning autoload present")
	if tuning == null:
		return

	# Inject only into this check process: the shared gameplay table remains untouched.
	TuningReader._load()
	var declared: Dictionary = TuningReader._keys
	var fields: Dictionary = tuning.get("_fields")
	var tokens: Dictionary = tuning.get("_tokens")
	var states: Dictionary = tuning.get("_states")
	for key in [TUNE_VALVE_SECONDS, TUNE_VALVE_TRICKLE]:
		declared[key] = "number"
		fields[key] = { "type": "number", "value": 5.0 if key == TUNE_VALVE_SECONDS else 3.0, "apply": "next_use" }
		tokens[key] = 1
		states[key] = "pending"

	# Raise valve_seconds only. The active turn must keep its captured value after restoring
	# the backing tuning value; the next interaction must use the restored default.
	await _tuning_enter()
	_set_test_tuning(TUNE_VALVE_SECONDS, 10.0)
	_set_test_tuning(TUNE_VALVE_TRICKLE, 3.0)
	var high: Node3D = mission.get("valves")[&"high"]
	await _interact(STAND[&"high"], high.global_position + Vector3(0, 1.0, 0))
	intent.set(&"interact", false)
	var active_seconds := float(mission.get("_active_valve_seconds"))
	var active_trickle := float(mission.get("_active_valve_trickle"))
	var valve_progress: float = float(high.get("progress"))
	await u.frames(30)
	_set_test_tuning(TUNE_VALVE_SECONDS, 5.0)
	await u.frames(30)
	var raised_progress := float(high.get("progress")) - valve_progress
	u.check(is_equal_approx(active_seconds, 10.0), "raised valve_seconds captured for next use")
	u.check(is_equal_approx(active_trickle, 3.0), "valve_seconds adjustment leaves trickle unchanged")
	u.check(
			absf(raised_progress - 0.1) <= 0.04,
			"10 s valve turn advances about 10%% per second (%.3f)" % raised_progress
	)
	u.check(
			is_equal_approx(float(mission.get("_active_valve_seconds")), 10.0),
			"restoring valve_seconds mid-turn does not alter the active turn"
	)

	await _tuning_enter()
	_set_test_tuning(TUNE_VALVE_SECONDS, 5.0)
	_set_test_tuning(TUNE_VALVE_TRICKLE, 3.0)
	var low: Node3D = mission.get("valves")[&"low"]
	await _interact(STAND[&"low"], low.global_position + Vector3(0, 1.0, 0))
	intent.set(&"interact", false)
	var restored_progress: float = float(low.get("progress"))
	await u.frames(60)
	restored_progress = float(low.get("progress")) - restored_progress
	u.check(
			is_equal_approx(float(mission.get("_active_valve_seconds")), 5.0)
			and absf(restored_progress - 0.2) <= 0.05,
			"restored 5 s valve turn advances about 20%% per second (%.3f)" % restored_progress
	)
	u.check(
			is_equal_approx(float(mission.get("_active_valve_trickle")), 3.0),
			"restoring valve_seconds leaves valve_trickle at its default"
	)

	# Raise valve_trickle only, leave the valve turn at its default, and observe actual spawns.
	await _tuning_enter()
	_set_test_tuning(TUNE_VALVE_SECONDS, 5.0)
	_set_test_tuning(TUNE_VALVE_TRICKLE, 6.0)
	high = mission.get("valves")[&"high"]
	await _interact(STAND[&"high"], high.global_position + Vector3(0, 1.0, 0))
	intent.set(&"interact", false)
	await _teleport(Vector3(20.0, 0.0, 36.0), Vector3(20.0, 1.5, 12.0))
	await u.frames(205)
	u.check(
			is_equal_approx(float(mission.get("_active_valve_seconds")), 5.0),
			"valve_trickle adjustment leaves valve_seconds unchanged"
	)
	u.check(
			is_equal_approx(float(mission.get("_active_valve_trickle")), 6.0)
			and _trickle_enemy_count() == 0,
			"raised 6 s trickle produces no spawn before its interval"
	)
	_set_test_tuning(TUNE_VALVE_TRICKLE, 3.0)
	u.check(
			is_equal_approx(float(mission.get("_active_valve_trickle")), 6.0),
			"restoring valve_trickle mid-turn preserves the captured interval"
	)

	await _tuning_enter()
	_set_test_tuning(TUNE_VALVE_SECONDS, 5.0)
	_set_test_tuning(TUNE_VALVE_TRICKLE, 3.0)
	high = mission.get("valves")[&"high"]
	await _interact(STAND[&"high"], high.global_position + Vector3(0, 1.0, 0))
	intent.set(&"interact", false)
	await _teleport(Vector3(20.0, 0.0, 36.0), Vector3(20.0, 1.5, 12.0))
	await u.frames(190)
	u.check(
			is_equal_approx(float(mission.get("_active_valve_trickle")), 3.0)
			and _trickle_enemy_count() > 0,
			"restored 3 s trickle produces a real trickle enemy before 3.5 s"
	)
	u.data["tuning_test"] = {
		"method": "temporary in-memory GameTuning fields; no shared tuning files changed",
		"valve_seconds": { "raised": 10.0, "restored": 5.0, "effect": "turn progress per second" },
		"valve_trickle": { "raised": 6.0, "restored": 3.0, "effect": "real trickle spawn interval" },
	}


func _tuning_enter() -> void:
	await _enter(false)
	player.set(&"invulnerable", true)
	await u.frames(45)
	_kill_all()


func _set_test_tuning(key: StringName, value: float) -> void:
	var tuning: Node = root.get_node(^"/root/GameTuning")
	var fields: Dictionary = tuning.get("_fields")
	var field: Dictionary = fields[key]
	field["value"] = value
	fields[key] = field
	var tokens: Dictionary = tuning.get("_tokens")
	tokens[key] = int(tokens.get(key, 0)) + 1
	var states: Dictionary = tuning.get("_states")
	states[key] = "pending"


func _trickle_enemy_count() -> int:
	var count := 0
	for enemy in level.get_node("Encounters").get_children():
		if String(enemy.get_meta(&"segment", &"")).begins_with("trickle_"):
			count += 1
	return count


func _goal_node() -> Node3D:
	var step: StringName = mission.call(&"current_step")
	if step == &"d54_m2_valves":
		return mission.get("valves")[order[0]]
	var t: Node3D = objective.get("target") as Node3D
	return t if t != null and is_instance_valid(t) else null


func _pilot(dt: float) -> void:
	intent.move = Vector2.ZERO
	intent.fire = false
	intent.block = false
	intent.sprint = false
	_interact_cd = maxf(0.0, _interact_cd - dt)
	if bool(player.get("locked")):
		return
	var enemies := _alive_enemies()
	_defend(enemies)
	var exe: Node3D = player.call(&"find_execution_target")
	if exe != null:
		_aim_at(exe.global_position + Vector3(0, 1.0, 0), dt, false)
		intent.melee = true
		return
	var goal_node := _goal_node()
	var goal := goal_node.global_position if goal_node != null else Vector3.INF
	var step: StringName = mission.call(&"current_step")
	var holding := (
			step == &"d54_m2_valve"
			and goal != Vector3.INF
			and _flat(goal).distance_to(_flat(player.global_position)) < 2.6
			and absf(goal.y - player.global_position.y) < 1.5
	)
	var waiting := step == &"d54_m2_core"
	var threat := _nearest_visible(enemies)
	if threat != null:
		if threat != _target:
			_target = threat
			_target_seen_at = _game_t
			(
					_aim_offset
			) = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * deg_to_rad(AIM_ERR_DEG)
		var d := player.global_position.distance_to(threat.global_position)
		var on := _aim_at(threat.call(&"aim_point"), dt, true)
		if _game_t - _target_seen_at >= REACTION_S:
			if d <= MELEE_RANGE:
				intent.melee = true
			elif on and d <= FIRE_RANGE:
				intent.fire = true
		if goal != Vector3.INF and not holding and not waiting:
			_walk_to_goal(goal, dt, false)
	else:
		_target = null
		if goal != Vector3.INF and not holding and not waiting:
			_walk_to_goal(goal, dt, true)
		elif (holding or waiting) and not enemies.is_empty():
			# Turn toward the nearest live enemy (heard) without leaving the valve.
			var best: Node3D = enemies[0]
			for e in enemies:
				if (
						e.global_position.distance_to(player.global_position)
						< best.global_position.distance_to(player.global_position)
				):
					best = e
			_aim_at(best.call(&"aim_point"), dt, false)
	_weapons_upkeep()
	if goal_node != null and (step == &"d54_m2_valves" or step == &"d54_m2_second"):
		_maybe_interact(goal_node)
	_unstick(dt)


func _alive_enemies() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
			out.append(e as Node3D)
	return out


func _nearest_visible(enemies: Array[Node3D]) -> Node3D:
	var best: Node3D = null
	var best_d := FIRE_RANGE + 5.0
	var space := player.get_world_3d().direct_space_state
	var eye: Vector3 = player.call(&"eye_position")
	for e in enemies:
		var d := e.global_position.distance_to(player.global_position)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(
				eye,
				e.call(&"aim_point"),
				1,
				[player.get_rid()]
		)
		if not space.intersect_ray(q).is_empty():
			continue
		best = e
		best_d = d
	return best


func _aim_at(p: Vector3, dt: float, with_error: bool) -> bool:
	var eye: Vector3 = player.call(&"eye_position")
	var to := p - eye
	if to.length() < 0.05:
		return true
	var want_yaw := atan2(-to.x, -to.z) + (_aim_offset.x if with_error else 0.0)
	var want_pitch := (
			atan2(to.y, Vector2(to.x, to.z).length())
			+ (_aim_offset.y if with_error else 0.0)
	)
	var dy := wrapf(want_yaw - player.rotation.y, -PI, PI)
	var dp := want_pitch - float(player.get("pitch"))
	var step := deg_to_rad(TURN_DEG_S) * dt
	intent.look += Vector2(-clampf(dy, -step, step), -clampf(dp, -step, step))
	return absf(dy) < deg_to_rad(4.0) and absf(dp) < deg_to_rad(5.0)


func _nav_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var nav: RID = player.get_world_3d().navigation_map
	return NavigationServer3D.map_get_path(
			nav,
			NavigationServer3D.map_get_closest_point(nav, a),
			NavigationServer3D.map_get_closest_point(nav, b),
			true
	)


func _walk_to_goal(goal: Vector3, dt: float, face_path: bool) -> void:
	_path_age += dt
	if _path.is_empty() or _path_goal.distance_to(goal) > 1.5 or _path_age > 2.0:
		_path = _nav_path(player.global_position, goal)
		_path_i = 1
		_path_goal = goal
		_path_age = 0.0
	var next := goal
	while _path_i < _path.size():
		var wp := _path[_path_i]
		var reach := 0.9
		if _path_i + 1 < _path.size() and absf(_path[_path_i + 1].y - wp.y) > 0.3:
			reach = 0.5
		if (
				Vector2(wp.x - player.global_position.x, wp.z - player.global_position.z).length()
				>= reach
				or absf(wp.y - player.global_position.y) >= 1.2
		):
			break
		# Cut a corner only when the way to the following waypoint is clear at knee height (a player
		# walks round a rail end instead of into it).
		if (
				_path_i + 1 < _path.size()
				and not _clear(player.global_position, _path[_path_i + 1])
				and Vector2(
						wp.x - player.global_position.x,
						wp.z - player.global_position.z
				).length()
				>= 0.3
		):
			break
		_path_i += 1
	if _path_i < _path.size():
		next = _path[_path_i]
	var flat := Vector3(next.x - player.global_position.x, 0, next.z - player.global_position.z)
	if flat.length() < 0.4:
		return
	var local := Basis(Vector3.UP, player.rotation.y).inverse() * flat.normalized()
	intent.move = Vector2(local.x, -local.z).limit_length(1.0)
	if face_path:
		_aim_at(Vector3(next.x, player.call(&"eye_position").y, next.z), dt, false)
		intent.sprint = intent.move.y > 0.7


func _clear(a: Vector3, b: Vector3) -> bool:
	var space := player.get_world_3d().direct_space_state
	for h in [0.4, 1.0]:
		var q := PhysicsRayQueryParameters3D.create(
				a + Vector3(0, h, 0),
				b + Vector3(0, h, 0),
				1,
				[player.get_rid()]
		)
		if not space.intersect_ray(q).is_empty():
			return false
	return true


func _defend(enemies: Array[Node3D]) -> void:
	for e in enemies:
		var kind: StringName = e.get(&"_telegraph_kind")
		var id := e.get_instance_id()
		if kind == &"":
			_tele_seen.erase(id)
			_tele_done.erase(id)
			continue
		if e.global_position.distance_to(player.global_position) > 9.0:
			continue
		if not _tele_seen.has(id):
			_tele_seen[id] = _game_t
			_tele_done[id] = rng.randf() < DEFENCE_P
			continue
		if not bool(_tele_done[id]) or _game_t - float(_tele_seen[id]) < REACTION_S:
			continue
		if kind == &"parry":
			intent.block = true
		elif kind == &"unblockable":
			intent.dodge = true
			var away := player.global_position - e.global_position
			var local := (
					Basis(Vector3.UP, player.rotation.y).inverse()
					* Vector3(away.x, 0, away.z).normalized()
			)
			intent.move = Vector2(local.x, -local.z)
			_tele_done[id] = false


func _weapons_upkeep() -> void:
	var weapons: Node = player.get("weapons")
	var cur: Resource = weapons.get("current")
	if cur != null and int(cur.get("kind")) == 0:
		var mag: int = int((weapons.get("magazine") as Dictionary).get(cur.get("id"), 0))
		if mag == 0 and not bool(weapons.get("reloading")):
			intent.reload = true
	elif cur != null and _target == null:
		intent.weapon_slot = 2


func _maybe_interact(valve: Node3D) -> void:
	if _interact_cd > 0.0 or player.global_position.distance_to(valve.global_position) > 3.0:
		return
	_aim_at(valve.global_position + Vector3(0, 1.2, 0), 1.0 / 60.0, false)
	if player.call(&"interact_target") == valve:
		intent.interact = true
		_interact_cd = 0.8


func _unstick(dt: float) -> void:
	if _unstick_left > 0.0:
		_unstick_left -= dt
		intent.move = _unstick_dir
		return
	if intent.move.length() < 0.3:
		_stuck_t = 0.0
		_stuck_pos = player.global_position
		return
	_stuck_t += dt
	if _stuck_t > 1.5:
		if player.global_position.distance_to(_stuck_pos) < 0.6:
			_unstick_left = 0.8
			_unstick_dir = Vector2(rng.randf_range(-1, 1), -0.6).normalized()
			_path = PackedVector3Array()
		_stuck_t = 0.0
		_stuck_pos = player.global_position


func _on_death() -> bool:
	deaths.append(
			{
				"t": snappedf(_game_t, 0.1),
				"pos": str(player.global_position.snappedf(0.1)),
				"step": String(mission.call(&"current_step")),
			}
	)
	for i in 240:
		await process_frame
		if bool(menus.call(&"v2_end_visible")):
			break
	await u.frames(30)
	if deaths.size() >= MAX_DEATHS:
		u.data["stopped"] = "%d deaths" % deaths.size()
		return false
	var btn: Button = menus.call(&"v2_end_button", &"checkpoint")
	if btn == null or not btn.is_visible_in_tree():
		btn = menus.call(&"v2_end_button", &"retry")
	if btn == null or not btn.is_visible_in_tree():
		return false
	deaths[-1]["resume"] = String(btn.name)
	var at: Vector2 = root.get_final_transform() * btn.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await u.frames(2)
	for i in 600:
		await process_frame
		player = game.get("player")
		if player != null and bool(player.get("alive")) and not bool(menus.call(&"v2_end_visible")):
			break
	await u.frames(30)
	level = game.get("level")
	player = game.get("player")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	_path = PackedVector3Array()
	_target = null
	return true


# ================================================================ helpers


func _check_step(id: StringName, target: Node3D) -> void:
	objective.call(&"_refresh_mission")
	var info: Dictionary = mission.call(&"objective_info")
	u.check(
			info.get("id") == id and objective.get("step_id") == id,
			"%s is the current objective (mission %s / state %s)"
			% [id, str(info.get("id")), str(objective.get("step_id"))]
	)
	u.check(
			not String(objective.get("text")).is_empty()
			and String(objective.get("text")) == String(info.get("text")),
			"%s objective text on the HUD (%s)" % [id, String(objective.get("text"))]
	)
	u.check(
			target != null and info.get("target") == target and objective.get("target") == target,
			"%s objective target is the real node" % id
	)
	if target != null:
		var marker: Vector3 = objective.call(&"target_position")
		u.check(
				_flat(marker).distance_to(_flat(target.global_position)) <= 0.5,
				"%s world marker on the target" % id
		)


func _lights_in_view(cam: Camera3D) -> Array:
	var planes := cam.get_frustum()
	var in_view := 0
	var total := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if (
				light is DirectionalLight3D
				or not light.is_visible_in_tree()
				or light.light_energy <= 0.0
		):
			continue
		total += 1
		var r := (
				float(light.get(&"omni_range")) if light is OmniLight3D
				else float(light.get(&"spot_range"))
		)
		if (
				light.distance_fade_enabled
				and cam.global_position.distance_to(light.global_position)
				> light.distance_fade_begin + light.distance_fade_length
		):
			continue
		var inside := true
		for plane in planes:
			if plane.distance_to(light.global_position) > r:
				inside = false
				break
		if inside:
			in_view += 1
	return [in_view, total]


func _path_len(from: Vector3, to: Vector3) -> float:
	var p := _nav_path(from, to)
	if p.is_empty() or _flat(p[p.size() - 1]).distance_to(_flat(to)) > 2.5:
		return INF
	var length := 0.0
	for i in range(1, p.size()):
		length += p[i - 1].distance_to(p[i])
	return length


## Entry image annotations: where key nodes project on the 1280x720 entry frame, drawn as labels
## on a temporary overlay (entry_annotated.png); returns the screen positions for the results.
func _annotate_entry() -> Dictionary:
	var cam := player.get("camera") as Camera3D
	var marks: Array = [
		["去哪：炉心检修门（橙光地标）", level.get_node("Machines/CoreDoor") as Node3D, Vector3(0, 2.0, 0)],
		["危险：蒸汽墙（伤害+推回）", level.get_node("Machines/SteamWall") as Node3D, Vector3(0, 0.0, 0)],
		["检修台（收起，关低阀放下）", level.get_node("Machines/MaintDeck") as Node3D, Vector3(0, 3.0, 0)],
		["高阀：栈桥", level.get_node("Machines/Valve_high") as Node3D, Vector3(0, 1.5, 0)],
		[
			"第一步（右）：坡道上高架",
			level.get_node("Generated/Navigation/Structure/M_v2_iron_crimson/RailGal_2") as Node3D,
			Vector3(0, 1.0, 0),
		],
		[
			"第一步：正前坡道下低层",
			level.get_node(
					"Generated/Navigation/Structure/M_v2_dais_stone/EntryRampDown"
			) as Node3D,
			Vector3(0, 0.5, 0),
		],
	]
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	var out := {}
	for m in marks:
		var node: Node3D = m[1]
		if node == null:
			continue
		var p: Vector3 = node.global_position + (m[2] as Vector3)
		if cam.is_position_behind(p):
			out[m[0]] = "behind"
			continue
		var sp := cam.unproject_position(p)
		out[m[0]] = [int(sp.x), int(sp.y)]
		var label := Label.new()
		label.text = "▼ " + String(m[0])
		label.add_theme_font_size_override(&"font_size", 20)
		label.add_theme_color_override(&"font_color", Color(1, 0.95, 0.4))
		label.add_theme_color_override(&"font_outline_color", Color.BLACK)
		label.add_theme_constant_override(&"outline_size", 6)
		label.position = sp + Vector2(-14, -30)
		layer.add_child(label)
	await u.frames(3)
	await _save_evidence("entry_annotated")
	layer.queue_free()
	return out


func _save_evidence(shot_name: String) -> String:
	await u.frames(3)
	var path: String = await u.screenshot("m2_" + shot_name)
	if path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
		DirAccess.copy_absolute(
				path,
				ProjectSettings.globalize_path(EVIDENCE.path_join(shot_name + ".png"))
		)
	return path


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _face(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var d := point - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _teleport(pos: Vector3, look: Vector3) -> void:
	player.global_position = pos + Vector3(0, 0.05, 0)
	player.set(&"velocity", Vector3.ZERO)
	await u.frames(3)
	_face(look)
	await u.frames(2)


func _interact(stand: Vector3, look: Vector3) -> Node:
	await _teleport(stand, look)
	var target: Node = player.call(&"interact_target")
	intent.set(&"interact", true)
	await u.frames(3)
	return target


func _walk_to(to: Vector3, radius: float) -> void:
	for i in 600:
		var d := to - player.global_position
		d.y = 0.0
		if d.length() <= radius:
			break
		player.rotation.y = atan2(-d.x, -d.z)
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	await u.frames(2)


func _die_and_continue() -> void:
	player.set(&"invulnerable", false)
	player.call(&"take_damage", 9999.0, player.global_position + Vector3.FORWARD, &"test")
	await u.frames(10)
	game.call(&"continue_from_checkpoint")
	await u.frames(10)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	menus.call(&"hide_all")


func _kill(e: Node) -> void:
	if e == null or not is_instance_valid(e) or not bool(e.call(&"is_alive")):
		return
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set(&"attacker", player)
	info.set(&"target", e)
	info.set(&"damage", 99999.0)
	info.set(&"weapon_id", &"bolter")
	info.set(&"direction", Vector3.FORWARD)
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)


func _kill_all() -> void:
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive"):
			_kill(e)
