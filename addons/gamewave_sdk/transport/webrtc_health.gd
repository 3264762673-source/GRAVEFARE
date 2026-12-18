extends RefCounted

## Internal passive lifetime observer. Never polls or drains the game peer,
## sends probes, closes connections, or makes recovery decisions.
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const WebProbe := preload("./webrtc_web_probe.gd")
const Metrics := preload("res://addons/gamewave_sdk/monitoring/session_metrics.gd")
const EVENT := "gamewave.webrtc_health"
const INTERVAL_MS := 10000
var _scope: Dictionary = {}
var _sink: WeakRef
var _web: RefCounted
var _tokens: Dictionary[int, String] = {}
var _last_report_ms := -1
var _last_poll_ms := -1
var _max_poll_gap_ms := 0
var _last_web_poll_ms := -1
var _enabled := false


func _start(probe: RefCounted, role: StringName, incarnation: String) -> void:
	_enabled = bool(ProjectSettings.get_setting("gamewave_sdk/connection_diagnostics", false))
	_scope = {"role": str(role), "transport_incarnation": incarnation}
	if not _enabled: return
	if probe != null:
		_scope.merge(probe.get("_scope").duplicate())
		_sink = probe.get("_telemetry")
	_web = WebProbe.new()
	_web._start()
	_last_report_ms = Time.get_ticks_msec()
	_last_poll_ms = _last_report_ms


func _begin(peer_id: int, incarnation: int) -> void:
	if not _enabled: return
	var token := "%s:%d:%d" % [_scope.transport_incarnation, peer_id, incarnation]
	_tokens[peer_id] = token
	_web._begin(token)


func _end() -> void:
	if _enabled: _web._end()


func _forget(peer_id: int, connection: WebRTCPeerConnection = null, reason := "peer_removed") -> void:
	if _enabled and _tokens.has(peer_id):
		var terminal := {"peer_id": peer_id, "reason": reason,
			"browser": _web._snapshot(_tokens[peer_id])}
		if connection != null:
			terminal["connection_state"] = connection.get_connection_state()
			terminal["gathering_state"] = connection.get_gathering_state()
			terminal["signaling_state"] = connection.get_signaling_state()
		_write({"terminal_peer": terminal})
	if _web != null and _tokens.has(peer_id): _web._forget(_tokens[peer_id])
	_tokens.erase(peer_id)


func _poll(provider: Callable, force := false, reason := "periodic") -> void:
	if not _enabled or not provider.is_valid(): return
	var now := Time.get_ticks_msec()
	if _last_poll_ms >= 0: _max_poll_gap_ms = maxi(_max_poll_gap_ms, now - _last_poll_ms)
	_last_poll_ms = now
	if now - _last_web_poll_ms >= 1000:
		_web._poll()
		_last_web_poll_ms = now
	if not force and now - _last_report_ms < INTERVAL_MS: return
	var record := _scope.duplicate()
	var view: Dictionary = provider.call()
	for peer: Dictionary in view.get("peer_channels", []):
		var id := int(peer.get("peer_id", 0))
		peer["browser"] = _web._snapshot(str(_tokens.get(id, "")))
	record.merge({"event": EVENT, "schema_version": 1, "reason": reason,
		"process_id": OS.get_process_id(), "monotonic_ms": now,
		"wall_time_unix_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"interval_ms": now - _last_report_ms, "max_poll_gap_ms": _max_poll_gap_ms,
		"transport": view}, true)
	_last_report_ms = now
	_max_poll_gap_ms = 0
	_write(record)


func _write(values: Dictionary) -> void:
	var record := _scope.duplicate()
	record.merge({"event": EVENT, "schema_version": 1, "process_id": OS.get_process_id(),
		"monotonic_ms": Time.get_ticks_msec(),
		"wall_time_unix_ms": int(Time.get_unix_time_from_system() * 1000.0)}, true)
	record.merge(values, true)
	SdkLog.event(SdkLog.Level.INFO, "transport", record)
	var sink: Object = _sink.get_ref() if _sink != null else null
	if is_instance_valid(sink) and sink.has_method("record_event"):
		sink.call_deferred("record_event", EVENT, record)
	else:
		var metrics := Metrics.instance()
		if metrics != null: metrics._submit_lifetime(EVENT, record)


func _stop() -> void:
	if _web != null: _web._stop()
	_web = null
	_tokens.clear()
	_enabled = false
	_sink = null
