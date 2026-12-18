extends SceneTree
## FINAL-02 rendered review: invalid door-interaction hint, tutorial card and ending panel at
## desktop 1280x720 and phone landscape 844x390. Checks on-screen bounds, touch target and that
## the card avoids the crosshair, portrait and readouts.
##   engine-cli check run --project <game> --script <game>/tests/doom/m3_final_look.gd --label FINAL-02 --resolution 1280x720

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var shots: Array[String] = []
	await u.enter_main(true)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var tutorial: Node = game.get_node("TutorialLayer/Tutorial")
	var bus: Node = root.get_node("CombatEvents")
	# Control rects live in the stretched design canvas. The embedded host can keep a different
	# native window size, so bounds are checked against the canvas; PNG size is checked separately.
	var viewport := _screen_rect()

	u.check(root.size == Vector2i(1280, 720), "desktop run requests 1280x720")
	u.check(bool(tutorial.call(&"is_active")), "desktop tutorial is active")
	await _advance_to_door(u, game, tutorial)
	await _press_invalid_interact(u, game)
	_check_door_hint(u, tutorial, "desktop")
	_check_card(u, tutorial, viewport, game, "desktop")
	shots.append(await _shot(u, "final_tutorial_desktop_warning", Vector2i(1280, 720)))

	# Force the ending through the real C4 exit path for the desktop shot.
	menus.call(&"choose_and_start", &"root", "c4_m1")
	await u.frames(8)
	var level: Node = game.get("level")
	var exits: Array = level.call(&"members", &"exit")
	if not exits.is_empty():
		(exits[0] as Node).emit_signal(&"reached")
		await u.frames(4)
	u.check(bool(menus.call(&"results_visible")), "desktop results visible at C4 exit")
	shots.append(await _shot(u, "final_results_desktop", Vector2i(1280, 720)))
	(menus.call(&"results_primary_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(bool(menus.call(&"ending_visible")), "desktop ending is visible")
	var ending_panel: Control = menus.call(&"ending_panel") as Control
	u.check(ending_panel != null and _inside(ending_panel.get_global_rect(), viewport), "desktop ending panel fits the viewport")
	shots.append(await _shot(u, "final_ending_desktop", Vector2i(1280, 720)))

	# Main-menu tutorial entry must not push the title or panel out of bounds.
	game.call(&"open_main_menu")
	await u.frames(4)
	var menu_button: Button = menus.call(&"tutorial_button") as Button
	u.check(menu_button != null and menu_button.is_visible_in_tree(), "main menu shows the tutorial entry")
	if menu_button != null:
		u.check(_inside(menu_button.get_global_rect(), viewport), "desktop tutorial entry fits the viewport")
		var main_panel: Control = menus.call(&"main_panel") as Control
		u.check(main_panel != null and _inside(main_panel.get_global_rect(), viewport), "desktop main menu panel fits the viewport")
	shots.append(await _shot(u, "final_menu_desktop", Vector2i(1280, 720)))

	# Phone landscape: replay the tutorial and check compact placement.
	root.size = Vector2i(844, 390)
	await u.frames(6)
	viewport = _screen_rect()
	u.check(root.size == Vector2i(844, 390), "mobile run requests 844x390")
	menus.call(&"start_tutorial", &"sudo")
	await u.frames(8)
	u.check(bool(tutorial.call(&"is_active")), "mobile tutorial replay is active")
	await _advance_to_door(u, game, tutorial)
	await _press_invalid_interact(u, game)
	_check_door_hint(u, tutorial, "mobile")
	_check_card(u, tutorial, viewport, game, "mobile")
	shots.append(await _shot(u, "final_tutorial_mobile_warning", Vector2i(844, 390)))

	# The project's expand stretch keeps a 720-unit canvas in the 844x390 window. Exercise the
	# short-screen canvas branch explicitly for hosts that report a compact viewport.
	var previous_scale: Vector2i = root.content_scale_size
	root.content_scale_size = Vector2i(844, 390)
	await u.frames(6)
	tutorial.call(&"_update_layout")
	viewport = _screen_rect()
	u.check(viewport.size == Vector2(844, 390), "compact mobile canvas is 844x390")
	_check_door_hint(u, tutorial, "compact mobile")
	_check_card(u, tutorial, viewport, game, "compact mobile")
	var utility: Control = (game.get_node("HudLayer/Hud") as Node).get_node("%Utility") as Control
	u.check(not utility.is_visible_in_tree(), "compact tutorial yields the utility strip")
	var body_label: Control = tutorial.get_node("%BodyLabel") as Control
	u.check(not body_label.visible, "compact warning yields the full body line")
	shots.append(await _shot(u, "final_tutorial_compact_warning", Vector2i(844, 390)))
	var compact_doors: Array = (game.get("level") as Node).call(&"members", &"door")
	if not compact_doors.is_empty():
		bus.door_opened.emit(compact_doors[0] as Node3D)
		await u.frames(3)
	tutorial.call(&"_update_layout")
	u.check(body_label.visible, "compact layout restores the body after the door step")
	u.check(not bool(tutorial.call(&"hint_visible")), "compact layout restores the hidden hint after the door step")
	root.content_scale_size = previous_scale
	await u.frames(6)
	viewport = _screen_rect()
	u.check(utility.is_visible_in_tree(), "utility strip returns after compact teaching")

	# Touch hardware: touch labels and larger type on the same 844x390 window.
	var hud: Control = game.get_node("HudLayer/Hud")
	var touch_controls: Control = game.get_node("HudLayer/TouchControls")
	touch_controls.set(&"force_visible", true)
	touch_controls.visible = true
	touch_controls.call(&"refresh_layout")
	await u.frames(3)
	menus.call(&"start_tutorial", &"sudo")
	await u.frames(8)
	var move_keys: Array = tutorial.call(&"key_texts")
	u.check(move_keys.size() == 2 and String(move_keys[0]) == "摇杆" and String(move_keys[1]) == "拖动视角",
		"touch tutorial shows stick and drag labels")
	await _advance_to_door(u, game, tutorial)
	await _press_invalid_interact(u, game)
	_check_door_hint(u, tutorial, "touch mobile")
	var door_keys: Array = tutorial.call(&"key_texts")
	u.check(door_keys.size() == 1 and String(door_keys[0]) == "互动", "touch door step shows the interact label")
	_check_card(u, tutorial, viewport, game, "touch mobile")
	shots.append(await _shot(u, "final_tutorial_touch_warning", Vector2i(844, 390)))
	touch_controls.set(&"force_visible", false)
	touch_controls.visible = false
	touch_controls.call(&"refresh_layout")
	await u.frames(3)

	menus.call(&"choose_and_start", &"sudo", "c4_m1")
	await u.frames(8)
	var mobile_exits: Array = (game.get("level") as Node).call(&"members", &"exit")
	if not mobile_exits.is_empty():
		(mobile_exits[0] as Node).emit_signal(&"reached")
		await u.frames(5)
	(menus.call(&"results_primary_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(bool(menus.call(&"ending_visible")), "mobile ending is visible")
	ending_panel = menus.call(&"ending_panel") as Control
	u.check(ending_panel != null and _inside(ending_panel.get_global_rect(), viewport), "mobile ending panel fits the viewport")
	shots.append(await _shot(u, "final_ending_mobile", Vector2i(844, 390)))

	game.call(&"open_main_menu")
	await u.frames(4)
	menu_button = menus.call(&"tutorial_button") as Button
	u.check(menu_button != null and _inside(menu_button.get_global_rect(), viewport), "mobile tutorial entry fits the viewport")
	shots.append(await _shot(u, "final_menu_mobile", Vector2i(844, 390)))

	u.data["shots"] = shots
	u.data["viewport"] = str(viewport.size)
	u.finish("M3_FINAL_LOOK_RESULT")


func _advance_to_door(u, game: Node, tutorial: Node) -> void:
	var player: Node = game.get(&"player") as Node
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")
	intent.set(&"move", Vector2(0, 1))
	await u.frames(30)
	player.rotation.y += deg_to_rad(12.0)
	await u.frames(3)
	intent.set(&"move", Vector2.ZERO)
	var waited := 0
	while tutorial.call(&"step_id") != &"door" and waited < 90:
		await physics_frame
		waited += 1
	u.check(tutorial.call(&"step_id") == &"door", "tutorial reaches the door step for the hint shot")


func _press_invalid_interact(u, game: Node) -> void:
	var player: Node = game.get(&"player") as Node
	player.call(&"set_input_owner", &"desktop")
	var target: Node = player.call(&"interact_target")
	if target != null and target.is_in_group(&"door"):
		player.rotation.y += PI * 0.5
		await u.frames(3)
	var press := InputEventKey.new()
	press.keycode = KEY_E
	press.physical_keycode = KEY_E
	press.pressed = true
	Input.parse_input_event(press)
	await u.frames(1)
	var release := InputEventKey.new()
	release.keycode = KEY_E
	release.physical_keycode = KEY_E
	release.pressed = false
	Input.parse_input_event(release)
	await u.frames(2)


func _check_door_hint(u, tutorial: Node, label: String) -> void:
	u.check(bool(tutorial.call(&"door_hint_active")), "%s invalid E raises the door hint" % label)
	u.check(bool(tutorial.call(&"hint_visible")), "%s door hint is visible" % label)
	u.check(String(tutorial.call(&"hint_text")).contains("还没对准门"), "%s door hint explains recovery" % label)


func _check_card(u, tutorial: Node, viewport: Rect2, game: Node, label: String) -> void:
	var card: Rect2 = tutorial.call(&"card_rect")
	u.check(card.size.x > 0.0 and card.size.y > 0.0, "%s tutorial card has size" % label)
	u.check(_inside(card, viewport), "%s tutorial card fits the viewport" % label)
	var skip: Button = tutorial.call(&"skip_button_node") as Button
	u.check(skip != null and skip.is_visible_in_tree(), "%s skip button is visible" % label)
	if skip != null:
		u.check(skip.size.y >= 44.0, "%s skip button is touchable" % label)
		u.check(_inside(skip.get_global_rect(), viewport), "%s skip button fits the viewport" % label)
	# Bottom-centre portrait must stay readable.
	var hud: Node = game.get_node("HudLayer/Hud")
	var portrait: Control = hud.get_node("%PortraitPanel") as Control
	if portrait != null and portrait.is_visible_in_tree():
		u.check(not card.intersects(portrait.get_global_rect()), "%s tutorial card does not cover the portrait" % label)
	var bar_portrait: Control = hud.get_node("%BarPortraitPanel") as Control
	if bar_portrait != null and bar_portrait.is_visible_in_tree():
		u.check(not card.intersects(bar_portrait.get_global_rect()), "%s tutorial card does not cover the status-bar portrait" % label)
	var crosshair: Control = hud.get_node("Crosshair") as Control
	if crosshair != null and crosshair.is_visible_in_tree():
		u.check(not card.intersects(crosshair.get_global_rect()), "%s tutorial card does not cover the crosshair" % label)
	for readout_path in ["%Utility", "%ReadoutBar", "%StatusBar"]:
		var readout: Control = hud.get_node(readout_path) as Control
		if readout != null and readout.is_visible_in_tree():
			u.check(not card.intersects(readout.get_global_rect()), "%s tutorial card does not cover %s" % [label, readout_path])
	for button in _visible_buttons(game.get_node("HudLayer/TouchControls")):
		u.check(not card.intersects(button.get_global_rect()), "%s tutorial card does not cover touch button %s" % [label, button.name])


func _screen_rect() -> Rect2:
	return root.get_visible_rect()


func _shot(u, shot_name: String, expected: Vector2i) -> String:
	var path: String = await u.screenshot(shot_name)
	var image := Image.load_from_file(path)
	u.check(image != null and image.get_size() == expected, "%s is %dx%d" % [shot_name, expected.x, expected.y])
	return path


func _visible_buttons(node: Node) -> Array[Button]:
	var out: Array[Button] = []
	if node is Button and (node as Button).is_visible_in_tree():
		out.append(node as Button)
	for child in node.get_children():
		out.append_array(_visible_buttons(child))
	return out


func _inside(rect: Rect2, viewport: Rect2) -> bool:
	return rect.position.x >= viewport.position.x - 0.5 \
		and rect.position.y >= viewport.position.y - 0.5 \
		and rect.end.x <= viewport.end.x + 0.5 \
		and rect.end.y <= viewport.end.y + 0.5
