## Result whose payload is a JSON object ([member data]) plus the failure detail inherited from [SdkResult]. Check [member SdkResult.ok] first; on failure read [member SdkResult.error].
## Typed domain results extend it (for example [SdkStorageResult], whose [code]record[/code] you should read instead of [member data]).
class_name SdkDataResult
extends SdkResult

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

## The JSON object payload of a successful result; empty on failure. Fixed domain records use result subclasses with concrete payload types.
var data: Dictionary
var _code: int = -1
var _has_code: bool
## Optional integer service code from the wire; [code]-1[/code] when the response had none.
var code: int:
	get: return _code
	set(value):
		_code = value
		_has_code = true
## Optional backend trace identifier for support requests; empty when absent.
var trace_id: String
# Private fallback for unwrapped bodies and responses rejected before trace decoding.
# Never serialized or read from nested business data.
var _origin_trace_id := ""
## Optional result-level message from the wire; the failure text is [member SdkResult.error]'s [member SdkError.message].
var message: String
## Optional result-level status text from the wire; empty when absent. [member SdkResult.status_code] is the numeric status.
var status: String

## Creates a result with a detached copy of [param payload]; a non-null [param issue] makes it a failure.
func _init(payload: Dictionary = {}, status: int = 200, issue: SdkError = null) -> void:
	super(status, issue)
	data = payload.duplicate(true)

## Creates a successful result carrying [param payload].
static func success(payload: Dictionary = {}, status: int = 200) -> SdkDataResult:
	return SdkDataResult.new(payload, status)

## Creates a failed result with an [SdkError] built from [param error_code], [param error_message] and [param details].
static func failure(error_code: String, error_message: String, status: int = 400, details: Dictionary = {}) -> SdkDataResult:
	return SdkDataResult.new({}, status, SdkError.new(error_code, error_message, details))

## Decodes a wire Dictionary; a malformed one yields a [code]RESULT_INVALID[/code] failure.
static func from_wire(value: Variant) -> SdkDataResult:
	if not value is Dictionary or not value.get("ok") is bool:
		return failure("RESULT_INVALID", "Result requires a boolean ok field", 502)
	var status: Variant = value.get("status_code", 200 if value.ok else 400)
	if not Fields.unsigned(status):
		return failure("RESULT_INVALID", "Result status_code must be a nonnegative integer", 502)
	if value.has("data") and not value.data is Dictionary:
		return failure("RESULT_INVALID", "JSON result data must be an object", 502)
	var issue: SdkError
	if not value.ok:
		issue = SdkError.from_wire(value.get("error"))
		if issue == null: return failure("RESULT_INVALID", "Failed result requires a valid error", 502)
	elif value.has("error"):
		return failure("RESULT_INVALID", "Successful result must not contain an error", 502)
	var result := SdkDataResult.new(value.get("data", {}), int(status), issue)
	if value.has("code") and not Fields.integer(value.code):
		return failure("RESULT_INVALID", "Service code must be an integer", 502)
	if not Fields.strings(value, ["trace_id", "message", "status"]):
		return failure("RESULT_INVALID", "Invalid response metadata", 502)
	if value.has("code"): result.code = int(value.code)
	result.trace_id = value.get("trace_id", "")
	result.message = value.get("message", "")
	result.status = value.get("status", "")
	return result

## Decode injected adapter responses once. Already-typed results are detached.
static func normalize(value: Variant) -> SdkDataResult:
	if value is SdkDataResult: return value.copy()
	if value is Dictionary: return from_wire(value) if value.has("ok") else success(value)
	if value == null or (value is Object and not is_instance_valid(value)):
		return failure("EMPTY_RESPONSE", "Service returned no result")
	if value is Object and _is_exception(value):
		var exception: Variant = value.call("get_exception") if value.has_method("get_exception") else null
		var text := "External service request failed"
		var status := 500
		var message: Variant = _exception_field(exception, "message")
		var status_code: Variant = _exception_field(exception, "status_code")
		if message is String and not message.strip_edges().is_empty(): text = message
		if Fields.unsigned(status_code): status = int(status_code)
		return failure("EXTERNAL_SERVICE_ERROR", text, status)
	return failure("UNSUPPORTED_RESPONSE", "Service returned an unrecognized result type")

static func _is_exception(value: Object) -> bool:
	if not value.has_method("is_exception"):
		return false
	var raw: Variant = value.call("is_exception")
	return raw is bool and raw

static func _exception_field(exception: Variant, field: String) -> Variant:
	if exception is Dictionary: return exception.get(field)
	if exception is Object and is_instance_valid(exception):
		for property: Dictionary in exception.get_property_list():
			if property.name == field: return exception.get(field)
	return null

## Serializes the result, including [member data] and optional metadata, to a Dictionary.
func to_wire() -> Dictionary:
	var wire := super.to_wire()
	if ok or not data.is_empty(): wire["data"] = data.duplicate(true)
	if _has_code: wire["code"] = code
	if not trace_id.is_empty(): wire["trace_id"] = trace_id
	if not message.is_empty(): wire["message"] = message
	if not status.is_empty(): wire["status"] = status
	return wire

func _response_trace() -> String:
	return trace_id if not trace_id.is_empty() else _origin_trace_id

## Returns a detached copy including its error.
func copy() -> SdkDataResult:
	var result := SdkDataResult.new(data, status_code, error)
	if _has_code: result.code = code
	result.trace_id = trace_id
	result._origin_trace_id = _origin_trace_id
	result.message = message
	result.status = status
	return result
