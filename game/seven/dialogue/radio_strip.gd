extends Control
## Listen, step through the exchange, or revisit a voice without moving the
## director's clock. The transcript belongs to this chapter's stage.

signal hold_changed
signal advance_requested

const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const Dial = preload("res://game/greyline/dials/phone_dial.gd")
const UiKit = preload("res://ui/ui_kit.gd")
const Story = preload("res://game/induction/last_train_story.gd")
const GOLD := Color("ffcf7c")
const BONE := Color("fff5db")
const DIM := Color("a6bcc5")
const PAGE: int = 3

@export var wash: Texture2D

var automatic: bool = true
var waiting: bool = false
var clean: bool = false
var _inset: Vector4
var _spoken: bool = false
var _order: int = -1
var _history: Array[Story.Beat] = []
var _part: Story.Beat
var _rows: Array[Button] = []
var _page: int
var _playing: int = -1
var _blink: float
var _guard: float
var _reveal_at: Vector2 = Vector2.INF
var _index: int
var _count: int
var _phase: float
var _was_held: bool
var _touch_id: int = -1
var _target: Button
var _origin: Vector2
var _recall: bool
var _rest_color := Color.WHITE

@onready var _auto: Button = $Top/Auto
@onready var _log: Button = $Top/Record
@onready var _eye: Button = $Top/Eye
@onready var _next: Button = $Advance
@onready var _back: Button = $Review/Sheet/Titlebar/Back
@onready var _previous: Button = $Review/Sheet/Pages/Earlier
@onready var _more: Button = $Review/Sheet/Pages/Later
@onready var _memory: AudioStreamPlayer = $Memory
@onready var _location: Label = $Location
@onready var _sheet: VBoxContainer = $Review/Sheet
@onready var _review: ColorRect = $Review
@onready var _skip: Button = $"../Skip"
@onready var _caption: VBoxContainer = $"../Caption"
@onready var _shade: TextureRect = $"../Shade"
@onready var _bar: ColorRect = $"../Time"
@onready var _speaker: Label = $"../Caption/Index"
@onready var _body: Label = $"../Caption/Line"
@onready var _title: Label = $"../Caption/Name"
@onready var _rule: Control = $"../Caption/Rule"


func _ready() -> void:
	resized.connect(_release)
	for row: Button in $Review/Sheet/Takes.get_children():
		row.pressed.connect(_play.bind(_rows.size()))
		_rows.append(row)
	_auto.pressed.connect(_toggle_auto)
	_log.pressed.connect(_open_log)
	_eye.pressed.connect(_set_clean.bind(true))
	_next.pressed.connect(_advance)
	_previous.pressed.connect(_turn.bind(-1))
	_more.pressed.connect(_turn.bind(1))
	_back.pressed.connect(close_log)
	_memory.finished.connect(_stop_memory)
	PressSkin.fit(_skip, false, true, 12)
	PressSkin.fit(_back, true, true, 6)
	for button: Button in [_previous, _more]:
		PressSkin.fit(button, false, true, 7)
	for row: Button in _rows:
		PressSkin.fit(row)
		row.add_theme_stylebox_override(&"pressed", PressSkin.face(2))
		row.get_node("Flow/Speaker").add_theme_font_override(&"font", UiKit.font("bold"))
		row.get_node("Flow/Speech").add_theme_font_override(&"font", UiKit.font("body"))
	PressSkin.fit(_auto, true, true, 12)
	PressSkin.fit(_log, false, true, 12)
	_location.add_theme_font_override(&"font", UiKit.font("bold"))
	_insert(_auto, Dial.Glyph.SKIP, 29)
	_insert(_log, Dial.Glyph.BOOK, 33)
	_insert(_eye, Dial.Glyph.EYE, 39)
	_eye.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_process(false)


func _insert(button: Button, symbol: int, width: int) -> void:
	var insert := AtlasTexture.new()
	insert.atlas = Dial.GLYPHS
	insert.region = Dial.GLASS[symbol - Dial.Glyph.TRIGGER]
	insert.filter_clip = true
	button.icon = insert
	button.expand_icon = true
	button.add_theme_constant_override(&"icon_max_width", width)
	button.add_theme_constant_override(&"h_separation", 7)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT]:
		_release()


func _process(delta: float) -> void:
	_guard = maxf(0.0, _guard - delta)
	if _guard == 0.0:
		_reveal_at = Vector2.INF
	_blink += delta
	if waiting or _playing >= 0 or _target != null:
		queue_redraw()


func begin(order: int, spoken: bool) -> void:
	reset()
	_order = order
	_spoken = spoken
	_guard = 0.2
	_blink = 0.0
	_title.visible = not spoken
	_rule.visible = not spoken
	(
			_body.horizontal_alignment
	) = HORIZONTAL_ALIGNMENT_CENTER if spoken else HORIZONTAL_ALIGNMENT_LEFT
	_speaker.horizontal_alignment = _body.horizontal_alignment
	_speaker.add_theme_font_size_override("font_size", 29 if spoken else 22)
	_body.add_theme_font_size_override("font_size", 34 if spoken else 27)
	_speaker.add_theme_color_override("font_color", GOLD)
	_caption.add_theme_constant_override("separation", 14 if spoken else 7)
	_caption.anchor_top = 1.0 if spoken else 0.64
	_caption.anchor_bottom = _caption.anchor_top
	_caption.grow_vertical = Control.GROW_DIRECTION_BEGIN if spoken else Control.GROW_DIRECTION_BOTH
	_caption.offset_top = 0.0
	_caption.offset_bottom = 0.0
	_caption.size = Vector2(594.0, 0.0)
	visible = spoken
	set_process(spoken)
	if spoken:
		_shade.texture = wash
		_refresh_controls()
		align_caption()


func reset() -> void:
	_release()
	_reveal_at = Vector2.INF
	_review.hide()
	_stop_memory()
	visible = false
	set_process(false)
	_spoken = false
	_part = null
	_index = 0
	_count = 0
	waiting = false
	_was_held = false
	clean = false
	_caption.show()
	_shade.show()
	_bar.show()
	_skip.show()
	_recall = false


func refresh(inset: Vector4) -> void:
	_inset = inset
	if not _spoken:
		return
	if _playing >= 0 and not _memory.playing and not _memory.stream_paused:
		_stop_memory()
	_location.text = i18n.text("train.title.%d" % _order, Story.HEADINGS[_order], {})
	$Top.position = Vector2(inset.x + 35.0, inset.y + 33.0)
	_location.position.y = inset.y + 49.0
	_location.visible = not clean and size.x - inset.x - inset.z > 1370.0
	_next.position.y = size.y - 208.0 - inset.w
	_sheet.size.x = minf(1088.0, size.x - inset.x - inset.z - 64.0)
	(
			_sheet.position
	) = Vector2(
			0.5 * (size.x + inset.x - inset.z - _sheet.size.x),
			0.5 * (size.y + inset.y - inset.w - _sheet.size.y)
	)
	_log.text = i18n.text("seven.log", "Log", {})
	_back.text = i18n.text("seven.resume", "Resume", {})
	$Review/Sheet/Titlebar/Title.text = i18n.text("seven.record", "Grey Line calls", {})
	$Review/Sheet/Titlebar/Help.text = i18n.text("seven.replay", "Tap a line to listen", {})
	_previous.text = i18n.text("seven.earlier", "Previous", {})
	_more.text = i18n.text("seven.later", "Next", {})
	_sheet.layout_direction = _caption.layout_direction
	_refresh_controls()
	align_caption()
	if reviewing():
		_show_page()


func align_caption() -> void:
	if not _spoken:
		return
	var width: float = minf(1140.0, size.x - _inset.x - _inset.z - 110.0)
	var midpoint: float = 0.5 * (size.x + _inset.x - _inset.z)
	var bottom: float = 80.0 + _inset.w
	_caption.offset_left = midpoint - 0.5 * width
	_caption.offset_right = midpoint + 0.5 * width
	_caption.offset_bottom = -bottom
	_caption.offset_top = -bottom - _caption.get_combined_minimum_size().y
	_shade.texture = wash


func current(beat: Story.Beat, position: int, count: int, record: bool) -> void:
	if _target == _next and _part != beat:
		_release()
	_part = beat
	_index = position
	_count = count
	waiting = false
	if _spoken and record and not _history.has(beat):
		_history.append(beat)
	_log.disabled = _history.is_empty()
	_guard = maxf(_guard, 0.12)
	_refresh_controls()


func progress(t: float) -> void:
	_phase = t
	align_caption()
	queue_redraw()


func _refresh_controls() -> void:
	_auto.text = i18n.text("seven.auto", "Auto", {}) if automatic else i18n.text("seven.tap", "Manual", {})
	_auto.add_theme_stylebox_override(&"normal", PressSkin.face(2 if automatic else 0, true, 12))
	_auto.add_theme_color_override("font_color", GOLD if automatic else BONE)
	$Top.visible = not clean
	_next.visible = not clean
	_next.disabled = clean
	queue_redraw()


func _set_clean(state: bool) -> void:
	if state and reviewing():
		return
	clean = state
	_caption.visible = not state
	_shade.visible = not state
	_bar.visible = not state
	_skip.visible = not state
	_location.visible = not state and size.x - _inset.x - _inset.z > 1370.0
	_refresh_controls()


func _advance() -> void:
	if _guard > 0.0 or reviewing() or clean or _part == null:
		return
	_guard = 0.18
	waiting = false
	_notify_hold()
	advance_requested.emit()


func _toggle_auto() -> void:
	automatic = not automatic
	if automatic and waiting:
		waiting = false
		_notify_hold()
		_guard = 0.0
		_advance()
	_refresh_controls()


func wait_for_tap() -> void:
	if clean:
		_set_clean(false)
	waiting = true
	_notify_hold()


func holding() -> bool:
	return waiting or reviewing()


func reviewing() -> bool:
	return _review.visible


func _notify_hold() -> void:
	var is_held: bool = holding()
	if is_held != _was_held:
		_was_held = is_held
		hold_changed.emit()
	queue_redraw()


func _open_log() -> void:
	if _history.is_empty() or clean:
		return
	_stop_memory()
	_page = floori(float(_history.size() - 1) / PAGE)
	_review.show()
	_skip.hide()
	_show_page()
	_notify_hold()


func close_log() -> void:
	if not reviewing():
		return
	_release()
	_review.hide()
	_skip.show()
	_stop_memory()
	_guard = 0.15
	_notify_hold()


func _turn(delta: int) -> void:
	var page: int = clampi(_page + delta, 0, floori(float(_history.size() - 1) / PAGE))
	if _page != page:
		_stop_memory()
		_page = page
		_show_page()


func _show_page() -> void:
	var total: int = ceili(float(_history.size()) / PAGE)
	_previous.disabled = _page == 0
	_more.disabled = _page + 1 == total
	$Review/Sheet/Pages/Count.text = "%02d  /  %02d" % [_page + 1, total]
	for i: int in _rows.size():
		var row: Button = _rows[i]
		var key: int = _page * PAGE + i
		(
				row.size_flags_vertical
		) = (
				Control.SIZE_EXPAND_FILL if _history.size() - _page * PAGE >= PAGE
				else Control.SIZE_FILL
		)
		row.visible = key < _history.size()
		if row.visible:
			var beat: Story.Beat = _history[key]
			row.get_node(
					"Flow/Speaker"
			).text = (
					"%02d   " % (key + 1)
					+ i18n.text("train." + String(beat.role), Story.LABELS[beat.role], {})
			)
			row.get_node("Flow/Speech").text = i18n.text("train.line." + beat.id, beat.line, {})
			row.button_pressed = key == _playing
	queue_redraw()


func _play(row: int) -> void:
	var key: int = _page * PAGE + row
	if _playing == key:
		_stop_memory()
		return
	_stop_memory()
	if key >= _history.size() or not reviewing():
		return
	_playing = key
	_memory.stream = _history[key].stream
	_memory.play()
	_rows[row].button_pressed = true
	queue_redraw()


func _stop_memory() -> void:
	_memory.stop()
	_memory.stream_paused = false
	_playing = -1
	for row: Button in _rows:
		row.button_pressed = false
	queue_redraw()


func suspend_memory(on: bool) -> void:
	if on:
		_release()
	if _memory.playing or _memory.stream_paused:
		_memory.stream_paused = on


func _show_touch(button: Button) -> void:
	if is_instance_valid(_target):
		_target.self_modulate = _rest_color
	_target = button
	if _target != null:
		_rest_color = _target.self_modulate
		_target.self_modulate = Color("ffd69e")
	queue_redraw()


func _release() -> void:
	_touch_id = -1
	_show_touch(null)
	queue_redraw()


func _button(pos: Vector2) -> Button:
	var controls: Array[Button] = [_auto, _log, _eye, _next]
	if reviewing():
		controls = [_back, _previous, _more]
		controls.append_array(_rows)
	for button: Button in controls:
		if (
				button.is_visible_in_tree()
				and not button.disabled
				and button.get_global_rect().has_point(pos)
		):
			return button
	return null


func handle(event: InputEvent) -> bool:
	if not is_visible_in_tree():
		return false
	if clean:
		return _restore_from_clean(event)
	if (
			reviewing()
			and (event.is_action_pressed(&"pause") or event.is_action_pressed(&"tutorial_skip"))
	):
		close_log()
		return true
	if event is InputEventScreenDrag and event.index == _touch_id:
		if _origin.distance_to(event.position) > 28.0:
			_show_touch(null)
		return true
	if not event is InputEventScreenTouch:
		return false
	return _touch(event as InputEventScreenTouch)


func _restore_from_clean(event: InputEvent) -> bool:
	if (
			event is InputEventScreenTouch and event.pressed
			or event is InputEventMouseButton and event.pressed
			or event.is_action_pressed(&"pause")
	):
		_set_clean(false)
		_guard = 0.18
		if event is InputEventScreenTouch:
			_reveal_at = event.position
		return true
	return false


func _touch(touch: InputEventScreenTouch) -> bool:
	if touch.pressed and not touch.canceled:
		if _touch_id >= 0:
			return true
		# Resume and the clean view can uncover Skip right under the thumb.
		# Absorb a repeat there without delaying Skip anywhere else.
		if (
				_reveal_at.distance_to(touch.position) < 28.0
				and _skip.is_visible_in_tree()
				and _skip.get_global_rect().has_point(touch.position)
		):
			return true
		_reveal_at = Vector2.INF
		var hit: Button = _button(touch.position)
		if hit == null and not reviewing():
			return false
		_origin = touch.position
		_touch_id = touch.index
		_show_touch(hit)
		_recall = reviewing()
		queue_redraw()
		return true
	if touch.index != _touch_id:
		return false
	var target: Button = _target
	var drag: Vector2 = touch.position - _origin
	_release()
	if not touch.canceled and reviewing() == _recall:
		if _recall and absf(drag.x) > 96.0 and absf(drag.x) > 1.4 * absf(drag.y):
			_turn(-1 if drag.x > 0.0 else 1)
		elif target != null and drag.length() < 28.0 and target == _button(touch.position):
			target.pressed.emit()
			if target == _back:
				_reveal_at = touch.position
	return true


func _diamond(at: Vector2, radius: float, tone: Color, filled: bool) -> void:
	var p := PackedVector2Array(
			[
				at + Vector2.UP * radius,
				at + Vector2.RIGHT * radius,
				at + Vector2.DOWN * radius,
				at + Vector2.LEFT * radius,
				at + Vector2.UP * radius,
			]
	)
	if filled:
		if radius >= 0.55:
			draw_colored_polygon(p.slice(0, 4), tone)
	else:
		draw_polyline(p, tone, 1.8, true)


func _draw() -> void:
	if clean or not _spoken:
		return
	var eye: Vector2 = _eye.get_global_rect().get_center() - global_position
	var hot: bool = _eye == _target or _eye.button_pressed
	Dial.stamp(self, Dial.Face.COPPER if hot else Dial.Face.STEEL, eye, 72.0, Color.WHITE)
	if _part == null:
		return
	var focus: Vector2 = _speaker.get_global_rect().get_center()
	var typeface: Font = _speaker.get_theme_font("font")
	var width: float = typeface.get_string_size(
			_speaker.text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			_speaker.get_theme_font_size("font_size")
	).x
	var gap: float = 25.0 + width * 0.5
	var alpha: float = _caption.modulate.a
	var accent := Color(GOLD, alpha)
	for side: float in [-1.0, 1.0]:
		var step := Vector2(side, 0)
		var tip: Vector2 = focus + step * gap
		_diamond(tip, 4.5, accent, true)
		var finish: Vector2 = tip + step * 144.0
		draw_polyline_colors(
				PackedVector2Array([tip, finish]),
				PackedColorArray([Color(GOLD, alpha * 0.86), Color(GOLD, 0.0)]),
				1.55,
				true
		)
	# Keep both the active line and manual chevron above the film time bar
	# and below the last row of captions, including the low point of the bob.
	var center: Vector2 = Vector2(focus.x, size.y - 63.0 - _inset.w)
	if not automatic or waiting:
		center.y += 2.0 * sin(4.7 * _blink)
		_diamond(center, 10.0, accent, false)
		_diamond(center, 5.0, accent, true)
		draw_polyline(
				PackedVector2Array(
						[center + Vector2(-10, 4), center + Vector2(0, 14), center + Vector2(10, 4)]
				),
				accent,
				2.0,
				true
		)
	else:
		for i: int in _count:
			var at: Vector2 = center + Vector2(23.0 * (i - (_count - 1) * 0.5), 0.0)
			_diamond(
					at,
					7.5 if i == _index else 4.0,
					accent if i <= _index else Color(DIM, alpha * 0.6),
					i < _index
			)
			if i == _index:
				_diamond(at, 4.5 * _phase, accent, true)
