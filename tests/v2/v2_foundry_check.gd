extends SceneTree
## D40-M4 "Forge Sanctum" (docs/design_v2.md §18.1, docs/execution/D40-M4.md, D40-AC-12 M4 part).
## Enters M4 from the real GameRoot (start_level, V2 mode) and plays the objective chain with real
## walking, teleports between rooms, real E on the valves and real time on the valve turns and the
## lift ride: every step's objective id / text / world marker / off-screen arrow / navigation path;
## valves in order west -> north -> east on the first entry and east -> west -> north on a second
## entry (two orders); leaving the valve radius pauses its progress; each opened valve unseals its
## shortcut door and the navmesh path back to the cloister gets shorter; the winged debut is alone
## and at a distance; spitters / bloaters / an elite appear; the core lift rises, the hold climbs to
## the exit gallery, the evac column ends the mission with full stats; checkpoints restore (valve
## mid-turn reset, lift checkpoint); a fresh second entry. Load timings and review screenshots.
## Fixtures: the marine is invulnerable; enemies are killed through CombatRules.resolve.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_foundry_check.gd --label D40-M4 --timeout 600

const Util = preload("res://tests/doom/check_util.gd")
const M4_PATH := "res://game/v2/foundry/V2Foundry.tscn"
const STAT_KEYS: Array[String] = [
	"mission_id",
	"time",
	"kills",
	"melee_kills",
	"damage_taken",
	"armor_gained",
	"peak_alive",
	"seed",
	"secrets_found",
	"secrets_total",
	"valves_opened",
]
## Valve stand points (in reach, facing the wheel).
const STAND: Dictionary = {
	&"west": Vector3(13.0, 0, 31.5),
	&"north": Vector3(46.5, 0, 12.5),
	&"east": Vector3(80.0, 0, 31.5),
}
## Cloister ring point just outside each shortcut door (path length "back to the hub").
const RING: Dictionary = {
	&"west": Vector3(34.5, 0, 31.5),
	&"north": Vector3(46.5, 0, 25.5),
	&"east": Vector3(58.5, 0, 31.5),
}

var u: Object
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var objective: Node
var hud: Control
var nav_map: RID
var peak_alive: int = 0
var hold_alive_max: int = 0
var _notices: Array[StringName] = []
var kinds_seen: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	intent = player.get("intent")
	objective = game.get_node("ObjectiveState")
	hud = game.get_node("HudLayer/Hud")
	u.check(ResourceLoader.exists(M4_PATH), "M4 scene exists at the contract path")

	# ---------- Entry + load timing ----------
	await _enter_m4(true)
	u.check(
			String(level.get("level_id")) == "v2_foundry" and int(level.get("chapter")) == 4,
			"level_id v2_foundry, chapter 4"
	)
	u.check(bool(game.get("v2_mode")), "M4 runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	u.check(
			int((mission.get("stats") as Dictionary).get("secrets_total", 0)) >= 2,
			"at least two secrets"
	)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	nav_map = player.get_world_3d().navigation_map
	await u.frames(60)
	u.check(
			bool(level.get_node("LoadStager").call(&"is_done")),
			"load stager revealed every staged node"
	)
	await u.frames(20)
	var prewarm: Node = level.get_node("MonsterPrewarm")
	u.check(
			bool(prewarm.get("done")) and (prewarm.get("drawn") as Array).size() >= 8,
			"monster prewarm drew every monster scene (%s)" % str(prewarm.get("drawn"))
	)

	# ---------- Entrance hall -> cloister ----------
	(
			u.data["shot_hall"]
	) = await _shot_at("m4_01_hall_landmark", Vector3(48.0, 0, 72.0), Vector3(46.0, 3.8, 58.0))
	_check_step(&"m4_hub", mission.get("landmark"))
	await _check_arrow_away("m4_hub")
	_check_path(
			player.global_position,
			(mission.get("landmark") as Node3D).global_position,
			"m4_hub"
	)
	await _walk_to(Vector3(46.5, 0, 50.0), 0.8, "hall to cloister")
	await u.frames(3)
	u.check(bool(mission.get("hub_entered")), "entering the cloister completes the first step")
	_check_step(&"m4_valves", mission.call(&"nearest_closed_valve"))
	await _check_arrow_away("m4_valves")
	_check_path(
			player.global_position,
			(mission.call(&"nearest_closed_valve") as Node3D).global_position,
			"m4_valves"
	)
	u.check(
			level.get_node("Generated/Doors/Door_15_14").get("required_key") == &"sealed",
			"core door sealed before the valves"
	)
	(
			u.data["shot_hub"]
	) = await _shot_at("m4_02_cloister", Vector3(34.5, 0, 49.0), Vector3(46.5, 1.5, 30.0))
	_kill_all()

	# ---------- Valves: west -> north -> east ----------
	var order: Array[StringName] = [&"west", &"north", &"east"]
	for i in order.size():
		await _do_valve(order[i], i == 0, i == 1)
	u.check(mission.get("opened_order") == order, "valves opened in the order west, north, east")

	# ---------- Lift ----------
	var lift: Node3D = mission.get("lift")
	u.check(
			mission.get("lift_state") == &"rising" or mission.get("lift_state") == &"ready",
			"three valves -> the core lift rises"
	)
	u.check(mission.get("checkpoint_id") == &"m4_lift", "checkpoint before the hold")
	await u.frames(200)
	u.check(
			mission.get("lift_state") == &"ready" and absf(lift.position.y) < 0.05,
			"lift parked at the cloister floor (y %.2f)" % lift.position.y
	)
	_check_step(&"m4_lift", lift)
	_kill_all()
	await _teleport(Vector3(46.5, 0, 48.0), lift.global_position)
	await _check_arrow_away("m4_lift")
	_check_path(Vector3(46.5, 0, 48.0), lift.global_position, "m4_lift")
	await _walk_to(lift.global_position, 1.0, "onto the lift")
	await u.frames(5)
	u.check(mission.get("lift_state") == &"holding", "stepping on the lift starts the hold")
	_check_step(&"m4_hold", lift)
	var text0 := String(objective.get("text"))
	u.check(
			text0.contains("00:30") or text0.contains("00:29"),
			"hold objective shows mm:ss (%s)" % text0
	)
	await _check_hold_rules(lift)
	var y_start: float = lift.position.y
	var frame_ms: Array[float] = []
	var last_t := Time.get_ticks_usec()
	var shot_hold := ""
	var guard := 0
	while mission.get("lift_state") == &"holding" and guard < 3000:
		await process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append(float(now - last_t) / 1000.0)
		if frame_ms[frame_ms.size() - 1] > 100.0:
			(
					u.data["hold_slow_%d" % guard]
			) = (
					"%.0f ms alive %d kinds %s"
					% [
						frame_ms[frame_ms.size() - 1],
						int(mission.call(&"alive_count")),
						str(_kinds_alive()),
					]
			)
		last_t = now
		_track()
		hold_alive_max = maxi(hold_alive_max, int(mission.call(&"hold_alive")))
		if guard == 900:
			u.check(
					float(objective.get("progress")) > 0.3 and lift.position.y > y_start + 2.0,
					"lift climbs during the hold (progress %.2f, y %.1f)"
					% [float(objective.get("progress")), lift.position.y]
			)
			_face(lift.global_position + Vector3(4.0, 1.0, 0.0))
			shot_hold = await u.screenshot("m4_05_lift_hold")
		if guard % 60 == 0 and int(mission.call(&"alive_count")) > 8:
			_kill_some(4)
		guard += 1
	frame_ms.sort()
	u.check(
			hold_alive_max <= int(mission.call(&"_hold_cap")),
			"hold: alive hold enemies never exceed the cap (max %d, cap %d)"
			% [hold_alive_max, int(mission.call(&"_hold_cap"))]
	)
	u.data["shot_hold"] = shot_hold
	u.data["hold_frame_ms_p50"] = snappedf(frame_ms[frame_ms.size() / 2], 0.1)
	u.data["hold_frame_ms_max"] = snappedf(frame_ms[frame_ms.size() - 1], 0.1)
	u.check(
			mission.get("lift_state") == &"top" and lift.position.y > 10.5,
			"lift reached the exit gallery (y %.1f)" % lift.position.y
	)
	var evac: Node3D = mission.get("evac")
	u.check(evac.get("state") == &"open", "evac column opens at the top")
	_check_step(&"m4_evac", evac)
	_kill_all()
	await _check_arrow_away("m4_evac")
	_check_path(player.global_position, evac.global_position, "m4_evac")
	(
			u.data["shot_evac"]
	) = (
			await _shot_at(
					"m4_06_evac",
					lift.global_position + Vector3(0, 0, 1.0),
					evac.global_position + Vector3(0, 1.0, 0)
			)
	)
	var done: Array = []
	mission.connect(&"completed", func(st: Dictionary) -> void: done.append(st))
	await _walk_to(evac.global_position, 0.6, "into the evac column")
	await u.frames(10)
	u.check(done.size() == 1, "walking into the evac column completes the mission")
	if done.size() == 1:
		var st: Dictionary = done[0]
		var missing: Array[String] = []
		for k in STAT_KEYS:
			if not st.has(k):
				missing.append(k)
		u.check(missing.is_empty(), "completed stats carry every field (missing %s)" % str(missing))
		u.check(
				st.get("mission_id") == &"v2_foundry"
				and int(st.get("valves_opened", 0)) == 3
				and int(st.get("kills", 0)) > 20,
				"stats: mission id, 3 valves, kills %d" % int(st.get("kills", 0))
		)
		u.data["stats"] = str(st)
	u.check(objective.get("step_id") == &"done", "objective reads done after evac")
	for kind in [&"winged", &"spitter", &"bloater", &"elite"]:
		u.check(kinds_seen.has(kind), "%s spawned at least once" % kind)
	u.data["kinds_seen"] = str(kinds_seen.keys())
	(
			u.data["own_scenes"]
	) = str(
			[
				&"winged",
				&"spitter",
				&"bloater",
				&"elite",
			].filter(func(k: StringName) -> bool: return bool(mission.call(&"has_own_scene", k)))
	)
	u.data["peak_alive_seen"] = peak_alive
	u.check(peak_alive <= 26, "peak alive within the cap (%d)" % peak_alive)
	await u.frames(60)

	# ---------- Second entry: fresh, other order east -> west -> north, checkpoints ----------
	await _enter_m4(false)
	u.check(
			not bool(mission.call(&"has_checkpoint"))
			and objective.get("step_id") == &"m4_hub"
			and (mission.get("opened_order") as Array).is_empty()
			and mission.get("lift_state") == &"down",
			"second entry: fresh state (no checkpoint, first objective, no valves, lift down)"
	)
	u.check(int(_gs().get("secrets")) == 0, "second entry: 0 secrets")
	player.call(&"set_input_owner", &"script")
	await _secret(Vector3(31.4, 0, 61.5), Vector3(30.0, 1.6, 61.5), "hall")
	await _secret(Vector3(37.4, 0, 10.5), Vector3(36.0, 1.6, 10.5), "north")
	u.check(
			int(_gs().get("secrets")) == 2,
			"two secrets found with E (%d)" % int(_gs().get("secrets"))
	)
	_kill_all()
	await _teleport(Vector3(46.5, 0, 48.0), Vector3(46.5, 0, 40.0))
	await u.frames(3)
	var order2: Array[StringName] = [&"east", &"west", &"north"]
	await _do_valve(order2[0], false, false)
	# Checkpoint restore mid-turn: engage the west valve, die, continue -> valve reset, east stays open.
	_kill_all()
	var valve_w: Node3D = (mission.get("valves") as Dictionary)[&"west"]
	await _walk_valve(&"west")
	await u.frames(90)
	u.check(
			bool(valve_w.get("started")) and float(valve_w.get("progress")) > 0.1,
			"west valve turning before the restore"
	)
	await _die_and_continue()
	u.check(
			_flat(player.global_position).distance_to(Vector2(72.0, 31.5)) < 1.0
			and mission.get("checkpoint_id") == &"m4_valve_east",
			"restore: marine at the east valve checkpoint"
	)
	u.check(
			not bool(valve_w.get("started"))
			and float(valve_w.get("progress")) == 0.0
			and mission.get("active_valve") == &""
			and bool(((mission.get("valves") as Dictionary)[&"east"] as Node).get("opened")),
			"restore: the turning west valve is reset, the east valve stays open"
	)
	u.check(int(mission.call(&"alive_count")) == 0, "restore: enemies removed")
	u.check(
			bool(((mission.get("shortcuts") as Dictionary)[&"east"] as Node).get("is_open")),
			"restore: east shortcut stays open"
	)
	await _do_valve(order2[1], false, false)
	await _do_valve(order2[2], false, false)
	u.check(
			mission.get("opened_order") == order2,
			"second order east, west, north also completes the valves"
	)
	await u.frames(200)
	u.check(mission.get("lift_state") == &"ready", "second order: lift ready")
	var lift2: Node3D = mission.get("lift")
	_kill_all()
	(
			await _teleport(
					lift2.global_position + Vector3(0, 0.2, 0),
					lift2.global_position + Vector3(0, 0, -5)
			)
	)
	await u.frames(240)
	u.check(
			mission.get("lift_state") == &"holding" and lift2.position.y > 0.5,
			"second run: hold started and the lift rose (y %.1f)" % lift2.position.y
	)
	await _die_and_continue()
	u.check(
			mission.get("checkpoint_id") == &"m4_lift"
			and mission.get("lift_state") == &"ready"
			and absf(lift2.position.y) < 0.05
			and float(mission.get("hold_ratio")) == 0.0,
			"restore lift checkpoint: lift back at the floor, hold reset"
	)
	u.check(
			_flat(player.global_position).distance_to(Vector2(46.5, 48.5)) < 1.0,
			"restore lift checkpoint: marine at the core door"
	)
	u.finish("V2_FOUNDRY_RESULT")


# ---------- Valve run ----------

## D40-M4HOLD: new objective text, deck ammo crate, leave notice + frozen/blinking bar, pit rescue
## back onto the deck during the hold.
func _check_hold_rules(lift: Node3D) -> void:
	var text := String(objective.get("text"))
	u.check(
			text.contains("站在平台上") or text.contains("Stand on the platform"),
			"hold objective tells the marine to stand on the platform (%s)" % text
	)
	u.check(
			int(mission.get("hold_ammo_placed")) >= 1 and lift.get_node_or_null("HoldAmmo_1") != null,
			"hold: an ammo crate is placed on the deck"
	)
	var gs := _gs()
	var cb := func(key: StringName, _t: String) -> void: _notices.append(key)
	gs.connect(&"notice", cb)
	var cp := level.get_node("Checkpoints/CP_lift") as Node3D
	await _teleport(cp.global_position, lift.global_position)
	await u.frames(4)
	var ratio_off: float = float(mission.get("hold_ratio"))
	var blinked := false
	for i in 40:
		await process_frame
		if float((mission.call(&"objective_info") as Dictionary).get("progress", 0.0)) < 0.0:
			blinked = true
	u.check(_notices.has(&"v2.m4.hold_leave"), "hold: leaving the deck shows the back-on notice")
	u.check(
			absf(float(mission.get("hold_ratio")) - ratio_off) < 0.001,
			"hold: the lift stops climbing while the marine is off the deck"
	)
	u.check(blinked, "hold: the progress bar blinks while off the deck")
	gs.disconnect(&"notice", cb)
	# Drop into the molten pit: the rescue puts the marine back on the deck, not at the door.
	player.global_position = Vector3(lift.global_position.x + 7.0, -3.0, lift.global_position.z)
	player.set(&"velocity", Vector3.ZERO)
	await u.frames(4)
	u.check(
			bool(lift.call(&"rider_on", player)),
			"hold: falling into the pit returns the marine onto the deck (%s)"
			% str(player.global_position)
	)
	await u.frames(2)


## Teleport along the main way from the cloister into the valve room, then E on the valve.
func _walk_valve(id: StringName) -> void:
	var stand: Vector3 = STAND[id]
	var room_gate: Dictionary = {
		&"west": [Vector3(31.5, 0, 49.5), Vector3(12.5, 0, 49.5), Vector3(12.5, 0, 40.0)],
		&"east": [Vector3(61.5, 0, 49.5), Vector3(79.5, 0, 49.5), Vector3(79.5, 0, 40.0)],
		&"north": [Vector3(61.5, 0, 25.5), Vector3(61.5, 0, 8.0), Vector3(55.0, 0, 7.5)],
	}
	for p in room_gate[id]:
		await _teleport(p, stand)
		await u.frames(4)
		_track()
	var valve: Node3D = (mission.get("valves") as Dictionary)[id]
	await _interact(stand, valve.global_position + Vector3(0, 1.4, 0))


func _do_valve(id: StringName, first_room: bool, test_pause: bool) -> void:
	var valve: Node3D = (mission.get("valves") as Dictionary)[id]
	var door: Node3D = (mission.get("shortcuts") as Dictionary)[id]
	var long_path := _path_len(STAND[id], RING[id])
	u.check(door.get("required_key") == &"sealed", "%s shortcut sealed before its valve" % id)
	var debut_before: Dictionary = (mission.get("debuts") as Dictionary).duplicate()
	await _walk_valve(id)
	await u.frames(3)
	u.check(bool(valve.get("started")), "%s: E engages the valve" % id)
	_check_step(&"m4_valve", valve)
	u.check(float(objective.get("progress")) >= 0.0, "%s: valve progress bar shown" % id)
	if first_room:
		await u.frames(30)
		var debuts: Dictionary = mission.get("debuts")
		u.check(
				debuts.has(&"winged") and not debut_before.has(&"winged"),
				"winged xeno debuts in the first furnace room"
		)
		if debuts.has(&"winged"):
			var d: Dictionary = debuts[&"winged"]
			u.check(int(d["alive_same_kind"]) == 0, "winged debut is alone (no other winged alive)")
			u.check(
					float(d["distance"]) >= 8.0,
					"winged debut at a safe distance (%.1f m)" % float(d["distance"])
			)
		var winged := _first_of(&"winged")
		if winged != null:
			(
					u.data["shot_winged"]
			) = (
					await _shot_at(
							"m4_04_winged_debut",
							STAND[id],
							winged.global_position + Vector3(0, 1.0, 0)
					)
			)
	if test_pause:
		await u.frames(60)
		var p_in := float(valve.get("progress"))
		(
				await _teleport(
						STAND[id] + (RING[id] - STAND[id]).normalized() * 6.0,
						valve.global_position
				)
		)
		await u.frames(90)
		var p_out := float(valve.get("progress"))
		u.check(
				p_in > 0.05 and absf(p_out - p_in) < 0.02 and bool(valve.get("paused")),
				"%s: leaving the valve radius pauses the progress (%.2f -> %.2f)"
				% [id, p_in, p_out]
		)
		u.check(
				String(objective.get("text")).contains("回到"),
				"%s: objective tells the marine to get back to the valve" % id
		)
		await _teleport(STAND[id], valve.global_position + Vector3(0, 1.4, 0))
	var shot := ""
	var guard := 0
	while not bool(valve.get("opened")) and guard < 900:
		await u.frames(10)
		_track()
		if shot == "" and float(valve.get("progress")) > 0.5:
			shot = await u.screenshot("m4_03_valve_%s" % id)
		_kill_near(valve.global_position, 5.0)
		if guard % 6 == 0:
			_kill_some(2)
		guard += 1
	u.data["shot_valve_" + String(id)] = shot
	u.check(bool(valve.get("opened")), "%s: valve opens after the turn" % id)
	await u.frames(40)
	u.check(
			door.get("required_key") != &"sealed" and bool(door.get("is_open")),
			"%s: shortcut door opens" % id
	)
	var short_path := _path_len(STAND[id], RING[id])
	u.check(
			short_path > 0.0 and short_path < long_path - 6.0,
			"%s: path back to the cloister gets shorter (%.0f -> %.0f m)"
			% [id, long_path, short_path]
	)
	# The third valve hands straight over to the lift checkpoint (saved right after it).
	var expect_cp := (
			&"m4_lift" if (mission.get("opened_order") as Array).size() == 3
			else StringName("m4_valve_%s" % id)
	)
	u.check(
			mission.get("checkpoint_id") == expect_cp,
			"%s: checkpoint after the valve (%s)" % [id, str(mission.get("checkpoint_id"))]
	)
	_kill_all()
	await u.frames(5)


func _die_and_continue() -> void:
	player.set(&"invulnerable", false)
	player.call(&"take_damage", 9999.0, player.global_position + Vector3.FORWARD, &"test")
	await u.frames(10)
	game.call(&"continue_from_checkpoint")
	await u.frames(10)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	game.get_node("MenuLayer/Menus").call(&"hide_all")


func _secret(stand: Vector3, face: Vector3, label: String) -> void:
	await _interact(stand, face)
	await u.frames(150)
	var found := false
	for s in level.call(&"members", &"secret"):
		if (
				_flat((s as Node3D).global_position).distance_to(_flat(face)) < 2.5
				and bool(s.get("found"))
		):
			found = true
	u.check(found, "secret %s opens with E" % label)


func _first_of(kind: StringName) -> Node3D:
	for e in level.get_node("Encounters").get_children():
		if e.get_meta(&"kind", &"") == kind and bool(e.call(&"is_alive")):
			return e as Node3D
	return null


func _kinds_alive() -> Array:
	var out: Array = []
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
			out.append(e.get_meta(&"kind", &"?"))
	return out


func _track() -> void:
	_track_peak()
	for e in level.get_node("Encounters").get_children():
		kinds_seen[e.get_meta(&"kind", &"xeno")] = true


func _gs() -> Node:
	return root.get_node("/root/GameState")


func _path_len(from: Vector3, to: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(nav_map, from, to, true)
	if path.is_empty() or _flat(path[path.size() - 1]).distance_to(_flat(to)) > 2.0:
		return -1.0
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i].distance_to(path[i - 1])
	return total


# ---------- Entry ----------


func _enter_m4(timed: bool) -> void:
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var t0 := Time.get_ticks_usec()
	game.call(&"start_level", load(M4_PATH), false)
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
		u.data["entry_over_500ms"] = gaps.filter(func(g: float) -> bool: return g > 500.0).size()
	else:
		u.data["reentry_call_ms"] = snappedf(call_ms, 0.1)
		u.data["reentry_max_gap_ms"] = gaps.max()
	level = game.get("level")
	mission = level.get_node("Mission")
	player = game.get("player")
	intent = player.get("intent")
	player.set(&"invulnerable", true)


# ---------- Objective checks ----------


func _check_step(id: StringName, target: Node3D) -> void:
	objective.call(&"_refresh_mission")
	var info: Dictionary = mission.call(&"objective_info")
	var label := String(id)
	u.check(
			info.get("id") == id and objective.get("step_id") == id,
			"%s is the current objective (mission %s / state %s)"
			% [label, str(info.get("id")), str(objective.get("step_id"))]
	)
	u.check(
			not String(objective.get("text")).is_empty()
			and String(objective.get("text")) == String(info.get("text")),
			"%s objective text on the HUD" % label
	)
	u.check(
			target != null and info.get("target") == target and objective.get("target") == target,
			"%s objective target is the real node" % label
	)
	if target == null:
		return
	var marker: Vector3 = objective.call(&"target_position")
	u.check(
			_flat(marker).distance_to(_flat(target.global_position)) <= 0.5,
			"%s world marker on the target (%.2f m)"
			% [label, _flat(marker).distance_to(_flat(target.global_position))]
	)


func _check_arrow_away(label: String) -> void:
	var target_pos: Vector3 = objective.call(&"target_position")
	var d := target_pos - player.global_position
	player.rotation.y = atan2(-d.x, -d.z) + deg_to_rad(130.0)
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	await process_frame
	await RenderingServer.frame_post_draw
	var arrow: Control = hud.get("edge_arrow")
	var shown: bool = bool(arrow.get_meta(&"shown", false))
	var dir: Vector2 = arrow.get_meta(&"direction", Vector2.ZERO)
	var pos: Vector2 = arrow.get_meta(&"position", Vector2(-1, -1))
	var cam := player.get("camera") as Camera3D
	var local := cam.global_transform.affine_inverse() * target_pos
	var expected := Vector2(local.x, -local.y).normalized()
	u.check(
			shown and hud.get_viewport_rect().has_point(pos),
			"%s off-screen arrow visible inside the screen" % label
	)
	u.check(
			dir.dot(expected) > 0.7,
			"%s arrow points toward the target (dot %.2f)" % [label, dir.dot(expected)]
	)


func _check_path(from: Vector3, to: Vector3, label: String) -> void:
	var path := NavigationServer3D.map_get_path(nav_map, from, to, true)
	var end_gap := INF if path.is_empty() else _flat(path[path.size() - 1]).distance_to(_flat(to))
	u.check(
			not path.is_empty() and end_gap <= 2.0,
			"%s reachable on the navmesh (end gap %.2f m)" % [label, end_gap]
	)


# ---------- Movement, interaction, combat fixtures ----------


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


func _walk_to(to: Vector3, radius: float, label: String) -> void:
	for i in 900:
		var d := to - player.global_position
		d.y = 0.0
		if d.length() <= radius:
			break
		player.rotation.y = atan2(-d.x, -d.z)
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	var left := to - player.global_position
	left.y = 0.0
	if left.length() > radius + 0.5:
		u.data["walk_fallback_" + label] = str(player.global_position)
		player.global_position = Vector3(to.x, maxf(to.y, player.global_position.y), to.z)
	await u.frames(2)


func _segment_enemies(segment: StringName) -> Array[Node]:
	var out: Array[Node] = []
	for e in level.get_node("Encounters").get_children():
		if (
				e.get_meta(&"segment", &"") == segment
				and e.has_method(&"is_alive")
				and bool(e.call(&"is_alive"))
		):
			out.append(e)
	return out


func _count_kills() -> int:
	return int((mission.get("stats") as Dictionary).get("kills", 0))


func _track_peak() -> void:
	peak_alive = maxi(peak_alive, int(mission.call(&"alive_count")))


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
		if e.has_method(&"is_alive") and not e.has_meta(&"boss"):
			_kill(e)


func _kill_some(n: int) -> void:
	var done := 0
	for e in level.get_node("Encounters").get_children():
		if done >= n:
			return
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")) and not e.has_meta(&"boss"):
			_kill(e)
			done += 1


func _kill_near(at: Vector3, radius: float) -> void:
	for e in level.get_node("Encounters").get_children():
		if (
				e.has_method(&"is_alive")
				and bool(e.call(&"is_alive"))
				and (e as Node3D).global_position.distance_to(at) <= radius
		):
			_kill(e)


func _shot(shot_name: String) -> String:
	await u.frames(2)
	return await u.screenshot(shot_name)


func _shot_at(shot_name: String, pos: Vector3, look: Vector3) -> String:
	var back := player.global_position
	var back_yaw := player.rotation.y
	player.global_position = pos + Vector3(0, 0.05, 0)
	await u.frames(2)
	_face(look)
	await u.frames(6)
	var path: String = await u.screenshot(shot_name)
	player.global_position = back
	player.rotation.y = back_yaw
	await u.frames(2)
	return path
