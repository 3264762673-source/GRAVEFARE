extends RefCounted

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const RUN_STATE_DIRECTORY := "user://platform_sdk/runs"

# One snapshot per process lifetime, including PID reuse and Web's PID of zero.
# Never adopt another process's snapshot: its exit status is unknown here.
static var _state_path := ""
static var _path_logged := false

static func get_state_path() -> String:
	if _state_path.is_empty():
		var token := Crypto.new().generate_random_bytes(16).hex_encode()
		_state_path = RUN_STATE_DIRECTORY.path_join("%d-%s.json" % [OS.get_process_id(), token])
	return _state_path

static func public_context(context: Dictionary) -> Dictionary:
	return preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_event.gd").public_context(context)

static func read_state() -> Dictionary:
	return _read_snapshot(get_state_path())

static func _read_snapshot(path: String) -> Dictionary:
	var state := _read_file(path)
	return state if not state.is_empty() else _read_file(path + ".bak")

static func _read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) == OK and parser.data is Dictionary:
		return parser.data
	return {}

static func write_state(state: Dictionary) -> bool:
	var path := get_state_path()
	# Keep the user:// scheme so isolated Players route mkdir through Host storage.
	if DirAccess.make_dir_recursive_absolute(RUN_STATE_DIRECTORY) != OK:
		return false
	var temporary := path + ".tmp"
	var safe := state.duplicate(true)
	safe["launch_context"] = public_context(state.get("launch_context", {}))
	var error := _store_json(temporary, safe)
	if error == OK:
		error = _commit_snapshot(temporary, path, OS.get_name() == "Windows")
	if error != OK:
		DirAccess.remove_absolute(temporary)
		return false
	if not _path_logged:
		_path_logged = true
		SdkLog.info("platform", "Run state file: %s" % ProjectSettings.globalize_path(path))
		if OS.get_name() == "Windows":
			SdkLog.info("platform", "Run state recovery file: %s.bak" % ProjectSettings.globalize_path(path))
	return true

static func _store_json(path: String, state: Dictionary) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(state))
	file.flush()
	var error := file.get_error()
	file.close()
	return error

# Windows DirAccess.rename deletes an existing target before MoveFileW. Preserve
# the current snapshot before that window; never alter global FileAccess policy.
# The callable allows the real delete-then-move failure boundaries to be tested.
static func _commit_snapshot(temporary: String, path: String, preserve_previous: bool,
		rename_file: Callable = DirAccess.rename_absolute) -> Error:
	var previous := _read_file(path) if preserve_previous else {}
	if not previous.is_empty():
		var backup := path + ".bak"
		var backup_temporary := backup + ".tmp"
		var error := _store_json(backup_temporary, previous)
		if error == OK:
			error = rename_file.call(backup_temporary, backup)
		if error != OK:
			DirAccess.remove_absolute(backup_temporary)
			return error
	return rename_file.call(temporary, path)

var _events: RefCounted
var _state: Dictionary = {}
var _writer: Callable

func watch(events: RefCounted, state: Dictionary, writer: Callable) -> void:
	close()
	_events = events
	_state = state
	_writer = writer
	_events.event_published.connect(_on_event)

func close() -> void:
	if is_instance_valid(_events) and _events.event_published.is_connected(_on_event):
		_events.event_published.disconnect(_on_event)
	_events = null
	_writer = Callable()
	_state = {}

func _on_event(event: Dictionary) -> void:
	var properties: Dictionary = event.get("properties", {})
	match str(event.get("type", "")):
		"game_stage_changed":
			_state["stage"] = str(properties.get("stage", ""))
		"sdk_state_changed":
			_state["lifecycle_state"] = str(properties.get("state", ""))
		"app_background", "app_foreground":
			_state["background"] = event.type == "app_background"
		_:
			return
	if _writer.is_valid():
		_writer.call(_state)
