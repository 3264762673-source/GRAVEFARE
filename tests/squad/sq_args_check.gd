extends "res://tests/squad/sq_m1_loop.gd"
## D-36 command-line arguments (rendered): the real launch arguments --squad-seed=<int> and
## --squad-trace-dir=<absolute dir> drive a normal hero-squad start from the main menu.
##   engine-cli check run --project <root> --script <root>/tests/squad/sq_args_check.gd \
##       --label sq-args --timeout 600 -- --squad-seed=3611 --squad-trace-dir=<abs dir>
## Without the two arguments the check fails (it exists to prove the argument path, which
## sq_trace_check covers only through forced_seed / enabled).
## Prints SQ_ARGS_RESULT checks=N failures=M.
## Rules as sq_m1_loop.gd: real mouse clicks through the menu and hero select, then the test
## pilot writes only HeroIntent for a short fight. Nothing in the game is set by the check.

const SEED_ARG: String = "--squad-seed="
const DIR_ARG: String = "--squad-trace-dir="
## Game seconds of fighting after the landing, enough for kills, coins and a pace line.
const FIGHT_SECONDS: float = 40.0


func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	combat_events.connect(&"enemy_killed", func(_e: Node3D, _i: Object) -> void: kills += 1)
	events.connect(&"map_started", func(i: int, id: StringName) -> void: map_starts.append([i, String(id)]))
	var want_seed: int = 0
	var want_dir: String = ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(SEED_ARG):
			want_seed = int(arg.substr(SEED_ARG.length()))
		elif arg.begins_with(DIR_ARG):
			want_dir = arg.substr(DIR_ARG.length())
	_data["args"] = Array(OS.get_cmdline_user_args())
	_check(want_seed != 0 and want_dir.is_absolute_path(), "launched with --squad-seed and an absolute --squad-trace-dir")
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(6)
	if not await _enter_and_select():
		_finish_args(want_seed, want_dir)
		return
	await _landing()
	if hero != null:
		leash_center = hero.global_position
		leash_radius = 10.0
		await _seconds(FIGHT_SECONDS)
	_finish_args(want_seed, want_dir)


func _finish_args(want_seed: int, want_dir: String) -> void:
	pilot_on = false
	var trace: Node = squad.get_node_or_null("EncounterTrace") if squad != null else null
	var path: String = String(trace.call(&"file_path")) if trace != null else ""
	_data["run_seed"] = int(rs.get(&"run_seed")) if rs != null else -1
	_data["run_id"] = String(rs.get(&"run_id")) if rs != null else ""
	_data["trace_file"] = path
	_data["kills"] = kills
	_check(rs != null and int(rs.get(&"run_seed")) == want_seed, "RunState.run_seed comes from --squad-seed (%d)" % want_seed)
	_check(trace != null and bool(trace.call(&"is_recording")), "EncounterTrace is recording because of --squad-trace-dir")
	_check(path != "" and path.begins_with(want_dir) and FileAccess.file_exists(path), "trace file written under the given directory (%s)" % path)
	var first: Dictionary = {}
	var lines: int = 0
	if path != "" and FileAccess.file_exists(path):
		var text: String = FileAccess.get_file_as_string(path)
		for line in text.split("\n", false):
			lines += 1
			if first.is_empty():
				var parsed: Variant = JSON.parse_string(line)
				if parsed is Dictionary:
					first = parsed as Dictionary
	_data["trace_lines"] = lines
	_check(String(first.get("event", "")) == "attempt" and int(first.get("seed", 0)) == want_seed, "first trace line is the attempt with the launch seed")
	_check(lines >= 3, "trace has map_start and play lines (%d lines)" % lines)
	var out: Array = []
	var code: int = OS.execute("python3", [ProjectSettings.globalize_path("res://tools/check_squad_trace.py"), path], out, true)
	_data["checker_exit"] = code
	_data["checker_out"] = "".join(PackedStringArray(out)).left(400)
	if code == -1:
		print("SQ_ARGS_NOTE python3 unavailable: trace checker not verified")
	else:
		_check(code == 0, "tools/check_squad_trace.py accepts the trace (exit %d)" % code)
	_data["checks"] = _checks
	_data["failures"] = _failures
	print("SQ_ARGS_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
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
