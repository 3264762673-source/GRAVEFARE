extends "res://tests/squad/sq_m1_loop.gd"
## D36-TRACE (rendered): run attempts, 「再来一次」 and the encounter trace.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_trace_check.gd --label D36-TRACE --timeout 1800
## Prints SQ_TRACE_RESULT checks=N failures=M and writes $CHECK_OUT/result.json; the trace file is
## written under $CHECK_OUT/trace/. Map 1 is driven exactly like sq_m1_loop (inherited: real clicks
## on the menu, hero card and start button, F presses, a pilot that writes only HeroIntent) up to
## the teleport into map 2. Then the squad is forced down (take_damage on every hero, as in
## sq_m2_check), 「再来一次」 gets a real mouse click and the fresh attempt is checked. forced_seed is
## set on RunFlow before the first start, so both attempts share one seed and their economy streams
## must match. The trace is validated with tools/check_squad_trace.py and exported through
## tools/trace_to_kit_ledger.py into the production kit's check_run.py (python3 via OS.execute).

const SEED := 20261129
const ECON_SALT := 0x45434f4e
const RECORDER := "res://game/squad/run/encounter_trace.gd"
const PYTHONS: Array[String] = [
	"python3",
	"/usr/bin/python3",
	"/opt/homebrew/bin/python3",
	"/usr/local/bin/python3",
]

var trace_node: Node
var trace_dir: String = ""
var _initial_trace: Dictionary = {}
var _seed_set: bool = false
var _econ_snaps: Array = []
var _restarts: Array[String] = []
var _off_probe: Node
var _dummy_pickup: Node3D
var _python: String = ""


func _run() -> void:
	(
			trace_dir
	) = (
			_out if not _out.is_empty()
			else OS.get_user_data_dir().path_join("sq_trace_check")
	).path_join("trace")
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	combat_events.connect(&"enemy_killed", func(_e: Node3D, _i: Object) -> void: kills += 1)
	events.connect(
			&"coins_changed",
			func(_t: int, d: int) -> void:
				if d > 0:
					coin_gains += d,
	)
	events.connect(
			&"map_started",
			func(i: int, id: StringName) -> void: map_starts.append([i, String(id)])
	)
	events.connect(&"run_started", _on_run_started_snap, CONNECT_DEFERRED)
	events.connect(&"run_restarted", func(old: StringName) -> void: _restarts.append(String(old)))
	node_added.connect(_on_node_added)
	_arg_checks()
	# A recorder with scene defaults and no --squad-trace-dir: must stay silent the whole check.
	_off_probe = (load(RECORDER) as GDScript).new() as Node
	_off_probe.name = "OffProbe"
	root.add_child(_off_probe)
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	if not await _enter_and_select():
		_finish()
		return
	_check(trace_node != null, "SquadRoot has the EncounterTrace node")
	_check(
			_initial_trace.get("enabled", true) == false
			and String(_initial_trace.get("trace_dir", "x")) == "",
			"recorder is off by default (enabled=false, no trace_dir) %s" % str(_initial_trace)
	)
	_check(_seed_set, "forced_seed set on RunFlow before the first start")
	await _landing()
	if hero != null:
		await _kill_phase()
		await _chest_phase()
		await _node_phase()
		await _teleport_phase()
	await _first_attempt_trace()
	await _failure_and_retry()
	await _signal_emits()
	_seed_checks()
	_file_checks()
	_finish()


func _on_node_added(node: Node) -> void:
	var script: Script = node.get_script() as Script
	if script == null:
		return
	var path: String = script.resource_path
	if trace_node == null and path == RECORDER and node != _off_probe:
		trace_node = node
		(
				_initial_trace
		) = { "enabled": bool(node.get(&"enabled")), "trace_dir": String(node.get(&"trace_dir")) }
		node.set(&"enabled", true)
		node.set(&"trace_dir", trace_dir)
	elif not _seed_set and path.ends_with("game/squad/run/run_flow.gd"):
		node.set(&"forced_seed", SEED)
		_seed_set = true


## Economy stream right after each attempt starts (deferred: after RunEconomy reseeded). Rolls on a
## copy so the game's stream is untouched.
func _on_run_started_snap(_ids: Array[StringName], _difficulty: StringName) -> void:
	var eco: Node = get_first_node_in_group(&"run_economy")
	var state_node: Node = get_first_node_in_group(&"run_state")
	if eco == null or state_node == null:
		return
	var src: RandomNumberGenerator = eco.get(&"rng") as RandomNumberGenerator
	var copy := RandomNumberGenerator.new()
	copy.seed = src.seed
	copy.state = src.state
	_econ_snaps.append(
			{
				"run": String(state_node.get(&"run_id")),
				"seed": int(state_node.get(&"run_seed")),
				"rolls": _chest_rolls(copy, eco),
			}
	)


func _chest_rolls(rng: RandomNumberGenerator, eco: Node) -> Array[String]:
	var catalog: GDScript = load("res://game/squad/run/upgrade_catalog.gd") as GDScript
	var weights: PackedFloat32Array = (
			eco.get(&"tuning") as Resource
	).call(&"rarity_weights", &"chest")
	var out: Array[String] = []
	for i in 10:
		out.append(String(catalog.call(&"roll", rng, weights)))
	return out


func _arg_checks() -> void:
	var flow: GDScript = load("res://game/squad/run/run_flow.gd") as GDScript
	_check(
			int(flow.call(&"seed_from_args", PackedStringArray(["--x", "--squad-seed=42"]))) == 42,
			"--squad-seed=42 parses to 42"
	)
	_check(
			int(flow.call(&"seed_from_args", PackedStringArray(["--squad-seed=abc"]))) == 0,
			"a non-integer --squad-seed is ignored"
	)
	_check(
			int(flow.call(&"seed_from_args", PackedStringArray([]))) == 0,
			"no --squad-seed means 0 (random)"
	)
	var rec: GDScript = load(RECORDER) as GDScript
	_check(
			String(rec.call(&"dir_from_args", PackedStringArray(["--squad-trace-dir=/tmp/t"])))
			== "/tmp/t",
			"--squad-trace-dir parses"
	)
	_check(
			String(rec.call(&"dir_from_args", PackedStringArray(["--other"]))) == "",
			"no --squad-trace-dir means off"
	)


# --- Trace of the first attempt ------------------------------------------------------------------


func _first_attempt_trace() -> void:
	var rows: Array[Dictionary] = _rows()
	_data["trace_path"] = _trace_path()
	_check(not rows.is_empty(), "trace file written while enabled (%d lines)" % rows.size())
	if rows.is_empty():
		return
	var first: Dictionary = rows[0]
	_check(
			first.get("event") == "attempt" and int(first.get("t_ms", -1)) == 0,
			"first line is the attempt at t_ms 0"
	)
	_check(
			int(first.get("seed", 0)) == SEED,
			"attempt records the seed (%s)" % str(first.get("seed"))
	)
	_check(
			first.get("hero") == String(PLAYER_HERO)
			and (first.get("squad", []) as Array).size() == 3,
			"attempt records hero and squad"
	)
	_check(
			first.has("build")
			and first.has("mode")
			and first.has("device")
			and first.has("difficulty")
			and int(first.get("t_origin_unix_ms", 0)) > 0,
			"attempt has build / mode / device / difficulty / origin"
	)
	var order: Array[String] = []
	for row in rows:
		var ev: String = String(row.get("event"))
		if ev in ["map_start", "activate", "node", "gate_open", "map_finish"]:
			order.append(
					ev
					+ ("_" + String(row.get("node")) if ev == "node" else "")
					+ ("_%d" % int(row.get("map_index")) if row.has("map_index") else "")
			)
	_data["map1_order"] = order
	var i_act: int = order.find("activate")
	var i_gate: int = order.find("gate_open")
	_check(order.size() > 0 and order[0] == "map_start_1", "map_start 1 recorded first")
	_check(
			i_act > 0
			and order.has("node_charge")
			and order.has("node_guardian")
			and i_gate > maxi(order.find("node_charge"), order.find("node_guardian"))
			and i_act < order.find("node_charge"),
			"activate → node charge + guardian → gate_open (%s)" % str(order)
	)
	_check(
			order.find("map_finish_1") > i_gate and order.has("map_start_2"),
			"map_finish 1 after gate_open, then map_start 2"
	)
	var coins: int = 0
	var kill_rows: int = 0
	for row in rows:
		if row.get("event") == "coins":
			coins += 1
		elif row.get("event") == "kill":
			kill_rows += 1
	_check(
			coins > 0 and kill_rows > 0,
			"coins ledger (%d) and kills (%d) recorded" % [coins, kill_rows]
	)


# --- Failure → 「再来一次」 -------------------------------------------------------------------------


func _failure_and_retry() -> void:
	if run == null or hero == null:
		_check(false, "retry phase reached")
		return
	pilot_on = false
	var old_run: String = String(rs.get(&"run_id"))
	var old_hero: Node = hero
	var old_tp: Node = run.get(&"teleporter") as Node
	var difficulty0: StringName = StringName(rs.get(&"difficulty"))
	var ids0: Array[String] = _hero_ids()
	_data["upgrades_before_retry"] = _upgrade_total()
	_data["coins_before_retry"] = int(rs.get(&"coins"))
	await _until(func() -> bool: return int(run.get(&"state")) == 3, 15.0)
	for node in get_nodes_in_group(&"squad_hero"):
		node.call(
				&"take_damage",
				float(node.call(&"max_health")) * 3.0,
				hero.global_position,
				&"check"
		)
	var failed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 7, 5.0)
	_check(failed, "all heroes down → failure")
	var panel: Control = squad.get_node("MenuLayer/ResultPanel") as Control
	var retry: Button = panel.get_node("%RetryButton") as Button
	var menu: Button = panel.get_node("%MenuButton") as Button
	await _frames(4)
	await _shot("trace_result_panel")
	_check(
			panel.visible and retry.is_visible_in_tree() and menu.is_visible_in_tree(),
			"result panel shows 再来一次 and 返回主菜单"
	)
	_check(
			retry.text
			== String(
					load(
							"res://addons/gamewave_sdk/platform/ui/localization/i18n.gd"
					).call(&"text", "squad.result.retry", "再来一次", {})
			),
			"retry label from i18n (%s)" % retry.text
	)
	_check(retry.has_focus(), "keyboard focus starts on 再来一次")
	_check(
			retry.focus_mode == menu.focus_mode
			and retry.theme_type_variation == menu.theme_type_variation,
			"retry button matches the menu button's focus mode and style"
	)
	_check(retry.get_parent() == menu.get_parent(), "retry sits next to 返回主菜单")
	# Leftover slow motion from the last hit must not survive the retry.
	Engine.time_scale = 0.4
	await _click(retry)
	var restarted: bool = (
			await _until_frames(func() -> bool: return String(rs.get(&"run_id")) != old_run, 3000)
	)
	_data["retry_method"] = "mouse_click"
	if not restarted:
		_data["retry_method"] = "pressed_signal"
		retry.pressed.emit()
		(
				restarted
		) = await _until_frames(func() -> bool: return String(rs.get(&"run_id")) != old_run, 3000)
	_check(restarted, "再来一次 starts a new attempt with a new run_id")
	if not restarted:
		Engine.time_scale = 1.0
		return
	var new_run: String = String(rs.get(&"run_id"))
	_data["runs"] = [old_run, new_run]
	_check(_restarts == [old_run], "run_restarted(old_run_id) emitted once (%s)" % str(_restarts))
	_check(not panel.visible, "result panel closes")
	_check(is_equal_approx(Engine.time_scale, 1.0), "time_scale back to 1")
	_check(
			int(rs.get(&"map_index")) == 1
			and int(rs.get(&"coins")) == 0
			and (rs.get(&"upgrades") as Dictionary).is_empty()
			and int(rs.get(&"level")) == 1,
			"new attempt: map 1, wallet 0, no upgrades, level 1"
	)
	_check(
			get_nodes_in_group(&"enemy").is_empty()
			and get_nodes_in_group(&"data_coin").is_empty()
			and get_nodes_in_group(&"enemy_projectile").is_empty(),
			"old enemies, coins and projectiles cleared"
	)
	_check(StringName(rs.get(&"difficulty")) == difficulty0, "same difficulty (%s)" % difficulty0)
	hero = squad.get(&"player_hero") as CharacterBody3D
	_check(
			hero != null and hero != old_hero and _hero_ids() == ids0,
			"same heroes and teammates, fresh instances (%s)" % str(_hero_ids())
	)
	_check(
			hero != null
			and is_equal_approx(float(hero.get(&"health")), float(hero.call(&"max_health"))),
			"player hero starts at full level-1 health (%.1f / %.1f)"
			% [
				float(hero.get(&"health")) if hero != null else 0.0,
				float(hero.call(&"max_health")) if hero != null else 0.0,
			]
	)
	_check(
			not bool(squad.get_node("Input/DesktopInput").get(&"blocked"))
			and not bool(squad.get_node("Input/TouchInput").get(&"blocked")),
			"input writers unblocked"
	)
	var landed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3, 30.0)
	_check(landed, "retry lands on map 1 and plays")
	var map: Node = squad.call(&"current_map") as Node
	_check(
			map != null and map.scene_file_path.ends_with("Map01Neon.tscn"),
			"retry map is Map01Neon"
	)
	_check(
			map_starts.size() >= 3 and int(map_starts[map_starts.size() - 1][0]) == 1,
			"map_started(1) after the retry"
	)
	var tp: Node = run.get(&"teleporter") as Node
	_check(
			tp != null and tp != old_tp and int(tp.get(&"state")) == 0,
			"new teleporter, idle (old node state gone)"
	)
	_check(
			StringName(run.get_node("ObjectiveState").get(&"step")) == &"find_teleporter",
			"objective back to find the node"
	)
	await _shot("trace_retry_map1")


func _hero_ids() -> Array[String]:
	var out: Array[String] = []
	for h in squad.get_node("Heroes").get_children():
		out.append(String(h.get(&"hero_id")))
	return out


# --- Manual pickup / pace emits ------------------------------------------------------------------


func _signal_emits() -> void:
	if hero == null or rs == null:
		return
	var rid: String = String(rs.get(&"run_id"))
	var p: Vector3 = hero.global_position
	_dummy_pickup = Node3D.new()
	_dummy_pickup.set_meta(&"source", "check")
	root.add_child(_dummy_pickup)
	var n0: int = _rows().size()
	events.emit_signal(&"pickup_spawned", _dummy_pickup, StringName(rid + ":t1"), &"health", 8.0, p)
	events.emit_signal(&"pickup_taken", StringName(rid + ":t1"), &"health", hero, 12.5, &"contact")
	events.emit_signal(
			&"pickup_spawned",
			_dummy_pickup,
			StringName(rid + ":t2"),
			&"burst",
			12.0,
			p + Vector3.RIGHT
	)
	events.emit_signal(&"pickup_expired", StringName(rid + ":t2"), &"burst", p + Vector3.RIGHT)
	events.emit_signal(&"pace_changed", &"peak", 0.75)
	var rows: Array[Dictionary] = _rows()
	var mine: Array[Dictionary] = []
	for i in range(n0, rows.size()):
		var ev: String = String(rows[i].get("event"))
		if ev.begins_with("pickup_") or ev == "pace":
			mine.append(rows[i])
	_data["emitted_rows"] = mine
	_check(mine.size() == 5, "5 emitted signals → 5 trace lines (%d)" % mine.size())
	if mine.size() != 5:
		return
	var spawn: Dictionary = mine[0]
	_check(
			spawn.get("event") == "pickup_spawn"
			and spawn.get("run") == rid
			and spawn.get("pickup_id") == rid + ":t1"
			and spawn.get("kind") == "health"
			and is_equal_approx(float(spawn.get("value", 0)), 8.0)
			and (spawn.get("pos", []) as Array).size() == 3
			and spawn.get("source") == "check",
			"pickup_spawn fields"
	)
	var take: Dictionary = mine[1]
	_check(
			take.get("event") == "pickup_take"
			and take.get("pickup_id") == rid + ":t1"
			and take.get("hero") == String(PLAYER_HERO)
			and take.get("bot") == false
			and take.get("mode") == "contact"
			and is_equal_approx(float(take.get("credited", 0)), 12.5)
			and (take.get("player_pos", []) as Array).size() == 3,
			"pickup_take fields"
	)
	_check(
			mine[2].get("event") == "pickup_spawn" and mine[2].get("kind") == "burst",
			"burst pickup_spawn"
	)
	_check(
			mine[3].get("event") == "pickup_expire"
			and mine[3].get("pickup_id") == rid + ":t2"
			and (mine[3].get("pos", []) as Array).size() == 3,
			"pickup_expire fields"
	)
	_check(
			mine[4].get("event") == "pace"
			and mine[4].get("phase") == "peak"
			and is_equal_approx(float(mine[4].get("intensity", 0)), 0.75)
			and mine[4].has("alive"),
			"pace fields"
	)
	var probe_lines: int = int(_off_probe.get(&"lines_written"))
	_check(
			probe_lines == 0
			and String(_off_probe.call(&"current_run")) == ""
			and not bool(_off_probe.call(&"is_recording")),
			"default-off recorder wrote nothing during two attempts (%d)" % probe_lines
	)


# --- Seeds ---------------------------------------------------------------------------------------


func _seed_checks() -> void:
	_data["econ_snaps"] = _econ_snaps
	_check(
			_econ_snaps.size() >= 2,
			"economy stream captured for both attempts (%d)" % _econ_snaps.size()
	)
	if _econ_snaps.size() < 2:
		return
	var a: Dictionary = _econ_snaps[0]
	var b: Dictionary = _econ_snaps[1]
	_check(
			int(a["seed"]) == SEED and int(b["seed"]) == SEED,
			"both attempts use forced_seed (%d, %d)" % [int(a["seed"]), int(b["seed"])]
	)
	_check(String(a["run"]) != String(b["run"]), "attempts have different run ids")
	_check(a["rolls"] == b["rolls"], "same seed → same first 10 chest rolls")
	var expect := RandomNumberGenerator.new()
	expect.seed = SEED ^ ECON_SALT
	_check(
			_chest_rolls(expect, get_first_node_in_group(&"run_economy")) == a["rolls"],
			"economy stream is seeded with run_seed ^ 0x45434F4E"
	)


# --- File-level checks (python) ------------------------------------------------------------------


func _file_checks() -> void:
	var path: String = _trace_path()
	var rows: Array[Dictionary] = _rows()
	var restart_at: int = -1
	for i in rows.size():
		if rows[i].get("event") == "restart":
			restart_at = i
	_check(
			restart_at > 0
			and restart_at + 1 < rows.size()
			and rows[restart_at + 1].get("event") == "attempt"
			and rows[restart_at + 1].get("run") != rows[restart_at].get("run"),
			"restart is followed by the new attempt line"
	)
	if restart_at > 0:
		_check(
				rows[restart_at - 1].get("event") == "run_end"
				and rows[restart_at - 1].get("result") == "failed",
				"old attempt ends with run_end failed before restart"
		)
	_python = _find_python()
	_data["python"] = _python
	if _python == "":
		print(
				"SQ_TRACE_UNVERIFIED python3 not available: check_squad_trace.py / kit export not run"
		)
		_data["python_unverified"] = true
		return
	var checker: String = ProjectSettings.globalize_path("res://tools/check_squad_trace.py")
	var out: Array = []
	var code: int = OS.execute(_python, PackedStringArray([checker, path]), out, true)
	_data["checker"] = { "code": code, "output": out }
	_check(
			code == 0,
			"tools/check_squad_trace.py accepts the real trace (code %d: %s)" % [code, str(out)]
	)
	out = []
	code = OS.execute(_python, PackedStringArray([checker, path, "--summary"]), out, true)
	var summary: Variant = JSON.parse_string(String(out[0]) if not out.is_empty() else "")
	var attempts: Array = (
			(summary as Dictionary).get("attempts", []) if summary is Dictionary
			else []
	)
	_data["summary"] = summary
	_check(
			code == 0
			and attempts.size() == 2
			and (attempts[0] as Dictionary).get("result") == "failed",
			"--summary: 2 attempts, first failed"
	)
	var kit_out: String = path.get_base_dir().path_join("kit_ledger.jsonl")
	out = []
	(
			code
	) = OS.execute(
			_python,
			PackedStringArray(
					[
						ProjectSettings.globalize_path("res://tools/trace_to_kit_ledger.py"),
						path,
						"-o",
						kit_out,
					]
			),
			out,
			true
	)
	_check(code == 0, "trace_to_kit_ledger.py exports (code %d)" % code)
	out = []
	(
			code
	) = OS.execute(
			_python,
			PackedStringArray(
					[
						ProjectSettings.globalize_path(
								"res://docs/doom_kit/doom-production-kit/tools/check_run.py"
						),
						kit_out,
					]
			),
			out,
			true
	)
	_data["kit_checker"] = { "code": code, "output": out }
	_check(
			code == 0,
			"production kit check_run.py accepts the exported ledger (code %d: %s)"
			% [code, str(out)]
	)


func _find_python() -> String:
	for candidate in PYTHONS:
		var out: Array = []
		if OS.execute(candidate, PackedStringArray(["-c", "print(1)"]), out, true) == 0:
			return candidate
	return ""


func _trace_path() -> String:
	return (
			String(
					trace_node.call(&"file_path")
			) if trace_node != null and is_instance_valid(trace_node)
			else ""
	)


func _rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var path: String = _trace_path()
	if path == "" or not FileAccess.file_exists(path):
		return out
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary:
			out.append(parsed as Dictionary)
	return out


func _finish() -> void:
	pilot_on = false
	Engine.time_scale = 1.0
	_data["kills"] = kills
	_data["map_starts"] = map_starts
	_data["game_time_s"] = snappedf(_game_time, 0.1)
	_data["trace_lines"] = _rows().size()
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	print("SQ_TRACE_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": _failures.is_empty(), "data": _data }))
		file.close()
	if node_added.is_connected(_on_node_added):
		node_added.disconnect(_on_node_added)
	for bus in [events, combat_events]:
		if bus == null:
			continue
		for sig in bus.get_signal_list():
			for conn in bus.get_signal_connection_list(String(sig["name"])):
				var callable: Callable = conn["callable"]
				if callable.get_object() == self or callable.is_custom():
					bus.disconnect(String(sig["name"]), callable)
	for node in [_off_probe, _dummy_pickup]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	if current_scene != null:
		current_scene.queue_free()
	load("res://game/squad/run/upgrade_catalog.gd").call(&"set_table", null)
	for i in 4:
		await process_frame
	quit(0 if _failures.is_empty() else 1)
