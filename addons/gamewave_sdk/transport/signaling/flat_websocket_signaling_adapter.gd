## Optional flat WebSocket v1 signaling dialect for [WebRTCTransport], compatible with Skyfire main 398d52f (scripts/signaling/server.mjs).
## It is not a WebRTC standard; room names, authentication tokens and JSON messages never reach the transport.
## Options: `signaling_url` (ws/wss), `room_id` (or `room`, required for clients, at most 128 characters), `token` (at most 4096 characters), `require_secure_signaling`.
class_name FlatWebSocketSignalingAdapter
extends "./websocket_signaling_adapter.gd"

const SIGNAL_PROTOCOL := 1
const SERVER_PEER_ID := 1

## Normalized signaling URL in use; set by [method start].
var signaling_url := ""
## Room the adapter joined; set by [method start].
var room_id := ""

var _assigned := false
var _role: StringName = &""
var _local_peer_id := 0
var _token := ""


## Validates the options without network I/O. Returns [constant ERR_INVALID_PARAMETER] (`INVALID_ROLE` or `INVALID_SIGNALING_CONFIG`) or [constant ERR_UNAUTHORIZED] (`INSECURE_SIGNALING_URL`, when a secure URL is required but the URL is not `wss://`).
func validate_options(role: StringName, options: Dictionary) -> Error:
	last_error_code = &""
	if role not in [&"client", &"server"]:
		last_error_code = &"INVALID_ROLE"
		return ERR_INVALID_PARAMETER
	var endpoint := normalize_signaling_url(str(options.get("signaling_url", "")))
	var room := str(options.get("room_id", options.get("room", ""))).strip_edges()
	var credential := str(options.get("token", "")).strip_edges()
	if endpoint.is_empty() or room.length() > 128 or credential.length() > 4096 or (role == &"client" and room.is_empty()):
		last_error_code = &"INVALID_SIGNALING_CONFIG"
		return ERR_INVALID_PARAMETER
	if bool(options.get("require_secure_signaling", _is_secure_web_page())) and not endpoint.begins_with("wss://"):
		last_error_code = &"INSECURE_SIGNALING_URL"
		return ERR_UNAUTHORIZED
	return OK


## Validates [param options], then opens the WebSocket. Returns the validation error or the result of opening the socket.
func start(role: StringName, options: Dictionary) -> Error:
	stop()
	var error := validate_options(role, options)
	if error != OK:
		return error
	_role = role
	signaling_url = normalize_signaling_url(str(options.get("signaling_url", "")))
	room_id = str(options.get("room_id", options.get("room", ""))).strip_edges()
	_token = str(options.get("token", "")).strip_edges()
	return _start_websocket(signaling_url, options, PackedStringArray(), role == &"client")


## Drives the WebSocket and processes incoming messages.
func poll(_delta: float) -> void:
	_poll_websocket(_delta)


func _on_websocket_opened() -> Error:
	var message := {"type": "join", "version": SIGNAL_PROTOCOL, "role": str(_role), "room": room_id}
	if not _token.is_empty():
		message["token"] = _token
	# The credential is only needed for the initial join.
	_token = ""
	var error := _send_message(message)
	if error != OK:
		last_error_code = &"SIGNALING_SEND_FAILED"
	return error
	return OK


func _on_websocket_message(message: Dictionary) -> Error:
	return process_message(message)


## Closes the socket and clears state.
func stop() -> void:
	_stop_websocket()


func _on_websocket_stopped() -> void:
	_assigned = false
	_role = &""
	_local_peer_id = 0
	_token = ""
	signaling_url = ""
	room_id = ""


## Sends an SDP description to [param peer_id] over the WebSocket.
func send_description(peer_id: int, description_type: String, sdp: String) -> Error:
	if not _assigned:
		return ERR_UNCONFIGURED
	if not _valid_remote_peer(peer_id) or description_type not in ["offer", "answer"] or sdp.is_empty():
		return ERR_INVALID_PARAMETER
	return _send_message({"type": description_type, "peer_id": peer_id, "sdp": sdp})


## Sends an ICE candidate to [param peer_id] over the WebSocket.
func send_candidate(peer_id: int, media: String, index: int, candidate: String) -> Error:
	if not _assigned:
		return ERR_UNCONFIGURED
	if not _valid_remote_peer(peer_id) or media.length() > 128 or index < 0 or index > 128 or candidate.is_empty() or candidate.length() > 4096:
		return ERR_INVALID_PARAMETER
	return _send_message({"type": "candidate", "peer_id": peer_id, "media": media, "index": index, "candidate": candidate})


## Decode a wire message. Kept separate from polling for protocol contract tests.
## Processes one decoded JSON message from the service; also usable by tests to inject messages.
func process_message(message: Dictionary) -> Error:
	if not _is_websocket_active():
		return ERR_UNCONFIGURED
	if not message.get("type") is String:
		return _fail(&"INVALID_SIGNALING_MESSAGE", ERR_INVALID_DATA)
	var message_type: String = message.type
	if message_type == "assigned":
		return _handle_assignment(message)
	if message_type == "error":
		return _fail(&"SIGNALING_REJECTED", ERR_UNAUTHORIZED)
	if message_type == "heartbeat":
		var error := _send_message({"type": "heartbeat_ack"})
		if error != OK:
			return _fail(&"SIGNALING_SEND_FAILED", error)
		return OK
	if not _assigned:
		return _fail(&"SIGNALING_SESSION_NOT_READY", ERR_INVALID_DATA)
	var peer_id := _read_peer_id(message.get("peer_id"))
	match message_type:
		"peer_connected", "peer_disconnected", "offer", "answer", "candidate":
			if not _valid_remote_peer(peer_id):
				return _fail(&"INVALID_REMOTE_PEER", ERR_INVALID_DATA)
		_:
			return _fail(&"UNKNOWN_SIGNALING_MESSAGE", ERR_INVALID_DATA)
	match message_type:
		"peer_connected":
			peer_available.emit(peer_id, peer_id < _local_peer_id)
		"peer_disconnected":
			peer_removed.emit(peer_id)
		"offer", "answer":
			var sdp: Variant = message.get("sdp")
			if not sdp is String or sdp.is_empty() or sdp.to_utf8_buffer().size() > MAX_SIGNALING_PACKET_BYTES:
				return _fail(&"INVALID_SESSION_DESCRIPTION", ERR_INVALID_DATA)
			description_received.emit(peer_id, message_type, sdp)
		"candidate":
			var media: Variant = message.get("media")
			var candidate: Variant = message.get("candidate")
			var raw_index: Variant = message.get("index")
			if not media is String or media.length() > 128 or not candidate is String or candidate.is_empty() or candidate.length() > 4096:
				return _fail(&"INVALID_ICE_CANDIDATE", ERR_INVALID_DATA)
			if not _is_integer(raw_index) or raw_index < 0 or raw_index > 128:
				return _fail(&"INVALID_ICE_CANDIDATE", ERR_INVALID_DATA)
			candidate_received.emit(peer_id, media, int(raw_index), candidate)
	return OK


func _handle_assignment(message: Dictionary) -> Error:
	if _assigned:
		return _fail(&"DUPLICATE_SIGNALING_ASSIGNMENT", ERR_INVALID_DATA)
	var assigned_peer_id := _read_peer_id(message.get("peer_id"))
	var assigned_room: Variant = message.get("room", room_id)
	if assigned_peer_id <= 0 or not assigned_room is String or assigned_room.strip_edges().is_empty() or assigned_room.length() > 128:
		return _fail(&"INVALID_SIGNALING_ASSIGNMENT", ERR_INVALID_DATA)
	if (_role == &"server" and assigned_peer_id != SERVER_PEER_ID) or (_role == &"client" and assigned_peer_id == SERVER_PEER_ID):
		return _fail(&"INVALID_SIGNALING_PEER_ID", ERR_INVALID_DATA)
	var assigned_ice: Variant = message.get("ice_servers", message.get("iceServers", []))
	if not assigned_ice is Array:
		return _fail(&"INVALID_SIGNALING_ICE_SERVERS", ERR_INVALID_DATA)
	room_id = assigned_room.strip_edges()
	_local_peer_id = assigned_peer_id
	_assigned = true
	session_ready.emit(assigned_peer_id, assigned_ice)
	return OK


func _valid_remote_peer(peer_id: int) -> bool:
	return peer_id > 0 and peer_id <= 2147483647 and peer_id != _local_peer_id


func _send_message(message: Dictionary) -> Error:
	return _send_websocket_json(message)


func _fail(code: StringName, error: Error) -> Error:
	last_error_code = code
	stop()
	failed.emit(code, error)
	return error


static func _read_peer_id(value: Variant) -> int:
	if not _is_integer(value) or value < 1 or value > 2147483647:
		return 0
	return int(value)
