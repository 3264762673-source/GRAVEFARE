class_name SdkGameConfigResult
extends SdkResult

var data: GameConfigSnapshot

func _init(payload: GameConfigSnapshot = null, status: int = 200, issue: SdkError = null) -> void:
	super(status, issue)
	data = payload.copy() if payload != null and issue == null else null
	if data == null and issue == null:
		error = SdkError.new("GAME_CONFIG_RESPONSE_INVALID", "A configuration snapshot is required")
		status_code = 502

static func failure(code: String, message: String, status: int = 400) -> SdkGameConfigResult:
	return SdkGameConfigResult.new(null, status, SdkError.new(code, message))

func copy() -> SdkGameConfigResult:
	return SdkGameConfigResult.new(data, status_code, error)

func to_wire() -> Dictionary:
	var wire := super.to_wire()
	if ok and data != null: wire["data"] = data.to_wire()
	return wire
