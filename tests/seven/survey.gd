extends "res://tests/induction/field_phone.gd"
## Inspect the live, roofless map without advancing encounter scripts.
const STATIONS := {
	2: Vector3(22, 0, 46),
	3: Vector3(3, 0, 73),
	4: Vector3(2, 0, 25),
	5: Vector3(3, 0, -3),
}

func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	pad = game.touch
	pad.force_visible = _arg("input", "desktop") == "touch"
	if pad.force_visible:
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.size = Vector2i(844, 390)
		pad.safe_insets_override = Vector4(68, 0, 68, 24)
	await load("res://tests/seven/night_ticket.gd").open(game)
	for chapter: int in [2, 3, 4, 5]:
		await game.start_induction(chapter)
		await u.frames(14)
		level = game.level
		mission = level.get_node("Mission")
		mission.set_physics_process(false)
		player = game.player
		player.set_physics_process(false)
		player.global_position = STATIONS[chapter]
		player.rotation.y = -PI / 2 if chapter == 2 else -0.28
		var radar: Control = level.get_node("Orders/HudLayer/Minimap")
		await u.frames(12)
		u.check(radar.is_visible_in_tree() and radar._floor._decks.size() > 0, "active relief %d" % chapter)
		print("SURVEY ", chapter, " ", radar.size, " ", radar._floor._decks.size(), " feet ", player.global_position)
		var floor_map: RefCounted = radar._floor
		var car: MultiMeshInstance3D = floor_map.car
		u.check(car.visible == (chapter in [3, 5]), "vehicle only in rail chapters")
		if chapter in [3, 5]:
			u.check(car.source == mission.cart and car.multimesh.instance_count >= 20, "model follows actual cart")
			u.check(car.transform.origin.distance_to(mission.cart.global_position) < 0.15, "live map position")
			u.check(floor_map._casts.size() == (4 if chapter == 5 else 3), "track, ties and station cast")
		else:
			u.check(not floor_map._moving.is_empty(), "moving deck present")
		await _capture(radar, str(chapter))
		if chapter == 3:
			await _ride(radar, car)
		game.open_main_menu()
		await u.frames(5)
	u.finish("SURVEY_RESULT")


func _ride(radar: Control, car: MultiMeshInstance3D) -> void:
	var cart: Node3D = mission.cart
	var viewer := player.global_position
	var start := car.position
	cart.start()
	await u.frames(70)
	u.check(car.position.distance_to(start) > 0.45 and viewer.is_equal_approx(player.global_position), "stationary viewer sees moving car")
	u.check(car.position.distance_to(cart.global_position) < 0.16, "car stays on the live track")
	await _capture(radar, "3_running")
	cart.restore_state(26.0, false)
	await u.frames(8)
	u.check(radar._clipped[0] and radar._pins[0].is_finite(), "distant van keeps a route bearing")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var area := Rect2(Vector2.ZERO, radar.size).grow(-13.0)
		var badge: Vector2 = radar._car_mark(area, radar._project(car.position))
		var primary: Vector2 = radar._pins[0].lerp(radar._pins[1], 0.5) if radar._merged() else radar._pins[0]
		u.check(primary.is_finite() and badge.distance_to(primary) >= 21.0, "cart clears switch indicator")
	await _capture(radar, "3_far")
	cart.restore_state(49.0, false)
	player.global_position = cart.global_position + Vector3(3, -0.22, 7)
	await u.frames(10)
	u.check(car.transform.is_equal_approx(cart.global_transform) and absf(car.basis.z.x) > 0.2, "checkpoint on curve restores heading")
	await _capture(radar, "3_turn")
	cart.take_damage(cart.max_health)
	await u.frames(5)
	u.check(cart.is_disabled() and car._aspect.r > 0.95 and car._aspect.g < 0.45, "repair lamp")
	await _capture(radar, "3_repair")
	var parked := car.transform
	await u.frames(12)
	u.check(parked.is_equal_approx(car.transform), "disabled cart stays put")


func _capture(radar: Control, tag: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var model: Image = radar.get_node("SectionView").get_texture().get_image()
	model.save_png(u.out_dir.path_join(tag + "_relief.png"))
	await u.screenshot(tag)
