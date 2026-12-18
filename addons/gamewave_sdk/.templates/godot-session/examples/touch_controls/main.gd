extends Node3D

## Optional input caller. The installed First 3D Player/world are example fixtures.
const PLAYER := preload("Player.tscn")
const Model := preload("res://addons/gamewave_sdk/docs/examples/first_3d/player_model.gd")
const TouchUI := preload("touch_controls.gd")
const PRIMARY := &"touch_demo_primary"
const SECONDARY := &"touch_demo_secondary"

signal action_received(event: PlayerActionInput)
var session: GameSession
var server: Node
var controls: PlayerControls
var last_input: PlayerControlFrame
var pulses := 0
var marks := 0
var cancellations := 0
var charging := false
var _phase := PlayerActionInput.Phase.CANCELED
var _action: StringName
var _status := "offline"
var _population := 0
var _leaving := false
var touch: TouchUI
var panel: Control

func _enter_tree() -> void:
	ProjectSettings.set_setting("platform_sdk/move_sync/mode", "rollback")

func _ready() -> void:
	get_tree().auto_accept_quit = false
	if OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args():
		add_to_group(&"first_3d_server")
		$HudLayer.hide()
		server = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {"player_scene": PLAYER})
		if server == null:
			get_tree().quit(1)
			return
		server.listening.connect(func() -> void: print("TOUCH_DEMO_SERVER_READY"))
		server.failed.connect(_failed)
		return
	# Client art is loaded only after the dedicated-server branch.
	var hud := load("res://examples/touch_controls/DemoHud.tscn").instantiate() as Control
	$HudLayer.add_child(hud)
	touch = hud.get_node("TouchControls")
	panel = hud.get_node("Panel")
	touch.cancellation_requested.connect(_cancel_input)
	panel.get_node("Rows/Controls/Join").pressed.connect(join)
	panel.get_node("Rows/Controls/Leave").pressed.connect(leave)
	panel.get_node("Rows/Controls/Pause").toggled.connect(_set_suspended)
	panel.get_node("Rows/Controls/Run").toggled.connect(func(value: bool) -> void:
		_cancel_input()
		touch.show_run = value
		touch.apply_visibility())
	panel.get_node("Rows/Controls/Preview").toggled.connect(func(value: bool) -> void:
		_cancel_input()
		touch.preview_on_desktop = value
		touch.apply_visibility())
	i18n.language_changed.connect(_translate)
	_translate()
	if "--local-direct" in OS.get_cmdline_user_args(): join.call_deferred()

func join() -> void:
	if is_instance_valid(session) or _leaving: return
	session = GameSession.start(self, {"player_scene": PLAYER})
	if session == null:
		_status = "failed"
		return
	var options := PlayerControlsConfig.cross_platform()
	options.touch_enabled = false
	options.touch_preview = false
	# A custom model has one submitter; the same frame also feeds the diagnostic HUD.
	options.input_submitter = _submit_controls
	controls = PlayerControls.attach(session, options)
	if controls == null:
		push_error("Touch demo controls could not attach")
		await leave()
		if _status == "offline": _status = "CONTROLS_ATTACH_FAILED"
		return
	for action: StringName in [PRIMARY, SECONDARY]:
		var error := controls.bind_action(action, _on_action)
		if error != OK: push_error("Touch demo binding failed: " + error_string(error))
	touch.bind(controls)
	_status = "joining"
	session.on_ready.connect(func(_context: GameSessionContext) -> void:
		_status = "ready"
		_set_suspended(panel.get_node("Rows/Controls/Pause").button_pressed)
		print("TOUCH_DEMO_READY builtin_overlay=false"))
	session.on_failed.connect(_failed)
	session.online_count_changed.connect(func(count: int) -> void: _population = count)

func _submit_controls(frame: PlayerControlFrame) -> Error:
	last_input = frame
	var values := Model.Controls.new()
	values.move = frame.move
	values.run = frame.run
	values.jump = frame.jump
	return session.set_controls(values) if is_instance_valid(session) else ERR_UNAVAILABLE

func _on_action(event: PlayerActionInput) -> void:
	_action = event.action
	_phase = event.phase
	if event.action == PRIMARY:
		if event.phase == PlayerActionInput.Phase.PRESSED: charging = true
		elif event.phase == PlayerActionInput.Phase.RELEASED:
			if charging: pulses += 1
			charging = false
		else: charging = false
	elif event.action == SECONDARY and event.phase == PlayerActionInput.Phase.PRESSED:
		marks += 1
	if event.phase == PlayerActionInput.Phase.CANCELED: cancellations += 1
	action_received.emit(event)

func _cancel_input() -> void:
	if not is_instance_valid(controls): return
	# UI removal/hiding cancels before any local reset can masquerade as a release.
	controls.set_suspended(true)
	controls.set_suspended(panel.get_node("Rows/Controls/Pause").button_pressed)

func _set_suspended(value: bool) -> void:
	if is_instance_valid(controls): controls.set_suspended(value)

func _process(_delta: float) -> void:
	if not is_instance_valid(panel) or is_instance_valid(server): return
	panel.get_node("Rows/Status").text = i18n.text("touch.status", "Session: {status} | Players: {count}", {"status": _status_text(), "count": _population})
	panel.get_node("Rows/Action").text = i18n.text("touch.action", "{action}: {phase} | Pulses: {pulses} | Marks: {marks} | Canceled: {canceled}", {"action": _action_text(), "phase": _phase_text(), "pulses": pulses, "marks": marks, "canceled": cancellations})
	if last_input != null:
		panel.get_node("Rows/Input").text = i18n.text("touch.input", "Move: {move} | Run: {run} | Jump: {jump}", {"move": str(last_input.move), "run": str(last_input.run), "jump": str(last_input.jump)})

func _status_text() -> String:
	match _status:
		"offline": return i18n.text("touch.offline", "Offline")
		"joining": return i18n.text("touch.joining", "Joining")
		"ready": return i18n.text("touch.ready", "Ready")
	return _status # Preserve diagnostic error codes.

func _action_text() -> String:
	if _action == PRIMARY: return i18n.text("touch.pulse_name", "Pulse")
	if _action == SECONDARY: return i18n.text("touch.mark_name", "Mark")
	return i18n.text("touch.no_action", "No action")

func _phase_text() -> String:
	match _phase:
		PlayerActionInput.Phase.PRESSED: return i18n.text("touch.pressed", "Pressed")
		PlayerActionInput.Phase.RELEASED: return i18n.text("touch.released", "Released")
	return i18n.text("touch.canceled", "Canceled")

func _translate() -> void:
	panel.get_node("Rows/Title").text = i18n.text("touch.title", "Game-owned touch controls")
	panel.get_node("Rows/Help").text = i18n.text("touch.help", "WASD / left stick move; Space / A jump; Shift / stick-click run\nF / X hold Pulse, release to fire; G / B Mark; right-drag / right stick look")
	panel.get_node("Rows/Controls/Join").text = i18n.text("world.join", "Join")
	panel.get_node("Rows/Controls/Leave").text = i18n.text("world.leave", "Leave")
	panel.get_node("Rows/Controls/Pause").text = i18n.text("touch.pause", "Suspend input")
	panel.get_node("Rows/Controls/Run").text = i18n.text("touch.show_run", "Show run button")
	panel.get_node("Rows/Controls/Preview").text = i18n.text("touch.preview", "Preview touch controls")

func _failed(result: SessionResult) -> void:
	_status = result.code
	if not is_queued_for_deletion(): push_warning(result.code + ": " + result.message())
	if is_instance_valid(server): get_tree().quit(1)

func leave() -> void:
	if not is_instance_valid(session) or _leaving: return
	_leaving = true
	_set_suspended(true)
	touch.bind(null)
	var result: SessionResult = await session.leave().wait_for_result()
	session = null
	controls = null
	_population = 0
	_status = "offline" if result != null and result.ok else "departure_unconfirmed"
	_leaving = false

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST or _leaving: return
	if is_instance_valid(server): server.stop()
	else: await leave()
	get_tree().quit()

func _exit_tree() -> void:
	if is_instance_valid(controls): controls.set_suspended(true)
	if is_instance_valid(session): session.close()
