## Optional default client UI that shows a [MatchEntry] while it connects, waits for players and starts; custom screens subscribe to [signal MatchEntry.changed] instead. Call [method bind] after adding it to the tree.
class_name MatchWaitingScreen
extends CanvasLayer

## Explicit theme for the screen; leave unset to inherit the project theme.
@export var theme: Theme
var _entry: MatchEntry
var _label: Label
## Shows the status of [param entry] and offers Cancel, which calls [method MatchEntry.leave]. The screen is visible only while the phase is connecting, waiting, starting, cleaning up or failed.
func bind(entry: MatchEntry) -> void:
	_entry = entry
	entry.changed.connect(_render)
	_render()
func _ready() -> void:
	var surface := Control.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if theme != null:
		surface.theme = theme
	add_child(surface)
	GameWaveTheme.apply(surface)
	SdkText.bind_layout(surface)
	var backdrop := PanelContainer.new()
	backdrop.theme_type_variation = &"GameWaveBackdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var rows := VBoxContainer.new()
	panel.add_child(rows)
	_label = Label.new()
	SdkText.assign(_label, "text", func() -> String: return SdkText.text("sdk.connecting", "Connecting…"))
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.theme_type_variation = &"GameWaveHeading"
	rows.add_child(_label)
	var cancel := Button.new()
	SdkText.assign(cancel, "text", func() -> String: return SdkText.text("sdk.cancel", "Cancel"))
	cancel.pressed.connect(func() -> void: await _entry.leave())
	rows.add_child(cancel)

	_render()
func _render() -> void:
	if not is_instance_valid(_entry) or not is_instance_valid(_label): return
	var view := _entry.status
	visible = view.phase in [MatchEntryStatus.Phase.CONNECTING, MatchEntryStatus.Phase.WAITING, MatchEntryStatus.Phase.STARTING, MatchEntryStatus.Phase.CLEANING_UP, MatchEntryStatus.Phase.FAILED]
	SdkText.assign(_label, "text", _status_text)

func _status_text() -> String:
	if not is_instance_valid(_entry): return SdkText.text("sdk.connecting", "Connecting…")
	var view := _entry.status
	match view.phase:
		MatchEntryStatus.Phase.FAILED:
			return SdkText.text("sdk.connection_failed_code", "Connection failed ({code})", {"code": view.error.code if view.error != null else "UNKNOWN"})
		MatchEntryStatus.Phase.WAITING:
			return SdkText.text("sdk.waiting_players", "Waiting for players {players} / {capacity}\nStarting in {seconds} s", {"players": view.players, "capacity": view.capacity, "seconds": view.seconds_remaining})
		MatchEntryStatus.Phase.CLEANING_UP:
			return SdkText.text("sdk.cleaning_up_previous_match", "Cleaning up the previous match…")
		MatchEntryStatus.Phase.STARTING: return SdkText.text("sdk.starting_game", "Starting game…")
		_: return SdkText.text("sdk.connecting", "Connecting…")
