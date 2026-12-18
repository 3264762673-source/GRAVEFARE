extends SceneTree
## D-38 V2 main menu (docs/design_v2.md §13.2) from the real entry scene, rendered:
## menu visible with six focusable rows, ↑↓ / gamepad / mouse move focus and the banner follows,
## the "recommended" tag follows set_training_recommended while the first station keeps focus, Settings opens
## the pause menu's settings page and Back returns focus to the menu, Recruit training and Start
## mission fade then emit their signals, the hall backdrop camera is current while the menu shows and
## hands the camera back when it closes; layout rectangles stay inside the viewport and apart.
## User arg `layout`: only the layout + screenshot part (run once per resolution).
## User arg `boot` (with --realtime): frame gaps from the main-scene change through the backdrop's
## first draws (the marine's shader compile must not land on Start mission).
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_menu_check.gd --resolution 1280x720 --label D38-MENU-check
##   engine-cli check run ... --resolution 2560x1080 -- layout   (also 1024x768, 844x390)
##   engine-cli check run ... --realtime -- boot

const Util = preload("res://tests/doom/check_util.gd")

var u: Util


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if OS.get_cmdline_user_args().has("boot"):
		await _boot_probe()
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var pause_menu: Node = game.get_node("MenuLayer/PauseMenu")
	for tick: int in 1200:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "entry has finished before the menu layout check")
	await _wait(0.6)
	var menu: Control = menus.call(&"v2_main_menu")
	u.check(bool(menus.call(&"v2_menu_visible")), "V2 main menu is visible at launch")
	var start: Button = menus.call(&"start_mission_button")
	# D-40: "Mission select" row between Start mission and Recruit training.
	var select_btn: Button = menus.call(&"select_button")
	var training: Button = menus.call(&"training_button")
	var settings_btn: Button = menus.call(&"settings_button")
	var first: Button = menu.induction_button
	var second: Button = menu.foundry_button
	var rows: Array[Button] = [first, second, start, select_btn, training, settings_btn]
	for b in rows:
		u.check(b != null and b.is_visible_in_tree() and b.get_focus_mode_with_override() == Control.FOCUS_ALL, "row visible and focusable: %s" % (b.text if b else "?"))
	await _layout_checks(menu, rows)
	var size := root.get_visible_rect().size
	u.data["shot"] = await u.screenshot("menu_%dx%d" % [int(size.x), int(size.y)])
	if OS.get_cmdline_user_args().has("layout"):
		await _quit(game)
		return

	# Backdrop: its camera owns the view while the menu shows.
	var backdrop: Node3D = menus.call(&"menu_backdrop")
	u.check(backdrop != null, "hall backdrop is attached under the menu")
	var backdrop_cam: Camera3D = backdrop.get_node("Camera") if backdrop != null else null
	u.check(backdrop_cam != null and root.get_camera_3d() == backdrop_cam, "backdrop camera is current during the menu")
	var marine: Node3D = backdrop.get_node("Marine") if backdrop != null else null
	if marine != null and backdrop_cam != null:
		var p := backdrop_cam.unproject_position(marine.global_position + Vector3(0, 1.2, 0))
		u.data["marine_screen"] = str(p)
		u.check(p.x > size.x * 0.5 and p.x < size.x * 0.95, "the marine stands on the right of the frame")
		var anim := marine.get_node_or_null("AnimationPlayer") as AnimationPlayer
		u.data["marine_anim"] = "%s playing=%s" % [anim.current_animation, anim.is_playing()] if anim != null else "none"
		u.check(anim != null and anim.is_playing(), "the marine plays its idle loop")

	# Recommended tag and default focus.
	menus.call(&"set_training_recommended", true)
	await _frames(3)
	var tag: Control = menu.get_node("%RecommendTag")
	u.check(tag.is_visible_in_tree(), "recommended tag shows when training is recommended")
	u.check(root.gui_get_focus_owner() == first, "recommended: focus on the tagged first chapter")
	menus.call(&"set_training_recommended", false)
	await _frames(3)
	u.check(not tag.is_visible_in_tree(), "tag hidden when training is not recommended")
	u.check(root.gui_get_focus_owner() == first, "first station stays the default when the tag is removed")

	# Both Grey Line chapters come before the four campaign and settings rows.
	await _key(KEY_DOWN)
	u.check(root.gui_get_focus_owner() == second, "next chapter gains focus")
	await _key(KEY_DOWN)
	u.check(root.gui_get_focus_owner() == start, "campaign follows the second chapter")
	await _key(KEY_DOWN)
	u.check(root.gui_get_focus_owner() == select_btn, "↓ moves focus to Mission select")
	await _key(KEY_DOWN)
	u.check(root.gui_get_focus_owner() == training, "↓ moves focus to Recruit training")
	await _wait(0.2)
	u.check(menu.call(&"selected_button") == training and _banner_on(menu, training), "the banner slides to the focused row")
	await _key(KEY_DOWN)
	u.check(root.gui_get_focus_owner() == settings_btn, "↓ moves focus to Settings")
	await _key(KEY_DOWN)
	u.check(root.gui_get_focus_owner() == first, "down on Settings wraps to chapter one")
	await _key(KEY_UP)
	u.check(root.gui_get_focus_owner() == settings_btn, "up on chapter one wraps to Settings")
	await _key(KEY_UP)
	u.check(root.gui_get_focus_owner() == training, "↑ moves focus up")
	await _key(KEY_UP)
	u.check(root.gui_get_focus_owner() == select_btn, "↑ moves focus to Mission select")
	# Gamepad d-pad.
	await _joy(JOY_BUTTON_DPAD_UP)
	u.check(root.gui_get_focus_owner() == start, "gamepad d-pad moves focus")
	await _joy(JOY_BUTTON_DPAD_UP)
	u.check(root.gui_get_focus_owner() == second, "D-pad returns to chapter two")
	await _joy(JOY_BUTTON_DPAD_UP)
	u.check(root.gui_get_focus_owner() == first, "D-pad returns to chapter one")
	start.grab_focus()
	# Campaign selected, the first chapter marked as recommended.
	menu.set(&"training_recommended", true)
	tag.visible = true
	await _wait(0.3)
	await u.screenshot("menu_focus_start")
	menus.call(&"set_training_recommended", false)
	start.grab_focus()
	await _frames(2)
	# Mouse hover moves the selection.
	_mouse_motion(training)
	await _frames(3)
	u.check(root.gui_get_focus_owner() == training, "mouse hover moves the selection")

	# Settings: opens the pause menu's settings page; Back returns to the menu with focus.
	var signals := {"settings": 0, "training": 0, "mission": 0}
	menus.connect(&"settings_requested", func() -> void: signals.settings += 1)
	menus.connect(&"training_requested", func() -> void: signals.training += 1)
	menus.connect(&"mission_requested", func() -> void: signals.mission += 1)
	await _click(settings_btn)
	await _frames(3)
	u.check(signals.settings == 1, "Settings emits settings_requested")
	u.check(bool(pause_menu.call(&"settings_open")), "Settings opens the settings page")
	await u.screenshot("menu_settings")
	var focus_in_settings := root.gui_get_focus_owner()
	u.check(focus_in_settings != null and not menu.is_ancestor_of(focus_in_settings), "settings page takes the focus")
	await _key(KEY_ESCAPE)
	await _frames(3)
	u.check(not bool(pause_menu.call(&"settings_open")), "Esc closes the settings page")
	u.check(bool(menus.call(&"v2_menu_visible")), "main menu is still there after settings")
	var back_focus := root.gui_get_focus_owner()
	u.check(back_focus != null and menu.is_ancestor_of(back_focus), "focus returns to the main menu")
	await _key(KEY_DOWN)
	u.check(root.gui_get_focus_owner() in rows, "↓ works again after settings")

	# Recruit training: fade, then training_requested (game root's own handler is held back so the
	# training room does not load here).
	var train_handler := Callable(game, &"start_v2_training")
	if menus.is_connected(&"training_requested", train_handler):
		menus.disconnect(&"training_requested", train_handler)
	training.grab_focus()
	await _frames(1)
	await _key(KEY_ENTER)
	await _wait(0.15)
	var fade: ColorRect = menu.get_node("%Fade")
	u.check(fade.visible and fade.color.a > 0.05 and signals.training == 0, "confirming fades to black before the signal")
	await _wait(0.5)
	u.check(signals.training == 1, "Recruit training emits training_requested after the fade")
	u.check(not bool(menus.call(&"v2_menu_visible")), "menu closes on Recruit training")
	u.check(menus.call(&"menu_backdrop") == null, "backdrop removed when the menu closes")
	menus.connect(&"training_requested", train_handler)
	game.call(&"open_main_menu")
	await _wait(0.3)
	u.check(bool(menus.call(&"v2_menu_visible")), "menu reopens")
	backdrop = menus.call(&"menu_backdrop")
	u.check(backdrop != null and root.get_camera_3d() == backdrop.get_node("Camera"), "backdrop camera is current again on reopen")

	# Start mission: fade, mission_requested, camera handed back to the game.
	start.grab_focus()
	await _frames(1)
	start.pressed.emit()
	await _wait(0.6)
	u.check(signals.mission == 1, "Start mission emits mission_requested after the fade")
	u.check(not bool(menus.call(&"v2_menu_visible")), "menu closes on Start mission")
	u.check(menus.call(&"menu_backdrop") == null, "backdrop removed on Start mission")
	var cam := root.get_camera_3d()
	var player: Node = game.get("player")
	var intro_cam: Camera3D = (game.get("level") as Node).get_node_or_null("IntroShot/Camera")
	u.check(cam != null and cam != backdrop_cam and (cam == player.get("camera") or cam == intro_cam), "camera handed back to the intro / player")
	u.data["camera_after"] = str(cam.get_path()) if cam != null else "none"
	await _quit(game)


func _boot_probe() -> void:
	var t0 := Time.get_ticks_usec()
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	var gaps: Array[float] = []
	var attach_frame := -1
	var last := Time.get_ticks_usec()
	for i in 150:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
		var game: Node = u.game_root() if current_scene != null else null
		if attach_frame < 0 and game != null and game.get_node("MenuLayer/Menus").call(&"menu_backdrop") != null:
			attach_frame = i
	u.data["boot_gaps_ms"] = gaps
	u.data["attach_frame"] = attach_frame
	u.data["boot_total_ms"] = snappedf(float(Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	var after: Array[float] = gaps.slice(attach_frame + 1) if attach_frame >= 0 else []
	u.data["after_attach_gaps_ms"] = after.slice(0, 12)
	u.data["after_attach_max_ms"] = after.max() if not after.is_empty() else -1.0
	u.data["boot_over_500ms"] = gaps.filter(func(g: float) -> bool: return g > 500.0).size()
	u.check(attach_frame >= 0, "backdrop attaches during boot")
	await _quit(null)


func _layout_checks(menu: Control, rows: Array[Button]) -> void:
	var view := root.get_visible_rect()
	var named: Dictionary = {
		"title": menu.get_node("TitleBlock"),
		"belfry": rows[0],
		"foundry": rows[1],
		"start": rows[2],
		"select": rows[3],
		"training": rows[4],
		"settings": rows[5],
		"keys": menu.get_node("%Keys"),
		"version": menu.get_node("%Version"),
	}
	var tag: Control = menu.get_node("%RecommendTag")
	var was := tag.visible
	tag.visible = true
	named["tag"] = tag
	await _frames(2)
	var rects: Dictionary = {}
	for key: String in named:
		var c: Control = named[key]
		var r := c.get_global_rect()
		rects[key] = r
		u.check(_inside(r, view), "%s inside the viewport %s" % [key, str(view.size)])
	var keys := rects.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			var a: Rect2 = rects[keys[i]]
			var b: Rect2 = rects[keys[j]]
			if keys[i] == "belfry" and keys[j] == "tag":
				u.check(a.encloses(b) and b.position.x >= a.position.x + rows[0].get_minimum_size().x, "tag fits after text inside first button")
				continue
			u.check(not a.grow(-0.5).intersects(b.grow(-0.5)), "%s and %s do not overlap" % [keys[i], keys[j]])
	for button: Button in rows:
		u.check(button.size.y >= 44.0, "touch-size height for " + button.text)
	u.data["rects_%dx%d" % [int(view.size.x), int(view.size.y)]] = str(rects)
	tag.visible = was
	await _frames(2)


func _banner_on(menu: Control, row: Control) -> bool:
	var banner: Control = menu.get_node("%Banner")
	var r: Rect2 = banner.get(&"banner_rect")
	var centre_y := banner.global_position.y + r.get_center().y
	return absf(centre_y - row.get_global_rect().get_center().y) < 3.0


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(2)


func _joy(button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(2)


func _screen_point(c: Control) -> Vector2:
	return root.get_final_transform() * c.get_global_rect().get_center()


func _mouse_motion(c: Control) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _screen_point(c)
	ev.global_position = ev.position
	ev.relative = Vector2(4, 0)
	Input.parse_input_event(ev)


func _click(c: Control) -> void:
	_mouse_motion(c)
	await _frames(1)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = _screen_point(c)
		ev.global_position = ev.position
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(2)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout


func _inside(rect: Rect2, view: Rect2) -> bool:
	return (
			rect.position.x >= view.position.x - 0.5
			and rect.position.y >= view.position.y - 0.5
			and rect.end.x <= view.end.x + 0.5
			and rect.end.y <= view.end.y + 0.5
	)


func _quit(game: Node) -> void:
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_MENU_RESULT")
