extends Control
## D-40b power-armour stage badge (docs/design_v2.md §18.2): a small original double diamond with
## the stage's Roman numeral, left of the V2 HUD armour bar. Higher stages add gilt corner studs.
## Presentation only; it reads the bound player's armor_tier.

## Stage shown when no player is bound (editor preview, upgrade card icon).
@export_range(1, 5) var tier: int = 1:
	set(value):
		tier = value
		_refresh()
@export var frame_color: Color = Color(0.33, 0.85, 0.95)
@export var fill_color: Color = Color(0.03, 0.06, 0.08, 0.86)
@export var gilt_color: Color = Color(0.95, 0.76, 0.36)

var player: Node
var _engraving: LabelSettings

@onready var _numeral: Label = %Numeral


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	_refresh()


func bind(new_player: Node) -> void:
	player = new_player


## Leave the upgrade card and legacy campaigns on their original type.
func set_field(active: bool) -> void:
	if active and _engraving == null:
		_engraving = LabelSettings.new()
		_engraving.font = preload("res://game/greyline/dials/Engraved.tres")
		_engraving.outline_size = 2
		_engraving.outline_color = Color(0, 0, 0, 0.9)
	_numeral.label_settings = _engraving if active else null
	_refresh()


func _process(_delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var t := int(player.get(&"armor_tier"))
	if t != tier:
		tier = t


func numeral_text() -> String:
	return _numeral.text if _numeral != null else ""


func _refresh() -> void:
	if _numeral != null:
		_numeral.text = V2ArmorTiers.roman(tier)
		var ink: Color = gilt_color if tier >= 5 else Color(0.93, 0.95, 0.96)
		_numeral.add_theme_color_override("font_color", ink)
		if _numeral.label_settings != null:
			# A single I can use the full well. Keep wider marks inside the
			# sloping edges of the same diamond, without moving either bar.
			_engraving.font_size = 20 if tier == 1 else (14 if tier in [3, 4] else 16)
			_engraving.font_color = ink
	queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 1.0
	var outer := PackedVector2Array(
			[c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)]
	)
	draw_colored_polygon(outer, fill_color)
	var accent := gilt_color if tier >= 5 else frame_color
	draw_polyline(outer + PackedVector2Array([outer[0]]), accent, 2.0, true)
	var ri := r * 0.72
	var inner := PackedVector2Array(
			[
				c + Vector2(0, -ri),
				c + Vector2(ri, 0),
				c + Vector2(0, ri),
				c + Vector2(-ri, 0),
				c + Vector2(0, -ri),
			]
	)
	draw_polyline(inner, Color(accent, 0.45), 1.0, true)
	# One stud per stage above Mk.I on the outer corners (top, right, bottom, left).
	for i in mini(tier - 1, 4):
		draw_circle(outer[i], 2.2, gilt_color)
