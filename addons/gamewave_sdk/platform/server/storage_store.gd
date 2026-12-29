extends RefCounted

## Legacy update transforms still receive Dictionary records. Player-scoped
## data handles use typed records; all returned envelopes remain compatible.
var _owner: Node
var _name := ""
func _init(owner: Node, store_name: String) -> void:
	_owner = owner
	_name = store_name
func get_entry(key: String, visit_id: String = "") -> SdkStorageResult:
	return _typed(await _owner.read_entry(_name, key, visit_id)) if not visit_id.is_empty() else _typed(await _owner.read_entry(_name, key))
func set_entry(key: String, value: Variant) -> SdkStorageResult:
	return _typed(await _owner.write_entry(_name, key, value), true)
func delete(key: String) -> SdkStorageResult:
	return _typed(await _owner.delete_entry(_name, key), true)
func update(key: String, transform: Callable, guard: Callable = Callable(), visit_id: String = "") -> SdkStorageResult:
	var options := {"world_visit_id": visit_id} if not visit_id.is_empty() else {}
	if _owner.has_method("_update_from_store"):
		return _typed(await _owner._update_from_store(_name, key, transform, options, guard), true)
	return _typed(await _owner.update_entry(_name, key, transform, options, guard), true)
func resolve_write(key: String, operation_id: String, attempt_id: String, replay_guard: Callable = Callable()) -> SdkStorageResult:
	return _typed(await _owner.resolve_write(_name, key, operation_id, attempt_id, replay_guard), true)

## Queries a receipt without replaying its mutation or changing pending writes.
## Backend authority still applies when the original process no longer exists.
func query_write(key: String, operation_id: String, attempt_id: String) -> SdkStorageReceiptResult:
	return await _owner.query_write(_name, key, operation_id, attempt_id)

func _typed(reply: Variant, mutation := false) -> SdkStorageResult:
	if reply is SdkDataResult: return SdkStorageResult.from_data(reply, mutation)
	return SdkStorageResult.failure_result("OUTCOME_UNKNOWN" if mutation else "STORAGE_RESULT_INVALID", "Storage provider returned an invalid result", 0 if mutation else 502)

## Query only this Store. Prefixes are literal; scalar value sorting requires a type.
func list_entries(options: Dictionary = {}) -> SdkStorageListResult:
	var detached := options.duplicate(true)
	var reply: SdkDataResult = await _owner.list_entries(_name, detached)
	return SdkStorageListResult.from_data(reply, detached)
