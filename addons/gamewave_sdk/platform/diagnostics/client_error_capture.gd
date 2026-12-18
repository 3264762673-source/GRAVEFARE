extends Logger
## Thread-safe, bounded observation only. The Platform owner drains on the main
## thread; no signals, stdout, HTTP or gameplay decisions run inside Logger.
const EVENT := "gamewave.client_error"
const LIMIT := 32
const WINDOW_MS := 10000
const TEXT_LIMIT := 512
static var _registry_mutex := Mutex.new()
static var _current: WeakRef

## Published on the main thread, copied under the collector mutex, and never
## read back from a live Platform owner inside a Logger callback.
class Scope extends RefCounted:
	var game_id: String
	var session_id: String
	var release_id: String
	var tags: Dictionary

	func _init(context: Dictionary = {}) -> void:
		game_id = str(context.get("game_id", ""))
		session_id = str(context.get("session_id", ""))
		release_id = str(context.get("release_id", ""))
		tags = context.get("tags", {}).duplicate(true)

	func matches(other: Scope) -> bool:
		return game_id == other.game_id and session_id == other.session_id and release_id == other.release_id and tags == other.tags

	func to_context() -> Dictionary:
		return {"game_id": game_id, "session_id": session_id, "release_id": release_id, "tags": tags.duplicate(true)}

class Record extends RefCounted:
	var origin := "godot"
	var kind := "engine"
	var message := ""
	var file := ""
	var function := ""
	var line := 0
	var timestamp_ms := 0
	var monotonic_ms := 0
	var occurrences := 1
	var dropped_errors := 0
	var scope: Scope

	func to_wire() -> Dictionary:
		return {"event_name": EVENT, "timestamp_ms": timestamp_ms,
			"monotonic_ms": monotonic_ms, "level": "ERROR", "component": "client",
			"payload": {"origin": origin, "error_type": kind, "message": message,
				"file": file, "function": function, "line": line, "occurrences": occurrences, "dropped_errors": dropped_errors}}

var _mutex := Mutex.new()
var _pending: Array[Record] = []
var _scope := Scope.new()
var _active := false
var _submitting := false
var _window_ms := 0
var _admitted := 0
var _dropped := 0

func set_scope(value: Scope) -> bool:
	var detached := Scope.new(value.to_context())
	_mutex.lock()
	var changed := not _scope.matches(detached)
	if changed: _scope = detached
	_mutex.unlock()
	return changed

func start() -> void:
	_mutex.lock()
	_active = true
	_mutex.unlock()
	_registry_mutex.lock()
	_current = weakref(self)
	_registry_mutex.unlock()
	OS.add_logger(self)

func stop() -> void:
	_mutex.lock()
	_active = false
	_pending.clear()
	_mutex.unlock()
	_registry_mutex.lock()
	if _current != null and _current.get_ref() == self: _current = null
	_registry_mutex.unlock()
	OS.remove_logger(self)

## OFF suppresses the console call, but SDK failures still enter telemetry.
static func filtered_sdk_error(component: String, message: String) -> void:
	_registry_mutex.lock()
	var capture: Logger = _current.get_ref() if _current != null else null
	_registry_mutex.unlock()
	if capture != null: capture.call("observe", "sdk", "sdk", "[%s] %s" % [component, message])

func _log_error(function: String, file: String, line: int, code: String,
		rationale: String, _editor_notify: bool, error_type: int,
		_script_backtraces: Array[ScriptBacktrace]) -> void:
	if error_type == Logger.ERROR_TYPE_WARNING: return
	var kind := "script" if error_type == Logger.ERROR_TYPE_SCRIPT else "shader" if error_type == Logger.ERROR_TYPE_SHADER else "engine"
	observe("godot", kind, rationale if not rationale.is_empty() else code, file, function, line)

func observe(origin: String, kind: String, message: String, file: String = "", function: String = "", line: int = 0, scope_override: Scope = null) -> void:
	_mutex.lock()
	if not _active or _submitting:
		_mutex.unlock()
		return
	var now := Time.get_ticks_msec()
	if now - _window_ms >= WINDOW_MS:
		_window_ms = now
		_admitted = 0
	# Redact before retaining, deduplicating, or uploading free-form engine text.
	var clean := redact(message)
	var clean_file := redact(file)
	var scope := _scope if scope_override == null else Scope.new(scope_override.to_context())
	for record in _pending:
		if record.origin == origin and record.kind == kind and record.message == clean and record.file == clean_file and record.line == line and record.scope.matches(scope):
			record.occurrences = mini(record.occurrences + 1, 1000000)
			_mutex.unlock()
			return
	if _pending.size() >= LIMIT or _admitted >= LIMIT:
		_dropped += 1
		_mutex.unlock()
		return
	var record := Record.new()
	record.scope = scope
	record.origin = origin
	record.kind = kind
	record.message = clean
	record.file = clean_file
	record.function = redact(function)
	record.line = line
	record.timestamp_ms = int(Time.get_unix_time_from_system() * 1000.0)
	record.monotonic_ms = now
	_pending.append(record)
	_admitted += 1
	_mutex.unlock()

func take() -> Array[Record]:
	_mutex.lock()
	var result := _pending
	_pending = []
	if not result.is_empty(): result[0].dropped_errors = _dropped
	_dropped = 0
	_mutex.unlock()
	return result

func submitting(value: bool) -> void:
	_mutex.lock()
	_submitting = value
	_mutex.unlock()

static func redact(value: String) -> String:
	# Sensitive assignments and auth schemes redact the entire suffix: guessing
	# a value boundary at spaces, quotes or semicolons can disclose credentials.
	var result := value
	result = _replace(result, "(?i)(https?://[^\\s?#]+)[?#][^\\s]*", "$1[redacted]")
	result = _replace(result, "(?i)(https?://)[^/\\s@]+@", "$1[redacted]@")
	result = _replace(result, "(?i)([a-z0-9_.-]*(?:token|secret|password|ticket|cookie|credential|authorization|api[_-]?key)[a-z0-9_.-]*[\"\\']?\\s*[:=]\\s*)[\\s\\S]*", "$1[redacted]")
	result = _replace(result, "(?i)(\\b(?:bearer|basic)\\s+)[\\s\\S]*", "$1[redacted]")
	result = _replace(result, "eyJ[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+", "[redacted]")
	return result.left(TEXT_LIMIT)

static func _replace(value: String, pattern: String, replacement: String) -> String:
	var regex := RegEx.new()
	if regex.compile(pattern) != OK: return "[redacted]"
	return regex.sub(value, replacement, true)
