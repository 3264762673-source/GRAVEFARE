extends SceneTree

## Exercise the optional caller through real viewport input and a live session.
var demo: Node
var checks := 0
var failures := 0
var edges: Array[PlayerActionInput] = []

## Hold only the external departure receipt; exercise the real caller's teardown.
class DeferredLeaveSession:
	extends GameSession
	var operation := SessionOperation.create("leave")
	func leave() -> SessionOperation:
		operation.accepted = true
		return operation

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		printerr("TOUCH_CHECK_FAILED: " + label)

func _settle() -> void:
	await process_frame
	await physics_frame
	await physics_frame
	await process_frame

func _touch(index: int, region: Control, pressed: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = region.get_global_rect().get_center()
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)
	await _settle()

func _drag(index: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = point
	# Callers must derive look from consecutive positions, not this poisoned delta.
	event.relative = Vector2(99999, 99999)
	root.push_input(event, true)
	await _settle()

func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	root.push_input(event, true)
	await _settle()

func _pad(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 41
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)
	await _settle()

func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 41
	event.axis = axis
	event.axis_value = value
	root.push_input(event, true)
	await _settle()

func _mouse_look(point: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.position = point
	down.button_index = MOUSE_BUTTON_RIGHT
	down.pressed = true
	root.push_input(down, true)
	var motion := InputEventMouseMotion.new()
	motion.position = point + Vector2(15, 0)
	motion.relative = Vector2(15, 0)
	motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
	root.push_input(motion, true)
	down.position = motion.position
	down.pressed = false
	root.push_input(down, true)
	await _settle()

func _ready_session() -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		if is_instance_valid(demo.session) and demo.session.is_ready() and demo.last_input != null and not demo.last_input.blocked:
			return true
		await process_frame
	return false

func _canceled(label: String, pulses: int) -> void:
	await _settle()
	_check(not demo.charging and demo.pulses == pulses, label + " never fires Pulse")
	_check(not edges.is_empty() and edges.back().phase == PlayerActionInput.Phase.CANCELED, label + " emits CANCELED")
	_check(demo.touch.primary.finger == -1, label + " clears local ownership")
	_check(demo.last_input.move.is_zero_approx() and not demo.last_input.run and not demo.last_input.jump, label + " submits neutral controls")

func _run() -> void:
	demo = load("res://examples/touch_controls/Main.tscn").instantiate()
	root.add_child(demo)
	current_scene = demo
	_check(await _ready_session(), "live session ready")
	if not is_instance_valid(demo.controls) or demo.last_input == null:
		_finish()
		return
	demo.action_received.connect(func(event: PlayerActionInput) -> void: edges.append(event))
	var ui: Control = demo.touch
	_check(ui.jump.get_node("Label").get_global_rect().end.y <= ui.primary.get_global_rect().position.y, "jump label stays above action row")
	var controls: PlayerControls = demo.controls
	var regions := controls.get_touch_regions()
	_check(regions.movement.size == Vector2.ZERO and regions.buttons.size == Vector2.ZERO and regions.look.size == Vector2.ZERO, "SDK overlay absent")
	_check(regions.safe_area.size.x > 0 and regions.safe_area.size.y > 0, "safe area available without overlay")
	demo.panel.get_node("Rows/Controls/Run").button_pressed = true
	await _settle()
	await _touch(11, ui.movement, true)
	await _drag(11, ui.movement.get_global_rect().get_center() + Vector2(28, -14))
	_check(demo.last_input.move.length() > 0.1 and demo.last_input.move.length() <= 1, "analog movement submitted")
	await _touch(12, ui.run, true)
	await _touch(13, ui.jump, true)
	await _touch(14, ui.primary, true)
	var look_point: Vector2 = ui.look.get_global_rect().position + Vector2(70, 35)
	var look_press := InputEventScreenTouch.new()
	look_press.index = 15
	look_press.position = look_point
	look_press.pressed = true
	root.push_input(look_press, true)
	await _settle()
	var yaw := controls.yaw
	await _drag(15, look_point + Vector2(20, 0))
	_check(absf(angle_difference(yaw, controls.yaw)) > 0.001 and absf(angle_difference(yaw, controls.yaw)) < 0.2, "look uses consecutive screen positions")
	_check(demo.last_input.run and demo.last_input.jump and demo.charging, "five fingers preserve independent inputs")
	for pair: Array in [[ui.movement, 11], [ui.run, 12], [ui.jump, 13], [ui.primary, 14], [ui.look, 15]]:
		_check(controls.owns_touch(pair[0], pair[1]), "finger ownership retained")
	await _touch(16, ui.primary, true)
	_check(ui.primary.finger == 14 and not controls.owns_touch(ui.primary, 16), "second finger cannot replace an occupied button")
	await _touch(16, ui.primary, false)
	await _touch(14, ui.primary, false)
	_check(demo.pulses == 1 and not edges.is_empty() and edges.back().phase == PlayerActionInput.Phase.RELEASED, "normal release fires Pulse once")
	await _touch(14, ui.primary, true)
	await _touch(14, ui.primary, false, true)
	await _canceled("OS cancellation", 1)
	_check(ui.movement.finger == -1 and ui.run.finger == -1 and ui.jump.finger == -1 and ui.look.finger == -1, "OS cancellation retires all local gestures")
	for pair: Array in [[ui.movement, 11], [ui.run, 12], [ui.jump, 13], [ui.look, 15]]:
		await _touch(pair[1], pair[0], false)

	await _touch(20, ui.primary, true)
	demo.panel.get_node("Rows/Controls/Pause").button_pressed = true
	await _canceled("suspension", 1)
	var count := edges.size()
	await _touch(21, ui.secondary, true)
	await _touch(21, ui.secondary, false)
	_check(edges.size() == count, "suspended input is rejected")
	demo.panel.get_node("Rows/Controls/Pause").button_pressed = false
	await _touch(20, ui.primary, false)
	await _touch(22, ui.primary, true)
	# Simulate focus loss for the demo UI and its PlayerControls. The
	# headless runner has no real window to confirm a global return.
	demo.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _canceled("focus loss", 1)
	demo.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await _touch(22, ui.primary, false)
	await _touch(23, ui.primary, true)
	root.size = Vector2i(800, 600)
	await _canceled("resize", 1)
	await _touch(23, ui.primary, false)
	await _touch(24, ui.primary, true)
	ui.hide()
	await _canceled("hidden UI", 1)
	ui.show()
	await _touch(24, ui.primary, false)
	await _touch(25, ui.run, true)
	demo.panel.get_node("Rows/Controls/Run").button_pressed = false
	await _settle()
	_check(not demo.last_input.run and ui.run.finger == -1, "hiding run cancels held input")
	await _touch(25, ui.run, false)

	await _key(KEY_W, true)
	await _key(KEY_SHIFT, true)
	await _key(KEY_SPACE, true)
	_check(demo.last_input.move.length() > 0.5 and demo.last_input.run and demo.last_input.jump, "keyboard movement run and jump")
	await _key(KEY_W, false)
	await _key(KEY_SHIFT, false)
	await _key(KEY_SPACE, false)
	yaw = controls.yaw
	await _mouse_look(ui.look.get_global_rect().position + Vector2(60, 35))
	_check(absf(angle_difference(yaw, controls.yaw)) > 0.001, "desktop preview passes right-drag to SDK camera")
	await _axis(JOY_AXIS_LEFT_X, 0.6)
	await _pad(JOY_BUTTON_LEFT_STICK, true)
	await _pad(JOY_BUTTON_A, true)
	_check(demo.last_input.move.length() > 0.1 and demo.last_input.run and demo.last_input.jump, "gamepad movement run and jump")
	yaw = controls.yaw
	await _axis(JOY_AXIS_RIGHT_X, 0.6)
	_check(absf(angle_difference(yaw, controls.yaw)) > 0.001, "gamepad look")
	await _axis(JOY_AXIS_LEFT_X, 0.0)
	await _axis(JOY_AXIS_RIGHT_X, 0.0)
	await _pad(JOY_BUTTON_LEFT_STICK, false)
	await _pad(JOY_BUTTON_A, false)
	_check(demo.last_input.move.is_zero_approx() and not demo.last_input.run and not demo.last_input.jump, "device releases submit neutral input")

	count = edges.size()
	await _key(KEY_F, true)
	await _key(KEY_F, false)
	_check(edges.size() == count + 2 and demo.pulses == 2, "keyboard shares action edge handling")
	await _pad(JOY_BUTTON_X, true)
	await _pad(JOY_BUTTON_X, false)
	_check(demo.pulses == 3, "gamepad shares Pulse action")
	await _touch(30, ui.secondary, true)
	await _touch(30, ui.secondary, false)
	await _key(KEY_G, true)
	await _key(KEY_G, false)
	await _pad(JOY_BUTTON_B, true)
	await _pad(JOY_BUTTON_B, false)
	_check(demo.marks == 3, "touch keyboard and gamepad share Mark action")
	await _touch(31, ui.primary, true)
	await demo.leave()
	await _canceled("leave", 3)
	demo.join()
	_check(await _ready_session(), "same demo rejoins")
	await _touch(31, ui.primary, false)
	count = edges.size()
	await _touch(32, ui.primary, true)
	await _touch(32, ui.primary, false)
	_check(edges.size() == count + 2 and demo.pulses == 4, "rejoin binds each action exactly once")
	await demo.leave()
	# An occupied resident path makes start return a terminal session before attach.
	var endpoint: Node = root.get_node("GameWaveInactivity")
	endpoint.name = "TouchTestRetiredInactivity"
	var occupied := Node.new()
	occupied.name = "GameWaveInactivity"
	root.add_child(occupied)
	# This deliberately exercises the caller's logged attach error.
	var print_errors := Engine.print_error_messages
	Engine.print_error_messages = false
	demo.join()
	await _settle()
	Engine.print_error_messages = print_errors
	_check(demo.session == null and demo.controls == null, "attach failure retires the session")
	_check("CONTROLS_ATTACH_FAILED" in demo.panel.get_node("Rows/Status").text, "attach failure is visible")
	occupied.free()
	endpoint.name = "GameWaveInactivity"
	if demo.session == null:
		demo.join()
		_check(await _ready_session(), "join retries after attach failure without Leave")
	await demo.leave()
	var deferred := DeferredLeaveSession.new()
	demo.session = deferred
	demo.leave()
	demo.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	demo.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await _settle()
	_check(demo.session == deferred, "close requests preserve the pending departure")
	deferred.operation.complete(SessionResult.success())
	await _settle()
	_check(demo.session == null, "departure receipt completes cleanup before shutdown")
	deferred.free()
	_finish()

func _finish() -> void:
	print("TOUCH_CONTROLS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
