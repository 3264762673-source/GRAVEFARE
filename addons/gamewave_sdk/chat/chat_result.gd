## Result of [method ChatClient.send] and of the server-side announce call: success means the server accepted the message, not delivery to every recipient.
class_name ChatResult
extends RefCounted

## True if the server accepted the message.
var ok := false
## Failure cause when [member ok] is false, otherwise [code]null[/code].
var error: SdkError
## Identifier of the accepted message; empty on failure.
var message_id := ""

## Creates a successful result for message [param id].
static func success(id: String) -> ChatResult:
	var result := ChatResult.new()
	result.ok = true
	result.message_id = id
	return result

## Creates a failed result with [param code] and [param message].
static func failure(code: String, message: String) -> ChatResult:
	var result := ChatResult.new()
	result.error = SdkError.new(code, message)
	return result

## Serializes to a plain Dictionary.
func to_wire() -> Dictionary:
	return {"ok": ok, "message_id": message_id, "code": error.code if error != null else "", "message": error.message if error != null else ""}

## Validates and parses a wire value. Returns [code]null[/code] if it is malformed.
static func from_wire(value: Variant) -> ChatResult:
	if not value is Dictionary or not value.get("ok") is bool or not value.get("message_id") is String \
			or not value.get("code") is String or value.code.length() > 64 or not value.get("message") is String or value.message.length() > 256: return null
	if value.ok:
		return success(value.message_id) if ChatScope.identifier(value.message_id) and value.code.is_empty() else null
	return failure(value.code, value.message) if not value.code.is_empty() and value.message_id.is_empty() else null

## Returns an independent copy.
func copy() -> ChatResult:
	return from_wire(to_wire())
