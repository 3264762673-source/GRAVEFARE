extends RefCounted
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## Passive, bounded protocol observations. No credentials, actor state or free-form
## load-failure messages enter this wire envelope. Uploads are deferred so a sink
## cannot reenter the transfer state machine from an observation.

const EVENT := MapTransferDiagnostic.EVENT
const MAX_EVENTS_PER_MINUTE := 240
const Metrics := preload("../monitoring/session_metrics.gd")

var _tokens := float(MAX_EVENTS_PER_MINUTE)
var _refilled_ms := Time.get_ticks_msec()
var _sequence := 0
var _suppressed := 0


func record(owner: Node, observation: MapTransferDiagnostic) -> void:
	var now := Time.get_ticks_msec()
	_tokens = minf(float(MAX_EVENTS_PER_MINUTE), _tokens + maxf(0.0, float(now - _refilled_ms)) * MAX_EVENTS_PER_MINUTE / 60000.0)
	_refilled_ms = now
	if _tokens < 1.0:
		_suppressed += 1
		return
	_tokens -= 1.0
	_sequence += 1
	var event := observation.copy()
	var server := owner.multiplayer.is_server()
	event.timestamp_ms = int(Time.get_unix_time_from_system() * 1000.0)
	event.monotonic_ms = now
	event.process_frame = Engine.get_process_frames()
	event.suppressed_events = _suppressed
	event.local_peer_id = owner.multiplayer.get_unique_id()
	event.peer_connection_status = owner.multiplayer.multiplayer_peer.get_connection_status() if owner.multiplayer.multiplayer_peer != null else -1
	_suppressed = 0
	var provider: Callable = owner.get("transfer_diagnostic_context")
	if provider.is_valid():
		var context: MapTransferDiagnosticContext = provider.call()
		event.context = context.copy() if context != null else null
	event.event_id = "map-transfer-%d-%d-%d" % [owner.get_instance_id(), now, _sequence]
	event.source_role = "server" if server else "client"
	event.log_level = _level(event)
	SdkLog.event(event.log_level, "map_transfer", event.to_wire())
	if not server:
		# setup() precedes collection during bootstrap. Resolve the collector after
		# that frame, fencing a stopped/replaced runtime before submitting anything.
		_submit.call_deferred(weakref(owner), event)


func _submit(owner_ref: WeakRef, event: MapTransferDiagnostic) -> void:
	var owner: Node = owner_ref.get_ref()
	var metrics := Metrics.instance()
	if is_instance_valid(owner) and metrics != null and metrics.get_parent() == owner:
		# Keep the control-plane route: the separate metrics host only accepts its
		# declared monitoring/error names. Its bounded queue owns upload retries.
		metrics.submit_diagnostic(event)


static func _level(event: MapTransferDiagnostic) -> GameWaveLog.Level:
	if event.stage == "entity_entry_failed":
		return SdkLog.Level.ERROR
	if event.engine_error != OK or event.stage in ["ready_timeout", "map_mount_failed", "map_load_failed", "load_failure_received"] \
			or event.reason == "invalid_map_name":
		return SdkLog.Level.WARN
	if event.stage in ["entry_completed", "completed_received"]:
		return SdkLog.Level.INFO
	return SdkLog.Level.DEBUG
