extends Control
## D-40b Mk.V zeal gauge under the V2 HUD armour bar (docs/design_v2.md §18.2): fills with
## executions, perfect parries and melee kills; pulses with "X 战意" when full; drains over the
## 8 s run. Hidden while the bound player's stage has no zeal. Presentation only.

@export var fill_color: Color = Color(0.95, 0.62, 0.18)
@export var full_color: Color = Color(1.0, 0.86, 0.45)
@export var pulse_hz: float = 2.0

var player: Node
var _time: float = 0.0

@onready var _fill: ColorRect = %Fill
@onready var _caption: Label = %Caption


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameText.language_changed.connect(_refresh_text)
	_refresh_text()


func bind(new_player: Node) -> void:
	player = new_player


func _process(delta: float) -> void:
	var on := player != null and is_instance_valid(player) and bool(player.get(&"zeal_enabled"))
	if visible != on:
		visible = on
	if not on:
		return
	_time += delta
	var active := bool(player.get(&"zeal_active"))
	var ratio := float(player.call(&"zeal_ratio"))
	_fill.anchor_right = clampf(ratio, 0.0, 1.0)
	var full := not active and ratio >= 1.0
	var pulse := 0.5 + 0.5 * sin(_time * TAU * pulse_hz)
	_fill.color = full_color.lerp(Color.WHITE, pulse * 0.6) if full or active else fill_color
	_caption.visible = full or active
	_caption.modulate.a = 0.55 + 0.45 * pulse if full else 1.0
	_caption.text = (
			GameText.text("v2.hud.zeal_active", "Zeal", {}) if active
			else GameText.text("v2.hud.zeal_ready", "X Zeal", {})
	)


## True while the gauge is full and pulsing (checks).
func is_full_pulse() -> bool:
	return visible and _caption.visible and player != null and not bool(player.get(&"zeal_active"))


func caption_text() -> String:
	return _caption.text if _caption.visible else ""


func _refresh_text() -> void:
	if _caption != null:
		_caption.text = GameText.text("v2.hud.zeal_ready", "X Zeal", {})
