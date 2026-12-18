extends Node3D
## Offline SDK camera-input viewer with a game-owned camera; no session is started.

@export var mouse_sensitivity: float = 0.0035
@export var zoom_step: float = 1.0
@export var initial_distance: float = 8.5

const SCROLL_POLICY := "input_devices/pointing/scroll_as_pan"

var yaw := 0.0
var pitch := deg_to_rad(-22.0)
var distance := 8.5
var pan_events := 0
var magnify_events := 0
var wheel_events := 0
var _dragging := false
var _scroll_mode: PlayerControlsConfig.ScrollMode = PlayerControlsConfig.ScrollMode.ORBIT
@onready var _camera_input := PlayerCameraInput.new(get_window())
var _last_event := "none"

@onready var _pivot: Node3D = $CameraPivot
@onready var _camera: Camera3D = $CameraPivot/Camera3D
@onready var _rows: VBoxContainer = $HudLayer/Panel/Margin/Rows
@onready var _pan_mode: CheckButton = $HudLayer/Panel/Margin/Rows/Buttons/PanMode

func _ready() -> void:
	_pan_mode.set_pressed_no_signal(_scroll_mode == PlayerControlsConfig.ScrollMode.ORBIT)
	_pan_mode.toggled.connect(_set_pan_mode)
	$HudLayer/Panel/Margin/Rows/Buttons/Reset.pressed.connect(_reset)
	i18n.language_changed.connect(_refresh_text)
	_reset()

func _set_pan_mode(enabled: bool) -> void:
	_scroll_mode = PlayerControlsConfig.ScrollMode.ORBIT if enabled else PlayerControlsConfig.ScrollMode.ZOOM
	_refresh_text()

func _reset() -> void:
	yaw = 0.0
	pitch = deg_to_rad(-22.0)
	distance = initial_distance
	pan_events = 0
	magnify_events = 0
	wheel_events = 0
	_last_event = "none"
	_dragging = false
	_update_camera()

func _input(event: InputEvent) -> void:
	# Releases must also retire a drag when UI consumes the button-up event.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		_dragging = false
	elif _dragging and event is InputEventMouseMotion:
		_apply_camera_event(event)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_dragging = false

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_dragging = event.pressed
		get_viewport().set_input_as_handled()
	else:
		_apply_camera_event(event)

func _apply_camera_event(event: InputEvent) -> void:
	if _camera_input.handle(event, _scroll_mode, _dragging):
		yaw = wrapf(yaw - _camera_input.look_delta.x * mouse_sensitivity, -PI, PI)
		pitch = clampf(pitch - _camera_input.look_delta.y * mouse_sensitivity, deg_to_rad(-75), deg_to_rad(75))
		distance = clampf(distance + _camera_input.zoom_delta * zoom_step, 2.0, 20.0)
		if event is InputEventPanGesture:
			pan_events += 1
			_last_event = "InputEventPanGesture delta=%s" % event.delta
		elif event is InputEventMagnifyGesture:
			magnify_events += 1
			_last_event = "InputEventMagnifyGesture factor=%.4f" % event.factor
		elif event is InputEventMouseMotion:
			_last_event = "InputEventMouseMotion relative=%s" % event.relative
		else:
			wheel_events += 1
			_last_event = "InputEventMouseButton wheel=%d factor=%.4f" % [event.button_index, event.factor]
	else:
		return
	_update_camera()
	get_viewport().set_input_as_handled()

func _update_camera() -> void:
	_pivot.rotation = Vector3(pitch, yaw, 0)
	_camera.position.z = distance
	_refresh_text()

func _refresh_text() -> void:
	_rows.get_node("Title").text = i18n.text("gestures.title", "Gesture lab")
	_rows.get_node("Instructions").text = i18n.text("gestures.instructions", "Scroll orbit on: wheel/pan rotate. Off: wheel/pan zoom.\nPinch or Ctrl-scroll: zoom   Right-drag: orbit")
	_pan_mode.text = i18n.text("gestures.pan_mode", "Scroll orbit")
	_rows.get_node("Buttons/Reset").text = i18n.text("gestures.reset", "Reset camera")
	var profile: String = str(ProjectSettings.get_setting("gamewave/input/profile", "legacy"))
	_rows.get_node("Runtime").text = "OS: %s   profile: %s\nscroll_as_pan: %s" % [OS.get_name(), profile, ProjectSettings.get_setting(SCROLL_POLICY, false)]
	_rows.get_node("Stats").text = "Pan: %d   Magnify: %d   Wheel: %d\nyaw: %.1f deg   pitch: %.1f deg   distance: %.3f\n%s" % [pan_events, magnify_events, wheel_events, rad_to_deg(yaw), rad_to_deg(pitch), distance, _last_event]
	_rows.get_node("Note").text = i18n.text("gestures.runtime_note", "SDK camera mapping works in stock Godot and controlled runtimes.\nRaw event types may differ; this switch changes only the camera.")
