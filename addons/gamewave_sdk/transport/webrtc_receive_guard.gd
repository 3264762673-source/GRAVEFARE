extends Logger
## Internal connection-owned latch for a confirmed WebRTC receive-ring loss.
## Logger callbacks only set bounded state under a mutex. The transport consumes
## it on the main thread; telemetry availability never decides session integrity.
var _mutex := Mutex.new()
var _active := false
var _overflow := false

func start() -> void:
	_mutex.lock()
	if _active:
		_mutex.unlock()
		return
	_active = true
	_mutex.unlock()
	OS.add_logger(self)

func stop() -> void:
	_mutex.lock()
	if not _active:
		_mutex.unlock()
		return
	_active = false
	_overflow = false
	_mutex.unlock()
	OS.remove_logger(self)

func _log_error(function: String, file: String, _line: int, _code: String,
		rationale: String, _editor_notify: bool, error_type: int,
		_script_backtraces: Array[ScriptBacktrace]) -> void:
	# Ordinary game text or unrelated native errors cannot retire a connection.
	if error_type != Logger.ERROR_TYPE_ERROR or function != "_on_message" \
			or not file.ends_with("modules/webrtc/webrtc_data_channel_js.cpp") \
			or rationale != "Buffer full! Dropping data.": return
	_mutex.lock()
	if _active: _overflow = true
	_mutex.unlock()

func pending() -> bool:
	_mutex.lock()
	var result := _active and _overflow
	_mutex.unlock()
	return result

func take() -> bool:
	_mutex.lock()
	var result := _active and _overflow
	_overflow = false
	_mutex.unlock()
	return result
