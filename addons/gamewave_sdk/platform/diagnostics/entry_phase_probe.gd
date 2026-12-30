extends RefCounted
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const DiagnosticCodes := preload("res://addons/gamewave_sdk/platform/contracts/connection/connection_diagnostic_codes.gd")

## Passive, bounded milestones. Never retains payloads, credentials or URLs.
const IDS := ["launch_id", "play_attempt_id", "game_id", "release_id", "game_session_id", "session_id", "runtime_id", "runtime_epoch", "connection_attempt_id", "connection_grant_id", "transport_trace_id", "peer_id", "visit_id", "transfer_id", "transfer_epoch", "entry_attempt_id", "realtime_session_id", "client_instance_id", "environment"]
const METRICS := ["http_status", "result_status", "result", "engine_error", "poll_count", "poll_cpu_us", "observed_status_us", "max_poll_call_us", "max_poll_gap_us", "max_frame_gap_us", "frame_sample_count", "request_call_us", "queue_ms", "connect_ms", "connection_reused", "response_trace_id", "command_event_id", "state", "ice_state", "gathering_state", "connection_state", "signaling_state", "peer_id", "sdp_type", "reason", "error_code", "request_index", "sleep_ms", "decode_us", "transport_kind", "http_request_id", "http_client_id", "connect_attempt", "connect_attempts", "connect_phase", "http_client_state", "tcp_state", "tls_state", "max_frame_wait_ms", "request_elapsed_ms", "request_dispatched", "transport_result"]
const LIMIT := 96
const HOST_CONTEXT_METRICS := ["host_started_wall_ms", "host_ready_received_wall_ms", "host_region_started_wall_ms", "host_region_finished_wall_ms", "host_context_sent_wall_ms", "bridge_ready_sent_wall_ms", "browser_context_received_wall_ms", "godot_context_received_wall_ms"]
# Completed spans may carry arbitrary backend failure codes without an HTTP
# status. Only known successful/retired outcomes are quiet in that case.
const QUIET_COMPLETION_REASONS := ["ok", "frame_unavailable", "already_started", "coalesced", "open", "connectable", "join_sent", "join_continuation_returned", "http_completed", "fallback", "cancelled", "caller_cancelled", "client_cancelled", "request_cancelled", "connection_cancelled", "auth_cancelled", "retired", "request_retired", "owner_retired", "superseded", "identity_changed", "generation_changed", "game_exit", "grant_replaced", "session_entry_closed", "tree_exit"]
const LOBBY_OPEN_METRICS := ["godot_open_monotonic_us", "max_frame_gap_start_us", "max_frame_gap_end_us", "max_poll_gap_start_us", "max_poll_gap_end_us", "browser_probe_available", "browser_socket_captured", "browser_visibility_changes", "browser_hidden_ms", "browser_max_frame_gap_ms", "browser_max_frame_gap_start_ms", "browser_max_frame_gap_end_ms", "browser_construct_perf_ms", "browser_open_perf_ms", "browser_open_event_ms", "browser_open_visibility", "browser_sample_perf_ms", "browser_sample_visibility", "browser_open_to_sample_ms"]
var captured_records: Array[Dictionary] = []
var _capture_records := false
var trace_id := ""
var _operation := ""
var _scope: Dictionary = {}
var _telemetry: WeakRef
var _attribution_generation := Vector2i.ZERO
var _started := Time.get_ticks_usec()
var _count := 0
var _dropped := 0
var _closed := false
var _request: WeakRef
var _tree: WeakRef
var _sampled := 0
var _last_status := 0
var _status_us: Dictionary = {}
var _max_gap := 0
var _samples := 0
var _frame_only := false
var _max_gap_start := 0
var _max_gap_end := 0

func _init(operation: String, scope: Dictionary = {}, telemetry: Object = null, capture_records := false) -> void:
	_capture_records = capture_records
	_operation = operation
	trace_id = "entrydiag_%d_%d_%d" % [OS.get_process_id(), get_instance_id(), _started]
	if is_instance_valid(telemetry) and telemetry.has_method("_entry_observation_ids"):
		bind(telemetry.call("_entry_observation_ids"))
	if is_instance_valid(telemetry) and telemetry.has_method("_entry_observation_generation"):
		_attribution_generation = telemetry.call("_entry_observation_generation")
	bind(scope)
	if is_instance_valid(telemetry): _telemetry = weakref(telemetry)
	mark("started")

static func safe_id(value: Variant) -> bool:
	if value is int: return true
	if not value is String or value.is_empty() or value.length() > 180: return false
	for ch: String in value:
		if not ch.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_.:-": return false
	return true

static func result_metrics(result: SdkResult, include_http_status := true) -> Dictionary:
	var metrics: Dictionary = {}
	if result == null: return metrics
	if include_http_status:
		metrics["http_status"] = result.status_code
	if not result.ok and result.error != null:
		metrics["error_code"] = DiagnosticCodes.error_code(result.error.code)
		if result.error.details.get("transport_result") is int:
			metrics["transport_result"] = result.error.details.transport_result
	return metrics

static func result_failure_reason(result: SdkResult) -> String:
	if result == null or result.error == null:
		return "failed"
	return DiagnosticCodes.error_code(result.error.code).to_lower()

func bind(scope: Dictionary) -> void:
	for key: String in IDS:
		if scope.has(key) and safe_id(scope[key]): _scope[key] = scope[key]

func active() -> bool:
	return not _closed and _count < LIMIT

func mark(stage: String, values: Dictionary = {}) -> void:
	if _closed: return
	if _count >= LIMIT and stage != "completed":
		_dropped += 1
		return
	_count += 1
	var record := _scope.duplicate()
	record.merge({"event": "sdk_entry_phase", "schema_version": 1, "diagnostic_trace_id": trace_id,
		"operation": _operation, "stage": stage, "monotonic_us": Time.get_ticks_usec(),
		"wall_time_unix_ms": int(Time.get_unix_time_from_system()*1000),
		"elapsed_us": Time.get_ticks_usec()-_started, "process_id": OS.get_process_id(), "dropped_events": _dropped}, true)
	for key: String in METRICS + LOBBY_OPEN_METRICS + HOST_CONTEXT_METRICS:
		var value: Variant = values.get(key)
		if key == "error_code":
			if value is String and not value.is_empty():
				record[key] = DiagnosticCodes.error_code(value)
		elif value is int or value is float or value is bool or safe_id(value): record[key] = value
	if OS.has_feature("web"):
		record["visibility"] = preload("res://addons/gamewave_sdk/platform/adapters/godot/web_visibility.gd").visibility()
	var level := _record_level(stage, record)
	record["level"] = SdkLog.level_name(level)
	if _capture_records: captured_records.append(record.duplicate(true))
	SdkLog.event(level, "entry", record)
	if _telemetry != null: _upload.call_deferred(_telemetry, record, _attribution_generation)

static func _record_level(stage: String, record: Dictionary) -> GameWaveLog.Level:
	# World preparation is investigated on dedicated servers where the default
	# project log level is INFO and there is no client telemetry sink. Keep the
	# unrelated high-volume entry observers at their existing DEBUG level.
	var world_join: bool = record.get("operation") == "server_join" and record.has("visit_id")
	var world_prepare: bool = record.get("operation") == "world_persistence_prepare" \
		or (record.has("visit_id") and record.get("operation") in ["world_map_entry",
			"world_map_transfer_entry", "world_pending_checkpoint_storage",
			"world_transfer_arrival", "world_transfer_activation"])
	if stage != "completed": return SdkLog.Level.INFO if world_join or world_prepare else SdkLog.Level.DEBUG
	if int(record.get("http_status", 0)) >= 400 or int(record.get("result_status", 0)) >= 400:
		return SdkLog.Level.WARN
	var reason := str(record.get("reason", ""))
	if not reason.is_empty() and reason not in QUIET_COMPLETION_REASONS:
		return SdkLog.Level.WARN
	return SdkLog.Level.INFO if world_join or world_prepare else SdkLog.Level.DEBUG

static func _matches_attribution(sink: Object, record: Dictionary, generation: Vector2i) -> bool:
	# Never normalize an earlier observation under a replacement launch or
	# play attempt, even when the telemetry service itself survives.
	if sink.has_method("_entry_observation_generation") and generation != sink.call("_entry_observation_generation"):
		return false
	if sink.has_method("_entry_observation_ids"):
		var current: Dictionary = sink.call("_entry_observation_ids")
		for field: String in ["launch_id", "play_attempt_id"]:
			# An unbound source must not acquire a later launch's envelope.
			if record.get(field) != current.get(field): return false
	return true

static func _upload(sink_ref: WeakRef, record: Dictionary, generation: Vector2i, event_name := "sdk_entry_phase") -> void:
	var sink: Object = sink_ref.get_ref() if sink_ref != null else null
	if is_instance_valid(sink) and sink.has_method("record_event") and _matches_attribution(sink, record, generation):
		var queued := record.duplicate()
		# These are SDK sink-handoff times, never claimed as Host receipt times.
		queued["telemetry_enqueue_monotonic_us"] = Time.get_ticks_usec()
		queued["telemetry_enqueue_wall_time_unix_ms"] = int(Time.get_unix_time_from_system() * 1000)
		sink.call("record_event", event_name, queued)

func transport_event(record: Dictionary) -> void:
	mark(str(record.get("stage", "transport")), record)

func attach(request: HTTPRequest) -> void:
	_request = weakref(request)
	_tree = weakref(request.get_tree())
	_sampled = Time.get_ticks_usec()
	_last_status = request.get_http_client_status()
	request.get_tree().process_frame.connect(_sample)
	request.request_completed.connect(_http_completed)
	request.tree_exiting.connect(_request_gone, CONNECT_ONE_SHOT)

func attach_frames(tree: SceneTree) -> void:
	if tree == null or _closed: return
	_tree = weakref(tree)
	_frame_only = true
	_sampled = Time.get_ticks_usec()
	tree.process_frame.connect(_sample)

func _sample() -> void:
	var request: HTTPRequest = _request.get_ref() if _request != null else null
	if not is_instance_valid(request) and not _frame_only: return
	var now := Time.get_ticks_usec()
	var gap := maxi(0, now-_sampled)
	if not _frame_only: _status_us[_last_status] = int(_status_us.get(_last_status, 0))+gap
	if gap > _max_gap:
		_max_gap_start = _sampled
		_max_gap_end = now
	_max_gap = maxi(_max_gap, gap)
	_samples += 1
	_sampled = now
	if is_instance_valid(request): _last_status = request.get_http_client_status()

func _http_completed(result: int, status: int, headers: PackedStringArray, _body: PackedByteArray) -> void:
	_sample()
	var record := {"result": result, "http_status": status, "max_frame_gap_us": _max_gap, "frame_sample_count": _samples}
	for header: String in headers:
		var split := header.find(":")
		if split >= 0 and header.substr(0, split).to_lower() in ["x-request-id", "x-trace-id"]:
			var value := header.substr(split+1).strip_edges()
			if safe_id(value): record["response_trace_id"] = value
	mark("http_callback", record)
	# Numeric status totals are emitted separately from arbitrary wire data.
	for status_id: int in _status_us:
		mark("http_status_total", {"state": status_id, "observed_status_us": _status_us[status_id]})
	_detach()

func finish(reason := "ok", values: Dictionary = {}) -> void:
	if _closed: return
	# A local deadline can win before HTTPRequest's completion callback after a
	# suspended frame. Preserve that final gap even on cancellation/timeout.
	_sample()
	if _frame_only:
		mark("frame_summary", {"max_frame_gap_us": _max_gap, "frame_sample_count": _samples, "max_frame_gap_start_us": _max_gap_start, "max_frame_gap_end_us": _max_gap_end})
	values = values.duplicate()
	if _samples > 0:
		values["max_frame_gap_us"] = _max_gap
		values["frame_sample_count"] = _samples
	values["reason"] = reason
	mark("completed", values)
	_closed = true
	_detach()

func _request_gone() -> void:
	finish("request_retired")

func _detach() -> void:
	var tree: SceneTree = _tree.get_ref() if _tree != null else null
	if tree != null and tree.process_frame.is_connected(_sample): tree.process_frame.disconnect(_sample)
	_request = null
	_tree = null
