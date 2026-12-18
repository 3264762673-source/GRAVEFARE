## Compatibility adapter for the legacy package interface; connecting and frame I/O are implemented by the Platform SDK (`res://addons/gamewave_sdk/platform/transport/websocket/websocket_transport.gd`).
## Only reliable sends are supported (client to server); the other send methods return [constant ERR_UNAVAILABLE].
class_name WebSocketTransport
extends "./platform_transport.gd"

## Path of the Platform SDK implementation that this adapter delegates to.
const IMPLEMENTATION_PATH := "res://addons/gamewave_sdk/platform/transport/websocket/websocket_transport.gd"
const REMOTE_PEER_ID := 1
const DEFAULT_CONNECT_TIMEOUT := 10.0

## Emitted for each message received over the socket. [param packet] is the payload and [param is_text] tells whether it was a text frame.
signal message_received(packet: PackedByteArray, is_text: bool)

var _transport: Node
## URL of the connected socket, or an empty string when there is no underlying transport.
var url: String:
	get: return _transport.url if is_instance_valid(_transport) else ""
var _socket: WebSocketPeer:
	get: return _transport._socket if is_instance_valid(_transport) else null

func _connect_transport(options: Dictionary) -> Error:
	var implementation := _implementation()
	if implementation == null:
		_set_connect_error(&"WEBSOCKET_TRANSPORT_UNAVAILABLE", ERR_FILE_NOT_FOUND)
		return ERR_FILE_NOT_FOUND
	_transport = implementation.new()
	add_child(_transport)
	var error: Error = _transport.connect_transport(options)
	if error != OK:
		_set_connect_error(_transport.last_error_code, error)
		return error
	# The legacy PlatformTransport drives polling, so the adapter does not process frames twice.
	_transport.set_process(false)
	_transport.transport_connected.connect(_on_connected)
	_transport.connection_failed.connect(_on_failed)
	_transport.message_received.connect(_on_message)
	_transport.packet_received.connect(_on_packet)
	_transport.packet_rejected.connect(_on_rejected)
	return OK

func _poll_transport(delta: float) -> void:
	if not is_instance_valid(_transport):
		return
	var current := _transport
	current.receive_hook = receive_hook
	current.dropped_inbound = dropped_inbound
	current._process(delta)
	if _transport != current:
		return
	dropped_inbound = current.dropped_inbound
	_flush_deferred()

## Sends [param message] as a text frame. Returns [constant ERR_UNAVAILABLE] when there is no underlying transport, otherwise the result of the Platform SDK implementation.
func send_text(message: String, peer_id: int = 0) -> Error:
	if not is_instance_valid(_transport):
		return ERR_UNAVAILABLE
	return _transport.send_text(message, peer_id)

## Not supported by the WebSocket transport; always returns [constant ERR_UNAVAILABLE].
func send_unreliable(_packet: PackedByteArray, _peer_id: int = 0) -> Error:
	return ERR_UNAVAILABLE

## Not supported by the WebSocket transport; always returns [constant ERR_UNAVAILABLE].
func send_ordered(_packet: PackedByteArray, _peer_id: int = 0) -> Error:
	return ERR_UNAVAILABLE

## Not supported by the WebSocket transport; always returns [constant ERR_UNAVAILABLE].
func send_unordered(_packet: PackedByteArray, _peer_id: int = 0) -> Error:
	return ERR_UNAVAILABLE

func _validate_send(packet: PackedByteArray, peer_id: int, max_bytes: int) -> Error:
	if not is_instance_valid(_transport):
		return ERR_UNAVAILABLE
	return _transport._validate_send(packet, peer_id, max_bytes)

func _send_packet(packet: PackedByteArray, peer_id: int, mode: MultiplayerPeer.TransferMode, channel: int, _max_bytes: int) -> Error:
	if mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE or channel != CHANNEL_RELIABLE:
		return ERR_UNAVAILABLE
	if not is_instance_valid(_transport):
		return ERR_UNAVAILABLE
	return _transport.send_reliable(packet, peer_id)

func _on_connected(_peer_id: int) -> void:
	_connected_peers[REMOTE_PEER_ID] = true
	_mark_connected(0)

func _on_failed(code: StringName, error: Error) -> void:
	_fail_connection(code, error)

func _on_message(packet: PackedByteArray, is_text: bool) -> void:
	message_received.emit(packet, is_text)

func _on_packet(packet: PackedByteArray, peer_id: int, delivery: StringName, channel: int) -> void:
	packet_received.emit(packet, peer_id, delivery, channel)

func _on_rejected(peer_id: int, code: StringName) -> void:
	packet_rejected.emit(peer_id, code)

func _close_transport() -> void:
	var current := _transport
	_transport = null
	if is_instance_valid(current):
		current.disconnect_transport("compatibility_close")
		current.queue_free()

func _exit_tree() -> void:
	disconnect_transport("node_removed")

## Normalizes [param value] with the Platform SDK implementation; returns an empty string if that implementation is not installed.
static func normalize_url(value: String) -> String:
	var implementation := _implementation()
	return implementation.normalize_url(value) if implementation != null else ""

static func _implementation() -> Script:
	return load(IMPLEMENTATION_PATH) as Script if ResourceLoader.exists(IMPLEMENTATION_PATH) else null
