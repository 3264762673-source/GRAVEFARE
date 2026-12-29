extends "res://ui/ui_menu.gd"
## Preview the real HUD faces inside the settings modal. All edits stay
## local to this page until Apply, including the reset and trace options.

const Grip := preload("res://game/induction/touch/grip.gd")
const GOLD := Color("ffbf72")
const COOL := Color("9fdef5")
const MOUSE: int = -2
var _pad: Control
var _settings: GameSettings
var _grip: Grip = Grip.new()
var _draft: Dictionary = {}
var _selected: StringName = &"fire"
var _dragging: int = -1
var _offset: Vector2
var _safe: Vector4
var _poll_at: int = 0
var _portrait: bool = false
var _faces: Dictionary[StringName, Button] = {}

@onready var _header: HBoxContainer = $Header
@onready var _dial: PanelContainer = $Dial


func _ready() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_STOP
	default_focus = $Header/Apply
	for action: StringName in Grip.SLOTS:
		var b: Button = $Faces.get_node(String(action))
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.set_field_face(true)
		_faces[action] = b
	$Header/Apply.pressed.connect(_apply)
	$Header/Reset.pressed.connect(_reset)
	$Header/Cancel.pressed.connect(hide)
	$Header/Trace.toggled.connect(_trace)
	$Dial/Column/Size/Less.pressed.connect(_adjust.bind(-0.05, 0.0))
	$Dial/Column/Size/More.pressed.connect(_adjust.bind(0.05, 0.0))
	$Dial/Column/Opacity/Less.pressed.connect(_adjust.bind(0.0, -0.05))
	$Dial/Column/Opacity/More.pressed.connect(_adjust.bind(0.0, 0.05))
	resized.connect(_arrange, CONNECT_DEFERRED)
	_header.resized.connect(_fit_preview)
	GameText.language_changed.connect(_translate)
	get_parent().visibility_changed.connect(_check_parent)
	visibility_changed.connect(func() -> void: set_process(is_visible_in_tree()))
	set_process(false)


func _process(_delta: float) -> void:
	# The live HUD is paused. Query again even if the window dimensions
	# stayed the same after the phone was flipped.
	if Time.get_ticks_msec() >= _poll_at:
		_poll_at = Time.get_ticks_msec() + 200
		if _pad.is_portrait() != _portrait or _pad._compute_safe_insets() != _safe:
			_arrange()


func _check_parent() -> void:
	if not get_parent().is_visible_in_tree():
		hide()


func _notification(what: int) -> void:
	if (
			what
			in [
				NOTIFICATION_APPLICATION_PAUSED,
				NOTIFICATION_APPLICATION_FOCUS_OUT,
				NOTIFICATION_WM_WINDOW_FOCUS_OUT,
			]
	):
		_dragging = -1


func open(pad: Control, settings: GameSettings) -> void:
	_pad = pad
	_settings = settings
	_selected = &"fire"
	_draft = settings.touch_layout.duplicate(true)
	show()
	_arrange()


func _arrange() -> void:
	if not is_visible_in_tree() or _pad == null:
		return
	_dragging = -1
	_safe = _pad._compute_safe_insets()
	_grip.panel_sizes = _pad._grip.panel_sizes.duplicate()
	_grip.configure(size, _safe, _draft, _pad.interface_scale())
	_portrait = _pad.is_portrait()
	var area: Rect2 = _grip.safe
	_header.position = area.position + Vector2(24, 18)
	_header.size = Vector2(area.size.x - 48.0, 84.0)
	_dial.position = Vector2(area.get_center().x, area.end.y - 100.0)
	_fit_preview()
	_dial.visible = not _portrait
	$Faces.visible = not _portrait
	$Header/Trace.visible = not _portrait
	$Header/Apply.visible = not _portrait
	$Header/Reset.visible = not _portrait
	$Header/Trace.set_pressed_no_signal(_grip.trace)
	_translate()


func _translate() -> void:
	if not is_visible_in_tree() or _pad == null:
		return
	$Header/Intro/Title.text = GameText.text("field.grip.layout", "Touch layout", {})
	if _portrait:
		$Header/Intro/Help.text = GameText.text("field.grip.turn", "Turn your phone sideways", {})
	elif not _settings.can_save:
		var temporary: String = "Layout saved for this session only."
		$Header/Intro/Help.text = GameText.text("field.grip.local", temporary, {})
	else:
		$Header/Intro/Help.text = GameText.text("field.grip.help", "Drag controls, objective or minimap.", {})
	$Header/Trace.text = GameText.text("field.grip.trace", "Show thumbs", {})
	$Header/Reset.text = GameText.text("field.grip.reset", "Reset", {})
	$Header/Cancel.text = GameText.text("field.grip.cancel", "Cancel", {})
	$Header/Apply.text = GameText.text("field.grip.apply", "Apply", {})
	for action: StringName in Grip.SLOTS:
		_update_face(action)
	_values()
	_fit_header.call_deferred()


func _fit_header() -> void:
	if not is_visible_in_tree():
		return
	# A wider previous locale may have grown the container past the safe area.
	_header.size = Vector2(_grip.safe.size.x - 48.0, 84.0)


## Wrapped instructions can grow the toolbar after a language change.
## Keep the drawn preview and its hit transform between the two toolbars.
func _fit_preview() -> void:
	if _portrait or _pad == null or not is_visible_in_tree():
		return
	var area: Rect2 = _grip.safe
	var top := _header.get_rect().end.y + 12.0
	var bottom := _dial.position.y - 8.0
	var zoom := maxf(0.1, (bottom - top) / area.size.y)
	$Faces.scale = Vector2.ONE * zoom
	$Faces.position = Vector2(area.get_center().x, (top + bottom) * 0.5) - area.get_center() * zoom
	queue_redraw()


func _name_for(action: StringName) -> String:
	match action:
		Grip.STICK:
			return GameText.text("field.grip.stick", "Move", {})
		&"quest":
			return GameText.text("field.grip.quest", "Objective", {})
		&"minimap":
			return GameText.text("field.grip.minimap", "Minimap", {})
		&"fire_left", &"fire":
			if action == &"fire_left":
				return GameText.text("field.grip.left", "Left fire", {})
			return GameText.text("field.grip.right", "Right fire", {})
		&"swap":
			return GameText.text("touch.swap", "Swap", {})
		&"dodge":
			return GameText.text("field.dash", "Dash", {})
		_:
			return _pad._button_label(action, _pad._spec(action, true))


func _update_face(action: StringName) -> void:
	if not _faces.has(action):
		return
	var face: Button = _faces[action]
	var spec: Array = _pad._spec(action, true)
	var diameter: float = _grip.radii[action] * 2.0
	face.setup(
			spec[2],
			GameText.text("touch.fire", "Fire", {}) if action in _pad.TRIGGERS else _name_for(action),
			diameter,
			_pad._icon_px(diameter),
			_pad._font_px(diameter),
			action in _pad.TRIGGERS
	)
	face.size = Vector2.ONE * diameter
	face.position = _grip.centers[action] - face.size * 0.5
	face.modulate.a = _grip.alphas[action]


func _values() -> void:
	var scale_pct: int = roundi(_grip.scale_for(_selected) * 100.0)
	var alpha_pct: int = roundi(_grip.alphas[_selected] * 100.0)
	$Dial/Column/Action.text = _name_for(_selected)
	var diameter: Label = $Dial/Column/Size/Value
	var opacity: Label = $Dial/Column/Opacity/Value
	diameter.text = GameText.text("field.grip.size", "Size {value}%", { "value": scale_pct })
	opacity.text = GameText.text("field.grip.opacity", "Opacity {value}%", { "value": alpha_pct })
	$Dial/Column/Size/Less.disabled = scale_pct <= roundi(100.0 * Grip.MIN_SCALE)
	$Dial/Column/Size/More.disabled = scale_pct >= roundi(100.0 * Grip.MAX_SCALE)
	$Dial/Column/Opacity/Less.disabled = alpha_pct <= roundi(100.0 * Grip.MIN_ALPHA)
	$Dial/Column/Opacity/More.disabled = alpha_pct >= 100
	_dial.reset_size()
	_dial.position.x = _grip.safe.get_center().x - _dial.size.x * 0.5
	queue_redraw()


func _adjust(factor: float, alpha: float) -> void:
	_edit(_grip.centers[_selected], factor, alpha)


func _edit(point: Vector2, factor: float, alpha: float) -> void:
	var new_scale: float = _grip.scale_for(_selected) + factor
	var new_alpha: float = _grip.alphas[_selected] + alpha
	if not _grip.configure_action(_selected, point, new_scale, new_alpha):
		return
	_draft = _grip.normalized_layout()
	if factor != 0.0 or alpha != 0.0:
		_update_face(_selected)
		_values()
	elif _faces.has(_selected):
		var face: Button = _faces[_selected]
		face.position = _grip.centers[_selected] - face.size * 0.5
	queue_redraw()


func _trace(enabled: bool) -> void:
	_grip.trace = enabled
	_draft["trace"] = enabled
	queue_redraw()


func _reset() -> void:
	_draft.clear()
	_arrange()


func _apply() -> void:
	if not _portrait:
		_settings.set_value(&"touch_layout", _draft)
		hide()


func _input(event: InputEvent) -> void:
	super(event)
	if not is_visible_in_tree() or not is_top() or _portrait:
		return
	if event is InputEventScreenTouch:
		_press(event.index, event.position, event.pressed and not event.canceled)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_press(MOUSE, event.position, event.pressed)
	elif event is InputEventMouseMotion:
		_drag(MOUSE, event.position)


func _press(id: int, position_on_screen: Vector2, down: bool) -> void:
	if down and _dragging == -1:
		var at: Vector2 = $Faces.get_global_transform_with_canvas().affine_inverse() * position_on_screen
		var action := _grip.pick(at, _grip.centers.keys())
		if action != &"":
			_selected = action
			_dragging = id
			_offset = _grip.centers[action] - at
			_values()
	if id == _dragging:
		if not down:
			_dragging = -1
		get_viewport().set_input_as_handled()


func _drag(id: int, position_on_screen: Vector2) -> void:
	if id != _dragging:
		return
	var at: Vector2 = $Faces.get_global_transform_with_canvas().affine_inverse() * position_on_screen
	_edit(at + _offset, 0.0, 0.0)
	get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("081116"))
	var area: Rect2 = _grip.safe
	if _portrait or _pad == null:
		return
	draw_set_transform($Faces.position, 0.0, $Faces.scale)
	draw_rect(area, Color("101e25"))
	draw_rect(area, Color(COOL, 0.44), false, 2.0)
	var guide := Color(COOL, 0.09)
	for x in range(1, 16):
		var line := area.position.x + area.size.x * x / 16.0
		draw_line(Vector2(line, area.position.y), Vector2(line, area.end.y), guide, 1.0)
	for row in range(1, 8):
		var y := area.position.y + area.size.y * row / 8.0
		draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), guide, 1.0)
	for panel: StringName in Grip.PANELS:
		var bounds := _grip.rect(panel)
		var tint := Color(COOL, _grip.alphas[panel])
		draw_rect(bounds, Color("183440", tint.a))
		draw_rect(bounds, tint, false, 2.0)
		draw_string(get_theme_font("font", "Label"), bounds.position + Vector2(0, bounds.size.y * 0.5 + 9),
				_name_for(panel), HORIZONTAL_ALIGNMENT_CENTER, bounds.size.x, 26, tint)
		if panel == _selected:
			draw_rect(bounds.grow(6), GOLD, false, 3.0)
	var pause := Vector2(area.end.x - 52, area.position.y + 112)
	draw_arc(pause, 30, 0, TAU, 48, COOL, 2.0, true)
	for x in [-6, 6]:
		draw_line(pause + Vector2(x, -11), pause + Vector2(x, 11), COOL, 5)
	var focus: Vector2 = size * 0.5
	draw_arc(focus, size.y * 0.09, 0.0, TAU, 80, Color(COOL, 0.27), 2.0, true)
	for n: int in 4:
		var axis: Vector2 = Vector2.RIGHT.rotated(PI * 0.5 * n)
		draw_line(focus + axis * 8.0, focus + axis * 18.0, COOL, 3.0)
	var at: Vector2 = _grip.centers[Grip.STICK]
	var radius: float = _grip.radii[Grip.STICK]
	var alpha: float = _grip.alphas[Grip.STICK]
	draw_circle(at, radius, Color(COOL, alpha * 0.13))
	draw_arc(at, radius, 0.0, TAU, 64, Color(COOL, alpha * 0.68), 3.0, true)
	draw_circle(at, radius * 0.36, Color(COOL, alpha * 0.84))
	var selected: Vector2 = _grip.centers[_selected]
	var ring: float = _grip.radii[_selected] + 9.0
	if _selected not in Grip.PANELS:
		draw_arc(selected, ring, 0.0, TAU, 72, GOLD, 3.0, true)
	if _grip.trace:
		draw_rect(area.grow(-1.0), COOL, false, 2.0)
		for action: StringName in [Grip.STICK, _selected]:
			draw_circle(_grip.centers[action], 82.0, Color(GOLD, 0.21))
			draw_arc(_grip.centers[action], 82.0, 0.0, TAU, 48, Color(GOLD, 0.72), 2.0, true)
