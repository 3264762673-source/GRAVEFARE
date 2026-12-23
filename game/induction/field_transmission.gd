extends Label
## One field channel, shared by speech and the two taps on the rear rail.
## Speech, text and holds share a clock independent of the weapon time scale.
signal radio_opened

const Story = preload("res://game/induction/last_train_story.gd")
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
	"field.winch": "NAT SHAW   Pull the winch lever at the end of the passage.",
	"field.signal_lost": "NAT SHAW   Signal's fading! Back to the relay, Seven.",
	"field.switch_west": "DEAN   East switch is set. I'll cover you on the west side.",
	"field.cart_down": "RAY   Clear the cart! She'll patch herself up.",
	"field.freight": "RAY   Lift's down, Jack. Get inside.",
	"field.grate": "NAT SHAW   The lever by the grate opens the way back.",
	"field.drop_span": "DEAN   East lever's clear. Drop the bridge!",
	"field.aboard": "SEVEN   I'm aboard.",
	"field.safe": "DEAN   Seven. Left side’s clear.",
	"field.taps": "SEVEN   [Two taps]",
	"field.reached": "ELLIE   He’s on!",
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
@onready var _minimap: Control = $"../Minimap"
var _objective: ObjectiveState
var _mission: Node
var _request := ""
var _delay := 0.0
var _on_air := false
var _margin := 0.0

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
var _panel: Control
var _width := 0.0


func _ready() -> void:
	hide()
	GameText.language_changed.connect(_language_changed)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	grow_vertical = Control.GROW_DIRECTION_END
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("08141bdd")
	bg.border_color = Color("e4bc77")
	bg.border_width_left = 3
	bg.set_content_margin_all(5.0)
	bg.content_margin_left = 14.0
	bg.content_margin_right = 14.0
	add_theme_stylebox_override("normal", bg)
	add_theme_font_size_override("font_size", 21)
	add_theme_constant_override("outline_size", 3)


func bind(game: Node) -> void:
	_panel = game.get_node("HudLayer/V2Hud/ObjectiveZone")
	_objective = game.objective
	_mission = get_node(^"../../../Mission")


func _space() -> float:
	var w := get_viewport_rect().size.x
	if not _minimap.visible or _minimap.position.y > 160.0 or _minimap.position.x < w * 0.5:
		return w * 0.57
	return minf(w * 0.57, maxf(288.0, (_minimap.position.x - w * 0.5 - 12.0) * 2.0))


func _fit() -> void:
	var view := get_viewport_rect().size
	var font := get_theme_font("font")
	var content := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x
	_margin = _space()
	var width := ceilf(minf(content + 36.0, minf(_margin, 850.0)))
	offset_left = -0.5 * width
	offset_right = 0.5 * width
	_width = view.x


func remember(part: Story.Beat) -> void:
	_received[part.id] = part


func received_lines() -> PackedStringArray:
	# Translate at read time, including a language change in the pause menu.
	var result := PackedStringArray()
	for key: String in _received:
		var part := _received[key]
		if part != null:
			result.append(Story.transcript(part))
		else:
			result.append(GameText.text(key, CALLS[key], {}))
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
	_width = 0.0
	if not _custom.is_empty():
		text = GameText.text(_custom, CALLS[_custom], {})
	else:
		var part: Story.Beat = _lines.front()
		text = Story.transcript(part)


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


func tick(delta: float, allowed: bool, safe_top: float) -> void:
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
	if _width != get_viewport_rect().size.x or not is_equal_approx(_margin, _space()):
		_fit()
	var top := safe_top + 76.0
	if is_instance_valid(_panel) and _panel.visible and _panel.position.y < top + 48.0:
		top = maxf(top, _panel.get_global_rect().end.y + 8.0)
	offset_top = top
	offset_bottom = top + get_combined_minimum_size().y
	_remaining -= dt
	if _remaining <= 0.0:
		if not _lines.is_empty():
			_lines.pop_front()
		_next()
