## Shared WebSocket plumbing for signaling dialects.
## Subclasses own authentication, wire messages and normalized WebRTC events.
## A retired Runtime Host connection reports [code]SIGNALING_CLOSED[/code].
class_name WebSocketSignalingAdapter
extends "./signaling_adapter.gd"

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const CapabilitySocket := preload("res://addons/gamewave_sdk/platform/transport/websocket/capability_socket.gd")
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")

const DEFAULT_CONNECT_TIMEOUT := 10.0
const DEFAULT_HEARTBEAT_INTERVAL := 15.0
const MAX_SIGNALING_PACKET_BYTES := 65536
const MAX_MESSAGES_PER_POLL := 256

var _websocket: Variant
var _socket_binding: CapabilitySocket
var _websocket_state := WebSocketPeer.STATE_CLOSED
var _websocket_active := false
var _websocket_elapsed := 0.0
var _websocket_connect_timeout := DEFAULT_CONNECT_TIMEOUT
var _websocket_packet_limit := MAX_SIGNALING_PACKET_BYTES
var _websocket_messages_per_poll := MAX_MESSAGES_PER_POLL


## Start the shared WebSocket lifecycle after the dialect validates its options.
func _start_websocket(url: String, options: Dictionary, headers := PackedStringArray(), client := false) -> Error:
	if _websocket_active or _websocket != null:
		_stop_websocket()
	if url.is_empty():
		last_error_code = &"INVALID_SIGNALING_URL"
		return ERR_INVALID_PARAMETER
	_websocket_connect_timeout = clampf(float(options.get("connect_timeout", DEFAULT_CONNECT_TIMEOUT)), 1.0, 60.0)
	_websocket_packet_limit = clampi(int(options.get("max_signaling_packet_bytes", MAX_SIGNALING_PACKET_BYTES)), 1024, 1048576)
	_websocket_messages_per_poll = clampi(int(options.get("max_messages_per_poll", MAX_MESSAGES_PER_POLL)), 1, 4096)
	_entry_mark("websocket_connect_called")
	var error: Error
	if client and Launch.is_unsupported_host():
		last_error_code = StringName(Launch.unsupported_host_code())
		return ERR_UNAVAILABLE
	if client and Launch.is_configured():
		_socket_binding = CapabilitySocket.new()
		_websocket = _socket_binding.open(url) if headers.is_empty() else null
		error = OK if _websocket != null else ERR_UNAUTHORIZED
	else:
		var peer := WebSocketPeer.new()
		peer.handshake_headers = headers
		peer.inbound_buffer_size = maxi(16384, int(options.get("inbound_buffer_size", 262144)))
		peer.outbound_buffer_size = maxi(16384, int(options.get("outbound_buffer_size", 262144)))
		peer.set_heartbeat_interval(clampf(float(options.get("heartbeat_interval", DEFAULT_HEARTBEAT_INTERVAL)), 1.0, 60.0))
		_websocket = peer
		error = peer.connect_to_url(url)
	_entry_mark("websocket_connect_returned", {"result": error})
	if error != OK:
		last_error_code = &"SIGNALING_CONNECT_FAILED"
		_stop_websocket()
		return error
	_websocket_state = WebSocketPeer.STATE_CONNECTING
	_websocket_active = true
	_websocket_elapsed = 0.0
	return OK


func _poll_websocket(delta: float) -> void:
	if not _websocket_active or typeof(_websocket) == TYPE_NIL:
		return
	if not is_instance_valid(_websocket) or (_socket_binding != null and not _socket_binding.is_current()):
		_fail_websocket(&"SIGNALING_CLOSED", ERR_CONNECTION_ERROR)
		return
	var socket: Variant = _websocket
	socket.poll()
	if not is_instance_valid(_websocket) or _websocket != socket:
		return
	var current_state: int = socket.get_ready_state()
	if current_state != _websocket_state:
		_websocket_state = current_state
		if current_state == WebSocketPeer.STATE_OPEN:
			_entry_mark("websocket_open")
			_websocket_elapsed = 0.0
			var opened_error := _on_websocket_opened()
			if not is_instance_valid(_websocket) or _websocket != socket:
				return
			if opened_error != OK and _websocket_active:
				_fail_websocket(_adapter_error(&"SIGNALING_OPEN_FAILED"), opened_error)
				return
		elif current_state == WebSocketPeer.STATE_CLOSED:
			var close_code: int = socket.get_close_code()
			_stop_websocket()
			if not _on_websocket_closed(close_code):
				closed.emit("signaling_closed")
			return
	if current_state == WebSocketPeer.STATE_CONNECTING:
		_websocket_elapsed += delta
		if _websocket_elapsed >= _websocket_connect_timeout:
			_fail_websocket(&"SIGNALING_CONNECT_TIMEOUT", ERR_TIMEOUT)
		return
	if current_state != WebSocketPeer.STATE_OPEN:
		return
	var drained := 0
	while _websocket_active and is_instance_valid(_websocket) and _websocket == socket and socket.get_available_packet_count() > 0 and drained < _websocket_messages_per_poll:
		var packet: PackedByteArray = socket.get_packet()
		if not socket.was_string_packet() or packet.size() > _websocket_packet_limit:
			_fail_websocket(&"INVALID_SIGNALING_PACKET", ERR_INVALID_DATA)
			return
		var message: Variant = JSON.parse_string(packet.get_string_from_utf8())
		if not message is Dictionary:
			_fail_websocket(&"INVALID_SIGNALING_MESSAGE", ERR_INVALID_DATA)
			return
		var message_error := _on_websocket_message(message)
		if message_error != OK:
			if _websocket_active and is_instance_valid(_websocket) and _websocket == socket:
				_fail_websocket(_adapter_error(&"INVALID_SIGNALING_MESSAGE"), message_error)
			return
		drained += 1


func _on_websocket_opened() -> Error:
	return OK


func _on_websocket_message(_message: Dictionary) -> Error:
	return OK


func _on_websocket_stopped() -> void:
	pass


## Return true when the dialect handled the close event itself.
func _on_websocket_closed(_close_code: int) -> bool:
	return false


func _stop_websocket() -> void:
	_websocket_active = false
	var socket: Variant = _websocket
	_websocket = null
	_socket_binding = null
	if is_instance_valid(socket):
		socket.close()
	_websocket_state = WebSocketPeer.STATE_CLOSED
	_websocket_elapsed = 0.0
	_on_websocket_stopped()


func _is_websocket_active() -> bool:
	return _websocket_active


func _is_websocket_open() -> bool:
	return _websocket_active and is_instance_valid(_websocket) and _websocket.get_ready_state() == WebSocketPeer.STATE_OPEN \
		and (_socket_binding == null or _socket_binding.is_current())


func _send_websocket_json(message: Dictionary) -> Error:
	if not _is_websocket_open():
		return ERR_UNAVAILABLE
	var encoded := JSON.stringify(message)
	if encoded.to_utf8_buffer().size() > _websocket_packet_limit:
		return ERR_INVALID_PARAMETER
	return _websocket.send_text(encoded)


func _fail_websocket(code: StringName, error: Error) -> Error:
	last_error_code = code
	_stop_websocket()
	failed.emit(code, error)
	return error


func _adapter_error(fallback: StringName) -> StringName:
	return last_error_code if not last_error_code.is_empty() else fallback


## Trims [param value] and returns it if it is a valid `ws://` or `wss://` URL (host, optional port 1-65535, at most 2048 characters); otherwise returns an empty string.
static func normalize_signaling_url(value: String) -> String:
	var endpoint := value.strip_edges()
	if endpoint.is_empty() or endpoint.length() > 2048:
		return ""
	var pattern := RegEx.new()
	if pattern.compile("^(ws|wss)://(\\[[0-9a-fA-F:]+\\]|[A-Za-z0-9.-]+)(:[0-9]{1,5})?(/[A-Za-z0-9._~!$&'()*+,;=:@%/?#-]*)?$") != OK:
		return ""
	var matched := pattern.search(endpoint)
	if matched == null:
		return ""
	var port_text := matched.get_string(3)
	if not port_text.is_empty() and (int(port_text.trim_prefix(":")) < 1 or int(port_text.trim_prefix(":")) > 65535):
		return ""
	return endpoint


static func _is_secure_web_page() -> bool:
	if not OS.has_feature("web"):
		return false
	var context := Launch.context() if Launch.view() != null else _WebHost.call_json("host.snapshot", {})
	return _controlled_page_requires_secure_signaling(context)


static func _controlled_page_requires_secure_signaling(context: Dictionary) -> bool:
	# HTTP loopback is a secure context too; the trusted page URL determines
	# mixed-content requirements. Unknown or non-loopback origins fail closed.
	var origin := str(context.get("client_base_url", ""))
	var match := RegEx.create_from_string("^http://(?:localhost|127\\.0\\.0\\.1|\\[::1\\])(?::([0-9]{1,5}))?(?:/|$)").search(origin)
	if match == null:
		return true
	var port := match.get_string(1)
	return not port.is_empty() and (int(port) < 1 or int(port) > 65535)


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value) and value == floor(value))
