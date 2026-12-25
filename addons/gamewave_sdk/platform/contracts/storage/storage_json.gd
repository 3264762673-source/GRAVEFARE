extends RefCounted

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const SAFE_INTEGER := 9007199254740991
const VALUE_LIMIT_BYTES := 262144
const SOFT_WARN_BYTES := 131072
const REQUEST_ENVELOPE_LIMIT_BYTES := 524288

static func encode(value: Variant, limit: int = VALUE_LIMIT_BYTES) -> SdkDataResult:
	var result := _encode(value, 0, [], 16 if limit <= VALUE_LIMIT_BYTES else 32)
	if result.ok:
		var actual := str(result.data.text).to_utf8_buffer().size()
		if actual > limit:
			return Result.failure("VALUE_TOO_LARGE", "Canonical JSON exceeds the byte limit", 400, {"actual_bytes": actual, "limit_bytes": limit})
	return result

static func _encode(value: Variant, depth: int, ancestors: Array, max_depth: int) -> SdkDataResult:
	match typeof(value):
		TYPE_NIL:
			return Result.success({"text": "null"})
		TYPE_BOOL:
			return Result.success({"text": "true" if value else "false"})
		TYPE_INT:
			if value > SAFE_INTEGER or value < -SAFE_INTEGER:
				return Result.failure("INVALID_ARGUMENT", "Integer is outside the JSON safe range")
			return Result.success({"text": str(value)})
		TYPE_FLOAT:
			if not is_finite(value) or (floor(value) == value and abs(value) > SAFE_INTEGER):
				return Result.failure("INVALID_ARGUMENT", "Number is outside the JSON safe range")
			return Result.success({"text": _number(value)})
		TYPE_STRING:
			return _string(value)
		TYPE_ARRAY, TYPE_DICTIONARY:
			if depth >= max_depth:
				return Result.failure("INVALID_ARGUMENT", "JSON depth exceeds 16")
			for prior: Variant in ancestors:
				if is_same(prior, value):
					return Result.failure("INVALID_ARGUMENT", "JSON cannot contain cycles")
			var next := ancestors.duplicate()
			next.append(value)
			var items := PackedStringArray()
			if value is Array:
				for item: Variant in value:
					var encoded := _encode(item, depth + 1, next, max_depth)
					if not encoded.ok: return encoded
					items.append(encoded.data.text)
				return Result.success({"text": "[" + ",".join(items) + "]"})
			# Dictionary field syntax can add StringName keys. Normalize only names;
			# retain nested references so the ancestor cycle check remains effective.
			var object: Dictionary[String, Variant] = {}
			for key: Variant in value:
				if not key is String and not key is StringName:
					return Result.failure("INVALID_ARGUMENT", "JSON object keys must be strings")
				var normalized := str(key)
				if object.has(normalized):
					return Result.failure("INVALID_ARGUMENT", "JSON object keys must be unique")
				object[normalized] = value[key]
			var keys: Array[String] = object.keys()
			keys.sort_custom(_utf16_less)
			for key: String in keys:
				var name := _string(key)
				var encoded := _encode(object[key], depth + 1, next, max_depth)
				if not name.ok: return name
				if not encoded.ok: return encoded
				items.append(name.data.text + ":" + encoded.data.text)
			return Result.success({"text": "{" + ",".join(items) + "}"})
		_:
			return Result.failure("INVALID_ARGUMENT", "Value is not a JSON type")

static func _utf16_less(a: String, b: String) -> bool:
	var left := a.to_utf16_buffer()
	var right := b.to_utf16_buffer()
	for i: int in range(0, mini(left.size(), right.size()), 2):
		var l := left.decode_u16(i)
		var r := right.decode_u16(i)
		if l != r: return l < r
	return left.size() < right.size()

static func _string(value: String) -> SdkDataResult:
	var parts := PackedStringArray(['"'])
	var start := 0
	for i: int in value.length():
		var c := value.unicode_at(i)
		if c >= 0xd800 and c <= 0xdfff:
			return Result.failure("INVALID_ARGUMENT", "Invalid Unicode surrogate")
		if c >= 32 and c != 34 and c != 92:
			continue
		if i > start:
			parts.append(value.substr(start, i - start))
		start = i + 1
		match c:
			8: parts.append("\\b")
			9: parts.append("\\t")
			10: parts.append("\\n")
			12: parts.append("\\f")
			13: parts.append("\\r")
			34: parts.append('\\"')
			92: parts.append("\\\\")
			_: parts.append("\\u%04x" % c)
	if start < value.length():
		parts.append(value.substr(start))
	parts.append('"')
	return Result.success({"text": "".join(parts)})

static func _number(value: float) -> String:
	if value == 0.0: return "0"
	if floor(value) == value: return str(int(value))
	var raw := String.num_scientific(value).to_lower()
	if not raw.contains("e"): return raw.trim_suffix(".0")
	var pieces := raw.split("e")
	var exponent := int(pieces[1])
	if abs(value) < 0.000001:
		return pieces[0] + "e" + ("+" if exponent >= 0 else "") + str(exponent)
	var negative := pieces[0].begins_with("-")
	var mantissa := pieces[0].trim_prefix("-")
	var point := mantissa.find(".")
	if point < 0: point = mantissa.length()
	var digits := mantissa.replace(".", "")
	var at := point + exponent
	var fixed := ""
	if at <= 0: fixed = "0." + "0".repeat(-at) + digits
	elif at >= digits.length(): fixed = digits + "0".repeat(at - digits.length())
	else: fixed = digits.substr(0, at) + "." + digits.substr(at)
	return ("-" if negative else "") + fixed
