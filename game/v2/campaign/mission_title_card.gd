extends Control
## D-40 mission title card (docs/design_v2.md §15.2): "任务 2 · 圣骸库" fades in near the top centre
## when a campaign mission starts (M1: after the intro shot), holds, and fades out — 2 s in total.
## Presentation only: it ignores the mouse and never takes focus, so gameplay input passes through.

## Total time on screen in seconds (fade in + hold + fade out).
@export var duration: float = 2.0
@export var fade_in: float = 0.35
@export var fade_out: float = 0.45

var _tween: Tween
var _mission: V2CampaignMission
var _index: int

@onready var _number: Label = %Number
@onready var _name: Label = %MissionName


func _ready() -> void:
	GameText.language_changed.connect(_refresh)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.0
	hide()


## Show "任务 <number> · <name>" for `duration` seconds.
func show_card(number: int, mission_name: String, mission: V2CampaignMission = null) -> void:
	_mission = mission
	_index = number
	_number.text = GameText.text("v2.campaign.card_number", "Mission {n}", { "n": number })
	_name.text = mission_name
	if _tween != null:
		_tween.kill()
	modulate.a = 0.0
	show()
	var hold := maxf(0.0, duration - fade_in - fade_out)
	_tween = create_tween()
	_tween.tween_property(self, ^"modulate:a", 1.0, fade_in)
	_tween.tween_interval(hold)
	_tween.tween_property(self, ^"modulate:a", 0.0, fade_out)
	_tween.tween_callback(hide)


func hide_card() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	modulate.a = 0.0
	hide()


## True while the card is on screen (checks).
func showing() -> bool:
	return visible and modulate.a > 0.01


func card_text() -> String:
	return "%s · %s" % [_number.text, _name.text]


func _refresh() -> void:
	if visible and _mission != null:
		_number.text = GameText.text("v2.campaign.card_number", "Mission {n}", {"n": _index})
		_name.text = _mission.display_name()
