extends Logger
## Captures errors only inside synchronous model callbacks. After Godot returns,
## the caller discards staging before publishing any failed callback output.
var active: bool = false
var failed: bool = false
var detail: String = ""


func _log_error(_function: String, _file: String, _line: int, code: String,
		rationale: String, _editor_notify: bool, error_type: int,
		_script_backtraces: Array[ScriptBacktrace]) -> void:
	if active and error_type != Logger.ERROR_TYPE_WARNING:
		failed = true
		detail = rationale if not rationale.is_empty() else code
