extends RefCounted

static func normalize_response(parsed: Dictionary, response_code: int) -> SdkDataResult:
	if parsed.has("code"):
		var service_code: Variant = parsed.code
		var result := {
			"ok": response_code >= 200 and response_code < 300 and (service_code is int or service_code is float) and service_code == 0,
			"status_code": response_code,
			"code": service_code,
			"trace_id": parsed.get("trace_id", ""),
			"message": parsed.get("message", ""),
		}
		if result["ok"]:
			result["data"] = _dictionary_or_wrapped(parsed.get("data", {}))
			return SdkDataResult.from_wire(result)
		var data := _dictionary_or_wrapped(parsed.get("data", {}))
		var error_code := str(data.get("reason", parsed.get("message", "SERVICE_ERROR")))
		result["data"] = data
		result["error"] = {
			"code": error_code,
			"message": str(parsed.get("message", error_code)),
			"details": data,
		}
		return SdkDataResult.from_wire(result)
	var succeeded := response_code >= 200 and response_code < 300
	# Some endpoints (including telemetry ingest) return an unwrapped JSON body.
	if not parsed.has("ok") and not parsed.has("data") and not parsed.has("error"):
		return SdkDataResult.success(parsed, response_code) if succeeded else SdkDataResult.failure("HTTP_ERROR", str(parsed.get("message", "HTTP request failed")), response_code, parsed)
	var envelope := parsed.duplicate(true)
	envelope["status_code"] = response_code
	if not envelope.has("ok"): envelope["ok"] = succeeded
	if not succeeded: envelope["ok"] = false
	return SdkDataResult.from_wire(envelope)

static func _dictionary_or_wrapped(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value.duplicate(true)
	return {"value": value}
