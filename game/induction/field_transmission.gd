extends Label
## One field channel, shared by speech and the two taps on the rear rail.
## Speech, text and holds share a clock independent of the weapon time scale.
signal radio_opened

const Story = preload("res://game/induction/last_train_story.gd")
const Captions = preload("res://game/seven/lesson/echo_panel.gd")
# The action strip occupies the last 39 UI units of the ECHO lane.
# Firing hides that strip, but must never move speech already on screen.
const ACTION_ROW := 39.0
const FIELD_CALLS := {
	"field.winch": preload("res://audio/rail_english/field.winch.wav"),
	"field.signal_lost": preload("res://audio/rail_english/field.signal_lost.wav"),
	"field.switch_west": preload("res://audio/rail_english/field.switch_west.wav"),
	"field.cart_down": preload("res://audio/rail_english/field.cart_down.wav"),
	"field.freight": preload("res://audio/rail_english/field.freight.wav"),
	"field.grate": preload("res://audio/rail_english/field.grate.wav"),
	"field.drop_span": preload("res://audio/rail_english/field.drop_span.wav"),
	"field.aboard": preload("res://audio/rail_english/field.aboard.wav"),
	"field.safe": preload("res://audio/rail_english/field.safe.wav"),
	"field.reached": preload("res://audio/rail_english/field.reached.wav"),
}
const CALLS := {
	"field.winch": "Pull the winch lever at the end of the passage.",
	"field.signal_lost": "Signal's fading! Back to the relay, Seven.",
	"field.switch_west": "East switch is set. I'll cover you on the west side.",
	"field.cart_down": "Clear the cart! She'll patch herself up.",
	"field.freight": "Lift's down, Jack. Get inside.",
	"field.grate": "The lever by the grate opens the way back.",
	"field.drop_span": "East lever's clear. Drop the bridge!",
	"field.aboard": "I'm aboard.",
	"field.safe": "Seven. Left side’s clear.",
	"field.taps": "[Two taps]",
	"field.reached": "He’s on!",
}
const ROLES: Dictionary[String, StringName] = {
	"field.winch": &"driver",
	"field.signal_lost": &"driver",
	"field.switch_west": &"dean",
	"field.cart_down": &"ray",
	"field.freight": &"ray",
	"field.grate": &"driver",
	"field.drop_span": &"dean",
	"field.aboard": &"seven",
	"field.safe": &"dean",
	"field.taps": &"seven",
	"field.reached": &"child",
}
# Short, situational requests yield to authored conversation. They are
# heard once, only while the relevant action is still possible.
const REQUESTS: Dictionary[StringName, String] = {
	&"d54_m1_lever": "field.winch",
	&"d54_m1_return": "field.signal_lost",
	&"m3_repair": "field.cart_down",
	&"d54_m4_lift": "field.freight",
	&"d54_m4_lever": "field.grate",
	&"m5_lever": "field.drop_span",
}

@onready var _click: AudioStreamPlayer = $"../../Squelch"
@onready var _name: Label = $Speaker
var _objective: ObjectiveState
var _mission: Node
var _request := ""
var _delay := 0.0
var _on_air := false
var _touch: Control
var _prompt: Control
var _view: Vector2
var _insets: Vector4
var _mobile: bool
var _prompt_box: Rect2

# Keep lines in their first heard order, once per chapter. A call still
# waiting in the queue, or skipped before it appears, cannot spoil the log.
var _received: Dictionary[String, Story.Beat] = {}
var _record_pending := false
var _lines: Array = []
var _remaining := 0.0
var _custom := ""
var _speaker: AudioStreamPlayer
var _pending_clip: AudioStream
var _voice_at := 0.10
var _duration := 0.0


func _ready() -> void:
	hide()
	GameText.language_changed.connect(_language_changed)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	add_theme_constant_override("line_spacing", -4)
	Captions.style_speaker(_name, Color("ffcf7c"))


func bind(game: Node) -> void:
	_touch = game.touch
	if not _touch.is_connected(&"safe_frame_changed", _invalidate_frame):
		_touch.connect(&"safe_frame_changed", _invalidate_frame, CONNECT_DEFERRED)
	_prompt = game.hud.prompt_label
	_objective = game.objective
	_mission = get_node(^"../../../Mission")


func _invalidate_frame() -> void:
	_view = Vector2.ZERO


func _fit() -> void:
	var view := get_viewport_rect().size
	var safe: Vector4 = _touch.safe_insets()
	var mobile := _touch.is_visible_in_tree()
	var prompt := _prompt.get_global_rect() if _prompt.is_visible_in_tree() else Rect2()
	if _view == view and _insets == safe and _mobile == mobile and _prompt_box == prompt:
		return
	_view = view
	_insets = safe
	_mobile = mobile
	_prompt_box = prompt
	var area := Captions.caption_area(view, _touch, safe, Rect2(), prompt,
			Captions.CAPTION_HEIGHT + Captions.EXTRA_SUBTITLE_ROW)
	var px := Captions.subtitle_size(text, area.size.x - 12.0)
	var desired := roundi(px * minf(1.22, _touch.interface_scale()))
	var face := get_theme_font("font")
	while desired > px and face.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, area.size.x - 12.0, desired).y > 2.1 * face.get_height(desired):
		desired -= 1
	px = desired
	add_theme_font_size_override("font_size", px)
	# Label's first cached minimum may still describe a one-glyph-wide
	# column. Shape at the real width before measuring its wrapped lines.
	size.x = area.size.x
	var lines := get_line_count()
	var height := get_line_height() * lines + get_theme_constant("line_spacing") * (lines - 1)
	size.y = height + _name.get_combined_minimum_size().y
	position = Vector2(area.position.x, area.end.y - ACTION_ROW - size.y).round()


func remember(part: Story.Beat) -> void:
	_received[part.id] = part


func _field_caption(key: String) -> Story.Caption:
	return Story.Caption.new(Story.short_name(ROLES[key]), GameText.text(key, CALLS[key]))


func received_captions() -> Array[Story.Caption]:
	# Translate at read time, including a language change in the pause menu.
	var result: Array[Story.Caption] = []
	for key: String in _received:
		var part := _received[key]
		result.append(Story.caption(part) if part != null else _field_caption(key))
	return result


func received_lines() -> PackedStringArray:
	var result := PackedStringArray()
	for entry: Story.Caption in received_captions():
		result.append(entry.joined())
	return result


func clear_call() -> void:
	_record_pending = false
	_on_air = false
	_click.stop()
	_click.stream_paused = false
	_lines.clear()
	_custom = ""
	_remaining = 0.0
	_pending_clip = null
	if is_instance_valid(_speaker):
		_speaker.stop()
		_speaker.stream_paused = false
	_speaker = null
	hide()


func transmit(lines: Array, speaker: AudioStreamPlayer, append: bool = false) -> void:
	if append and not _lines.is_empty():
		_lines.append_array(lines)
		return
	clear_call()
	_speaker = speaker
	_lines = lines.duplicate()
	_next()


func message(key: String, seconds: float, contact: AudioStreamPlayer = null) -> void:
	clear_call()
	_custom = key
	_record_pending = true
	if contact != null:
		# The first 2.5 seconds of the prologue take are Ellie's wait.
		_speaker = contact
		_speaker.play(2.5)
	elif FIELD_CALLS.has(key):
		_speaker = $"../../Dialogue"
		_pending_clip = FIELD_CALLS[key]
		_voice_at = 0.28
		seconds = maxf(seconds, _voice_at + _pending_clip.get_length() + 0.25)
	_duration = seconds
	_remaining = seconds
	_refresh_text()


func current_key() -> String:
	if _lines.is_empty():
		return _custom
	return _lines.front().id


func _next() -> void:
	if _lines.is_empty():
		clear_call()
		return
	var part: Story.Beat = _lines.front()
	_duration = part.duration
	_remaining = _duration
	_record_pending = true
	_pending_clip = part.stream
	# Give the key time to settle. Seven needs a beat to answer the headcount.
	_voice_at = 0.29
	if part.id in ["alone", "terminus"]:
		_voice_at = 0.49
	_refresh_text()


func _language_changed() -> void:
	if _remaining > 0.0 and (not _custom.is_empty() or not _lines.is_empty()):
		_refresh_text()
		_fit()


func _refresh_text() -> void:
	_view = Vector2.ZERO
	var entry := Story.caption(_lines.front()) if _custom.is_empty() else _field_caption(_custom)
	_name.text = entry.speaker
	text = entry.body


func _request_for_goal() -> String:
	if _objective == null or _objective.level != _mission.get_parent():
		return ""
	var id := _objective.step_id
	if not REQUESTS.has(id):
		return ""
	if id == &"m3_repair" and _objective.target == _mission.cart:
		return ""
	if id == &"m5_lever" and (_objective.target != _mission.lever or not _mission.lever.enabled):
		return ""
	if id == &"d54_m4_lever" and _mission.lever.used:
		return ""
	return REQUESTS[id]


func _check_request(dt: float) -> void:
	var next := _request_for_goal()
	if _request != next:
		if not _request.is_empty() and _custom == _request:
			clear_call()
		_request = next
		_delay = 0.4
	if _request.is_empty() or _received.has(_request) or _remaining > 0.0:
		return
	_delay -= dt
	if _delay <= 0.0:
		message(_request, 2.8)


func tick(delta: float, allowed: bool, _safe_top: float) -> void:
	var dt := minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	if allowed:
		_check_request(dt)
	if _click.stream_paused == allowed:
		_click.stream_paused = not allowed
	if _remaining <= 0.0:
		hide()
		return
	if is_instance_valid(_speaker) and _speaker.stream_paused == allowed:
		_speaker.stream_paused = not allowed
	# Orders cancels ECHO on this same tick when current_key is occupied.
	# Do not defer a new line or its voice by looking at last frame's HUD.
	visible = allowed
	if not visible:
		return
	var age := _duration - _remaining
	modulate.a = smoothstep(0.0, 0.13, age) * smoothstep(0.0, 0.15, _remaining)
	if _record_pending and age >= 0.10:
		_record_pending = false
		if not _on_air and _custom != "field.taps":
			_on_air = true
			_click.play()
			radio_opened.emit()
		if _custom.is_empty():
			remember(_lines.front())
		else:
			_received[_custom] = null
	if _pending_clip != null and age >= _voice_at:
		_speaker.stream = _pending_clip
		_pending_clip = null
		_speaker.play()
	_fit()
	_remaining -= dt
	if _remaining <= 0.0:
		if not _lines.is_empty():
			_lines.pop_front()
		_next()
