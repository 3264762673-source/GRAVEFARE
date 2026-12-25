extends Logger
## Captures errors only inside synchronous model callbacks. After Godot returns,
## the caller discards staging before publishing any failed callback output.
var active: bool = false
var failed: bool = false
var detail: String = ""


func _log_error(_function: String, _file: String, _line: int, code: String,
		rationale: String, _editor_notify: bool, error_type: int,
		_script_backtraces: Array[ScriptBacktrace]) -> void:
	# OS loggers also run on worker threads. Only the main thread owns this state.
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	if active and error_type != Logger.ERROR_TYPE_WARNING:
		failed = true
		detail = rationale if not rationale.is_empty() else code
