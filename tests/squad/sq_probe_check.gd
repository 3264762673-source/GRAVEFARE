extends "res://tests/squad/sq_m1_loop.gd"
## D36-PROBE check (rendered): same encounter, fixed pilot strategies (docs/execution/D36-PROBE.md).
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_probe_check.gd
##       --label D36-PROBE --timeout 600 -- strategy=chase,retreat seeds=3601 auto=0
##       [probe_seconds=150] [hero=root] [max_wall=560]
## Arguments (user args, `key=value`, lists comma separated): strategy (stand / circle / chase /
## retreat), seeds, auto (push.auto_credit 0 / 1), probe_seconds (game seconds per sample, default
## 150; `--probe-seconds=` also works), hero (root / daemon), max_wall (wall seconds budget of this
## process; samples that would not fit are skipped and listed), context (landing / charge),
## difficulty (standard / casual / hardcore, chosen by a real click on the hero-select difficulty
## row). One sample per (auto, strategy, seed).
## context=landing: the window starts right after the landing, fixed area around the landing point.
## context=charge: after the landing the pilot walks to the teleporter node and presses the real F
## key (as sq_m1_loop._node_phase); the window starts at activation, centred on the node (guardian
## preferred as target, as sq_m1_loop), and ends after probe_seconds, when the guardian is defeated
## or when the squad wipes.
## Prints SQ_PROBE_RESULT checks=N failures=M. Checks assert the flow only (sample ran, trace written
## and accepted by tools/check_squad_trace.py, tuning restored); hypothesis outcomes are findings
## computed by tools/probe_report.py from the evidence.
## Every sample: the main scene is loaded again (back to the main menu), the 「英雄小队」 button, the
## hero card and 「开始清理」 get real mouse clicks; before the start click the check sets
## RunFlow.forced_seed, push.auto_credit (GameTuning accept path) and turns the SquadRoot
## EncounterTrace on with trace_dir = docs/execution/D36-PROBE/samples/<sample>/. After the landing
## a test pilot writes only the player's HeroIntent (move, look, aim point, primary, skills) and,
## for `retreat`, presses the real F key (sq_interact) at a supply station. It never edits health,
## emits events or calls drop / station code. AI teammates run their normal BotBrain. After
## probe_seconds (or a squad wipe) the sample ends; the attempt's lines are copied to trace.jsonl
## and checked; side evidence (player heals by source, damage, 0.5 s health samples, pickups with the
## player's health ratio) goes to sample.json. Nothing in game/ is changed.

const RECORDER := "res://game/squad/run/encounter_trace.gd"
const EVIDENCE := "res://docs/execution/D36-PROBE/samples"
## Sample root; user arg out=<res:// dir> keeps a later round (D36-TUNE) apart from batch 2.
var evidence_dir: String = EVIDENCE
## GameTuning overrides from the set= user arg (key -> value), applied with every sample.
var _overrides: Dictionary = {}
const PYTHONS: Array[String] = [
	"python3",
	"/usr/bin/python3",
	"/opt/homebrew/bin/python3",
	"/usr/local/bin/python3",
]
const STRATEGIES: Array[String] = ["stand", "circle", "chase", "retreat"]
## Player health ratio below which chase / retreat change their errand.
const HP_LOW := 0.6
const CHASE_HEALTH_RANGE := 12.0
const CHASE_BURST_RANGE := 8.0
const BURST_FULL := 100.0
const STAND_LEASH := 8.0
const CIRCLE_LEASH := 14.0
const CIRCLE_RADIUS := 9.0
## Radians the circle pilot aims ahead of its current angle around the centre.
const CIRCLE_LEAD := 0.6
## The melee pilot closes to this distance (m) on a target inside its leash.
const MELEE_REACH := 2.2
## Ranged pilot (user arg ranged=1, X4): fires within this distance and holds its spot instead of
## closing to melee reach.
const RANGED_FIRE := 30.0
## Range (m) of ROOT's cannon (secondary); the pilot fires it inside this range.
const CANNON_RANGE := 13.0
const SAMPLE_TICK := 0.5
## Seconds a retreat may take to reach its station before the station is given up.
const SUPPLY_TIMEOUT := 45.0

var probe_hero: StringName = &"root"
var ranged: bool = false
var probe_seconds: float = 150.0
var max_wall_s: float = 560.0
var _python: String = ""
var _tuning: Node
var _table_original: Dictionary = {}
var _trace: Node
var _samples: Array = []
var _skipped: Array = []

# Current sample.
var strategy: String = "stand"
var cur: Dictionary = {}
var sampling: bool = false
var t_sample: float = 0.0
var _hp_left: float = 0.0
var center: Vector3 = Vector3.INF
var leash: float = STAND_LEASH
## &"fight", &"core" (walk onto goal_node), &"supply" (walk to goal_node and press F), &"return".
var errand: StringName = &"fight"
var goal_node: Node3D
var _errand_t: float = 0.0
var _interacting: bool = false
var _given_up: Array[Node3D] = []
var _orbit_sign: float = 1.0
var _supply_seen: Dictionary = {}
var context: String = "landing"
var difficulty: StringName = &"standard"
var tp: Node3D


func _run() -> void:
	events = root.get_node("/root/SquadEvents")
	combat_events = root.get_node("/root/CombatEvents")
	_tuning = root.get_node_or_null("/root/GameTuning")
	var table: JSON = load("res://tuning/gameplay.json") as JSON
	_table_original = (table.data as Dictionary).duplicate(true)
	_python = _find_python()
	_connect_signals()
	var args: Dictionary = _args()
	var strategies: Array[String] = _list(str(args.get("strategy", "stand")))
	var seeds: Array[int] = []
	for s in _list(str(args.get("seeds", "3601"))):
		seeds.append(int(s))
	var autos: Array[int] = []
	for s in _list(str(args.get("auto", "0"))):
		autos.append(int(s))
	probe_seconds = float(str(args.get("probe_seconds", "150")))
	probe_hero = StringName(str(args.get("hero", "root")))
	ranged = str(args.get("ranged", "0")) == "1"
	max_wall_s = float(str(args.get("max_wall", "560")))
	context = str(args.get("context", "landing"))
	difficulty = StringName(str(args.get("difficulty", "standard")))
	evidence_dir = str(args.get("out", EVIDENCE))
	# User arg set=key:value[;key:value] (D36-TUNE): one variable changed for the whole run, applied
	# on top of the saved table (so _restore_tuning() puts it back).
	for pair in str(args.get("set", "")).split(";", false):
		var kv: PackedStringArray = pair.split(":")
		if kv.size() == 2:
			_overrides[kv[0].strip_edges()] = float(kv[1])
	_data["overrides"] = _overrides
	_data["args"] = args
	_check(context in ["landing", "charge"], "known context %s" % context)
	_data["probe_seconds"] = probe_seconds
	_data["hero"] = String(probe_hero)
	_data["python"] = _python
	_check(_tuning != null, "GameTuning autoload present")
	_check(_python != "", "python3 available for tools/check_squad_trace.py")
	for s in strategies:
		_check(s in STRATEGIES, "known strategy %s" % s)
	if _tuning == null:
		await _finish_probe()
		return
	var original_auto: int = int(_tuning.call(&"int_value", &"push.auto_credit"))
	var original_enabled: int = int(_tuning.call(&"int_value", &"push.enabled"))
	_data["tuning_before"] = { "push.auto_credit": original_auto, "push.enabled": original_enabled }
	var wall0: int = Time.get_ticks_msec()
	var estimate: float = 220.0
	for auto in autos:
		for strat in strategies:
			if not strat in STRATEGIES:
				continue
			for s in seeds:
				var id: String = "%s_a%d_s%d" % [strat, auto, s]
				if context != "landing":
					id = context + "_" + id
				if difficulty != &"standard":
					id += "_" + String(difficulty)
				var elapsed: float = float(Time.get_ticks_msec() - wall0) / 1000.0
				if elapsed + estimate > max_wall_s:
					_skipped.append(id)
					continue
				var w0: int = Time.get_ticks_msec()
				await _sample(strat, auto, s, id)
				estimate = float(Time.get_ticks_msec() - w0) / 1000.0 + 10.0
	_restore_tuning()
	var auto_after: int = int(_tuning.call(&"int_value", &"push.auto_credit"))
	var enabled_after: int = int(_tuning.call(&"int_value", &"push.enabled"))
	_data["tuning_after"] = { "push.auto_credit": auto_after, "push.enabled": enabled_after }
	_check(
			auto_after == original_auto and enabled_after == original_enabled,
			"push.auto_credit / push.enabled restored (%d / %d)" % [auto_after, enabled_after]
	)
	await _finish_probe()


# --- One sample --------------------------------------------------------------------------------


func _sample(strat: String, auto: int, sample_seed: int, id: String) -> void:
	strategy = strat
	var dir: String = ProjectSettings.globalize_path(evidence_dir).path_join(id)
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".jsonl") or f == "sample.json":
			DirAccess.remove_absolute(dir.path_join(f))
	cur = {
		"id": id,
		"context": context,
		"difficulty": String(difficulty),
		"strategy": strat,
		"auto_credit": auto,
		"seed": sample_seed,
		"hero": String(probe_hero),
		"probe_seconds": probe_seconds,
		"hp": [],
		"heals": [],
		"damage": [],
		"pickups": [],
		"spawns": [],
		"expires": [],
		"downs": [],
		"supply_uses": [],
		"kills": 0,
		"run_failed": false,
		"chase_trips": 0,
		"retreat_trips": 0,
		"supply_given_up": 0,
	}
	var ok: bool = await _enter_probe(sample_seed, auto, dir)
	if not ok:
		_check(false, "%s: sample entered map 1" % id)
		cur["entered"] = false
		_write_sample(dir)
		_samples.append({ "id": id, "entered": false })
		await _leave()
		return
	cur["entered"] = true
	cur["run_id"] = String(rs.get(&"run_id"))
	cur["run_seed"] = int(rs.get(&"run_seed"))
	_check(
			int(rs.get(&"run_seed")) == sample_seed,
			"%s: run_seed %d" % [id, int(rs.get(&"run_seed"))]
	)
	cur["run_difficulty"] = String(rs.get(&"difficulty")) if &"difficulty" in rs else ""
	if context == "charge":
		var activated: bool = await _activate_node()
		cur["activated"] = activated
		_check(activated, "%s: F starts the node (charging)" % id)
		if not activated:
			_write_sample(dir)
			_samples.append({ "id": id, "entered": true, "activated": false })
			await _leave()
			return
		center = tp.global_position
		prefer = tp.get(&"guardian") as Node3D
	else:
		center = hero.global_position
	cur["center"] = [snappedf(center.x, 0.01), snappedf(center.y, 0.01), snappedf(center.z, 0.01)]
	leash = CIRCLE_LEASH if strat == "circle" else STAND_LEASH
	errand = &"fight"
	goal_node = null
	_given_up.clear()
	_supply_seen.clear()
	_interacting = false
	target = null
	_path = PackedVector3Array()
	t_sample = 0.0
	_hp_left = 0.0
	cur["hp_start"] = snappedf(_hp_ratio(), 0.001)
	hero.call(&"set_input_owner", &"pilot")
	pilot_on = true
	sampling = true
	# t_sample adds the (time-scaled) physics delta, so hit-stop slow motion does not shorten it.
	while t_sample < probe_seconds and not _run_over() and not _context_done():
		await physics_frame
	sampling = false
	pilot_on = false
	cur["ran_s"] = snappedf(t_sample, 0.01)
	cur["run_state"] = int(run.get(&"state"))
	if context == "charge" and tp != null and is_instance_valid(tp):
		cur["guardian_defeated"] = bool(tp.get(&"guardian_defeated"))
		cur["charge_ratio"] = snappedf(float(tp.call(&"ratio")), 0.001)
		cur["charge_state"] = int(tp.get(&"state"))
	_check(
			t_sample >= probe_seconds - 0.05 or bool(cur["run_failed"]) or _context_done(),
			"%s: ran %.1f s (target %.0f s, wiped %s)"
			% [id, t_sample, probe_seconds, cur["run_failed"]]
	)
	_classify_heals()
	var trace_ok: bool = _save_trace(dir)
	_check(trace_ok, "%s: trace lines of the attempt saved" % id)
	if trace_ok:
		_run_checker(dir, id, auto)
	_restore_tuning()
	var restored: int = int(_tuning.call(&"int_value", &"push.auto_credit"))
	cur["auto_credit_restored"] = restored
	var want_auto: int = int((_data["tuning_before"] as Dictionary)["push.auto_credit"])
	_check(restored == want_auto, "%s: push.auto_credit restored (%d)" % [id, restored])
	_write_sample(dir)
	_check(FileAccess.file_exists(dir.path_join("sample.json")), "%s: sample.json written" % id)
	_samples.append(
			{
				"id": id,
				"run_id": cur.get("run_id", ""),
				"ran_s": cur["ran_s"],
				"kills": cur["kills"],
				"damage": _sum(cur["damage"], 1),
				"checker": cur.get("checker_code", -1),
			}
	)
	await _leave()


## Charge context: the window ends when the node's guardian is defeated.
func _context_done() -> bool:
	return (
			context == "charge"
			and tp != null
			and is_instance_valid(tp)
			and bool(tp.get(&"guardian_defeated"))
	)


## Walk to the teleporter node (pilot, fighting on the way) and press the real F key there.
func _activate_node() -> bool:
	tp = run.get(&"teleporter") as Node3D
	if tp == null:
		return false
	hero.call(&"set_input_owner", &"pilot")
	pilot_on = true
	_set_errand(&"travel", tp)
	var reach: float = float(tp.get(&"interact_radius")) - 0.5
	var t0: float = _game_time
	var near: Callable = func() -> bool: return (
			_flat(hero.global_position - tp.global_position).length()
			<= reach
	)
	for attempt in 3:
		if not await _until(near, 150.0):
			break
		_set_errand(&"hold", tp)
		await _press_interact()
		await _seconds(0.3)
		if int(tp.get(&"state")) == 1:
			break
		_set_errand(&"travel", tp)
	cur["travel_s"] = snappedf(_game_time - t0, 0.01)
	cur["hp_at_activation"] = snappedf(_hp_ratio(), 0.001)
	_set_errand(&"fight", null)
	return int(tp.get(&"state")) == 1


func _enter_probe(sample_seed: int, auto: int, dir: String) -> bool:
	hero = null
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	var menu_up: bool = (
			await _until_frames(
					func() -> bool: return (
							current_scene != null
							and current_scene.get_node_or_null("GameRoot") != null
					),
					20000
			)
	)
	if not menu_up:
		return false
	await _frames(6)
	var menus: Node = current_scene.get_node("GameRoot/MenuLayer/Menus")
	var button: Button = menus.call(&"squad_button") as Button
	await _click(button)
	var method: String = "mouse_click"
	var has_squad: Callable = func() -> bool: return (
			current_scene.get_node_or_null("SquadRoot")
			!= null
	)
	await _until_frames(has_squad, 15000)
	if current_scene.get_node_or_null("SquadRoot") == null:
		method = "pressed_signal"
		button.pressed.emit()
		await _until_frames(has_squad, 15000)
	squad = current_scene.get_node_or_null("SquadRoot")
	cur["menu_entry"] = method
	_check(squad != null, "%s: main menu 英雄小队 opens SquadRoot" % cur["id"])
	if squad == null:
		return false
	await _frames(3)
	run = squad.get_node("Run")
	rs = squad.get_node("RunState")
	_trace = squad.get_node("EncounterTrace")
	# One trace file per sample: point the recorder at the sample folder and drop the session path
	# a previous SquadRoot of this process left in the recorder's static variable.
	(load(RECORDER) as GDScript).set(&"_session_path", "")
	_trace.set(&"enabled", true)
	_trace.set(&"trace_dir", dir)
	run.set(&"forced_seed", sample_seed)
	_set_auto(auto)
	var select: Control = squad.get_node("MenuLayer/HeroSelect") as Control
	await _click(select.get_node("Layout/Cards/Card_%s" % probe_hero) as Button)
	if difficulty != &"standard":
		await _click(select.get_node("Layout/DifficultyRow/Diff_%s" % difficulty) as Button)
		_check(
				StringName(select.get(&"difficulty")) == difficulty,
				"%s: difficulty %s chosen by a click" % [cur["id"], difficulty]
		)
	var start_button: Button = select.get_node("%StartButton") as Button
	await _click(start_button)
	var heroes: Node = squad.get_node("Heroes")
	var three: Callable = func() -> bool: return heroes.get_child_count() == 3
	var started: bool = await _until(three, 2.0)
	cur["start_method"] = "mouse_click"
	if not started:
		cur["start_method"] = "pressed_signal"
		start_button.pressed.emit()
		started = await _until(three, 2.0)
	if not started:
		return false
	hero = squad.get(&"player_hero") as CharacterBody3D
	_check(
			hero != null and StringName(hero.get(&"hero_id")) == probe_hero,
			"%s: player hero is %s" % [cur["id"], probe_hero]
	)
	var ids: Array = []
	for h in heroes.get_children():
		ids.append(String(h.get(&"hero_id")))
	cur["squad"] = ids
	var landed: bool = await _until(func() -> bool: return int(run.get(&"state")) == 3, 30.0)
	var map: Node = squad.call(&"current_map") as Node
	while map != null and map.has_method(&"is_revealed") and not bool(map.call(&"is_revealed")):
		await process_frame
	await _frames(2)
	_check(
			landed and map != null and map.scene_file_path.ends_with("Map01Neon.tscn"),
			"%s: map 1 (Map01Neon) playing" % cur["id"]
	)
	return landed and hero != null


## Back to the main menu: the next sample loads the main scene again (SquadRoot is freed with it).
func _leave() -> void:
	sampling = false
	pilot_on = false
	hero = null
	target = null
	goal_node = null
	prefer = null
	tp = null
	_trace = null
	await _frames(2)


# --- Evidence ------------------------------------------------------------------------------------


func _connect_signals() -> void:
	events.connect(&"hero_healed", _on_healed)
	events.connect(&"pickup_taken", _on_taken)
	events.connect(&"pickup_spawned", _on_spawned)
	events.connect(&"pickup_expired", _on_expired)
	events.connect(&"hero_damaged", _on_damaged)
	events.connect(&"hero_downed", _on_downed)
	events.connect(&"run_failed", _on_failed)
	combat_events.connect(&"enemy_killed", _on_killed)


func _on_failed(_stats: Dictionary) -> void:
	if sampling:
		cur["run_failed"] = true


func _on_killed(_enemy: Node3D, _info: Object) -> void:
	if sampling:
		cur["kills"] = int(cur["kills"]) + 1


func _hp_ratio() -> float:
	if hero == null or not is_instance_valid(hero):
		return 0.0
	return float(hero.get(&"health")) / maxf(1.0, float(hero.call(&"max_health")))


func _on_healed(h: Node3D, amount: float) -> void:
	if not sampling or h != hero:
		return
	(cur["heals"] as Array).append(
			{
				"t": snappedf(t_sample, 0.001),
				"frame": Engine.get_physics_frames(),
				"amount": amount,
				"source": "other",
			}
	)


func _on_taken(id: StringName, kind: StringName, h: Node3D, credited: float, m: StringName) -> void:
	if not sampling:
		return
	var taker: String = "none"
	var hero_id: String = ""
	if h != null and is_instance_valid(h):
		taker = "player" if h == hero else "bot"
		hero_id = String(h.get(&"hero_id"))
	(cur["pickups"] as Array).append(
			{
				"t": snappedf(t_sample, 0.001),
				"id": String(id),
				"kind": String(kind),
				"taker": taker,
				"hero_id": hero_id,
				"mode": String(m),
				"credited": credited,
				"player_hp": snappedf(_hp_ratio(), 0.001),
			}
	)
	if taker == "player" and kind == &"health" and credited > 0.0:
		var heals: Array = cur["heals"]
		for i in range(heals.size() - 1, -1, -1):
			var e: Dictionary = heals[i]
			if int(e["frame"]) != Engine.get_physics_frames():
				break
			if String(e["source"]) == "other" and absf(float(e["amount"]) - credited) < 0.01:
				e["source"] = "push_core"
				break


func _on_spawned(_p: Node3D, id: StringName, kind: StringName, value: float, pos: Vector3) -> void:
	if not sampling:
		return
	var d: float = -1.0
	if hero != null and is_instance_valid(hero):
		d = _flat(pos - hero.global_position).length()
	(cur["spawns"] as Array).append(
			{
				"t": snappedf(t_sample, 0.001),
				"id": String(id),
				"kind": String(kind),
				"value": value,
				"dist_player": snappedf(d, 0.01),
				"player_hp": snappedf(_hp_ratio(), 0.001),
			}
	)


func _on_expired(id: StringName, kind: StringName, _pos: Vector3) -> void:
	if sampling:
		(cur["expires"] as Array).append(
				{ "t": snappedf(t_sample, 0.001), "id": String(id), "kind": String(kind) }
		)


func _on_damaged(h: Node3D, amount: float, _from: Vector3) -> void:
	if sampling and h == hero:
		(cur["damage"] as Array).append([snappedf(t_sample, 0.001), amount])


func _on_downed(h: Node3D) -> void:
	if sampling:
		(cur["downs"] as Array).append(
				{
					"t": snappedf(t_sample, 0.001),
					"player": h == hero,
					"hero_id": String(h.get(&"hero_id")),
				}
		)


## Per physics tick while sampling: 0.5 s health samples and supply stations that just got used.
func _sample_tick(delta: float) -> void:
	t_sample += delta
	_hp_left -= delta
	if _hp_left <= 0.0:
		_hp_left = SAMPLE_TICK
		(cur["hp"] as Array).append(snappedf(_hp_ratio(), 0.001))
	for node in get_nodes_in_group(&"squad_supply"):
		var st: Node3D = node as Node3D
		if st == null or not bool(st.get(&"used")):
			continue
		var key: int = st.get_instance_id()
		if _supply_seen.has(key):
			continue
		_supply_seen[key] = true
		(cur["supply_uses"] as Array).append(
				{
					"t": snappedf(t_sample, 0.001),
					"frame": Engine.get_physics_frames(),
					"station": String(st.name),
					"by_pilot": errand == &"supply" and goal_node == st,
				}
		)


## Heals within two physics frames before a station was seen used come from that station (the
## check's tick may run before or after the interaction node in a frame).
func _classify_heals() -> void:
	for e: Dictionary in cur["heals"]:
		if String(e["source"]) != "other":
			continue
		for u: Dictionary in cur["supply_uses"]:
			var df: int = int(u["frame"]) - int(e["frame"])
			if df >= 0 and df <= 2:
				e["source"] = "supply"
				break


## Copy this attempt's lines from the recorder's session file into <dir>/trace.jsonl.
func _save_trace(dir: String) -> bool:
	var src: String = ""
	if _trace != null and is_instance_valid(_trace):
		src = String(_trace.call(&"file_path"))
	cur["trace_source"] = src.get_file()
	var run_id: String = String(cur.get("run_id", ""))
	if src == "" or run_id == "" or not FileAccess.file_exists(src):
		return false
	var text: String = FileAccess.get_file_as_string(src)
	var keep: PackedStringArray = PackedStringArray()
	for line in text.split("\n", false):
		var rec: Variant = JSON.parse_string(line)
		if rec is Dictionary and String((rec as Dictionary).get("run", "")) == run_id:
			keep.append(line)
	cur["trace_lines"] = keep.size()
	var out: FileAccess = FileAccess.open(dir.path_join("trace.jsonl"), FileAccess.WRITE)
	if out == null:
		return false
	for line in keep:
		out.store_line(line)
	out.close()
	if src != dir.path_join("trace.jsonl"):
		DirAccess.remove_absolute(src)
	return keep.size() > 1


func _run_checker(dir: String, id: String, auto: int) -> void:
	if _python == "":
		cur["checker_code"] = -1
		return
	var checker: String = ProjectSettings.globalize_path("res://tools/check_squad_trace.py")
	var path: String = dir.path_join("trace.jsonl")
	var out: Array = []
	var code: int = OS.execute(_python, PackedStringArray([checker, path]), out, true)
	cur["checker_code"] = code
	cur["checker_output"] = out
	_check(
			code == 0,
			"%s: check_squad_trace.py accepts trace.jsonl (code %d: %s)" % [id, code, str(out)]
	)
	out = []
	OS.execute(_python, PackedStringArray([checker, path, "--summary"]), out, true)
	var parsed: Variant = JSON.parse_string(String(out[0]) if not out.is_empty() else "")
	var attempts: Array = []
	if parsed is Dictionary:
		attempts = (parsed as Dictionary).get("attempts", [])
	_check(attempts.size() == 1, "%s: trace holds exactly one attempt (%d)" % [id, attempts.size()])
	if attempts.is_empty():
		return
	var a: Dictionary = attempts[0]
	var mode: Dictionary = {}
	if a.get("mode") is Dictionary:
		mode = a["mode"]
	_check(
			String(a.get("run", "")) == String(cur.get("run_id", ""))
			and int(mode.get("auto_credit", -1)) == auto,
			"%s: trace attempt run / auto_credit match (%s, %s)"
			% [id, a.get("run", ""), mode.get("auto_credit", "?")]
	)


func _write_sample(dir: String) -> void:
	var f: FileAccess = FileAccess.open(dir.path_join("sample.json"), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(cur, " "))
	f.close()


# --- Pilot (writes the player's HeroIntent only) -------------------------------------------------


func _physics_process(delta: float) -> bool:
	_game_time += delta
	if sampling:
		_sample_tick(delta)
	if (
			not pilot_on
			or hero == null
			or not is_instance_valid(hero)
			or hero.get(&"input_owner") != &"pilot"
	):
		return false
	_pilot(delta)
	return false


func _pilot(delta: float) -> void:
	var intent: Object = hero.get(&"intent")
	_update_errand(delta)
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
	intent.set(&"primary", target != null and turned and dist <= (RANGED_FIRE if ranged else 6.0))
	_skill_left -= delta
	if target != null and turned and _skill_left <= 0.0:
		_skill_left = 0.5
		var big: bool = StringName(str(target.get(&"size_class"))) in [&"large", &"boss"]
		var crowd: bool = _enemies_near(hero.global_position, 8.0) >= 3
		var cannon_ready: bool = (hero.call(&"skill_cooldown", &"secondary") as Vector2).x <= 0.0
		if float(hero.call(&"burst_value")) >= BURST_FULL and (big or crowd):
			intent.set(&"burst_pressed", true)
		elif dist <= CANNON_RANGE and cannon_ready:
			intent.set(&"secondary_pressed", true)


## Strategy errands: chase walks onto cores, retreat walks to a supply station and presses F.
func _update_errand(delta: float) -> void:
	_errand_t += delta
	if errand == &"travel" or errand == &"hold":
		return
	var ratio: float = _hp_ratio()
	var downed: bool = bool(hero.call(&"is_downed"))
	if errand == &"core":
		if (
				goal_node == null
				or not is_instance_valid(goal_node)
				or not bool(goal_node.call(&"is_available"))
				or downed
		):
			_set_errand(&"fight", null)
		return
	if errand == &"supply":
		if (
				goal_node == null
				or not is_instance_valid(goal_node)
				or bool(goal_node.get(&"used"))
				or downed
		):
			_set_errand(&"return", null)
		elif _errand_t > SUPPLY_TIMEOUT:
			_given_up.append(goal_node)
			cur["supply_given_up"] = int(cur["supply_given_up"]) + 1
			_set_errand(&"return", null)
		elif not _interacting:
			var reach: float = float(goal_node.get(&"interact_radius")) - 0.6
			if _flat(hero.global_position - goal_node.global_position).length() <= reach:
				_interacting = true
				_use_station()
		return
	if errand == &"return":
		if _flat(hero.global_position - center).length() <= leash * 0.5 or _errand_t > 30.0:
			_set_errand(&"fight", null)
		return
	if downed:
		return
	if strategy == "chase":
		var core: Node3D = null
		if ratio < HP_LOW:
			core = _nearest_core("health", CHASE_HEALTH_RANGE)
		if (
				core == null
				and float(hero.call(&"burst_value")) < BURST_FULL
				and not bool(hero.call(&"is_overclocked"))
		):
			core = _nearest_core("burst", CHASE_BURST_RANGE)
		if core != null:
			cur["chase_trips"] = int(cur["chase_trips"]) + 1
			_set_errand(&"core", core)
	elif strategy == "retreat" and ratio < HP_LOW:
		var st: Node3D = _nearest_station()
		if st != null:
			cur["retreat_trips"] = int(cur["retreat_trips"]) + 1
			_set_errand(&"supply", st)


func _set_errand(e: StringName, node: Node3D) -> void:
	errand = e
	goal_node = node
	_errand_t = 0.0
	_path = PackedVector3Array()


## Hand the hero to the desktop writer for a real F press, then back to the pilot.
func _use_station() -> void:
	await _press_interact()
	_interacting = false


func _nearest_core(kind: String, within: float) -> Node3D:
	var best: Node3D = null
	var best_d: float = within
	for node in get_nodes_in_group(&"push_core"):
		var core: Node3D = node as Node3D
		if (
				core == null
				or String(core.get(&"kind")) != kind
				or not bool(core.call(&"is_available"))
		):
			continue
		if absf(core.global_position.y - hero.global_position.y) > 2.5:
			continue
		var d: float = _flat(core.global_position - hero.global_position).length()
		if d < best_d:
			best_d = d
			best = core
	return best


## Nearest unused supply station (straight distance) whose navigation path reaches it.
func _nearest_station() -> Node3D:
	var map: Node = squad.call(&"current_map") as Node
	var region: NavigationRegion3D = null
	if map != null:
		region = map.call(&"navigation_region", false) as NavigationRegion3D
	var best: Node3D = null
	var best_d: float = INF
	for node in get_nodes_in_group(&"squad_supply"):
		var st: Node3D = node as Node3D
		if st == null or bool(st.get(&"used")) or st in _given_up:
			continue
		var d: float = _flat(st.global_position - hero.global_position).length()
		if d >= best_d:
			continue
		if region != null:
			var nav: RID = region.get_navigation_map()
			var path: PackedVector3Array = NavigationServer3D.map_get_path(
					nav,
					NavigationServer3D.map_get_closest_point(nav, hero.global_position),
					NavigationServer3D.map_get_closest_point(nav, st.global_position),
					true,
					1
			)
			if path.size() < 2 or _flat(path[path.size() - 1] - st.global_position).length() > 2.0:
				continue
		best_d = d
		best = st
	return best


func _pilot_dir(delta: float) -> Vector3:
	var pos: Vector3 = hero.global_position
	var want: Vector3 = Vector3.INF
	var radius: float = 0.5
	var errand_ok: bool = goal_node != null and is_instance_valid(goal_node)
	if errand == &"hold":
		return Vector3.ZERO
	if errand == &"travel" and errand_ok:
		want = goal_node.global_position
		radius = float(goal_node.get(&"interact_radius")) - 0.8
	elif errand == &"core" and errand_ok:
		want = goal_node.global_position
		radius = 0.4
	elif errand == &"supply" and errand_ok:
		want = goal_node.global_position
		radius = float(goal_node.get(&"interact_radius")) - 0.8
	elif errand == &"return":
		want = center
		radius = leash * 0.4
	elif strategy == "circle":
		var off: Vector3 = _flat(pos - center)
		var ang: float = atan2(off.z, off.x) if off.length() > 0.5 else 0.0
		ang += CIRCLE_LEAD * _orbit_sign
		want = center + Vector3(cos(ang), 0.0, sin(ang)) * CIRCLE_RADIUS
		radius = 0.3
	else:
		if target != null and not ranged:
			var tp: Vector3 = target.global_position
			var in_leash: bool = _flat(tp - center).length() <= leash + MELEE_REACH
			if in_leash and _flat(tp - pos).length() > MELEE_REACH:
				want = tp
				radius = MELEE_REACH
		if want == Vector3.INF and _flat(pos - center).length() > leash:
			want = center
			radius = leash * 0.5
	if want == Vector3.INF or _flat(pos - want).length() <= radius:
		_stuck_left = 1.5
		_stuck_mark = pos
		return Vector3.ZERO
	return _nav_dir(want, delta)


## Navigation path direction toward `want` with the m1 pilot's stuck handling (jump + side step).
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
			_orbit_sign = -_orbit_sign
		_stuck_left = 1.5
		_stuck_mark = pos
	return dir


# --- Helpers -------------------------------------------------------------------------------------


func _args() -> Dictionary:
	var out: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var s: String = String(a).trim_prefix("--")
		var i: int = s.find("=")
		if i > 0:
			out[s.substr(0, i).replace("-", "_")] = s.substr(i + 1)
	return out


static func _list(text: String) -> Array[String]:
	var out: Array[String] = []
	for part in text.split(",", false):
		out.append(part.strip_edges())
	return out


static func _sum(rows: Array, index: int) -> float:
	var total: float = 0.0
	for r in rows:
		total += float((r as Array)[index])
	return snappedf(total, 0.01)


func _find_python() -> String:
	for candidate in PYTHONS:
		var out: Array = []
		if OS.execute(candidate, PackedStringArray(["-c", "print(1)"]), out, true) == 0:
			return candidate
	return ""


func _set_auto(auto: int) -> void:
	var changed: Dictionary = _table_original.duplicate(true)
	for field: Dictionary in changed["fields"]:
		if String(field["key"]) == "push.auto_credit":
			field["value"] = float(auto)
		elif _overrides.has(String(field["key"])):
			field["value"] = float(_overrides[String(field["key"])])
	_tuning.call(&"_accept", changed, "d36-probe", false)
	var now: int = int(_tuning.call(&"int_value", &"push.auto_credit"))
	_check(now == auto, "%s: push.auto_credit set to %d (%d)" % [cur.get("id", "?"), auto, now])


func _restore_tuning() -> void:
	if _tuning != null:
		_tuning.call(&"_accept", _table_original.duplicate(true), "", false)


func _finish_probe() -> void:
	sampling = false
	pilot_on = false
	_data["samples"] = _samples
	_data["skipped"] = _skipped
	_data["checks"] = _checks
	_data["failures"] = _failures
	print(
			"SQ_PROBE_RESULT checks=%d failures=%d samples=%d skipped=%d"
			% [_checks, _failures.size(), _samples.size(), _skipped.size()]
	)
	if not _out.is_empty():
		var file: FileAccess = FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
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
