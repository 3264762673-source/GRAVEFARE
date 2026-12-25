extends "res://tests/induction/field_touch.gd"
## Run on a desktop with a fresh profile. Start through the five-stop menu,
## then switch between a physical key and real viewport touch packets.
## No force-visible setting, simulated controller owner or scripted intent.

const Ticket = preload("res://game/greyline/wayfinding/route_tag.gd")

var hud: Control
var _choices: Array[StringName] = []
var _walks: Array[float] = []


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for tick in 1000:
			if not game.boot_loading():
				break
			await process_frame
	pad = game.touch
	player = game.player
	intent = player.intent
	hud = game.hud
	root.size = Vector2i(844, 390)
	await u.frames(9)
	var menu: Control = menus.v2_main_menu()
	menu.choice_made.connect(func(choice: StringName) -> void: _choices.append(choice))
	await _rows(menu)
	if await _enter_stop():
		u.check(not hud.is_touch_mode() and not pad.visible, "ordinary desktop layout")
		await _guide_check("desktop")
		await _walk("desktop")
		await _check_first_touch_mouse()
		await _hand_back("phone", 5, false)
		root.size = Vector2i(1024, 768)
		await u.frames(9)
		u.check(root.size == Vector2i(1024, 768), "tablet landscape")
		await _hand_back("tablet", 6, true)
		await _guide_check("tablet")
		game.open_main_menu()
		await u.frames(9)
		u.check(pad._contacts.is_empty() and menus.v2_menu_visible(), "back to clear menu")
		if await _enter_stop():
			await _hand_back("re-entry", 7, false)
			u.check(_choices.size() == 2 and _walks.size() == 4, "repeated ownership changes")
	u.data["choices"] = _choices
	u.data["travel"] = _walks
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_HANDOFF_RESULT")


func _button_event(code: JoyButton) -> void:
	for held: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.pressed = held
		event.pressure = 1.0 if held else 0.0
		Input.parse_input_event(event)
		await u.frames(2)


func _rows(menu: Control) -> void:
	var rows: Array[Button] = [
		menu.induction_button,
		menu.foundry_button,
		menu.yard_button,
		menu.registry_button,
		menu.dawn_button,
		menu.settings_button,
	]
	u.check(menus.v2_menu_visible() and rows[0].has_focus(), "first stop at launch")
	for i in rows.size():
		await _button_event(JOY_BUTTON_DPAD_DOWN)
		var row: Button = rows[(i + 1) % rows.size()]
		u.check(row.is_visible_in_tree() and row.has_focus(), "D-pad reaches " + String(row.name))
	await _button_event(JOY_BUTTON_DPAD_UP)
	u.check(rows.back().has_focus(), "up wraps to settings")
	await _button_event(JOY_BUTTON_DPAD_DOWN)
	u.check(rows.front().has_focus(), "settings returns to first stop")


func _enter_stop() -> bool:
	var before: int = _choices.size()
	await _button_event(JOY_BUTTON_A)
	for tick in 360:
		await process_frame
		if (
				game.field_chapter() != 1
				or menus.v2_menu_visible()
				or not is_instance_valid(game.level)
		):
			continue
		film = game.level.get_node("Orders")
		if film.preparing or film.elapsed < 0.22:
			continue
		if film.active:
			film.skip()
		await u.frames(9)
		if not paused and not player.locked:
			u.check(_choices.size() == before + 1 and _choices.back() == &"induction", "one accept")
			u.check(not game.desktop_input.blocked, "chapter unlocked input")
			return true
	u.check(false, "D-pad selection accepted with A")
	return false


func _guide_check(tag: String) -> void:
	_face(hud.objective.target_position())
	await u.frames(3)
	var state: Dictionary = hud.objective_screen_state()
	var kind: StringName = Ticket.symbol(hud.objective.target, hud.objective.step_id)
	var at: Vector2 = Ticket.anchor(hud, state, state.point, kind)
	var box := Rect2(at, Vector2.ZERO).grow(Ticket.REACH - 1.0)
	var visible: bool = hud.marker.is_visible_in_tree() and state.on_screen
	for obstacle: Rect2 in Ticket.keep_clear(hud):
		visible = visible and not obstacle.intersects(box)
	u.check(at.is_finite() and visible, tag + " visible destination")
	if not hud.is_touch_mode():
		var direct: Vector2 = Ticket.direct_anchor(hud, state, state.point, kind)
		u.check(at.distance_to(direct) < 0.01, "ordinary desktop placement")


func _forward(held: bool, repeat: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_W
	event.physical_keycode = KEY_W
	event.pressed = held
	event.echo = repeat
	Input.parse_input_event(event)


func _walk(tag: String) -> void:
	var start: Vector3 = player.global_position
	_forward(true)
	await u.frames(8)
	var travel: Vector3 = player.global_position - start
	var distance: float = Vector2(travel.x, travel.z).length()
	_walks.append(distance)
	u.check(
			Input.is_action_pressed("move_forward")
			and player.input_owner == &"desktop"
			and intent.move.y > 0.90
			and distance > 0.05,
			tag + " fresh W moves player"
	)
	_forward(false)
	await u.frames(6)
	u.check(intent.move.is_zero_approx() and not intent.fire, tag + " keyboard released")
	u.check(not hud.is_touch_mode() and not pad.visible, tag + " desktop layout restored")


func _mouse_click(device: int) -> void:
	for held: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.device = device
		event.position = root.get_visible_rect().size * 0.5
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = held
		root.push_input(event, true)
		await u.frames(2)


func _check_first_touch_mouse() -> void:
	# On Web the mouse echo of the first finger can arrive while the desktop
	# still owns input. Only a physical click may ask for pointer capture.
	if DisplayServer.get_name() == "headless":
		return
	var original: Input.MouseMode = Input.mouse_mode
	var rounds: int = player.weapons.rounds()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await u.frames(2)
	u.check(player.input_owner == &"desktop" and game.desktop_input.needs_capture(), "awaiting pointer")
	await _mouse_click(InputEvent.DEVICE_ID_EMULATION)
	u.check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "first touch cannot lock the pointer")
	u.check(player.weapons.rounds() == rounds and not intent.fire, "first touch echo cannot shoot")
	await _mouse_click(0)
	u.check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "physical click still captures")
	u.check(player.weapons.rounds() == rounds and not intent.fire, "capture click cannot shoot")
	Input.mouse_mode = original


func _emulated_click() -> void:
	# A browser can also deliver a mouse event immediately after finger lift.
	var rounds: int = player.weapons.rounds()
	await _mouse_click(InputEvent.DEVICE_ID_EMULATION)
	u.check(
			player.input_owner == &"touch"
			and hud.is_touch_mode()
			and not intent.fire
			and player.weapons.rounds() == rounds,
			"emulated mouse keeps touch and does not fire"
	)


func _hand_back(tag: String, finger: int, lift_first: bool) -> void:
	# The first screen press must make the touch controls available on
	# its own. Use the actual dial centre on subsequent layout changes.
	var origin: Vector2 = (
			pad._resting_stick_center() if pad.visible
			else pad.size * Vector2(0.18, 0.64)
	)
	_tap(finger, origin, true)
	await u.frames(2)
	var step: Vector2 = Vector2.RIGHT * pad.stick_radius * 0.75
	_drag(finger, origin + step, step)
	await u.frames(5)
	u.check(pad.visible and hud.is_touch_mode() and pad._stick_index == finger, tag + " dial held")
	_forward(true)
	await u.frames(3)
	u.check(
			Input.is_action_pressed("move_forward")
			and pad._contacts.has(finger)
			and player.input_owner == &"touch"
			and intent.move.x > 0.5
			and absf(intent.move.y) < 0.1,
			tag + " real stick retains control"
	)
	if not lift_first:
		_forward(false)
		await u.frames(2)
	_tap(finger, origin + step, false)
	await u.frames(3)
	if lift_first:
		u.check(intent.move.is_zero_approx(), tag + " old held key never replays")
		_forward(true, true)
		await u.frames(3)
		u.check(
				player.input_owner == &"touch" and intent.move.is_zero_approx(),
				tag + " key repeat cannot take over"
		)
		_forward(false)
		await u.frames(3)
		await _emulated_click()
		await _guide_check("tablet touch")
	u.check(pad._contacts.is_empty() and intent.move.is_zero_approx(), tag + " stick released")
	await _walk(tag)
