extends "res://tests/seven/through_ticket.gd"
## Isolated player gestures at a denied checkpoint. No purchase or live account.
## Keep the same overlay mounted through every language and access transition.


func _run() -> void:
	u = Util.new(self)
	if not u.out_dir.is_absolute_path():
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_draw = DisplayServer.get_name() != "headless"
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	_panel = game.ticket
	_menu = menus.v2_main_menu()
	if not _draw:
		game.open_main_menu()
	else:
		for frame: int in 1200:
			if not game.boot_loading():
				break
			await process_frame
	game.settings.path = u.out_dir.path_join("wall.cfg")
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 22)
	var expected: bool = ProjectSettings.get_setting("gamewave/offer_platform_plus", false)
	u.check(_panel.policy.offers_plus() == expected, "SDK feature agrees with paid profile")
	_policy = await load("res://tests/seven/night_ticket.gd").open(game)
	_policy.plus_enabled = true
	_policy.approved = false
	game.start_induction(3)
	if await _wait_panel():
		await _membership()
		if OS.get_cmdline_user_args().has("matrix") and u.failures.is_empty():
			await _layouts()
		if u.failures.is_empty():
			await _recover()
	game.open_main_menu()
	await _draws(3)
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("MERCER_WALL_RESULT")


func _membership() -> void:
	u.check(_policy.dialogs == 0 and _policy.calls.size() == 1, "no automatic dialog")
	u.check(_panel.plus.visible and not _panel.plus.disabled, "separate opt-in Plus choice")
	u.check(_panel.plus.get_theme_stylebox("normal") is StyleBoxTexture, "painted option")
	await u.screenshot("offer")
	_tap(_panel.plus)
	await _draws(4)
	u.check(_panel.waiting and _policy.dialogs == 1, "gesture reaches one dialog")
	for attempt: int in 4:
		_panel._retry()
		_panel._back()
		_panel._open_plus()
		game.start_induction(4)
	u.check(_policy.calls.size() == 1 and _policy.dialogs == 1, "no double submit")
	u.check(_panel.visible and paused and _panel.leave.disabled, "locked behind Host")
	_policy.plus_answered.emit("cancelled")
	if not await _wait_panel():
		return
	u.check(_panel.plus.visible and _policy.calls.size() == 1, "cancel retains choice")
	_tap(_panel.plus)
	await _draws(3)
	_policy.plus_answered.emit("pending")
	if not await _wait_panel():
		return
	u.check(not _panel.plus.visible and _policy.dialogs == 2, "pending hides another payment")
	await u.screenshot("pending")
	_tap(_panel.proceed)
	if not await _wait_panel():
		return
	u.check(_policy.dialogs == 2 and _policy.calls.size() == 2, "manual retry only queries access")
	u.check(not _panel.plus.visible, "unresolved payment still protected")
	_tap(_panel.leave)
	await _draws(5)
	game.start_induction(4)
	if not await _wait_panel():
		return
	u.check(not _panel.plus.visible and _policy.dialogs == 2, "pending survives menu return")
	_tap(_panel.leave)
	await _draws(5)
	# Separate test cases, each representing a new authenticated launch.
	for outcome: String in ["country_not_supported", "unavailable", "failed", "already_member", "success"]:
		_panel._plus_status = ""
		var before: int = _policy.calls.size()
		game.start_induction(3)
		if not await _wait_panel():
			return
		_tap(_panel.plus)
		await _draws(3)
		_policy.plus_answered.emit(outcome)
		if not await _wait_panel():
			return
		var active: bool = outcome in ["already_member", "success"]
		u.check(_policy.calls.size() == before + (2 if active else 1), outcome + " policy count")
		u.check(_panel.visible and game.field_chapter() != 3, outcome + " cannot unlock alone")
		if active:
			u.check(not _panel.plus.visible, "no upsell for active membership")
		_tap(_panel.leave)
		await _draws(4)
	_panel._plus_status = ""
	game.start_induction(3)
	await _wait_panel()


func _layouts() -> void:
	var text: Script = load("res://localization/game_text.gd")
	var count: int = 0
	var checks: int = _policy.calls.size()
	var dialogs: int = _policy.dialogs
	# A temporary test-only chapter change exercises the extra sentence
	# displayed at the furnace. It does not create a bookmark or permission.
	_panel._chapter = 2
	var options: Array = JSON.parse_string(FileAccess.get_file_as_string("res://manifest.json")).game.supported_languages
	for code: String in options:
		if code.is_empty():
			continue
		i18n.set_language(code)
		for viewport: Vector2i in [Vector2i(640, 360), Vector2i(844, 390), Vector2i(960, 540), Vector2i(1024, 768)]:
			root.size = viewport
			await _draws(4)
			for status: String in ["", "pending", "success", "country_not_supported"]:
				_panel._plus_status = status
				_panel._refresh()
				await _draws(3)
				_check_contents("%s %s %s" % [code, viewport, status])
				if _draw and viewport.x == 844 and status == "" and code in ["en", "zh", "id", "ja", "ko", "de", "th", "pl"]:
					await u.screenshot("offer_" + code)
				count += 1
			_panel._plus_status = ""
			_panel._choosing = true
			_panel.restart.show()
			_panel._refresh()
			await _draws(3)
			_check_contents("%s %s resume" % [code, viewport])
			count += 1
			_panel._choosing = false
			_panel.restart.hide()
			_panel._refresh()
	u.check(_policy.calls.size() == checks and _policy.dialogs == dialogs, "language never rechecks")
	u.data["layout_cases"] = count
	_panel._chapter = 3
	i18n.set_language("en")
	root.size = Vector2i(844,390)
	await _draws(6)


func _check_contents(label: String) -> void:
	var safe: Vector4 = game.touch.safe_insets()
	var rect := Rect2(safe.x, safe.y, _panel.size.x - safe.x - safe.z, _panel.size.y - safe.y - safe.w)
	var box: Control = _panel.get_node("Inset/Center/Case")
	u.check(rect.grow(1.0).encloses(box.get_global_rect()), label + " card " + str(box.get_global_rect()) + " vs " + str(rect))
	for id: String in ["Route", "Title", "Detail", "State", "Echo"]:
		var node: Label = _panel.get_node("%" + id)
		if not node.is_visible_in_tree():
			continue
		u.check(not node.text.is_empty(), label + " text " + id)
		u.check(node.get_visible_line_count() == node.get_line_count(), label + " lines " + id)
		u.check(rect.grow(1.0).encloses(node.get_global_rect()), label + " safe " + id)
	var prior: Rect2
	for action: Button in [_panel.plus, _panel.proceed, _panel.restart, _panel.leave]:
		if not action.visible:
			continue
		var current: Rect2 = action.get_global_rect()
		u.check(rect.grow(1.0).encloses(current), label + " safe " + action.name)
		u.check(not current.intersects(prior) and current.size.y >= 70.0, label + " target " + action.name)
		u.check(action.get_minimum_size().x <= current.size.x + 0.5, label + " text " + action.name)
		prior = current


func _recover() -> void:
	var count: int = _policy.calls.size()
	_policy.pending = true
	_tap(_panel.plus)
	await _draws(3)
	_policy.plus_answered.emit("success")
	await _draws(3)
	u.check(_panel.waiting and game.field_chapter() != 3, "Plus success waits for host")
	u.check(_policy.calls.size() == count + 1, "one policy refresh")
	_policy.answered.emit(true)
	if not await _reach_play(3):
		return
	u.check(not _panel.visible and game.gameplay_hud_visible(), "eligible guest resumes")
	var playing: Node = game.level
	_policy.pending = false
	_policy.approved = false
	game.start_induction(4)
	if not await _wait_panel():
		return
	u.check(paused and not game.gameplay_hud_visible() and game.desktop_input.blocked, "direct entry pauses play")
	_tap(_panel.leave)
	await _draws(4)
	u.check(not paused and playing == game.level and game.gameplay_hud_visible(), "direct decline restores play")
