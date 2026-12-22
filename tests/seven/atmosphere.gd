extends "res://tests/induction/field_phone.gd"
## Same live cameras and loading path for desktop and phone comparisons.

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
	game.touch.force_visible = _arg("input", "desktop") == "touch"
	if game.touch.force_visible:
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.size = Vector2i(844, 390)
	await load("res://tests/seven/night_ticket.gd").open(game)
	for chapter: int in range(1, 6):
		await game.start_induction(chapter)
		level = game.level
		if chapter == 1:
			var film: Node = level.get_node("Orders")
			for frame in 600:
				if not film.preparing:
					break
				await process_frame
			await u.frames(70)
			film.skip()
		await u.frames(18)
		player = game.player
		player.set_physics_process(false)
		mission = level.get_node("Mission")
		mission.set_physics_process(false)
		print("FIELD ", chapter, " ", player.global_position, " ", player.rotation, " ", root.get_camera_3d())
		var air: MeshInstance3D = level.get_node("Suspension")
		print("AIR ", air.visible, " ", game._v2_post_fx._field_tier)
		u.check(air.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow pass")
		u.check(air.material_override.get_shader_parameter(&"drift") != null, "noise bound")
		await _shot(str(chapter))
		if chapter == 2:
			mission.core_state = &"cooling"
			mission._core_t = mission.core_cool_seconds * 0.5
			await u.frames(3)
			u.check(is_equal_approx(air.material_override.get_shader_parameter(&"quench"), 0.5), "half-cooled air")
			mission._core_t = mission.core_cool_seconds
			await _shot("cold")
			u.check(is_equal_approx(air.material_override.get_shader_parameter(&"quench"), 1.0), "cold air")
		if chapter == 3:
			player.global_position = Vector3(3, 0, 73)
			player.rotation.y = -0.28
			await _shot("freight")
			player.global_position = Vector3(-3.7, 0, 60.7)
			player.rotation.y = 0.71
			player.camera.rotation.x = -0.29
			await _shot("iron")
			player.camera.rotation.x = 0.0
		for tier: StringName in [&"low", &"medium", &"high"]:
			game.graphics.apply(tier)
			await u.frames(3)
			u.check(level.get_node("Spall").visible == (tier != &"low"), "rubble tier")
			u.check(air.visible == (tier != &"low"), "air tier " + str(chapter) + str(tier))
		game.open_main_menu()
		await u.frames(6)
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("ATMOSPHERE_RESULT")


func _shot(tag: String) -> void:
	await u.frames(10)
	u.check(root.get_camera_3d() == player.camera, "live camera " + tag)
	if DisplayServer.get_name() == "headless":
		return
	var start := Time.get_ticks_usec()
	await u.frames(30)
	print("FRAME ", tag, " ", (Time.get_ticks_usec() - start) / 30000.0, " ms")
	await RenderingServer.frame_post_draw
	await u.screenshot(tag)
