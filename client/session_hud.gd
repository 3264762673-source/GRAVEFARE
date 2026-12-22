extends Control
var parameters: GameParameters

## Replace this wiring panel with your game's UI. It contains no lobby flow.
signal join_requested()
signal leave_requested()
signal settings_requested()

var _status: Label
var _count: Label
var _join: Button
var _leave: Button
var _progress: Label
var _health: Label
var _board: Label
class Notice extends RefCounted:
	var player_name: String
	var action: String

var _notices: Array[Notice] = []
var _settings: Button
var _status_value := "offline"
var _error_code := ""
var _online_count := 0
var _progress_status := "offline"
var _visits := 0
var _sync_state := "UNKNOWN"
var _sync_reason := ""
var _configured_title := "Continuous multiplayer session"
var _title: Label
var _notice_limit := 5
var chat_panel: GameChatPanel

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_direction = Control.LAYOUT_DIRECTION_LOCALE
	if parameters == null: parameters = GameParameters.watch(self)
	var panel := MarginContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 24
	panel.offset_top = 24
	panel.offset_right = -24
	panel.offset_bottom = -24
	add_child(panel)
	var rows := VBoxContainer.new()
	panel.add_child(rows)
	var actions := HBoxContainer.new()
	rows.add_child(actions)
	_join = Button.new()
	_join.pressed.connect(join_requested.emit)
	actions.add_child(_join)
	_leave = Button.new()
	_leave.pressed.connect(leave_requested.emit)
	actions.add_child(_leave)
	_settings = Button.new()
	_settings.pressed.connect(settings_requested.emit)
	actions.add_child(_settings)
	# Gameplay keys (Space, Enter) must not activate these buttons while playing:
	# a Button that has focus presses on ui_accept. Mouse and touch still work;
	# keyboard navigation stays available in the settings panel and chat input.
	for button: Button in [_join, _leave, _settings]:
		button.focus_mode = Control.FOCUS_NONE
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(scroll)
	var content := HFlowContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("h_separation", 16)
	content.add_theme_constant_override("v_separation", 16)
	scroll.add_child(content)
	var summary := VBoxContainer.new()
	summary.custom_minimum_size.x = 320
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(summary)
	_title = Label.new()
	_title.theme_type_variation = &"Heading"
	summary.add_child(_title)
	_status = Label.new()
	summary.add_child(_status)
	_count = Label.new()
	summary.add_child(_count)
	_progress = Label.new()
	summary.add_child(_progress)
	_health = Label.new()
	summary.add_child(_health)
	_board = Label.new()
	summary.add_child(_board)
	for label: Label in [_title, _status, _count, _progress, _health, _board]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_panel = GameChatPanel.new()
	chat_panel.scopes = [ChatScope.WORLD, ChatScope.MAP]
	chat_panel.custom_minimum_size.y = 300
	chat_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	content.add_child(chat_panel)
	show_count(0)
	show_progress("offline", 0)
	show_sync_health("UNKNOWN", null)
	show_status("offline", false)
	parameters.changed.connect(apply_game_config)
	GameText.language_changed.connect(_refresh_text)
	apply_game_config(null)

func apply_game_config(_snapshot: GameConfigSnapshot) -> void:
	_configured_title = str(parameters.get_value("session_title", "Continuous multiplayer session"))
	_notice_limit = int(parameters.get_value("notice_history_limit", 5))
	while _notices.size() > _notice_limit: _notices.pop_front()
	_refresh_text()

func show_status(state: String, active: bool) -> void:
	_status_value = state
	_error_code = ""
	_join.disabled = active
	_leave.disabled = not active
	_render_status()

func show_failure(code: String, active: bool) -> void:
	show_status("failed", active)
	_error_code = code
	_render_status()

func show_count(count: int) -> void:
	_online_count = count
	_count.text = GameText.text("world.online", "Online in this session: {count}", {"count": count})

func show_progress(status: String, visits: int) -> void:
	_progress_status = status
	_visits = visits
	var text: String
	match status:
		"offline": text = GameText.text("world.progress.offline", "Offline")
		"loading": text = GameText.text("world.progress.loading", "Loading")
		"loaded": text = GameText.text("world.progress.loaded", "Loaded")
		"saved": text = GameText.text("world.progress.saved", "Saved")
		"unknown": text = GameText.text("world.progress.unknown", "Save unconfirmed")
		"local": text = GameText.text("world.progress.local", "Local only")
		_: text = GameText.text("world.progress.unavailable", "Unavailable")
	_progress.text = GameText.text("world.progress", "Progress: {status} | Visits: {visits}", {"status": text, "visits": visits})

func show_sync_health(state: String, details: SessionSyncHealth) -> void:
	_sync_state = state
	_sync_reason = details.pause_reason if details != null else ""
	_render_health()

func _render_health() -> void:
	var text: String
	match _sync_state:
		"HEALTHY": text = GameText.text("world.sync.healthy", "Healthy")
		"STALLED": text = GameText.text("world.sync.stalled", "Stalled")
		"PAUSED": text = GameText.text("world.sync.paused", "Paused")
		"RECOVERING": text = GameText.text("world.sync.recovering", "Recovering")
		_: text = GameText.text("world.sync.unknown", "Unknown")
	# Keep diagnostic codes unchanged; only game-authored descriptions are translated.
	var suffix := " (%s)" % _sync_reason if not _sync_reason.is_empty() else ""
	_health.text = GameText.text("world.sync", "Sync: {state}{reason}", {"state": text, "reason": suffix})

func _render_status() -> void:
	match _status_value:
		"offline": _status.text = GameText.text("world.status.offline", "Offline")
		"joining": _status.text = GameText.text("world.status.joining", "Joining...")
		"ready": _status.text = GameText.text("world.status.ready", "Ready")
		"leaving": _status.text = GameText.text("world.status.leaving", "Leaving...")
		"failed": _status.text = GameText.text("world.status.failed", "Connection failed ({code}). Please try again.", {"code": _error_code})
		_: _status.text = _status_value

func _refresh_text() -> void:
	_join.text = GameText.text("world.join", "Join")
	_leave.text = GameText.text("world.leave", "Leave")
	_settings.text = GameText.text("world.settings", "Settings")
	# Owner-authored titles and player names are content, not translation keys.
	_title.text = GameText.text("world.title", "Continuous multiplayer session") if _configured_title == "Continuous multiplayer session" else _configured_title
	_render_status()
	show_count(_online_count)
	show_progress(_progress_status, _visits)
	_render_health()
	_render_notices()

func member_joined(member: SessionMember) -> void:
	_notice(member, "joined")

func member_left(member: SessionMember) -> void:
	_notice(member, "left")

func clear_notices() -> void:
	_notices.clear()
	_render_notices()

func _notice(member: SessionMember, action: String) -> void:
	var notice := Notice.new()
	notice.player_name = member.display_name.strip_edges().replace("\n", " ").replace("\r", " ").left(80)
	notice.action = action
	_notices.append(notice)
	if _notices.size() > _notice_limit: _notices.pop_front()
	_render_notices()

func _render_notices() -> void:
	var lines: Array[String] = []
	for notice: Notice in _notices:
		var name_text := notice.player_name if not notice.player_name.is_empty() else GameText.text("world.player", "Player")
		lines.append(GameText.text("world.notice.joined", "{name} joined", {"name": name_text}) if notice.action == "joined" else GameText.text("world.notice.left", "{name} left", {"name": name_text}))
	# Plain Label text treats names as text, never as rich-text markup.
	_board.text = GameText.text("world.notices", "Session notices") + ("\n" + "\n".join(lines) if not lines.is_empty() else "")
