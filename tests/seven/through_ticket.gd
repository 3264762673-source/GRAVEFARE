extends "res://tests/d54/m1_check.gd"
## A real menu, a real furnace and an isolated play-policy double. This
## fixture must never connect to a live Host, submit orders or store access.
## The two route pilots cover movement and combat independently.

var _panel: Control
var _menu: Control
var _policy: RefCounted
var _first: StringName
var _last: StringName
var _file: String
var _cinema: Node
var _draw: bool
var _fresh: StringName
var _impulses: int
var _releases: int


func _run() -> void:
	u = Util.new(self)
	if not u.out_dir.is_absolute_path():
		push_error("Provide an isolated CHECK_OUT directory")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_file = u.out_dir.path_join("profile.cfg")
	_draw = DisplayServer.get_name() != "headless"
	_first = &"low" if _arg("order", "high_low") == "low_high" else &"high"
	_last = &"high" if _first == &"low" else &"low"
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	_panel = game.ticket
	_menu = menus.v2_main_menu()
	if not _draw:
		game.open_main_menu()
	else:
		for frame in 1200:
			if not game.boot_loading():
				break
			await process_frame
	game.settings.path = _file
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68.0, 0.0, 68.0, 24.0)
	root.size = Vector2i(640, 360)
	await _draws(8)
	u.check(menus.v2_menu_visible() and paused, "normal menu visible before check")
	u.check(game.settings.furnace_first == &"", "no pending progress in clean profile")
	if OS.get_cmdline_user_args().has("absent"):
		# Test the real missing-Host path without the editor-only preview.
		OS.set_environment("GW_DEBUG_CHECKPOINT", "deny")
		await _absent_host()
	else:
		_policy = await load("res://tests/seven/night_ticket.gd").open(game)
		await _gate()
		if u.failures.is_empty():
			await _live_retry()
		if u.failures.is_empty():
			await _restore()
		if u.failures.is_empty():
			await _later()
		if u.failures.is_empty():
			await _rehearsal()
		u.data["receipts"] = _policy.calls
	game.open_main_menu()
	await _draws(6)
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("THROUGH_TICKET_RESULT")


func _draws(count: int) -> void:
	for frame in count:
		await process_frame


func _tap(button: Button) -> void:
	if _draw:
		for down: bool in [true, false]:
			var event := InputEventScreenTouch.new()
			event.index = 0
			event.pressed = down
			event.position = button.get_global_rect().get_center()
			root.push_input(event, true)
	else:
		button.pressed.emit()


func _wait_panel(choosing: bool = false, pending: bool = false) -> bool:
	for frame in 240:
		if _panel.is_visible_in_tree() and _panel._choosing == choosing:
			if _panel.waiting == pending and (pending or not _panel.leave.disabled):
				await _draws(3)
				break
		await process_frame
	var ok: bool = (
			_panel.is_visible_in_tree()
			and _panel._choosing == choosing
			and _panel.waiting == pending
			and paused
			and game.v2_intro_playing()
	)
	u.check(ok, "visible modal while paused, choosing=%s pending=%s" % [choosing, pending])
	if not ok:
		return false
	var controls: Array[Button] = [_panel.proceed, _panel.leave]
	if choosing:
		controls.append(_panel.restart)
	u.check(_panel.restart.visible == choosing, "only an explicit bookmark offers replay")
	var safe: Vector4 = game.touch.safe_insets()
	var usable := Rect2(
			safe.x,
			safe.y,
			_panel.size.x - safe.x - safe.z,
			_panel.size.y - safe.y - safe.w
	)
	for button: Button in controls:
		u.check(usable.encloses(button.get_global_rect()), "tap area inside insets " + button.name)
		u.check(button.disabled == pending, "button state " + button.name)
		u.check(button.get_theme_stylebox("normal") is StyleBoxTexture, "painted " + button.name)
	for label: Label in [
		_panel.get_node("%Title"),
		_panel.get_node("%Detail"),
		_panel.get_node("%State"),
	]:
		u.check(
				label.get_line_count() == label.get_visible_line_count(),
				"no clipped text " + label.name
		)
	return true


func _absent_host() -> void:
	var before: Node = game.level
	u.check(not _panel.policy.rehearsal(), "normal app policy")
	_tap(_menu.yard_button)
	if not await _wait_panel():
		return
	u.check(game.level == before and _panel._tried, "F5 without Host cannot pass")
	await u.screenshot("absent")
	_tap(_panel.leave)
	await _draws(4)
	u.check(not _panel.visible and menus.v2_menu_visible(), "decline stays on selection screen")


func _reach_play(chapter: int, max_frames: int = 400, timeout_ms: int = 0) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	var frame := 0
	while (Time.get_ticks_msec() < deadline if timeout_ms > 0 else frame < max_frames):
		frame += 1
		await process_frame
		if game.field_chapter() != chapter:
			continue
		level = game.level
		mission = level.get_node("Mission")
		_cinema = level.get_node("Orders")
		if not _cinema.active and not paused:
			break
		if _cinema.active and not _cinema.preparing and _cinema.elapsed >= 0.24 and _cinema._skip_age >= _cinema.skip_guard:
			_cinema.skip()
	await _draws(4)
	var ok: bool = game.field_chapter() == chapter and not paused and not _panel.visible
	if not ok:
		print("TICKET_ENTRY expected=", chapter, " actual=", game.field_chapter(),
				" paused=", paused, " ticket=", _panel.visible, " menu=", menus.is_open(),
				" active=", _cinema.active if is_instance_valid(_cinema) else false)
	u.check(ok, "entered chapter %d" % chapter)
	return ok


func _gate() -> void:
	_policy.pending = true
	_tap(_menu.induction_button)
	if not await _reach_play(1):
		return
	u.check(_policy.calls.is_empty(), "all Belfry entry is free")
	game.open_main_menu()
	await _draws(6)
	_tap(_menu.foundry_button)
	if not await _reach_play(2):
		return
	u.check(_policy.calls.is_empty(), "opening of Foundry remains free")
	game.player.invulnerable = true
	mission._shut_valve(_first)
	if not await _reach_play(2):
		return
	u.check(_policy.calls.is_empty() and mission.shut_order == [_first], "first wheel remains free")
	var release: Node = level.get_node("PressureRelease")
	var camera: Camera3D = game.player.camera
	var offset: Vector2 = Vector2(camera.h_offset, camera.v_offset)
	release.strike.connect(func() -> void: _impulses += 1)
	release.finished.connect(func() -> void: _releases += 1)
	mission._shut_valve(_last)
	mission._start_core()
	await _draws(4)
	u.check(_policy.calls.is_empty() and not _panel.visible, "pressure before policy")
	u.check(game.v2_intro_playing() and game.desktop_input.blocked, "pressure locks controls")
	u.check(mission.gate_held and paused and mission.core_state == &"hot", "pressure cannot admit")
	var frozen: float = mission.stats.time
	for i: int in 2:
		game.pause()
		game.resume()
		game.continue_from_checkpoint()
		game.restart_level()
		game.start_induction(4)
		mission.resume_gate()
	await _draws(12)
	u.check(paused and is_equal_approx(frozen, mission.stats.time), "no resume during release")
	u.check(_policy.calls.is_empty() and game.level == level, "no route change during release")
	if not await _wait_panel(false, true):
		return
	u.check(_impulses == 1 and _releases == 1, "one impact before check")
	u.check(offset.is_equal_approx(Vector2(camera.h_offset, camera.v_offset)), "camera restored")
	_fresh = mission.checkpoint_id
	u.check(_fresh == StringName("m2_valve_%s" % _last), "second wheel saved before policy")
	u.check(game.settings.furnace_first == _first, "save only a map position")
	var pos: Vector3 = game.player.global_position
	var count: int = mission.pending_spawns()
	var clock: float = mission.stats.time
	for i in 3:
		_panel._retry()
		_panel._back()
		game.continue_from_checkpoint()
		game.start_induction(4)
		game.restart_level()
		mission.resume_gate()
	await _draws(18)
	u.check(_policy.calls.size() == 1, "no overlapping policy checks")
	u.check(
			game.player.global_position == pos and is_equal_approx(clock, mission.stats.time),
			"frozen simulation"
	)
	u.check(game.desktop_input.blocked and not game.gameplay_hud_visible(), "input blocked")
	u.check(
			mission.pending_spawns() == count and not mission.fired.has(&"core_wave"),
			"no early wave"
	)
	u.check(mission.gate_held and mission.core_state == &"hot", "no premature cooling")
	await u.screenshot("waiting")
	_policy.answered.emit(false)
	_panel._retry()
	_panel._back()
	u.check(_policy.calls.size() == 1 and _panel.visible, "release guarded after denied answer")
	if not await _wait_panel():
		return
	await u.screenshot("unconfirmed")
	_tap(_panel.leave)
	await _draws(7)
	u.check(
			not _panel.visible and menus.v2_menu_visible() and game.level == level,
			"offer declined to menu"
	)
	u.check(
			mission.has_checkpoint() and mission.gate_held and mission._core_t == 0.0,
			"decline preserves position"
	)
	await u.screenshot("bookmarked")


func _live_retry() -> void:
	_tap(_menu.foundry_button)
	if not await _wait_panel(true):
		return
	await u.screenshot("resume")
	_tap(_panel.leave)
	await _draws(6)
	u.check(
			menus.v2_menu_visible() and _policy.calls.size() == 1,
			"bookmark choice can be cancelled"
	)
	_tap(_menu.foundry_button)
	if not await _wait_panel(true):
		return
	_policy.pending = false
	_policy.approved = false
	_tap(_panel.proceed)
	if not await _wait_panel():
		return
	u.check(
			game.level == level and _policy.calls.size() == 2 and mission.gate_held,
			"same checkpoint rechecked"
	)
	_tap(_panel.proceed)
	if not await _wait_panel():
		return
	u.check(_impulses == 1 and _releases == 1, "never replay during retries")
	u.check(_policy.calls.size() == 3 and mission.core_state == &"hot", "one manual retry")
	_tap(_panel.leave)
	await _draws(8)


func _restore() -> void:
	# Force the previous level out of memory, then read the saved device
	# profile. Loading it never confirms access, even on the same machine.
	_tap(_menu.induction_button)
	if not await _reach_play(1):
		return
	game.settings.furnace_first = &""
	game.settings.load_settings()
	u.check(game.settings.furnace_first == _first, "bookmark in isolated profile")
	game.open_main_menu()
	root.size = Vector2i(844, 390)
	await _draws(10)
	_tap(_menu.foundry_button)
	if not await _wait_panel(true):
		return
	_tap(_panel.proceed)
	if not await _wait_panel():
		return
	level = game.level
	mission = level.get_node("Mission")
	_cinema = level.get_node("Orders")
	u.check(
			mission.shut_order == [_first, _last] and mission.checkpoint_id == _fresh,
			"same ordered checkpoint"
	)
	u.check(
			mission.gate_held and not mission.steam_on and mission.core_state == &"hot",
			"no policy saved"
	)
	u.check(not level.get_node("PressureRelease")._spent, "no pressure on cold restore")
	u.check(mission.deck.is_open() and _policy.calls.size() == 4, "restored deck and fresh check")
	var spot: Node3D = level.get_node("Checkpoints/CP_%s" % _last)
	u.check(
			game.player.global_position.distance_to(spot.global_position) < 0.01,
			"position matches last wheel"
	)
	_policy.pending = true
	_tap(_panel.proceed)
	if not await _wait_panel(false, true):
		return
	_policy.answered.emit(true)
	await _draws(4)
	u.check(
			mission.core_state == &"cooling" and _cinema.index == 23 and not _cinema.active,
			"access starts live cooling radio"
	)
	u.check(
			_policy.calls.size() == 5 and not mission.gate_held and mission.fired.has(&"core_wave"),
			"one cooling wave"
	)
	u.check(not _panel.visible and game.gameplay_hud_visible(), "live radio hands back controls")
	if not await _reach_play(2):
		return
	u.check(game.player.camera.current and game.touch.visible, "playable return with active lens")
	# An end card after a completed crossing forgets the bookmark.
	game._on_v2_completed(mission.stats)
	await _draws(5)
	u.check(
			game.settings.furnace_first == &"" and menus._field_end.visible,
			"finished route cleared"
	)
	game.settings.load_settings()
	u.check(game.settings.furnace_first == &"", "cleared on disk")
	_policy.pending = false


func _later() -> void:
	var old: Node = game.level
	_tap(menus._field_end.forward)
	if not await _wait_panel():
		return
	u.check(
			menus._field_end.is_visible_in_tree() and old == game.level,
			"result retained until access"
	)
	_tap(_panel.leave)
	await _draws(4)
	u.check(menus._field_end.is_visible_in_tree() and old == game.level, "back returns to result")
	_policy.approved = true
	_tap(menus._field_end.forward)
	if not await _reach_play(3):
		return
	_policy.approved = false
	game.open_main_menu()
	await _draws(8)
	for button: Button in [_menu.yard_button, _menu.registry_button, _menu.dawn_button]:
		var count: int = _policy.calls.size()
		_tap(button)
		if not await _wait_panel():
			return
		u.check(_policy.calls.size() == count + 1, "fresh check on " + button.name)
		_tap(_panel.leave)
		await _draws(6)
		u.check(
				menus.v2_menu_visible() and game.field_chapter() == 3,
				"menu remains at prior chapter"
		)
	var requested: int = _policy.calls.size()
	game._on_start_requested(&"root", game.dawn_path)
	if not await _wait_panel():
		return
	u.check(_policy.calls.size() == requested + 1 and game.field_chapter() == 3, "legacy route guarded")
	_tap(_panel.leave)
	await _draws(5)
	game.settings.mark_furnace(_first)
	_tap(_menu.foundry_button)
	if not await _wait_panel(true):
		return
	_tap(_panel.restart)
	if await _reach_play(2):
		u.check(mission.shut_order.is_empty() and not mission.gate_held, "free replay from start")
		u.check(game.settings.furnace_first == &"", "replay deliberately clears bookmark")
	game.open_main_menu()
	await _draws(6)


func _rehearsal() -> void:
	_policy.preview = true
	_policy.approved = true
	var count: int = _policy.calls.size()
	_tap(_menu.dawn_button)
	if not await _wait_panel():
		return
	u.check(
			not _panel._tried and _policy.calls.size() == count,
			"preview is explicit before local continue"
	)
	await u.screenshot("preview")
	_tap(_panel.proceed)
	if await _reach_play(5):
		u.check(_policy.calls.size() == count + 1, "one local preview action")
