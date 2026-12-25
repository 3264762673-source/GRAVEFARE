## Local canonical JSON capacity check. Measures the same value encoding used by
## Storage writes; it does not read a record, reserve space or send a request.
class_name SdkStorageSize
extends SdkResult

const Json := preload("res://addons/gamewave_sdk/platform/contracts/storage/storage_json.gd")
## Value byte threshold above which writes log a rate-limited soft warning.
const SOFT_WARN_BYTES := Json.SOFT_WARN_BYTES

## Encoded UTF-8 bytes, or -1 when the value is not valid Storage JSON.
var actual_bytes: int = -1
## Maximum encoded bytes per Storage value.
var limit_bytes: int = Json.VALUE_LIMIT_BYTES
## Remaining bytes, possibly negative; -1 when measurement was unavailable.
var remaining_bytes: int:
	get: return limit_bytes - actual_bytes if actual_bytes >= 0 else -1

## Checks a candidate value without IO. Oversize JSON returns
## [code]VALUE_TOO_LARGE[/code] with the measured size; other invalid JSON returns
## [code]INVALID_ARGUMENT[/code]. Top-level null is not a storable value.
static func measure(value: Variant) -> SdkStorageSize:
	var result := SdkStorageSize.new(0)
	if value == null:
		result.error = SdkError.new("INVALID_ARGUMENT", "Top-level null cannot be stored; use delete")
		return result
	var encoded := Json.encode(value)
	if encoded.ok:
		result.actual_bytes = str(encoded.data.text).to_utf8_buffer().size()
	else:
		result.error = encoded.error.copy()
		if encoded.error.code == "VALUE_TOO_LARGE":
			result.actual_bytes = encoded.error.details.actual_bytes
	return result

## Returns a detached copy of the measurement and error.
func copy() -> SdkStorageSize:
	var result := SdkStorageSize.new(status_code, error)
	result.actual_bytes = actual_bytes
	result.limit_bytes = limit_bytes
	return result
