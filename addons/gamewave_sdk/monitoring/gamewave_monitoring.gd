## Transport-agnostic session monitoring node used on client and server: it collects network, sync and presentation metrics and emits a snapshot per report interval. Reports go to [signal event_ready] and the attached sink; automatic server stdout uses bounded health/network/performance groups, explicit server reports retain compatible framing, and clients keep complete JSON Lines. Normally created by [SessionMetrics], not by game code.
class_name GameWaveMonitoring
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const NetworkMetrics := preload("res://addons/gamewave_sdk/monitoring/network_metrics.gd")
## Internal bounded stream observations.
const LagMetrics := preload("lag_metrics.gd")
var _lag := LagMetrics.new()
var _execution: RefCounted
var _performance := GameWavePerformanceWindow.new()
var _stdout_groups := preload("server_snapshot_log.gd").new()

## Session-owned work observations. Diagnostic reports project them into the remaining
## payload byte budget; quota refusal or no room for a summary preserves the window.
## Local snapshots stay complete. Use stable operation labels and main-thread calls.
var performance: GameWavePerformanceWindow:
	get: return _performance
var _source_role := "client"
var _sync_clock_provider: Callable
var _transport_provider: Callable
var _transport_summary_provider: Callable
var _link_health_provider: Callable
var _delivery_provider: Callable
var _delivery_credit_provider: Callable
var _context_provider: Callable
var _shader_warmup_provider: Callable
var _shader_warmup_commit: Callable

const SyncMetrics := preload("res://addons/gamewave_sdk/monitoring/sync_metrics.gd")
const PresentationMetrics := preload("res://addons/gamewave_sdk/monitoring/presentation_metrics.gd")
const OwnerMotionMetrics := preload("owner_motion_metrics.gd")
const BrowserFrameProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/browser_frame_probe.gd")
const Incidents := preload("performance_incidents.gd")
const SnapshotProjection := preload("snapshot_projection.gd")

## Emitted for every event written (snapshots from [method report] and custom events from [method track]) after stdout output and before delivery to the sink. [param payload] is the event dictionary.
signal event_ready(event_name: String, payload: Dictionary)
## Emitted when an attached transport reports a state change from [param previous] to [param current].
signal transport_state_observed(previous: StringName, current: StringName)

## Event name of the periodic snapshot.
const SNAPSHOT_EVENT := "gamewave.monitoring_snapshot"
## Connection ID used when none is given.
const DEFAULT_CONNECTION_ID := "default"
## Default value of [member report_interval_seconds].
const DEFAULT_REPORT_INTERVAL_SECONDS := 15.0
## Default value of [member max_events_per_minute].
const DEFAULT_MAX_EVENTS_PER_MINUTE := 12
## Default value of [member custom_event_min_interval_seconds].
const DEFAULT_CUSTOM_EVENT_MIN_INTERVAL_SECONDS := 10.0
## Default value of [member hitch_threshold_ms].
const DEFAULT_HITCH_THRESHOLD_MS := 50.0
const MAX_TRACKED_CUSTOM_EVENT_NAMES := 64
const MAX_LOG_STRING_LENGTH := 512
const MAX_LOG_DEPTH := 6
const MAX_LOG_FIELDS := 128
# Match the default ingest payload limit, reserving sink-added severity metadata.
const _REPORT_PAYLOAD_BYTES := 32768
const _REPORT_RESERVED_BYTES := 128
const ENVELOPE_KEYS := {
	"event_id": true,
	"schema_version": true,
	"source_role": true,
	"event_name": true,
	"timestamp_ms": true,
	"monotonic_ms": true,
	"tags": true,
	"payload": true,
}

## Seconds between automatic snapshot reports; 0 disables periodic reporting.
## Standalone default 15; a hitch threshold of 67 ms suits a 30 FPS game.
var report_interval_seconds := DEFAULT_REPORT_INTERVAL_SECONDS
## Seconds between periodic diagnostic summaries; intervening reports contain basic
## metrics. Zero keeps every report detailed, except automatic server reports
## which build summaries unless full stdout diagnostics are enabled.
## Explicit [method report] calls are always detailed and share the event quota.
var diagnostic_interval_seconds := 0.0
## Standalone monitoring retains JSONL output; session integration can disable it.
var stdout_enabled := true
## Global event quota. Each monitoring snapshot consumes one slot, even when
## stdout output is disabled and the event only reaches a sink or local observer.
var max_events_per_minute := DEFAULT_MAX_EVENTS_PER_MINUTE
## The same custom event will not be emitted more often than this interval.
var custom_event_min_interval_seconds := DEFAULT_CUSTOM_EVENT_MIN_INTERVAL_SECONDS
## A rendered frame at or above this duration is a local presentation hitch.
var hitch_threshold_ms := DEFAULT_HITCH_THRESHOLD_MS
## Key/value tags added to every event. Update with [method set_tags].
## They appear at the top level and under [code]tags[/code] of every event.
var tags: Dictionary = {}
## Session-level display/input metrics. These are not duplicated per peer.
var presentation: PresentationMetrics
var _owner_motion := OwnerMotionMetrics.new()
var _external_frame_observer := false
var _browser_probe: BrowserFrameProbe

var _connections: Dictionary = {}
var _last_report_us := 0
var _last_diagnostic_us := 0
var _transport_bindings: Dictionary = {}
var _event_tokens := float(DEFAULT_MAX_EVENTS_PER_MINUTE)
var _last_token_refill_ms := 0
var _last_custom_event_ms: Dictionary = {}
var _emitted_events := 0
var _suppressed_reports := 0
var _performance_budget_deferrals := 0
var _suppressed_custom_events := 0
var _suppressed_quota_events := 0
var _sink_submit_failures := 0
var _event_sequence := 0
# Random per-observer identity separates same-account clients and process restarts.
var _client_instance_id := Crypto.new().generate_random_bytes(16).hex_encode()
var _window_size := 120
var _sink: Variant
var _pending_snapshot: _Summary
var _early_summary: _Summary
var _pending_tags: Dictionary
# Missing tags normally inherit platform defaults. Only an explicit withdrawal
# masks a default, and only on the detached snapshot sent to platform telemetry.
var _withdrawn_identity: Dictionary = {}
var _pending_cursor: Variant
var _pending_warmups: int


# Only detached SDK observations cross the worker boundary. Shader receipts
# stay with the monitor for periodic cuts and with the service for final cuts.
class _Summary extends RefCounted:
	var windows := GameWaveMetricWindow.PendingSummaries.new()
	var body: Dictionary
	var sampled_us: int
	var offer: Incidents.Offer
	var performance: GameWavePerformanceWindow

	func build() -> Dictionary:
		windows.project()
		if windows.full:
			var delivery: Dictionary = body.get("delivery", {})
			body.delivery_channels = GameWaveMonitoring._delivery_channel_rows(delivery)
			body.delivery_traffic = GameWaveMonitoring._delivery_traffic_rows(delivery)
			body.delivery_credit = GameWaveMonitoring._delivery_credit_snapshot(delivery)
		if offer != null:
			var budget := _REPORT_PAYLOAD_BYTES - _REPORT_RESERVED_BYTES - 32 - GameWavePerformanceWindow._json_size_upper(body)
			var incidents := Incidents._project_offer(offer, sampled_us, budget, GameWavePerformanceWindow._json_size_upper)
			if not incidents.is_empty(): body["performance_incidents"] = incidents
		if performance != null:
			var budget := _REPORT_PAYLOAD_BYTES - _REPORT_RESERVED_BYTES - 16 - GameWavePerformanceWindow._json_size_upper(body)
			var report := performance._project_report(budget, windows.full, sampled_us)
			if not report.is_empty(): body["performance"] = report
		body["log_level"] = SdkLog.level_name(SdkLog.Level.TRACE)
		return body


## Creates the monitor; [param window_size] (at least 1) is the number of samples kept per metric.
func _init(window_size: int = 120) -> void:
	_window_size = maxi(1, window_size)
	presentation = PresentationMetrics.new(_window_size)
	_last_token_refill_ms = Time.get_ticks_msec()
	_last_report_us = Time.get_ticks_usec()
	_last_diagnostic_us = _last_report_us


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(not _external_frame_observer and report_interval_seconds > 0.0)


## Applies options. [code]performance_tick_capture[/code] opts into same-tick work
## attribution and eight recent over-budget records; disabled by default.
## Recognized keys: [code]report_interval_seconds[/code], [code]diagnostic_interval_seconds[/code], [code]stdout_enabled[/code], [code]max_events_per_minute[/code] (1 to 600), [code]custom_event_min_interval_seconds[/code], [code]hitch_threshold_ms[/code], [code]tags[/code] (merged into [member tags]) and [code]sink[/code] (ignored with a warning unless it has [code]submit()[/code] or [code]record_event()[/code]). Resets the report timer.
func configure(options: Dictionary = {}) -> void:
	if options.has("performance_tick_capture"):
		_performance._set_tick_capture(bool(options["performance_tick_capture"]))
	if options.has("report_interval_seconds"):
		report_interval_seconds = maxf(0.0, float(options["report_interval_seconds"]))
	if options.has("diagnostic_interval_seconds"):
		diagnostic_interval_seconds = maxf(0.0, float(options["diagnostic_interval_seconds"]))
	if options.has("stdout_enabled"):
		stdout_enabled = bool(options["stdout_enabled"])
	if options.has("max_events_per_minute"):
		max_events_per_minute = clampi(int(options["max_events_per_minute"]), 1, 600)
	if options.has("custom_event_min_interval_seconds"):
		custom_event_min_interval_seconds = maxf(0.0, float(options["custom_event_min_interval_seconds"]))
	if options.has("hitch_threshold_ms"):
		hitch_threshold_ms = maxf(0.1, float(options["hitch_threshold_ms"]))
	if options.has("tags") and options["tags"] is Dictionary:
		for key in options["tags"]:
			tags[str(key)] = options["tags"][key]
	if options.has("sink"):
		# Same contract as attach_event_sink(): an unsupported sink would only be
		# discovered as silently dropped events, so keep it out of the slot.
		if _sink_is_supported(options["sink"]):
			if _sink != options["sink"]: _cancel_snapshot(false)
			_sink = options["sink"]
		else:
			SdkLog.warn("monitoring", "GameWaveMonitoring.configure() ignored a sink without submit() or record_event(); detach_event_sink() to drop the bound sink")
	_last_report_us = Time.get_ticks_usec()
	_event_tokens = minf(_event_tokens, float(max_events_per_minute))
	_last_token_refill_ms = Time.get_ticks_msec()
	set_process(not _external_frame_observer and report_interval_seconds > 0.0)


## Merges [param values] into [member tags].
func set_tags(values: Dictionary) -> void:
	for key in values:
		tags[str(key)] = values[key]


func _set_diagnostic_tags(values: Dictionary) -> void:
	for key in values:
		var name := str(key)
		if values[key] is String and values[key].is_empty():
			tags.erase(name)
			if _source_role == "client" and name in ["game_id", "session_id", "world_shard_id", "runtime_id"]:
				# A pending report may have inherited this field even when
				# the visible tags were already empty.
				if not _withdrawn_identity.has(name): _cancel_snapshot(false)
				_withdrawn_identity[name] = null
		else:
			_withdrawn_identity.erase(name)
			tags[name] = values[key]


## Sets the object that receives events, replacing any previous sink. Returns false, leaving no sink attached, if [param sink] has neither [code]submit(events)[/code] nor [code]record_event(event_name, properties)[/code].
func attach_event_sink(sink: Variant) -> bool:
	detach_event_sink()
	# The sink receives enqueue requests through `submit()`; sinks written against
	# the older `record_event(event_name, properties)` contract are still accepted
	# because that is what `_submit_to_sink()` falls back to. Rejecting anything
	# that can do neither keeps attach from reporting success and dropping events.
	if not _sink_is_supported(sink):
		return false
	_sink = sink
	return true

## Removes the event sink.
func detach_event_sink() -> void:
	_cancel_snapshot(false)
	_sink = null


## A sink receives enqueue requests: `submit(events)` in the current contract, or
## `record_event(event_name, properties)` for sinks written against the older one.
func _sink_is_supported(sink: Variant) -> bool:
	if sink == null or not sink is Object:
		return false
	return sink.has_method("submit") or sink.has_method("record_event")


## Observes a [PlatformTransport]-compatible [param transport] (packet, rejection, peer and state signals) and files its packets under [param connection_id]. On a server, [param peer_connection_resolver] maps a peer ID to a stable connection ID so peers get separate snapshots. Returns false (with a warning) if the transport lacks the required signals.
## The transport is [PlatformTransport] or any node with the signals [code]packet_received(packet, peer_id, delivery, channel)[/code], [code]packet_rejected(peer_id, code)[/code], [code]peer_connected(peer_id)[/code], [code]peer_disconnected(peer_id)[/code], [code]state_changed(previous, current)[/code] and the method [code]connected_peer_ids()[/code]; a node with same-named members of different signatures is refused. It sets neither [code]transmit_hook[/code] nor [code]receive_hook[/code], so it works together with [code]NetImpairment[/code] (QA builds only; not in the published package), and one monitor can bind several transports. A disconnected connection keeps [code]"disconnected": true[/code] in snapshots until the next successful report. Reuse the protocol's existing ping/pong or heartbeat for RTT probes instead of adding probe packets.
func attach_transport(
	transport: Node,
	connection_id: String = DEFAULT_CONNECTION_ID,
	peer_connection_resolver: Callable = Callable(),
) -> bool:
	if transport == null or not _supports_monitoring_transport_contract(transport):
		SdkLog.warn("monitoring", "GameWaveMonitoring.attach_transport() only supports PlatformTransport-compatible signal signatures")
		return false
	detach_transport(transport)
	var normalized_connection_id := _normalize_connection_id(connection_id)
	_transport_bindings[transport.get_instance_id()] = {
		"transport": transport,
		"connection_id": normalized_connection_id,
		"peer_connection_resolver": peer_connection_resolver,
		"peer_connections": {},
	}
	_activate_connection(normalized_connection_id)
	transport.packet_received.connect(_on_transport_packet_received.bind(transport))
	transport.packet_rejected.connect(_on_transport_packet_rejected.bind(transport))
	transport.peer_connected.connect(_on_transport_peer_connected.bind(transport))
	transport.peer_disconnected.connect(_on_transport_peer_disconnected.bind(transport))
	transport.state_changed.connect(_on_transport_state_changed.bind(transport))
	for peer_id in _transport_connected_peer_ids(transport):
		_on_transport_peer_connected(peer_id, transport)
	return true


## Stops observing [param transport]; with null, every transport. Accumulated connection metrics are kept.
func detach_transport(transport: Node = null) -> void:
	if transport == null:
		var attached: Array = []
		for binding in _transport_bindings.values():
			attached.append(binding["transport"])
		for item in attached:
			if item is Node:
				detach_transport(item)
		return
	var binding: Dictionary = _transport_bindings.get(transport.get_instance_id(), {})
	if binding.is_empty():
		return
	if is_instance_valid(transport):
		if transport.has_signal("packet_received") and transport.packet_received.is_connected(_on_transport_packet_received.bind(transport)):
			transport.packet_received.disconnect(_on_transport_packet_received.bind(transport))
		if transport.has_signal("packet_rejected") and transport.packet_rejected.is_connected(_on_transport_packet_rejected.bind(transport)):
			transport.packet_rejected.disconnect(_on_transport_packet_rejected.bind(transport))
		if transport.has_signal("peer_connected") and transport.peer_connected.is_connected(_on_transport_peer_connected.bind(transport)):
			transport.peer_connected.disconnect(_on_transport_peer_connected.bind(transport))
		if transport.has_signal("peer_disconnected") and transport.peer_disconnected.is_connected(_on_transport_peer_disconnected.bind(transport)):
			transport.peer_disconnected.disconnect(_on_transport_peer_disconnected.bind(transport))
		if transport.has_signal("state_changed") and transport.state_changed.is_connected(_on_transport_state_changed.bind(transport)):
			transport.state_changed.disconnect(_on_transport_state_changed.bind(transport))
	_transport_bindings.erase(transport.get_instance_id())


## Records an outbound [param packet] of delivery mode [param delivery] after a send call. Does nothing and returns false when [param result] is not [constant OK] or the packet is empty.
func record_transport_send(
	packet: PackedByteArray,
	delivery: StringName,
	result: Error = OK,
	connection_id: String = DEFAULT_CONNECTION_ID,
) -> bool:
	if result != OK:
		return false
	return network_metrics(connection_id).record_outbound_packet(packet.size(), delivery)


## Records a round-trip time in milliseconds (0 to 60000). Returns false if out of range.
func record_rtt(milliseconds: float, connection_id: String = DEFAULT_CONNECTION_ID) -> bool:
	return network_metrics(connection_id).record_rtt(milliseconds)


## Starts timing the probe [param probe_id] (now, unless [param sent_at_ms] is given). Returns false for a null or duplicate ID or when 256 probes are pending.
func begin_rtt_probe(probe_id: Variant, sent_at_ms: int = -1, connection_id: String = DEFAULT_CONNECTION_ID) -> bool:
	return network_metrics(connection_id).begin_rtt_probe(probe_id, sent_at_ms)


## Completes the probe, records its RTT and returns it in ms; returns -1.0 for an unknown probe or invalid duration.
func finish_rtt_probe(probe_id: Variant, received_at_ms: int = -1, connection_id: String = DEFAULT_CONNECTION_ID) -> float:
	return network_metrics(connection_id).finish_rtt_probe(probe_id, received_at_ms)


## Starts timing the input [param input_id] until the authority acknowledges it. Returns false for a null or duplicate ID or when 256 are pending.
func begin_input_ack(input_id: Variant, sent_at_ms: int = -1, connection_id: String = DEFAULT_CONNECTION_ID) -> bool:
	return network_metrics(connection_id).begin_input_ack(input_id, sent_at_ms)


## Completes the input acknowledgement and returns the latency in ms, or -1.0 for an unknown input or invalid duration.
func finish_input_ack(input_id: Variant, acknowledged_at_ms: int = -1, connection_id: String = DEFAULT_CONNECTION_ID) -> float:
	return network_metrics(connection_id).finish_input_ack(input_id, acknowledged_at_ms)


## Adds [param count] to the lost-packet counter. Loss is never inferred; the caller or protocol layer must report it.
func record_packet_loss(count: int = 1, connection_id: String = DEFAULT_CONNECTION_ID) -> void:
	network_metrics(connection_id).record_packet_loss(count)


## Adds [param count] to the out-of-order packet counter.
func record_out_of_order_packet(count: int = 1, connection_id: String = DEFAULT_CONNECTION_ID) -> void:
	network_metrics(connection_id).record_out_of_order(count)


## Records the arrival of an authoritative snapshot: [param server_tick] is its tick, [param local_tick] the client tick, [param age_ms] its measured age (-1 if unknown). Returns false for negative ticks or a stale snapshot (counted as stale).
func record_snapshot(
	server_tick: int,
	local_tick: int,
	age_ms: float = -1.0,
	connection_id: String = DEFAULT_CONNECTION_ID,
	received_at_ms: int = -1,
) -> bool:
	return sync_metrics(connection_id).record_snapshot(server_tick, local_tick, age_ms, received_at_ms)


## Records the interpolation cushion [code]latest_server_tick - render_target_tick[/code]; a negative cushion counts as starvation.
## Call it every frame; call [method record_extrapolation] only on frames that really extrapolate.
func record_render_target(
	latest_server_tick: float,
	render_target_tick: float,
	connection_id: String = DEFAULT_CONNECTION_ID,
) -> void:
	sync_metrics(connection_id).record_render_target(latest_server_tick, render_target_tick)


## Records one frame in which the renderer extrapolated.
func record_extrapolation(connection_id: String = DEFAULT_CONNECTION_ID) -> void:
	sync_metrics(connection_id).record_extrapolation()


## Records a correction of [param position_error] (not negative) and optionally [param rotation_error_degrees] (negative skips it). Set [param is_visible] only when the player saw a pop or snap. Returns false for a negative position error.
## Decide [param is_visible] yourself from camera and unit scale (for example a position error above 0.5 m). The third parameter is [code]connection_id[/code] and the fourth [code]is_visible[/code]; use [method record_correction_with_options] when optional fields vary.
func record_correction(
	position_error: float,
	rotation_error_degrees: float = -1.0,
	connection_id: String = DEFAULT_CONNECTION_ID,
	is_visible: bool = false,
) -> bool:
	return sync_metrics(connection_id).record_correction(position_error, rotation_error_degrees, is_visible)


## Same as [method record_correction] with named options: [code]rotation_error_degrees[/code], [code]connection_id[/code], [code]is_visible[/code].
func record_correction_with_options(position_error: float, options: Dictionary = {}) -> bool:
	return record_correction(
		position_error,
		float(options.get("rotation_error_degrees", -1.0)),
		str(options.get("connection_id", DEFAULT_CONNECTION_ID)),
		bool(options.get("is_visible", false)),
	)


## Records the number of ticks replayed by rollback. Returns false if negative.
func record_prediction_replay(ticks: int, connection_id: String = DEFAULT_CONNECTION_ID) -> bool:
	return sync_metrics(connection_id).record_prediction_replay(ticks)


## Adds [param count] to the authoritative-mismatch counter.
func record_authoritative_mismatch(count: int = 1, connection_id: String = DEFAULT_CONNECTION_ID) -> void:
	sync_metrics(connection_id).record_authoritative_mismatch(count)


## Returns the network metrics of [param connection_id], creating the connection if needed.
func network_metrics(connection_id: String = DEFAULT_CONNECTION_ID) -> NetworkMetrics:
	return _activate_connection(_normalize_connection_id(connection_id))["network"]


## Records an accepted custom snapshot, or a stale/duplicate observation. [param stream_id] is a bounded stable label, [param sequence] counts publications, and [param epoch] fences restart/map/peer reuse. Tick age is an estimate, not measured one-way latency. Processing spans use the receiver's monotonic clock.
func record_stream_received(stream_id: String, sequence: int, authority_tick: int, local_tick: int,
		tick_rate: float, epoch: int, processing_ms: float = 0.0, applied: bool = true) -> void:
	_lag.received(stream_id, sequence, authority_tick, local_tick, tick_rate, epoch, processing_ms, -1, applied)

## Records one attempted custom snapshot send; [param status] is local transport acceptance, not proof of remote delivery. Use a separate stream per current recipient generation and retire it on departure.
func record_stream_sent(stream_id: String, sequence: int, authority_tick: int, epoch: int, status: Error) -> void:
	_lag.sent(stream_id, sequence, authority_tick, epoch, status)

## Records a custom stream's sequence at its draw callback. This measures receipt-to-draw scheduling, not GPU presentation or display latency.
func record_stream_presented(stream_id: String, sequence: int, epoch: int) -> void:
	_lag.presented(stream_id, sequence, epoch)


## Observes an existing game simulation clock without advancing it. [param active] is false during intentional idle/pause, which makes the ratio unavailable rather than reporting overload.
func record_simulation_progress(stream_id: String, seconds: float, active: bool) -> void:
	_lag.simulation(stream_id, seconds, active)


## Records a bounded named elapsed stage in milliseconds. This is elapsed wall time, not OS CPU utilization.
func record_stage(stage: String, elapsed_ms: float) -> void:
	if _execution != null: _execution.stage(stage, elapsed_ms)


## Retires one stream and its sequence baseline before reusing a recipient identity.
func retire_stream(stream_id: String) -> void:
	_lag.retire(stream_id)


## Returns the synchronization metrics of [param connection_id], creating the connection if needed.
func sync_metrics(connection_id: String = DEFAULT_CONNECTION_ID) -> SyncMetrics:
	return _activate_connection(_normalize_connection_id(connection_id))["sync"]


## Returns the known connection IDs, sorted.
func connection_ids() -> Array[String]:
	var result: Array[String] = []
	for connection_id in _connections:
		result.append(str(connection_id))
	result.sort()
	return result


## Forgets [param connection_id]. Returns whether it existed.
func remove_connection(connection_id: String) -> bool:
	return _connections.erase(_normalize_connection_id(connection_id))


## Records one rendered frame of [param delta_seconds]; counts as a hitch at or above the threshold ([param hitch_threshold_override_ms] if not negative). Called automatically while periodic reporting is enabled; call it yourself otherwise. Returns false for an invalid delta.
func record_frame(delta_seconds: float, hitch_threshold_override_ms: float = -1.0) -> bool:
	var threshold := hitch_threshold_ms if hitch_threshold_override_ms < 0.0 else hitch_threshold_override_ms
	return presentation.record_frame(delta_seconds, threshold)


## Starts timing the local input [param input_id] until visible feedback. Returns false for a null or duplicate ID.
## Keep one stable input ID per input; the result fills [code]presentation.input_to_feedback_ms[/code].
func begin_input_feedback(input_id: Variant, input_at_ms: int = -1) -> bool:
	return presentation.begin_input_feedback(input_id, input_at_ms)


## Completes the input-to-feedback measurement and returns the latency in ms, or -1.0 for an unknown input or invalid duration.
func finish_input_feedback(input_id: Variant, feedback_at_ms: int = -1) -> float:
	return presentation.finish_input_feedback(input_id, feedback_at_ms)


## Emits one session snapshot event and returns its payload. Returns an empty dictionary when event quota or delivery pressure refuses it; interval counters are then kept for the next report.
## Reserves one quota unit, emits a [code]gamewave.monitoring_snapshot[/code] event, resets the interval counters and keeps the sliding latency windows, so p50 and p95 stay continuous.
func report() -> Dictionary:
	return _report(true)


func _server_summary() -> bool:
	return _source_role == "server" and not bool(ProjectSettings.get_setting(SdkLog.SnapshotStdout.FULL_SETTING, false))


func _final_report() -> Dictionary:
	if _early_summary != null: return {}
	return _report(true, not _server_summary(), true, true)


func _can_background_report(final: bool) -> bool:
	return _source_role == "client" and not stdout_enabled and not event_ready.has_connections() \
			and is_instance_valid(_sink) and _sink.has_method("_can_prepare_snapshot") and _sink.call("_can_prepare_snapshot", final)


func _prepare_exit_snapshot(commit: Callable) -> void:
	if _early_summary == null: _report(true, true, true, true, true, commit)


func _cancel_exit_snapshot(summary: RefCounted, sink: Object, same_owner: bool) -> void:
	if _early_summary != summary: return
	var cut := _early_summary
	_early_summary = null
	if not same_owner or _sink != sink: return
	_event_tokens = minf(float(max_events_per_minute), _event_tokens + 1.0)
	if cut.offer != null: _performance._incidents._restore_offer(cut.offer)
	if cut.performance != null: _performance._restore_report(cut.performance)


func _report(detailed: bool, full_details := true, automatic := false, final := false,
		early := false, early_commit := Callable()) -> Dictionary:
	if _pending_snapshot != null:
		if automatic and not final: return {}
		# Explicit and terminal reports reclaim the previous diagnostic cut.
		# Its read-only worker may still finish, but cannot publish again.
		_cancel_snapshot(_snapshot_current(_pending_snapshot, _sink) and _sink.call("_snapshot_owner_current", _pending_snapshot))
	# Refusal precedes every consuming collector and diagnostic deadline.
	var full := detailed and full_details
	var background := automatic and _can_background_report(final)
	if early and not background: return {}
	if background and final:
		if not _sink.call("_monitoring_report_allowed", true): return {}
	elif is_instance_valid(_sink) and _sink.has_method("_monitoring_report_allowed") and not bool(_sink.call("_monitoring_report_allowed")):
		return {}
	if not _reserve_event_slots(1):
		_suppressed_reports += 1
		return {}
	var report_started := Time.get_ticks_usec()
	var payload := _event_context()
	payload["event_name"] = SNAPSHOT_EVENT
	var server_summary := _source_role == "server" and not full
	var summary := _Summary.new() if background else null
	var windows := summary.windows if summary != null else null
	var omitted := SnapshotProjection.Omissions.new()
	var body: Dictionary
	if full:
		if windows != null: windows.full = true
		# A provisional exit must not reset a live player's interval.
		body = {"presentation": presentation._full_snapshot(windows) if early else presentation._take_full(windows),
			"lag": _lag._full_snapshot(not early, -1, windows) if background else _lag.snapshot(true),
			"sync_clock": _sync_clock_snapshot(),
			"owner_motion": _owner_motion._full_snapshot(windows) if early else _owner_motion._take_full(windows),
			"connections": _connection_snapshots(not early, windows)}
		if _transport_provider.is_valid(): body["transport"] = _transport_provider.call()
		if _delivery_provider.is_valid(): body["delivery"] = _delivery_provider.call()
		if background:
			# A provider may reuse its returned dictionaries on the next frame.
			# Detach only these inputs. SDK windows already own their storage.
			for field: String in ["transport", "delivery", "sync_clock"]:
				if body.has(field): body[field] = body[field].duplicate(true)
		else:
			body["delivery_channels"] = _delivery_channel_rows(body.get("delivery", {}))
			body["delivery_traffic"] = _delivery_traffic_rows(body.get("delivery", {}))
		if _execution != null:
			body["execution"] = _execution._full_snapshot(not early, windows) if background else _execution.snapshot(true)
		if _browser_probe != null: body["browser_frames"] = _browser_probe.snapshot() if early else _browser_probe.take_snapshot()
	else:
		body = {"presentation": presentation._take_summary(windows), "connections": _take_connection_summaries(detailed, windows),
			"sync_clock": SnapshotProjection.clock(_sync_clock_snapshot())}
		omitted.frame_gaps = body.presentation.get("_omitted_frame_gaps", 0)
		body.presentation.erase("_omitted_frame_gaps")
		omitted.connections = _connections.size() - body.connections.size()
		if detailed:
			body["owner_motion"] = _owner_motion._take_summary(windows)
			omitted.owner_events = body.owner_motion.get("_omitted_events", 0)
			body.owner_motion.erase("_omitted_events")
			body["lag"] = _lag._take_summary()
			omitted.lag_streams = body.lag.observed_streams
			if _execution != null: body["execution"] = _execution._take_summary(server_summary, windows)
		else:
			omitted.owner_events = _owner_motion._discard_interval()
			omitted.lag_streams = _lag._discard_interval()
		if _browser_probe != null:
			body["browser_frames"] = _browser_probe._take_summary()
			omitted.browser_gaps = body.browser_frames.get("_omitted_gaps", 0)
			omitted.visibility_events = body.browser_frames.get("_omitted_visibility", 0)
			body.browser_frames.erase("_omitted_gaps")
			body.browser_frames.erase("_omitted_visibility")
	var credit_source: Dictionary = body.get("delivery", {}) if full else _delivery_credit_provider.call() if _delivery_credit_provider.is_valid() else {}
	if not (background and full): body["delivery_credit"] = _delivery_credit_snapshot(credit_source, full)
	if server_summary:
		var peers: Dictionary = credit_source.get("peers", {})
		body["delivery"] = {"enabled": credit_source.get("enabled"),
			"observed_peers": mini(64, peers.size()), "omitted_peers": body.delivery_credit.omitted_peers,
			"peer_details_omitted": true, "stream_details_omitted": true}
		if _transport_summary_provider.is_valid(): body["transport"] = _transport_summary_provider.call()
	body["reporting"] = SnapshotProjection.reporting(detailed, full, omitted)
	if server_summary:
		body.reporting["omitted_sections"] = ["delivery.peers", "delivery_channels", "delivery_traffic",
			"transport.peers", "lag.streams", "owner_motion.trace", "performance.slow_ticks",
			"presentation.frame_gaps", "browser_frames.gaps", "browser_frames.visibility_events",
			"connections.*.transport"]
	if _link_health_provider.is_valid(): body["link_health"] = _link_health_provider.call()
	if is_instance_valid(_sink) and _sink.has_method("_monitoring_delivery_snapshot"):
		var delivery: Dictionary = _sink.call("_monitoring_delivery_snapshot")
		body["telemetry_delivery"] = delivery if full else SnapshotProjection.delivery(delivery)
	var pending_shader_warmups: Array = []
	var shader_warmup_cursor: Variant = null
	if _source_role == "client" and _shader_warmup_provider.is_valid():
		var raw_warmups: Variant = _shader_warmup_provider.call()
		if raw_warmups is Dictionary:
			var records: Variant = (raw_warmups as Dictionary).get("records")
			if records is Array and not (records as Array).is_empty():
				pending_shader_warmups = records
				shader_warmup_cursor = raw_warmups
				body["shader_warmup"] = pending_shader_warmups
		elif raw_warmups is Array and not (raw_warmups as Array).is_empty():
			pending_shader_warmups = raw_warmups
			shader_warmup_cursor = pending_shader_warmups.size()
			body["shader_warmup"] = pending_shader_warmups
	var incident_now := Time.get_ticks_usec()
	if summary != null:
		summary.body = body
		summary.sampled_us = incident_now
		if _performance._incidents._report_due(incident_now):
			summary.offer = Incidents.Offer.new()
			_performance._incidents._rotate(incident_now, summary.offer)
		if detailed:
			summary.performance = _performance._cut_report(incident_now)
			if not early: _last_diagnostic_us = incident_now
		if body.has("link_health"): body.link_health = body.link_health.duplicate(true)
		if not pending_shader_warmups.is_empty(): body.shader_warmup = pending_shader_warmups.duplicate(true)
		var cursor: Variant = shader_warmup_cursor
		if cursor is Dictionary:
			# The SDK cursor only needs epoch and sequence numbers. Never retain
			# a second copy of the shader records for the receipt.
			if cursor.get("seqs") is Array and not cursor.seqs.is_empty():
				cursor = {"epoch": cursor.get("epoch", 0), "seqs": cursor.seqs.duplicate()}
			else:
				cursor = cursor.duplicate(true)
		var commit := Callable()
		if final:
			if not pending_shader_warmups.is_empty():
				commit = _apply_warmup_receipt.bind(early_commit if early else _shader_warmup_commit, cursor, pending_shader_warmups.size())
		else:
			_pending_snapshot = summary
			_pending_tags = tags.duplicate(true)
			_pending_cursor = cursor
			_pending_warmups = pending_shader_warmups.size()
		if early: _early_summary = summary
		else: _prune_reported_disconnections()
		var sink: Object = _sink
		payload.tags.merge(_withdrawn_identity)
		var started: bool = sink.call("_start_monitoring_snapshot", self, payload, summary, final, commit, early)
		if early and not started: _cancel_exit_snapshot(summary, sink, true)
		sink.call("_monitoring_collection_usec", Time.get_ticks_usec() - report_started)
		return {}
	var offer: Incidents.Offer
	if _performance._incidents._report_due(incident_now):
		if is_instance_valid(_sink) and _sink.has_method("submit"): offer = Incidents.Offer.new()
		var incident_budget := _REPORT_PAYLOAD_BYTES - _REPORT_RESERVED_BYTES - 32 - GameWavePerformanceWindow._json_size_upper(body)
		var incidents := _performance._incidents._take_for_report(incident_now, incident_budget, GameWavePerformanceWindow._json_size_upper, offer)
		if not incidents.is_empty(): body["performance_incidents"] = incidents
	if detailed:
		var budget := _REPORT_PAYLOAD_BYTES - _REPORT_RESERVED_BYTES - 16 - GameWavePerformanceWindow._json_size_upper(body)
		var performance_report := _performance._take_for_report(budget, full)
		if performance_report.is_empty():
			_performance_budget_deferrals += 1
		else:
			body["performance"] = performance_report
		_last_diagnostic_us = Time.get_ticks_usec()
	if is_instance_valid(_sink) and _sink.has_method("_monitoring_collection_usec"):
		_sink.call("_monitoring_collection_usec", Time.get_ticks_usec() - report_started)
	payload["payload"] = body
	# Observer/stdout aliases share the already constructed wire values.
	for field: String in body: payload[field] = body[field]
	var pending_warmup_count := pending_shader_warmups.size()
	var write_receipt := {}
	var admitted := _write_event(payload, true, automatic, final, write_receipt)
	var admitted_warmups := int(write_receipt.get("admitted_shader_warmups", 0))
	if admitted: _commit_snapshot_warmups(shader_warmup_cursor, pending_warmup_count, admitted_warmups)
	if not admitted and offer != null and offer.frame != null:
		_performance._incidents._restore_offer(offer)
	_prune_reported_disconnections()
	return payload


func _snapshot_current(summary: RefCounted, sink: Object) -> bool:
	return _pending_snapshot == summary and _sink == sink and _pending_tags == tags and not is_queued_for_deletion()


func _cancel_snapshot(restore: bool) -> void:
	if _pending_snapshot != null: _finish_snapshot(_pending_snapshot, restore, false, {})


func _finish_snapshot(summary: RefCounted, same_owner: bool, admitted: bool, payload: Dictionary) -> void:
	if _pending_snapshot != summary: return
	var cut := _pending_snapshot
	var cursor: Variant = _pending_cursor
	var count := _pending_warmups
	_pending_snapshot = null
	_pending_cursor = null
	_pending_tags = {}
	_pending_warmups = 0
	if not same_owner: return
	_emitted_events += 1
	if not admitted: _sink_submit_failures += 1
	if cut.offer != null and (not admitted or not payload.has("performance_incidents")):
		_performance._incidents._restore_offer(cut.offer)
	if cut.performance != null and (not admitted or not payload.has("performance")):
		_performance._restore_report(cut.performance)
		if admitted: _performance_budget_deferrals += 1
	var records: Variant = payload.get("shader_warmup")
	if admitted and records is Array: _commit_snapshot_warmups(cursor, count, records.size())


func _commit_snapshot_warmups(shader_warmup_cursor: Variant, pending_warmup_count: int, admitted_warmups: int) -> void:
	_apply_warmup_receipt(admitted_warmups, _shader_warmup_commit, shader_warmup_cursor, pending_warmup_count)


static func _apply_warmup_receipt(admitted_warmups: int, commit: Callable, shader_warmup_cursor: Variant, pending_warmup_count: int) -> void:
	if admitted_warmups > 0 and pending_warmup_count > 0 and commit.is_valid():
		if shader_warmup_cursor is Dictionary:
			var cursor_dict := shader_warmup_cursor as Dictionary
			var seqs: Variant = cursor_dict.get("seqs")
			if seqs is Array and not (seqs as Array).is_empty():
				var commit_idx := mini(admitted_warmups, (seqs as Array).size()) - 1
				commit.call({
					"epoch": int(cursor_dict.get("epoch", 0)),
					"max_seq": int((seqs as Array)[commit_idx]),
				})
			elif admitted_warmups >= pending_warmup_count:
				commit.call(cursor_dict)
		else:
			commit.call(mini(admitted_warmups, pending_warmup_count))


## Returns the current metrics as a dictionary without emitting an event or resetting counters.
func snapshot() -> Dictionary:
	var result := {"performance": _performance.snapshot(), "sync_clock": _sync_clock_snapshot(), "lag": _lag.snapshot(), "presentation": presentation.snapshot(), "owner_motion": _owner_motion.snapshot(),
		"connections": _connection_snapshots(false)}
	var incidents := _performance._incidents._snapshot(Time.get_ticks_usec())
	if not incidents.is_empty(): result["performance_incidents"] = incidents
	if _delivery_provider.is_valid():
		result["delivery"] = _delivery_provider.call()
		result["delivery_credit"] = _delivery_credit_snapshot(result["delivery"])
	if _transport_provider.is_valid(): result["transport"] = _transport_provider.call()
	if _browser_probe != null:
		result["browser_frames"] = _browser_probe.snapshot()
	return result


## Emits a custom event [param event_name] with [param properties] (sanitized). Returns false for an empty name, when the same name was emitted within [member custom_event_min_interval_seconds], or when the event quota is exhausted.
## Do not rely on it for every occurrence. Tags appear at the top level and under [code]tags[/code]; the sanitized properties appear under [code]payload[/code].
func track(event_name: String, properties: Dictionary = {}) -> bool:
	if event_name.strip_edges().is_empty():
		return false
	var now_ms := Time.get_ticks_msec()
	if _was_custom_event_recent(event_name, now_ms):
		_suppressed_custom_events += 1
		return false
	var payload := _event_context()
	payload["event_name"] = event_name
	payload["payload"] = _sanitize_log_value(properties)
	if not _emit(payload):
		return false
	_remember_custom_event(event_name, now_ms)
	return true


## Returns the current settings and counters of the event pipeline (emitted and suppressed events, quota).
## Counters include event quota/sink outcomes and [code]performance_budget_deferrals[/code]
## when legacy fields leave no room for the performance summary without consuming it.
## A platform telemetry sink also supplies local-only effective playtime diagnostics.
func logging_stats() -> Dictionary:
	_refill_event_tokens()
	var result := {
		"report_interval_seconds": report_interval_seconds,
		"stdout_enabled": stdout_enabled,
		"max_events_per_minute": max_events_per_minute,
		"custom_event_min_interval_seconds": custom_event_min_interval_seconds,
		"hitch_threshold_ms": hitch_threshold_ms,
		"available_event_slots": floori(_event_tokens),
		"emitted_events": _emitted_events,
		"suppressed_reports": _suppressed_reports,
		"performance_budget_deferrals": _performance_budget_deferrals,
		"suppressed_custom_events": _suppressed_custom_events,
		"suppressed_quota_events": _suppressed_quota_events,
		"sink_submit_failures": _sink_submit_failures,
	}
	if is_instance_valid(_sink) and _sink.has_method("_effective_playtime_stats"):
		result["effective_playtime"] = _sink.call("_effective_playtime_stats")
	return result


func _process(_delta: float) -> void:
	# SessionMetrics owns the ordering: observe the recovered frame before
	# deciding whether its report is due. The child must not report it early.
	if _external_frame_observer:
		return
	var now_us := Time.get_ticks_usec()
	_observe_frame(now_us, hitch_threshold_ms)
	_report_if_due(now_us)


func _observe_frame(now_us: int, threshold_ms: float) -> void:
	presentation._record_frame_at(now_us, threshold_ms)
	_performance._incidents._observe_frame(now_us, threshold_ms)


func _report_if_due(now_us: int) -> void:
	if report_interval_seconds <= 0.0:
		return
	if now_us - _last_report_us < int(report_interval_seconds * 1000000.0):
		return
	# After a rebind the previous monitor's detached task may still own
	# the slot. Leave this interval due until it can be handed off intact.
	if _source_role == "client" and is_instance_valid(_sink) and _sink.has_method("_snapshot_in_progress") \
			and _sink.call("_snapshot_in_progress"):
		return
	# One batch on recovery, never a burst for missed periods.
	_last_report_us = now_us
	if _server_summary():
		_report(true, false, true)
		return
	_report(diagnostic_interval_seconds <= 0.0 or now_us - _last_diagnostic_us >= int(diagnostic_interval_seconds * 1000000.0), diagnostic_interval_seconds <= 0.0, true)


func _event_context() -> Dictionary:
	if _context_provider.is_valid(): _context_provider.call()
	var safe_tags := _safe_tags()
	safe_tags["client_instance_id"] = _client_instance_id
	var payload := safe_tags.duplicate(true)
	var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
	var monotonic_ms := Time.get_ticks_msec()
	payload["sdk"] = "gamewave_sdk"
	payload["component"] = "monitoring"
	payload["event_id"] = _next_event_id(monotonic_ms)
	payload["schema_version"] = 1
	payload["source_role"] = _source_role
	payload["timestamp_ms"] = now_ms
	payload["monotonic_ms"] = monotonic_ms
	payload["tags"] = safe_tags.duplicate(true)
	return payload


func _emit(payload: Dictionary) -> bool:
	if not _reserve_event_slots(1):
		_suppressed_quota_events += 1
		return false
	_write_event(payload)
	return true


func _write_event(payload: Dictionary, snapshot_report: bool = false, automatic := false, final := false, out_receipt: Dictionary = {}) -> bool:
	var level := SdkLog.Level.TRACE if payload["event_name"] == SNAPSHOT_EVENT else \
		SdkLog.Level.ERROR if payload["event_name"] == "gamewave.client_error" else SdkLog.Level.INFO
	payload["level"] = SdkLog.level_name(level)
	# Freeze the wire copy before emitting event_ready so observer mutations
	# cannot desynchronize admitted records (such as shader_warmup) from cursors.
	var has_warmup := snapshot_report and payload.get("payload") is Dictionary and (payload["payload"] as Dictionary).has("shader_warmup")
	var mask_defaults: bool = snapshot_report and not _withdrawn_identity.is_empty() and is_instance_valid(_sink) \
			and _sink.has_method("_start_monitoring_snapshot")
	var wire_payload: Dictionary = payload.duplicate(true) if has_warmup or mask_defaults else {}
	if mask_defaults: wire_payload.tags.merge(_withdrawn_identity)
	if stdout_enabled:
		var output := payload
		if _source_role == "server" and snapshot_report:
			# Server log consumers read metrics under payload. Avoid duplicating
			# body fields before applying the bounded stdout projection.
			# Only the report producer creates aliases; track() owns arbitrary names.
			output = payload.duplicate()
			for field: String in payload["payload"]:
				output.erase(field)
			SdkLog._server_snapshot(output, _stdout_groups if automatic else null, final)
		else:
			SdkLog.event(level, "monitoring", output, "", true)
	event_ready.emit(str(payload["event_name"]), payload)
	var admitted := _submit_to_sink(wire_payload if not wire_payload.is_empty() else payload, out_receipt, not wire_payload.is_empty())
	_emitted_events += 1
	return admitted


func _submit_to_sink(payload: Dictionary, out_receipt: Dictionary = {}, already_detached: bool = false) -> bool:
	var expected_warmups := 0
	var raw_body: Variant = payload.get("payload")
	if raw_body is Dictionary:
		var raw_sw: Variant = (raw_body as Dictionary).get("shader_warmup")
		if raw_sw is Array:
			expected_warmups = (raw_sw as Array).size()
	out_receipt["admitted_shader_warmups"] = 0
	if not is_instance_valid(_sink):
		return true
	var wire_copy: Dictionary = payload if already_detached else payload.duplicate(true)
	if _sink.has_method("submit"):
		var result: Variant = _sink.call("submit", [wire_copy])
		# An OK call can still refuse its single input under the frame CPU
		# budget. Filtered names and legacy sinks keep their existing semantics.
		var ref_ok_raw: Variant = result.get("ok") if result is RefCounted else null
		var ref_ok: bool = ref_ok_raw is bool and ref_ok_raw
		if (result is bool and not result) or (result is RefCounted and not ref_ok) or \
				(result is SdkDataResult and result.data.get("rejected", 0) == 1 and result.data.get("accepted", 0) == 0):
			_sink_submit_failures += 1
			return false
		if expected_warmups > 0:
			if result is SdkDataResult:
				var accepted: Variant = result.data.get("accepted", 0)
				if result.ok and (accepted is int or accepted is float) and int(accepted) > 0:
					var admitted_sw: Variant = result.get("_admitted_shader_warmup_count")
					if admitted_sw is int and int(admitted_sw) >= 0:
						out_receipt["admitted_shader_warmups"] = mini(expected_warmups, int(admitted_sw))
					else:
						out_receipt["admitted_shader_warmups"] = expected_warmups
			elif result is bool:
				out_receipt["admitted_shader_warmups"] = expected_warmups if result else 0
			elif result is RefCounted:
				out_receipt["admitted_shader_warmups"] = expected_warmups if ref_ok else 0
			else:
				out_receipt["admitted_shader_warmups"] = expected_warmups
		return true
	if not _sink.has_method("record_event"):
		return true
	var legacy: Variant = _sink.call("record_event", str(payload.get("event_name", "")), wire_copy)
	if legacy is bool and not legacy:
		_sink_submit_failures += 1
		return true
	out_receipt["admitted_shader_warmups"] = expected_warmups
	return true


func _safe_tags() -> Dictionary:
	var result := {}
	for key in tags:
		var name := str(key)
		if ENVELOPE_KEYS.has(name):
			continue
		if _is_sensitive_key(name):
			continue
		result[name] = _sanitize_log_value(tags[key])
	return result


func _sanitize_log_value(value: Variant, depth: int = 0) -> Variant:
	if depth > MAX_LOG_DEPTH:
		return null
	if value is Dictionary:
		var result := {}
		var count := 0
		for key in value:
			if count >= MAX_LOG_FIELDS:
				break
			var name := str(key).substr(0, 128)
			if _is_sensitive_key(name):
				continue
			result[name] = _sanitize_log_value(value[key], depth + 1)
			count += 1
		return result
	if value is Array:
		var result: Array = []
		for index in range(mini(value.size(), MAX_LOG_FIELDS)):
			result.append(_sanitize_log_value(value[index], depth + 1))
		return result
	if value is String or value is StringName:
		return str(value).substr(0, MAX_LOG_STRING_LENGTH)
	return value


func _is_sensitive_key(key: String) -> bool:
	var normalized := key.to_lower()
	for part in ["authorization", "cookie", "secret", "ticket", "token", "password", "credential", "key"]:
		if normalized.contains(part):
			return true
	return false


func _next_event_id(monotonic_ms: int) -> String:
	_event_sequence += 1
	return "godot-%s-%d-%d" % [_client_instance_id, monotonic_ms, _event_sequence]


func _take_connection_summaries(include_traffic: bool, windows: GameWaveMetricWindow.PendingSummaries = null) -> Dictionary:
	var result := {}
	for id: String in _connections:
		var entry: Dictionary = _connections[id]
		if id in ["default", "server"]:
			result[id] = {"network": entry.network._take_summary(include_traffic, windows), "sync": entry.sync._take_summary(include_traffic, windows)}
			if entry.get("disconnected", false): result[id]["disconnected"] = true
		else:
			# End omitted intervals without sorting or serializing windows.
			# Retained latency samples and pending probes survive.
			entry.network._reset_interval()
			entry.sync._reset_interval()
	return result


func _connection_snapshots(reset_interval: bool, windows: GameWaveMetricWindow.PendingSummaries = null) -> Dictionary:
	var result := {}
	for connection_id in connection_ids():
		var entry: Dictionary = _connections[connection_id]
		var connection_snapshot := {
			"network": entry["network"]._take_full(windows) if reset_interval else entry["network"]._full_snapshot(windows),
			"sync": entry["sync"]._take_full(windows) if reset_interval else entry["sync"]._full_snapshot(windows),
		}
		var transport_diagnostics := _transport_diagnostic_snapshots(connection_id)
		if not transport_diagnostics.is_empty():
			connection_snapshot["transport"] = transport_diagnostics.duplicate(true) if windows != null else transport_diagnostics
		if bool(entry.get("disconnected", false)):
			connection_snapshot["disconnected"] = true
		result[connection_id] = connection_snapshot
	return result


func _transport_diagnostic_snapshots(connection_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for binding: Dictionary in _transport_bindings.values():
		if str(binding.get("connection_id", "")) != connection_id:
			continue
		var transport: Variant = binding.get("transport")
		if not transport is Node or not is_instance_valid(transport) or not transport.has_method("diagnostics_snapshot"):
			continue
		var snapshot: Variant = transport.call("diagnostics_snapshot")
		if snapshot is Dictionary and bool(snapshot.get("enabled", false)):
			result.append(snapshot)
	return result


func _ensure_connection(connection_id: String) -> Dictionary:
	if not _connections.has(connection_id):
		_connections[connection_id] = {
			"network": NetworkMetrics.new(_window_size),
			"sync": SyncMetrics.new(_window_size),
			"disconnected": false,
			"remove_after_report": false,
		}
	return _connections[connection_id]


func _activate_connection(connection_id: String) -> Dictionary:
	var entry := _ensure_connection(connection_id)
	entry["disconnected"] = false
	entry["remove_after_report"] = false
	return entry


func _mark_connection_disconnected(connection_id: String) -> void:
	var normalized_connection_id := _normalize_connection_id(connection_id)
	if not _connections.has(normalized_connection_id):
		return
	var entry: Dictionary = _connections[normalized_connection_id]
	entry["disconnected"] = true
	entry["remove_after_report"] = true


func _prune_reported_disconnections() -> void:
	var removable: Array[String] = []
	for connection_id in _connections:
		var entry: Dictionary = _connections[connection_id]
		if bool(entry.get("remove_after_report", false)):
			removable.append(str(connection_id))
	for connection_id in removable:
		_connections.erase(connection_id)


func _normalize_connection_id(value: String) -> String:
	var normalized := value.strip_edges()
	return DEFAULT_CONNECTION_ID if normalized.is_empty() else normalized


func _reserve_event_slots(count: int) -> bool:
	_refill_event_tokens()
	if count <= 0 or _event_tokens < float(count):
		return false
	_event_tokens -= float(count)
	return true


func _refill_event_tokens() -> void:
	var now_ms := Time.get_ticks_msec()
	var elapsed_ms := maxi(0, now_ms - _last_token_refill_ms)
	_last_token_refill_ms = now_ms
	var refill := float(elapsed_ms) * float(max_events_per_minute) / 60000.0
	_event_tokens = minf(float(max_events_per_minute), _event_tokens + refill)


func _was_custom_event_recent(event_name: String, now_ms: int) -> bool:
	if custom_event_min_interval_seconds <= 0.0 or not _last_custom_event_ms.has(event_name):
		return false
	return now_ms - int(_last_custom_event_ms[event_name]) < int(custom_event_min_interval_seconds * 1000.0)


func _remember_custom_event(event_name: String, now_ms: int) -> void:
	if _last_custom_event_ms.has(event_name) or _last_custom_event_ms.size() < MAX_TRACKED_CUSTOM_EVENT_NAMES:
		_last_custom_event_ms[event_name] = now_ms


func _supports_monitoring_transport_contract(transport: Object) -> bool:
	return (
		_method_arg_count_matches(transport, "connected_peer_ids", 0)
		and _signal_signature_matches(transport, "packet_received", [TYPE_PACKED_BYTE_ARRAY, TYPE_INT, TYPE_STRING_NAME, TYPE_INT])
		and _signal_signature_matches(transport, "packet_rejected", [TYPE_INT, TYPE_STRING_NAME])
		and _signal_signature_matches(transport, "peer_connected", [TYPE_INT])
		and _signal_signature_matches(transport, "peer_disconnected", [TYPE_INT])
		and _signal_signature_matches(transport, "state_changed", [TYPE_STRING_NAME, TYPE_STRING_NAME])
	)


func _method_arg_count_matches(target: Object, method_name: String, expected_arg_count: int) -> bool:
	for method_info in target.get_method_list():
		if str(method_info.get("name", "")) != method_name:
			continue
		var args: Array = method_info.get("args", [])
		return args.size() == expected_arg_count
	return false


func _signal_signature_matches(target: Object, signal_name: String, expected_types: Array) -> bool:
	for signal_info in target.get_signal_list():
		if str(signal_info.get("name", "")) != signal_name:
			continue
		var args: Array = signal_info.get("args", [])
		if args.size() != expected_types.size():
			return false
		for index in range(args.size()):
			var arg_info: Dictionary = args[index]
			var declared_type := int(arg_info.get("type", TYPE_NIL))
			if declared_type != TYPE_NIL and declared_type != int(expected_types[index]):
				return false
		return true
	return false


func _transport_connected_peer_ids(transport: Node) -> Array[int]:
	var result: Array[int] = []
	var peer_ids: Variant = transport.call("connected_peer_ids")
	if not (peer_ids is Array):
		return result
	for peer_id in peer_ids:
		result.append(int(peer_id))
	return result


func _connection_for_transport_peer(transport: Node, peer_id: int) -> String:
	var binding: Dictionary = _transport_bindings.get(transport.get_instance_id(), {})
	if binding.is_empty():
		return DEFAULT_CONNECTION_ID
	var peer_connections: Dictionary = binding["peer_connections"]
	if peer_connections.has(peer_id):
		return str(peer_connections[peer_id])
	var resolver: Callable = binding["peer_connection_resolver"]
	var connection_id := str(binding["connection_id"])
	if resolver.is_valid():
		var resolved: Variant = resolver.call(peer_id)
		if resolved is String:
			connection_id = _normalize_connection_id(resolved)
	peer_connections[peer_id] = connection_id
	return connection_id


func _has_connected_transport_peer_for(connection_id: String) -> bool:
	for binding in _transport_bindings.values():
		var transport: Node = binding["transport"]
		if not is_instance_valid(transport):
			continue
		for peer_id in _transport_connected_peer_ids(transport):
			if _connection_for_transport_peer(transport, peer_id) == connection_id:
				return true
	return false


func _on_transport_packet_received(packet: PackedByteArray, peer_id: int, delivery: StringName, _channel: int, transport: Node) -> void:
	network_metrics(_connection_for_transport_peer(transport, peer_id)).record_inbound_packet(packet.size(), delivery)


func _on_transport_packet_rejected(peer_id: int, _code: StringName, transport: Node) -> void:
	network_metrics(_connection_for_transport_peer(transport, peer_id)).record_packet_rejected()


func _on_transport_peer_connected(peer_id: int, transport: Node) -> void:
	_activate_connection(_connection_for_transport_peer(transport, peer_id))


func _on_transport_peer_disconnected(peer_id: int, transport: Node) -> void:
	var connection_id := _connection_for_transport_peer(transport, peer_id)
	var binding: Dictionary = _transport_bindings.get(transport.get_instance_id(), {})
	if not binding.is_empty():
		var peer_connections: Dictionary = binding["peer_connections"]
		peer_connections.erase(peer_id)
	if not _has_connected_transport_peer_for(connection_id):
		_mark_connection_disconnected(connection_id)


func _on_transport_state_changed(previous: StringName, current: StringName, _transport: Node) -> void:
	transport_state_observed.emit(previous, current)


func _sync_clock_snapshot() -> Dictionary:
	if _sync_clock_provider.is_valid(): return _sync_clock_provider.call()
	return preload("sync_clock.gd").new().to_wire()


static func _delivery_credit_snapshot(delivery: Dictionary, include_details := true) -> Dictionary:
	# Credit belongs to the peer, independently of its stream/channel count.
	var peers: Dictionary = delivery.get("peers", {})
	var result := {"inflight_bytes": null, "measured_peers": 0, "unavailable_peers": 0,
		"omitted_peers": int(delivery.get("omitted_peers", 0)) + maxi(0, peers.size() - 64)}
	if include_details: result["peers"] = []
	var total := 0
	for peer: String in peers.keys().slice(0, 64):
		var feedback: Dictionary = peers[peer].get("feedback", {})
		var bytes: Variant = feedback.get("inflight_bytes")
		if not bytes is int or bytes < 0: bytes = null
		if include_details: result.peers.append({"peer": peer, "inflight_bytes": bytes})
		if bytes == null:
			result.unavailable_peers += 1
		else:
			result.measured_peers += 1
			total += int(bytes)
	if result.measured_peers > 0: result.inflight_bytes = total
	if not include_details: result["omitted_peer_details"] = result.measured_peers + result.unavailable_peers
	return result


static func _delivery_channel_rows(delivery: Dictionary) -> Array:
	# Flat wire rows keep per-channel counters inside the existing sanitizer depth.
	var rows: Array = []
	for peer: String in delivery.get("peers", {}):
		for channel: String in delivery.peers[peer].get("streams", {}):
			if rows.size() >= 64: return rows
			var row: Dictionary = delivery.peers[peer].streams[channel].duplicate(true)
			row["peer"] = peer; row["channel"] = channel
			rows.append(row)
	return rows

static func _delivery_traffic_rows(delivery: Dictionary) -> Array:
	# Flatten rates so the telemetry sanitizer retains every numeric field.
	var rows: Array = []
	for peer: String in delivery.get("peers", {}):
		if rows.size() >= 64: break
		var traffic: Dictionary = delivery.peers[peer].get("traffic", {})
		var row := {"peer": peer, "available": traffic.get("available", false),
			"sample_ms": traffic.get("sample_ms"), "interval_ms": traffic.get("interval_ms")}
		for kind: String in ["data", "ack"]:
			for field: String in traffic.get(kind, {}): row[kind + "_" + field] = traffic[kind][field]
		rows.append(row)
	return rows
