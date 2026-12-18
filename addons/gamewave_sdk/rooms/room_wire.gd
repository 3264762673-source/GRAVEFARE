## Validation helpers for room wire data. Content is bounded plain data; objects, resources and credentials are not content.
class_name RoomWire
extends RefCounted

## Returns true if [param value] is bounded plain data: nil, bool, int, finite float, String (at most 2048 characters), Array (at most 64 items) or Dictionary (at most 32 String keys), nested at most 6 deep and at most 8192 bytes encoded.
static func safe(value: Variant, depth := 0) -> bool:
	if depth > 6: return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT: return true
		TYPE_FLOAT: return is_finite(value)
		TYPE_STRING: return value.length() <= 2048
		TYPE_ARRAY:
			if value.size() > 64: return false
			for item: Variant in value:
				if not safe(item, depth + 1): return false
		TYPE_DICTIONARY:
			if value.size() > 32: return false
			for key: Variant in value:
				if not key is String or key.length() > 64 or not safe(value[key], depth + 1): return false
		_: return false
	return var_to_bytes(value).size() <= 8192

## Generates a random 32-character hexadecimal identifier.
static func id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

## Returns true if [param value] is a 32-character hexadecimal identifier.
static func identifier(value: Variant) -> bool:
	return value is String and value.length() == 32 and value.is_valid_hex_number()
