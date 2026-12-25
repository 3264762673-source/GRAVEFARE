class_name SdkLeaderboardRecord
extends RefCounted

var key: String = ""
var found: bool = false
var value: int = 0
var deleted: bool = false
var revision: String = "0"
var has_display_name: bool = false
var display_name: String = ""
var has_metadata: bool = false
var metadata: Variant = null

## Scores can arrive as JSON numbers. Accept exactly representable signed integers.
static func valid_score(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and absf(float(value)) <= 9007199254740991 and float(value) == floorf(float(value))

static func _clone_metadata(value: Variant) -> Variant:
	if value is Dictionary or value is Array:
		return value.duplicate(true)
	return value

static func from_wire(raw: Dictionary) -> SdkLeaderboardRecord:
	var record := SdkLeaderboardRecord.new()
	var raw_key: Variant = raw.get("key")
	record.key = raw_key if raw_key is String else ""
	var raw_found: Variant = raw.get("found")
	record.found = raw_found if raw_found is bool else raw.has("key")
	var raw_value: Variant = raw.get("value")
	record.value = int(raw_value) if valid_score(raw_value) else 0
	var raw_deleted: Variant = raw.get("deleted")
	record.deleted = raw_deleted if raw_deleted is bool else false
	var raw_revision: Variant = raw.get("revision")
	record.revision = raw_revision if raw_revision is String else "0"
	var raw_display_name: Variant = raw.get("display_name")
	record.has_display_name = raw_display_name is String
	record.display_name = raw_display_name if raw_display_name is String else ""
	var raw_metadata: Variant = raw.get("metadata", null)
	record.has_metadata = raw.has("metadata") and raw_metadata != null
	record.metadata = _clone_metadata(raw_metadata) if record.has_metadata else null
	return record

func copy() -> SdkLeaderboardRecord:
	var record := SdkLeaderboardRecord.new()
	record.key = key
	record.found = found
	record.value = value
	record.deleted = deleted
	record.revision = revision
	record.has_display_name = has_display_name
	record.display_name = display_name
	record.has_metadata = has_metadata
	record.metadata = _clone_metadata(metadata)
	return record
func to_wire() -> Dictionary:
	var raw := {"key": key, "found": found, "value": value if found else null, "deleted": deleted, "revision": revision}
	if has_display_name: raw.display_name = display_name
	if has_metadata: raw.metadata = _clone_metadata(metadata)
	return raw
