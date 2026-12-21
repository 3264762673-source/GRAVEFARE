class_name SquadBossPhaseBar
extends CanvasLayer
## SquadEvents.boss_phase drives the warning. The painted plate and thin health
## strip share one nine-patch so the brass wings keep their proportions.

const TEXT_KEY: String = "fx.squad.boss_phase"
const TEXT_DEFAULT: String = "Boss phase {phase}"

@export var hold_seconds: float = 2.4
@export var slide_in: float = 0.22
@export var slide_out: float = 0.3

@onready var _frame: Control = $Frame
@onready var _label: Label = $Frame/Label
## Segmented boss health strip (SQ-VFX2); null on older scene copies.
@onready var health: SquadBossHealthStrip = get_node_or_null(^"Health") as SquadBossHealthStrip

var visible_now: bool = false
var _tween: Tween = null
var _phase: int = 0


func _ready() -> void:
	visible_now = false
	_frame.modulate.a = 0.0
	_frame.visible = false
	GameText.language_changed.connect(_refresh_text)


func _refresh_text() -> void:
	if visible_now:
		_label.text = GameText.text(TEXT_KEY, TEXT_DEFAULT, {"phase": _phase})


## Shows the warning bar for `phase`. Text goes through i18n with the project catalog.
func show_phase(phase: int, hold: float = -1.0) -> void:
	_phase = phase
	var hold_time: float = hold if hold > 0.0 else hold_seconds
	visible_now = true
	_refresh_text()
	_frame.visible = true
	_frame.position.x = -40.0
	_frame.modulate.a = 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_frame, "position:x", 0.0, slide_in).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_frame, "modulate:a", 1.0, slide_in)
	_tween.set_parallel(false)
	_tween.tween_interval(hold_time)
	_tween.tween_property(_frame, "modulate:a", 0.0, slide_out)
	_tween.tween_callback(_hide)


func _hide() -> void:
	visible_now = false
	_frame.visible = false


## Hides the bar immediately (map change / clear).
func reset() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_hide()
	if health != null:
		health.stop()
