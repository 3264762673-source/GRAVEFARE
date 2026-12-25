## Coordinator for dedicated-execution rooms (server side, SDK internal). [RoomService] owns gameplay membership. This coordinator owns only the remote
## launch and return observations; PlatformWorldTransfer owns each connection change.
class_name RoomDedicated
extends Node

const MAX_CONTROL_RUNS := 8
const CONTROL_FRESH_MS := 2000

## Internal state of one remote launch request.
class Launch extends RefCounted:
	var run: RoomRun
	var request: Dictionary
	var assignment: RoomRunAssignment
	var deadline := 0
	var busy := false
	var cancel := false
	var adopted: Dictionary[String, bool] = {}

## Internal, one observed context reply and only that attempt's elapsed time.
class ContextReply extends RefCounted:
	var result: SdkDataResult
	var elapsed_ms := 0

var _service: RoomService
var _runtime: Node
var _context: RoomRunAssignment
var _target: RoomRunAssignment
var _launches: Dictionary[String, Launch] = {}
var _return_busy: Dictionary[String, bool] = {}
var _return_operations: Dictionary[String, SessionOperation] = {}
var _target_busy := false
var _poll_at := 0
var _generation := 0
var _runtime_generation := 0
var _control_sample_ms := -1
var _control_sample_available := false
var _room_samples: Dictionary[String, int] = {}

## Binds the coordinator to [param service] and its platform runtime.
func setup(service: RoomService) -> void:
	_service = service
	_runtime = service._server._runtime if SessionServer._is_server_runtime(service._server._runtime) else null
	_runtime_generation = _runtime._context_generation if _runtime != null else 0

func _current(generation: int) -> bool:
	return generation == _generation and is_inside_tree() and not _service._stopped and is_instance_valid(_runtime) \
		and _runtime._context_generation == _runtime_generation and not _runtime.is_transport_retired()

# Capture local seat progress at dispatch. The HTTP adapter adds only observations
# from this attempt. Neither the request body nor the response body is logged.
func _request(action: String, payload: Dictionary, run: RoomRun = null, last_assignment: RoomRunAssignment = null) -> SdkDataResult:
	var receipt := {"event": "room_run_http", "action": "create" if action.is_empty() else action}
	if run != null:
		if RoomWire.identifier(run.id): receipt["run_id"] = run.id
		receipt["expected_seats"] = run._seats.size()
		if run._dedicated in ["source", "target"]: receipt["role"] = run._dedicated
		if run._dedicated == "target":
			var arrived := 0
			for seat: RoomRun.Seat in run._seats:
				if seat.arrived: arrived += 1
			receipt["arrived_seats"] = arrived
	if last_assignment != null and run != null and last_assignment.run_id == run.id:
		receipt["run_state"] = last_assignment.state
	var session_id: String = str(_runtime.game_session_id())
	var result: SdkDataResult = await _runtime.room_run_request(action, payload)
	receipt.merge(SessionServer._dep("res://addons/gamewave_sdk/platform/server/server_runtime.gd").call("_room_run_http_fields", result))
	if action == "context" and result.ok:
		var assignment := RoomRunAssignment.decode(result.data)
		if assignment != null and session_id == "world:" + assignment.world_shard_id:
			receipt["role"] = "target" if assignment.purpose == "ROOM_RUN" else "source"
			if RoomWire.identifier(assignment.run_id):
				receipt["run_id"] = assignment.run_id
				receipt["expected_seats"] = assignment.seats.size()
				receipt["run_state"] = assignment.state
	var level := GameWaveLog.Level.DEBUG if action == "status" else GameWaveLog.Level.INFO
	GameWaveLog.event(level if result.ok else GameWaveLog.Level.WARN, "server", receipt, "ROOM_RUN_HTTP ")
	return result

## Runtime start-up step for a dedicated room runtime: loads the assigned run context and prepares the [RoomGame]. Returns a failed [SessionResult] (for example [code]ROOM_RUN_MANAGED_REQUIRED[/code] when the World is not managed) or success.
func prepare_runtime() -> SessionResult:
	if _runtime == null or not _runtime.is_managed(): return SessionResult.failure("ROOM_RUN_MANAGED_REQUIRED", "Dedicated rooms require a managed World")
	if is_instance_valid(_runtime._world_control):
		_runtime._world_control.set_room_run_progress_ids(_progress_ids, _has_pending_progress)
		_runtime._world_control.room_run_progress_observed.connect(_observe_progress.bind(_generation), CONNECT_DEFERRED)
		_runtime._world_control.room_run_progress_unavailable.connect(_invalidate_progress.bind(_generation), CONNECT_DEFERRED)
	var generation := _generation
	var observed := await _read_context(generation, Time.get_ticks_msec() + 60000)
	var result := observed.result
	if not _current(generation): return SessionResult.failure("ROOM_RUN_RETIRED", "Room runtime retired")
	var assignment := RoomRunAssignment.decode(result.data) if result.ok else null
	if assignment == null: return SessionResult.failure("ROOM_RUN_CONTEXT_FAILED", result.error.message if not result.ok else "Invalid dedicated room bootstrap")
	if "world:" + assignment.world_shard_id != _runtime.game_session_id(): return SessionResult.failure("ROOM_RUN_CONTEXT_INVALID", "Bootstrap belongs to another World")
	_context = assignment
	if assignment.purpose == "WORLD": return SessionResult.success()
	if assignment.mode != _service._mode or assignment.state != "PREPARING": return SessionResult.failure("ROOM_RUN_MODE_INVALID", "This release cannot serve the assigned room mode")
	_target = assignment
	_target_busy = true
	var run := _service._adopt_dedicated(assignment, observed.elapsed_ms)
	if run == null: return SessionResult.failure("ROOM_RUN_CONTEXT_INVALID", "Invalid frozen room roster")
	# RoomService reuses run._deadline for ending/return after a timeout.
	# That later budget must never extend this startup confirmation.
	var startup_deadline := run._deadline
	await _service._launch_local(run)
	if not _current(generation) or not run._prepared: return SessionResult.failure("ROOM_RUN_PREPARE_FAILED", "RoomGame preparation failed")
	var confirmed := await _confirm_prepared(run, assignment, generation, startup_deadline)
	if not _current(generation): return SessionResult.failure("ROOM_RUN_RETIRED", "Room runtime retired")
	if _service._runs.get(run.id) != run: return SessionResult.failure("ROOM_RUN_PREPARE_FAILED", "Room preparation owner changed")
	_target_busy = false
	if not confirmed: return SessionResult.failure("ROOM_RUN_PREPARE_FAILED", "Room preparation could not be confirmed")
	_begin_observation(_target.world_shard_id)
	return SessionResult.success()

func _read_context(generation: int, deadline: int) -> ContextReply:
	var observed := ContextReply.new()
	while _current(generation) and Time.get_ticks_msec() < deadline:
		var started := Time.get_ticks_msec()
		observed.result = await _request("context", {"world_shard_id": ""})
		observed.elapsed_ms = Time.get_ticks_msec() - started
		if not _current(generation): return observed
		if Time.get_ticks_msec() >= deadline: break
		if observed.result.ok or not _retryable(observed.result): return observed
		await get_tree().create_timer(0.5).timeout
	observed.result = SdkDataResult.failure("ROOM_RUN_CONTEXT_TIMEOUT", "Room bootstrap could not be confirmed before its deadline")
	return observed

func _retryable(result: SdkDataResult) -> bool:
	return not result.ok and result.error.retryable and result.error.http_status not in [400, 401, 403, 404, 409, 422]

# A lost ready response is an unknown acknowledgement, not a failed game.
# Repeating this assignment-bound operation only confirms the same prepared
# epoch; it never allocates a new run or calls RoomGame.prepare again.
func _preparing_current(run: RoomRun, generation: int) -> bool:
	return _current(generation) and _target_busy and _service._live(run) \
		and run._view.phase == RoomRunView.Phase.PREPARING \
		and _target != null and _target.run_id == run.id

func _confirm_prepared(run: RoomRun, assignment: RoomRunAssignment, generation: int, startup_deadline: int) -> bool:
	while _preparing_current(run, generation) and Time.get_ticks_msec() < startup_deadline:
		var result := await _request("ready", {"world_shard_id": assignment.world_shard_id}, run, assignment)
		if not _preparing_current(run, generation) or Time.get_ticks_msec() >= startup_deadline: return false
		if result.ok:
			var confirmed := RoomRunAssignment.decode(result.data)
			if confirmed == null or confirmed.purpose != "ROOM_RUN" or confirmed.world_shard_id != assignment.world_shard_id \
					or confirmed.run_id != assignment.run_id or confirmed.room_id != assignment.room_id \
					or confirmed.mode != assignment.mode or confirmed.parent_shard_id != assignment.parent_shard_id \
					or confirmed.runtime_epoch != assignment.runtime_epoch or confirmed.revision < assignment.revision \
					or confirmed.source.to_wire() != assignment.source.to_wire() or confirmed.state != "PREPARING": return false
			_target = confirmed
			return true
		if not _retryable(result): return false
		await get_tree().create_timer(0.5).timeout
	return false

## Source side: requests a dedicated runtime for [param run] and polls the launch until it completes, fails or times out (180 s).
func launch(run: RoomRun) -> void:
	var operation := Launch.new()
	operation.run = run
	operation.deadline = Time.get_ticks_msec() + 180000
	var seats: Array = []
	for index in run._seats.size():
		var seat := run._seats[index]
		seats.append({"source_visit_id": _runtime.world_visit_id(seat.peer), "member_id": run._view.members[index].id, "team": run._view.members[index].team, "released": false})
	operation.request = {"run_id": run.id, "room_id": run._view.room_id, "mode": _service._mode,
		"seats": seats, "data": run.plan.data(), "duration_seconds": _service._rules.duration_seconds}
	_launches[run.id] = operation
	_poll_launch.call_deferred(operation, _generation)

## Marks the pending launch of [param run] as cancelled.
func cancel(run: RoomRun) -> void:
	var operation: Launch = _launches.get(run.id)
	if operation != null: operation.cancel = true

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if not _current(_generation) or now < _poll_at: return
	_poll_at = now + 500
	for operation: Launch in _launches.values():
		if not operation.busy and (operation.assignment == null or operation.cancel or now >= operation.deadline \
				or _needs_status(operation.assignment, now)):
			_poll_launch.call_deferred(operation, _generation)
	if _target != null and not _target_busy:
		var run: RoomRun = _service._runs.get(_target.run_id)
		if run != null and (_finishing(run) or _needs_status(_target, now)):
			_poll_target.call_deferred(_generation)

func _needs_status(assignment: RoomRunAssignment, now: int) -> bool:
	var sample := int(_room_samples.get(assignment.world_shard_id, -1))
	return sample < 0 or now - sample >= CONTROL_FRESH_MS

func _begin_observation(shard_id: String) -> void:
	var now := Time.get_ticks_msec()
	if not _room_samples.has(shard_id) and _control_sample_available and now - _control_sample_ms < CONTROL_FRESH_MS \
			and _room_samples.size() < MAX_CONTROL_RUNS:
		_room_samples[shard_id] = now

func _progress_ids() -> Array[String]:
	var ids: Array[String] = []
	if not _current(_generation): return ids
	if _target != null and not _target_busy and _service._runs.has(_target.run_id): ids.append(_target.world_shard_id)
	for operation: Launch in _launches.values():
		if ids.size() == MAX_CONTROL_RUNS: break
		if operation.assignment != null: ids.append(operation.assignment.world_shard_id)
	return ids

func _has_pending_progress() -> bool:
	return _current(_generation) and (not _launches.is_empty() or (_target != null and not _target_busy \
		and _service._runs.has(_target.run_id) and _target.state in ["PREPARING", "RETURNING"]))

func _matches_progress(current: RoomRunAssignment, next: RoomRunAssignment) -> bool:
	if next == null or next.run_id != current.run_id or next.runtime_epoch != current.runtime_epoch \
			or next.source.to_wire() != current.source.to_wire() or next.revision < current.revision: return false
	# The child World revision and the individual transfer revisions advance independently.
	var revisions: Dictionary[String, int] = {}
	for transfer: WorldTransferSnapshot in current.transfers:
		revisions[transfer.transfer_id] = transfer.revision
	for transfer: WorldTransferSnapshot in next.transfers:
		if transfer.revision < int(revisions.get(transfer.transfer_id, 0)): return false
	return true

func _observe_progress(assignments: Array[RoomRunAssignment], requested: Array[String], started_ms: int, generation: int) -> void:
	if not _current(generation) or started_ms < _control_sample_ms: return
	_control_sample_ms = started_ms
	_control_sample_available = true
	var by_shard: Dictionary[String, RoomRunAssignment] = {}
	for assignment: RoomRunAssignment in assignments: by_shard[assignment.world_shard_id] = assignment
	if _target != null and requested.has(_target.world_shard_id) and not _target_busy:
		var run: RoomRun = _service._runs.get(_target.run_id)
		var next: RoomRunAssignment = by_shard.get(_target.world_shard_id)
		if run != null and not _finishing(run):
			if _matches_progress(_target, next):
				_room_samples[_target.world_shard_id] = started_ms
				_apply_target(run, next)
			else:
				_room_samples.erase(_target.world_shard_id)
	for operation: Launch in _launches.values():
		if operation.assignment == null or operation.busy or operation.cancel or not _service._live(operation.run): continue
		var shard_id := operation.assignment.world_shard_id
		if not requested.has(shard_id): continue
		var next: RoomRunAssignment = by_shard.get(shard_id)
		if _matches_progress(operation.assignment, next):
			_room_samples[shard_id] = started_ms
			_apply_launch(operation, next, started_ms, generation)
		else:
			_room_samples.erase(shard_id)

func _invalidate_progress(started_ms: int, generation: int) -> void:
	if not _current(generation) or started_ms < _control_sample_ms: return
	_control_sample_ms = started_ms
	_control_sample_available = false
	_room_samples.clear()

func _poll_launch(operation: Launch, generation: int) -> void:
	if not _current(generation) or operation.busy or not _service._live(operation.run): return
	operation.busy = true
	var started := Time.get_ticks_msec()
	var result: SdkDataResult
	if operation.assignment == null:
		result = await _request("", operation.request, operation.run)
	else:
		result = await _request("status", {"world_shard_id": operation.assignment.world_shard_id}, operation.run, operation.assignment)
	if not _current(generation) or not _service._live(operation.run): return
	var next := RoomRunAssignment.decode(result.data) if result.ok else null
	if next == null:
		operation.busy = false
		# A transport failure also carries an SDK status code. Only an actual
		# HTTP rejection can settle a pending create before its deadline.
		if not result.ok and result.error.http_status in [400, 401, 403, 404, 409, 422] and operation.assignment == null:
			_source_finished(operation, "launch_rejected")
		elif Time.get_ticks_msec() >= operation.deadline:
			# Unknown allocation is not a local success. Stop the affected players'
			# old permissions; the durable coordinator expires the same run ID.
			for seat: RoomRun.Seat in operation.run._seats:
				var player := _service._server.player(seat.account)
				if _service._valid_player(player): _runtime.remove_player(player.connection_id, "ROOM_RUN_OUTCOME_UNKNOWN", "Room launch could not be confirmed")
			_source_finished(operation, "launch_unknown")
		return
	await _apply_launch(operation, next, started, generation)

func _apply_launch(operation: Launch, next: RoomRunAssignment, started: int, generation: int) -> void:
	if next.run_id != operation.run.id or next.source == null or next.source.game_session_id != _runtime.game_session_id():
		operation.busy = false
		return
	if operation.assignment != null and next.revision < operation.assignment.revision:
		operation.busy = false
		return
	if operation.assignment == null: _begin_observation(next.world_shard_id)
	operation.assignment = next
	if operation.cancel and next.state == "PREPARING":
		await _request("cancel", {"world_shard_id": next.world_shard_id}, operation.run, next)
		if not _current(generation) or not _service._live(operation.run): return
	operation.busy = false
	for snapshot: WorldTransferSnapshot in next.transfers:
		if operation.adopted.has(snapshot.transfer_id) or snapshot.state in WorldTransferSnapshot.TERMINAL: continue
		for seat: RoomRunAssignment.Seat in next.seats:
			if seat.transfer_id != snapshot.transfer_id: continue
			var player := _service._server.player(seat.account)
			if not _service._valid_player(player): continue
			var transfer := _service._server._adopt_room_transfer(player, snapshot, Time.get_ticks_msec() - started)
			if transfer.accepted: operation.adopted[snapshot.transfer_id] = true
	if next.state in ["RUNNING", "RETURNING", "CLOSED"]:
		_source_finished(operation, "launched" if next.started else "launch_cancelled")

func _source_finished(operation: Launch, reason: String) -> void:
	if operation.assignment != null: _room_samples.erase(operation.assignment.world_shard_id)
	_launches.erase(operation.run.id)
	_service._finish_dedicated_source(operation.run, reason)

## Target side: asks the platform to activate the prepared [param run] and starts its game when the platform reports it running.
func activate(run: RoomRun) -> void:
	if _target == null or _target_busy or run._retired: return
	_target_busy = true
	var generation := _generation
	var result := await _request("activate", {"world_shard_id": _target.world_shard_id}, run, _target)
	if not _current(generation) or not _service._live(run): return
	_target_busy = false
	if result.ok and run._view.phase == RoomRunView.Phase.PREPARING:
		var next := RoomRunAssignment.decode(result.data)
		if next != null and next.run_id == run.id and next.state == "RUNNING":
			_target = next
			_service._start_game(run)

func _poll_target(generation: int) -> void:
	if not _current(generation) or _target_busy: return
	_target_busy = true
	var run: RoomRun = _service._runs.get(_target.run_id)
	if run == null:
		_target_busy = false
		return
	# Retry an unknown finish, but once this run's authoritative receipt confirms
	# return/closure, observe progress without writing its outcome again.
	var finishing := _finishing(run)
	var payload := {"world_shard_id": _target.world_shard_id}
	if finishing: payload["outcome"] = run._view.outcome.to_wire()
	var result := await _request("finish" if finishing else "status", payload, run, _target)
	if not _current(generation): return
	_target_busy = false
	var next := RoomRunAssignment.decode(result.data) if result.ok else null
	if next == null or next.run_id != run.id or next.revision < _target.revision: return
	_apply_target(run, next)

func _finishing(run: RoomRun) -> bool:
	return run._view.phase >= RoomRunView.Phase.ENDING and _target.state not in ["RETURNING", "CLOSED"]

func _apply_target(run: RoomRun, next: RoomRunAssignment) -> void:
	_target = next
	if next.state in ["RETURNING", "CLOSED"] and run._view.phase < RoomRunView.Phase.ENDING:
		_service._end(run, RoomOutcome.new("remote_cancelled"), true)
	if next.state == "RETURNING":
		for seat: RoomRun.Seat in run._seats:
			if seat.released: continue
			var player := _service._server.player(seat.account)
			if _service._valid_player(player): return_player(run, seat, player)

## Requests the return of one seat to its origin. Fails with [code]ROOM_RUN_NOT_RUNNING[/code] until the committed run is running or returning; otherwise returns an accepted result.
func return_player(run: RoomRun, seat: RoomRun.Seat, player: GamePlayer) -> RoomResult:
	if _target == null or _target.state not in ["RUNNING", "RETURNING"]: return RoomResult.failure("ROOM_RUN_NOT_RUNNING", "Wait for the committed run")
	if seat.released: return RoomResult.success()
	seat.early_return = true
	if not _return_busy.has(seat.account) and not _return_operations.has(seat.account):
		_return_busy[seat.account] = true
		_return_player.call_deferred(run, seat, player, _generation)
	var accepted := RoomResult.success()
	accepted.run = run.view()
	_service._publish()
	return accepted

func _return_player(run: RoomRun, seat: RoomRun.Seat, player: GamePlayer, generation: int) -> void:
	if not _current(generation) or not _service._live(run): return
	var peer := player.connection_id
	var visit: String = str(_runtime.world_visit_id(peer))
	if not _return_connection_current(player, peer, visit):
		_return_busy.erase(seat.account)
		return
	var session: Variant = _runtime._world_session
	var held: Variant = session._hold_room_return(peer, visit) if is_instance_valid(session) else null
	if is_instance_valid(session) and held == null:
		_return_busy.erase(seat.account)
		return
	var job := _service._server._capture_return_close(player) if held != null else null
	await _finish_return_request(run, seat, player, generation, peer, visit, job)
	if held != null and is_instance_valid(session): session._release_room_return(held)

func _finish_return_request(run: RoomRun, seat: RoomRun.Seat, player: GamePlayer, generation: int, peer: int, visit: String, job: SessionServer.PlayerCloseJob) -> void:
	var started := Time.get_ticks_msec()
	var result := await _request("return", {"world_shard_id": _target.world_shard_id, "visit_id": visit}, run, _target)
	if not _current(generation) or not _service._live(run): return
	_return_busy.erase(seat.account)
	var assignment := RoomRunAssignment.decode(result.data) if result.ok else null
	if assignment == null or assignment.run_id != run.id: return
	var transfer_id := ""
	for member: RoomRunAssignment.Seat in assignment.seats:
		if member.account == seat.account: transfer_id = member.return_transfer_id
	for snapshot: WorldTransferSnapshot in assignment.transfers:
		if snapshot.transfer_id != transfer_id: continue
		if snapshot.source.visit_id != visit: return
		if snapshot.state == "COMPLETED":
			_service._release_seat(run, seat)
			return
		var connected := _return_connection_current(player, peer, visit)
		if snapshot.state in WorldTransferSnapshot.TERMINAL:
			if connected: _runtime.remove_player(peer, "ROOM_RETURN_FAILED", "The return did not complete")
			return
		if not connected and job == null: return
		var operation := _service._server._adopt_room_transfer(player, snapshot, Time.get_ticks_msec() - started, job)
		if not operation.accepted: return
		_return_operations[seat.account] = operation
		var returned := await operation.wait_for_result()
		if not _current(generation) or not _service._live(run): return
		_return_operations.erase(seat.account)
		if returned != null and returned.ok:
			_service._release_seat(run, seat)
		elif _return_connection_current(player, peer, visit):
			_runtime.remove_player(peer, "ROOM_RETURN_FAILED", "The return did not complete")
		return

func _return_connection_current(player: GamePlayer, peer: int, visit: String) -> bool:
	return _service._valid_player(player) and peer > 0 and player.connection_id == peer \
		and _service._server.player_for_peer(peer) == player and not visit.is_empty() and _runtime.world_visit_id(peer) == visit

## Per-tick hook for [param run]. Returns true for a source run (the remote runtime drives it) and, for a target run, once it reached [code]ENDING[/code] or later; false for a run that is not dedicated.
func tick(run: RoomRun) -> bool:
	if run._dedicated == "source": return true
	if run._dedicated != "target": return false
	for seat: RoomRun.Seat in run._seats:
		if seat.early_return and not seat.released:
			var player := _service._server.player(seat.account)
			if _service._valid_player(player): return_player(run, seat, player)
	return run._view.phase >= RoomRunView.Phase.ENDING

func _exit_tree() -> void:
	_generation += 1
	_launches.clear()
	_return_operations.clear()
	_room_samples.clear()
