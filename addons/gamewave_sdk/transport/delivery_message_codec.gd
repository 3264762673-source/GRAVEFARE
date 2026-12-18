extends RefCounted
## Internal bounded whole-message codec shared by all channel delivery modes.
const HEADER := 5
const MIN_COMPRESS_BYTES := 256

static func encode(bytes: PackedByteArray, policy: DeliveryPolicy) -> PackedByteArray:
	if bytes.is_empty() or bytes.size() > policy.max_message_bytes: return PackedByteArray()
	var codec := DeliveryPolicy.Compression.NONE
	var payload := bytes
	if bytes.size() >= MIN_COMPRESS_BYTES and policy.compression in [DeliveryPolicy.Compression.FASTLZ, DeliveryPolicy.Compression.ZSTD]:
		var candidate := bytes.compress(FileAccess.COMPRESSION_ZSTD if policy.compression == DeliveryPolicy.Compression.ZSTD else FileAccess.COMPRESSION_FASTLZ)
		if not candidate.is_empty() and candidate.size() < bytes.size():
			payload = candidate
			codec = policy.compression
	var result := PackedByteArray()
	result.resize(HEADER)
	result[0] = codec
	result.encode_u32(1, bytes.size())
	result.append_array(payload)
	return result

static func decode(bytes: PackedByteArray, limit: int) -> PackedByteArray:
	if bytes.size() <= HEADER or bytes.size() > limit + HEADER: return PackedByteArray()
	var codec := int(bytes[0])
	var size := bytes.decode_u32(1)
	# Validate the advertised expansion before asking the engine to allocate it.
	if size < 1 or size > limit or codec not in [0, 1, 2]: return PackedByteArray()
	var payload := bytes.slice(HEADER)
	if codec == DeliveryPolicy.Compression.NONE:
		return payload if payload.size() == size else PackedByteArray()
	if payload.size() >= size: return PackedByteArray()
	var result := payload.decompress(size, FileAccess.COMPRESSION_ZSTD if codec == DeliveryPolicy.Compression.ZSTD else FileAccess.COMPRESSION_FASTLZ)
	return result if result.size() == size else PackedByteArray()
