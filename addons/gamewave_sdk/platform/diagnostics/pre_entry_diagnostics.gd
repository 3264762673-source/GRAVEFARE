extends RefCounted
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## Passive owner of pre-countdown observations. No gameplay or retry decisions.
const Probe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
const DiagnosticCodes := preload("res://addons/gamewave_sdk/platform/contracts/connection/connection_diagnostic_codes.gd")
const BrowserTiming := preload("res://addons/gamewave_sdk/platform/diagnostics/browser_http_timing.gd")
const MAX_BUFFERED_RECORDS := 128
const TERMINAL_REASONS := ["ok", "failed", "cancelled", "superseded", "other"]
const EVENTS := ["identity_established", "lobby_connect_started", "lobby_reconnect_started", "lobby_reconnect_finished", "lobby_control_diagnostic", "sdk_state_changed", "room_created", "room_joined", "room_left", "app_resume_finished"]

class Attempt extends RefCounted:
	var probe: RefCounted
	var owner := ""
	var login_owner := ""
	var terminal := false
	var records: Array[Dictionary] = []
	var dropped := 0

class RequestObservation extends RefCounted:
	var probe: RefCounted
	var attempt: Attempt
	var owner := ""
	var url := ""
	var response_id := ""
	var operation := ""
	var terminal := false

var _telemetry: WeakRef
var _identity: Callable
var _attempt: Attempt
var _runtime_snapshot: Dictionary
var _tree: WeakRef

func _init(telemetry: Object = null, identity: Callable = Callable(), tree: SceneTree = null) -> void:
	if is_instance_valid(telemetry): _telemetry = weakref(telemetry)
	_identity = identity
	if tree != null: _tree = weakref(tree)
	_runtime_snapshot = BrowserTiming.page_snapshot()
	_runtime_snapshot.merge({"event": "sdk_entry_phase", "schema_version": 2, "operation": "pre_countdown_entry", "stage": "sdk_runtime_ready", "monotonic_us": Time.get_ticks_usec()}, true)
	_runtime_snapshot["level"] = "DEBUG"
	SdkLog.event(SdkLog.Level.DEBUG, "entry", _runtime_snapshot)

static func operation(path: String) -> String:
	var clean := path.get_slice("?", 0).trim_suffix("/")
	if clean == "/v1/realtime/sessions": return "login"
	if clean == "/v1/realtime/socket-tickets": return "socket_ticket"
	if clean == "/v1/games": return "game_catalog"
	var parts := clean.trim_prefix("/").split("/")
	if parts.size() == 5 and parts[0] == "v1" and parts[1] == "realtime" and parts[2] == "sessions" and parts[4] == "renew": return "login_renew"
	if parts.size() == 4 and parts[0] == "v1" and parts[1] == "games" and parts[3] == "multiplayer-profile": return "multiplayer_profile"
	if parts.size() == 4 and parts[0] == "v1" and parts[1] == "games" and parts[3] == "lobbies": return "lobby_list"
	if parts.size() == 3 and parts[0] == "v1" and parts[1] == "lobbies": return "lobby_snapshot"
	if parts.size() in [4, 5] and parts[0] == "v1" and parts[1] == "games" and parts[3] == "game-config" and (parts.size() == 4 or parts[4] == "history"): return "game_config"
	return ""

func _owner() -> String:
	var value: Variant = _identity.call() if _identity.is_valid() else null
	return value if value is String and Probe.safe_id(value) else ""

func scope() -> Dictionary:
	var value := {"realtime_session_id": _owner()}
	if _attempt != null and not _attempt.terminal: value["entry_attempt_id"] = _attempt.probe.trace_id
	return value

## Read-only child correlation for the optional host entry observer. The existing
## attempt keeps its original lifetime, terminal and upload semantics.
func observation_attempt_id(since_usec: int = 0) -> String:
	return _attempt.probe.trace_id if _attempt != null and _attempt.probe._started >= since_usec else ""


func begin_attempt(context: Dictionary = {}) -> Attempt:
	if _attempt != null and not _attempt.terminal: finish_attempt(_attempt, "superseded")
	var next := Attempt.new()
	next.owner = _owner()
	next.probe = Probe.new("pre_countdown_entry", context, null, true)
	if _tree != null: next.probe.attach_frames(_tree.get_ref())
	next.probe.bind({"entry_attempt_id": next.probe.trace_id, "realtime_session_id": next.owner})
	var snapshot := _runtime_snapshot.duplicate(true)
	snapshot["entry_attempt_id"] = next.probe.trace_id
	_buffer(next, snapshot)
	_attempt = next
	return next

func finish_attempt(attempt: Attempt, reason: String) -> void:
	if attempt == null or attempt.terminal: return
	attempt.terminal = true
	attempt.probe.finish(DiagnosticCodes.failure_reason(reason, TERMINAL_REASONS))
	for record: Dictionary in attempt.probe.captured_records: _buffer(attempt, record)
	_flush.call_deferred(attempt)

func cancel_current() -> void:
	finish_attempt(_attempt, "cancelled")

func observe_event(event: Dictionary) -> void:
	if _attempt == null or _attempt.terminal: return
	var kind := str(event.get("type", ""))
	if kind not in EVENTS: return
	var properties: Dictionary = event.get("properties", {})
	_attempt.probe.mark(kind, {"state": properties.get("state", ""), "reason": properties.get("stage", "")})

func begin_request(path: String, url: String, request_id: String) -> RequestObservation:
	var kind := operation(path)
	if kind.is_empty(): return null
	var observation := RequestObservation.new()
	observation.operation = kind
	observation.owner = _owner()
	observation.url = url
	observation.attempt = _attempt if _attempt != null and not _attempt.terminal else null
	observation.probe = Probe.new(kind, scope(), null, true)
	observation.probe.mark("dispatch", {"http_request_id": request_id, "transport_kind": "browser_http" if OS.has_feature("web") else "native_http"})
	return observation

func decoded(observation: RequestObservation, envelope: Variant) -> void:
	if observation == null or observation.terminal or not envelope is Dictionary: return
	var trace: Variant = envelope.get("trace_id")
	if trace is String and Probe.safe_id(trace):
		observation.response_id = trace
		observation.probe.mark("response_correlated", {"response_trace_id": trace})
	# Only the successful login's own packet can bind a pre-auth buffer. A later
	# identity must never inherit it merely because credentials became available.
	if observation.operation == "login" and envelope.get("code", -1) == 0 and envelope.get("data") is Dictionary:
		var sid: Variant = envelope.data.get("realtime_session_id")
		if sid is String and Probe.safe_id(sid):
			observation.owner = sid
			observation.probe.bind({"realtime_session_id": sid})
			if observation.attempt != null: observation.attempt.login_owner = sid

func begin_command(kind: String) -> RequestObservation:
	if kind not in ["lobby_create", "lobby_join", "lobby_leave", "match_play", "resync_request"]: return null
	var observation := RequestObservation.new()
	observation.operation = kind
	observation.owner = _owner()
	observation.attempt = _attempt if _attempt != null and not _attempt.terminal else null
	observation.probe = Probe.new(kind, scope(), null, true)
	return observation

func finish_command(observation: RequestObservation, reason: String, status: int) -> void:
	if observation == null or observation.terminal: return
	observation.terminal = true
	observation.probe.finish(DiagnosticCodes.failure_reason(reason, TERMINAL_REASONS), {"result_status": status, "transport_kind": "lobby_control"})
	_deliver.call_deferred(observation, observation.probe.captured_records.duplicate(true))

func finish_request(observation: RequestObservation, reason: String, status: int) -> void:
	if observation == null or observation.terminal: return
	observation.terminal = true
	observation.probe.finish(DiagnosticCodes.failure_reason(reason, TERMINAL_REASONS), {"http_status": status})
	# Deferred once so ResourceTiming's response-end publication can catch up
	# with HTTPRequest's synchronous completion; no retry/poll of the request.
	_finish_browser.call_deferred(observation)

func _finish_browser(observation: RequestObservation) -> void:
	if observation.response_id.is_empty():
		for record: Dictionary in observation.probe.captured_records:
			if record.get("response_trace_id") is String and Probe.safe_id(record.response_trace_id): observation.response_id = record.response_trace_id
	var browser := BrowserTiming.sample(observation.url, observation.response_id)
	observation.url = ""
	browser.merge({"event": "sdk_entry_phase", "schema_version": 2, "operation": observation.operation,
		"stage": "browser_http_resource", "diagnostic_trace_id": observation.probe.trace_id,
		"response_trace_id": observation.response_id, "realtime_session_id": observation.owner,
		"monotonic_us": Time.get_ticks_usec()}, true)
	if observation.attempt != null: browser["entry_attempt_id"] = observation.attempt.probe.trace_id
	browser["level"] = "DEBUG"
	SdkLog.event(SdkLog.Level.DEBUG, "entry", browser)
	var records: Array[Dictionary] = observation.probe.captured_records.duplicate(true)
	records.append(browser)
	_deliver(observation, records)

func _deliver(observation: RequestObservation, records: Array[Dictionary]) -> void:
	if observation.attempt != null:
		for record: Dictionary in records: _buffer(observation.attempt, record)
		if observation.attempt.terminal: _flush(observation.attempt)
	else:
		_upload(records, observation.owner)

func _buffer(attempt: Attempt, record: Dictionary) -> void:
	if attempt.records.size() >= MAX_BUFFERED_RECORDS:
		attempt.dropped += 1
		return
	attempt.records.append(record)

func _flush(attempt: Attempt) -> void:
	var expected := attempt.owner if not attempt.owner.is_empty() else attempt.login_owner
	var records := attempt.records
	attempt.records = []
	if attempt.dropped > 0:
		var dropped := {"event": "sdk_entry_phase", "stage": "diagnostic_buffer_dropped", "dropped_events": attempt.dropped, "entry_attempt_id": attempt.probe.trace_id}
		dropped["level"] = "WARN"
		SdkLog.event(SdkLog.Level.WARN, "entry", dropped)
		records.append(dropped)
		attempt.dropped = 0
	_upload(records, expected)

func _upload(records: Array[Dictionary], expected_owner: String) -> void:
	var sink: Object = _telemetry.get_ref() if _telemetry != null else null
	if expected_owner.is_empty() or expected_owner != _owner() or not is_instance_valid(sink) or not sink.has_method("record_event"):
		if not records.is_empty(): SdkLog.event(SdkLog.Level.DEBUG, "entry", {"event": "sdk_entry_phase", "stage": "diagnostic_upload_unavailable", "reason": "identity_unavailable_or_changed", "record_count": records.size()})
		return
	for record: Dictionary in records:
		# record_event can synchronously notify host listeners. Recheck ownership
		# for each record in case a listener replaces identity during the batch.
		if expected_owner != _owner():
			SdkLog.event(SdkLog.Level.DEBUG, "entry", {"event": "sdk_entry_phase", "stage": "diagnostic_upload_unavailable", "reason": "identity_changed_during_upload"})
			return
		var unavailable := _enqueue_failure(sink, record)
		if not unavailable.is_empty():
			SdkLog.event(SdkLog.Level.WARN, "entry", {"event": "sdk_entry_phase", "stage": "diagnostic_upload_unavailable", "reason": "telemetry_rejected", "submission_stage": "enqueue", "submission_reason": unavailable})
			return

## This receipt is local enqueue only, never HTTP acceptance or log visibility.
## Preserve the legacy sink contract; only the SDK's own typed sink exposes the
## structured result behind record_event's Boolean return value.
static func _enqueue_failure(sink: Object, record: Dictionary) -> String:
	if sink is PlatformTelemetry:
		var result: SdkDataResult = sink.submit({"event_name": "sdk_entry_phase", "payload": record.duplicate(true)})
		if not result.ok:
			match result.error.code:
				"TELEMETRY_UNSUPPORTED": return "provider_unavailable"
				"TELEMETRY_CLOSED": return "sink_closed"
			return "sink_rejected"
		if int(result.data.get("accepted", 0)) > 0: return ""
		if int(result.data.get("filtered", 0)) > 0: return "event_filtered"
		return "event_not_enqueued"
	var result: Variant = sink.call("record_event", "sdk_entry_phase", record)
	return "sink_rejected" if result is bool and not result else ""
