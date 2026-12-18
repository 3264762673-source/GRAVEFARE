extends Control
## Minimal touch controls (SQ-INT): a left virtual stick, a right-half look drag and round action
## buttons, all driving squad_touch_input (set_move / add_look / press / release). The first touch
## hands the player hero to the touch writer (input_owner &"touch"). Placed in the mobile HUD's
## joystick / actions slots by SquadRoot; SQ-HUD replaces the visuals.

const SquadStyle = preload("res://ui/squad_style.gd")

@export var stick_radius: float = 70.0

var touch_input: Node
var hero: Node
var _stick_index: int = -1
var _stick_center: Vector2 = Vector2.ZERO
var _look_index: int = -1
var _look_last: Vector2 = Vector2.ZERO

@onready var _stick: Control = %Stick
@onready var _knob: Control = %Knob
@onready var _buttons: Control = %ActionButtons


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_stick()
	for child in _buttons.get_children():
		var b := child as Button
		if b == null:
			continue
		b.focus_mode = Control.FOCUS_NONE
		var action: StringName = StringName(str(b.get_meta(&"action", "primary")))
		b.button_down.connect(_press.bind(action))
		b.button_up.connect(_release.bind(action))


## SQ-HUD: the stick reads as a translucent ring with a knob (design §9 手机 HUD 外观).
func _style_stick() -> void:
	_stick.add_theme_stylebox_override("panel", SquadStyle.flat(Color(0.90, 0.92, 0.96, 0.12), 999.0, Color(1, 1, 1, 0.35), 2.0))
	_knob.add_theme_stylebox_override("panel", SquadStyle.flat(Color(0.95, 0.96, 0.98, 0.22), 999.0, Color(1, 1, 1, 0.45), 2.0))


func bind(input_node: Node, player_hero: Node) -> void:
	touch_input = input_node
	hero = player_hero


func _claim() -> void:
	if hero != null and is_instance_valid(hero) and hero.get(&"input_owner") != &"touch":
		hero.call(&"set_input_owner", &"touch")


func _press(action: StringName) -> void:
	_claim()
	if touch_input != null:
		touch_input.call(&"press", action)


func _release(action: StringName) -> void:
	if touch_input != null:
		touch_input.call(&"release", action)


func _input(event: InputEvent) -> void:
	if touch_input == null or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			if _stick_index < 0 and _stick.get_global_rect().grow(40.0).has_point(t.position):
				_claim()
				_stick_index = t.index
				_stick_center = _stick.get_global_rect().get_center()
				_update_stick(t.position)
			elif _look_index < 0 and t.position.x > get_viewport_rect().size.x * 0.5 and not _over_button(t.position):
				_claim()
				_look_index = t.index
				_look_last = t.position
		else:
			if t.index == _stick_index:
				_stick_index = -1
				touch_input.call(&"set_move", Vector2.ZERO)
				_knob.position = (_stick.size - _knob.size) * 0.5
			elif t.index == _look_index:
				_look_index = -1
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _stick_index:
			_update_stick(d.position)
		elif d.index == _look_index:
			touch_input.call(&"add_look", d.position - _look_last)
			_look_last = d.position


func _update_stick(at: Vector2) -> void:
	var offset: Vector2 = (at - _stick_center).limit_length(stick_radius)
	_knob.position = (_stick.size - _knob.size) * 0.5 + offset
	touch_input.call(&"set_move", Vector2(offset.x, -offset.y) / stick_radius)


func _over_button(p: Vector2) -> bool:
	for child in _buttons.get_children():
		if child is Control and (child as Control).get_global_rect().has_point(p):
			return true
	return false
