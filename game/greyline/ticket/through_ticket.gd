extends Control
## A single outstanding checkpoint owns the screen. A decline is reversible,
## never a reason to start a second request or move the mission forward.

signal decided(allow: bool)
signal route_selected(choice: StringName)

const Policy = preload("res://game/greyline/ticket/access_policy.gd")
const Line = preload("res://game/greyline/through/grey_line.gd")
const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const UiKit = preload("res://ui/ui_kit.gd")

var policy: Policy = Policy.new()
var waiting: bool
var _chapter: int
var _previous: Control
var _serial: int
var _guard: float
var _tried: bool
var _choosing: bool
@onready var restart: Button = %Restart
@onready var proceed: Button = %Continue
@onready var leave: Button = %Leave


func _ready() -> void:
	PressSkin.fit(proceed, true)
	PressSkin.fit(leave)
	PressSkin.fit(restart)
	%Route.add_theme_font_override(&"font", UiKit.font("bold"))
	%Title.add_theme_font_override(&"font", UiKit.font("bold"))
	for label: Label in [%State, %Detail]:
		label.add_theme_font_override(&"font", UiKit.font("body"))
	proceed.pressed.connect(_retry)
	leave.pressed.connect(_back)
	restart.pressed.connect(_select.bind(&"start"))
	GameText.language_changed.connect(_refresh)
	resized.connect(_layout)


func _process(delta: float) -> void:
	if not visible or waiting or _guard <= 0.0:
		return
	_guard = maxf(0.0, _guard - delta / maxf(Engine.time_scale, 0.001))
	if _guard <= 0.0:
		_lock(false)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		_back()
	elif waiting or _guard > 0.0:
		get_viewport().set_input_as_handled()


func choose_foundry() -> StringName:
	if visible:
		return &"back"
	_present(2, true)
	_refresh()
	return await route_selected


func _select(choice: StringName) -> void:
	if not visible or not _choosing or _guard > 0.0 or waiting:
		return
	_close(choice != &"back")
	route_selected.emit(choice)


func _present(chapter: int, choosing: bool) -> void:
	_chapter = chapter
	_choosing = choosing
	restart.visible = choosing
	var actions: Array[Button] = [proceed]
	if choosing:
		actions.append(restart)
	actions.append(leave)
	for i in actions.size():
		var button: Button = actions[i]
		button.focus_next = button.get_path_to(actions[(i + 1) % actions.size()])
		button.focus_previous = button.get_path_to(actions[i - 1])
		button.focus_neighbor_top = button.focus_previous
		button.focus_neighbor_bottom = button.focus_next
	_serial += 1
	_tried = false
	_previous = get_viewport().gui_get_focus_owner()
	if is_instance_valid(_previous):
		_previous.release_focus()
	_guard = 0.22
	show()
	_layout()


func request(chapter: int) -> bool:
	if visible or chapter < 2 or chapter > Line.IDS.size():
		return false
	# Keep the normal editor preview. An injected test policy exercises the
	# exported checkpoint flow, including pending and denied results.
	if OS.has_feature("editor") and OS.is_debug_build() and policy.get_script() == Policy:
		return true
	_present(chapter, false)
	if not policy.rehearsal():
		var id: int = _serial
		if await _access():
			if not is_inside_tree() or id != _serial:
				return false
			_close(true)
			return true
		if not is_inside_tree() or id != _serial:
			return false
	_refresh()
	return await decided


func _access() -> bool:
	if waiting:
		return false
	waiting = true
	var id: int = _serial
	_refresh()
	var granted: bool = await policy.check(Line.chapter_name(_chapter))
	if not is_inside_tree() or id != _serial:
		return false
	_tried = true
	waiting = false
	_guard = 0.22
	if not granted:
		_refresh()
	return granted


func _retry() -> void:
	if not visible or waiting or _guard > 0.0:
		return
	if _choosing:
		_select(&"return")
		return
	if await _access():
		_close(true)
		decided.emit(true)


func _back() -> void:
	if not visible or waiting or _guard > 0.0:
		return
	if _choosing:
		_select(&"back")
		return
	_close(false)
	decided.emit(false)


func _close(granted: bool) -> void:
	_serial += 1
	waiting = false
	hide()
	if not granted and is_instance_valid(_previous) and _previous.is_visible_in_tree():
		_previous.grab_focus()
	_previous = null


func _layout() -> void:
	if not visible:
		return
	var safe: Vector4 = get_node("../../HudLayer/TouchControls").safe_insets()
	var room: float = size.x - safe.x - safe.z
	var half: int = floori(maxf(0.0, room - 800.0) / 2.0)
	$Inset.add_theme_constant_override(&"margin_left", half + ceili(safe.x) + 14)
	$Inset.add_theme_constant_override(&"margin_right", half + ceili(safe.z) + 14)
	$Inset.add_theme_constant_override(&"margin_top", ceili(safe.y))
	$Inset.add_theme_constant_override(&"margin_bottom", ceili(safe.w))
	$Inset/Center/Case/Ticket.custom_minimum_size.x = minf(650.0, maxf(290.0, room - 154.0))


func _refresh() -> void:
	if not visible:
		return
	layout_direction = LAYOUT_DIRECTION_RTL if GameText.language() == "ar" else LAYOUT_DIRECTION_LTR
	%Route.text = Line.badge(_chapter)
	if _choosing:
		%Title.text = GameText.text("ticket.resume.title", "Foundry checkpoint", {})
		%Detail.text = GameText.text("ticket.resume.location", "Both valves are shut. The train is waiting at the furnace.", {})
		%State.text = GameText.text("ticket.resume.hint", "Continue at the checkpoint or play the free opening again.", {})
		proceed.text = GameText.text("ticket.resume.here", "Continue at the furnace", {})
		restart.text = GameText.text("ticket.resume.again", "Restart this chapter", {})
		leave.text = GameText.text("ticket.back", "Go back", {})
		_lock(_guard > 0.0, false)
		return
	%Title.text = GameText.text("ticket.title", "Through ticket", {})
	(
			%Detail.text
	) = GameText.text(
			"ticket.detail",
			"The free ride ends at the furnace. Unlock the rest of Foundry and chapters 3–5.",
			{}
	)
	%State.text = GameText.text("ticket.waiting", "Checking access with GameWave…", {})
	if not waiting:
		if policy.rehearsal():
			%State.text = GameText.text("ticket.preview", "Offline preview. No charge.", {})
		elif _tried:
			(
					%State.text
			) = GameText.text(
					"ticket.closed",
					"Unlock the game in GameWave, then check access here.",
					{}
			)
	if _chapter == 2 and not waiting:
		%State.text += " " + GameText.text("ticket.held", "Both valves will stay closed.", {})
	proceed.text = GameText.text("ticket.check", "Check access", {})
	if policy.rehearsal():
		proceed.text = GameText.text("ticket.demo", "Continue preview", {})
	(
			leave.text
	) = (
			GameText.text("ticket.menu", "Return to menu", {}) if _chapter == 2
			else GameText.text("ticket.back", "Go back", {})
	)
	_lock(waiting or _guard > 0.0, false)


func _lock(value: bool, focus_first: bool = true) -> void:
	proceed.disabled = value
	leave.disabled = value
	restart.disabled = value
	if not value and focus_first:
		proceed.grab_focus()
