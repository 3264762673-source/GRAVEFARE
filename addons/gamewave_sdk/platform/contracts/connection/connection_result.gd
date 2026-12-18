class_name SdkConnectionResult
extends SdkResult

var data: ConnectionContext

func _init(payload: ConnectionContext = null, status: int = 200, issue: SdkError = null) -> void:
	super(status, issue)
	data = payload.copy() if issue == null and payload != null else null
	if error == null and data == null:
		error = SdkError.new("RESULT_PAYLOAD_REQUIRED", "Successful result requires its typed payload")
		status_code = 502

static func failure(code: String, message: String, status: int = 400, details: Dictionary = {}) -> SdkConnectionResult:
	return SdkConnectionResult.new(null, status, SdkError.new(code, message, details))

func to_wire() -> Dictionary:
	var wire := super.to_wire()
	if ok and data != null: wire["data"] = data.to_wire()
	return wire

func copy() -> SdkConnectionResult:
	return SdkConnectionResult.new(data, status_code, error)
