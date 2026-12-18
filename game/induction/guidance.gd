extends Control
## Orders owns the lesson. This overlay only reflects its current prompt and the
## real touch controls, sharing the Bar rectangle with the route marker.

const Relay = preload("res://game/seven/lesson/relay.gd")
const READOUT_GUTTER: float = 348.0
const CHECK_STRIKE: float = 0.12

var touch: Control
var action: StringName
var outcome: StringName
var _age: float = 0.0
var _safe: Vector4
var _copy: String
var _low: bool
@onready var _bar: PanelContainer = $Bar
@onready var _hint: Label = $Bar/Hint
@onready var _label_size: int = _hint.get_theme_font_size("font_size")


func _ready() -> void:
	_bar.item_rect_changed.connect(queue_redraw)
	var director: Node = get_tree().get_first_node_in_group(&"effects_director")
	if director != null:
		director.quality_changed.connect(_quality)
		_quality(director.quality_level, director.budget_scale)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or touch == null or get_tree().paused:
		return
	if _safe != touch.safe_insets():
		_fit_current()
	# A floating stick may originate inside the strip. Keep the live thumb
	# and its full travel visible until this particular contact ends.
	var clear: bool = touch._stick_index < 0 or not _bar.get_rect().grow(
			touch.stick_radius + 34.0
	).has_point(touch._stick_origin)
	if clear != _bar.visible:
		_bar.visible = clear
		queue_redraw()
	var finish: float = Relay.PULSE_SECONDS if action != &"" else 0.6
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


func _quality(tier: StringName, _budget: float) -> void:
	_low = tier == &"low"
	queue_redraw()


func point_to(next: StringName, result: StringName = &"") -> void:
	# A language or safe-area refresh must not replay an acknowledgement.
	if action != next or outcome != result or (result == &"" and not visible):
		_age = 0.0
	action = next
	outcome = result
	queue_redraw()


## Leave both corner readouts and the interaction button free. Let the panel
## grow towards the playfield when an English instruction wraps to two lines.
func fit_hint() -> void:
	_copy = _hint.text
	_fit_current()


func _fit_current() -> void:
	_safe = touch.safe_insets()
	var margins: float = _bar.get_theme_stylebox("panel").get_minimum_size().x
	var room: float = maxf(240.0, size.x - _safe.x - _safe.z - 2.0 * READOUT_GUTTER)
	var width: float = _fit_text(room - margins - 6.0) + margins + 6.0
	var shift: float = (_safe.x - _safe.z) * 0.5
	_bar.offset_left = roundf(shift - width * 0.5)
	_bar.offset_right = _bar.offset_left + width
	_bar.offset_bottom = -20.0 - _safe.w
	_bar.offset_top = _bar.offset_bottom - 56.0
	_hint.self_modulate = Color("baffdf") if outcome != &"" else Color("fff3d8")
	queue_redraw()


## A third line would enter the Use button's lane. Measure with the real
## Heading face and restore its authored size as soon as the message fits.
func _fit_text(room: float) -> float:
	var font: Font = _hint.get_theme_font("font")
	var px: int = _label_size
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
	if px != _hint.get_theme_font_size("font_size"):
		_hint.add_theme_font_size_override("font_size", px)
	return minf(ceilf(line.x), room)


## Use the live control's geometry and availability. A held contact has its
## own rim response. In particular, never point back to a vacated stick base.
func pulse_target() -> Rect2:
	if action == &"" or _age >= Relay.PULSE_SECONDS or not is_visible_in_tree():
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
	if _bar.visible:
		Relay.plate(self, _bar.get_rect(), action, outcome != &"", _age, _low)
	var rect: Rect2 = pulse_target()
	if rect.has_area():
		Relay.pulse(self, rect.get_center(), rect.size.x * 0.5, _age, _low)
