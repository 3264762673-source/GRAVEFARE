extends SceneTree
## D54-INT old-save compatibility (docs/execution/D54-INT.md 要做 2, docs/plan.md "D-54 技术方案" 存档).
## Rendered, from the real entry scene. The game's GameSettings is pointed at an isolated fixture
## (user://d54_int_fixture/old.cfg) before anything is saved; the real settings file is never written.
## Old-format file: campaign_unlocked=5, campaign_best={v2_hall: 200, v2_spire: 500}, armor_tier=5
## (plus volumes and an unknown key). Checks:
##   - load: unlock 5 carried over, old best entries readable, armour Mk.V;
##   - main menu: 继续战役 · <furthest existing new mission>; real click on 任务选择: five rows with
##     the new names, every existing new mission enterable (missing M4 / M5 read 制作中), no old name;
##   - real click on row 1 starts d54_belfry as campaign mission 1 with armour Mk.V;
##   - a re-save (setting change) keeps v2_hall / v2_spire and the unknown key in the file;
##   - a new-mission win (mission `completed` emitted by the fixture: shortcut, not gameplay) writes
##     the new key d54_belfry, keeps both old keys, never lowers the unlock (still 5);
##   - a fresh GameSettings on the same file reads all three times; the game path is restored.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/int_save_compat.gd --label D54-INT-SAVE
## Prints D54_INT_SAVE_RESULT checks=C failures=F.

const Util = preload("res://tests/doom/check_util.gd")
const SettingsScript := preload("res://game/hud/game_settings.gd")
const FIXTURE_DIR := "user://d54_int_fixture"
const DEFAULT_NAMES: Array[String] = ["Silent Belfry", "Furnace Cut-off", "Coffin Rail", "Reclaim the Holy Core", "Dawn Evacuation"]
const Text := preload("res://localization/game_text.gd")
var mission_names: Array[String] = []
const OLD_NAMES: Array[String] = ["修道院中继站", "圣骸库", "城墙炮台", "熔炉圣殿", "异巢尖塔"]

var u: Util
var game: Node
var menus: Node
var settings: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	settings = game.get_node("GameSettings")
	while game.boot_loading():
		await process_frame
	await _wait(0.5)
	var real_path := String(settings.get("path"))
	u.check(real_path == SettingsScript.PATH, "game settings start on the real path")
	var old_path := _write_old_fixture()
	settings.set("path", old_path)
	settings.call(&"load_settings")
	u.data["fixture"] = ProjectSettings.globalize_path(old_path)
	await _load_checks()
	await _menu_checks()
	await _entry_and_win_checks(old_path)
	settings.set("path", real_path)
	u.check(String(settings.get("path")) == SettingsScript.PATH, "game settings path restored")
	u.finish("D54_INT_SAVE_RESULT")


func _write_old_fixture() -> String:
	DirAccess.make_dir_recursive_absolute(FIXTURE_DIR)
	var path := FIXTURE_DIR.path_join("old.cfg")
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	cfg.set_value("audio", "Master", 0.4)
	cfg.set_value("input", "mouse_sensitivity", 1.3)
	cfg.set_value("progress", "training_done", true)
	cfg.set_value("progress", "campaign_unlocked", 5)
	cfg.set_value("progress", "campaign_best", {"v2_hall": 200.0, "v2_spire": 500.0})
	cfg.set_value("progress", "armor_tier", 5)
	cfg.set_value("custom", "keep", "yes")
	cfg.save(path)
	return path


func _load_checks() -> void:
	u.check(int(settings.get("campaign_unlocked")) == 5, "old unlock 5 carried over")
	u.check(int(settings.get("armor_tier")) == 5, "old armour stage Mk.V carried over")
	u.check(
			is_equal_approx(float(settings.call(&"campaign_best_time", &"v2_hall")), 200.0)
			and is_equal_approx(float(settings.call(&"campaign_best_time", &"v2_spire")), 500.0),
			"old best entries readable"
	)
	var campaign: Resource = game.get("campaign")
	var ids: Array[String] = []
	for i in int(campaign.call(&"count")):
		ids.append(String(campaign.call(&"mission", i).get("id")))
	u.data["campaign_ids"] = ids
	u.check(
			ids == ["d54_belfry", "d54_foundry", "d54_railyard", "d54_reliquary", "d54_dawn"],
			"campaign table is the five D-54 missions (%s)" % str(ids)
	)
	await _frames(2)


func _menu_checks() -> void:
	game.call(&"open_main_menu")
	await _frames(6)
	var campaign: Resource = game.get("campaign")
	var furthest := 0
	var available: Array[bool] = []
	for i in 5:
		mission_names.append(Text.text("d54.campaign.m%d.name" % (i + 1), DEFAULT_NAMES[i], {}))
		available.append(bool(campaign.call(&"available", i)))
		if available[i]:
			furthest = i
	u.data["available"] = available
	var start: Button = menus.call(&"start_mission_button")
	u.check(
			start.text == Text.text("v2.campaign.continue", "Continue campaign · {name}", {"name": mission_names[furthest]}),
			"main menu continues at the furthest existing new mission (%s)" % start.text
	)
	# The five current chapter rows replaced the D54 selection shortcut.
	# Open the retained campaign page, then click the real mission button.
	var station: Control = menus.call(&"v2_main_menu")
	u.check(station.is_visible_in_tree() and menus.v2_menu_visible(), "station opened after reading legacy settings")
	u.check(settings.furnace_first == &"" and settings.route_stamps == 0, "a legacy unlock is not a new ticket or route stamp")
	station.call(&"open_mission_select")
	await _frames(10)
	var page: Control = menus.call(&"mission_select")
	u.check(page.is_visible_in_tree(), "legacy mission list is visible")
	var names_ok := true
	var enter_ok := true
	var old_seen := false
	var rows: Array = []
	for i in 5:
		var row: Button = page.call(&"mission_button", i)
		if row == null or not row.is_visible_in_tree():
			names_ok = false
			enter_ok = false
			continue
		rows.append([row.text, row.disabled, String(page.call(&"info_text", i))])
		names_ok = names_ok and row.text.contains(mission_names[i])
		for old in OLD_NAMES:
			old_seen = old_seen or row.text.contains(old)
		if available[i]:
			enter_ok = enter_ok and not row.disabled
		else:
			enter_ok = enter_ok and row.disabled and String(page.call(&"info_text", i)) == Text.text("v2.campaign.in_production", "In production", {})
	u.data["rows"] = rows
	u.check(names_ok, "five rows with the new names")
	u.check(not old_seen, "no old mission name in the list")
	u.check(enter_ok, "every existing new mission is enterable with the old unlock; missing missions stay disabled")
	await _wait(0.3)
	u.data["shot_select"] = await u.screenshot("int_select_old_save")


func _entry_and_win_checks(old_path: String) -> void:
	var page: Control = menus.call(&"mission_select")
	await _click(page.call(&"mission_button", 0))
	var level: Node = null
	for i in 600:
		await process_frame
		level = game.get("level")
		if level != null and String(level.get("level_id")) == "d54_belfry":
			break
	u.check(
			level != null and String(level.get("level_id")) == "d54_belfry"
			and int(game.get("campaign_index")) == 0,
			"row 1 starts d54_belfry as campaign mission 1"
	)
	await _frames(20)
	var intro: Node = level.get_node_or_null("IntroShot") if level != null else null
	if intro != null and bool(intro.get(&"active")):
		await _key(KEY_SPACE)
		await _frames(10)
	var player: Node = game.get("player")
	u.check(int(player.get("armor_tier")) == 5, "player enters M1 as Mk.V (old armour stage)")
	# Re-save through a normal setting change: old keys and the unknown key stay in the file.
	settings.call(&"set_value", &"mouse_sensitivity", 1.4)
	var saved := ConfigFile.new()
	saved.load(old_path)
	var best: Dictionary = saved.get_value("progress", "campaign_best", {})
	u.check(
			is_equal_approx(float(best.get("v2_hall", 0.0)), 200.0)
			and is_equal_approx(float(best.get("v2_spire", 0.0)), 500.0),
			"re-save keeps the old best keys (%s)" % str(best)
	)
	u.check(
			String(saved.get_value("custom", "keep", "")) == "yes"
			and is_equal_approx(float(saved.get_value("audio", "Master", 0.0)), 0.4),
			"re-save keeps the unknown key and volume"
	)
	# New-mission win (fixture shortcut: the mission's own completed signal with stats).
	var mission: Node = level.get_node("Mission")
	mission.emit_signal(&"completed", {"mission_id": &"d54_belfry", "time": 250.0, "kills": 60, "melee_kills": 10,
		"damage_taken": 300.0, "armor_gained": 40.0, "peak_alive": 12, "seed": 1})
	await _frames(4)
	u.check(bool(menus.call(&"v2_end_visible")), "win shows the interstage results")
	var text := String(menus.call(&"v2_end_text"))
	u.data["end_text"] = text
	u.check(text.contains(Text.text("v2.campaign.won", "Mission complete: {name}", {"name": mission_names[0]})), "interstage title uses the new name")
	saved = ConfigFile.new()
	saved.load(old_path)
	best = saved.get_value("progress", "campaign_best", {})
	u.data["best_after_win"] = best
	u.check(is_equal_approx(float(best.get("d54_belfry", 0.0)), 250.0), "new win writes the new key d54_belfry")
	u.check(
			is_equal_approx(float(best.get("v2_hall", 0.0)), 200.0)
			and is_equal_approx(float(best.get("v2_spire", 0.0)), 500.0),
			"old keys still in the file after the win"
	)
	u.check(int(saved.get_value("progress", "campaign_unlocked", 0)) == 5, "unlock stays 5 after an M1 win")
	u.check(int(saved.get_value("progress", "armor_tier", 0)) == 5, "armour stays Mk.V after an M1 win")
	var reread: Node = SettingsScript.new()
	reread.set("path", old_path)
	root.add_child(reread)
	u.check(
			is_equal_approx(float(reread.call(&"campaign_best_time", &"d54_belfry")), 250.0)
			and is_equal_approx(float(reread.call(&"campaign_best_time", &"v2_hall")), 200.0)
			and int(reread.get("campaign_unlocked")) == 5,
			"a fresh GameSettings reads old and new times"
	)
	reread.queue_free()
	(menus.call(&"v2_end_button", &"menu") as Button).pressed.emit()
	await _frames(4)


func _click(control: Control) -> void:
	var at: Vector2 = root.get_final_transform() * control.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await _frames(2)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
		await _frames(2)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true).timeout
