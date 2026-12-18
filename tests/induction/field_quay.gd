extends "res://tests/d54/m1_check.gd"
## The station dots are part of their chapter buttons, including the space
## outside the label. Exercise real touch, veil progress and camera handoff.


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	var last: float = 0.0
	var seen: bool = false
	var steps: int = 0
	for tick: int in 1200:
		if not game.boot_loading():
			break
		var bar: ProgressBar = game.get_node("BootVeil/Veil/Center/Bar")
		u.check(bar.value >= last, "progress does not go backwards")
		if bar.value > last:
			steps += 1
		last = bar.value
		if not seen and bar.value >= 0.3 and bar.value < 1.0:
			seen = true
			await u.screenshot("loading")
		await process_frame
	u.check(steps > 1 and seen, "real boot progress rendered")
	u.check(not game.boot_loading(), "completed boot")
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(54.0, 0.0, 54.0, 16.0)
	var menu: Control = menus.v2_main_menu()
	var indicator: Control = game.get_node("HudLayer/DefenceIndicator")
	for chapter: int in [1, 2]:
		await u.frames(36)
		u.check(not game.has_node("BootVeil"), "veil retired after fade")
		u.check(menus.v2_menu_visible(), "menu owns the surface")
		u.check(not indicator.is_visible_in_tree(), "menu has no cooldown ring")
		u.check(root.get_camera_3d() == menus.menu_backdrop().get_node("Camera"), "quay visible")
		var button: Button = menu.induction_button if chapter == 1 else menu.foundry_button
		var bounds: Rect2 = button.get_global_rect()
		var point: Vector2 = bounds.get_center()
		point.x = bounds.position.x - 31.0
		u.check(not bounds.has_point(point), "outside text bounds")
		u.check(root.get_visible_rect().has_point(point), "station on screen")
		await u.screenshot("quay%d" % chapter)
		# The warm campaign and previous chapter may have held a visible
		# notice and a queue behind the menu. No card should follow a tap.
		var pending: Node = game.hud.notice_card
		pending.push(&"test.departure", "Previous train")
		pending.push(&"test.transfer", "Previous route")
		game.v2_hud.show_streak(10)
		u.check(pending.visible and pending.queue_size() > 0, "pending departure cards")
		var expected: String = game.induction_path if chapter == 1 else game.foundry_path
		for down: bool in [true, false]:
			var tap := InputEventScreenTouch.new()
			tap.index = 0
			tap.pressed = down
			tap.position = point
			root.push_input(tap, true)
			await process_frame
		for frame: int in 180:
			if game.level_path == expected:
				break
			await process_frame
		u.check(game.level_path == expected, "station tap opens chapter %d" % chapter)
		if game.level_path != expected:
			break
		var shot: Node = game.level.get_node("Orders")
		for frame: int in 210:
			await process_frame
			if not shot.preparing and shot.elapsed > 0.45:
				break
		u.check(menus.menu_backdrop() == null, "menu releases reflection pass")
		u.check(shot.index == (0 if chapter == 1 else 20) and shot.active, "correct opening")
		u.check(not indicator.is_visible_in_tree(), "cinematic has no cooldown ring")
		u.check(root.get_camera_3d() == shot.get_node("Camera"), "chapter owns camera")
		u.check(not pending.visible and pending.queue_size() == 0, "previous notices retired")
		u.check(not game.v2_hud.streak_visible(), "previous streak retired")
		await u.screenshot("film%d" % chapter)
		shot.skip()
		await u.frames(18)
		u.check(indicator.is_visible_in_tree() and indicator.shown_ring == 0.0, "fresh HUD")
		var dodge: Button = game.touch.button(&"dodge")
		for down: bool in [true, false]:
			var dash := InputEventScreenTouch.new()
			dash.index = 2
			dash.position = dodge.get_global_rect().get_center()
			dash.pressed = down
			root.push_input(dash, true)
		await u.frames(6)
		u.check(indicator.shown_ring > 0.0, "dash is cooling down")
		await u.screenshot("dash%d" % chapter)
		game.pause()
		await process_frame
		u.check(game.is_paused() and not indicator.is_visible_in_tree(), "pause hides ring")
		game.resume()
		await process_frame
		u.check(indicator.is_visible_in_tree() and indicator.shown_ring > 0.0, "resume shows ring")
		var flash: Node
		for module: Node in get_nodes_in_group(&"screen_flash"):
			if module.has_method(&"_big_punch"):
				flash = module
				break
		if flash != null:
			flash.call(&"_big_punch", 0.7)
		game.pause()
		game.open_main_menu()
		await u.frames(2)
		u.check(game._v2_post_fx == null, "cinematic grade retired")
		u.check(not indicator.is_visible_in_tree(), "dodge ring retired")
		u.check(flash != null and not flash.get_node("Effect").visible, "no frozen impact")
	await u.frames(24)
	var quay: Node = menus.menu_backdrop()
	u.check(quay != null and root.get_camera_3d() == quay.get_node("Camera"), "quay restored")
	await u.screenshot("returned")
	u.finish("FIELD_QUAY_RESULT")
