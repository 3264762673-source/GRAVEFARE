extends RefCounted

var _owner: Node
var _name: String
func _init(owner: Node, board_name: String) -> void:
	_owner = owner
	_name = board_name
func get_entry(key: String) -> SdkLeaderboardResult:
	return _entry_result(await _owner.read_entry(_name, key), key)
func set_entry(key: String, value: Variant, options: Dictionary = {}) -> SdkLeaderboardResult:
	return _entry_result(await _owner.set_score(_name, key, value, options), key)
func update(key: String, transform: Callable, options: Dictionary = {}) -> SdkLeaderboardResult:
	if not transform.is_valid(): return SdkLeaderboardResult.from_data(SdkDataResult.failure("INVALID_TRANSFORM", "Transform must be callable"))
	var convert := func(raw: Dictionary) -> Variant: return transform.call(SdkLeaderboardRecord.from_wire(raw))
	return _entry_result(await _owner.update_score(_name, key, convert, options), key)
func delete(key: String) -> SdkLeaderboardResult:
	return _entry_result(await _owner.delete_entry(_name, key), key)
func resolve_write(key: String, operation_id: String, attempt_id: String) -> SdkLeaderboardResult:
	return _entry_result(await _owner.resolve_write(_name, key, operation_id, attempt_id), key)
func get_sorted(ascending: bool = false, page_size: int = 20, min_value: Variant = null, max_value: Variant = null, cursor: String = "") -> SdkLeaderboardResult:
	return SdkLeaderboardResult.from_data(await _owner.sorted(_name, ascending, page_size, min_value, max_value, cursor))

func _entry_result(raw: SdkDataResult, key: String) -> SdkLeaderboardResult:
	var result := SdkLeaderboardResult.from_data(raw)
	if result.record != null: result.record.key = key
	return result
