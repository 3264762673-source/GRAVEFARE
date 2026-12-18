class_name MatchCloseCoordinator
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const Files := preload("res://addons/gamewave_sdk/platform/server/match_close_files.gd")
const Canonical := preload("res://addons/gamewave_sdk/platform/server/match_close_canonical.gd")
const CloseContext := preload("res://addons/gamewave_sdk/platform/contracts/server/match_close_context.gd")
const ReadyContext := preload("res://addons/gamewave_sdk/platform/contracts/server/gameplay_ready_context.gd")
const IDENTITY := ["binding", "assignment_version", "assignment_digest", "protocol_version"]
const COMMAND := ["operation_id", "request_digest", "source", "reason", "completion_kind", "requested_at", "deadline"]

var runtime: PlatformServerRuntime
var files := Files.new()
var directory: String = ""
var closing: bool = false
var completed: bool = false
var context: MatchCloseContext
var _handlers: Dictionary[String, Callable] = {}
var _outcomes: Dictionary[String, String] = {}
var _identity: Dictionary = {} # Wire projection only; no credential material.
var _command: Dictionary = {}
var _payload: Dictionary = {}
var _local_deadline_ms: int = 0
var _effective_stop_ms: int = 0
var _anchor_os_ms: int = 0
var _anchor_ticks_ms: int = 0
var _next_poll_ms: int = 0
var _callbacks_started: bool = false
var _persistence_started: bool = false
var _command_ready: bool = false
var _storage_summary: SdkDataResult
var _leaderboard_summary: SdkDataResult

func configure(owner_runtime: PlatformServerRuntime, game_context: Dictionary) -> bool:
	runtime = owner_runtime
	if game_context.get("match_drain_protocol_version") != "1.0.0" or game_context.get("runtime_kind") != "match" \
			or game_context.get("assignment_version") != 2 or ReadyContext.from_wire(game_context) == null: return false
	var settings: Variant = game_context.get("match_close")
	if not settings is Dictionary or settings.get("clock") != "same-pod-monotonic-ms" \
			or not settings.get("directory") is String or not settings.get("python_executable") is String: return false
	directory = settings.directory
	files.python_executable = settings.python_executable
	_anchor_os_ms = files.monotonic_ms()
	_anchor_ticks_ms = Time.get_ticks_msec()
	if _anchor_os_ms < 0: return false
	_identity = {"binding": game_context.runtime_binding, "assignment_version": 2,
		"assignment_digest": game_context.assignment_digest, "protocol_version": "1.0.0"}
	return true

func bind_handler(handler_id: String, handler: Callable) -> SdkDataResult:
	if closing or not handler.is_valid() or _handlers.has(handler_id) \
			or RegEx.create_from_string("^[A-Za-z0-9_.-]{1,64}$").search(handler_id) == null:
		return SdkDataResult.failure("INVALID_CLOSE_HANDLER", "Close handlers require unique IDs before closing")
	_handlers[handler_id] = handler
	return SdkDataResult.success()

func _now_ms() -> int:
	return _anchor_os_ms + Time.get_ticks_msec() - _anchor_ticks_ms

func _begin(reason: String, kind: String, deadline: int) -> void:
	if closing:
		_local_deadline_ms = mini(_local_deadline_ms, deadline)
		return
	# Freeze locally before writing IPC or waiting for MPS. Reentry is terminal.
	closing = true
	_local_deadline_ms = deadline
	_effective_stop_ms = deadline
	context = CloseContext.new()
	context.reason = reason
	context.completion_kind = kind
	context.tighten(Time.get_ticks_msec() + maxi(0, deadline - _now_ms() - 5000))
	runtime.freeze_match_admission()
	runtime.match_closing.emit(context)

func finish(result_payload: Dictionary, reason: String, kind: String = "result") -> SdkDataResult:
	if closing:
		return SdkDataResult.failure("MATCH_ALREADY_CLOSING", "finish_match cannot reenter a close callback")
	var source_started_ms := _now_ms()
	_payload = result_payload.duplicate(true)
	if kind == "result" and Canonical.digest(_payload).is_empty():
		return SdkDataResult.failure("INVALID_DRAIN_RESULT", "Result numbers must be safe integers")
	_begin(reason, kind, source_started_ms + 30000)
	var request := _identity.duplicate(true)
	request.merge({"request_id": "close_" + Crypto.new().generate_random_bytes(16).hex_encode(),
		"source": "game_finish", "reason": reason, "completion_kind": kind})
	request["request_digest"] = Canonical.digest(request)
	request["local_deadline_ms"] = _local_deadline_ms
	if not files.write(directory.path_join("match-close-request.json"), request):
		_cancel("MATCH_CLOSE_REQUEST_WRITE_FAILED")
		return SdkDataResult.failure("MATCH_CLOSE_REQUEST_WRITE_FAILED", "Close request was not committed")
	while not completed and not context.cancelled:
		await get_tree().process_frame
	return SdkDataResult.success() if completed else SdkDataResult.failure("MATCH_CLOSE_UNCONFIRMED", "Close could not be confirmed")

func _process(_delta: float) -> void:
	if directory.is_empty() or completed: return
	if Time.get_ticks_msec() >= _next_poll_ms:
		_next_poll_ms = Time.get_ticks_msec() + 250
		var path := directory.path_join("match-close-command.json")
		if FileAccess.file_exists(path):
			var read := files.read(path)
			if not read.get("ok", false) or not read.get("value") is Dictionary:
				_cancel("MATCH_CLOSE_COMMAND_INVALID")
				return
			_observe(read.value)
	if closing and not context.cancelled:
		if _now_ms() >= mini(_local_deadline_ms, _effective_stop_ms):
			_cancel("MATCH_CLOSE_DEADLINE")
			return
		if _command_ready and not _callbacks_started:
			_start_callbacks()
		if _callbacks_started and not _persistence_started:
			var pending := false
			for status: String in _outcomes.values():
				if status == "pending": pending = true
			if not pending or context.remaining_budget_ms() == 0:
				_persistence_started = true
				_complete()

func _observe(value: Dictionary) -> void:
	for key: String in IDENTITY:
		if not value.has(key) or value[key] != _identity[key]:
			_cancel("MATCH_CLOSE_BINDING_MISMATCH")
			return
	for field: String in ["local_deadline_ms", "effective_stop_ms", "callback_deadline_ms"]:
		if not (value.get(field) is int or value.get(field) is float) or value[field] <= 0:
			_cancel("MATCH_CLOSE_BUDGET_INVALID")
			return
	var deadline := int(value.local_deadline_ms)
	if not closing: _begin(str(value.get("reason", "platform_close")), "abort", deadline)
	_local_deadline_ms = mini(_local_deadline_ms, deadline)
	_effective_stop_ms = mini(_local_deadline_ms, int(value.effective_stop_ms))
	# Only acknowledged Host lease renewal can move its effective bound; the
	# immutable local/authority deadline still caps the entire operation.
	if not context.cancelled and not _persistence_started:
		context._deadline_ticks_ms = Time.get_ticks_msec() + maxi(0, mini(_local_deadline_ms - 5000, int(value.callback_deadline_ms)) - _now_ms())
	if not value.has("operation_id"): return # Local notice; authority still unknown.
	var command := _identity.duplicate(true)
	for key: String in COMMAND:
		if not value.has(key) or value[key] == null:
			_cancel("MATCH_CLOSE_COMMAND_INVALID")
			return
		command[key] = value[key]
	if Canonical.digest(command) != value.get("command_digest") or (_command_ready and _command != command):
		_cancel("MATCH_CLOSE_COMMAND_DIGEST_MISMATCH")
		return
	_command = command
	context.operation_id = command.operation_id
	context.reason = command.reason
	context.completion_kind = command.completion_kind
	_command_ready = true

func _start_callbacks() -> void:
	_callbacks_started = true
	# Populate all pending entries before any synchronous handler can reenter.
	for handler_id: String in _handlers: _outcomes[handler_id] = "pending"
	for handler_id: String in _handlers: _run_handler(handler_id, _handlers[handler_id])

func _run_handler(handler_id: String, handler: Callable) -> void:
	if context.remaining_budget_ms() == 0:
		_outcomes[handler_id] = "unknown"
		return
	var result: Variant = await handler.call(context)
	if context.cancelled or completed or _persistence_started: return
	_outcomes[handler_id] = "confirmed" if result is SdkDataResult and result.ok else \
		"unknown" if result is SdkDataResult and result.error.code == "OUTCOME_UNKNOWN" else "failed"

func _persistence_outcome(summary: SdkDataResult) -> Dictionary:
	var pending := 0
	var ids: Array[String] = []
	var status := "confirmed"
	if summary == null or not summary.ok: return {"status": "unknown", "pending_count": 0, "operation_ids": []}
	for category: String in ["confirmed", "failed", "unknown"]:
		var entries: Variant = summary.data.get(category, [])
		if not entries is Array: return {"status": "unknown", "pending_count": 0, "operation_ids": []}
		var count: Variant = summary.data.get(category + "_count", entries.size())
		if not count is int or count < entries.size() or (category != "confirmed" and count > 0 and entries.is_empty()):
			return {"status": "unknown", "pending_count": 0, "operation_ids": []}
		if category == "unknown": pending = count
		for entry: Variant in entries:
			if category != "confirmed": status = "unknown" if category == "unknown" else "failed"
			if entry is Dictionary and entry.get("operation_id") is String and not ids.has(entry.operation_id): ids.append(entry.operation_id)
	ids.sort()
	return {"status": status, "pending_count": pending, "operation_ids": ids}

func _complete() -> void:
	_close_service(runtime.storage, false)
	_close_service(runtime.leaderboards, true)
	while (_storage_summary == null or _leaderboard_summary == null) and context.remaining_budget_ms() > 0 and not context.cancelled:
		await get_tree().process_frame
	if context.cancelled or _now_ms() >= mini(_local_deadline_ms, _effective_stop_ms): return
	var handlers: Array[Dictionary] = []
	var keys: Array = _outcomes.keys()
	keys.sort()
	for handler_id: String in keys:
		handlers.append({"handler_id": handler_id, "status": "unknown" if _outcomes[handler_id] == "pending" else _outcomes[handler_id]})
	var completion := _identity.duplicate(true)
	var result_digest := Canonical.digest(_payload) if context.completion_kind == "result" else ""
	completion.merge({"operation_id": context.operation_id, "command_digest": Canonical.digest(_command),
		"completion_kind": context.completion_kind, "handlers": handlers,
		"persistence": {"storage": _persistence_outcome(_storage_summary), "leaderboard": _persistence_outcome(_leaderboard_summary)}, "result_digest": result_digest})
	completion["completion_digest"] = Canonical.digest(completion)
	if context.completion_kind == "result":
		var game_context := runtime._read_game_context().data
		var result := {"schema_version": 1, "management_mode": "host-managed",
			"game_session_id": runtime.context.game_session_id, "runtime_id": runtime.context.runtime_id,
			"runtime_epoch": int(runtime.context.runtime_epoch), "assignment_digest": runtime.context.assignment_digest,
			"roster_digest": game_context.roster_digest, "result_id": "result_" + context.operation_id,
			"end_reason": context.reason, "result_payload": _payload, "operation_id": context.operation_id, "result_digest": result_digest}
		if not files.write(str(runtime.context.result_file), result, 1048576):
			_cancel("MATCH_CLOSE_RESULT_WRITE_FAILED")
			return
	if not files.write(directory.path_join("match-close-complete.json"), completion):
		_cancel("MATCH_CLOSE_COMPLETE_WRITE_FAILED")
		return
	completed = true
	context.cancelled = true # Late coroutines cannot report or write new state.
	runtime.finished = true
	runtime.retire_transport()
	var peer := runtime.multiplayer.multiplayer_peer
	if peer != null: peer.close()
	runtime.get_tree().quit(0)

func _close_service(service: Node, leaderboard: bool) -> void:
	var summary: SdkDataResult = await service.close(context.remaining_budget_ms())
	if completed or context.cancelled: return
	if leaderboard: _leaderboard_summary = summary
	else: _storage_summary = summary

func _cancel(reason: String) -> void:
	if context == null: _begin(reason, "abort", _now_ms())
	context.cancelled = true
	runtime.freeze_match_admission()
	SdkLog.error("server", reason)
	runtime.get_tree().quit(1)
