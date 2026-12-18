class_name SdkWorldEntryResult
extends SdkResult

var data: WorldEntryTarget

func _init(payload: WorldEntryTarget = null, status: int = 200, issue: SdkError = null) -> void:
	super(status, issue)
	data = payload.copy() if issue == null and payload != null else null
	if error == null and (data == null or data.game_id.strip_edges().is_empty() \
			or data.release_id.strip_edges().is_empty() or data.world_shard_id.strip_edges().is_empty()):
		data = null
		error = SdkError.new("RESULT_PAYLOAD_REQUIRED", "Successful result requires a valid World entry target")
		status_code = 502

static func failure(code: String, message: String, status: int = 400, details: Dictionary = {}) -> SdkWorldEntryResult:
	return SdkWorldEntryResult.new(null, status, SdkError.new(code, message, details))

func to_wire() -> Dictionary:
	var wire := super.to_wire()
	if ok and data != null: wire["data"] = data.to_wire()
	return wire

func copy() -> SdkWorldEntryResult:
	return SdkWorldEntryResult.new(data, status_code, error)
