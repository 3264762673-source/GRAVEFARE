class_name SdkStorageListEntry
extends RefCounted

## One detached live entry; value is absent when include_values is false.
var key: String
var value_type: String
var revision: String
var updated_at: String
var has_value: bool
var value: Variant

static func from_wire(raw: Variant) -> SdkStorageListEntry:
	if not raw is Dictionary: return null
	for field: String in ["key", "value_type", "revision", "updated_at"]:
		if not raw.get(field) is String: return null
	if raw.key.is_empty() or raw.key.to_utf8_buffer().size() > 256: return null
	if raw.value_type not in ["number", "string", "object", "array", "boolean"]: return null
	if RegEx.create_from_string("^[1-9][0-9]{0,18}$").search(raw.revision) == null: return null
	if raw.revision.length() == 19 and raw.revision > "9223372036854775807": return null
	if raw.updated_at.is_empty(): return null
	if raw.has("value"):
		var candidate: Variant = raw.value
		match raw.value_type:
			"number":
				if (not candidate is int and not candidate is float) or not is_finite(float(candidate)): return null
			"string":
				if not candidate is String: return null
			"object":
				if not candidate is Dictionary: return null
			"array":
				if not candidate is Array: return null
			"boolean":
				if not candidate is bool: return null
	var entry := SdkStorageListEntry.new()
	entry.key = raw.key
	entry.value_type = raw.value_type
	entry.revision = raw.revision
	entry.updated_at = raw.updated_at
	entry.has_value = raw.has("value")
	var source: Variant = raw.get("value")
	entry.value = source.duplicate(true) if source is Dictionary or source is Array else source
	return entry
