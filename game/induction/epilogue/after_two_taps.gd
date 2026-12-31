extends "res://ui/ui_menu.gd"
## Local, opt-in projection. The report stays mounted and owns the paused game.
## The poster and its button are for opening this scene directly in Studio.

signal closed(unavailable: bool)

const AdaptiveFrame = preload("res://game/hud/adaptive_frame.gd")
const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const UiKit = preload("res://ui/ui_kit.gd")
const MOVIE := "res://assets/client/greyline/cinema/after_two_taps.ogv"
const Cinema = preload("res://game/greyline/transit/cinema.gd")
# Original A track, in milliseconds. Keep the two replies separate.
const CUES: Array[Vector2i] = [
	Vector2i(0, 3433),
	Vector2i(3800, 6333),
	Vector2i(6380, 8200),
	Vector2i(8990, 10790),
	Vector2i(10900, 12200),
	Vector2i(12790, 15580),
	Vector2i(15750, 17580),
	Vector2i(18290, 19760),
	Vector2i(19890, 21920),
	Vector2i(22300, 25180),
	Vector2i(26480, 28300),
]
const LINES: Array[String] = [
	"We got a freight train running.\nForty-seven of us aboard.",
	"Still alive?\nIf you can't talk, tap twice.",
	"[Two taps]",
	"I'll hold the south bank.",
	"Don't wait for me.",
	"Seven, we're out of the tunnel.",
	"All forty-seven safe.",
	"Forty-eight!",
	"You forgot to count Seven.",
	"Over here! By the window.\nI moved my bag.",
	"[Two taps]",
]

var _embedded := false
var _running := false
var _ready_to_show := false
var _last_time := 0.0
var _last_progress_ms: int = 0
var _cue: int = -1
var _margins := Vector4.ZERO
var _score: AudioStreamPlayer
var _held: AudioStream

@onready var _video: VideoStreamPlayer = $Film/Frame/Video
@onready var _caption: Label = $Film/Caption
@onready var _hint: Label = $Film/Hint
@onready var _play: Button = $Poster/Play


func _ready() -> void:
	Cinema.register_bundled_variants()
	theme = UiKit.theme()
	PressSkin.fit(_play, true, true, 9.0)
	default_focus = _play
	close_on_cancel = false
	super._ready()
	_play.pressed.connect(_start)
	_video.finished.connect(_finish)
	visibility_changed.connect(_check_visibility)
	resized.connect(_layout)
	i18n.language_changed.connect(_refresh)
	_refresh()
	_layout()
	set_process(false)


func _process(_delta: float) -> void:
	var time: float = _video.stream_position
	var now: int = Time.get_ticks_msec()
	if time > _last_time:
		_last_time = time
		_last_progress_ms = now
	elif not _video.is_playing() or now - _last_progress_ms > 5000:
		_finish(true)
		return
	if not _ready_to_show:
		var picture: Texture2D = _video.get_video_texture()
		if time <= 0.0 or picture == null or picture.get_width() <= 1:
			return
		_ready_to_show = true
		$Film.modulate.a = 1.0
		if _embedded:
			RenderingServer.frame_post_draw.connect(_first_visible, CONNECT_ONE_SHOT)
	if time >= 2.5 and _hint.visible:
		_hint.hide()
	var ms: int = floori(time * 1000.0)
	var cue: int = -1
	for index: int in CUES.size():
		if ms < CUES[index].x:
			break
		if ms < CUES[index].y:
			cue = index
			break
	if cue != _cue:
		_cue = cue
		_refresh()


func _exit_tree() -> void:
	if _running:
		_observe("close")
	i18n.language_changed.disconnect(_refresh)
	_release()


func _refresh() -> void:
	(
			_play.text
	) = (
			i18n.text("after.unavailable", "Film unavailable") if _play.disabled
			else i18n.text("after.watch", "Watch After Two Taps")
	)
	_hint.text = i18n.text("after.return", "Tap, click or press Esc to return")
	_caption.text = i18n.text("after.line.%02d" % (_cue + 1), LINES[_cue]) if _cue >= 0 else ""


func fit_safe_area(insets: Vector4) -> void:
	_margins = insets
	_layout()


func _layout() -> void:
	# Align subtitles with the picture, including on portrait and 4:3 screens.
	var frame := AdaptiveFrame.picture(size, _margins, $Film/Frame.ratio)
	_caption.offset_left = frame.position.x + 48.0
	_caption.offset_right = frame.end.x - size.x - 48.0
	_caption.offset_bottom = frame.end.y - size.y - 35.0
	_hint.offset_left = frame.position.x + 42.0
	_hint.offset_top = frame.position.y + 28.0
	_hint.offset_right = frame.end.x - size.x - 42.0


func open_from_report(score: AudioStreamPlayer, insets: Vector4) -> void:
	_embedded = true
	_score = score
	fit_safe_area(insets)
	_start()


func _start() -> void:
	if _running or not is_visible_in_tree() or not is_top():
		return
	_running = true
	_observe("start")
	var clip := Cinema.variant("after_two_taps", _quality_tier())
	var movie_path := Cinema.path(clip)
	var path: String = load("res://game/greyline/quality/field_delivery.gd").resolve(get_tree(), movie_path)
	var stream := Cinema.stream(clip, path)
	if stream == null and clip != "after_two_taps":
		path = load("res://game/greyline/quality/field_delivery.gd").resolve(get_tree(), MOVIE)
		stream = Cinema.stream("after_two_taps", path)
	if stream == null:
		_finish(true)
		return
	# Keep the report (or the standalone poster) on screen until a real frame.
	_play.visible = false
	$Poster.visible = not _embedded
	$Film.modulate.a = 0.0
	$Film.show()
	_hint.show()
	_ready_to_show = false
	_last_time = 0.0
	_last_progress_ms = Time.get_ticks_msec()
	_video.stream = stream
	if is_instance_valid(_score) and _score.playing and not _score.stream_paused:
		_held = _score.stream
		_score.stream_paused = true
	_video.play()
	set_process(true)


func _quality_tier() -> StringName:
	var selected := &"auto"
	var scene := get_tree().current_scene
	if scene != null:
		var settings: Node = scene.get_node_or_null(^"GameRoot/GameSettings")
		if settings == null:
			settings = scene.get_node_or_null(^"GameSettings")
		if settings != null:
			var raw: Variant = settings.get(&"quality")
			if raw is String or raw is StringName:
				selected = StringName(raw)
		if selected == &"auto":
			var graphics: Node = scene.get_node_or_null(^"GameRoot/GraphicsQuality")
			if graphics == null:
				graphics = scene.get_node_or_null(^"GraphicsQuality")
			if graphics != null:
				var current: Variant = graphics.get(&"tier")
				if current is String or current is StringName:
					selected = StringName(current)
	if selected == &"medium":
		selected = &"low"
	if selected not in [&"high", &"low"]:
		selected = &"low"
	return selected


func _input(event: InputEvent) -> void:
	super._input(event)
	if not _running or not is_top() or not is_visible_in_tree():
		return
	var entry: Node = get_tree().current_scene
	if (
			entry != null
			and entry.has_method(&"gameplay_input_blocked")
			and entry.call(&"gameplay_input_blocked")
	):
		return
	# Consume the release that started the film and any emulated mouse twin.
	get_viewport().set_input_as_handled()
	if event.device == InputEvent.DEVICE_ID_EMULATION or event.is_echo() or _last_time < 0.25:
		return
	var back: bool = event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"ui_accept")
	if event is InputEventMouseButton:
		back = event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.canceled
	elif event is InputEventScreenTouch:
		back = event.pressed and not event.canceled
	if back:
		_finish(false, "skip")


func _check_visibility() -> void:
	if _running and not is_visible_in_tree():
		_finish(false, "close")


func _first_visible() -> void:
	if _running and _ready_to_show and is_visible_in_tree():
		_observe("first")


func _observe(phase: String) -> void:
	if _embedded:
		var observer := get_tree().get_first_node_in_group(&"campaign_review")
		if observer != null:
			observer.film("replay", phase)


func _finish(unavailable: bool = false, phase: String = "finish") -> void:
	if not _running:
		return
	_observe("fail" if unavailable else phase)
	_release()
	if _embedded:
		hide()
		closed.emit(unavailable)
	else:
		_play.show()
		_play.disabled = unavailable
		_refresh()
		if not unavailable and is_visible_in_tree() and is_top():
			_play.grab_focus()


func _release() -> void:
	if not _running:
		return
	_running = false
	set_process(false)
	$Film.hide()
	_video.stop()
	_video.stream = null
	_caption.text = ""
	_cue = -1
	if _held != null and is_instance_valid(_score) and _score.stream == _held:
		_score.stream_paused = false
	_held = null
	_score = null
