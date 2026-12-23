extends Control
## The live HUD has already resolved reach, sight, floor and lock state.
## Accent a held offer briefly without adding a second label or input layer.

const Ink = preload("res://game/hud/visor/visor_ink.gd")
@export_range(0.4, 4.0, 0.05) var wait_seconds := 1.25
@export_range(1.0, 4.0, 0.1) var pulse_seconds := 2.4

@onready var _orders: Node = $"../.."
@onready var _mission: Node = $"../../../Mission"
@onready var _focus: Node = $"../../MissionFocus"
@onready var _echo: Control = $"../Calibration"

var _last: Node
var _elapsed := 0.0
var _frame := -1
var _prompt: Rect2
var _dial: Rect2


func _required(target: Node) -> bool:
	if not is_instance_valid(target):
		return false
	# The yard accepts either order. The shutter and counterweight are
	# genuine choices, even when the route passes right beside them.
	match _orders.index:
		30, 31, 32:
			return target == _mission.lever_s1 or target == _mission.lever_s2
		40, 41, 42, 43:
			return target == _mission.core or target == _mission.lever
		50, 51, 52:
			return target == _mission.socket or target == _mission.lever
	return false


func _process(delta: float) -> void:
	if _orders.index < 30 or _orders.blocks_play() or get_tree().paused or _focus.guiding():
		hide()
		return
	var game: Node = _orders._game
	var hud: Control = game.hud
	var target: Node = hud.field_offer
	if target != _last or not _required(target):
		_last = target
		_elapsed = 0.0
		hide()
		return
	var actor: FpsPlayer = _orders._player
	if not hud.prompt_label.is_visible_in_tree() or _echo.visible or not game.gameplay_hud_visible() \
			or not actor.alive or actor.locked or actor.intent.fire or actor.intent.aim \
			or actor.weapons.reloading or actor.weapons.swinging or not hud._arcs.is_empty() \
			or game.desktop_input.blocked or game.touch._blocked() or not actor.camera.current:
		hide()
		return
	var dial := Rect2()
	if _orders._touch_hint:
		var button: Button = game.touch.button(&"interact")
		if not button.is_visible_in_tree() or button.visual_state() != &"normal":
			hide()
			return
		dial = button.get_global_rect()
		for point: Vector2 in game.touch._contacts.values():
			if dial.grow(24.0).has_point(point):
				hide()
				return
	_elapsed += minf(delta / maxf(Engine.time_scale, 0.001), 0.075)
	var age := _elapsed - wait_seconds
	if age < 0.0 or age >= pulse_seconds:
		hide()
		return
	var prompt: Rect2 = hud.prompt_label.get_global_rect()
	var frame := int(age * 24.0)
	if not visible or frame != _frame or _prompt != prompt or _dial != dial:
		_frame = frame
		_prompt = prompt
		_dial = dial
		show()
		queue_redraw()


func _draw() -> void:
	var t := clampf((_elapsed - wait_seconds) / pulse_seconds, 0.0, 1.0)
	var wave := 0.5 + 0.5 * cos(t * TAU * 2.0)
	var tint := Ink.ICE.lerp(Ink.LIGHT, 1.0 - wave)
	tint.a = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.75, 1.0, t))
	var strokes := Ink.Batch.new()
	var half := _prompt.size.x * 0.5 + 7.0 + wave * 5.0
	for side: float in [-1.0, 1.0]:
		var edge := _prompt.get_center() + Vector2.RIGHT * side * half
		var tip := Vector2(6.0 * side, 0)
		var rise := Vector2(0, 11)
		strokes.stroke(PackedVector2Array([edge - tip - rise, edge - rise, edge + rise, edge - tip + rise]), tint, 2.5)
	if _dial.has_area():
		var radius := _dial.size.x * 0.5 + 4.0 + wave * 5.0
		for i in 4:
			var a := (float(i) + 0.5) * PI * 0.5
			strokes.arc(_dial.get_center(), radius, a - 0.46, a + 0.46, tint, 4.0)
	strokes.submit(self)
