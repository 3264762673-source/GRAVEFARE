extends Node

signal value_changed(key: StringName)

const TABLE = preload("res://tuning/gameplay.json")
const TABLE_PATH := "res://tuning/gameplay.json"
const MAX_BYTES := 64 * 1024
const MAX_SAFE_INTEGER := 9007199254740991
const POLL_MS := 500
# Godot's JSON parser accepts trailing commas, loose numbers and raw control characters.
const JSON_STRING := r'"(?:[^"\\\x00-\x1f]++|\\.)*+"'
const JSON_NUMBER := r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?(?![.eE0-9])'
const JSON_TOKENS := (
	r'\A(?:[ \t\r\n]++|[{}\[\]:]|,(?![ \t\r\n]*[\]}])|true|false|null|'
	+ JSON_STRING + "|" + JSON_NUMBER + r')*+\z'
)
const TEXT_FIELDS := ["key", "label", "group", "description", "unit"]
const NUMBER_FIELDS := ["min", "max", "step", "default", "value"]

var _fields: Dictionary = {}
var _startup: Dictionary = {}
var _tokens: Dictionary = {}
var _read_tokens: Dictionary = {}
var _states: Dictionary = {}
var _generation := 0
var _revision := ""
var _receipt_path := ""
var _receipt_dirty := false
var _next_poll := 0
var _seen_bytes := PackedByteArray()
var _errors: Dictionary = {}
var _json_tokens: RegEx


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Exported packs use project.binary, even when running a debug template.
	if OS.is_debug_build() and not OS.has_feature("web") and FileAccess.file_exists("res://project.godot"):
		_receipt_path = _local_receipt_path()
	set_process(not _receipt_path.is_empty())
	if _receipt_path.is_empty():
		_accept(TABLE.data, "", true)
	else:
		_json_tokens = RegEx.create_from_string(JSON_TOKENS)
		_poll(true)
		_next_poll = Time.get_ticks_msec() + POLL_MS


func _local_receipt_path() -> String:
	var run_dir := OS.get_environment("GAME_STUDIO_TUNING_RUN_DIR")
	if not run_dir.is_empty():
		return run_dir.path_join("receipt.json")
	var editor_dir := OS.get_environment("GAME_STUDIO_TUNING_EDITOR_DIR")
	if editor_dir.is_empty():
		return ""
	var active := FileAccess.open(editor_dir.path_join("active.json"), FileAccess.READ)
	if active == null:
		return ""
	var pointer: Variant = JSON.parse_string(active.get_as_text())
	if pointer is Dictionary and pointer.get("run") is String:
		var leaf: String = pointer.run
		if leaf.is_valid_filename() and leaf != "." and leaf != "..":
			return editor_dir.path_join(leaf).path_join("%d.json" % OS.get_process_id())
	push_error("GameTuning 无法解析本地试玩目录中的 active.json")
	return ""


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now >= _next_poll:
		_next_poll = now + POLL_MS
		_poll(false)
		_write_receipt()


func _poll(startup: bool) -> void:
	var file := FileAccess.open(TABLE_PATH, FileAccess.READ)
	if file == null:
		_report("table", "无法打开文件（%s）" % error_string(FileAccess.get_open_error()))
		return
	var size := file.get_length()
	if size < 1 or size > MAX_BYTES:
		_report("table", "文件大小应为 1 至 65536 字节")
		return
	var bytes := file.get_buffer(size)
	if bytes.size() != size:
		_report("table", "无法完整读取文件")
		return
	if _seen_bytes == bytes:
		return
	_seen_bytes = bytes
	var source := bytes.get_string_from_utf8()
	if source.to_utf8_buffer() != bytes or _json_tokens.search(source) == null:
		_report("table", "文件包含无效的 UTF-8 或 JSON 记号")
		return
	var json := JSON.new()
	if json.parse(source) != OK:
		_report("table", "第 %d 行解析失败：%s" % [json.get_error_line() + 1, json.get_error_message()])
		return
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	_accept(json.data, hash.finish().hex_encode(), startup)


func _accept(data: Variant, revision: String, startup: bool) -> void:
	if not (
		data is Dictionary and data.size() == 2 and data.get("fields") is Array
		and (data.get("version") is float or data.get("version") is int) and data.version == 1
	):
		_report("table", "需要 version 为 1 且 fields 为数组的数值表")
		return
	var incoming := {}
	for index in data.fields.size():
		var field: Variant = data.fields[index]
		var reason := _validate_field(field)
		if not reason.is_empty():
			var key: Variant = field.get("key", "") if field is Dictionary else ""
			_report("table", "fields[%d] %s：%s" % [index, key, reason])
			return
		var key := StringName(field.key)
		if incoming.has(key):
			_report("table", "参数键重复：%s" % key)
			return
		incoming[key] = field
	_errors.erase("table")
	if startup:
		_startup = incoming
	var tokens := {}
	var states := {}
	var changed: Array[StringName] = []
	for key: StringName in incoming:
		var field: Dictionary = incoming[key]
		var old: Dictionary = _fields.get(key, {})
		if (
			not old.is_empty() and old.value == field.value and old.type == field.type
			and old.apply == field.apply and old.consumer == field.consumer
		):
			tokens[key] = _tokens[key]
			states[key] = _states[key]
			continue
		_generation += 1
		tokens[key] = _generation
		states[key] = "next_use" if field.apply == "next_use" else "read"
		if field.apply == "restart" and (
			not _startup.has(key) or _startup[key].type != field.type
			or _startup[key].value != field.value
		):
			states[key] = "restart"
		else:
			changed.append(key)
	_fields = incoming
	_states = states
	_tokens = tokens
	_revision = revision
	for key in changed:
		value_changed.emit(key)
	_queue_receipt()


func _validate_field(field: Variant) -> String:
	if not field is Dictionary:
		return "参数必须是对象"
	for name in TEXT_FIELDS:
		if not field.get(name) is String:
			return "%s 必须是字符串" % name
	for name in ["key", "label", "group"]:
		if field[name].strip_edges().is_empty():
			return "%s 不能为空" % name
	var key: String = field.key
	var identifier := "_" + key.replace(".", "_").replace("-", "_")
	if not identifier.is_valid_ascii_identifier():
		return "key 包含无效字符"
	if key.begins_with(".") or key.begins_with("-"):
		return "key 开头无效"
	if field.get("type") not in ["integer", "number"]:
		return "type 必须为 integer 或 number"
	if field.get("apply") not in ["live", "next_use", "restart"]:
		return "apply 必须为 live、next_use 或 restart"
	if field.get("consumer") not in ["authority", "client"]:
		return "consumer 必须为 authority 或 client"
	for name in NUMBER_FIELDS:
		var n: Variant = field.get(name)
		if not (n is float or n is int) or not is_finite(n):
			return "%s 必须是有限数值" % name
		if field.type == "integer" and (n != floor(n) or abs(n) > MAX_SAFE_INTEGER):
			return "%s 必须是安全整数" % name
	if field.min > field.max or field.step <= 0:
		return "范围或步长无效"
	for name in ["default", "value"]:
		if field[name] < field.min or field[name] > field.max:
			return "%s 超出范围" % name
	if field.size() != TEXT_FIELDS.size() + NUMBER_FIELDS.size() + 3:
		return "含有未识别的属性"
	return ""


func _value_field(key: StringName, type: String) -> Dictionary:
	var field: Dictionary = _fields.get(key, {})
	if field.get("apply") == "restart":
		field = _startup.get(key, {})
	if field.get("type") != type:
		_read_tokens.erase(key)
		_report("key:" + key, "参数 %s 需要类型 %s，当前为 %s" % [key, type, field.get("type", "未声明")])
		return {}
	_read_tokens[key] = _tokens[key]
	return field


func number_value(key: StringName) -> float:
	return _value_field(key, "number").get("value", 0.0)


func int_value(key: StringName) -> int:
	return int(_value_field(key, "integer").get("value", 0))


func value_token(key: StringName) -> int:
	var token: int = _read_tokens.get(key, 0)
	return token if _tokens.get(key) == token and _states.get(key) != "restart" else 0


func mark_applied(key: StringName, token: int) -> void:
	if token <= 0 or _tokens.get(key) != token or _states[key] in ["applied", "restart"]:
		return
	_states[key] = "applied"
	_queue_receipt()


func _queue_receipt() -> void:
	if not _receipt_path.is_empty() and not _receipt_dirty:
		_receipt_dirty = true
		_write_receipt.call_deferred()


func _write_receipt() -> void:
	if not _receipt_dirty:
		return
	var temp := _receipt_path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		_report("receipt", "无法创建回执：%s" % temp)
		return
	var contents := JSON.stringify({"revision": _revision, "fields": _states})
	var stored := file.store_string(contents)
	file.flush()
	var error := file.get_error()
	file.close()
	if not stored or error != OK:
		_report("receipt", "写入回执失败：%s" % temp)
		return
	error = DirAccess.rename_absolute(temp, _receipt_path)
	if error != OK:
		_report("receipt", "替换回执失败：%s（%s）" % [_receipt_path, error_string(error)])
		return
	_receipt_dirty = false
	_errors.erase("receipt")


func _report(source: String, message: String) -> void:
	if _errors.get(source) != message:
		push_error("GameTuning %s：%s" % [TABLE_PATH, message])
		_errors[source] = message
