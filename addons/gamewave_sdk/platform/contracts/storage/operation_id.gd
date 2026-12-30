extends RefCounted

const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")

static func create() -> String:
	var bytes := _RandomBytes.bytes_or_fallback(16)
	var ms := int(Time.get_unix_time_from_system() * 1000)
	for i: int in 6: bytes[i] = (ms >> ((5 - i) * 8)) & 255
	bytes[6] = (bytes[6] & 15) | 0x70
	bytes[8] = (bytes[8] & 63) | 0x80
	var raw := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [raw.substr(0, 8), raw.substr(8, 4), raw.substr(12, 4), raw.substr(16, 4), raw.substr(20)]
