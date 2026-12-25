class_name ChatOverlay
extends PanelContainer

const LobbyTheme := preload("res://addons/gamewave_sdk/platform/ui/lobby/lobby_theme.gd")
const MAX_CHAT_TEXT_LENGTH := 1000

signal message_submitted(text: String)
signal closed()
signal channel_selected(channel: String)

var chat_log: RichTextLabel
var chat_input: LineEdit
var title_label: Label
var channel_label: Label
var send_button: Button
var lobby_tab: Button
var room_tab: Button
var local_player_id: String = ""

var _built := false
var _composer_enabled := true
var _sending := false
var _message_count := 0
var _messages: Array[Dictionary] = []
var _empty_label: Label
var _feedback_label: Label
var _title_icon: TextureRect
var _close_button: Button

func _init() -> void:
	_build_ui()

func _enter_tree() -> void:
	if not i18n.language_changed.is_connected(_refresh_messages):
		i18n.language_changed.connect(_refresh_messages)
	_refresh_messages()

func _exit_tree() -> void:
	if i18n.language_changed.is_connected(_refresh_messages):
		i18n.language_changed.disconnect(_refresh_messages)

func _ready() -> void:
	SdkText.bind_layout(self)
	GameWaveTheme.apply(self)
	_title_icon.texture = LobbyTheme.icon("chat", get_theme_color("accent", "GameWaveUI"), 22)
	send_button.icon = LobbyTheme.icon("send", get_theme_color("font_color", "AccentButton"), 18)
	_close_button.icon = LobbyTheme.icon("close", get_theme_color("font_color", "Button"), 18)
	visibility_changed.connect(_apply_send_state)
	if size.x < 330.0 and anchor_left == 1.0 and anchor_right == 1.0:
		offset_left = offset_right - 330.0
	if size.y < 400.0 and anchor_top == 1.0 and anchor_bottom == 1.0:
		offset_top = offset_bottom - 430.0
	_apply_send_state()

func set_title(value: String) -> void:
	if title_label != null:
		SdkText.assign(title_label, "text", value)

func set_channel(value: String) -> void:
	if channel_label != null:
		SdkText.assign(channel_label, "text", func() -> String: return _display_channel(value))

func set_channel_tabs(selected: String, has_room: bool, busy: bool = false) -> void:
	lobby_tab.set_pressed_no_signal(selected == "lobby")
	room_tab.set_pressed_no_signal(selected == "room")
	lobby_tab.disabled = busy
	room_tab.disabled = busy or not has_room
	SdkText.assign(room_tab, "tooltip_text", func() -> String: return SdkText.text("sdk.visible_to_room_members", "Visible to room members") if has_room else SdkText.text("sdk.available_after_joining_a_room", "Available after joining a room"))

func set_composer_enabled(value: bool) -> void:
	_composer_enabled = value
	_apply_send_state()

func set_sending(value: bool) -> void:
	_sending = value
	_apply_send_state()

func show_feedback(text: String, is_error: bool = false) -> void:
	if _feedback_label == null:
		return
	var value := text.strip_edges()
	SdkText.assign(_feedback_label, "text", value)
	_feedback_label.visible = value != ""
	_feedback_label.theme_type_variation = &"GameWaveError" if is_error else &"GameWaveInfo"

func _show_feedback_binding(renderer: Callable, is_error: bool = false) -> void:
	if _feedback_label == null:
		return
	SdkText.assign(_feedback_label, "text", func() -> String:
		var rendered := str(renderer.call()).strip_edges()
		_feedback_label.visible = not rendered.is_empty()
		return rendered)
	_feedback_label.theme_type_variation = &"GameWaveError" if is_error else &"GameWaveInfo"

func append_message(message: Dictionary) -> void:
	if chat_log == null:
		return
	var sender_id := str(message.get("sender_id", message.get("user_id", message.get("player_id", ""))))
	var record := {
		"sender_id": sender_id,
		"sender": LobbyTheme.player_name({
			"username": message.get("username", ""),
			"sender_id": sender_id,
			"user_id": message.get("user_id", ""),
			"player_id": message.get("player_id", ""),
		}),
		"time": _message_time(message),
		"text": _message_text(message.get("content", {})),
	}
	_messages.append(record)
	if _message_count > 0:
		chat_log.text += "\n\n"
	chat_log.text += _format_message_block(record)
	_message_count += 1
	_update_empty_state()

func _format_message_block(record: Dictionary) -> String:
	var own := local_player_id != "" and str(record.sender_id) == local_player_id
	var pieces: Array[String] = []
	var time_text: String = record.time
	if time_text != "":
		pieces.append(time_text)
	pieces.append((SdkText.text("sdk.you", "You · ") if own else "") + str(record.sender))
	var prefix := "  ".join(pieces)
	var color := get_theme_color("info" if own else "muted", "GameWaveUI")
	var caption_size := get_theme_font_size("font_size", "GameWaveCaption")
	return "[font_size=%d][color=#%s]%s[/color][/font_size]\n%s" % [caption_size, color.to_html(false), _escape_text(prefix), _escape_text(str(record.text))]

func _refresh_messages() -> void:
	if chat_log == null or _messages.is_empty():
		return
	var blocks := PackedStringArray()
	blocks.resize(_messages.size())
	for index in _messages.size():
		blocks[index] = _format_message_block(_messages[index])
	chat_log.text = "\n\n".join(blocks)
	_message_count = _messages.size()
	_update_empty_state()

func clear_messages() -> void:
	_messages.clear()
	if chat_log != null:
		SdkText.assign(chat_log, "text", "")
	_message_count = 0
	_update_empty_state()

func reopen() -> void:
	show()
	_apply_send_state()
	call_deferred("_focus_composer_if_visible")

func _focus_composer_if_visible() -> void:
	if chat_input != null and chat_input.is_visible_in_tree():
		chat_input.grab_focus()

func _display_channel(value: String) -> String:
	match value:
		"lobby", "Lobby", "Lobby Channel", "World", "World Channel":
			return SdkText.text("sdk.world_channel", "World Channel")
		"room", "Room", "Room Channel":
			return SdkText.text("sdk.room_channel", "Room Channel")
		_:
			return value

func _build_ui() -> void:
	if _built:
		return
	_built = true
	custom_minimum_size = Vector2(300, 310)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = true
	add_child(scroll)
	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(layout)

	var header := HBoxContainer.new()
	layout.add_child(header)

	var title_icon := TextureRect.new()
	_title_icon = title_icon
	title_icon.custom_minimum_size = Vector2(24, 24)
	title_icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	header.add_child(title_icon)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	header.add_child(title_box)

	title_label = Label.new()
	SdkText.assign(title_label, "text", func() -> String: return SdkText.text("sdk.chat", "Chat"))
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_box.add_child(title_label)

	channel_label = Label.new()
	SdkText.assign(channel_label, "text", func() -> String: return SdkText.text("sdk.world_channel", "World Channel"))
	channel_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	SdkText.assign(channel_label, "tooltip_text", func() -> String: return SdkText.text("sdk.current_chat_channel", "Current chat channel"))
	channel_label.theme_type_variation = &"GameWaveCaption"
	title_box.add_child(channel_label)

	var close_button := Button.new()
	_close_button = close_button
	close_button.theme_type_variation = "QuietButton"
	SdkText.assign(close_button, "tooltip_text", func() -> String: return SdkText.text("sdk.close_chat", "Close chat"))
	close_button.custom_minimum_size = Vector2(36, 34)
	close_button.focus_mode = Control.FOCUS_ALL
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	layout.add_child(tabs)
	var group := ButtonGroup.new()
	for channel in ["lobby", "room"]:
		var button := Button.new()
		SdkText.assign(button, "text", func() -> String: return SdkText.text("sdk.world", "World") if channel == "lobby" else SdkText.text("sdk.room", "Room"))
		button.toggle_mode = true
		button.button_group = group
		button.theme_type_variation = &"GameWaveChatTab"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		SdkText.assign(button, "tooltip_text", func() -> String: return SdkText.text("sdk.visible_to_all_players_in_this_game", "Visible to all players in this game") if channel == "lobby" else SdkText.text("sdk.visible_to_room_members", "Visible to room members"))
		button.pressed.connect(func() -> void: channel_selected.emit(channel))
		tabs.add_child(button)
		if channel == "lobby":
			lobby_tab = button
		else:
			room_tab = button
	set_channel_tabs("lobby", false)

	var log_panel := PanelContainer.new()
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(log_panel)

	var log_stack := Control.new()
	log_stack.clip_contents = true
	log_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_panel.add_child(log_stack)

	chat_log = RichTextLabel.new()
	chat_log.theme_type_variation = &"GameWaveChatLog"
	chat_log.bbcode_enabled = true
	chat_log.fit_content = false
	chat_log.scroll_active = true
	chat_log.scroll_following = true
	chat_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_log.selection_enabled = true
	chat_log.focus_mode = Control.FOCUS_CLICK
	chat_log.clip_contents = true
	chat_log.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chat_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_log.custom_minimum_size = Vector2(0, 100)
	log_stack.add_child(chat_log)

	_empty_label = Label.new()
	SdkText.assign(_empty_label, "text", func() -> String: return SdkText.text("sdk.no_messages_yet", "No messages yet"))
	_empty_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.theme_type_variation = &"GameWaveMuted"
	_empty_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_stack.add_child(_empty_label)

	_feedback_label = Label.new()
	_feedback_label.visible = false
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_label.theme_type_variation = &"GameWaveInfo"
	layout.add_child(_feedback_label)

	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 8)
	layout.add_child(input_row)

	chat_input = LineEdit.new()
	SdkText.assign(chat_input, "placeholder_text", func() -> String: return SdkText.text("sdk.message", "Message"))
	chat_input.max_length = MAX_CHAT_TEXT_LENGTH
	chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_input.focus_mode = Control.FOCUS_ALL
	chat_input.text_submitted.connect(_on_text_submitted)
	chat_input.text_changed.connect(_on_input_changed)
	input_row.add_child(chat_input)

	send_button = Button.new()
	SdkText.assign(send_button, "text", func() -> String: return SdkText.text("sdk.send", "Send"))
	send_button.theme_type_variation = "AccentButton"
	SdkText.assign(send_button, "tooltip_text", func() -> String: return SdkText.text("sdk.send_message", "Send message"))
	send_button.custom_minimum_size = Vector2(56, 36)
	send_button.focus_mode = Control.FOCUS_ALL
	send_button.pressed.connect(_on_send_pressed)
	input_row.add_child(send_button)
	_update_empty_state()
	_apply_send_state()

func _apply_send_state() -> void:
	var can_edit := _composer_enabled and not _sending and visible
	var has_text := chat_input != null and chat_input.text.strip_edges() != ""
	if chat_input != null:
		chat_input.editable = can_edit
		SdkText.assign(chat_input, "placeholder_text", func() -> String: return SdkText.text("sdk.sending", "Sending...") if _sending else SdkText.text("sdk.message", "Message"))
	if send_button != null:
		send_button.disabled = not can_edit or not has_text
		SdkText.assign(send_button, "tooltip_text", func() -> String: return SdkText.text("sdk.sending_ceafde", "Sending") if _sending else SdkText.text("sdk.send_message", "Send message"))

func _update_empty_state() -> void:
	if _empty_label != null:
		_empty_label.visible = _message_count == 0

func _on_close_pressed() -> void:
	if chat_input != null:
		chat_input.release_focus()
	hide()
	_apply_send_state()
	closed.emit()

func _on_text_submitted(text: String) -> void:
	_try_submit(text)

func _on_send_pressed() -> void:
	if chat_input == null:
		return
	_try_submit(chat_input.text)

func _on_input_changed(_value: String) -> void:
	if chat_input != null and chat_input.text == "":
		show_feedback("")
	_apply_send_state()

func _try_submit(value: String) -> void:
	if not visible or not _composer_enabled or _sending:
		return
	var text := value.strip_edges()
	if text == "":
		_show_feedback_binding(func() -> String: return SdkText.text("sdk.message_cannot_be_empty", "Message cannot be empty"), true)
		_apply_send_state()
		return
	show_feedback("")
	message_submitted.emit(text)

func _message_text(content: Variant) -> String:
	if content is Dictionary:
		return str(content.get("text", JSON.stringify(content)))
	if content is String:
		var parsed: Variant = JSON.parse_string(content)
		if parsed is Dictionary:
			return str(parsed.get("text", content))
		return content
	return str(content)

func _message_prefix(message: Dictionary, sender: String, own: bool) -> String:
	var pieces: Array[String] = []
	var time_text := _message_time(message)
	if time_text != "":
		pieces.append(time_text)
	pieces.append((SdkText.text("sdk.you", "You · ") if own else "") + sender)
	return "  ".join(pieces)

func _message_time(message: Dictionary) -> String:
	var raw := str(message.get("create_time", message.get("created_at", message.get("time", ""))))
	if raw.length() >= 16 and raw.substr(10, 1) == "T":
		return raw.substr(11, 5)
	return ""

func _escape_text(value: String) -> String:
	return value.replace("[", "[lb]")
