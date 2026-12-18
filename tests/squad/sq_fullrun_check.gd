extends "res://tests/squad/sq_m1_loop.gd"
## D36-FULLRUN (rendered): one whole Hero Squad run without map jumps (docs/execution/D36-FULLRUN.md).
## Full run (25-35 min, longer than the 600 s cap of engine-cli check run), normal rendered window:
##   "$GODOT_BIN" --path <wt> --script res://tests/squad/sq_fullrun_check.gd --fixed-fps 60 -- seed=3621
## Smoke variant (map 1 until map 2 has landed):
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_fullrun_check.gd --label D36-FULLRUN
##       --timeout 600 -- quick=1
## User args (key=value): seed (default 3621), hero (daemon / root / sudo / patch, default daemon),
## quick (1 = stop on map 2), max_wall (wall seconds, default 4800), max_game (game seconds, 3600).
## Prints SQ_FULLRUN_RESULT checks=N failures=M; result.json, trace.jsonl, trace_summary.json,
## ledger_mN.jsonl and screenshots go to CHECK_OUT or docs/execution/D36-FULLRUN/.
## Rules: main menu 「英雄小队」, hero card, 「标准」 and 「开始清理」 get real mouse clicks (seed and
## trace are set on RunFlow / EncounterTrace before the start click). Afterwards a pilot writes only
## the player's HeroIntent (move, look, aim, primary, skills, jump); chests, supply stations, the
## node and the teleport use the real F key (sq_interact through the desktop writer); revives hold
## the real F key. No goto_map, no health / upgrade / coin edits, no emitted events. AI teammates run
## BotBrain. A squad wipe records the failure point and clicks 「再来一次」 once.

const RECORDER := "res://game/squad/run/encounter_trace.gd"
const EVIDENCE := "res://docs/execution/D36-FULLRUN"
const PYTHONS: Array[String] = ["python3", "/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
## Player health ratio below which supply stations (<= SUPPLY_RANGE m) and 修复芯 (<= CORE_RANGE m) are used.
const HP_LOW := 0.4
const SUPPLY_RANGE := 60.0
const CORE_RANGE := 12.0
const MELEE_REACH := 2.2
const RANGED_FIRE := 38.0
const STALL_SECONDS := 240.0
const CHARGE_LEASH := 10.0
const ARENA_RANGE := 20.0
const CHEST_PATH_MAX := 70.0

## Logger that keeps engine / script errors (warnings counted only) for the script-error list.
class ErrorLog extends Logger:
	var mutex: Mutex = Mutex.new()
	var rows: Dictionary = {}
	var warnings: int = 0

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var text: String = rationale if rationale != "" else code
		if text.begins_with("CHECK FAILED"):
			return
		mutex.lock()
		if error_type == ERROR_TYPE_WARNING:
			warnings += 1
		else:
			var kind: String = ["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"][clampi(error_type, 0, 3)]
			var key: String = "%s: %s (%s:%d %s)" % [kind, text, file, line, function]
			rows[key] = int(rows.get(key, 0)) + 1
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


var _errlog: ErrorLog
var _python: String = ""
var _tuning: Node
var _tuning_before: Dictionary = {}
var _tuning_md5: String = ""
var _trace: Node
var _args_map: Dictionary = {}
var hero_id: StringName = &"daemon"
var melee: bool = false
var quick: bool = false
var run_seed: int = 3621
var max_wall_s: float = 4800.0
var max_game_s: float = 3600.0
var _wall0: int = 0
var objective: Node
var guide: Node
var marker: Node
var panel: Control

# Run bookkeeping.
var attempts: Array[Dictionary] = []
var cur_map: Dictionary = {}
var finished_maps: Array[int] = []
var wins: Array = []
var fails: Array = []
var gate_ok: Array[String] = []
var gate_bad: Array[String] = []
var stalls: Array[Dictionary] = []
var _charged_maps: Dictionary = {}
var _supply_seen: Dictionary = {}
var _telegraphs: Array[Dictionary] = []
var _low_checked: bool = false
var _frame_last_us: int = 0
## Wall frame times (ms) of the current map (a packed array inside a Dictionary would be a copy).
var _map_frames: PackedFloat32Array = PackedFloat32Array()

# Pilot state.
var mode: StringName = &"fight"
var goal_node: Node3D
var errand: StringName = &""
var errand_node: Node3D
var _errand_t: float = 0.0
var _busy: bool = false
var _given_up: Array[Node3D] = []
var fight_follow: Node3D
var _strafe_left: float = 0.0
var _strafe_sign: float = 1.0
var supply_by_pilot: int = 0


func _run() -> void:
	_wall0 = Time.get_ticks_msec()
	_errlog = ErrorLog.new()
	OS.add_logger(_errlog)
	_args_map = _args()
	quick = str(_args_map.get("quick", "0")) == "1"
	run_seed = int(str(_args_map.get("seed", "3621")))
	hero_id = StringName(str(_args_map.get("hero", "daemon")))
	melee = hero_id == &"root"
	max_wall_s = float(str(_args_map.get("max_wall", "540" if quick else "4800")))
	max_game_s = float(str(_args_map.get("max_game", "3600")))
	if _out.is_empty():
		_out = ProjectSettings.globalize_path(EVIDENCE)
	DirAccess.make_dir_recursive_absolute(_out)
	for f in DirAccess.get_files_at(_out):
		if f.begins_with("trace_") and f.ends_with(".jsonl"):
			DirAccess.remove_absolute(_out.path_join(f))
	_data["args"] = _args_map
	_data["out"] = _out
	_data["launch"] = {"quick": quick, "seed": run_seed, "hero": String(hero_id), "physics_tps": Engine.physics_ticks_per_second,
			"display": DisplayServer.get_name(), "cmdline": OS.get_cmdline_args()}
	_python = _find_python()
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	_tuning = root.get_node_or_null("/root/GameTuning")
	_check(_tuning != null, "GameTuning autoload present")
	_tuning_before = _tuning_snapshot()
	_tuning_md5 = FileAccess.get_md5("res://tuning/gameplay.json")
	_connect_all()
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	if await _enter():
		await _play_run()
	await _wrap_up()


# --- Entry ---------------------------------------------------------------------------------------

func _enter() -> bool:
	var menus: Node = current_scene.get_node_or_null("GameRoot/MenuLayer/Menus")
	_check(menus != null, "main menu (GameRoot) shows")
	if menus == null:
		return false
	var button: Button = menus.call(&"squad_button") as Button
	await _click(button)
	var has_squad: Callable = func() -> bool: return current_scene.get_node_or_null("SquadRoot") != null
	await _until_frames(has_squad, 15000)
	var method: String = "mouse_click"
	if not bool(has_squad.call()):
		method = "pressed_signal"
		button.pressed.emit()
		await _until_frames(has_squad, 15000)
	squad = current_scene.get_node_or_null("SquadRoot")
	_data["menu_entry"] = method
	_check(squad != null and method == "mouse_click", "英雄小队 click opens SquadRoot (%s)" % method)
	if squad == null:
		return false
	await _frames(3)
	run = squad.get_node("Run")
	rs = squad.get_node("RunState")
	binder = squad.get_node("HudLayer/HudBinder")
	objective = run.get_node("ObjectiveState")
	guide = squad.get_node_or_null("HudLayer/SquadGuide")
	marker = squad.get_node_or_null("HudLayer/SupplyMarker")
	panel = squad.get_node("MenuLayer/ResultPanel") as Control
	_trace = squad.get_node("EncounterTrace")
	(load(RECORDER) as GDScript).set(&"_session_path", "")
	_trace.set(&"enabled", true)
	_trace.set(&"trace_dir", _out)
	run.set(&"forced_seed", run_seed)
	var select: Control = squad.get_node("MenuLayer/HeroSelect") as Control
	await _click(select.get_node("Layout/Cards/Card_%s" % hero_id) as Button)
	_check(StringName(select.get(&"selected")) == hero_id, "hero card click selects %s" % hero_id)
	await _click(select.get_node("Layout/DifficultyRow/Diff_standard") as Button)
	_check(StringName(select.get(&"difficulty")) == &"standard", "标准 difficulty chosen by a click")
	var start_button: Button = select.get_node("%StartButton") as Button
	await _click(start_button)
	var heroes: Node = squad.get_node("Heroes")
	var started: bool = await _until(func() -> bool: return heroes.get_child_count() == 3, 3.0)
	_check(started, "开始清理 click spawns the player and two AI teammates")
	if not started:
		return false
	_check(int(rs.get(&"run_seed")) == run_seed, "run_seed %d (forced %d)" % [int(rs.get(&"run_seed")), run_seed])
	return true


func _bind_hero() -> void:
	hero = squad.get(&"player_hero") as CharacterBody3D
	if hero != null:
		hero.call(&"set_input_owner", &"pilot")
	pilot_on = hero != null
	_set_errand(&"", null)
	_given_up.clear()
	_low_checked = false


# --- Whole run -----------------------------------------------------------------------------------

func _play_run() -> void:
	for attempt in 2:
		var outcome: String = "stall"
		for i in range(1, 5):
			outcome = await _play_map(i)
			if outcome != "next" or (quick and i == 1):
				break
		if quick:
			if outcome == "next":
				var map2: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3 and int(rs.get(&"map_index")) == 2, 30.0)
				_check(map2, "quick: map 2 lands and plays")
				await _shot("quick_map2_landing")
			_data["quick_outcome"] = outcome
			return
		if outcome == "next":
			outcome = await _arena()
		var st: int = int(run.get(&"state"))
		_close_map("won" if st == 6 else "failed" if st == 7 else outcome)
		if st == 6:
			await _ending_won()
			return
		if st != 7:
			_data["stopped"] = outcome
			return
		await _failure_screen(attempt)
		if attempt == 1 or not await _retry():
			return


## One map: landing, clear nearby, chests, node, charge + guardian, chests, teleport.
## Returns "next" (teleported), "over" (run ended), "stall" or "timeout".
func _play_map(i: int) -> String:
	var landed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3 and int(rs.get(&"map_index")) == i, 40.0)
	if not landed:
		return "over" if _run_over() else _stall("landing", i, Vector3.INF)
	var map: Node = squad.call(&"current_map") as Node
	while map != null and map.has_method(&"is_revealed") and not bool(map.call(&"is_revealed")):
		await process_frame
	if i == 1 or hero == null or not is_instance_valid(hero) or hero.get(&"input_owner") != &"pilot":
		_bind_hero()
	await _frames(2)
	await _shot("a%d_m%d_landing" % [attempts.size(), i])
	# Clear the enemies near the landing.
	mode = &"fight"
	leash_center = hero.global_position
	leash_radius = 12.0
	fight_follow = null
	prefer = null
	await _until(func() -> bool: return _quiet_near(25.0), 45.0)
	if _run_over():
		return "over"
	await _chest_round()
	if _run_over():
		return "over"
	tp = run.get(&"teleporter") as Node3D
	_check(tp != null and objective.get(&"target") == tp, "m%d: objective target is the node" % i)
	if tp == null:
		return _stall("no_teleporter", i, Vector3.INF)
	var r: String = await _travel(tp, float(tp.get(&"interact_radius")) - 0.5, "node_travel", i)
	if r != "ok":
		return r
	for k in 3:
		await _press_interact()
		await _seconds(0.3)
		if int(tp.get(&"state")) != 0 or _run_over():
			break
		r = await _travel(tp, float(tp.get(&"interact_radius")) - 0.8, "node_travel", i)
		if r != "ok":
			return r
	if _run_over():
		return "over"
	_check(int(tp.get(&"state")) == 1, "m%d: real F starts the node" % i)
	if int(tp.get(&"state")) != 1:
		return _stall("node_start", i, tp.global_position)
	r = await _charge(i)
	if r != "ok":
		return r
	await _chest_round()
	if _run_over():
		return "over"
	return await _teleport(i)


var tp: Node3D


func _charge(i: int) -> String:
	var guardian: Node3D = tp.get(&"guardian") as Node3D
	prefer = guardian
	mode = &"fight"
	leash_center = tp.global_position
	leash_radius = CHARGE_LEASH
	var shot_taken: bool = false
	var best: float = -1.0
	var last_gain: float = 0.0
	var t: float = 0.0
	while int(tp.get(&"state")) != 2:
		if _run_over():
			return "over"
		if _caps_hit():
			return "timeout"
		var ratio: float = float(tp.call(&"ratio"))
		var g_hp: float = 0.0
		if guardian != null and is_instance_valid(guardian) and _alive(guardian):
			g_hp = float(guardian.call(&"health_ratio"))
		var progress: float = ratio + (1.0 - g_hp)
		if progress > best + 0.002:
			best = progress
			last_gain = t
		if t - last_gain > STALL_SECONDS:
			return _stall("charge", i, tp.global_position)
		# Charged but the guardian still stands outside the circle: follow it.
		if ratio >= 1.0 and g_hp > 0.0:
			fight_follow = guardian
		if not shot_taken and ratio > 0.3:
			shot_taken = true
			await _shot("a%d_m%d_charge" % [attempts.size(), i])
		await physics_frame
		t += STEP
	fight_follow = null
	prefer = null
	cur_map["charge_s"] = snappedf(t, 0.1)
	return "ok"


func _teleport(i: int) -> String:
	for k in 3:
		var r: String = await _travel(tp, float(tp.get(&"interact_radius")) - 0.8, "teleport_travel", i)
		if r != "ok":
			return r
		await _press_interact()
		if await _until(func() -> bool: return int(run.get(&"state")) == 4, 1.0):
			break
	if int(run.get(&"state")) != 4:
		return "over" if _run_over() else _stall("teleport_press", i, tp.global_position)
	var next: bool = await _until(func() -> bool: return int(rs.get(&"map_index")) == i + 1, 25.0)
	_check(next, "m%d: real F on the charged node teleports to map %d" % [i, i + 1])
	return "next" if next else _stall("teleport_load", i, Vector3.INF)


func _arena() -> String:
	var ok: bool = await _until(func() -> bool: return int(run.get(&"state")) == 5, 40.0)
	if not ok:
		return "over" if _run_over() else _stall("arena_enter", 5, Vector3.INF)
	var map: Node = squad.call(&"current_map") as Node
	while map != null and map.has_method(&"is_revealed") and not bool(map.call(&"is_revealed")):
		await process_frame
	_check(map != null and map.scene_file_path.ends_with("ArenaCore.tscn"), "map 5 is ArenaCore")
	await _shot("a%d_m5_landing" % attempts.size())
	var boss: Node3D = run.get(&"final_boss") as Node3D
	_check(boss != null and is_instance_valid(boss), "algorithm boss spawned in the arena")
	if boss == null:
		return _stall("arena_boss", 5, Vector3.INF)
	prefer = boss
	fight_follow = boss
	leash_center = Vector3.INF
	mode = &"fight"
	var best: float = 0.0
	var last_gain: float = 0.0
	var t: float = 0.0
	var shot_taken: bool = false
	var min_ratio: float = 1.0
	while not _run_over():
		if _caps_hit():
			return "timeout"
		var ratio: float = float(boss.call(&"health_ratio")) if is_instance_valid(boss) else 0.0
		min_ratio = minf(min_ratio, ratio)
		if 1.0 - ratio > best + 0.002:
			best = 1.0 - ratio
			last_gain = t
		if t - last_gain > STALL_SECONDS:
			cur_map["boss_min_ratio"] = snappedf(min_ratio, 0.001)
			return _stall("arena_fight", 5, boss.global_position if is_instance_valid(boss) else Vector3.INF)
		if not shot_taken and (ratio < 0.7 or t > 40.0) and is_instance_valid(boss) and _on_screen(boss):
			shot_taken = true
			await _shot("a%d_m5_boss" % attempts.size())
		await physics_frame
		t += STEP
	cur_map["boss_min_ratio"] = snappedf(min_ratio, 0.001)
	cur_map["boss_s"] = snappedf(t, 0.1)
	prefer = null
	fight_follow = null
	return "over"


func _ending_won() -> void:
	pilot_on = false
	await _frames(8)
	_check(wins.size() >= 1, "run_won emitted")
	_check(panel.visible, "ending panel shown")
	await _shot("a%d_ending" % attempts.size())
	if wins.is_empty():
		return
	var stats: Dictionary = wins[wins.size() - 1] as Dictionary
	_data["won_stats"] = stats
	var missing: Array[String] = []
	for key in ["map_index", "elapsed", "kills", "level", "coins", "upgrades", "upgrade_count", "chests", "maps", "hero_ids", "difficulty", "mvp_hero"]:
		if not stats.has(key):
			missing.append(key)
	_check(missing.is_empty(), "ending summary fields complete (missing %s)" % str(missing))
	_check(int(stats.get("map_index", 0)) == 5, "ending on map 5")
	var rows: Array = stats.get("maps", []) as Array
	_check(rows.size() == 5, "ending has 5 per-map rows (%d)" % rows.size())
	_data["ending_text"] = String((panel.get_node("%ResultBody") as Label).text)


func _failure_screen(attempt: int) -> void:
	pilot_on = false
	var a: Dictionary = attempts[attempts.size() - 1]
	a["failed_at"] = {"map": int(rs.get(&"map_index")), "phase": String(fails[fails.size() - 1].get("phase", "")) if not fails.is_empty() else "",
			"elapsed": snappedf(float(rs.get(&"elapsed")), 0.1), "killer": String(fails[fails.size() - 1].get("killer_name", "")) if not fails.is_empty() else ""}
	await _until_frames(func() -> bool: return panel.visible, 5000)
	await _frames(6)
	_check(panel.visible, "attempt %d: failure panel shown" % (attempt + 1))
	await _shot("a%d_failed" % attempts.size())
	if not fails.is_empty():
		var stats: Dictionary = fails[fails.size() - 1] as Dictionary
		var missing: Array[String] = []
		for key in ["map_index", "elapsed", "kills", "level", "upgrades", "upgrade_count", "maps", "phase", "advice"]:
			if not stats.has(key):
				missing.append(key)
		_check(missing.is_empty(), "failure summary fields complete (missing %s)" % str(missing))


func _retry() -> bool:
	var button: Button = panel.get_node("%RetryButton") as Button
	var before: int = attempts.size()
	print("SQ_FULLRUN_MARK retry_click game_t=%.1f" % _game_time)
	await _click(button)
	print("SQ_FULLRUN_MARK retry_clicked game_t=%.1f" % _game_time)
	var ok: bool = await _until_frames(func() -> bool: return attempts.size() > before and int(run.get(&"state")) == 3 and int(rs.get(&"map_index")) == 1, 40000)
	_check(ok, "再来一次 (real click) starts a new attempt on map 1")
	_data["retry"] = {"clicked": true, "new_attempt": ok, "run_id": String(rs.get(&"run_id"))}
	return ok


# --- Phase helpers -------------------------------------------------------------------------------

func _travel(node: Node3D, reach: float, phase: String, i: int) -> String:
	mode = &"travel"
	goal_node = node
	var best: float = INF
	var last_gain: float = 0.0
	var t: float = 0.0
	while true:
		if _run_over():
			return "over"
		if _caps_hit():
			return "timeout"
		if node == null or not is_instance_valid(node):
			break
		var d: float = _flat(hero.global_position - node.global_position).length()
		if d <= reach and errand == &"" and not bool(hero.call(&"is_downed")):
			break
		if d < best - 1.0:
			best = d
			last_gain = t
		if t - last_gain > STALL_SECONDS:
			mode = &"fight"
			return _stall(phase, i, node.global_position)
		await physics_frame
		t += STEP
	mode = &"fight"
	goal_node = null
	return "ok"


## Open the nearest affordable chests (path <= CHEST_PATH_MAX m), at most 4, with the real F key.
func _chest_round() -> void:
	var tried: Array[Node3D] = []
	for k in 4:
		var chest: Node3D = _affordable_chest(tried)
		if chest == null:
			return
		tried.append(chest)
		var r: String = await _travel(chest, 1.5, "chest_travel", int(rs.get(&"map_index")))
		if r != "ok":
			return
		await _press_interact()
		await _seconds(0.3)
		if not bool(chest.get(&"opened")):
			_data["chest_misses"] = int(_data.get("chest_misses", 0)) + 1


func _affordable_chest(skip: Array[Node3D]) -> Node3D:
	var map: Node = squad.call(&"current_map") as Node
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D if map != null else null
	if region == null:
		return null
	var nav: RID = region.get_navigation_map()
	var coins: int = int(rs.get(&"coins"))
	var best: Node3D = null
	var best_len: float = CHEST_PATH_MAX
	for c in _chests():
		if c in skip or int(c.call(&"price")) > coins:
			continue
		var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, hero.global_position),
				NavigationServer3D.map_get_closest_point(nav, c.global_position), true, 1)
		if path.size() < 2 or _flat(path[path.size() - 1] - c.global_position).length() > 1.2:
			continue
		var length: float = 0.0
		for j in range(1, path.size()):
			length += path[j - 1].distance_to(path[j])
		if length < best_len:
			best_len = length
			best = c
	return best


func _quiet_near(radius: float) -> bool:
	return _enemies_near(hero.global_position, radius) == 0


func _caps_hit() -> bool:
	return float(Time.get_ticks_msec() - _wall0) / 1000.0 > max_wall_s or _game_time > max_game_s


## Record a stalled phase with a navigation reachability probe and a screenshot; returns "stall".
func _stall(phase: String, i: int, where: Vector3) -> String:
	var reach: Dictionary = {}
	if where != Vector3.INF and hero != null and is_instance_valid(hero):
		var map: Node = squad.call(&"current_map") as Node
		var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D if map != null else null
		if region != null:
			var nav: RID = region.get_navigation_map()
			var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, hero.global_position),
					NavigationServer3D.map_get_closest_point(nav, where), true, 1)
			var end_gap: float = _flat(path[path.size() - 1] - where).length() if path.size() >= 1 else INF
			reach = {"path_points": path.size(), "end_gap_m": snappedf(end_gap, 0.01), "reachable": path.size() >= 2 and end_gap <= 3.0}
	var row: Dictionary = {"attempt": attempts.size(), "map": i, "phase": phase, "game_t": snappedf(_game_time, 0.1),
			"hero_pos": str(hero.global_position) if hero != null and is_instance_valid(hero) else "", "goal": str(where), "nav": reach}
	stalls.append(row)
	push_warning("SQ_FULLRUN stall: " + str(row))
	_shot.call_deferred("stall_a%d_m%d_%s" % [attempts.size(), i, phase])
	return "stall"


# --- Bookkeeping ---------------------------------------------------------------------------------

func _connect_all() -> void:
	events.connect(&"run_started", func(_ids: Array[StringName], diff: StringName) -> void:
		_close_map("restart")
		attempts.append({"n": attempts.size() + 1, "difficulty": String(diff), "maps_started": [], "maps": []}))
	events.connect(&"map_started", _on_map_started)
	events.connect(&"map_cleared", _on_map_cleared)
	events.connect(&"run_won", func(s: Dictionary) -> void: wins.append(s))
	events.connect(&"run_failed", func(s: Dictionary) -> void:
		print("SQ_FULLRUN_MARK run_failed game_t=%.1f" % _game_time)
		fails.append(s))
	events.connect(&"teleporter_charged", _on_charged)
	events.connect(&"hero_damaged", func(h: Node3D, amount: float, _from: Vector3) -> void:
		if h == hero and not cur_map.is_empty():
			cur_map["damage"] = float(cur_map["damage"]) + amount)
	events.connect(&"hero_downed", func(h: Node3D) -> void:
		if not cur_map.is_empty():
			cur_map["downs_squad"] = int(cur_map["downs_squad"]) + 1
			if h == hero:
				cur_map["downs_player"] = int(cur_map["downs_player"]) + 1)
	events.connect(&"chest_opened", func(_c: Node3D, _u: StringName) -> void:
		if not cur_map.is_empty():
			cur_map["chests"] = int(cur_map["chests"]) + 1)
	events.connect(&"pickup_spawned", func(_p: Node3D, _id: StringName, kind: StringName, _v: float, _pos: Vector3) -> void:
		_bump("spawned_" + String(kind)))
	events.connect(&"pickup_taken", func(_id: StringName, kind: StringName, h: Node3D, _c: float, _m: StringName) -> void:
		_bump("taken_%s_%s" % [String(kind), "player" if h == hero else "bot"]))
	events.connect(&"pickup_expired", func(_id: StringName, kind: StringName, _pos: Vector3) -> void:
		_bump("expired_" + String(kind)))
	events.connect(&"telegraph", func(_e: Node3D, _k: StringName, pos: Vector3, radius: float, duration: float) -> void:
		# Ring-laser and phase circles (> 8 m) are not dodged by running; beams are jumped.
		if radius > 0.0 and radius <= 8.0:
			_telegraphs.append({"p": pos, "r": radius, "until": _game_time + duration + 0.2}))
	combat_events.connect(&"enemy_killed", func(_e: Node3D, _i: Object) -> void:
		kills += 1
		if not cur_map.is_empty():
			cur_map["kills"] = int(cur_map["kills"]) + 1)


func _bump(key: String) -> void:
	if cur_map.is_empty():
		return
	var cores: Dictionary = cur_map["cores"]
	cores[key] = int(cores.get(key, 0)) + 1


func _on_map_started(i: int, id: StringName) -> void:
	print("SQ_FULLRUN_MARK map_started %d %s game_t=%.1f" % [i, String(id), _game_time])
	_close_map("left")
	if attempts.is_empty():
		attempts.append({"n": 1, "maps_started": [], "maps": []})
	(attempts[attempts.size() - 1]["maps_started"] as Array).append(i)
	map_starts.append([i, String(id)])
	cur_map = {"attempt": attempts.size(), "index": i, "map_id": String(id), "t0": _game_time, "elapsed0": float(rs.get(&"elapsed")) if rs != null else 0.0,
			"kills": 0, "damage": 0.0, "downs_player": 0, "downs_squad": 0, "chests": 0, "supply_uses": 0, "supply_by_pilot": 0,
			"cores": {}, "result": "open"}
	_map_frames = PackedFloat32Array()


func _on_map_cleared(i: int) -> void:
	var charged: bool = bool(_charged_maps.get("%d_%d" % [attempts.size(), i], false))
	var label: String = "a%d m%d" % [attempts.size(), i]
	_check(charged, "%s: gate opened (charge + guardian) before the teleport" % label)
	if tp != null and is_instance_valid(tp):
		_check(float(tp.call(&"ratio")) >= 1.0 and bool(tp.get(&"guardian_defeated")), "%s: node charged and guardian down at teleport" % label)
	if not finished_maps.has(i):
		finished_maps.append(i)
	_close_map("teleported")


func _on_charged(node: Node3D) -> void:
	var ok: bool = float(node.call(&"ratio")) >= 1.0 and bool(node.get(&"guardian_defeated"))
	var label: String = "a%d m%d" % [attempts.size(), int(rs.get(&"map_index"))]
	(gate_ok if ok else gate_bad).append(label)
	_charged_maps["%d_%d" % [attempts.size(), int(rs.get(&"map_index"))]] = true


func _close_map(result: String) -> void:
	if cur_map.is_empty():
		return
	cur_map["result"] = result
	cur_map["seconds"] = snappedf(_game_time - float(cur_map["t0"]), 0.1)
	cur_map["run_seconds"] = snappedf(float(rs.get(&"elapsed")) - float(cur_map["elapsed0"]), 0.1) if rs != null else 0.0
	cur_map["level"] = int(rs.get(&"level")) if rs != null else 0
	cur_map["coins_end"] = int(rs.get(&"coins")) if rs != null else 0
	cur_map["upgrades_end"] = _upgrade_total() if rs != null else 0
	cur_map["damage"] = snappedf(float(cur_map["damage"]), 0.1)
	cur_map["frame_ms"] = _frame_stats(_map_frames)
	_map_frames = PackedFloat32Array()
	if not attempts.is_empty():
		(attempts[attempts.size() - 1]["maps"] as Array).append(cur_map)
	cur_map = {}


static func _frame_stats(frames: PackedFloat32Array) -> Dictionary:
	if frames.is_empty():
		return {}
	var sorted: Array = Array(frames)
	sorted.sort()
	var total: float = 0.0
	var over: int = 0
	for f in sorted:
		total += float(f)
		if float(f) > 100.0:
			over += 1
	var n: int = sorted.size()
	return {"frames": n, "avg": snappedf(total / float(n), 0.01), "p95": snappedf(float(sorted[mini(n - 1, int(n * 0.95))]), 0.01),
			"max": snappedf(float(sorted[n - 1]), 0.01), "over_100": over}


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_usec()
	if _frame_last_us > 0 and not cur_map.is_empty():
		_map_frames.append(float(now - _frame_last_us) / 1000.0)
	_frame_last_us = now
	return false


# --- Pilot (writes the player's HeroIntent only) -------------------------------------------------

func _physics_process(delta: float) -> bool:
	_game_time += delta
	_watch_supply()
	if not pilot_on or hero == null or not is_instance_valid(hero) or hero.get(&"input_owner") != &"pilot":
		return false
	_low_health_probe()
	_update_errand(delta)
	var intent: Object = hero.get(&"intent")
	_retarget_left -= delta
	if _retarget_left <= 0.0:
		_retarget_left = 0.2
		target = _pick_target()
	if target != null and not _alive(target):
		target = null
	var dir: Vector3 = _pilot_dir(delta)
	var look_point: Vector3 = Vector3.INF
	if target != null:
		look_point = _enemy_point(target)
	elif dir != Vector3.ZERO:
		look_point = _eye() + dir * 10.0
	var turned: bool = false
	if look_point != Vector3.INF:
		turned = _turn(look_point, delta, intent)
	else:
		intent.set(&"look", Vector2.ZERO)
	intent.set(&"move", hero.call(&"world_to_move", dir) if dir != Vector3.ZERO else Vector2.ZERO)
	intent.set(&"aim_point", look_point if target != null else Vector3.ZERO)
	var dist: float = _eye().distance_to(look_point) if target != null else INF
	intent.set(&"primary", target != null and turned and dist <= (6.0 if melee else RANGED_FIRE))
	_skill_left -= delta
	if target != null and turned and _skill_left <= 0.0:
		_skill_left = 0.5
		var big: bool = StringName(str(target.get(&"size_class"))) in [&"large", &"boss"] or target == prefer
		var crowd: bool = _enemies_near(_enemy_point(target), 6.0) >= 3
		if float(hero.call(&"burst_value")) >= 100.0 and (big or crowd):
			intent.set(&"burst_pressed", true)
		elif (big or crowd) and (hero.call(&"skill_cooldown", &"secondary") as Vector2).x <= 0.0:
			intent.set(&"secondary_pressed", true)
	return false


func _pilot_dir(delta: float) -> Vector3:
	var pos: Vector3 = hero.global_position
	_jump_laser()
	for tg in _telegraphs:
		if float(tg["until"]) < _game_time:
			continue
		var off: Vector3 = _flat(pos - (tg["p"] as Vector3))
		if off.length() < float(tg["r"]) + 0.6:
			return off.normalized() if off.length() > 0.05 else Vector3.RIGHT
	_telegraphs = _telegraphs.filter(func(tg: Dictionary) -> bool: return float(tg["until"]) >= _game_time)
	var want: Vector3 = Vector3.INF
	var radius: float = 0.5
	var node_ok: bool = errand_node != null and is_instance_valid(errand_node)
	if errand == &"hold":
		return Vector3.ZERO
	if errand == &"supply" and node_ok:
		want = errand_node.global_position
		radius = float(errand_node.get(&"interact_radius")) - 0.8
	elif errand == &"core" and node_ok:
		want = errand_node.global_position
		radius = 0.4
	elif errand == &"revive" and node_ok:
		want = errand_node.global_position
		radius = float(errand_node.get(&"revive_range")) - 0.9
	elif mode == &"travel" and goal_node != null and is_instance_valid(goal_node):
		want = goal_node.global_position
		radius = 1.0
	else:
		var center: Vector3 = leash_center
		var lr: float = leash_radius
		if fight_follow != null and is_instance_valid(fight_follow) and _alive(fight_follow):
			center = fight_follow.global_position
			lr = MELEE_REACH if melee else ARENA_RANGE
		if melee and target != null and (center == Vector3.INF or _flat(target.global_position - center).length() <= lr + MELEE_REACH):
			if _flat(target.global_position - pos).length() > MELEE_REACH:
				want = target.global_position
				radius = MELEE_REACH
		if want == Vector3.INF and center != Vector3.INF and _flat(pos - center).length() > lr:
			want = center
			radius = lr * 0.6
		if want == Vector3.INF and target != null and not melee:
			# Ranged: strafe sideways while shooting (stay inside the leash).
			_strafe_left -= delta
			if _strafe_left <= 0.0:
				_strafe_left = 1.2
				_strafe_sign = -_strafe_sign
			var to_t: Vector3 = _flat(target.global_position - pos).normalized()
			return to_t.cross(Vector3.UP) * _strafe_sign * 0.7
	if want == Vector3.INF or _flat(pos - want).length() <= radius:
		_stuck_left = 1.5
		_stuck_mark = pos
		return Vector3.ZERO
	return _nav_dir(want, delta)


## Ring laser: jump when a beam of the boss sweeps to within 0.3 s of the hero (players jump it).
func _jump_laser() -> void:
	var boss: Node3D = prefer
	if boss == null or not is_instance_valid(boss) or not boss.has_method(&"tile_radius"):
		return
	if StringName(boss.get(&"_attack")) != &"algorithm_ring_laser" or StringName(boss.get(&"state")) != &"attack":
		return
	var off: Vector3 = _flat(hero.global_position - boss.global_position)
	if off.length() > float(boss.get(&"laser_length")) or off.length() < 0.5:
		return
	var dir: Vector3 = boss.get(&"_attack_dir") as Vector3
	var angle: float = float(boss.get(&"_laser_angle"))
	var beams: int = int(boss.get(&"laser_beams"))
	var lead: float = deg_to_rad(float(boss.get(&"laser_turn_speed"))) * 0.3
	var hero_angle: float = atan2(off.x, off.z)
	for i in beams:
		var beam: Vector3 = dir.rotated(Vector3.UP, angle + TAU * float(i) / float(beams))
		var ahead: float = angle_difference(atan2(beam.x, beam.z), hero_angle)
		if ahead >= -0.08 and ahead <= lead:
			hero.get(&"intent").set(&"jump_pressed", true)
			_data["laser_jumps"] = int(_data.get("laser_jumps", 0)) + 1
			return


func _nav_dir(want: Vector3, delta: float) -> Vector3:
	var pos: Vector3 = hero.global_position
	if _side_left > 0.0:
		_side_left -= delta
		return _side_dir
	_repath_left -= delta
	if _path.is_empty() or _repath_left <= 0.0 or _path_goal.distance_to(want) > 1.0:
		_repath(want)
	while _path_i < _path.size() and _flat(pos - _path[_path_i]).length() < 0.6:
		_path_i += 1
	var next: Vector3 = _path[_path_i] if _path_i < _path.size() else want
	var dir: Vector3 = _flat(next - pos).normalized()
	_stuck_left -= delta
	if _stuck_left <= 0.0:
		if pos.distance_to(_stuck_mark) < 0.8:
			hero.get(&"intent").set(&"jump_pressed", true)
			_side_dir = dir.rotated(Vector3.UP, PI * 0.5 * (1.0 if randf() < 0.5 else -1.0))
			_side_left = 0.5
			_repath_left = 0.0
		_stuck_left = 1.5
		_stuck_mark = pos
	return dir


## Low health: supply station (<= 60 m, real F) or a 修复芯 within 12 m; downed teammates nearby get
## revived by holding the real F key.
func _update_errand(delta: float) -> void:
	_errand_t += delta
	if _busy:
		return
	var downed: bool = bool(hero.call(&"is_downed"))
	var ratio: float = _hp_ratio()
	if errand == &"supply":
		if errand_node == null or not is_instance_valid(errand_node) or bool(errand_node.get(&"used")) or downed:
			_set_errand(&"", null)
		elif _errand_t > 45.0:
			_given_up.append(errand_node)
			_set_errand(&"", null)
		elif _flat(hero.global_position - errand_node.global_position).length() <= float(errand_node.get(&"interact_radius")) - 0.6:
			_use_station()
		return
	if errand == &"core":
		if errand_node == null or not is_instance_valid(errand_node) or not bool(errand_node.call(&"is_available")) or downed or _errand_t > 8.0:
			_set_errand(&"", null)
		return
	if errand == &"revive":
		if errand_node == null or not is_instance_valid(errand_node) or not bool(errand_node.call(&"is_downed")) or downed or _errand_t > 20.0:
			_set_errand(&"", null)
		elif _flat(hero.global_position - errand_node.global_position).length() <= float(errand_node.get(&"revive_range")) - 0.7:
			_hold_revive()
		return
	if downed or errand != &"":
		return
	if ratio < HP_LOW:
		var st: Node3D = _nearest_station()
		if st != null:
			_set_errand(&"supply", st)
			return
		var core: Node3D = _nearest_core(CORE_RANGE)
		if core != null:
			_set_errand(&"core", core)
			return
	if ratio > 0.35:
		for node in get_nodes_in_group(&"squad_hero"):
			var h: Node3D = node as Node3D
			if h != null and h != hero and bool(h.call(&"is_downed")) and _flat(h.global_position - hero.global_position).length() <= 20.0:
				_set_errand(&"revive", h)
				return


func _set_errand(e: StringName, node: Node3D) -> void:
	errand = e
	errand_node = node
	_errand_t = 0.0
	_path = PackedVector3Array()


func _use_station() -> void:
	_busy = true
	var st: Node3D = errand_node
	await _press_interact()
	if st != null and is_instance_valid(st) and bool(st.get(&"used")):
		supply_by_pilot += 1
		if not cur_map.is_empty():
			cur_map["supply_by_pilot"] = int(cur_map["supply_by_pilot"]) + 1
	_busy = false
	_set_errand(&"", null)


func _hold_revive() -> void:
	_busy = true
	var ally: Node3D = errand_node
	hero.call(&"set_input_owner", &"desktop")
	var e := InputEventKey.new()
	e.physical_keycode = KEY_F
	e.pressed = true
	Input.parse_input_event(e)
	var t: float = 0.0
	while t < 4.5 and ally != null and is_instance_valid(ally) and bool(ally.call(&"is_downed")) and not bool(hero.call(&"is_downed")) and not _run_over():
		await physics_frame
		t += STEP
	var up := InputEventKey.new()
	up.physical_keycode = KEY_F
	up.pressed = false
	Input.parse_input_event(up)
	await physics_frame
	if hero != null and is_instance_valid(hero):
		hero.call(&"set_input_owner", &"pilot")
	_data["revives_held"] = int(_data.get("revives_held", 0)) + 1
	_busy = false
	_set_errand(&"", null)


func _hp_ratio() -> float:
	if hero == null or not is_instance_valid(hero):
		return 0.0
	return float(hero.get(&"health")) / maxf(1.0, float(hero.call(&"max_health")))


func _nearest_station() -> Node3D:
	var map: Node = squad.call(&"current_map") as Node
	var region: NavigationRegion3D = map.call(&"navigation_region", false) as NavigationRegion3D if map != null else null
	var best: Node3D = null
	var best_d: float = SUPPLY_RANGE
	for node in get_nodes_in_group(&"squad_supply"):
		var st: Node3D = node as Node3D
		if st == null or bool(st.get(&"used")) or st in _given_up:
			continue
		var d: float = _flat(st.global_position - hero.global_position).length()
		if d > best_d:
			continue
		if region != null:
			var nav: RID = region.get_navigation_map()
			var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, NavigationServer3D.map_get_closest_point(nav, hero.global_position),
					NavigationServer3D.map_get_closest_point(nav, st.global_position), true, 1)
			if path.size() < 2 or _flat(path[path.size() - 1] - st.global_position).length() > 2.0:
				continue
		best_d = d
		best = st
	return best


func _nearest_core(within: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = within
	for node in get_nodes_in_group(&"push_core"):
		var core: Node3D = node as Node3D
		if core == null or String(core.get(&"kind")) != "health" or not bool(core.call(&"is_available")):
			continue
		if absf(core.global_position.y - hero.global_position.y) > 2.5:
			continue
		var d: float = _flat(core.global_position - hero.global_position).length()
		if d < best_d:
			best_d = d
			best = core
	return best


## Supply stations that turned used since the last tick (any hero; pilot uses are counted apart).
func _watch_supply() -> void:
	for node in get_nodes_in_group(&"squad_supply"):
		if not bool(node.get(&"used")):
			continue
		var key: int = node.get_instance_id()
		if _supply_seen.has(key):
			continue
		_supply_seen[key] = true
		if not cur_map.is_empty():
			cur_map["supply_uses"] = int(cur_map["supply_uses"]) + 1


## First low-health moment of an attempt: the guide prompt and the supply marker must show.
func _low_health_probe() -> void:
	if _low_checked or bool(hero.call(&"is_downed")) or _hp_ratio() >= HP_LOW or _hp_ratio() <= 0.0:
		return
	_low_checked = true
	_probe_low.call_deferred()


func _probe_low() -> void:
	var unused: bool = false
	for node in get_nodes_in_group(&"squad_supply"):
		if not bool(node.get(&"used")):
			unused = true
	var marker_seen: bool = false
	var prompt_seen: bool = false
	for k in 40:
		await process_frame
		if marker != null and bool(marker.call(&"showing")):
			marker_seen = true
		if guide != null and bool(guide.call(&"has_fired", &"low_health")):
			prompt_seen = true
		if (marker_seen or not unused) and prompt_seen:
			break
	var inconclusive: bool = (not prompt_seen or (unused and not marker_seen)) \
			and (hero == null or not is_instance_valid(hero) or bool(hero.call(&"is_downed")) or _hp_ratio() >= 0.6)
	if inconclusive:
		# Downed or healed inside the window: probe again at the next low-health moment.
		_low_checked = false
		return
	var row: Dictionary = {"attempt": attempts.size(), "map": int(rs.get(&"map_index")), "unused_station": unused,
			"marker": marker_seen, "prompt": prompt_seen, "hp": snappedf(_hp_ratio(), 0.01)}
	(_data.get_or_add("low_health", []) as Array).append(row)
	_check(prompt_seen, "a%d: low-health prompt fires below 40%%" % attempts.size())
	if unused:
		_check(marker_seen, "a%d: supply marker shows below 40%% with an unused station" % attempts.size())
		if marker_seen:
			await _shot("a%d_low_health_marker" % attempts.size())


# --- Wrap-up -------------------------------------------------------------------------------------

func _wrap_up() -> void:
	pilot_on = false
	_close_map("end")
	var won: bool = not wins.is_empty()
	_data["won"] = won
	_data["fails"] = fails.size()
	_data["stalls"] = stalls
	_data["attempts"] = attempts
	_data["gate_ok"] = gate_ok
	_data["gate_bad"] = gate_bad
	_data["supply_by_pilot"] = supply_by_pilot
	_data["game_time_s"] = snappedf(_game_time, 0.1)
	_data["wall_s"] = snappedf(float(Time.get_ticks_msec() - _wall0) / 1000.0, 0.1)
	_check(gate_bad.is_empty(), "gate_open only after charge 100%% and guardian down (%s)" % str(gate_bad))
	for a in attempts:
		var seq: Array = a["maps_started"]
		var ordered: bool = not seq.is_empty()
		for j in seq.size():
			if int(seq[j]) != j + 1:
				ordered = false
		_check(ordered, "attempt %d: map_started in order from 1 (%s)" % [int(a["n"]), str(seq)])
	if won:
		_check((attempts[attempts.size() - 1]["maps_started"] as Array) == [1, 2, 3, 4, 5], "winning attempt started maps 1..5")
	# Tuning panel untouched.
	var after: Dictionary = _tuning_snapshot()
	_check(after == _tuning_before and FileAccess.get_md5("res://tuning/gameplay.json") == _tuning_md5, "tuning values and gameplay.json unchanged")
	await _check_trace()
	var errors: Array = []
	_errlog.mutex.lock()
	for key in _errlog.rows.keys():
		errors.append({"line": String(key), "count": int(_errlog.rows[key])})
	var warn_count: int = _errlog.warnings
	_errlog.mutex.unlock()
	_data["script_errors"] = errors
	_data["warnings"] = warn_count
	_check(errors.is_empty(), "no script / engine errors during the run (%d distinct)" % errors.size())
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	var file: FileAccess = FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}, " "))
	file.close()
	print("SQ_FULLRUN_RESULT checks=%d failures=%d won=%s attempts=%d" % [_checks, _failures.size(), str(won), attempts.size()])
	OS.remove_logger(_errlog)
	for bus in [events, combat_events]:
		if bus == null:
			continue
		for sig in bus.get_signal_list():
			for conn in bus.get_signal_connection_list(String(sig["name"])):
				var callable: Callable = conn["callable"]
				if callable.get_object() == self or callable.is_custom():
					bus.disconnect(String(sig["name"]), callable)
	if current_scene != null:
		current_scene.queue_free()
	load("res://game/squad/run/upgrade_catalog.gd").call(&"set_table", null)
	for i in 4:
		await process_frame
	quit(0 if _failures.is_empty() else 1)


func _check_trace() -> void:
	var src: String = String(_trace.call(&"file_path")) if _trace != null and is_instance_valid(_trace) else ""
	_check(src != "" and FileAccess.file_exists(src), "trace file written (%s)" % src)
	if src == "" or not FileAccess.file_exists(src):
		return
	var dst: String = _out.path_join("trace.jsonl")
	var text: String = FileAccess.get_file_as_string(src)
	var f: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	if src != dst:
		DirAccess.remove_absolute(src)
	if _python == "":
		_data["trace_checker"] = "UNVERIFIED: python3 not found"
		print("SQ_FULLRUN_UNVERIFIED python3 missing")
		return
	var checker: String = ProjectSettings.globalize_path("res://tools/check_squad_trace.py")
	var out: Array = []
	var code: int = OS.execute(_python, PackedStringArray([checker, dst]), out, true)
	_data["trace_checker"] = {"code": code, "output": out}
	_check(code == 0, "check_squad_trace.py accepts trace.jsonl (code %d: %s)" % [code, str(out)])
	out = []
	OS.execute(_python, PackedStringArray([checker, dst, "--summary"]), out, true)
	var summary: String = String(out[0]) if not out.is_empty() else ""
	var sf: FileAccess = FileAccess.open(_out.path_join("trace_summary.json"), FileAccess.WRITE)
	sf.store_string(summary)
	sf.close()
	var exporter: String = ProjectSettings.globalize_path("res://tools/trace_to_kit_ledger.py")
	var kit: String = ProjectSettings.globalize_path("res://docs/doom_kit/doom-production-kit/tools/check_run.py")
	var ledgers: Dictionary = {}
	var maps: Array[int] = []
	maps.assign(finished_maps)
	maps.sort()
	for n in maps:
		var ledger: String = _out.path_join("ledger_m%d.jsonl" % n)
		out = []
		var c1: int = OS.execute(_python, PackedStringArray([exporter, dst, "--map", str(n), "-o", ledger]), out, true)
		var out2: Array = []
		var c2: int = OS.execute(_python, PackedStringArray([kit, ledger]), out2, true)
		ledgers[str(n)] = {"export_code": c1, "check_code": c2, "output": out2}
		_check(c1 == 0 and c2 == 0, "kit ledger map %d: export %d, check_run %d (%s)" % [n, c1, c2, str(out2)])
	_data["ledgers"] = ledgers


func _tuning_snapshot() -> Dictionary:
	var out: Dictionary = {}
	if _tuning == null:
		return out
	var table: JSON = load("res://tuning/gameplay.json") as JSON
	for field: Dictionary in (table.data as Dictionary)["fields"]:
		var key: StringName = StringName(str(field["key"]))
		out[String(key)] = int(_tuning.call(&"int_value", key)) if str(field["type"]) == "integer" else float(_tuning.call(&"number_value", key))
	return out


func _args() -> Dictionary:
	var out: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var s: String = String(a).trim_prefix("--")
		var i: int = s.find("=")
		if i > 0:
			out[s.substr(0, i).replace("-", "_")] = s.substr(i + 1)
	return out


func _find_python() -> String:
	for candidate in PYTHONS:
		var out: Array = []
		if OS.execute(candidate, PackedStringArray(["-c", "print(1)"]), out, true) == 0:
			return candidate
	return ""
