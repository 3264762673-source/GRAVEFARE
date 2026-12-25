class_name SdkLeaderboardResult
extends SdkResult

var record: SdkLeaderboardRecord
var entries: Array[SdkLeaderboardRecord] = []
var next_cursor: String = ""
var cancelled: bool = false
var operation_id: String = ""
var attempt_id: String = ""
var expires_at: String = ""

static func _string_field(payload: Dictionary, field: String) -> String:
	var value: Variant = payload.get(field)
	return value if value is String else ""

static func _expires_at_field(payload: Dictionary) -> String:
	var value: Variant = payload.get("expires_at")
	if value is String: return value
	if value is int: return str(value)
	if value is float and is_finite(value) and value == floor(value): return str(int(value))
	return ""

static func from_data(raw: SdkDataResult) -> SdkLeaderboardResult:
	var result := SdkLeaderboardResult.new(raw.status_code, raw.error.copy() if raw.error != null else null)
	if not raw.ok:
		var payload: Dictionary = raw.error.details if raw.error != null else {}
		if payload.get("receipt") is Dictionary: payload = payload.receipt
		if payload.get("record") is Dictionary: result.record = SdkLeaderboardRecord.from_wire(payload.record)
		result.operation_id = _string_field(payload, "operation_id")
		result.attempt_id = _string_field(payload, "attempt_id")
		result.expires_at = _expires_at_field(payload)
		return result
	if raw.data.has("found"): result.record = SdkLeaderboardRecord.from_wire(raw.data)
	elif raw.data.get("record") is Dictionary: result.record = SdkLeaderboardRecord.from_wire(raw.data.record)
	var raw_entries: Variant = raw.data.get("entries", [])
	if raw_entries is Array:
		for entry: Variant in raw_entries:
			if entry is Dictionary: result.entries.append(SdkLeaderboardRecord.from_wire(entry))
	result.next_cursor = _string_field(raw.data, "next_cursor")
	var raw_cancelled: Variant = raw.data.get("cancelled")
	result.cancelled = raw_cancelled if raw_cancelled is bool else false
	result.operation_id = _string_field(raw.data, "operation_id")
	result.attempt_id = _string_field(raw.data, "attempt_id")
	result.expires_at = _expires_at_field(raw.data)
	return result

func copy() -> SdkResult:
	var result := SdkLeaderboardResult.new(status_code, error)
	result.record = record.copy() if record != null else null
	for entry: SdkLeaderboardRecord in entries: result.entries.append(entry.copy())
	result.next_cursor = next_cursor
	result.cancelled = cancelled
	result.operation_id = operation_id
	result.attempt_id = attempt_id
	result.expires_at = expires_at
	return result
