extends Control
## A single outstanding checkpoint owns the screen. A decline is reversible,
## never a reason to start a second request or move the mission forward.

signal decided(allow: bool)
signal route_selected(choice: StringName)

const Policy = preload("res://game/greyline/ticket/access_policy.gd")
const EditorPreview = preload("res://game/greyline/ticket/editor_preview.gd")
const Line = preload("res://game/greyline/through/grey_line.gd")
const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const UiKit = preload("res://ui/ui_kit.gd")

var policy: Policy = Policy.new()
var observer: Node
var _check_origin := "first"
var waiting: bool
var _chapter: int
var _previous: Control
var _serial: int
var _guard: float
var _tried: bool
var _choosing: bool
var _plus_status: String = ""
var _plus_in_flight: bool = false
@onready var plus: Button = %Plus
@onready var restart: Button = %Restart
@onready var proceed: Button = %Continue
@onready var leave: Button = %Leave


func _ready() -> void:
	PressSkin.fit(proceed, true)
	PressSkin.fit(plus)
	PressSkin.fit(leave)
	PressSkin.fit(restart)
	%Route.add_theme_font_override(&"font", UiKit.font("bold"))
	%Title.add_theme_font_override(&"font", UiKit.font("bold"))
	for label: Label in [%State, %Detail, %Echo]:
		label.add_theme_font_override(&"font", UiKit.font("body"))
	proceed.pressed.connect(_retry)
	plus.pressed.connect(_open_plus)
	leave.pressed.connect(_back)
	restart.pressed.connect(_select.bind(&"start"))
	GameText.language_changed.connect(_refresh)
	resized.connect(_layout)
	var frame_source: Node = get_node_or_null("../../HudLayer/TouchControls")
	if frame_source != null and frame_source.has_signal(&"safe_frame_changed"):
		frame_source.connect(&"safe_frame_changed", _layout, CONNECT_DEFERRED)
	%Echo.text = ""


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
	plus.hide()
	if _plus_status != "pending":
		_plus_status = ""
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
	if policy.get_script() == Policy and EditorPreview.allowed():
		if observer != null:
			observer.gate(chapter, "preview")
		return true
	_present(chapter, false)
	_check_origin = "first"
	if observer != null:
		observer.gate(chapter, "present")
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
	if observer != null:
		observer.gate(_chapter, "approved" if granted else "unresolved", _check_origin)
	waiting = false
	_guard = 0.22
	if not granted:
		_refresh()
	return granted


func _open_plus() -> void:
	# Do not turn a controller release, a replay, a retry or a checkpoint
	# failure into a subscription request. Only this named button opens it.
	if not plus.is_visible_in_tree() or plus.disabled or waiting or _guard > 0.0 or _choosing:
		return
	var id: int = _serial
	waiting = true
	_plus_in_flight = true
	_refresh()
	var answer: String = await policy.request_plus()
	if not is_inside_tree() or _serial != id:
		return
	_plus_in_flight = false
	waiting = false
	_guard = 0.22
	_plus_status = answer
	if answer in ["success", "already_member"]:
		_check_origin = "recheck"
		# A Plus result by itself never moves a checkpoint. A new policy
		# decision may still refuse the game, including after account change.
		if await _access():
			_close(true)
			decided.emit(true)
		return
	_refresh()


func _retry() -> void:
	if not visible or waiting or _guard > 0.0:
		return
	if _choosing:
		_select(&"return")
		return
	_check_origin = "retry"
	if await _access():
		_close(true)
		decided.emit(true)


func _back() -> void:
	if not visible or waiting or _guard > 0.0:
		return
	if _choosing:
		_select(&"back")
		return
	if observer != null:
		observer.gate(_chapter, "back", _check_origin)
	_close(false)
	decided.emit(false)


func _close(granted: bool) -> void:
	_serial += 1
	waiting = false
	_plus_in_flight = false
	hide()
	if not granted and is_instance_valid(_previous) and _previous.is_visible_in_tree():
		_previous.grab_focus()
	_previous = null


func _layout() -> void:
	if not visible:
		return
	var safe: Vector4 = get_node("../../HudLayer/TouchControls").safe_insets()
	var room: float = size.x - safe.x - safe.z
	var half: int = floori(maxf(0.0, room - 1120.0) / 2.0)
	$Inset.add_theme_constant_override(&"margin_left", half + ceili(safe.x) + 14)
	$Inset.add_theme_constant_override(&"margin_right", half + ceili(safe.z) + 14)
	$Inset.add_theme_constant_override(&"margin_top", ceili(safe.y))
	$Inset.add_theme_constant_override(&"margin_bottom", ceili(safe.w))
	var art: float = clampf(room * 0.285, 220.0, 336.0)
	%Portrait.visible = room >= 870.0
	%Portrait.custom_minimum_size.x = art
	var reserved: float = (art + 34.0) if %Portrait.visible else 0.0
	%Ticket.custom_minimum_size.x = clampf(room - 160.0 - reserved, 306.0, 570.0)
	var short: bool = size.y - safe.y - safe.w < 674.0 or room < 1000.0 or GameText.language() == "ko"
	%Ticket.add_theme_constant_override(&"separation", 4 if short else 7)
	%Title.add_theme_font_size_override(&"font_size", 34 if short else 41)
	%State.add_theme_font_size_override(&"font_size", 20 if short else 22)
	%Detail.add_theme_font_size_override(&"font_size", 23 if short else 26)
	for item: Button in [proceed, restart, plus, leave]:
		item.custom_minimum_size.y = 71.0 if short else 82.0
		item.add_theme_font_size_override(&"font_size", 24 if short else 27)


func _actions() -> void:
	var buttons: Array[Button] = []
	for button: Button in [plus, proceed, restart, leave]:
		if button.visible:
			buttons.append(button)
	for i: int in buttons.size():
		var button: Button = buttons[i]
		button.focus_next = button.get_path_to(buttons[(i + 1) % buttons.size()])
		button.focus_previous = button.get_path_to(buttons[i - 1])
		button.focus_neighbor_top = button.focus_previous
		button.focus_neighbor_bottom = button.focus_next


func _refresh() -> void:
	if not visible:
		return
	layout_direction = LAYOUT_DIRECTION_RTL if GameText.language() == "ar" else LAYOUT_DIRECTION_LTR
	_layout()
	%Route.text = Line.badge(_chapter)
	%Echo.text = "“%s”" % GameText.text("train.line.correction", "Forty-eight! You forgot to count Seven.", {})
	plus.visible = (
			not _choosing and not waiting and not policy.rehearsal()
			and _plus_status not in ["pending", "already_member", "success", "unavailable", "country_not_supported"]
			and policy.has_method(&"offers_plus") and policy.offers_plus()
	)
	plus.text = GameText.text("ticket.plus", "View GameWave Plus", {})
	_actions()
	if _choosing:
		%Title.text = GameText.text("ticket.resume.title", "Foundry checkpoint", {})
		%Detail.text = GameText.text("ticket.resume.location", "Both valves are shut. The train is waiting at the furnace.", {})
		%State.text = GameText.text("ticket.resume.hint", "Continue here or replay the free opening.", {})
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
			"The trial ends here. Unlock the rest of Mercer Works and chapters 3–5.",
			{}
	)
	%State.text = GameText.text("ticket.waiting", "Checking access with GameWave…", {})
	if _plus_in_flight:
		%State.text = GameText.text("ticket.plus.open", "Waiting for GameWave Plus…", {})
	if not waiting:
		if policy.rehearsal():
			%State.text = GameText.text("ticket.preview", "Offline preview. No charge.", {})
		elif _plus_status == "pending":
			%State.text = GameText.text("ticket.plus.pending", "Payment pending. Do not pay again. Check access later.", {})
		elif _plus_status in ["success", "already_member"]:
			%State.text = GameText.text("ticket.plus.active", "Plus is active. Game access is not confirmed yet.", {})
		elif _plus_status in ["failed", "unavailable", "country_not_supported"]:
			%State.text = GameText.text("ticket.plus.off", "Plus is unavailable. Check your game access in GameWave.", {})
		elif _tried:
			(
					%State.text
			) = GameText.text(
					"ticket.closed",
					"Unlock in GameWave, then check access.",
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
	plus.disabled = value
	proceed.disabled = value
	leave.disabled = value
	restart.disabled = value
	if not value and focus_first:
		proceed.grab_focus()
