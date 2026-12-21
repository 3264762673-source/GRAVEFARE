extends CanvasLayer
## Training guidance overlay (docs/design_v2.md §13.3 "光标引导的三种载体" 2 and 3 + staging):
## letterbox bars, instructor subtitle, bottom keycaps, a big centre keycap, a pulsing highlight box
## with an arrow around a V2 HUD block (V2Hud.region_rect), a pulsing ring around the crosshair, the
## step counter and the hold-T skip bar. Presentation only: the training controller (Mission) sets
## everything from its current step. Layout lives in TrainingOverlay.tscn.

const UiKit = preload("res://ui/ui_kit.gd")

@export var letterbox_fraction: float = 0.11
@export var letterbox_speed: float = 4.0
@export var highlight_color: Color = Color(1.0, 0.62, 0.18)
@export var ring_color: Color = Color(1.0, 0.62, 0.18)
## D40-AIMREAD (PT-D40D): the step-2 crosshair ring is a small aim cue, never a hit tolerance. Off
## target it pulses between `ring_radius_min` and `ring_radius_min + ring_pulse_px`; once the V2
## crosshair reads a live enemy it stops pulsing and turns `ring_on_color` (solid, same radius).
@export var ring_radius_min: float = 17.0
@export var ring_pulse_px: float = 3.0
@export var ring_on_color: Color = Color(1.0, 0.24, 0.18)
## D40-AIMREAD training-only miss tick: a short grey dash right of the crosshair for `miss_tick_time`
## seconds after a step-2 shot that hit nothing (training only, so mission screens stay clean).
@export var miss_tick_time: float = 0.12
@export var miss_tick_color: Color = Color(0.7, 0.72, 0.74, 0.9)

## Current highlight id (&"" = none) and its last drawn rect (checks).
var highlight_id: StringName = &""
var highlight_rect: Rect2 = Rect2()
var crosshair_ring: bool = false
## True while the step-2 ring reads "on target" (solid red, no pulse) (checks).
var ring_on_target: bool = false
## Radius the crosshair ring was last drawn at, in pixels (checks; 0 when off).
var ring_radius: float = 0.0
## Real seconds left on the miss tick (checks).
var miss_tick_left: float = 0.0
## Miss ticks shown so far (checks).
var miss_ticks: int = 0
var letterbox_target: bool = false
var letterbox_amount: float = 0.0
var subtitle_text: String = ""
var keys: PackedStringArray
var big_key: String = ""
var _subtitle_left: float = 0.0
var _t: float = 0.0

@onready var root: Control = $Root
@onready var draw_layer: Control = $Root/Draw
@onready var bar_top: ColorRect = $Root/LetterTop
@onready var bar_bottom: ColorRect = $Root/LetterBottom
@onready var subtitle_box: PanelContainer = $Root/Subtitle
@onready var speaker_label: Label = $Root/Subtitle/Row/Speaker
@onready var subtitle_label: Label = $Root/Subtitle/Row/Text
@onready var keys_box: HBoxContainer = $Root/Keys
@onready var keys_caption: Label = $Root/Keys/Caption
@onready var big_box: VBoxContainer = $Root/BigKey
@onready var big_cap_label: Label = $Root/BigKey/Cap/Label
@onready var big_caption: Label = $Root/BigKey/Caption
@onready var step_label: Label = $Root/StepLabel
@onready var skip_box: VBoxContainer = $Root/Skip
@onready var skip_label: Label = $Root/Skip/Label
@onready var skip_bar: ProgressBar = $Root/Skip/Bar


func _ready() -> void:
	root.theme = UiKit.theme()
	draw_layer.draw.connect(_draw_guides)
	speaker_label.text = GameText.text("v2.train.speaker", "Instructor", {})
	skip_label.text = GameText.text("v2.train.skip", "Hold T to skip training", {})
	clear_all()


func clear_all() -> void:
	set_keys(PackedStringArray(), "")
	set_big_key("", "")
	set_highlight(&"")
	set_crosshair_ring(false)
	show_subtitle("", 0.0)
	set_skip_progress(0.0)
	letterbox_target = false


func set_letterbox(active: bool) -> void:
	letterbox_target = active


func show_subtitle(text: String, seconds: float) -> void:
	subtitle_text = text
	_subtitle_left = seconds
	subtitle_label.text = text
	subtitle_box.visible = not text.is_empty() and seconds > 0.0


## True while an instructor line is on screen (its timer has not run out).
func subtitle_visible() -> bool:
	return subtitle_box.visible and _subtitle_left > 0.0


func set_keys(new_keys: PackedStringArray, caption: String) -> void:
	keys = new_keys
	var index := 0
	for child in keys_box.get_children():
		if child is PanelContainer:
			var cap := child as PanelContainer
			cap.visible = index < new_keys.size()
			if cap.visible:
				(cap.get_child(0) as Label).text = new_keys[index]
			index += 1
	keys_caption.text = caption
	keys_box.visible = not new_keys.is_empty()


func set_big_key(key: String, caption: String) -> void:
	big_key = key
	big_cap_label.text = key
	big_caption.text = caption
	big_box.visible = not key.is_empty()


func set_highlight(id: StringName) -> void:
	highlight_id = id
	highlight_rect = Rect2()


func set_crosshair_ring(active: bool) -> void:
	crosshair_ring = active


## A step-2 shot hit nothing: flash the grey miss tick beside the crosshair.
func flash_miss_tick() -> void:
	miss_tick_left = miss_tick_time
	miss_ticks += 1


func set_step_text(text: String) -> void:
	step_label.text = text


func set_skip_progress(value: float) -> void:
	skip_bar.value = value * 100.0
	skip_bar.visible = value > 0.0


## Rect of the highlighted HUD block in this layer's canvas (empty when hidden or none).
func current_highlight_rect() -> Rect2:
	if highlight_id == &"":
		return Rect2()
	var hud := get_tree().get_first_node_in_group(&"v2_hud")
	if hud == null or not hud.has_method(&"region_rect"):
		return Rect2()
	return hud.call(&"region_rect", highlight_id)


func _process(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 0.001)
	_t += real
	# The pause menu owns the screen: hide the guidance under it.
	root.visible = not get_tree().paused
	letterbox_amount = move_toward(letterbox_amount, 1.0 if letterbox_target else 0.0, real * letterbox_speed)
	var h := root.size.y * letterbox_fraction * letterbox_amount
	bar_top.offset_bottom = h
	bar_bottom.offset_top = -h
	bar_top.visible = letterbox_amount > 0.0
	bar_bottom.visible = letterbox_amount > 0.0
	var staged := letterbox_amount > 0.0
	step_label.visible = not staged
	keys_box.modulate.a = 0.0 if staged else 1.0
	if _subtitle_left > 0.0:
		_subtitle_left -= real
		if _subtitle_left <= 0.0:
			subtitle_box.visible = false
	# Subtitle sits on the lower letterbox bar during staging, above the keycaps otherwise.
	subtitle_box.offset_bottom = -maxf(h * 0.2, 12.0) if staged else -150.0
	subtitle_box.offset_top = subtitle_box.offset_bottom - 48.0
	var pulse := 0.5 + 0.5 * sin(_t * 6.0)
	big_box.scale = Vector2.ONE * (1.0 + 0.06 * pulse)
	highlight_rect = current_highlight_rect()
	ring_on_target = crosshair_ring and _crosshair_on_enemy()
	miss_tick_left = maxf(0.0, miss_tick_left - real)
	draw_layer.queue_redraw()


## The V2 HUD's crosshair aim read (red on a live enemy); false without a V2 HUD.
func _crosshair_on_enemy() -> bool:
	var hud := get_tree().get_first_node_in_group(&"v2_hud")
	return hud != null and hud.has_method(&"crosshair_on_enemy") and bool(hud.call(&"crosshair_on_enemy"))


func _draw_guides() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 6.0)
	var size := draw_layer.size
	ring_radius = 0.0
	if crosshair_ring:
		var center := size * 0.5
		if ring_on_target:
			ring_radius = ring_radius_min
			draw_layer.draw_arc(center, ring_radius, 0.0, TAU, 40, Color(0, 0, 0, 0.6), 4.5, true)
			draw_layer.draw_arc(center, ring_radius, 0.0, TAU, 40, Color(ring_on_color, 0.95), 2.5, true)
		else:
			ring_radius = ring_radius_min + ring_pulse_px * pulse
			draw_layer.draw_arc(center, ring_radius, 0.0, TAU, 40, Color(ring_color, 0.45 + 0.4 * pulse), 2.0, true)
	if miss_tick_left > 0.0:
		var c := size * 0.5
		var tick_alpha := clampf(miss_tick_left / maxf(miss_tick_time, 0.01), 0.0, 1.0)
		draw_layer.draw_line(c + Vector2(24, -6), c + Vector2(34, -6), Color(0, 0, 0, 0.6 * tick_alpha), 4.0, true)
		draw_layer.draw_line(c + Vector2(24, -6), c + Vector2(34, -6), Color(miss_tick_color, miss_tick_color.a * tick_alpha), 2.0, true)
	if highlight_rect.size.x > 1.0:
		var box := highlight_rect.grow(8.0 + 4.0 * pulse)
		var color := Color(highlight_color, 0.55 + 0.4 * pulse)
		draw_layer.draw_rect(box, Color(highlight_color, 0.08 + 0.06 * pulse), true)
		draw_layer.draw_rect(box, color, false, 3.0)
		# Corner brackets read as "look here" even over a busy frame.
		var c := 18.0
		for corner in [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]:
			var sx := 1.0 if corner.x <= box.get_center().x else -1.0
			var sy := 1.0 if corner.y <= box.get_center().y else -1.0
			draw_layer.draw_line(corner, corner + Vector2(c * sx, 0), Color(highlight_color, 1.0), 5.0)
			draw_layer.draw_line(corner, corner + Vector2(0, c * sy), Color(highlight_color, 1.0), 5.0)
		# Arrow from the screen centre side toward the box.
		var target := box.get_center()
		var dir := (target - size * 0.5).normalized()
		var tip := target - dir * (box.size.length() * 0.5 + 10.0 + 8.0 * pulse)
		var tail := tip - dir * 70.0
		var side := Vector2(-dir.y, dir.x)
		draw_layer.draw_line(tail, tip - dir * 14.0, color, 5.0, true)
		draw_layer.draw_colored_polygon(PackedVector2Array([tip, tip - dir * 22.0 + side * 13.0, tip - dir * 22.0 - side * 13.0]), color)
