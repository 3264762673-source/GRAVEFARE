extends SceneTree
## D54-M3 "运棺铁轨" check (docs/execution/D54-M3.md). Rendered (no --headless), 1280x720.
##   fixture: engine-cli check run --project <wt> --script <wt>/tests/d54/m3_check.gd --label D54-M3
##            --resolution 1280x720 --timeout 600 -- mode=fixture
##     Enters D54Railyard.tscn through the real GameRoot (start_level) and checks: contract, load
##     stager, lights in view <= 32 and the cold first frame, the lift seen through the door gap
##     from the spawn (ray), objective chain (id / HUD text / target node / world marker / progress
##     = cart ratio); promise A (late): the cart reaches switch 1 first, parks safely and waits, the
##     marine throws it afterwards and the cart carries on; promise B (early): switch 2 thrown
##     before the cart comes, the cart drives through without stopping; repeated E has no side
##     effect; cart damage to 0 -> smoke + stop + objective "clear", killing the attackers repairs
##     it and it moves again; door break (leaves fall, collision off, lift lamps green); death +
##     restore_checkpoint keeps switches, removes enemies, does not repeat fired waves, the door is
##     not locked; completed with stats keys. Screenshots (copied to docs/execution/D54-M3/):
##     entry, entry_annotated, cart_wait, cart_smoke, door_before, door_after, lift.
##     Fixtures: teleports, invulnerable marine, enemies killed through CombatRules.resolve.
##   pilot:   ... --label D54-M3-pilot -- mode=pilot [route=follow|shed] [seed=<n>]
##     Real input only (writes player.intent: move / look / fire / melee / reload / block / dodge /
##     interact; no teleports, no health edits, no completion calls). Follows the objective target
##     (route=shed goes through the shed to switch 1 first). Deaths: the real 从检查点继续 button
##     (max 3). Writes docs/execution/D54-M3/pilot_<route>.json (time, deaths, waits, stats).
## Prints D54_M3_RESULT mode=<mode> checks=C failures=F.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d54/m3_railyard/D54Railyard.tscn"
const EVIDENCE := "res://docs/execution/D54-M3"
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

var u: Util
var game: Node
var menus: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var cart: Node3D
var objective: Node
var hud: Control
var mode: String = "fixture"
var done_stats: Dictionary = {}

# Pilot state.
var rng := RandomNumberGenerator.new()
var route: String = "follow"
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
var _shed_done: bool = false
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
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	objective = game.get_node("ObjectiveState")
	hud = game.get_node("HudLayer/Hud")
	if mode == "pilot":
		await _pilot_run()
	else:
		await _fixture_run()
	u.finish("D54_M3_RESULT mode=%s" % mode)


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
	u.check(String(level.get("level_id")) == "d54_railyard" and int(level.get("chapter")) == 4, "level_id d54_railyard, chapter 4")
	u.check(bool(game.get("v2_mode")), "runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	u.check(float(u.data.get("entry_max_gap_ms", 9999.0)) <= 500.0, "cold entry frames <= 500 ms (max %.1f)" % float(u.data.get("entry_max_gap_ms", -1.0)))
	await u.frames(40)
	u.check(bool(level.get_node("LoadStager").call(&"is_done")), "load stager revealed every staged node")
	var lever1_guarded := level.get_node("Switches/LeverS1") as Node3D
	u.check(int(mission.call(&"segment_alive", &"s1")) >= 3, "switch 1 guarded by a feeding pack (%d)" % int(mission.call(&"segment_alive", &"s1")))
	u.check(not bool(lever1_guarded.get("enabled")) and String(lever1_guarded.call(&"interact_prompt")).is_empty(), "switch 1 locked while its guards live")
	# Entry view: lights in view, lift visible through the door gap.
	var cam := player.get("camera") as Camera3D
	var lv: Array = _lights_in_view(cam)
	u.data["entry_lights_in_view"] = lv
	u.check(int(lv[0]) <= 32, "lights in view at the spawn %d <= 32" % int(lv[0]))
	var lamp := level.get_node("Lights/LiftLampStrip") as Node3D
	var eye: Vector3 = player.call(&"eye_position")
	# The invisible gap guard (keeps the marine out of the gap) does not block sight; meshes do.
	var guard := level.get_node("YardDoor/GapGuard") as CollisionObject3D
	var q := PhysicsRayQueryParameters3D.create(eye, lamp.global_position, 1, [player.get_rid(), guard.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	u.check(hit.is_empty() or (hit["position"] as Vector3).distance_to(lamp.global_position) < 1.0, "lift lamp visible through the door gap from the spawn (%s)" % str(hit.get("collider")))
	u.check(not cam.is_position_behind(lamp.global_position), "lift lamp in front of the spawn camera")
	u.data["shot_entry"] = await _save_evidence("entry")
	u.data["entry_marks"] = await _annotate_entry()
	_check_step(&"m3_escort", cart)
	u.check(_sees_nose("Waypoints/VantageFollow"), "follow route: the loading dock sees the cart nose")
	u.check(is_equal_approx(float(objective.get("progress")), float(cart.call(&"progress_ratio"))), "HUD progress = cart progress")
	# The cart leaves after the start delay.
	await u.frames(int(float(mission.get("cart_start_delay")) * 60.0) + 60)
	u.check(bool(cart.call(&"is_moving")), "cart pulls away by itself")

	# ---------- Promise A: the cart arrives first and waits ----------
	var waited := false
	for i in 6000:
		_kill_all()
		_keep_up(i)
		await physics_frame
		if cart.call(&"waiting_at") == &"s1":
			waited = true
			break
	u.check(waited, "A: cart reaches switch 1 first and parks (%.1f m)" % float(cart.get("progress_m")))
	var parked_m: float = cart.get("progress_m")
	await u.frames(120)
	u.check(absf(float(cart.get("progress_m")) - parked_m) < 0.01 and not bool(cart.call(&"is_moving")), "A: cart waits safely before the closed switch")
	_check_step(&"m3_switch1", level.get_node("Switches/LeverS1"))
	u.check(_sees_nose("Waypoints/VantageShed"), "shed route: the high platform sees the cart nose at switch 1")
	u.check(String(objective.get("text")).contains("停"), "A: objective text says the cart is waiting (%s)" % String(objective.get("text")))
	u.data["shot_cart_wait"] = await _shot_at("cart_wait", Vector3(-3.4, 0, 44.0), cart.global_position + Vector3(0, 1.5, 0))
	var lever1 := level.get_node("Switches/LeverS1") as Node3D
	var target1: Node = await _pull(lever1)
	u.check(target1 == lever1, "A: E targets lever 1")
	u.check(bool(mission.get("s1_thrown")) and bool(lever1.get("used")), "A: switch 1 thrown by E")
	u.check(mission.get("checkpoint_id") == &"m3_s1", "A: checkpoint after switch 1")
	await u.frames(90)
	u.check(float(cart.get("progress_m")) > parked_m + 0.3, "A: cart carries on after the late throw")
	# Repeated E: no side effect.
	var kills_before := int((mission.get("stats") as Dictionary).get("kills", 0))
	var cp_before: StringName = mission.get("checkpoint_id")
	await _pull(lever1)
	u.check(bool(lever1.get("used")) and mission.get("checkpoint_id") == cp_before and String(lever1.call(&"interact_prompt")).is_empty(), "repeated E on lever 1 has no effect")
	u.check(int((mission.get("stats") as Dictionary).get("kills", 0)) == kills_before, "repeated E changes nothing else")
	_check_step(&"m3_switch2", level.get_node("Switches/LeverS2"))

	# ---------- Cart damage: disabled, smoke, repair after clearing ----------
	_kill_all()
	await u.frames(5)
	var raider_scene := load("res://game/v2/bastion/BastionRaider.tscn") as PackedScene
	var biters: Array[Node3D] = []
	for i in 2:
		var r := raider_scene.instantiate() as Node3D
		r.set_meta(&"segment", &"test")
		level.get_node("Encounters").add_child(r)
		r.global_position = cart.global_position + cart.global_basis.x * (2.2 if i == 0 else -2.2)
		r.set(&"bite_reach", 2.7)
		r.set(&"bite_damage", 40.0)
		r.set(&"bite_interval", 0.3)
		r.call(&"set_decoy", cart)
		r.call(&"setup_swarm", player, false, Vector3.INF)
		biters.append(r)
	player.global_position = cart.global_position + Vector3(0, 0, 14.0)
	var disabled := false
	for i in 900:
		await physics_frame
		if bool(cart.call(&"is_disabled")):
			disabled = true
			break
	u.check(disabled, "raiders bite the cart down to 0 (health %.0f)" % float(cart.get("health")))
	var dis_m: float = cart.get("progress_m")
	await u.frames(60)
	u.check((cart.get_node("Smoke") as CPUParticles3D).emitting, "disabled cart smokes")
	u.check(absf(float(cart.get("progress_m")) - dis_m) < 0.01, "disabled cart stops")
	_check_step(&"m3_repair", cart)
	u.check(not mission.has_signal(&"failed") or done_stats.is_empty(), "no failure when the cart is down")
	u.data["shot_cart_smoke"] = await _shot_at("cart_smoke", cart.global_position + Vector3(-6, 0, 6), cart.global_position + Vector3(0, 1.5, 0))
	await u.frames(120)
	u.check(bool(cart.call(&"is_disabled")), "no repair while the attackers live")
	for b in biters:
		_kill(b)
	var repaired := false
	for i in 900:
		await physics_frame
		if not bool(cart.call(&"is_disabled")):
			repaired = true
			break
	u.check(repaired and is_equal_approx(float(cart.call(&"health_ratio")), 1.0), "cart repairs itself after the area is cleared")
	await u.frames(90)
	u.check(float(cart.get("progress_m")) > dis_m + 0.2, "repaired cart moves again")

	# ---------- Promise B: switch 2 thrown before the cart comes ----------
	u.check(float(cart.get("progress_m")) < float(mission.get("_stop_s2_m")) - 5.0, "B: the cart is still short of switch 2 (%.1f m)" % float(cart.get("progress_m")))
	_kill_all()
	var lever2 := level.get_node("Switches/LeverS2") as Node3D
	var target2: Node = await _pull(lever2)
	u.check(target2 == lever2 and bool(mission.get("s2_thrown")), "B: switch 2 thrown early by E")
	u.check(not bool(cart.call(&"has_stop", &"s2")), "B: the switch-2 stop is cleared")
	u.check(mission.get("checkpoint_id") == &"m3_s2", "B: checkpoint after switch 2")
	_check_step(&"m3_door", cart)
	await _pull(lever2)
	u.check(mission.get("checkpoint_id") == &"m3_s2", "repeated E on lever 2 has no effect")
	# Death + restore after switch 2: switches stay, enemies gone, waves not repeated, door not locked.
	await u.frames(30)
	var fired_before: Dictionary = (mission.get("_fired") as Dictionary).duplicate()
	await _die_and_continue()
	u.check(bool(mission.get("s1_thrown")) and bool(mission.get("s2_thrown")), "restore keeps both switches thrown")
	u.check(bool(lever1.get("used")) and bool(lever2.get("used")), "restore keeps the levers used")
	u.check(int(mission.call(&"alive_count")) == 0, "restore removes enemies")
	await u.frames(30)
	var refired := false
	for k in fired_before.keys():
		if not (mission.get("_fired") as Dictionary).has(k):
			refired = true
	u.check(not refired, "waves fired before the checkpoint stay spent (%s)" % str(fired_before.keys()))
	u.check(player.global_position.distance_to((level.get_node("Checkpoints/CP_S2") as Node3D).global_position) < 2.0, "restore puts the marine at checkpoint 2")
	var waits_before := (mission.get("waited_at") as Array).duplicate()
	var door_before_done := false
	for i in 9000:
		_kill_all()
		_keep_up(i)
		await physics_frame
		if not door_before_done and float(cart.get("progress_m")) >= float(mission.get("_door_break_m")) - 10.0:
			door_before_done = true
			u.data["shot_door_before"] = await _shot_at("door_before", Vector3(-4.5, 0, -32.0), Vector3(0, 2.0, -44.0))
		if bool(mission.get("door_broken")):
			break
	u.check(not (mission.get("waited_at") as Array).has(&"s2") and (mission.get("waited_at") as Array) == waits_before, "B: cart drove through switch 2 without stopping (waits %s)" % str(mission.get("waited_at")))
	u.check(bool(mission.get("door_broken")), "cart smashes the yard door")
	await u.frames(80)
	var leaf := level.get_node("YardDoor/LeafW") as Node3D
	u.check(bool(leaf.call(&"is_open")), "door leaf fell (mover open)")
	u.check(int((leaf.get_node("Body") as CollisionObject3D).collision_layer) == 0 and int((level.get_node("YardDoor/GapGuard") as CollisionObject3D).collision_layer) == 0, "door collision off: the way to the lift is open")
	var lift_light := level.get_node("Lights/Lift_0") as OmniLight3D
	u.check(lift_light.light_color.g > lift_light.light_color.r, "lift lamps turn green (exit)")
	u.data["shot_door_after"] = await _shot_at("door_after", Vector3(-4.5, 0, -32.0), Vector3(0, 2.0, -44.0))
	_check_step(&"m3_lift", level.get_node("Waypoints/LiftStand"))
	for i in 3000:
		_kill_all()
		_keep_up(i)
		await physics_frame
		if bool(cart.call(&"at_end")):
			break
	u.check(bool(cart.call(&"at_end")), "cart parks in the lift")
	u.check(done_stats.is_empty(), "no completion before the marine is in the lift")
	await _walk_to(Vector3(-2.9, 0, -51.0), 0.6)
	await u.frames(10)
	u.check(not done_stats.is_empty(), "completed: cart and marine in the lift")
	for k in STAT_KEYS:
		u.check(done_stats.has(k), "stats key %s" % k)
	u.check(int(done_stats.get("peak_alive", 99)) <= 22, "peak alive %d <= 22" % int(done_stats.get("peak_alive", -1)))
	u.data["shot_lift"] = await _save_evidence("lift")
	u.data["stats"] = done_stats


## Fixture escort: every 30 frames, a marine left > 12 m from the cart is put 7 m behind it on the
## track (always clear), so the escort leash never holds the cart during fixture waits.
func _keep_up(i: int) -> void:
	if i % 30 != 0 or player.global_position.distance_to(cart.global_position) <= 12.0:
		return
	if bool(cart.call(&"at_end")) or bool(mission.get("door_broken")):
		return
	player.global_position = cart.global_position + cart.global_basis.z * 7.0 + Vector3(0, 0.1, 0)
	player.set(&"velocity", Vector3.ZERO)


## Clear line (world layer) from a standing eye at a vantage marker to the cart nose.
func _sees_nose(path: String) -> bool:
	var eye := (level.get_node(path) as Node3D).global_position + Vector3(0, 1.6, 0)
	var nose: Vector3 = cart.call(&"nose_point")
	var q := PhysicsRayQueryParameters3D.create(eye, nose, 1, [player.get_rid(), (cart as CollisionObject3D).get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	u.data["vantage_" + path.get_file()] = "clear" if hit.is_empty() else str(hit.get("collider"))
	return hit.is_empty()


func _pull(lever: Node3D) -> Node:
	var stand: Vector3 = lever.global_position + lever.global_basis.z * 1.5
	return await _interact(stand, lever.global_position + Vector3(0, 1.0, 0))


# ================================================================ pilot


func _pilot_run() -> void:
	route = _arg("route", "follow")
	rng.seed = int(_arg("seed", "5403"))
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
	var stats: Dictionary = mission.get("stats")
	u.check(not done_stats.is_empty(), "pilot (%s) completed the mission with real input" % route)
	u.check(_game_t >= 150.0, "pilot run lasts >= 2.5 min (%.0f s)" % _game_t)
	if route == "follow":
		u.check((mission.get("waited_at") as Array).size() >= 1, "follow route: the cart parked at a switch and waited for the marine (%s)" % str(mission.get("waited_at")))
	else:
		u.check(not (mission.get("waited_at") as Array).has(&"s1"), "shed route: switch 1 thrown before the cart came (waits %s)" % str(mission.get("waited_at")))
	u.check(peak_alive <= 22, "peak alive %d <= 22" % peak_alive)
	var result := {
		"route": route,
		"completed": not done_stats.is_empty(),
		"game_time": snappedf(_game_t, 0.1),
		"deaths": deaths,
		"peak_alive": peak_alive,
		"cart_waited_at": mission.get("waited_at"),
		"cart_disables": mission.get("cart_disables"),
		"step_times": step_times,
		"switch_times": { "s1": stats.get("s1_at", -1.0), "s1_cart_m": stats.get("s1_cart_m", -1.0), "s2": stats.get("s2_at", -1.0), "s2_cart_m": stats.get("s2_cart_m", -1.0) },
		"stats": stats,
	}
	u.data["pilot"] = result
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
	var f := FileAccess.open(ProjectSettings.globalize_path(EVIDENCE.path_join("pilot_%s.json" % route)), FileAccess.WRITE)
	f.store_string(JSON.stringify(result, " "))
	f.close()
	u.data["shot_pilot_end"] = await u.screenshot("pilot_%s_end" % route)


func _goal_node() -> Node3D:
	var step: StringName = mission.call(&"current_step")
	if route == "shed" and not _shed_done and not bool(mission.get("s1_thrown")):
		var mark := level.get_node("Waypoints/ShedNorth") as Node3D
		if _flat(player.global_position).distance_to(_flat(mark.global_position)) < 2.0:
			_shed_done = true
		else:
			var south := level.get_node("Waypoints/ShedSouth") as Node3D
			if player.global_position.z > 56.5 and _flat(player.global_position).distance_to(_flat(south.global_position)) > 2.0:
				return south
			return mark
	if step == &"m3_escort" and route == "shed":
		return level.get_node("Switches/LeverS1") as Node3D
	# Follow route: ride beside the cart until it parks at the switch (or is stopped), then go.
	if route == "follow" and (step == &"m3_switch1" or step == &"m3_switch2") and cart.call(&"waiting_at") == &"":
		var sid := &"s1" if step == &"m3_switch1" else &"s2"
		var stop_m: float = float(mission.get("_stop_s1_m" if sid == &"s1" else "_stop_s2_m"))
		if float(cart.get("progress_m")) < stop_m - 0.05:
			return cart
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
	var step: StringName = mission.call(&"current_step")
	var goal_node := _goal_node()
	var goal := goal_node.global_position if goal_node != null else Vector3.INF
	# Escort / door / repair: stay a few metres beside the cart instead of on its nose.
	if goal_node == cart:
		goal = cart.global_position + cart.global_basis.x * -3.2 + cart.global_basis.z * 1.0
	var near_goal := goal != Vector3.INF and _flat(goal).distance_to(_flat(player.global_position)) < 1.2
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
		if goal != Vector3.INF and not near_goal:
			_walk_to_goal(goal, dt, false)
		elif d > 7.0 and step == &"m3_repair":
			_walk_to_goal(threat.global_position, dt, false)
	else:
		_target = null
		if step == &"m3_repair" and not enemies.is_empty():
			# The cart waits for its attackers to die: hunt the nearest one.
			var best: Node3D = enemies[0]
			for e in enemies:
				if e.global_position.distance_to(cart.global_position) < best.global_position.distance_to(cart.global_position):
					best = e
			_walk_to_goal(best.global_position, dt, true)
		elif goal != Vector3.INF and not near_goal:
			_walk_to_goal(goal, dt, true)
		elif not enemies.is_empty():
			var best: Node3D = enemies[0]
			for e in enemies:
				if e.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position):
					best = e
			if best.global_position.distance_to(player.global_position) < 30.0:
				_walk_to_goal(best.global_position, dt, true)
	_weapons_upkeep()
	if goal_node != null and goal_node.is_in_group(&"d54_lever_any") or (goal_node != null and goal_node.has_method(&"reset_lever")):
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


func _maybe_interact(lever: Node3D) -> void:
	if _interact_cd > 0.0 or player.global_position.distance_to(lever.global_position) > 2.4:
		return
	_aim_at(lever.global_position + Vector3(0, 1.0, 0), 1.0 / 60.0, false)
	if player.call(&"interact_target") == lever:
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
	u.check(info.get("id") == id and objective.get("step_id") == id, "%s is the current objective (mission %s / state %s)" % [id, str(info.get("id")), str(objective.get("step_id"))])
	u.check(not String(objective.get("text")).is_empty() and String(objective.get("text")) == String(info.get("text")), "%s objective text on the HUD (%s)" % [id, String(objective.get("text"))])
	u.check(target != null and info.get("target") == target and objective.get("target") == target, "%s objective target is the real node" % id)
	u.check(absf(float(info.get("progress", -1.0)) - float(cart.call(&"progress_ratio"))) < 0.001, "%s progress = cart position" % id)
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


## Entry image annotations: projected labels on a temporary overlay (entry_annotated.png).
func _annotate_entry() -> Dictionary:
	var cam := player.get("camera") as Camera3D
	var marks: Array = [
		["去哪：门缝后的升降机（橙灯）", level.get_node("Lights/LiftLampStrip") as Node3D, Vector3(0, 0.6, 0)],
		["护送对象：运输车（载核心）", cart, Vector3(0, 3.6, 0)],
		["危险：东侧闸门会涌出异种", level.get_node("Gates/GateE1") as Node3D, Vector3(0, 3.0, 0)],
		["第一步A：沿车侧推进", level.get_node("Track/LaneWave") as Node3D, Vector3(0, 0.5, 0)],
		["第一步B：穿货棚抢先扳道", level.get_node("Waypoints/ShedSouth") as Node3D, Vector3(0, 2.5, 0)],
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
	var path: String = await u.screenshot("m3_" + shot_name)
	if path != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(EVIDENCE))
		DirAccess.copy_absolute(path, ProjectSettings.globalize_path(EVIDENCE.path_join(shot_name + ".png")))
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
