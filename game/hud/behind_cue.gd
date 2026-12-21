extends Control
## "Behind!" cue (IMP-07): when damage comes from more than ~100 degrees off the camera's
## horizontal forward, show a short large label below the crosshair plus an arrow pointing at
## the source direction. Repeats are suppressed for a 2 s cooldown. It complements, not replaces,
## the existing direction arc. Presentation only; the game setting does not scale it.

@export var enabled: bool = true
@export var duration: float = 0.6
@export var cooldown: float = 2.0
@export var behind_angle_degrees: float = 100.0
@export var arrow_color: Color = Color("#ff3344")

@onready var label: Label = %BehindLabel

var _left: float = 0.0
var _cooldown_left: float = 0.0
var _direction: Vector2 = Vector2.DOWN
var _field_mode: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.visible = false
	CombatEvents.player_damaged.connect(_on_player_damaged)


## The field's live bearing follows camera turns. A second fixed arrow would
## cover it on a narrow display and keep pointing down after the player turns.
func set_field_mode(active: bool) -> void:
	if _field_mode == active:
		return
	_field_mode = active
	_left = 0.0
	_cooldown_left = 0.0
	label.hide()
	queue_redraw()


func _on_player_damaged(_amount: float, from_direction: Vector3, _source: StringName) -> void:
	if _field_mode or not enabled or _cooldown_left > 0.0 or from_direction.length() < 0.001:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var forward := -cam.global_basis.z
	forward.y = 0.0
	var to_source := from_direction
	to_source.y = 0.0
	if forward.length() < 0.001 or to_source.length() < 0.001:
		return
	var angle := rad_to_deg(acos(clampf(forward.normalized().dot(to_source.normalized()), -1.0, 1.0)))
	if angle < behind_angle_degrees:
		return
	var local := cam.global_basis.inverse() * from_direction
	# Behind is ambiguous on a 2D screen: bias downward so it never reads as "above/ahead".
	_direction = Vector2(local.x, 0.45)
	_direction = _direction.normalized()
	_left = duration
	_cooldown_left = cooldown
	label.text = GameText.text("hud.behind", "Behind you!", {})
	label.visible = true
	label.modulate = Color.WHITE
	queue_redraw()


func showing() -> bool:
	return _left > 0.0


func cooldown_left() -> float:
	return _cooldown_left


func cue_direction() -> Vector2:
	return _direction


func _process(delta: float) -> void:
	_cooldown_left = maxf(0.0, _cooldown_left - delta)
	if _left <= 0.0:
		return
	_left = maxf(0.0, _left - delta)
	var alpha := clampf(_left / 0.15, 0.0, 1.0)
	label.modulate = Color(1, 1, 1, alpha)
	queue_redraw()
	if _left <= 0.0:
		label.visible = false


func _draw() -> void:
	if _left <= 0.0:
		return
	var alpha := clampf(_left / 0.15, 0.0, 1.0)
	var center := size * 0.5 + Vector2(0, 128)
	var tip := center + _direction * 72.0
	var side := Vector2(-_direction.y, _direction.x)
	var base := tip - _direction * 20.0
	var color := Color(arrow_color, alpha)
	var dark := Color(0, 0, 0, 0.8 * alpha)
	draw_line(center, base, dark, 10.0, true)
	var outline := PackedVector2Array([
		tip + _direction * 2.0,
		base + side * 15.0,
		base - side * 15.0,
	])
	draw_colored_polygon(outline, dark)
	var arrow := PackedVector2Array([
		tip,
		base + side * 11.0,
		base - side * 11.0,
	])
	draw_colored_polygon(arrow, color)
	draw_line(center, base, color, 5.0, true)
