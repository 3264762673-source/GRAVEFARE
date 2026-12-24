extends Label
## Protagonist voice subtitle beside the badge (design.md HUD v2). Finds a node in the
## `voice_player` group with a `line_started(protagonist, line_id, text)` signal (AUD-03);
## does nothing when no voice node exists. Holds about 2 s then fades.

@export var hold_time: float = 2.0
@export var fade_time: float = 0.35

var _voice: Node
var _speaker: StringName
var _line: StringName
var _left: float = 0.0


func _ready() -> void:
	visible = false
	modulate = Color(1, 1, 1, 0)
	set_process(true)
	find_voice()
	GameText.language_changed.connect(_refresh_language)


## Try to bind the voice node. Returns true when a line_started signal is available.
func find_voice() -> bool:
	var candidate := get_tree().get_first_node_in_group(&"voice_player") if is_inside_tree() else null
	if candidate == null or not candidate.has_signal(&"line_started"):
		return _voice != null
	if candidate == _voice:
		return true
	if _voice != null and _voice.has_signal(&"line_started") and _voice.is_connected(&"line_started", _on_line_started):
		_voice.disconnect(&"line_started", _on_line_started)
	_voice = candidate
	candidate.connect(&"line_started", _on_line_started)
	return true


func has_voice() -> bool:
	return _voice != null


func current_text() -> String:
	return text if visible and modulate.a > 0.01 else ""


func show_line(new_text: String) -> void:
	if new_text.strip_edges().is_empty():
		return
	_line = &""
	text = new_text
	visible = true
	modulate = Color(1, 1, 1, 1)
	_left = hold_time


func _on_line_started(_protagonist: StringName, _line_id: StringName, line_text: String) -> void:
	show_line(line_text)
	_speaker = _protagonist
	_line = _line_id


func _refresh_language() -> void:
	if visible and _line != &"" and is_instance_valid(_voice) and _voice.has_method(&"text_for"):
		text = _voice.text_for(_speaker, _line)


func _process(delta: float) -> void:
	if _voice == null and Engine.get_process_frames() % 60 == 0:
		find_voice()
	if _left <= 0.0:
		if visible and modulate.a > 0.0:
			modulate.a = maxf(0.0, modulate.a - delta / fade_time)
			if modulate.a <= 0.001:
				visible = false
		return
	_left = maxf(0.0, _left - delta)
	if _left < fade_time:
		modulate.a = maxf(0.0, _left / fade_time)
		if _left <= 0.0:
			visible = false
