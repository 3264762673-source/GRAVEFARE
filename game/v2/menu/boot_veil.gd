extends CanvasLayer
## Keep the first draw opaque while the level and station platform warm up.
## The tally follows the same measured steps as the progress bar.

## Fade-out time once the boot steps are done, seconds.
@export var fade_time: float = 0.25

@onready var _veil: Control = $Veil
@onready var _bar: ProgressBar = %Bar
@onready var _title: Label = %Title
@onready var _status: Label = %Status


func _ready() -> void:
	GameText.language_changed.connect(_refresh)
	_refresh()
	_bar.value = 0.0


func _refresh() -> void:
	# A localized window title keeps the old user directory and saves intact.
	get_window().title = GameText.text("rail.window_title", "Last Train Out", {})
	_title.text = GameText.text("rail.edition", "LAST TRAIN OUT", {})
	_status.text = GameText.text("rail.loading", "Connecting to Port Calder…", {})


## Progress 0..1 of the boot steps (weights set by the game root from measured step costs).
func set_progress(value: float) -> void:
	if _bar != null:
		_bar.value = clampf(value, 0.0, 1.0)


## Fade out and free (the boot runs once per process).
func hide_veil() -> void:
	set_progress(1.0)
	if fade_time <= 0.0 or not is_inside_tree():
		queue_free()
		return
	var tween := create_tween()
	tween.tween_property(_veil, ^"modulate:a", 0.0, fade_time)
	tween.tween_callback(queue_free)
