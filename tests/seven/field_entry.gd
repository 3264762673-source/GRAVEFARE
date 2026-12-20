extends "res://tests/seven/through_ticket.gd"
## Compare the cost of opening a playable chapter from the real menu. Use
## --disable-vsync, an isolated CHECK_OUT and a rendered 844 x 390 window.
## Timings are observations, never pass/fail thresholds tied to a local GPU.

var samples: Array[Dictionary] = []


func _run() -> void:
	u = Util.new(self)
	_draw = DisplayServer.get_name() != "headless"
	if not _draw or not u.out_dir.is_absolute_path():
		push_error("Entry tracking needs a rendered window and an isolated CHECK_OUT")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	menus = game.menus
	_menu = menus.v2_main_menu()
	while game.boot_loading():
		await process_frame
	_policy = await load("res://tests/seven/night_ticket.gd").open(game)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(844, 390)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	var stops: Array[Button] = [_menu.foundry_button, _menu.yard_button, _menu.registry_button]
	await _draws(12)
	for lap in 2:
		for i in stops.size():
			await _measure(stops[i], i + 2, lap)
	u.data["entries"] = samples
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_ENTRY_RESULT")


func _measure(button: Button, chapter: int, lap: int) -> void:
	u.check(button.is_visible_in_tree() and paused, "departure menu %d" % chapter)
	await process_frame
	var start := Time.get_ticks_usec()
	_tap(button)
	var returned := Time.get_ticks_usec()
	var tick := start
	var peak := 0
	var ready := 0
	# Use wall time: a simple menu can draw 360 frames before its fade ends.
	while tick - start < 10000000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		peak = maxi(peak, now - tick)
		tick = now
		if game.field_chapter() == chapter and game.gameplay_hud_visible() and not paused and not game.player.locked:
			ready = now
			break
	u.check(ready > 0, "first controllable draw %d" % chapter)
	if not ready:
		game.open_main_menu()
		await _draws(15)
		return
	var after := 0
	var slow := 0
	var frames := 0
	while tick - ready < 2000000:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		after = maxi(after, now - tick)
		if now - tick > 33333:
			slow += 1
		tick = now
		frames += 1
	var channel: Node = game.level.get_node("Orders")
	u.check(not channel.active and root.get_camera_3d() == game.player.camera, "live view %d" % chapter)
	u.check(not channel.has_node("Stage") and not channel.has_node("Camera") and not game.level.has_node("RailSet"), "radio only %d" % chapter)
	var sample := {
		"chapter": chapter, "lap": lap, "click_ms": (returned - start) / 1000.0,
		"play_ms": (ready - start) / 1000.0, "entry_max_ms": peak / 1000.0,
		"after_max_ms": after / 1000.0, "over_33": slow, "frames": frames,
		"orders_nodes": channel.find_children("*", "", true, false).size(),
	}
	samples.append(sample)
	print("ENTRY_SAMPLE ", sample)
	await process_frame
	game.open_main_menu()
	await _draws(15)
