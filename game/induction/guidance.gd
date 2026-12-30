extends Control
## Orders owns the lesson. This overlay only reflects its current prompt and the
## real touch controls, sharing the Bar rectangle with the route marker.

const Grip = preload("res://game/induction/touch/grip.gd")
const Ink = preload("res://game/hud/visor/visor_ink.gd")
const PULSE_SECONDS := 1.65
const READOUT_GUTTER: float = 348.0
const CHECK_STRIKE: float = 0.12

var touch: Control
var action: StringName
var outcome: StringName
var _age: float = 0.0
var _safe: Vector4
var _gap := 0.0
var _copy: String
var _low: bool
var _opening_move := false
var _opening_dismissed := false
var _hud: Control
@onready var _bar: PanelContainer = $Bar
@onready var _hint: Label = $Bar/Hint
const LABEL_SIZE := 21


func _ready() -> void:
	# The lesson floats as text. Leave the scene visible behind it.
	_bar.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_hint.add_theme_font_override("font", Ink.BODY)
	_style_text(_hint)
	_bar.item_rect_changed.connect(queue_redraw)
	# Wait for the radio to bind. Its script owns content, timing and input.
	_style_captions.call_deferred()
	var pad: Node = get_node_or_null("../../../../HudLayer/TouchControls")
	if pad != null and pad.has_signal(&"safe_frame_changed"):
		pad.connect(&"safe_frame_changed", _on_frame_changed, CONNECT_DEFERRED)
	CombatEvents.weapon_fired.connect(_close_movement_lesson.unbind(2))
	CombatEvents.melee_swung.connect(_close_movement_lesson.unbind(1))
	var director: Node = get_tree().get_first_node_in_group(&"effects_director")
	if director != null:
		director.quality_changed.connect(_quality)
		_quality(director.quality_level, director.budget_scale)


## Keep strokes readable above the bright gauntlet and glass without a panel.
func _style_text(label: Label) -> void:
	label.add_theme_color_override("font_outline_color", Color(Ink.SHADE, 0.98))
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_shadow_color", Color(Ink.INK, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 2)


func _style_captions() -> void:
	if not is_inside_tree():
		return
	var orders := get_parent().get_parent()
	var radio: Label = orders.get(&"transmission") as Label if &"transmission" in orders else null
	if radio != null:
		radio.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		radio.add_theme_font_override("font", Ink.BODY)
		_style_text(radio)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or touch == null or get_tree().paused:
		return
	if _safe != touch.safe_insets() or _gap != Grip.lesson_gap(touch):
		_fit_current()
	# A floating stick may originate inside the strip. Keep the live thumb
	# and its full travel visible until this particular contact ends.
	var clear: bool = touch._stick_index < 0 or not _bar.get_rect().grow(
			touch.stick_radius + 34.0
	).has_point(touch._stick_origin)
	var pilot: FpsPlayer = touch.player
	if pilot != null and outcome == &"":
		if _hud == null:
			_hud = touch.get_node_or_null(^"../Hud")
		if _opening_move and _opening_dismissed:
			clear = false
		# A live use prompt, damage direction or reload already tells the
		# player what is happening. Keep the named lever lesson when it is
		# the only place the current control is explained.
		if _hud != null and (not _hud._arcs.is_empty() or (_hud.prompt_label.visible and action != &"interact")):
			clear = false
		if pilot.weapons.reloading or pilot.intent.fire or (pilot.intent.aim and pilot.can_use_scope()):
			clear = false
	if clear and touch.overlaps_relay_cancel(_bar.get_global_rect().grow(24.0)):
		clear = false
	if clear != _bar.visible:
		_bar.visible = clear
		queue_redraw()
	var finish: float = PULSE_SECONDS if action != &"" else 0.6
	if _age >= finish:
		return
	var was: float = _age
	_age += minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	if outcome != &"" and was < CHECK_STRIKE and _age >= CHECK_STRIKE:
		# Resolve a hit and its possible armour recovery into one quiet echo.
		var audio: Node = get_tree().get_first_node_in_group(&"audio_director")
		if audio != null:
			audio.play_cue(&"ui_confirm", Vector3.ZERO, -8.0, 1.2)
	if not _low or int(was * 24.0) != int(_age * 24.0) or _age >= finish:
		queue_redraw()


func _close_movement_lesson() -> void:
	if _opening_move and is_visible_in_tree():
		_opening_dismissed = true


func _quality(tier: StringName, _budget: float) -> void:
	_low = tier == &"low"
	queue_redraw()


func point_to(next: StringName, result: StringName = &"") -> void:
	# Orders confirms movement itself. Only the opening lesson can also be
	# retired by combat. A valve return or lever approach shares its glyph.
	_opening_move = next == &"move" and get_parent().get_parent().get(&"index") == 0
	# A language or safe-area refresh must not replay an acknowledgement.
	if action != next or outcome != result or (result == &"" and not visible):
		_age = 0.0
	action = next
	outcome = result
	queue_redraw()


# ECHO has its own font and width. Give it the full localized instruction
# before this strip inserts a line break for its narrower readout.
func instruction_text() -> String:
	return _copy


## Leave the magazine and the interaction button free. Let the panel
## grow towards the playfield when an English instruction wraps to two lines.
func fit_hint() -> void:
	_copy = _hint.text
	_fit_current()


func _on_frame_changed() -> void:
	if is_instance_valid(touch) and is_visible_in_tree():
		_fit_current()


func _fit_current() -> void:
	_safe = touch.safe_insets()
	var margins: float = _bar.get_theme_stylebox("panel").get_minimum_size().x
	var room: float = maxf(240.0, size.x - _safe.x - _safe.z - 2.0 * READOUT_GUTTER)
	var width: float = _fit_text(room - margins - 6.0) + margins + 6.0
	var shift: float = (_safe.x - _safe.z) * 0.5
	_bar.offset_left = roundf(shift - width * 0.5)
	_bar.offset_right = _bar.offset_left + width
	_gap = Grip.lesson_gap(touch)
	_bar.offset_bottom = -_gap - _safe.w
	_bar.offset_top = _bar.offset_bottom - 39.0
	_hint.self_modulate = Color("baffdf") if outcome != &"" else Ink.LIGHT
	queue_redraw()


## A third line would enter the Use button's lane. Measure with the real
## Heading face and restore its authored size as soon as the message fits.
func _fit_text(room: float) -> float:
	var font: Font = _hint.get_theme_font("font")
	var px: int = roundi(LABEL_SIZE * touch.interface_scale())
	var line: Vector2 = font.get_string_size(_copy, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	var copy: String = _copy
	# Split two short gestures at the separator, never inside a phrase.
	# Rebuild from the original localized text on each safe-area change.
	if line.x > room and _copy.count(" · ") == 1:
		var parts: PackedStringArray = _copy.split(" · ")
		var widest: float = 0.0
		for phrase: String in parts:
			widest = maxf(widest, font.get_string_size(phrase, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x)
		if ceilf(widest) + 2.0 <= room:
			copy = "\n".join(parts)
			line.x = ceilf(widest) + 2.0
	if _hint.text != copy:
		_hint.text = copy
	while px > 20 and line.x > room:
		var wrap: Vector2 = font.get_multiline_string_size(
				_hint.text, HORIZONTAL_ALIGNMENT_LEFT, room, px
		)
		if wrap.y <= line.y * 2.0 and line.x > room * 1.08:
			break
		px -= 1
		line = font.get_string_size(_hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px)
	# A single line already measured to fit must not wrap during an
	# intermediate resize. Hidden lessons may not get a container sort.
	var wrap_mode := TextServer.AUTOWRAP_WORD_SMART if line.x > room else TextServer.AUTOWRAP_OFF
	if _hint.autowrap_mode != wrap_mode:
		_hint.autowrap_mode = wrap_mode
	if px != _hint.get_theme_font_size("font_size"):
		_hint.add_theme_font_size_override("font_size", px)
	return minf(ceilf(line.x), room)


## Use the live control's geometry and availability. A held contact has its
## own rim response. In particular, never point back to a vacated stick base.
func pulse_target() -> Rect2:
	if action == &"" or _age >= PULSE_SECONDS or not _bar.is_visible_in_tree():
		return Rect2()
	if touch == null or not touch.is_visible_in_tree():
		return Rect2()
	if action == &"move":
		return _resting_stick()
	if action in [&"fire", &"melee"] and touch.player.is_dodging():
		return Rect2()
	var button: Button = touch.button(action)
	if (button == null or not button.is_visible_in_tree()
			or button.visual_state() != &"normal"
			or button._field_status in [&"loading", &"idle", &"execute"]):
		return Rect2()
	return button.get_global_rect()


func _resting_stick() -> Rect2:
	if touch._stick_index >= 0:
		return Rect2()
	var center: Vector2 = touch._resting_stick_center()
	var radius: float = touch.stick_radius * 0.62
	return Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)


func _draw() -> void:
	var rect := pulse_target()
	if not rect.has_area():
		return
	# Two short arcs point to the actual touch target, leaving its glyph open.
	var t := _age / PULSE_SECONDS
	var radius := rect.size.x * 0.5 + lerpf(8.0, -2.0, smoothstep(0.0, 0.36, t))
	var tint := Color(Ink.ICE if _opening_move else Ink.AMBER, 1.0 - smoothstep(0.26, 1.0, t))
	var lines := Ink.Batch.new()
	for a: float in [0.0, PI]:
		lines.arc(rect.get_center(), radius, a - 0.64, a + 0.64, tint, 3.0)
	lines.submit(self)
