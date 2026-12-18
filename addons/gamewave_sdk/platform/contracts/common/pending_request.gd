extends RefCounted

signal finished(value: SdkDataResult)

var _result: SdkDataResult
var result: SdkDataResult:
	get: return _result.copy() if _result != null else null

func complete(value: SdkDataResult) -> void:
	if _result != null: return
	_result = value.copy()
	finished.emit(_result.copy())
