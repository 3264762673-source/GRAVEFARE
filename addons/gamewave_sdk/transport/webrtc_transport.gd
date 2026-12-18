## WebRTC DataChannel implementation of [PlatformTransport] for native and browser peers. Negotiation (SDP/ICE) runs through an injected [WebRTCSignalingAdapter]; the transport owns peers, timeouts and per-peer lifecycle. Used on both client and server (dedicated server).
## Connect options: `role` (`client`/`server`), `signaling_adapter` (required [WebRTCSignalingAdapter]), `signaling_options` (Dictionary), `ice_servers`, `connect_timeout` and `peer_negotiation_timeout` (seconds, clamped to 1-60, default 15), `native_extension_class`, `peer_connection_options`, `udp_port_range`, `public_candidate_mapping`.
## Passive lifetime health records are disabled by default. The project setting
## [code]gamewave_sdk/connection_diagnostics=true[/code] enables their collection.
class_name WebRTCTransport
extends "./platform_transport.gd"

const SignalingAdapterScript := preload("./signaling/signaling_adapter.gd")
const ChannelDiagnostics := preload("./channel_diagnostics.gd")
const HealthObserver := preload("./webrtc_health.gd")
const ChannelPeer := preload("./webrtc_channel_peer.gd")
const ENTRY_PROBE_PATH := "res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd"

# Signaling is only needed to negotiate peers. Once the transport is connected,
# the data channels no longer depend on it, so a signaling problem must not tear
# down players who are already connected.
## Emitted when the service removed the signaling binding of a connected peer.
## Established connections are kept and signaling stays usable. Only emitted while
## at least one peer is connected; without one, the same event fails the transport.
## [param code] and [param error] describe the signaling failure.
signal signaling_error(code: StringName, error: Error)
## Emitted when the signaling adapter failed or closed, or this end's own binding was
## removed. An adapter failure may be terminal (an adapter can stop its socket
## before reporting it), so it is treated like a closed socket. Established
## peers keep playing; new peer announcements are ignored, and the transport
## fails with SIGNALING_LOST once the last connected peer leaves. Only emitted while
## at least one peer is connected; without one, the same event fails the transport.
## [param reason] describes the cause.
signal signaling_lost(reason: String)
const SERVER_PEER_ID := 1
const DEFAULT_CONNECT_TIMEOUT := 15.0
const DEFAULT_PEER_NEGOTIATION_TIMEOUT := 15.0
## A server attach may legitimately wait for the session to become connectable
## (see the signaling adapter's attach retry budget). The connect timeout is
## widened by that budget so the transport does not give up while the adapter is
## still retrying.
const MAX_SERVER_CONNECT_TIMEOUT := 120.0
const MAX_PENDING_CANDIDATES := 64
const MAX_SDP_BYTES := 1048576
const MAX_REMOTE_PEERS := 64
const MAX_PEER_ID := 2147483647

## Normalized ICE server list in use (see [method normalize_ice_servers]); set from the `ice_servers` option on connect.
var ice_servers: Array = []

var _signaling: SignalingAdapterScript
## Connected peers whose signaling binding the service removed while their data
## channel was kept (see _on_signaling_peer_removed). A later announcement for
## the same id is a rejoin under a new binding, not a duplicate event.
var _released_bindings: Dictionary = {}
## Signaling can no longer negotiate peers on this transport (socket closed, or
## this end's own binding removed) but the transport was kept for the players
## already connected. Once the last of them leaves, the transport fails so the
## owner can recycle it instead of idling in a state that admits nobody.
var _signaling_unavailable := false
var _signal_bindings: Dictionary = {}
var _generation := 0
var _connections: Dictionary = {}
var _remote_descriptions: Dictionary = {}
var _pending_candidates: Dictionary = {}
var _elapsed := 0.0
var _connect_timeout := DEFAULT_CONNECT_TIMEOUT
var _peer_negotiation_timeout := DEFAULT_PEER_NEGOTIATION_TIMEOUT
var _negotiating: Dictionary = {}
var _native_extension_class: StringName = &"WebRTCLibPeerConnection"
var _peer_connection_options: Dictionary = {}
var _public_candidate_ip := ""
var _public_candidate_port_map: Dictionary = {}
var _udp_port_range: Array[int] = []
var _entry_diagnostic: RefCounted
var _diagnostic_peer_states: Dictionary[int, Vector3i] = {}
var _health: RefCounted


func _connect_transport(options: Dictionary) -> Error:
	role = StringName(str(options.get("role", ROLE_CLIENT)).to_lower())
	if role not in [ROLE_CLIENT, ROLE_SERVER]:
		_set_connect_error(&"INVALID_ROLE", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	var adapter: Variant = options.get("signaling_adapter")
	var adapter_options: Variant = options.get("signaling_options", {})
	if not adapter is SignalingAdapterScript or not adapter_options is Dictionary:
		_set_connect_error(&"INVALID_SIGNALING_ADAPTER", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	var error: Error = adapter.acquire(self)
	if error != OK:
		_set_connect_error(&"SIGNALING_ADAPTER_IN_USE", error)
		return error
	_signaling = adapter
	var diagnostic_candidate: Variant = options.get("_entry_diagnostic")
	_entry_diagnostic = null
	if ResourceLoader.exists(ENTRY_PROBE_PATH):
		var probe_script: Script = load(ENTRY_PROBE_PATH)
		_entry_diagnostic = diagnostic_candidate if diagnostic_candidate is RefCounted and diagnostic_candidate.get_script() == probe_script else probe_script.new("server_rtc" if role == ROLE_SERVER else "client_rtc", adapter_options)
		_entry_diagnostic.bind({"transport_trace_id": "rtc_%d_%d_%d" % [OS.get_process_id(), get_instance_id(), _generation]})
	_signaling._entry_diagnostic = _entry_diagnostic
	_health = HealthObserver.new()
	_health._start(_entry_diagnostic, role, "rtc_%d_%d" % [get_instance_id(), _generation])
	_entry_mark("signaling_start")
	error = _signaling.validate_options(role, adapter_options)
	if error != OK:
		_set_connect_error(_adapter_error_code(&"INVALID_SIGNALING_CONFIG"), error)
		return error
	_native_extension_class = StringName(str(options.get("native_extension_class", "WebRTCLibPeerConnection")))
	var peer_connection_options: Variant = options.get("peer_connection_options", {})
	if not peer_connection_options is Dictionary:
		_set_connect_error(&"INVALID_PEER_CONNECTION_OPTIONS", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	_peer_connection_options = peer_connection_options.duplicate(true)
	var udp_port_range: Variant = options.get("udp_port_range", [])
	error = _configure_udp_port_range(udp_port_range)
	if error != OK:
		_set_connect_error(&"INVALID_UDP_PORT_RANGE", error)
		return error
	var public_candidate_mapping: Variant = options.get("public_candidate_mapping", {})
	if not public_candidate_mapping is Dictionary:
		_set_connect_error(&"INVALID_PUBLIC_CANDIDATE_MAPPING", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	error = _configure_public_candidate_mapping(public_candidate_mapping)
	if error != OK:
		_set_connect_error(&"INVALID_PUBLIC_CANDIDATE_MAPPING", error)
		return error
	ice_servers = normalize_ice_servers(options.get("ice_servers", []))
	if _single_port_turn_unsupported(ice_servers):
		_set_connect_error(&"WEBRTC_SINGLE_PORT_TURN_UNSUPPORTED", ERR_UNAVAILABLE)
		return ERR_UNAVAILABLE
	if not _runtime_available():
		_set_connect_error(&"WEBRTC_RUNTIME_UNAVAILABLE", ERR_UNAVAILABLE)
		return ERR_UNAVAILABLE
	_connect_timeout = clampf(float(options.get("connect_timeout", DEFAULT_CONNECT_TIMEOUT)), 1.0, 60.0)
	_peer_negotiation_timeout = clampf(float(options.get("peer_negotiation_timeout", DEFAULT_PEER_NEGOTIATION_TIMEOUT)), 1.0, 60.0)
	if role == ROLE_SERVER and _signaling != null and _signaling.has_method("attach_retry_budget"):
		var attach_budget: float = float(_signaling.call("attach_retry_budget"))
		if attach_budget > 0.0:
			_connect_timeout = clampf(
				maxf(_connect_timeout, attach_budget + _peer_negotiation_timeout),
				1.0, MAX_SERVER_CONNECT_TIMEOUT)
	_elapsed = 0.0
	_bind_signaling()
	var generation := _generation
	error = _signaling.start(role, adapter_options)
	# start() may synchronously report an error or emit session_ready.
	# A connected callback may also replace or cancel this connection entirely.
	if generation != _generation:
		return last_error if state == STATE_FAILED else ERR_SKIP
	if state == STATE_FAILED:
		return last_error
	if error != OK:
		_set_connect_error(_adapter_error_code(&"SIGNALING_START_FAILED"), error)
	return error


func _runtime_available() -> bool:
	return ensure_runtime(_native_extension_class)

func _entry_mark(stage: String, values: Dictionary = {}) -> void:
	if _entry_diagnostic != null: _entry_diagnostic.mark(stage, values)


static func _entry_mark_owned(probe: RefCounted, stage: String, values: Dictionary = {}) -> void:
	# Callback-driven teardown may replace the transport's current observer.
	if probe != null: probe.mark(stage, values)


func _adapter_error_code(fallback: StringName) -> StringName:
	if _signaling == null or _signaling.last_error_code.is_empty():
		return fallback
	return _signaling.last_error_code


func _bind_signaling() -> void:
	_signal_bindings = {
		&"session_ready": _on_session_ready.bind(_generation),
		&"peer_available": _on_peer_available.bind(_generation),
		&"peer_removed": _on_signaling_peer_removed.bind(_generation),
		&"description_received": _on_description_received.bind(_generation),
		&"candidate_received": _on_candidate_received.bind(_generation),
		&"failed": _on_signaling_failed.bind(_generation),
		&"closed": _on_signaling_closed.bind(_generation),
	}
	for signal_name in _signal_bindings:
		_signaling.connect(signal_name, _signal_bindings[signal_name])


func _accept_signal(generation: int) -> bool:
	return generation == _generation and _signaling != null and state in [STATE_CONNECTING, STATE_CONNECTED]


func _poll_transport(delta: float) -> void:
	if _signaling == null:
		return
	_elapsed += delta
	_signaling.poll(delta)
	if _health != null: _health._poll(_diagnostic_specific_snapshot)
	if _entry_diagnostic != null and _entry_diagnostic.active():
		for diagnostic_peer: int in _connections:
			var diagnostic_connection: WebRTCPeerConnection = _connections[diagnostic_peer]
			var diagnostic_state := Vector3i(diagnostic_connection.get_connection_state(), diagnostic_connection.get_gathering_state(), diagnostic_connection.get_signaling_state())
			if _diagnostic_peer_states.get(diagnostic_peer, Vector3i(-1, -1, -1)) != diagnostic_state:
				_diagnostic_peer_states[diagnostic_peer] = diagnostic_state
				_entry_mark("rtc_state", {"peer_id": diagnostic_peer, "connection_state": diagnostic_state.x, "gathering_state": diagnostic_state.y, "signaling_state": diagnostic_state.z})
	_expire_negotiations()
	if state == STATE_CONNECTING and _elapsed >= _connect_timeout:
		_fail_connection(&"WEBRTC_CONNECT_TIMEOUT", ERR_TIMEOUT)


## Server negotiation timeouts retire only the affected peer. A client timeout
## loses its sole server and fails the transport through _fail_peer().
func _expire_negotiations() -> void:
	if _negotiating.is_empty():
		return
	var expired: Array[int] = []
	for peer_id in _negotiating.keys():
		if _connected_peers.has(peer_id):
			_negotiating.erase(peer_id)
		elif _elapsed - float(_negotiating[peer_id]) >= _peer_negotiation_timeout:
			expired.append(peer_id)
	for peer_id in expired:
		_negotiating.erase(peer_id)
		_fail_peer(peer_id, &"PEER_NEGOTIATION_TIMEOUT", ERR_TIMEOUT)


func _exit_tree() -> void:
	disconnect_transport("tree_exit")


func _close_transport() -> void:
	if _health != null:
		_health._poll(_diagnostic_specific_snapshot, true, "transport_closed")
		_health._stop()
		_health = null
	if _entry_diagnostic != null: _entry_diagnostic.finish("transport_closed")
	_entry_diagnostic = null
	_diagnostic_peer_states.clear()
	_generation += 1
	if _signaling != null:
		var adapter := _signaling
		_signaling = null
		for signal_name in _signal_bindings:
			if adapter.is_connected(signal_name, _signal_bindings[signal_name]):
				adapter.disconnect(signal_name, _signal_bindings[signal_name])
		adapter.stop()
		adapter.release(self)
	_signal_bindings.clear()
	for connection in _connections.values():
		connection.close()
	_connections.clear()
	_remote_descriptions.clear()
	_pending_candidates.clear()
	_negotiating.clear()
	_released_bindings.clear()
	_signaling_unavailable = false
	ice_servers.clear()
	_peer_connection_options.clear()
	_public_candidate_ip = ""
	_public_candidate_port_map.clear()
	_udp_port_range.clear()
	_elapsed = 0.0


func _after_peer_disconnected(peer_id: int) -> void:
	_forget_connection(peer_id, false)
	if _signaling_unavailable and _connected_peers.is_empty():
		# Deferred so the peer_disconnected notification in progress completes
		# before the transport itself fails.
		_fail_after_signaling_loss.call_deferred(_generation)


func _fail_after_signaling_loss(generation: int) -> void:
	if generation != _generation or state != STATE_CONNECTED or not _signaling_unavailable or not _connected_peers.is_empty():
		return
	_fail_connection(&"SIGNALING_LOST", ERR_CONNECTION_ERROR)


func _on_session_ready(peer_id: int, assigned_ice: Array, generation: int) -> void:
	if not _accept_signal(generation):
		return
	if peer_id <= 0 or peer_id > MAX_PEER_ID or (role == ROLE_SERVER and peer_id != SERVER_PEER_ID) or (role == ROLE_CLIENT and peer_id == SERVER_PEER_ID):
		_fail_connection(&"INVALID_SIGNALING_PEER_ID", ERR_INVALID_DATA)
		return
	if _multiplayer_peer != null:
		if peer_id != local_peer_id:
			_fail_connection(&"SIGNALING_IDENTITY_CHANGED", ERR_INVALID_DATA)
		return
	var normalized_ice := normalize_ice_servers(assigned_ice)
	if not normalized_ice.is_empty():
		ice_servers = normalized_ice
	if _single_port_turn_unsupported(ice_servers):
		_fail_connection(&"WEBRTC_SINGLE_PORT_TURN_UNSUPPORTED", ERR_UNAVAILABLE)
		return
	local_peer_id = peer_id
	_entry_mark("rtc_attach_ready", {"peer_id": peer_id})
	var diagnostic := _entry_diagnostic
	var peer := WebRTCMultiplayerPeer.new()
	_entry_mark_owned(diagnostic, "multiplayer_create_called", {"peer_id": peer_id})
	var error := peer.create_server(channel_config()) if role == ROLE_SERVER else peer.create_client(peer_id, channel_config())
	_entry_mark_owned(diagnostic, "multiplayer_create_returned", {"peer_id": peer_id, "result": error})
	if error != OK:
		_fail_connection(&"WEBRTC_MULTIPLAYER_CREATE_FAILED", error)
		return
	_entry_mark_owned(diagnostic, "multiplayer_install_called", {"peer_id": peer_id})
	var install_error := _install_multiplayer_peer(peer)
	_entry_mark_owned(diagnostic, "multiplayer_install_returned", {"peer_id": peer_id, "result": install_error})
	if install_error == ERR_SKIP:
		# A peer_installed observer cancelled or replaced this installation.
		# Do not publish readiness for the superseded connection.
		return
	if install_error != OK:
		if last_error_code.is_empty():
			_set_connect_error(&"WEBRTC_INSTALL_FAILED", install_error)
		_fail_connection(last_error_code, install_error)
		return
	if role == ROLE_SERVER:
		_mark_connected(peer_id)


func _valid_remote_peer(peer_id: int) -> bool:
	return _multiplayer_peer != null and peer_id > 0 and peer_id <= MAX_PEER_ID and peer_id != local_peer_id and (role == ROLE_SERVER or peer_id == SERVER_PEER_ID)


func _on_peer_available(peer_id: int, initiate_offer: bool, generation: int) -> void:
	if not _accept_signal(generation):
		return
	# Signaling can no longer negotiate on this transport; a queued or stale
	# announcement must not start a negotiation that can never complete.
	if _signaling_unavailable:
		return
	# A server can renew its signaling binding without replacing the runtime or
	# data channel. MPS reannounces that binding to existing players. Only an
	# actual data-channel disconnect may retire their established server peer;
	# starting another offer here would drop gameplay and race the retained peer.
	if role == ROLE_CLIENT and peer_id == SERVER_PEER_ID and _connected_peers.has(peer_id):
		return
	# The peer rejoined under a new binding while its old connection was kept.
	# Replace the stale connection so the new negotiation can start right away
	# instead of waiting for the old data channel to time out.
	if _released_bindings.has(peer_id) and _connections.has(peer_id):
		_forget_connection(peer_id, true)
		# remove_peer may emit peer_disconnected synchronously; only supply a fallback.
		if _connected_peers.has(peer_id):
			_on_peer_disconnected(peer_id)
	_add_connection(peer_id, initiate_offer)


func _on_signaling_peer_removed(peer_id: int, generation: int) -> void:
	if not _accept_signal(generation):
		return
	# A removed signaling binding is not a closed data channel. When the lobby
	# service drains (restart, rollout) it removes every binding, including this
	# end's own; tearing down established connections on that would drop every
	# player at once.
	#
	# This end's own binding is gone: signaling cannot negotiate anymore. Keep the
	# players already connected, otherwise fail like a closed signaling socket.
	# A client is still connecting after session_ready until its data channel opens.
	if local_peer_id > 0 and peer_id == local_peer_id and state in [STATE_CONNECTING, STATE_CONNECTED]:
		if _keeps_established_peers():
			_signaling_unavailable = true
			signaling_lost.emit("binding_removed")
		else:
			_fail_connection(&"SIGNALING_BINDING_REMOVED", ERR_UNAVAILABLE)
		return
	# A connected peer's binding is gone. A peer that really leaves is detected by
	# its data channel closing, so only forget the signaling state here.
	if _keeps_established_peers() and _connected_peers.has(peer_id):
		_released_bindings[peer_id] = true
		_negotiating.erase(peer_id)
		_pending_candidates.erase(peer_id)
		_remote_descriptions.erase(peer_id)
		signaling_error.emit(&"SIGNALING_BINDING_REMOVED", ERR_UNAVAILABLE)
		return
	if not _valid_remote_peer(peer_id):
		_fail_peer(peer_id, &"INVALID_REMOTE_PEER", ERR_INVALID_DATA)
		return
	_forget_connection(peer_id, true)
	# remove_peer may emit peer_disconnected synchronously; only supply a fallback.
	if _connected_peers.has(peer_id):
		_on_peer_disconnected(peer_id)
	if _accept_signal(generation) and role == ROLE_CLIENT:
		_fail_connection(&"REMOTE_DISCONNECTED", ERR_CONNECTION_ERROR)


func _on_signaling_failed(code: StringName, error: Error, generation: int) -> void:
	if not _accept_signal(generation):
		return
	var resolved_code := code if not code.is_empty() else &"SIGNALING_FAILED"
	var resolved_error := error if error != OK else ERR_CONNECTION_ERROR
	if _keeps_established_peers():
		_signaling_unavailable = true
		signaling_lost.emit(String(resolved_code))
		return
	_fail_connection(resolved_code, resolved_error)


func _on_signaling_closed(reason: String, generation: int) -> void:
	if not _accept_signal(generation):
		return
	if _keeps_established_peers():
		_signaling_unavailable = true
		signaling_lost.emit(reason)
		return
	_fail_connection(&"SIGNALING_CLOSED", ERR_CONNECTION_ERROR)


## A dedicated server is "connected" as soon as signaling attaches, before any
## player joined. Only keep the transport through signaling trouble when there is
## an established peer to protect; otherwise the failure must still surface so
## the runtime can recycle a server that can no longer admit anyone.
func _keeps_established_peers() -> bool:
	return state == STATE_CONNECTED and not _connected_peers.is_empty()


func _configure_public_candidate_mapping(value: Dictionary) -> Error:
	_public_candidate_ip = ""
	_public_candidate_port_map.clear()
	if value.is_empty():
		return OK
	if role != ROLE_SERVER:
		return ERR_INVALID_PARAMETER
	var public_ip: Variant = value.get("public_ip", "")
	var port_map: Variant = value.get("port_map", {})
	if not public_ip is String or not str(public_ip).is_valid_ip_address() or not port_map is Dictionary or port_map.is_empty():
		return ERR_INVALID_PARAMETER
	var local_ports: Array[int] = []
	var port_map_result: Dictionary = {}
	for key in port_map:
		if not str(key).is_valid_int():
			return ERR_INVALID_PARAMETER
		var local_port := int(key)
		var public_port: Variant = port_map[key]
		if not (public_port is int or public_port is float) or float(public_port) != floorf(float(public_port)):
			return ERR_INVALID_PARAMETER
		if local_port < 1024 or local_port > 65535 or int(public_port) < 1 or int(public_port) > 65535:
			return ERR_INVALID_PARAMETER
		local_ports.append(local_port)
		port_map_result[str(local_port)] = int(public_port)
	if local_ports.is_empty():
		return ERR_INVALID_PARAMETER
	local_ports.sort()
	if local_ports[-1] - local_ports[0] + 1 != local_ports.size():
		return ERR_INVALID_PARAMETER
	var mapped_range: Array[int] = [local_ports[0], local_ports[-1]]
	if not _udp_port_range.is_empty() and _udp_port_range != mapped_range:
		return ERR_INVALID_PARAMETER
	_udp_port_range = mapped_range
	_public_candidate_ip = str(public_ip)
	_public_candidate_port_map = port_map_result
	return OK


func _configure_udp_port_range(value: Variant) -> Error:
	_udp_port_range.clear()
	if value == null or (value is Array and value.is_empty()):
		return OK
	if role != ROLE_SERVER or not value is Array or value.size() != 2 or not _is_integer(value[0]) or not _is_integer(value[1]):
		return ERR_INVALID_PARAMETER
	var first_port := int(value[0])
	var last_port := int(value[1])
	if first_port < 1024 or first_port > 65535 or last_port < 1024 or last_port > 65535 or first_port > last_port:
		return ERR_INVALID_PARAMETER
	_udp_port_range = [first_port, last_port]
	return OK


func _single_port_turn_unsupported(servers: Array) -> bool:
	# The bundled libjuice mux cannot gather TURN candidates. Never remove TURN
	# to make a single-port server start; reject before publishing its peer.
	return role == ROLE_SERVER and _udp_port_range.size() == 2 \
		and _udp_port_range[0] == _udp_port_range[1] and _has_turn_server(servers)


func _connection_configuration() -> Dictionary:
	var configuration := _peer_connection_options.duplicate(true)
	configuration["iceServers"] = ice_servers
	if role == ROLE_SERVER and not _udp_port_range.is_empty():
		var native_options: Variant = configuration.get("libdatachannel", {})
		if not native_options is Dictionary:
			native_options = {}
		var merged_native_options: Dictionary = native_options.duplicate(true)
		# TURN needs separate sockets; supported single-port servers use UDP mux.
		merged_native_options["enableIceUdpMux"] = not _has_turn_server(configuration["iceServers"])
		merged_native_options["portRangeBegin"] = _udp_port_range[0]
		merged_native_options["portRangeEnd"] = _udp_port_range[1]
		configuration["libdatachannel"] = merged_native_options
	return configuration


func _diagnostic_specific_snapshot() -> Dictionary:
	var peers: Array[Dictionary] = []
	var buffered_bytes := 0
	if _multiplayer_peer is WebRTCMultiplayerPeer:
		var rtc_peer := _multiplayer_peer as WebRTCMultiplayerPeer
		for peer_id: int in _connections.keys():
			if not rtc_peer.has_peer(peer_id):
				continue
			var view: Dictionary = rtc_peer.get_peer(peer_id)
			var connection: WebRTCPeerConnection = view.get("connection")
			var raw_channels: Variant = view.get("channels", [])
			var channels: Array = raw_channels.duplicate() if raw_channels is Array else []
			var current := _diagnostic_connection_current.bind(peer_id, connection, rtc_peer, channels, _generation)
			var connection_view := ChannelDiagnostics.collect(connection, channels, current, role == ROLE_SERVER and rtc_peer.get_unique_id() == 1)
			connection_view["peer_id"] = peer_id
			if connection_view.get("availability") == "available":
				for channel: Dictionary in connection_view.get("channels", []):
					buffered_bytes += maxi(0, int(channel.get("buffered_bytes", 0)))
			peers.append(connection_view)
	var option_keys: Array[String] = []
	for key: Variant in _peer_connection_options.keys():
		option_keys.append(str(key))
	option_keys.sort()
	return {
		"state": str(state), "role": str(role), "generation": _generation,
		"last_error_code": str(last_error_code), "last_error": last_error,
		"signaling_available": not _signaling_unavailable,
		"packet_counter_scope": "sdk_send_bytes_only_excludes_engine_rpc",
		"channel_counter_scope": "available_packets_is_queue_depth_not_received_total",
		"turn_configured": _has_turn_server(ice_servers),
		"configured_ice_policy": str(_peer_connection_options.get("iceTransportPolicy", "all")) if _peer_connection_options.get("iceTransportPolicy", "all") in ["all", "relay"] else "unsupported",
		"configured_channels": PlatformTransport.channel_diagnostics_config(),
		"peer_channels": peers,
		"buffered_bytes": buffered_bytes,
		"ice_server_count": ice_servers.size(),
		"peer_connection_option_keys": option_keys,
	}


func _diagnostic_connection_current(peer_id: int, connection: WebRTCPeerConnection, rtc: WebRTCMultiplayerPeer, channels: Array, generation: int) -> bool:
	if _generation != generation or _multiplayer_peer != rtc or _connections.get(peer_id) != connection or not rtc.has_peer(peer_id):
		return false
	var current: Dictionary = rtc.get_peer(peer_id)
	var current_channels: Variant = current.get("channels", [])
	return current.get("connection") == connection and current_channels is Array and ChannelDiagnostics.same_channels(channels, current_channels)


func _add_connection(peer_id: int, initiate_offer: bool) -> Error:
	if not _valid_remote_peer(peer_id):
		_fail_peer(peer_id, &"INVALID_REMOTE_PEER", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	if _connections.has(peer_id):
		return OK
	if _connections.size() >= MAX_REMOTE_PEERS:
		_fail_peer(peer_id, &"REMOTE_PEER_OVERFLOW", ERR_OUT_OF_MEMORY)
		return ERR_OUT_OF_MEMORY
	var diagnostic := _entry_diagnostic
	_entry_mark_owned(diagnostic, "peer_create_called", {"peer_id": peer_id})
	var implementation := WebRTCPeerConnection.new()
	if implementation == null:
		_fail_peer(peer_id, &"WEBRTC_CONNECTION_CREATE_FAILED", ERR_CANT_CREATE)
		return ERR_CANT_CREATE
	var connection: WebRTCPeerConnection = ChannelPeer.new(implementation, role == ROLE_CLIENT)
	_entry_mark_owned(diagnostic, "peer_initialize_called", {"peer_id": peer_id})
	# Godot Web initialize() replaces the JS peer constructed by new(). Capture
	# that configured peer, which owns the live DataChannels, inside this scope.
	if _health != null: _health._begin(peer_id, connection.get_instance_id())
	var error := connection.initialize(_connection_configuration())
	if _health != null: _health._end()
	_entry_mark_owned(diagnostic, "peer_initialize_returned", {"peer_id": peer_id, "result": error})
	if error != OK:
		connection.close()
		_fail_peer(peer_id, &"WEBRTC_INITIALIZE_FAILED", error)
		return error
	# Bind the incarnation so late callbacks cannot reach a same-ID replacement.
	connection.session_description_created.connect(_on_owned_session_description.bind(peer_id, weakref(connection), _generation))
	connection.ice_candidate_created.connect(_on_owned_ice_candidate.bind(peer_id, weakref(connection), _generation))
	_entry_mark_owned(diagnostic, "multiplayer_add_peer_called", {"peer_id": peer_id})
	error = (_multiplayer_peer as WebRTCMultiplayerPeer).add_peer(connection, peer_id)
	_entry_mark_owned(diagnostic, "multiplayer_add_peer_returned", {"peer_id": peer_id, "result": error})
	if error != OK:
		connection.close()
		_fail_peer(peer_id, &"WEBRTC_ADD_PEER_FAILED", error)
		return error
	_connections[peer_id] = connection
	_negotiating[peer_id] = _elapsed
	if initiate_offer:
		_entry_mark("offer_create_called", {"peer_id": peer_id})
		error = connection.create_offer()
		_entry_mark_owned(diagnostic, "offer_create_returned", {"peer_id": peer_id, "result": error})
		if error != OK:
			_fail_peer(peer_id, &"WEBRTC_OFFER_FAILED", error)
	return error


func _on_description_received(peer_id: int, description_type: String, sdp: String, generation: int) -> void:
	if not _accept_signal(generation):
		return
	if not _valid_remote_peer(peer_id) or not _connections.has(peer_id) or description_type not in ["offer", "answer"] or sdp.is_empty() or sdp.to_utf8_buffer().size() > MAX_SDP_BYTES:
		_fail_peer(peer_id, &"INVALID_SESSION_DESCRIPTION", ERR_INVALID_DATA)
		return
	var connection: WebRTCPeerConnection = _connections[peer_id]
	_entry_mark("remote_description_received", {"peer_id": peer_id, "sdp_type": description_type})
	var error := connection.set_remote_description(description_type, sdp)
	if error != OK:
		_fail_peer(peer_id, &"REMOTE_DESCRIPTION_FAILED", error)
		return
	_remote_descriptions[peer_id] = true
	_drain_candidates(peer_id)


func _on_candidate_received(peer_id: int, media: String, index: int, candidate: String, generation: int) -> void:
	if not _accept_signal(generation):
		return
	if not _valid_remote_peer(peer_id) or not _connections.has(peer_id) or media.length() > 128 or index < 0 or index > 128 or candidate.is_empty() or candidate.length() > 4096:
		_fail_peer(peer_id, &"INVALID_ICE_CANDIDATE", ERR_INVALID_DATA)
		return
	if not _remote_descriptions.has(peer_id):
		var pending: Array = _pending_candidates.get(peer_id, [])
		if pending.size() >= MAX_PENDING_CANDIDATES:
			_fail_peer(peer_id, &"ICE_CANDIDATE_OVERFLOW", ERR_OUT_OF_MEMORY)
			return
		pending.append({"media": media, "index": index, "candidate": candidate})
		_pending_candidates[peer_id] = pending
		return
	_apply_candidate(peer_id, media, index, candidate)


func _apply_candidate(peer_id: int, media: String, index: int, candidate: String) -> bool:
	var connection: WebRTCPeerConnection = _connections.get(peer_id)
	if connection == null:
		return false
	var error := connection.add_ice_candidate(media, index, candidate)
	if error != OK:
		_fail_peer(peer_id, &"ICE_CANDIDATE_FAILED", error)
		return false
	return true


func _drain_candidates(peer_id: int) -> void:
	var candidates: Array = _pending_candidates.get(peer_id, [])
	_pending_candidates.erase(peer_id)
	for candidate in candidates:
		if not _apply_candidate(peer_id, str(candidate.media), int(candidate.index), str(candidate.candidate)):
			return


## Servers retire one failed peer; clients fail after losing their sole server.
func _fail_peer(peer_id: int, code: StringName, error: Error) -> void:
	if role != ROLE_SERVER:
		_fail_connection(code, error)
		return
	_forget_connection(peer_id, true, str(code))
	# remove_peer may notify synchronously; supply only a missing notification.
	if _connected_peers.has(peer_id):
		_on_peer_disconnected(peer_id)
	if _closing or state in [STATE_FAILED, STATE_DISCONNECTED, STATE_IDLE]:
		return
	peer_failed.emit(peer_id, code, error)


func _forget_connection(peer_id: int, remove_from_multiplayer: bool, reason := "peer_removed") -> void:
	if _health != null: _health._forget(peer_id, _connections.get(peer_id), reason)
	_diagnostic_peer_states.erase(peer_id)
	_released_bindings.erase(peer_id)
	_negotiating.erase(peer_id)
	_pending_candidates.erase(peer_id)
	_remote_descriptions.erase(peer_id)
	var connection: WebRTCPeerConnection = _connections.get(peer_id)
	_connections.erase(peer_id)
	if remove_from_multiplayer and _multiplayer_peer is WebRTCMultiplayerPeer and (_multiplayer_peer as WebRTCMultiplayerPeer).has_peer(peer_id):
		(_multiplayer_peer as WebRTCMultiplayerPeer).remove_peer(peer_id)
	if connection != null:
		connection.close()


func _is_current_connection(peer_id: int, connection: WebRTCPeerConnection) -> bool:
	return connection != null and _connections.get(peer_id) == connection


func _on_owned_session_description(kind: String, sdp: String, peer_id: int, owner: WeakRef, generation: int) -> void:
	var connection: WebRTCPeerConnection = owner.get_ref()
	if connection != null: _on_session_description_created(kind, sdp, peer_id, connection, generation)


func _on_owned_ice_candidate(media: String, index: int, candidate: String, peer_id: int, owner: WeakRef, generation: int) -> void:
	var connection: WebRTCPeerConnection = owner.get_ref()
	if connection != null: _on_ice_candidate_created(media, index, candidate, peer_id, connection, generation)


## After signaling is detached, discard late SDP/ICE callbacks instead of
## treating them as send failures that tear down an established data channel.
func _signaling_detached(peer_id: int) -> bool:
	return _connected_peers.has(peer_id) and (_signaling_unavailable or _released_bindings.has(peer_id))


func _on_session_description_created(description_type: String, sdp: String, peer_id: int, connection: WebRTCPeerConnection, generation: int) -> void:
	if not _accept_signal(generation) or not _is_current_connection(peer_id, connection) or _signaling_detached(peer_id):
		return
	var diagnostic := _entry_diagnostic
	_entry_mark_owned(diagnostic, "local_description_set_called", {"peer_id": peer_id, "sdp_type": description_type})
	var error := connection.set_local_description(description_type, sdp)
	_entry_mark("local_description_created", {"peer_id": peer_id, "sdp_type": description_type, "result": error})
	if error != OK:
		_fail_peer(peer_id, &"LOCAL_DESCRIPTION_FAILED", error)
		return
	_entry_mark_owned(diagnostic, "description_send_called", {"peer_id": peer_id, "sdp_type": description_type})
	error = _signaling.send_description(peer_id, description_type, sdp)
	_entry_mark_owned(diagnostic, "description_send_returned", {"peer_id": peer_id, "sdp_type": description_type, "result": error})
	if error != OK:
		_fail_peer(peer_id, &"SIGNALING_SEND_FAILED", error)


func _on_ice_candidate_created(media: String, index: int, candidate: String, peer_id: int, connection: WebRTCPeerConnection, generation: int) -> void:
	if not _accept_signal(generation) or not _is_current_connection(peer_id, connection) or _signaling_detached(peer_id):
		return
	for candidate_variant in _candidate_variants(candidate):
		var error := _signaling.send_candidate(peer_id, media, index, candidate_variant)
		if error != OK:
			_fail_peer(peer_id, &"SIGNALING_SEND_FAILED", error)
			return


func _candidate_variants(candidate: String) -> Array[String]:
	var variants: Array[String] = []
	variants.append(candidate)
	var mapped := _map_host_candidate(candidate)
	if not mapped.is_empty() and mapped != candidate:
		variants.append(mapped)
	return variants


func _map_host_candidate(original: String) -> String:
	if role != ROLE_SERVER or _public_candidate_ip.is_empty():
		return ""
	var fields := original.split(" ", false)
	if fields.size() < 8 or fields[2].to_lower() != "udp" or fields[6] != "typ" or fields[7] != "host":
		return ""
	if not _public_candidate_port_map.has(fields[5]):
		return ""
	var local_ip := fields[4]
	var local_port := fields[5]
	fields[0] += "mapped"
	fields[4] = _public_candidate_ip
	fields[5] = str(_public_candidate_port_map[local_port])
	fields[7] = "srflx"
	fields.insert(8, "raddr")
	fields.insert(9, local_ip)
	fields.insert(10, "rport")
	fields.insert(11, local_port)
	return " ".join(fields)


static func _has_turn_server(value: Array) -> bool:
	for entry in value:
		if not entry is Dictionary:
			continue
		var urls_value: Variant = entry.get("urls", [])
		var urls: Array = [urls_value] if urls_value is String else urls_value
		if not urls is Array:
			continue
		for candidate in urls:
			var url := str(candidate).strip_edges().to_lower()
			if url.begins_with("turn:") or url.begins_with("turns:"):
				return true
	return false


## Selects the native WebRTC extension [param native_extension_class] as the default and returns true if a working [WebRTCPeerConnection] implementation is available. On web exports it only checks that the engine's [WebRTCPeerConnection] class exists.
static func ensure_runtime(native_extension_class: StringName = &"WebRTCLibPeerConnection") -> bool:
	if OS.has_feature("web"):
		return ClassDB.class_exists("WebRTCPeerConnection")
	if native_extension_class.is_empty() or not ClassDB.class_exists(native_extension_class):
		return false
	WebRTCPeerConnection.set_default_extension(native_extension_class)
	var probe := WebRTCPeerConnection.new()
	var available := probe != null and probe.get_class() != "WebRTCPeerConnection"
	if probe != null:
		probe.close()
	return available


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floor(value))


## Validates [param value] (an Array of STUN/TURN URL strings or Dictionaries with `urls`, `username`, `credential`) and returns a clean Array of `{"urls": [...]}` entries. Invalid URLs and entries are dropped, over-long credentials are omitted, and at most 16 servers are kept. A non-Array input yields an empty Array.
static func normalize_ice_servers(value: Variant) -> Array:
	var normalized: Array = []
	if not value is Array:
		return normalized
	for entry in value:
		if normalized.size() >= 16:
			break
		if entry is String:
			var url := str(entry).strip_edges()
			if _valid_ice_url(url):
				normalized.append({"urls": [url]})
		elif entry is Dictionary:
			var urls_value: Variant = entry.get("urls", [])
			var urls: Array = []
			if urls_value is String:
				urls = [urls_value]
			elif urls_value is Array:
				urls = urls_value
			else:
				continue
			var valid_urls: Array[String] = []
			for candidate in urls:
				var url := str(candidate).strip_edges()
				if _valid_ice_url(url):
					valid_urls.append(url)
			if valid_urls.is_empty():
				continue
			var server := {"urls": valid_urls}
			if entry.has("username") and str(entry.username).length() <= 512:
				server["username"] = str(entry.username)
			if entry.has("credential") and str(entry.credential).length() <= 512:
				server["credential"] = str(entry.credential)
			normalized.append(server)
	return normalized


static func _valid_ice_url(url: String) -> bool:
	if url.is_empty() or url.length() > 512 or url.contains(" ") or url.contains("\n") or url.contains("\r"):
		return false
	return url.begins_with("stun:") or url.begins_with("stuns:") or url.begins_with("turn:") or url.begins_with("turns:")
