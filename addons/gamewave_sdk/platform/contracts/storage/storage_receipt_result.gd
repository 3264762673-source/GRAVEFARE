## Result of a receipt-only Storage query. A successful query may still observe
## pending, unknown or rejected work. It never authorizes replay or confirms drain.
class_name SdkStorageReceiptResult
extends SdkResult

## Backend observation: committed, conflict, rejected, pending or unknown.
var receipt_status: String = ""
## Queried logical operation identifier.
var operation_id: String = ""
## Queried attempt identifier.
var attempt_id: String = ""
## Historical record for committed/conflict receipts; otherwise null.
var record: SdkStorageRecord
## Confirmed rejection code for conflict/rejected; otherwise empty.
var error_code: String = ""
## Backend expiry timestamp, when supplied. An expired query returns a failure.
var expires_at: String = ""
## Whether the backend supplied an immutable final outcome.
var terminal: bool:
	get: return ok and receipt_status in ["committed", "conflict", "rejected"]

## Validates a receipt response. Missing or malformed evidence is a query failure,
## never a committed result. [param expected_operation] and [param expected_attempt]
## bind every state, including pending and unknown, to the requested identifiers.
static func from_data(raw: SdkDataResult, expected_operation: String, expected_attempt: String) -> SdkStorageReceiptResult:
	var result := SdkStorageReceiptResult.new(raw.status_code, raw.error)
	if not raw.ok: return result
	var data := raw.data
	if data.get("operation_id") != expected_operation or data.get("attempt_id") != expected_attempt \
			or data.get("status") not in ["committed", "conflict", "rejected", "pending", "unknown"]:
		return failure_result("STORAGE_RESULT_INVALID", "Storage receipt identity or status is invalid", 502)
	if data.has("expires_at") and not data.expires_at is String:
		return failure_result("STORAGE_RESULT_INVALID", "Storage receipt expiry is invalid", 502)
	var candidate: SdkStorageRecord
	if data.get("record") != null:
		if data.status not in ["committed", "conflict"]:
			return failure_result("STORAGE_RESULT_INVALID", "Storage receipt state must not carry a record", 502)
		candidate = SdkStorageRecord.from_wire(data.record)
		if candidate == null: return failure_result("STORAGE_RESULT_INVALID", "Storage receipt record is invalid", 502)
	if data.status in ["committed", "conflict"] and candidate == null:
		return failure_result("STORAGE_RESULT_INVALID", "Storage receipt requires a record", 502)
	if data.status == "committed" and candidate.revision == "0":
		return failure_result("STORAGE_RESULT_INVALID", "Committed receipt requires a written revision", 502)
	if data.status in ["conflict", "rejected"] and (not data.get("error_code") is String or str(data.error_code).is_empty()):
		return failure_result("STORAGE_RESULT_INVALID", "Storage rejection requires an error code", 502)
	if data.status == "conflict" and data.error_code != "CONFLICT":
		return failure_result("STORAGE_RESULT_INVALID", "Storage conflict code is invalid", 502)
	result.receipt_status = data.status
	result.operation_id = expected_operation
	result.attempt_id = expected_attempt
	result.record = candidate
	result.error_code = data.error_code if data.status in ["conflict", "rejected"] else ""
	result.expires_at = data.get("expires_at", "")
	return result

## Creates a failed query result; it carries no receipt or replay permission.
static func failure_result(code: String, text: String, status: int = 400, details: Dictionary = {}) -> SdkStorageReceiptResult:
	return SdkStorageReceiptResult.new(status, SdkError.new(code, text, details))

## Returns a detached copy, including the historical record and error.
func copy() -> SdkStorageReceiptResult:
	var result := SdkStorageReceiptResult.new(status_code, error)
	result.receipt_status = receipt_status
	result.operation_id = operation_id
	result.attempt_id = attempt_id
	result.record = record.copy() if record != null else null
	result.error_code = error_code
	result.expires_at = expires_at
	return result
