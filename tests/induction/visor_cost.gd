extends "res://tests/induction/field_grade.gd"
## Render-only attribution at a frozen gameplay pose. This measures draw
## submission, not input latency, whole-game FPS or a mobile device budget.


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty() or OS.get_cmdline_args().has("--fixed-fps"):
		push_error("Use a rendered window, CHECK_OUT and a real-time clock")
		quit(2)
		return
	await u.enter_main(false)
	game = u.game_root()
	for tick in 1800:
		if not game.boot_loading():
			break
		await process_frame
	game.graphics.apply(&"high")
	game.touch.force_visible = true
	game.start_induction(1)
	_orders = game.level.get_node("Orders")
	for tick in 350:
		if _orders.active and not _orders.preparing and _orders.elapsed > 0.26:
			break
		await process_frame
	_orders.skip()
	await u.frames(40)
	u.check(not paused and game.player.camera.current and game.touch.is_visible_in_tree(),
			"real touch HUD with active player")
	var hud: CanvasLayer = game.get_node("HudLayer")
	var controls: Control = game.touch
	var camera := root.get_camera_3d()
	var pose := camera.global_transform
	paused = true
	_rid = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_rid, true)
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["renderer"] = RenderingServer.get_current_rendering_method()
	u.data["size"] = str(root.size)
	u.data["tier"] = game.graphics.tier
	u.data["engine"] = Engine.get_version_info().string
	u.data["samples_per_block"] = 72
	var results: Array[Dictionary] = []
	# Reverse the order on the second lap to balance clock and cache drift.
	for mode: String in ["scene", "hud", "touch", "touch", "hud", "scene"]:
		hud.visible = mode != "scene"
		controls.visible = mode == "touch"
		await u.frames(5)
		var sample := await _sample_window(72)
		sample["mode"] = mode
		sample["scene_draws"] = root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		sample["scene_primitives"] = root.get_render_info(
				Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		sample["ui_draws"] = root.get_render_info(
				Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		sample["ui_primitives"] = root.get_render_info(
				Viewport.RENDER_INFO_TYPE_CANVAS, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
		results.append(sample)
		print("VISOR_BUDGET ", JSON.stringify(sample))
		u.check(camera.current and camera.global_transform.is_equal_approx(pose), "fixed camera " + mode)
		u.check(game.v2_hud.is_visible_in_tree() == (mode != "scene"), "instrument state " + mode)
		u.check(controls.is_visible_in_tree() == (mode == "touch"), "touch state " + mode)
		if results.size() <= 3:
			await u.screenshot(mode)
	u.data["results"] = results
	RenderingServer.viewport_set_measure_render_time(_rid, false)
	controls.show()
	hud.show()
	paused = false
	game.open_main_menu()
	await u.frames(8)
	u.finish("VISOR_COST_RESULT")
