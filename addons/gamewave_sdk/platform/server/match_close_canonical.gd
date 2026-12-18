class_name MatchCloseCanonical
extends RefCounted

## RFC 8785 safe-integer subset. Keys are ordered as UTF-16 code units.
static func _units(value: String) -> Array[int]:
	var units: Array[int] = []
	for i: int in value.length():
		var code := value.unicode_at(i)
		if code > 65535:
			code -= 65536
			units.append(55296 + (code >> 10))
			units.append(56320 + (code & 1023))
		else: units.append(code)
	return units

static func _less(left: String, right: String) -> bool:
	var a := _units(left)
	var b := _units(right)
	for i: int in mini(a.size(), b.size()):
		if a[i] != b[i]: return a[i] < b[i]
	return a.size() < b.size()

static func encode(value: Variant) -> Variant:
	if value == null: return "null"
	if value is bool: return "true" if value else "false"
	if value is int or value is float:
		if not is_finite(float(value)) or abs(value) > 9007199254740991 or floor(value) != value: return null
		return str(int(value))
	if value is String:
		for i: int in value.length():
			if value.unicode_at(i) >= 55296 and value.unicode_at(i) <= 57343: return null
		return JSON.stringify(value)
	if value is Array:
		var parts: PackedStringArray = []
		for item: Variant in value:
			var encoded: Variant = encode(item)
			if encoded == null: return null
			parts.append(encoded)
		return "[" + ",".join(parts) + "]"
	if value is Dictionary:
		var keys: Array = value.keys()
		for key: Variant in keys:
			if not key is String: return null
		keys.sort_custom(_less)
		var parts: PackedStringArray = []
		for key: String in keys:
			var encoded: Variant = encode(value[key])
			if encoded == null: return null
			parts.append(JSON.stringify(key) + ":" + encoded)
		return "{" + ",".join(parts) + "}"
	return null

static func digest(value: Variant) -> String:
	var encoded: Variant = encode(value)
	return "" if encoded == null else "sha256:" + (encoded as String).sha256_text()
