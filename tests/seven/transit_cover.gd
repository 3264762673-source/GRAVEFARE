extends "res://tests/seven/campaign_metrics.gd"
## Real client and render pipeline. Only the admission double, the mission
## endpoint fixtures and the optional delayed stage belong to this check.

const MOVIES := "res://assets/client/greyline/cinema/transit"
const BRIDGE := "res://game/greyline/transit/Transit.tscn"
var _destination: int
var _start_us: int
var _loop_us: int
var _render_us: int
var _draw_us: int
var _loops: Array[float] = []
var _draw_gaps: Array[float] = []
var _trace := PackedStringArray()
var _report: Dictionary
var _shot: Image
var _scene_ready: bool
var _gate_safe: bool
var _observed_first: bool
var _observed_sample: WeakRef
var _source: Node
var _last_position: float
var _sample_count: int
var _held: Node
var _hold_until: int
var _seams: Array[float] = []
var _edge_sent := false
var _seam_cycle: int
var _first_frame: Image
var _profile: String
var _late_order: bool
var _prefix := ""
var _reload: PackedScene


func _forwarded_focus() -> void:
	super._forwarded_focus()
	var film := game.get_node_or_null("FieldCover/Transit")
	if film != null and not film._focused:
		film._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	if film != null and not film._window_active:
		film._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)


func _run() -> void:
	u = Util.new(self)
	if (
			not u.out_dir.is_absolute_path()
			or not OS.has_feature("editor")
			or DisplayServer.get_name() == "headless"
			or not OS.get_user_data_dir().begins_with(u.out_dir + "/")
	):
		u.check(false, "requires an isolated rendered editor check")
		u.finish("TRANSIT_COVER_RESULT")
		return
	seed(424242)
	_draw = true
	_profile = _arg("case", "route")
	_late_order = _arg("order", "low") == "high"
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	_panel = game.ticket
	_menu = menus.v2_main_menu()
	player = game.player
	_observer = game.campaign_metrics
	for frame in 1800:
		if not game.boot_loading():
			break
		await process_frame
	game.settings.path = u.out_dir.path_join("profile.cfg")
	game.settings.can_save = false
	if "--phone" in OS.get_cmdline_user_args():
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		game.touch.refresh_layout()
	_policy = load("res://tests/seven/night_ticket.gd").open(game)
	process_frame.connect(_forwarded_focus)
	await _draws(6)
	u.check(_observer.output.channel == "test" and _observer.output._monitor == null, "local only")
	u.check(not ResourceLoader.has_cached(BRIDGE), "no transit on boot")
	for pair in ["12", "23", "34", "45"]:
		for suffix in [".ogv", "_tail.ogv"]:
			u.check(not ResourceLoader.has_cached(MOVIES + pair + suffix), "no film on boot")
	u.data["profile"] = _profile
	u.data["tier"] = game.graphics.tier
	(
			u.data["serial"]
	) = game._mobile_entry and load("res://game/greyline/quality/mobile_entry.gd").serial()
	u.data["mobile_loader"] = game._mobile_entry
	u.data["size"] = str(root.size)
	u.data["logical_size"] = str(root.get_visible_rect().size)
	u.data["fps_limit"] = Engine.max_fps
	u.data["language"] = i18n.language()
	u.data["isolated"] = true
	match _profile:
		"slow":
			await _late()
		"retry":
			await _retry_cover()
		"branches":
			await _branches()
		"focus":
			await _focus_cover()
		"handoff":
			await _handoff()
		_:
			await _route()
	if process_frame.is_connected(_forwarded_focus):
		process_frame.disconnect(_forwarded_focus)
	u.data["focus_in"] = [_app_forward, _window_forward]
	u.data["checks_at"] = _policy.calls
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	_read()
	u.data["events"] = _rows.map(
			func(row: Dictionary) -> Dictionary:
				var clean := {}
				for key in [
					"event",
					"chapter",
					"attempt",
					"prior",
					"source",
					"reason",
					"film",
					"phase",
					"step",
					"tick",
					"load",
					"wait",
					"action",
					"elapsed",
					"site",
					"result",
				]:
					if row.has(key):
						clean[key] = row[key]
				return clean,
	)
	u.check(not _rows.is_empty() and _rows.back().event == "stop", "clean observer stop")
	u.finish("TRANSIT_COVER_RESULT")


func _route() -> void:
	_tap(_menu.induction_button)
	if not await _reach_play(1):
		return
	u.check(_count("film", "film", "opening") == 3, "original opening")
	game.next_level()
	await _draws(3)
	u.check(game._field_cover == null and _policy.calls.is_empty(), "no result, no bridge")
	for target in range(2, 6):
		if not await _victory(target - 1):
			return
		var mode := "finish"
		if _profile == "inputs":
			mode = "skip"
		if _profile == "fault":
			mode = "fail"
		if not await _cross(target, mode):
			return
	u.check(_policy.calls.size() == 4, "one gate at wheels, then one per later destination")
	game.next_level()
	await _draws(3)
	u.check(game._field_cover == null and _count("film", "phase", "start") == 5, "no sixth chapter")


func _retry_cover() -> void:
	_tap(_menu.induction_button)
	if not await _reach_play(1):
		return
	game._on_v2_failed(mission.stats)
	await _draws(4)
	game.next_level()
	u.check(
			game._field_cover == null and game.last_results.get("failed", false),
			"failure cannot project"
	)
	game.restart_level()
	if not await _reach_play(1) or not await _victory(1):
		return
	u.check(_count("film", "film", "transit2") == 0, "retry of current chapter never projects")
	var source: Node = game.level
	# A valid, cached resource of the wrong type exercises the failed
	# PackedScene conversion without a broken import or scripted error.
	var foundry: String = game.foundry_path
	game.foundry_path = "res://themes/ui_theme.tres"
	var forward: Button = menus._field_end.forward
	forward.grab_focus()
	forward.pressed.emit()
	for frame in 480:
		await process_frame
		if game._field_cover == null:
			break
	game.foundry_path = foundry
	await _draws(5)
	u.check(
			paused and game.level == source and game.last_results.get("won", false),
			"failed load kept victory"
	)
	u.check(forward.is_visible_in_tree() and forward.has_focus(), "focus returns to victory")
	u.check(not menus.field_loading and not game._access_busy(), "failed load unlocked retry")
	u.check(_count("cancel", "reason", "load_error") == 1, "one failed request")
	u.check(
			_film_events(2) == ["start", "first", "fail"],
			"failed load closes active projection once"
	)
	u.check(_observer.play_state == GameWave.PlayState.PAUSED, "post-failure state")
	root.get_texture().get_image().save_png(u.out_dir.path_join("retry.png"))
	if not await _cross(2, "finish") or not await _victory(2) or not await _cross(3, "finish"):
		return
	# Retain this already admitted scene to force an actual cache hit.
	_reload = load(game.level_path)
	game.open_main_menu()
	await _draws(6)
	game.start_induction(2)
	if not await _reach_play(2):
		return
	_impulses = 0
	_releases = 0
	_late_order = not _late_order
	if not await _victory(2):
		return
	_prefix = "cached-"
	u.check(ResourceLoader.has_cached(game.mail_path), "second yard request available in cache")
	await _cross(3, "finish")
	_reload = null


func _film_events(chapter: int) -> Array[String]:
	_read()
	var result: Array[String] = []
	for row: Dictionary in _rows:
		if row.event == "film" and row.film == "transit%d" % chapter:
			result.append(row.phase)
	return result


func _focus_cover() -> void:
	_tap(_menu.induction_button)
	if not await _reach_play(1) or not await _victory(1):
		return
	await _cross(2, "finish")


func _handoff() -> void:
	_tap(_menu.induction_button)
	if not await _reach_play(1) or not await _victory(1):
		return
	_tap(menus._field_end.forward)
	var projector: Node = game.get_node("FieldCover/Transit")
	for frame in 120:
		await process_frame
		if projector.first_drawn:
			break
	u.check(projector.first_drawn and paused, "discard real in-flight cover")
	process_frame.disconnect(_forwarded_focus)
	var outgoing := current_scene
	var previous := _observer
	var held: int = previous.play_state
	var path: String = ProjectSettings.get_setting("application/run/main_scene")
	var incoming: Node = load(path).instantiate()
	root.add_child(incoming)
	var observer: Node = incoming.get_node("CampaignReview")
	current_scene = incoming
	u.check(
			observer.play_state == GameWave.PlayState.WAITING and not incoming.has_node("GameRoot"),
			"watch before mount"
	)
	previous._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	previous._state(GameWave.PlayState.PLAYING)
	previous._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	u.check(
			previous.play_state == held and previous._focused,
			"retiring controller cannot publish a late state"
	)
	root.remove_child(outgoing)
	outgoing.queue_free()
	u.check(projector._decoder.stream == null and not projector.running, "teardown retired decoder")
	u.check(
			observer.play_state == GameWave.PlayState.WAITING,
			"outgoing disposal kept successor waiting"
	)
	var prior := _film_events(2)
	u.data["outgoing_phases"] = prior
	u.check(prior == ["start", "first", "close"], "disposed movie terminal")
	_observer = observer
	process_frame.connect(_forwarded_focus)
	for frame in 1800:
		await process_frame
		if incoming.has_node("GameRoot") and not incoming.get_node("GameRoot").boot_loading():
			break
	game = u.game_root()
	menus = game.menus
	_panel = game.ticket
	_menu = menus.v2_main_menu()
	player = game.player
	game.settings.path = u.out_dir.path_join("second-profile.cfg")
	game.settings.can_save = false
	await _draws(6)
	u.check(
			not is_instance_valid(outgoing) and not is_instance_valid(projector),
			"old launch disposed"
	)
	u.check(
			game.campaign_metrics == observer and observer.play_state == GameWave.PlayState.PAUSED,
			"new station owns state"
	)
	_tap(_menu.induction_button)
	if not await _reach_play(1):
		return
	u.check(observer.play_state == GameWave.PlayState.PLAYING, "new chapter restored playing")
	observer._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	observer._state(GameWave.PlayState.PLAYING)
	observer._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await _draws(3)
	u.check(observer.play_state == GameWave.PlayState.PAUSED, "terminal quit sealed observer")


func _branches() -> void:
	_tap(_menu.induction_button)
	if not await _reach_play(1) or not await _victory(1):
		return
	game.settings.mark_furnace(&"low")
	for choice in ["back", "stale", "restore"]:
		_tap(menus._field_end.forward)
		if not await _wait_panel(true):
			return
		game.next_level()
		u.check(_film_events(2).is_empty(), "choice pending, no projection")
		match choice:
			"back":
				_tap(_panel.leave)
			"stale":
				game.settings.mark_furnace(&"high")
				_tap(_panel.restart)
			"restore":
				_tap(_panel.proceed)
		await _draws(6)
		if choice != "restore":
			u.check(
					game.field_chapter() == 1 and game.last_results.get("won", false),
					"remain on result " + choice
			)
	if not await _reach_play(2):
		return
	u.check(
			_film_events(2).is_empty() and mission.shut_order == [&"high", &"low"],
			"restore high without movie"
	)
	u.check(not game.level.get_node("PressureRelease")._spent, "no F06 on cold return")
	game.open_main_menu()
	await _draws(6)
	_tap(_menu.induction_button)
	if not await _reach_play(1) or not await _victory(1):
		return
	game.settings.mark_furnace(&"high")
	if not await _cross(2, "finish"):
		return
	u.check(game.settings.furnace_first == &"", "explicit start clears saved wheel")
	if not await _victory(2):
		return
	await _ticket_branches()


func _ticket_branches() -> void:
	_policy.pending = true
	_tap(menus._field_end.forward)
	if not await _wait_panel(false, true):
		return
	game.next_level()
	u.check(_film_events(3).is_empty(), "no film on pending gate")
	game.last_results["won"] = false
	_policy.pending = false
	_policy.answered.emit(true)
	await _draws(6)
	u.check(
			game.field_chapter() == 2 and _film_events(3).is_empty(),
			"expired result invalidates approval"
	)
	game.last_results["won"] = true
	_policy.approved = false
	_tap(menus._field_end.forward)
	if not await _wait_panel():
		return
	_tap(_panel.proceed)
	if not await _wait_panel():
		return
	_tap(_panel.leave)
	await _draws(6)
	u.check(
			_film_events(3).is_empty() and game._field_cover == null,
			"denied, denied again, cancelled"
	)
	_policy.approved = true
	await _cross(3, "finish")


func _late() -> void:
	_tap(_menu.yard_button)
	if not await _reach_play(3, 2400) or not await _victory(3):
		return
	if not await _cross(4, "finish"):
		return
	u.check(_sample_count >= 4 and _seam_cycle >= 4, "ambient cycles cover a late map")
	u.check(not _seams.is_empty() and _seams.min() > 0.08, "no black join on actual scene")
	u.data["seams"] = [_seams.size(), _seams.min(), _seams.max()]
	u.check(_report.get("extended_tail_us", 0) > 29000000, "tail still visible while staging")
	u.check(
			_report.release_us > _report.get("extended_tail_us", INF),
			"30 seconds cannot grant control"
	)


func _victory(chapter: int) -> bool:
	mission = game.level.get_node("Mission")
	player.invulnerable = true
	match chapter:
		1:
			# Position the lesson at its real departure callback.
			mission.phase = &"exit"
			mission._on_door_reached()
		2:
			await _pressure()
		3:
			mission._on_lever(&"s2" if _late_order else &"s1")
			mission._on_lever(&"s1" if _late_order else &"s2")
			mission.cart.snap_to(mission.cart.track_length())
			mission._on_cart_arrived(&"end")
			await _draws(5)
			game.next_level()
			u.check(
					mission.s1_thrown
					and mission.s2_thrown
					and mission.door_broken
					and mission.cart.at_end(),
					"both points and breach"
			)
			u.check(
					not mission.finished_run and not game._field_cover,
					"arrival radio cannot start T34"
			)
			player.global_position = mission.lift_stand.global_position + Vector3.UP * 0.05
		4:
			mission._on_core_taken()
			mission.lift.snap_closed()
			mission.stage = &"lift_up"
			mission._on_lift_finished()
			mission._on_lever_pulled()
			mission.grate.snap_open()
			mission._on_grate_finished()
			u.check(mission.core_taken and mission.stage == &"open", "lift, lever and grate")
			mission._on_evac_reached()
	for frame in 120:
		if game.last_results.get("won", false):
			break
		await process_frame
	await _draws(5)
	var won: bool = (
			game.last_results.get("won", false)
			and menus._field_end.forward.is_visible_in_tree()
	)
	u.check(won and paused, "victory through mission callback %d" % chapter)
	return won


func _pressure() -> void:
	var release: Node = game.level.get_node("PressureRelease")
	release.strike.connect(func() -> void: _impulses += 1)
	release.finished.connect(func() -> void: _releases += 1)
	mission._shut_valve(&"high" if _late_order else &"low")
	await _draws(3)
	var before := Time.get_ticks_msec()
	mission._shut_valve(&"low" if _late_order else &"high")
	mission._start_core()
	var safe := true
	for frame in 900:
		await process_frame
		if not mission.gate_held:
			break
		safe = safe and paused and game._field_cover == null and _observer._film == ""
		if frame == 5:
			game.next_level()
	u.data["F06"] = [mission.shut_order, release.jets.elapsed, Time.get_ticks_msec() - before]
	u.check(_impulses == 1 and _releases == 1 and safe, "one independent F06")
	u.check(
			release.jets.elapsed >= 1.35 and release.jets.elapsed < 1.47,
			"authored pressure duration"
	)
	for frame in 1400:
		if mission.core_state == &"open":
			break
		await process_frame
	u.check(mission.core_state == &"open", "cooling completed")
	mission._on_exit_reached()


func _cross(chapter: int, terminal: String) -> bool:
	_destination = chapter
	_gate_safe = true
	_scene_ready = false
	_observed_first = false
	_observed_sample = null
	_source = game.level
	_shot = null
	_last_position = 0.0
	_sample_count = 0
	_edge_sent = false
	_held = null
	_first_frame = null
	(
			_report
	) = {
		"target": chapter,
		"fixture": _profile,
		"peak_surface": 0,
		"peak_count": 0,
		"last_displayed": 0,
		"total": 0,
		"matching_counts": 0,
		"actor_draws": 0,
		"moving_draws": 0,
		"draws": 0,
	}
	_loops.clear()
	_draw_gaps.clear()
	_trace.clear()
	_trace.append(
			"wall_us,loop_us,pre_draw_us,video_s,cycle,visible,read,completed,total,"
			+ "map,actors,surface_draws,far,paused"
	)
	_start_us = Time.get_ticks_usec()
	_loop_us = _start_us
	_draw_us = _start_us
	_source.tree_exiting.connect(_unmounting, CONNECT_ONE_SHOT)
	game.level_loaded.connect(_mounted, CONNECT_ONE_SHOT)
	game.world.child_entered_tree.connect(_attached, CONNECT_ONE_SHOT)
	process_frame.connect(_clock_loop)
	RenderingServer.frame_pre_draw.connect(_clock_render)
	RenderingServer.frame_post_draw.connect(_clock_draw)
	_tap(menus._field_end.forward)
	if _profile == "branches" and chapter == 2:
		if await _wait_panel(true):
			_tap(_panel.restart)
	_report["click_us"] = Time.get_ticks_usec() - _start_us
	game.next_level()
	game.restart_level()
	game.start_induction(chapter)
	game.continue_from_checkpoint()
	if _profile == "focus":
		await _background()
	elif _profile == "fault":
		var film: Node = game.get_node("FieldCover/Transit")
		# Missing and truncated bytes are test-copy faults. Freeze the
		# other two decoders, once after first draw and once before it.
		if chapter == 4:
			for frame in 120:
				await process_frame
				if _observed_first and _last_position >= 0.09:
					break
		if chapter >= 4:
			film._decoder.paused = true
		while film.running and Time.get_ticks_usec() < _start_us + 4000000:
			await process_frame
			if not is_instance_valid(film):
				break
		if is_instance_valid(film):
			u.check(
					not film.running and film._decoder.stream == null,
					"decoder failure cleared video"
			)
			u.check(game._field_cover != null and paused, "projection failure cannot grant control")
			_report["progress_only_us"] = Time.get_ticks_usec() - _start_us
			if chapter == 5:
				await _draws(2)
				root.get_texture().get_image().save_png(u.out_dir.path_join("progress.png"))
	var deadline := _start_us + 65000000
	while Time.get_ticks_usec() < deadline:
		await process_frame
		if _profile == "slow" and is_instance_valid(_held):
			var film := game.get_node_or_null("FieldCover/Transit")
			if film != null and film._cycle >= 4 and not _report.has("extended_tail_us"):
				_report["extended_tail_us"] = Time.get_ticks_usec() - _start_us
				_hold_until = Time.get_ticks_msec() + 150
				u.check(film.running and not film.map_ready and film._decoder.stream != null,
						"ambient tail continues until the map is ready")
			if Time.get_ticks_msec() >= _hold_until:
				_held.set_process(true)
				_held = null
		if _profile == "inputs" and _observed_first and not _edge_sent and _last_position > 0.16:
			_edge_sent = true
			_key(KEY_W, true)
			_edge(true)
		if game.field_chapter() == chapter and game._field_cover == null and not paused:
			break
		if (
				game._field_cover == null
				and game.field_chapter() != chapter
				and Time.get_ticks_usec() - _start_us > 3000000
		):
			break
	process_frame.disconnect(_clock_loop)
	RenderingServer.frame_pre_draw.disconnect(_clock_render)
	RenderingServer.frame_post_draw.disconnect(_clock_draw)
	_report["release_us"] = Time.get_ticks_usec() - _start_us
	_report["max_draw_us"] = _draw_gaps.max()
	_report["max_loop_us"] = _loops.max()
	_report["first_revealed"] = game.field_chapter() == chapter and not paused
	_report["last_position"] = _last_position
	_report["cycles"] = _sample_count
	u.data[_prefix + "to%d" % chapter] = _report
	var path: String = u.out_dir.path_join(_prefix + "to%d.csv" % chapter)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("\n".join(_trace))
	file.close()
	if _shot != null:
		_shot.save_png(u.out_dir.path_join(_prefix + "to%d.png" % chapter))
	if _first_frame != null:
		_first_frame.save_png(u.out_dir.path_join(_prefix + "first%d.png" % chapter))
	print("COVER_TARGET ", JSON.stringify(_report))
	u.check(_report.first_revealed, "arrived at %d" % chapter)
	if not _report.first_revealed:
		return false
	await _draws(4)
	if _edge_sent:
		u.check(
				not Input.is_action_pressed("move_forward") and player.intent.move == Vector2.ZERO,
				"held movement retired"
		)
		u.check(
				not player.intent.fire and not player.intent.dodge and not player.intent.interact,
				"skip press retired"
		)
		_key(KEY_W, false)
		_edge(false)
		await _draws(3)
		u.check(
				not paused and _observer._counts.counts.get("shots", 0) == 0,
				"release cannot pause or fire"
		)
	u.check(_gate_safe and _scene_ready, "covered, blocked and final-depth draw %d" % chapter)
	var no_frame := _profile == "fault" and chapter != 4
	if no_frame:
		u.check(not _observed_first and _report.moving_draws == 0, "no synthetic frame")
	else:
		u.check(
				_observed_first and _report.first_before_mount and _report.moving_draws > 1,
				"movie moved during actual preparation"
		)
	if game._mobile_entry and _profile == "route":
		u.check(_report.matching_counts > 1, "live counter during projection")
		u.check(_report.total == _report.last_displayed, "final count submitted on film")
		u.check(_report.peak_surface > 0, "actual surface warmup submitted")
	u.check(
			not is_instance_valid(_source)
			and game._field_cover == null
			and not menus.field_loading,
			"former level and veil released"
	)
	u.check(_observed_sample != null and _observed_sample.get_ref() == null, "projector released")
	u.check(
			not player.intent.fire and not player.intent.dodge and not player.intent.interact,
			"clean intent"
	)
	u.check(
			game.gameplay_hud_visible()
			and not game.desktop_input.blocked
			and player.camera.current,
			"active HUD and controls"
	)
	var state: int = _observer.play_state
	u.check(state == GameWave.PlayState.PLAYING, "SDK playing on ready draw")
	await _action(chapter)
	_read()
	var phases: Array[String] = []
	var step := false
	var ready := false
	var posted := false
	var target: int = _observer._attempt.attempt
	for row in _rows:
		if row.get("attempt") != target:
			continue
		if row.event == "film" and row.film == "transit%d" % chapter:
			phases.append(row.phase)
		if row.event == "ready":
			ready = true
		if row.event == "step":
			step = true
		if row.event == "action":
			posted = true
	var expected := ["start", terminal] if no_frame else ["start", "first", terminal]
	u.check(phases == expected, "one projection for pending attempt %d" % target)
	u.check(ready and step and posted, "ready, step and actual action for %d" % chapter)
	return true


func _background() -> void:
	var film := game.get_node_or_null("FieldCover/Transit")
	if not is_instance_valid(film):
		u.check(false, "expected active transit")
		return
	for frame in 120:
		await process_frame
		if _observed_first and _last_position > 0.16:
			break
	var original := root.size
	root.size = Vector2i(390, 844)
	await _draws(3)
	_key(KEY_T, true)
	_key(KEY_T, false)
	await _draws(2)
	u.check(
			film.suspended() and film.get_node("Rotate").visible and film.running,
			"portrait protects skip"
	)
	root.get_texture().get_image().save_png(u.out_dir.path_join("portrait.png"))
	process_frame.disconnect(_forwarded_focus)
	for notification in [
		Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT,
		Node.NOTIFICATION_APPLICATION_PAUSED,
	]:
		film._notification(notification)
		_observer._notification(notification)
	root.size = original
	for frame in 900:
		await process_frame
		if _scene_ready:
			break
	await _draws(4)
	u.check(
			film.suspended() and film.running and film._decoder.paused and film._decoder.stream != null,
			"background pauses the current film without skipping it"
	)
	u.check(
			_scene_ready and game._field_cover != null and paused,
			"ready draw cannot wake inactive game"
	)
	u.check(_observer.play_state == GameWave.PlayState.PAUSED, "background metric")
	for notification in [
		Node.NOTIFICATION_APPLICATION_RESUMED,
		Node.NOTIFICATION_APPLICATION_FOCUS_IN,
		Node.NOTIFICATION_WM_WINDOW_FOCUS_IN,
	]:
		film._notification(notification)
		_observer._notification(notification)
		if notification != Node.NOTIFICATION_WM_WINDOW_FOCUS_IN:
			await _draws(3)
			u.check(
					paused and game._field_cover != null and film.suspended(),
					"still waiting for window focus"
			)
			u.check(
					_observer.play_state == GameWave.PlayState.INPUT_BLOCKED,
					"window focus blocks input"
			)
	process_frame.connect(_forwarded_focus)


func _clock_loop() -> void:
	var now := Time.get_ticks_usec()
	_loops.append(now - _loop_us)
	_loop_us = now


func _unmounting() -> void:
	_report["out_us"] = Time.get_ticks_usec() - _start_us


func _clock_render() -> void:
	_render_us = Time.get_ticks_usec()


func _attached(node: Node) -> void:
	_report["instance_us"] = Time.get_ticks_usec() - _start_us
	_report["level"] = node.name


func _mounted(_node: Node) -> void:
	_report["mount_us"] = Time.get_ticks_usec() - _start_us
	_report["depth"] = player.camera.far
	if _profile == "slow":
		_held = game.level.get_node("LoadStager")
		u.check(not _held.is_done(), "real map stage pending")
		_held.set_process(false)
		_hold_until = Time.get_ticks_msec() + 48000


func _clock_draw() -> void:
	var now := Time.get_ticks_usec()
	_draw_gaps.append(now - _draw_us)
	_draw_us = now
	var cover: CanvasLayer = game._field_cover
	if not is_instance_valid(cover):
		return
	var film: Node = cover.get_node_or_null("Transit")
	if film == null:
		_gate_safe = false
		return
	if _observed_sample == null:
		_observed_sample = weakref(film)
	_report.draws += 1
	var texture: TextureRect = film.get_node("%Picture")
	var picture := texture.is_visible_in_tree() and texture.texture != null
	var current: float = film._position
	if picture:
		if not _observed_first:
			_observed_first = true
			_report["first_us"] = now - _start_us
			_report["first_s"] = current
			_report["first_before_mount"] = game.field_chapter() != _destination
			_first_frame = root.get_texture().get_image()
			_observer.film("ending", "skip")
			_observer.film("opening", "close")
			_observer.film("replay", "finish")
			u.check(
					_observer._film == "transit%d" % _destination,
					"unrelated owner cannot close this film"
			)
		_report["last_draw_us"] = now - _start_us
		if cover._shader_block.visible:
			_report.total = int(cover._shader_bar.max_value)
			var expected := i18n.text(
					"transit.warmup",
					"Warmup {count}",
					{ "count": cover._shader_count.text }
			)
			if film._value.is_visible_in_tree() and film._value.text == expected:
				_report.matching_counts += 1
				_report.last_displayed = int(cover._shader_bar.value)
				_report["caption"] = expected
				var command: Rect2 = film._skip.get_global_rect()
				var tally: Rect2 = film._value.get_global_rect()
				var bounds: Rect2 = root.get_visible_rect()
				var safe: Vector4 = game.touch.safe_insets()
				_gate_safe = _gate_safe and tally.end.x < command.position.x
				_gate_safe = _gate_safe and command.end.x <= bounds.end.x - safe.z
				_gate_safe = _gate_safe and film._load.get_global_rect().position.x >= safe.x
		if current > _last_position:
			_report.moving_draws += 1
		_last_position = current
		_sample_count = maxi(_sample_count, film._cycle)
		if (
				_shot == null
				and current >= 0.2
				and (not game._mobile_entry or cover._shader_block.visible)
		):
			_shot = root.get_texture().get_image()
		if _profile == "slow":
			var limit := 24.0 if film._cycle == 0 else 2.0
			if current >= limit - 0.08 or film._cycle > 0 and current < 0.09:
				var sample := root.get_texture().get_image()
				var peak := 0.0
				for y in range(24, sample.get_height() - 120, 19):
					for x in range(36, sample.get_width() - 36, 19):
						peak = maxf(peak, sample.get_pixel(x, y).get_luminance())
				_seams.append(peak)
				if film._cycle > _seam_cycle and current < 0.09:
					_seam_cycle = film._cycle
	var share := -1.0
	var working := false
	var surface: int = 0
	(
			_gate_safe
	) = (
			_gate_safe
			and paused
			and game.desktop_input.blocked
			and not game.touch.visible
			and not game.gameplay_hud_visible()
	)
	if game.field_chapter() == _destination:
		var stage: Node = game.level.get_node("LoadStager")
		var actors: Node = game.level.get_node(
				"RuntimeMonsterPrewarm" if _destination == 5 else "MonsterPrewarm"
		)
		var pass_view: Node = game.level.get_node_or_null("SurfaceWarm")
		if pass_view:
			surface = pass_view.draws
			_report.peak_surface = maxi(_report.peak_surface, surface)
		share = stage.reveal_share()
		working = actors.is_processing()
		if working:
			_report.actor_draws += 1
		_report.peak_count = maxi(_report.peak_count, int(cover._shader_bar.value))
		var story: Node = game.level.get_node("Orders")
		(
				_gate_safe
		) = (
				_gate_safe
				and is_zero_approx(game.level.get_node("Mission").stats.time)
				and not story.transmission.visible
		)
		(
				_scene_ready
		) = (
				stage.is_done()
				and not working
				and not story.waiting_for_surfaces
				and is_equal_approx(player.camera.far, _report.depth)
		)
		if _scene_ready and not _report.has("ready_draw_us"):
			_report["ready_draw_us"] = now - _start_us
	_trace.append(
			"%d,%d,%d,%.6f,%d,%d,%.4f,%d,%d,%.4f,%d,%d,%.1f,%d"
			% [
				now - _start_us,
				_loop_us - _start_us,
				_render_us - _start_us,
				current,
				film._cycle,
				int(picture),
				cover._scene_share,
				cover._shader_bar.value,
				cover._shader_bar.max_value if cover._shader_block.visible else 0,
				share,
				int(working),
				surface,
				player.camera.far,
				int(paused),
			]
	)


func _action(chapter: int) -> void:
	var before: Vector3 = player.global_position
	_key(KEY_W, true)
	await u.frames(14)
	_key(KEY_W, false)
	await _draws(5)
	var distance := player.global_position.distance_to(before)
	_report["movement"] = distance
	u.check(distance > 0.05, "fresh W moves after chapter %d unlock" % chapter)


func _edge(down: bool) -> void:
	var film := game.get_node_or_null("FieldCover/Transit")
	var skip_position := root.get_visible_rect().size * 0.5
	var skip_label: Control = film.get_node_or_null("%Skip") as Control if film != null else null
	if skip_label != null:
		skip_position = skip_label.get_global_rect().get_center()
	match _destination:
		2:
			_key(KEY_T, down)
		3:
			var touch := InputEventScreenTouch.new()
			touch.index = 2
			touch.pressed = down
			touch.position = skip_position
			root.push_input(touch, true)
		4:
			var pad := InputEventJoypadButton.new()
			pad.button_index = JOY_BUTTON_B
			pad.pressed = down
			Input.parse_input_event(pad)
		5:
			var button := InputEventMouseButton.new()
			button.button_index = MOUSE_BUTTON_LEFT
			button.position = root.get_final_transform() * skip_position
			button.global_position = button.position
			button.pressed = down
			Input.parse_input_event(button)
