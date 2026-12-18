extends RefCounted
## V2 tuning reader (group "V2 突围战" in res://tuning/gameplay.json, edited live from the Studio
## playtest toolbar's 数值调试 panel). Returns `fallback` for keys the table does not declare: the
## generated GameTuning returns 0 for unknown keys (AGENTS.md pitfall), which would zero gameplay.

static var _keys: Dictionary = {}
static var _loaded: bool = false


static func number(from: Node, key: StringName, fallback: float) -> float:
	if from == null or not from.is_inside_tree():
		return fallback
	var tuning: Node = from.get_node_or_null(^"/root/GameTuning")
	if tuning == null or not tuning.has_method(&"number_value") or not _declares(key):
		return fallback
	var integer := _is_integer(key)
	var v: Variant = tuning.call(&"int_value" if integer else &"number_value", key)
	if typeof(v) != TYPE_FLOAT and typeof(v) != TYPE_INT:
		return fallback
	if tuning.has_method(&"value_token") and tuning.has_method(&"mark_applied"):
		tuning.call(&"mark_applied", key, tuning.call(&"value_token", key))
	return float(v)


static func _declares(key: StringName) -> bool:
	_load()
	return _keys.has(key)


static func _is_integer(key: StringName) -> bool:
	_load()
	return String(_keys.get(key, "")) == "integer"


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if not ResourceLoader.exists("res://tuning/gameplay.json"):
		return
	var table: JSON = load("res://tuning/gameplay.json") as JSON
	if table == null or not (table.data is Dictionary):
		return
	var fields: Variant = (table.data as Dictionary).get("fields")
	if fields is Array:
		for field: Variant in fields as Array:
			if field is Dictionary and (field as Dictionary).has("key"):
				_keys[StringName(str((field as Dictionary)["key"]))] = str((field as Dictionary).get("type", "number"))
