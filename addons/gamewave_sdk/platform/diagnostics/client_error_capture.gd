extends Logger
## Thread-safe, bounded observation only. The Platform owner drains on the main
## thread; no signals, stdout, HTTP or gameplay decisions run inside Logger.
const EVENT := "gamewave.client_error"
const LIMIT := 32
const DIAGNOSTIC_LIMIT := 16
const WINDOW_MS := 10000
const TEXT_LIMIT := 512
const LEVELS := ["ERROR", "WARN", "INFO", "DEBUG", "TRACE"]
const MAX_DETAIL_FIELDS := 24
const SENSITIVE_DETAIL_KEYS := [
	"authorization",
	"cookie",
	"secret",
	"ticket",
	"token",
	"password",
	"credential",
	"api_key",
	"apikey",
]
static var _registry_mutex := Mutex.new()
static var _current: WeakRef

## Published on the main thread, copied under the collector mutex, and never
## read back from a live Platform owner inside a Logger callback.
class Scope extends RefCounted:
	var game_id: String
	var session_id: String
	var release_id: String
	var tags: Dictionary
	# Internal launch, identity and playtime provenance for deferred capture
	# and dispatch fencing. Never serialized into wire context or payload.
	var provenance_tracked := false
	var channel_generation := -1
	var entry_context_generation := -1
	var entry_identity_generation := -1
	var entry_subject := ""
	var account_bound := false
	var playtime_owner := ""
	var play_session_id := ""

	func _init(context: Dictionary = {}) -> void:
		game_id = str(context.get("game_id", ""))
		session_id = str(context.get("session_id", ""))
		release_id = str(context.get("release_id", ""))
		tags = context.get("tags", {}).duplicate(true)

	func copy() -> Scope:
		var detached := Scope.new(to_context())
		detached.provenance_tracked = provenance_tracked
		detached.channel_generation = channel_generation
		detached.entry_context_generation = entry_context_generation
		detached.entry_identity_generation = entry_identity_generation
		detached.entry_subject = entry_subject
		detached.account_bound = account_bound
		detached.playtime_owner = playtime_owner
		detached.play_session_id = play_session_id
		return detached

	func matches(other: Scope) -> bool:
		return game_id == other.game_id and session_id == other.session_id and release_id == other.release_id and tags == other.tags \
			and provenance_tracked == other.provenance_tracked \
			and channel_generation == other.channel_generation \
			and entry_context_generation == other.entry_context_generation \
			and entry_identity_generation == other.entry_identity_generation \
			and entry_subject == other.entry_subject \
			and account_bound == other.account_bound \
			and playtime_owner == other.playtime_owner \
			and play_session_id == other.play_session_id

	func to_context() -> Dictionary:
		return {"game_id": game_id, "session_id": session_id, "release_id": release_id, "tags": tags.duplicate(true)}

class Record extends RefCounted:
	var origin := "godot"
	var kind := "engine"
	var message := ""
	var file := ""
	var function := ""
	var line := 0
	var level := "ERROR"
	var component := ""
	var details: Dictionary = {}
	var timestamp_ms := 0
	var monotonic_ms := 0
	var occurrences := 1
	var dropped_errors := 0
	var scope: Scope

	func to_wire() -> Dictionary:
		var payload := {"origin": origin, "error_type": kind, "message": message,
			"file": file, "function": function, "line": line, "occurrences": occurrences, "dropped_errors": dropped_errors}
		if not component.is_empty():
			payload["component"] = component
		for key: String in details:
			if not payload.has(key):
				payload[key] = details[key]
		return {"event_name": EVENT, "timestamp_ms": timestamp_ms,
			"monotonic_ms": monotonic_ms, "level": level, "component": component if not component.is_empty() else "client",
			"payload": payload}

var _mutex := Mutex.new()
var _pending: Array[Record] = []
var _diag_pending: Array[Record] = []
var _scope := Scope.new()
var _active := false
var _submitting_depth := 0
var _submitting_thread_id := 0
var _window_ms := 0
var _admitted := 0
var _dropped := 0
var _diag_window_ms := 0
var _diag_admitted := 0
var _diag_dropped := 0

func set_scope(value: Scope) -> bool:
	var detached := value.copy()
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
	_diag_pending.clear()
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
	var caller_thread := OS.get_thread_caller_id()
	_mutex.lock()
	if not _active or (_submitting_depth > 0 and _submitting_thread_id == caller_thread):
		_mutex.unlock()
		return
	var now := Time.get_ticks_msec()
	if now - _window_ms >= WINDOW_MS:
		_window_ms = now
		_admitted = 0
	# Redact before retaining, deduplicating, or uploading free-form engine text.
	var clean := redact(message)
	var clean_file := redact(file)
	var scope := _scope if scope_override == null else scope_override.copy()
	for record in _pending:
		if record.origin == origin and record.kind == kind and record.message == clean and record.file == clean_file and record.line == line and record.level == "ERROR" and record.component.is_empty() and record.details.is_empty() and record.scope.matches(scope):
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

func observe_structured(origin: String, kind: String, message: String, level: String = "ERROR",
		component: String = "", details: Dictionary = {}, scope_override: Scope = null) -> bool:
	var clean_level := level.to_upper() if level.to_upper() in LEVELS else "ERROR"
	var clean_component := redact(component).left(64)
	var clean := redact(message)
	var clean_details := _sanitize_details(details)
	var clean_origin := redact(origin).left(64)
	var clean_kind := redact(kind).left(64)
	var is_error := clean_level == "ERROR"
	var caller_thread := OS.get_thread_caller_id()
	_mutex.lock()
	if not _active or (_submitting_depth > 0 and _submitting_thread_id == caller_thread):
		_mutex.unlock()
		return false
	var now := Time.get_ticks_msec()
	var scope := _scope if scope_override == null else scope_override.copy()
	if is_error:
		if now - _window_ms >= WINDOW_MS:
			_window_ms = now
			_admitted = 0
		for record in _pending:
			if record.origin == clean_origin and record.kind == clean_kind and record.message == clean and record.file.is_empty() and record.line == 0 and record.level == clean_level and record.component == clean_component and record.details == clean_details and record.scope.matches(scope):
				record.occurrences = mini(record.occurrences + 1, 1000000)
				_mutex.unlock()
				return true
		if _pending.size() >= LIMIT or _admitted >= LIMIT:
			_dropped += 1
			_mutex.unlock()
			return false
	else:
		if now - _diag_window_ms >= WINDOW_MS:
			_diag_window_ms = now
			_diag_admitted = 0
		for record in _diag_pending:
			if record.origin == clean_origin and record.kind == clean_kind and record.message == clean and record.file.is_empty() and record.line == 0 and record.level == clean_level and record.component == clean_component and record.details == clean_details and record.scope.matches(scope):
				record.occurrences = mini(record.occurrences + 1, 1000000)
				_mutex.unlock()
				return true
		if _diag_pending.size() >= DIAGNOSTIC_LIMIT or _diag_admitted >= DIAGNOSTIC_LIMIT:
			_diag_dropped += 1
			_mutex.unlock()
			return false
	var record := Record.new()
	record.scope = scope
	record.origin = clean_origin
	record.kind = clean_kind
	record.message = clean
	record.level = clean_level
	record.component = clean_component
	record.details = clean_details
	record.timestamp_ms = int(Time.get_unix_time_from_system() * 1000.0)
	record.monotonic_ms = now
	if is_error:
		_pending.append(record)
		_admitted += 1
	else:
		_diag_pending.append(record)
		_diag_admitted += 1
	_mutex.unlock()
	return true

static func build_structured_wire(origin: String, kind: String, message: String, level: String = "ERROR",
		component: String = "", details: Dictionary = {}) -> Dictionary:
	var record := Record.new()
	record.origin = redact(origin).left(64)
	record.kind = redact(kind).left(64)
	record.message = redact(message)
	record.level = level.to_upper() if level.to_upper() in LEVELS else "ERROR"
	record.component = redact(component).left(64)
	record.details = _sanitize_details(details)
	record.timestamp_ms = int(Time.get_unix_time_from_system() * 1000.0)
	record.monotonic_ms = Time.get_ticks_msec()
	return record.to_wire()

static func _sanitize_details(raw: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in raw:
		if out.size() >= MAX_DETAIL_FIELDS:
			break
		if not (key is String or key is StringName):
			continue
		var name := str(key).strip_edges().left(64)
		if name.is_empty() or _is_sensitive_key(name):
			continue
		var value: Variant = raw[key]
		if value is String or value is StringName:
			out[name] = redact(str(value))
		elif value is int or value is bool:
			out[name] = value
		elif value is float and is_finite(value):
			out[name] = value
	return out

static func _is_sensitive_key(key: String) -> bool:
	var lowered := key.to_lower()
	for part: String in SENSITIVE_DETAIL_KEYS:
		if lowered.contains(part):
			return true
	return false

func take() -> Array[Record]:
	_mutex.lock()
	var errors := _pending
	_pending = []
	if not errors.is_empty():
		errors[0].dropped_errors = _dropped
		_dropped = 0
	var diagnostics := _diag_pending
	_diag_pending = []
	if not diagnostics.is_empty():
		diagnostics[0].dropped_errors = _diag_dropped
		_diag_dropped = 0
	_mutex.unlock()
	if diagnostics.is_empty():
		return errors
	if errors.is_empty():
		return diagnostics
	var combined: Array[Record] = []
	combined.append_array(errors)
	combined.append_array(diagnostics)
	return combined

func has_pending_errors() -> bool:
	_mutex.lock()
	var pending := _active and not _pending.is_empty()
	_mutex.unlock()
	return pending


func requeue_errors(records: Array[Record]) -> void:
	if records.is_empty():
		return
	_mutex.lock()
	if not _active:
		_mutex.unlock()
		return
	if records[0].dropped_errors > 0:
		_dropped += records[0].dropped_errors
		records[0].dropped_errors = 0
	var merged: Array[Record] = []
	for record: Record in records:
		if merged.size() >= LIMIT:
			_dropped += 1
			continue
		merged.append(record)
	for existing: Record in _pending:
		if merged.size() >= LIMIT:
			_dropped += 1
			continue
		merged.append(existing)
	_pending = merged
	_mutex.unlock()


func submitting(value: bool) -> void:
	var caller_thread := OS.get_thread_caller_id()
	_mutex.lock()
	if value:
		if _submitting_depth == 0:
			_submitting_thread_id = caller_thread
		if _submitting_thread_id == caller_thread:
			_submitting_depth += 1
	elif _submitting_depth > 0 and _submitting_thread_id == caller_thread:
		_submitting_depth -= 1
		if _submitting_depth == 0:
			_submitting_thread_id = 0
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
