class_name GameWaveLog
extends RefCounted
## Godot-only output policy shared by SDK components. It owns no session state,
## telemetry queue or gameplay decision. Project settings are read at each call
## so a local diagnostic session can change verbosity without restarting.

const ClientErrors := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_capture.gd")
const SnapshotStdout := preload("snapshot_stdout.gd")

enum Level { ERROR, WARN, INFO, DEBUG, TRACE }

const SETTING := "gamewave_sdk/log_level"
const MODULES_SETTING := "gamewave_sdk/log_modules"
const NAMES := ["ERROR", "WARN", "INFO", "DEBUG", "TRACE"]
static var _invalid_settings: Dictionary[String, bool] = {}
# An active server writer can keep automatic snapshots off a busy stdout pipe.
static var _automatic_snapshot_writer: Callable


static func is_enabled(level: Level, component: String) -> bool:
	return int(level) <= _threshold(component)


static func _threshold(component: String) -> int:
	var threshold := _parse(ProjectSettings.get_setting(SETTING, "info"), SETTING)
	var modules: Variant = ProjectSettings.get_setting(MODULES_SETTING, {})
	if modules is Dictionary:
		if modules.has(component):
			threshold = _parse(modules[component], MODULES_SETTING + "/" + component)
	else:
		_invalid(MODULES_SETTING, "must be a Dictionary of component names to levels; ignoring module overrides")
	return threshold


static func level_name(level: Level) -> String:
	return NAMES[int(level)]


static func error(component: String, message: String) -> void:
	if is_enabled(Level.ERROR, component):
		push_error(_text(Level.ERROR, component, message))
	else:
		ClientErrors.filtered_sdk_error(component, message)


static func warn(component: String, message: String) -> void:
	if is_enabled(Level.WARN, component):
		push_warning(_text(Level.WARN, component, message))


static func info(component: String, message: String) -> void:
	if is_enabled(Level.INFO, component):
		print(_text(Level.INFO, component, message))


static func debug(component: String, message: String) -> void:
	if is_enabled(Level.DEBUG, component):
		print(_text(Level.DEBUG, component, message))


static func trace(component: String, message: String) -> void:
	if is_enabled(Level.TRACE, component):
		print(_text(Level.TRACE, component, message))


## Explicit legacy diagnostic switches may opt into an individual output stream.
## Filtering never mutates the record or decides whether its owner uploads it.
static func event(level: Level, component: String, record: Dictionary,
		prefix: String = "", explicit_stdout: bool = false) -> void:
	var threshold := _threshold(component)
	if threshold < 0 or (not explicit_stdout and int(level) > threshold):
		return
	print(prefix + JSON.stringify(_event_record(level, component, record)))


# Internal generated server reports keep the explicit mirror's OFF precedence.
# Other events, including a custom event with the same name, retain event().
static func _server_snapshot(record: Dictionary, groups: RefCounted = null, final := false) -> void:
	if _threshold("monitoring") < 0:
		return
	var wire := _event_record(Level.TRACE, "monitoring", record)
	var lines: PackedStringArray = groups.call("lines", wire, final) if groups != null else SnapshotStdout.lines(wire)
	if groups != null and _automatic_snapshot_writer.is_valid() and _automatic_snapshot_writer.call(lines):
		return
	for line: String in lines:
		print(line)


static func _event_record(level: Level, component: String, record: Dictionary) -> Dictionary:
	var wire := record.duplicate()
	wire["level"] = level_name(level)
	# Runtime Host may flatten this record into its own INFO envelope. Preserve
	# the SDK severity under a distinct key as well as the ordinary JSON level.
	wire["log_level"] = level_name(level)
	if not wire.has("component"):
		wire["component"] = component
	return wire


static func _text(level: Level, component: String, message: String) -> String:
	return "[%s] [gamewave/%s] %s" % [level_name(level), component, message]


static func _parse(value: Variant, key: String) -> int:
	if value is String or value is StringName:
		var name := str(value).to_upper()
		if name == "OFF":
			return -1
		var index := NAMES.find(name)
		if index >= 0:
			return index
	_invalid(key)
	return Level.INFO


static func _invalid(key: String, message: String = "must be error, warn, info, debug, trace or off; using info") -> void:
	if _invalid_settings.has(key):
		return
	_invalid_settings[key] = true
	push_warning("GameWave logging setting '%s' %s" % [key, message])
