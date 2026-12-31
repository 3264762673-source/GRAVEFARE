## Content readiness for one loading attempt, separate from GameSession admission.
## Client side; add it as a Node and call [method begin] with the gates the game
## must satisfy (visual, physics, session, ...). The game sets each gate with
## [method set_gate]; the node becomes playable when every gate is ready. No
## identity, transport or HTTP work is started.
class_name GameWaveStartup
extends Node

## Emitted when [method is_playable] changes: all gates became ready, or the attempt
## failed, restarted or left the tree.
signal playable_changed(playable: bool)
## Emitted after a stage is recorded for the current attempt, with a detached copy.
signal stage_recorded(stage: StageRecord)
## Emitted when a single main-thread frame between [method begin] and becoming playable
## meets or exceeds [member stall_warning_ms], naming the gates still pending.
signal frame_stalled(elapsed_ms: float, threshold_ms: float, pending_gates: Array[StringName])

## One recorded stage of an attempt: [code]generation[/code] (attempt token),
## [code]phase[/code], [code]elapsed_ms[/code] reported for the stage,
## [code]at_ms[/code] since [method begin], and [code]code[/code] for a failure.
class StageRecord extends RefCounted:
	## Attempt token.
	var generation: int
	## Stage name.
	var phase: StringName
	## Duration reported for the stage, in milliseconds.
	var elapsed_ms: float
	## Milliseconds since [method begin].
	var at_ms: float
	## Failure code, or empty.
	var code: String
	## Returns the fields as a plain Dictionary.
	func to_dict() -> Dictionary:
		return {"generation": generation, "phase": str(phase), "elapsed_ms": elapsed_ms, "at_ms": at_ms, "code": code}

## Most stage records kept per attempt; older ones are dropped first.
const MAX_RECORDS := 64
## Default single-frame stall warning threshold in milliseconds before the attempt is playable.
const DEFAULT_STALL_WARNING_MS := 1000.0
## Maximum frame stall warnings logged per attempt to keep diagnostics bounded.
const MAX_STALL_WARNINGS := 16
## Print each stage record as a [code]GAMEWAVE_STARTUP[/code] JSON line.
var log_enabled := false
## Single-frame duration threshold in milliseconds above which [signal frame_stalled]
## fires and a warning is logged while waiting for gates to become playable. Set to 0.0 or less to disable.
var stall_warning_ms := DEFAULT_STALL_WARNING_MS
## Number of main-thread frames during the current attempt that met or exceeded [member stall_warning_ms].
var stall_warnings := 0
## Longest single-frame stall duration in milliseconds observed before becoming playable in the current attempt.
var max_frame_stall_ms := 0.0
## Current attempt token; incremented by [method begin] and when the node leaves the tree.
var generation := 0
## Code passed to [method fail] for the current attempt, empty otherwise.
var failure_code := ""
var _began := 0
var _last_frame_us := 0
var _gates: Dictionary[StringName, bool] = {}
var _records: Array[StageRecord] = []
var _playable := false
var _reported := false
var _active := false
var _load_failure: Callable

# Only the client runtime knows whether this launch is eligible for load outcomes.
static func _watch_content(node: Node, pack_id := "") -> Callable:
	if not node.is_inside_tree(): return Callable()
	var runtime := node.get_tree().root.get_node_or_null("Platform")
	if runtime == null or not runtime.has_method("_watch_content_load"): return Callable()
	return runtime._watch_content_load(node.get_instance_id(), pack_id)

func _enter_tree() -> void:
	if _active and not _playable:
		_load_failure = _watch_content(self)
		_last_frame_us = Time.get_ticks_usec()
	set_process(_active and not _playable)

func _ready() -> void:
	set_process(_active and not _playable)

## Starts a new attempt with the given gates, all not ready, and clears the records.
## Returns the attempt token, or -1 for an empty/duplicate gate declaration.
func begin(required_gates: Array[StringName]) -> int:
	if required_gates.is_empty(): return -1
	var gates: Dictionary[StringName, bool] = {}
	for gate: StringName in required_gates:
		if gate.is_empty() or gates.has(gate): return -1
		gates[gate] = false
	generation += 1
	_gates = gates
	_records.clear()
	_began = Time.get_ticks_usec()
	_last_frame_us = _began if is_inside_tree() else 0
	stall_warnings = 0
	max_frame_stall_ms = 0.0
	failure_code = ""
	_reported = false
	_active = true
	_load_failure = _watch_content(self)
	_set_playable(false)
	set_process(_active and not _playable and is_inside_tree())
	return generation

## Marks [param gate] ready or not ready for [param attempt]. Records the gate when it
## becomes ready, and a [code]playable[/code] stage the first time all gates are ready.
## Returns [constant ERR_UNAVAILABLE] for a stale or failed attempt or when the node is
## outside the tree, [constant ERR_INVALID_PARAMETER] for an undeclared gate.
func set_gate(gate: StringName, ready: bool, attempt: int) -> Error:
	if not _current(attempt): return ERR_UNAVAILABLE
	if not _gates.has(gate): return ERR_INVALID_PARAMETER
	if _gates[gate] == ready: return OK
	_gates[gate] = ready
	var all_ready := true
	for value: bool in _gates.values(): all_ready = all_ready and value
	_set_playable(all_ready)
	if not _current(attempt): return OK
	if ready: record_stage(gate, float(Time.get_ticks_usec() - _began) / 1000.0, attempt)
	if all_ready and _current(attempt) and not _reported:
		_reported = true
		record_stage(&"playable", float(Time.get_ticks_usec() - _began) / 1000.0, attempt)
	return OK

## Ends [param attempt] as failed with a non-empty [param code]: it stops being
## playable and a [code]failed[/code] stage is recorded. Returns
## [constant ERR_UNAVAILABLE] for a stale attempt, [constant ERR_INVALID_PARAMETER] for
## an empty code. Use a stable error identifier without user data. Before the first
## playable frame this can provide the final load failure reason. Starting another
## attempt on this node clears the previous reason.
func fail(code: String, attempt: int) -> Error:
	if not _current(attempt): return ERR_UNAVAILABLE
	if code.is_empty(): return ERR_INVALID_PARAMETER
	failure_code = code
	_active = false
	if _load_failure.is_valid(): _load_failure.call(code, false)
	_last_frame_us = 0
	set_process(false)
	_set_playable(false)
	_append(&"failed", 0.0, code, attempt)
	return OK

## Whether the current attempt is active and all its gates are ready.
func is_playable() -> bool:
	return _active and _playable

## Records a game-defined stage with its duration for [param attempt]. Returns
## [constant ERR_UNAVAILABLE] for a stale attempt and [constant ERR_INVALID_PARAMETER]
## for an empty phase or a negative or non-finite duration.
func record_stage(phase: StringName, elapsed_ms: float, attempt: int) -> Error:
	if not _current(attempt): return ERR_UNAVAILABLE
	if phase.is_empty() or not is_finite(elapsed_ms) or elapsed_ms < 0: return ERR_INVALID_PARAMETER
	_append(phase, elapsed_ms, "", attempt)
	return OK

## Detached records: callers cannot mutate the bounded internal history.
func records() -> Array[StageRecord]:
	var result: Array[StageRecord] = []
	for source: StageRecord in _records:
		var copy := StageRecord.new()
		copy.generation = source.generation; copy.phase = source.phase
		copy.elapsed_ms = source.elapsed_ms; copy.at_ms = source.at_ms; copy.code = source.code
		result.append(copy)
	return result

func _current(attempt: int) -> bool:
	return _active and is_inside_tree() and attempt == generation

func _set_playable(value: bool) -> void:
	if _playable == value: return
	_playable = value
	if _playable:
		_last_frame_us = 0
		set_process(false)
	elif _active and is_inside_tree():
		_last_frame_us = Time.get_ticks_usec()
		set_process(true)
	playable_changed.emit(value)

func _process(_delta: float) -> void:
	if not _active or _playable or not is_inside_tree():
		set_process(false)
		return
	var now_us := Time.get_ticks_usec()
	if _last_frame_us <= 0:
		_last_frame_us = now_us
		return
	var elapsed_ms := float(maxi(0, now_us - _last_frame_us)) / 1000.0
	_last_frame_us = now_us
	if stall_warning_ms > 0.0 and is_finite(stall_warning_ms) and elapsed_ms >= stall_warning_ms and stall_warnings < MAX_STALL_WARNINGS:
		stall_warnings += 1
		max_frame_stall_ms = maxf(max_frame_stall_ms, elapsed_ms)
		var pending: Array[StringName] = []
		var pending_names: PackedStringArray = []
		for gate: StringName in _gates:
			if not _gates[gate]:
				pending.append(gate)
				pending_names.append(str(gate))
		push_warning("GameWaveStartup: main-thread frame stalled for %.1f ms before playable (threshold %.1f ms, pending_gates=[%s])" % [elapsed_ms, stall_warning_ms, ", ".join(pending_names)])
		frame_stalled.emit(elapsed_ms, stall_warning_ms, pending)

func _append(phase: StringName, elapsed: float, code: String, attempt: int) -> void:
	if attempt != generation: return
	var record := StageRecord.new()
	record.generation = attempt; record.phase = phase; record.elapsed_ms = elapsed
	record.at_ms = float(Time.get_ticks_usec() - _began) / 1000.0; record.code = code
	if _records.size() == MAX_RECORDS: _records.pop_front()
	_records.append(record)
	if log_enabled: print("GAMEWAVE_STARTUP ", JSON.stringify(record.to_dict()))
	stage_recorded.emit(records().back())

func _exit_tree() -> void:
	_active = false
	_last_frame_us = 0
	set_process(false)
	generation += 1
	_set_playable(false)
