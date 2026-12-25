## Detached versioned JSON value. Game-owned schemas decode value separately.
class_name SdkStorageRecord
extends RefCounted

## [code]true[/code] when a live record exists under the key; [code]false[/code] for a missing or deleted key.
var found: bool = false
## [code]true[/code] when the key was deleted (a tombstone); then [member found] is [code]false[/code].
var deleted: bool = false
## Decimal string revision of the record; [code]"0"[/code] when the key never existed. Pass it back for conditional writes.
var revision: String = "0"
## The stored JSON value, or [code]null[/code] when [member found] is [code]false[/code]. Game code decodes it with its own schema.
var value: Variant = null

## Validates a wire Dictionary and returns a typed record, or [code]null[/code] when the shape, revision or JSON value is invalid.
static func from_wire(raw: Variant) -> SdkStorageRecord:
	if not raw is Dictionary or not raw.get("found") is bool or not raw.get("deleted") is bool or not raw.has("value") or not raw.get("revision") is String: return null
	if raw.found and (raw.deleted or raw.value == null): return null
	if not raw.found and raw.value != null: return null
	var version: String = raw.revision
	if RegEx.create_from_string("^(0|[1-9][0-9]{0,18})$").search(version) == null or (version.length() == 19 and version > "9223372036854775807"): return null
	if version == "0" and (raw.found or raw.deleted): return null
	const Json := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
	if not Json.encode(raw.value).ok: return null
	var record := SdkStorageRecord.new()
	record.found = raw.found
	record.deleted = raw.deleted
	record.revision = version
	record.value = raw.value.duplicate(true) if raw.value is Dictionary or raw.value is Array else raw.value
	return record

## Returns a detached deep copy with a deep-copied [member value].
func copy() -> SdkStorageRecord:
	var record := SdkStorageRecord.new()
	record.found = found
	record.deleted = deleted
	record.revision = revision
	record.value = value.duplicate(true) if value is Dictionary or value is Array else value
	return record

## Serializes the record to a Dictionary with a deep-copied [member value].
func to_wire() -> Dictionary:
	return {"found": found, "deleted": deleted, "revision": revision, "value": value.duplicate(true) if value is Dictionary or value is Array else value}
