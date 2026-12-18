class_name SdkMatchResult
extends SdkResult

## Durable terminal evidence, without a runtime incarnation. A successful null data means no terminal result yet.
var data: MatchReceipt
func _init(value: MatchReceipt = null, status: int = 200, issue: SdkError = null) -> void:
	if issue == null and value != null and not value.is_valid():
		issue = SdkError.new("MATCH_RESULT_INVALID", "Invalid terminal Match receipt")
		status = 502
	super(status, issue)
	data = value.copy() if value != null and issue == null else null
func copy() -> SdkMatchResult:
	return SdkMatchResult.new(data, status_code, error)
static func failure(code: String, message: String, status: int = 400) -> SdkMatchResult:
	return SdkMatchResult.new(null, status, SdkError.new(code, message))

func to_wire() -> Dictionary:
	var wire := super.to_wire()
	wire["data"] = data.to_wire() if data != null else null
	return wire
