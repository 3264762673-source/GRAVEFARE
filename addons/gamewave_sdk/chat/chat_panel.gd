## Optional ready-made plain-text chat UI (scope picker, log, input) for the client; games may instead render [ChatClient] themselves. Attach it with [method bind].
class_name GameChatPanel
extends PanelContainer

## Scopes offered in the scope picker, in order. Set before the panel enters the tree; it is read once in [code]_ready[/code].
var scopes: Array[int] = [ChatScope.WORLD, ChatScope.MAP, ChatScope.ROOM, ChatScope.RUN]
var _chat: ChatClient
var _choice: OptionButton
var _log: RichTextLabel
var _input: LineEdit
var _hint: Label
var _send_button: Button
var _sending := false
var _binding := 0
var _selected_once := false

func _init() -> void:
	custom_minimum_size.x = 320

func _ready() -> void:
	SdkText.bind_layout(self)
	GameWaveTheme.apply(self)
	i18n.language_changed.connect(_refresh)
	var rows := VBoxContainer.new()
	add_child(rows)
	_choice = OptionButton.new()
	for scope: int in scopes: _choice.add_item([SdkText.text("sdk.server", "Server"), SdkText.text("sdk.room", "Room"), SdkText.text("sdk.run", "Run"), SdkText.text("sdk.world", "World"), SdkText.text("sdk.map", "Map")][scope], scope)
	_choice.item_selected.connect(func(_index: int) -> void:
		_selected_once = true
		_refresh())
	rows.add_child(_choice)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = false
	_log.scroll_following = true
	_log.selection_enabled = true
	_log.custom_minimum_size.y = 90
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(_log)
	var actions := HBoxContainer.new()
	rows.add_child(actions)
	_input = LineEdit.new()
	SdkText.assign(_input, "placeholder_text", func() -> String: return SdkText.text("sdk.message", "Message"))
	# max_length counts characters; _limit_bytes enforces the UTF-8 byte limit send() checks.
	_input.max_length = ChatScope.MAX_TEXT_BYTES
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.text_changed.connect(_limit_bytes)
	_input.text_submitted.connect(_submit)
	actions.add_child(_input)
	_send_button = Button.new()
	SdkText.assign(_send_button, "text", func() -> String: return SdkText.text("sdk.send", "Send"))
	_send_button.theme_type_variation = &"AccentButton"
	_send_button.pressed.connect(func() -> void: _submit(_input.text))
	actions.add_child(_send_button)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Seed wrapping before the first container sort, when the label is width zero.
	_hint.size.x = maxf(1, maxf(size.x, custom_minimum_size.x) - get_theme_stylebox("panel").get_minimum_size().x)
	rows.add_child(_hint)
	_refresh()

## Connects the panel to [param chat] (a [ChatClient], usually [code]session.chat[/code]) and disconnects the previous one. Pass [code]null[/code] to detach. Clears the input and any pending-send state.
func bind(chat: ChatClient) -> void:
	_binding += 1
	if is_instance_valid(_chat):
		if _chat.changed.is_connected(_refresh): _chat.changed.disconnect(_refresh)
		if _chat.message_received.is_connected(_received): _chat.message_received.disconnect(_received)
		if _chat.failed.is_connected(_failed): _chat.failed.disconnect(_failed)
		if _chat.history_loaded.is_connected(_history_loaded): _chat.history_loaded.disconnect(_history_loaded)
	_chat = chat
	_sending = false
	if is_instance_valid(_chat):
		_chat.changed.connect(_refresh)
		_chat.message_received.connect(_received)
		_chat.failed.connect(_failed)
		_chat.history_loaded.connect(_history_loaded)
	if _input != null: _input.clear()
	_refresh()

func _refresh() -> void:
	if _choice == null: return
	for index in _choice.item_count:
		var scope_id := _choice.get_item_id(index)
		_choice.set_item_text(index, [SdkText.text("sdk.server", "Server"), SdkText.text("sdk.room", "Room"), SdkText.text("sdk.run", "Run"), SdkText.text("sdk.world", "World"), SdkText.text("sdk.map", "Map")][scope_id])
	if not _selected_once and is_instance_valid(_chat):
		for index in _choice.item_count:
			if _chat.available(_choice.get_item_id(index)):
				_choice.select(index)
				_selected_once = true
				break
	var scope := _choice.get_selected_id()
	var available := is_instance_valid(_chat) and _chat.available(scope)
	# Keep an unavailable selection explicit; never redirect private text.
	_input.editable = available and not _sending
	_send_button.disabled = not available or _sending
	SdkText.assign(_hint, "text", func() -> String: return SdkText.text("sdk.sending", "Sending...") if _sending else ("" if available else SdkText.text("sdk.this_chat_scope_is_unavailable", "This chat scope is unavailable")))
	_log.clear()
	if is_instance_valid(_chat):
		for message: ChatMessage in _chat.history(scope):
			var author := message.sender.display_name if message.sender != null else SdkText.text("sdk.system", "System")
			_log.add_text(author.replace("\n", " ").replace("\r", " ") + ": " + message.text + "\n")

func _received(_message: ChatMessage) -> void:
	_refresh()

func _failed(result: ChatResult) -> void:
	if _hint != null: SdkText.assign(_hint, "text", result.error.message)

func _history_loaded(scope: int, result: ChatHistoryResult) -> void:
	if _hint != null and _choice.get_selected_id() == scope and not result.ok:
		SdkText.assign(_hint, "text", func() -> String: return SdkText.text("sdk.history_could_not_be_loaded_live_chat_is_still_available", "History could not be loaded; live chat is still available"))

# Like max_length, trims the characters just typed or pasted (before the caret) until the text fits.
func _limit_bytes(text: String) -> void:
	var excess := text.to_utf8_buffer().size() - ChatScope.MAX_TEXT_BYTES
	if excess <= 0: return
	var caret := _input.caret_column
	var cut := caret
	while excess > 0 and cut > 0:
		cut -= 1
		excess -= text[cut].to_utf8_buffer().size()
	_input.text = text.left(cut) + text.substr(caret)
	_input.caret_column = cut

func _submit(text: String) -> void:
	if _sending or not is_instance_valid(_chat): return
	var binding := _binding
	_sending = true
	_refresh()
	var result := await _chat.send(_choice.get_selected_id(), text)
	if binding != _binding: return
	_sending = false
	if result.ok and _input.text == text: _input.clear()
	_refresh()
	if not result.ok: SdkText.assign(_hint, "text", result.error.message)

func _exit_tree() -> void:
	bind(null)
