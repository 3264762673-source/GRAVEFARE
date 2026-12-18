## Shared result interface. Subclasses declare their payload's concrete type.
## A null error is success; an absent asynchronous result is a null result.
class_name SdkResult
extends RefCounted

## HTTP-style status code of the operation; 200 by default, 0 when no HTTP response was received (for example a local failure).
var status_code: int = 200
## Failure detail, or [code]null[/code] on success. Detached copy of the error passed to [method _init].
var error: SdkError
## [code]true[/code] when [member error] is [code]null[/code].
var ok: bool:
	get: return error == null

## Creates a result: [code]SdkResult.new()[/code] is a success (status 200, no error); [code]SdkResult.new(409, SdkError.new("CODE", "text"))[/code] is a failure. A [code]save[/code] hook returns one of these. [param status] is stored as [member status_code]; [param issue] is copied into [member error].
func _init(status: int = 200, issue: SdkError = null) -> void:
	status_code = status
	error = issue.copy() if issue != null else null

## Serializes [code]ok[/code], [code]status_code[/code] and, on failure, [code]error[/code] to a Dictionary.
func to_wire() -> Dictionary:
	var wire := {"ok": ok, "status_code": status_code}
	if error != null: wire["error"] = error.to_wire()
	return wire

## Returns a detached copy with the same status code and error.
func copy() -> SdkResult:
	return SdkResult.new(status_code, error)
