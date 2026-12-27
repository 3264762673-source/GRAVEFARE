## Optional settings UI for [PlayerPreferences] (audio and key rebinding). Client side only. Games gate every gameplay input path on [member blocks_gameplay_input] and submit their complete neutral semantic input while it is true. The closing key/button stays blocked through a neutral frame.
##
## Controls are listed alphabetically; [method set_action_groups] groups them. Rebinding checks every non-[code]ui_*[/code] gameplay action (hidden, uneditable and secondary keyboard events included) against the current InputMap, and a shortcut with a modifier also reserves its underlying key. UI navigation can share gameplay keys; overlaps already present in the original InputMap stay allowed. A saved override that conflicts is ignored with a visible status. The panel accepts single modifier keys such as Shift or Ctrl and ignores multi-key shortcuts. Outside key capture, keyboard navigation works inside the panel.
##
## Single-action reset and Restore defaults refuse new gameplay key conflicts before changing or saving anything; the reset returns [code]false[/code] and shows a status. If the game removes or replaces an editable action's primary event after initialization, rebinding and reset also fail. Restore defaults changes only the shown actions' primary keys and audio buses; hidden actions and secondary bindings stay game-owned. Audio defaults keep their original dB values, including values above 0 dB: the slider covers 0 to 1 and Restore defaults reapplies the exact original value.
##
## The game owns the settings entry, Theme, input actions, audio routing and its complete neutral input payload. Extend the neutral payload whenever the game adds an input field, and gate discrete callbacks (attack, skill, interaction) on [member blocks_gameplay_input] too. While it is true, send the neutral payload in every input sampling period, including opening, capturing a key, closing and waiting for the opening or closing key or button to be released; network and physics frames keep running. With [code]PlayerControls[/code], call [code]set_suspended(true)[/code] while the panel blocks input.
## [codeblock]
## var preferences := PlayerPreferences.acquire()
## preferences.load_and_apply()
## var panel := SettingsPanel.new()
## add_child(panel)
## panel.bind(preferences)
## # In the input sampling function. Here "jump" is a HELD bool (true while the key is
## # down). A one-shot press that must not be lost is a counter input instead: send the
## # counter's current value, not 0, while blocked (move_sync/README.md, "Movement data
## # and one-shot inputs").
## if panel.blocks_gameplay_input:
##     session.set_input({"move": Vector2.ZERO, "jump": false})
##     return
## [/codeblock]
class_name SettingsPanel
extends Control

## Emitted when the panel is shown by [method open].
signal opened()
## Emitted when the panel is hidden by [method close].
signal closed()
## Emitted after Restore defaults applies the SDK defaults while this panel remains bound to them; this is not a persistence acknowledgement. Games may reset their custom settings here; single-action resets do not emit it.
signal defaults_restored()

## True while the panel is open and for one neutral frame after it closes; gameplay input must be neutral during this time.
var blocks_gameplay_input := false
var _preferences: PlayerPreferences
var _action_groups: Dictionary = {}
var _capture_action: StringName
var _status: Label
var _status_scroll: ScrollContainer
var _rows: VBoxContainer
var _custom_sections := VBoxContainer.new()
var _staged_sections := Node.new()
var _retiring := false
const PlayerInputRuntime := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
var _player_ui: Node
var _neutral_frames := 0


## Creates the panel and the persistent container for game-owned custom sections.
func _init() -> void:
	_custom_sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_custom_sections.visible = false
	_custom_sections.child_order_changed.connect(func() -> void:
		_custom_sections.visible = _custom_sections.get_child_count() > 0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE:
		call_deferred("_mount_custom_sections")
	elif what == NOTIFICATION_PREDELETE:
		_retiring = true
		# Staged sections remain owned even if this panel never entered the tree.
		if is_instance_valid(_staged_sections):
			_staged_sections.free()
		if is_instance_valid(_custom_sections) and _custom_sections.get_parent() == null:
			_custom_sections.free()


func _enter_tree() -> void:
	if not i18n.language_changed.is_connected(_update_status):
		i18n.language_changed.connect(_update_status)
	_update_status()


func _exit_tree() -> void:
	if i18n.language_changed.is_connected(_update_status):
		i18n.language_changed.disconnect(_update_status)


func _ready() -> void:
	_player_ui = PlayerInputRuntime.bind_player_input("ui", self, {"mode":&"settings", "state":_input_state, "command":_input_command}) as Node
	SdkText.bind_layout(self)
	GameWaveTheme.apply(self)
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	set_process(true)


## Sets the [PlayerPreferences] shown by the panel and rebuilds the rows. Pass null to unbind.
func bind(preferences: PlayerPreferences) -> void:
	if _preferences != null and _preferences.changed.is_connected(_update_status):
		_preferences.changed.disconnect(_update_status)
	_preferences = preferences
	if _preferences != null:
		_preferences.changed.connect(_update_status)
	_refresh()


## Groups actions under section titles. [param groups] maps a title to an Array of action names; actions not listed are shown under "Other controls".
func set_action_groups(groups: Dictionary) -> void:
	_action_groups = groups.duplicate(true)
	_refresh()


## Adds an unparented game-owned [Control] below the standard settings and above Restore defaults. The panel owns its lifetime; the section inherits the panel Theme and scrolls with the settings. It survives opening, binding, grouping and resets without rebuilding. Re-adding the same section is a no-op. Returns false for an invalid, queued-for-deletion, already-parented or ancestor section, or a retiring panel; failure leaves it untouched. May be called before adding the panel to the tree or from section lifecycle callbacks. Registration transfers lifetime ownership immediately; mounting waits until the panel is ready and the next idle turn. Values, persistence, labels and defaults remain game-owned; optionally connect [signal defaults_restored].
func add_custom_section(section: Control) -> bool:
	if not is_instance_valid(section) or _is_retiring() or section.is_queued_for_deletion():
		return false
	if section.get_parent() == _custom_sections or section.get_parent() == _staged_sections:
		return true
	if section == self or section == _custom_sections or section.get_parent() != null or section.is_ancestor_of(self) \
		or section.is_ancestor_of(_custom_sections) or section.is_ancestor_of(_staged_sections):
		return false
	_staged_sections.add_child(section)
	call_deferred("_mount_custom_sections")
	return true


func _is_retiring() -> bool:
	if _retiring:
		return true
	var ancestor: Node = self
	while ancestor != null:
		if ancestor.is_queued_for_deletion():
			return true
		ancestor = ancestor.get_parent()
	return false


func _mount_custom_sections() -> void:
	if _is_retiring() or not is_node_ready():
		return
	# A section's ready callback may register another section, retire this panel,
	# or remove a sibling. Traverse one owned snapshot after tree notifications.
	for section: Node in _staged_sections.get_children():
		if _is_retiring() or not is_node_ready():
			return
		if is_instance_valid(section) and not section.is_queued_for_deletion() and section.get_parent() == _staged_sections:
			section.reparent(_custom_sections, false)


## Shows the panel and the mouse cursor and consumes the event. [param opening_event] is tracked so its release does not reach the game. Does nothing if already open or no preferences are bound. Emits [signal opened].
func open(opening_event: InputEvent = null) -> void:
	if visible or _preferences == null:
		return
	blocks_gameplay_input = true
	_neutral_frames = 0
	_capture_action = &""
	if _player_ui != null:
		_player_ui.track(opening_event)
		_player_ui.show_cursor()
	visible = true
	_refresh()
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()
	opened.emit()


## Hides the panel and restores the previous mouse mode. Does nothing if hidden. Emits [signal closed].
func close(closing_event: InputEvent = null) -> void:
	if not visible:
		return
	if _player_ui != null: _player_ui.track(closing_event)
	_capture_action = &""
	visible = false
	_neutral_frames = 1
	if _player_ui != null: _player_ui.restore_cursor()
	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()
	closed.emit()


func _input_state(query: StringName) -> bool:
	return visible if query == &"open" else _capture_action != &""


func _input_command(action: StringName, key: int) -> void:
	if action == &"escape":
		if _capture_action == &"":
			close()
			return
		_capture_action = &""
	elif action == &"rebind" and _preferences.rebind_primary(_capture_action, key):
		_capture_action = &""
	_refresh()


func _process(_delta: float) -> void:
	if visible or not blocks_gameplay_input:
		return
	if _player_ui != null and _player_ui.release_pending(): return
	if _neutral_frames > 0:
		_neutral_frames -= 1
		return
	if _player_ui != null: _player_ui.reset()
	blocks_gameplay_input = false


func _build() -> void:
	var shade := PanelContainer.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.theme_type_variation = &"GameWaveOverlay"
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var column := VBoxContainer.new()
	panel.add_child(column)
	var compact_style := panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	compact_style.content_margin_left = 8
	compact_style.content_margin_top = 8
	compact_style.content_margin_right = 8
	compact_style.content_margin_bottom = 8
	var resize_panel := func() -> void:
		var compact := size.y < 300.0
		var inset := 8.0 if compact else 16.0
		panel.custom_minimum_size = Vector2(minf(560, maxf(0, size.x - inset * 2.0)), minf(560, maxf(0, size.y - inset * 2.0)))
		if compact:
			panel.add_theme_stylebox_override("panel", compact_style)
			column.add_theme_constant_override("separation", 6)
		else:
			panel.remove_theme_stylebox_override("panel")
			column.remove_theme_constant_override("separation")
		call_deferred("_resize_status")
	resized.connect(resize_panel)
	resize_panel.call()
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	SdkText.assign(title, "text", func() -> String: return SdkText.text("sdk.settings", "Settings"))
	title.theme_type_variation = &"GameWaveHeading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := Button.new()
	SdkText.assign(close_button, "text", func() -> String: return SdkText.text("sdk.close", "Close"))
	close_button.pressed.connect(close)
	header.add_child(close_button)
	_status_scroll = ScrollContainer.new()
	_status_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_status_scroll.focus_mode = Control.FOCUS_ALL
	_status_scroll.visible = false
	column.add_child(_status_scroll)
	_status_scroll.get_v_scroll_bar().changed.connect(_sync_status_scroll)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_scroll.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	column.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_rows)
	content.add_child(_custom_sections)
	var reset_button := Button.new()
	SdkText.assign(reset_button, "text", func() -> String: return SdkText.text("sdk.restore_defaults", "Restore defaults"))
	reset_button.pressed.connect(_restore_defaults)
	content.add_child(reset_button)


func _restore_defaults() -> void:
	if _preferences == null or _is_retiring():
		return
	_capture_action = &""
	var preferences := _preferences
	var lifetime := weakref(self)
	var restored := preferences.reset()
	# Synchronous change callbacks may free this panel or an ancestor immediately.
	# Check the captured reference before calling methods or reading members.
	if lifetime.get_ref() == null:
		return
	if _is_retiring() or _preferences != preferences:
		return
	call_deferred("_refresh")
	if restored:
		defaults_restored.emit()


func _refresh() -> void:
	if not is_node_ready() or _rows == null or _preferences == null:
		return
	for child in _rows.get_children():
		child.free()
	var audio_title := Label.new()
	SdkText.assign(audio_title, "text", func() -> String: return SdkText.text("sdk.audio", "Audio"))
	_rows.add_child(audio_title)
	for bus: StringName in _preferences.buses():
		_add_bus(bus)
	var controls_title := Label.new()
	SdkText.assign(controls_title, "text", func() -> String: return SdkText.text("sdk.controls", "Controls"))
	_rows.add_child(controls_title)
	var remaining := _preferences.actions()
	for title: Variant in _action_groups:
		var listed: Variant = _action_groups[title]
		if not listed is Array:
			continue
		var grouped: Array[StringName] = []
		for raw_action: Variant in listed:
			var action := StringName(str(raw_action))
			if action in remaining:
				grouped.append(action)
				remaining.erase(action)
		if grouped.is_empty():
			continue
		_add_group_title(str(title))
		for action: StringName in grouped:
			_add_action(action)
	if not remaining.is_empty() and not _action_groups.is_empty():
		_add_group_title(func() -> String: return SdkText.text("sdk.other_controls", "Other controls"))
	for action: StringName in remaining:
		_add_action(action)
	_update_status()


func _add_group_title(title: Variant) -> void:
	var heading := Label.new()
	SdkText.assign(heading, "text", title)
	_rows.add_child(heading)


func _update_status() -> void:
	if _status == null or _preferences == null:
		return
	var messages: Array[String] = []
	if _capture_action != &"":
		messages.append(SdkText.text("sdk.press_a_key_for_s_esc_cancels", "Press a key for %s (Esc cancels)") % _preferences.label_for(_capture_action))
	if not _preferences.storage_status.is_empty():
		messages.append(_preferences.storage_status)
	if not _preferences.sync_status.is_empty():
		messages.append(_preferences.sync_status)
	if not _preferences.action_status.is_empty():
		messages.append(_preferences.action_status)
	var message := "\n".join(messages)
	SdkText.assign(_status, "text", message)
	_status_scroll.visible = not message.is_empty()
	call_deferred("_resize_status")


func _resize_status() -> void:
	if not is_node_ready() or not _status_scroll.visible:
		return
	var cap := 48.0 if size.y < 300.0 else minf(96.0, size.y * 0.3)
	var content_height := float(_status.get_line_count() * _status.get_line_height())
	_status_scroll.custom_minimum_size.y = minf(content_height, cap)
	_sync_status_scroll()


func _sync_status_scroll() -> void:
	if not is_node_ready() or not _status_scroll.visible or _preferences == null:
		return
	if not _preferences.action_status.is_empty():
		_status_scroll.scroll_vertical = int(_status_scroll.get_v_scroll_bar().max_value)
	else:
		_status_scroll.scroll_vertical = 0


func _add_bus(bus: StringName) -> void:
	var row := HBoxContainer.new()
	_rows.add_child(row)
	var name := Label.new()
	SdkText.assign(name, "text", str(bus))
	name.custom_minimum_size.x = 95
	row.add_child(name)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.set_value_no_signal(_preferences.volume(bus))
	slider.value_changed.connect(func(value: float) -> void: _preferences.set_volume(bus, value))
	row.add_child(slider)
	var mute := CheckButton.new()
	SdkText.assign(mute, "text", func() -> String: return SdkText.text("sdk.mute", "Mute"))
	mute.set_pressed_no_signal(_preferences.muted(bus))
	mute.toggled.connect(func(value: bool) -> void: _preferences.set_muted(bus, value))
	row.add_child(mute)
	var preferences := _preferences
	var update_values := func() -> void:
		slider.set_value_no_signal(preferences.volume(bus))
		mute.set_pressed_no_signal(preferences.muted(bus))
	preferences.changed.connect(update_values)
	row.tree_exiting.connect(func() -> void:
		if preferences.changed.is_connected(update_values): preferences.changed.disconnect(update_values))


func _add_action(action: StringName) -> void:
	var row := HBoxContainer.new()
	_rows.add_child(row)
	var name := Label.new()
	SdkText.assign(name, "text", _preferences.label_for(action))
	var preferences := _preferences
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name)
	var rebind := Button.new()
	SdkText.assign(rebind, "text", OS.get_keycode_string(_preferences.primary_key(action)))
	rebind.pressed.connect(func() -> void:
		_capture_action = action
		_preferences.action_status = ""
		_update_status())
	row.add_child(rebind)
	var update_values := func() -> void:
		name.text = preferences.label_for(action)
		rebind.text = OS.get_keycode_string(preferences.primary_key(action))
	preferences.changed.connect(update_values)
	row.tree_exiting.connect(func() -> void:
		if preferences.changed.is_connected(update_values): preferences.changed.disconnect(update_values))
	var reset_button := Button.new()
	SdkText.assign(reset_button, "text", func() -> String: return SdkText.text("sdk.reset", "Reset"))
	reset_button.pressed.connect(func() -> void:
		_capture_action = &""
		_preferences.reset_action(action)
		call_deferred("_refresh"))
	row.add_child(reset_button)
