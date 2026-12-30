class_name RuntimeSignalingAdapter
extends "./websocket_signaling_adapter.gd"

## MultiplayerService /v1/ws RTC signaling dialect.
##
## This is the dedicated-server (and hosted-client) side of the platform's RTC
## signaling: the service owns authorization and routing, the adapter only
## translates the `rtc_*` envelope into the normalized WebRTCSignalingAdapter
## signals. A game server authenticates with its runtime-scoped `socket_ticket`;
## a player authenticates with its realtime token and a connection grant.
##
## Attach retry: the server has to attach before the control plane reaches its
## ready phase, because one of the listeners RuntimeReady waits for is the RTC
## listener this attach brings up. The control plane answers the first attach of
## a claimed-but-not-yet-ready session with `RUNTIME_NOT_READY`, and because
## attach is verified before the single-use capability is redeemed, retrying the
## same token is safe. The shared retry helper in the base class turns those
## rejections into a bounded backoff; the interval defaults to 5s so it stays
## under the service's attach rate limit (0.2/s, burst 2).

const _SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const SIGNALING_VERSION := "1"
const SERVER_PEER_ID := 1
const RECOVERY_WINDOW_MS := 30000
const RECOVERY_RETRY_MS := 5000
const _RECOVERY_REFRESH_BUDGET_SECONDS := 12.0

## Rejections that only mean "not yet": the session becomes connectable as soon
## as RuntimeReady lands, which is what the listener list this attach needs.
const TRANSIENT_ATTACH_REASONS := [&"RUNTIME_NOT_READY", &"RATE_LIMITED"]

## Normalized WebSocket endpoint (without credentials); set by [method start].
var signaling_url := ""
## Game session the adapter attaches to; set by [method start].
var game_session_id := ""
## Connection attempt id of a player attach; set by [method start].
var connection_attempt_id := ""
## Connection grant id of a player attach; set by [method start].
var connection_grant_id := ""

var _role: StringName = &""
var _attached := false
var _assigned := false
var _hello_received := false
var _local_peer_id := 0
var _local_binding_id := ""
var _stream_epoch := 1
var _command_seq := 0
# Opaque request IDs carry a socket-local route fingerprint, avoiding an
# unbounded table of trickled ICE requests or expiry races on late replies.
var _routed_cid_prefix := ""

var _realtime_token := ""
var _socket_ticket := ""
var _signaling_token := ""
var _peer_bindings: Dictionary = {}
var _peer_negotiations: Dictionary = {}
## The lifecycle owner opts in and supplies fresh runtime-scoped material.
## Recovery never resets the transport or reuses a redeemed socket ticket.
var _refresh_capability: Callable
var _recovery_options: Dictionary = {}
var _recovery_generation := 0
var _recovery_deadline_ms := 0
var _recovery_retry_ms := 0
var _refresh_pending := false
var _socket_ticket_fingerprint := ""


## Validates the options without network I/O. Requires an endpoint, a game session id, a `signaling_token` and a credential (`socket_ticket` for servers; `socket_ticket` or `realtime_token` for players, who also need an attempt and a grant id). Returns [constant ERR_INVALID_PARAMETER] with a code in [member last_error_code], or [constant ERR_UNAUTHORIZED] (`INSECURE_SIGNALING_URL`).
func validate_options(role: StringName, options: Dictionary) -> Error:
	last_error_code = &""
	if role not in [&"client", &"server"]:
		last_error_code = &"INVALID_ROLE"
		return ERR_INVALID_PARAMETER
	var endpoint := normalize_signaling_url(_endpoint_option(options))
	if endpoint.is_empty() or _session_option(options).is_empty() or _signaling_token_option(options).is_empty():
		last_error_code = &"INVALID_SIGNALING_CONFIG"
		return ERR_INVALID_PARAMETER
	var attempt := _attempt_option(options)
	var grant := _grant_option(options)
	# A player redeems a capability bound to its connection grant; a game server
	# redeems a runtime-scoped one and carries no grant, so the attempt/grant pair
	# is only required for players.
	if role != &"server" and (attempt.is_empty() or grant.is_empty()):
		last_error_code = &"INCOMPLETE_CONNECTION_GRANT"
		return ERR_INVALID_PARAMETER
	if _session_option(options).length() > 256 or attempt.length() > 256 or grant.length() > 256 \
			or _signaling_token_option(options).length() > 512:
		last_error_code = &"INVALID_SIGNALING_CONFIG"
		return ERR_INVALID_PARAMETER
	var socket_ticket := _socket_ticket_option(options)
	var realtime_token := _realtime_token_option(options)
	if socket_ticket.length() > 1024 or realtime_token.length() > 4096:
		last_error_code = &"INVALID_SIGNALING_CONFIG"
		return ERR_INVALID_PARAMETER
	if role == &"server" and socket_ticket.is_empty():
		last_error_code = &"SERVER_SOCKET_TICKET_REQUIRED"
		return ERR_INVALID_PARAMETER
	if socket_ticket.is_empty() and realtime_token.is_empty():
		last_error_code = &"REALTIME_SOCKET_CREDENTIAL_REQUIRED"
		return ERR_INVALID_PARAMETER
	if bool(options.get("require_secure_signaling", _is_secure_web_page())) and not endpoint.begins_with("wss://"):
		last_error_code = &"INSECURE_SIGNALING_URL"
		return ERR_UNAUTHORIZED
	return OK


## Validates [param options], opens the credentialed socket and attaches, retrying transient rejections within the budget of [method configure_attach_retry].
## A server may adopt the WebSocket that the platform startup already opened (when URL or credential match and it is unclaimed) instead of connecting again; otherwise it opens a new one.
func start(role: StringName, options: Dictionary) -> Error:
	stop()
	var error := validate_options(role, options)
	if error != OK:
		return error
	_role = role
	signaling_url = normalize_signaling_url(_endpoint_option(options))
	game_session_id = _session_option(options)
	connection_attempt_id = _attempt_option(options)
	connection_grant_id = _grant_option(options)
	_signaling_token = _signaling_token_option(options)
	_socket_ticket = _socket_ticket_option(options)
	_socket_ticket_fingerprint = _socket_ticket.sha256_text()
	_realtime_token = _realtime_token_option(options)
	var refresher: Variant = options.get("refresh_capability", Callable())
	if role == &"server" and refresher is Callable:
		_refresh_capability = refresher
	_recovery_options = options.duplicate()
	for key: String in ["refresh_capability", "socket_ticket", "signaling_token", "realtime_token", "access_token", "bearer_token", "token"]:
		_recovery_options.erase(key)
	configure_attach_retry(options, TRANSIENT_ATTACH_REASONS)
	var url := credentialed_socket_url(signaling_url, _socket_ticket, _realtime_token)
	if url.is_empty():
		last_error_code = &"INVALID_SIGNALING_URL"
		stop()
		return ERR_INVALID_PARAMETER
	error = _start_initial_websocket(url, options)
	if error != OK:
		return error
	return OK


## Closes the socket and clears credentials and state.
func stop() -> void:
	_recovery_generation += 1
	_recovery_deadline_ms = 0
	_refresh_pending = false
	_refresh_capability = Callable()
	_recovery_options.clear()
	_socket_ticket_fingerprint = ""
	_stop_websocket()
	_attached = false
	_assigned = false
	_hello_received = false
	_role = &""
	_local_peer_id = 0
	_local_binding_id = ""
	_stream_epoch = 1
	_realtime_token = ""
	_socket_ticket = ""
	_signaling_token = ""
	_peer_bindings.clear()
	_peer_negotiations.clear()
	signaling_url = ""
	game_session_id = ""
	connection_attempt_id = ""
	connection_grant_id = ""
	note_attach_accepted()


## Drives the socket, heartbeat, attach retries and recovery.
func poll(delta: float) -> void:
	if _startup_pending:
		_poll_initial_websocket(delta)
		return
	if _recovery_deadline_ms > 0:
		if _now_msec() >= _recovery_deadline_ms:
			_terminal_recovery(&"SIGNALING_RECOVERY_TIMEOUT", ERR_TIMEOUT)
			return
		if not _refresh_pending and not _is_websocket_active() and _now_msec() >= _recovery_retry_ms:
			_refresh_for_recovery(_recovery_generation)
	_poll_websocket(delta)
	_maybe_send_attach()


const StartupSocket := preload("res://addons/gamewave_sdk/platform/transport/websocket/startup_socket.gd")
var _startup_socket: RefCounted
var _startup_pending := false
var _startup_refreshing := false
var _startup_options: Dictionary = {}
var _startup_elapsed := 0.0
var _startup_timeout := 10.0
var _startup_generation := 0
var _startup_force_refresh := false


func _start_initial_websocket(url: String, options: Dictionary) -> Error:
	var owner := StartupSocket.current()
	var same_url: bool = owner != null and owner.matches(url)
	var same_credential: bool = owner != null and owner.matches_credential(_socket_ticket_fingerprint)
	# No match means a distinct ticket-bearing URL. A partial match may have
	# spent the current ticket and must reach the fresh-capability path below.
	if _role != &"server" or owner == null or (not same_url and not same_credential):
		if _role == &"server" and owner != null: owner.retire()
		return _start_websocket(url, options, PackedStringArray(), _role == &"client")
	if not owner.claim():
		last_error_code = &"SIGNALING_TICKET_REUSED"
		return ERR_ALREADY_IN_USE
	_startup_socket = owner
	# The URL includes the ticket. A partial match may already have redeemed
	# this credential, so only agreement in both dimensions permits adoption.
	_startup_force_refresh = not (same_url and same_credential)
	_startup_options = options.duplicate()
	_startup_pending = true
	_startup_elapsed = 0.0
	_startup_timeout = clampf(float(options.get("connect_timeout", DEFAULT_CONNECT_TIMEOUT)), 1.0, 60.0)
	_entry_mark("websocket_connect_called")
	_entry_mark("websocket_connect_returned", {"result": OK})
	return OK


func _poll_initial_websocket(delta: float) -> void:
	_startup_elapsed += delta
	if _startup_elapsed >= _startup_timeout:
		_fail_websocket(&"SIGNALING_CONNECT_TIMEOUT", ERR_TIMEOUT)
		return
	if _startup_refreshing or not _startup_socket.completed(): return
	var handoff: RefCounted = _startup_socket.take(_startup_options, not _startup_force_refresh)
	if handoff.error != OK:
		_startup_refreshing = true
		_refresh_initial_websocket(_startup_generation)
		return
	_websocket = handoff.peer
	_websocket_connect_timeout = _startup_timeout
	_websocket_packet_limit = clampi(int(_startup_options.get("max_signaling_packet_bytes", MAX_SIGNALING_PACKET_BYTES)), 1024, 1048576)
	_websocket_messages_per_poll = clampi(int(_startup_options.get("max_messages_per_poll", MAX_MESSAGES_PER_POLL)), 1, 4096)
	_websocket_state = WebSocketPeer.STATE_CONNECTING
	_websocket_active = true
	_websocket_elapsed = _startup_elapsed
	_startup_options.clear()
	_startup_pending = false
	# Preserve the ordinary OPEN -> hello -> attach path, including queued hello.
	_poll_websocket(0.0)


func _refresh_initial_websocket(generation: int) -> void:
	var refresher: Callable = _refresh_capability if _refresh_capability.is_valid() else _startup_socket.refresh_capability
	if not refresher.is_valid():
		_fail_websocket(&"SIGNALING_CONNECT_FAILED", ERR_UNAVAILABLE)
		return
	var reply: Variant = await refresher.call(minf(5.0, _startup_timeout - _startup_elapsed))
	if generation != _startup_generation or not _startup_pending: return
	if _startup_elapsed >= _startup_timeout:
		_fail_websocket(&"SIGNALING_CONNECT_TIMEOUT", ERR_TIMEOUT)
		return
	if not reply is Dictionary or reply.get("ok") != true or not reply.get("data") is Dictionary:
		var code := &"SIGNALING_CONNECT_FAILED"
		if reply is Dictionary and reply.get("error") is Dictionary and reply.error.get("code") is String:
			code = StringName(reply.error.code)
		_fail_websocket(code, ERR_CANT_CONNECT)
		return
	var material: Dictionary = reply.data
	if material.get("role") != "game_server" or material.get("socket_ticket_single_use") != true:
		_fail_websocket(&"INVALID_SIGNALING_CAPABILITY", ERR_UNAUTHORIZED)
		return
	for key in ["game_session_id", "runtime_id", "runtime_generation"]:
		if material.get(key) != _startup_options.get(key):
			_fail_websocket(&"SIGNALING_IDENTITY_CHANGED", ERR_UNAUTHORIZED)
			return
	if str(material.get("socket_ticket", "")).sha256_text() == _socket_ticket_fingerprint:
		_fail_websocket(&"SIGNALING_TICKET_REUSED", ERR_UNAUTHORIZED)
		return
	var options := _startup_options.duplicate()
	options.merge(material, true)
	if validate_options(&"server", options) != OK:
		_fail_websocket(last_error_code, ERR_INVALID_DATA)
		return
	_socket_ticket = _socket_ticket_option(options)
	_socket_ticket_fingerprint = _socket_ticket.sha256_text()
	_signaling_token = _signaling_token_option(options)
	connection_attempt_id = _attempt_option(options)
	connection_grant_id = _grant_option(options)
	var elapsed := _startup_elapsed
	_startup_pending = false
	_startup_refreshing = false
	_startup_force_refresh = false
	_startup_options.clear()
	var error := _start_websocket(credentialed_socket_url(signaling_url, _socket_ticket, ""), options)
	if error != OK:
		_fail_websocket(&"SIGNALING_CONNECT_FAILED", error)
		return
	_websocket_elapsed = elapsed


func _stop_websocket() -> void:
	_routed_cid_prefix = ""
	_startup_generation += 1
	_startup_pending = false
	_startup_refreshing = false
	_startup_force_refresh = false
	_startup_options.clear()
	if _startup_socket != null:
		_startup_socket.retire()
	_startup_socket = null
	super._stop_websocket()


func _on_websocket_opened() -> Error:
	# The service opens every socket with a hello envelope; attach waits for it.
	return OK


func _on_websocket_message(message: Dictionary) -> Error:
	return process_message(message)


func _on_websocket_closed(close_code: int) -> bool:
	if close_code in [-1, 1000, 1001, 1006, 1012, 1013] and _begin_recovery():
		return true
	if _recovery_deadline_ms > 0:
		_terminal_recovery(&"SIGNALING_REJECTED", ERR_UNAUTHORIZED)
		return true
	return false


func _now_msec() -> int:
	return Time.get_ticks_msec()


func _begin_recovery() -> bool:
	if _role != &"server" or not _refresh_capability.is_valid() or (not _assigned and _recovery_deadline_ms == 0):
		return false
	if _recovery_deadline_ms == 0:
		_recovery_deadline_ms = _now_msec() + RECOVERY_WINDOW_MS
		_recovery_retry_ms = _now_msec()
	else:
		_recovery_retry_ms = _now_msec() + RECOVERY_RETRY_MS
	_stop_websocket()
	_attached = false
	_assigned = false
	_hello_received = false
	_socket_ticket = ""
	_signaling_token = ""
	_peer_bindings.clear()
	_peer_negotiations.clear()
	return true


func _fail_websocket(code: StringName, error: Error) -> Error:
	if code in [&"SIGNALING_CONNECT_FAILED", &"SIGNALING_CONNECT_TIMEOUT", &"SIGNALING_SEND_FAILED", &"NODE_DRAINING", &"RATE_LIMITED", &"RUNTIME_NOT_READY"] and _begin_recovery():
		return error
	if _recovery_deadline_ms > 0:
		_terminal_recovery(code, error)
		return error
	return super._fail_websocket(code, error)


func _disable_recovery() -> void:
	_refresh_capability = Callable()
	if _recovery_deadline_ms > 0 and not _refresh_pending:
		_terminal_recovery(&"SIGNALING_CLOSED", ERR_CONNECTION_ERROR)


func _terminal_recovery(code: StringName, error: Error) -> void:
	_recovery_deadline_ms = 0
	_refresh_pending = false
	_refresh_capability = Callable()
	super._fail_websocket(code, error)


func _refresh_for_recovery(generation: int) -> void:
	if not _refresh_capability.is_valid():
		_terminal_recovery(&"SIGNALING_CLOSED", ERR_CONNECTION_ERROR)
		return
	_refresh_pending = true
	var remaining := minf(_RECOVERY_REFRESH_BUDGET_SECONDS, float(_recovery_deadline_ms - _now_msec()) / 1000.0)
	if remaining <= 0.0:
		_refresh_pending = false
		_terminal_recovery(&"SIGNALING_RECOVERY_TIMEOUT", ERR_TIMEOUT)
		return
	var reply: Variant = await _refresh_capability.call(remaining)
	if generation != _recovery_generation or _recovery_deadline_ms == 0:
		return
	_refresh_pending = false
	if not _refresh_capability.is_valid():
		_terminal_recovery(&"SIGNALING_CLOSED", ERR_CONNECTION_ERROR)
		return
	if _now_msec() >= _recovery_deadline_ms:
		_terminal_recovery(&"SIGNALING_RECOVERY_TIMEOUT", ERR_TIMEOUT)
		return
	if not reply is Dictionary or not reply.get("ok") is bool:
		_terminal_recovery(&"INVALID_SIGNALING_CAPABILITY", ERR_INVALID_DATA)
		return
	if not reply.ok:
		var issue: Variant = reply.get("error", {})
		if not issue is Dictionary:
			_terminal_recovery(&"INVALID_SIGNALING_CAPABILITY", ERR_INVALID_DATA)
			return
		var code := StringName(str(issue.get("code", "SIGNALING_RENEWAL_FAILED")))
		# SdkDataResult historically defaults local failures to status_code=400;
		# only error.http_status proves an observed HTTP rejection.
		var status := int(issue.get("http_status", 0))
		var reason := str(issue.get("reason", ""))
		if (status in [429, 500, 502, 503, 504] or (status == 0 and code in [&"SERVER_SIGNALING_UNAVAILABLE", &"SERVER_SIGNALING_REQUEST_FAILED"])) and reason not in ["FENCED", "RUNTIME_FENCED"]:
			_recovery_retry_ms = _now_msec() + RECOVERY_RETRY_MS
			return
		_terminal_recovery(code, ERR_UNAUTHORIZED)
		return
	var material: Variant = reply.get("data")
	if not material is Dictionary or material.get("game_session_id") != game_session_id or material.get("socket_ticket_single_use") != true:
		_terminal_recovery(&"INVALID_SIGNALING_CAPABILITY", ERR_INVALID_DATA)
		return
	for key: String in ["runtime_id", "runtime_generation"]:
		if material.get(key) != _recovery_options.get(key):
			_terminal_recovery(&"SIGNALING_IDENTITY_CHANGED", ERR_UNAUTHORIZED)
			return
	var options := _recovery_options.duplicate()
	options.merge(material, true)
	if validate_options(&"server", options) != OK:
		_terminal_recovery(last_error_code, ERR_INVALID_DATA)
		return
	if _socket_ticket_option(options).sha256_text() == _socket_ticket_fingerprint:
		_terminal_recovery(&"SIGNALING_TICKET_REUSED", ERR_UNAUTHORIZED)
		return
	_socket_ticket = _socket_ticket_option(options)
	_socket_ticket_fingerprint = _socket_ticket.sha256_text()
	_signaling_token = _signaling_token_option(options)
	var error := _start_websocket(credentialed_socket_url(signaling_url, _socket_ticket, ""), options)
	if error != OK:
		_recovery_retry_ms = _now_msec() + RECOVERY_RETRY_MS


## Sends an SDP description to [param peer_id] through the service.
func send_description(peer_id: int, description_type: String, sdp: String) -> Error:
	if not _assigned:
		return ERR_UNCONFIGURED
	if not _valid_remote_peer(peer_id) or description_type not in ["offer", "answer"] \
			or sdp.is_empty() or sdp.to_utf8_buffer().size() > MAX_SIGNALING_PACKET_BYTES:
		return ERR_INVALID_PARAMETER
	return _send_routed("rtc_description", peer_id, {"description_type": description_type, "sdp": sdp})


## Sends an ICE candidate to [param peer_id] through the service.
func send_candidate(peer_id: int, media: String, index: int, candidate: String) -> Error:
	# Trickle from an old negotiation is not replayable under a new binding.
	if _recovery_deadline_ms > 0:
		return OK
	if not _assigned:
		return ERR_UNCONFIGURED
	if not _valid_remote_peer(peer_id) or media.length() > 128 or index < 0 or index > 128 \
			or candidate.is_empty() or candidate.length() > 4096:
		return ERR_INVALID_PARAMETER
	return _send_routed("rtc_candidate", peer_id, {"media": media, "index": index, "candidate": candidate})


## Decode one /v1/ws JSON envelope. Kept public for protocol contract tests.
## Processes one decoded `rtc_*` message from the service; also usable by tests to inject messages.
func process_message(message: Dictionary) -> Error:
	if not _is_websocket_active():
		return ERR_UNCONFIGURED
	if message.has("stream_epoch"):
		var epoch := read_int(message.get("stream_epoch"))
		if epoch > 0:
			_stream_epoch = epoch
	if message.has("hello"):
		_entry_mark("websocket_hello")
		_hello_received = true
		return OK
	if message.has("error"):
		return _handle_error(message.get("error"), str(message.get("cid", "")))
	if message.has("rtc_ready"):
		return _handle_ready(message.get("rtc_ready"))
	if message.has("rtc_peer_available"):
		return _handle_peer_available(message.get("rtc_peer_available"))
	if message.has("rtc_description"):
		return _handle_description(message.get("rtc_description"))
	if message.has("rtc_candidate"):
		return _handle_candidate(message.get("rtc_candidate"))
	if message.has("rtc_peer_removed"):
		return _handle_peer_removed(message.get("rtc_peer_removed"))
	# The socket is dedicated to RTC, but /v1/ws can still emit generic events.
	return OK


func _maybe_send_attach() -> void:
	if _attached or not _hello_received or not _is_websocket_open():
		return
	if not attach_retry_window_open():
		return
	var error := _send_attach()
	if error != OK:
		_fail_websocket(&"SIGNALING_SEND_FAILED", error)


func _send_attach() -> Error:
	_entry_mark("rtc_attach_sent")
	_attached = true
	return _send_envelope("rtc_attach", {
		"game_session_id": game_session_id,
		"connection_attempt_id": connection_attempt_id,
		"connection_grant_id": connection_grant_id,
		"signaling_token": _signaling_token,
		"signaling_version": SIGNALING_VERSION,
	}, "attach")


func _send_routed(op: String, peer_id: int, payload: Dictionary) -> Error:
	if not _peer_bindings.has(peer_id) or not _peer_negotiations.has(peer_id):
		return ERR_UNCONFIGURED
	var body := {
		"negotiation_id": str(_peer_negotiations[peer_id]),
		"target_peer_id": peer_id,
		"target_binding_id": str(_peer_bindings[peer_id]),
	}
	for key in payload:
		body[key] = payload[key]
	if _routed_cid_prefix.is_empty():
		_routed_cid_prefix = _next_id("peer").sha256_text().left(32) + ":"
	_command_seq += 1
	var cid := _routed_cid_prefix + "%d:%s:%d" % [peer_id, _route_fingerprint(peer_id), _command_seq]
	return _send_envelope(op, body, op, cid)


func _handle_ready(value: Variant) -> Error:
	if _assigned or not value is Dictionary:
		return _fail_websocket(&"INVALID_SIGNALING_READY", ERR_INVALID_DATA)
	var peer_id := read_peer_id(value.get("local_peer_id"))
	var binding_id := str(value.get("rtc_binding_id", "")).strip_edges()
	var service_role := str(value.get("role", "")).strip_edges()
	var ice_servers: Variant = value.get("ice_servers", [])
	if peer_id <= 0 or binding_id.is_empty() or not ice_servers is Array:
		return _fail_websocket(&"INVALID_SIGNALING_READY", ERR_INVALID_DATA)
	if (_role == &"server" and (peer_id != SERVER_PEER_ID or service_role != "game_server")) \
			or (_role == &"client" and (peer_id == SERVER_PEER_ID or service_role != "player")):
		return _fail_websocket(&"INVALID_SIGNALING_PEER_ID", ERR_INVALID_DATA)
	_local_peer_id = peer_id
	_local_binding_id = binding_id
	_assigned = true
	_recovery_deadline_ms = 0
	note_attach_accepted()
	session_ready.emit(peer_id, ice_servers)
	return OK


func _handle_peer_available(value: Variant) -> Error:
	if not _assigned or not value is Dictionary:
		return _fail_websocket(&"SIGNALING_SESSION_NOT_READY", ERR_INVALID_DATA)
	var peer_id := read_peer_id(value.get("peer_id"))
	var binding_id := str(value.get("peer_binding_id", "")).strip_edges()
	var negotiation_id := str(value.get("negotiation_id", "")).strip_edges()
	if not _valid_remote_peer(peer_id) or binding_id.is_empty() or negotiation_id.is_empty():
		return _fail_websocket(&"INVALID_REMOTE_PEER", ERR_INVALID_DATA)
	_peer_bindings[peer_id] = binding_id
	_peer_negotiations[peer_id] = negotiation_id
	var initiate_offer: Variant = value.get("initiate_offer", false)
	peer_available.emit(peer_id, initiate_offer is bool and initiate_offer)
	return OK


func _handle_description(value: Variant) -> Error:
	if not _assigned or not value is Dictionary:
		return _fail_websocket(&"SIGNALING_SESSION_NOT_READY", ERR_INVALID_DATA)
	var peer_id := read_peer_id(value.get("from_peer_id"))
	if not _accept_routed_peer(peer_id, value):
		return _fail_websocket(&"INVALID_REMOTE_PEER", ERR_INVALID_DATA)
	var description_type := str(value.get("description_type", ""))
	var sdp := str(value.get("sdp", ""))
	if description_type not in ["offer", "answer"] or sdp.is_empty() \
			or sdp.to_utf8_buffer().size() > MAX_SIGNALING_PACKET_BYTES:
		return _fail_websocket(&"INVALID_SESSION_DESCRIPTION", ERR_INVALID_DATA)
	description_received.emit(peer_id, description_type, sdp)
	return OK


func _handle_candidate(value: Variant) -> Error:
	if not _assigned or not value is Dictionary:
		return _fail_websocket(&"SIGNALING_SESSION_NOT_READY", ERR_INVALID_DATA)
	var peer_id := read_peer_id(value.get("from_peer_id"))
	if not _accept_routed_peer(peer_id, value):
		return _fail_websocket(&"INVALID_REMOTE_PEER", ERR_INVALID_DATA)
	var media := str(value.get("media", ""))
	var index := read_int(value.get("index"))
	var candidate := str(value.get("candidate", ""))
	if media.length() > 128 or index < 0 or index > 128 or candidate.is_empty() or candidate.length() > 4096:
		return _fail_websocket(&"INVALID_ICE_CANDIDATE", ERR_INVALID_DATA)
	candidate_received.emit(peer_id, media, index, candidate)
	return OK


func _handle_peer_removed(value: Variant) -> Error:
	if not value is Dictionary:
		return _fail_websocket(&"INVALID_SIGNALING_MESSAGE", ERR_INVALID_DATA)
	var peer_id := read_peer_id(value.get("peer_id"))
	if peer_id == _local_peer_id and str(value.get("reason", "")) == "node_draining" and _begin_recovery():
		return OK
	if not _valid_remote_peer(peer_id):
		return _fail_websocket(&"INVALID_REMOTE_PEER", ERR_INVALID_DATA)
	_peer_bindings.erase(peer_id)
	_peer_negotiations.erase(peer_id)
	peer_removed.emit(peer_id)
	return OK


func _handle_error(value: Variant, cid: String = "") -> Error:
	var reason := &"SIGNALING_REJECTED"
	var scope := &""
	if value is Dictionary:
		var context: Variant = value.get("context", {})
		if context is Dictionary and context.has("rtc_error_scope"):
			var raw_scope: Variant = context["rtc_error_scope"]
			scope = StringName(raw_scope) if raw_scope is String and raw_scope in ["self", "target"] else &"invalid"
		if context is Dictionary and str(context.get("reason", "")).strip_edges() != "":
			reason = StringName(str(context.get("reason")))
		elif str(value.get("message", "")).strip_edges() != "":
			reason = StringName(str(value.get("message")))
	if _handle_peer_command_error(cid, reason, scope):
		return OK
	if not _assigned and _attached and can_defer_attach(reason):
		# Pre-attach state error: the control plane has not reached its ready phase
		# yet. Re-arm attach instead of failing the transport.
		_attached = false
		defer_attach(reason)
		return OK
	return _fail_websocket(reason, ERR_CONNECTION_ERROR)


func _route_fingerprint(peer_id: int) -> String:
	return JSON.stringify([_local_binding_id, _peer_bindings.get(peer_id, ""), _peer_negotiations.get(peer_id, "")]).sha256_text()


func _handle_peer_command_error(cid: String, reason: StringName, scope: StringName = &"") -> bool:
	# cid proves the request incarnation; scope is MPS evidence of the failed
	# endpoint. Old MPS replies have no scope and retain the two safe reasons.
	# Explicit self/unknown evidence must never be swallowed as a peer removal.
	if _role != &"server" or not _assigned or scope not in [&"", &"target"]:
		return false
	var peer_failure := reason in [&"NEGOTIATION_STALE", &"NOT_SESSION_MEMBER"]
	if scope == &"target":
		peer_failure = peer_failure or reason in [&"RTC_BINDING_STALE", &"GRANT_INVALID", &"RTC_ROUTE_UNAVAILABLE"]
	if not peer_failure:
		return false
	if _routed_cid_prefix.is_empty() or not cid.begins_with(_routed_cid_prefix) or cid.length() > 128:
		return false
	var parts := cid.trim_prefix(_routed_cid_prefix).split(":")
	if parts.size() != 3 or not parts[0].is_valid_int() or parts[1].length() != 64 or not parts[2].is_valid_int():
		return false
	var peer_id := int(parts[0])
	if int(parts[2]) <= 0 or int(parts[2]) > _command_seq or not _valid_remote_peer(peer_id):
		return false
	# A duplicate or late rejection must not remove a replacement incarnation.
	if not _peer_bindings.has(peer_id) or parts[1] != _route_fingerprint(peer_id):
		return true
	_SdkLog.warn("transport", "RTC negotiation to peer %d refused: %s; removing only its signaling route" % [peer_id, reason])
	_peer_bindings.erase(peer_id)
	_peer_negotiations.erase(peer_id)
	peer_removed.emit(peer_id)
	return true


func _accept_routed_peer(peer_id: int, value: Dictionary) -> bool:
	if not _valid_remote_peer(peer_id):
		return false
	var binding_id := str(value.get("from_binding_id", "")).strip_edges()
	var negotiation_id := str(value.get("negotiation_id", "")).strip_edges()
	if binding_id.is_empty() or negotiation_id.is_empty():
		return false
	if _peer_bindings.has(peer_id) and str(_peer_bindings[peer_id]) != binding_id:
		return false
	if _peer_negotiations.has(peer_id) and str(_peer_negotiations[peer_id]) != negotiation_id:
		return false
	_peer_bindings[peer_id] = binding_id
	_peer_negotiations[peer_id] = negotiation_id
	return true


func _valid_remote_peer(peer_id: int) -> bool:
	if peer_id <= 0 or peer_id > 2147483647 or peer_id == _local_peer_id:
		return false
	return _role == &"server" or peer_id == SERVER_PEER_ID


func _send_envelope(op: String, payload: Dictionary, command_prefix: String = "rtc", cid: String = "") -> Error:
	var envelope := {
		"cid": _next_id("cid") if cid.is_empty() else cid,
		"command_id": _next_id(command_prefix),
		"stream_epoch": _stream_epoch,
	}
	envelope[op] = payload
	return _send_websocket_json(envelope)


func _next_id(prefix: String) -> String:
	_command_seq += 1
	return "godot-%s-%d-%d-%d" % [prefix, get_instance_id(), _command_seq, Time.get_ticks_usec()]


## Appends the credential to [param endpoint] as a query (`ticket` if [param socket_ticket] is set, else `token`) with `format=json`. Returns an empty string if both credentials are empty.
static func credentialed_socket_url(endpoint: String, socket_ticket: String, realtime_token: String) -> String:
	var query := {"format": "json"}
	if not socket_ticket.is_empty():
		query["ticket"] = socket_ticket
	elif not realtime_token.is_empty():
		query["token"] = realtime_token
	else:
		return ""
	return _append_query(endpoint, query)


static func _append_query(endpoint: String, query: Dictionary) -> String:
	var separator := "?" if not endpoint.contains("?") else "&"
	var parts: Array[String] = []
	for key in query.keys():
		var value := str(query[key])
		if value.is_empty():
			continue
		parts.append("%s=%s" % [str(key).uri_encode(), value.uri_encode()])
	if parts.is_empty():
		return endpoint
	return endpoint + separator + "&".join(parts)


## Reads [param value] as a peer id in 1..2147483647; returns 0 if it is not.
static func read_peer_id(value: Variant) -> int:
	var peer_id := read_int(value)
	if peer_id < 1 or peer_id > 2147483647:
		return 0
	return peer_id


## Reads [param value] as an integer (int, whole float or integer string); returns -1 if it is none of these.
static func read_int(value: Variant) -> int:
	if value is int:
		return int(value)
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	if value is String and value.is_valid_int():
		return int(value)
	return -1


static func _endpoint_option(options: Dictionary) -> String:
	return str(options.get("signaling_url", options.get("socket_url", options.get("realtime_ws_url", options.get("ws_url", "")))))


static func _session_option(options: Dictionary) -> String:
	return str(options.get("game_session_id", options.get("session_id", ""))).strip_edges()


static func _attempt_option(options: Dictionary) -> String:
	return str(options.get("connection_attempt_id", options.get("attempt_id", ""))).strip_edges()


static func _grant_option(options: Dictionary) -> String:
	return str(options.get("connection_grant_id", options.get("grant_id", ""))).strip_edges()


static func _signaling_token_option(options: Dictionary) -> String:
	return str(options.get("signaling_token", "")).strip_edges()


static func _socket_ticket_option(options: Dictionary) -> String:
	return str(options.get("socket_ticket", "")).strip_edges()


static func _realtime_token_option(options: Dictionary) -> String:
	return str(options.get("realtime_token", options.get("access_token", options.get("bearer_token", options.get("token", ""))))).strip_edges()
