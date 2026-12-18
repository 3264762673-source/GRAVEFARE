class_name SquadEncounterTrace
extends Node
## Encounter trace recorder (D-36, node "EncounterTrace" under SquadRoot). Writes one UTF-8 JSONL
## line per settled event; format in docs/plan.md "D-36 接口与工作索引" (遭遇轨迹格式), checked by
## tools/check_squad_trace.py. Off by default (diagnostics stay off): it writes only when started
## with --squad-trace-dir=<absolute dir> or when `enabled` is true and `trace_dir` is set before an
## attempt starts. One file per session, trace_<unix>_<pid>.jsonl, shared by every SquadRoot of
## the session; each line is flushed immediately so a crash keeps what was written.
## Presentation-side listener: it only subscribes to SquadEvents / CombatEvents and reads state.
## Rules: an attempt begins with its `attempt` line at run_started; t_ms counts monotonic ms from
## that line. After run_end the attempt is closed: late events (coins still flying in, pickups
## cleared at the run's end) are not written, only the `restart` line of 「再来一次」.
## node{charge} is written the moment the charge reaches 100 % (teleporter_progress), which can be
## before the guardian falls; teleporter_charged (both nodes done) writes gate_open.

const DIR_ARG: String = "--squad-trace-dir="
## Optional build label written by a release step; "dev" when absent. Git is never run at runtime.
const BUILD_FILE: String = "res://build_id.txt"
## Radius (m) around the hit origin in which the nearest enemy is named as the damage source.
const SOURCE_RADIUS: float = 3.0

## Record even without the command-line argument (checks). Needs trace_dir.
@export var enabled: bool = false
## Absolute directory of the trace file.
@export var trace_dir: String = ""

## Session file shared by every recorder of this process ("" until the first line).
static var _session_path: String = ""

var lines_written: int = 0
var _file: FileAccess
var _run: String = ""
var _t0: int = 0
var _closed: bool = false
var _map_index: int = 0
var _map_elapsed0: float = 0.0
var _activated: bool = false
var _nodes: Dictionary = {}
var _gate: bool = false
var _tp: Node3D
var _build: String = ""
## Declared GameTuning field types (key -> "number" / "integer"), read once from gameplay.json.
var _tuning_types: Dictionary = {}


func _ready() -> void:
	var dir_arg: String = dir_from_args(OS.get_cmdline_user_args())
	if dir_arg == "":
		dir_arg = dir_from_args(OS.get_cmdline_args())
	if dir_arg != "":
		enabled = true
		trace_dir = dir_arg
	SquadEvents.run_started.connect(_on_run_started)
	SquadEvents.run_restarted.connect(_on_run_restarted)
	SquadEvents.map_started.connect(_on_map_started)
	SquadEvents.map_cleared.connect(_on_map_cleared)
	SquadEvents.run_failed.connect(_on_run_end.bind("failed"))
	SquadEvents.run_won.connect(_on_run_end.bind("won"))
	SquadEvents.coins_changed.connect(_on_coins_changed)
	SquadEvents.teleporter_activated.connect(_on_teleporter_activated)
	SquadEvents.teleporter_progress.connect(_on_teleporter_progress)
	SquadEvents.teleporter_charged.connect(_on_teleporter_charged)
	SquadEvents.boss_defeated.connect(_on_boss_defeated)
	SquadEvents.hero_damaged.connect(_on_hero_damaged)
	SquadEvents.hero_downed.connect(_on_hero_state.bind("downed"))
	SquadEvents.hero_revived.connect(
			func(hero: Node3D, _by: Node3D) -> void: _on_hero_state(hero, "revived")
	)
	SquadEvents.hero_died.connect(_on_hero_state.bind("died"))
	SquadEvents.pickup_spawned.connect(_on_pickup_spawned)
	SquadEvents.pickup_taken.connect(_on_pickup_taken)
	SquadEvents.pickup_expired.connect(_on_pickup_expired)
	SquadEvents.pace_changed.connect(_on_pace_changed)
	CombatEvents.enemy_killed.connect(_on_enemy_killed)


func _exit_tree() -> void:
	if _file != null:
		_file.close()
		_file = null


## The directory after --squad-trace-dir= in `args`, or "".
static func dir_from_args(args: PackedStringArray) -> String:
	for arg in args:
		if arg.begins_with(DIR_ARG):
			return arg.substr(DIR_ARG.length()).strip_edges()
	return ""


func is_recording() -> bool:
	return enabled and trace_dir != ""


## Absolute path of this session's trace file ("" before the first line).
func file_path() -> String:
	return _session_path


## Current attempt id ("" when no attempt is being recorded).
func current_run() -> String:
	return _run


# --- Writing -----------------------------------------------------------------------------------


func _write(event: String, fields: Dictionary = {}) -> void:
	if _run == "" or not _open():
		return
	var t_ms: int = 0 if event == "attempt" else maxi(Time.get_ticks_msec() - _t0, 0)
	var record: Dictionary = { "event": event, "run": _run, "t_ms": t_ms }
	record.merge(fields)
	_file.store_line(JSON.stringify(record))
	_file.flush()
	lines_written += 1


## Play events are dropped once the attempt is closed by run_end.
func _play(event: String, fields: Dictionary = {}) -> void:
	if not _closed:
		_write(event, fields)


func _open() -> bool:
	if _file != null:
		return true
	if not is_recording():
		return false
	if _session_path == "":
		DirAccess.make_dir_recursive_absolute(trace_dir)
		(
				_session_path
		) = trace_dir.path_join(
				"trace_%d_%d.jsonl" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
		)
	if FileAccess.file_exists(_session_path):
		_file = FileAccess.open(_session_path, FileAccess.READ_WRITE)
		if _file != null:
			_file.seek_end()
	else:
		_file = FileAccess.open(_session_path, FileAccess.WRITE)
	if _file == null:
		push_warning(
				"SquadEncounterTrace: cannot open %s (%s)"
				% [_session_path, error_string(FileAccess.get_open_error())]
		)
		enabled = false
		return false
	return true


# --- Attempts ----------------------------------------------------------------------------------


func _on_run_started(hero_ids: Array[StringName], difficulty: StringName) -> void:
	_run = ""
	if not is_recording():
		return
	var rs: SquadRunState = get_tree().get_first_node_in_group(&"run_state") as SquadRunState
	if rs == null or rs.run_id == &"":
		return
	_run = String(rs.run_id)
	_t0 = Time.get_ticks_msec()
	_closed = false
	_map_index = 0
	_reset_map()
	var squad: Array[String] = []
	for id in hero_ids:
		squad.append(String(id))
	var window: Vector2i = get_window().size if get_window() != null else Vector2i.ZERO
	_write(
			"attempt",
			{
				"build": _build_label(),
				"seed": rs.run_seed,
				"mode": {
					"push_enabled": _tuning(&"push.enabled", 0.0) != 0.0,
					"auto_credit": _tuning(&"push.auto_credit", 0.0) != 0.0,
					"pace_on": _tuning(&"pace.relax_seconds", 14.0) > 0.0,
				},
				"hero": squad[0] if not squad.is_empty() else "",
				"squad": squad,
				"difficulty": String(difficulty),
				"device": {
					"os": OS.get_name(),
					"model": OS.get_model_name(),
					"renderer": str(
							ProjectSettings.get_setting("rendering/renderer/rendering_method", "")
					),
					"gpu": RenderingServer.get_video_adapter_name(),
					"window": [window.x, window.y],
				},
				"t_origin_unix_ms": int(Time.get_unix_time_from_system() * 1000.0),
			}
	)


func _on_run_restarted(old_run_id: StringName) -> void:
	if _run != "" and _run == String(old_run_id):
		_write("restart")
	_run = ""


func _on_run_end(stats: Dictionary, result: String) -> void:
	if _closed:
		return
	_play(
			"run_end",
			{
				"result": result,
				"map_index": int(stats.get("map_index", _map_index)),
				"elapsed": snappedf(float(stats.get("elapsed", 0.0)), 0.01),
			}
	)
	_closed = true


# --- Maps and the two-node exit ----------------------------------------------------------------


func _reset_map() -> void:
	_activated = false
	_nodes = {}
	_gate = false
	_tp = null


func _on_map_started(index: int, map_id: StringName) -> void:
	_map_index = index
	_map_elapsed0 = _elapsed()
	_reset_map()
	_play("map_start", { "map_index": index, "map_id": String(map_id) })


func _on_map_cleared(index: int) -> void:
	_play(
			"map_finish",
			{ "map_index": index, "seconds": snappedf(maxf(_elapsed() - _map_elapsed0, 0.0), 0.01) }
	)


func _on_teleporter_activated(tp: Node3D) -> void:
	if _activated:
		return
	_activated = true
	_tp = tp
	_play("activate", { "node": "teleporter" })


func _on_teleporter_progress(ratio: float, _inside: bool) -> void:
	if ratio >= 1.0:
		_node_done("charge")


func _on_teleporter_charged(tp: Node3D) -> void:
	if not _activated or tp != _tp or _gate:
		return
	# Both nodes are done once the teleporter is ready; write any node whose own signal was missed
	# (no guardian scene, or a guardian removed without boss_defeated).
	_node_done("charge")
	_node_done("guardian")
	_gate = true
	_play("gate_open")


func _on_boss_defeated(boss: Node3D) -> void:
	if _activated and _tp != null and is_instance_valid(_tp) and boss == _tp.get(&"guardian"):
		_node_done("guardian")


func _node_done(node: String) -> void:
	if not _activated or _nodes.has(node):
		return
	_nodes[node] = true
	_play("node", { "node": node })


# --- Economy, pickups, pacing ------------------------------------------------------------------


func _on_coins_changed(total: int, delta: int) -> void:
	_play("coins", { "delta": delta, "balance": total })


func _on_pickup_spawned(
		pickup: Node3D,
		pickup_id: StringName,
		kind: StringName,
		value: float,
		position: Vector3
) -> void:
	var source: String = "drop"
	if pickup != null and is_instance_valid(pickup):
		if pickup.has_meta(&"source"):
			source = str(pickup.get_meta(&"source"))
		elif pickup.get(&"source") != null:
			source = str(pickup.get(&"source"))
	_play(
			"pickup_spawn",
			{
				"pickup_id": String(pickup_id),
				"kind": String(kind),
				"value": value,
				"pos": _pos(position),
				"source": source,
			}
	)


func _on_pickup_taken(
		pickup_id: StringName,
		kind: StringName,
		hero: Node3D,
		credited: float,
		mode: StringName
) -> void:
	var player: Node3D = _player()
	_play(
			"pickup_take",
			{
				"pickup_id": String(pickup_id),
				"kind": String(kind),
				"hero": _hero_id(hero),
				"bot": _is_bot(hero),
				"mode": String(mode),
				"credited": snappedf(credited, 0.01),
				"player_pos": _pos(player.global_position) if player != null else [],
			}
	)


func _on_pickup_expired(pickup_id: StringName, kind: StringName, position: Vector3) -> void:
	_play(
			"pickup_expire",
			{ "pickup_id": String(pickup_id), "kind": String(kind), "pos": _pos(position) }
	)


func _on_pace_changed(phase: StringName, intensity: float) -> void:
	var alive: int = 0
	for node in get_tree().get_nodes_in_group(&"enemy"):
		if not node.has_method(&"is_alive") or bool(node.call(&"is_alive")):
			alive += 1
	_play(
			"pace",
			{ "phase": String(phase), "intensity": snappedf(intensity, 0.001), "alive": alive }
	)


# --- Combat ------------------------------------------------------------------------------------


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	if (
			_run == ""
			or _closed
			or enemy == null
			or not is_instance_valid(enemy)
			or enemy.get(&"spawn_cost") == null
	):
		return
	var attacker: Node3D = info.attacker if info != null else null
	_play(
			"kill",
			{
				"enemy": _enemy_id(enemy),
				"size": str(enemy.get(&"size_class")),
				"pos": _pos(enemy.global_position),
				"melee": info != null and info.is_melee,
				"by": _hero_id(attacker),
			}
	)


func _on_hero_damaged(hero: Node3D, amount: float, from_position: Vector3) -> void:
	if _run == "" or _closed or amount <= 0.0 or _is_bot(hero) or hero == null:
		return
	_play(
			"player_damaged",
			{
				"amount": snappedf(amount, 0.01),
				"hp": snappedf(float(hero.get(&"health")), 0.01),
				"max_hp": snappedf(float(hero.call(&"max_health")), 0.01),
				"source": _source_near(from_position),
			}
	)


func _on_hero_state(hero: Node3D, event: String) -> void:
	_play(event, { "hero": _hero_id(hero), "bot": _is_bot(hero) })


# --- Helpers -----------------------------------------------------------------------------------


func _elapsed() -> float:
	var rs: SquadRunState = get_tree().get_first_node_in_group(&"run_state") as SquadRunState
	return rs.elapsed if rs != null else 0.0


func _player() -> Node3D:
	for node in get_tree().get_nodes_in_group(&"squad_hero"):
		if not bool(node.get(&"is_bot")):
			return node as Node3D
	return null


static func _hero_id(hero: Node3D) -> String:
	if hero == null or not is_instance_valid(hero) or hero.get(&"hero_id") == null:
		return ""
	return String(hero.get(&"hero_id"))


static func _is_bot(hero: Node3D) -> bool:
	return hero != null and is_instance_valid(hero) and bool(hero.get(&"is_bot"))


static func _enemy_id(enemy: Node3D) -> String:
	var def: Resource = enemy.get(&"def") as Resource
	if def != null and def.get(&"id") != null:
		return str(def.get(&"id"))
	return str(enemy.name)


func _source_near(at: Vector3) -> String:
	var best: Node3D = null
	var best_d: float = SOURCE_RADIUS * SOURCE_RADIUS
	for node in get_tree().get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		if e == null:
			continue
		var d: float = e.global_position.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = e
	return _enemy_id(best) if best != null else "unknown"


static func _pos(p: Vector3) -> Array[float]:
	return [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]


## Reads a declared tuning value with its declared type; `fallback` for undeclared keys (the
## generated GameTuning reports an error and returns 0 for those).
func _tuning(key: StringName, fallback: float) -> float:
	var tuning: Node = get_node_or_null(^"/root/GameTuning")
	if tuning == null or not tuning.has_method(&"number_value"):
		return fallback
	if _tuning_types.is_empty():
		var table: JSON = (
				load(
						"res://tuning/gameplay.json"
				) as JSON if ResourceLoader.exists("res://tuning/gameplay.json")
				else null
		)
		var fields: Variant = (
				(
						table.data as Dictionary
				).get("fields") if table != null and table.data is Dictionary
				else null
		)
		if fields is Array:
			for field: Variant in fields as Array:
				if field is Dictionary and (field as Dictionary).has("key"):
					(
							_tuning_types[StringName(str((field as Dictionary)["key"]))]
					) = str((field as Dictionary).get("type", "number"))
	match String(_tuning_types.get(key, "")):
		"integer":
			return float(int(tuning.call(&"int_value", key)))
		"number":
			return float(tuning.call(&"number_value", key))
	return fallback


func _build_label() -> String:
	if _build == "":
		_build = "dev"
		if FileAccess.file_exists(BUILD_FILE):
			var text: String = FileAccess.get_file_as_string(BUILD_FILE).strip_edges()
			if text != "":
				_build = text
	return _build
