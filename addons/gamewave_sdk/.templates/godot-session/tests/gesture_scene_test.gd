extends SceneTree

var checks := 0
var failures := 0

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		print("FAIL: ", label)

func _initialize() -> void:
	run.call_deferred()

func deliver(event: InputEvent) -> void:
	Input.parse_input_event(event)
	await process_frame

func run() -> void:
	var path := "res://examples/gestures/Main.tscn"
	check(ResourceLoader.exists(path), "standalone gesture scene is shipped")
	if failures > 0:
		finish()
		return
	var profile: Variant = ProjectSettings.get_setting("gamewave/input/profile", null)
	var original: Variant = ProjectSettings.get_setting("input_devices/pointing/scroll_as_pan", null)
	ProjectSettings.set_setting("input_devices/pointing/scroll_as_pan", true)
	root.size = Vector2i(960, 540)
	var scene: Node = load(path).instantiate()
	root.add_child(scene)
	await process_frame
	var pivot: Node3D = scene.get_node("CameraPivot")
	var camera: Camera3D = scene.get_node("CameraPivot/Camera3D")
	var mode: CheckButton = scene.get_node("HudLayer/Panel/Margin/Rows/Buttons/PanMode")
	var reset: Button = scene.get_node("HudLayer/Panel/Margin/Rows/Buttons/Reset")
	var start_rotation := pivot.rotation
	var start_distance := camera.position.z
	var pan := InputEventPanGesture.new()
	pan.position = Vector2(850, 400)
	pan.delta = Vector2(3.0, -1.5)
	await deliver(pan)
	check(not is_equal_approx(pivot.rotation.y, start_rotation.y), "pan changes yaw")
	check(not is_equal_approx(pivot.rotation.x, start_rotation.x), "pan changes pitch")
	check(is_equal_approx(pivot.rotation.y, 0.35), "one delivered pan applies view yaw once")
	check(is_equal_approx(pivot.rotation.x, start_rotation.x + 0.175), "one delivered pan applies pitch once")
	check(is_equal_approx(camera.position.z, start_distance), "pan does not zoom")
	var orbit_wheel := InputEventMouseButton.new()
	orbit_wheel.position = pan.position
	orbit_wheel.global_position = pan.position
	orbit_wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	orbit_wheel.factor = 0.1
	orbit_wheel.pressed = true
	var before_orbit_wheel := pivot.rotation
	await deliver(orbit_wheel)
	check(pivot.rotation.x < before_orbit_wheel.x, "ordinary stock Godot wheel orbits in SDK orbit mode")
	check(is_equal_approx(camera.position.z, start_distance), "orbit wheel does not zoom")
	orbit_wheel.pressed = false
	var after_orbit_wheel := pivot.rotation
	await deliver(orbit_wheel)
	check(pivot.rotation.is_equal_approx(after_orbit_wheel), "wheel release cannot orbit twice")
	reset.pressed.emit()
	pan.delta = Vector2(-0.3, 0.15)
	await deliver(pan)
	var natural_scroll_rotation := pivot.rotation
	check(is_equal_approx(natural_scroll_rotation.y, -0.035), "natural rightward scroll matches standard right-drag yaw")
	check(is_equal_approx(natural_scroll_rotation.x, start_rotation.x - 0.0175), "positive vertical scroll intent tilts the camera down")
	reset.pressed.emit()
	var direction_drag := InputEventMouseButton.new()
	direction_drag.position = pan.position
	direction_drag.global_position = pan.position
	direction_drag.button_index = MOUSE_BUTTON_RIGHT
	direction_drag.pressed = true
	await deliver(direction_drag)
	var direction_motion := InputEventMouseMotion.new()
	direction_motion.position = pan.position
	direction_motion.relative = Vector2(10, -5)
	await deliver(direction_motion)
	var drag_rotation := pivot.rotation
	check(is_equal_approx(drag_rotation.y, natural_scroll_rotation.y) and is_equal_approx(drag_rotation.x, start_rotation.x + 0.0175), "right/up drag looks right/up in the new World project")
	direction_drag.pressed = false
	await deliver(direction_drag)
	await deliver(direction_motion)
	check(pivot.rotation.is_equal_approx(drag_rotation), "motion after releasing right-drag keeps the view fixed")
	# A drag begun on the world owns motion even over a STOP HUD button.
	direction_drag.pressed = true
	await deliver(direction_drag)
	var hud_motion := InputEventMouseMotion.new()
	hud_motion.position = mode.get_global_rect().get_center()
	hud_motion.relative = Vector2(10, 0)
	var before_hud := pivot.rotation.y
	await deliver(hud_motion)
	check(is_equal_approx(pivot.rotation.y, before_hud - 0.035), "owned drag continues across the actual HUD button")
	direction_drag.position = hud_motion.position
	direction_drag.pressed = false
	await deliver(direction_drag)
	var released_hud := pivot.rotation
	await deliver(hud_motion)
	check(pivot.rotation.is_equal_approx(released_hud), "release on HUD ends the drag")
	direction_drag.pressed = true
	await deliver(direction_drag)
	await deliver(hud_motion)
	check(pivot.rotation.is_equal_approx(released_hud), "right press on HUD cannot start orbit")
	direction_drag.pressed = false
	await deliver(direction_drag)
	var magnify := InputEventMagnifyGesture.new()
	magnify.position = pan.position
	magnify.factor = 1.2
	var before_magnify := pivot.rotation
	await deliver(magnify)
	check(camera.position.z < start_distance, "magnify zooms in")
	check(is_equal_approx(camera.position.z, start_distance - 1.0939293407637276), "one delivered pinch applies zoom once")
	check(pivot.rotation.is_equal_approx(before_magnify), "magnify does not rotate")
	mode.button_pressed = false
	check(ProjectSettings.get_setting("input_devices/pointing/scroll_as_pan"), "camera mode does not rewrite the runtime scroll policy")
	var before_wheel := camera.position.z
	var wheel := InputEventMouseButton.new()
	wheel.position = pan.position
	wheel.global_position = pan.position
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.factor = 0.1
	wheel.pressed = true
	await deliver(wheel)
	check(is_equal_approx(camera.position.z, before_wheel + 0.1), "fractional wheel magnitude is preserved")
	wheel.pressed = false
	var after_wheel := camera.position.z
	await deliver(wheel)
	check(is_equal_approx(camera.position.z, after_wheel), "wheel release cannot zoom twice")
	pan.delta = Vector2(0.0, 0.1)
	var before_zoom_pan := camera.position.z
	var before_zoom_rotation := pivot.rotation
	await deliver(pan)
	check(is_equal_approx(camera.position.z, before_zoom_pan + 0.1), "native pan zooms in SDK zoom mode")
	check(pivot.rotation.is_equal_approx(before_zoom_rotation), "zoom pan does not orbit")
	var first_pan := InputEventPanGesture.new()
	first_pan.position = pan.position
	first_pan.delta = Vector2(0.0, 0.05)
	var second_pan: InputEventPanGesture = first_pan.duplicate()
	var before_identical_pans := camera.position.z
	Input.parse_input_event(first_pan)
	Input.parse_input_event(second_pan)
	await process_frame
	check(is_equal_approx(camera.position.z, before_identical_pans + 0.1), "distinct identical pans in one frame both apply once")
	magnify.factor = NAN
	var before_invalid := camera.position.z
	await deliver(magnify)
	check(is_equal_approx(camera.position.z, before_invalid), "invalid magnify cannot corrupt camera state")
	var drag := InputEventMouseButton.new()
	drag.position = pan.position
	drag.global_position = pan.position
	drag.button_index = MOUSE_BUTTON_RIGHT
	drag.pressed = true
	await deliver(drag)
	scene.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var motion := InputEventMouseMotion.new()
	motion.position = pan.position
	motion.relative = Vector2(30, 20)
	var before_blur := pivot.rotation
	await deliver(motion)
	check(pivot.rotation.is_equal_approx(before_blur), "focus loss cancels right-drag intent")
	reset.pressed.emit()
	check(pivot.rotation.is_equal_approx(start_rotation) and is_equal_approx(camera.position.z, start_distance), "reset restores the visible camera")
	check(not mode.button_pressed, "camera reset keeps the selected scroll policy")
	var stats: Label = scene.get_node("HudLayer/Panel/Margin/Rows/Stats")
	check(not stats.text.is_empty(), "live event and camera status is visible")
	scene.queue_free()
	await process_frame
	check(ProjectSettings.get_setting("input_devices/pointing/scroll_as_pan"), "leaving restores the original scroll policy")
	ProjectSettings.set_setting("input_devices/pointing/scroll_as_pan", false)
	var second: Node = load(path).instantiate()
	root.add_child(second)
	await process_frame
	var second_mode: CheckButton = second.get_node("HudLayer/Panel/Margin/Rows/Buttons/PanMode")
	check(second_mode.button_pressed, "SDK orbit mode starts independently of runtime wheel delivery")
	second_mode.button_pressed = false
	check(not ProjectSettings.get_setting("input_devices/pointing/scroll_as_pan"), "local mode changes preserve disabled runtime pan")
	second.queue_free()
	await process_frame
	check(not ProjectSettings.get_setting("input_devices/pointing/scroll_as_pan"), "exit also restores an originally disabled pan policy")
	check(ProjectSettings.get_setting("gamewave/input/profile", null) == profile, "the example does not rewrite the input profile")
	ProjectSettings.set_setting("input_devices/pointing/scroll_as_pan", original)
	finish()

func finish() -> void:
	print("GESTURE_SCENE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
