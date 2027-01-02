extends "res://tests/induction/field_phone.gd"
## Chapter one, default bindings. Run with a fresh user directory and CHECK_OUT.
## The gyro check feeds angular velocities into the same conversion as the device.
## Native sensor availability and axis orientation still require a handset.

const RATE := Vector3(0.3, -0.45, 0.0)
const STEP := 1.0 / 60.0
var _prefs: Node
var _optic: CanvasLayer


func _run() -> void:
	if OS.get_environment("CHECK_OUT").is_empty():
		push_error("Supply an isolated CHECK_OUT")
		quit(2)
		return
	GameText.select(_arg("--language", "zh"))
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	await _enter_phone()
	_prefs = game.settings
	_prefs.path = u.out_dir.path_join("aim.cfg")
	_optic = film.get_node("HudLayer/FieldOptic")
	mission.set_physics_process(false)
	player.set_input_owner(&"touch")
	await u.frames(20)
	_check_reticle("touch entry")
	u.check(_prefs.aim_toggle and _prefs.gyro_mode == &"off", "fresh defaults")
	await _rifle()
	await _cycle_sights()
	await _press_and_hold()
	await _mouse()
	game.open_main_menu()
	await u.frames(5)
	u.check(not game.hud.get_node("Crosshair").is_visible_in_tree(), "menu hides sight")
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("AIM_CONTROLS_RESULT")


func _rifle() -> void:
	var key: Button = pad.button(&"aim")
	u.check(player.weapons.current.id == &"bolter" and player.can_aim()
			and not player.can_use_scope() and key.visible, "rifle offers iron sights")
	var normal: float = player.camera.fov
	await u.screenshot("rifle")
	u.check(pad.gyro_delta(RATE, STEP).is_zero_approx(), "gyro defaults off")
	_prefs.set_value(&"gyro_mode", &"ads")
	u.check(pad.gyro_delta(RATE, STEP).is_zero_approx(), "ADS mode ignores hip motion")
	_press(&"aim")
	await u.frames(30)
	u.check(intent.aim and player.camera.aim_amount() > 0.98 and player.camera.fov < normal,
			"tap and release narrows the rifle field of view")
	u.check(not _optic.visible and key._field_status == &"focused", "latched without sniper mask")
	await u.screenshot("rifle_ads")
	u.check(not pad.gyro_delta(RATE, STEP).is_zero_approx(), "ADS mode permits aimed motion")
	var before: int = player.weapons.rounds()
	_press(&"fire_left")
	await u.frames(12)
	u.check(intent.aim and player.weapons.rounds() < before and not intent.fire, "shoot while aimed")
	_press(&"aim")
	await u.frames(28)
	u.check(not intent.aim and is_zero_approx(player.camera.aim_amount()), "second tap releases")
	_gyro()
	_tap(2, _point(&"aim"), true)
	await u.frames(3)
	_tap(2, _point(&"aim"), false, true)
	await u.frames(3)
	u.check(not intent.aim, "cancel never leaves aim active")
	_press(&"aim")
	await u.frames(4)
	u.check(intent.aim, "toggled before pause")
	_prefs.set_value(&"gyro_mode", &"always")
	game.pause()
	await u.frames(3)
	u.check(pad.gyro_delta(RATE, STEP).is_zero_approx(), "no gyro while paused")
	_prefs.set_value(&"gyro_mode", &"off")
	u.check(paused and not intent.aim, "pause clears toggle")
	game.resume()
	await u.frames(4)
	u.check(not intent.aim and not paused, "resume cannot re-enter aim")
	_check_reticle("touch resume")


func _gyro() -> void:
	_prefs.set_value(&"gyro_mode", &"always")
	var turn: Vector2 = pad.gyro_delta(RATE, STEP)
	u.check(turn.x > 0.0 and turn.y < 0.0, "landscape yaw and pitch")
	pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	u.check(pad.gyro_delta(RATE, STEP).is_zero_approx(), "focus loss suppresses gyro")
	pad.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	u.check(turn.is_equal_approx(pad.gyro_delta(RATE, STEP)), "focus restores fresh gyro samples")
	for owner: StringName in [&"desktop", &"script"]:
		player.set_input_owner(owner)
		u.check(pad.gyro_delta(RATE, STEP).is_zero_approx(), "no gyro for " + owner)
	player.set_input_owner(&"touch")
	u.check(pad.gyro_delta(Vector3.ZERO, STEP).is_zero_approx(), "stationary")
	u.check(pad.gyro_delta(Vector3(INF, 0, 0), STEP).is_zero_approx(), "invalid sensor sample")
	u.check(pad.gyro_delta(RATE, 0.0).is_zero_approx(), "invalid interval")
	u.check(pad.gyro_delta(RATE, 5.0).length() < turn.length() * 4.0, "bound stalled frame")
	u.check(pad.gyro_delta(RATE * 1000.0, STEP).length() < 0.5, "bound angular spike")
	u.check(pad.gyro_delta(Vector3.ONE * 0.0001, STEP).is_zero_approx(), "rest noise")
	u.check(pad.gyro_delta(Vector3.BACK, STEP).is_zero_approx(), "ignore roll")
	u.check(turn.is_equal_approx(pad.gyro_delta(RATE, STEP * 0.5) * 2.0), "60 vs 120 Hz")
	_prefs.set_value(&"gyro_sensitivity", 2.0)
	u.check((turn * 2.0).is_equal_approx(pad.gyro_delta(RATE, STEP)), "gyro gain")
	_prefs.set_value(&"gyro_invert_y", true)
	u.check((turn * Vector2(2, -2)).is_equal_approx(pad.gyro_delta(RATE, STEP)), "invert pitch only")
	_prefs.set_value(&"gyro_mode", &"off")


func _cycle_sights() -> void:
	_press(&"aim")
	await u.frames(6)
	_press(&"swap")
	await u.frames(30)
	u.check(player.can_use_scope() and not intent.aim and not _optic.visible, "new gun starts unscoped")
	_press(&"aim")
	await u.frames(30)
	u.check(intent.aim and _optic.visible, "sniper retains the optic on release")
	await u.screenshot("sniper_ads")
	_press(&"swap")
	await u.frames(30)
	u.check(not player.can_aim() and not pad.button(&"aim").visible
			and not _optic.visible and not intent.aim, "blade hides aim and clears optic")
	_press(&"swap")
	await u.frames(30)
	u.check(player.weapons.current.id == &"bolter" and not intent.aim, "rifle returns at hip")
	# The earlier shot dismisses calibration naturally. Capture a settled sight
	# before the gesture test changes the player's bearing.
	_press(&"aim")
	await u.frames(35)
	u.check(intent.aim and not film.get_node("HudLayer/Calibration").visible, "clear sight after ECHO")
	await u.screenshot("rifle_ads_clear")
	_press(&"aim")
	await u.frames(22)


func _press_and_hold() -> void:
	_prefs.set_value(&"aim_toggle", false)
	var sight: Vector2 = _point(&"aim")
	var yaw: float = player.rotation.y
	_tap(1, sight, true)
	_swipe_at(1, sight, 4)
	await u.frames(25)
	u.check(intent.aim and absf(player.rotation.y - yaw) > 0.01, "hold and track")
	_tap(1, sight + SWIPE, false)
	await u.frames(25)
	u.check(not intent.aim and is_zero_approx(player.camera.aim_amount()), "lift in hold mode")


func _right_button(down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = down
	event.position = root.get_visible_rect().get_center()
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await u.frames(4)


func _check_reticle(stage: String) -> void:
	var sight: Control = game.hud.get_node("Crosshair")
	u.check(sight.is_visible_in_tree() and sight.get_global_transform_with_canvas().origin.distance_to(
			root.get_visible_rect().get_center()) < 1.0, stage + " centered sight")
	for panel in ["FloatingHud", "StatusBar", "ArsenalBar", "KeySlots"]:
		u.check(not game.hud.get_node(panel).is_visible_in_tree(), stage + " hides " + panel)


func _mouse() -> void:
	player.set_input_owner(&"desktop")
	pad.force_visible = false
	pad.refresh_layout()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await u.frames(4)
	for toggle: bool in [false, true]:
		_prefs.set_value(&"aim_toggle", toggle)
		await _right_button(true)
		u.check(player.input_owner == &"desktop" and intent.aim, "RMB enters aim")
		_check_reticle("desktop aim")
		await _right_button(false)
		u.check(intent.aim == toggle, "RMB release follows setting")
		if toggle:
			await _right_button(true)
			await _right_button(false)
			u.check(not intent.aim, "second RMB exits")
	await _right_button(true)
	await _right_button(false)
	u.check(intent.aim, "desktop latched")
	game.pause()
	game.resume()
	await u.frames(5)
	u.check(not intent.aim and not paused, "desktop resume clears toggle")
	_check_reticle("desktop resume")
