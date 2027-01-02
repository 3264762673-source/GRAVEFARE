extends Control
## A child of FieldCover. It owns one silent decoder, never the loading gate.
## Keep the previously drawn texture across a swap to the approved ambient loop.

const AdaptiveFrame = preload("res://game/hud/adaptive_frame.gd")
const Cinema = preload("res://game/greyline/transit/cinema.gd")
const MAIN_SECONDS := 24.0
const TAIL_SECONDS := 2.0
const REEL_TIMEOUT_MS := 45000
const SLOW_FRAME_US := 38000
var _next_draw := 0
var _last_tick := 0
var _recovery_draw := -2
signal closed(phase: String)
var first_drawn := false
var running := false
var awaiting_reel := false
var map_ready := false
var _tier: StringName = &"low"
var _delivery: Node
var _frame_size: Vector2
var _clip: String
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
	Cinema.register_bundled_variants()
	_decoder.finished.connect(_ended)
	i18n.language_changed.connect(_refresh)
	set_process(false)


# Scene reveals, shaders and enemy rehearsals share one submission per
# rendered frame. A missed video frame reserves the next draw for playback.
func take_load_slice() -> bool:
	if not running:
		return true
	var frame := Engine.get_frames_drawn()
	if frame < _next_draw:
		return false
	_next_draw = frame + 1
	return true


func _process(_delta: float) -> void:
	if not is_instance_valid(_controls) or not _cover.visible or _cover.is_queued_for_deletion():
		close("close")
		return
	$Rotate.visible = _controls.is_portrait()
	if not running:
		return
	var tick := Time.get_ticks_usec()
	if _last_tick > 0 and tick - _last_tick > SLOW_FRAME_US and Engine.get_frames_drawn() > _recovery_draw + 1:
		_recovery_draw = Engine.get_frames_drawn()
		_next_draw = _recovery_draw + 1
	_last_tick = tick
	if not _awake or not _focused or not _window_active:
		return
	if awaiting_reel:
		_show_progress()
		if not is_instance_valid(_delivery) or not _delivery.preparing(_chapter - 1):
			close("fail")
			return
		# A 1080p reel can take longer than 45 s on mobile. Only time out
		# an idle transfer, never an active download or local unpack.
		if Time.get_ticks_msec() - maxi(_last_move_ms, _delivery.reel_activity_ms) > REEL_TIMEOUT_MS:
			close("fail")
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
	if texture == null or texture.get_size() != _frame_size:
		if time > 0.5:
			close("fail")
		return
	if texture != _picture.texture:
		_picture.texture = texture
		$Film.self_modulate.a = 1.0
		$Film/Inset/Footer/Progress.show()
		$Film.show()
		if not first_drawn:
			RenderingServer.frame_post_draw.connect(_drawn, CONNECT_ONE_SHOT)


func begin(chapter: int, observer: Node, controls: Control, tier: StringName = &"low") -> void:
	if _chapter != 0 or chapter < 2 or chapter > 5:
		return
	_chapter = chapter
	_tier = tier
	_clip = "transit%d%d" % [chapter - 1, chapter]
	_frame_size = Vector2(Cinema.CLIPS[_clip].size)
	_delivery = get_tree().get_first_node_in_group(&"field_delivery")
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
	add_to_group(&"transit_load_budget")
	_observe("start")
	set_process(true)
	if _delivery != null and _delivery.preparing(chapter - 1):
		# Wait for the requested tier even when the base file is cached.
		# Keep the skip command live while the map mounts behind this layer.
		# Keep the real loading art and progress visible beneath Skip until
		# there is a decoded picture. Only fade the ColorRect, not its children.
		$Film.self_modulate.a = 0.0
		$Film/Inset/Footer/Progress.hide()
		$Film.show()
		_last_move_ms = Time.get_ticks_msec()
		awaiting_reel = true
		_delivery.movie_ready.connect(_reel_arrived)
		return
	_project()


func _reel_arrived(clip: String) -> void:
	if running and awaiting_reel and (clip == _clip or clip == _clip + "_" + String(_tier)):
		awaiting_reel = false
		_delivery.movie_ready.disconnect(_reel_arrived)
		_project()


func _project() -> void:
	if not running:
		return
	_changing = false
	var base_clip := _clip if _cycle == 0 else _clip + "_tail"
	var clip := Cinema.variant(base_clip, _tier, _delivery)
	_frame_size = Vector2(Cinema.metadata(clip).get("size", Cinema.metadata(base_clip).size))
	_layout()
	var path: String = load("res://game/greyline/quality/field_delivery.gd").resolve(get_tree(), Cinema.path(clip))
	var stream := Cinema.stream(clip, path)
	if stream == null and clip != base_clip:
		clip = base_clip
		_frame_size = Vector2(Cinema.metadata(clip).size)
		_layout()
		path = load("res://game/greyline/quality/field_delivery.gd").resolve(get_tree(), Cinema.path(clip))
		stream = Cinema.stream(clip, path)
	if stream == null:
		close("fail")
		return
	_position = 0.0
	_last_move_ms = Time.get_ticks_msec()
	_decoder.stream = stream
	_decoder.play()
	_decoder.paused = not _awake or not _focused or not _window_active


func playing_main() -> bool:
	return running and _cycle == 0


func _quality_tier() -> StringName:
	return _tier


func _ended() -> void:
	if not running or _changing:
		return
	var duration := MAIN_SECONDS if _cycle == 0 else TAIL_SECONDS
	if _position < duration - 0.5:
		close("fail")
	elif map_ready:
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
	var frame := AdaptiveFrame.picture(size, safe, _frame_size.aspect())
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
	if running and is_instance_valid(_decoder):
		_decoder.paused = not _awake or not _focused or not _window_active
		_last_move_ms = Time.get_ticks_msec()


func suspended() -> bool:
	return (
			not _awake
			or not _focused
			or not _window_active
			or _controls.is_portrait()
			or _controls._blocked()
	)


func _input(event: InputEvent) -> void:
	if not running or _chapter == 0 or not is_instance_valid(_controls) or _controls._blocked():
		return
	# Once skipped, leave retry/cancel controls on the transfer panel usable.
	get_viewport().set_input_as_handled()
	if (
			suspended()
			or event.device == InputEvent.DEVICE_ID_EMULATION
			or event.is_echo()
	):
		return
	var skip := event.is_action_pressed(&"tutorial_skip") or event.is_action_pressed(&"pause")
	skip = skip or event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"ui_cancel")
	if event is InputEventScreenTouch:
		skip = event.pressed and not event.canceled and _skip_region_contains(event.position)
	elif event is InputEventMouseButton:
		skip = (
				event.button_index == MOUSE_BUTTON_LEFT
				and event.pressed
				and not event.canceled
				and _skip_region_contains(event.position)
		)
	if skip:
		close("skip")


func _skip_region_contains(position: Vector2) -> bool:
	if not is_instance_valid(_skip) or not _skip.is_visible_in_tree():
		return false
	return _skip.get_global_rect().grow(16.0).has_point(position)


func _observe(phase: String) -> void:
	if is_instance_valid(_observer):
		_observer.film("transit%d" % _chapter, phase)


func close(phase: String) -> void:
	if not running:
		return
	running = false
	remove_from_group(&"transit_load_budget")
	set_process(false)
	$Rotate.hide()
	if awaiting_reel:
		awaiting_reel = false
		if is_instance_valid(_delivery) and _delivery.movie_ready.is_connected(_reel_arrived):
			_delivery.movie_ready.disconnect(_reel_arrived)
		if phase == "finish":
			phase = "fail"
	_observe(phase)
	$Film.hide()
	_picture.texture = null
	_decoder.stop()
	_decoder.stream = null
	if RenderingServer.frame_post_draw.is_connected(_drawn):
		RenderingServer.frame_post_draw.disconnect(_drawn)
	closed.emit(phase)


func _exit_tree() -> void:
	close("close")
	if i18n.language_changed.is_connected(_refresh):
		i18n.language_changed.disconnect(_refresh)
