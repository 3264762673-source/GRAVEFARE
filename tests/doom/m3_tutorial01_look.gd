extends SceneTree
## TUT-01 rendered review: the teaching card, its live goal row and recovery warning stay inside
## the viewport and clear of the crosshair, portrait, objective text, readouts and touch buttons.
## Desktop 1280x720 and phone landscape 844x390 (window and compact canvas).
##   engine-cli check run --project <game> --script <game>/tests/doom/m3_tutorial01_look.gd --label TUT-01 --resolution 1280x720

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
	var viewport := _screen_rect()
	u.check(root.size == Vector2i(1280, 720), "desktop run requests 1280x720")
	u.check(bool(tutorial.call(&"is_active")), "desktop tutorial is active")

	# Fire step, mid-goal: aim is real but the shot has not happened yet.
	await _to_fire(u, game, tutorial)
	_check_card(u, tutorial, viewport, game, "desktop fire")
	u.check(bool(tutorial.call(&"goal_visible")), "desktop fire step shows live goal progress")
	u.check(String(tutorial.call(&"goal_text")).contains("开镜 ✓"), "desktop fire goal shows the real aim")
	shots.append(await _shot(u, "tut01_fire_aimed_1280x720", Vector2i(1280, 720)))

	# Reload in progress: the card says the reload must finish, not just start.
	var player: Node = game.get("player")
	var intent: Object = player.get("intent")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	intent.set(&"aim", true)
	await u.frames(20)
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	intent.set(&"aim", false)
	u.check(await _wait_step(tutorial, &"reload"), "desktop reaches reload")
	var weapons: Node = player.get_node("Weapons")
	u.check(bool(weapons.call(&"start_reload")), "desktop fixture starts a real reload")
	await u.frames(8)
	u.check(String(tutorial.call(&"goal_text")).contains("装填中"), "reload goal shows completion is pending")
	_check_card(u, tutorial, viewport, game, "desktop reload")
	shots.append(await _shot(u, "tut01_reload_busy_1280x720", Vector2i(1280, 720)))
	u.check(await _wait_step(tutorial, &"melee", 240), "desktop real reload reaches melee")

	# Melee whiff: recoverable warning, no progress claimed.
	bus.melee_swung.emit(&"axe")
	await u.frames(2)
	await u.frames(40)
	u.check(String(tutorial.call(&"hint_text")).contains("空挥"), "desktop whiff shows recovery guidance")
	_check_card(u, tutorial, viewport, game, "desktop melee whiff")
	shots.append(await _shot(u, "tut01_melee_whiff_1280x720", Vector2i(1280, 720)))
	var hit: Object = load("res://game/core/hit_info.gd").new()
	hit.set("attacker", player)
	hit.set("is_melee", true)
	bus.hit_landed.emit(hit)
	await u.frames(2)
	u.check(await _wait_step(tutorial, &"overclock"), "desktop real melee hit reaches overclock")
	_check_card(u, tutorial, viewport, game, "desktop overclock")
	shots.append(await _shot(u, "tut01_overclock_1280x720", Vector2i(1280, 720)))

	# Completion card: the main objective is still live and visible behind it.
	bus.overclock_started.emit()
	await u.frames(3)
	u.check(not bool(tutorial.call(&"is_active")), "desktop completion closes the tutorial")
	u.check(bool(tutorial.call(&"card_visible")), "desktop completion card is visible")
	_check_card(u, tutorial, viewport, game, "desktop complete")
	var objective_label: Label = (game.get_node("HudLayer/Hud") as Node).get_node("%ObjectiveLabel") as Label
	u.check(objective_label.is_visible_in_tree() and not objective_label.text.is_empty(),
		"desktop completion keeps the main objective visible")
	shots.append(await _shot(u, "tut01_done_1280x720", Vector2i(1280, 720)))

	# Phone landscape with touch controls: fire goal and card clear the thumb buttons.
	root.size = Vector2i(844, 390)
	await u.frames(6)
	viewport = _screen_rect()
	u.check(root.size == Vector2i(844, 390), "mobile run requests 844x390")
	var touch_controls: Control = game.get_node("HudLayer/TouchControls")
	touch_controls.set(&"force_visible", true)
	touch_controls.visible = true
	touch_controls.call(&"refresh_layout")
	await u.frames(3)
	game.call(&"open_main_menu")
	await u.frames(4)
	menus.call(&"start_tutorial", &"sudo")
	await u.frames(8)
	u.check(bool(tutorial.call(&"is_active")), "mobile tutorial replay is active")
	await _to_fire(u, game, tutorial)
	var keys: Array = tutorial.call(&"key_texts")
	u.check(keys.size() == 2 and String(keys[0]) == "开火" and String(keys[1]) == "开镜",
		"mobile fire step shows touch labels")
	_check_card(u, tutorial, viewport, game, "mobile touch fire")
	u.check(bool(tutorial.call(&"goal_visible")), "mobile fire step shows live goal progress")
	shots.append(await _shot(u, "tut01_fire_touch_844x390", Vector2i(844, 390)))

	# Compact canvas branch (844x390 design units) keeps the goal row readable.
	var previous_scale: Vector2i = root.content_scale_size
	root.content_scale_size = Vector2i(844, 390)
	await u.frames(6)
	tutorial.call(&"_update_layout")
	viewport = _screen_rect()
	u.check(viewport.size == Vector2(844, 390), "compact mobile canvas is 844x390")
	_check_card(u, tutorial, viewport, game, "compact fire")
	u.check(bool(tutorial.call(&"goal_visible")) and not String(tutorial.call(&"goal_text")).is_empty(),
		"compact fire step keeps the goal row")
	shots.append(await _shot(u, "tut01_fire_compact_844x390", Vector2i(844, 390)))
	root.content_scale_size = previous_scale
	await u.frames(6)
	touch_controls.set(&"force_visible", false)
	touch_controls.visible = false
	touch_controls.call(&"refresh_layout")
	await u.frames(3)

	u.data["shots"] = shots
	u.data["viewport"] = str(_screen_rect().size)
	u.finish("TUT01_LOOK_RESULT")


func _to_fire(u, game: Node, tutorial: Node) -> void:
	var player: Node = game.get("player")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")
	intent.set(&"move", Vector2(0, 1))
	await u.frames(30)
	player.rotation.y += deg_to_rad(12.0)
	await u.frames(3)
	intent.set(&"move", Vector2.ZERO)
	u.check(await _wait_step(tutorial, &"door"), "fixture reaches the door step")
	var level: Node = game.get("level")
	u.check(await _aim_at_door(player, level), "fixture can aim at the first door")
	await _press_interact(u, player)
	u.check(await _wait_step(tutorial, &"fire"), "fixture reaches the fire step")
	player.call(&"set_input_owner", &"script")
	intent = player.get("intent")
	intent.set(&"aim", true)
	await u.frames(20)
	u.check(not bool(tutorial.call(&"gap_active")), "fire goal waits for the shot")


func _press_interact(u, player: Node) -> void:
	player.call(&"set_input_owner", &"desktop")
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


func _wait_step(tutorial: Node, id: StringName, max_frames: int = 120) -> bool:
	for i in max_frames:
		if tutorial.call(&"step_id") == id and not bool(tutorial.call(&"gap_active")):
			return true
		await physics_frame
	return false


func _aim_at_door(player: Node, level: Node) -> bool:
	var doors: Array = level.call(&"members", &"door")
	if doors.is_empty():
		return false
	var door: Node3D = doors[0] as Node3D
	var cell: Vector2i = door.get_meta(&"cell") as Vector2i
	var door_center := Vector3(cell.x * 3.0 + 1.5, 0.0, cell.y * 3.0 + 1.5)
	for offset: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var neighbor: Vector2i = cell + offset
		if "#=WDRBS".contains(String(level.call(&"map_char", neighbor))):
			continue
		var neighbor_center := Vector3(neighbor.x * 3.0 + 1.5, 0.0, neighbor.y * 3.0 + 1.5)
		var direction := (door_center - neighbor_center).normalized()
		player.global_position = neighbor_center + direction * 1.0
		player.rotation.y = atan2(-direction.x, -direction.z)
		var head: Node3D = player.get_node("Head") as Node3D
		head.rotation.x = 0.0
		player.set(&"velocity", Vector3.ZERO)
		await physics_frame
		await physics_frame
		await physics_frame
		if player.call(&"interact_target") == door:
			return true
	return false


func _check_card(u, tutorial: Node, viewport: Rect2, game: Node, label: String) -> void:
	var card: Rect2 = tutorial.call(&"card_rect")
	u.check(card.size.x > 0.0 and card.size.y > 0.0, "%s card has size" % label)
	u.check(_inside(card, viewport), "%s card fits the viewport" % label)
	var skip: Button = tutorial.call(&"skip_button_node") as Button
	if skip != null and skip.is_visible_in_tree():
		u.check(skip.size.y >= 44.0, "%s skip button stays touchable" % label)
		u.check(_inside(skip.get_global_rect(), viewport), "%s skip button fits the viewport" % label)
	var goal: Label = tutorial.get_node("%GoalLabel") as Label
	if goal.visible:
		u.check(goal.size.x > 0.0 and goal.size.y > 0.0, "%s goal row has size" % label)
		u.check(_inside(goal.get_global_rect(), card.grow(1.0)), "%s goal row stays inside the card" % label)
	var hud: Node = game.get_node("HudLayer/Hud")
	for path in ["%ObjectiveLabel", "%PortraitPanel", "%BarPortraitPanel", "%Utility", "%ReadoutBar", "%StatusBar"]:
		var readout: Control = hud.get_node(path) as Control
		if readout != null and readout.is_visible_in_tree():
			u.check(not card.intersects(readout.get_global_rect()), "%s card clears %s" % [label, path])
	var crosshair: Control = hud.get_node("Crosshair") as Control
	if crosshair != null and crosshair.is_visible_in_tree():
		u.check(not card.intersects(crosshair.get_global_rect()), "%s card clears the crosshair" % label)
	for button in _visible_buttons(game.get_node("HudLayer/TouchControls")):
		u.check(not card.intersects(button.get_global_rect()), "%s card clears touch button %s" % [label, button.name])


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
