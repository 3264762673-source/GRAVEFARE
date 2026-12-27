## Local diagnostics for exported clients. Public and internal builds use the same
## ordinary capture and presentation; custom commands require an internal build. Games
## combine [member blocks_gameplay_input] with their existing UI input gates.
class_name GameConsole
extends CanvasLayer

## True while open and until opening/closing inputs have been released through a
## neutral frame. Gate continuous controls and discrete gameplay callbacks alike.
var blocks_gameplay_input := false

const _FEATURE := "gamewave_internal_test"
const _PUBLIC_FEATURE := "gamewave_console"
const _ACTION := &"gamewave_console_toggle"
const _HISTORY_LIMIT := 500
const _INPUT_LIMIT := 512
const _Redactor := preload("res://addons/gamewave_sdk/platform/diagnostics/client_error_capture.gd")
static var _current: GameConsole
# Internal lifecycle-owned permission check; no caller-supplied role metadata.
static var _access_check: Callable

# Internal command registration; the console owns the callback, not its target.
class Command extends RefCounted:
	var handler: Callable
	var help: String

# Internal bounded log record; timestamps are captured at observation, not rendering.
class LogRecord extends RefCounted:
	var kind: String
	var message: String
	var first_ms: int
	var last_ms: int
	var count := 1

# Internal passive observer. Logger callbacks never touch a Node, emit signals,
# print, or submit telemetry. stop() fences callbacks already in flight.
class Capture extends Logger:
	var _mutex := Mutex.new()
	var _pending: Array[LogRecord] = []
	var _active := false
	var _dropped := 0
	var _drop_first_ms := 0
	var _drop_last_ms := 0
	var _level := "warnings"

	func start() -> void:
		_mutex.lock()
		_active = true
		_mutex.unlock()
		OS.add_logger(self)

	func stop() -> void:
		_mutex.lock()
		_active = false
		_pending.clear()
		_dropped = 0
		_mutex.unlock()
		OS.remove_logger(self)

	func clear() -> void:
		_mutex.lock()
		_pending.clear()
		_dropped = 0
		_mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		observe("stderr" if error else "output", message)

	func _log_error(function: String, file: String, line: int, code: String,
			rationale: String, _editor_notify: bool, error_type: int,
			_script_backtraces: Array[ScriptBacktrace]) -> void:
		var kind := "warning" if error_type == Logger.ERROR_TYPE_WARNING else "error"
		observe(kind, "%s (%s:%d %s)" % [rationale if not rationale.is_empty() else code, file, line, function])

	func set_level(level: String) -> void:
		_mutex.lock()
		_level = level
		_mutex.unlock()

	func observe(kind: String, message: String) -> void:
		_mutex.lock()
		if _active and _level != "off" and (_level == "all" or kind != "output"):
			var now_ms := int(Time.get_unix_time_from_system() * 1000.0)
			# Compare original content, so redaction cannot merge distinct errors.
			# Retain only sanitized content; exact consecutive repeats are coalesced.
			var safe_message := _Redactor.redact(message)
			var previous: LogRecord = _pending.back() if not _pending.is_empty() else null
			if previous != null and kind in ["error", "warning", "stderr"] \
					and previous.kind == kind and previous.message == safe_message and safe_message == message \
					and _dropped == 0:
				previous.last_ms = now_ms
				previous.count += 1
			elif _pending.size() < 256 and _dropped == 0:
				var record := LogRecord.new()
				record.kind = kind
				record.message = safe_message
				record.first_ms = now_ms
				record.last_ms = now_ms
				_pending.append(record)
			else:
				if _dropped == 0: _drop_first_ms = now_ms
				_drop_last_ms = now_ms
				_dropped += 1
		_mutex.unlock()

	static func _stamp(milliseconds: int) -> String:
		# UTC and full date make midnight and cross-machine logs unambiguous.
		return "%s.%03dZ" % [Time.get_datetime_string_from_unix_time(milliseconds / 1000), milliseconds % 1000]

	func take() -> Array[String]:
		var result: Array[String] = []
		_mutex.lock()
		while not _pending.is_empty() and result.size() < 64:
			var record: LogRecord = _pending.pop_front()
			var when := _stamp(record.first_ms)
			if record.count > 1:
				when += "..%s x%d" % [_stamp(record.last_ms), record.count]
			result.append("%s %s%s" % [when, "" if record.kind == "output" else "[%s] " % record.kind, record.message])
		# Report after older records, preserving the loss interval's chronology.
		if _pending.is_empty() and _dropped > 0 and result.size() < 64:
			result.append("%s..%s [console] dropped %d messages" % [_stamp(_drop_first_ms), _stamp(_drop_last_ms), _dropped])
			_dropped = 0
		_mutex.unlock()
		return result

var _capture: Capture
var _commands: Dictionary[String, Command] = {}
var _lines: Array[String] = []
var _view: Control
var _output: RichTextLabel
var _input_field: LineEdit
var _dirty := false
const PlayerInputRuntime := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
var _player_ui: Node
var _neutral_frames := 0
var _previous_focus: WeakRef
var _focus_viewport: WeakRef
var _open_effects := false
var _owns_focus := false
var _previous_input: Node
var _command_history: Array[String] = []
var _history_cursor := 0
var _draft := ""
var _log_level := "warnings"
var _watch_command := ""
var _watch_text := ""
var _watch_due_ms := 0
var _registered_platform: WeakRef
const _BUILTINS := ["info", "help", "clear", "log", "status", "session", "players", "room", "net", "sync", "perf", "build", "chat", "interaction"]

## Installs once below a stable client [param host]. Returns null unless the
## exported project carries gamewave_console or gamewave_internal_test, or on a dedicated server,
## invalid host, or an explicit --server process. Normal source runs have no tag.
## Public and internal clients start ordinary capture after the platform confirms
## current-game owner, maintainer or editor permission. Unknown access stays idle.
static func install(host: Node) -> GameConsole:
	if not _allowed() or not is_instance_valid(host) or _retiring(host):
		return null
	if is_instance_valid(_current) and not _retiring(_current):
		return _current
	var console := GameConsole.new()
	console.name = "GameConsole"
	if is_instance_valid(_current):
		console._previous_input = _current._player_ui
	_current = console
	host.add_child(console)
	return console

static func _retiring(node: Node) -> bool:
	if not node.is_inside_tree(): return true
	var ancestor := node
	while ancestor != null:
		if ancestor.is_queued_for_deletion(): return true
		ancestor = ancestor.get_parent()
	return false

## Registers an internal-build-only synchronous game.* command. [param handler] receives the
## unparsed remaining String and returns a String. Returns ERR_UNAVAILABLE while
## unmarked/public/retiring, ERR_INVALID_PARAMETER for invalid names/callbacks, or
## ERR_ALREADY_EXISTS for a duplicate. Existing commands are never overwritten.
func register_command(command_name: String, handler: Callable, help: String) -> Error:
	if not _allowed() or not OS.has_feature(_FEATURE) or is_queued_for_deletion():
		return ERR_UNAVAILABLE
	if not command_name.begins_with("game.") or command_name.length() > 64 \
			or command_name != command_name.to_lower() \
			or not command_name.trim_prefix("game.").is_valid_identifier() or not handler.is_valid():
		return ERR_INVALID_PARAMETER
	if _commands.has(command_name):
		return ERR_ALREADY_EXISTS
	var command := Command.new()
	command.handler = handler
	command.help = _Redactor.redact(help)
	_commands[command_name] = command
	return OK

static func _allowed() -> bool:
	return (OS.has_feature(_FEATURE) or OS.has_feature(_PUBLIC_FEATURE)) and not OS.has_feature("dedicated_server") \
		and "--server" not in OS.get_cmdline_user_args()

func _console_platform_owner() -> Node:
	if _access_check.is_valid():
		var target := _access_check.get_object()
		if target is Node and is_instance_valid(target) and target.has_method("_register_console"):
			return target as Node
	var parent := get_parent()
	if is_instance_valid(parent) and parent.has_method("_register_console"):
		return parent
	if is_inside_tree():
		var autoload := get_tree().root.get_node_or_null("Platform")
		if is_instance_valid(autoload) and autoload.has_method("_register_console"):
			return autoload
	return null

func _effective_access_check() -> Callable:
	if _access_check.is_valid():
		return _access_check
	var owner: Node = _registered_platform.get_ref() if _registered_platform != null else null
	if not is_instance_valid(owner):
		owner = _console_platform_owner()
	if is_instance_valid(owner) and owner.has_method("_console_access_allowed"):
		return Callable(owner, "_console_access_allowed")
	return Callable()

func _ready() -> void:
	if not _allowed():
		queue_free()
		return
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100
	_player_ui = PlayerInputRuntime.bind_player_input("ui", self, {"mode":&"console", "state":_input_state, "command":_input_command, "previous":_previous_input}) as Node
	_previous_input = null
	var owner := _console_platform_owner()
	if is_instance_valid(owner):
		_registered_platform = weakref(owner)
		owner.call("_register_console", self, GameConsole._allowed)
	_refresh_access()

func _refresh_access() -> bool:
	var check := _effective_access_check()
	var granted: bool = _allowed() and check.is_valid() and check.call() == true and not is_queued_for_deletion()
	if not granted:
		if _capture != null:
			_capture.stop()
			_capture = null
			_stop_watch()
			_view.hide()
			_restore_open_effects()
			_lines.clear()
			_command_history.clear()
			_history_cursor = 0
			_draft = ""
			_input_field.clear()
			_output.text = ""
			_log_level = "warnings"
			if _player_ui != null: _player_ui.reset()
			blocks_gameplay_input = false
		if _player_ui != null: _player_ui.release_toggle()
		return false
	if _capture != null: return true
	if _player_ui != null: _player_ui.register_toggle(_ACTION)
	if _view == null: _build_ui()
	_capture = Capture.new()
	_capture.start()
	return true

func _build_ui() -> void:
	_view = Control.new()
	_view.name = "ConsoleView"
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_view)
	SdkText.bind_layout(_view)
	GameWaveTheme.apply(_view)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	panel.anchor_bottom = 0.55
	panel.offset_left = 0
	panel.offset_top = 0
	panel.offset_right = 0
	panel.custom_minimum_size.y = 220
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.025, 0.03, 1.0)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	var font: Font = load("res://addons/gamewave_sdk/console/fonts/RobotoMono.ttf")
	panel.add_theme_font_override("font", font)
	_view.add_child(panel)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 2)
	panel.add_child(layout)
	_output = RichTextLabel.new()
	_output.name = "Output"
	_output.bbcode_enabled = false
	_output.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_output.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_output.selection_enabled = true
	_output.scroll_following = true
	_output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_output)
	_input_field = LineEdit.new()
	_input_field.name = "CommandInput"
	_input_field.max_length = _INPUT_LIMIT
	_input_field.keep_editing_on_text_submit = true
	_input_field.text_submitted.connect(_execute)
	var prompt := HBoxContainer.new()
	layout.add_child(prompt)
	var marker := Label.new()
	marker.text = "]"
	prompt.add_child(marker)
	_input_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_field.flat = true
	_input_field.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_input_field.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_input_field.add_theme_stylebox_override("read_only", StyleBoxEmpty.new())
	_input_field.placeholder_text = ""
	if _player_ui != null: _player_ui.connect_composer(_input_field)
	prompt.add_child(_input_field)
	_output.add_theme_font_override("normal_font", font)
	_output.add_theme_font_size_override("normal_font_size", 13)
	_input_field.add_theme_font_override("font", font)
	_input_field.add_theme_font_size_override("font_size", 13)
	marker.add_theme_font_override("font", font)
	marker.add_theme_font_size_override("font_size", 13)
	_view.hide()

func _input_state(query: StringName) -> bool:
	match query:
		&"allowed": return _refresh_access()
		&"open": return _view != null and _view.visible
		&"watching": return not _watch_command.is_empty()
		&"watch_focus": return _owns_focus and not _watch_command.is_empty()
	return false

func _input_command(action: StringName, direction: int) -> void:
	if action == &"toggle":
		_set_open(not _view.visible)
	elif action == &"close":
		_set_open(false)
	elif action == &"stop_watch":
		_stop_watch()
		_input_field.grab_focus()
		_input_field.edit()
	elif action == &"history":
		if _history_cursor == _command_history.size(): _draft = _input_field.text
		_history_cursor = clampi(_history_cursor + direction, 0, _command_history.size())
		_input_field.text = _draft if _history_cursor == _command_history.size() else _command_history[_history_cursor]
		_input_field.caret_column = _input_field.text.length()
	elif action == &"complete":
		var prefix := _input_field.text
		if " " not in prefix and "\t" not in prefix:
			var names: Array[String] = []
			for name: String in _BUILTINS + _commands.keys():
				if name.begins_with(prefix): names.append(name)
			names.sort()
			if names.size() == 1:
				_input_field.text = names[0] + " "
			elif names.size() > 1:
				var common := names[0]
				for name: String in names:
					while not name.begins_with(common): common = common.left(common.length() - 1)
				_input_field.text = common
				_append("  ".join(names))
			_input_field.caret_column = _input_field.text.length()
	elif action == &"scroll":
		var bar := _output.get_v_scroll_bar()
		bar.value += direction * bar.page * 0.8

func _set_open(value: bool) -> void:
	if not _refresh_access() or _view == null or _view.visible == value:
		return
	if value:
		if not is_inside_tree():
			return
		var viewport := get_viewport()
		if viewport == null:
			return
		var parent := get_parent()
		if parent != null:
			# Input dispatch follows reverse scene order, independently of CanvasLayer.
			parent.move_child(self, parent.get_child_count() - 1)
		var focus := viewport.gui_get_focus_owner()
		_previous_focus = weakref(focus) if focus != null else null
		_focus_viewport = weakref(viewport)
		_open_effects = true
		_owns_focus = true
		if not viewport.gui_focus_changed.is_connected(_on_gui_focus_changed):
			viewport.gui_focus_changed.connect(_on_gui_focus_changed)
		blocks_gameplay_input = true
		_neutral_frames = 0
		if not _watch_command.is_empty(): _output.text = _watch_text
		_view.show()
		if _player_ui != null: _player_ui.show_cursor()
		_input_field.grab_focus()
	else:
		_view.hide()
		_neutral_frames = 1
		_restore_open_effects()

func _on_gui_focus_changed(control: Control) -> void:
	# Null focus can result from our own Controls exiting before this CanvasLayer.
	if _open_effects and control != null:
		_owns_focus = is_instance_valid(_view) and _view.is_ancestor_of(control)

func _restore_open_effects() -> void:
	if not _open_effects: return
	_open_effects = false
	var viewport: Viewport = _focus_viewport.get_ref() if _focus_viewport != null else null
	if is_instance_valid(viewport):
		if viewport.gui_focus_changed.is_connected(_on_gui_focus_changed):
			viewport.gui_focus_changed.disconnect(_on_gui_focus_changed)
		if viewport.is_inside_tree():
			var focus := viewport.gui_get_focus_owner()
			if _owns_focus and (focus == null or (is_instance_valid(_view) and _view.is_ancestor_of(focus))):
				if is_instance_valid(_input_field) and _input_field.is_inside_tree():
					_input_field.release_focus()
				if _player_ui != null: _player_ui.restore_cursor(true)
				var previous: Control = _previous_focus.get_ref() if _previous_focus != null else null
				if is_instance_valid(previous) and previous.is_inside_tree() and previous.is_visible_in_tree() \
						and previous.get_viewport() == viewport and not previous.is_queued_for_deletion():
					previous.grab_focus()
	if _player_ui != null: _player_ui.forget_cursor()
	_owns_focus = false
	_previous_focus = null
	_focus_viewport = null

func _process(_delta: float) -> void:
	if not _refresh_access():
		return
	for line: String in _capture.take():
		_append(line)
	if not _watch_command.is_empty() and Time.get_ticks_msec() >= _watch_due_ms:
		_refresh_watch()
	if _view.visible and _dirty:
		_output.text = _watch_text if not _watch_command.is_empty() else "\n".join(_lines)
		_dirty = false
	if _view.visible or not blocks_gameplay_input:
		return
	if _player_ui != null and _player_ui.release_pending(): return
	if _neutral_frames > 0:
		_neutral_frames -= 1
		return
	if _player_ui != null: _player_ui.reset()
	blocks_gameplay_input = false

# One synchronous snapshot per second, including while hidden; no retained session owner.
func _start_watch(command: String) -> void:
	_stop_watch()
	_watch_command = command
	_input_field.editable = false
	_input_field.placeholder_text = ""
	_refresh_watch()

func _refresh_watch() -> void:
	_watch_text = _dashboard() + "\n\n  1s  ·  q: exit  ·  perf detail"
	_watch_due_ms = Time.get_ticks_msec() + 1000
	_dirty = true

func _stop_watch() -> void:
	if _watch_command.is_empty(): return
	_append(_watch_text)
	_watch_command = ""
	_watch_text = ""
	_watch_due_ms = 0
	_input_field.editable = true
	_input_field.placeholder_text = ""
	if _input_field.has_focus(): _input_field.edit()

func _append(text: String) -> void:
	_lines.append(text)
	while _lines.size() > _HISTORY_LIMIT:
		_lines.pop_front()
	_dirty = true

func _execute(text: String) -> void:
	if not _refresh_access() or not _watch_command.is_empty(): return
	_input_field.clear()
	if text.length() > _INPUT_LIMIT:
		_append("ERROR  Input exceeds 512 characters. Shorten the command.")
		return
	text = text.strip_edges()
	if text.is_empty(): return
	var safe_text := _Redactor.redact(text)
	if _command_history.is_empty() or _command_history.back() != safe_text:
		_command_history.append(safe_text)
		if _command_history.size() > 64: _command_history.pop_front()
	_history_cursor = _command_history.size()
	_draft = ""
	_append("] " + safe_text)
	var split := 0
	while split < text.length() and text[split] not in [" ", "\t"]:
		split += 1
	var command_name := text.left(split)
	var arguments := text.substr(split).strip_edges()
	if command_name in ["perf", "sync", "net"] and arguments.is_empty() and _view.visible:
		_start_watch(command_name)
		return
	if command_name == "log":
		if arguments in ["all", "warnings", "off"]:
			_log_level = arguments
			_capture.set_level(arguments)
		elif not arguments.is_empty():
			_append("Usage: log [warnings|all|off]")
			return
		_append("LOG\n  Capture        " + _log_level + "\n  log warnings  ·  log all  ·  log off")
		return
	if command_name in _BUILTINS:
		var detailed := arguments == "detail"
		var raw_mode := arguments == "raw"
		if command_name == "help" and arguments in ["", "detail"]:
			_append(preload("res://addons/gamewave_sdk/console/console_summary.gd").help_text(_commands, detailed))
			return
		if not arguments.is_empty() and (not (detailed or raw_mode) or command_name in ["clear", "help"]):
			_append("Usage: " + command_name)
		elif command_name == "clear":
			_capture.clear()
			_lines.clear()
			_dirty = true
		elif command_name == "info":
			_append(_info(detailed, raw_mode))
		elif command_name == "session":
			_append(_present_result(_session_info(), command_name, detailed, raw_mode))
		elif command_name == "players":
			_append(_present_result(_players(), command_name, detailed, raw_mode))
		elif command_name == "room":
			_append(_present_result(_room(), command_name, detailed, raw_mode))
		elif command_name == "net":
			_append(_present_result(_network(), command_name, detailed, raw_mode))
		elif command_name == "sync":
			_append(_present_result(_sync_info(), command_name, detailed, raw_mode))
		elif command_name == "perf":
			_append(_present_result(_performance(), command_name, detailed, raw_mode))
		elif command_name == "build":
			_append(_present_result(_build_info(), command_name, detailed, raw_mode))
		elif command_name == "chat":
			_append(_present_result(_chat_info(), command_name, detailed, raw_mode))
		elif command_name == "interaction":
			_append(_present_result(_interaction_info(), command_name, detailed, raw_mode))
		else:
			_append(_present_result(_status(), command_name, detailed, raw_mode))
		return
	if not OS.has_feature(_FEATURE) or not _commands.has(command_name):
		_append("ERROR  Unknown command. Use help or Tab to list commands.")
		return
	var command: Command = _commands[command_name]
	if not command.handler.is_valid():
		_append("ERROR  Command target is unavailable.")
		return
	var result: Variant = command.handler.call(arguments)
	if is_queued_for_deletion(): return
	_append(_Redactor.redact(result) if result is String else "ERROR  Command must return a String.")

# Read-only aggregate; reuse individual summaries and never invoke game commands.
func _info(detailed: bool = false, raw_mode: bool = false) -> String:
	var sections: Array[String] = ["INFO  ·  local diagnostic snapshot"]
	var readers: Array[Callable] = [_status, _network, _sync_info, _performance, _session_info, _players, _room, _chat_info, _interaction_info, _build_info]
	var names: Array[String] = ["status", "net", "sync", "perf", "session", "players", "room", "chat", "interaction", "build"]
	for index in names.size():
		if not detailed and not raw_mode and names[index] in ["net", "sync"]: continue
		sections.append(_present_result(readers[index].call(), names[index], detailed, raw_mode))
	sections.append("LOG\n  Capture        " + _log_level)
	return "\n\n".join(sections)

# Keep full read-only diagnostics available without flooding the common command path.
func _present_result(result: String, command: String, detailed: bool, raw_mode: bool = false) -> String:
	if command in ["perf", "sync", "net"] and not detailed and not raw_mode: return _dashboard()
	if raw_mode: return result
	if detailed and command in ["perf", "sync", "net"]: return _dashboard(true) + "\n\n" + preload("res://addons/gamewave_sdk/console/console_summary.gd").format_detail(result, command)
	if detailed: return preload("res://addons/gamewave_sdk/console/console_summary.gd").format_detail(result, command)
	return preload("res://addons/gamewave_sdk/console/console_summary.gd").format_result(result, command)

func _status() -> String:
	var session := GameSession.instance()
	var lines: Array[String] = []
	if session == null:
		lines.append("session=unavailable")
	else:
		lines.append("session=%s ready=%s sync=%s" % [session.state(), session.is_ready(), session.sync_health()])
		var health := session.sync_health_details()
		lines.append("sync_mode=%s authority_tick=%d progress_age_ms=%d recovering=%s" % [
			_text(health.mode), health.authority_tick, health.progress_age_ms, health.recovering])
		lines.append("pause_reason=%s stall_reason=%s input_progress_age_ms=%d prediction_exhausted=%s" % [
			_text(health.pause_reason), _text(health.stall_reason), health.input_progress_age_ms, health.prediction_exhausted])
		var failure := session.error()
		if failure != null: lines.append("last_error=" + _Redactor.redact(failure.code))
	var metrics := SessionMetrics.instance()
	if metrics == null:
		lines.append("metrics=unavailable")
	else:
		var snapshot := metrics.snapshot()
		var presentation: Dictionary = snapshot.get("presentation", {})
		var frames: Dictionary = presentation.get("frame_time_ms", {})
		lines.append("frame_ms=" + (JSON.stringify(frames) if not frames.is_empty() else "unavailable"))
		var connections: Dictionary = snapshot.get("connections", {})
		var shown := 0
		for id: String in connections:
			var network: Dictionary = connections[id].get("network", {})
			var rtt: Dictionary = network.get("rtt_ms", {})
			lines.append("connection=%s rtt_ms=%s" % [_Redactor.redact(id), JSON.stringify(rtt) if not rtt.is_empty() else "unavailable"])
			shown += 1
			if shown == 4: break
	return _Redactor.redact("\n".join(lines))

# Keep user-controlled names on one bounded plain-text line. Do not dump raw
# context, player data, room data, outcomes or connection material.
func _text(value: String) -> String:
	return JSON.stringify(_Redactor.redact(value).left(128))

func _session_info() -> String:
	var session := GameSession.instance()
	if session == null: return "session=unavailable"
	var context := session.context()
	if context == null: return "session=%s context=unavailable" % session.state()
	return "session=%s ready=%s\ngame_id=%s session_id=%s\nworld_instance_id=%s world_shard_id=%s\nruntime_id=%s room_run_id=%s resumed=%s" % [
		session.state(), session.is_ready(), _text(context.game_id), _text(context.session_id),
		_text(context.world_instance_id), _text(context.world_shard_id),
		_text(context.runtime_id), _text(context.room_run_id), context.resumed]

func _players() -> String:
	var session := GameSession.instance()
	if session == null: return "session=unavailable"
	if not session.is_ready(): return "players=unavailable session=" + session.state()
	var members := session.members()
	members.sort_custom(func(a: SessionMember, b: SessionMember) -> bool: return a.peer_id < b.peer_id)
	var lines: Array[String] = ["players=%d scope=current_session (empty may mean roster pending)" % members.size()]
	for member: SessionMember in members.slice(0, 64):
		lines.append("peer_id=%d name=%s joined_at_unix_ms=%d" % [member.peer_id, _text(member.display_name), member.joined_at_unix_ms])
	if members.size() > 64: lines.append("[console] showing first 64 of %d players" % members.size())
	return "\n".join(lines)

func _room() -> String:
	var session := GameSession.instance()
	if session == null: return "session=unavailable"
	if not session.is_ready(): return "room=unavailable session=" + session.state()
	if not is_instance_valid(session.rooms): return "rooms=unavailable"
	var client := session.rooms
	var room := client.current
	var run := client.current_run
	var lines: Array[String] = []
	if room == null:
		lines.append("room=none (not joined or no current snapshot)")
	else:
		lines.append("room_id=%s mode=%s phase=%s revision=%d" % [_text(room.id), _text(room.mode), RoomView.Phase.keys()[room.phase], room.revision])
		lines.append("members=%d capacity=%d host_id=%s" % [room.members.size(), room.capacity, _text(room.host_id)])
		for member: RoomMember in room.members:
			lines.append("member_id=%s name=%s ready=%s online=%s team=%d" % [
				_text(member.id), _text(member.display_name), member.ready, member.online, member.team])
	if run == null:
		lines.append("run=none")
	else:
		lines.append("run_id=%s phase=%s map_id=%s participants=%d (frozen at start)" % [
			_text(run.id), RoomRunView.Phase.keys()[run.phase], _text(run.map_id), run.members.size()])
	lines.append("matchmaking=%s" % ("queued" if session.matchmaking != null and not session.matchmaking.ticket_id.is_empty() else "not_queued"))
	return "\n".join(lines)

func _network() -> String:
	var session := GameSession.instance()
	var lines: Array[String] = []
	if session == null:
		lines.append("session=unavailable")
	else:
		var connection := session.connection_status()
		lines.append("connection_status=%s transport=%s reconnectable=%s revision=%d" % [
			_text(connection.status), _text(connection.transport), connection.reconnectable, connection.revision])
		lines.append("reason=%s trace_id=%s" % [_text(connection.reason), _text(connection.trace_id)])
	var observer := SessionMetrics.instance()
	var observation := observer.snapshot() if observer != null else {}
	lines.append(_lag_metrics("net", observation))
	lines.append(_connection_metrics("network", ["interval_seconds", "last_rtt_observed_ms", "last_ack_at_ms",
		"rtt_ms", "input_ack_ms", "packets_sent", "packets_received", "packets_lost", "packets_rejected",
		"packets_out_of_order", "packet_loss_rate", "outbound_bytes_per_second", "inbound_bytes_per_second", "pending_input_acks"], observation))
	return "\n".join(lines)

func _sync_info() -> String:
	var session := GameSession.instance()
	var lines: Array[String] = []
	if session == null:
		lines.append("session=unavailable")
	else:
		var health := session.sync_health_details()
		lines.append("sync=%s mode=%s ready=%s recovering=%s" % [_text(health.state), _text(health.mode), health.ready, health.recovering])
		lines.append("authority_tick=%d progress_age_ms=%d input_progress_age_ms=%d" % [health.authority_tick, health.progress_age_ms, health.input_progress_age_ms])
		lines.append("pause_reason=%s stall_reason=%s prediction_exhausted=%s stall_seconds=%s" % [
			_text(health.pause_reason), _text(health.stall_reason), health.prediction_exhausted, health.stall_seconds])
	var observer := SessionMetrics.instance()
	var observation := observer.snapshot() if observer != null else {}
	lines.append(_lag_metrics("sync", observation))
	lines.append(_connection_metrics("sync", ["interval_seconds", "last_snapshot_at_ms", "snapshots_received",
		"snapshot_age_ms", "snapshot_interval_ms", "tick_lag", "interpolation_buffer_ticks", "stale_snapshots",
		"render_starvation_frames", "extrapolation_frames", "corrections", "visible_corrections",
		"correction_distance", "replayed_ticks", "replay_cpu_ms"], observation))
	return "\n".join(lines)

# Metrics are an extensible monitoring boundary. Select only known numeric
# observations; never dump tags, metadata, endpoint URLs or arbitrary payloads.
func _metric_fields(source: Dictionary, fields: Array[String]) -> Array[String]:
	var lines: Array[String] = []
	for field: String in fields:
		var value: Variant = source.get(field)
		if (value is int or value is float) and is_finite(float(value)):
			lines.append("%s=%s" % [field, value])
		elif value is Dictionary:
			var summary: Dictionary[String, float] = {}
			for key: String in ["count", "last", "min", "max", "observed_max", "mean", "p50", "p95", "p99", "jitter"]:
				var number: Variant = value.get(key)
				if (number is int or number is float) and is_finite(float(number)): summary[key] = float(number)
			lines.append(field + "=" + (JSON.stringify(summary) if not summary.is_empty() else "unavailable"))
		else:
			lines.append(field + "=unavailable")
	return lines

func _connection_metrics(section: String, fields: Array[String], snapshot: Dictionary = {}) -> String:
	if snapshot.is_empty():
		var metrics := SessionMetrics.instance()
		if metrics == null: return "metrics=unavailable"
		snapshot = metrics.snapshot()
	var connections: Dictionary = snapshot.get("connections", {})
	var ids := connections.keys()
	ids.sort()
	var lines: Array[String] = ["observed_connections=%d (current monitoring interval; up to 4 shown)" % ids.size()]
	for id: String in ids.slice(0, 4):
		var observation: Dictionary = connections[id].get(section, {})
		lines.append("connection=" + _text(id) + " section=" + section)
		var measured := observation
		if section == "sync" and observation.get("latest_server_tick", -1) < 0 and observation.get("correction_distance", {}).get("count", 0) == 0:
			measured = observation.duplicate()
			measured["corrections"] = null
			measured["visible_corrections"] = null
		lines.append_array(_metric_fields(measured, fields))
	return "\n".join(lines)

func _performance() -> String:
	var lines: Array[String] = ["fps=%s static_memory_bytes=%d objects=%d nodes=%d" % [
		Performance.get_monitor(Performance.TIME_FPS), int(Performance.get_monitor(Performance.MEMORY_STATIC)),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))]]
	var process_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_ms := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	lines.append("engine_process_max_ms=%s engine_physics_max_ms=%s" % [
		process_ms if process_ms > 0.0 else "unavailable",
		physics_ms if physics_ms > 0.0 else "unavailable"])
	var render_setup_ms := RenderingServer.get_frame_setup_time_cpu() if DisplayServer.get_name() != "headless" else 0.0
	lines.append("render_setup_elapsed_ms=%s" % (render_setup_ms if render_setup_ms > 0.0 else "unavailable"))
	lines.append("process_cpu_percent=unavailable gpu_ms=unavailable")
	lines.append("timing_scope=local_process engine_window=approximately_1s_max cpu_accounting=unavailable")
	var metrics := SessionMetrics.instance()
	if metrics == null:
		lines.append("metrics=unavailable")
	else:
		var snapshot := metrics.snapshot()
		var presentation: Dictionary = snapshot.get("presentation", {})
		lines.append_array(_metric_fields(presentation, ["interval_seconds", "frames", "frame_time_ms",
			"hitches", "hitch_rate", "hitch_duration_ms", "max_frame_gap_ms", "input_to_feedback_ms"]))
		var execution: Dictionary = snapshot.get("execution", {})
		lines.append_array(_metric_fields(execution, ["network_tick_elapsed_ms", "tick_loop_elapsed_ms"]))
		lines.append(_lag_metrics("perf", snapshot))
		lines.append(_connection_metrics("sync", ["replay_cpu_ms"], snapshot).replace("replay_cpu_ms=", "replay_elapsed_ms="))
	return "\n".join(lines)

# Read collected observations. Console commands do not send probes or reset intervals.
func _lag_metrics(command: String, snapshot: Dictionary = {}) -> String:
	var metrics := SessionMetrics.instance()
	if snapshot.is_empty():
		if metrics == null: return "lag_metrics=unavailable remote_server_metrics=unavailable"
		snapshot = metrics.snapshot()
	var execution: Dictionary = snapshot.get("execution", {})
	var lines: Array[String] = []
	if command != "net": lines.append("remote_server_metrics=unavailable")
	lines.append_array(_metric_fields(execution, ["frame_budget_ms"]))
	if command == "perf":
		lines.append_array(_metric_fields(execution, ["sim_wall_ratio", "backlog_ticks", "max_backlog_ticks", "tick_interval_ms", "tick_over_budget", "completed_ticks", "network_tick_elapsed_ms"]))
		var stages: Dictionary = execution.get("stages", {})
		for key: String in ["typed_simulate_ms", "typed_state_publish_ms", "world_combat_step_ms", "world_encode_ms", "world_send_queue_ms"]:
			lines.append_array(_metric_fields(stages, [key]))
		var world: Dictionary = snapshot.get("lag", {}).get("streams", {}).get("world_simulation", {})
		lines.append("world_sim_wall_ratio=%s" % world.get("sim_wall_ratio", "unavailable"))
		return "\n".join(lines)
	if command == "sync":
		var streams: Dictionary = snapshot.get("lag", {}).get("streams", {})
		var ids: Array = []
		for id: String in streams:
			if id == "sdk_player" or id == "world" or ((id.begins_with("sdk_player:") or id.begins_with("world:")) and id.get_slice(":", 1).is_valid_int()):
				ids.append(id)
		ids.sort()
		lines.append("observed_streams=%d omitted_streams=%s" % [ids.size(), snapshot.get("lag", {}).get("omitted_streams", 0)])
		for id: String in ids.slice(0, 4):
			lines.append("lag_stream=" + _text(id))
			lines.append_array(_metric_fields(streams[id], ["latest_sequence", "authority_tick", "local_tick", "progress_age_ms", "tick_age_estimate_ms", "arrival_interval_ms", "unobserved_sequence_steps", "stale_or_duplicate", "processing_ms", "input_age_ticks", "input_rejected", "received_to_draw_ms", "draw_lag_frames", "send_attempts", "send_accepted", "send_failed"]))
	else:
		# This is the inbound composed-peer queue, not an ENet retransmit queue.
		var transport: Dictionary = snapshot.get("transport", {})
		# Read the collector snapshot once; do not sample/reset host counters here.
		if transport.is_empty() and metrics != null: transport = metrics._transport_snapshot()
		var kind := str(transport.get("transport", ""))
		if kind in ["enet", "webrtc", "mixed"]: lines.append("observed_transport=" + kind)
		lines.append_array(_metric_fields(transport, ["queued_packets", "queued_bytes"]))
		var traffic: Dictionary = transport.get("traffic", {})
		for scope: String in traffic:
			if scope not in ["enet_udp", "udp_udp"] or traffic[scope].is_empty(): continue
			lines.append("traffic_scope=" + scope)
			lines.append_array(_metric_fields(traffic[scope], ["outbound_bytes_per_second", "inbound_bytes_per_second", "packets_sent", "packets_received", "interval_seconds"]))
		var peers: Dictionary = transport.get("peers", {})
		var ids := peers.keys()
		ids.sort()
		lines.append("observed_links=%d" % ids.size())
		for id: String in ids.slice(0, 4):
			if not id.is_valid_int(): continue
			lines.append("lag_stream=" + _text("link:" + id))
			if peers[id].get("coverage") == "webrtc_probe":
				lines.append("coverage=webrtc_probe")
				var status: String = peers[id].get("server_sctp", "unavailable")
				lines.append("server_sctp=" + (status if status in ["available", "stale"] else "unavailable"))
				lines.append_array(_metric_fields(peers[id], ["cwnd", "flight_size", "sctp_sample_age_upper_bound_ms"]))
			lines.append_array(_metric_fields(peers[id], ["rtt_ms", "rtt_variance_ms", "packet_loss_ratio", "rtt_jitter_ms", "probe_timeout_ratio", "sample_age_ms", "sample_count", "buffered_bytes"]))
			if peers[id].has("native_send_queue"):
				var queue: Dictionary = peers[id].native_send_queue
				var status := str(queue.get("availability", "unavailable"))
				var pending: Variant = queue.get("pending_bytes")
				if status not in ["available", "unsupported", "unavailable"] \
						or (status == "available" and (not pending is int or pending < 0)):
					status = "unavailable"
				lines.append("native_send_queue_availability=" + status)
				lines.append_array(_metric_fields({"native_pending_bytes": pending if status == "available" else null},
					["native_pending_bytes"]))
	return "\n".join(lines)

func _build_info() -> String:
	var version := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_version.gd").installed()
	return "sdk=%s godot=%s\nos=%s renderer=%s internal_test=%s debug=%s\nlocale=%s uptime_ms=%d" % [
		_text(version), _text(str(Engine.get_version_info().string)), _text(OS.get_name()),
		_text(RenderingServer.get_current_rendering_method()), OS.has_feature(_FEATURE), OS.is_debug_build(),
		_text(i18n.language()), Time.get_ticks_msec()]

func _chat_info() -> String:
	var session := GameSession.instance()
	if session == null: return "session=unavailable"
	if not session.is_ready(): return "chat=unavailable session=" + session.state()
	if not is_instance_valid(session.chat): return "chat=unavailable"
	var lines: Array[String] = []
	var names := ["SERVER", "ROOM", "RUN", "WORLD", "MAP"]
	for scope: int in ChatScope.ALL:
		var available := session.chat.available(scope)
		lines.append("scope=%s available=%s cached_messages=%s" % [names[scope], available,
			session.chat.history(scope).size() if available else "unavailable"])
	return "\n".join(lines)

func _interaction_info() -> String:
	var session := GameSession.instance()
	if session == null: return "session=unavailable"
	if not session.is_ready(): return "interaction=unavailable session=" + session.state()
	if not is_instance_valid(session.interactions): return "interaction=unavailable"
	var client := session.interactions
	var offer := client.current_offer
	var result := "interaction_busy=%s" % client.is_busy()
	if offer == null: return result + "\noffer=none (no current prompt)"
	return result + "\naction=%s enabled=%s reason=%s label_key=%s" % [
		_text(str(offer.action)), offer.enabled, _text(str(offer.reason)), _text(str(offer.label_key))]

func _exit_tree() -> void:
	_stop_watch()
	_restore_open_effects()
	if _capture != null:
		_capture.stop()
		_capture = null
	_commands.clear()
	_command_history.clear()
	_draft = ""
	_lines.clear()
	blocks_gameplay_input = false
	var owner: Node = _registered_platform.get_ref() if _registered_platform != null else null
	_registered_platform = null
	if is_instance_valid(owner) and owner.has_method("_unregister_console"):
		owner.call("_unregister_console", self)
	if _current == self: _current = null

func _dashboard(detailed: bool = false) -> String:
	var metrics := SessionMetrics.instance()
	var data := metrics.snapshot() if metrics != null else {}
	return preload("res://addons/gamewave_sdk/console/delivery_dashboard.gd").format(data, Performance.get_monitor(Performance.TIME_FPS), detailed)
