class_name V2CutscenePlayer
extends CanvasLayer
## D-43 fullscreen CG player for the V2 campaign: plays a Godot-ready OGV through
## `VideoStreamPlayer`, fades in/out through black, and lets any key / click / touch skip.
## Presentation only: the caller owns gameplay blocking, pausing and the post-cutscene handoff.
## When the clip is missing `play()` refuses before touching the screen; callers fall back to the
## authored 3D shot (intro) or straight to gameplay (boss).

signal finished(skipped: bool)
## Emitted instead of `finished` when the requested clip does not exist in the build.
signal unavailable(path: String)

## Canvas layer above the HUD and menus (menus use 100 in this project).
const LAYER: int = 120

@export var fade_in_time: float = 0.35
@export var fade_out_time: float = 0.3
## True from the moment a clip starts until `finished` is emitted.
var active: bool = false
var skipped: bool = false
var last_path: String = ""
var skip_enabled: bool = true

var _fade: float = 1.0
var _fade_target: float = 1.0
var _finishing: bool = false
var _elapsed: float = 0.0

@onready var video: VideoStreamPlayer = $Video
@onready var shade: ColorRect = $Shade
@onready var prompt: Label = $Prompt


func _ready() -> void:
	layer = LAYER
	# Runs while the tree is paused (the M5 reveal pauses the fight behind the CG).
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	shade.color = Color(0.0, 0.0, 0.0, 1.0)
	GameText.language_changed.connect(_refresh_prompt)
	_refresh_prompt()
	prompt.visible = false
	if not video.finished.is_connected(_on_video_finished):
		video.finished.connect(_on_video_finished)
	set_process(true)
	set_process_unhandled_input(false)


func _refresh_prompt() -> void:
	prompt.text = GameText.text("v2.cutscene.skip", "PRESS ANY KEY TO SKIP", {})


## True when `path` is a loadable video in this build (used by callers to pick the fallback).
func has_video(path: String) -> bool:
	return not path.is_empty() and ResourceLoader.exists(path)


## Play `path` fullscreen. Returns false (and emits `unavailable`) when the clip is missing or
## cannot be loaded; the caller then keeps its authored fallback. `can_skip` false locks the clip.
func play(path: String, can_skip: bool = true) -> bool:
	if not has_video(path):
		unavailable.emit(path)
		return false
	var stream := load(path) as VideoStream
	if stream == null:
		unavailable.emit(path)
		return false
	last_path = path
	skip_enabled = can_skip
	skipped = false
	active = true
	_finishing = false
	_elapsed = 0.0
	_fade = 1.0
	_fade_target = 0.0
	shade.color = Color(0.0, 0.0, 0.0, 1.0)
	_refresh_prompt()
	prompt.visible = can_skip
	visible = true
	video.stream = stream
	video.play()
	set_process(true)
	set_process_unhandled_input(true)
	return true


## Skip the clip now. Emits `finished(true)` in the same call so the caller can hand control back.
func skip() -> void:
	if active and skip_enabled:
		_finish(true)


## Hide and stop without emitting `finished` (used when the owner already finished).
func stop() -> void:
	_finishing = false
	_active_off()


## Seconds of the loaded stream (0 before play / when missing).
func duration() -> float:
	if video.stream == null:
		return 0.0
	return video.get_stream_length()


## Size of the decoded frame, for checks ([0, 0] before the first frame).
func frame_size() -> Vector2:
	var texture: Texture2D = video.get_video_texture()
	return texture.get_size() if texture != null else Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if not active or not skip_enabled:
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
			or (event is InputEventMouseButton and event.pressed) \
			or (event is InputEventScreenTouch and event.pressed)
	if pressed:
		get_viewport().set_input_as_handled()
		_finish(true)


func _on_video_finished() -> void:
	if active and not _finishing:
		_begin_end(false)


func _process(delta: float) -> void:
	if not active:
		return
	_elapsed += delta
	if _fade != _fade_target:
		var duration_s: float = fade_in_time if _fade_target < _fade else fade_out_time
		_fade = move_toward(_fade, _fade_target, delta / maxf(duration_s, 0.01))
		shade.color = Color(0.0, 0.0, 0.0, _fade)
	if _finishing and _fade >= 1.0:
		_complete()


## Natural end: fade through black, then report. Skip: report immediately (no wait).
func _finish(did_skip: bool) -> void:
	if not active:
		return
	if did_skip:
		skipped = true
		_active_off()
		finished.emit(true)
	else:
		_begin_end(false)


func _begin_end(did_skip: bool) -> void:
	if not active or _finishing:
		return
	skipped = did_skip
	_finishing = true
	_fade_target = 1.0
	prompt.visible = false
	video.stop()
	set_process_unhandled_input(false)


func _complete() -> void:
	_finishing = false
	_active_off()
	finished.emit(skipped)


func _active_off() -> void:
	active = false
	visible = false
	prompt.visible = false
	set_process_unhandled_input(false)
	video.stop()
	shade.color = Color(0.0, 0.0, 0.0, 1.0)
