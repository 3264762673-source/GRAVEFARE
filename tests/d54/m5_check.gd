extends SceneTree
## D54-M5 "黎明撤离" check (docs/execution/D54-M5.md). Rendered (no --headless), 1280x720.
##   fixture: engine-cli check run --project <wt> --script <wt>/tests/d54/m5_check.gd --label D54-M5
##            --resolution 1280x720 --timeout 600 -- mode=fixture
##     Enters D54Dawn.tscn through the real GameRoot (start_level) and checks: contract, load stager,
##     cold first frame, lights in view <= 32, the belfry and the cart seen from the overlook (rays),
##     objective chain (id / HUD text / real target node / world marker), the core cradle (cart
##     lights on, lever unlocks, east gate opens), the lever (bridge lowers, horde crosses), repeated
##     E with no side effect, death + restore_checkpoint (core stays loaded, lever stays down,
##     bridge stays lowered, enemies reset, spent waves do not repeat), the PROMISE (board with
##     >= 5 live enemies: the cart leaves, the leaf drops, completed fires, stats keys, belfry
##     hidden at the end), and leaving the deck brakes the cart. Fixtures teleport the marine
##     (invulnerable) and kill enemies through CombatRules.resolve.
##     Screenshots (copied to docs/execution/D54-M5/): entry, entry_annotated, bridge_before,
##     bridge_after, cart_lit, ride, ride_end.
##   pilot:   ... --label D54-M5-pilot -- mode=pilot [route=yard|wing] [seed=<n>]
##     Real input only (writes player.intent: move / look / fire / melee / reload / block / dodge /
##     interact; no teleports, no health edits, no completion calls). Follows the objective target
##     (route=wing walks the wing gallery first). Deaths: the real 从检查点继续 button (max 3).
##     Writes docs/execution/D54-M5/pilot_<route>.json.
## Prints D54_M5_RESULT mode=<mode> checks=C failures=F.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d54/m5_dawn/D54Dawn.tscn"
const DEFAULT_EVIDENCE := "res://docs/execution/D54-M5"
const STAT_KEYS: Array[String] = [
	"mission_id", "time", "kills", "melee_kills", "damage_taken", "armor_gained", "peak_alive", "seed",
]
const REACTION_S := 0.25
const AIM_ERR_DEG := 1.5
const TURN_DEG_S := 540.0
const DEFENCE_P := 0.75
const FIRE_RANGE := 40.0
const MELEE_RANGE := 2.4
const MAX_DEATHS := 3
## Clear the mound (x <= 7.5, north face z = -6.65) and the crate at (8, -13).
const BOARD_EAST_NORTH := Vector3(10.0, 0.0, -8.5)
const BOARD_EAST_SOUTH := Vector3(9.5, 0.0, 0.65)
const BOARD_TURN_RADIUS := 0.75

var u: Util
var game: Node
var menus: Node
var evidence_dir: String = DEFAULT_EVIDENCE
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var cart: Node3D
var objective: Node
var mode: String = "fixture"
var done_stats: Dictionary = {}
var rng := RandomNumberGenerator.new()
var route: String = ""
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
var _wing_stage: int = 0
var _board_stage: int = -1
var _board_approach_leg: int = 0
var _board_trace: Array[Dictionary] = []
var _last_board_waypoint: Vector3 = Vector3.INF
var deaths: Array = []
var peak_alive: int = 0
var step_times: Dictionary = {}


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
	evidence_dir = _arg("evidence", DEFAULT_EVIDENCE)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	if mode == "pilot":
		await _pilot_run()
	else:
		await _fixture_run()
	u.finish("D54_M5_RESULT mode=%s" % mode)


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
	cart = level.get_node("Track/Cart")
	player = game.get("player")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	done_stats = {}
	mission.connect(&"completed", func(s: Dictionary) -> void: done_stats = s)


# ================================================================ fixture


func _fixture_run() -> void:
	await _enter(true)
	player.set(&"invulnerable", true)
	u.check(String(level.get("level_id")) == "d54_dawn" and int(level.get("chapter")) == 4, "level_id d54_dawn, chapter 4")
	u.check(bool(game.get("v2_mode")), "runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	u.check(float(u.data.get("entry_max_gap_ms", 9999.0)) <= 500.0, "cold entry frames <= 500 ms (max %.1f)" % float(u.data.get("entry_max_gap_ms", -1.0)))
	await u.frames(60)
	u.check(bool(level.get_node("LoadStager").call(&"is_done")), "load stager revealed every staged node")
	u.check(int(mission.call(&"segment_alive", &"yard")) >= 5, "yard route: feeding pack round the fountain (%d)" % int(mission.call(&"segment_alive", &"yard")))
	u.check(int(mission.call(&"segment_alive", &"wing")) >= 3, "wing route: spitters on the wing gallery (%d)" % int(mission.call(&"segment_alive", &"wing")))
	# Overlook view: lights, belfry and cart visible, both ways down in front.
	var cam := player.get("camera") as Camera3D
	var lv: Array = _lights_in_view(cam)
	u.data["entry_lights_in_view"] = lv
	u.check(int(lv[0]) <= 32, "lights in view at the spawn %d <= 32" % int(lv[0]))
	var eye: Vector3 = player.call(&"eye_position")
	u.check(bool(mission.call(&"belfry_visible_from", eye)), "belfry (M1 bell tower) visible from the overlook")
	var bell := level.get_node("Belfry/Bell") as Node3D
	u.check(not cam.is_position_behind(bell.global_position), "belfry in front of the spawn camera")
	u.check(_clear_line(eye, cart.global_position + Vector3(0, 2.0, 0)), "cart visible from the overlook")
	u.data["shot_entry"] = await _save_evidence("entry")
	u.data["entry_marks"] = await _annotate_entry()
	var socket := level.get_node("Interact/CoreSocket") as Node3D
	var lever := level.get_node("Interact/BridgeLever") as Node3D
	var bridge := level.get_node("Bridge") as Node3D
	var leaf := level.get_node("Bridge/Leaf") as Node3D
	var board := level.get_node("Track/Cart/BoardPoint") as Node3D
	_check_step(&"m5_core", socket)
	u.check(not bool(lever.get("enabled")) and String(lever.call(&"interact_prompt")).is_empty(), "bridge lever locked before the core is aboard")
	u.check(absf(bridge.rotation.x - PI * 0.5) < 0.05, "drawbridge starts raised (upright against the gate)")
	u.check(not (level.get_node("Track/Cart/Headlights") as Node3D).visible, "cart lights off before the core")
	u.data["shot_bridge_before"] = await _shot_at("bridge_before", Vector3(4.0, 0, -12.0), Vector3(0, 2.0, -30.0))

	# ---------- Beat 2: core aboard ----------
	var t := await _interact(socket.global_position + Vector3(1.6, 0.05, 0.6), socket.global_position + Vector3(0, 0.9, 0))
	u.check(t == socket, "E target on the platform is the core cradle")
	await u.frames(4)
	u.check(bool(mission.get("core_loaded")) and bool(socket.get("used")), "core loaded into the cart (E at the cart rear)")
	u.check((level.get_node("Track/Cart/Headlights") as Node3D).visible, "cart lights on: the cart becomes the landmark")
	u.check(not bool(lever.get("enabled")), "bridge lever stays locked while the east squad comes (guarded)")
	u.check(String(mission.get("checkpoint_id")) == "core" and bool(mission.call(&"has_checkpoint")), "checkpoint CP_Core saved")
	_check_step(&"m5_lever", lever)
	await u.frames(30)
	u.check(bool((level.get_node("Gates/GateE/Shutter")).call(&"is_moving")) or bool((level.get_node("Gates/GateE/Shutter")).call(&"is_open")), "east gate opens (contest at the lever) before its squad steps out")
	var t2 := await _interact(socket.global_position + Vector3(1.6, 0.05, 0.6), socket.global_position + Vector3(0, 0.9, 0))
	u.check(t2 == null or String(socket.call(&"interact_prompt")).is_empty(), "cradle offers no prompt once loaded")
	u.check(String(mission.call(&"current_step")) == "m5_lever", "repeated E at the cradle: no side effect")
	u.data["shot_cart_lit"] = await _shot_at("cart_lit", Vector3(6.0, 0, 4.0), cart.global_position + Vector3(0, 1.5, 0))
	await u.frames(200)
	u.check(int(mission.call(&"segment_alive", &"lever")) >= 4 and not bool(lever.get("enabled")), "east squad out (%d), lever locked" % int(mission.call(&"segment_alive", &"lever")))
	_check_step(&"m5_lever", lever)
	_kill_all()
	await u.frames(10)
	u.check(bool(lever.get("enabled")) and not String(lever.call(&"interact_prompt")).is_empty(), "lever unlocks once the east squad is down")

	# ---------- Death before the lever: CP_Core restore ----------
	var east_before := int(mission.call(&"segment_alive", &"lever")) + int(mission.call(&"queued_count"))
	await _die_and_continue()
	u.check(bool(mission.get("core_loaded")) and bool(socket.get("used")), "CP_Core restore: core stays aboard")
	u.check(not bool(lever.get("used")), "CP_Core restore: lever not pulled, not locked forever")
	u.check(int(mission.call(&"segment_alive", &"yard")) == 0 and int(mission.call(&"segment_alive", &"wing")) == 0, "CP_Core restore: opening packs do not respawn")
	await u.frames(260)
	u.data["east_after_restore"] = int(mission.call(&"segment_alive", &"lever"))
	u.check(int(mission.call(&"segment_alive", &"lever")) <= 6, "CP_Core restore: lever squad re-armed once (%d, before %d)" % [int(mission.call(&"segment_alive", &"lever")), east_before])
	_kill_all()
	await u.frames(6)
	u.check(bool(lever.get("enabled")), "CP_Core restore: lever usable after the re-armed squad")

	# ---------- Lever: bridge lowers, horde crosses ----------
	var t3 := await _interact(lever.global_position + Vector3(0, 0.05, 1.6), lever.global_position + Vector3(0, 1.0, 0))
	u.check(t3 == lever, "E target at the gate is the bridge lever")
	await u.frames(4)
	u.check(bool(lever.get("used")) and bool(mission.get("lever_pulled")), "lever pulled")
	u.check(String(mission.get("checkpoint_id")) == "bridge", "checkpoint CP_Bridge saved")
	_check_step(&"m5_bridge", leaf)
	var t4 := await _interact(lever.global_position + Vector3(0, 0.05, 1.6), lever.global_position + Vector3(0, 1.0, 0))
	u.check(t4 == null or String(lever.call(&"interact_prompt")).is_empty(), "repeated E at the lever: no prompt, no side effect")
	for i in 900:
		await physics_frame
		if bool(mission.get("bridge_down")):
			break
	u.check(bool(mission.get("bridge_down")) and absf(bridge.rotation.x) < 0.05, "drawbridge lowered across the moat (rot %.2f)" % bridge.rotation.x)
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(0, 3, -29), Vector3(0, -3, -29), 1)
	var hit := space.intersect_ray(q)
	u.check(not hit.is_empty() and absf((hit["position"] as Vector3).y) < 0.3, "bridge deck walkable over the moat (hit y %s)" % str(hit.get("position", "none")))
	u.data["shot_bridge_after"] = await _shot_at("bridge_after", Vector3(4.0, 0, -12.0), Vector3(0, 0.5, -30.0))
	_check_step(&"m5_board", cart)
	await u.frames(240)
	u.check(int(mission.call(&"segment_alive", &"horde")) >= 6, "horde crosses the lowered bridge (%d)" % int(mission.call(&"segment_alive", &"horde")))
	var crossing := false
	for e in _alive_enemies():
		if e.global_position.z > -36.0 and e.global_position.z < -20.0:
			crossing = true
	for i in 300:
		if crossing:
			break
		await physics_frame
		for e in _alive_enemies():
			if e.global_position.z > -34.0 and e.global_position.z < -20.0:
				crossing = true
	u.check(crossing, "horde enemies walk onto the bridge / through the gate")

	# ---------- Death after the lever: CP_Bridge restore ----------
	await _die_and_continue()
	u.check(bool(lever.get("used")) and bool(mission.get("bridge_down")) and absf(bridge.rotation.x) < 0.05, "CP_Bridge restore: lever stays down, bridge stays lowered")
	u.check(not bool(cart.call(&"is_running")) and absf(float(cart.get("progress_m")) - float(cart.get("start_progress_m"))) < 0.05, "CP_Bridge restore: cart waits at the platform")
	await u.frames(240)
	var horde_n := int(mission.call(&"segment_alive", &"horde"))
	u.check(horde_n >= 6 and horde_n <= 11 and int(mission.call(&"segment_alive", &"lever")) == 0, "CP_Bridge restore: horde re-armed once, lever squad not repeated (%d)" % horde_n)

	# ---------- Promise: board with >= 5 live enemies ----------
	await u.frames(120)
	var live_before := int(mission.call(&"alive_count"))
	u.data["alive_when_boarding"] = live_before
	u.check(live_before >= 5, "promise setup: %d live enemies when boarding (>= 5)" % live_before)
	await _teleport(board.global_position + Vector3(0, 0.1, 0), board.global_position + Vector3(0, 1.5, -10))
	u.check(bool(mission.call(&"is_aboard")), "standing on the rear deck counts as aboard")
	for i in 400:
		await physics_frame
		if bool(mission.get("departed")):
			break
	u.check(bool(mission.get("departed")), "cart departs after the boarding hold")
	u.check(int(mission.get("alive_at_departure")) >= 5, "cart departs with %d live enemies (>= 5)" % int(mission.get("alive_at_departure")))
	_check_step(&"m5_ride", level.get_node("Track/Exit") as Node3D)
	u.check(bool(player.get("invulnerable")), "riding is a safe zone (marine immune)")
	# Leaving the deck brakes the cart; climbing back resumes it.
	await u.frames(90)
	u.data["shot_ride"] = await _save_evidence("ride")
	var side: Vector3 = cart.global_position + (cart.global_basis.x * 3.0)
	await _teleport(Vector3(side.x, 0.0, side.z), cart.global_position)
	await u.frames(120)
	u.check(not bool(cart.call(&"is_running")), "leaving the deck brakes the cart (no completion without the marine)")
	await _teleport((level.get_node("Track/Cart/BoardPoint") as Node3D).global_position + Vector3(0, 0.1, 0), cart.global_position + Vector3(0, 1.5, 0) - cart.global_basis.z * 10.0)
	var held_enemies := 0
	var leaf_fell := false
	for i in 3000:
		await physics_frame
		if not leaf_fell and bool(mission.get("bridge_fallen")):
			leaf_fell = true
		if not done_stats.is_empty():
			break
		var bp := (level.get_node("Track/Cart/BoardPoint") as Node3D).global_position
		if player.global_position.distance_to(bp) > 2.5:
			await _teleport(bp + Vector3(0, 0.1, 0), cart.global_position + Vector3(0, 1.5, 0) - cart.global_basis.z * 10.0)
		for e in _alive_enemies():
			if e.get(&"target") != null:
				held_enemies += 1
	u.check(leaf_fell and (leaf as Node3D).rotation.x < -0.5, "bridge leaf drops into the moat behind the cart (%.2f)" % (leaf as Node3D).rotation.x)
	u.check(held_enemies == 0, "no enemy targets the rider during the departure")
	u.check(not done_stats.is_empty(), "PROMISE: completed fires with live enemies left behind")
	u.check(int(mission.call(&"alive_count")) >= 5, "enemies still alive at the end (%d)" % int(mission.call(&"alive_count")))
	for k in STAT_KEYS:
		u.check(done_stats.has(k), "stats key %s" % k)
	u.check(bool(done_stats.get("belfry_hidden", false)), "belfry out of sight at the end (cutting hides it)")
	u.check(float(cart.get("progress_m")) >= float(level.get_node("Track/Exit").get_meta(&"progress_m")) - 0.1, "cart drove out to the exit marker")
	u.data["done_stats"] = done_stats
	u.data["shot_ride_end"] = await _save_evidence("ride_end")
	_check_step(&"done", null)


# ================================================================ pilot


func _pilot_run() -> void:
	route = _arg("route", "yard")
	rng.seed = int(_arg("seed", "5405"))
	var board_only := _arg("board_only", "0") == "1"
	_board_stage = -1
	_board_trace.clear()
	await _enter(true)
	var wall0 := Time.get_ticks_msec()
	var last_step := &""
	while true:
		await physics_frame
		var dt := 1.0 / float(Engine.physics_ticks_per_second)
		_game_t += dt
		if not done_stats.is_empty():
			break
		if not bool(player.get("alive")) or bool(menus.call(&"v2_end_visible")):
			if not await _on_death():
				break
			continue
		if _game_t > 560.0 or float(Time.get_ticks_msec() - wall0) / 1000.0 > 570.0:
			u.data["stopped"] = "time cap (game %.0f s)" % _game_t
			break
		peak_alive = maxi(peak_alive, int(mission.call(&"alive_count")))
		var step: StringName = mission.call(&"current_step")
		if step != last_step:
			last_step = step
			step_times[String(step)] = snappedf(_game_t, 0.1)
		_pilot(dt)
	intent.set(&"move", Vector2.ZERO)
	u.data["pilot_end_pos"] = str(player.global_position.snappedf(0.1))
	u.data["pilot_end_aboard"] = bool(mission.call(&"is_aboard"))
	u.data["pilot_end_board_time"] = float(mission.get("board_time"))
	var stats: Dictionary = mission.get("stats")
	u.check(not done_stats.is_empty(), "pilot (%s) completed the mission with real input" % route)
	if not board_only:
		u.check(_game_t >= 150.0, "pilot run lasts >= 2.5 min (%.0f s)" % _game_t)
	u.check(peak_alive <= 22, "peak alive %d <= 22" % peak_alive)
	var result := {
		"route": route,
		"completed": not done_stats.is_empty(),
		"game_time": snappedf(_game_t, 0.1),
		"deaths": deaths,
		"peak_alive": peak_alive,
		"alive_at_departure": stats.get("alive_at_departure", -1),
		"step_times": step_times,
		"board_trace": _board_trace,
		"stats": stats,
	}
	u.data["pilot"] = result
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(evidence_dir))
	var f := FileAccess.open(ProjectSettings.globalize_path(evidence_dir.path_join("pilot_%s.json" % route)), FileAccess.WRITE)
	f.store_string(JSON.stringify(result, " "))
	f.close()
	u.data["shot_pilot_end"] = await u.screenshot("m5_pilot_%s_end" % route)


func _goal_node() -> Node3D:
	var step: StringName = mission.call(&"current_step")
	if route == "wing" and step == &"m5_core" and _wing_stage < 3:
		var names := ["Waypoints/WingTop", "Waypoints/WingLanding", "Waypoints/WingFoot"]
		var mark := level.get_node(names[_wing_stage]) as Node3D
		if player.global_position.distance_to(mark.global_position) < 2.0:
			_wing_stage += 1
		return mark
	var t: Node3D = objective.get("target") as Node3D
	if step == &"m5_lever" and not bool(level.get_node("Interact/BridgeLever").get("enabled")):
		# "清掉桥闸旁的异种": fight the squad in the open yard instead of waiting in the lever corner.
		return null
	if step == &"m5_board":
		# Like a player: up a platform ramp first, then step onto the cart's rear deck.
		if player.global_position.y < 0.9:
			return level.get_node("Waypoints/PlatformTop") as Node3D
		return level.get_node("Track/Cart/BoardPoint") as Node3D
	if step == &"m5_bridge":
		# The bridge is coming down: hold at the lever (the horde will come between him and the cart).
		return level.get_node("Interact/BridgeLever") as Node3D
	return t if t != null and is_instance_valid(t) else null


func _pilot(dt: float) -> void:
	intent.move = Vector2.ZERO
	intent.fire = false
	intent.block = false
	intent.sprint = false
	_interact_cd = maxf(0.0, _interact_cd - dt)
	if bool(player.get("locked")):
		return
	var step: StringName = mission.call(&"current_step")
	if route.is_empty():
		# The campaign runner seeds each level independently; use both sides of the south ramp.
		route = "wing" if rng.seed % 2 == 1 else "yard"
	if step != &"m5_board":
		_board_stage = -1
		_board_approach_leg = 0
		_last_board_waypoint = Vector3.INF
	if step == &"m5_ride":
		# Aboard: stay put on the deck (move toward the board point if sliding off).
		var bp := (level.get_node("Track/Cart/BoardPoint") as Node3D).global_position
		if _flat(bp).distance_to(_flat(player.global_position)) > 0.8:
			_steer_direct(bp)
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
	if step == &"m5_board":
		goal = _board_goal_position()
		_last_board_waypoint = goal
	# Like a player: at a usable lever / cradle, use it first instead of turning to a circling flyer.
	if goal_node != null and goal_node.has_method(&"interact_prompt") and not String(goal_node.call(&"interact_prompt")).is_empty() and _flat(player.global_position).distance_to(_flat(goal)) <= 2.4:
		_aim_at(goal + Vector3(0, 1.0, 0), dt, false)
		if _interact_cd <= 0.0 and player.call(&"interact_target") == goal_node:
			intent.interact = true
			_interact_cd = 0.8
		return
	var approaching_ramp := step == &"m5_board" and _board_stage == 0
	var boarding := step == &"m5_board" and _board_stage >= 2
	# Aboard during the boarding hold: stand still and only shoot (moving can step off the deck).
	var hold_still := step == &"m5_board" and bool(mission.call(&"is_aboard"))
	var near_goal := goal != Vector3.INF and _flat(goal).distance_to(_flat(player.global_position)) < (0.6 if boarding or approaching_ramp else 1.2)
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
		if goal != Vector3.INF and not near_goal and not hold_still:
			if boarding or approaching_ramp:
				_steer_direct(goal)
			else:
				_walk_to_goal(goal, dt, false)
	else:
		_target = null
		if goal != Vector3.INF and not near_goal and not hold_still:
			if boarding or approaching_ramp:
				_steer_direct(goal)
			else:
				_walk_to_goal(goal, dt, true)
		elif not enemies.is_empty() and step != &"m5_board":
			var best: Node3D = enemies[0]
			for e in enemies:
				if e.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position):
					best = e
			if best.global_position.distance_to(player.global_position) < 25.0:
				_walk_to_goal(best.global_position, dt, true)
	_weapons_upkeep()
	if goal_node != null and goal_node.has_method(&"interact_prompt"):
		_maybe_interact(goal_node)
	if hold_still:
		intent.move = Vector2.ZERO
	elif approaching_ramp:
		# Do not let a stale/random unstick input cut across the north face.
		_unstick_left = 0.0
		_stuck_t = 0.0
		_stuck_pos = player.global_position
	else:
		_unstick(dt)


func _board_goal_position() -> Vector3:
	var approach_x := -4.0 if route == "wing" else 4.0
	# Cross the low end (z = 0.5) before the fountain blocker (z >= 1.3).
	var ramp_foot := Vector3(approach_x, 0.0, BOARD_EAST_SOUTH.z)
	var top: Node3D = level.get_node("Waypoints/PlatformTop")
	var board: Node3D = level.get_node("Track/Cart/BoardPoint")
	var side_sign := -1.0 if route == "wing" else 1.0
	# Do not drive straight into the cart's rear collision face. From the mound top, walk
	# around the corresponding rear corner first, then cut inward onto the actual rear deck.
	var rear_corner := Vector3(side_sign * 2.1, top.global_position.y, -6.25)
	var deck_entry := board.global_transform * Vector3(side_sign * 0.9, 0.0, -0.2)
	if _board_stage < 0:
		_set_board_stage(0)
	if _board_stage == 0:
		var pos := Vector3(player.global_position.x, 0.0, player.global_position.z)
		if _board_approach_leg == 0:
			if pos.z < BOARD_EAST_NORTH.z and pos.distance_to(BOARD_EAST_NORTH) > BOARD_TURN_RADIUS:
				return BOARD_EAST_NORTH
			if pos.z < 0.0 and pos.x < BOARD_EAST_NORTH.x - BOARD_TURN_RADIUS:
				# If knocked toward the north face, move east before turning south.
				return Vector3(BOARD_EAST_NORTH.x, 0.0, pos.z)
			_board_approach_leg = 1
		if _board_approach_leg == 1:
			if pos.distance_to(BOARD_EAST_SOUTH) > BOARD_TURN_RADIUS and pos.z < 0.35:
				return BOARD_EAST_SOUTH
			_board_approach_leg = 2
		if pos.distance_to(ramp_foot) <= 1.6:
			_set_board_stage(1)
		else:
			return ramp_foot
	if _board_stage == 1:
		if player.global_position.y >= 0.9 and _flat(player.global_position).distance_to(_flat(top.global_position)) <= 1.6:
			_set_board_stage(2)
		else:
			return top.global_position
	if _board_stage == 2:
		if _flat(player.global_position).distance_to(_flat(rear_corner)) <= 0.8:
			_set_board_stage(3)
		else:
			return rear_corner
	if _board_stage == 3:
		if bool(mission.call(&"is_aboard")):
			_set_board_stage(4)
		else:
			return deck_entry
	if _board_stage >= 2 and player.global_position.y < 0.7 and not bool(mission.call(&"is_aboard")):
		_set_board_stage(0)
		_board_approach_leg = 0
		return _board_goal_position()
	return board.global_position


func _set_board_stage(stage: int) -> void:
	if _board_stage == stage:
		return
	_board_stage = stage
	_board_trace.append({
		"stage": stage,
		"game_time": snappedf(_game_t, 0.1),
		"position": str(player.global_position.snappedf(0.1)),
	})


func _steer_direct(goal: Vector3) -> void:
	var flat := Vector3(goal.x - player.global_position.x, 0, goal.z - player.global_position.z)
	if flat.length() < 0.2:
		return
	var local := Basis(Vector3.UP, player.rotation.y).inverse() * flat.normalized()
	intent.move = Vector2(local.x, -local.z).limit_length(1.0) * clampf(flat.length(), 0.35, 1.0)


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
	return NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, a), NavigationServer3D.map_get_closest_point(nav, b), true)


func _walk_to_goal(goal: Vector3, dt: float, face_path: bool) -> void:
	_path_age += dt
	if _path.is_empty() or _path_goal.distance_to(goal) > 1.5 or _path_age > 1.5:
		_path = _nav_path(player.global_position, goal)
		_path_i = 1
		_path_goal = goal
		_path_age = 0.0
	var next := goal
	while _path_i < _path.size():
		var wp := _path[_path_i]
		if Vector2(wp.x - player.global_position.x, wp.z - player.global_position.z).length() >= 0.9 or absf(wp.y - player.global_position.y) >= 1.2:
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


func _maybe_interact(target: Node3D) -> void:
	if _interact_cd > 0.0 or _flat(player.global_position).distance_to(_flat(target.global_position)) > 2.4:
		return
	_aim_at(target.global_position + Vector3(0, 1.0, 0), 1.0 / 60.0, false)
	if player.call(&"interact_target") == target:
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
	deaths.append({ "t": snappedf(_game_t, 0.1), "pos": str(player.global_position.snappedf(0.1)), "step": String(mission.call(&"current_step")) })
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
	cart = level.get_node("Track/Cart")
	player = game.get("player")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	if not mission.is_connected(&"completed", _on_completed):
		mission.connect(&"completed", _on_completed)
	_path = PackedVector3Array()
	_target = null
	return true


func _on_completed(s: Dictionary) -> void:
	done_stats = s


# ================================================================ helpers


func _check_step(id: StringName, target: Node3D) -> void:
	objective.call(&"_refresh_mission")
	var info: Dictionary = mission.call(&"objective_info")
	u.check(info.get("id") == id and objective.get("step_id") == id, "%s is the current objective (mission %s / state %s)" % [id, str(info.get("id")), str(objective.get("step_id"))])
	u.check(not String(objective.get("text")).is_empty() and String(objective.get("text")) == String(info.get("text")), "%s objective text on the HUD (%s)" % [id, String(objective.get("text"))])
	u.check(info.get("target") == target and objective.get("target") == target, "%s objective target is the real node" % id)
	if target != null:
		var marker: Vector3 = objective.call(&"target_position")
		u.check(_flat(marker).distance_to(_flat(target.global_position)) <= 0.6, "%s world marker on the target" % id)


func _clear_line(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(b) < 3.5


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


## Entry image annotations: projected labels on a temporary overlay (entry_annotated.png).
func _annotate_entry() -> Dictionary:
	var cam := player.get("camera") as Camera3D
	var marks: Array = [
		["去哪：运输车车尾（送芯）", level.get_node("Interact/CoreSocket") as Node3D, Vector3(0, 1.6, 0)],
		["远景：第一关钟楼", level.get_node("Belfry/Top") as Node3D, Vector3(0, 4.0, 0)],
		["危险：喷泉旁的异种群", level.get_node("SpawnPoints/YardPack_0") as Node3D, Vector3(0, 1.8, 0)],
		["危险：侧楼高处吐酸异种", level.get_node("SpawnPoints/WingSpitter_0") as Node3D, Vector3(0, 2.2, 0)],
		["第一步A：下坡穿庭院", level.get_node("Generated/Navigation/Geometry/Overlook/YardRamp") as Node3D, Vector3(0, 0.8, 0)],
		["第一步B：走侧楼屋廊", level.get_node("Waypoints/WingTop") as Node3D, Vector3(0, 1.5, 0)],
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
	var path: String = await u.screenshot("m5_" + shot_name)
	if path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(evidence_dir))
		DirAccess.copy_absolute(path, ProjectSettings.globalize_path(evidence_dir.path_join(shot_name + ".png")))
	return path


func _shot_at(shot_name: String, pos: Vector3, look: Vector3) -> String:
	var back := player.global_position
	var back_yaw := player.rotation.y
	player.global_position = pos + Vector3(0, 0.05, 0)
	await u.frames(2)
	_face(look)
	await u.frames(6)
	var path := await _save_evidence(shot_name)
	player.global_position = back
	player.rotation.y = back_yaw
	await u.frames(2)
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
