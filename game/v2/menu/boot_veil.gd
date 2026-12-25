extends CanvasLayer
## Keep the first draw opaque while the level and station platform warm up.
## The tally follows the same measured steps as the progress bar.

## Fade-out time once the boot steps are done, seconds.
@export var fade_time: float = 0.25

var _scene_share := 0.0
var _surface_share := -1.0
var _program_count := false
var _opened_ms: int
var _loaded_ms: int
var _prepared_ms: int

@onready var _veil: Control = $Veil
@onready var _bar: ProgressBar = %Bar
@onready var _title: Label = %Title
@onready var _status: Label = %Status
@onready var _shader_block: VBoxContainer = %ShaderBlock
@onready var _shader_bar: TextureProgressBar = %ShaderBar
@onready var _shader_label: Label = %ShaderLabel
@onready var _shader_count: Label = %ShaderCount
@onready var _shader_percent: Label = %ShaderPercent


func _ready() -> void:
	_opened_ms = Time.get_ticks_msec()
	GameText.language_changed.connect(_refresh)
	_refresh()
	_bar.value = 0.0


func _refresh() -> void:
	# A localized window title keeps the old user directory and saves intact.
	get_window().title = GameText.text("rail.window_title", "Last Train Out", {})
	_title.text = GameText.text("rail.edition", "LAST TRAIN OUT", {})
	if _shader_block.visible and _shader_bar.value == _shader_bar.max_value:
		_shader_label.text = GameText.text("rail.shaders_ready", "Shaders ready", {})
	else:
		_shader_label.text = GameText.text("rail.shaders", "Warming up shaders…", {})
	_scene_status()


func _scene_status() -> void:
	var percent := floori(100.0 * _scene_share + 0.00001)
	if _shader_block.visible:
		_status.text = GameText.text("loading.progress", "Loading {percent}%", {"percent": percent})
	else:
		var label := GameText.text("loading.starting", "Starting…", {}) if _surface_share >= 1.0 else GameText.text("rail.loading", "Connecting to Port Calder…", {})
		_status.text = "%s   %d%%" % [label, percent]


# The amber strip is a fixed-width texture. TextureProgressBar reveals a
# region of the same strip for each confirmed completion, without scaling it.
func set_shader_counts(completed: int, total: int, programs: bool = true) -> void:
	if total <= 0 or (_program_count and not programs):
		return
	var first := not _shader_block.visible
	_program_count = programs
	_shader_bar.max_value = total
	_shader_bar.value = clampi(completed, 0, total)
	_shader_count.text = "%d / %d" % [int(_shader_bar.value), total]
	_shader_percent.text = "%d%%" % floori(_shader_bar.value * 100.0 / total)
	if first:
		_shader_block.show()
	if first or completed >= total:
		_refresh()


func cancel_shader_counts() -> void:
	_program_count = false
	_shader_block.hide()
	_refresh()


func set_surface_progress(value: float, completed: int = 0, total: int = 0) -> void:
	# Stock templates count confirmed preview draws instead of GPU links.
	if total > 0:
		set_shader_counts(completed, total, false)
	var starting := _surface_share < 0.0
	_surface_share = clampf(value, 0.0, 1.0)
	if starting:
		_loaded_ms = Time.get_ticks_msec()
		_refresh()
	if _surface_share >= 1.0 and _prepared_ms == 0:
		_prepared_ms = Time.get_ticks_msec()
		_refresh()
	set_progress(_scene_share)


## These are wall times including overlapping film and actor draws.
## They measure the wait until reveal, not GPU compiler counters.
func report_entry(chapter: int) -> void:
	if _prepared_ms == 0 or chapter <= 0:
		return
	var now := Time.get_ticks_msec()
	print("FIELD_LOAD chapter=%d mount_ms=%d prepare_ms=%d reveal_ms=%d total_ms=%d" % [
		chapter, _loaded_ms - _opened_ms, _prepared_ms - _loaded_ms,
		now - _prepared_ms, now - _opened_ms])


## Progress 0..1 of the boot steps (weights set by the game root from measured step costs).
func set_progress(value: float) -> void:
	if _bar != null:
		_scene_share = clampf(value, 0.0, 1.0)
		_bar.value = _scene_share
		_scene_status()


## Fade out and free (the boot runs once per process).
func hide_veil() -> void:
	set_progress(1.0)
	if fade_time <= 0.0 or not is_inside_tree():
		queue_free()
		return
	var tween := create_tween()
	tween.tween_property(_veil, ^"modulate:a", 0.0, fade_time)
	tween.tween_callback(queue_free)
