class_name PlatformWebSocketTransport
extends Node

## Standalone raw WebSocket client; only handles connection and byte transport, without player sync or authentication.
signal state_changed(previous: StringName, current: StringName)
signal transport_connected(local_peer_id: int)
signal transport_disconnected(reason: String)
signal packet_received(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int)
signal packet_rejected(peer_id: int, code: StringName)
## Reports connection failures, including [code]WEBSOCKET_CLOSED[/code] after transport or launch retirement and [code]WEBSOCKET_RECEIVE_FAILED[/code] after a failed receive.
signal connection_failed(code: StringName, error: Error)

# Raw WebSocket message; no Godot MultiplayerPeer frame header or application authentication message is added.
signal message_received(packet: PackedByteArray, is_text: bool)

const STATE_IDLE := &"idle"
const STATE_CONNECTING := &"connecting"
const STATE_CONNECTED := &"connected"
const STATE_DISCONNECTING := &"disconnecting"
const STATE_DISCONNECTED := &"disconnected"
const STATE_FAILED := &"failed"
const ROLE_CLIENT := &"client"
const DELIVERY_RELIABLE := &"reliable"
const CHANNEL_RELIABLE := 1
const MAX_RELIABLE_PACKET_BYTES := 65536
const MAX_PACKETS_PER_POLL := 256
var _max_receive_bytes := MAX_RELIABLE_PACKET_BYTES
const REMOTE_PEER_ID := 1
const DEFAULT_CONNECT_TIMEOUT := 10.0
const CapabilitySocket := preload("res://addons/gamewave_sdk/platform/transport/websocket/capability_socket.gd")
const OpenProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/lobby_open_probe.gd")

var state: StringName = STATE_IDLE
var role: StringName = ROLE_CLIENT
var local_peer_id := 0
var last_error_code: StringName = &""
var last_error := OK
## Numeric RFC code only; remote close text can contain untrusted data.
var remote_close_code := -1
var url := ""

## Hook arguments are (packet, peer_id, delivery, channel), matching the legacy WebSocket interface.
## Outbound supports pass, drop, defer, packet rewrite, and duplicate; send_text sends directly without hooks.
var transmit_hook: Callable
## Inbound supports drop and packet rewrite without changing the original frame text flag.
var receive_hook: Callable
var dropped_outbound := 0
var dropped_inbound := 0
var deferred_outbound := 0

var _socket: Object
var _capability_socket: CapabilitySocket
var _elapsed := 0.0
var _connect_timeout := DEFAULT_CONNECT_TIMEOUT
var _closing := false
var _deferred: Array[Dictionary] = []
var _open_probe: RefCounted


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func connect_transport(options: Dictionary = {}) -> Error:
	_reset_for_connect()
	var observer: Variant = options.get("_open_probe")
	if observer is OpenProbe: _open_probe = observer
	_set_state(STATE_CONNECTING)
	var error := _connect_transport(options)
	if error != OK:
		if last_error_code.is_empty():
			last_error_code = &"CONNECT_FAILED"
		last_error = error
		_close_runtime()
		_set_state(STATE_FAILED)
		connection_failed.emit(last_error_code, error)
		return error
	set_process(true)
	return OK


func disconnect_transport(reason: String = "local_request") -> void:
	if _closing or state in [STATE_IDLE, STATE_DISCONNECTED]:
		return
	_closing = true
	_set_state(STATE_DISCONNECTING)
	_close_runtime()
	_set_state(STATE_DISCONNECTED)
	_closing = false
	transport_disconnected.emit(reason)


func send_reliable(packet: PackedByteArray, peer_id: int = 0) -> Error:
	if not transmit_hook.is_valid():
		return _send_message(packet, peer_id, WebSocketPeer.WRITE_MODE_BINARY)
	var error := _validate_send(packet, peer_id, MAX_RELIABLE_PACKET_BYTES)
	if error != OK:
		return error
	var socket := _socket
	var decision: Variant = transmit_hook.call(packet, peer_id, DELIVERY_RELIABLE, CHANNEL_RELIABLE)
	# Hooks may close or replace the connection, so old packets must not enter the new connection.
	if _socket != socket:
		return ERR_UNAVAILABLE
	if decision is Dictionary:
		var action := str(decision.get("action", "pass"))
		if action == "drop":
			dropped_outbound += 1
			return OK
		if decision.get("packet") is PackedByteArray:
			packet = decision["packet"]
		if action == "defer":
			_deferred.append({
				"due": Time.get_ticks_usec() + int(maxf(0.0, float(decision.get("delay_ms", 0.0))) * 1000.0),
				"packet": packet,
				"peer_id": peer_id,
				"duplicate": bool(decision.get("duplicate", false)),
			})
			deferred_outbound += 1
			return OK
		var passthrough_error := _send_message(packet, peer_id, WebSocketPeer.WRITE_MODE_BINARY)
		if passthrough_error == OK and bool(decision.get("duplicate", false)):
			_send_message(packet, peer_id, WebSocketPeer.WRITE_MODE_BINARY)
		return passthrough_error
	return _send_message(packet, peer_id, WebSocketPeer.WRITE_MODE_BINARY)


## Delayed packets bypass hooks when they expire; WebSocket only supports reliable delivery.
func send_deferred(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int) -> Error:
	if delivery != DELIVERY_RELIABLE or channel != CHANNEL_RELIABLE:
		return ERR_UNAVAILABLE
	return _send_message(packet, peer_id, WebSocketPeer.WRITE_MODE_BINARY)



func deferred_pending() -> int:
	return _deferred.size()


## Resets cumulative counters without affecting queued packets.
func reset_hook_stats() -> void:
	dropped_outbound = 0
	dropped_inbound = 0
	deferred_outbound = 0


func on_packet(callback: Callable) -> Error:
	if not callback.is_valid():
		return ERR_INVALID_PARAMETER
	if packet_received.is_connected(callback):
		return ERR_ALREADY_EXISTS
	packet_received.connect(callback)
	return OK


func off_packet(callback: Callable) -> void:
	if packet_received.is_connected(callback):
		packet_received.disconnect(callback)


func is_connected_to_transport() -> bool:
	return state == STATE_CONNECTED


func connected_peer_ids() -> Array[int]:
	var result: Array[int] = []
	if state == STATE_CONNECTED:
		result.append(REMOTE_PEER_ID)
	return result


## Keeps this query entry point for legacy callers; raw WebSocket does not create a multiplayer peer.
func get_multiplayer_peer() -> MultiplayerPeer:
	return null


func _process(delta: float) -> void:
	_poll_transport(delta)


func _connect_transport(options: Dictionary) -> Error:
	role = StringName(str(options.get("role", ROLE_CLIENT)).to_lower())
	if role != ROLE_CLIENT:
		_set_connect_error(&"WEBSOCKET_CLIENT_ONLY", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	url = normalize_url(str(options.get("url", "")))
	if url.is_empty():
		_set_connect_error(&"INVALID_WEBSOCKET_URL", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	if bool(options.get("require_secure_transport", false)) and not url.begins_with("wss://"):
		_set_connect_error(&"INSECURE_WEBSOCKET_URL", ERR_UNAUTHORIZED)
		return ERR_UNAUTHORIZED
	_connect_timeout = clampf(float(options.get("connect_timeout", DEFAULT_CONNECT_TIMEOUT)), 0.05, 60.0)
	_elapsed = 0.0
	_max_receive_bytes = clampi(int(options.get("max_receive_bytes", MAX_RELIABLE_PACKET_BYTES)), MAX_RELIABLE_PACKET_BYTES, 1024 * 1024)
	var protocols: Variant = options.get("subprotocols", [])
	if not (protocols is Array or protocols is PackedStringArray):
		_set_connect_error(&"INVALID_WEBSOCKET_SUBPROTOCOLS", ERR_INVALID_PARAMETER)
		return ERR_INVALID_PARAMETER
	if _open_probe != null: _open_probe.connect_called(url)
	var error: Error
	if options.get("_controlled_realtime") == true:
		_capability_socket = CapabilitySocket.new()
		_socket = _capability_socket.open(url)
		error = OK if _socket != null else ERR_UNAUTHORIZED
	else:
		var socket := WebSocketPeer.new()
		socket.inbound_buffer_size = _max_receive_bytes * 2
		socket.outbound_buffer_size = MAX_RELIABLE_PACKET_BYTES * 2
		socket.max_queued_packets = MAX_PACKETS_PER_POLL
		socket.supported_protocols = PackedStringArray(protocols)
		_socket = socket
		error = socket.connect_to_url(url)
	if _open_probe != null: _open_probe.connect_returned(int(error))
	if error != OK:
		_set_connect_error(&"WEBSOCKET_CONNECT_FAILED", error)
	return error


func send_text(message: String, peer_id: int = 0) -> Error:
	return _send_message(message.to_utf8_buffer(), peer_id, WebSocketPeer.WRITE_MODE_TEXT)


func send_unreliable(_packet: PackedByteArray, _peer_id: int = 0) -> Error:
	return ERR_UNAVAILABLE


func send_ordered(_packet: PackedByteArray, _peer_id: int = 0) -> Error:
	return ERR_UNAVAILABLE


func send_unordered(_packet: PackedByteArray, _peer_id: int = 0) -> Error:
	return ERR_UNAVAILABLE


func _send_message(packet: PackedByteArray, peer_id: int, mode: WebSocketPeer.WriteMode) -> Error:
	var error := _validate_send(packet, peer_id, MAX_RELIABLE_PACKET_BYTES)
	if error != OK:
		return error
	return _socket.send(packet, mode)


func _validate_send(packet: PackedByteArray, peer_id: int, max_bytes: int) -> Error:
	if state != STATE_CONNECTED or _socket == null or (_capability_socket != null and not _capability_socket.is_current()):
		return ERR_UNAVAILABLE
	if peer_id not in [0, REMOTE_PEER_ID] or packet.is_empty() or packet.size() > mini(max_bytes, MAX_RELIABLE_PACKET_BYTES):
		return ERR_INVALID_PARAMETER
	return OK


func _poll_transport(delta: float) -> void:
	if _socket == null:
		return
	if _capability_socket != null and not _capability_socket.is_current():
		_fail_connection(&"WEBSOCKET_CLOSED", ERR_CONNECTION_ERROR)
		return
	var socket := _socket
	_elapsed += delta
	if _open_probe != null: _open_probe.poll_started()
	_socket.poll()
	if _open_probe != null: _open_probe.poll_finished()
	if _socket != socket:
		return
	var socket_state: int = socket.get_ready_state()
	if socket_state == WebSocketPeer.STATE_CLOSED:
		remote_close_code = _socket.get_close_code()
		_fail_connection(&"WEBSOCKET_CLOSED", ERR_CONNECTION_ERROR)
		return
	if state == STATE_CONNECTING:
		if socket_state == WebSocketPeer.STATE_OPEN:
			if _open_probe != null:
				_open_probe.observed_open()
				_open_probe = null
			# WebSocket does not negotiate a player peer ID; 0 only means this connection provides no such identity.
			_mark_connected(0)
		elif _elapsed >= _connect_timeout:
			_fail_connection(&"WEBSOCKET_CONNECT_TIMEOUT", ERR_TIMEOUT)
			return
	if _socket != socket or socket_state != WebSocketPeer.STATE_OPEN:
		return
	_flush_deferred()
	var drained := 0
	while _socket == socket and socket.get_available_packet_count() > 0 and drained < MAX_PACKETS_PER_POLL:
		var packet: PackedByteArray = socket.get_packet()
		var is_text: bool = socket.was_string_packet()
		var error: Error = socket.get_packet_error() if socket.has_method("get_packet_error") else OK
		if error != OK:
			_fail_connection(&"WEBSOCKET_RECEIVE_FAILED", error)
			return
		drained += 1
		if packet.is_empty() or packet.size() > _max_receive_bytes:
			packet_rejected.emit(REMOTE_PEER_ID, &"INVALID_PACKET_SIZE")
			continue
		if receive_hook.is_valid():
			var decision: Variant = receive_hook.call(packet, REMOTE_PEER_ID, DELIVERY_RELIABLE, CHANNEL_RELIABLE)
			if _socket != socket:
				return
			if decision is Dictionary:
				if str(decision.get("action", "pass")) == "drop":
					dropped_inbound += 1
					continue
				if decision.get("packet") is PackedByteArray:
					packet = decision["packet"]
		if packet.is_empty() or packet.size() > _max_receive_bytes:
			packet_rejected.emit(REMOTE_PEER_ID, &"INVALID_PACKET_SIZE")
			continue
		message_received.emit(packet, is_text)
		if _socket != socket:
			return
		packet_received.emit(packet, REMOTE_PEER_ID, DELIVERY_RELIABLE, CHANNEL_RELIABLE)


func _close_transport() -> void:
	var socket := _socket
	_socket = null
	_capability_socket = null
	if socket != null:
		socket.close()
	_elapsed = 0.0
	url = ""


func _exit_tree() -> void:
	disconnect_transport("node_removed")


static func normalize_url(value: String) -> String:
	var endpoint := value
	if endpoint.is_empty() or endpoint.length() > 2048:
		return ""
	var pattern := RegEx.new()
	if pattern.compile("^(ws|wss)://(\\[[0-9a-fA-F:]+\\]|[A-Za-z0-9.-]+)(:[0-9]{1,5})?([/?][A-Za-z0-9._~!$&'()*+,;=:@%/?-]*)?$") != OK:
		return ""
	var matched := pattern.search(endpoint)
	if matched == null:
		return ""
	var port_text := matched.get_string(3)
	if not port_text.is_empty():
		var port := int(port_text.trim_prefix(":"))
		if port < 1 or port > 65535:
			return ""
	return endpoint


func _mark_connected(peer_id: int) -> void:
	if state == STATE_CONNECTED:
		return
	local_peer_id = peer_id
	last_error_code = &""
	last_error = OK
	var socket := _socket
	_set_state(STATE_CONNECTED)
	if _socket == socket and state == STATE_CONNECTED:
		transport_connected.emit(local_peer_id)


func _set_connect_error(code: StringName, error: Error) -> void:
	last_error_code = code
	last_error = error


func _fail_connection(code: StringName, error: Error) -> void:
	if _closing or state in [STATE_FAILED, STATE_DISCONNECTED, STATE_IDLE]:
		return
	_closing = true
	last_error_code = code
	last_error = error
	_close_runtime()
	_set_state(STATE_FAILED)
	_closing = false
	connection_failed.emit(code, error)


## Sends directly when queued packets expire, preserving delay, duplicate, and counter behavior.
func _flush_deferred() -> void:
	var now := Time.get_ticks_usec()
	var index := 0
	while index < _deferred.size():
		var item: Dictionary = _deferred[index]
		if int(item["due"]) > now:
			index += 1
			continue
		_deferred.remove_at(index)
		var error := _send_message(item["packet"], int(item["peer_id"]), WebSocketPeer.WRITE_MODE_BINARY)
		if error != OK and error != ERR_UNAVAILABLE and error != ERR_INVALID_PARAMETER:
			last_error = error
		if bool(item.get("duplicate", false)):
			_send_message(item["packet"], int(item["peer_id"]), WebSocketPeer.WRITE_MODE_BINARY)


func _reset_for_connect() -> void:
	_closing = true
	_close_runtime()
	_closing = false
	role = ROLE_CLIENT
	local_peer_id = 0
	last_error_code = &""
	last_error = OK
	remote_close_code = -1


func _close_runtime() -> void:
	if _open_probe != null:
		_open_probe.finish("retired")
		_open_probe = null
	set_process(false)
	_deferred.clear()
	_close_transport()
	local_peer_id = 0


func _set_state(next_state: StringName) -> void:
	if state == next_state:
		return
	var previous := state
	state = next_state
	state_changed.emit(previous, next_state)
