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
	record.key = raw.get("key", "")
	record.found = raw.get("found", raw.has("key"))
	record.value = int(raw.value) if raw.get("value") != null else 0
	record.deleted = raw.get("deleted", false)
	record.revision = raw.get("revision", "0")
	record.has_display_name = raw.has("display_name")
	record.display_name = raw.get("display_name", "")
	record.has_metadata = raw.has("metadata")
	record.metadata = _clone_metadata(raw.get("metadata", null))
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
