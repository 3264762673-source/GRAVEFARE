extends RefCounted
const ServerPerf := preload("res://addons/gamewave_sdk/monitoring/server_performance.gd")
## Internal lossless framing for complete legacy Snapshot batches. The transport
## carries bytes; this owner bounds decoding and never publishes a partial tick.

const PACKET_BUDGET_BYTES := 1200
const RPC_RESERVE_BYTES := 192
const MAX_ARGUMENT_BYTES := PACKET_BUDGET_BYTES - RPC_RESERVE_BYTES
# Leaves room for Array/PackedByteArray framing and four full-width int64s.
const PIECE_BYTES := 928
const MAX_PIECES := 256
const MAX_ENCODED_BYTES := PIECE_BYTES * MAX_PIECES
const MAX_DECODED_BYTES := 2 * 1024 * 1024
const MAX_PENDING := 4
const EXPIRY_MS := 250

class Frame extends RefCounted:
	var count: int
	var created_ms: int
	var size := 0
	var pieces: Dictionary[int, PackedByteArray] = {}

var _frames: Dictionary[int, Frame] = {}
var _epoch := 0
var expired_frames := 0


static func encode(states: Dictionary) -> PackedByteArray:
	var perf_serialize := ServerPerf.begin()
	var raw := var_to_bytes(states)
	ServerPerf.elapsed(&"snapshot_serialize_ms", perf_serialize)
	return encode_raw(raw)


## The enclosing Array has the same header for two and three elements. Reuse
## the already serialized Dictionary; only the two variable-width integers
## need encoding to determine the exact legacy RPC argument size.
static func argument_size(map_epoch: int, tick: int, raw: PackedByteArray) -> int:
	return var_to_bytes([map_epoch, tick]).size() + raw.size()


## Internal sender path: size checking and framing share one serialization.
static func encode_raw(raw: PackedByteArray) -> PackedByteArray:
	if raw.size() > MAX_DECODED_BYTES:
		return PackedByteArray()
	var perf_compress := ServerPerf.begin()
	var compressed := raw.compress(FileAccess.COMPRESSION_FASTLZ)
	ServerPerf.elapsed(&"snapshot_compress_ms", perf_compress)
	var use_compressed := not compressed.is_empty() and compressed.size() < raw.size()
	var wire := PackedByteArray()
	wire.resize(5)
	wire[0] = 1 if use_compressed else 0
	wire.encode_u32(1, raw.size())
	wire.append_array(compressed if use_compressed else raw)
	return wire if wire.size() <= MAX_ENCODED_BYTES else PackedByteArray()


static func decode(wire: PackedByteArray) -> Variant:
	if wire.size() < 5 or wire.size() > MAX_ENCODED_BYTES or wire[0] > 1:
		return null
	var size := int(wire.decode_u32(1))
	if size < 4 or size > MAX_DECODED_BYTES:
		return null
	var raw := wire.slice(5)
	if wire[0] == 1:
		raw = raw.decompress(size, FileAccess.COMPRESSION_FASTLZ)
	if raw.size() != size:
		return null
	# bytes_to_var never enables object/resource construction from the network.
	var value: Variant = bytes_to_var(raw)
	return value if value is Dictionary else null


func clear() -> void:
	_frames.clear()
	_epoch = 0


func prune(now_ms: int, accepted_tick: int) -> void:
	for tick: int in _frames.keys():
		if tick <= accepted_tick:
			_frames.erase(tick)
		elif now_ms - _frames[tick].created_ms > EXPIRY_MS:
			expired_frames += 1
			_frames.erase(tick)


func accept(epoch: int, tick: int, index: int, count: int,
		payload: PackedByteArray, now_ms: int, accepted_tick: int) -> Variant:
	if epoch <= 0 or tick < 0 or tick <= accepted_tick or count < 1 \
			or count > MAX_PIECES or index < 0 or index >= count \
			or payload.is_empty() or payload.size() > PIECE_BYTES:
		return null
	if epoch != _epoch:
		clear()
		_epoch = epoch
	prune(now_ms, accepted_tick)
	if _frames.has(tick) and _frames[tick].count != count:
		_frames.erase(tick)
		return null
	if count == 1:
		return decode(payload)
	if not _frames.has(tick):
		if _frames.size() >= MAX_PENDING:
			var oldest: int = _frames.keys().min()
			if tick < oldest:
				return null
			_frames.erase(oldest)
			expired_frames += 1
		var pending := Frame.new()
		pending.count = count
		pending.created_ms = now_ms
		_frames[tick] = pending
	var frame := _frames[tick]
	if frame.pieces.has(index):
		if frame.pieces[index] != payload:
			_frames.erase(tick)
		return null
	frame.pieces[index] = payload
	frame.size += payload.size()
	if frame.size > MAX_ENCODED_BYTES:
		_frames.erase(tick)
		return null
	if frame.pieces.size() != count:
		return null
	var wire := PackedByteArray()
	for part: int in range(count):
		wire.append_array(frame.pieces[part])
	_frames.erase(tick)
	return decode(wire)
