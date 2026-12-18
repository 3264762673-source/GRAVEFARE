extends RefCounted
## The private, authority-to-client input acknowledgement path of one WebRTC connection.

const LABEL := "gamewave-input-ack-v1"
const READY := 1
const ACK_BYTES := 16
const READY_INTERVAL_MSEC := 1000
const PACKETS_PER_POLL := 8

var _channel: WebRTCDataChannel
var _remote_ready := false
var _next_ready_msec := 0


func _init(channel: WebRTCDataChannel) -> void:
	_channel = channel


static func _for_peer(peer: MultiplayerPeer, id: int) -> RefCounted:
	var rtc := peer as WebRTCMultiplayerPeer
	if rtc == null or not rtc.has_peer(id):
		return null
	var view := rtc.get_peer(id)
	var connection: WebRTCPeerConnection = view.connection
	if not view.connected or connection == null or not connection.has_method("_input_ack_endpoint"):
		return null
	return connection._input_ack_endpoint()


func _receive_ready() -> void:
	if not _is_open():
		return
	# Drain bounded traffic even after confirmation. The client never sends ACKs.
	for _index in mini(PACKETS_PER_POLL, _channel.get_available_packet_count()):
		var packet := _channel.get_packet()
		if packet.size() == 1 and packet[0] == READY:
			_remote_ready = true


func _send(generation: int, tick: int) -> bool:
	if not _remote_ready or not _is_open():
		return false
	var packet := PackedByteArray()
	packet.resize(ACK_BYTES)
	packet.encode_s64(0, generation)
	packet.encode_s64(8, tick)
	return _channel.put_packet(packet) == OK


func _advertise(now: int) -> void:
	if _remote_ready or now < _next_ready_msec or not _is_open():
		return
	_next_ready_msec = now + READY_INTERVAL_MSEC
	# This stream uses zero retransmissions. Retry until a private ACK arrives.
	_channel.put_packet(PackedByteArray([READY]))


func _receive(accept: Callable) -> void:
	if not _is_open():
		return
	for _index in mini(PACKETS_PER_POLL, _channel.get_available_packet_count()):
		var packet := _channel.get_packet()
		if packet.size() != ACK_BYTES:
			continue
		_remote_ready = true
		accept.call(packet.decode_s64(0), packet.decode_s64(8))


func _close() -> void:
	var retired := _channel
	_channel = null
	if retired != null:
		retired.close()


func _is_open() -> bool:
	return _channel != null and _channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN
