class_name PlatformWorldTransfer
extends Node

## Runtime-owned, bounded operations. The game-facing assembly supplies one
## retirement callback; this owner handles MPS status, receipt recovery and RPC.
signal changed(snapshot: WorldTransferSnapshot)

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
const MAX_CONTROL_TRANSFERS := 16
const CONTROL_FRESH_MS := 2000

class Operation extends RefCounted:
	var request_id: String
	var peer_id: int
	var visit_id: String
	var binding: RuntimeBinding
	var payload: Dictionary
	var snapshot: WorldTransferSnapshot
	var local_deadline: int
	var recovery_deadline: int
	var phase_deadline: int
	var prepare: Callable
	var completion: Callable
	var evidence: Dictionary
	var retired := false
	var evidence_committed := false
	var polling := false
	var done := false
	var observation_started_ms := 0
	var control_sample_ms := -1

class Arrival extends RefCounted:
	var peer_id: int
	var visit_id: String
	var entry: WorldEntryContext
	var payload: Dictionary
	var deadline: int
	var prepared := false
	var scene_ready := false
	var busy := false
	var confirmed := false
	var diagnostic: RefCounted
	var submitted := false

var _arrivals: Dictionary[int, Arrival] = {}

var _runtime: PlatformServerRuntime
var _binding: RuntimeBinding
var _channel: WorldTransferChannel
var _operations: Dictionary[String, Operation] = {}
var _peers: Dictionary[int, Operation] = {}
var _enabled := false
var _poll_at := 0
var _generation := 0
var _control_sample_ms := -1
var _control_sample_available := false
var _quiescence_query: Callable
var _cleanup_busy: Dictionary[String, bool] = {}
var _cleanup_payloads: Dictionary[String, Dictionary] = {}
var _retirement_callback: Callable
var _cleanup_retired: Dictionary[String, bool] = {}

func set_retirement_callback(callback: Callable) -> void:
	_retirement_callback = callback

func set_quiescence_query(query: Callable) -> void:
	_quiescence_query = query

## Internal callback supplying bounded progress IDs to the runtime control request.
func progress_ids() -> Array[String]:
	var ids: Array[String] = []
	if not _enabled: return ids
	for transfer_id: String in _operations:
		ids.append(transfer_id)
		if ids.size() == MAX_CONTROL_TRANSFERS: break
	return ids

## Internal callback keeping active transfers on their existing observation interval.
func has_pending_progress() -> bool:
	return _enabled and not _operations.is_empty()

## Internal observer of a verified control response for the captured generation.
func observe_progress(snapshots: Array[WorldTransferSnapshot], requested: Array[String], started_ms: int, generation: int) -> void:
	if generation != _generation or not _enabled or started_ms < _control_sample_ms: return
	_control_sample_ms = started_ms
	_control_sample_available = true
	var received: Dictionary[String, WorldTransferSnapshot] = {}
	for snapshot: WorldTransferSnapshot in snapshots:
		received[snapshot.transfer_id] = snapshot
	for transfer_id: String in requested:
		var operation: Operation = _operations.get(transfer_id)
		if operation == null or not _current(operation, generation) or started_ms < operation.observation_started_ms: continue
		var snapshot: WorldTransferSnapshot = received.get(transfer_id)
		if not _matches(operation, snapshot) or snapshot.source.visit_id != operation.visit_id \
				or snapshot.revision < operation.snapshot.revision \
				or (snapshot.state in WorldTransferSnapshot.TERMINAL and snapshot.receipt == null):
			# An omitted ID carries no authority. Keep the independent recovery read.
			operation.control_sample_ms = -1
			continue
		operation.control_sample_ms = started_ms
		if snapshot.revision > operation.snapshot.revision and _apply_snapshot(operation, snapshot, started_ms):
			_advance(operation, generation)

## Internal observer of unavailable progress. An existing status request retains its ownership.
func invalidate_progress(started_ms: int, generation: int) -> void:
	if generation != _generation or not _enabled or started_ms < _control_sample_ms: return
	_control_sample_ms = started_ms
	_control_sample_available = false
	for operation: Operation in _operations.values(): operation.control_sample_ms = -1

func observe_cleanup(snapshots: Array[WorldTransferSnapshot]) -> void:
	if not _enabled or not _quiescence_query.is_valid(): return
	for snapshot: WorldTransferSnapshot in snapshots:
		if snapshot.state != "FAILED" or snapshot.isolation_state != "BLOCKED" or _cleanup_busy.get(snapshot.transfer_id, false): continue
		for role: WorldTransferSnapshot.Role in [snapshot.source, snapshot.target]:
			var pending := role.quiescence != "confirmed"
			for write: WorldTransferWrite in role.writes:
				if write.outcome == "unknown": pending = true
			if role.binding != null and role.binding.to_wire() == _binding.to_wire() and not role.visit_id.is_empty() and role.retirement_required and pending:
				_cleanup.call_deferred(snapshot.copy(), role.visit_id, "source" if role == snapshot.source else "target", _generation)

func _cleanup(snapshot: WorldTransferSnapshot, visit_id: String, role: String, generation: int) -> void:
	if not _enabled or generation != _generation or _cleanup_busy.get(snapshot.transfer_id, false): return
	if not _runtime._world_runtime_authorized(): return
	# A preparing arrival cannot be frozen yet. Leave the one-shot close hook
	# available for the next matching control poll, even after peer departure.
	if _runtime._world_session != null and not _runtime._world_session.preparation_quiesced(visit_id): return
	_cleanup_busy[snapshot.transfer_id] = true
	if _retirement_callback.is_valid() and not _cleanup_retired.has(visit_id) and _runtime.world_visit_identity(visit_id) != null:
		_cleanup_retired[visit_id] = true
		var context := WorldTransferCloseContext.new()
		context.transfer_id = snapshot.transfer_id
		context.source_world_shard_id = snapshot.source.world_shard_id
		context.destination_world_shard_id = snapshot.target.world_shard_id
		context._deadline_ticks_ms = Time.get_ticks_msec() + 30000
		for arrival: Arrival in _arrivals.values():
			if arrival.visit_id == visit_id: context._deadline_ticks_ms = mini(context._deadline_ticks_ms, arrival.deadline)
		await _retirement_callback.call(visit_id, context)
		if generation != _generation or not _enabled or not _runtime._world_runtime_authorized(): return
	var retired: Variant = _quiescence_query.call(visit_id)
	if not retired is WorldTransferRetirement or not retired.confirmed:
		_cleanup_busy.erase(snapshot.transfer_id)
		return
	var material := {"transfer_id": snapshot.transfer_id, "role": role, "runtime_binding": _binding.to_wire(), "visit_id": visit_id, "retirement_confirmed": true, "writes": retired.to_wire()}
	var identity: String = MatchCloseCanonical.encode(material)
	if not _cleanup_payloads.has(identity):
		var payload := material.duplicate(true)
		payload["evidence_id"] = "cleanup-" + Crypto.new().generate_random_bytes(16).hex_encode()
		_cleanup_payloads[identity] = payload
	# Cleanup-only confirmation has no input, write or lease permissions. This
	# current runtime can stop reporting as soon as its Assignment is fenced.
	await _runtime._assignment_request("runtime/world-transfers/%s/quiesced" % snapshot.transfer_id.uri_encode(), _cleanup_payloads[identity], "WORLD_TRANSFER", 5.0)
	if generation == _generation: _cleanup_busy.erase(snapshot.transfer_id)

func configure(runtime: PlatformServerRuntime, binding: RuntimeBinding, channel: WorldTransferChannel) -> void:
	_generation += 1
	_runtime = runtime
	_binding = binding.copy() if binding != null else null
	_channel = channel
	if is_instance_valid(channel) and not channel.scene_ready.is_connected(_scene_ready): channel.scene_ready.connect(_scene_ready)
	_enabled = binding != null and binding.is_complete() and binding.game_session_id.begins_with("world:")
	_operations.clear()
	_peers.clear()
	_arrivals.clear()
	_control_sample_ms = -1
	_control_sample_available = false
	_cleanup_busy.clear()
	_cleanup_payloads.clear()
	_cleanup_retired.clear()

func start(peer_id: int, target: WorldEntryTarget, prepare: Callable, completion: Callable) -> SdkResult:
	if not _enabled or not is_instance_valid(_runtime) or _runtime.is_transport_retired(): return _error("WORLD_TRANSFER_UNSUPPORTED")
	if _peers.has(peer_id) or not _runtime.is_peer_admitted(peer_id): return _error("WORLD_TRANSFER_IN_PROGRESS")
	var visit_id := _runtime.world_visit_id(peer_id)
	if visit_id.is_empty() or not prepare.is_valid() or not completion.is_valid(): return _error("WORLD_TRANSFER_SOURCE_INVALID")
	if target != null and ((not target.game_id.is_empty() and target.game_id != _runtime.game_id()) or (not target.release_id.is_empty() and target.release_id != _binding.release_id)): return _error("WORLD_TRANSFER_RELEASE_MISMATCH")
	var data := target.data.duplicate(true) if target != null else {}
	var canonical: Variant = MatchCloseCanonical.encode(data)
	if not canonical is String or canonical.to_utf8_buffer().size() > 4096: return _error("WORLD_TRANSFER_DATA_INVALID")
	var operation := Operation.new()
	operation.request_id = "transfer-" + Crypto.new().generate_random_bytes(16).hex_encode()
	operation.peer_id = peer_id
	operation.visit_id = visit_id
	operation.binding = _binding.copy()
	operation.local_deadline = Time.get_ticks_msec() + 180000
	operation.recovery_deadline = operation.local_deadline + 30000
	operation.phase_deadline = Time.get_ticks_msec() + 90000
	operation.prepare = prepare
	operation.completion = completion
	operation.payload = {"request_id": operation.request_id, "runtime_binding": operation.binding.to_wire(),
		"participants": [{"source_visit_id": visit_id}], "target_world_shard_id": target.world_shard_id if target != null else "",
		"expected_target_runtime_epoch": target.expected_runtime_epoch if target != null else 0, "data": data}
	operation.payload["target_policy"] = "reuse_or_create" if operation.payload.target_world_shard_id.is_empty() else "existing"
	if target != null and not target.target_map_id.is_empty():
		# A named World keeps its exact shard/epoch (including map-shard replicas);
		# only a map-only destination needs MPS to resolve the map group.
		if target.world_shard_id.is_empty(): operation.payload["target_policy"] = "map"
		operation.payload["target_map_id"] = target.target_map_id
		operation.payload["source_map_id"] = target.source_map_id
	_peers[peer_id] = operation
	_create.call_deferred(operation, _generation)
	return SdkResult.new()

## Adopt one seat of an already atomically reserved RoomRun. This never allocates.
func adopt(peer_id: int, snapshot: WorldTransferSnapshot, prepare: Callable, completion: Callable, elapsed_ms := 0) -> SdkResult:
	return _adopt_source(peer_id, snapshot, prepare, completion, elapsed_ms, false)

func _adopt_source(peer_id: int, snapshot: WorldTransferSnapshot, prepare: Callable, completion: Callable, elapsed_ms: int, detached: bool) -> SdkResult:
	if not _enabled or snapshot == null or snapshot.source.binding == null or snapshot.source.binding.to_wire() != _binding.to_wire(): return _error("WORLD_TRANSFER_SOURCE_INVALID")
	if _operations.has(snapshot.transfer_id): return _error("WORLD_TRANSFER_ALREADY_OBSERVED")
	if not prepare.is_valid() or not completion.is_valid(): return _error("WORLD_TRANSFER_SOURCE_INVALID")
	if detached:
		if _runtime._world_session == null or not _runtime._world_session._held_departed_return(peer_id, snapshot.source.visit_id):
			return _error("WORLD_TRANSFER_SOURCE_INVALID")
	elif _peers.has(peer_id) or not _runtime.is_peer_admitted(peer_id) or _runtime.world_visit_id(peer_id) != snapshot.source.visit_id:
		return _error("WORLD_TRANSFER_SOURCE_INVALID")
	var operation := Operation.new()
	operation.peer_id = peer_id
	operation.visit_id = snapshot.source.visit_id
	operation.binding = _binding.copy()
	operation.prepare = prepare
	operation.completion = completion
	operation.local_deadline = Time.get_ticks_msec() + maxi(0, snapshot.deadline - snapshot.server_time - maxi(0, elapsed_ms))
	operation.recovery_deadline = operation.local_deadline + 30000
	operation.phase_deadline = mini(operation.local_deadline, Time.get_ticks_msec() + maxi(0, snapshot.phase_deadline - snapshot.server_time - maxi(0, elapsed_ms)))
	operation.snapshot = snapshot.copy()
	_begin_observation(operation)
	_operations[snapshot.transfer_id] = operation
	if detached:
		SdkLog.event(SdkLog.Level.INFO, "world", {"event": "world_player_exit", "stage": "detached_return_adopted",
			"visit_id": operation.visit_id, "transfer_id": snapshot.transfer_id, "monotonic_us": Time.get_ticks_usec()})
	else:
		_peers[peer_id] = operation
		_channel.offer(peer_id, snapshot.transfer_id)
	_advance(operation, _generation)
	return SdkResult.new()

func _current(operation: Operation, generation: int) -> bool:
	return _enabled and generation == _generation and not operation.done and is_instance_valid(_runtime) and not _runtime.is_transport_retired()

func _request(path: String, payload: Dictionary, deadline: int) -> SdkDataResult:
	var remaining := deadline - Time.get_ticks_msec()
	if remaining <= 0: return SdkDataResult.failure("WORLD_TRANSFER_DEADLINE_EXCEEDED", "Local transfer budget expired", 410)
	return await _runtime._assignment_request("runtime/world-transfers" + path, payload, "WORLD_TRANSFER", minf(5.0, float(remaining) / 1000.0))

func _observe(operation: Operation, result: SdkDataResult, started_ms: int) -> bool:
	if not result.ok: return false
	return _apply_snapshot(operation, WorldTransferSnapshot.from_wire(result.data), started_ms)

func _matches(operation: Operation, snapshot: WorldTransferSnapshot) -> bool:
	return snapshot != null and snapshot.source.binding != null and snapshot.source.binding.to_wire() == operation.binding.to_wire() \
		and (operation.snapshot == null \
		or (snapshot.transfer_id == operation.snapshot.transfer_id and snapshot.request_digest == operation.snapshot.request_digest))

func _begin_observation(operation: Operation) -> void:
	operation.observation_started_ms = Time.get_ticks_msec()
	if _operations.size() < MAX_CONTROL_TRANSFERS and _control_sample_available \
			and operation.observation_started_ms - _control_sample_ms < CONTROL_FRESH_MS:
		operation.control_sample_ms = operation.observation_started_ms

func _apply_snapshot(operation: Operation, snapshot: WorldTransferSnapshot, started_ms: int) -> bool:
	if not _matches(operation, snapshot): return false
	# No stale response can relax a deadline or replace a newer state/receipt.
	if operation.snapshot != null and snapshot.revision < operation.snapshot.revision: return false
	var now := Time.get_ticks_msec()
	var elapsed := maxi(0, now - started_ms)
	operation.local_deadline = mini(operation.local_deadline, now + snapshot.deadline - snapshot.server_time - elapsed)
	operation.recovery_deadline = mini(operation.recovery_deadline, operation.local_deadline + 30000)
	if operation.snapshot == null or operation.snapshot.state != snapshot.state:
		var upper := 90000 if snapshot.state == "PREPARING_TARGET" else 30000
		operation.phase_deadline = mini(operation.local_deadline, now + mini(upper, maxi(0, snapshot.phase_deadline - snapshot.server_time - elapsed)))
	else:
		operation.phase_deadline = mini(operation.phase_deadline, now + maxi(0, snapshot.phase_deadline - snapshot.server_time - elapsed))
	if operation.snapshot == null: _begin_observation(operation)
	operation.snapshot = snapshot
	_operations[snapshot.transfer_id] = operation
	changed.emit(snapshot.copy())
	return true

func _create(operation: Operation, generation: int) -> void:
	while _current(operation, generation) and Time.get_ticks_msec() < mini(operation.phase_deadline, operation.local_deadline):
		var started := Time.get_ticks_msec()
		var result := await _request("", operation.payload, mini(operation.phase_deadline, operation.local_deadline))
		if not _current(operation, generation): return
		if _observe(operation, result, started):
			_channel.offer(operation.peer_id, operation.snapshot.transfer_id)
			_advance(operation, generation)
			return
		if result.ok:
			_finish(operation, SdkDataResult.failure("WORLD_TRANSFER_RESPONSE_INVALID", "Create response does not satisfy the frozen transfer contract", 502))
			return
		if not _unknown(result):
			_finish(operation, result)
			return
		await get_tree().create_timer(0.25).timeout
	_finish(operation, SdkDataResult.failure("OUTCOME_UNKNOWN", "Transfer create was not confirmed before its local deadline"))

func _unknown(result: SdkDataResult) -> bool:
	return not result.ok and (result.status_code == 0 or result.error.http_status in [429, 500, 502, 503, 504] or result.error.retryable)

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if not _enabled or now < _poll_at: return
	_poll_at = now + 500
	for operation: Operation in _operations.values():
		if not operation.polling and not operation.done and _needs_status(operation, now):
			_poll.call_deferred(operation, _generation)
	for arrival: Arrival in _arrivals.values():
		if not arrival.busy and not arrival.confirmed and _runtime.is_peer_present(arrival.peer_id): _arrive.call_deferred(arrival, _generation)

func _needs_status(operation: Operation, now: int) -> bool:
	return operation.control_sample_ms < 0 or now - operation.control_sample_ms >= CONTROL_FRESH_MS \
		or now >= operation.phase_deadline or now >= operation.recovery_deadline

func register_arrival(peer_id: int, entry: WorldEntryContext, visit_id: String, deadline: int) -> void:
	var arrival := Arrival.new()
	arrival.peer_id = peer_id
	arrival.visit_id = visit_id
	arrival.entry = entry.copy()
	arrival.deadline = deadline
	arrival.diagnostic = EntryProbe.new("world_transfer_arrival", {"game_session_id": _binding.game_session_id,
		"runtime_id": _binding.runtime_id, "runtime_epoch": _binding.runtime_epoch, "visit_id": visit_id,
		"transfer_id": entry.transfer_id, "peer_id": peer_id})
	arrival.payload = {"transfer_id": entry.transfer_id, "runtime_binding": _binding.to_wire(), "visit_id": visit_id,
		"operation_id": "arrival-" + Crypto.new().generate_random_bytes(16).hex_encode(), "scene_ready": true}
	_arrivals[peer_id] = arrival

func forget_arrival(peer_id: int, visit_id: String) -> void:
	var arrival: Arrival = _arrivals.get(peer_id)
	if arrival != null and arrival.visit_id == visit_id:
		_arrivals.erase(peer_id)

func prepare_arrival(peer_id: int) -> void:
	var arrival: Arrival = _arrivals.get(peer_id)
	if arrival == null: return
	if not arrival.prepared: arrival.diagnostic.mark("target_player_prepared")
	arrival.prepared = true
	_channel.prepare_entry(peer_id, arrival.entry.transfer_id, arrival.visit_id)

func _scene_ready(peer_id: int, transfer_id: String, visit_id: String) -> void:
	var arrival: Arrival = _arrivals.get(peer_id)
	if arrival == null or arrival.entry.transfer_id != transfer_id or arrival.visit_id != visit_id or _runtime.world_visit_id(peer_id) != visit_id: return
	if arrival.confirmed:
		if _runtime.is_peer_admitted(peer_id): _channel.confirm_arrival(peer_id, transfer_id, visit_id)
		return
	if not arrival.scene_ready: arrival.diagnostic.mark("target_scene_ready_received")
	arrival.scene_ready = true
	if not arrival.busy: _arrive.call_deferred(arrival, _generation)

func _arrive(arrival: Arrival, generation: int) -> void:
	if not _current_arrival(arrival, generation) or arrival.busy or not arrival.prepared or not arrival.scene_ready: return
	arrival.busy = true
	if arrival.submitted:
		await _recover_arrival(arrival, generation)
	elif _runtime.world_visit_id(arrival.peer_id) == arrival.visit_id and Time.get_ticks_msec() < arrival.deadline:
		await _submit_arrival(arrival, generation)
	if _current_arrival(arrival, generation): arrival.busy = false

func _current_arrival(arrival: Arrival, generation: int) -> bool:
	return generation == _generation and _enabled and _arrivals.get(arrival.peer_id) == arrival

func _recover_arrival(arrival: Arrival, generation: int) -> void:
	var started := Time.get_ticks_msec()
	var result: SdkDataResult = await _runtime._assignment_request("runtime/world-transfers/%s/status" % arrival.entry.transfer_id.uri_encode(), {"runtime_binding": _binding.to_wire()}, "WORLD_TRANSFER", 5.0)
	if not _current_arrival(arrival, generation) or not result.ok: return
	var snapshot := WorldTransferSnapshot.from_wire(result.data)
	if snapshot == null or snapshot.transfer_id != arrival.entry.transfer_id: return
	var role := snapshot.return_role if arrival.entry.kind == "transfer_return" else snapshot.target
	if role == null or role.binding == null or role.binding.to_wire() != _binding.to_wire() or role.visit_id != arrival.visit_id: return
	arrival.deadline = mini(arrival.deadline, started + maxi(0, snapshot.phase_deadline - snapshot.server_time))
	arrival.diagnostic.mark("target_arrival_status_returned", {"request_elapsed_ms": Time.get_ticks_msec() - started, "http_status": result.status_code})
	if snapshot.state in ["COMPLETED", "ROLLED_BACK"]:
		await _confirm_arrival(arrival, snapshot, generation)
	elif snapshot.state in ["CONNECTING_TARGET", "RETURNING_SOURCE"] and _runtime.world_visit_id(arrival.peer_id) == arrival.visit_id and Time.get_ticks_msec() < arrival.deadline:
		await _submit_arrival(arrival, generation)

func _submit_arrival(arrival: Arrival, generation: int) -> void:
	var seconds := float(arrival.deadline - Time.get_ticks_msec()) / 1000.0
	if seconds <= 0.0: return
	arrival.submitted = true
	arrival.diagnostic.mark("target_arrival_commit_started")
	var result := await _runtime._assignment_request("runtime/world-transfers/%s/arrival" % arrival.entry.transfer_id.uri_encode(), arrival.payload, "WORLD_TRANSFER", minf(5.0, seconds))
	if not _current_arrival(arrival, generation): return
	arrival.diagnostic.mark("target_arrival_commit_returned", {"http_status": result.status_code})
	if result.ok:
		await _confirm_arrival(arrival, WorldTransferSnapshot.from_wire(result.data), generation)

func _confirm_arrival(arrival: Arrival, snapshot: WorldTransferSnapshot, generation: int) -> void:
	if generation != _generation or not _enabled or _arrivals.get(arrival.peer_id) != arrival or snapshot == null: return
	if snapshot.transfer_id != arrival.entry.transfer_id or snapshot.state not in ["COMPLETED", "ROLLED_BACK"] or snapshot.receipt == null or snapshot.receipt.visit_id != arrival.visit_id: return
	if snapshot.ordinary_admission_blocked or snapshot.cleanup_pending: return
	var role := snapshot.return_role if arrival.entry.kind == "transfer_return" else snapshot.target
	if role == null: return
	if role.binding == null or role.binding.to_wire() != _binding.to_wire() or role.visit_id != arrival.visit_id: return
	if not arrival.prepared or not arrival.scene_ready or _runtime.world_visit_id(arrival.peer_id) != arrival.visit_id: return
	var promotion_id := snapshot.transfer_id if arrival.entry.kind == "transfer" and snapshot.checkpoint_protocol == 3 else ""
	var activated: SdkDataResult = await _runtime.activate_transfer_player(arrival.peer_id, arrival.visit_id, promotion_id)
	if generation == _generation and _enabled and _arrivals.get(arrival.peer_id) == arrival and activated.ok and _runtime.is_peer_admitted(arrival.peer_id):
		arrival.confirmed = true
		arrival.diagnostic.finish("ok")
		_channel.confirm_arrival(arrival.peer_id, arrival.entry.transfer_id, arrival.visit_id)

func _poll(operation: Operation, generation: int) -> void:
	if not _current(operation, generation) or operation.polling: return
	operation.polling = true
	# Recovery observes immutable receipts even after a phase has ended; it may
	# never start a new mutation or renew runtime authority at that point.
	var started := Time.get_ticks_msec()
	var deadline := operation.recovery_deadline
	var result := await _request("/%s/status" % operation.snapshot.transfer_id.uri_encode(), {"runtime_binding": operation.binding.to_wire()}, deadline)
	if not _current(operation, generation): return
	operation.polling = false
	if _observe(operation, result, started):
		_advance(operation, generation)
		return
	if result.ok and Time.get_ticks_msec() < deadline:
		var snapshot := WorldTransferSnapshot.from_wire(result.data)
		# A concurrent source-ready response can advance this same operation
		# before an older status arrives. Valid old progress is an observation,
		# not a failure; malformed or differently bound replies still fail closed.
		if snapshot != null and snapshot.transfer_id == operation.snapshot.transfer_id and snapshot.request_digest == operation.snapshot.request_digest and snapshot.source.binding != null and snapshot.source.binding.to_wire() == operation.binding.to_wire() and snapshot.revision < operation.snapshot.revision: return
	if Time.get_ticks_msec() >= deadline or not _unknown(result):
		_finish(operation, SdkDataResult.failure("OUTCOME_UNKNOWN", "Transfer state or receipt was not confirmed"))

func _advance(operation: Operation, generation: int) -> void:
	if not _current(operation, generation): return
	var snapshot := operation.snapshot
	if snapshot.state in WorldTransferSnapshot.TERMINAL:
		_finish(operation, SdkDataResult.success({"transfer": snapshot._wire.duplicate(true)}) if snapshot.state == "COMPLETED" else SdkDataResult.failure("WORLD_TRANSFER_" + snapshot.state, snapshot.reason, 409, {"transfer": snapshot._wire.duplicate(true)}))
	elif snapshot.state == "CLOSING_SOURCE" and not operation.retired:
		operation.retired = true
		_prepare.call_deferred(operation, generation)

func _prepare(operation: Operation, generation: int) -> void:
	if not _current(operation, generation) or operation.snapshot.state != "CLOSING_SOURCE" \
			or Time.get_ticks_msec() >= operation.phase_deadline: return
	var context := WorldTransferCloseContext.new()
	context.transfer_id = operation.snapshot.transfer_id
	context.source_world_shard_id = operation.snapshot.source.world_shard_id
	context.destination_world_shard_id = operation.snapshot.target.world_shard_id
	context.checkpoint_protocol = operation.snapshot.source_checkpoint_protocol
	context._deadline_ticks_ms = mini(operation.phase_deadline, operation.local_deadline)
	var retired: Variant = await operation.prepare.call(context)
	if not _current(operation, generation): return
	if not retired is WorldTransferRetirement:
		retired = WorldTransferRetirement.new()
		retired._failure_reason = "invalid_prepare_result"
	var level := SdkLog.Level.INFO if retired.confirmed else SdkLog.Level.WARN
	SdkLog.event(level, "world", {"event": "world_player_exit", "stage": "source_evidence_ready",
		"visit_id": operation.visit_id, "transfer_id": operation.snapshot.transfer_id, "monotonic_us": Time.get_ticks_usec(),
		"retirement_confirmed": retired.confirmed, "reason": retired._failure_reason})
	operation.evidence = {"transfer_id": operation.snapshot.transfer_id, "role": "source", "runtime_binding": operation.binding.to_wire(),
		"visit_id": operation.visit_id, "evidence_id": "retire-" + Crypto.new().generate_random_bytes(16).hex_encode(),
		"retirement_confirmed": retired.confirmed, "writes": retired.to_wire(), "checkpoint_protocol": retired.checkpoint_protocol}
	while _current(operation, generation) and not operation.evidence_committed:
		if operation.snapshot.state != "CLOSING_SOURCE": return
		var started := Time.get_ticks_msec()
		var result := await _request("/%s/source-ready" % operation.snapshot.transfer_id.uri_encode(), operation.evidence, context._deadline_ticks_ms)
		if not _current(operation, generation): return
		if _observe(operation, result, started):
			operation.evidence_committed = true
			_advance(operation, generation)
			return
		if not _unknown(result): return
		# A lost response is recovered by status before any exact replay. The
		# independent observer may already have advanced this operation.
		await _poll(operation, generation)
		await get_tree().create_timer(0.25).timeout

func _finish(operation: Operation, result: SdkDataResult) -> void:
	if operation.done: return
	operation.done = true
	if _peers.get(operation.peer_id) == operation: _peers.erase(operation.peer_id)
	if operation.snapshot != null: _operations.erase(operation.snapshot.transfer_id)
	operation.completion.call(result.copy())

func retire() -> void:
	_enabled = false
	_generation += 1
	for operation: Operation in _operations.values() + _peers.values():
		_finish(operation, SdkDataResult.failure("RUNTIME_FENCED", "World runtime retired", 409))
	_operations.clear()
	_peers.clear()

func _error(code: String) -> SdkResult:
	return SdkResult.new(409, SdkError.new(code, code))

func _exit_tree() -> void:
	retire()
