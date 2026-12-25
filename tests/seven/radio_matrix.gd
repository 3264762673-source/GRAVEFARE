extends "res://tests/induction/field_phone.gd"
## Use an isolated profile. Drive the real radio in one level, including
## situational lines from both routes. No checkpoint or mission mutation.

const SPEAKERS := {
	"driver": ["winch", "signal_lost", "grate"],
	"dean": ["switch_west", "drop_span", "safe"],
	"ray": ["cart_down", "freight"],
	"seven": ["aboard", "taps"],
	"child": ["reached"],
}

var _lang: Script
var _channel: Label
var _voice: AudioStreamPlayer
var _catalog: Dictionary
var _code: String


func _run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	await _enter_phone()
	film.set_process(false)
	_channel = film.transmission
	_voice = film.get_node("Dialogue")
	_catalog = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json")).messages
	_lang = load("res://localization/game_text.gd")
	var languages: Array = _lang.OPTIONS.keys().slice(1)
	u.check(languages.size() == 16, "all game locales")
	_check_switch(languages)
	film._guide.hide()
	var beats: Dictionary = film._story.sequences.duplicate()
	beats.merge(load("res://game/greyline/through/mail_run.gd").new().sequences)
	for viewport: Vector2i in [Vector2i(640, 360), Vector2i(780, 360), Vector2i(800, 360), Vector2i(844, 390)]:
		root.size = viewport
		await u.frames(6)
		for code: String in languages:
			_select(code)
			_check_intro(beats[0][6])
			for order: int in beats:
				if order in [0, 53]:
					continue
				for part: RefCounted in beats[order]:
					_channel.transmit([part], _voice)
					_check_caption("train.line." + part.id, part.role)
			for role: String in SPEAKERS:
				for short_id: String in SPEAKERS[role]:
					var key := "field." + short_id
					_channel.message(key, 3.1)
					_check_caption(key, role)
			_channel.clear_call()
			await process_frame
	_check_journal(languages)
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("RADIO_MATRIX_RESULT")


func _select(code: String) -> void:
	_lang.select(code)
	_code = code
	u.check(_lang.language() == code, "selected " + code)


func _copy(key: String) -> String:
	return _catalog[key].translations[_code]


func _name_for(role: String) -> String:
	return _copy("train." + role).get_slice(" / ", 0).get_slice(" · ", 0)


func _check_switch(languages: Array) -> void:
	var lesson: Control = film.get_node("HudLayer/Calibration")
	var echo: AudioStreamPlayer = lesson.get_node("Voice")
	var live := echo.get_stream_playback()
	u.check(live != null and lesson.cue == &"move", "opening cue playing")
	for code: String in languages:
		_select(code)
		lesson.tick(0.0, true, true)
		u.check(lesson.get_node("Panel/Plate/Copy/Subtitle").text == _copy("echo.move")
				and echo.get_stream_playback() == live, "ECHO changes language in place " + code)
	film._end_calibration()
	_channel.message("field.aboard", 3.0)
	for tick in 8:
		_channel.tick(0.05, true, 0.0)
	live = _voice.get_stream_playback()
	u.check(live != null, "field take playing")
	for code: String in languages:
		_select(code)
		var name := _name_for("seven")
		var body := _copy("field.aboard")
		u.check(name != "7" and _channel.get_node("Speaker").text == name and _channel.text == body
				and not body.begins_with("7 ") and _voice.get_stream_playback() == live,
				"live spoken name and take " + code)
		u.check(_channel.received_lines().has(name + "    " + body), "journal relocalized " + code)
	# Simulate the host boundary separately from an explicit picker choice.
	_lang.select("")
	for raw: String in ["ro-RO", "tr_TR", "th-TH", "NL-nl", "zh-TW", "id", "fil", "ja"]:
		i18n._receive_language(raw)
		_code = {"ro-RO": "ro", "tr_TR": "tr", "th-TH": "th", "NL-nl": "nl",
				"zh-TW": "en", "fil": "en"}.get(raw, raw)
		u.check(_lang.preference.is_empty() and _lang.language() == _code
				and _channel.get_node("Speaker").text == _name_for("seven")
				and _channel.text == _copy("field.aboard") and _voice.get_stream_playback() == live,
				"host switch preserves the active call " + raw)
	_channel.clear_call()


func _check_intro(part: RefCounted) -> void:
	var line: Label = film._caption.get_node("Line")
	var credit: Label = film._caption.get_node("Index")
	var cut: float = film._visor.IDENTIFY
	film._call_caption(part, cut - 0.01, false)
	var first := line.text
	u.check(credit.text == _copy("visor.unknown"), "unidentified signal " + _code)
	film._call_caption(part, cut, false)
	var full := _copy("train.line.call")
	u.check(credit.text == _copy("train.driver") and not first.is_empty() and not line.text.is_empty()
			and full.begins_with(first) and line.text == full.substr(first.length()).strip_edges(),
			"driver identifies on the second sentence " + _code)


func _check_caption(key: String, role: String) -> void:
	for tick in 4:
		_channel.tick(0.05, true, 0.0)
	var speaker: Label = _channel.get_node("Speaker")
	var name := _name_for(role)
	var body := _copy(key)
	var tag := _code + " " + key
	u.check(not name.is_empty() and speaker.text == name and not body.is_empty() and _channel.text == body,
			"speaker and body " + tag)
	if key.begins_with("field."):
		u.check(not body.begins_with(name + " ") and not body.begins_with(name + "　"), "one name " + tag)
	var history: PackedStringArray = _channel.received_lines()
	u.check(history.count(name + "    " + body) == 1, "one named entry " + tag)
	var box := _channel.get_global_rect()
	u.check(root.get_visible_rect().encloses(box) and box.encloses(speaker.get_global_rect())
			and box.position.y > root.get_visible_rect().get_center().y
			and _channel.get_visible_line_count() == _channel.get_line_count(), "subtitle fits " + tag)
	for slot: StringName in pad.SLOTS:
		var button: Button = pad.button(slot)
		if button != null and button.is_visible_in_tree():
			u.check(not box.intersects(button.get_global_rect()), "radio clears " + slot + " " + tag)


func _check_journal(languages: Array) -> void:
	var journal: Control = game.pause_menu._pause.root.get_node("QuestLog")
	journal._open_from_hud()
	journal._toggle_calls()
	var log_text: RichTextLabel = journal.get_node("Sheet/Page/Calls")
	var title: Label = journal.get_node("Sheet/Page/Header/Title")
	u.check(log_text.is_visible_in_tree(), "open radio log from the HUD")
	for code: String in languages:
		_select(code)
		var expected := _name_for("child") + "   " + _copy("field.reached")
		u.check(title.text == _copy("quest.radio") and log_text.get_parsed_text().ends_with(expected),
				"open journal switches without losing the last call " + code)
	paused = false
