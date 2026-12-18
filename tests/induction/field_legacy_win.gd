extends "res://tests/induction/field_through.gd"
## Positive control for the Grey Line campaign isolation checks. Start with a
## v1 save in a private HOME, visit the two chapters, then actually earn a
## campaign win. A separate process verifies the persisted unlock and menu.

const LegacyPilot = preload("res://tests/d54/m2_check.gd")
const LEGACY_MARKER := "FIELD_LEGACY_WIN_RESULT"
const LEGACY_ROOT := "res://tmp/answer/ledger/"
const PREVIOUS_BEST := 287.25


func _run() -> void:
	u = Util.new(self)
	var phase: String = _arg("phase", "")
	var home: String = OS.get_environment("HOME").simplify_path()
	var folder: String = home.get_base_dir()
	if (
			phase not in ["play", "restart"]
			or folder.get_base_dir() != ProjectSettings.globalize_path(LEGACY_ROOT).trim_suffix("/")
			or home != folder.path_join("home")
			or not OS.get_user_data_dir().simplify_path().begins_with(home + "/")
			or u.out_dir != folder.path_join(phase)
			or DisplayServer.get_name() == "headless"
	):
		push_error(
				"Use field_legacy_win.py with an isolated test directory and the native renderer"
		)
		quit(2)
		return
	if phase == "play":
		if not _write_fixture():
			u.finish(LEGACY_MARKER)
			return
	elif not FileAccess.file_exists(SAVE):
		u.check(false, "restart requires the completed fixture")
		u.finish(LEGACY_MARKER)
		return
	_guide = true
	_rendered = true
	_screens = _arg("shots", "off") == "on"
	order.assign(
			[&"low", &"high"] if _arg("order", "high_low") == "low_high" else [&"high", &"low"]
	)
	rng.seed = 5402
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	menus = game.menus
	objective = game.objective
	for frame: int in 1800:
		if not game.boot_loading():
			break
		await process_frame
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68.0, 0.0, 68.0, 24.0)
	await u.frames(36)
	_before = _snapshot()
	u.data["profiles"] = { "launch": _before }
	u.data["timeline"] = _timeline
	u.data["levels"] = _started
	u.data["phase"] = phase
	u.check(menus.v2_menu_visible() and paused, "booted into the paused menu")
	_verify_settings(_before, phase == "restart")
	if phase == "restart":
		await _selection(true)
	else:
		if _arg("route", "both") == "both":
			# Keep the ordinary two-chapter walk. The original campaign entry
			# follows only after both field reports have been dismissed.
			await _play()
			u.check(_started == ["field_belfry", "field_foundry"], "two isolated field chapters")
			u.check(victories == 1 and menus.v2_menu_visible(), "returned from second report")
		else:
			await _short_visit()
		if u.failures.is_empty():
			_compare("before_campaign")
			await _legacy_win()
	u.finish(LEGACY_MARKER)


func _write_fixture() -> bool:
	if FileAccess.file_exists(SAVE):
		u.check(false, "refuse to replace a save")
		return false
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	cfg.set_value("progress", "training_done", true)
	cfg.set_value("progress", "campaign_unlocked", 2)
	cfg.set_value("progress", "armor_tier", 2)
	cfg.set_value("progress", "armor_tier_seen", 2)
	cfg.set_value("progress", "campaign_best", { "d54_belfry": PREVIOUS_BEST })
	cfg.set_value("input", "touch_sensitivity", 1.2)
	cfg.set_value("input", "mouse_sensitivity", 0.9)
	cfg.set_value("video", "fov", 67.0)
	cfg.set_value("audio", "Music", 0.7)
	cfg.set_value("graphics", "quality", "medium")
	var written: bool = cfg.save(SAVE) == OK
	u.check(written, "private fixture saved")
	return written


func _verify_settings(snapshot: Dictionary, won: bool) -> void:
	var required: int = 3 if won else 2
	u.check(snapshot.unlocked == required and snapshot.tier == required, "mission and armour tier")
	u.check(snapshot.read == 2 and snapshot.training, "training and acknowledgement retained")
	u.check(snapshot.best.get("d54_belfry") == PREVIOUS_BEST, "first chapter best untouched")
	u.check(snapshot.best.size() == required - 1, "no field chapter keys in best times")
	u.check(snapshot.best.has("d54_foundry") == won, "foundry best follows a campaign win")
	u.check(snapshot.touch == 1.2 and snapshot.mouse == 0.9, "retained sensitivity")
	u.check(snapshot.fov == 67.0 and snapshot.quality == &"medium", "retained visual preferences")
	u.check(is_equal_approx(snapshot.volume[&"Music"], 0.7), "retained music level")
	u.check(snapshot.sha256.length() == 64, "campaign file readable")


func _short_visit() -> void:
	root.get_node("CombatEvents").level_started.connect(_started_level)
	_tap(menus.v2_main_menu().foundry_button)
	if not await _wait_level(game.foundry_path):
		return
	var shot: Node = game.level.get_node("Orders")
	for frame: int in 240:
		if not shot.preparing and shot.elapsed > 0.4:
			break
		await process_frame
	u.check(game.campaign_index == -1 and shot.active, "field entry outside campaign")
	_tap(shot.get_node("HudLayer/Film/Skip"))
	await u.frames(12)
	u.check(game.player.field_mode and not paused, "field controls live")
	await _pause_to_menu()
	u.check(_started == ["field_foundry"], "one short visit")


func _selection(unlocked: bool) -> void:
	_tap(menus.select_button())
	await u.frames(18)
	var page: Control = menus.mission_select()
	u.check(page.is_visible_in_tree() and not page.mission_button(1).disabled, "foundry available")
	u.check(page.mission_button(2).disabled != unlocked, "subsequent unlock reflects save")
	await u.screenshot("campaign_after" if unlocked else "campaign_before")


func _legacy_win() -> void:
	await _selection(false)
	_tap(menus.mission_select().mission_button(1))
	if not await _wait_level(SCENE):
		return
	await u.frames(30)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	u.check(game.campaign_index == 1 and not game.is_field_level(), "campaign mission two")
	u.check(_started.back() == "d54_foundry" and level.scene_file_path == SCENE, "original map")
	u.check(not level.has_node("Orders") and not player.field_mode, "no field presentation")
	u.check(player.armor_tier == 2 and not player.weapons.has_weapon(&"rail"), "campaign kit")
	u.check(player.view_model.is_visible_in_tree() and player.camera.current, "first-person view")
	u.check(not player.invulnerable and not player.locked and not paused, "unmodified player")
	_compare("campaign_entry")
	await u.screenshot("original_play")
	# Only use synchronous input decisions. Never invoke the D54 fixture,
	# its direct map entry, its completion logic or the docs-writing pilot.
	var driver: LegacyPilot = LegacyPilot.new()
	driver.game = game
	driver.menus = menus
	driver.level = level
	driver.mission = mission
	driver.player = player
	driver.intent = intent
	driver.objective = objective
	driver.order.assign(order)
	driver.rng.seed = 5402
	player.set_input_owner(&"script")
	var clock: float = 1.0 / float(Engine.physics_ticks_per_second)
	for tick: int in 10800:
		await physics_frame
		if menus.v2_end_visible() or not player.alive:
			break
		driver._game_t += clock
		driver._pilot(clock)
		if tick % 600 == 0:
			_mark("campaign " + String(mission.current_step()))
	driver.free()
	intent.clear()
	await u.frames(12)
	var won: bool = game.last_results.get("won", false)
	u.check(won and player.alive and paused, "ordinary campaign victory")
	if not won:
		return
	var result: Dictionary = menus.v2_end_data()
	var next: Button = menus.v2_end_button(&"next")
	u.check(
			menus.v2_end_visible() and menus.v2_end_panel().name != &"FieldEpilogue",
			"standard results"
	)
	u.check(result.kind == &"won" and result.campaign_index == 1, "original victory")
	u.check(result.has_next and next.is_visible_in_tree() and next.has_focus(), "next focused")
	u.check(
			result.stats.mission_id == &"d54_foundry" and result.stats.valves_shut == 2,
			"valves shut"
	)
	u.check(result.new_best and result.previous_best < 0.0 and result.best > 0.0, "first record")
	u.check(result.unlocked_tier == 3 and result.best == result.stats.time, "actual elapsed time")
	u.data["campaign_result"] = result
	var after: Dictionary = _snapshot()
	u.data.profiles["campaign_win"] = after
	_verify_settings(after, true)
	u.check(after.sha256 != _before.sha256, "earned campaign change written")
	u.check(after.best.d54_foundry == result.best, "saved best from real mission")
	_mark("campaign victory")
	await u.screenshot("campaign_report")
