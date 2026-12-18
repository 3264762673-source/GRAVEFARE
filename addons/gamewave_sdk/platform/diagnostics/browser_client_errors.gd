extends RefCounted
## Browser exceptions only; Godot's stderr remains owned by Logger.
var _browser: JavaScriptObject

func start(_context: Dictionary = {}) -> void:
	# Browser error capture is unavailable without a fixed platform capability.
	pass

func set_context(context: Dictionary) -> void:
	if _browser != null: _browser.set_context(JSON.stringify(context))

func take() -> Array:
	if _browser == null: return []
	var value: Variant = JSON.parse_string(str(_browser.take()))
	return value if value is Array else []

func stop() -> void:
	if _browser == null: return
	_browser.stop()
	_browser = null
