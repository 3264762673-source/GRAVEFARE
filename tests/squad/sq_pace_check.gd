extends "res://tests/squad/sq_m1_loop.gd"
## D36-PACE check (rendered): encounter pulse and reproducible director (docs/execution/D36-PACE.md).
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_pace_check.gd --label D36-PACE --timeout 600
## The run timeout is capped at 600 s, so run the two parts separately:
##   ... --label D36-PACE-fixture --timeout 600 -- fixture
##   ... --label D36-PACE-real --timeout 600 -- real
## (no argument runs both).
## Prints SQ_PACE_RESULT checks=N failures=M. Screenshots: pace_peak, pace_relax (+ m1_select, m1_landing).
## Part 1, fixture (tests/squad/SqRunTest.tscn on the run test field, test heroes, script input):
##   phase order build → peak → relax → build with the tuned durations (± one director tick) and one
##   pace_changed per change; relax deferral (4 enemies within 20 m, a pending telegraph, 15 s cap);
##   relax buys no large enemies at × 0.2; charge / arena override; pace.relax_seconds = 0 keeps
##   `peak` at × 1.0; same run_seed → same first 20 enemy types, other seed → different; a changed
##   pace.peak_seconds applies at the next peak and is restored. Fixture steps poke `phase_left` to
##   skip waits whose length is not under test, spawn inactive RunDummyEnemy nodes and emit one
##   telegraph; they never change the director rules.
## Part 2, real map 1 (main menu → hero select by mouse clicks → landing, like sq_m1_loop): the test
## pilot writes only the player's HeroIntent and fights inside a 12 m leash for 180 s of game time;
## records the phase timeline with alive counts per segment and takes one peak and one relax shot.

const FIXTURE := "res://tests/squad/SqRunTest.tscn"
const DUMMY := "res://tests/squad/RunDummyEnemy.tscn"
const REAL_SECONDS := 180.0
const TICK := 0.5

var director: Node
var fx_root: Node3D
## Every pace_changed: {"phase", "intensity", "t" (director map_time), "frame"}.
var pace_log: Array[Dictionary] = []
var _tuning: Node
var _table_original: Dictionary = {}


func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	_tuning = root.get_node_or_null("/root/GameTuning")
	var table: JSON = load("res://tuning/gameplay.json") as JSON
	_table_original = (table.data as Dictionary).duplicate(true)
	events.connect(&"pace_changed", _on_pace)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var part: String = args[0] if args.size() > 0 else "all"
	_data["part"] = part
	if part != "real":
		await _fixture()
	if part != "fixture":
		if fx_root != null:
			fx_root.queue_free()
			fx_root = null
			await _frames(2)
		await _real_map()
	await _finish_pace()


func _on_pace(phase: StringName, intensity: float) -> void:
	var d: Node = get_first_node_in_group(&"spawn_director")
	pace_log.append(
			{
				"phase": String(phase),
				"intensity": intensity,
				"t": float(d.get(&"map_time")) if d != null else -1.0,
				"frame": Engine.get_physics_frames(),
			}
	)


# --- Part 1: fixture ---------------------------------------------------------------------------


func _fixture() -> void:
	fx_root = (load(FIXTURE) as PackedScene).instantiate() as Node3D
	root.add_child(fx_root)
	current_scene = fx_root
	run = fx_root.get_node("Run")
	rs = fx_root.get_node("RunState")
	director = run.get_node("SpawnDirector")
	for path in ["Heroes/Player", "Heroes/Bot1", "Heroes/Bot2"]:
		fx_root.get_node(path).call(&"set_input_owner", &"script")
	await _steps(2)
	var ids: Array[StringName] = [&"root", &"patch", &"daemon"]
	run.call(&"start_run", ids, &"standard")
	var playing: bool = (
			await _until_frames(func() -> bool: return int(run.get(&"state")) == 3, 20000)
	)
	_check(playing, "fixture: run test field reaches PLAYING")
	if not playing:
		return
	var table: Resource = director.get(&"table")
	director.set(&"table", null)
	await _clear()
	await _check_sequence()
	await _check_deferral()
	director.set(&"table", table)
	await _check_relax_buys()
	director.set(&"table", null)
	await _check_overrides()
	await _check_pulse_off()
	director.set(&"table", table)
	await _check_seeds()
	director.set(&"table", null)
	await _check_tuning()
	director.set(&"table", table)
	director.set(&"active", false)
	await _clear()


func _check_sequence() -> void:
	var start: int = pace_log.size()
	director.call(&"begin_map", false, [] as Array[Node3D])
	var income_ok: Dictionary = {}
	var limit: int = int(90.0 / STEP)
	for i in limit:
		await physics_frame
		var p: StringName = director.get(&"phase")
		if not income_ok.has(p) and float(director.get(&"phase_left")) > 1.0:
			var mult: float = { &"build": 0.8, &"peak": 1.6, &"relax": 0.2 }.get(p, 1.0)
			income_ok[p] = absf(_income() - _base() * mult) < 0.0001
		if _changes(start).size() >= 4:
			break
	var changes: Array[Dictionary] = _changes(start)
	var phases: Array = changes.map(func(c: Dictionary) -> String: return String(c["phase"]))
	_check(
			phases.slice(0, 4) == ["build", "peak", "relax", "build"],
			"phase order build → peak → relax → build (%s)" % [phases]
	)
	if changes.size() >= 4:
		var build_s: float = float(changes[1]["t"]) - float(changes[0]["t"])
		var peak_s: float = float(changes[2]["t"]) - float(changes[1]["t"])
		var relax_s: float = float(changes[3]["t"]) - float(changes[2]["t"])
		_check(absf(build_s - 25.0) <= TICK, "build lasts pace.build_seconds 25 s (%.3f)" % build_s)
		_check(absf(peak_s - 35.0) <= TICK, "peak lasts pace.peak_seconds 35 s (%.3f)" % peak_s)
		_check(absf(relax_s - 14.0) <= TICK, "relax lasts pace.relax_seconds 14 s (%.3f)" % relax_s)
		(
				_data["sequence_s"]
		) = {
			"build": snappedf(build_s, 0.001),
			"peak": snappedf(peak_s, 0.001),
			"relax": snappedf(relax_s, 0.001),
		}
	_check(
			income_ok.get(&"build", false)
			and income_ok.get(&"peak", false)
			and income_ok.get(&"relax", false),
			"income × 0.8 / × 1.6 / × 0.2 in build / peak / relax (%s)" % [income_ok]
	)
	# One pace_changed per change, periodic reports at most every ~2 s, intensity in 0..1.
	var per_frame: Dictionary = {}
	var min_gap: float = INF
	var intensity_ok: bool = true
	var entries: Array = pace_log.slice(start)
	for i in entries.size():
		var e: Dictionary = entries[i]
		per_frame[e["frame"]] = int(per_frame.get(e["frame"], 0)) + 1
		(
				intensity_ok
		) = intensity_ok and float(e["intensity"]) >= 0.0 and float(e["intensity"]) <= 1.0
		if i > 0 and entries[i - 1]["phase"] == e["phase"]:
			min_gap = minf(min_gap, float(e["t"]) - float(entries[i - 1]["t"]))
	var single: bool = true
	for c in changes:
		single = single and int(per_frame[c["frame"]]) == 1
	_check(single, "each phase change emits pace_changed exactly once")
	_check(
			min_gap >= 1.9 and entries.size() <= 4 + int(74.0 / 2.0) + 2,
			"repeat reports every 2 s, not every frame (min gap %.2f s, %d emits)"
			% [min_gap, entries.size()]
	)
	_check(intensity_ok, "intensity stays in 0..1")


func _check_deferral() -> void:
	var player: Node3D = fx_root.get_node("Heroes/Player")
	var at: Vector3 = player.global_position
	# Four live enemies within 20 m when the peak timer runs out → relax waits.
	await _to_peak_end()
	var dummies: Array[Node3D] = []
	for i in 4:
		dummies.append(_dummy(at + Vector3(6.0 + float(i), 0.5, 5.0)))
	await _steps(2)
	director.set(&"phase_left", 0.01)
	await _steps(60)
	_check(
			director.get(&"phase") == &"peak" and float(director.get(&"relax_deferred")) > 0.9,
			"4 enemies within 20 m defer relax (phase %s, deferred %.2f s)"
			% [director.get(&"phase"), float(director.get(&"relax_deferred"))]
	)
	_check(
			absf(_income() - _base() * 0.2) < 0.0001 and bool(director.call(&"large_blocked")),
			"while relax waits spawning has ended (× 0.2, no large enemies)"
	)
	var t0: float = float(director.get(&"map_time"))
	for d in dummies:
		d.queue_free()
	var entered: bool = await _until_phase(&"relax", 3.0)
	var waited: float = float(director.get(&"map_time")) - t0
	_check(
			entered and waited <= TICK + STEP,
			"relax starts within one tick after the enemies are gone (%.3f s)" % waited
	)
	_check(
			absf(float(director.get(&"phase_left")) - 14.0) <= TICK,
			"the relax timer starts only then (%.2f s left)" % float(director.get(&"phase_left"))
	)
	# A pending telegraph near the player also defers relax until it lands.
	await _to_peak_end()
	var caster: Node3D = _dummy(at + Vector3(30.0, 0.5, 0.0))
	await _steps(2)
	events.emit_signal(&"telegraph", caster, &"circle", at + Vector3(3.0, 0.0, 0.0), 2.0, 3.0)
	var emit_t: float = float(director.get(&"map_time"))
	director.set(&"phase_left", 0.01)
	await _steps(60)
	_check(director.get(&"phase") == &"peak", "a pending telegraph near the player defers relax")
	entered = await _until_phase(&"relax", 4.0)
	var after: float = float(director.get(&"map_time")) - emit_t
	_check(
			entered and absf(after - 3.0) <= TICK + STEP,
			"relax starts once the telegraph has landed (%.3f s after it)" % after
	)
	caster.queue_free()
	# 15 s cap: enemies stay, relax starts anyway.
	await _to_peak_end()
	dummies.clear()
	for i in 4:
		dummies.append(_dummy(at + Vector3(-6.0 - float(i), 0.5, 5.0)))
	await _steps(2)
	director.set(&"phase_left", 0.01)
	await _steps(1)
	var cap_t0: float = float(director.get(&"map_time"))
	entered = await _until_phase(&"relax", 18.0)
	var capped: float = float(director.get(&"map_time")) - cap_t0
	_check(
			entered and absf(capped - 15.0) <= TICK,
			"relax deferral is capped at 15 s (%.3f s)" % capped
	)
	(
			_data["deferral"]
	) = {
		"cleared_after_s": snappedf(waited, 0.001),
		"telegraph_after_s": snappedf(after, 0.001),
		"cap_s": snappedf(capped, 0.001),
	}
	for d in dummies:
		d.queue_free()
	await _steps(2)


## Relax: the real purchase loop buys no large enemies, income × 0.2.
func _check_relax_buys() -> void:
	await _clear()
	director.call(&"begin_map", false, [] as Array[Node3D])
	director.set(&"phase_left", 0.01)
	await _until_phase(&"peak", 1.0)
	director.set(&"phase_left", 0.01)
	await _until_phase(&"relax", 1.0)
	_check(
			absf(_income() - _base() * 0.2) < 0.0001,
			"relax income × 0.2 (%.3f vs base %.3f)" % [_income(), _base()]
	)
	var picks_large: int = 0
	var picks_any_large: int = 0
	for i in 200:
		director.set(&"points", 400.0)
		var e1: Resource = director.call(&"_pick_entry", true)
		var e2: Resource = director.call(&"_pick_entry", false)
		if e1 != null and StringName(e1.call(&"size_class")) in [&"large", &"boss"]:
			picks_large += 1
		if e2 != null and StringName(e2.call(&"size_class")) in [&"large", &"boss"]:
			picks_any_large += 1
	_check(
			picks_large == 0 and picks_any_large > 0,
			"relax picks skip large entries (%d of 200; %d without the filter)"
			% [picks_large, picks_any_large]
	)
	var bought_large: int = 0
	var bought: int = 0
	for round_i in 4:
		director.set(&"points", 400.0)
		director.call(&"_spend")
		for e in director.call(&"alive_enemies"):
			bought += 1
			if StringName(str((e as Node).get(&"size_class"))) in [&"large", &"boss"]:
				bought_large += 1
		await _clear()
	_check(
			bought > 0 and bought_large == 0,
			"relax purchases contain no large enemy (%d bought, %d large)" % [bought, bought_large]
	)


func _check_overrides() -> void:
	await _clear()
	director.call(&"begin_map", false, [] as Array[Node3D])
	await _steps(2)
	var start: int = pace_log.size()
	director.set(&"charging", true)
	await _steps(1)
	var tuning: Resource = director.get(&"tuning")
	var charge_income: float = (
			float(tuning.get(&"points_per_second"))
			* float(rs.call(&"coeff"))
			* float(tuning.get(&"charge_multiplier"))
	)
	_check(
			director.get(&"phase") == &"charge" and absf(_income() - charge_income) < 0.0001,
			"charging: phase charge, income × 2 (%.3f vs %.3f)" % [_income(), charge_income]
	)
	await _steps(int(40.0 / STEP))
	var during: Array[Dictionary] = _changes(start)
	_check(
			during.size() == 1 and director.get(&"phase") == &"charge",
			"charge does not cycle for 40 s (%d changes)" % during.size()
	)
	director.set(&"charging", false)
	await _steps(1)
	_check(
			director.get(&"phase") == &"build"
			and absf(float(director.get(&"phase_left")) - 25.0) <= TICK,
			"charge end → build (%s, %.2f s)"
			% [director.get(&"phase"), float(director.get(&"phase_left"))]
	)
	director.set(&"arena", true)
	await _steps(1)
	var arena_income: float = (
			float(tuning.get(&"points_per_second"))
			* float(rs.call(&"coeff"))
			* float(tuning.get(&"arena_multiplier"))
	)
	_check(
			director.get(&"phase") == &"arena" and absf(_income() - arena_income) < 0.0001,
			"arena: phase arena, income × 0.5"
	)
	director.set(&"arena", false)
	await _steps(1)
	director.set(&"active", false)
	await _steps(1)
	_check(director.get(&"phase") == &"idle", "inactive director reports idle")


func _check_pulse_off() -> void:
	_set_tuning("pace.relax_seconds", 0.0)
	var start: int = pace_log.size()
	director.call(&"begin_map", false, [] as Array[Node3D])
	await _steps(1)
	_check(
			director.get(&"phase") == &"peak"
			and bool(director.get(&"pulse_off"))
			and absf(_income() - _base()) < 0.0001,
			"pace.relax_seconds = 0: phase peak, income × 1.0"
	)
	await _steps(int(80.0 / STEP))
	var changes: Array[Dictionary] = _changes(start)
	_check(
			changes.size() == 1
			and director.get(&"phase") == &"peak"
			and absf(_income() - _base()) < 0.0001,
			"pulse off stays peak × 1.0 for 80 s (%d changes)" % changes.size()
	)
	_restore_tuning()
	await _steps(int(2.5 / STEP))
	_check(
			director.get(&"phase") == &"build" and not bool(director.get(&"pulse_off")),
			"restoring pace.relax_seconds resumes the pulse with build"
	)


func _check_seeds() -> void:
	var a: Array = await _type_sequence(12345)
	var expect_seed: int = 12345 ^ 0x50414345 ^ int(rs.get(&"map_index"))
	_check(
			int(director.get(&"map_seed")) == expect_seed,
			"begin_map seeds with run_seed ^ 0x50414345 ^ map_index (%d)"
			% int(director.get(&"map_seed"))
	)
	var b: Array = await _type_sequence(12345)
	var c: Array = await _type_sequence(777)
	_check(a.size() == 20 and a == b, "same run_seed → same first 20 enemy types")
	_check(c.size() == 20 and c != a, "another run_seed → a different sequence")
	await _type_sequence(0)
	_check(int(director.get(&"map_seed")) == 0, "run_seed 0 keeps randomize()")
	_data["seed_sequences"] = { "12345": a, "777": c }
	rs.set(&"run_seed", 0)


## First 20 enemies bought by the real purchase loop after begin_map with `run_seed`.
func _type_sequence(run_seed: int) -> Array:
	await _clear()
	rs.set(&"run_seed", run_seed)
	director.call(&"begin_map", false, [] as Array[Node3D])
	director.set(&"active", false)
	director.set(&"record_log", true)
	var log: Array = director.get(&"spawn_log")
	log.clear()
	var guard: int = 0
	while log.size() < 20 and guard < 30:
		guard += 1
		director.set(&"points", 200.0)
		director.call(&"_spend")
		await _clear()
	director.set(&"record_log", false)
	return log.slice(0, 20).map(func(e: Dictionary) -> String: return String(e["type"]))


func _check_tuning() -> void:
	if _tuning == null:
		_check(false, "GameTuning autoload present")
		return
	var key: StringName = &"pace.peak_seconds"
	await _clear()
	await _to_peak_end(false)
	var before_left: float = float(director.get(&"phase_left"))
	_set_tuning(String(key), 20.0)
	var state_before: String = String((_tuning.get(&"_states") as Dictionary).get(key, ""))
	await _steps(1)
	_check(
			absf(float(director.get(&"phase_left")) - before_left) < 0.1,
			"a running peak keeps its old length"
	)
	director.set(&"phase_left", 0.01)
	await _until_phase(&"relax", 1.0)
	director.set(&"phase_left", 0.01)
	await _until_phase(&"build", 1.0)
	director.set(&"phase_left", 0.01)
	await _until_phase(&"peak", 1.0)
	var left: float = float(director.get(&"phase_left"))
	var state_after: String = String((_tuning.get(&"_states") as Dictionary).get(key, ""))
	_check(
			absf(left - 20.0) <= TICK,
			"changed pace.peak_seconds = 20 applies at the next peak (%.2f s)" % left
	)
	_check(
			state_before == "next_use" and state_after == "applied",
			"tuning receipt state %s → %s" % [state_before, state_after]
	)
	_restore_tuning()
	var restored: float = float(_tuning.call(&"number_value", key))
	_check(absf(restored - 35.0) < 0.0001, "pace.peak_seconds restored (%.1f)" % restored)
	(
			_data["tuning"]
	) = {
		"state_before": state_before,
		"state_after": state_after,
		"next_peak_s": snappedf(left, 0.01),
	}


# --- Part 2: real map 1 ------------------------------------------------------------------------


func _real_map() -> void:
	combat_events.connect(&"enemy_killed", func(_e: Node3D, _i: Object) -> void: kills += 1)
	events.connect(
			&"map_started",
			func(i: int, id: StringName) -> void: map_starts.append([i, String(id)])
	)
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	fx_root = null
	(
			await _until_frames(
					func() -> bool: return (
							current_scene != null
							and current_scene.get_node_or_null("GameRoot") != null
					),
					20000
			)
	)
	await _frames(6)
	if not await _enter_and_select():
		return
	director = run.get_node("SpawnDirector")
	await _landing()
	if hero == null:
		return
	director.set(&"record_log", true)
	(director.get(&"spawn_log") as Array).clear()
	goal = Vector3.INF
	leash_center = hero.global_position
	leash_radius = 12.0
	var segments: Array[Dictionary] = []
	var seg: Dictionary = _new_segment()
	# begin_map (end of the landing) reset map_time to 0 and started the first build there.
	if seg["phase"] == "build":
		seg["start"] = 0.0
	var t0: float = _game_time
	var sample_left: float = 0.0
	var shot_peak: bool = false
	var shot_relax: bool = false
	while _game_time - t0 < REAL_SECONDS and not _run_over():
		await physics_frame
		var p: String = String(director.get(&"phase"))
		if p != seg["phase"]:
			_close_segment(seg)
			if seg["phase"] != "":
				segments.append(seg)
			seg = _new_segment()
		sample_left -= STEP
		if sample_left <= 0.0:
			sample_left = TICK
			var alive: int = int(director.call(&"alive_count"))
			(seg["alive"] as Array).append(alive)
			seg["deferred"] = maxf(float(seg["deferred"]), float(director.get(&"relax_deferred")))
		var in_phase: float = float(director.get(&"map_time")) - float(seg["start"])
		if not shot_peak and p == "peak" and in_phase >= 20.0:
			shot_peak = true
			await _shot("pace_peak")
		if not shot_relax and p == "relax" and in_phase >= 5.0:
			shot_relax = true
			await _shot("pace_relax")
	_close_segment(seg)
	segments.append(seg)
	var timeline: Array = []
	for s in segments:
		var alive_list: Array = s["alive"]
		var total: int = 0
		var most: int = 0
		for n in alive_list:
			total += int(n)
			most = maxi(most, int(n))
		timeline.append(
				{
					"phase": s["phase"],
					"start_s": snappedf(float(s["start"]), 0.01),
					"end_s": snappedf(float(s["end"]), 0.01),
					"duration_s": snappedf(float(s["end"]) - float(s["start"]), 0.01),
					"relax_deferred_s": snappedf(float(s["deferred"]), 0.01),
					"alive_avg": snappedf(float(total) / maxf(1.0, float(alive_list.size())), 0.1),
					"alive_max": most,
					"spawned": int(s["spawned_end"]) - int(s["spawned_start"]),
				}
		)
	_data["real_timeline"] = timeline
	var phases: Array = timeline.map(func(s: Dictionary) -> String: return String(s["phase"]))
	_check(
			phases.size() >= 4 and phases.slice(0, 4) == ["build", "peak", "relax", "build"],
			"real map 1: build → peak → relax → build (%s)" % [phases]
	)
	if timeline.size() >= 3:
		_check(
				absf(float(timeline[0]["duration_s"]) - 25.0) <= TICK,
				"real map 1: first build 25 s (%.2f)" % float(timeline[0]["duration_s"])
		)
		var peak_s: float = float(timeline[1]["duration_s"])
		_check(
				peak_s >= 35.0 - TICK and peak_s <= 50.0 + TICK,
				"real map 1: peak 35 s + deferral ≤ 15 s (%.2f)" % peak_s
		)
	if timeline.size() >= 4:
		_check(
				absf(float(timeline[2]["duration_s"]) - 14.0) <= TICK,
				"real map 1: relax 14 s (%.2f)" % float(timeline[2]["duration_s"])
		)
	var relax_large: int = 0
	for entry in director.get(&"spawn_log"):
		var d: Dictionary = entry
		if String(d.get("phase", "")) == "relax" and String(d.get("size", "")) in ["large", "boss"]:
			relax_large += 1
	_check(relax_large == 0, "real map 1: no large enemy bought during relax")
	_check(shot_peak and shot_relax, "peak and relax screenshots taken")
	_check(not _run_over() or int(run.get(&"state")) != 7, "squad survives 3 minutes of map 1")
	_data["real_kills"] = kills
	_data["real_game_s"] = snappedf(_game_time - t0, 0.1)


func _new_segment() -> Dictionary:
	var d: Node = director
	return {
		"phase": String(d.get(&"phase")) if d != null else "",
		"start": float(d.get(&"map_time")) if d != null else 0.0,
		"end": 0.0,
		"alive": [],
		"deferred": 0.0,
		"spawned_start": int(d.get(&"spawned_count")) if d != null else 0,
		"spawned_end": 0,
	}


func _close_segment(seg: Dictionary) -> void:
	seg["end"] = float(director.get(&"map_time"))
	seg["spawned_end"] = int(director.get(&"spawned_count"))


# --- Helpers -----------------------------------------------------------------------------------


func _steps(count: int) -> void:
	for i in count:
		await physics_frame


func _until_phase(phase: StringName, limit: float) -> bool:
	var t: float = 0.0
	while t < limit:
		if director.get(&"phase") == phase:
			return true
		await physics_frame
		t += STEP
	return director.get(&"phase") == phase


## begin_map (after clearing enemies when `fresh`) and skip the build: returns at the start of a
## peak; the caller ends the peak timer (phase_left) after placing its fixture.
func _to_peak_end(fresh: bool = true) -> void:
	if fresh:
		await _clear()
	director.call(&"begin_map", false, [] as Array[Node3D])
	director.set(&"phase_left", 0.01)
	await _until_phase(&"peak", 1.0)


## Phase changes in pace_log since index `start` (entries whose phase differs from the previous).
func _changes(start: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var last: String = ""
	for i in range(start, pace_log.size()):
		var e: Dictionary = pace_log[i]
		if e["phase"] != last:
			out.append(e)
			last = e["phase"]
	return out


func _income() -> float:
	return float(director.call(&"income_per_second"))


func _base() -> float:
	return float(director.call(&"base_income_per_second"))


func _dummy(at: Vector3) -> Node3D:
	var e: Node3D = (load(DUMMY) as PackedScene).instantiate() as Node3D
	e.set(&"active", false)
	director.add_child(e)
	e.global_position = at
	return e


func _clear() -> void:
	director.call(&"clear_enemies")
	for node in get_nodes_in_group(&"enemy"):
		node.queue_free()
	await _steps(2)


func _set_tuning(key: String, value: float) -> void:
	var changed: Dictionary = _table_original.duplicate(true)
	for field: Dictionary in changed["fields"]:
		if String(field["key"]) == key:
			field["value"] = value
	_tuning.call(&"_accept", changed, "d36-pace-check", false)


func _restore_tuning() -> void:
	_tuning.call(&"_accept", _table_original.duplicate(true), "", false)


func _finish_pace() -> void:
	pilot_on = false
	_data["pace_log_size"] = pace_log.size()
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	if run != null and is_instance_valid(run):
		_data["run_state"] = int(run.get(&"state"))
	print("SQ_PACE_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({ "ok": _failures.is_empty(), "data": _data }))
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
