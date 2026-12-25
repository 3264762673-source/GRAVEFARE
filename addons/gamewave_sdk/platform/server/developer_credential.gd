extends Node
## Reads a local developer's CLI credential for one configured platform URL.
## Configuration without a CLI path returns DEVELOPER_CREDENTIAL_CONFIGURATION_MISSING.

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const _REFRESH_MARGIN_SECONDS := 10.0

## Internal per-worker state isolating completion signals and cancellation.
class _WorkerState extends RefCounted:
	signal finished
	var thread := Thread.new()
	var generation := 0
	var cancelled := false
	var pid := -1
	var mutex := Mutex.new()
	var result: SdkDataResult
	var done := false

	func kill_process() -> void:
		var target_pid := -1
		mutex.lock()
		target_pid = pid
		pid = -1
		mutex.unlock()
		if target_pid > 0:
			OS.kill(target_pid)

	func cancel() -> void:
		mutex.lock()
		cancelled = true
		mutex.unlock()
		kill_process()

	func is_cancelled() -> bool:
		mutex.lock()
		var value := cancelled
		mutex.unlock()
		return value

	func set_pid(value: int) -> void:
		var should_kill := false
		mutex.lock()
		if cancelled and value > 0:
			should_kill = true
			pid = -1
		else:
			pid = value
		mutex.unlock()
		if should_kill:
			OS.kill(value)

	func clear_pid() -> void:
		mutex.lock()
		pid = -1
		mutex.unlock()

	func complete(value: SdkDataResult) -> void:
		if done:
			return
		done = true
		result = value
		finished.emit()

var _cli := ""
var _origin := ""
var _token := ""
var _expires := 0.0
var _worker: Thread
var _worker_state: _WorkerState
var _worker_result: SdkDataResult
var _retired_workers: Array[_WorkerState] = []
var _thread_states_mutex := Mutex.new()
var _thread_states: Dictionary[int, _WorkerState] = {}
var _generation := 0
signal credential_finished


func configure(origin: String, cli_path: String) -> SdkDataResult:
	reset()
	if cli_path.is_empty():
		return Result.failure("DEVELOPER_CREDENTIAL_CONFIGURATION_MISSING", "Configure platform_sdk/gamewave_cli_path or --gamewave-cli-path")
	if not cli_path.is_absolute_path() or not FileAccess.file_exists(cli_path):
		return Result.failure("INVALID_ARGUMENT", "Unified launch configuration must select an absolute CLI executable path")
	_cli = cli_path
	_origin = origin
	return Result.success()


func reset() -> void:
	_generation += 1
	_cli = ""
	_origin = ""
	invalidate()
	if _worker_state != null:
		var old_state := _worker_state
		_worker_state = null
		_worker = null
		old_state.cancel()
		_retired_workers.append(old_state)
		old_state.complete(Result.failure("CONNECTION_CANCELLED", "Credential configuration changed"))
	_reap_retired_workers(false)


func invalidate() -> void:
	_token = ""
	_expires = 0.0


func credential() -> SdkDataResult:
	_reap_retired_workers(false)
	var generation := _generation
	if _cli.is_empty():
		return Result.failure("UNAUTHENTICATED", "CLI credential source is unavailable")
	if _expires > Time.get_unix_time_from_system() + _REFRESH_MARGIN_SECONDS and not _token.is_empty():
		return Result.success({"token": _token})
	if _worker_state != null:
		var pending := _worker_state
		if not pending.done:
			await pending.finished
		if generation != _generation:
			return Result.failure("CONNECTION_CANCELLED", "Credential configuration changed")
		if pending.result == null:
			return Result.failure("CONNECTION_CANCELLED", "Credential request cancelled")
		return Result.success({"token": _token}) if pending.result.ok else pending.result.copy()
	if not is_inside_tree() or get_tree() == null:
		return Result.failure("CONNECTION_CANCELLED", "Credential owner is not in the scene tree")
	var state := _WorkerState.new()
	state.generation = generation
	if state.thread.start(_run_worker.bind(state, _cli, _origin)) != OK:
		return Result.failure("UNAUTHENTICATED", "Cannot start credential worker")
	_worker_state = state
	_worker = state.thread
	while state.thread.is_alive():
		if _worker_state != state:
			return Result.failure("CONNECTION_CANCELLED", "Credential configuration changed")
		var tree := get_tree() if is_inside_tree() else null
		if tree == null:
			state.cancel()
			if _worker_state == state:
				_worker_state = null
				_worker = null
				_retired_workers.append(state)
			var left_error := Result.failure("CONNECTION_CANCELLED", "Credential owner left the tree")
			state.complete(left_error)
			return left_error
		await tree.process_frame
	if _worker_state != state:
		return Result.failure("CONNECTION_CANCELLED", "Credential configuration changed")
	var raw_result: SdkDataResult = state.thread.wait_to_finish()
	_worker_state = null
	_worker = null
	if generation != _generation or state.is_cancelled():
		raw_result = Result.failure("CONNECTION_CANCELLED", "Credential configuration changed")
	_worker_result = raw_result
	if raw_result.ok:
		_token = raw_result.data.access_token
		_expires = raw_result.data.expires
	var result := Result.success({"token": _token}) if raw_result.ok else raw_result.copy()
	state.complete(raw_result)
	credential_finished.emit()
	return result


func _run_worker(state: _WorkerState, cli: String, origin: String) -> SdkDataResult:
	var tid := OS.get_thread_caller_id()
	_thread_states_mutex.lock()
	_thread_states[tid] = state
	_thread_states_mutex.unlock()
	var result := _read_cli(cli, origin)
	_thread_states_mutex.lock()
	_thread_states.erase(tid)
	_thread_states_mutex.unlock()
	return result


func _current_worker_state() -> _WorkerState:
	var tid := OS.get_thread_caller_id()
	_thread_states_mutex.lock()
	var state: _WorkerState = _thread_states.get(tid)
	_thread_states_mutex.unlock()
	return state


func _reap_retired_workers(wait_all: bool) -> void:
	var remaining: Array[_WorkerState] = []
	for state: _WorkerState in _retired_workers:
		if wait_all:
			state.cancel()
			if state.thread.is_started():
				state.thread.wait_to_finish()
		elif not state.thread.is_alive():
			if state.thread.is_started():
				state.thread.wait_to_finish()
		else:
			remaining.append(state)
	_retired_workers = remaining


static func _parse_rfc3339_unix(stamp: String) -> float:
	var regex := RegEx.create_from_string("^(\\d{4})-(\\d{2})-(\\d{2})[Tt ](\\d{2}):(\\d{2}):(\\d{2})(?:\\.(\\d{1,9}))?([Zz]|([+-])(\\d{2}):(\\d{2}))$")
	var m := regex.search(stamp)
	if m == null:
		return 0.0
	var year := int(m.get_string(1))
	var month := int(m.get_string(2))
	var day := int(m.get_string(3))
	var hour := int(m.get_string(4))
	var minute := int(m.get_string(5))
	var second := int(m.get_string(6))
	if month < 1 or month > 12 or hour > 23 or minute > 59 or second > 59:
		return 0.0
	var max_day := 31
	if month in [4, 6, 9, 11]:
		max_day = 30
	elif month == 2:
		var leap := (year % 4 == 0 and year % 100 != 0) or (year % 400 == 0)
		max_day = 29 if leap else 28
	if day < 1 or day > max_day:
		return 0.0
	var tz_token := m.get_string(8)
	var offset_seconds := 0
	if tz_token != "Z" and tz_token != "z":
		var tz_sign := m.get_string(9)
		var tz_hour := int(m.get_string(10))
		var tz_minute := int(m.get_string(11))
		if tz_hour > 23 or tz_minute > 59:
			return 0.0
		offset_seconds = tz_hour * 3600 + tz_minute * 60
		if tz_sign == "-":
			offset_seconds = -offset_seconds
	var unix := float(Time.get_unix_time_from_datetime_dict({
		"year": year, "month": month, "day": day,
		"hour": hour, "minute": minute, "second": second,
	})) - float(offset_seconds)
	var frac_str := m.get_string(7)
	if not frac_str.is_empty():
		unix += float("0." + frac_str)
	return unix


func _read_cli(cli: String, origin: String) -> SdkDataResult:
	var state := _current_worker_state()
	if state != null and state.is_cancelled():
		return Result.failure("CONNECTION_CANCELLED", "Credential request cancelled")
	var args := PackedStringArray(["auth", "credential", "--format", "json", "--server", origin])
	var process := OS.execute_with_pipe(cli, args, false)
	if process.is_empty(): return Result.failure("UNAUTHENTICATED", "Cannot start credential helper")
	if state != null:
		state.set_pid(process.pid)
	var output := PackedByteArray()
	var deadline := Time.get_ticks_msec() + 10000
	while true:
		if state != null and state.is_cancelled():
			state.kill_process()
			process.stdio.close()
			process.stderr.close()
			return Result.failure("CONNECTION_CANCELLED", "Credential request cancelled")
		output.append_array(process.stdio.get_buffer(16385 - output.size()))
		# Drain but never forward helper diagnostics into SDK logs or stdout.
		process.stderr.get_buffer(4096)
		if output.size() > 16384 or Time.get_ticks_msec() >= deadline:
			if state != null:
				state.kill_process()
			else:
				OS.kill(process.pid)
			process.stdio.close()
			process.stderr.close()
			return Result.failure("UNAUTHENTICATED", "Credential helper deadline or output limit exceeded")
		if not OS.is_process_running(process.pid): break
		OS.delay_msec(10)
	if state != null:
		state.clear_pid()
	var status := OS.get_process_exit_code(process.pid)
	output.append_array(process.stdio.get_buffer(16385 - output.size()))
	process.stdio.close()
	process.stderr.close()
	if status != 0 or output.is_empty() or output.size() > 16384: return Result.failure("UNAUTHENTICATED", "Run gamewave_cli auth login for the configured platform")
	var text := output.get_string_from_utf8()
	var parser := JSON.new()
	var parsed: Variant = parser.data if parser.parse(text) == OK else null
	if not parsed is Dictionary or parsed.get("source") != origin \
			or not parsed.get("access_token") is String or parsed.access_token.is_empty():
		return Result.failure("UNAUTHENTICATED", "CLI credential source does not match")
	if not parsed.get("expires_at") is String:
		return Result.failure("UNAUTHENTICATED", "CLI credential has no expiry")
	var expires := _parse_rfc3339_unix(parsed.expires_at)
	if expires <= Time.get_unix_time_from_system(): return Result.failure("UNAUTHENTICATED", "CLI credential has expired")
	return Result.success({"access_token": parsed.access_token, "expires": expires})

func _exit_tree() -> void:
	reset()
	_reap_retired_workers(true)
	credential_finished.emit()
