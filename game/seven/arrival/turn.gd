extends Control
## A tap changes the framing. A sweep rotates the actual actor about its
## stance. Keep one finger from beginning a second, accidental close-up.

const RELEASED: int = -2
const MOUSE: int = -1

@export_range(0.2, 1.0) var sweep_turns: float = 0.62
@export_range(0.1, 1.0) var rack_seconds: float = 0.42

var yaw: float
var closer: bool
var focus: float
var _fraction: float
var _pointer: int = RELEASED
var _dragging: bool
var _down: Vector2
var _base: float
var _idle: float

@onready var _legend: Control = $Band
@onready var _caption: Label = $Band/Plate/Caption


func _ready() -> void:
	GameText.language_changed.connect(_translate)
	visibility_changed.connect(_reset)
	resized.connect(_release)
	resized.connect(_fit_caption)
	_reset()


func _translate() -> void:
	if closer:
		_caption.text = GameText.text("seven.turn.return", "Drag to turn  ·  Tap to reset", {})
	else:
		_caption.text = GameText.text("seven.turn.focus", "Drag to turn  ·  Tap to zoom", {})

	_fit_caption()


func _fit_caption() -> void:
	# Keep both gestures within the passenger area, including the plate padding.
	var width: float = maxf(130.0, floorf(size.x * 0.88) - 36.0)
	var font: Font = _caption.get_theme_font(&"font")
	var points: int = _caption.get_theme_font_size(&"font_size")
	var advance: float = font.get_string_size(_caption.tr(_caption.text), HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	_caption.custom_minimum_size.x = minf(width, ceilf(advance) + 2.0)


func _reset() -> void:
	_release()
	closer = false
	_fraction = 0.0
	focus = 0.0
	yaw = 0.0
	_idle = 0.0
	_legend.modulate.a = 1.0
	_translate()


func _release() -> void:
	_pointer = RELEASED
	_dragging = false


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_release()


func integrate(delta: float) -> void:
	_fraction = move_toward(_fraction, float(closer), delta / rack_seconds)
	focus = smoothstep(0.0, 1.0, _fraction)
	_idle += delta
	var opacity: float = 0.0 if _dragging else (0.63 if _idle > 6.0 else 1.0)
	_legend.modulate.a = move_toward(_legend.modulate.a, opacity, delta * 6.0)
	if _pointer != RELEASED and _blocked():
		_release()


func _blocked() -> bool:
	var entry: Node = get_tree().current_scene
	return (
			entry != null
			and entry.has_method(&"gameplay_input_blocked")
			and entry.call(&"gameplay_input_blocked")
	)


func _gui_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if _blocked():
		_release()
		return
	if event is InputEventScreenTouch:
		_press(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_move(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_press(MOUSE, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseMotion and _pointer == MOUSE:
		_move(MOUSE, event.position)


func _press(id: int, point: Vector2, pressed: bool, canceled: bool) -> void:
	if pressed and not canceled:
		if _pointer != RELEASED:
			return
		_pointer = id
		_down = point
		_base = yaw
		_idle = 0.0
		accept_event()
	elif id == _pointer:
		if (
				not canceled
				and not _dragging
				and point.distance_to(_down) < 13.0
				and Rect2(Vector2.ZERO, size).has_point(point)
		):
			closer = not closer
			_translate()
		_release()
		accept_event()


func _move(id: int, point: Vector2) -> void:
	if id != _pointer:
		return
	if _dragging or point.distance_to(_down) >= 13.0:
		_dragging = true
		var fraction: float = (point.x - _down.x) / maxf(size.x, 1.0)
		yaw = wrapf(_base + fraction * TAU * sweep_turns, -PI, PI)
	_idle = 0.0
	accept_event()
