class_name SdkConnectPlanResult
extends SdkResult

var data: ConnectPlan

func _init(payload: ConnectPlan = null, status: int = 200, issue: SdkError = null) -> void:
	super(status, issue)
	if error == null and payload != null and not payload.is_valid():
		error = SdkError.new("RESULT_INVALID", "ConnectPlan has an invalid status, revision or missing record")
		status_code = 502
	data = payload.copy() if error == null and payload != null else null
	if error == null and data == null:
		error = SdkError.new("RESULT_PAYLOAD_REQUIRED", "Successful result requires its typed payload")
		status_code = 502

static func failure(code: String, message: String, status: int = 400, details: Dictionary = {}) -> SdkConnectPlanResult:
	return SdkConnectPlanResult.new(null, status, SdkError.new(code, message, details))

func to_wire() -> Dictionary:
	var wire := super.to_wire()
	if ok and data != null: wire["data"] = data.to_wire()
	return wire

func copy() -> SdkConnectPlanResult:
	return SdkConnectPlanResult.new(data, status_code, error)
