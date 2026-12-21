class_name TutorialCard
extends Control
## Optional first-run tutorial for chapter 1. Data-driven steps advance only from real player
## actions (movement/look, door, shot, reload, melee/kick, overclock) and never pause combat,
## touch gameplay resources or replace ObjectiveState. Completion/skip state lives on GameRoot
## for the current session only.

signal finished(skipped: bool)

const UiKit = preload("res://ui/ui_kit.gd")

## Short labels for key caps. The ids stay language-neutral in step data.
const KEY_FALLBACKS := {
	&"wasd": "WASD",
	&"mouse": "Mouse",
	&"lmb": "LMB",
	&"rmb": "RMB",
	&"e": "E",
	&"r": "R",
	&"f": "F",
	&"q": "Q",
	&"x": "X",
	&"stick": "Stick",
	&"drag": "Drag",
	&"interact": "Interact",
	&"fire": "Fire",
	&"aim": "Aim",
	&"reload": "Reload",
	&"melee": "Melee",
	&"kick": "Kick",
	&"overclock": "Berserk",
}

const STEPS: Array[Dictionary] = [
	{
		"id": &"move",
		"title": "Move / look",
		"action": "Take a few steps · turn the view",
		"body": "",
		"icon": &"move",
		"keys_pc": [&"wasd", &"mouse"],
		"keys_touch": [&"stick", &"drag"],
		"key": "tutorial.move",
	},
	{
		"id": &"door",
		"title": "Open the door",
		"action": "Follow the arrow to the door",
		"body": "Put the door marker in the crosshair",
		"icon": &"door",
		"keys_pc": [&"e"],
		"keys_touch": [&"interact"],
		"key": "tutorial.door",
	},
	{
		"id": &"fire",
		"title": "Shoot",
		"action": "Fire · aim",
		"body": "Hits freeze · blood splash",
		"icon": &"fire",
		"keys_pc": [&"lmb", &"rmb"],
		"keys_touch": [&"fire", &"aim"],
		"key": "tutorial.fire",
	},
	{
		"id": &"reload",
		"title": "Reload",
		"action": "Refill the magazine",
		"body": "+1 with a round chambered · slower when empty",
		"icon": &"reload",
		"keys_pc": [&"r"],
		"keys_touch": [&"reload"],
		"key": "tutorial.reload",
	},
	{
		"id": &"melee",
		"title": "Melee / kick",
		"action": "Swing the axe · kick",
		"body": "Close kills heal · execute the wounded",
		"icon": &"melee",
		"keys_pc": [&"f", &"q"],
		"keys_touch": [&"melee", &"kick"],
		"key": "tutorial.melee",
	},
	{
		"id": &"overclock",
		"title": "Berserk",
		"action": "Trigger overclock",
		"body": "Infinite ammo · double damage",
		"icon": &"overclock",
		"keys_pc": [&"x"],
		"keys_touch": [&"overclock"],
		"key": "tutorial.overclock",
	},
]

## Distance and view change required by the movement step.
@export var move_distance: float = 1.5
@export var look_degrees: float = 10.0
## How long one half of the movement step may stay satisfied before the card explains the
## missing half. This is guidance only: both real measurements are still required to advance.
@export var move_hint_delay: float = 1.1
## Short beat that keeps the completed step on screen before the next step replaces it.
@export var step_gap: float = 0.35
## Seconds after a swing starts to wait for a real hit before calling it a whiff.
@export var melee_hit_window: float = 0.45
## How long the completion/skip card stays before hiding.
@export var finish_hold: float = 2.2
@export var skip_hold: float = 0.6

var level: Node3D
var player: Node3D
var active: bool = false

var _index: int = -1
var _finished: bool = false
var _skipped: bool = false
var _hold_left: float = 0.0
var _last_position: Vector3
var _last_yaw: float = 0.0
var _last_pitch: float = 0.0
var _move_accum: float = 0.0
var _look_accum: float = 0.0
var _move_hint: StringName = &""
var _move_hint_wait: float = 0.0
var _door_hint_active: bool = false
var _gap_left: float = 0.0
var _completed_id: StringName = &""
var _aim_seen: bool = false
var _fire_seen: bool = false
var _reload_weapon: StringName = &""
var _reload_busy: bool = false
var _melee_pending: bool = false
var _melee_window_left: float = 0.0
var _goal_text: String = ""

@onready var card: PanelContainer = %Card
@onready var step_label: Label = %StepLabel
@onready var title_label: Label = %TitleLabel
@onready var action_label: Label = %ActionLabel
@onready var body_label: Label = %BodyLabel
@onready var goal_label: Label = %GoalLabel
@onready var hint_label: Label = %HintLabel
@onready var hint_row: HBoxContainer = %HintRow
@onready var hint_icon: HintIcon = %HintIcon
@onready var step_icon: HintIcon = %StepIcon
@onready var icon_frame: PanelContainer = %IconFrame
@onready var key_row: HBoxContainer = %KeyRow
@onready var key1: PanelContainer = %Key1
@onready var key2: PanelContainer = %Key2
@onready var key3: PanelContainer = %Key3
@onready var progress: ProgressBar = %Progress
@onready var skip_button: Button = %SkipButton
@onready var card_body: VBoxContainer = $Card/Body
@onready var header_row: HBoxContainer = $Card/Body/Header
@onready var main_row: HBoxContainer = $Card/Body/Main
@onready var text_box: VBoxContainer = $Card/Body/Main/Text

var _keycaps: Array[PanelContainer] = []
var _compact_layout: bool = false
var _touch_layout: bool = false


func _ready() -> void:
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	skip_button.focus_mode = Control.FOCUS_NONE
	skip_button.pressed.connect(skip)
	_keycaps = [key1, key2, key3]
	_style_card()
	_style_keycaps()
	hint_icon.kind = &"warning"
	hint_icon.tint = HintIcon.DANGER
	hint_label.add_theme_color_override("font_color", HintIcon.DANGER)
	CombatEvents.door_opened.connect(_on_door_opened)
	CombatEvents.weapon_fired.connect(_on_weapon_fired)
	CombatEvents.reload_started.connect(_on_reload_started)
	CombatEvents.reload_finished.connect(_on_reload_finished)
	CombatEvents.weapon_switched.connect(_on_weapon_switched)
	CombatEvents.melee_swung.connect(_on_melee_swung)
	CombatEvents.kicked.connect(_on_kicked)
	CombatEvents.hit_landed.connect(_on_hit_landed)
	CombatEvents.execution_started.connect(_on_execution_started)
	CombatEvents.overclock_started.connect(_on_overclock_started)
	get_viewport().size_changed.connect(_update_layout)
	card.hide()
	_set_utility_yield(false)
	_update_layout()


func setup(new_level: Node3D, new_player: Node3D) -> void:
	level = new_level
	player = new_player
	_reset_measure()


## Show step 1. GameRoot decides whether this run should teach.
func start() -> void:
	if player == null or not is_instance_valid(player):
		return
	active = true
	_finished = false
	_skipped = false
	_hold_left = 0.0
	_gap_left = 0.0
	_completed_id = &""
	_index = 0
	_clear_door_hint()
	_reset_measure()
	card.show()
	skip_button.show()
	_show_step()


## Hide and stop listening to steps (chapter change, menu, restart without teaching).
func stop() -> void:
	active = false
	_index = -1
	_hold_left = 0.0
	_gap_left = 0.0
	_completed_id = &""
	_clear_door_hint()
	_set_goal("")
	card.hide()
	_set_utility_yield(false)


func skip() -> void:
	if not active:
		return
	_end(true)


func is_active() -> bool:
	return active


func card_visible() -> bool:
	return card.visible


func step_index() -> int:
	return _index


func step_count() -> int:
	return STEPS.size()


func step_id() -> StringName:
	return STEPS[_index].id if _index >= 0 and _index < STEPS.size() else &""


func title_text() -> String:
	return title_label.text


func body_text() -> String:
	return body_label.text


func progress_value() -> float:
	return progress.value


func goal_text() -> String:
	return goal_label.text if goal_label.visible else ""


func goal_visible() -> bool:
	return goal_label.is_visible_in_tree()


func gap_active() -> bool:
	return _gap_left > 0.0


func completed_step_id() -> StringName:
	return _completed_id


func skip_button_node() -> Button:
	return skip_button


func card_rect() -> Rect2:
	return card.get_global_rect()


func skipped() -> bool:
	return _skipped


func finished_once() -> bool:
	return _finished


func hint_text() -> String:
	return hint_label.text


func hint_visible() -> bool:
	return hint_label.is_visible_in_tree()


## Current movement recovery hint, or an empty id when the step has both halves or no hint.
func move_hint_id() -> StringName:
	return _move_hint


func move_hint_active() -> bool:
	return not _move_hint.is_empty()


func hint_icon_kind() -> StringName:
	return hint_icon.kind


func step_icon_kind() -> StringName:
	return step_icon.kind


func key_texts() -> Array[String]:
	var texts: Array[String] = []
	for cap in _keycaps:
		if cap.visible:
			var label := cap.get_child(0) as Label
			texts.append(label.text)
	return texts


func hint_icon_visible() -> bool:
	return hint_icon.is_visible_in_tree()


func door_hint_active() -> bool:
	return _door_hint_active


func _reset_measure() -> void:
	_move_accum = 0.0
	_look_accum = 0.0
	_move_hint_wait = 0.0
	_clear_move_hint()
	if player != null and is_instance_valid(player):
		_last_position = player.global_position
		_last_yaw = player.rotation.y
		_last_pitch = float(player.get(&"pitch"))


func _process(delta: float) -> void:
	if _hold_left > 0.0:
		_hold_left -= delta
		if _hold_left <= 0.0:
			card.hide()
			_set_utility_yield(false)
	if _gap_left > 0.0:
		_gap_left -= delta
		if _gap_left <= 0.0:
			_gap_left = 0.0
			_show_pending_step()
	if not active or player == null or not is_instance_valid(player):
		return
	match step_id():
		&"move":
			_measure_movement()
			var moved: bool = _move_accum >= move_distance
			var looked: bool = _look_accum >= deg_to_rad(look_degrees)
			if moved and looked:
				_clear_move_hint()
				_next()
			else:
				_update_move_recovery(moved, looked, delta)
		&"fire":
			_update_fire_goal()
		&"melee":
			_update_melee_window(delta)


func _measure_movement() -> void:
	var now := player.global_position
	var delta_flat := Vector2(now.x - _last_position.x, now.z - _last_position.z)
	_move_accum += delta_flat.length()
	_last_position = now
	var yaw: float = player.rotation.y
	var pitch: float = float(player.get(&"pitch"))
	_look_accum += absf(angle_difference(_last_yaw, yaw)) + absf(pitch - _last_pitch)
	_last_yaw = yaw
	_last_pitch = pitch


## When the player has clearly done one half of "walk + look", say which half is still missing.
## The hint appears after a short delay, uses a glyph instead of a wall of text, and clears when
## the missing half is satisfied or the player stops. It never advances the step.
func _update_move_recovery(moved: bool, looked: bool, delta: float) -> void:
	var want: StringName = &""
	if looked and not moved:
		want = &"need_move"
	elif moved and not looked:
		want = &"need_look"
	if want.is_empty():
		_move_hint_wait = 0.0
		_clear_move_hint()
		return
	if _move_hint == want:
		return
	if not _move_hint.is_empty():
		_clear_move_hint()
	_move_hint_wait += delta
	if _move_hint_wait < move_hint_delay:
		return
	_move_hint_wait = 0.0
	_show_move_hint(want)


func _show_move_hint(mode: StringName) -> void:
	_move_hint = mode
	var touch := _is_touch_layout()
	if mode == &"need_look":
		hint_icon.set_kind(&"look")
		hint_label.text = GameText.text(
			"tutorial.move.hint.need_look.touch" if touch else "tutorial.move.hint.need_look",
			"Moved · swipe to look around" if touch else "Moved · use the mouse to look around",
			{},
		)
	else:
		hint_icon.set_kind(&"move")
		hint_label.text = GameText.text(
			"tutorial.move.hint.need_move.touch" if touch else "tutorial.move.hint.need_move",
			"Turned · move the left stick" if touch else "Turned · use WASD to move",
			{},
		)
	hint_icon.set_tint(HintIcon.CYAN)
	hint_label.add_theme_color_override("font_color", HintIcon.CYAN)
	hint_row.visible = true
	_update_layout()


## Clear only the movement guidance; a refused door keeps its own danger hint.
func _clear_move_hint() -> void:
	if _move_hint.is_empty():
		return
	_move_hint = &""
	_move_hint_wait = 0.0
	if not _door_hint_active:
		hint_label.text = ""
		hint_icon.set_kind(&"warning")
		hint_icon.set_tint(HintIcon.DANGER)
		hint_label.add_theme_color_override("font_color", HintIcon.DANGER)
	if is_node_ready():
		_update_layout()


func _show_step() -> void:
	_clear_door_hint()
	_clear_move_hint()
	_reset_step_state()
	var step: Dictionary = STEPS[_index]
	step_label.text = GameText.text("tutorial.step", "Tutorial {current}/{total}", {
		"current": _index + 1,
		"total": STEPS.size(),
	})
	title_label.text = GameText.text(String(step.key) + ".title", String(step.title), {})
	action_label.text = GameText.text(String(step.key) + ".action", String(step.action), {})
	body_label.text = GameText.text(String(step.key) + ".body", String(step.body), {})
	body_label.visible = not body_label.text.is_empty()
	step_icon.set_kind(step.icon)
	step_icon.set_tint(HintIcon.CYAN)
	_set_keys(step.keys_touch if _is_touch_layout() else step.keys_pc)
	hint_label.text = GameText.text("tutorial.skip_hint", "Press T or the button on the right to skip", {})
	progress.max_value = STEPS.size()
	progress.value = _index + 1
	skip_button.text = GameText.text("tutorial.skip", "Skip (T)", {})
	skip_button.show()
	_set_goal(_initial_goal(step.id))
	_update_layout()


func _reset_step_state() -> void:
	_aim_seen = false
	_fire_seen = false
	_reload_weapon = &""
	_reload_busy = false
	_melee_pending = false
	_melee_window_left = 0.0
	_set_goal("")


func _initial_goal(id: StringName) -> String:
	match id:
		&"fire":
			return _fire_goal_text()
		&"reload":
			return GameText.text("tutorial.reload.goal", "Press {key} · only counts once the reload finishes", {
				"key": _action_key_label(&"reload"),
			})
		&"melee":
			return _melee_goal_text()
	return ""


func _fire_goal_text() -> String:
	return GameText.text("tutorial.fire.goal", "Aim {aim} · fire {fire}", {
		"aim": "✓" if _aim_seen else "○",
		"fire": "✓" if _fire_seen else "○",
	})


func _melee_goal_text() -> String:
	if _is_touch_layout():
		return GameText.text("tutorial.melee.goal.touch", "Melee / kick · get close and connect", {})
	return GameText.text("tutorial.melee.goal", "{melee} axe / {kick} kick · must connect", {
		"melee": _action_key_label(&"melee"),
		"kick": _action_key_label(&"kick"),
	})


func _key_label(id: StringName) -> String:
	if id == &"execution":
		return GameText.text("field.execute_button", "Finish", {})
	if id in [&"wasd", &"e", &"r", &"f", &"q", &"x"]:
		return KEY_FALLBACKS[id]
	return GameText.text("key." + String(id), String(KEY_FALLBACKS.get(id, String(id))), {})


## Physical keys on desktop, touch action names on the touch layout.
func _action_key_label(action: StringName) -> String:
	if _is_touch_layout():
		return _key_label(action)
	match action:
		&"aim":
			return _key_label(&"rmb")
		&"reload":
			return _key_label(&"r")
		&"melee":
			return _key_label(&"f")
		&"kick":
			return _key_label(&"q")
	return _key_label(action)


func _set_goal(text: String) -> void:
	if text == _goal_text:
		return
	_goal_text = text
	goal_label.text = text
	goal_label.visible = not text.is_empty()
	if is_node_ready():
		_update_layout()


func _set_keys(ids: Array) -> void:
	for i in _keycaps.size():
		var cap := _keycaps[i]
		if i >= ids.size():
			cap.hide()
			continue
		var id: StringName = ids[i]
		var label := cap.get_child(0) as Label
		label.text = _key_label(id)
		cap.show()
	key_row.visible = not ids.is_empty()


## Large touch screens use the touch wording; desktop keeps keyboard/mouse wording.
func _is_touch_layout() -> bool:
	var hud := get_node_or_null("../../HudLayer/Hud")
	if hud != null and hud.has_method(&"is_touch_mode") and bool(hud.call(&"is_touch_mode")):
		return true
	if DisplayServer.is_touchscreen_available() or OS.has_feature("mobile"):
		return true
	var view := get_viewport_rect().size
	return view.y < 500.0 and view.x / maxf(view.y, 1.0) >= 1.9


func _next() -> void:
	if _gap_left > 0.0 or not active:
		return
	if _index + 1 >= STEPS.size():
		# The last step's completion card is its own feedback; do not split it into two beats.
		_end(false)
		return
	_completed_id = STEPS[_index].id
	_show_step_done()
	if step_gap <= 0.0:
		_show_pending_step()
		return
	_gap_left = step_gap


## Keep the learned step readable for a beat so the next step does not erase its feedback.
func _show_step_done() -> void:
	_clear_door_hint()
	skip_button.hide()
	step_label.text = "✓"
	_set_goal(GameText.text("tutorial.step_done", "✓ Done: {title}", {
		"title": title_label.text,
	}))
	_update_layout()


func _show_pending_step() -> void:
	_completed_id = &""
	_index += 1
	_reset_measure()
	if _index >= STEPS.size():
		_end(false)
		return
	_show_step()


func _end(was_skipped: bool) -> void:
	active = false
	_finished = true
	_skipped = was_skipped
	_gap_left = 0.0
	_completed_id = &""
	_hold_left = skip_hold if was_skipped else finish_hold
	_clear_door_hint()
	_set_goal("")
	step_label.text = GameText.text("tutorial.done_step", "Tutorial complete", {})
	title_label.text = GameText.text("tutorial.skipped.title" if was_skipped else "tutorial.done.title",
		"Tutorial skipped" if was_skipped else "Tutorial complete", {})
	body_label.text = GameText.text("tutorial.skipped.body" if was_skipped else "tutorial.done.body",
		"Your main objective stays on screen." if was_skipped
		else "Back to the main objective. Follow the arrow.", {})
	body_label.visible = true
	action_label.text = ""
	hint_label.text = ""
	key_row.hide()
	progress.value = STEPS.size()
	skip_button.hide()
	card.show()
	finished.emit(was_skipped)


func _input(event: InputEvent) -> void:
	if not active or step_id() != &"door":
		return
	if event.is_echo() or not event.is_action_pressed("interact"):
		return
	# Observe only: the input layer still consumes the action and writes the player intent.
	# Let this input resolve before deciding whether the door stayed shut.
	_check_door_after_input.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if not active or not event.is_action_pressed("tutorial_skip"):
		return
	skip()
	get_viewport().set_input_as_handled()


func _update_layout() -> void:
	var view := get_viewport_rect().size
	var compact := view.y < 500.0
	var touch := _is_touch_layout()
	if compact != _compact_layout or touch != _touch_layout:
		_compact_layout = compact
		_touch_layout = touch
		_apply_typography()
	# A short canvas has no free corner beside the utility strip; let the battery and cooldown
	# icons wait while the teaching card occupies that band.
	_set_utility_yield(compact and card.visible)
	var compact_warning := compact and _door_hint_active
	# Compact canvases keep the card in the free top-left band: above the utility strip,
	# left of the hanging portrait and clear of the centred crosshair.
	var width: float = minf(view.x * 0.40, 336.0) if compact \
		else (minf(view.x - 40.0, 660.0) if touch else minf(view.x - 40.0, 600.0))
	hint_row.visible = _door_hint_active or not _move_hint.is_empty()
	goal_label.visible = not _goal_text.is_empty()
	body_label.visible = not body_label.text.is_empty() and not compact_warning
	if compact:
		card.anchor_left = 0.0
		card.anchor_right = 0.0
		card.offset_left = 12.0
		card.offset_right = 12.0 + width
		card.offset_top = 66.0
		card.offset_bottom = 66.0
	else:
		card.anchor_left = 0.5
		card.anchor_right = 0.5
		card.offset_left = -width * 0.5
		card.offset_right = width * 0.5
		card.offset_top = 72.0 if touch else 76.0
		card.offset_bottom = card.offset_top
	body_label.custom_minimum_size.x = maxf(width - 28.0, 240.0)
	hint_label.custom_minimum_size.x = maxf(width - 64.0, 200.0)
	card.custom_minimum_size.x = width


func _set_utility_yield(hidden: bool) -> void:
	var hud := get_node_or_null("../../HudLayer/Hud")
	if hud != null and hud.has_method(&"set_compact_teaching"):
		hud.call(&"set_compact_teaching", hidden)


## Short canvases shrink rows to fit the free band; touch canvases get larger type instead.
func _apply_typography() -> void:
	var step_size: int = 14
	var title_size: int = 18
	var action_size: int = 14
	var body_size: int = 14
	var goal_size: int = 14
	var hint_size: int = 14
	var key_size: int = 14
	var key_height: int = 26
	var icon_frame_size: float = 44.0
	var icon_size: float = 32.0
	var skip_width: float = 96.0
	var skip_height: float = 44.0
	var box_separation: int = 3
	var header_separation: int = 6
	var main_separation: int = 10
	var text_separation: int = 2
	var margin_x: int = 12
	var margin_y: int = 6
	if not _compact_layout and _touch_layout:
		step_size = 18
		title_size = 32
		action_size = 24
		body_size = 20
		goal_size = 20
		hint_size = 20
		key_size = 19
		key_height = 36
		icon_frame_size = 76.0
		icon_size = 56.0
		skip_width = 120.0
		skip_height = 50.0
		box_separation = 6
		header_separation = 10
		main_separation = 16
		text_separation = 4
		margin_x = 16
		margin_y = 12
	elif not _compact_layout:
		step_size = 17
		title_size = 26
		action_size = 21
		body_size = 17
		goal_size = 16
		hint_size = 17
		key_size = 17
		key_height = 32
		icon_frame_size = 64.0
		icon_size = 44.0
		skip_width = 108.0
		margin_x = 14
		margin_y = 10
	step_label.add_theme_font_size_override("font_size", step_size)
	title_label.add_theme_font_size_override("font_size", title_size)
	action_label.add_theme_font_size_override("font_size", action_size)
	body_label.add_theme_font_size_override("font_size", body_size)
	hint_label.add_theme_font_size_override("font_size", hint_size)
	goal_label.add_theme_font_size_override("font_size", goal_size)
	for cap in _keycaps:
		var label := cap.get_child(0) as Label
		label.add_theme_font_size_override("font_size", key_size)
		cap.custom_minimum_size = Vector2(0, key_height)
	icon_frame.custom_minimum_size = Vector2(icon_frame_size, icon_frame_size)
	step_icon.custom_minimum_size = Vector2(icon_size, icon_size)
	skip_button.custom_minimum_size = Vector2(skip_width, skip_height)
	progress.visible = not _compact_layout and not _touch_layout
	card_body.add_theme_constant_override("separation", box_separation)
	header_row.add_theme_constant_override("separation", header_separation)
	main_row.add_theme_constant_override("separation", main_separation)
	text_box.add_theme_constant_override("separation", text_separation)
	var style := card.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null:
		style.content_margin_left = margin_x
		style.content_margin_right = margin_x
		style.content_margin_top = margin_y
		style.content_margin_bottom = margin_y


func _style_card() -> void:
	var style := UiKit.surface("surface", 4.0, 0.0)
	style.face_top = Color("#0a171ceb")
	style.face_bottom = Color("#050d11f2")
	style.side_color = Color("#0b2228")
	style.outline_color = Color("#2d7b87")
	style.outline_width = 1.0
	style.depth = 1.0
	style.highlight_color = Color(0.45, 0.92, 1.0, 0.06)
	style.shadow_color = Color(0, 0, 0, 0.38)
	style.shadow_size = 6.0
	style.shadow_offset = Vector2(0, 3)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	card.add_theme_stylebox_override("panel", style)
	var frame_style := UiKit.surface("surface", 3.0, 0.0)
	frame_style.face_top = Color("#081419")
	frame_style.face_bottom = Color("#041014")
	frame_style.side_color = Color("#06181d")
	frame_style.outline_color = Color("#256a75")
	frame_style.outline_width = 1.0
	frame_style.depth = 0.0
	frame_style.shadow_color = Color(0, 0, 0, 0)
	frame_style.content_margin_left = 8
	frame_style.content_margin_right = 8
	frame_style.content_margin_top = 8
	frame_style.content_margin_bottom = 8
	icon_frame.add_theme_stylebox_override("panel", frame_style)
	step_label.add_theme_color_override("font_color", Color("#5faeba"))
	title_label.add_theme_color_override("font_color", Color("#e4f8fa"))
	action_label.add_theme_color_override("font_color", Color("#82d7e1"))
	body_label.add_theme_color_override("font_color", Color("#9fb9bf"))
	goal_label.add_theme_color_override("font_color", Color("#7fe3cf"))
	var progress_bg := StyleBoxFlat.new()
	progress_bg.bg_color = Color("#0b2026")
	progress.add_theme_stylebox_override("background", progress_bg)
	var progress_fill := StyleBoxFlat.new()
	progress_fill.bg_color = Color("#4aa9b7")
	progress.add_theme_stylebox_override("fill", progress_fill)
	var normal := UiKit.surface("surface", 3.0, 0.0)
	normal.face_top = Color("#0b1b21")
	normal.face_bottom = Color("#071116")
	normal.side_color = Color("#0a2228")
	normal.outline_color = Color("#2b6a75")
	normal.outline_width = 1.0
	normal.depth = 0.0
	normal.shadow_color = Color(0, 0, 0, 0)
	skip_button.add_theme_stylebox_override("normal", normal)
	var hover := UiKit.surface("surface", 3.0, 0.0)
	hover.face_top = Color("#10262d")
	hover.face_bottom = Color("#09171c")
	hover.side_color = Color("#0a2228")
	hover.outline_color = Color("#2b6a75")
	hover.outline_width = 1.0
	hover.depth = 0.0
	hover.shadow_color = Color(0, 0, 0, 0)
	skip_button.add_theme_stylebox_override("hover", hover)
	skip_button.add_theme_color_override("font_color", Color("#c9eff3"))


func _style_keycaps() -> void:
	for cap in _keycaps:
		var style := UiKit.surface("surface", 3.0, 0.0)
		style.face_top = Color("#0b1c22")
		style.face_bottom = Color("#071217")
		style.side_color = Color("#0a2329")
		style.outline_color = Color("#2b6a75")
		style.outline_width = 1.0
		style.depth = 0.0
		style.highlight_color = Color(0.4, 0.9, 1.0, 0.05)
		style.shadow_color = Color(0, 0, 0, 0)
		style.content_margin_left = 9
		style.content_margin_right = 9
		style.content_margin_top = 3
		style.content_margin_bottom = 3
		cap.add_theme_stylebox_override("panel", style)
		var label := cap.get_child(0) as Label
		label.add_theme_color_override("font_color", HintIcon.INK)
		label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))


func _check_door_after_input() -> void:
	await get_tree().physics_frame
	if not active or step_id() != &"door":
		return
	_show_door_hint()


func _show_door_hint() -> void:
	if _door_hint_active:
		return
	hint_icon.set_kind(&"warning")
	hint_icon.set_tint(HintIcon.DANGER)
	hint_label.add_theme_color_override("font_color", HintIcon.DANGER)
	_show_step_hint(GameText.text(
		"tutorial.door.hint",
		"Not lined up yet · follow the arrow and try again",
		{},
	))


## Recoverable guidance in the warning row. Replaces any earlier warning on this step.
func _show_step_hint(text: String) -> void:
	_door_hint_active = true
	hint_label.text = text
	_update_layout()


func _clear_door_hint() -> void:
	if not _door_hint_active:
		return
	_door_hint_active = false
	hint_label.text = ""
	_update_layout()


func _on_door_opened(_door: Node3D) -> void:
	_advance_for(&"door")


func _on_weapon_fired(_weapon_id: StringName, _muzzle: Transform3D) -> void:
	if not active or _gap_left > 0.0:
		return
	if step_id() == &"fire":
		_fire_seen = true
		if _aim_seen:
			_next()
			return
		_set_goal(_fire_goal_text())
		_show_step_hint(GameText.text("tutorial.fire.hint.aim", "Hold {key} to aim first", {
			"key": _action_key_label(&"aim"),
		}))
	elif step_id() == &"reload" and _reload_busy:
		_interrupt_reload()


func _on_reload_started(weapon_id: StringName, _empty: bool) -> void:
	if not active or _gap_left > 0.0 or step_id() != &"reload" or not _is_firearm_reload(weapon_id):
		return
	_reload_weapon = weapon_id
	_reload_busy = true
	_clear_door_hint()
	_set_goal(GameText.text("tutorial.reload.busy", "Reloading… only counts once finished", {}))


func _on_reload_finished(weapon_id: StringName) -> void:
	if not active or _gap_left > 0.0 or step_id() != &"reload" or not _is_firearm_reload(weapon_id):
		return
	if not _reload_busy or weapon_id != _reload_weapon:
		_show_step_hint(GameText.text("tutorial.reload.hint.weapon", "Finish the reload on the same weapon", {}))
		return
	_reload_busy = false
	_reload_weapon = &""
	_clear_door_hint()
	_next()


## Axe calibration shares the reload events, but it is not the firearm lesson.
func _is_firearm_reload(weapon_id: StringName) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var weapons: WeaponSystem = player.get("weapons") as WeaponSystem
	if weapons == null:
		return false
	if weapons.current != null and weapons.current.id == weapon_id:
		return weapons.current.kind == WeaponData.Kind.FIREARM
	for data in weapons.loadout:
		if data != null and data.id == weapon_id:
			return data.kind == WeaponData.Kind.FIREARM
	for data in weapons.catalog:
		if data != null and data.id == weapon_id:
			return data.kind == WeaponData.Kind.FIREARM
	return weapons.overclock_melee != null and weapons.overclock_melee.id == weapon_id and weapons.overclock_melee.kind == WeaponData.Kind.FIREARM


func _on_weapon_switched(weapon_id: StringName) -> void:
	if not active or _gap_left > 0.0 or step_id() != &"reload" or not _reload_busy:
		return
	if weapon_id != _reload_weapon:
		_interrupt_reload()


func _on_melee_swung(_weapon_id: StringName) -> void:
	if active and _gap_left <= 0.0 and step_id() == &"reload" and _reload_busy:
		_interrupt_reload()
		return
	if not active or _gap_left > 0.0 or step_id() != &"melee":
		return
	_melee_pending = true
	_melee_window_left = melee_hit_window
	_set_goal(_melee_goal_text())


func _on_kicked(hit: bool) -> void:
	if active and _gap_left <= 0.0 and step_id() == &"reload" and _reload_busy:
		_interrupt_reload()
		return
	if not active or _gap_left > 0.0 or step_id() != &"melee":
		return
	_melee_pending = false
	if hit:
		_clear_door_hint()
		_next()
		return
	_show_step_hint(GameText.text("tutorial.melee.hint.kick", "Missed kick · get close, then press {key}", {
		"key": _action_key_label(&"kick"),
	}))


func _on_hit_landed(info: HitInfo) -> void:
	if not active or _gap_left > 0.0 or step_id() != &"melee" or info == null:
		return
	if info.attacker == player and info.is_melee:
		_melee_pending = false
		_clear_door_hint()
		_next()


func _on_execution_started(_enemy: Node3D) -> void:
	if active and _gap_left <= 0.0 and step_id() == &"reload" and _reload_busy:
		_interrupt_reload()


func _on_overclock_started() -> void:
	if active and _gap_left <= 0.0 and step_id() == &"reload" and _reload_busy:
		_reload_busy = false
		_reload_weapon = &""
		_show_step_hint(GameText.text("tutorial.reload.overclock", "No reloads while berserk · press {key} afterwards", {
			"key": _action_key_label(&"reload"),
		}))
		return
	_advance_for(&"overclock")


func _advance_for(id: StringName) -> void:
	if not active or _gap_left > 0.0 or _index < 0 or _index >= STEPS.size():
		return
	if STEPS[_index].id == id:
		_next()


## Real aim state: the intent asks for it, the weapon can aim, and the camera blend has settled.
func _aim_ready() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var intent: Object = player.get("intent")
	if intent == null or not bool(intent.get("aim")):
		return false
	var weapons: Node = player.get("weapons") as Node
	if weapons == null:
		return false
	var data: Resource = weapons.get("current") as Resource
	if data == null or int(data.get("kind")) != int(WeaponData.Kind.FIREARM):
		return false
	var camera: Node = player.get("camera") as Node
	return camera != null and float(camera.call(&"aim_amount")) >= 0.6


func _update_fire_goal() -> void:
	if not _aim_seen and _aim_ready():
		_aim_seen = true
		_clear_door_hint()
		_set_goal(_fire_goal_text())
		if _fire_seen:
			_next()


func _update_melee_window(delta: float) -> void:
	if not _melee_pending:
		return
	_melee_window_left -= delta
	if _melee_window_left > 0.0:
		return
	_melee_pending = false
	_show_step_hint(GameText.text("tutorial.melee.hint", "Missed · get close, then press {key}", {
		"key": _action_key_label(&"melee"),
	}))


func _interrupt_reload() -> void:
	_reload_busy = false
	_reload_weapon = &""
	_show_step_hint(GameText.text("tutorial.reload.hint", "Reload interrupted · press {key} to try again", {
		"key": _action_key_label(&"reload"),
	}))
	_set_goal(_initial_goal(&"reload"))
