extends Control
## Read-only receiver in the field lesson slot. Orders owns the cue clock.
## Story and ECHO share the same clear area above the magazine.

const Grip = preload("res://game/induction/touch/grip.gd")
const Ink = preload("res://game/hud/visor/visor_ink.gd")
const AIM_RADIUS := 32.0
const MAGAZINE_GAP := 114.0
const FACE_RATE := 24.0
const CAPTION_HEIGHT := 112.0
const EXTRA_SUBTITLE_ROW := 40.0
const EXTRA_KEY_ROW := 32.0

@onready var _plate: Control = $Plate
@onready var _copy: VBoxContainer = $Plate/Copy
@onready var _line: Label = $Plate/Copy/Subtitle
@onready var _key: Label = $Plate/Copy/Instruction
@onready var _guide: Control = get_node_or_null(^"../../Guidance/Bar")
@onready var _base_size: Vector2 = _plate.size
@onready var _line_size: int = _line.label_settings.font_size
@onready var _key_size: int = _key.label_settings.font_size

var _cue: StringName
var _step: int
var _age: float
var _view: Vector2
var _insets: Vector4
var _mobile: bool
var _target: Vector2
var _hint: Rect2
var _highlight: Rect2
var _instruction: String
var _prompt: Control
var _prompt_box: Rect2


func _ready() -> void:
	style_speaker($Plate/Copy/Speaker, Ink.ICE)


static func style_speaker(label: Label, tint: Color) -> void:
	label.add_theme_font_override("font", Ink.BODY)
	label.add_theme_font_size_override("font_size", 21)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color(Ink.SHADE, 0.98))
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_shadow_color", Color(Ink.INK, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 2)


func present(id: StringName, line: String, instruction: String, step: int, age: float,
		target: Vector2, touch: Control, vitals: Control, _speaking: bool,
		action: StringName = &"") -> void:
	var mobile := is_instance_valid(touch) and touch.is_visible_in_tree()
	var insets: Vector4 = touch.safe_insets() if is_instance_valid(touch) else Vector4.ZERO
	var changed := id != _cue or step != _step
	var tick := int(age * FACE_RATE) != int(_age * FACE_RATE)
	var hint := Rect2()
	if step > 0 and id == &"move" and instruction.is_empty() and is_instance_valid(_guide) and _guide.is_visible_in_tree():
		hint = _guide.get_global_rect()
	var prompt := Rect2()
	if step == 0 and is_instance_valid(touch):
		if not is_instance_valid(_prompt):
			_prompt = touch.get_node_or_null(^"../Hud/PromptLabel")
		if is_instance_valid(_prompt) and _prompt.is_visible_in_tree():
			prompt = _prompt.get_global_rect()
	var relayout := hint != _hint or prompt != _prompt_box or id != _cue or step != _step \
			or _line.text != line or _instruction != instruction \
			or _view != size or insets != _insets or mobile != _mobile
	_age = age
	_step = step
	_cue = id
	if relayout:
		_prompt_box = prompt
		_hint = hint
		_view = size
		_insets = insets
		_mobile = mobile
		_fit(touch, line, instruction)
	# A floating stick can begin anywhere on the left, including on the text.
	var held: bool = mobile and touch._stick_index >= 0
	var clear: bool = not held or not _plate.get_rect().grow(touch.stick_radius + 34.0).has_point(touch._stick_origin)
	if mobile and touch.overlaps_relay_cancel(_plate.get_global_rect()):
		clear = false
	if _plate.visible != clear:
		_plate.visible = clear
	var mark := Rect2()
	if step == 0:
		if mobile and clear and action != &"":
			mark = _live_button(touch, action)
	elif id == &"vitals" and is_instance_valid(vitals) and vitals.is_visible_in_tree():
		mark = vitals.get_global_rect()
	elif mobile and id == &"move" and not held:
		var r: float = touch.stick_radius * 0.66
		var center: Vector2 = touch._resting_stick_center()
		mark = Rect2(center - Vector2.ONE * r, Vector2.ONE * 2.0 * r)
	elif mobile and id == &"swap":
		var button: Button = touch.button(&"swap")
		if button != null and button.is_visible_in_tree() and button.visual_state() == &"normal":
			mark = button.get_global_rect()
	if relayout or mark != _highlight or changed or (tick and mark.has_area()) \
			or (step > 0 and id == &"aim" and (tick or _target != target)):
		_highlight = mark
		_target = target
		queue_redraw()


# Highlight the current dial, including custom layouts. A held action, spent
# cooldown or special presentation such as Execute owns its own rim feedback.
func _live_button(touch: Control, action: StringName) -> Rect2:
	var button: Button = touch.button(action)
	if button == null or not button.is_visible_in_tree() or button.visual_state() != &"normal":
		return Rect2()
	var status: StringName = button._field_status
	if status not in [&"", &"low", &"focused"] or (status == &"" and button._field_pulse > 0.0):
		return Rect2()
	var box := button.get_global_rect()
	if not box.has_area() or box.intersects(_plate.get_rect()):
		return Rect2()
	# Drag-to-look and utility rim taps can cross a button without pressing it.
	for finger: int in touch._contacts:
		if box.grow(24.0).has_point(touch._contacts[finger]):
			return Rect2()
	return box


# An active control or interaction prompt gets its own line. Reserve height
# before selecting a width so a two-line translation also clears the dials.
static func caption_area(view: Vector2, touch: Control, safe: Vector4, hint: Rect2, prompt: Rect2,
		height: float = CAPTION_HEIGHT) -> Rect2:
	var mobile := is_instance_valid(touch) and touch.is_visible_in_tree()
	var bottom := view.y - safe.w - (Grip.LESSON_CLEARANCE if mobile else MAGAZINE_GAP)
	if hint.has_area():
		bottom = minf(bottom - 45.0, hint.position.y - 6.0)
	var above := prompt.has_area() and prompt.end.y + 8.0 > bottom - height
	if above:
		bottom = view.y * 0.5 - 78.0
	var left := safe.x + 24.0
	var right := view.x - safe.z - 24.0
	if mobile:
		left = maxf(left, touch._resting_stick_center().x + touch.stick_radius + 10.0)
		for slot: StringName in touch.SLOTS:
			var button: Button = touch.button(slot)
			if button == null or not button.is_visible_in_tree():
				continue
			var box := button.get_global_rect().grow(8.0)
			if box.position.y < bottom and box.end.y > bottom - height:
				if box.get_center().x < view.x * 0.5:
					left = maxf(left, box.end.x)
				else:
					right = minf(right, box.position.x)
	var width := clampf(right - left, 300.0, 720.0)
	var start := clampf((view.x - width) * 0.5, left, maxf(left, right - width))
	return Rect2(Vector2(start, bottom - height).round(), Vector2(width, height))


func _fit(touch: Control, line: String, instruction: String) -> void:
	# Reserve the full possible height before wrapping. On compact phones
	# the Fire button sits just above the one-line caption's right edge.
	var reserve := _base_size.y
	if not instruction.is_empty():
		reserve += EXTRA_SUBTITLE_ROW
		if _step > 0 and _cue == &"vitals":
			reserve += EXTRA_KEY_ROW
	var area := caption_area(size, touch, _insets, _hint, _prompt_box, reserve)
	var room := area.size.x - _copy.offset_left + _copy.offset_right
	_line.text = line
	_line.label_settings.font_size = subtitle_size(line, room - 3.0, _line_size)
	_instruction = instruction
	_key.visible = not instruction.is_empty()
	var px := _key_size
	var font := _key.label_settings.font
	# The two vitals phrases are informational. Split at the editorial break
	# before the legend becomes too small to read on a narrow display.
	var split := _step > 0 and _cue == &"vitals" and instruction.contains(" · ") \
			and font.get_string_size(instruction, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x > room
	_key.text = instruction.replace(" · ", "\n") if split else instruction
	while true:
		var key_width := ceilf(font.get_multiline_string_size(
				_key.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
		if key_width <= room or px <= 15:
			break
		px -= 1
	_key.label_settings.font_size = px
	var title := _line.label_settings
	var height := _base_size.y
	if _key.visible and title.font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, title.font_size).x > room:
		height += EXTRA_SUBTITLE_ROW
	_plate.size = Vector2(area.size.x, height + (EXTRA_KEY_ROW if split else 0.0))
	_plate.position = Vector2(area.position.x, area.end.y - _plate.size.y).round()


# Preserve a single line for short phrases. Keep long translations to two
# rows above the action without scaling the whole panel or clipping words.
static func subtitle_size(line: String, room: float, title_size: int = 25) -> int:
	var font := Ink.BODY
	for px: int in range(title_size, title_size - 3, -1):
		if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= room:
			return px
	for px: int in range(title_size - 2, 16, -1):
		var extent := font.get_multiline_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, room, px)
		if extent.y <= font.get_height(px) * 2.0 + 1.0:
			return px
	return 16


func _draw() -> void:
	if _step > 0 and _cue == &"aim":
		_sight()
	elif _highlight.has_area():
		if _step > 0 and _cue == &"vitals":
			_brackets()
		else:
			var center := _highlight.get_center()
			var wave := 0.5 + 0.5 * cos(_age * 5.0)
			var radius := _highlight.size.x * 0.5 + 4.0 + 4.0 * wave
			_segments(center, radius, 0.48, Ink.ICE.lerp(Ink.LIGHT, wave * 0.55))
			for side: int in [-1, 1]:
				var axis := Vector2.RIGHT * side
				var tip := center + axis * (radius + 3 + 3 * wave)
				if _step == 0:
					# Omit the outboard chevron on controls against a screen edge
					# or the plate. Keep the segmented rim on the live dial.
					var heel := center + axis * (_highlight.size.x * 0.5 + 27.0)
					if heel.x < _insets.x or heel.x > size.x - _insets.z:
						continue
					if _plate.get_rect().grow(12.0).has_point(heel):
						continue
				_arrow(tip, -axis)


func _segments(center: Vector2, radius: float, span: float, tint: Color) -> void:
	for i: int in 4:
		var angle := (i + 0.5) * PI * 0.5
		draw_arc(center, radius, angle - span, angle + span, 16, Ink.SHADE, 8.0, true)
		draw_arc(center, radius, angle - span, angle + span, 16, tint, 4.0, true)


func _sight() -> void:
	var distance := _target.distance_to(size * 0.5)
	var tint := Ink.LIGHT if distance <= AIM_RADIUS else Ink.ICE
	_segments(_target, AIM_RADIUS, 0.64, tint)
	for i: int in 4:
		var ray := Vector2.from_angle(i * PI * 0.5)
		draw_line(_target + ray * 25, _target + ray * 39, Ink.SHADE, 6.0, true)
		draw_line(_target + ray * 25, _target + ray * 39, Ink.LIGHT, 3.0, true)
	if distance > 85.0:
		var direction := (size * 0.5).direction_to(_target)
		var tip := _target - direction * (43.0 + 3.0 * cos(_age * 5.0))
		_arrow(tip, direction)
		if distance > 106.0:
			_arrow(tip - direction * 15, direction)


func _arrow(tip: Vector2, axis: Vector2) -> void:
	var heel := tip - axis * 9.0
	var wing := axis.orthogonal() * 10.0
	var points := PackedVector2Array([heel - wing, tip, heel + wing])
	draw_polyline(points, Ink.SHADE, 9.0, true)
	draw_polyline(points, Ink.LIGHT, 4.5, true)


func _brackets() -> void:
	var frame := _highlight.grow(4.0 + 2.0 * cos(_age * 4.0))
	frame.position.x = maxf(4.0, frame.position.x)
	for i: int in 4:
		var corner := Vector2(1 if i & 1 else -1, 1 if i & 2 else -1)
		var tip := frame.get_center() + corner * frame.size * 0.5
		var points := PackedVector2Array([
			tip - Vector2(corner.x * 18, 0), tip, tip - Vector2(0, corner.y * 13)
		])
		draw_polyline(points, Ink.SHADE, 8.0, true)
		draw_polyline(points, Ink.ICE, 4.0, true)
