extends RefCounted

## Internal thread-safe shared Crypto generator. Reusing a single Crypto
## instance avoids repeated mbedTLS entropy seeding and /dev/urandom opens.

static var _mutex := Mutex.new()
static var _crypto: RefCounted
static var _fallback_rng: RandomNumberGenerator
static var _fallback_seq := 0

static func bytes(length: int) -> PackedByteArray:
	if length <= 0:
		return PackedByteArray()
	_mutex.lock()
	if _crypto == null:
		_crypto = Crypto.new()
	var result: PackedByteArray = _crypto.call("generate_random_bytes", length)
	_mutex.unlock()
	return result

static func hex(length: int) -> String:
	return bytes(length).hex_encode()

static func bytes_or_fallback(length: int) -> PackedByteArray:
	if length <= 0:
		return PackedByteArray()
	_mutex.lock()
	if _crypto == null:
		_crypto = Crypto.new()
	var result: PackedByteArray = _crypto.call("generate_random_bytes", length)
	if result.size() != length:
		if _fallback_rng == null:
			_fallback_rng = RandomNumberGenerator.new()
			_fallback_rng.randomize()
		_fallback_seq += 1
		var seq := _fallback_seq
		result = PackedByteArray()
		result.resize(length)
		for i: int in length:
			var value := _fallback_rng.randi() & 0xff
			if i < 8:
				value = value ^ ((seq >> (i * 8)) & 0xff)
			result[i] = value
	_mutex.unlock()
	return result

static func hex_or_fallback(length: int) -> String:
	return bytes_or_fallback(length).hex_encode()
