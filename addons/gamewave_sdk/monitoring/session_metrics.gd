## Per-session endpoint telemetry observer: frame time, execution, RTT, prediction and stream timing, reported as periodic snapshots and a final one when the session ends. Servers emit structured stdout; clients use the telemetry sink. Created automatically at single-player launch or when MoveSync starts a multiplayer session.
##
## Enabled by default; opt out with the project setting [code]gamewave_sdk/monitoring=false[/code] or per session with [code]{"monitoring": false}[/code]. Clients use [code]Platform.telemetry[/code] when available and opt into stdout through [code]gamewave_sdk/monitoring_stdout[/code]. Servers always use bounded stdout summaries for Runtime Host ingestion, with no automatic telemetry sink. Full stdout diagnostics require [code]gamewave_sdk/monitoring_stdout_full=true[/code].
## Automatic server reports build summaries directly; explicit [method report] and
## [method snapshot] retain complete local details.
## [codeblock]
## var metrics := SessionMetrics.ensure(root)  # idempotent
## metrics.report()                            # optional extra snapshot
## [/codeblock]
class_name SessionMetrics
extends Node
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

# Monitoring module and the telemetry event names used below.

const MonitoringScript := preload("res://addons/gamewave_sdk/monitoring/gamewave_monitoring.gd")
const BrowserFrameProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/browser_frame_probe.gd")
## Internal passive queue reader shared with transport admission.
const ChannelPeer := preload("res://addons/gamewave_sdk/transport/webrtc_channel_peer.gd")
## Event name of the periodic metrics snapshot.
const SNAPSHOT_EVENT := "gamewave.monitoring_snapshot"
## Event name of a client error report.
const CLIENT_ERROR_EVENT := "gamewave.client_error"
## Event names the standalone telemetry host accepts. Declaring them completes the
## sink's default routing; a sink that already chose its own routing keeps it.
const SEPARATE_HOST_EVENT_NAMES := [SNAPSHOT_EVENT, CLIENT_ERROR_EVENT, "gamewave.webrtc_health", "gamewave.sync_health"]
## Project setting that enables or disables session telemetry (default [code]true[/code]).
const SETTING := "gamewave_sdk/monitoring"
## Project setting that mirrors snapshots to stdout as JSON Lines.
const STDOUT_SETTING := "gamewave_sdk/monitoring_stdout"
## Default value of [member report_interval_seconds].
const DEFAULT_REPORT_INTERVAL_SECONDS := 10.0
## Default seconds between periodic client diagnostic summaries.
const DEFAULT_DIAGNOSTIC_INTERVAL_SECONDS := 60.0
## A 60Hz frame is 16.7ms; 40ms is where a hitch becomes visible as a stutter.
const DEFAULT_HITCH_THRESHOLD_MS := 40.0
## Autoload paths are resolved by name so this module keeps working without the
## platform, netfox, or any transport addon installed.
const PLATFORM_PATH := "/root/Platform"
const NETWORK_TIME_PATH := "/root/NetworkTime"
const NETWORK_ROLLBACK_PATH := "/root/NetworkRollback"
const SNAPSHOT_PATH := "/root/MoveSync/Snapshot"
## MoveSync runtime path; legacy Rollback owner corrections read its local Character.
const MOVE_SYNC_PATH := "/root/MoveSync"
## Ticks kept for owner correction when netfox exposes no history start.
const OWNER_TICKS_WITHOUT_HISTORY := 128

static var _current: SessionMetrics

## Internal latest pressure-sampler observation, bound to its physical peer.
class LinkHealth extends RefCounted:
	var peer: WeakRef
	var sampled_ms := -1
	var incarnation := ""
	var coverage := "unavailable"
	var rtt := -1.0
	var loss := -1.0
	var timeout := -1.0
	var buffered := -1
	var native_availability := ""
	var native_pending := -1
	var native_source := ""
	var native_scope := ""
	var observed_links := 0
	var omitted_links := 0
	func observe_queue(link: Dictionary) -> void:
		var channel: Variant = link.get("buffered_bytes")
		var observed: int = channel if channel is int and channel >= 0 else -1
		if link.has("native_send_queue"):
			var raw: Variant = link.native_send_queue
			var sample: Dictionary = raw if raw is Dictionary else {}
			var pending: Variant = sample.get("pending_bytes")
			var status := str(sample.get("availability", "unavailable"))
			if status not in ["available", "unsupported", "unavailable"] \
					or (status == "available" and (not pending is int or pending < 0)):
				status = "unavailable"
			if native_availability.is_empty():
				native_availability = status
				native_source = str(sample.get("source", ""))
				native_scope = str(sample.get("scope", ""))
			elif native_availability != status:
				native_availability = "unavailable"
			if status == "available":
				native_pending = maxi(native_pending, pending)
				observed = pending
			elif status != "unsupported":
				observed = -1
		buffered = maxi(buffered, observed)
	func queue_bytes() -> int:
		# Positive observations still establish pressure. Partial unknowns cannot
		# turn the remaining observed zero into an empty native-path claim.
		return -1 if native_availability == "unavailable" and buffered == 0 else buffered
	func to_wire(now: int) -> Dictionary:
		var pending := queue_bytes()
		var result := {"availability": "stale" if now - sampled_ms >= 3000 else "available", "coverage": coverage,
			"aggregation": "max_across_observed_links", "observed_links": observed_links, "omitted_links": omitted_links,
			"sample_age_ms": maxi(0, now - sampled_ms), "rtt_ms": rtt if rtt >= 0 and is_finite(rtt) else null,
			"packet_loss_ratio": loss if loss >= 0 and loss <= 1 else null,
			"probe_timeout_ratio": timeout if timeout >= 0 and timeout <= 1 else null,
			"buffered_bytes": pending if pending >= 0 else null,
			"buffered_bytes_scope": "native_pending_or_channel_fallback"}
		if not native_availability.is_empty():
			result["native_send_queue"] = {"availability": native_availability,
				"pending_bytes": native_pending if native_availability == "available" else null,
				"source": native_source, "scope": native_scope}
		return result

## Seconds between periodic snapshots; set by [method ensure] from its options before the node enters the tree.
var report_interval_seconds := DEFAULT_REPORT_INTERVAL_SECONDS
## Seconds between periodic client diagnostic summaries. Zero restores detailed
## client reports at every interval. Server automatic reports use summaries unless
## full stdout diagnostics are enabled; explicit [method report] stays detailed.
var diagnostic_interval_seconds := DEFAULT_DIAGNOSTIC_INTERVAL_SECONDS
## Frame time in milliseconds above which a frame counts as a hitch.
var hitch_threshold_ms := DEFAULT_HITCH_THRESHOLD_MS
## Whether snapshots are also written to stdout as JSON Lines.
var stdout_enabled := false

var _traffic := preload("enet_traffic.gd").new()
var _execution := preload("res://addons/gamewave_sdk/monitoring/execution_metrics.gd").new()
var _monitoring: MonitoringScript
var _sink: Variant
var _default_sink: Variant
var _custom_sink := false
var _platform_node: Node
## Autoloads are resolved once: `get_node_or_null()` parses the path on every call,
## and `_process` runs every frame.
var _network_time: Node
var _network_rollback: Node
var _snapshot_observer: Node
var _snapshot_lookup_frame := 0
var _finished := false
var _last_pressure_sample_ms := -1
var _pressure_peer: WeakRef
var _pressure_incarnation := ""
var _pressure_observing := false
var _link_health: LinkHealth
var _initial_diagnostic_tags: Dictionary = {}
var _server_observer := false
var _client_only := false
var _diagnostic_runtime: Node
var _diagnostic_peer := -1
var _diagnostic_epoch := -1
var _sync_incarnation := ""
var _diagnostic_id := Crypto.new().generate_random_bytes(12).hex_encode()
var _replayed_ticks := 0
var _oldest_replayed_tick := -1
var _replay_started_us := -1
var _move_sync: Node
## Legacy Rollback owner positions by tick, for the owner of [member _owner_id].
var _owner_positions: Dictionary = {}
var _owner_id := 0
## Untyped: an owner freed between loops must not be assigned to a typed variable.
var _loop_owner = null
var _correction_tick := -1
var _correction_error := -1.0
var _browser_probe: BrowserFrameProbe
var _transport_lifetime: Node
var _host_bridge: GameWaveHostBridge
var _host_connection_epoch := -1


## Starts session telemetry under `host`, or returns the running instance. Safe to
## call from every entry point: the second caller gets the first instance.
static func ensure(host: Node, options: Dictionary = {}) -> SessionMetrics:
	if _current != null and is_instance_valid(_current):
		if options.has("_transport_lifetime"):
			_current._bind_transport_lifetime(options._transport_lifetime)
		if options.has("diagnostic_tags"):
			_current._set_diagnostic_tags(options.diagnostic_tags.duplicate(true))
		_current._sync_default_sink()
		return _current
	var resolved := options.duplicate(true)
	if not is_enabled(resolved):
		return null
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return null
	var metrics := SessionMetrics.new()
	metrics.name = "SessionMetrics"
	metrics.report_interval_seconds = maxf(0.0, float(resolved.get("report_interval_seconds", DEFAULT_REPORT_INTERVAL_SECONDS)))
	metrics.diagnostic_interval_seconds = maxf(0.0, float(resolved.get("diagnostic_interval_seconds",
		ProjectSettings.get_setting("gamewave_sdk/monitoring_diagnostics_interval_seconds", DEFAULT_DIAGNOSTIC_INTERVAL_SECONDS))))
	metrics.hitch_threshold_ms = maxf(1.0, float(resolved.get("hitch_threshold_ms", DEFAULT_HITCH_THRESHOLD_MS)))
	metrics.stdout_enabled = bool(resolved.get("stdout_enabled", ProjectSettings.get_setting(STDOUT_SETTING,
		SdkLog.is_enabled(SdkLog.Level.TRACE, "monitoring"))))
	if resolved.has("sink"):
		metrics._sink = resolved["sink"]
		metrics._custom_sink = true
	metrics._transport_lifetime = resolved.get("_transport_lifetime")
	metrics._server_observer = bool(resolved.get("_server_observer", false))
	metrics._client_only = bool(resolved.get("_client_only", false))
	metrics._initial_diagnostic_tags = resolved.get("diagnostic_tags", {})
	host.add_child(metrics)
	_current = metrics
	return metrics


func _set_diagnostic_tags(values: Dictionary) -> void:
	if is_instance_valid(_monitoring):
		_monitoring._set_diagnostic_tags(values)
	else:
		_initial_diagnostic_tags.merge(values, true)


## Returns the running instance, or [code]null[/code] when none exists.
static func instance() -> SessionMetrics:
	return _current if _current != null and is_instance_valid(_current) else null


## Default on: a project opts out with the project setting, a session with
## `{"monitoring": false}`.
static func is_enabled(options: Dictionary = {}) -> bool:
	if options.has("monitoring"):
		var raw: Variant = options["monitoring"]
		return raw is bool and raw
	var setting: Variant = ProjectSettings.get_setting(SETTING, true)
	return not (setting is bool and not setting)


## Ends collection and attempts one final snapshot of the unreported interval.
## The existing event quota and downstream delivery policy still apply.
static func stop() -> void:
	var current := instance()
	if current != null:
		current.finish()


## One extra snapshot. Matching the monitoring module, this returns the payload it
## wrote; an empty dictionary means collection is not running.
func report() -> Dictionary:
	if _monitoring == null or not is_instance_valid(_monitoring):
		return {}
	_sync_default_sink()
	return _monitoring.call("report")


## Internal protocol observations use the same sink and bounded upload queue,
## without the custom-event debounce that would hide adjacent handshake stages.
## The caller owns the strictly redacted envelope and its observation budget.
func submit_diagnostic(event: MapTransferDiagnostic) -> void:
	if _finished or not is_instance_valid(_sink): return
	# This existing sink is the JSON upload boundary, not an internal record API.
	var wire := event.to_wire()
	if _sink.has_method("submit"):
		_sink.call_deferred("submit", [wire])
	elif _sink.has_method("record_event"):
		_sink.call_deferred("record_event", MapTransferDiagnostic.EVENT, wire)


# Internal lifetime observers own their bounded, payload-free records. They use
# the existing queue and delivery policy without consuming entry span budgets.
func _submit_lifetime(event_name: String, record: Dictionary, immediate: bool = false) -> bool:
	if _finished or not is_instance_valid(_sink): return false
	if _sink.has_method("record_event"):
		if immediate:
			var recorded: Variant = _sink.call("record_event", event_name, record)
			return recorded is bool and recorded
		_sink.call_deferred("record_event", event_name, record)
		return true
	elif _sink.has_method("submit"):
		var batch := [{"event_name": event_name, "schema_version": "1",
			"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0),
			"monotonic_ms": Time.get_ticks_msec(), "payload": record}]
		if immediate:
			var res: Variant = _sink.call("submit", batch)
			if res is SdkDataResult:
				var accepted: Variant = res.data.get("accepted", 0)
				return res.ok and (accepted is int or accepted is float) and int(accepted) > 0
			return res != false
		_sink.call_deferred("submit", batch)
		return true
	return false


## Current in-memory metrics without emitting a snapshot.
func snapshot() -> Dictionary:
	if _monitoring == null or not is_instance_valid(_monitoring):
		return {}
	var result: Dictionary = _monitoring.call("snapshot")
	result["execution"] = _execution.snapshot()
	return result


## The underlying monitoring node, for a host that wants the raw module.
func monitoring() -> Node:
	return _monitoring


## The host left the tree (scene change, process exit): emit the final snapshot
## best-effort, then let go of the singleton.
func _exit_tree() -> void:
	if not _finished:
		finish()


# An exit request may be withdrawn before shutdown commits. Keep sampling
# and leave the singleton intact until the original owner actually retires.
func _prepare_exit_snapshot(sink: Object) -> void:
	if _finished or _current != self or _sink != sink or not is_instance_valid(_monitoring) or _monitoring._sink != sink: return
	if not _should_report_final() or not _monitoring._can_background_report(true): return
	_sample_transport_traffic(Time.get_ticks_usec(), true)
	_monitoring._prepare_exit_snapshot(_final_warmup_commit())


# A single-player exit before two frame callbacks has no frame interval
# to upload. Preserve pending warmups even when startup was interrupted.
func _should_report_final() -> bool:
	if not _client_only: return true
	# Keep the session reserve available to the closing playtime and
	# lifecycle records even if their admission was deferred to another frame.
	if is_instance_valid(_sink) and _sink.has_method("_span_headroom") and not _sink.call("_span_headroom"): return false
	return _monitoring.presentation._frames > 0 or not _peek_shader_warmups().get("records", []).is_empty()


func _final_warmup_commit() -> Callable:
	if _monitoring._shader_warmup_commit == _commit_shader_warmups:
		var platform := get_node_or_null(PLATFORM_PATH)
		if is_instance_valid(platform): return _commit_platform_warmups.bind(weakref(platform))
	return _monitoring._shader_warmup_commit


## Ends collection: reports a final snapshot, disconnects signals, clears the singleton and frees the node. Does nothing when already finished. [method stop] calls it.
func finish() -> void:
	if _finished:
		return
	_sync_default_sink()
	_sample_transport_traffic(Time.get_ticks_usec(), true)
	_finished = true
	if not _client_only and is_instance_valid(_sink) and _sink.has_method("_retire_gameplay_pressure"):
		_sink.call("_retire_gameplay_pressure")
	_execution.close()
	set_process(false)
	if _browser_probe != null:
		_browser_probe.stop()
	# A final-report listener may synchronously start the next session. Publish
	# retirement before calling user-controlled sink/signal code.
	if _current == self:
		_current = null
	if is_instance_valid(_monitoring) and _should_report_final():
		# Bind the original platform, never this retiring scene or a successor.
		_monitoring._shader_warmup_commit = _final_warmup_commit()
		_monitoring._final_report()
	_disconnect_signals()
	if is_inside_tree():
		queue_free()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_network_time = get_node_or_null(NETWORK_TIME_PATH)
	_network_rollback = get_node_or_null(NETWORK_ROLLBACK_PATH)
	_monitoring = MonitoringScript.new()
	_monitoring.name = "Monitoring"
	_monitoring._external_frame_observer = true
	_monitoring._execution = _execution
	_monitoring._sync_clock_provider = _sync_clock_snapshot
	_execution.performance = _monitoring.performance
	_monitoring._transport_provider = _transport_snapshot
	_monitoring._transport_summary_provider = _transport_summary
	_monitoring._link_health_provider = _link_health_snapshot
	_monitoring._delivery_provider = _delivery_snapshot
	_monitoring._delivery_credit_provider = _delivery_snapshot.bind(false)
	_monitoring._context_provider = _refresh_diagnostic_context
	if not _server_observer:
		_monitoring._shader_warmup_provider = _peek_shader_warmups
		_monitoring._shader_warmup_commit = _commit_shader_warmups
	_diagnostic_runtime = get_node_or_null(MOVE_SYNC_PATH)
	_monitoring._source_role = "server" if _server_observer else "client"
	_monitoring._set_diagnostic_tags(_initial_diagnostic_tags)
	_initial_diagnostic_tags = {}
	_monitoring.set_tags({"client_instance_id": _diagnostic_id, "process_id": OS.get_process_id()})
	add_child(_monitoring)
	_monitoring.call("configure", {
		"report_interval_seconds": report_interval_seconds,
		"diagnostic_interval_seconds": 0.0 if _server_observer else diagnostic_interval_seconds,
		"hitch_threshold_ms": hitch_threshold_ms,
		"stdout_enabled": stdout_enabled,
	})
	if _server_observer:
		_monitoring.stdout_enabled = true
		_monitoring.set_tags({"game_id": str(ProjectSettings.get_setting("platform_sdk/game_id", ""))})
	if _sink != null:
		_custom_sink = true
	_sink = null if _server_observer else _resolve_sink()
	_default_sink = null if (_server_observer or _custom_sink) else _sink
	_attach_sink()
	if not _client_only and is_instance_valid(_sink) and _sink.has_method("_begin_gameplay_pressure"):
		_sink.call("_begin_gameplay_pressure")
		_pressure_observing = true
	_browser_probe = BrowserFrameProbe.new()
	_browser_probe.start(hitch_threshold_ms)
	_monitoring.set("_browser_probe", _browser_probe)
	# Single-player games have no gameplay link to warm up, throttle or
	# report. Leave their lifecycle uploads on the normal telemetry budget.
	if _client_only: return
	_connect_signals()
	_execution.attach(_network_time)
	_bind_transport_lifetime(_transport_lifetime)
	_connect_snapshot_signals()
	if not _server_observer:
		_attach_host_bridge()
	set_process(true)


func _attach_host_bridge() -> void:
	_host_bridge = await GameWave.host_bridge()


## Frame time, plus the RTT netfox measures for the authoritative peer. netfox
## measures monotonic elapsed time; `remote_rtt` is seconds while the monitoring contract
## is milliseconds; a server or a peer without a time sync reports 0.
func _process(_delta: float) -> void:
	if _finished or _monitoring == null or not is_instance_valid(_monitoring):
		return
	var now_us := Time.get_ticks_usec()
	_execution.stage("engine_process_ms", Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	_execution.stage("engine_physics_ms", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	_monitoring._observe_frame(now_us, hitch_threshold_ms)
	if _client_only:
		_sync_default_sink()
		_monitoring._report_if_due(now_us)
		return
	# SessionMetrics can start before MoveSync when a host calls ensure() early.
	# Retry infrequently; the normal runtime path attaches synchronously.
	if not is_instance_valid(_snapshot_observer):
		_snapshot_lookup_frame += 1
		if _snapshot_lookup_frame >= 30:
			_snapshot_lookup_frame = 0
			_connect_snapshot_signals()
	if not is_instance_valid(_network_time):
		_network_time = get_node_or_null(NETWORK_TIME_PATH)
	if _network_time != null:
		var raw_rtt: Variant = _network_time.get("remote_rtt")
		if raw_rtt is int or raw_rtt is float:
			var rtt_ms := float(raw_rtt) * 1000.0
			if is_finite(rtt_ms) and rtt_ms > 0.0:
				_monitoring.record_rtt(rtt_ms)
	_sync_default_sink()
	_sample_transport_traffic(now_us)
	_sample_upload_pressure(now_us / 1000)
	_monitoring._report_if_due(now_us)


## netfox replays every tick between the authoritative state it just received and
## the current predicted tick: the range is the client's real sync debt.
func _connect_signals() -> void:
	if not is_instance_valid(_network_rollback):
		_network_rollback = get_node_or_null(NETWORK_ROLLBACK_PATH)
	if _network_rollback == null or not _network_rollback.has_signal("before_loop"):
		return
	_network_rollback.connect("before_loop", _on_rollback_loop_started)
	_network_rollback.connect("after_process_tick", _on_rollback_tick_replayed)
	_network_rollback.connect("after_loop", _on_rollback_loop_finished)


func _connect_snapshot_signals() -> void:
	var snapshot := get_node_or_null(SNAPSHOT_PATH)
	if snapshot != null:
		_attach_snapshot(snapshot)


## Internal runtime handoff. The MoveSync runtime creates the Snapshot node before
## starting telemetry, so it can attach without a path lookup.
func _attach_snapshot(snapshot: Node) -> void:
	if _finished or snapshot == null or not is_instance_valid(snapshot):
		return
	if _snapshot_observer == snapshot:
		return
	_disconnect_snapshot_signals()
	_snapshot_observer = snapshot
	if _snapshot_observer.has_signal("snapshot_observed"):
		_snapshot_observer.connect("snapshot_observed", _on_snapshot_observed)
	if _snapshot_observer.has_signal("render_target_observed"):
		_snapshot_observer.connect("render_target_observed", _on_render_target_observed)
	if _snapshot_observer.has_signal("prediction_replayed"):
		_snapshot_observer.connect("prediction_replayed", _on_prediction_replayed)
	if _snapshot_observer.has_signal("prediction_replay_measured"):
		_snapshot_observer.connect("prediction_replay_measured", _on_prediction_replay_measured)
	if _snapshot_observer.has_signal("prediction_corrected"):
		_snapshot_observer.connect("prediction_corrected", _on_prediction_corrected)


func _disconnect_snapshot_signals() -> void:
	if not is_instance_valid(_snapshot_observer):
		_snapshot_observer = null
		return
	if _snapshot_observer.has_signal("snapshot_observed"):
		var snapshot_callable := Callable(self, "_on_snapshot_observed")
		if _snapshot_observer.is_connected("snapshot_observed", snapshot_callable):
			_snapshot_observer.disconnect("snapshot_observed", snapshot_callable)
	if _snapshot_observer.has_signal("render_target_observed"):
		var render_callable := Callable(self, "_on_render_target_observed")
		if _snapshot_observer.is_connected("render_target_observed", render_callable):
			_snapshot_observer.disconnect("render_target_observed", render_callable)
	if _snapshot_observer.has_signal("prediction_replayed"):
		var replay_callable := Callable(self, "_on_prediction_replayed")
		if _snapshot_observer.is_connected("prediction_replayed", replay_callable):
			_snapshot_observer.disconnect("prediction_replayed", replay_callable)
	if _snapshot_observer.has_signal("prediction_corrected"):
		var correction_callable := Callable(self, "_on_prediction_corrected")
		if _snapshot_observer.is_connected("prediction_corrected", correction_callable):
			_snapshot_observer.disconnect("prediction_corrected", correction_callable)
	if _snapshot_observer.has_signal("prediction_replay_measured") and _snapshot_observer.is_connected("prediction_replay_measured", _on_prediction_replay_measured):
		_snapshot_observer.disconnect("prediction_replay_measured", _on_prediction_replay_measured)
	_snapshot_observer = null


func _on_snapshot_observed(server_tick: int, local_tick: int, age_ms: float, received_at_ms: int) -> void:
	if _finished or _monitoring == null or not is_instance_valid(_monitoring):
		return
	_monitoring.call("record_snapshot", server_tick, local_tick, age_ms, "server", received_at_ms)
	var raw_epoch: Variant = _diagnostic_runtime.current_map_epoch() if is_instance_valid(_diagnostic_runtime) and _diagnostic_runtime.has_method("current_map_epoch") else 0
	var epoch: int = int(raw_epoch) if raw_epoch is int else 0
	_refresh_diagnostic_context()
	if _network_time != null:
		var raw_tickrate: Variant = _network_time.get("tickrate")
		if raw_tickrate is int or raw_tickrate is float:
			_monitoring._lag.received("sdk_player", server_tick, server_tick, local_tick,
				float(raw_tickrate), epoch, 0.0, received_at_ms)


func _on_render_target_observed(latest_server_tick: float, render_target_tick: float) -> void:
	if _finished or _monitoring == null or not is_instance_valid(_monitoring):
		return
	_monitoring.call("record_render_target", latest_server_tick, render_target_tick, "server")


func _on_prediction_replayed(ticks: int) -> void:
	if _finished or _monitoring == null or not is_instance_valid(_monitoring):
		return
	_monitoring.call("record_prediction_replay", ticks, "server")


func _on_prediction_replay_measured(duration_us: int) -> void:
	if _finished or not is_instance_valid(_monitoring): return
	_monitoring.sync_metrics("server")._record_replay_duration(duration_us / 1000.0, Time.get_ticks_msec())


func _on_prediction_corrected(position_error: float) -> void:
	if _finished or _monitoring == null or not is_instance_valid(_monitoring):
		return
	_monitoring.call("record_correction", position_error, -1.0, "server", false)


func _disconnect_signals() -> void:
	_bind_transport_lifetime(null)
	if _network_rollback != null:
		for signal_name in ["before_loop", "after_process_tick", "after_loop"]:
			var callable := Callable(self, _callback_for(signal_name))
			if _network_rollback.has_signal(signal_name) and _network_rollback.is_connected(signal_name, callable):
				_network_rollback.disconnect(signal_name, callable)
	_disconnect_snapshot_signals()


func _bind_transport_lifetime(source: Node) -> void:
	if is_instance_valid(_transport_lifetime) and _transport_lifetime.is_connected("_retiring", finish):
		_transport_lifetime.disconnect("_retiring", finish)
	_transport_lifetime = source
	if not _finished and is_instance_valid(source) and source.has_signal("_retiring"):
		source.connect("_retiring", finish)


func _callback_for(signal_name: String) -> String:
	match signal_name:
		"before_loop":
			return "_on_rollback_loop_started"
		"after_process_tick":
			return "_on_rollback_tick_replayed"
		_:
			return "_on_rollback_loop_finished"


func _on_rollback_loop_started() -> void:
	if _finished: return
	_replay_started_us = Time.get_ticks_usec()
	_replayed_ticks = 0
	_oldest_replayed_tick = -1
	_loop_owner = _rollback_owner()
	_correction_tick = -1
	_correction_error = -1.0


func _on_rollback_tick_replayed(tick: int) -> void:
	if _finished: return
	_replayed_ticks += 1
	_oldest_replayed_tick = tick if _oldest_replayed_tick < 0 else mini(_oldest_replayed_tick, tick)
	_observe_owner_tick(tick)


func _on_rollback_loop_finished() -> void:
	if _finished or _monitoring == null or not is_instance_valid(_monitoring):
		return
	if _replay_started_us >= 0:
		var now_us := Time.get_ticks_usec()
		_monitoring.sync_metrics()._record_replay_duration((now_us - _replay_started_us) / 1000.0, now_us / 1000)
		_replay_started_us = -1
	# The newest tick predicted earlier is the one the player saw jump.
	if _correction_tick >= 0 and _correction_error > 0.000001:
		_monitoring.call("record_correction", _correction_error, -1.0)
	_correction_tick = -1
	_loop_owner = null
	_trim_owner_positions()
	if _replayed_ticks <= 0 or _oldest_replayed_tick < 0:
		return
	var time := _network_time
	var raw_tick: Variant = time.get("tick") if is_instance_valid(time) else null
	var raw_ticktime: Variant = time.get("ticktime") if is_instance_valid(time) else null
	var local_tick: int = int(raw_tick) if raw_tick is int else _oldest_replayed_tick
	var ticktime: float = float(raw_ticktime) if (raw_ticktime is int or raw_ticktime is float) and is_finite(float(raw_ticktime)) else 0.0
	var age_ms := maxf(0.0, float(local_tick - _oldest_replayed_tick) * ticktime * 1000.0)
	_monitoring.call("record_snapshot", _oldest_replayed_tick, local_tick, age_ms)
	_monitoring.call("record_prediction_replay", _replayed_ticks)
	_replayed_ticks = 0
	_oldest_replayed_tick = -1


## The local Character while legacy Rollback is active, otherwise null. Snapshot
## and Typed report owner corrections through their own observers.
func _rollback_owner() -> Node:
	if not is_instance_valid(_move_sync):
		_move_sync = get_node_or_null(MOVE_SYNC_PATH)
	if _move_sync == null or not _move_sync.has_method("mode") or _move_sync.call("mode") != "rollback" \
			or _move_sync.get("_typed") != null:
		return null
	var owner = _move_sync.get("mine")
	return owner if is_instance_valid(owner) and (owner is Node3D or owner is Node2D) else null


## netfox emits after_process_tick when it first predicts a tick and again whenever
## an authoritative state replays it. Comparing one tick at the same signal does not
## depend on new ticks in the loop, the display offset or the order of handlers.
func _observe_owner_tick(tick: int) -> void:
	if not is_instance_valid(_loop_owner):
		_owner_positions.clear()
		_owner_id = 0
		return
	if _loop_owner.get_instance_id() != _owner_id:
		# A respawn or map change replaces the Character; its history is unrelated.
		_owner_positions.clear()
		_owner_id = _loop_owner.get_instance_id()
	var position: Variant = _loop_owner.global_position
	var previous: Variant = _owner_positions.get(tick)
	if previous != null and typeof(previous) == typeof(position) and tick > _correction_tick:
		_correction_tick = tick
		_correction_error = (position - previous).length()
	_owner_positions[tick] = position


func _trim_owner_positions() -> void:
	if _owner_positions.is_empty():
		return
	var start: Variant = _network_rollback.get("history_start") if is_instance_valid(_network_rollback) else null
	var oldest: int = start if start is int else int(_owner_positions.keys().max()) - OWNER_TICKS_WITHOUT_HISTORY
	for tick: int in _owner_positions.keys():
		if tick < oldest:
			_owner_positions.erase(tick)


## `Platform.telemetry` when the platform is present, otherwise no upload sink.
## `options.sink` overrides both, which is how tests and custom hosts inject one.
func _resolve_sink() -> Variant:
	var sink: Variant = _sink
	if sink == null:
		var platform := _resolve_platform()
		if platform == null:
			return null
		sink = platform.get("telemetry")
	if sink == null:
		return null
	_declare_separate_host_names(sink)
	return sink


func _resolve_platform() -> Node:
	if not is_instance_valid(_platform_node):
		_platform_node = get_node_or_null(PLATFORM_PATH)
	return _platform_node


func _attach_sink() -> void:
	_monitoring.attach_event_sink(_sink)
	if is_instance_valid(_sink) and _sink.has_method("_bind_exit_metrics"):
		_sink.call("_bind_exit_metrics", self)


func _sync_default_sink() -> void:
	if _server_observer or _custom_sink or _finished or not is_instance_valid(_monitoring):
		return
	if _sink != _default_sink or _monitoring.get("_sink") != _default_sink:
		return
	var platform := _resolve_platform()
	var live_sink: Variant = platform.get("telemetry") if is_instance_valid(platform) else null
	if live_sink == _default_sink:
		return
	if _pressure_observing and is_instance_valid(_default_sink) and _default_sink.has_method("_retire_gameplay_pressure"):
		_default_sink.call("_retire_gameplay_pressure")
	_pressure_observing = false
	_default_sink = live_sink
	_sink = live_sink
	if is_instance_valid(_sink):
		_declare_separate_host_names(_sink)
	_attach_sink()
	if not _client_only and is_instance_valid(_sink) and _sink.has_method("_begin_gameplay_pressure"):
		_sink.call("_begin_gameplay_pressure")
		_pressure_observing = true


func _peek_shader_warmups() -> Dictionary:
	var platform := get_node_or_null(PLATFORM_PATH)
	if is_instance_valid(platform) and platform.has_method("_peek_pending_shader_warmups"):
		var raw: Variant = platform.call("_peek_pending_shader_warmups")
		if raw is Dictionary:
			return raw
	return {}


func _commit_shader_warmups(cursor: Variant) -> void:
	var platform := get_node_or_null(PLATFORM_PATH)
	if is_instance_valid(platform): _commit_platform_warmups(cursor, weakref(platform))


static func _commit_platform_warmups(cursor: Variant, original: WeakRef) -> void:
	if not cursor is Dictionary: return
	var platform: Object = original.get_ref()
	if is_instance_valid(platform) and platform.has_method("_commit_pending_shader_warmups"):
		var cur: Dictionary = cursor
		platform.call("_commit_pending_shader_warmups", int(cur.get("epoch", -1)), int(cur.get("max_seq", 0)))


## The standalone telemetry host only accepts these names, and a batch carrying an
## unknown one is rejected as a whole. Declaring them here keeps the sink's
## default routing complete without every game repeating the list; a sink that
## already routes explicitly is left alone.
func _declare_separate_host_names(telemetry: Variant) -> void:
	if not (telemetry is Object):
		return
	if telemetry.has_method("register_default_separate_host_event_names"):
		telemetry.call("register_default_separate_host_event_names", SEPARATE_HOST_EVENT_NAMES.duplicate())
		return
	if not telemetry.has_method("configure"):
		return
	var declared: Variant = telemetry.get("separate_host_event_names")
	if declared is Array and not (declared as Array).is_empty():
		return
	telemetry.call("configure", {"separate_host_event_names": SEPARATE_HOST_EVENT_NAMES.duplicate()})


func _refresh_diagnostic_context() -> void:
	if _finished: return
	if not is_instance_valid(_diagnostic_runtime): _diagnostic_runtime = get_node_or_null(MOVE_SYNC_PATH)
	var transport := multiplayer.multiplayer_peer
	if transport == null or transport is OfflineMultiplayerPeer or transport.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return
	if is_instance_valid(_diagnostic_runtime) and _diagnostic_runtime.has_method("current_map_epoch"):
		var peer := multiplayer.get_unique_id()
		var epoch: int = _diagnostic_runtime.current_map_epoch()
		if peer == _diagnostic_peer and epoch == _diagnostic_epoch: return
		_diagnostic_peer = peer; _diagnostic_epoch = epoch
		_monitoring.set_tags({"local_peer_id": peer, "map_epoch": epoch,
			"map_id": str(_diagnostic_runtime.current_map())})


# Read existing counters at most once a second. No extra probe packets, no
# transport-owned telemetry policy and no RTT/gap-based gameplay decisions.
func _sample_upload_pressure(now_ms: int) -> void:
	if _finished or _server_observer:
		return
	var upload_pressure: bool = is_instance_valid(_sink) and _sink.has_method("_observe_gameplay_pressure")
	var host_rtt := is_instance_valid(_host_bridge) and _host_bridge._can_report_network()
	if not upload_pressure and not host_rtt:
		return
	var observed_peer := multiplayer.multiplayer_peer
	var incarnation := _sync_incarnation
	if observed_peer == null or observed_peer is OfflineMultiplayerPeer or observed_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		_link_health = null
		if _pressure_observing and upload_pressure and _sink.has_method("_retire_gameplay_pressure"):
			_sink.call("_retire_gameplay_pressure")
		_pressure_peer = null; _pressure_observing = false
		_host_connection_epoch = -1
		return
	# Identity checks are O(1) before the sampling throttle. A replacement peer
	# cannot drain queued HTTP using the previous link's healthy observation.
	if _pressure_peer == null or _pressure_peer.get_ref() != observed_peer or _pressure_incarnation != incarnation:
		_pressure_peer = weakref(observed_peer); _pressure_incarnation = incarnation
		_last_pressure_sample_ms = -1
		_host_connection_epoch = -1
		if upload_pressure and _sink.has_method("_retire_gameplay_pressure"): _sink.call("_retire_gameplay_pressure")
		if upload_pressure and _sink.has_method("_begin_gameplay_pressure"):
			_sink.call("_begin_gameplay_pressure")
			_pressure_observing = true
	if _last_pressure_sample_ms >= 0 and now_ms - _last_pressure_sample_ms < 1000: return
	_last_pressure_sample_ms = now_ms
	var view := _transport_snapshot()
	if _finished or observed_peer != multiplayer.multiplayer_peer or incarnation != _sync_incarnation:
		_link_health = null
		return
	if host_rtt and not multiplayer.is_server():
		_report_host_rtt(view)
	if not upload_pressure:
		return
	var health := LinkHealth.new()
	health.peer = weakref(observed_peer) if observed_peer != null else null
	health.incarnation = incarnation
	health.sampled_ms = now_ms
	health.coverage = str(view.get("coverage", "unavailable"))
	health.observed_links = view.get("peers", {}).size()
	var raw_omitted: Variant = view.get("omitted_peers", 0)
	health.omitted_links = int(raw_omitted) if raw_omitted is int else 0
	var rtt := -1.0
	var loss := -1.0
	for peer: Dictionary in view.get("peers", {}).values():
		if peer.get("rtt_ms") is float or peer.get("rtt_ms") is int:
			rtt = maxf(rtt, float(peer.rtt_ms))
		if peer.get("packet_loss_ratio") is float or peer.get("packet_loss_ratio") is int:
			loss = maxf(loss, float(peer.packet_loss_ratio))
		health.observe_queue(peer)
		if peer.get("probe_timeout_ratio") is float or peer.get("probe_timeout_ratio") is int:
			health.timeout = maxf(health.timeout, float(peer.probe_timeout_ratio))
	if rtt < 0.0 and is_instance_valid(_network_time):
		var raw_clock_rtt: Variant = _network_time.get("remote_rtt")
		if raw_clock_rtt is int or raw_clock_rtt is float:
			var clock_rtt := float(raw_clock_rtt) * 1000.0
			if clock_rtt > 0.0 and is_finite(clock_rtt): rtt = clock_rtt
	var buffered := health.queue_bytes()
	health.rtt = rtt; health.loss = loss
	_link_health = health if rtt >= 0 or loss >= 0 or buffered >= 0 or health.timeout >= 0 or not health.native_availability.is_empty() else null
	var outbound := -1.0
	for row: Dictionary in view.get("traffic", {}).values():
		if row.get("outbound_bytes_per_second") is float or row.get("outbound_bytes_per_second") is int:
			outbound = maxf(0.0, outbound) + maxf(0.0, float(row.outbound_bytes_per_second))
	var raw_backlog: Variant = _network_time.call("diagnostic_backlog_ticks") if is_instance_valid(_network_time) and _network_time.has_method("diagnostic_backlog_ticks") else 0
	var backlog: int = int(raw_backlog) if raw_backlog is int else 0
	if rtt >= 0.0 or loss >= 0.0 or buffered >= 0 or backlog >= 2:
		if _sink.has_method("_observe_gameplay_uplink"):
			_sink.call("_observe_gameplay_uplink", rtt, loss, buffered, outbound, backlog, health.timeout)
		else:
			_sink.call("_observe_gameplay_pressure", rtt, loss, buffered)

# The authority's direct link contributes RTT, with no extra probe packets.
# Do not substitute netfox clock RTT for a transport's missing measurement.
func _report_host_rtt(view: Dictionary) -> void:
	var peer: Dictionary = view.get("peers", {}).get("1", {})
	var source := "enet" if view.get("coverage") == "enet" else str(peer.get("coverage", ""))
	var rtt: Variant = peer.get("rtt_ms")
	if source not in ["enet", "webrtc_probe"] or not (rtt is int or rtt is float) or not is_finite(rtt):
		return
	var age: Variant = 0 if source == "enet" else peer.get("sample_age_ms")
	if not (age is int or age is float) or not is_finite(age) or age < 0 or age > 10000:
		return
	if _host_connection_epoch < 0:
		_host_connection_epoch = _host_bridge._next_network_epoch()
	_host_bridge.report_network({"connection_epoch": _host_connection_epoch, "source": source,
		"rtt_ms": rtt, "sample_age_ms": ceili(age)})


func _link_health_snapshot() -> Dictionary:
	if _finished: return {"availability": "stopped"}
	if not is_inside_tree() or _link_health == null or _link_health.peer == null or _link_health.incarnation != _sync_incarnation: return {"availability": "unavailable"}
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED or _link_health.peer.get_ref() != peer:
		return {"availability": "unavailable"}
	return _link_health.to_wire(Time.get_ticks_msec())


func _sample_transport_traffic(now: int, final := false) -> void:
	if not is_inside_tree(): return
	var peer := multiplayer.multiplayer_peer
	var source: Object
	if peer != null and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		if peer is ENetMultiplayerPeer and peer.is_server_relay_supported(): source = peer.host
		elif peer.has_method("_enet_pop_counters"): source = peer
	_traffic.sample(source, now, final)


func _transport_summary() -> Dictionary:
	var peer := multiplayer.multiplayer_peer
	if peer == null: return {"coverage": "unavailable"}
	if peer.has_method("_lag_transport_summary"):
		return peer.call("_lag_transport_summary")
	var kind := "enet" if peer is ENetMultiplayerPeer else "webrtc" if peer is WebRTCMultiplayerPeer else peer.get_class()
	var result := {"transport": kind, "coverage": "aggregate_only", "peer_details_omitted": true,
		"queued_packets": peer.get_available_packet_count()}
	if peer is ENetMultiplayerPeer and peer.is_server_relay_supported():
		result["traffic"] = {"enet_udp": _traffic.snapshot(peer.host)}
	elif peer.has_method("_enet_pop_counters"):
		result["traffic"] = {"enet_udp": _traffic.snapshot(peer)}
	else:
		result["traffic_coverage"] = "native_byte_counters_unavailable"
	return result


func _transport_snapshot() -> Dictionary:
	var peer := multiplayer.multiplayer_peer
	if peer == null: return {"coverage": "unavailable"}
	if peer.has_method("_lag_transport_snapshot"):
		var view: Dictionary = peer.call("_lag_transport_snapshot")
		if peer.has_method("_enet_pop_counters"): view["traffic"] = {"enet_udp": _traffic.snapshot(peer)}
		return view
	if peer is ENetMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		var links := {}
		# Clients also see relayed players in SceneMultiplayer, but ENet only
		# exposes their direct server link. Mesh peers retain their direct IDs.
		var ids := multiplayer.get_peers()
		if peer.is_server_relay_supported() and not multiplayer.is_server():
			ids = PackedInt32Array([1])
		for id: int in ids.slice(0, 64):
			if id != multiplayer.get_unique_id(): links[str(id)] = _enet_snapshot(peer.get_peer(id))
		return {"coverage": "enet", "transport": "enet", "peers": links, "queued_packets": peer.get_available_packet_count(),
			"traffic": {"enet_udp": _traffic.snapshot(peer.host)} if peer.is_server_relay_supported() else {}, "omitted_peers": maxi(0, ids.size() - 64)}
	if peer is WebRTCMultiplayerPeer:
		return _webrtc_snapshot(peer)
	if peer.has_method("diagnostics_snapshot"): return peer.call("diagnostics_snapshot")
	return {"coverage": "rtt_only_transport_counters_unavailable", "transport": peer.get_class()}

static func _enet_snapshot(peer: ENetPacketPeer) -> Dictionary:
	if peer == null: return {"coverage": "unavailable"}
	return {"rtt_ms": peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME),
		"rtt_variance_ms": peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE),
		"packet_loss_ratio": peer.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / float(ENetPacketPeer.PACKET_LOSS_SCALE),
		"measurement": "enet_protocol_estimate_not_world_sequence_loss"}


func _bind_sync_connection(incarnation: String) -> void:
	if _finished or incarnation == _sync_incarnation or not is_instance_valid(_monitoring): return
	if not _sync_incarnation.is_empty():
		_monitoring.retire_stream("sdk_player")
		_monitoring.sync_metrics("server").reset()
	_sync_incarnation = incarnation
	_link_health = null
	_monitoring.set_tags({"sync_connection_id": incarnation})


static func _webrtc_snapshot(peer: WebRTCMultiplayerPeer) -> Dictionary:
	var links := {}
	var ids := peer.get_peers().keys()
	for id: int in ids.slice(0, 64):
		if not peer.has_peer(id): continue
		var view := peer.get_peer(id)
		var connection: WebRTCPeerConnection = view.get("connection")
		var channels: Array = view.get("channels", [])
		var link := _webrtc_link_snapshot(connection, peer.get_unique_id() == 1)
		var buffered := 0
		var open_channels := 0
		var observable := true
		for channel: WebRTCDataChannel in channels:
			if channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
				var amount := channel.get_buffered_amount()
				if amount < 0 or (channel.get_script() != null and not channel.has_method("_get_buffered_amount")):
					observable = false
				else:
					buffered += amount
				open_channels += 1
		if not peer.has_peer(id): continue
		var current := peer.get_peer(id)
		if current.get("connection") != connection or current.get("channels", []) != channels: continue
		if open_channels > 0:
			link["buffered_bytes"] = buffered if observable else null
			link["buffered_bytes_scope"] = "local_channel_buffers"
		links[str(id)] = link
	return {"coverage": "webrtc", "transport": "webrtc", "peers": links, "queued_packets": peer.get_available_packet_count(),
		"traffic_coverage": "native_byte_counters_unsupported", "omitted_peers": maxi(0, ids.size() - 64)}

static func _webrtc_link_snapshot(connection: WebRTCPeerConnection, server := false) -> Dictionary:
	var result := {"coverage": "unavailable", "reason": "peer_not_instrumented"}
	if connection != null and connection.has_method("_lag_snapshot"):
		var observed: Dictionary = connection.call("_lag_snapshot")
		result = observed.duplicate()
	result["native_send_queue"] = ChannelPeer._native_send_queue_snapshot(connection, server)
	return result


func _sync_clock_snapshot() -> Dictionary:
	var clock := preload("sync_clock.gd").new()
	if _finished:
		clock.tick_status = "stopped"; clock.prediction_status = "stopped"
		return clock.to_wire()
	if not is_instance_valid(_diagnostic_runtime): _diagnostic_runtime = get_node_or_null(MOVE_SYNC_PATH)
	if is_instance_valid(_diagnostic_runtime) and _diagnostic_runtime.has_method("_monitoring_sync_clock"):
		clock = _diagnostic_runtime.call("_monitoring_sync_clock")
	return clock.to_wire()

func _delivery_snapshot(include_details := true) -> Dictionary:
	if not is_instance_valid(_diagnostic_runtime): _diagnostic_runtime = get_node_or_null(MOVE_SYNC_PATH)
	if is_instance_valid(_diagnostic_runtime) and _diagnostic_runtime.has_method("_monitoring_delivery"):
		return _diagnostic_runtime.call("_monitoring_delivery") if include_details else _diagnostic_runtime.call("_monitoring_delivery", false)
	return {"available": false}
