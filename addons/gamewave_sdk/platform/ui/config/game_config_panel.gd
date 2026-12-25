## Optional owner editor for standalone advanced hosts. GameWave Web and native hosts provide Game Config in their platform widget; normal game entry does not mount this panel. Never add a duplicate editor to game HUDs or treat hiding a launcher as the permission boundary: the backend checks ownership on every request. A normal player receives no editor permission or history; save, resolve and history without owner permission return [code]GAME_CONFIG_FORBIDDEN[/code].
##
## Apply submits the complete validated values with the revision on which editing started; background refresh cannot silently rebase a dirty draft, and a concurrent edit returns [code]GAME_CONFIG_REVISION_CONFLICT[/code] (Reload retrieves the current values). If a response is lost the editor reports [code]GAME_CONFIG_WRITE_UNCONFIRMED[/code] and Apply becomes Resolve save, which resends the exact operation UUID and payload; a new edit stays blocked until that write is resolved. The pending operation is in memory only: after a process restart the editor reloads the authoritative snapshot and cannot replay the unconfirmed write. Defaults and a selected history revision stage a draft; Apply creates a new, monotonically increasing revision. Saved state and application receipts are separate: a saved value is not applied until game code applies it and reports [method SessionServer.parameters_applied].
class_name GameConfigPanel
extends Control

var _service: PlatformGameConfig
var _launcher: Button
var _dialog: PanelContainer
var _fields: VBoxContainer
var _status: Label
var _apply: Button
var _controls: Dictionary[String, Control] = {}
var _rendered_version: String = ""
var _setting: bool = false
const PlayerInputRuntime := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
var _player_ui: Node
var _history_choices: OptionButton
var _history_items: Array[GameConfigEditorState.History] = []

func _enter_tree() -> void:
	if not i18n.language_changed.is_connected(_refresh_language):
		i18n.language_changed.connect(_refresh_language)
	_refresh_language()

func _ready() -> void:
	_player_ui = PlayerInputRuntime.bind_player_input("ui", self, {"mode":&"config", "state":_input_state, "command":_input_command}) as Node
	SdkText.bind_layout(self)
	GameWaveTheme.apply(self)

## Attaches the panel to [param service] and follows its state, draft and visibility signals. Only an advanced standalone host without the platform widget needs this; ordinary game code uses [GameParameters].
func bind(service: PlatformGameConfig) -> void:
	if _service == service: return
	_detach()
	_service = service
	_service.changed.connect(_on_state)
	_service.draft_changed.connect(_on_draft)
	_service.editor_visibility_changed.connect(_on_open)
	if _launcher == null: _build()
	_on_state(service.state())

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_launcher = Button.new()
	SdkText.assign(_launcher, "text", func() -> String: return SdkText.text("sdk.game_parameters", "Game parameters"))
	_launcher.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_launcher.offset_left = -210
	_launcher.offset_right = -20
	_launcher.offset_top = 76
	_launcher.offset_bottom = 116
	_launcher.pressed.connect(func() -> void: _service.open_editor())
	add_child(_launcher)
	_dialog = PanelContainer.new()
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog.offset_left = 20
	_dialog.offset_right = -20
	_dialog.offset_top = 132
	_dialog.offset_bottom = -20
	_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog.hide()
	add_child(_dialog)
	var column := VBoxContainer.new()
	_dialog.add_child(column)
	var title := Label.new()
	SdkText.assign(title, "text", func() -> String: return SdkText.text("sdk.game_parameters_all_instances_using_this_contract", "Game parameters · All instances using this contract"))
	title.theme_type_variation = &"GameWaveHeading"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_fields = VBoxContainer.new()
	_fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_fields)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	var buttons := HFlowContainer.new()
	column.add_child(buttons)
	_apply = Button.new()
	SdkText.assign(_apply, "text", func() -> String: return SdkText.text("sdk.apply", "Apply"))
	_apply.theme_type_variation = &"AccentButton"
	_apply.pressed.connect(_save)
	buttons.add_child(_apply)
	for item: Array in [["sdk.reload", "Reload", _reload], ["sdk.defaults", "Defaults", _defaults], ["sdk.history", "History", _load_history], ["sdk.close", "Close", _close]]:
		var button := Button.new()
		SdkText.assign(button, "text", func() -> String: return SdkText.text(item[0], item[1]))
		button.pressed.connect(item[2])
		buttons.add_child(button)
	_history_choices = OptionButton.new()
	_history_choices.hide()
	_history_choices.item_selected.connect(_select_history)
	column.add_child(_history_choices)

func _on_state(state: GameConfigEditorState) -> void:
	_launcher.visible = state.can_edit
	if not state.can_edit:
		_rendered_version = ""
		_controls.clear()
		for child: Node in _fields.get_children(): child.queue_free()
		_history_items.clear()
		_history_choices.clear()
		_history_choices.hide()
		_dialog.hide()
		return
	if _rendered_version != state.definition.contract_version:
		_rendered_version = state.definition.contract_version
		_build_fields(state.definition)
		_on_draft(_service.draft())
	_apply.disabled = _service.saving
	SdkText.assign(_apply, "text", func() -> String: return SdkText.text("sdk.resolve_save", "Resolve save") if _service != null and _service.has_pending_write() else SdkText.text("sdk.apply", "Apply"))
	for control: Control in _controls.values():
		if control is SpinBox: control.editable = not _service.saving and not _service.has_pending_write()
		elif control is LineEdit: control.editable = not _service.saving and not _service.has_pending_write()
		elif control is BaseButton: control.disabled = _service.saving or _service.has_pending_write()
	var status_state := state.copy()
	var status_runtime_id := _service.runtime_id
	var status_runtime_epoch := _service.runtime_epoch
	SdkText.assign(_status, "text", func() -> String: return _format_state_status(status_state, status_runtime_id, status_runtime_epoch))

func _format_state_status(state: GameConfigEditorState, runtime_id: String, runtime_epoch: int) -> String:
	var application: GameConfigEditorState.Application
	for item: GameConfigEditorState.Application in state.applications:
		if item.runtime_id == runtime_id and item.runtime_epoch == runtime_epoch: application = item
	var text := SdkText.text("sdk.saved_revision_s_contract_s", "Saved revision %s · Contract %s") % [state.snapshot.revision,state.definition.contract_version]
	if runtime_id.is_empty(): text += SdkText.text("sdk.next_game_startup_will_load_these_values", "\nNext game startup will load these values.")
	elif application == null: text += SdkText.text("sdk.current_game_waiting_for_application_confirmation", "\nCurrent game: waiting for application confirmation.")
	elif not application.error_code.is_empty(): text += SdkText.text("sdk.current_game_application_failed", "\nCurrent game: application failed.")
	elif application.revision != state.snapshot.revision: text += SdkText.text("sdk.current_game_applied_revision_s_latest_pending", "\nCurrent game: applied revision %s, latest pending.") % application.revision
	else: text += SdkText.text("sdk.current_game_last_reported_applied_revision_s", "\nCurrent game: last reported applied revision %s.") % application.revision
	return text

func _build_fields(definition: GameConfigDefinition) -> void:
	for child: Node in _fields.get_children(): child.queue_free()
	_controls.clear()
	for field: GameConfigDefinition.Field in definition.fields:
		var label := Label.new()
		SdkText.assign(label, "text", field.label)
		SdkText.assign(label, "tooltip_text", field.description)
		_fields.add_child(label)
		var control: Control
		match field.type:
			"number", "integer":
				var number := SpinBox.new()
				number.min_value = field.minimum if field.has_min else -1000000000000.0
				number.max_value = field.maximum if field.has_max else 1000000000000.0
				number.allow_lesser = not field.has_min
				number.allow_greater = not field.has_max
				# The schema step controls arrows, never rounds a saved fraction.
				number.step = 1.0 if field.type == "integer" else 0.0
				number.custom_arrow_step = field.step
				number.value_changed.connect(func(value: float) -> void:
					if not _setting: _service.set_value(field.key,value))
				control = number
			"boolean":
				var toggle := CheckButton.new()
				toggle.toggled.connect(func(value: bool) -> void:
					if not _setting: _service.set_value(field.key,value))
				control = toggle
			"enum":
				var choices := OptionButton.new()
				for option: String in field.options: choices.add_item(option)
				choices.item_selected.connect(func(index: int) -> void:
					if not _setting: _service.set_value(field.key,field.options[index]))
				control = choices
			_:
				var text := LineEdit.new()
				text.text_changed.connect(func(value: String) -> void:
					if not _setting: _service.set_value(field.key,value))
				control = text
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		SdkText.assign(control, "tooltip_text", field.description)
		_fields.add_child(control)
		_controls[field.key] = control

func _on_draft(values: Dictionary) -> void:
	_setting = true
	for key: String in _controls:
		if not values.has(key): continue
		var control: Control = _controls[key]
		if control is SpinBox: control.value = float(values[key])
		elif control is CheckButton: control.button_pressed = bool(values[key])
		elif control is LineEdit: SdkText.assign(control, "text", str(values[key]))
		elif control is OptionButton:
			for index: int in control.item_count:
				if control.get_item_text(index) == values[key]: control.select(index)
	_setting = false

func _on_open(open: bool) -> void:
	_dialog.visible = open
	if open:
		if _player_ui != null: _player_ui.show_cursor()
		_apply.grab_focus()
	else:
		if _player_ui != null: _player_ui.restore_cursor()
		if _launcher.is_visible_in_tree(): _launcher.grab_focus()

func _save() -> void:
	_apply.disabled = true
	var service := _service
	var result := await service.save()
	if not is_inside_tree() or _service != service or not service.state().can_edit: return
	_apply.disabled = false
	if not result.ok:
		var error_code := result.error.code
		SdkText.assign(_status, "text", func() -> String: return SdkText.text("sdk.save_not_confirmed_s_s", "Save not confirmed: %s. %s") % [error_code, SdkText.text("sdk.resolve_the_same_save_before_editing", "Resolve the same save before editing.") if service.has_pending_write() else SdkText.text("sdk.reload_before_applying_another_edit", "Reload before applying another edit.")])

func _reload() -> void:
	await _service.reload()

func _defaults() -> void:
	_service.reset_defaults()

func _close() -> void:
	_service.close_editor()

func _load_history() -> void:
	var service := _service
	var result := await service.history()
	if not is_inside_tree() or _service != service or not service.state().can_edit: return
	if not result.ok:
		SdkText.assign(_status, "text", func() -> String: return SdkText.text("sdk.history_unavailable", "History unavailable: ") + result.error.code)
		return
	_history_items = result.data
	_history_choices.clear()
	_history_choices.add_item("")
	for _item: GameConfigEditorState.History in _history_items:
		_history_choices.add_item("")
	_refresh_history_text()
	_history_choices.show()

func _refresh_history_text() -> void:
	if _history_choices == null or _history_choices.item_count == 0: return
	# Update labels in place so selection and the staged/edited draft stay untouched.
	_history_choices.set_item_text(0, SdkText.text("sdk.select_a_previous_revision_then_apply", "Select a previous revision, then Apply"))
	for index: int in _history_items.size():
		var item := _history_items[index]
		_history_choices.set_item_text(index + 1, SdkText.text("sdk.revision_s_s", "Revision %s · %s") % [item.snapshot.revision,item.created_at])

func _select_history(index: int) -> void:
	if index > 0 and index <= _history_items.size(): _service.stage_history(_history_items[index-1].snapshot)

func _input_state(_query: StringName) -> bool:
	return _service != null and _service.editor_open

func _input_command(_action: StringName, _value: int) -> void:
	_service.close_editor()

func _exit_tree() -> void:
	if i18n.language_changed.is_connected(_refresh_language):
		i18n.language_changed.disconnect(_refresh_language)
	_detach()

func _detach() -> void:
	if _service != null:
		_service.close_editor()
		if _service.changed.is_connected(_on_state): _service.changed.disconnect(_on_state)
		if _service.draft_changed.is_connected(_on_draft): _service.draft_changed.disconnect(_on_draft)
		if _service.editor_visibility_changed.is_connected(_on_open): _service.editor_visibility_changed.disconnect(_on_open)
		_service = null

func _refresh_language() -> void:
	_refresh_history_text()
