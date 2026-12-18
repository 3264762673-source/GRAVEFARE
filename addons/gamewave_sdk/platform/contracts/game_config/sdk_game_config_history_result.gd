class_name SdkGameConfigHistoryResult
extends SdkResult

var data: Array[GameConfigEditorState.History] = []

func _init(payload: Array[GameConfigEditorState.History] = [], status: int = 200, issue: SdkError = null) -> void:
	super(status, issue)
	if issue == null:
		for item: GameConfigEditorState.History in payload: data.append(item.copy())

static func failure(code: String, message: String, status: int = 400) -> SdkGameConfigHistoryResult:
	return SdkGameConfigHistoryResult.new([], status, SdkError.new(code,message))

func copy() -> SdkGameConfigHistoryResult:
	return SdkGameConfigHistoryResult.new(data,status_code,error)

func to_wire() -> Dictionary:
	var wire := super.to_wire()
	if ok:
		var items: Array[Dictionary] = []
		for item: GameConfigEditorState.History in data:
			items.append({"revision":item.snapshot.revision,"values":item.snapshot.values.duplicate(true),"actor_id":item.actor_id,"created_at":item.created_at})
		wire["data"] = {"items":items}
	return wire
