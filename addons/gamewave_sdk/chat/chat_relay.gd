## Internal. Runtime-side stream to the platform chat relay, used by [ChatService] for chat of managed World sessions outside the SERVER scope, including history queries.
class_name ChatRelay
extends Node

const Fields := preload("../platform/contracts/common/wire_fields.gd")

## Emitted when the relay stream becomes ready ([param ready] true) or is lost.
signal state_changed(ready: bool)
## Emitted with each validated frame received from the relay.
signal frame_received(frame: Dictionary)
var _runtime: PlatformServerRuntime
var _socket: WebSocketPeer
var _connection: RuntimeChatConnection
var _context_generation := -1
var _hello := false
## True while the relay stream is established.
var online := false
## True when the relay announced that it can serve history.
var history_supported := false
var _deadline := 0
var _retry_at := 0

## Binds the relay to [param runtime], which supplies the stream connection.
func setup(runtime: PlatformServerRuntime) -> void:
	_runtime = runtime

## Sends [param frame] as JSON text; returns false if the relay is offline or the send failed.
func send(frame: Dictionary) -> bool:
	return online and _socket != null and _current() and _socket.send_text(JSON.stringify(frame)) == OK

func _current() -> bool:
	return is_instance_valid(_runtime) and not _runtime.is_transport_retired() and _context_generation == _runtime._context_generation

func _process(_delta: float) -> void:
	if not is_instance_valid(_runtime) or _runtime.is_transport_retired():
		_lost()
		return
	if _socket != null and not _current():
		_lost()
		return
	var now := Time.get_ticks_msec()
	if _socket == null:
		if now < _retry_at: return
		_connection = _runtime._runtime_chat_connection()
		if _connection == null:
			_retry_at = now + 1000
			return
		_context_generation = _runtime._context_generation
		_socket = WebSocketPeer.new()
		_socket.handshake_headers = PackedStringArray(["Authorization: Bearer " + _connection.credential])
		_socket.inbound_buffer_size = 262144
		_socket.outbound_buffer_size = 131072
		_socket.max_queued_packets = 256
		_deadline = now + 5000
		if _socket.connect_to_url(_connection.url) != OK:
			_lost()
			return
	_socket.poll()
	if _socket.get_ready_state() == WebSocketPeer.STATE_CLOSED or (not online and now >= _deadline):
		_lost()
		return
	if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN: return
	if not _hello:
		_hello = true
		_socket.send_text(JSON.stringify({"runtime_binding": _connection.binding.to_wire()}))
	for _index in mini(_socket.get_available_packet_count(), 128):
		if _socket == null or not _current(): return
		var packet := _socket.get_packet()
		if packet.size() > 65536:
			_lost()
			return
		var value: Variant = JSON.parse_string(packet.get_string_from_utf8())
		if not value is Dictionary:
			_lost()
			return
		if not _decode_numbers(value):
			_lost()
			return
		if value.get("ready") == true and not online:
			history_supported = value.get("history", false) == true
			online = true
			state_changed.emit(true)
		elif online:
			frame_received.emit(value)

## JSON integers arrive as doubles. Convert only this protocol's fixed fields,
## after rejecting fractions and values outside the exact integer range.
func _decode_numbers(value: Dictionary) -> bool:
	if value.has("revision"):
		if not Fields.unsigned(value.revision, 1): return false
		value.revision = int(value.revision)
	for key: String in ["audiences", "recipients"]:
		if not value.has(key): continue
		if not value[key] is Array or value[key].size() > 64: return false
		for member: Variant in value[key]:
			if not member is Dictionary: return false
			for field: String in ["peer", "generation"]:
				if not Fields.unsigned(member.get(field), 1): return false
				member[field] = int(member[field])
	if value.has("event"):
		if not value.event is Dictionary or not _decode_event(value.event): return false
	if value.has("history"):
		if value.get("ready") == true: return value.history is bool
		if not value.history is Dictionary or not Fields.unsigned(value.history.get("scope")) \
				or not value.history.get("messages") is Array or value.history.messages.size() > ChatScope.HISTORY_LIMIT: return false
		value.history.scope = int(value.history.scope)
		for item: Variant in value.history.messages:
			if not item is Dictionary or not _decode_event(item): return false
	return true

func _decode_event(event: Dictionary) -> bool:
	for key: String in ["scope", "sent_at_unix_ms"]:
		if not Fields.unsigned(event.get(key)): return false
		event[key] = int(event[key])
	if event.get("sender") != null:
		if not event.sender is Dictionary: return false
		for key: String in ["peer_id", "joined_at_unix_ms"]:
			if not Fields.unsigned(event.sender.get(key)): return false
			event.sender[key] = int(event.sender[key])
	return true

func _lost() -> void:
	if _socket != null: _socket.close()
	_socket = null
	_connection = null
	_hello = false
	history_supported = false
	_retry_at = Time.get_ticks_msec() + 1000
	if online:
		online = false
		state_changed.emit(false)

func _exit_tree() -> void:
	_lost()
