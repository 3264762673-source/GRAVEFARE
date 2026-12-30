extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## Runtime-owned World players. Transport/roster lifetime is shorter than Visit
## cleanup: a departed incarnation may finish saving while its peer ID is reused.
class PlayerVisit extends RefCounted:
	var player: PlatformPlayer
	var visit_id: String
	var generation: int
	var order: int
	var connected := true
	var enforce_inactivity_timeout := true
	var busy := false
	var game_saved := false
	var save_attempted := false
	# Retain reliable terminal evidence independently of bounded reporter history.
	var terminal_observed := false
	var blocked := false
	var transfer_owned := false
	var return_pending := false
	var entry_context: WorldEntryContext
	var save_required := false
	var prepare_finished := true
	var transfer_save_started := false
	var transfer_save_result: SdkDataResult
	# Observation only: never used to decide admission, closure or drain.
	var ordinary_close_logged := false
	var phase := "prepare"

class Preparation extends RefCounted:
	var result: SdkDataResult

var _runtime: Node
var _generation := 0
var _visit_order := 0
var _retired := false
var _visits: Dictionary[String, PlayerVisit] = {}
var _peers: Dictionary[int, PlayerVisit] = {}
var _retired_preparations: Dictionary[String, PlayerVisit] = {}
var _has_persistence := false
var _prepare: Callable
var _save: Callable
var _discard_unwritten: Callable
var _player_save: Callable
var _prepare_rejoined_player: Callable
var _activate_save_owner: Callable
var _player_save_bound := false
var _drain: DrainCommand
var _drain_busy := false
var _drain_blocked := false
var _admissions := 0
var _retry_at := 0
var _drain_started_ms := 0
var _drain_deadline_ms := 0
var _last_drain_wait: Dictionary = {}
const ACTIVE_CONFIRMATION_MS := 10000
const ACTIVE_MAX_ATTEMPTS := 3
const ACTIVE_BACKOFF_MS := [250, 500]
const PREVIOUS_VISIT_WAIT_MS := 5000

func _init(runtime: Node) -> void:
	_runtime = runtime

func configure_persistence(prepare: Callable, save: Callable, discard_unwritten: Callable = Callable()) -> SdkDataResult:
	if not _visits.is_empty() or _admissions > 0 or _drain != null or _retired:
		return _error("WORLD_PERSISTENCE_ALREADY_ACTIVE")
	if prepare.is_valid() != save.is_valid():
		return _error("WORLD_PERSISTENCE_CALLBACKS_REQUIRED")
	_has_persistence = prepare.is_valid()
	_prepare = prepare
	_save = save
	_discard_unwritten = discard_unwritten
	return SdkDataResult.success()

# SessionServer's game-facing hook composes with WorldPersistence, rather than
# replacing its preparation or save owner. Configure before the first admission.
func configure_player_save(save: Callable, prepare_rejoin: Callable = Callable(), activate: Callable = Callable()) -> SdkDataResult:
	if not _visits.is_empty() or _admissions > 0 or _drain != null or _retired or _player_save_bound:
		return _error("WORLD_PERSISTENCE_ALREADY_ACTIVE")
	if not save.is_valid(): return _error("PLAYER_SAVE_INVALID")
	_player_save = save
	_prepare_rejoined_player = prepare_rejoin
	_activate_save_owner = activate
	_player_save_bound = true
	return SdkDataResult.success()

# A failed room return resumes ordinary close without a transfer job. Neither
# path may use a retained Visit as evidence that the runtime still owns it.
func _save_owner_current(visit: PlayerVisit, close_current: Callable = Callable()) -> bool:
	return _current(visit) and _runtime._world_runtime_authorized() \
		and (close_current.is_null() or (close_current.is_valid() and close_current.call()))

func _save_player(visit: PlayerVisit, close_current: Callable = Callable()) -> SdkDataResult:
	if not _save_owner_current(visit, close_current): return _error("WORLD_SESSION_RETIRED")
	visit.save_attempted = true
	if _player_save_bound:
		var saved := await _invoke(_player_save, visit)
		if not _save_owner_current(visit, close_current): return _error("WORLD_SESSION_RETIRED")
		if not saved.ok: return saved
	if not _has_persistence: return SdkDataResult.success()
	var persisted := await _invoke(_save, visit)
	return persisted if _save_owner_current(visit, close_current) else _error("WORLD_SESSION_RETIRED")

func accepting() -> bool:
	return not _retired and _drain == null

func admission_started() -> int:
	_admissions += 1
	return _generation

func admission_finished(generation: int) -> void:
	if generation == _generation:
		_admissions -= 1

func retire() -> void:
	_retired = true
	_generation += 1
	_peers.clear()
	_visits.clear()
	_admissions = 0

func prepare_player(player: PlatformPlayer, admission: Dictionary, connected: bool, defer_activation := false, deadline_ms := 0, diagnostic: RefCounted = null, before_activation: Callable = Callable(), entry: WorldEntryContext = null, request_generation: int = 0) -> SdkDataResult:
	if _retired:
		return _error("WORLD_SESSION_RETIRED")
	var candidate := WorldVisit.from_admission(admission)
	if candidate == null or candidate.state not in ["PREPARING", "ACTIVE"] or _visits.has(candidate.visit_id):
		return _error("WORLD_VISIT_INVALID")
	var registered: SdkDataResult = _runtime.register_world_visit(admission)
	if diagnostic != null: diagnostic.mark("visit_registered", {"result_status": registered.status_code})
	if not registered.ok:
		return registered
	if str(registered.data.get("state", "")) in ["CLOSED", "EXPIRED"]:
		return _error("WORLD_VISIT_RETIRED")
	var visit := PlayerVisit.new()
	visit.player = PlatformPlayer.from_wire(player.to_wire())
	visit.visit_id = candidate.visit_id
	var enforce: Variant = admission.get("enforce_inactivity_timeout", true)
	visit.enforce_inactivity_timeout = not (enforce is bool and not enforce)
	visit.generation = _generation
	_visit_order += 1
	visit.order = _visit_order
	visit.connected = connected and accepting() and (request_generation == 0 or _runtime._pending_is_current(player.peer_id, request_generation))
	visit.busy = true
	visit.transfer_owned = visit.connected and defer_activation
	visit.entry_context = entry.copy() if visit.connected and entry != null else null
	_visits[visit.visit_id] = visit
	# One account's departing save must settle before a replacement can create
	# game handles or run preparation. A rejected waiter has no game state to save.
	var result := SdkDataResult.success()
	var wait_deadline := Time.get_ticks_msec() + PREVIOUS_VISIT_WAIT_MS
	if deadline_ms > 0: wait_deadline = mini(wait_deadline, deadline_ms)
	var waiting := _previous_visit(visit)
	if diagnostic != null and waiting: diagnostic.mark("previous_visit_wait_started")
	while visit.connected and _previous_visit(visit) and _current(visit) and accepting() and Time.get_ticks_msec() < wait_deadline:
		await get_tree().process_frame
	if not _current(visit): return _error("WORLD_SESSION_RETIRED")
	if diagnostic != null: diagnostic.mark("previous_visit_wait_returned")
	visit.connected = visit.connected and accepting() and (request_generation == 0 or _runtime._pending_is_current(player.peer_id, request_generation))
	# A waiting Visit is not in _peers yet. A poll can retire it during the
	# previous save, even if a subsequent snapshot has already dropped it.
	if visit.connected and waiting and request_generation > 0:
		var rejection: SdkDataResult = _runtime._world_admission_rejection(request_generation, player.user_id, player.client_instance_id, visit.visit_id)
		if rejection != null: result = rejection
	if visit.connected and result.ok and _previous_visit(visit):
		result = _error("WORLD_PREVIOUS_VISIT_PENDING")
		result.error.retryable = true
	if visit.connected and result.ok:
		_peers[player.peer_id] = visit
		visit.save_required = true
		if visit.transfer_owned:
			_runtime._register_world_arrival(player, visit.entry_context, visit.visit_id, deadline_ms)
		# Only an accepted Visit can replace a released owner's cached handle.
		# Install its write observers before invoking game persistence.
		if _prepare_rejoined_player.is_valid():
			_prepare_rejoined_player.call(visit.player.user_id, visit.visit_id)
	if result.ok and visit.connected and _has_persistence:
		if diagnostic != null: diagnostic.mark("persistence_prepare_started")
		if defer_activation and deadline_ms > 0:
			var preparation := Preparation.new()
			visit.prepare_finished = false
			_prepare_bounded.call_deferred(visit, preparation)
			while preparation.result == null and _current(visit) and Time.get_ticks_msec() < deadline_ms:
				await get_tree().process_frame
			result = preparation.result if preparation.result != null else _error("OUTCOME_UNKNOWN")
		else:
			result = await _invoke(_prepare, visit)
		if diagnostic != null: diagnostic.mark("persistence_prepare_returned", {"result_status": result.status_code})
	if not _current(visit):
		return _error("WORLD_SESSION_RETIRED")
	# A direct recovery Visit must finish required checkpoint promotion while
	# PREPARING. ACTIVE itself acknowledges promotion to the control plane.
	if result.ok and visit.connected and accepting() and not defer_activation and not before_activation.is_null():
		result = await _invoke(before_activation, visit)
	if not _current(visit):
		return _error("WORLD_SESSION_RETIRED")
	if result.ok and visit.connected and accepting() and not defer_activation:
		visit.phase = "active"
		if diagnostic != null: diagnostic.mark("visit_activation_started")
		result = await _phase(visit, "ACTIVE")
		if diagnostic != null: diagnostic.mark("visit_activation_returned", {"result_status": result.status_code})
	if not _current(visit):
		return _error("WORLD_SESSION_RETIRED")
	visit.busy = false
	visit.phase = "ready"
	if not result.ok or not visit.connected or not accepting():
		visit.connected = false
		if not visit.save_required: visit.transfer_owned = false
		_release_peer(visit)
		_close.call_deferred(visit)
		return result if not result.ok else _error("WORLD_PLAYER_DEPARTED")
	if not defer_activation and _activate_save_owner.is_valid():
		_activate_save_owner.call(visit.player.user_id, visit.visit_id)
	return SdkDataResult.success()

func _previous_visit(visit: PlayerVisit) -> bool:
	# The reporter bounds retained Visits to 64 active owners. Only older
	# incarnations block, so concurrent preparations cannot wait on one another.
	for previous: PlayerVisit in _visits.values():
		if previous != visit and previous.order < visit.order and previous.player.user_id == visit.player.user_id \
				and (previous.busy or not previous.connected):
			return true
	return false

func _prepare_bounded(visit: PlayerVisit, preparation: Preparation) -> void:
	preparation.result = await _invoke(_prepare, visit)
	visit.prepare_finished = true

func activate_preparing(peer_id: int, visit_id: String) -> SdkDataResult:
	var visit: PlayerVisit = _peers.get(peer_id)
	if visit == null or visit.visit_id != visit_id or not _current(visit) or visit.blocked or not visit.connected or not accepting() or not visit.prepare_finished: return _error("WORLD_VISIT_RETIRED")
	var result := await _phase(visit, "ACTIVE")
	if result.ok and _current(visit):
		visit.transfer_owned = false
		if _activate_save_owner.is_valid():
			_activate_save_owner.call(visit.player.user_id, visit_id)
	return result

## The Visit of an admitted peer, "" when the peer has none.
func visit_id_for(peer_id: int) -> String:
	var visit := _peers.get(peer_id) as PlayerVisit
	return visit.visit_id if visit != null else ""

func enforces_inactivity_timeout(peer_id: int) -> bool:
	var visit := _peers.get(peer_id) as PlayerVisit
	return visit == null or not visit.connected or visit.enforce_inactivity_timeout

## Verified current incarnations, including preparation before roster publication.
func peers_for_client(user_id: String, client_id: String, visit_id: String = "") -> Array[int]:
	var peers: Array[int] = []
	for visit: PlayerVisit in _peers.values():
		if _current(visit) and visit.player.user_id == user_id and visit.player.client_instance_id == client_id and (visit_id.is_empty() or visit.visit_id == visit_id):
			peers.append(visit.player.peer_id)
	return peers

# Keep one original Visit available for source retirement while the authoritative
# return request is in flight. Transport departure still drops the peer immediately.
func _hold_room_return(peer_id: int, visit_id: String) -> PlayerVisit:
	var visit: PlayerVisit = _peers.get(peer_id)
	if visit == null or visit.visit_id != visit_id or visit.return_pending or visit.busy or visit.transfer_owned or visit.blocked or not accepting(): return null
	visit.return_pending = true
	return visit

func _held_departed_return(peer_id: int, visit_id: String) -> bool:
	var visit: PlayerVisit = _visits.get(visit_id)
	return visit != null and _current(visit) and visit.return_pending and not visit.connected and visit.player.peer_id == peer_id

func _release_room_return(visit: PlayerVisit) -> void:
	if not _current(visit): return
	visit.return_pending = false
	if not visit.connected and not _settle_terminal(visit): _close.call_deferred(visit)

func depart(peer_id: int) -> void:
	var visit := _peers.get(peer_id) as PlayerVisit
	if visit == null:
		return
	visit.connected = false
	_release_peer(visit)
	if not visit.busy and not visit.transfer_owned:
		_close.call_deferred(visit)

func unavailable(visit_id: String, state: String) -> void:
	var visit := _visits.get(visit_id) as PlayerVisit
	if visit == null:
		return
	visit.terminal_observed = visit.terminal_observed or state in ["CLOSED", "EXPIRED"]
	# Unattached admissions have no game state to save. Let terminal backend
	# confirmation settle the cleanup even if it raced the CLOSING report.
	var current_peer: bool = _peers.get(visit.player.peer_id) == visit
	visit.blocked = true
	visit.connected = false
	_release_peer(visit)
	if current_peer:
		_runtime._world_player_unavailable(visit.player.peer_id, visit.visit_id)
	_settle_terminal(visit)

func _terminal_preparation(visit_id: String) -> bool:
	var visit: PlayerVisit = _visits.get(visit_id)
	return visit != null and _current(visit) and visit.busy and not visit.transfer_owned and visit.terminal_observed

func _settle_terminal(visit: PlayerVisit) -> bool:
	# Runtime rejection also marks local Visits EXPIRED. It is not a receipt.
	if not _save_owner_current(visit):
		return false
	if _runtime.world_visit_state(visit.visit_id) in ["CLOSED", "EXPIRED"]:
		visit.terminal_observed = true
	if visit.busy or visit.transfer_owned or visit.return_pending or visit.connected or not visit.terminal_observed:
		return false
	# Backend expiry is not a save receipt. Only already-confirmed game work
	# (or an orphan with none) and independently sealed writes release this owner.
	if visit.save_required and (_has_persistence or _player_save_bound) and not visit.game_saved:
		# Only SDK persistence can prove it has no work. Never run a game
		# callback after a terminal report or turn its failure into success.
		if visit.save_attempted or _player_save_bound or not _discard_unwritten.is_valid():
			return false
		if not _discard_unwritten.call(visit.visit_id):
			return false
		visit.save_required = false
	if not _runtime._world_visit_writes_confirmed(visit.visit_id).ok or not _save_owner_current(visit):
		return false
	_visits.erase(visit.visit_id)
	return true

func drain(command: DrainCommand) -> void:
	if _retired or _drain != null or command == null:
		return
	if command.runtime_id != str(_runtime.context.get("runtime_id", "")) or command.runtime_epoch != int(_runtime.context.get("runtime_epoch", 0)):
		return
	_drain = command.copy()
	if _drain == null: return
	_drain_started_ms = Time.get_ticks_msec()
	var seconds_left := _drain._deadline_seconds - Time.get_unix_time_from_system()
	_drain_deadline_ms = _drain_started_ms + maxi(0, int(seconds_left * 1000))
	_runtime._limit_world_writes(_drain_deadline_ms)
	_drain_event("session_entered")
	_runtime.world_quiescing.emit()
	# Revoke gameplay before signals or asynchronous work can reenter admission.
	for visit: PlayerVisit in _visits.values():
		visit.connected = false
	_peers.clear()
	_runtime._retire_world_players()
	for visit: PlayerVisit in _visits.values():
		if not visit.busy:
			_close.call_deferred(visit)

func _current(visit: PlayerVisit) -> bool:
	return not _retired and visit.generation == _generation and _visits.get(visit.visit_id) == visit

func _release_peer(visit: PlayerVisit) -> void:
	if _peers.get(visit.player.peer_id) == visit:
		_peers.erase(visit.player.peer_id)

func _invoke(callback: Callable, visit: PlayerVisit) -> SdkDataResult:
	if not callback.is_valid():
		return _error("WORLD_PERSISTENCE_UNAVAILABLE")
	var result: Variant = await callback.call(PlatformPlayer.from_wire(visit.player.to_wire()), visit.visit_id)
	return result if result is SdkDataResult else _error("WORLD_PERSISTENCE_RESULT_INVALID")

func _phase(visit: PlayerVisit, state: String) -> SdkDataResult:
	var deadline := Time.get_ticks_msec() + ACTIVE_CONFIRMATION_MS
	var attempts := 0
	var retry_at := 0
	while _current(visit) and not visit.blocked and Time.get_ticks_msec() < deadline:
		if state == "ACTIVE" and (not visit.connected or not accepting()):
			return _error("WORLD_PLAYER_DEPARTED")
		if Time.get_ticks_msec() < retry_at:
			await get_tree().process_frame
			continue
		var result: SdkDataResult = await _runtime._transition_world_visit(visit.visit_id, state, deadline)
		if not _current(visit):
			return _error("WORLD_SESSION_RETIRED")
		if state == "ACTIVE" and (visit.blocked or not visit.connected or not accepting()):
			return _error("WORLD_PLAYER_DEPARTED")
		if Time.get_ticks_msec() >= deadline:
			break
		if result.ok:
			return result
		if result.error.code == "WORLD_VISIT_REPORT_IN_PROGRESS":
			await get_tree().process_frame
			continue
		if state == "ACTIVE":
			attempts += 1
			result.error.details["attempt"] = attempts
			if not result.error.retryable or attempts >= ACTIVE_MAX_ATTEMPTS:
				return result
			retry_at = Time.get_ticks_msec() + ACTIVE_BACKOFF_MS[attempts - 1]
			SdkLog.event(SdkLog.Level.WARN, "world", result.error.to_wire(), "WORLD_VISIT_ACTIVATION_RETRY ")
		elif result.error.code != "WORLD_VISIT_STATE_CONFLICT":
			return result
		await get_tree().process_frame
	return _error("WORLD_VISIT_TRANSITION_UNCONFIRMED")

func _close(visit: PlayerVisit) -> void:
	if not _save_owner_current(visit) or visit.busy or visit.blocked or visit.connected or visit.transfer_owned or visit.return_pending:
		return
	visit.busy = true
	if not visit.ordinary_close_logged:
		visit.ordinary_close_logged = true
		SdkLog.event(SdkLog.Level.INFO, "world", {"event": "world_player_exit", "stage": "ordinary_close_started",
			"visit_id": visit.visit_id, "monotonic_us": Time.get_ticks_usec()})
	var result := SdkDataResult.success()
	if not visit.game_saved:
		_visit_stage(visit, "closing_started")
		result = await _phase(visit, "CLOSING")
	if not _current(visit):
		return
	_visit_stage(visit, "closing_returned", result)
	if result.ok and not visit.game_saved:
		_visit_stage(visit, "player_save_started")
		if visit.save_required: result = await _save_player(visit)
		if not _current(visit):
			return
		_visit_stage(visit, "player_save_returned", result)
		visit.game_saved = result.ok
		# Retrying a game callback could repeat a non-idempotent mutation. Failed
		# or unknown persistence blocks successful closure/ACK for this owner.
		if not result.ok:
			visit.blocked = true
	if result.ok:
		_visit_stage(visit, "writes_confirmation_started")
		result = _runtime._world_visit_writes_confirmed(visit.visit_id)
		_visit_stage(visit, "writes_confirmation_returned", result)
	if result.ok:
		_visit_stage(visit, "closed_started")
		result = await _phase(visit, "CLOSED") if _save_owner_current(visit) else _error("WORLD_SESSION_RETIRED")
	if not _current(visit):
		return
	if result.ok and not _runtime._world_runtime_authorized():
		result = _error("WORLD_SESSION_RETIRED")
	_visit_stage(visit, "close_returned", result)
	visit.busy = false
	if result.ok:
		_visits.erase(visit.visit_id)
	elif _settle_terminal(visit):
		return
	else:
		_runtime.world_session_failed.emit(result.copy())

func _process(_delta: float) -> void:
	if _retired or Time.get_ticks_msec() < _retry_at:
		return
	_retry_at = Time.get_ticks_msec() + 1000
	for visit: PlayerVisit in _visits.values():
		if _settle_terminal(visit): continue
		if not visit.connected and not visit.busy and not visit.blocked and not visit.transfer_owned:
			_close.call_deferred(visit)
	if _drain != null: _observe_drain_wait()
	if _drain != null and _visits.is_empty() and _admissions == 0 and not _drain_busy and not _drain_blocked:
		_finish_drain()

func _drain_current(generation: int, operation_id: String, save_generation: int = -1) -> bool:
	return not _retired and generation == _generation and not _runtime.is_transport_retired() \
		and _drain != null and _drain.operation_id == operation_id \
		and _drain.runtime_id == str(_runtime.context.get("runtime_id", "")) \
		and _drain.runtime_epoch == int(_runtime.context.get("runtime_epoch", 0)) \
		and (save_generation < 0 or save_generation == _runtime._world_shared_save_generation)

# Only a command accepted by World control for this live incarnation owns shutdown.
func _owns_listener_shutdown() -> bool:
	if _drain == null or not _drain_current(_generation, _drain.operation_id) or Time.get_ticks_msec() >= _drain_deadline_ms:
		return false
	return _runtime._world_control != null and _runtime._world_control._owns_drain(_drain)

func _drain_in_budget() -> bool:
	if Time.get_ticks_msec() < _drain_deadline_ms: return true
	_drain_blocked = true
	_drain_event("deadline_reached", _error("WORLD_DRAIN_DEADLINE"))
	return false

# The result writer awaits its own final close after ACK. Revalidate the
# active operation at publication; a successful earlier save is not a lease.
func _validate_drain_publication(operation_id: String) -> SdkDataResult:
	# Retained advanced standalone finish calls have no managed DRAIN owner.
	if _drain == null: return SdkDataResult.success()
	if not _drain_current(_generation, operation_id):
		return _error("CONNECTION_CANCELLED")
	if not _drain_in_budget(): return _error("WORLD_DRAIN_DEADLINE")
	return SdkDataResult.success()

func _finish_drain() -> void:
	if not _drain_current(_generation, _drain.operation_id) or not _drain_in_budget(): return
	_drain_busy = true
	var generation := _generation
	var save_generation: int = _runtime._world_shared_save_generation
	var operation_id := _drain.operation_id
	_drain_event("persistence_started")
	var result: SdkDataResult = await _runtime._close_world_persistence()
	if not _drain_current(generation, operation_id, save_generation):
		return
	_drain_event("persistence_returned", result)
	if not result.ok:
		_drain_blocked = not result.error.retryable
		_retry_at = Time.get_ticks_msec() + 1000
	else:
		if not _drain_in_budget():
			_drain_busy = false
			return
		_drain_event("ack_started")
		result = await _runtime.acknowledge_world_drain(operation_id)
		if not _drain_current(generation, operation_id, save_generation):
			return
		_drain_event("ack_returned", result)
		if result.ok and _drain_in_budget():
			_drain_event("result_started")
			result = await _runtime.finish_match({"drain_operation_id": operation_id, "outcome": "drained"}, "world_drained")
			if not _drain_current(generation, operation_id, save_generation):
				return
			_drain_event("result_returned", result)
			# Completion is terminal locally. Runtime Host still owns delivery of
			# the result and drained callback; this is not a provider release receipt.
			_drain_blocked = true
	_drain_busy = false
	if not result.ok:
		_runtime.world_session_failed.emit(result.copy())

func _visit_stage(visit: PlayerVisit, stage: String, result: SdkDataResult = null) -> void:
	visit.phase = stage
	if _drain != null: _drain_event(stage, result, {"visit_id": visit.visit_id})

func _drain_event(stage: String, result: SdkDataResult = null, values: Dictionary = {}) -> void:
	if _drain == null or _retired: return
	var record := {"stage": stage, "operation_id": _drain.operation_id, "runtime_id": _drain.runtime_id,
		"runtime_epoch": _drain.runtime_epoch, "deadline": _drain.deadline,
		"elapsed_ms": Time.get_ticks_msec() - _drain_started_ms}
	record.merge(values)
	if result != null:
		record["ok"] = result.ok
		record["code"] = result.error.code if result.error != null else ""
	SdkLog.event(SdkLog.Level.WARN if result != null and not result.ok else SdkLog.Level.INFO, "world", record, "WORLD_DRAIN_DIAGNOSTIC ")

func _observe_drain_wait() -> void:
	# At most one snapshot per existing one-second cleanup tick, and only on
	# state change. A save already running before DRAIN retains its phase here.
	if not SdkLog.is_enabled(SdkLog.Level.INFO, "world"): return
	var phases: Dictionary[String, int] = {}
	var busy := 0
	var blocked := 0
	var transfer_owned := 0
	for visit: PlayerVisit in _visits.values():
		phases[visit.phase] = int(phases.get(visit.phase, 0)) + 1
		if visit.busy: busy += 1
		if visit.blocked: blocked += 1
		if visit.transfer_owned: transfer_owned += 1
	var snapshot := {"visits": _visits.size(), "busy_visits": busy, "blocked_visits": blocked,
		"transfer_owned_visits": transfer_owned, "visit_phases": phases, "admissions": _admissions,
		"drain_busy": _drain_busy, "drain_blocked": _drain_blocked}
	if snapshot == _last_drain_wait: return
	_last_drain_wait = snapshot
	_drain_event("wait_state", null, snapshot)

func _error(code: String) -> SdkDataResult:
	return SdkDataResult.failure(code, code)

func retire_for_transfer(peer_id: int, visit_id: String) -> bool:
	var visit: PlayerVisit = _visits.get(visit_id)
	if visit == null or visit.visit_id != visit_id or visit.busy or not _current(visit): return false
	if visit.player.peer_id != peer_id: return false
	visit.transfer_owned = true
	visit.connected = false
	_release_peer(visit)
	# The transfer owns the close receipt; ordinary depart/drain cannot run
	# the game save callback again for this incarnation.
	_visits.erase(visit_id)
	if not visit.prepare_finished: _retired_preparations[visit_id] = visit
	return true

func identity_for_visit(visit_id: String) -> PlatformPlayer:
	var visit: PlayerVisit = _visits.get(visit_id)
	return PlatformPlayer.from_wire(visit.player.to_wire()) if visit != null and _current(visit) else null

func entry_for_visit(visit_id: String) -> WorldEntryContext:
	var visit: PlayerVisit = _visits.get(visit_id)
	if visit == null or not _current(visit) or visit.entry_context == null: return null
	return visit.entry_context.copy()

func preparation_quiesced(visit_id: String) -> bool:
	var visit: PlayerVisit = _visits.get(visit_id, _retired_preparations.get(visit_id))
	# A bounded read can finish before prepare_player releases the Visit, or
	# finish after its caller has timed out. Both must settle before cleanup.
	return visit == null or (visit.prepare_finished and not (visit.transfer_owned and visit.busy))

# Sample before begin_transfer_close takes ownership of a source. An arrival
# keeps its transfer until ACTIVE, even if the peer has already gone away.
func _pending_transfer_arrival(visit_id: String, transfer_id: String) -> bool:
	var visit: PlayerVisit = _visits.get(visit_id)
	return visit != null and _current(visit) and visit.transfer_owned and visit.entry_context != null \
		and not transfer_id.is_empty() and visit.entry_context.transfer_id == transfer_id

func transfer_save(visit_id: String, close_current: Callable = Callable()) -> SdkDataResult:
	var visit: PlayerVisit = _visits.get(visit_id)
	if visit == null or not _save_owner_current(visit, close_current): return _error("WORLD_VISIT_RETIRED")
	if visit.game_saved: return SdkDataResult.success()
	if visit.transfer_save_started:
		return visit.transfer_save_result.copy() if visit.transfer_save_result != null else _error("WORLD_SAVE_IN_PROGRESS")
	visit.transfer_save_started = true
	var result := await _save_player(visit, close_current)
	if not _save_owner_current(visit, close_current): return _error("WORLD_SESSION_RETIRED")
	visit.transfer_save_result = result.copy()
	visit.game_saved = result.ok
	return result

# Only sampled after a rejected freeze, before control returns to the event loop.
func _freeze_rejection_state(visit_id: String) -> String:
	var visit: PlayerVisit = _visits.get(visit_id)
	if visit == null: return "visit_absent"
	if visit.busy: return "visit_busy_" + visit.phase
	return "freeze_rejected"

func begin_transfer_close(peer_id: int, visit_id: String) -> bool:
	var visit: PlayerVisit = _visits.get(visit_id)
	if visit == null or visit.player.peer_id != peer_id or visit.busy or not _current(visit): return false
	visit.transfer_owned = true
	return true

func _exit_tree() -> void:
	retire()
