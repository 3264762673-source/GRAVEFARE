## Result of a receipt-only Storage query. A successful query may still observe
## pending, unknown or rejected work. It never authorizes replay or confirms drain.
class_name SdkStorageReceiptResult
extends SdkResult

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const Json := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")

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
		if data.record is Dictionary and data.record.get("value_omitted", false) != false:
			return failure_result("STORAGE_RESULT_INVALID", "Storage receipt record must not omit value", 502)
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

## Reconstructs a full committed write receipt from a record-metadata.v1 reply
## only when the response header, operation/attempt/index identity, expiry, and
## omitted-value marker match the exact submitted request.
static func hydrate_write_metadata(raw: SdkDataResult, expected_operation: String, expected_attempt: String, expected_attempt_index: int, submitted_value: Variant, representation_matched: bool) -> SdkDataResult:
	if raw == null or not raw.ok or not raw.data is Dictionary:
		return raw
	var record_wire: Variant = raw.data.get("record")
	if not record_wire is Dictionary:
		return raw
	var omitted: bool = record_wire.get("value_omitted", false) == true
	if not omitted and not representation_matched:
		return raw
	if not representation_matched or not omitted:
		return SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage metadata write receipt header or marker mismatch", 502)
	if raw.data.get("status") != "committed" \
			or raw.data.get("operation_id") != expected_operation \
			or raw.data.get("attempt_id") != expected_attempt \
			or not Fields.unsigned(raw.data.get("attempt_index"), 1) \
			or int(raw.data.get("attempt_index")) != expected_attempt_index \
			or not raw.data.get("expires_at") is String \
			or str(raw.data.get("expires_at")).is_empty():
		return SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage metadata write receipt identity is invalid", 502)
	if record_wire.get("found") != true or record_wire.get("deleted") != false or record_wire.has("value") \
			or not record_wire.get("revision") is String or str(record_wire.get("revision")) == "0":
		return SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage metadata write record is invalid", 502)
	var encoded := Json.encode(submitted_value)
	if not encoded.ok:
		return SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage metadata write value is invalid", 502)
	var decoder := JSON.new()
	if decoder.parse(str(encoded.data.text)) != OK:
		return SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage metadata write value cannot be decoded", 502)
	var reconstructed := {
		"found": true,
		"deleted": false,
		"revision": str(record_wire.get("revision")),
		"value": decoder.data,
	}
	if SdkStorageRecord.from_wire(reconstructed) == null:
		return SdkDataResult.failure("STORAGE_RESULT_INVALID", "Storage metadata write record is invalid", 502)
	var hydrated := raw.copy()
	hydrated.data["record"] = reconstructed
	return hydrated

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
