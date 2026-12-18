class_name SdkLeaderboardResult
extends SdkResult

var record: SdkLeaderboardRecord
var entries: Array[SdkLeaderboardRecord] = []
var next_cursor: String = ""
var cancelled: bool = false
var operation_id: String = ""
var attempt_id: String = ""
var expires_at: String = ""

static func from_data(raw: SdkDataResult) -> SdkLeaderboardResult:
	var result := SdkLeaderboardResult.new(raw.status_code, raw.error.copy() if raw.error != null else null)
	if not raw.ok:
		var receipt: Variant = raw.error.details.get("receipt")
		if receipt is Dictionary:
			if receipt.get("record") is Dictionary: result.record = SdkLeaderboardRecord.from_wire(receipt.record)
			result.operation_id = receipt.get("operation_id", "")
			result.attempt_id = receipt.get("attempt_id", "")
			result.expires_at = receipt.get("expires_at", "")
		return result
	if raw.data.has("found"): result.record = SdkLeaderboardRecord.from_wire(raw.data)
	elif raw.data.get("record") is Dictionary: result.record = SdkLeaderboardRecord.from_wire(raw.data.record)
	for entry: Dictionary in raw.data.get("entries", []): result.entries.append(SdkLeaderboardRecord.from_wire(entry))
	result.next_cursor = raw.data.get("next_cursor", "") if raw.data.get("next_cursor") != null else ""
	result.cancelled = raw.data.get("cancelled", false)
	result.operation_id = raw.data.get("operation_id", "")
	result.attempt_id = raw.data.get("attempt_id", "")
	result.expires_at = raw.data.get("expires_at", "")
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
