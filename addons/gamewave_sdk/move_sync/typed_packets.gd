extends RefCounted
## Internal framing for lossy typed messages. Message IDs are per recipient;
## completion does not order unrelated State batches or replace entity cursors.

const MAGIC := "GWTU1\n"
const PACKET_BUDGET_BYTES := 1200
const SCENE_RESERVE_BYTES := 16
const HEADER_BYTES := 50
const PIECE_BYTES := PACKET_BUDGET_BYTES - SCENE_RESERVE_BYTES - HEADER_BYTES
const MAX_MESSAGE_BYTES := 24576
const MAX_PIECES := ceili(float(MAX_MESSAGE_BYTES) / PIECE_BYTES)
const MAX_PENDING := 4
const WINDOW := 64
const EXPIRY_MS := 250
const MAX_SEQUENCE := 9223372036854775807

class Frame extends RefCounted:
	var count: int
	var created_ms: int
	var expiry_ms := EXPIRY_MS
	var pieces: Dictionary[int, PackedByteArray] = {}

class Receiver extends RefCounted:
	var newest := 0
	var closed: Dictionary[int, bool] = {}
	var frames: Dictionary[int, Frame] = {}

var _outbound: Dictionary[int, int] = {}
var _receivers: Dictionary[int, Receiver] = {}


static func valid_nonce(value: String) -> bool:
	var bytes := value.to_utf8_buffer()
	if bytes.size() != 32: return false
	for digit: int in bytes:
		if not ((digit >= 48 and digit <= 57) or (digit >= 97 and digit <= 102)): return false
	return true


func clear() -> void:
	_outbound.clear()
	_receivers.clear()


func forget(peer: int) -> void:
	_outbound.erase(peer)
	_receivers.erase(peer)


func split(peer: int, run: String, recipient: String, message: PackedByteArray, budget: int = PACKET_BUDGET_BYTES) -> Array[PackedByteArray]:
	var piece_bytes := budget - SCENE_RESERVE_BYTES - HEADER_BYTES
	var result: Array[PackedByteArray] = []
	if budget < 900 or budget > PACKET_BUDGET_BYTES or message.is_empty() or message.size() > MAX_MESSAGE_BYTES \
			or not valid_nonce(run) or not valid_nonce(recipient):
		return result
	var sequence: int = _outbound.get(peer, 0)
	if sequence >= MAX_SEQUENCE: return result
	sequence += 1
	_outbound[peer] = sequence
	var count := ceili(float(message.size()) / piece_bytes)
	var run_bytes := run.hex_decode()
	var recipient_bytes := recipient.hex_decode()
	for index: int in count:
		var packet := MAGIC.to_utf8_buffer()
		packet.append_array(run_bytes)
		packet.append_array(recipient_bytes)
		packet.resize(HEADER_BYTES)
		packet.encode_u64(38, sequence)
		packet.encode_u16(46, index)
		packet.encode_u16(48, count)
		packet.append_array(message.slice(index * piece_bytes, mini((index + 1) * piece_bytes, message.size())))
		result.append(packet)
	return result


func _close(receiver: Receiver, sequence: int) -> void:
	receiver.frames.erase(sequence)
	receiver.newest = maxi(receiver.newest, sequence)
	receiver.closed[sequence] = true
	for old: int in receiver.closed.keys():
		if old <= receiver.newest - WINDOW: receiver.closed.erase(old)
	for old: int in receiver.frames.keys():
		if old <= receiver.newest - WINDOW: receiver.frames.erase(old)


func prune(now_ms: int) -> void:
	for receiver: Receiver in _receivers.values():
		_prune_receiver(receiver, now_ms)


func _prune_receiver(receiver: Receiver, now_ms: int) -> void:
	for sequence: int in receiver.frames.keys():
		if receiver.frames.has(sequence) and now_ms - receiver.frames[sequence].created_ms > receiver.frames[sequence].expiry_ms:
			_close(receiver, sequence)


func accept(peer: int, packet: PackedByteArray, run: String, recipient: String,
		now_ms: int, budget: int = PACKET_BUDGET_BYTES, expiry_ms: int = EXPIRY_MS) -> PackedByteArray:
	var piece_bytes := budget - SCENE_RESERVE_BYTES - HEADER_BYTES
	if budget < 900 or budget > PACKET_BUDGET_BYTES: return PackedByteArray()
	if packet.size() <= HEADER_BYTES or packet.size() > HEADER_BYTES + piece_bytes \
			or packet.slice(0, 6).get_string_from_utf8() != MAGIC \
			or packet.slice(6, 22).hex_encode() != run \
			or packet.slice(22, 38).hex_encode() != recipient:
		return PackedByteArray()
	var sequence := packet.decode_u64(38)
	var index := packet.decode_u16(46)
	var count := packet.decode_u16(48)
	var payload := packet.slice(HEADER_BYTES)
	if sequence <= 0 or count < 1 or count > ceili(float(MAX_MESSAGE_BYTES) / piece_bytes) or index >= count \
			or (index < count - 1 and payload.size() != piece_bytes) \
			or (index == count - 1 and (count - 1) * piece_bytes + payload.size() > MAX_MESSAGE_BYTES):
		return PackedByteArray()
	if not _receivers.has(peer): _receivers[peer] = Receiver.new()
	var receiver := _receivers[peer]
	_prune_receiver(receiver, now_ms)
	if sequence <= receiver.newest - WINDOW or receiver.closed.has(sequence): return PackedByteArray()
	if receiver.frames.has(sequence) and receiver.frames[sequence].count != count:
		_close(receiver, sequence)
		return PackedByteArray()
	if not receiver.frames.has(sequence):
		if receiver.frames.size() >= MAX_PENDING:
			var oldest: int = receiver.frames.keys().min()
			if sequence < oldest:
				_close(receiver, sequence)
				return PackedByteArray()
			_close(receiver, oldest)
		var frame := Frame.new()
		frame.count = count
		frame.created_ms = now_ms
		frame.expiry_ms = expiry_ms
		receiver.frames[sequence] = frame
	var frame := receiver.frames[sequence]
	if frame.pieces.has(index):
		if frame.pieces[index] != payload: _close(receiver, sequence)
		return PackedByteArray()
	frame.pieces[index] = payload
	if frame.pieces.size() != count: return PackedByteArray()
	var message := PackedByteArray()
	for part: int in count: message.append_array(frame.pieces[part])
	_close(receiver, sequence)
	return message
