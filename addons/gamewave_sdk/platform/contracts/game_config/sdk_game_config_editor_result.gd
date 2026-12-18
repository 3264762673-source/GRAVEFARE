class_name SdkGameConfigEditorResult
extends SdkResult

var data: GameConfigEditorState

func _init(payload: GameConfigEditorState = null, status: int = 200, issue: SdkError = null) -> void:
	super(status, issue)
	data = payload.copy() if payload != null and issue == null else null
	if data == null and issue == null:
		error = SdkError.new("GAME_CONFIG_RESPONSE_INVALID", "A configuration editor state is required")
		status_code = 502

static func failure(code: String, message: String, status: int = 400) -> SdkGameConfigEditorResult:
	return SdkGameConfigEditorResult.new(null, status, SdkError.new(code, message))

func copy() -> SdkGameConfigEditorResult:
	return SdkGameConfigEditorResult.new(data, status_code, error)

func to_wire() -> Dictionary:
	var wire := super.to_wire()
	if ok and data != null: wire["data"] = data.to_wire()
	return wire
