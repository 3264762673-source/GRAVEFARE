extends RefCounted

# Internal bounded JSON codec shared by the preference cache and RPC authority.
const MAX_BYTES := 16384
const MAX_ITEMS := 256
const SECTIONS := ["keys", "volume", "mute"]

static func empty() -> Dictionary:
	return {"schema_version": 1, "keys": {}, "volume": {}, "mute": {}}

static func snapshot(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not _integer(raw.get("schema_version"), 1, 1): return {}
	for key: Variant in raw:
		if key not in ["schema_version", "keys", "volume", "mute"]: return {}
	var sections := _sections(raw, false)
	if sections.is_empty(): return {}
	sections["schema_version"] = 1
	return sections if JSON.stringify(sections).to_utf8_buffer().size() <= MAX_BYTES else {}

static func patch(raw: Variant) -> Dictionary:
	if not raw is Dictionary: return {}
	for key: Variant in raw:
		if key not in SECTIONS: return {}
	var result := _sections(raw, true)
	return result if JSON.stringify(result).to_utf8_buffer().size() <= MAX_BYTES else {}

static func merge(base: Dictionary, changes: Dictionary) -> Dictionary:
	var result := base.duplicate(true)
	for section: String in SECTIONS:
		for name: String in changes[section]:
			if changes[section][name] == null: result[section].erase(name)
			else: result[section][name] = changes[section][name]
	return snapshot(result)

static func _sections(raw: Dictionary, deletions: bool) -> Dictionary:
	var result: Dictionary = {"keys": {}, "volume": {}, "mute": {}}
	var count := 0
	for section: String in SECTIONS:
		var values: Variant = raw.get(section, {})
		if not values is Dictionary or values.size() > MAX_ITEMS: return {}
		for name: Variant in values:
			if not _name(name): return {}
			count += 1
			if count > MAX_ITEMS: return {}
			var value: Variant = values[name]
			if value == null and deletions:
				result[section][name] = null
			elif section == "keys":
				if not _integer(value, 1, 2147483647) or int(value) == KEY_ESCAPE: return {}
				result[section][name] = int(value)
			elif section == "volume":
				if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)) or float(value) < 0.0 or float(value) > 1.0: return {}
				result[section][name] = float(value)
			else:
				if not value is bool: return {}
				result[section][name] = value
	return result

static func _name(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.to_utf8_buffer().size() > 128: return false
	for byte: int in value.to_utf8_buffer():
		if byte < 32 or byte == 127: return false
	return true

static func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and float(value) == floor(float(value)) and float(value) >= minimum and float(value) <= maximum
