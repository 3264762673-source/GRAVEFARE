extends SceneTree
## D54-M1 "钟楼断讯" (docs/execution/D54-M1.md, D54-LEVEL-COMMON.md §9). Enters the level from the
## real GameRoot (start_level) and checks it in two modes:
##   mode=fixture (default): objective chain step by step (id / HUD text / real target / world
##     marker), the broken bridge blocks (walk + dodge into the parapet gap never crosses), real E on
##     the lever, the bridge rises and levels (D54Mover transform), nav path across, the relay hold,
##     the bell tolls (swing + light), the bank wave, the back door opens, completed with stats;
##     death + restore_checkpoint at both checkpoints (bridge stays down, no repeated spawns, door
##     not locked), repeated E has no side effect; the entrance promise (relay + bell in the frustum
##     and ray-visible with markers hidden, docs/execution/D54-M1/entry_no_arrow.png); lights in view
##     <= 32; load stager; screenshots. Fixture enemies die through CombatRules.resolve.
##   mode=pilot: a driver writes only player.intent (move / look / fire / melee / interact / block /
##     dodge) and clears the whole level once; time, deaths and peak alive are recorded.
##   engine-cli check run --project <game> --script <game>/tests/d54/m1_check.gd --label D54-M1 --timeout 600 [-- mode=pilot]

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d54/m1_belfry/D54Belfry.tscn"
const EVIDENCE := "res://docs/execution/D54-M1"
const STAT_KEYS: Array[String] = ["mission_id", "time", "kills", "melee_kills", "damage_taken", "armor_gained", "peak_alive", "seed"]
const SPAWN_LOOK := Vector3(30.0, 2.5, 10.0)
const LEVER_STAND := Vector3(15.8, 0.0, 25.5)
const RELAY_STAND := Vector3(30.0, 0.0, 13.0)
const REACTION_S := 0.25
const AIM_ERR_DEG := 1.5
const TURN_DEG_S := 540.0
const DEFENCE_P := 0.75
const FIRE_RANGE := 40.0
const MELEE_RANGE := 2.4
const MAX_DEATHS := 6

var u: Object
var game: Node
var menus: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var objective: Node
var mode: String = "fixture"
var rng := RandomNumberGenerator.new()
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
var deaths: Array = []
var phase_times: Dictionary = {}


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
	if mode == "pilot":
		await _pilot_run()
	else:
		await _fixture_run()
	u.finish("D54_M1_RESULT mode=%s" % mode)
	quit(0)


func _enter(timed: bool) -> void:
	menus.call(&"hide_all")
	paused = false
	game.set(&"_v2_intro_pending", false)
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
	u.check(ResourceLoader.exists(SCENE), "M1 scene at the contract path")
	await _enter(true)
	u.check(String(level.get("level_id")) == "d54_belfry" and int(level.get("chapter")) == 4, "level_id d54_belfry, chapter 4")
	u.check(bool(game.get("v2_mode")), "runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	player.set(&"invulnerable", true)
	await u.frames(30)
	u.check(bool(level.get_node("LoadStager").call(&"is_done")), "load stager revealed every staged node")
	var bridge: Node3D = level.get_node("Belfry/Bridge")
	var bell: Node3D = level.get_node("Belfry/Bell")
	var lever: Node3D = level.get_node("Belfry/BridgeLever")
	var relay: Node3D = mission.get("relay")
	var door: Node3D = level.get_node("Belfry/BackDoor")
	# ---- Entrance promise: relay + bell readable with markers / arrows hidden ----
	await _entry_promise(relay, bell)
	# ---- Rim spitters on the far bank ----
	await u.frames(10)
	u.check(_alive_in(&"rim") == 3, "3 spitters on the far rim (%d)" % _alive_in(&"rim"))
	var rim_ok := true
	for e in _segment(&"rim"):
		if e.global_position.z > 21.0:
			rim_ok = false
	u.check(rim_ok, "rim spitters stand north of the chasm")
	_check_step(&"d54_m1_gallery", level.get_node("Waypoints/GalleryMouth"))
	# ---- The chasm blocks: no nav path, walk + dodge into the gap do not cross ----
	var nav: RID = player.get_world_3d().navigation_map
	u.check(_path_len(Vector3(30, 0, 31), Vector3(30, 0, 16)) == INF or _path_len(Vector3(30, 0, 31), Vector3(30, 0, 16)) > 60.0,
			"no short nav path over the broken bridge (%.1f)" % _path_len(Vector3(30, 0, 31), Vector3(30, 0, 16)))
	await _teleport(Vector3(30.0, 0.0, 30.0), Vector3(30.0, 1.5, 10.0))
	await _walk_for(Vector2(0, 1), 2.5)
	intent.set(&"dodge", true)
	await u.frames(40)
	await _walk_for(Vector2(0, 1), 1.0)
	u.check(player.global_position.z > 26.5 and player.global_position.y > -0.5,
			"walk + dodge at the gap stays on the south rim (%s)" % str(player.global_position.snappedf(0.1)))
	var crossed := player.global_position.z < 21.0
	u.check(not crossed, "broken bridge cannot be crossed before the lever")
	u.data["shot_broken"] = await _save_evidence("bridge_before", Vector3(30, 1.7, 33.5), Vector3(30, 0.0, 22.0))
	# ---- Gallery: entering releases the melee pack ----
	await _teleport(Vector3(10.0, 0.0, 34.5), Vector3(8.0, 1.5, 20.0))
	await u.frames(5)
	u.check(bool(mission.get("gallery_entered")), "entering the maintenance gallery is detected")
	await u.frames(int(60 * 4.5))
	var pack := _segment(&"gallery")
	u.check(pack.size() == int(mission.get("gallery_xenos")), "gallery melee pack spawned (%d)" % pack.size())
	objective.call(&"_refresh_mission")
	u.check(mission.call(&"objective_info").get("id") == &"d54_m1_gallery_fight", "gallery fight step while the pack lives")
	u.check(not bool(lever.get("enabled")) and bool(lever.call(&"interact_prompt") != ""), "lever locked with a prompt while the pack lives")
	u.data["gallery_pack_from"] = str(pack[0].global_position.snappedf(0.1)) if not pack.is_empty() else ""
	u.data["shot_gallery"] = await u.screenshot("m1_gallery_pack")
	_kill_segment(&"gallery")
	for i in 60:
		await u.frames(15)
		if bool(mission.get("spawned_segments").has(&"gallery2")):
			break
	await u.frames(int(60 * 3.5))
	u.check(_alive_in(&"gallery2") + int(mission.call(&"_queued_count", &"gallery2")) >= 6, "second gallery beat follows the first")
	u.check(not bool(lever.get("enabled")), "lever still locked during the second beat")
	for i in 160:
		_kill_segment(&"gallery2")
		_kill_segment(&"gallery3")
		await u.frames(10)
		if bool(lever.get("enabled")):
			break
	u.check(bool(mission.get("spawned_segments").has(&"gallery3")), "third gallery beat came")
	u.check(bool(lever.get("enabled")), "lever unlocks once the gallery pack is down")
	_check_step(&"d54_m1_lever", lever)
	# ---- Lever: real E ----
	await _teleport(LEVER_STAND, lever.call(&"aim_point"))
	u.check(player.call(&"interact_target") == lever, "lever is the interact target from the balcony")
	var closed_xform: Transform3D = bridge.global_transform
	intent.set(&"interact", true)
	await u.frames(3)
	u.check(bool(lever.get("used")), "E pulled the bridge lever")
	u.check(mission.get("phase") == &"bridge", "bridge phase after the lever")
	_check_step(&"d54_m1_bridge", bridge)
	intent.set(&"interact", true)
	await u.frames(3)
	u.check(mission.get("phase") == &"bridge", "second E on the lever has no side effect")
	await u.frames(int(60 * (float(mission.get("bridge_seconds")) + 0.5)))
	u.check(_alive_in(&"gallery_wake") + int(mission.call(&"_queued_count", &"gallery_wake")) >= 5, "lever winch wakes a second gallery pack")
	_kill_segment(&"gallery_wake")
	var open_xform: Transform3D = bridge.global_transform
	u.check(bool(bridge.call(&"is_open")) and open_xform.origin.y > closed_xform.origin.y + 2.5,
			"bridge rose and levelled (y %.2f -> %.2f)" % [closed_xform.origin.y, open_xform.origin.y])
	u.check(absf(open_xform.basis.get_euler().x) < 0.01 and absf(open_xform.basis.get_euler().z) < 0.01, "bridge deck is level")
	u.check(bool(mission.get("bridge_down")) and (level.get_node("Belfry/BridgeLink") as NavigationLink3D).enabled, "nav link on")
	await u.frames(3)
	var across := _path_len(Vector3(30, 0, 31), Vector3(30, 0, 16))
	u.check(across < 25.0, "nav path across the bridge (%.1f m)" % across)
	u.check(mission.get("checkpoint_id") == &"bridge", "checkpoint after the bridge")
	u.data["shot_bridge_after"] = await _save_evidence("bridge_after", Vector3(30, 1.7, 33.5), Vector3(30, 0.0, 22.0))
	await u.frames(int(60 * 2.5))
	u.check(_alive_in(&"bridgehead") + int(mission.call(&"_queued_count", &"bridgehead")) >= 6, "bridgehead guard holds the north rim")
	objective.call(&"_refresh_mission")
	u.check(mission.call(&"objective_info").get("id") == &"d54_m1_cross", "cross step while the bridgehead is held")
	# ---- Walk across the bridge for real ----
	await _teleport(Vector3(30.0, 0.0, 30.0), Vector3(30.0, 1.5, 10.0))
	await _walk_to(Vector3(30.0, 0, 18.0), 0.6)
	u.check(player.global_position.z < 19.0 and player.global_position.y > -0.3, "walked across the raised bridge (%s)" % str(player.global_position.snappedf(0.1)))
	# E on the relay while the bridgehead is held does nothing.
	await _teleport(RELAY_STAND, relay.call(&"aim_point"))
	intent.set(&"interact", true)
	await u.frames(3)
	u.check(mission.get("phase") == &"relay" and not bool(relay.get("started")), "relay stays dark while the bridgehead is held")
	_kill_segment(&"rim")
	await _clear_north()
	_check_step(&"d54_m1_relay", relay)
	# ---- Death before the relay: restore at the bridge checkpoint ----
	await _die_and_continue()
	u.check(bool(mission.get("bridge_down")) and bool(bridge.call(&"is_open")), "restore (bridge): bridge stays down")
	await u.frames(30)
	u.check(_alive_in(&"gallery") + _alive_in(&"gallery2") + _alive_in(&"gallery_wake") + _alive_in(&"rim") == 0, "restore (bridge): gallery / rim do not respawn")
	u.check(_alive_in(&"bridgehead") + int(mission.call(&"_queued_count", &"bridgehead")) >= 6, "restore (bridge): bridgehead guard re-armed")
	u.check(mission.get("phase") == &"relay", "restore (bridge): relay step again")
	await _clear_north()
	# ---- Relay hold ----
	await _teleport(RELAY_STAND, relay.call(&"aim_point"))
	u.check(player.call(&"interact_target") == relay, "relay is the interact target")
	intent.set(&"interact", true)
	await u.frames(3)
	u.check(mission.get("phase") == &"hold", "E started the relay hold")
	_check_step(&"d54_m1_hold", relay)
	var hold_t := 0.0
	var hold_peak := 0
	var elite_seen := false
	var south_seen := false
	var full_at := -1.0
	while mission.get("phase") == &"hold" and hold_t < 45.0:
		await u.frames(30)
		hold_t += 0.5
		if full_at < 0.0 and float(mission.get("relay_full_time")) >= 0.0:
			full_at = float(mission.get("relay_full_time"))
		hold_peak = maxi(hold_peak, int(mission.call(&"alive_count")))
		for e in _segment(&"hold"):
			if e.get_meta(&"kind", &"") == &"elite":
				elite_seen = true
			if (e.get_meta(&"spawn_pos", e.global_position) as Vector3).z > 27.0:
				south_seen = true
		if hold_t > 4.0 and full_at < 0.0:
			_kill_some(&"hold", 2)
		elif full_at >= 0.0:
			_kill_segment(&"hold")
	u.data["hold_seconds"] = full_at
	u.data["hold_peak"] = hold_peak
	u.check(full_at >= 12.0 and full_at <= 16.0, "relay read bar filled in %.1f s (12-15 s beat)" % full_at)
	u.check(hold_peak <= 19, "relay defence peak alive %d <= 19" % hold_peak)
	u.check(elite_seen, "a XenoBrute joins the relay defence")
	u.check(south_seen, "defence enemies also come over the bridge from the south")
	u.check(mission.get("phase") == &"bell", "relay full -> bell phase")
	await u.frames(20)
	u.check(bool(bell.get("rung")) and absf(float(bell.call(&"swing_angle"))) > 1.0, "bell tolls and swings (%.1f deg)" % float(bell.call(&"swing_angle")))
	u.check((bell.get_node("BellLight") as OmniLight3D).light_energy > 1.0, "bell light on")
	u.check(mission.get("checkpoint_id") == &"relay", "checkpoint after the relay")
	u.data["shot_bell"] = await _save_evidence("bell_rung", Vector3(30, 1.7, 19.0), Vector3(30, 3.6, 8.0))
	_kill_segment(&"hold")
	await u.frames(int(60 * 3.0))
	u.check(mission.get("phase") == &"clear" and _alive_in(&"bank") + int(mission.call(&"_queued_count", &"bank")) > 0, "bank wave after the bell")
	await u.frames(60)
	var bank := _segment(&"bank")
	var on_bank := 0
	for e in bank:
		if (e.get_meta(&"spawn_pos", e.global_position) as Vector3).z > 27.0:
			on_bank += 1
	var queued_bank := int(mission.call(&"_queued_count", &"bank"))
	u.check(on_bank >= 4 and on_bank == bank.size() and on_bank + queued_bank == 10,
			"bank wave appears on the far (south) bank (%d/%d alive, %d queued)" % [on_bank, bank.size(), queued_bank])
	u.check(int(mission.call(&"alive_count")) <= 19, "alive <= 19")
	# ---- Death in the bank wave: restore at the relay checkpoint ----
	await _die_and_continue()
	u.check(bool(bell.get("rung")) and bool(mission.get("bridge_down")), "restore (relay): bell rung, bridge down")
	u.check(_alive_in(&"hold") == 0, "restore (relay): relay waves do not respawn")
	await u.frames(int(60 * 3.0))
	u.check(_alive_in(&"bank") + int(mission.call(&"_queued_count", &"bank")) == 10, "restore (relay): bank wave re-armed once (%d)" % (_alive_in(&"bank") + int(mission.call(&"_queued_count", &"bank"))))
	await u.frames(60)
	for i in 400:
		_kill_segment(&"bank")
		_kill_segment(&"bank2")
		_kill_segment(&"bank3")
		_kill_segment(&"bank4")
		_kill_segment(&"bank5")
		await u.frames(15)
		if mission.get("phase") != &"clear":
			break
	u.check(bool(mission.get("spawned_segments").has(&"bank3")) and bool(mission.get("spawned_segments").has(&"bank4")), "bank beats 2-4 came")
	u.check(mission.get("phase") == &"exit", "bank cleared -> exit step")
	_check_step(&"d54_m1_exit", door)
	await u.frames(int(60 * 2.2))
	u.check(bool(door.call(&"is_open")), "back door opened")
	var stats_out: Array = [{}]
	mission.connect(&"completed", func(s: Dictionary) -> void: stats_out[0] = s, CONNECT_ONE_SHOT)
	await _teleport(Vector3(30.0, 0, 9.0), Vector3(30.0, 1.5, 3.0))
	await _walk_to(Vector3(30.0, 0, 4.6), 0.4)
	await u.frames(10)
	var stats: Dictionary = stats_out[0]
	u.check(not stats.is_empty(), "walking into the back door completes the mission")
	var keys_ok := true
	for k in STAT_KEYS:
		if not stats.has(k):
			keys_ok = false
	u.check(keys_ok, "stats keys present")
	u.data["fixture_stats"] = stats


## The entrance promise: from the spawn, with the world marker and edge arrow hidden, the relay and
## the bell are inside the camera frustum and a ray from the eye reaches each without a wall.
func _entry_promise(relay: Node3D, bell: Node3D) -> void:
	var spawn: Transform3D = level.call(&"spawn_transform")
	await _teleport(spawn.origin, SPAWN_LOOK)
	var cam := player.get("camera") as Camera3D
	var hud: Node = game.get_node("HudLayer/Hud")
	var hidden: Array[CanvasItem] = []
	for n in hud.find_children("*", "CanvasItem", true, false):
		var name_s := String(n.name).to_lower()
		if (name_s.contains("marker") or name_s.contains("arrow") or name_s.contains("objective")) and (n as CanvasItem).visible:
			(n as CanvasItem).visible = false
			hidden.append(n)
	var v2hud := game.get_node_or_null("HudLayer/V2Hud")
	if v2hud != null:
		for n in v2hud.find_children("*", "CanvasItem", true, false):
			var name_s := String(n.name).to_lower()
			if (name_s.contains("marker") or name_s.contains("arrow") or name_s.contains("objective")) and (n as CanvasItem).visible:
				(n as CanvasItem).visible = false
				hidden.append(n)
	u.data["entry_hidden_hud"] = hidden.size()
	var space := player.get_world_3d().direct_space_state
	for pair in [["relay", relay, Vector3(0, 1.4, 0)], ["bell", bell, Vector3(0, -0.9, 0)]]:
		var p: Vector3 = (pair[1] as Node3D).global_position + (pair[2] as Vector3)
		var inside := not cam.is_position_behind(p)
		var sp := cam.unproject_position(p)
		inside = inside and Rect2(Vector2.ZERO, Vector2(root.size)).has_point(sp)
		var q := PhysicsRayQueryParameters3D.create(cam.global_position, p, 1, [player.get_rid()])
		var hit := space.intersect_ray(q)
		var visible_ray: bool = hit.is_empty() or (hit["collider"] as Node) == pair[1] or (pair[1] as Node).is_ancestor_of(hit["collider"] as Node)
		u.data["entry_%s_screen" % pair[0]] = [int(sp.x), int(sp.y)]
		u.check(inside, "entrance: %s inside the view (%s)" % [pair[0], str(sp)])
		u.check(visible_ray, "entrance: %s ray-visible from the eye (hit %s)" % [pair[0], str(hit.get("collider"))])
	var lv := _lights_in_view(cam)
	u.data["entry_lights_in_view"] = lv
	u.check(int(lv[0]) <= 32, "entrance lights in view %d <= 32" % int(lv[0]))
	await u.frames(3)
	u.data["shot_entry_no_arrow"] = await _save_evidence("entry_no_arrow", Vector3.INF, Vector3.INF)
	for n in hidden:
		n.visible = true
	await u.frames(2)
	u.data["shot_entry"] = await _save_evidence("entry", Vector3.INF, Vector3.INF)


# ================================================================ pilot

func _pilot_run() -> void:
	rng.seed = int(_arg("seed", "5401"))
	await _enter(true)
	mission.connect(&"completed", _on_pilot_completed)
	mission.connect(&"phase_changed", _on_pilot_phase)
	var wall0 := Time.get_ticks_msec()
	var peak := 0
	var trail: Array = []
	var sample_t := 0.0
	while true:
		await physics_frame
		var dt := 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		if _pilot_done:
			break
		if not bool(player.get("alive")) or bool(menus.call(&"v2_end_visible")):
			if not await _on_death():
				break
			continue
		if _game_t > 520.0 or float(Time.get_ticks_msec() - wall0) / 1000.0 > 540.0:
			u.data["stopped"] = "time cap (game %.0f s, phase %s)" % [_game_t, str(mission.get("phase"))]
			break
		peak = maxi(peak, int(mission.call(&"alive_count")))
		sample_t += dt
		if sample_t >= 1.0:
			sample_t = 0.0
			var tgt := objective.get("target") as Node3D
			var tgt_s := ""
			if tgt != null and is_instance_valid(tgt):
				tgt_s = "%s %s %s" % [String(tgt.name), str(tgt.get_meta(&"segment", &"")), str(tgt.global_position.snappedf(0.1))]
			trail.append([snappedf(_game_t, 0.1), str(player.global_position.snappedf(0.1)), String(mission.get("phase")),
					int(mission.call(&"alive_count")), tgt_s, int(float(player.get("health")))])
		_pilot(dt)
	intent.set(&"move", Vector2.ZERO)
	var stats: Dictionary = mission.get("stats")
	u.check(_pilot_done, "pilot completed the mission with real input")
	u.check(peak <= 19, "peak alive %d <= 19" % peak)
	u.check(_game_t >= 150.0, "pilot run time %.1f s >= 150 s" % _game_t)
	var result := {"completed": _pilot_done, "game_time": snappedf(_game_t, 0.1), "deaths": deaths, "peak_alive": peak,
		"phase_times": phase_times, "stats": stats}
	u.data["pilot"] = result
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
	result["trail"] = trail
	var f := FileAccess.open(ProjectSettings.globalize_path(EVIDENCE.path_join("pilot.json")), FileAccess.WRITE)
	f.store_string(JSON.stringify(result, " "))
	f.close()
	u.data["shot_pilot_end"] = await u.screenshot("m1_pilot_end")


var _pilot_done: bool = false


func _on_pilot_completed(_s: Dictionary) -> void:
	_pilot_done = true


func _on_pilot_phase(p: StringName) -> void:
	phase_times["%s@%d" % [String(p), deaths.size()]] = snappedf(_game_t, 0.1)


func _goal() -> Vector3:
	var ph: StringName = mission.get("phase")
	match ph:
		&"approach":
			if not bool(mission.get("gallery_entered")):
				return Vector3(10.0, 0, 34.5)
			if not bool(mission.get("lever").get("enabled")):
				var t := objective.get("target") as Node3D
				return t.global_position if t != null and is_instance_valid(t) else LEVER_STAND
			return LEVER_STAND
		&"bridge":
			return LEVER_STAND
		&"relay":
			var info: Dictionary = mission.call(&"objective_info")
			if info.get("id") == &"d54_m1_cross":
				var t := info.get("target") as Node3D
				return t.global_position if t != null and is_instance_valid(t) else RELAY_STAND
			return RELAY_STAND
		&"hold", &"bell":
			return RELAY_STAND
		&"clear":
			var t := objective.get("target") as Node3D
			return t.global_position if t != null and is_instance_valid(t) else Vector3(30, 0, 30)
		&"exit":
			return Vector3(30.0, 0, 4.4)
	return Vector3.INF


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
	var ph: StringName = mission.get("phase")
	var goal := _goal()
	# Fight the pack in the gallery before the lever; hold the relay while it fills.
	var hold := ph == &"hold" and _flat(goal).distance_to(_flat(player.global_position)) < 3.0
	var waiting := ph == &"bridge" or ph == &"bell"
	var threat := _nearest_visible(enemies)
	if threat != null:
		if threat != _target:
			_target = threat
			_target_seen_at = _game_t
			_aim_offset = Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * deg_to_rad(AIM_ERR_DEG)
		var d := player.global_position.distance_to(threat.global_position)
		var on := _aim_at(threat.call(&"aim_point"), dt, true)
		if _game_t - _target_seen_at >= REACTION_S:
			if d <= MELEE_RANGE:
				intent.melee = true
			elif on and d <= FIRE_RANGE:
				intent.fire = true
		if goal != Vector3.INF and not hold and not waiting and not (ph == &"approach" and d < 12.0 and bool(mission.get("gallery_entered"))):
			_walk_to_goal(goal, dt, false)
	else:
		_target = null
		if goal != Vector3.INF and not hold and not waiting:
			_walk_to_goal(goal, dt, true)
		elif not enemies.is_empty():
			var best: Node3D = enemies[0]
			for e in enemies:
				if e.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position):
					best = e
			_aim_at(best.call(&"aim_point"), dt, false)
	_weapons_upkeep()
	if ph == &"approach" and bool(mission.get("gallery_entered")):
		_maybe_interact(mission.get("lever"))
	elif ph == &"relay":
		_maybe_interact(mission.get("relay"))
	_unstick(dt)


func _alive_enemies() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for e in level.get_node("Enemies").get_children():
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
		var q := PhysicsRayQueryParameters3D.create(eye, e.call(&"aim_point"), 1, [player.get_rid()])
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
	var want_pitch := atan2(to.y, Vector2(to.x, to.z).length()) + (_aim_offset.y if with_error else 0.0)
	var dy := wrapf(want_yaw - player.rotation.y, -PI, PI)
	var dp := want_pitch - float(player.get("pitch"))
	var step := deg_to_rad(TURN_DEG_S) * dt
	intent.look += Vector2(-clampf(dy, -step, step), -clampf(dp, -step, step))
	return absf(dy) < deg_to_rad(4.0) and absf(dp) < deg_to_rad(5.0)


func _nav_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var nav: RID = player.get_world_3d().navigation_map
	return NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, a),
			NavigationServer3D.map_get_closest_point(nav, b), true)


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
		if Vector2(wp.x - player.global_position.x, wp.z - player.global_position.z).length() >= 0.9:
			break
		if _path_i + 1 < _path.size() and not _clear(player.global_position, _path[_path_i + 1]) \
				and Vector2(wp.x - player.global_position.x, wp.z - player.global_position.z).length() >= 0.3:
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
		var q := PhysicsRayQueryParameters3D.create(a + Vector3(0, h, 0), b + Vector3(0, h, 0), 1, [player.get_rid()])
		if not space.intersect_ray(q).is_empty():
			return false
	return true


func _defend(enemies: Array[Node3D]) -> void:
	for e in enemies:
		var kind: Variant = e.get(&"_telegraph_kind")
		var id := e.get_instance_id()
		if kind == null or kind == &"":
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
			var local := Basis(Vector3.UP, player.rotation.y).inverse() * Vector3(away.x, 0, away.z).normalized()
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


func _maybe_interact(node: Node3D) -> void:
	if node == null or _interact_cd > 0.0:
		return
	var radius_v: Variant = node.get(&"interact_radius")
	var radius: float = float(radius_v) if radius_v != null else 3.0
	if _flat(player.global_position).distance_to(_flat(node.global_position)) > radius - 0.3:
		return
	_aim_at(node.call(&"aim_point"), 1.0 / 60.0, false)
	if player.call(&"interact_target") == node:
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
	var near: Array = []
	for e in _alive_enemies():
		if e.global_position.distance_to(player.global_position) < 14.0:
			near.append("%s %s %s" % [str(e.get_meta(&"kind", &"")), str(e.get_meta(&"segment", &"")), str(e.global_position.snappedf(0.1))])
	deaths.append({"t": snappedf(_game_t, 0.1), "pos": str(player.global_position.snappedf(0.1)), "phase": String(mission.get("phase")),
		"near": near, "killer": str(game.get("last_killer"))})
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
	mission = level.get_node("Mission")
	if mode == "pilot" and not mission.is_connected(&"completed", _on_pilot_completed):
		mission.connect(&"completed", _on_pilot_completed)
		mission.connect(&"phase_changed", _on_pilot_phase)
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
	u.check(info.get("id") == id and objective.get("step_id") == id,
			"%s is the current objective (mission %s / state %s)" % [id, str(info.get("id")), str(objective.get("step_id"))])
	u.check(not String(objective.get("text")).is_empty() and String(objective.get("text")) == String(info.get("text")),
			"%s objective text on the HUD (%s)" % [id, String(objective.get("text"))])
	u.check(target != null and info.get("target") == target and objective.get("target") == target, "%s objective target is the real node" % id)
	if target != null:
		var marker: Vector3 = objective.call(&"target_position")
		u.check(_flat(marker).distance_to(_flat(target.global_position)) <= 0.5, "%s world marker on the target" % id)


func _lights_in_view(cam: Camera3D) -> Array:
	var planes := cam.get_frustum()
	var in_view := 0
	var total := 0
	for node in level.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light is DirectionalLight3D or not light.is_visible_in_tree() or light.light_energy <= 0.0:
			continue
		total += 1
		var r := float(light.get(&"omni_range")) if light is OmniLight3D else float(light.get(&"spot_range"))
		if light.distance_fade_enabled and cam.global_position.distance_to(light.global_position) > light.distance_fade_begin + light.distance_fade_length:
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


## Screenshot from `eye` looking at `look` (INF = current view), copied into the evidence folder.
func _save_evidence(shot_name: String, eye: Vector3, look: Vector3) -> String:
	if eye != Vector3.INF:
		await _teleport(eye - Vector3(0, 1.6, 0), look)
	await u.frames(3)
	var path: String = await u.screenshot("m1_" + shot_name)
	if path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
		DirAccess.copy_absolute(path, ProjectSettings.globalize_path(EVIDENCE.path_join(shot_name + ".png")))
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


func _walk_for(dir: Vector2, seconds: float) -> void:
	for i in int(seconds * 60.0):
		intent.set(&"move", dir)
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)


func _walk_to(to: Vector3, radius: float) -> void:
	for i in 900:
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
	player = game.get("player")
	intent = player.get("intent")
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	menus.call(&"hide_all")


func _segment(segment: StringName) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for e in level.get_node("Enemies").get_children():
		if e.get_meta(&"segment", &"") == segment and e.has_method(&"is_alive") and bool(e.call(&"is_alive")):
			out.append(e as Node3D)
	return out


func _alive_in(segment: StringName) -> int:
	return _segment(segment).size()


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


func _kill_segment(segment: StringName) -> void:
	for e in _segment(segment):
		_kill(e)


func _clear_north() -> void:
	for i in 40:
		for seg in [&"rim", &"bridgehead", &"gallery_wake"]:
			_kill_segment(seg)
		await u.frames(10)
		if bool(mission.call(&"_north_clear")):
			return


func _kill_some(segment: StringName, n: int) -> void:
	var done := 0
	for e in _segment(segment):
		if done >= n:
			return
		_kill(e)
		done += 1
