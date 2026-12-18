extends Node

signal visit_unavailable(visit_id: String, state: String)
signal visit_state_changed(visit_id: String, state: String)

const MAX_ACTIVE := 64
const MAX_CLOSED := 128
var heartbeat_seconds: float = 5.0
var _request: Callable
var _binding: RuntimeBinding
var _visits: Dictionary[String, WorldVisit] = {}
var _room_seats: Dictionary[String, int] = {}
var _released_seats: Dictionary[String, bool] = {}
var _seat_reports_supported := false
var _busy: bool = false
var _elapsed: float = 0.0
var _generation: int = 0
var _authority_rejected: bool = false
var _activation_deadlines: Dictionary[String, int] = {}
var _retired_visits: Dictionary[String, bool] = {}

func configure(request: Callable, binding: RuntimeBinding) -> void:
	# Replacement retires the old gate before allowing a new report. A stale
	# completion must never release a gate acquired by the replacement context.
	_request = request
	_binding = binding.copy() if binding != null else null
	_visits.clear()
	_room_seats.clear()
	_released_seats.clear()
	_seat_reports_supported = false
	_activation_deadlines.clear()
	_retired_visits.clear()
	_authority_rejected = false
	_generation += 1
	_busy = false
	_elapsed = 0.0

func register_visit(admission: Dictionary) -> SdkDataResult:
	if _authority_rejected:
		return _error("WORLD_VISIT_AUTHORITY_REJECTED")
	var candidate := WorldVisit.from_admission(admission)
	if candidate == null: return _error("WORLD_VISIT_INVALID")
	var visit_id := candidate.visit_id
	if _visits.has(visit_id):
		return SdkDataResult.from_wire({"ok": true, "data": _visits[visit_id].to_wire()})
	var active: int = 0
	var closed: Array = []
	for key: String in _visits:
		if _visits[key].state in ["CLOSED", "EXPIRED"] and _visits[key].pending == null:
			closed.append(key)
		else:
			active += 1
	if active >= MAX_ACTIVE:
		return _error("WORLD_VISIT_CAPACITY")
	while closed.size() > MAX_CLOSED:
		var retired_id: String = closed.pop_front()
		_visits.erase(retired_id)
		_retired_visits.erase(retired_id)
	_visits[visit_id] = candidate
	return SdkDataResult.from_wire({"ok": true, "data": _visits[visit_id].to_wire()})

func transition(visit_id: String, state: String, deadline_ms: int = 0) -> SdkDataResult:
	if _retired_visits.has(visit_id): return _error("WORLD_VISIT_RETIRED")
	if not _visits.has(visit_id) or state not in ["ACTIVE", "CLOSING", "CLOSED"]:
		return _error("WORLD_VISIT_INVALID")
	var visit: WorldVisit = _visits[visit_id]
	if visit.state == "CLOSED" and state == "CLOSED":
		return SdkDataResult.from_wire({"ok": true, "data": visit.to_wire()})
	if visit.state in ["CLOSED", "EXPIRED"] or (visit.desired in ["CLOSING", "CLOSED"] and state == "ACTIVE"):
		return _error("WORLD_VISIT_CLOSED")
	if visit.desired != "CLOSED":
		visit.desired = state
	if state == "ACTIVE" and deadline_ms > 0:
		_activation_deadlines[visit_id] = deadline_ms
	elif state != "ACTIVE":
		_activation_deadlines.erase(visit_id)
	if _busy:
		return _error("WORLD_VISIT_REPORT_IN_PROGRESS")
	# An unacknowledged prior phase must be replayed unchanged before advancing.
	for _attempt: int in range(2):
		if visit.state == state and visit.pending == null:
			_activation_deadlines.erase(visit_id)
			return SdkDataResult.from_wire({"ok": true, "data": visit.to_wire()})
		var result: SdkDataResult = await _send([visit_id], deadline_ms)
		if not result.ok:
			return result
		if visit.state == state and visit.pending == null:
			return SdkDataResult.from_wire({"ok": true, "data": visit.to_wire()})
		if visit.desired != state:
			return _error("WORLD_VISIT_STATE_CONFLICT")
	return _error("WORLD_VISIT_STATE_CONFLICT")

func hold_room_seat(id: String, until_ms: int) -> void:
	if visit_state(id) == "ACTIVE" and not _room_seats.has(id):
		_room_seats[id] = until_ms

func release_room_seat(id: String) -> void:
	if _room_seats.erase(id): _released_seats[id] = true

func flush() -> SdkDataResult:
	var ids: Array = []
	for visit_id: String in _visits:
		var visit: WorldVisit = _visits[visit_id]
		# The admission owner alone retries an unconfirmed activation. Other
		# Visits keep their heartbeat while that owner waits/backoffs.
		if visit.state not in ["CLOSED", "EXPIRED"] and not _activation_deadlines.has(visit_id):
			ids.append(visit_id)
	return await _send(ids)

func visit_state(visit_id: String) -> String:
	return _visits[visit_id].state if _visits.has(visit_id) else ""

func retire_visit(visit_id: String) -> void:
	if not _visits.has(visit_id): return
	_retired_visits[visit_id] = true
	_activation_deadlines.erase(visit_id)
	_visits[visit_id].state = "CLOSED"
	_visits[visit_id].desired = "CLOSED"

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= heartbeat_seconds and not _busy and not _visits.is_empty():
		_elapsed = 0.0
		flush.call_deferred()

func _send(ids: Array, deadline_ms: int = 0) -> SdkDataResult:
	if _busy:
		return _error("WORLD_VISIT_REPORT_IN_PROGRESS")
	if ids.is_empty() and (_released_seats.is_empty() or not _seat_reports_supported):
		if not _seat_reports_supported and not _busy: _released_seats.clear()
		return SdkDataResult.from_wire({"ok": true, "data": {"reports": []}})
	if not _request.is_valid() or _binding == null:
		return _error("WORLD_VISIT_UNAVAILABLE")
	var timeout_seconds := 0.0
	if deadline_ms > 0:
		timeout_seconds = float(deadline_ms - Time.get_ticks_msec()) / 1000.0
		if timeout_seconds <= 0.0:
			return _error("WORLD_VISIT_TRANSITION_UNCONFIRMED")
	var reports: Array = []
	for visit_id: String in ids:
		var visit: WorldVisit = _visits[visit_id]
		if visit.pending == null:
			visit.pending = VisitReport.create(visit_id, visit.sequence + 1, visit.desired)
			if visit.desired == "CLOSING": visit.pending.room_seat_until_ms = _room_seats.get(visit_id, 0)
		reports.append(visit.pending.to_wire())
	var payload: Dictionary = _binding.to_wire()
	payload["reports"] = reports
	var released := _released_seats.keys().slice(0, 64)
	if not released.is_empty(): payload["released_room_seats"] = released
	_busy = true
	var generation: int = _generation
	var result: SdkDataResult = await _request.call(payload, timeout_seconds)
	if generation != _generation:
		return _error("WORLD_VISIT_CONTEXT_CHANGED")
	# Release the current request before any response validation/error return.
	_busy = false
	if not result.ok:
		var failure: SdkError = result.error
		if failure != null:
			var status: int = failure.http_status
			if status in [401, 403] or (status == 409 and failure.reason == "RUNTIME_FENCED"):
				_reject_authority()
		return result
	var data: Variant = result.data
	if not (data is Dictionary) or not (data.get("reports") is Array):
		return _error("WORLD_VISIT_RESPONSE_INVALID")
	var observed: Dictionary[String, VisitReport] = {}
	for raw: Variant in data.reports:
		var report := VisitReport.from_wire(raw)
		if report == null or report.visit_id not in ids or observed.has(report.visit_id):
			return _error("WORLD_VISIT_RESPONSE_INVALID")
		var visit: WorldVisit = _visits[report.visit_id]
		var pending_sequence := visit.pending.sequence
		if (not report.terminal() and report.sequence != pending_sequence) or report.sequence > pending_sequence or report.sequence < visit.sequence:
			return _error("WORLD_VISIT_RESPONSE_INVALID")
		observed[report.visit_id] = report
	if observed.size() != reports.size():
		return _error("WORLD_VISIT_RESPONSE_INVALID")
	_seat_reports_supported = data.get("room_seats_supported", false) == true
	for id: String in released: _released_seats.erase(id)
	var transitions: Array[VisitReport] = []
	for visit_id: String in ids:
		var visit: WorldVisit = _visits[visit_id]
		if _retired_visits.has(visit_id):
			visit.pending = null
			continue
		if visit.state != observed[visit_id].state:
			transitions.append(observed[visit_id])
		visit.sequence = observed[visit_id].sequence
		visit.state = observed[visit_id].state
		visit.pending = null
		if visit.state != "PREPARING":
			_activation_deadlines.erase(visit_id)
		if visit.state in ["CLOSED", "EXPIRED"]:
			visit.desired = visit.state
		elif visit.state == "CLOSING" and visit.desired in ["PREPARING", "ACTIVE"]:
			visit.desired = "CLOSING"
	# Apply the entire response before consumers react to a confirmed transition.
	for changed: VisitReport in transitions:
		visit_state_changed.emit(changed.visit_id, changed.state)
		if changed.state in ["CLOSED", "EXPIRED"]:
			visit_unavailable.emit(changed.visit_id, changed.state)
	return result

func _reject_authority() -> void:
	_authority_rejected = true
	_activation_deadlines.clear()
	var invalidated: Array[String] = []
	# Finalize all states before notifying consumers, which may disconnect peers.
	for visit_id: String in _visits:
		var visit: WorldVisit = _visits[visit_id]
		if visit.state in ["CLOSED", "EXPIRED"]:
			continue
		visit.state = "EXPIRED"
		visit.desired = "EXPIRED"
		visit.pending = null
		invalidated.append(visit_id)
	for visit_id: String in invalidated:
		visit_state_changed.emit(visit_id, "EXPIRED")
		visit_unavailable.emit(visit_id, "EXPIRED")

func _error(code: String) -> SdkDataResult:
	return SdkDataResult.from_wire({"ok": false, "error": {"code": code, "message": code}})
