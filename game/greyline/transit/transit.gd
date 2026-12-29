extends Control
## A child of FieldCover. It owns one silent decoder, never the loading gate.
## Keep the previously drawn texture across a swap to the approved ambient loop.

const AdaptiveFrame = preload("res://game/hud/adaptive_frame.gd")
const CINEMA := "res://assets/client/greyline/cinema/transit"
# Exact approved main / ambient byte counts. Reject truncated files before decoding.
const VERSIONS := {
	2: Vector2i(8605568, 425002),
	3: Vector2i(6080590, 235219),
	4: Vector2i(4552192, 177079),
	5: Vector2i(5238908, 223318),
}
const MAIN_SECONDS := 24.0
const TAIL_SECONDS := 2.0
const MAX_TAILS := 3
var first_drawn := false
var running := false
var _chapter: int
var _observer: Node
var _controls: Control
var _cover: CanvasLayer
var _bar: ProgressBar
var _count: Label
var _cycle: int = 0
var _position := 0.0
var _last_move_ms: int
var _changing := false
var _focused := true
var _window_active := true
var _awake := true
var _mobile := false
var _picture_rect := Rect2()
var _percent: int = -1
var _reading := ""

@onready var _decoder: VideoStreamPlayer = $Decoder
@onready var _picture: TextureRect = %Picture
@onready var _inset: MarginContainer = $Film/Inset
@onready var _load: Label = %Load
@onready var _value: Label = %Count
@onready var _skip: Label = %Skip


func _ready() -> void:
	_decoder.finished.connect(_ended)
	i18n.language_changed.connect(_refresh)
	set_process(false)


func _process(_delta: float) -> void:
	if not is_instance_valid(_controls) or not _cover.visible or _cover.is_queued_for_deletion():
		close("close")
		return
	$Rotate.visible = _controls.is_portrait()
	if not running:
		return
	_layout()
	_show_progress()
	if _changing:
		return
	var now := Time.get_ticks_msec()
	var time := _decoder.stream_position
	if not _decoder.is_playing() or now - _last_move_ms > TAIL_SECONDS * 1000 and time <= _position:
		close("fail")
		return
	if time <= _position:
		return
	_position = time
	_last_move_ms = now
	var texture := _decoder.get_video_texture()
	if texture == null or texture.get_size() != Vector2(854, 480):
		if time > 0.5:
			close("fail")
		return
	if texture != _picture.texture:
		_picture.texture = texture
		$Film.show()
		if not first_drawn:
			RenderingServer.frame_post_draw.connect(_drawn, CONNECT_ONE_SHOT)


func begin(chapter: int, observer: Node, controls: Control) -> void:
	if _chapter != 0 or not VERSIONS.has(chapter):
		return
	_chapter = chapter
	_observer = observer
	_controls = controls
	_cover = get_parent() as CanvasLayer
	_bar = _cover.get_node("%Bar")
	_count = _cover.get_node("%ShaderCount")
	_mobile = _controls._touch_enabled()
	_refresh()
	_layout()
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null:
		focus.release_focus()
	running = true
	_observe("start")
	set_process(true)
	_project()


func _project() -> void:
	if not running:
		return
	_changing = false
	var suffix := ".ogv" if _cycle == 0 else "_tail.ogv"
	var path := CINEMA + str(_chapter - 1) + str(_chapter) + suffix
	path = load("res://game/greyline/quality/field_delivery.gd").resolve(get_tree(), path)
	var sizes: Vector2i = VERSIONS[_chapter]
	var bytes := sizes.x if _cycle == 0 else sizes.y
	if not ClassDB.class_exists("VideoStreamTheora") or path.is_empty() or not FileAccess.file_exists(path):
		close("fail")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if (
			file == null
			or file.get_length() != bytes
			or file.get_buffer(4).get_string_from_ascii() != "OggS"
	):
		close("fail")
		return
	file.close()
	var stream := (
			ResourceLoader.load(
					path,
					"VideoStream",
					ResourceLoader.CACHE_MODE_IGNORE
			) as VideoStream
	)
	if stream == null or not stream.is_class("VideoStreamTheora"):
		close("fail")
		return
	_position = 0.0
	_last_move_ms = Time.get_ticks_msec()
	_decoder.stream = stream
	_decoder.play()


func _ended() -> void:
	if not running or _changing:
		return
	var duration := MAIN_SECONDS if _cycle == 0 else TAIL_SECONDS
	if _position < duration - 0.5:
		close("fail")
	elif _cycle == MAX_TAILS:
		close("finish")
	else:
		_cycle += 1
		_changing = true
		_project.call_deferred()


func _drawn() -> void:
	if running and _picture.is_visible_in_tree() and is_inside_tree() and _cover.visible:
		first_drawn = true
		_observe("first")


func _show_progress() -> void:
	var percent := floori(_bar.value * 100.0 + 0.00001)
	if percent != _percent:
		_percent = percent
		_load.text = i18n.text("loading.progress", "Loading {percent}%", { "percent": percent })
	_value.visible = _count.is_visible_in_tree()
	if _value.visible and _reading != _count.text:
		_reading = _count.text
		_value.text = i18n.text("transit.warmup", "Warmup {count}", { "count": _reading })


func _refresh() -> void:
	_percent = -1
	_reading = ""
	if is_instance_valid(_bar):
		_show_progress()
	if _mobile:
		_skip.text = i18n.text("field.skip", "Skip scene")
	else:
		_skip.text = i18n.text("field.key", "T   Skip")
	%Turn.text = i18n.text("field.rotate", "Rotate to landscape to play")


func _layout() -> void:
	var safe: Vector4 = _controls.safe_insets()
	var frame := AdaptiveFrame.picture(size, safe, 854.0 / 480.0)
	if frame == _picture_rect:
		return
	_picture_rect = frame
	_inset.add_theme_constant_override(&"margin_left", 32 + ceili(frame.position.x))
	_inset.add_theme_constant_override(&"margin_right", 32 + ceili(size.x - frame.end.x))
	_inset.add_theme_constant_override(&"margin_bottom", 26 + ceili(size.y - frame.end.y))


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focused = false
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focused = true
		NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_window_active = false
		NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_window_active = true
		NOTIFICATION_APPLICATION_PAUSED:
			_awake = false
		NOTIFICATION_APPLICATION_RESUMED:
			_awake = true
		NOTIFICATION_WM_CLOSE_REQUEST:
			close("close")
		_:
			return
	if not _awake or not _focused or not _window_active:
		close("close")


func suspended() -> bool:
	return (
			not _awake
			or not _focused
			or not _window_active
			or _controls.is_portrait()
			or _controls._blocked()
	)


func _input(event: InputEvent) -> void:
	if _chapter == 0 or not is_instance_valid(_controls) or _controls._blocked():
		return
	# The cover still owns all edges when the film has returned to progress.
	get_viewport().set_input_as_handled()
	if (
			not running
			or suspended()
			or event.device == InputEvent.DEVICE_ID_EMULATION
			or event.is_echo()
	):
		return
	var skip := event.is_action_pressed(&"tutorial_skip") or event.is_action_pressed(&"pause")
	skip = skip or event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"ui_cancel")
	if event is InputEventScreenTouch:
		skip = event.pressed and not event.canceled
	elif event is InputEventMouseButton:
		skip = event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.canceled
	if skip:
		close("skip")


func _observe(phase: String) -> void:
	if is_instance_valid(_observer):
		_observer.film("transit%d" % _chapter, phase)


func close(phase: String) -> void:
	if not running:
		return
	running = false
	_observe(phase)
	$Film.hide()
	_picture.texture = null
	_decoder.stop()
	_decoder.stream = null
	if RenderingServer.frame_post_draw.is_connected(_drawn):
		RenderingServer.frame_post_draw.disconnect(_drawn)


func _exit_tree() -> void:
	close("close")
	if i18n.language_changed.is_connected(_refresh):
		i18n.language_changed.disconnect(_refresh)
