extends SceneTree
## SQ-RUN check (SQ-AC-02, 03, 04, 06 failure part, 09 flow): spawn director (income 1.4 × coeff,
## alive cap, spawns out of view and walkable, ×2 while charging, small-only opening), economy
## (kill coins, chest price growth, 1000-roll rarity distribution, 12 upgrades one by one),
## teleporter (find → start → guardian → charge only inside → 100 % + guardian down → teleport,
## objective step order and target = node), run flow (4 maps + arena + ending, all-down failure,
## downed hero revived on the next map, fall return with damage).
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_run_check.gd --label sq-run --headless
## Uses tests/squad/SqRunTest.tscn (RunState + three test heroes + RunSystems) on the run test
## field (MapSequence falls back to it while the real maps are missing). The director spawns the
## real SQ-ENEMY scenes from spawn_table.tres; exact-health fixtures use tests/squad/RunDummyEnemy.
## Fixture steps: heroes are teleported and enemies killed through CombatRules.resolve() with
## direct HitInfo hits; heroes get a large health pool so enemy AI cannot end the run early.

const Util = preload("res://tests/doom/check_util.gd")

var u: RefCounted
var root_node: Node3D
var run: Node
var rs: Node
var events: Node
var heroes: Array = []
var objective_log: Array = []
var signal_log: Dictionary = {}
## Wall-clock gaps between frames while a map change loads (load measurement, performance §1).
var max_gap_ms: float = 0.0
var gaps_over_500: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	events = root.get_node("/root/SquadEvents")
	events.objective_changed.connect(func(step: StringName, target: Node3D) -> void: objective_log.append([step, target]))
	for sig in ["run_started", "map_started", "map_cleared", "run_failed", "run_won", "teleporter_activated",
			"teleporter_charged", "chest_opened", "upgrade_gained", "level_up", "coins_changed"]:
		signal_log[sig] = []
		events.connect(sig, _logger(sig))
	var scene: PackedScene = load("res://tests/squad/SqRunTest.tscn")
	root_node = scene.instantiate()
	root.add_child(root_node)
	current_scene = root_node
	run = root_node.get_node("Run")
	rs = root_node.get_node("RunState")
	heroes = [root_node.get_node("Heroes/Player"), root_node.get_node("Heroes/Bot1"), root_node.get_node("Heroes/Bot2")]
	for h in heroes:
		h.call(&"set_input_owner", &"script")
	await u.frames(2)

	await _check_catalog()
	await _check_flow_start()
	await _check_director()
	await _check_economy()
	await _check_upgrades()
	await _check_objects()
	await _check_teleporter()
	await _check_chain_and_arena()
	await _check_failure_and_fall()
	u.data["objective_log"] = objective_log.map(func(e: Array) -> String: return String(e[0]))
	u.data["map_change_max_frame_gap_ms"] = max_gap_ms
	u.data["map_change_frames_over_500ms"] = gaps_over_500
	# Release the catalog's cached table (static var) so it does not outlive the script at exit.
	load("res://game/squad/run/upgrade_catalog.gd").call(&"set_table", null)
	# Drop the check's lambda connections on the autoload bus before quitting.
	for sig in events.get_signal_list():
		for conn in events.get_signal_connection_list(String(sig["name"])):
			var callable: Callable = conn["callable"]
			if callable.get_object() == self or callable.is_custom():
				events.disconnect(String(sig["name"]), callable)
	root_node.queue_free()
	await process_frame
	u.finish("SQ_RUN_RESULT")


func _logger(sig: String) -> Callable:
	return func(a: Variant = null, b: Variant = null, c: Variant = null) -> void:
		(signal_log[sig] as Array).append([a, b, c])


func _director() -> Node:
	return run.get_node("SpawnDirector")


func _economy() -> Node:
	return run.get_node("RunEconomy")


func _objective() -> Node:
	return run.get_node("ObjectiveState")


func _effects() -> Node:
	return run.get_node("UpgradeEffects")


func _player() -> Node3D:
	return heroes[0]


func _wait_state(state: int, max_frames: int) -> bool:
	# Frames alone are not enough: headless fixed-step frames take microseconds while background
	# map loads take real milliseconds, so also allow up to 8 s of wall time.
	var started: int = Time.get_ticks_msec()
	var i: int = 0
	while i < max_frames or Time.get_ticks_msec() - started < 8000:
		if int(run.get(&"state")) == state:
			return true
		await physics_frame
		i += 1
	return int(run.get(&"state")) == state


## Wait until the flow is no longer loading, landing or teleporting (PLAYING, ARENA or an end).
func _wait_settled(max_frames: int) -> int:
	var last: int = Time.get_ticks_usec()
	var started: int = Time.get_ticks_msec()
	var i: int = 0
	while i < max_frames or Time.get_ticks_msec() - started < 8000:
		var s: int = int(run.get(&"state"))
		if s == 3 or s >= 5:
			return s
		await physics_frame
		i += 1
		var now: int = Time.get_ticks_usec()
		var gap: float = float(now - last) / 1000.0
		last = now
		max_gap_ms = maxf(max_gap_ms, gap)
		if gap > 500.0:
			gaps_over_500 += 1
	return int(run.get(&"state"))


## Damage that kills `target` in one hit (current health + shield + 1), small enough that
## lifesteal stays negligible in heal checks.
func _lethal(target: Node3D) -> float:
	var health: Variant = target.get(&"health")
	if health == null:
		return 1.0e7
	var shield: Variant = target.get(&"shield")
	return float(health) + (float(shield) if shield != null else 0.0) + 1.0


func _kill(target: Node3D, attacker: Node3D = null, weapon: StringName = &"test_primary") -> Object:
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set(&"attacker", attacker if attacker != null else _player())
	info.set(&"target", target)
	info.set(&"position", target.global_position + Vector3.UP * 0.5)
	info.set(&"damage", _lethal(target))
	info.set(&"weapon_id", weapon)
	return load("res://game/core/combat_rules.gd").resolve(info)


func _hit(target: Node3D, damage: float, attacker: Node3D = null, weapon: StringName = &"test_primary") -> Object:
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set(&"attacker", attacker if attacker != null else _player())
	info.set(&"target", target)
	info.set(&"position", target.global_position + Vector3.UP * 0.5)
	info.set(&"damage", damage)
	info.set(&"weapon_id", weapon)
	return load("res://game/core/combat_rules.gd").resolve(info)


func _spawn_dummy(at: Vector3, health: float = 0.0, cost: int = 6) -> Node3D:
	var scene: PackedScene = load("res://tests/squad/RunDummyEnemy.tscn")
	var e: Node3D = scene.instantiate()
	e.set(&"active", false)
	e.set(&"spawn_cost", cost)
	if health > 0.0:
		e.set(&"base_health", health)
	_director().add_child(e)
	e.global_position = at
	return e


func _clear_enemies() -> void:
	_director().call(&"clear_enemies")
	for node in get_nodes_in_group(&"enemy"):
		node.queue_free()
	await u.frames(2)


# --- Catalog -----------------------------------------------------------------------------------

func _check_catalog() -> void:
	var catalog: Script = load("res://game/squad/run/upgrade_catalog.gd")
	var ids: Array = catalog.get(&"IDS")
	u.check(ids.size() == 12, "catalog lists 12 upgrades")
	var counts: Array[int] = [0, 0, 0]
	for id in ids:
		counts[int(catalog.call(&"rarity", id))] += 1
	u.check(counts == [6, 4, 2], "rarity split 6 white / 4 green / 2 red (got %s)" % [counts])
	u.check(float(catalog.call(&"modifier", {}, &"attack_speed")) == 0.0, "no stacks → modifier 0")
	var names_ok: bool = true
	for id in ids:
		names_ok = names_ok and String(catalog.call(&"display_name", id)) != "" and String(catalog.call(&"description", id)) != ""
	u.check(names_ok, "every upgrade has a display name and description")


# --- Run start, landing, first objective -------------------------------------------------------

func _check_flow_start() -> void:
	var ids: Array[StringName] = [&"root", &"patch", &"daemon"]
	run.call(&"start_run", ids, &"standard")
	var loaded: bool = await _wait_state(2, 300)
	u.check(loaded, "map 1 loads (background load) and landing starts")
	u.check((signal_log["run_started"] as Array).size() == 1, "run_started emitted once")
	u.check(int(rs.get(&"map_index")) == 1 and bool(rs.get(&"running")), "map 1 running after start")
	var map_root: Node3D = run.get(&"map_root")
	u.check(map_root != null and map_root.is_inside_tree(), "map 1 instanced (test field fallback)")
	var start_choice: int = int(run.get(&"start_choice"))
	u.check(start_choice >= 1 and start_choice <= 3, "landing picks 1 of 3 starts (%d)" % start_choice)
	var start: Vector3 = run.get(&"start_point")
	u.check(_player().global_position.distance_to(start) < 4.0, "heroes placed at the chosen start")
	var tp: Node3D = run.get(&"teleporter")
	var site: int = int(run.get(&"site_choice"))
	u.check(tp != null and site >= 1 and site <= 3, "teleporter placed at 1 of 3 sites (%d)" % site)
	var site_node: Node3D = map_root.get_node("Markers/TeleporterSite_%d" % site)
	u.check(tp != null and tp.global_position.distance_to(site_node.global_position) < 0.01, "teleporter sits on its site marker")
	u.check(get_nodes_in_group(&"squad_chest").size() == 15, "12 normal + 3 large chests placed (got %d)" % get_nodes_in_group(&"squad_chest").size())
	u.check(get_nodes_in_group(&"squad_shrine").size() == 4 and get_nodes_in_group(&"squad_supply").size() == 3, "2+2 shrines and 3 supply stations placed")
	u.check(String(_objective().get(&"step")) == "landing", "objective is landing during the drop")
	var landed: bool = await _wait_state(3, 400)
	u.check(landed, "landing ends after landing_seconds")
	u.check(String(_objective().get(&"step")) == "find_teleporter", "objective → find_teleporter after landing")
	u.check(_objective().get(&"target") == tp, "objective target is the teleporter node")
	u.check(Vector3(_objective().call(&"target_position")).distance_to(tp.global_position) < 0.01, "objective target position = teleporter position")
	var intro: int = 0
	for e in get_nodes_in_group(&"squad_enemy"):
		if (e as Node3D).global_position.distance_to(start) < 20.0:
			intro += 1
	u.check(intro >= 4, "first map: intro pack of small enemies within 20 m (got %d)" % intro)
	u.data["start_choice"] = start_choice
	u.data["site_choice"] = site
	# Rendered runs: opening view from behind the squad toward the teleporter beam.
	var cam: Camera3D = root_node.get_node("Camera")
	cam.global_position = _player().global_position + Vector3(0, 4, 0) - (tp.global_position - _player().global_position).normalized() * 6.0
	cam.look_at(tp.global_position + Vector3(0, 8, 0))
	await process_frame
	var shot: String = await u.screenshot("sq_run_opening")
	if shot != "":
		u.data["opening_screenshot"] = shot


# --- Spawn director ----------------------------------------------------------------------------

func _check_director() -> void:
	var director: Node = _director()
	await _clear_enemies()
	# D36-PACE: these assertions cover the constant-income rules, so the encounter pulse is off
	# (pace.relax_seconds = 0 → phase peak, × 1.0) for this section and restored at its end.
	var game_tuning: Node = root.get_node_or_null("/root/GameTuning")
	var table_original: Dictionary = ((load("res://tuning/gameplay.json") as JSON).data as Dictionary).duplicate(true)
	if game_tuning != null:
		var pulse_off: Dictionary = table_original.duplicate(true)
		for field: Dictionary in pulse_off["fields"]:
			if String(field["key"]) == "pace.relax_seconds":
				field["value"] = 0.0
		game_tuning.call(&"_accept", pulse_off, "sq-run-pulse-off", false)
	director.call(&"begin_map", true, [] as Array[Node3D])
	u.check(director.get(&"phase") == &"peak" and bool(director.get(&"pulse_off")), "pace.relax_seconds = 0 turns the encounter pulse off")
	# Income: 1.4 × coeff per second (charging ×2).
	director.set(&"charging", false)
	var coeff: float = float(rs.call(&"coeff"))
	var income: float = float(director.call(&"income_per_second"))
	u.check(absf(income - 1.4 * coeff) < 0.001, "income = 1.4 × coeff (%.3f vs %.3f)" % [income, 1.4 * coeff])
	director.set(&"charging", true)
	u.check(absf(float(director.call(&"income_per_second")) - 2.8 * coeff) < 0.001, "charging doubles income")
	director.set(&"charging", false)
	# Point buying over 60 s (fixed 60 fps physics), first-map small-only window.
	director.call(&"begin_map", true, [] as Array[Node3D])
	director.set(&"record_log", true)
	(director.get(&"spawn_log") as Array).clear()
	var spent0: float = float(director.get(&"spent_points"))
	var earned0: float = float(director.get(&"earned_points"))
	var cam: Camera3D = root_node.get_node("Camera")
	cam.global_position = _player().global_position + Vector3(0, 3, 5)
	cam.look_at(_player().global_position + Vector3(0, 1, -10))
	for i in 60 * 60:
		await physics_frame
	var earned: float = float(director.get(&"earned_points")) - earned0
	var spent: float = float(director.get(&"spent_points")) - spent0
	var expect: float = 0.0
	var start_elapsed: float = float(rs.get(&"elapsed")) - 60.0
	for s in 60:
		expect += 1.4 * float(_coeff_at(start_elapsed + float(s) + 0.5))
	u.data["director_earned_60s"] = earned
	u.data["director_spent_60s"] = spent
	u.data["director_expected_60s"] = expect
	u.check(absf(earned - expect) / expect < 0.03, "60 s income ≈ Σ 1.4 × coeff (%.1f vs %.1f)" % [earned, expect])
	u.check(spent > earned * 0.6, "director spends its points on enemies (%.1f of %.1f)" % [spent, earned])
	var log: Array = director.get(&"spawn_log")
	var all_small: bool = true
	var dist_ok: bool = true
	var hidden_ok: bool = true
	var walk_ok: bool = true
	var groups: int = 0
	for entry in log:
		var d: Dictionary = entry
		all_small = all_small and bool(d["small"])
		walk_ok = walk_ok and bool(d["walkable"])
		if int(d["cost"]) > 0:
			hidden_ok = hidden_ok and not bool(d["visible"])
			if float(d["distance"]) < 21.0 or float(d["distance"]) > 49.0:
				dist_ok = false
			groups += 1
	u.check(log.size() > 5, "director spawned enemies in 60 s (%d)" % log.size())
	u.check(all_small, "first 60 s of map 1 spawn only small enemies")
	u.check(dist_ok, "spawns 25–45 m from the nearest hero (pack spread ±4 m)")
	u.check(hidden_ok, "spawn points were outside every hero camera view")
	u.check(walk_ok, "spawn points are on walkable ground")
	# After the window, larger enemies appear.
	await _clear_enemies()
	director.set(&"map_time", 61.0)
	director.set(&"first_map", true)
	var any_big: bool = false
	for i in 60:
		director.set(&"points", 400.0)
		var entry: Resource = director.call(&"_pick_entry")
		any_big = any_big or (entry != null and not bool(entry.call(&"is_small")))
	u.check(any_big, "after 60 s medium/large enemies can be bought")
	director.set(&"map_time", 30.0)
	var small_window_ok: bool = true
	for i in 60:
		director.set(&"points", 400.0)
		var entry2: Resource = director.call(&"_pick_entry")
		small_window_ok = small_window_ok and (entry2 == null or bool(entry2.call(&"is_small")))
	u.check(small_window_ok, "inside the opening window only small entries are bought")
	director.set(&"map_time", 61.0)
	# Alive cap.
	for i in 30:
		director.set(&"points", 2000.0)
		director.call(&"_spend")
	var cap: int = int(director.call(&"alive_cap"))
	u.check(int(director.call(&"alive_count")) <= cap, "alive cap holds (%d ≤ %d)" % [int(director.call(&"alive_count")), cap])
	u.check(int(director.call(&"alive_count")) >= cap - 6, "director fills up to the cap with points to spare (%d)" % int(director.call(&"alive_count")))
	u.check(cap == 40, "alive cap is 40 at normal quality")
	var colossi: int = 0
	for e in director.call(&"alive_enemies"):
		if (e as Node).get(&"size_class") == &"large":
			colossi += 1
	u.check(colossi <= 2, "colossus limit 2 outside charging (%d)" % colossi)
	director.set(&"low_quality", true)
	u.check(int(director.call(&"alive_cap")) == 25, "low quality cap 25")
	director.set(&"low_quality", false)
	director.set(&"record_log", false)
	director.set(&"active", false)
	if game_tuning != null:
		game_tuning.call(&"_accept", table_original, "", false)
	await _clear_enemies()
	# Point visibility helper: a point just ahead of the camera is visible, one behind is not
	# (points 4 m away keep the line of sight clear of map props).
	var front: Vector3 = cam.global_position + (-cam.global_basis.z) * 4.0 + Vector3.DOWN * 1.0
	var back: Vector3 = cam.global_position + cam.global_basis.z * 4.0 + Vector3.DOWN * 1.0
	u.check(bool(director.call(&"point_visible", front)) and not bool(director.call(&"point_visible", back)), "visibility test: front visible, behind hidden")


func _coeff_at(elapsed: float) -> float:
	var tuning: Resource = load("res://game/squad/data/run/run_tuning.tres")
	return float(tuning.call(&"coeff_for", elapsed, int(rs.get(&"map_index")), StringName(rs.get(&"difficulty"))))


# --- Economy -----------------------------------------------------------------------------------

func _check_economy() -> void:
	var eco: Node = _economy()
	var tuning: Resource = load("res://game/squad/data/run/run_tuning.tres")
	# Kill → coin flies to the player → wallet.
	rs.set(&"coins", 0)
	var coeff: float = float(rs.call(&"coeff"))
	var dummy: Node3D = _spawn_dummy(_player().global_position + Vector3(6, 0, 0), 0.0, 22)
	await u.frames(1)
	_kill(dummy, heroes[1])
	await u.frames(2)
	var coins_in_flight: int = get_nodes_in_group(&"data_coin").size()
	u.check(coins_in_flight == 1, "kill drops one data coin (AI kill counts for the player)")
	for i in 120:
		await physics_frame
		if get_nodes_in_group(&"data_coin").is_empty():
			break
	var expect_coins: int = int(ceil(22.0 * 0.5 * float(rs.call(&"coeff"))))
	u.check(get_nodes_in_group(&"data_coin").is_empty(), "coin reached the player")
	u.check(int(rs.get(&"coins")) == expect_coins or int(rs.get(&"coins")) == int(ceil(22.0 * 0.5 * coeff)), "wallet += ceil(cost × 0.5 × coeff) (%d vs %d)" % [int(rs.get(&"coins")), expect_coins])
	u.check(float(rs.get(&"xp")) > 0.0 or int(rs.get(&"level")) > 1, "kill grants shared xp")
	# Chest price grows with coeff: round(25 × coeff^1.25).
	var saved_elapsed: float = float(rs.get(&"elapsed"))
	var prices: Array[int] = []
	for minutes in [0.0, 10.0, 30.0]:
		rs.set(&"elapsed", minutes * 60.0)
		var c: float = float(rs.call(&"coeff"))
		var p: int = int(eco.call(&"price", &"normal"))
		prices.append(p)
		u.check(p == int(round(25.0 * pow(c, 1.25))), "chest price = round(25 × coeff^1.25) at %d min (%d)" % [int(minutes), p])
		u.check(int(eco.call(&"price", &"large")) == int(round(float(p) * 2.0)), "large chest = 2 × normal at %d min" % int(minutes))
		u.check(int(eco.call(&"price", &"chance")) == int(round(float(p) * 0.6)), "chance shrine = 0.6 × normal at %d min" % int(minutes))
	u.check(prices[0] < prices[1] and prices[1] < prices[2], "chest price rises with time %s" % [prices])
	rs.set(&"elapsed", saved_elapsed)
	# Rarity distribution over 1000 rolls per source (±3 %).
	var rng := RandomNumberGenerator.new()
	rng.seed = 34
	eco.set(&"rng", rng)
	var catalog: Script = load("res://game/squad/run/upgrade_catalog.gd")
	for source in [[&"chest", [0.79, 0.20, 0.01]], [&"large", [0.0, 0.80, 0.20]], [&"chance", [0.80, 0.20, 0.0]]]:
		var tally: Array[int] = [0, 0, 0]
		for i in 1000:
			var id: StringName = eco.call(&"roll_upgrade", source[0])
			tally[int(catalog.call(&"rarity", id))] += 1
		var ok: bool = true
		for r in 3:
			ok = ok and absf(float(tally[r]) / 1000.0 - float(source[1][r])) <= 0.03
		u.data["rarity_%s" % source[0]] = tally
		u.check(ok, "%s rarity in ±3 %% over 1000 rolls %s" % [source[0], tally])
	# Level up from xp.
	rs.set(&"level", 1)
	rs.set(&"xp", 0.0)
	var before_levels: int = (signal_log["level_up"] as Array).size()
	eco.call(&"add_xp", float(tuning.call(&"xp_to_next", 1)) + float(tuning.call(&"xp_to_next", 2)) + 1.0)
	u.check(int(rs.get(&"level")) == 3 and (signal_log["level_up"] as Array).size() == before_levels + 2, "xp crosses two thresholds → level 3, two level_up events")
	rs.set(&"level", 1)
	rs.set(&"xp", 0.0)


# --- Upgrades ----------------------------------------------------------------------------------

func _check_upgrades() -> void:
	var p: Node3D = _player()
	var eco: Node = _economy()
	var catalog: Script = load("res://game/squad/run/upgrade_catalog.gd")
	rs.set(&"upgrades", {})
	p.call(&"revive_full", 1.0)
	var base_as: float = float(p.call(&"attack_speed_scale"))
	var base_speed: float = float(p.call(&"move_speed"))
	var base_cd: float = float(p.call(&"cooldown_total", &"secondary"))
	var base_crit: float = float(p.call(&"stat", &"crit"))
	var base_jumps: int = int(p.call(&"stat", &"jumps"))
	var base_life: float = float(p.call(&"stat", &"lifesteal"))
	var base_burst: float = float(p.call(&"stat", &"burst_rate"))
	for id in [&"overclock_chip", &"sharpen_algo", &"sprint_patch", &"repair_script", &"firewall_shard", &"bounce_protocol",
			&"chain_lightning", &"leech_process", &"cooldown_cache", &"burst_pack", &"infinite_loop", &"mirror_clone"]:
		eco.call(&"grant_upgrade", id)
	u.check((rs.get(&"upgrades") as Dictionary).size() == 12, "player holds all 12 upgrades")
	u.check(absf(float(p.call(&"attack_speed_scale")) - base_as - 0.12) < 0.001, "超频芯片: attack speed +12 %")
	u.check(absf(float(p.call(&"stat", &"crit")) - base_crit - 0.10) < 0.001, "锐化算法: crit +10 %")
	u.check(absf(float(p.call(&"move_speed")) / base_speed - 1.12) < 0.001, "跑鞋补丁: move speed +12 %")
	u.check(int(p.call(&"stat", &"jumps")) == base_jumps + 1, "弹跳协议: +1 extra jump")
	u.check(absf(float(p.call(&"stat", &"lifesteal")) - base_life - 0.02) < 0.001, "吸血进程: lifesteal 2 %")
	u.check(absf(float(p.call(&"cooldown_total", &"secondary")) / base_cd - 0.9) < 0.001, "冷却缓存: cooldown −10 %")
	u.check(absf(float(p.call(&"stat", &"burst_rate")) - base_burst - 0.40) < 0.001, "无限循环: burst rate +40 %")
	eco.call(&"grant_upgrade", &"cooldown_cache")
	u.check(absf(float(p.call(&"cooldown_total", &"secondary")) / base_cd - 0.81) < 0.001, "冷却缓存 ×2 stacks multiplicatively (0.81)")
	# Firewall shard: shield 8 % of max health, refills after 4 s without damage.
	await u.frames(2)
	var maxh: float = float(p.call(&"max_health"))
	p.set(&"shield", 0.0)
	for i in int(4.2 * 60):
		await physics_frame
	u.check(absf(float(p.get(&"shield")) - maxh * 0.08) < 0.5, "防火墙片: shield refills to 8 %% max health (%.1f)" % float(p.get(&"shield")))
	# Repair script: kill heals 3 %% max health.
	p.set(&"health", maxh * 0.5)
	var e1: Node3D = _spawn_dummy(p.global_position + Vector3(3, 0, -3), 5.0)
	await u.frames(1)
	_effects().set(&"forced_roll", 0.99)
	var h0: float = float(p.get(&"health"))
	_kill(e1)
	await u.frames(1)
	u.check(absf(float(p.get(&"health")) - h0 - maxh * 0.03) < 0.5, "修复脚本: kill heals 3 %% max health (+%.1f)" % (float(p.get(&"health")) - h0))
	# Leech: hit heals 2 % of damage dealt.
	var tank: Node3D = _spawn_dummy(p.global_position + Vector3(0, 0, -6), 1.0e6)
	await u.frames(1)
	p.set(&"health", maxh * 0.5)
	_effects().set(&"enabled", false)
	var h1: float = float(p.get(&"health"))
	_hit(tank, 500.0)
	u.check(absf(float(p.get(&"health")) - h1 - 10.0) < 0.01, "吸血进程: 500 damage heals 10")
	# Crit: SquadCombat.hit doubles damage on a crit roll (crit chance from stat).
	var combat: Script = load("res://game/squad/heroes/squad_combat.gd")
	var crit_rng := RandomNumberGenerator.new()
	crit_rng.seed = 7
	p.set(&"rng", crit_rng)
	var crits: int = 0
	for i in 400:
		var info: Object = combat.call(&"hit", p, tank, 1.0, &"test_primary", tank.global_position, Vector3.FORWARD)
		if float(info.get(&"damage")) > float(p.call(&"current_damage")) * 1.5:
			crits += 1
	var crit_rate: float = float(crits) / 400.0
	u.check(absf(crit_rate - float(p.call(&"stat", &"crit"))) < 0.05, "锐化算法: crit rate ≈ %.2f (got %.2f)" % [float(p.call(&"stat", &"crit")), crit_rate])
	_effects().set(&"enabled", true)
	# Chain lightning: proc → 3 bounces at 40 % of current damage.
	var targets: Array[Node3D] = []
	for i in 4:
		targets.append(_spawn_dummy(tank.global_position + Vector3(2.0 * float(i + 1), 0, 0), 1.0e6))
	await u.frames(1)
	_effects().set(&"forced_roll", 0.0)
	var chain_hits: Array = []
	var on_hit := func(info: Object) -> void:
		if info.get(&"weapon_id") == &"chain_lightning":
			chain_hits.append(float(info.get(&"damage")))
	var combat_events: Node = root.get_node("/root/CombatEvents")
	combat_events.hit_landed.connect(on_hit)
	_hit(tank, 10.0)
	combat_events.hit_landed.disconnect(on_hit)
	var dmg: float = float(p.call(&"current_damage"))
	u.check(chain_hits.size() == 3, "连锁闪电: proc bounces to 3 targets (got %d)" % chain_hits.size())
	u.check(chain_hits.size() > 0 and absf(float(chain_hits[0]) - dmg * 0.4) < 0.01, "连锁闪电: bounce damage 40 % of current damage")
	_effects().set(&"forced_roll", 0.99)
	# Burst pack: kill → 2.5 m explosion at 150 % (next tick).
	var victim: Node3D = _spawn_dummy(p.global_position + Vector3(-8, 0, -8), 1.0)
	var near: Node3D = _spawn_dummy(victim.global_position + Vector3(1.5, 0, 0), 1.0e6)
	var far: Node3D = _spawn_dummy(victim.global_position + Vector3(6.0, 0, 0), 1.0e6)
	await u.frames(1)
	var near_hp: float = float(near.get(&"health"))
	var far_hp: float = float(far.get(&"health"))
	_kill(victim)
	await u.frames(2)
	u.check(absf(near_hp - float(near.get(&"health")) - dmg * 1.5) < 0.5, "爆裂包: neighbour within 2.5 m takes 150 %% (%.1f)" % (near_hp - float(near.get(&"health"))))
	u.check(absf(far_hp - float(far.get(&"health"))) < 0.01, "爆裂包: enemy 6 m away untouched")
	# Mirror clone: active window every 10 s for 6 s; primary hits are copied.
	var fx: Node = _effects()
	var wait: float = float(fx.call(&"clone_wait", p))
	u.check(wait >= 0.0 and wait <= 10.0, "镜像分身: next clone within 10 s (%.1f)" % wait)
	fx.set(&"now", float(fx.get(&"now")) + wait + 0.01)
	fx.call(&"tick", 0.0)
	u.check(bool(fx.call(&"clone_active", p)), "镜像分身: clone active after the interval")
	var tank_hp: float = float(tank.get(&"health"))
	_hit(tank, 100.0, p, &"test_primary")
	u.check(absf(tank_hp - float(tank.get(&"health")) - 200.0) < 0.5, "镜像分身: primary hit copied by the clone (×2 total)")
	fx.call(&"tick", 6.1)
	u.check(not bool(fx.call(&"clone_active", p)), "镜像分身: clone ends after 6 s")
	# AI teammates get white upgrades on their own stacks.
	eco.call(&"grant_bot_whites", 3)
	var bot_total: int = 0
	for id in (heroes[1].get(&"bot_upgrades") as Dictionary).keys():
		bot_total += int(heroes[1].get(&"bot_upgrades")[id])
		u.check(int(catalog.call(&"rarity", id)) == 0, "bot upgrade %s is white" % id)
	u.check(bot_total == 3, "bot received 3 white upgrades (%d)" % bot_total)
	heroes[1].set(&"bot_upgrades", {})
	heroes[2].set(&"bot_upgrades", {})
	rs.set(&"upgrades", {})
	_effects().set(&"forced_roll", -1.0)
	p.set(&"rng", RandomNumberGenerator.new())
	await _clear_enemies()


# --- Chests, shrines, supply -------------------------------------------------------------------

func _check_objects() -> void:
	var eco: Node = _economy()
	var p: Node3D = _player()
	# Freeze the run timer so prices cannot tick up between steps.
	rs.set(&"running", false)
	var chest: Node3D = null
	for c in get_nodes_in_group(&"squad_chest"):
		if String(c.get(&"kind")) == "normal" and not bool(c.get(&"opened")):
			chest = c
			break
	var price: int = int(chest.call(&"price"))
	rs.set(&"coins", price - 1)
	p.call(&"teleport_to", chest.global_position + Vector3(0, 0, 1.5))
	await u.frames(2)
	await _press_interact(p)
	u.check(not bool(chest.get(&"opened")) and int(rs.get(&"coins")) == price - 1, "chest stays shut when the wallet is short")
	rs.set(&"coins", price + 5)
	var opened_before: int = (signal_log["chest_opened"] as Array).size()
	await _press_interact(p)
	u.check(bool(chest.get(&"opened")), "interact opens an affordable chest")
	u.check(int(rs.get(&"coins")) == 5, "chest price paid (%d left)" % int(rs.get(&"coins")))
	u.check((signal_log["chest_opened"] as Array).size() == opened_before + 1, "chest_opened emitted")
	var got: StringName = chest.get(&"last_upgrade")
	u.check(int(rs.call(&"upgrade_stacks", got)) == 1, "chest upgrade %s added to the player" % got)
	# Chance shrine: 3 uses max, price 0.6 ×.
	var shrine: Node3D = null
	for s in get_nodes_in_group(&"squad_shrine"):
		if s.has_method(&"price") and s.get(&"uses_left") != null:
			shrine = s
			break
	rs.set(&"coins", 10000)
	p.call(&"teleport_to", shrine.global_position + Vector3(0, 0, 1.5))
	await u.frames(2)
	for i in 4:
		await _press_interact(p)
	u.check(int(shrine.get(&"tries")) == 3 and int(shrine.get(&"uses_left")) == 0, "chance shrine: 3 uses then exhausted")
	# Combat shrine: wave, then a green upgrade when cleared.
	var combat: Node3D = null
	for s in get_nodes_in_group(&"squad_shrine"):
		if s.get(&"wave") != null:
			combat = s
			break
	p.call(&"teleport_to", combat.global_position + Vector3(0, 0, 1.5))
	await u.frames(2)
	var ups_before: int = (signal_log["upgrade_gained"] as Array).size()
	await _press_interact(p)
	var wave: Array = combat.get(&"wave")
	u.check(wave.size() > 0, "combat shrine spawns a wave (%d enemies)" % wave.size())
	for e in wave:
		if is_instance_valid(e) and bool(e.call(&"is_alive")):
			_kill(e)
	await u.frames(3)
	var reward: StringName = combat.get(&"reward")
	var catalog: Script = load("res://game/squad/run/upgrade_catalog.gd")
	u.check(reward != &"" and int(catalog.call(&"rarity", reward)) == 1, "combat shrine cleared → green upgrade (%s)" % reward)
	u.check((signal_log["upgrade_gained"] as Array).size() > ups_before, "upgrade_gained emitted for the shrine reward")
	# Supply station heals 40 % once.
	var supply: Node3D = get_nodes_in_group(&"squad_supply")[0]
	var maxh: float = float(p.call(&"max_health"))
	p.set(&"health", maxh * 0.3)
	p.call(&"teleport_to", supply.global_position + Vector3(0, 0, 1.5))
	await u.frames(2)
	await _press_interact(p)
	u.check(absf(float(p.get(&"health")) - maxh * 0.7) < 1.0, "supply station heals 40 %% max health (%.0f / %.0f)" % [float(p.get(&"health")), maxh])
	u.check(bool(supply.get(&"used")), "supply station is single use")
	rs.set(&"upgrades", {})
	rs.set(&"coins", 0)
	rs.set(&"running", true)
	await _clear_enemies()


func _press_interact(hero: Node3D) -> void:
	var intent: Object = hero.get(&"intent")
	intent.set(&"interact", true)
	await u.frames(2)
	intent.set(&"interact", false)
	await u.frames(2)


# --- Teleporter --------------------------------------------------------------------------------

func _check_teleporter() -> void:
	var tp: Node3D = run.get(&"teleporter")
	var p: Node3D = _player()
	objective_log.clear()
	# Keep the bots far away so only the player decides "inside".
	heroes[1].call(&"teleport_to", tp.global_position + Vector3(60, 0, 60))
	heroes[2].call(&"teleport_to", tp.global_position + Vector3(-60, 0, 60))
	p.call(&"teleport_to", tp.global_position + Vector3(0, 0, 3.5))
	await u.frames(2)
	await _press_interact(p)
	u.check(int(tp.get(&"state")) == 1, "interact starts the teleporter")
	u.check((signal_log["teleporter_activated"] as Array).size() == 1, "teleporter_activated emitted")
	var guardian: Node3D = tp.get(&"guardian")
	u.check(guardian != null and guardian.is_inside_tree() and guardian.get(&"size_class") == &"boss", "guardian spawned beside the node")
	var g_flat: float = Vector2(guardian.global_position.x - tp.global_position.x, guardian.global_position.z - tp.global_position.z).length() if guardian != null else INF
	u.check(g_flat < 15.0, "guardian lands within 15 m of the node (%.1f m)" % g_flat)
	u.check(bool(_director().get(&"charging")), "director in charging mode (×2 income)")
	u.check(String(_objective().get(&"step")) == "charge_teleporter" and _objective().get(&"target") == tp, "objective → charge_teleporter, target node")
	# Inside: charge advances.
	for i in 60:
		await physics_frame
	var c1: float = float(tp.get(&"charge"))
	u.check(c1 > 0.9 and c1 < 1.2, "1 s inside the circle → ~1 s charge (%.2f)" % c1)
	# Outside 18 m: no progress.
	p.call(&"teleport_to", tp.global_position + Vector3(0, 0, 19.0))
	for i in 60:
		await physics_frame
	u.check(absf(float(tp.get(&"charge")) - c1) < 0.05, "outside 18 m the charge holds")
	u.check(not bool(tp.get(&"inside")), "inside flag false outside")
	# Downed hero inside does not count.
	p.call(&"teleport_to", tp.global_position + Vector3(0, 0, 3.5))
	p.call(&"take_damage", 1.0e6, p.global_position, &"test")
	for i in 30:
		await physics_frame
	u.check(absf(float(tp.get(&"charge")) - c1) < 0.05, "a downed hero in the circle does not charge")
	u.check(String(_objective().get(&"step")) == "charge_teleporter", "player downed: objective unchanged (no self revive step)")
	p.call(&"revive", heroes[1], 0.4)
	# Fast-forward the charge to just below full, guardian still alive → defeat_guardian step.
	tp.set(&"charge", 89.9)
	for i in 20:
		await physics_frame
	for i in 240:
		if guardian == null or not is_instance_valid(guardian) or guardian.get(&"state") != &"landing":
			break
		await physics_frame
	u.check(bool(tp.call(&"is_charged")), "charge reaches 100 %")
	u.check(int(tp.get(&"state")) == 1, "guardian alive: node not ready yet")
	u.check(String(_objective().get(&"step")) == "defeat_guardian" and _objective().get(&"target") == guardian, "objective → defeat_guardian, target guardian")
	u.check(not bool(_director().get(&"charging")), "charging income ends at 100 %")
	_kill(guardian)
	await u.frames(3)
	u.check(int(tp.get(&"state")) == 2, "guardian down + 100 % → node ready (gold)")
	u.check((signal_log["teleporter_charged"] as Array).size() == 1, "teleporter_charged emitted")
	u.check(String(_objective().get(&"step")) == "enter_teleporter" and _objective().get(&"target") == tp, "objective → enter_teleporter, target node")
	var steps: Array = objective_log.map(func(e: Array) -> String: return String(e[0]))
	u.check(steps == ["charge_teleporter", "defeat_guardian", "enter_teleporter"], "objective step order %s" % [steps])
	var done: Array = _objective().get(&"done_steps")
	u.check(done.size() == 3, "objective panel ticks all three steps")
	# Downed bot inserts revive step; teleport revives at 50 %.
	heroes[1].call(&"teleport_to", tp.global_position + Vector3(4, 0, 0))
	heroes[1].call(&"take_damage", 1.0e6, heroes[1].global_position, &"test")
	await u.frames(1)
	u.check(String(_objective().get(&"step")) == "revive_ally" and _objective().get(&"target") == heroes[1], "downed teammate inserts revive_ally targeting them")
	u.check(String(_objective().call(&"main_step")) == "enter_teleporter", "main step kept under the revive insert")
	heroes[2].call(&"teleport_to", tp.global_position + Vector3(-4, 0, 0))
	await _press_interact(p)
	u.check(int(tp.get(&"state")) == 3, "interact on the gold node teleports")
	var moved: bool = await _wait_state(4, 30)
	u.check(moved, "run flow enters the teleport transition")
	var ok: bool = (await _wait_settled(700)) == 3
	u.check(ok and int(rs.get(&"map_index")) == 2, "map 2 starts after the teleport")
	u.check((signal_log["map_cleared"] as Array).size() == 1, "map_cleared emitted for map 1")
	u.check(bool(heroes[1].call(&"is_alive")) and not bool(heroes[1].call(&"is_downed")), "downed teammate revived on the next map")
	var bot_max: float = float(heroes[1].call(&"max_health"))
	u.check(absf(float(heroes[1].get(&"health")) - bot_max * 0.5) < 1.0, "revived at 50 %% health (%.0f / %.0f)" % [float(heroes[1].get(&"health")), bot_max])
	u.check(String(_objective().get(&"step")) == "find_teleporter", "map 2 objective restarts at find_teleporter")
	u.check(int(_director().call(&"alive_count")) == 0, "enemies cleared at the map change")
	u.check(guardian == null or not is_instance_valid(guardian), "old guardian removed")
	var bots_white: int = 0
	for id in (heroes[2].get(&"bot_upgrades") as Dictionary).keys():
		bots_white += int(heroes[2].get(&"bot_upgrades")[id])
	u.check(bots_white == 3, "bots gain 3 white upgrades per completed map (%d)" % bots_white)


# --- Map chain, difficulty carry-over, arena, ending -------------------------------------------

func _check_chain_and_arena() -> void:
	var coeffs: Array[float] = [float(rs.call(&"coeff"))]
	var elapsed_before: float = float(rs.get(&"elapsed"))
	for index in [3, 4]:
		await _finish_current_map()
		u.check(int(rs.get(&"map_index")) == index, "teleport chain reaches map %d" % index)
		coeffs.append(float(rs.call(&"coeff")))
	u.check(coeffs[0] < coeffs[1] and coeffs[1] < coeffs[2], "difficulty carries over and grows across maps %s" % [coeffs])
	u.check(float(rs.get(&"elapsed")) > elapsed_before, "run timer keeps running across maps")
	var expected4: float = _coeff_at(float(rs.get(&"elapsed")))
	u.check(absf(float(rs.call(&"coeff")) - expected4) < 0.001, "map 4 coeff includes 1.2^3 map factor")
	await _finish_current_map()
	u.check(int(rs.get(&"map_index")) == 5 and bool(run.call(&"in_arena")), "after map 4 the final arena starts")
	var arena_ok: bool = await _wait_state(5, 400)
	u.check(arena_ok, "arena state after landing")
	var boss: Node3D = run.get(&"final_boss")
	u.check(boss != null and boss.get(&"size_class") == &"boss", "final boss spawned")
	u.check(String(_objective().get(&"step")) == "defeat_algorithm" and _objective().get(&"target") == boss, "objective → defeat_algorithm, target boss")
	u.check(run.get(&"teleporter") == null, "arena has no teleporter")
	var map_starts: Array = signal_log["map_started"]
	u.check(map_starts.size() == 5, "map_started for 4 maps + arena (%d)" % map_starts.size())
	_kill(boss)
	await u.frames(3)
	u.check(int(run.get(&"state")) == 6, "final boss down → run won")
	var won: Array = signal_log["run_won"]
	u.check(won.size() == 1, "run_won emitted")
	if won.size() == 1:
		var stats: Dictionary = won[0][0]
		u.check((stats["maps"] as Array).size() == 5 and stats.has("mvp_hero") and float(stats["elapsed"]) > 0.0, "ending stats: per-map records, total time, MVP")
		u.data["won_stats_maps"] = (stats["maps"] as Array).size()
	u.check(String(_objective().get(&"step")) == "victory", "objective → victory")
	u.check(not bool(rs.get(&"running")), "run timer stops at the ending")


func _finish_current_map() -> void:
	if await _wait_settled(400) != 3:
		u.check(false, "map %d never left landing" % int(rs.get(&"map_index")))
		return
	var tp: Node3D = run.get(&"teleporter")
	var p: Node3D = _player()
	for h in heroes:
		h.call(&"teleport_to", tp.global_position + Vector3(randf_range(-3, 3), 0, 3.5))
	await u.frames(2)
	tp.call(&"activate")
	var guardian: Node3D = tp.get(&"guardian")
	tp.set(&"charge", 89.95)
	await u.frames(10)
	# The guardian drops from 28 m and is immune until it lands.
	for i in 240:
		if guardian == null or not is_instance_valid(guardian) or guardian.get(&"state") != &"landing":
			break
		await physics_frame
	if guardian != null and is_instance_valid(guardian):
		_kill(guardian)
	await u.frames(3)
	p.call(&"teleport_to", tp.global_position + Vector3(0, 0, 3.5))
	await u.frames(1)
	await _press_interact(p)
	await _wait_settled(700)
	await u.frames(2)


# --- Failure and falling -----------------------------------------------------------------------

func _check_failure_and_fall() -> void:
	# Fresh run for the failure path.
	run.call(&"start_run", [&"root", &"sudo", &"patch"] as Array[StringName], &"standard")
	var landed: bool = await _wait_state(3, 400)
	u.check(landed, "second run lands")
	var p: Node3D = _player()
	# Fall: below kill_y → back to recent ground with 10 % max health lost.
	for i in 60:
		await physics_frame
	var ground: Vector3 = p.global_position
	var maxh: float = float(p.call(&"max_health"))
	p.set(&"health", maxh)
	p.set(&"shield", 0.0)
	var falls0: int = int(run.get(&"falls"))
	p.call(&"teleport_to", Vector3(ground.x + 200.0, -35.0, ground.z))
	await u.frames(2)
	u.check(int(run.get(&"falls")) == falls0 + 1, "falling below kill_y is detected")
	u.check(p.global_position.y > -5.0 and Vector2(p.global_position.x - ground.x, p.global_position.z - ground.z).length() < 5.0, "hero returned to recent ground")
	u.check(absf(float(p.get(&"health")) - maxh * 0.9) < 1.0, "fall costs 10 %% max health (%.0f / %.0f)" % [float(p.get(&"health")), maxh])
	# All three heroes down → failure.
	for h in heroes:
		h.call(&"take_damage", 1.0e6, h.global_position, &"test")
	await u.frames(3)
	u.check(int(run.get(&"state")) == 7, "all heroes down → run failed")
	var failed: Array = signal_log["run_failed"]
	u.check(failed.size() == 1, "run_failed emitted once")
	if failed.size() == 1:
		var stats: Dictionary = failed[0][0]
		u.check(stats.has("map_index") and stats.has("elapsed") and stats.has("kills") and stats.has("upgrades") and String(stats.get("advice", "")) != "", "failure stats: map, time, kills, upgrades, advice")
		u.data["failure_advice"] = String(stats.get("advice", ""))
	u.check(String(_objective().get(&"step")) == "failed", "objective → failed")
	u.check(not bool(_director().get(&"active")), "director stops after failure")
