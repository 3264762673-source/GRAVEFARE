extends Node

const DiagnosticCodes := preload("res://addons/gamewave_sdk/platform/contracts/connection/connection_diagnostic_codes.gd")
const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const AdmissionCredential := preload("res://addons/gamewave_sdk/platform/contracts/connection/admission_credential.gd")
const ConnectionCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd")
const WebSocketPeerTransport := preload("res://addons/gamewave_sdk/platform/transport/websocket/multiplayer_peer_transport.gd")
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
# MPS world_udp_resume tickets live for 12s; controlled native bridges can span
# multiple IPC exchanges during frame stalls, so 4s timed out before delivery.
const _UDP_RESUME_GRANT_TIMEOUT_SECONDS := 10.0

## Internal passive observations; lifecycle captures context and defers publication.
signal connection_diagnostic(properties: Dictionary)

signal connected(result: SdkDataResult)
signal failed(result: SdkDataResult)
## The engine already owns this peer, but the transport handshake need not have
## completed yet. MoveSync and other MultiplayerSpawner owners should initialize
## from this signal instead of waiting for `connected`.
signal peer_installed(peer: MultiplayerPeer)

var _transport: Node
var _runtime_client: RefCounted
var _credential: AdmissionCredential
var _display_name := ""
var _generation := 0
var _session_id := ""
var _installed_peer: MultiplayerPeer
var _entry_diagnostic: RefCounted
var _diagnostic_active := false
var _failure_reported := false
var _started_msec := 0
var _started_process_frame := 0
var _diagnostic_stage := "preparing"
var _diagnostic_transport := ""
var _attempt_id := ""
var _grant_id := ""
var _runtime_epoch := 0
## Internal ownership fact for this peer generation, retained through failure
## retirement so a late failure cannot replay an admission already dispatched.
var _admission_started := false
## Internal receipt retained by each waiter even after its Node owner retires.
class Departure extends RefCounted:
	signal completed
	var result: SdkDataResult
	func complete(value: SdkDataResult) -> void:
		if result != null: return
		result = value.copy()
		completed.emit()
	func wait() -> SdkDataResult:
		if result == null: await completed
		return result.copy()

var _departure: Departure

## Observe the actual peer still installed by this owner, without caching a
## second lifecycle state or treating admission as transport connectivity.
func current_transport_state() -> String:
	if not _diagnostic_active or _failure_reported or not is_inside_tree() or not is_instance_valid(_transport):
		return "disconnected"
	if _installed_peer == null: return "connecting"
	if get_tree().root.multiplayer.multiplayer_peer != _installed_peer: return "disconnected"
	match _installed_peer.get_connection_status():
		MultiplayerPeer.CONNECTION_CONNECTED: return "connected"
		MultiplayerPeer.CONNECTION_CONNECTING: return "connecting"
	return "disconnected"

func connect_grant(platform: Node, grant: SdkDataResult, options: Dictionary = {}) -> SdkDataResult:
	close("grant_replaced")
	_admission_started = false
	_diagnostic_active = true
	_failure_reported = false
	_started_msec = Time.get_ticks_msec()
	_started_process_frame = Engine.get_process_frames()
	_diagnostic_stage = "preparing"
	_diagnostic_transport = ""
	var grant_data: Dictionary = grant.data if grant != null and grant.data is Dictionary else {}
	_attempt_id = str(grant_data.get("connection_attempt_id", ""))
	_grant_id = str(grant_data.get("connection_grant_id", ""))
	_runtime_epoch = int(grant_data.get("runtime_epoch", 0))
	_diagnose("multiplayer_connect_started")
	if grant == null or not grant.data is Dictionary:
		return _fail(Result.failure("ADMISSION_CONTEXT_INVALID", "Connection grant is unavailable", 409))
	if not is_instance_valid(platform) or platform.net_session == null or platform.runtime_client == null:
		return _fail(Result.failure("MULTIPLAYER_UNAVAILABLE", "Platform multiplayer runtime is unavailable", 409))
	var generation := _generation
	_entry_diagnostic = EntryProbe.new("client_rtc_join", grant.data if grant != null else {}, platform.get("telemetry"))
	_entry_mark("signaling_setup_started")
	var prepared: SdkDataResult = _prepare_connection_options(platform, grant, options)
	_entry_mark("signaling_setup_returned")
	if not prepared.ok:
		return _fail(prepared)
	var connection_options: Dictionary = prepared.data.get("options", options)
	var selected: SdkDataResult = platform.net_session.multiplayer_peer_options(connection_options)
	if not selected.ok:
		return _fail(selected)
	var credential: SdkAdmissionResult = ConnectionCodec.admission_credential(grant, str(platform.auth.principal.get("user_id", "")), str(platform.auth.client_instance_id), platform.auth.player_identity)
	if not credential.ok:
		return _fail(credential)
	var kind := str(selected.data.get("transport_kind", ""))
	_diagnostic_transport = kind if kind in ["webrtc", "enet", "raw_websocket"] else "other"
	var script: Script = _script_for_kind(kind, connection_options)
	if script == null:
		return _fail(Result.failure("TRANSPORT_SCRIPT_REQUIRED", "No Godot multiplayer transport is configured for %s" % kind, 422))
	var script_kind: String = platform.net_session.transport_kind_for_script(script)
	if script_kind != "" and script_kind != kind:
		return _fail(Result.failure("TRANSPORT_SCRIPT_MISMATCH", "Configured multiplayer transport does not match the grant", 422))
	var node: Variant = script.new()
	if not node is Node or not node.has_method("connect_transport") or not node.has_method("disconnect_transport") or not node.has_signal("transport_connected") or not node.has_signal("connection_failed") or not node.has_signal("transport_disconnected"):
		if node is Node:
			node.free()
		return _fail(Result.failure("TRANSPORT_SCRIPT_INVALID", "Transport must implement the managed multiplayer contract", 422))
	var supports_peer_installed: bool = node.has_signal("peer_installed")
	if bool(connection_options.get("require_peer_installed", false)) and not supports_peer_installed:
		node.free()
		return _fail(Result.failure("PEER_INSTALLED_SIGNAL_REQUIRED",
			"This managed multiplayer consumer requires the transport peer_installed signal", 422))
	_transport = node
	_runtime_client = platform.runtime_client
	_credential = credential.data
	_display_name = str(options.get("display_name", ""))
	_session_id = str(grant.data.get("session_id", ""))
	_transport.transport_connected.connect(_on_connected.bind(generation, kind))
	_transport.connection_failed.connect(_on_failed.bind(generation))
	_transport.transport_disconnected.connect(_on_disconnected.bind(generation))
	if supports_peer_installed:
		_transport.peer_installed.connect(_on_peer_installed.bind(generation))
	add_child(_transport)
	var connect_options: Dictionary = selected.data.get("options", {}).duplicate(true)
	connect_options["attach_to_engine"] = true
	connect_options["engine_host"] = get_tree().root
	if kind == "enet" and _session_id.begins_with("world:") and grant.data.get("world_udp_resume_v1") == true and connect_options.has("_connection_ref"):
		connect_options["_renew_udp"] = _renew_udp.bind(platform, generation, str(grant.data.runtime_id),
			int(grant.data.lifecycle_generation), str(grant.data.get("protocol_version", "1")))
	_diagnostic_stage = "connecting"
	connect_options["_entry_diagnostic"] = _entry_diagnostic
	_entry_mark("transport_connect_called", {"transport_kind": kind})
	var error: Error = _transport.connect_transport(connect_options)
	if generation != _generation:
		return Result.failure("TRANSPORT_CONNECT_FAILED", "Godot multiplayer peer setup failed", 502)
	if error != OK:
		return _fail_and_close(Result.failure("TRANSPORT_CONNECT_FAILED", "Could not create Godot multiplayer peer: %s" % error_string(error), 502, {"engine_error": int(error)}))
	return Result.success({"status": "connecting", "session_id": _session_id, "transport_kind": kind})

# Obtain another one-use native reference without replacing NetSession or
# publishing another connected/admitted event to the game.
func _renew_udp(owner: MultiplayerPeer, sequence: int, platform: Node, generation: int, runtime: String, lifecycle: int, protocol: String) -> void:
	var cancelled := func() -> bool:
		return generation != _generation or _departure != null or owner != _installed_peer or not is_instance_valid(platform) or not is_instance_valid(_transport)
	if cancelled.call(): return
	var result: SdkDataResult = await platform.connection.create_connection_grant(_session_id, {
		"supported_transports": ["udp"], "supported_protocol_versions": [protocol],
		"map_routing": true, "expected_runtime_epoch": _runtime_epoch,
		"_world_udp_resume": {"attempt_id": _attempt_id, "generation": sequence},
		"idempotency_key": "udp-%s-%d" % [_attempt_id, sequence], "timeout_seconds": _UDP_RESUME_GRANT_TIMEOUT_SECONDS, "cancelled": cancelled})
	if cancelled.call(): return
	if not result.ok:
		# RUNTIME_NOT_READY, throttling and uncertain transport failures can
		# clear while the session is active. Explicit authority loss ends recovery.
		if result.status_code in [403, 404, 409] and result.error != null and result.error.code in [
			"CLIENT_REPLACED", "WORLD_VISIT_CLOSING", "WORLD_GENERATION_CHANGED",
			"WORLD_MEMBERSHIP_OWNER_CONFLICT", "RUNTIME_FENCED", "CONNECTION_INVALIDATED",
			"SCOPE_DENIED", "NOT_A_MEMBER", "NOT_FOUND", "TEST_ACCOUNT_EXPIRED", "REVIEW_ACCESS_DENIED"]:
			owner.call("_reject_renewal", sequence)
		return
	var data: Dictionary = result.data
	if data.get("game_session_id") != _session_id or data.get("connection_grant_id") != _grant_id or data.get("runtime_id") != runtime or data.get("runtime_epoch") != _runtime_epoch or data.get("ticket_state") != "issued": return
	if not data.get("client_endpoint") is Dictionary or data.client_endpoint.get("transport") != "udp" or ConnectionCodec.ticket_generation(data) != sequence: return
	data["lifecycle_generation"] = lifecycle
	data["ticket_generation"] = sequence
	var decoded: SdkAdmissionResult = ConnectionCodec.admission_credential(result, str(platform.auth.principal.get("user_id", "")), str(platform.auth.client_instance_id), platform.auth.player_identity)
	if not decoded.ok or decoded.data.connection_attempt_id == _attempt_id or not decoded.data.ticket_id.begins_with("resume_ticket_"): return
	_transport.call("_replace_udp", owner, sequence, decoded.data.connection_attempt_id, decoded.data.to_wire())


func _entry_mark(stage: String, values: Dictionary = {}) -> void:
	if _entry_diagnostic != null: _entry_diagnostic.mark(stage, values)

## Retire owned peer resources. A lifecycle guard prevents clearing admission
## material installed by synchronous replacement callbacks during diagnostics.
func close(reason: String = "game_exit", current: Callable = Callable()) -> void:
	_retire_peer(reason, current, Result.failure("CONNECTION_CANCELLED", "Transport departure was canceled", 409))

func _retire_peer(reason: String, current: Callable, outcome: SdkDataResult, diagnostic_metrics: Dictionary = {}, failure_notice: Dictionary = {}) -> void:
	var diagnostic := _entry_diagnostic
	_entry_diagnostic = null
	var notice: Dictionary = {}
	if _diagnostic_active:
		notice = _diagnostic_properties("multiplayer_closed", {"close_reason": reason if reason in ["game_exit", "grant_replaced", "connection_failed", "session_entry_closed", "tree_exit"] else "other"})
	_diagnostic_active = false
	_generation += 1
	var departure := _departure
	_departure = null
	var runtime := _runtime_client
	var node := _transport
	_runtime_client = null
	_transport = null
	_credential = null
	_display_name = ""
	_session_id = ""
	_installed_peer = null
	if current.is_valid() and not current.call(): runtime = null
	if runtime != null:
		runtime.clear_join_credential()
	if is_instance_valid(node):
		node.disconnect_transport(reason)
		node.queue_free()
	# Diagnostics can synchronously install a replacement. Publish only after
	# consuming this generation's resources and retain the original notices.
	if not failure_notice.is_empty(): connection_diagnostic.emit(failure_notice)
	if departure != null: departure.complete(outcome)
	if diagnostic != null: diagnostic.finish(reason, diagnostic_metrics)
	if not notice.is_empty(): connection_diagnostic.emit(notice)

## Normal departure retains the transport while it negotiates closure. The
## returned transport result does not confirm Runtime membership or World saves.
## Concurrent callers share a receipt; close() settles it after local cleanup.
func leave(current: Callable = Callable()) -> SdkDataResult:
	var departure := _departure
	if departure == null:
		departure = Departure.new()
		_departure = departure
		_leave_async(departure, current)
	return await departure.wait()

func _leave_async(departure: Departure, current: Callable) -> void:
	var generation := _generation
	var node := _transport
	var outcome := OK
	var owns_scope: bool = not current.is_valid() or current.call()
	if generation != _generation or node != _transport or departure != _departure: return
	if not owns_scope:
		_retire_peer("game_exit", current, Result.failure("CONNECTION_CANCELLED", "Departure ownership changed", 409))
		return
	if is_instance_valid(node) and node.has_method("disconnect_gracefully"):
		outcome = await node.disconnect_gracefully("session_leave")
	owns_scope = not current.is_valid() or current.call()
	if generation != _generation or node != _transport or departure != _departure: return
	var result := Result.success({"status": "left"})
	if outcome != OK:
		result = Result.failure("TRANSPORT_LEAVE_UNCONFIRMED",
			"Local transport closed; remote disconnect is unconfirmed", 409,
			{"local_left": true, "transport_disconnected": false, "engine_error": outcome})
	if not owns_scope:
		result = Result.failure("CONNECTION_CANCELLED", "Departure ownership changed", 409)
	_retire_peer("game_exit", current, result)

func _script_for_kind(kind: String, options: Dictionary) -> Script:
	var scripts: Variant = options.get("transport_scripts", {})
	if scripts is Dictionary and scripts.has(kind):
		return scripts[kind] if scripts[kind] is Script else null
	var single: Variant = options.get("transport_script", null)
	if single is Script:
		return single
	if kind == "raw_websocket":
		return WebSocketPeerTransport
	return null

func _on_connected(_peer_id: int, generation: int, kind: String) -> void:
	if _departure != null or generation != _generation or _runtime_client == null or _credential == null:
		return
	var peer := get_tree().root.multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		_fail_and_close(Result.failure("MULTIPLAYER_PEER_MISSING", "Transport did not install a Godot MultiplayerPeer", 502))
		return
	# Compatibility fallback for historical custom transports that only expose
	# transport_connected. Strict consumers request peer_installed and reject such
	# transports before connecting, so they can never take this late path.
	if _installed_peer == null:
		_publish_peer_installed(peer, generation)
		if generation != _generation:
			return
	_diagnostic_stage = "transport_connected"
	_diagnose("multiplayer_transport_connected")
	if _entry_diagnostic != null: _entry_diagnostic.mark("transport_connected", {"transport_kind": kind})
	_runtime_client.set_join_credential(_credential.to_wire())
	_diagnostic_stage = "admission_requested"
	_diagnose("multiplayer_admission_requested")
	if _entry_diagnostic != null: _entry_diagnostic.mark("join_send_called")
	_admission_started = true
	_runtime_client.request_admission(_display_name)
	if _entry_diagnostic != null: _entry_diagnostic.mark("join_send_returned")
	if _entry_diagnostic != null: _entry_diagnostic.finish("join_sent")
	_runtime_client.clear_join_credential()
	_credential = null
	connected.emit(Result.success({"status": "transport_connected", "session_id": _session_id, "transport_kind": kind}))

func _on_peer_installed(peer: MultiplayerPeer, generation: int) -> void:
	_publish_peer_installed(peer, generation)

func _publish_peer_installed(peer: MultiplayerPeer, generation: int) -> void:
	if _departure != null or generation != _generation or not is_instance_valid(_transport) or peer == null:
		return
	if get_tree().root.multiplayer.multiplayer_peer != peer or _installed_peer == peer:
		return
	_installed_peer = peer
	_diagnostic_stage = "peer_installed"
	_diagnose("multiplayer_peer_installed")
	peer_installed.emit(peer)

func _on_failed(code: StringName, error: Error, generation: int) -> void:
	if _departure == null and generation == _generation:
		_fail_and_close(Result.failure(str(code), "Godot multiplayer connection failed: %s" % error_string(error), 502, {"engine_error": int(error)}))

func _on_disconnected(_reason: String, generation: int) -> void:
	if _departure == null and generation == _generation:
		_fail_and_close(Result.failure("MULTIPLAYER_DISCONNECTED", "Game server disconnected", 502))

func _fail_and_close(result: SdkResult) -> SdkDataResult:
	var failure_notice := _take_failure_notice(result)
	_retire_peer("connection_failed", Callable(), Result.failure("CONNECTION_CANCELLED", "Transport departure was canceled", 409), EntryProbe.result_metrics(result, false), failure_notice)
	var failure := SdkDataResult.new({}, result.status_code, result.error)
	failed.emit(failure.copy())
	return failure

func _fail(result: SdkResult) -> SdkDataResult:
	var failure_notice := _take_failure_notice(result)
	var diagnostic := _entry_diagnostic
	_entry_diagnostic = null
	_diagnostic_active = false
	if not failure_notice.is_empty():
		connection_diagnostic.emit(failure_notice)
	if diagnostic != null: diagnostic.finish("failed", EntryProbe.result_metrics(result, false))
	var failure := SdkDataResult.new({}, result.status_code, result.error)
	failed.emit(failure.copy())
	return failure

func _take_failure_notice(result: SdkResult) -> Dictionary:
	if not _diagnostic_active or _failure_reported:
		return {}
	_failure_reported = true
	return _diagnostic_properties("multiplayer_failed", {
		"error_code": DiagnosticCodes.error_code(result.error.code if result.error != null else ""),
		"engine_error": int(result.error.details.get("engine_error", -1)) if result.error != null else -1,
		"status_code": result.status_code,
	})

func _diagnose(reason: String, details: Dictionary = {}) -> void:
	connection_diagnostic.emit(_diagnostic_properties(reason, details))

func _diagnostic_properties(reason: String, details: Dictionary = {}) -> Dictionary:
	var properties := {
		"reason": reason, "stage": _diagnostic_stage,
		"transport_kind": _diagnostic_transport, "peer_generation": _generation,
		"connection_attempt_id": _attempt_id, "connection_grant_id": _grant_id,
		"connection_runtime_epoch": _runtime_epoch,
		"elapsed_ms": maxi(0, Time.get_ticks_msec() - _started_msec),
		"elapsed_process_frames": Engine.get_process_frames() - _started_process_frame,
		"observed_monotonic_ms": Time.get_ticks_msec(),
		"observed_wall_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"peer_connection_status": _installed_peer.get_connection_status() if _installed_peer != null else -1,
	}
	properties.merge(details)
	return properties

func _prepare_connection_options(platform: Node, grant: SdkDataResult, options: Dictionary) -> SdkDataResult:
	var resolved := options.duplicate(true)
	if platform.net_session.resolve_transport_kind(resolved) != "webrtc":
		return Result.success({"options": resolved})
	resolved["require_signaling_adapter"] = true
	var configured: Variant = resolved.get("transport_options", {})
	var transport_options: Dictionary = configured.duplicate(true) if configured is Dictionary else {}
	var has_nested := transport_options.get("webrtc") is Dictionary
	var rtc_options: Dictionary = transport_options["webrtc"].duplicate(true) if has_nested else transport_options.duplicate(true)
	var adapter: Variant = rtc_options.get("signaling_adapter")
	var factory: Variant = rtc_options.get("signaling_adapter_factory")
	if not (adapter is Object) and not (factory is Callable):
		var adapter_script: Variant = resolved.get("signaling_adapter_script")
		if adapter_script is Script:
			rtc_options["signaling_adapter"] = adapter_script.new()
		else:
			return Result.failure("INVALID_SIGNALING_ADAPTER",
				"Managed WebRTC requires signaling_adapter_script or a signaling adapter factory", 422)
	var configured_signaling: Variant = rtc_options.get("signaling_options", {})
	var signaling_options: Dictionary = configured_signaling.duplicate(true) if configured_signaling is Dictionary else {}
	var capability := _embedded_signaling_capability(grant)
	var signaling_token := str(capability.get("signaling_token", "")).strip_edges()
	if signaling_token.is_empty():
		return Result.failure("SIGNALING_CAPABILITY_UNAVAILABLE",
			"The managed WebRTC grant does not contain a signaling capability", 409)
	for configured_token in [
		signaling_options.get("signaling_token", ""),
		rtc_options.get("signaling_token", ""),
	]:
		var candidate := str(configured_token).strip_edges()
		if not candidate.is_empty() and candidate != signaling_token:
			return Result.failure("SIGNALING_CAPABILITY_MISMATCH",
				"Managed WebRTC signaling_token must match the current connection grant", 409)
	signaling_options["signaling_token"] = signaling_token
	rtc_options.erase("signaling_token")
	if not signaling_options.has("signaling_version") and str(capability.get("signaling_version", "")) != "":
		signaling_options["signaling_version"] = str(capability.get("signaling_version", ""))
	var configured_provider: Variant = signaling_options.get("provider", null)
	if platform.online == null or not platform.online.has_method("prepare_lobby_rtc_options"):
		return Result.failure("LOBBY_SIGNALING_UNAVAILABLE", "Platform lobby signaling is unavailable", 409)
	var bound: SdkDataResult = platform.online.prepare_lobby_rtc_options(signaling_options)
	if not bound.ok:
		return bound
	var authoritative_options: Variant = bound.data.get("options", signaling_options)
	if not authoritative_options is Dictionary:
		return Result.failure("LOBBY_SIGNALING_UNAVAILABLE", "Platform lobby signaling options are invalid", 409)
	var authoritative_provider: Variant = authoritative_options.get("provider", null)
	if configured_provider != null and configured_provider != authoritative_provider:
		return Result.failure("SIGNALING_PROVIDER_MISMATCH",
			"Managed WebRTC provider must be the SDK-owned lobby provider", 409)
	signaling_options = authoritative_options
	rtc_options["signaling_options"] = signaling_options
	if not rtc_options.has("ice_servers") and capability.get("ice_servers") is Array:
		rtc_options["ice_servers"] = capability.get("ice_servers", []).duplicate(true)
	if has_nested:
		transport_options["webrtc"] = rtc_options
	else:
		transport_options = rtc_options
	resolved["transport_options"] = transport_options
	return Result.success({"options": resolved})

func _embedded_signaling_capability(grant: SdkDataResult) -> Dictionary:
	var data: Variant = grant.data
	return ConnectionCodec.signaling_capability(data) if data is Dictionary else {}

func _exit_tree() -> void:
	close("tree_exit")
