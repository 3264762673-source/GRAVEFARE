class_name LobbyScreen
extends Control

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const ChatOverlayScript := preload("res://addons/gamewave_sdk/platform/ui/chat/chat_overlay.gd")
const Ui := preload("res://addons/gamewave_sdk/platform/ui/lobby/lobby_theme.gd")
const AUTO_ROOM_REFRESH_SECONDS := 3.0
## Service rejections carry the machine reason in `message` whenever the service
## has no prose for the case, so the lobby must not echo a bare code: a host that
## only saw `INVALID_ARGUMENT` could not tell that the room capacity was outside
## the published release's player range. Known reasons get a sentence, the code
## stays in parentheses for support, and an unknown reason shows its own text.


signal game_requested(context: Dictionary)
signal return_to_lobby_requested()
signal retry_requested()

@export var game_id := ""
@export var mode := "multiplayer"
@export var region := "local"
@export var player_id := "player-1"
@export var game_title := ""
@export var lobby_options: Dictionary = {}

var main_panel: PanelContainer
var title_label: Label
var room_list: ItemList
var room_name_input: LineEdit
var create_dialog: ConfirmationDialog
var ready_button: Button
var start_button: Button
var chat_overlay: PanelContainer
var chat_log: RichTextLabel
var chat_input: LineEdit
var status_label: Label
var room_detail_label: Label
var retry_button: Button
var reopen_chat_button: Button
var game_over_panel: PanelContainer
var return_lobby_button: Button

var _chat: Variant
var _game: Variant
var _lobby: Variant
var _lobby_signal_source: Variant
var _chat_message_count := 0
var _message_ids: Dictionary = {}
var _lifecycle_ready := true
var _transport_status := false
var _requested_session := ""
var _chat_scope_key := ""
var _chat_tab := "lobby"
var _chat_room_id := ""
var _chat_revision := 0
var _chat_drafts: Dictionary = {}
var _switching_chat := false
var _chat_retry := false
var _chat_buffer: Array = []
var _gameplay_active := false
var _busy := false
var _refreshing := false
var _sending_chat := false
var _chat_ready := false
var _compact := false
var _chat_auto_hidden := false
var _game_over_visible := false
var _columns: BoxContainer
var _chat_slot: Control
var _welcome: VBoxContainer
var _room_content: VBoxContainer
var _members: VBoxContainer
var _room_count: Label
var _empty_rooms: VBoxContainer
var _connection_label: Label
var _room_hint: Label
var _dialog_hint: Label
var _create_error_active := false
var _create_button: Button
var _leave_button: Button
var _room_scroll: ScrollContainer
var _page_margin: MarginContainer
var _modal_shade: PanelContainer
var _create_form: VBoxContainer
var _room_refresh_timer: Timer

func set_lifecycle_state(value: String) -> void:
	_transport_status = value in ["transport_connecting", "transport_ready"]
	_lifecycle_ready = value in ["lobby_ready", "lobby_control_ready", "waiting_start", "waiting_runtime", "connection_ready", "transport_connecting", "transport_ready"]
	var labels := _lifecycle_labels()
	if value in labels:
		_set_status(func() -> String: return str(_lifecycle_labels()[value]))
	if value == "recovering_lobby_control":
		_set_status(func() -> String: return SdkText.text("sdk.restoring_lobby_control", "Restoring lobby control"))
	elif value == "lobby_control_ready":
		_set_status(func() -> String: return SdkText.text("sdk.lobby_control_connected", "Lobby control connected"))
	if retry_button != null:
		retry_button.visible = value == "error"
	_update_controls()
	if _lifecycle_ready:
		_refresh_chat()

func show_lifecycle_error(result: SdkResult) -> void:
	_lifecycle_ready = false
	var reenter := result.error != null and result.error.code == "WORLD_CONTROL_REENTER_REQUIRED"
	if reenter: set_gameplay_active(false)
	if retry_button != null:
		retry_button.visible = not reenter
	_show_error(result)
	_update_controls()

func _enter_tree() -> void:
	if not i18n.language_changed.is_connected(_on_language_changed):
		i18n.language_changed.connect(_on_language_changed)
	_on_language_changed()

func _exit_tree() -> void:
	if i18n.language_changed.is_connected(_on_language_changed):
		i18n.language_changed.disconnect(_on_language_changed)

func _ready() -> void:
	SdkText.bind_layout(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameWaveTheme.apply(self)
	_build_ui()
	_build_room_refresh_timer()
	resized.connect(_layout_changed)
	_layout_changed.call_deferred()
	_connect_lobby_signals()
	_update_controls()

func set_services(lobby_value: Variant, chat_value: Variant, game_value: Variant) -> void:
	if _lobby == lobby_value and _chat == chat_value and _game == game_value:
		return
	_disconnect_lobby_signals()
	_lobby = lobby_value
	_chat = chat_value
	_game = game_value
	if is_node_ready():
		_connect_lobby_signals()
		_on_rooms_changed(_lobby.rooms)
		_on_room_changed(_lobby.current_room)
		_update_controls()

func set_gameplay_active(value: bool) -> void:
	_gameplay_active = value
	if not value:
		_game_over_visible = false
		if game_over_panel != null:
			game_over_panel.hide()
	else:
		_chat_auto_hidden = true
		if chat_overlay != null:
			chat_overlay.hide()
	_layout_changed.call_deferred()
	if main_panel != null:
		main_panel.visible = not value
	if reopen_chat_button != null:
		reopen_chat_button.visible = is_instance_valid(chat_overlay) and not chat_overlay.visible

func show_game_over_actions(message: String = "Game ended") -> void:
	_gameplay_active = true
	_game_over_visible = true
	if main_panel != null:
		main_panel.hide()
	if game_over_panel != null:
		var title := game_over_panel.get_node_or_null("Layout/Title") as Label
		if title != null:
			if message == "Game ended":
				SdkText.assign(title, "text", func() -> String: return SdkText.text("sdk.game_ended", "Game ended"))
			else:
				SdkText.assign(title, "text", message)
		game_over_panel.show()
	_layout_changed.call_deferred()

func return_to_lobby() -> SdkDataResult:
	if return_lobby_button != null:
		return_lobby_button.disabled = true
		SdkText.assign(return_lobby_button, "text", func() -> String: return SdkText.text("sdk.returning", "Returning..."))
	var result: SdkDataResult
	if _current_room_finished() and not _lifecycle_ready:
		_lobby.reset_session()
		result = SdkResultScript.success({"status": "left_local", "reason": "ended_room"})
	else:
		result = await leave_room()
	if result.ok:
		_game_over_visible = false
		if game_over_panel != null:
			game_over_panel.hide()
		set_gameplay_active(false)
		await refresh_rooms()
	else:
		_show_error(result)
	if return_lobby_button != null:
		return_lobby_button.disabled = false
		SdkText.assign(return_lobby_button, "text", func() -> String: return SdkText.text("sdk.back_to_lobby", "Back to Lobby"))
	return result

func refresh_rooms(show_status: bool = true) -> SdkDataResult:
	if _refreshing:
		return SdkResultScript.failure("REQUEST_IN_PROGRESS", SdkText.text("sdk.refreshing_room_list", "Refreshing room list"))
	_refreshing = true
	_update_controls()
	var result: SdkDataResult = await _invoke_lobby("list_rooms", [{"game_id": game_id, "mode": mode, "region": region}])
	_refreshing = false
	_update_controls()
	if result.ok:
		if show_status:
			_set_status(func() -> String: return SdkText.text("sdk.room_list_updated_select_a_room_to_join", "Room list updated. Select a room to join"))
	elif show_status:
		_show_error(result)
	return result

func create_room() -> SdkDataResult:
	var name := room_name_input.text.strip_edges()
	if name == "" or name.length() > 64:
		var invalid := SdkResultScript.failure("INVALID_ARGUMENT", SdkText.text("sdk.enter_a_room_name_with_1_64_characters", "Enter a room name with 1-64 characters"))
		_show_create_error(invalid, "", func() -> String: return SdkText.text("sdk.enter_a_room_name_with_1_64_characters", "Enter a room name with 1-64 characters"))
		return invalid
	_clear_create_error()
	var result: SdkDataResult = await _invoke_lobby("create_room", [name, _lobby_options()])
	if result.ok:
		create_dialog.hide()
		room_name_input.clear()
		await _hydrate_chat()
		await refresh_rooms(false)
		_set_status(func() -> String: return SdkText.text("sdk.created_room_s", "Created room: %s") % name)
	else:
		# A room the service refuses for a reason it does not describe is almost
		# always a capacity outside the published range, which is invisible to
		# the host; say so, without replacing a service explanation.
		_show_create_error(result, func() -> String: return SdkText.text("sdk.a_capacity_outside_the_published_player_range_is_the_usual_cause", "a capacity outside the published player range is the usual cause"))
	_update_controls()
	return result

func join_selected_room() -> SdkDataResult:
	var selected := room_list.get_selected_items()
	if selected.is_empty():
		var invalid := SdkResultScript.failure("ROOM_NOT_SELECTED", SdkText.text("sdk.select_a_room_first", "Select a room first"))
		_show_error(invalid, "", func() -> String: return SdkText.text("sdk.select_a_room_first", "Select a room first"))
		return invalid
	var room: Variant = room_list.get_item_metadata(selected[0])
	if not (room is Dictionary):
		var invalid := SdkResultScript.failure("ROOM_NOT_SELECTED", SdkText.text("sdk.selected_room_data_is_invalid", "Selected room data is invalid"))
		_show_error(invalid, "", func() -> String: return SdkText.text("sdk.selected_room_data_is_invalid", "Selected room data is invalid"))
		return invalid
	var room_id := str(room.get("room_id", ""))
	if room_id == "":
		var invalid := SdkResultScript.failure("ROOM_NOT_SELECTED", SdkText.text("sdk.selected_room_is_missing_room_id", "Selected room is missing room_id"))
		_show_error(invalid, "", func() -> String: return SdkText.text("sdk.selected_room_is_missing_room_id", "Selected room is missing room_id"))
		return invalid
	var result: SdkDataResult = await _invoke_lobby("join_room", [room_id, _lobby_options()])
	if result.ok:
		await _hydrate_chat()
		await refresh_rooms(false)
		_set_status(func() -> String: return SdkText.text("sdk.joined_room_s", "Joined room: %s") % str(room.get("name", room_id)))
	else:
		_show_error(result)
	_update_controls()
	return result

func set_ready(ready: bool) -> SdkDataResult:
	var result: SdkDataResult = await _invoke_lobby("set_ready", [ready])
	if result.ok:
		ready_button.set_pressed_no_signal(ready)
		_set_status(func() -> String: return "%s" % (SdkText.text("sdk.ready", "Ready") if ready else SdkText.text("sdk.not_ready", "Not Ready")))
	else:
		_show_error(result)
	_update_controls()
	return result

func start_game() -> SdkDataResult:
	var result: SdkDataResult = await _invoke_lobby("start_game", [{
		"game_id": game_id,
		"mode": mode,
		"region": region,
		"player_id": player_id,
	}])
	if not result.ok:
		_show_error(result)
	_update_controls()
	return result

func leave_room() -> SdkDataResult:
	var result: SdkDataResult = await _invoke_lobby("leave_room")
	if result.ok:
		await refresh_rooms(false)
		_set_status(func() -> String: return SdkText.text("sdk.left_room", "Left room"))
	else:
		_show_error(result)
	_update_controls()
	return result

func send_chat(content: String = "") -> SdkDataResult:
	if _sending_chat:
		return SdkResultScript.failure("REQUEST_IN_PROGRESS", SdkText.text("sdk.message_is_being_sent", "Message is being sent"))
	var text := content.strip_edges()
	if text == "":
		text = chat_input.text.strip_edges()
	if text == "":
		return SdkResultScript.failure("INVALID_ARGUMENT", SdkText.text("sdk.chat_content_cannot_be_empty", "Chat content cannot be empty"))
	if not _chat_ready:
		return SdkResultScript.failure("CHAT_NOT_READY", SdkText.text("sdk.wait_for_channel_connection_to_complete", "Wait for channel connection to complete"))
	var revision := _chat_revision
	_sending_chat = true
	_update_controls()
	chat_overlay.set_sending(true)
	chat_overlay.show_feedback("")
	var result: SdkDataResult = await _invoke_chat("send_chat", [{"text": text}])
	_sending_chat = false
	chat_overlay.set_sending(false)
	_update_controls()
	if revision != _chat_revision:
		return result
	if result.ok:
		if chat_input.text.strip_edges() == text:
			chat_input.clear()
	else:
		var error_renderer := _error_renderer(result.error)
		_show_error(result)
		chat_overlay._show_feedback_binding(error_renderer, true)
	return result

func _build_ui() -> void:
	main_panel = PanelContainer.new()
	main_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_panel.theme_type_variation = &"GameWaveBackdrop"
	add_child(main_panel)
	_page_margin = MarginContainer.new()
	for edge in ["left", "right"]:
		_page_margin.add_theme_constant_override("margin_" + edge, 32)
	for edge in ["top", "bottom"]:
		_page_margin.add_theme_constant_override("margin_" + edge, 24)
	main_panel.add_child(_page_margin)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page_margin.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 20)
	scroll.add_child(content)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	content.add_child(header)
	var mark := TextureRect.new()
	mark.texture = Ui.icon("gamepad", get_theme_color("accent", "GameWaveUI"), 28)
	mark.custom_minimum_size = Vector2(28, 28)
	header.add_child(mark)
	header.add_child(_label("GameWave"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	_connection_label = _label(func() -> String: return SdkText.text("sdk.connecting_522508", "*  Connecting"), &"GameWaveCaption")
	header.add_child(_connection_label)
	retry_button = _button(func() -> String: return SdkText.text("sdk.reconnect", "Reconnect"), "refresh")
	retry_button.hide()
	retry_button.pressed.connect(func() -> void: retry_requested.emit())
	header.add_child(retry_button)

	var hero := VBoxContainer.new()
	hero.add_theme_constant_override("separation", 6)
	content.add_child(hero)
	title_label = _label(_display_title, &"GameWaveTitle")
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	SdkText.assign(title_label, "tooltip_text", _display_title)
	hero.add_child(title_label)
	hero.add_child(_label(func() -> String: return SdkText.text("sdk.find_your_teammates_and_start_the_next_adventure", "Find your teammates and start the next adventure."), &"GameWaveMuted"))

	_columns = BoxContainer.new()
	_columns.add_theme_constant_override("separation", 18)
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_columns)
	_columns.add_child(_build_rooms_panel())
	_columns.add_child(_build_room_panel())
	_chat_slot = Control.new()
	_chat_slot.custom_minimum_size = Vector2(334, 390)
	_chat_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_slot.resized.connect(func() -> void: _layout_chat.call_deferred())
	_chat_slot.item_rect_changed.connect(func() -> void: _layout_chat.call_deferred())
	_columns.add_child(_chat_slot)

	status_label = _label(func() -> String: return SdkText.text("sdk.connecting_lobby_82afc2", "Connecting lobby..."), &"GameWaveCaption")
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(status_label)
	_build_create_dialog()
	_build_chat_overlay()
	_build_game_over_panel()

func _build_room_refresh_timer() -> void:
	_room_refresh_timer = Timer.new()
	_room_refresh_timer.wait_time = AUTO_ROOM_REFRESH_SECONDS
	_room_refresh_timer.autostart = true
	_room_refresh_timer.one_shot = false
	_room_refresh_timer.timeout.connect(_on_room_refresh_timeout)
	add_child(_room_refresh_timer)

func _build_rooms_panel() -> PanelContainer:
	var panel := _panel()
	panel.custom_minimum_size = Vector2(260, 390)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	panel.add_child(layout)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	layout.add_child(header)
	var title := _label(func() -> String: return SdkText.text("sdk.room_list", "Room List"), &"GameWaveHeading")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_room_count = _label("0", &"GameWaveMuted")
	header.add_child(_room_count)
	layout.add_child(_label(func() -> String: return SdkText.text("sdk.select_a_room_to_join", "Select a room to join"), &"GameWaveCaption"))
	var list_host := Control.new()
	list_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_host.custom_minimum_size.y = 220
	layout.add_child(list_host)
	room_list = ItemList.new()
	room_list.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	room_list.allow_reselect = true
	room_list.max_columns = 1
	room_list.max_text_lines = 2
	room_list.fixed_icon_size = Vector2i(30, 30)
	room_list.add_theme_constant_override("v_separation", 16)
	room_list.add_theme_constant_override("h_separation", 14)
	room_list.add_theme_constant_override("line_separation", 8)
	room_list.item_selected.connect(_on_room_selected)
	room_list.resized.connect(func() -> void: room_list.fixed_column_width = maxi(0, int(room_list.size.x) - 10))
	list_host.add_child(room_list)
	var empty_center := CenterContainer.new()
	empty_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	empty_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list_host.add_child(empty_center)
	_empty_rooms = VBoxContainer.new()
	_empty_rooms.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_rooms.add_theme_constant_override("separation", 12)
	empty_center.add_child(_empty_rooms)
	var icon := TextureRect.new()
	icon.texture = Ui.icon("users", get_theme_color("muted", "GameWaveUI"), 36)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_empty_rooms.add_child(icon)
	var empty_title := _label(func() -> String: return SdkText.text("sdk.no_rooms_yet", "No rooms yet"))
	empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_rooms.add_child(empty_title)
	var empty_copy := _label(func() -> String: return SdkText.text("sdk.create_a_room_and_wait_for_teammates_to_join", "Create a room and wait for teammates to join."), &"GameWaveCaption")
	empty_copy.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_rooms.add_child(empty_copy)
	return panel

func _build_room_panel() -> PanelContainer:
	var panel := _panel()
	panel.custom_minimum_size = Vector2(270, 390)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 16)
	panel.add_child(layout)
	layout.add_child(_label(func() -> String: return SdkText.text("sdk.my_room", "My Room"), &"GameWaveHeading"))
	_welcome = VBoxContainer.new()
	_welcome.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_welcome.alignment = BoxContainer.ALIGNMENT_CENTER
	_welcome.add_theme_constant_override("separation", 16)
	layout.add_child(_welcome)
	var icon := TextureRect.new()
	icon.texture = Ui.icon("gamepad", get_theme_color("accent", "GameWaveUI"), 56)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_welcome.add_child(icon)
	var heading := _label(func() -> String: return SdkText.text("sdk.better_together", "Better together"), &"GameWaveHeading")
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_welcome.add_child(heading)
	var description := _label(func() -> String: return SdkText.text("sdk.create_your_room_or_join_a_squad_on_the_left_when_everyone_is_rea", "Create your room, or join a squad on the left.\nWhen everyone is ready, the host starts the game."), &"GameWaveMuted")
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_welcome.add_child(description)
	_create_button = _button(func() -> String: return SdkText.text("sdk.create_room", "Create Room"), "plus", true)
	_create_button.custom_minimum_size.y = 48
	_create_button.pressed.connect(_on_open_create_pressed)
	_welcome.add_child(_create_button)

	_room_content = VBoxContainer.new()
	_room_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_content.add_theme_constant_override("separation", 12)
	layout.add_child(_room_content)
	room_detail_label = _label("", &"GameWaveHeading")
	room_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	room_detail_label.max_lines_visible = 2
	_room_content.add_child(room_detail_label)
	_room_hint = _label("", &"GameWaveCaption")
	_room_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_content.add_child(_room_hint)
	_room_scroll = ScrollContainer.new()
	_room_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_room_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_scroll.custom_minimum_size.y = 96
	_room_content.add_child(_room_scroll)
	_members = VBoxContainer.new()
	_members.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_members.add_theme_constant_override("separation", 10)
	_room_scroll.add_child(_members)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	_room_content.add_child(actions)
	ready_button = _button(func() -> String: return SdkText.text("sdk.ready", "Ready"), "check")
	ready_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ready_button.toggle_mode = true
	ready_button.toggled.connect(_on_ready_toggled)
	actions.add_child(ready_button)
	start_button = _button(func() -> String: return SdkText.text("sdk.start_game", "Start Game"), "arrow", true)
	start_button.custom_minimum_size.y = 46
	start_button.pressed.connect(_on_start_pressed)
	start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(start_button)
	_leave_button = _button(func() -> String: return SdkText.text("sdk.leave_room", "Leave Room"))
	_leave_button.theme_type_variation = &"QuietButton"
	_leave_button.pressed.connect(_on_leave_pressed)
	_room_content.add_child(_leave_button)
	return panel

func _build_create_dialog() -> void:
	_modal_shade = PanelContainer.new()
	_modal_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_shade.theme_type_variation = &"GameWaveOverlay"
	_modal_shade.hide()
	add_child(_modal_shade)
	create_dialog = ConfirmationDialog.new()
	create_dialog.visibility_changed.connect(func() -> void: _modal_shade.visible = create_dialog.visible)
	SdkText.assign(create_dialog, "title", func() -> String: return SdkText.text("sdk.create_room", "Create Room"))
	create_dialog.dialog_hide_on_ok = false
	create_dialog.theme = theme
	SdkText.assign(create_dialog.get_ok_button(), "text", func() -> String: return SdkText.text("sdk.create_room", "Create Room"))
	create_dialog.get_ok_button().theme_type_variation = &"AccentButton"
	SdkText.assign(create_dialog.get_cancel_button(), "text", func() -> String: return SdkText.text("sdk.cancel", "Cancel"))
	create_dialog.confirmed.connect(_on_create_confirmed)
	add_child(create_dialog)
	var form := VBoxContainer.new()
	_create_form = form
	form.add_theme_constant_override("separation", 14)
	form.custom_minimum_size = Vector2(380, 150)
	create_dialog.add_child(form)
	form.add_child(_label(func() -> String: return SdkText.text("sdk.name_your_squad", "Name your squad"), &"GameWaveHeading"))
	form.add_child(_label(func() -> String: return SdkText.text("sdk.choose_a_name_so_teammates_can_find_you", "Choose a name so teammates can find you."), &"GameWaveMuted"))
	room_name_input = LineEdit.new()
	SdkText.assign(room_name_input, "placeholder_text", func() -> String: return SdkText.text("sdk.example_night_adventure_squad", "Example: Night adventure squad"))
	room_name_input.max_length = 64
	room_name_input.custom_minimum_size.y = 46
	room_name_input.text_submitted.connect(_on_room_name_submitted)
	room_name_input.text_changed.connect(_on_room_name_changed)
	form.add_child(room_name_input)
	_dialog_hint = _label(func() -> String: return SdkText.text("sdk.room_name_max_64_characters", "Room name max 64 characters"), &"GameWaveCaption")
	form.add_child(_dialog_hint)
	_on_room_name_changed("")

func _build_chat_overlay() -> void:
	chat_overlay = ChatOverlayScript.new()
	chat_overlay.custom_minimum_size = Vector2.ZERO
	chat_overlay.message_submitted.connect(send_chat)
	chat_overlay.channel_selected.connect(select_chat_channel)
	chat_overlay.closed.connect(_on_chat_overlay_closed)
	add_child(chat_overlay)
	chat_log = chat_overlay.chat_log
	chat_input = chat_overlay.chat_input
	reopen_chat_button = _button(func() -> String: return SdkText.text("sdk.open_chat", "Open Chat"), "chat")
	reopen_chat_button.pressed.connect(_on_reopen_chat_pressed)
	reopen_chat_button.hide()
	add_child(reopen_chat_button)

func _build_game_over_panel() -> void:
	game_over_panel = PanelContainer.new()
	game_over_panel.name = "GameOverPanel"
	game_over_panel.custom_minimum_size = Vector2(260, 112)
	game_over_panel.hide()
	add_child(game_over_panel)
	var layout := VBoxContainer.new()
	layout.name = "Layout"
	layout.add_theme_constant_override("separation", 10)
	game_over_panel.add_child(layout)
	var title := _label(func() -> String: return SdkText.text("sdk.game_ended", "Game ended"))
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(title)
	return_lobby_button = _button(func() -> String: return SdkText.text("sdk.back_to_lobby", "Back to Lobby"), "arrow", true)
	return_lobby_button.pressed.connect(_on_return_lobby_pressed)
	layout.add_child(return_lobby_button)

func _layout_changed() -> void:
	if _columns == null:
		return
	var compact := size.x < 1060 or size.y < 680
	_columns.vertical = size.x < 720
	_chat_slot.visible = not compact
	if compact and not _compact and not _gameplay_active and chat_overlay.visible:
		chat_overlay.hide()
		_chat_auto_hidden = true
		reopen_chat_button.show()
	elif not compact and not _gameplay_active and _chat_auto_hidden:
		_chat_auto_hidden = false
		chat_overlay.show()
		reopen_chat_button.hide()
	_compact = compact
	var padding := 16 if size.x < 720 else 32
	for edge in ["left", "right"]:
		_page_margin.add_theme_constant_override("margin_" + edge, padding)
	title_label.theme_type_variation = &"GameWaveHeading" if size.x < 720 else &"GameWaveTitle"
	_layout_chat.call_deferred()

func _layout_chat() -> void:
	if not is_instance_valid(chat_overlay):
		return
	if not _gameplay_active and not _compact:
		chat_overlay.position = _chat_slot.global_position - global_position
		chat_overlay.size = _chat_slot.size
	else:
		chat_overlay.size = Vector2(minf(354, size.x - 32), minf(380, size.y - 32))
		chat_overlay.position = size - chat_overlay.size - Vector2(16, 16)
	reopen_chat_button.size = Vector2(140, 44)
	reopen_chat_button.position = size - reopen_chat_button.size - Vector2(20, 20)
	if game_over_panel != null:
		game_over_panel.size = Vector2(minf(300, size.x - 32), 112)
		game_over_panel.position = Vector2((size.x - game_over_panel.size.x) * 0.5, maxf(20, size.y - game_over_panel.size.y - 28))
		game_over_panel.visible = _game_over_visible

func _panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return panel

func _label(text: Variant, variation: StringName = &"") -> Label:
	var label := Label.new()
	SdkText.assign(label, "text", text)
	label.theme_type_variation = variation
	return label

func _button(text: Variant, icon_name: String = "", primary: bool = false) -> Button:
	var button := Button.new()
	SdkText.assign(button, "text", text)
	button.custom_minimum_size.y = 40
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.theme_type_variation = &"AccentButton" if primary else &"Button"
	if icon_name != "":
		button.icon = Ui.icon(icon_name, get_theme_color("font_color", "AccentButton" if primary else "Button"), 18)
	return button

func _connect_lobby_signals() -> void:
	if _lobby == null or not (_lobby is Object):
		return
	_lobby_signal_source = _lobby
	_connect_lobby_signal("rooms_changed", "_on_rooms_changed")
	_connect_lobby_signal("room_changed", "_on_room_changed")
	_connect_lobby_signal("state_changed", "_on_lobby_state_changed")
	if is_instance_valid(_chat) and not _chat.chat_message_received.is_connected(_on_chat_message_received):
		_chat.chat_message_received.connect(_on_chat_message_received)
		if _chat.has_signal(&"_history_reconciled"):
			_chat.connect(&"_history_reconciled", _on_chat_history_reconciled)
	if is_instance_valid(_game) and not _game.connection_ready.is_connected(_on_connection_ready):
		_game.connection_ready.connect(_on_connection_ready)
		_game.connection_failed.connect(_show_error)

func _disconnect_lobby_signals() -> void:
	if is_instance_valid(_chat) and _chat.chat_message_received.is_connected(_on_chat_message_received):
		_chat.chat_message_received.disconnect(_on_chat_message_received)
		if _chat.has_signal(&"_history_reconciled") and _chat.is_connected(&"_history_reconciled", _on_chat_history_reconciled):
			_chat.disconnect(&"_history_reconciled", _on_chat_history_reconciled)
	if is_instance_valid(_game) and _game.connection_ready.is_connected(_on_connection_ready):
		_game.connection_ready.disconnect(_on_connection_ready)
		_game.connection_failed.disconnect(_show_error)
	if _lobby_signal_source == null or not (_lobby_signal_source is Object):
		return
	_disconnect_lobby_signal("rooms_changed", "_on_rooms_changed")
	_disconnect_lobby_signal("room_changed", "_on_room_changed")
	_disconnect_lobby_signal("state_changed", "_on_lobby_state_changed")
	_lobby_signal_source = null

func _connect_lobby_signal(signal_name: String, method_name: String) -> void:
	if not _lobby.has_signal(signal_name):
		return
	var callback := Callable(self, method_name)
	if not _lobby.is_connected(signal_name, callback):
		_lobby.connect(signal_name, callback)

func _disconnect_lobby_signal(signal_name: String, method_name: String) -> void:
	if not _lobby_signal_source.has_signal(signal_name):
		return
	var callback := Callable(self, method_name)
	if _lobby_signal_source.is_connected(signal_name, callback):
		_lobby_signal_source.disconnect(signal_name, callback)

func _invoke_lobby(method_name: String, args: Array = []) -> SdkDataResult:
	if not _lifecycle_ready:
		return SdkResultScript.failure("LOBBY_NOT_READY", SdkText.text("sdk.wait_for_platform_login_and_lobby_connection", "Wait for platform login and lobby connection"), 409)
	if _lobby == null:
		return SdkResultScript.failure("ONLINE_PROVIDER_NOT_CONFIGURED", SdkText.text("sdk.lobby_online_service_is_not_configured", "Lobby online service is not configured"))
	if not (_lobby is Object) or not _lobby.has_method(method_name):
		return SdkResultScript.failure("ONLINE_PROVIDER_UNSUPPORTED", SdkText.text("sdk.lobby_service_does_not_support_s", "Lobby service does not support %s") % method_name)
	var mutating := method_name != "list_rooms"
	if mutating and _busy:
		return SdkResultScript.failure("REQUEST_IN_PROGRESS", SdkText.text("sdk.processing_the_previous_operation_please_wait", "Processing the previous operation. Please wait"))
	if mutating:
		_busy = true
		_update_controls()
	var value: Variant = await _lobby.callv(method_name, args)
	if mutating:
		_busy = false
		_update_controls()
	return SdkResultScript.normalize(value)

func _invoke_chat(method_name: String, args: Array = []) -> SdkDataResult:
	if not _lifecycle_ready:
		return SdkResultScript.failure("LOBBY_NOT_READY", SdkText.text("sdk.wait_for_platform_login_and_lobby_connection", "Wait for platform login and lobby connection"), 409)
	if not is_instance_valid(_chat):
		return SdkResultScript.failure("CHAT_NOT_CONFIGURED", SdkText.text("sdk.chat_service_is_not_configured", "Chat service is not configured"))
	return SdkResultScript.normalize(await _chat.callv(method_name, args))

func _lobby_options() -> Dictionary:
	var options := lobby_options.duplicate(true)
	if str(options.get("game_id", "")) == "":
		options["game_id"] = game_id
	if str(options.get("mode", "")) == "":
		options["mode"] = mode
	if str(options.get("region", "")) == "":
		options["region"] = region
	if str(options.get("player_id", "")) == "":
		options["player_id"] = player_id
	return options

func select_chat_channel(channel: String) -> void:
	if channel not in ["lobby", "room"] or _sending_chat or _switching_chat:
		return
	if channel == "room" and not _has_current_room():
		return
	_chat_tab = channel
	await _refresh_chat()

func _hydrate_chat() -> void:
	if not _lifecycle_ready:
		return
	var room_id := str(_lobby.current_room.get("room_id", "")) if _has_current_room() else ""
	var room_changed := room_id != _chat_room_id
	if room_changed:
		_chat_room_id = room_id
		_chat_tab = "room" if room_id != "" else "lobby"
	var scope_key := "room:%s" % room_id if _chat_tab == "room" else "game:%s" % game_id
	if (scope_key == _chat_scope_key and not room_changed and not _chat_retry) or (_chat_tab == "lobby" and game_id == ""):
		return
	_chat_drafts[_chat_scope_key] = chat_input.text
	chat_input.text = str(_chat_drafts.get(scope_key, ""))
	_chat_scope_key = scope_key
	_chat_retry = false
	_chat_buffer.clear()
	_chat_revision += 1
	var revision := _chat_revision
	_chat_ready = false
	_switching_chat = true
	_update_controls()
	_clear_chat()
	_set_chat_channel(_chat_tab)
	chat_overlay._show_feedback_binding(func() -> String: return SdkText.text("sdk.loading_channel", "Loading channel..."))
	var joined: SdkDataResult
	if _chat_tab == "room":
		if is_instance_valid(_chat) and _chat.has_method("set_room"):
			_chat.set_room(room_id)
		joined = await _invoke_chat("join_chat", [{}])
	else:
		joined = await _invoke_chat("join_lobby_chat", [game_id, {}])
	if revision != _chat_revision:
		return
	if not joined.ok:
		_chat_retry = true
		_switching_chat = false
		chat_overlay._show_feedback_binding(func() -> String: return SdkText.text("sdk.channel_connection_failed_select_the_tab_to_retry", "Channel connection failed. Select the tab to retry"), true)
		_update_controls()
		return
	var history: SdkDataResult = await _invoke_chat("list_chat_history", [{}])
	if revision != _chat_revision:
		return
	if history.ok:
		for message in _result_data(history).get("messages", []):
			if message is Dictionary:
				_append_chat_message(message)
	for message in _chat_buffer:
		_append_chat_message(message)
	_chat_buffer.clear()
	if history.ok:
		chat_overlay.show_feedback("", false)
	else:
		chat_overlay._show_feedback_binding(func() -> String: return SdkText.text("sdk.history_is_temporarily_unavailable_select_the_tab_again_to_reload", "History is temporarily unavailable. Select the tab again to reload"), true)
	_chat_retry = not history.ok
	_switching_chat = false
	_chat_ready = true
	_update_controls()

func _refresh_chat() -> void:
	await _hydrate_chat()
	_update_controls()

func _on_rooms_changed(rooms: Array) -> void:
	room_list.clear()
	for room in rooms:
		if not (room is Dictionary):
			continue
		var index := room_list.add_item("", Ui.icon("users", get_theme_color("info", "GameWaveUI"), 30))
		room_list.set_item_metadata(index, room.duplicate(true))
		_render_room_label(index, room)
	SdkText.assign(_room_count, "text", str(room_list.item_count))
	_empty_rooms.visible = room_list.item_count == 0
	_update_controls()

func _on_language_changed() -> void:
	_refresh_room_labels()

func _refresh_room_labels() -> void:
	if room_list == null:
		return
	for index in room_list.item_count:
		var room: Variant = room_list.get_item_metadata(index)
		if room is Dictionary:
			_render_room_label(index, room)

func _render_room_label(index: int, room: Dictionary) -> void:
	var room_name := str(room.get("name", room.get("room_id", "")))
	var count := int(room.get("size", 0))
	var capacity := int(room.get("max_size", 0))
	var phase := str(room.get("phase", "OPEN"))
	var state: String
	if phase in ["STARTING", "CONNECTABLE", "IN_GAME", "RUNNING"]:
		state = SdkText.text("sdk.in_game", "In Game")
	elif capacity > 0 and count >= capacity:
		state = SdkText.text("sdk.room_full", "Full")
	else:
		state = SdkText.text("sdk.room_waiting", "Waiting")
	room_list.set_item_text(index, SdkText.text("sdk.room_list_item", "{name}   ·   {players} / {capacity} players", {
		"name": room_name.left(15) + ("…" if room_name.length() > 15 else ""),
		"players": count,
		"capacity": str(capacity) if capacity > 0 else "—",
	}))
	room_list.set_item_tooltip(index, room_name + " · " + state)

func _on_room_changed(_room: Dictionary) -> void:
	if _room.is_empty():
		_requested_session = ""
	_refresh_chat()
	_update_controls()

func _on_connection_ready(result: SdkDataResult) -> void:
	var data := _result_data(result)
	var session_id := str(data.get("session_id", data.get("game_session_id", "")))
	if session_id == "" or session_id == _requested_session:
		return
	_requested_session = session_id
	game_requested.emit(data.get("game_context", {}))
	if not _transport_status:
		_set_status(func() -> String: return SdkText.text("sdk.entering_game", "Entering game"))

func _on_chat_message_received(message: Dictionary) -> void:
	if _switching_chat:
		_chat_buffer.append(message)
	else:
		_append_chat_message(message)

func _on_chat_history_reconciled() -> void:
	if _switching_chat or not is_instance_valid(_chat):
		return
	_clear_chat()
	for message in _chat.messages:
		_append_chat_message(message)

func _lobby_state_labels() -> Dictionary:
	return {
		"idle": SdkText.text("sdk.lobby_connected", "Lobby connected"),
		"party": SdkText.text("sdk.joined_party", "Joined party"),
		"room": SdkText.text("sdk.waiting_for_teammates_the_host_starts_the_game", "Waiting for teammates; the host starts the game"),
		"starting": SdkText.text("sdk.waiting_for_game_service", "Waiting for game service"),
		"connectable": SdkText.text("sdk.entering_game", "Entering game"),
	}

func _on_lobby_state_changed(state: String) -> void:
	if state in _lobby_state_labels() and not _transport_status:
		_set_status(func() -> String: return str(_lobby_state_labels().get(state, "")))
	_update_controls()

func _on_room_selected(index: int) -> void:
	if _busy or _has_current_room() or room_list.is_item_disabled(index):
		return
	await join_selected_room()

func _append_chat_message(message: Dictionary) -> void:
	if chat_log == null:
		return
	var message_id := str(message.get("message_id", ""))
	if message_id != "":
		if _message_ids.has(message_id):
			return
		_message_ids[message_id] = true
	if chat_overlay != null:
		chat_overlay.append_message(message)
	_chat_message_count += 1

func _clear_chat() -> void:
	_chat_message_count = 0
	_message_ids.clear()
	if chat_overlay != null:
		chat_overlay.clear_messages()

func _update_controls() -> void:
	if not is_node_ready():
		return
	SdkText.assign(title_label, "text", _display_title)
	SdkText.assign(title_label, "tooltip_text", _display_title)
	var has_room := _has_current_room()
	var available := _lifecycle_ready and not _busy
	var room: Dictionary = _lobby.current_room if has_room else {}
	var host := str(room.get("host_user_id", ""))
	var phase := str(room.get("phase", room.get("status", ""))).to_upper()
	var playing := phase in ["STARTING", "CONNECTABLE", "ACTIVE"]
	var finished := _is_terminal_phase(phase)
	var members: Array = room.get("members", [])
	var minimum := int(room.get("raw", {}).get("release", {}).get("min_players", 0))
	if minimum <= 0:
		minimum = _published_minimum_players()
	if minimum <= 0:
		minimum = 1
	var everyone_ready := not members.is_empty()
	for member in members:
		if member is Dictionary:
			everyone_ready = everyone_ready and bool(member.get("ready", false)) and bool(member.get("online", true))
	var can_start := has_room and available and host == player_id and not playing and not finished and members.size() >= minimum and everyone_ready
	start_button.disabled = not can_start
	SdkText.assign(start_button, "text", func() -> String: return SdkText.text("sdk.game_ended_48341a", "Game Ended") if finished else (SdkText.text("sdk.starting", "Starting...") if playing else SdkText.text("sdk.start_game", "Start Game")))
	SdkText.assign(start_button, "tooltip_text", func() -> String: return SdkText.text("sdk.leave_the_room_before_creating_the_next_game", "Leave the room before creating the next game") if finished else (SdkText.text("sdk.only_the_host_can_start_the_game", "Only the host can start the game") if host != player_id else (SdkText.text("sdk.at_least_d_players_required", "At least %d players required") % minimum if members.size() < minimum else SdkText.text("sdk.waiting_for_all_players_to_be_ready", "Waiting for all players to be ready") if not everyone_ready else SdkText.text("sdk.start_game", "Start Game"))))
	ready_button.disabled = not has_room or not available or playing or finished
	_leave_button.disabled = not has_room or (not available and not finished)
	_create_button.disabled = not available
	create_dialog.get_ok_button().disabled = not available or room_name_input.text.strip_edges() == ""
	SdkText.assign(create_dialog.get_ok_button(), "text", func() -> String: return SdkText.text("sdk.creating", "Creating...") if _busy and create_dialog.visible else SdkText.text("sdk.create_room", "Create Room"))
	room_name_input.editable = not _busy
	SdkText.assign(_connection_label, "text", func() -> String: return SdkText.text("sdk.connected", "*  Connected") if _lifecycle_ready else SdkText.text("sdk.disconnected", "*  Disconnected"))
	_connection_label.add_theme_color_override("font_color", get_theme_color("accent" if _lifecycle_ready else "muted", "GameWaveUI"))
	for index in room_list.item_count:
		var item: Dictionary = room_list.get_item_metadata(index)
		var full := int(item.get("max_size", 0)) > 0 and int(item.get("size", 0)) >= int(item.get("max_size", 0))
		var started := str(item.get("game_session_id", "")) != ""
		room_list.set_item_disabled(index, not available or has_room or full or started)
	_update_room_details()
	if chat_overlay != null:
		chat_overlay.set_channel_tabs(_chat_tab, has_room, _switching_chat or _sending_chat or not _lifecycle_ready)
		chat_overlay.local_player_id = player_id
		chat_overlay.set_composer_enabled(_lifecycle_ready and _chat_ready)

func _update_room_details() -> void:
	if room_detail_label == null:
		return
	var joined := _has_current_room()
	_welcome.visible = not joined
	_room_content.visible = joined
	if not joined:
		return
	var room: Dictionary = _lobby.current_room
	var has_room_name := room.has("name")
	var room_name := str(room.get("name", ""))
	var room_title := func() -> String: return room_name if has_room_name else SdkText.text("sdk.my_room", "My Room")
	SdkText.assign(room_detail_label, "text", room_title)
	SdkText.assign(room_detail_label, "tooltip_text", room_title)
	var members: Array = room.get("members", [])
	var host_id := str(room.get("host_user_id", ""))
	var phase := str(room.get("phase", room.get("status", ""))).to_upper()
	var finished := _is_terminal_phase(phase)
	var ready_count := 0
	for child in _members.get_children():
		_members.remove_child(child)
		child.queue_free()
	for member in members:
		if not member is Dictionary:
			continue
		var is_ready := bool(member.get("ready", false))
		ready_count += int(is_ready)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_members.add_child(row)
		var avatar := PanelContainer.new()
		avatar.theme_type_variation = &"GameWaveAvatar"
		avatar.custom_minimum_size = Vector2(34, 34)
		row.add_child(avatar)
		var name := Ui.player_name(member)
		var initial := _label(name.left(1), &"GameWaveInfo")
		initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		avatar.add_child(initial)
		var member_id := str(member.get("user_id", ""))
		var is_self := member_id == player_id
		var label := _label(func() -> String: return name + (SdkText.text("sdk.you_d38558", " (You)") if is_self else ""))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		SdkText.assign(label, "tooltip_text", name)
		row.add_child(label)
		if member_id == host_id:
			row.add_child(_label(func() -> String: return SdkText.text("sdk.host", "Host"), &"GameWaveInfo"))
		var online := bool(member.get("online", true))
		var readiness := _label(func() -> String: return SdkText.text("sdk.offline", "Offline") if not online else (SdkText.text("sdk.ready", "Ready") if is_ready else SdkText.text("sdk.not_ready", "Not Ready")), &"GameWaveCaption")
		if is_ready and online: readiness.add_theme_color_override("font_color", get_theme_color("accent", "GameWaveUI"))
		row.add_child(readiness)
		if member_id == player_id:
			ready_button.set_pressed_no_signal(is_ready)
	var capacity := int(room.get("max_size", 0))
	if finished:
		SdkText.assign(_room_hint, "text", func() -> String: return SdkText.text("sdk.game_session_ended_s", "Game session ended: %s") % phase)
	else:
		SdkText.assign(_room_hint, "text", func() -> String: return SdkText.text("sdk.room_player_counts", "{players} / {capacity} players \u00b7 {ready} ready", {"players": int(room.get("size", members.size())), "capacity": str(capacity) if capacity > 0 else "—", "ready": ready_count}))
	SdkText.assign(ready_button, "text", func() -> String: return SdkText.text("sdk.cancel_ready", "Cancel Ready") if ready_button.button_pressed else SdkText.text("sdk.ready", "Ready"))
	if finished:
		var finished_hint := _label(func() -> String: return SdkText.text("sdk.this_game_has_ended_leave_the_room_to_start_another_game", "This game has ended. Leave the room to start another game."), &"GameWaveCaption")
		finished_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		finished_hint.custom_minimum_size.y = 42
		_members.add_child(finished_hint)
	elif members.size() < capacity:
		var waiting := _label(func() -> String: return SdkText.text("sdk.waiting_for_teammates", "Waiting for teammates..."), &"GameWaveCaption")
		waiting.custom_minimum_size.y = 36
		_members.add_child(waiting)

func _has_current_room() -> bool:
	return _lobby != null and _lobby is Object and _lobby.has_method("get") and not _lobby.current_room.is_empty()

func _is_terminal_phase(phase: String) -> bool:
	return phase.to_upper() in ["COMPLETED", "ABORTED"]

func _current_room_finished() -> bool:
	if not _has_current_room():
		return false
	var room: Dictionary = _lobby.current_room
	return _is_terminal_phase(str(room.get("phase", room.get("status", ""))))

func _result_data(result: SdkDataResult) -> Dictionary:
	var data: Variant = result.data
	if data is Dictionary:
		return data.duplicate(true)
	return {}

func _set_status(message: Variant) -> void:
	if status_label != null:
		SdkText.assign(status_label, "text", message)
		status_label.theme_type_variation = &"GameWaveCaption"

func _display_title() -> String:
	if game_title != "":
		return game_title
	if game_id != "":
		return game_id
	return SdkText.text("sdk.game_lobby", "Game Lobby")

## A room snapshot carries the release's player range, but a snapshot the lobby
## has not seen does not. The learned published range keeps the start button
## honest for a release whose minimum is above one, instead of assuming that
## every release is solo-friendly.
func _published_minimum_players() -> int:
	if _lobby == null or not (_lobby is Object):
		return 0
	var learned: Variant = _lobby.get("published_min_players")
	return int(learned) if learned is int or learned is float else 0

func _set_chat_channel(value: String) -> void:
	if chat_overlay != null:
		chat_overlay.set_channel(value)

func _error_renderer(error: SdkError, hint: Variant = "") -> Callable:
	var snapshot := error.copy() if error != null else SdkError.new("", "")
	return func() -> String:
		var resolved_hint := str(hint.call()) if hint is Callable else str(hint)
		return _error_text(snapshot, resolved_hint)

func _show_error(result: SdkResult, hint: Variant = "", message_renderer: Callable = Callable()) -> void:
	var renderer := message_renderer if message_renderer.is_valid() else _error_renderer(result.error, hint)
	_set_status(renderer)
	status_label.theme_type_variation = &"GameWaveError"

func _show_create_error(result: SdkResult, hint: Variant = "", message_renderer: Callable = Callable()) -> void:
	var renderer := message_renderer if message_renderer.is_valid() else _error_renderer(result.error, hint)
	_set_status(renderer)
	status_label.theme_type_variation = &"GameWaveError"
	_create_error_active = true
	SdkText.assign(_dialog_hint, "text", renderer)
	_dialog_hint.theme_type_variation = &"GameWaveError"

func _clear_create_error() -> void:
	_create_error_active = false
	_dialog_hint.theme_type_variation = &"GameWaveCaption"
	SdkText.assign(_dialog_hint, "text", func() -> String: return SdkText.text("sdk.room_name_length", "Room name max 64 characters \u00b7 {count} / 64", {"count": room_name_input.text.length()}))

## `hint` names the usual cause of one reason code for the caller that knows it.
## It never replaces the service's own prose and never hides the code.
func _error_text(error: SdkError, hint: String = "") -> String:
	if error == null:
		return SdkText.text("sdk.operation_failed", "Operation failed")
	if error.code == "WORLD_CONTROL_REENTER_REQUIRED":
		return SdkText.text("sdk.world_control_reenter_required", "Game connection was interrupted. Please re-enter the game.")
	var message := error.message.strip_edges()
	var code := error.code.strip_edges()
	if message != "" and message != code:
		return message
	var described := str(_error_messages().get(code, ""))
	if described == "":
		described = message if message != "" else SdkText.text("sdk.operation_failed", "Operation failed")
	if hint != "" and code == "INVALID_ARGUMENT":
		described = "%s: %s" % [described, hint]
	return described if code == "" else "%s (%s)" % [described, code]

func _on_room_refresh_timeout() -> void:
	if _should_auto_refresh_rooms():
		await refresh_rooms(false)

func _should_auto_refresh_rooms() -> bool:
	return _lifecycle_ready and not _gameplay_active and not _busy and not _refreshing and _lobby != null and _lobby is Object and _lobby.has_method("list_rooms")

func _on_open_create_pressed() -> void:
	if create_dialog != null and not _create_button.disabled:
		_clear_create_error()
		_on_room_name_changed(room_name_input.text)
		move_child(_modal_shade, get_child_count() - 1)
		_create_form.custom_minimum_size.x = clampf(size.x - 96, 220, 380)
		create_dialog.popup_centered(Vector2i(mini(460, int(size.x) - 48), 250))
		room_name_input.grab_focus()
		room_name_input.select_all()

func _on_room_name_changed(value: String) -> void:
	create_dialog.get_ok_button().disabled = value.strip_edges() == "" or _busy or not _lifecycle_ready
	if _dialog_hint != null and not _create_error_active:
		SdkText.assign(_dialog_hint, "text", func() -> String: return SdkText.text("sdk.room_name_length", "Room name max 64 characters · {count} / 64", {"count": value.length()}))

func _on_create_confirmed() -> void:
	if not create_dialog.get_ok_button().disabled:
		await create_room()

func _on_room_name_submitted(_text: String) -> void:
	await _on_create_confirmed()

func _on_join_pressed() -> void:
	await join_selected_room()

func _on_ready_toggled(pressed: bool) -> void:
	if ready_button.disabled:
		return
	await set_ready(pressed)

func _on_start_pressed() -> void:
	await start_game()

func _on_leave_pressed() -> void:
	if _current_room_finished() and not _lifecycle_ready:
		_lobby.reset_session()
		_set_status(func() -> String: return SdkText.text("sdk.left_ended_room", "Left ended room"))
		_update_controls()
		return
	await leave_room()

func _on_return_lobby_pressed() -> void:
	if not return_to_lobby_requested.get_connections().is_empty():
		return_lobby_button.disabled = true
		return_to_lobby_requested.emit()
	else:
		await return_to_lobby()

func finish_lobby_cleanup(result: SdkDataResult) -> void:
	if result.ok:
		_game_over_visible = false
		if game_over_panel != null:
			game_over_panel.hide()
		set_gameplay_active(false)
	else:
		_show_error(result)
	if return_lobby_button != null:
		return_lobby_button.disabled = false
		SdkText.assign(return_lobby_button, "text", func() -> String: return SdkText.text("sdk.back_to_lobby", "Back to Lobby"))

func _on_chat_overlay_closed() -> void:
	_chat_auto_hidden = false
	if reopen_chat_button != null:
		reopen_chat_button.show()

func _on_reopen_chat_pressed() -> void:
	_chat_auto_hidden = false
	if chat_overlay != null:
		chat_overlay.reopen()
	if reopen_chat_button != null:
		reopen_chat_button.hide()

func _error_messages() -> Dictionary:
	return {
		"INVALID_ARGUMENT": SdkText.text("sdk.the_server_rejected_this_request", "The server rejected this request"),
		"NOT_FOUND": SdkText.text("sdk.that_room_or_release_is_no_longer_available", "That room or release is no longer available"),
		"FORBIDDEN": SdkText.text("sdk.this_account_is_not_allowed_to_do_that", "This account is not allowed to do that"),
		"CONFLICT": SdkText.text("sdk.the_room_changed_first_refresh_and_try_again", "The room changed first. Refresh and try again"),
		"ROOM_NOT_READY": SdkText.text("sdk.every_member_has_to_be_online_and_ready_before_the_host_starts", "Every member has to be online and ready before the host starts"),
		"ROOM_FULL": SdkText.text("sdk.that_room_is_full", "That room is full"),
		"ROOM_REVISION_REQUIRED": SdkText.text("sdk.refresh_the_room_before_changing_it", "Refresh the room before changing it"),
		"REQUEST_IN_PROGRESS": SdkText.text("sdk.the_previous_request_is_still_running", "The previous request is still running"),
		"CONNECTION_CANCELLED": SdkText.text("sdk.the_request_was_cancelled", "The request was cancelled"),
		"MULTIPLAYER_REQUEST_TIMEOUT": SdkText.text("sdk.the_lobby_did_not_answer_in_time_try_again", "The lobby did not answer in time. Try again"),
		"MULTIPLAYER_CLIENT_NOT_CONFIGURED": SdkText.text("sdk.the_lobby_connection_is_not_configured", "The lobby connection is not configured"),
		"WEBSOCKET_CLOSED": SdkText.text("sdk.the_lobby_connection_is_closed_return_to_the_lobby_and_retry", "The lobby connection is closed. Return to the lobby and retry"),
		"RUNTIME_NOT_READY": SdkText.text("sdk.the_game_server_is_still_starting_try_again_in_a_moment", "The game server is still starting. Try again in a moment"),
		"RUNTIME_FENCED": SdkText.text("sdk.a_newer_session_replaced_this_one_rejoin_the_room", "A newer session replaced this one. Rejoin the room"),
		"SERVICE_ERROR": SdkText.text("sdk.the_server_rejected_this_request", "The server rejected this request"),
	}

func _lifecycle_labels() -> Dictionary:
	return {"waiting_identity": SdkText.text("sdk.waiting_for_platform_login", "Waiting for platform login"), "authenticating": SdkText.text("sdk.authenticating", "Authenticating"), "connecting_lobby": SdkText.text("sdk.connecting_lobby", "Connecting lobby"), "lobby_ready": SdkText.text("sdk.lobby_connected", "Lobby connected"), "waiting_start": SdkText.text("sdk.waiting_for_teammates_the_host_starts_the_game", "Waiting for teammates; the host starts the game"), "waiting_runtime": SdkText.text("sdk.waiting_for_game_service", "Waiting for game service"), "connection_ready": SdkText.text("sdk.entering_game", "Entering game"), "transport_connecting": SdkText.text("sdk.connecting_game_service", "Connecting game service"), "transport_ready": SdkText.text("sdk.game_connected", "Game connected"), "closing": SdkText.text("sdk.closing", "Closing"), "closed": SdkText.text("sdk.closed", "Closed")}
