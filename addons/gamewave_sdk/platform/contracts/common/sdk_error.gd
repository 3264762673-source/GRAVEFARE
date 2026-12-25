## Failure detail of an [SdkResult]: read [member code] to decide what the game does, use [member message] for logs and [member details] for diagnostics.
## An error is a value, not an exception; [member SdkResult.ok] is false exactly when a result carries one. For Storage, an [code]OUTCOME_UNKNOWN[/code] error holds [code]operation_id[/code], [code]attempt_id[/code] and a [code]reason[/code] in [member details] (see the Storage guide).
class_name SdkError
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

## Stable upper-case error code such as [code]OUTCOME_UNKNOWN[/code] or [code]CONFLICT[/code]; branch on this, not on [member message].
var code: String = ""
## Human-readable text for logs and developer diagnostics; not a stable contract.
var message: String = ""
## Extensible wire diagnostics for this code (for example write identifiers or a receipt). Never gameplay credentials.
var details: Dictionary = {}
## HTTP status from the wire error; 0 when the error carried none.
var http_status: int = 0
## Optional machine-readable sub-reason from the wire error; empty when absent. Some codes put their reason in [member details] instead.
var reason: String = ""
# Set by the profile decoder only. Local copies retain the decision, while
# wire errors, including diagnostics with the same field name, cannot set it.
var _client_relaunch_confirmed := false
# Internal failure metadata populated by SDK owners only. Local copies retain
# these fields, while wire errors cannot forge or serialize them.
var _failure_stage := ""
var _origin_http_status := 0
var _deadline_msec := 0
var _transport_result := -1
var _http_retry_after_ms := 0
var _local_deadline_missed := false
var _retryable := false
var _has_retryable := false
## Whether the wire error marked the failure retryable. Absence reads as false but remains absent when copied or serialized. It does not authorize repeating a write whose outcome is unknown.
var retryable: bool:
	get: return _retryable
	set(value):
		_retryable = value
		_has_retryable = true

static func _valid_response_trace(value: Variant) -> bool:
	return value is String and value.length() <= 180 and RegEx.create_from_string("^trace_[a-zA-Z0-9_-]+\\z").search(value) != null

## Creates an error from [param error_code], [param error_message] and [param diagnostics] (detached copy stored in [member details]).
func _init(error_code: String = "", error_message: String = "", diagnostics: Dictionary = {}) -> void:
	code = error_code
	message = error_message
	details = diagnostics.duplicate(true)

## Decodes a wire Dictionary; returns [code]null[/code] when [code]code[/code] is missing or a field has the wrong type.
static func from_wire(value: Variant) -> SdkError:
	if not value is Dictionary or not Fields.strings(value, ["code", "message", "reason"], ["code"]): return null
	if value.has("details") and not value.details is Dictionary: return null
	if value.has("http_status") and not Fields.unsigned(value.http_status): return null
	if value.has("retryable") and not value.retryable is bool: return null
	var issue := SdkError.new(value.code, value.get("message", ""), value.get("details", {}))
	issue.http_status = int(value.get("http_status", 0))
	issue.reason = value.get("reason", "")
	if value.has("retryable"): issue.retryable = value.retryable
	return issue

## Serializes the error to a Dictionary; empty optional fields are omitted.
func to_wire() -> Dictionary:
	var wire := {"code": code, "message": message}
	if not details.is_empty(): wire["details"] = details.duplicate(true)
	if http_status != 0: wire["http_status"] = http_status
	if not reason.is_empty(): wire["reason"] = reason
	if _has_retryable: wire["retryable"] = retryable
	return wire

func _requires_client_relaunch() -> bool:
	return _client_relaunch_confirmed and code == "CLIENT_RELAUNCH_REQUIRED"

## Returns a detached copy.
func copy() -> SdkError:
	var issue := SdkError.new(code, message, details)
	issue.http_status = http_status
	issue.reason = reason
	issue._client_relaunch_confirmed = _client_relaunch_confirmed
	issue._failure_stage = _failure_stage
	issue._origin_http_status = _origin_http_status
	issue._deadline_msec = _deadline_msec
	issue._transport_result = _transport_result
	issue._http_retry_after_ms = _http_retry_after_ms
	issue._local_deadline_missed = _local_deadline_missed
	if _has_retryable: issue.retryable = retryable
	return issue
