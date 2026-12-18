extends Node
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
signal drain_requested(command: DrainCommand)
signal authority_lost(result: SdkDataResult)
signal transfers_observed(snapshots: Array[WorldTransferSnapshot])
signal transfer_progress_observed(snapshots: Array[WorldTransferSnapshot], requested: Array[String], started_ms: int)
signal transfer_progress_unavailable(started_ms: int)
signal room_run_progress_observed(assignments: Array[RoomRunAssignment], requested: Array[String], started_ms: int)
signal room_run_progress_unavailable(started_ms: int)
signal match_assignments_observed(assignments: Array[GlobalMatchAssignment])
var poll_seconds := 1.0
var _request: Callable
var _binding: RuntimeBinding
var _command: DrainCommand
var _generation := 0
var _enabled := false
var _polling := false
var _acking := false
var _acknowledged := false
var _elapsed := 0.0
var _transfer_task_scope := ""
var _checkpoint_protocol := 0
var _release_updates := false
var _matchmaking := false
var _last_rejection := ""
var _transfer_progress_ids: Callable
var _room_run_progress_ids: Callable
var _transfer_progress_pending: Callable
var _room_run_progress_pending: Callable
var _transfer_progress_supported := false
var _room_run_progress_supported := false

func enable_release_updates() -> void:
	_release_updates = true
	_elapsed = poll_seconds

func enable_transfer(task_scope: String, checkpoint_protocol := 0) -> bool:
	if task_scope not in ["UNKNOWN", "RUNTIME_LOCAL", "EXTERNAL"] or checkpoint_protocol not in [0, 3] \
			or (not _transfer_task_scope.is_empty() and (_transfer_task_scope != task_scope or _checkpoint_protocol != checkpoint_protocol)): return false
	_transfer_task_scope = task_scope
	_checkpoint_protocol = checkpoint_protocol
	_elapsed = poll_seconds
	return true

func enable_matchmaking() -> void:
	_matchmaking = true
	_elapsed = poll_seconds

func set_transfer_progress_ids(reader: Callable, pending := Callable()) -> void:
	_transfer_progress_ids = reader
	_transfer_progress_pending = pending

func set_room_run_progress_ids(reader: Callable, pending := Callable()) -> void:
	_room_run_progress_ids = reader
	_room_run_progress_pending = pending

func configure(request: Callable, binding: RuntimeBinding) -> void:
	# This is the only generation transition. Retire both request gates here;
	# late responses must not release a replacement context's pending work.
	_generation += 1
	_request = request
	_binding = binding.copy() if binding != null else null
	_command = null
	_enabled = request.is_valid() and _binding != null and _binding.game_session_id.begins_with("world:")
	_polling = false
	_acking = false
	_acknowledged = false
	_elapsed = 0.0
	_transfer_task_scope = ""
	_checkpoint_protocol = 0
	_release_updates = false
	_matchmaking = false
	_last_rejection = ""
	_transfer_progress_ids = Callable()
	_room_run_progress_ids = Callable()
	_transfer_progress_pending = Callable()
	_room_run_progress_pending = Callable()
	_transfer_progress_supported = false
	_room_run_progress_supported = false

func _owns_drain(command: DrainCommand) -> bool:
	return _enabled and _command != null and command.operation_id == _command.operation_id and command.belongs_to(_binding)

func current_command() -> DrainCommand:
	return _command.copy() if _command != null else null

func _process(delta: float) -> void:
	_elapsed += delta
	if _enabled and not _polling and _elapsed >= _poll_interval():
		_elapsed = 0.0
		poll.call_deferred()

func _poll_interval() -> float:
	if _transfer_progress_supported and _transfer_progress_pending.is_valid() and _transfer_progress_pending.call() \
			or _room_run_progress_supported and _room_run_progress_pending.is_valid() and _room_run_progress_pending.call():
		return minf(poll_seconds, 0.5)
	return poll_seconds

# A signaling rejection can precede the regular control poll. Join one observation
# for this binding; a missing command or timeout grants no drain authority.
func _observe_listener_rejection(deadline_ms: int) -> void:
	if not _enabled or _command != null or not is_inside_tree() or Time.get_ticks_msec() >= deadline_ms:
		return
	var generation := _generation
	if not _polling: poll(deadline_ms)
	while generation == _generation and _polling and _command == null and Time.get_ticks_msec() < deadline_ms and is_inside_tree():
		await get_tree().process_frame

## Reads control updates. A replaced runtime returns WORLD_CONTROL_CONTEXT_CHANGED.
## A supplemental poll past its renewal deadline returns WORLD_CONTROL_OBSERVATION_EXPIRED.
func poll(observation_deadline_ms := 0) -> SdkDataResult:
	if not _enabled: return _error("WORLD_CONTROL_UNAVAILABLE")
	if _polling: return _error("WORLD_CONTROL_IN_PROGRESS")
	var generation := _generation
	_polling = true
	var payload := _binding.to_wire()
	var capabilities: Array[String] = []
	if _release_updates:
		capabilities.append("world_release_update_v1")
		capabilities.append("world_final_save_v1")
		if not str(ProjectSettings.get_setting("gamewave/storage_namespace", "")).is_empty():
			capabilities.append("world_player_upgrade_v1")
	if _matchmaking:
		capabilities.append("global_matchmaking_v1")
	var observed_ids: Array[String] = []
	if not _transfer_task_scope.is_empty():
		capabilities.append("world_transfer_v1")
		payload["world_transfer_task_scope"] = _transfer_task_scope
		if _checkpoint_protocol != 0: payload["checkpoint_protocol"] = _checkpoint_protocol
		if _transfer_progress_ids.is_valid():
			capabilities.append("world_transfer_progress_v1")
			observed_ids = _transfer_progress_ids.call()
			if not observed_ids.is_empty(): payload["observe_transfer_ids"] = observed_ids
	var observed_rooms: Array[String] = []
	if _room_run_progress_ids.is_valid():
		capabilities.append("room_run_progress_v1")
		observed_rooms = _room_run_progress_ids.call()
		if not observed_rooms.is_empty(): payload["observe_room_run_shard_ids"] = observed_rooms
	if not capabilities.is_empty(): payload["capabilities"] = capabilities
	if generation != _generation: return _error("WORLD_CONTROL_CONTEXT_CHANGED")
	var started_ms := Time.get_ticks_msec()
	var result: SdkDataResult
	if observation_deadline_ms > 0:
		var remaining := observation_deadline_ms - started_ms
		if remaining <= 0:
			_polling = false
			return _error("WORLD_CONTROL_OBSERVATION_EXPIRED")
		result = await _request.call("world-control", payload, float(remaining) / 1000.0)
	else:
		result = await _request.call("world-control", payload)
	# configure() already retired this gate; a new request may now own it.
	if generation != _generation: return _error("WORLD_CONTROL_CONTEXT_CHANGED")
	_polling = false
	if not result.ok:
		_notify_progress_unavailable(started_ms, generation)
		if generation != _generation: return _error("WORLD_CONTROL_CONTEXT_CHANGED")
		_check_authority(result)
		return result
	if observation_deadline_ms > 0 and Time.get_ticks_msec() >= observation_deadline_ms:
		_notify_progress_unavailable(started_ms, generation)
		return _error("WORLD_CONTROL_OBSERVATION_EXPIRED")
	var data: Variant = result.data
	if not data is Dictionary or not data.has("command"):
		return _invalid_progress_response("WORLD_CONTROL_RESPONSE_INVALID", started_ms, generation)
	if data.has("world_transfers"):
		if not data.world_transfers is Array:
			return _invalid_progress_response("WORLD_CONTROL_RESPONSE_INVALID", started_ms, generation)
		var snapshots: Array[WorldTransferSnapshot] = []
		for raw: Variant in data.world_transfers:
			var snapshot := WorldTransferSnapshot.from_wire(raw)
			if snapshot == null:
				return _invalid_progress_response("WORLD_CONTROL_RESPONSE_INVALID", started_ms, generation)
			snapshots.append(snapshot)
		transfers_observed.emit(snapshots)
	if data.has("match_assignments"):
		if not data.match_assignments is Array:
			return _invalid_progress_response("WORLD_CONTROL_RESPONSE_INVALID", started_ms, generation)
		var assignments: Array[GlobalMatchAssignment] = []
		for raw: Variant in data.match_assignments:
			var assignment := GlobalMatchAssignment.from_wire(raw)
			if assignment == null:
				return _invalid_progress_response("WORLD_CONTROL_RESPONSE_INVALID", started_ms, generation)
			assignments.append(assignment)
		match_assignments_observed.emit(assignments)
	var command: DrainCommand
	if data.command != null:
		command = DrainCommand.from_wire(data.command)
		if command == null or not command.belongs_to(_binding):
			return _invalid_progress_response("WORLD_CONTROL_COMMAND_INVALID", started_ms, generation)
		if _command != null and _command.to_wire() != command.to_wire():
			return _invalid_progress_response("WORLD_CONTROL_COMMAND_CONFLICT", started_ms, generation)
	if _transfer_progress_ids.is_valid() and generation == _generation:
		var supported := _publish_transfer_progress(data.get("transfer_progress"), observed_ids, started_ms)
		if generation == _generation:
			_transfer_progress_supported = supported
			if not supported: transfer_progress_unavailable.emit(started_ms)
	if _room_run_progress_ids.is_valid() and generation == _generation:
		var supported := _publish_room_run_progress(data.get("room_run_progress"), observed_rooms, started_ms)
		if generation == _generation:
			_room_run_progress_supported = supported
			if not supported: room_run_progress_unavailable.emit(started_ms)
	if generation != _generation: return _error("WORLD_CONTROL_CONTEXT_CHANGED")
	if command == null: return result
	if _command != null:
		_last_rejection = ""
		return result
	if observation_deadline_ms > 0 and Time.get_ticks_msec() >= observation_deadline_ms:
		return _error("WORLD_CONTROL_OBSERVATION_EXPIRED")
	_command = command
	_last_rejection = ""
	SdkLog.event(SdkLog.Level.INFO, "world", {"stage": "control_accepted", "runtime_id": command.runtime_id,
		"runtime_epoch": command.runtime_epoch, "operation_id": command.operation_id, "deadline": command.deadline}, "WORLD_DRAIN_DIAGNOSTIC ")
	drain_requested.emit(command.copy())
	return result

func _notify_progress_unavailable(started_ms: int, generation: int) -> void:
	if generation == _generation and _transfer_progress_ids.is_valid(): transfer_progress_unavailable.emit(started_ms)
	if generation == _generation and _room_run_progress_ids.is_valid(): room_run_progress_unavailable.emit(started_ms)

func _invalid_progress_response(code: String, started_ms: int, generation: int) -> SdkDataResult:
	_notify_progress_unavailable(started_ms, generation)
	return _error(code)

func _publish_transfer_progress(raw_progress: Variant, observed_ids: Array[String], started_ms: int) -> bool:
	# An optional projection may fail independently of drain and matchmaking.
	if not raw_progress is Array or raw_progress.size() > observed_ids.size(): return false
	var snapshots: Array[WorldTransferSnapshot] = []
	for raw: Variant in raw_progress:
		var snapshot := WorldTransferSnapshot.from_wire(raw)
		if snapshot == null or not observed_ids.has(snapshot.transfer_id): return false
		snapshots.append(snapshot)
	transfer_progress_observed.emit(snapshots, observed_ids, started_ms)
	return true

func _publish_room_run_progress(raw_progress: Variant, observed_ids: Array[String], started_ms: int) -> bool:
	if not raw_progress is Array or raw_progress.size() > observed_ids.size(): return false
	var assignments: Array[RoomRunAssignment] = []
	for raw: Variant in raw_progress:
		var assignment := RoomRunAssignment.decode(raw)
		if assignment == null or assignment.purpose != "ROOM_RUN" or not observed_ids.has(assignment.world_shard_id): return false
		assignments.append(assignment)
	room_run_progress_observed.emit(assignments, observed_ids, started_ms)
	return true

func final_save_acknowledged(operation_id: String) -> bool:
	return _acknowledged and _command != null and _command.report_final_save and _command.operation_id == operation_id

func acknowledge(operation_id: String, final_save: Dictionary = {}) -> SdkDataResult:
	if not _enabled or _command == null or _command.operation_id != operation_id: return _error("WORLD_DRAIN_COMMAND_REQUIRED")
	if _command.report_final_save != (not final_save.is_empty()): return _error("WORLD_FINAL_SAVE_REQUIRED")
	if _acknowledged: return SdkDataResult.from_wire({"ok":true,"data":{"acknowledged":true,"drain_operation_id":operation_id}})
	if _acking: return _error("WORLD_DRAIN_ACK_IN_PROGRESS")
	var generation := _generation
	var payload := _binding.to_wire()
	payload["drain_operation_id"] = operation_id
	var path := "world-drain-ack"
	if _command.report_final_save:
		path = "world-drain-final-save-ack"
		payload["final_save"] = final_save.duplicate(true)
	_acking = true
	var result: SdkDataResult = await _request.call(path, payload)
	# Only the current request may release the ACK gate or commit its result.
	if generation != _generation: return _error("WORLD_CONTROL_CONTEXT_CHANGED")
	_acking = false
	if not result.ok:
		_check_authority(result)
		return result
	var data: Variant = result.data
	if not data is Dictionary or data.get("acknowledged") != true or str(data.get("drain_operation_id", "")) != operation_id:
		return _error("WORLD_DRAIN_ACK_INVALID")
	if _command.report_final_save and data.get("final_save") != final_save:
		return _error("WORLD_DRAIN_ACK_INVALID")
	_acknowledged = true
	return result

func _check_authority(result: SdkDataResult, reject_access_denied := true) -> void:
	var error: SdkError = result.error
	var status := error.http_status if error != null else 0
	var invalid_assignment := status == 401 and error.reason == "RUNTIME_AUTH_INVALID"
	if invalid_assignment or (reject_access_denied and status in [401,403]) or (status == 409 and error.reason in ["FENCED", "RUNTIME_FENCED"]):
		_enabled = false
		authority_lost.emit(result.copy())

func _error(code: String) -> SdkDataResult:
	if code in ["WORLD_CONTROL_RESPONSE_INVALID", "WORLD_CONTROL_COMMAND_INVALID", "WORLD_CONTROL_COMMAND_CONFLICT"] and code != _last_rejection:
		_last_rejection = code
		SdkLog.event(SdkLog.Level.WARN, "world", {"stage": "control_rejected", "code": code,
			"runtime_id": _binding.runtime_id if _binding != null else "",
			"runtime_epoch": _binding.runtime_epoch if _binding != null else 0}, "WORLD_DRAIN_DIAGNOSTIC ")
	return SdkDataResult.from_wire({"ok":false,"error":{"code":code}})
