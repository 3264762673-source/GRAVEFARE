extends Control
## D-40b "护甲升级：<name>" card (docs/design_v2.md §18.2): the stage badge, the stage name, one line
## of effect and the related keys. It appears after the mission title card, stays `duration`
## seconds or until any key / mouse button, and never blocks gameplay input (the closing key
## still reaches the game). game_root marks the stage as seen when `shown` fires.

signal shown(tier: int)

## Seconds on screen (fade in + hold + fade out) unless a key closes it first.
@export var duration: float = 3.0
@export var fade_in: float = 0.3
@export var fade_out: float = 0.4

var tier: int = 0
var _tween: Tween
var _row: V2ArmorTier
var _closable: bool = false

@onready var _badge: Control = %Badge
@onready var _heading: Label = %Heading
@onready var _summary: Label = %Summary
@onready var _keys: Label = %Keys


func _ready() -> void:
	GameText.language_changed.connect(_refresh)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	hide()


## Show stage `new_tier` (row from V2ArmorTiers) after `delay` seconds.
func show_card(new_tier: int, row: V2ArmorTier, delay: float = 0.0) -> void:
	if row == null:
		return
	hide_card()
	tier = new_tier
	_badge.set(&"tier", new_tier)
	_row = row
	_refresh()
	_tween = create_tween()
	if delay > 0.0:
		_tween.tween_interval(delay)
	_tween.tween_callback(_appear)
	_tween.tween_property(self, ^"modulate:a", 1.0, fade_in)
	_tween.tween_interval(maxf(0.0, duration - fade_in - fade_out))
	_tween.tween_callback(_fade)


func hide_card() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	_closable = false
	modulate.a = 0.0
	hide()


## True while the card is on screen (checks).
func showing() -> bool:
	return visible and modulate.a > 0.01


func heading_text() -> String:
	return _heading.text


func _appear() -> void:
	modulate.a = 0.0
	show()
	_closable = true
	shown.emit(tier)


func _fade() -> void:
	_closable = false
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, ^"modulate:a", 0.0, fade_out)
	_tween.tween_callback(hide)


func _input(event: InputEvent) -> void:
	if not _closable or not visible:
		return
	var pressed := (
			(
					event is InputEventKey
					or event is InputEventMouseButton
					or event is InputEventJoypadButton
			)
			and event.is_pressed()
	)
	if pressed and not event.is_echo():
		# Not consumed: the same key still acts in the game.
		_fade()


func _refresh() -> void:
	if _row == null:
		return
	_heading.text = GameText.text(
			"v2.armor.upgrade",
			"Armour upgrade: Armour Tier {mark} {name}",
			{ "mark": V2ArmorTiers.mark(tier), "name": _row.display_name() }
	)
	_summary.text = _row.summary()
	_keys.text = _row.keys_text()
