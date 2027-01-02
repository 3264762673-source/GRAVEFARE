extends "res://tests/seven/transit_cover.gd"
## Rendered station regression. Reuse the campaign's isolated ticket fixture,
## push real touch input, and observe a submitted picture before each handoff.

const Cinema = preload("res://game/greyline/transit/cinema.gd")


func _route() -> void:
	_policy.approved = false
	_tap(_menu.yard_button)
	if not await _wait_panel():
		return
	_tap(_panel.leave)
	await _draws(6)
	u.check(menus.v2_menu_visible() and _film_events(3).is_empty(), "decline stays at station")
	_policy.approved = true
	if "--fault-reels" in OS.get_cmdline_user_args():
		await _fault_reels()
		return
	var buttons := [
		_menu.foundry_button,
		_menu.yard_button,
		_menu.registry_button,
		_menu.dawn_button,
	]
	for chapter in range(2, 6):
		_destination = chapter
		_report = {}
		_tap(buttons[chapter - 2])
		var seen := false
		var skipped := chapter in [3, 5]
		var clip := "transit%d%d" % [chapter - 1, chapter]
		for frame in 600:
			await RenderingServer.frame_post_draw
			var film := game.get_node_or_null("FieldCover/Transit")
			if film == null or not film.first_drawn:
				continue
			var expected_clip: String = Cinema.variant(clip, film._quality_tier())
			var picture: TextureRect = film.get_node("%Picture")
			seen = (
					paused
					and game.desktop_input.blocked
					and picture.is_visible_in_tree()
					and film.get_node("Film").self_modulate.a == 1.0
					and film.get_node("%Load").is_visible_in_tree()
					and not game.hud.get_node("Crosshair").is_visible_in_tree()
					and film._decoder.is_playing()
					and film._decoder.stream_position > 0.0
					and film._decoder.stream.file.ends_with(Cinema.path(expected_clip).get_file())
					and picture.texture == film._decoder.get_video_texture()
					and picture.texture.get_size() == Vector2(Cinema.metadata(expected_clip).size)
			)
			_report["first"] = film._decoder.stream_position
			_report["frame"] = str(picture.texture.get_size())
			var shot := root.get_texture().get_image()
			u.check(shot.save_png(u.out_dir.path_join(clip + ".png")) == OK, clip + " retained")
			if skipped:
				if chapter == 5:
					for wait_frame in 600:
						if not is_instance_valid(film) or film.map_ready:
							break
						await RenderingServer.frame_post_draw
				if not is_instance_valid(film):
					u.check(false, "map readiness cannot retire the projector")
					return
				u.check(film.running and film.map_ready == (chapter == 5), "skip timing " + clip)
				_edge(true)
				_edge(false)
				await _draws(1)
				if chapter == 3:
					u.check(is_instance_valid(film) and not film.running and film._bar.is_visible_in_tree(),
							"early skip returns to real loading progress")
				else:
					u.check(game._field_cover == null, "late skip goes straight to play")
			break
		u.check(seen, "station projected " + clip)
		# A 24-second film can occupy more than 2400 frames on a 120 Hz screen.
		if not await _reach_play(chapter, 2400, 90000):
			return
		u.check(game._field_cover == null and not menus.field_loading, "cover released")
		u.check(not game.desktop_input.blocked and game.gameplay_hud_visible(), "input restored")
		u.check(game.hud.get_node("Crosshair").is_visible_in_tree(), clip + " restores the sight")
		u.check(_film_events(chapter) == ["start", "first", "skip" if skipped else "finish"], clip)
		await _action(chapter)
		u.data[clip] = _report
		if chapter == 4:
			game.restart_level()
			if not await _reach_play(chapter, 2400, 90000):
				return
			u.check(_film_events(chapter).size() == 3, "retry skips movie")
		game.open_main_menu()
		await _draws(8)


func _fault_reels() -> void:
	# Replace only the optional film lookup. Keep the real game, ticket and maps.
	var delivery: Node = load("res://game/greyline/quality/field_delivery.gd").new()
	root.add_child(delivery)
	delivery.add_to_group(&"field_delivery")
	var buttons := [
		_menu.foundry_button,
		_menu.yard_button,
		_menu.registry_button,
		_menu.dawn_button,
	]
	for chapter in range(2, 6):
		var clip := "transit%d%d" % [chapter - 1, chapter]
		var local := MOVIES + str(chapter - 1) + str(chapter) + ".ogv"
		delivery._movies["low_" + clip] = "user://missing.ogv"
		delivery._movies[clip] = "user://missing.ogv"
		if chapter == 3:
			var bytes := FileAccess.get_file_as_bytes(local)
			bytes[bytes.size() - 20] ^= 1
			var corrupt := FileAccess.open("user://corrupt.ogv", FileAccess.WRITE)
			u.check(corrupt.store_buffer(bytes), "same-length corrupted fixture written")
			corrupt.close()
			delivery._movies[clip] = "user://corrupt.ogv"
		if chapter >= 4:
			delivery._projecting = chapter - 1
		_tap(buttons[chapter - 2])
		var observed := false
		for frame in 480:
			await RenderingServer.frame_post_draw
			var film := game.get_node_or_null("FieldCover/Transit")
			if film == null:
				continue
			observed = (
					paused
					and game.desktop_input.blocked
					and film._decoder.stream == null
					and film.get_node("%Picture").texture == null
					and film._bar.is_visible_in_tree()
					and film.awaiting_reel == (chapter >= 4)
			)
			# 2 missing, 3 damaged, 4 indefinitely in flight, 5 ready during loading.
			if chapter >= 4:
				u.check(film.get_node("Film").self_modulate.a == 0.0 and film.get_node("%Skip").is_visible_in_tree(),
						"show real progress and allow skip before first picture")
				# Move the idle clock back without pausing the real renderer.
				film._last_move_ms = Time.get_ticks_msec() - film.REEL_TIMEOUT_MS - 100
				delivery.reel_activity_ms = film._last_move_ms
				delivery._pack_progress("map%d_00" % chapter, 1024, 4096)
				u.check(delivery.reel_activity_ms == film._last_move_ms, "map bytes cannot extend reel timeout")
			if chapter == 5:
				delivery._pack_progress("cinema-low-t45_00", 1024, 4096)
				await _draws(2)
				u.check(film.running and film.awaiting_reel, "active slow reel survives the original deadline")
				delivery._movies[clip] = local
				delivery.movie_ready.emit(clip)
			break
		u.check(observed, clip + " normal progress while film unavailable")
		if not await _reach_play(chapter, 2400, 90000):
			break
		var expected := ["start", "first", "finish"] if chapter == 5 else ["start", "fail"]
		u.check(_film_events(chapter) == expected, clip + " terminal phases")
		u.check(game._field_cover == null and not game.desktop_input.blocked, "control restored")
		delivery._movies[clip] = local
		delivery.movie_ready.emit(clip)
		await _draws(2)
		u.check(_film_events(chapter) == expected, "late signal cannot restart " + clip)
		game.open_main_menu()
		await _draws(8)
	delivery.queue_free()
	await process_frame
