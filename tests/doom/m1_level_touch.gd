extends SceneTree
## Touch layer (AC-15 simulation): real InputEventScreenTouch/ScreenDrag events. Left-half stick
## moves the player (and only while held), right-half drag turns, two fingers at once (move + look),
## fire button fires, pause button pauses, all buttons stay inside the window and clear of the
## bottom-centre portrait, chapter 2 buttons sit above the status bar, the interact button appears
## only near a door, easy fire shoots while the crosshair is on an enemy.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_level_touch.gd --label IMP-04 --headless
## Limits: simulated events in one process; real-device feel, multi-touch hardware and safe areas
## are not covered.

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var touch: Control = game.get_node("HudLayer/TouchControls")
	var hud: Control = game.get_node("HudLayer/Hud")
	touch.set(&"force_visible", true)
	touch.visible = true
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position += Vector3(0, -50, 0)
	await u.frames(3)
	var view := root.get_visible_rect()
	var xf := root.get_final_transform()
	# Layout: inside the window, clear of the portrait.
	var portrait_rect: Rect2 = (hud.get_node("%Badge") as Control).get_global_rect()
	var inside := true
	var clear := true
	for action in [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock"]:
		var r: Rect2 = (touch.call(&"button", action) as Control).get_global_rect()
		if not view.encloses(r):
			inside = false
		if r.intersects(portrait_rect):
			clear = false
	u.check(inside, "every touch button is inside the 1280x720 window")
	u.check(clear, "no touch button covers the portrait")
	var hud_rects: Array[Rect2] = [
		(hud.get_node("%ReadoutBar") as Control).get_global_rect(),
		(hud.get_node("%Utility") as Control).get_global_rect(),
		(hud.get_node("%WeaponList") as Control).get_global_rect(),
		(hud.get_node("%PortraitPanel") as Control).get_global_rect(),
	]
	var hud_clear := true
	for action in [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock"]:
		var r2: Rect2 = (touch.call(&"button", action) as Control).get_global_rect()
		for rect in hud_rects:
			if r2.intersects(rect):
				hud_clear = false
	u.check(hud_clear, "chapter 1: touch buttons leave the badge, readout, battery and weapon list visible")
	u.check(not (touch.call(&"button", &"interact") as Control).visible, "interact button hidden away from doors")

	# Stick: finger 0 on the left half pushes up -> moves forward while held.
	var start := player.global_position
	_touch(0, Vector2(200, 500), true)
	await process_frame
	_drag(0, Vector2(200, 410), Vector2(0, -90))
	await u.frames(20)
	u.check(player.get("input_owner") == &"touch", "first touch takes input ownership")
	var moved := (player.global_position - start)
	moved.y = 0.0
	u.check(moved.length() > 0.8, "left-half stick moves the player")
	# Second finger on the right half turns while the stick is still held.
	var yaw := player.rotation.y
	_touch(1, Vector2(900, 300), true)
	await process_frame
	_drag(1, Vector2(980, 300), Vector2(80, 0))
	await u.frames(3)
	u.check(absf(player.rotation.y - yaw) > 0.1, "right-half drag turns the camera (second finger)")
	var still_moving_from := player.global_position
	await u.frames(10)
	u.check(player.global_position.distance_to(still_moving_from) > 0.3, "stick keeps moving while the look finger is down")
	_touch(1, Vector2(980, 300), false)
	_touch(0, Vector2(200, 410), false)
	await u.frames(25)
	var stop_at := player.global_position
	await u.frames(15)
	u.check(player.global_position.distance_to(stop_at) < 0.05, "lifting the stick finger stops the player")

	# Fire button (tap) fires one shot.
	var shots: Array = []
	root.get_node("CombatEvents").weapon_fired.connect(func(_id: StringName, _m: Transform3D) -> void: shots.append(1))
	var fire_center: Vector2 = xf * (touch.call(&"button", &"fire") as Control).get_global_rect().get_center()
	_mouse(fire_center, true)
	await u.frames(2)
	_mouse(fire_center, false)
	await u.frames(4)
	u.check(shots.size() == 1, "fire button fires")

	# Interact button appears facing a door within reach.
	var door: Node3D = (level.call(&"members", &"door") as Array)[0]
	player.global_position = door.global_position + door.global_basis.z * 1.6
	var to := door.global_position - player.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	await u.frames(4)
	u.check((touch.call(&"button", &"interact") as Control).visible, "interact button appears near a door")

	# Pause button.
	var pause_center: Vector2 = xf * (touch.get("_pause_button") as Control).get_global_rect().get_center()
	_mouse(pause_center, true)
	await u.frames(2)
	_mouse(pause_center, false)
	await u.frames(3)
	u.check(bool(game.call(&"is_paused")), "on-screen pause button pauses (no Esc needed)")
	game.call(&"resume")
	await u.frames(2)

	# Easy fire.
	touch.set(&"easy_fire", true)
	var enemy: Node3D = (level.call(&"members", &"enemy") as Array)[0]
	enemy.process_mode = Node.PROCESS_MODE_INHERIT
	var forward := -player.global_basis.z
	forward.y = 0
	player.global_position = door.global_position + door.global_basis.z * 6.0
	await u.frames(2)
	forward = -player.global_basis.z
	forward.y = 0
	enemy.global_position = player.global_position + forward.normalized() * 4.0
	(player.get_node("Head") as Node3D).rotation.x = deg_to_rad(-5)
	player.set("pitch", deg_to_rad(-5))
	player.call(&"set_input_owner", &"touch")
	var shots_before := shots.size()
	await u.frames(20)
	u.check(shots.size() > shots_before, "easy fire shoots while the crosshair is on an enemy")
	touch.set(&"easy_fire", false)

	# Chapter 2: buttons above the status bar.
	game.call(&"start_level", load("res://game/levels/C2M1.tscn"))
	await u.frames(4)
	var bar_top: float = (hud.get_node("%StatusBar") as Control).get_global_rect().position.y
	var above := true
	for action in [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock"]:
		if (touch.call(&"button", action) as Control).get_global_rect().end.y > bar_top + 0.5:
			above = false
	u.check(above, "chapter 2: touch buttons sit above the status bar")

	# The same real touch path on the 844x390 mobile layout: larger buttons and compact HUD.
	root.size = Vector2i(844, 390)
	await u.frames(5)
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(3)
	u.check(bool(touch.call(&"is_mobile_layout")), "real touch check switches to the mobile landscape layout")
	var mobile_view := root.get_visible_rect()
	u.check(float((hud.get_node("%Badge") as Control).call(&"motion_strength")) <= 0.63, "touch layout uses a smaller badge-motion amplitude")
	u.check(mobile_view.encloses((hud.get_node("%ReloadRing") as Control).get_global_rect()), "reload ring stays inside the mobile view")
	var mobile_inside := true
	for action in [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock", &"interact"]:
		if not mobile_view.encloses((touch.call(&"button", action) as Control).get_global_rect()):
			mobile_inside = false
	u.check(mobile_inside, "mobile touch buttons stay inside 844x390")
	var mobile_bar_top := (hud.get_node("%StatusBar") as Control).get_global_rect().position.y
	var mobile_above := true
	for action in [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock"]:
		if (touch.call(&"button", action) as Control).get_global_rect().end.y > mobile_bar_top + 0.5:
			mobile_above = false
	u.check(mobile_above, "mobile touch buttons stay above the chapter-2 status bar")
	xf = root.get_final_transform()
	var fire_rect_mobile: Rect2 = (touch.call(&"button", &"fire") as Control).get_global_rect()
	var corner_before := shots.size()
	var corner_pos := xf * (fire_rect_mobile.position + Vector2(7.0, 7.0))
	_touch(2, corner_pos, true)
	await u.frames(2)
	_touch(2, corner_pos, false)
	await u.frames(4)
	u.check(shots.size() == corner_before, "a real touch in the fire button's square corner is outside the circle and does not fire")
	var mobile_fire := xf * fire_rect_mobile.get_center()
	var shots_mobile := shots.size()
	_mouse(mobile_fire, true)
	await u.frames(2)
	_mouse(mobile_fire, false)
	await u.frames(4)
	u.check(shots.size() > shots_mobile, "mobile fire button fires through the real touch-layer path")
	u.finish("M1_LEVEL_TOUCH_RESULT")


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	Input.parse_input_event(e)


func _drag(index: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	e.relative = rel
	e.screen_relative = rel
	Input.parse_input_event(e)


func _mouse(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = pos
	e.global_position = pos
	e.pressed = pressed
	Input.parse_input_event(e)
