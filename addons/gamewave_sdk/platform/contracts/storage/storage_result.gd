## Typed Storage boundary. Inherits the former data envelope for compatibility;
## new callers consume record and named receipt fields.
class_name SdkStorageResult
extends SdkDataResult

## Typed record returned by the Storage call; [code]null[/code] when the call failed without a receipt record.
var record: SdkStorageRecord
## [code]true[/code] when the server reported the operation as cancelled (for example a transform that returned [code]null[/code]).
var cancelled: bool = false
## Server operation identifier from the receipt; empty when the response carried none.
var operation_id: String = ""
## Identifier of the attempt within the operation, from the receipt; empty when none.
var attempt_id: String = ""

## Builds a typed result from a raw data result. Invalid responses become [code]STORAGE_RESULT_INVALID[/code]; with [param mutation], a successful but invalid write receipt becomes [code]OUTCOME_UNKNOWN[/code] because the write may have happened.
static func from_data(raw: SdkDataResult, mutation := false) -> SdkStorageResult:
	var result := SdkStorageResult.new(raw.data, raw.status_code, raw.error)
	result.trace_id = raw.trace_id
	result.message = raw.message
	result.status = raw.status
	if raw._has_code: result.code = raw.code
	var payload: Dictionary = raw.data if raw.ok else raw.error.details
	if not raw.ok and payload.get("receipt") is Dictionary: payload = payload.receipt
	for field: String in ["operation_id", "attempt_id"]:
		if payload.has(field) and not payload[field] is String: return _invalid(raw, mutation)
	result.operation_id = payload.get("operation_id", "")
	result.attempt_id = payload.get("attempt_id", "")
	var candidate: Variant = payload if payload.has("found") else payload.get("record")
	if candidate != null:
		result.record = SdkStorageRecord.from_wire(candidate)
		if result.record == null: return _invalid(raw, mutation)
	if payload.has("cancelled") and not payload.cancelled is bool: return _invalid(raw, mutation)
	result.cancelled = payload.get("cancelled", false)
	if raw.ok and result.record == null: return _invalid(raw, mutation)
	return result

## Creates a failed result with an [SdkError] built from [param code], [param text] and [param details].
static func failure_result(code: String, text: String, status: int = 400, details: Dictionary = {}) -> SdkStorageResult:
	return SdkStorageResult.new({}, status, SdkError.new(code, text, details))

static func _invalid(raw: SdkDataResult, mutation: bool) -> SdkStorageResult:
	if mutation and raw.ok and raw.data.get("cancelled") != true:
		var details := {"reason": "TYPED_RESPONSE_INVALID", "write_outcome": "unknown"}
		for field: String in ["operation_id", "attempt_id"]:
			if raw.data.get(field) is String: details[field] = raw.data[field]
		return failure_result("OUTCOME_UNKNOWN", "Storage write has no valid typed receipt", 0, details)
	return failure_result("STORAGE_RESULT_INVALID", "Storage result requires a valid typed record", 502)

## Returns a detached copy including a copy of [member record].
func copy() -> SdkStorageResult:
	var result := SdkStorageResult.new(data, status_code, error)
	result.trace_id = trace_id
	result.message = message
	result.status = status
	if _has_code: result.code = code
	result.record = record.copy() if record != null else null
	result.cancelled = cancelled
	result.operation_id = operation_id
	result.attempt_id = attempt_id
	return result
