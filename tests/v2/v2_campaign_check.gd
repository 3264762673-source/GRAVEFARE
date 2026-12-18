extends SceneTree
## D40-CAMPAIGN (docs/design_v2.md §15.2, docs/execution/D40-CAMPAIGN.md, D40-AC-01), rendered, from
## the real entry scene. M2 / M3 are replaced by fixture missions (tests/v2/fixtures/) in a campaign
## copy assigned to game_root.campaign, so the chain runs without the real scenes:
##   fresh main menu "开始任务" -> M1 + intro shot -> title card -> win -> interstage results
##   (rating, 新纪录, 下一关 focused) -> 重玩本关 (fresh M1, load timing, slower keeps best) ->
##   下一关
##   (fixture M2, load timing, standard kit: no pickup weapon, no keys) -> checkpoint -> death
##   screen
##   "从检查点继续" (same level instance, full health + armour, restore_checkpoint called) -> mission
##   `failed` -> failure screen -> 重新开始本关 (fresh state) -> win with secrets / finishers ->
##   fixture M3 -> 战役完成 (per-mission time + kills, total) -> "继续战役 · <furthest>", a new
##   GameSettings reads the saved unlock and best times; mission select: locked rows refuse,
##   unlocked
##   rows start, Esc returns; real campaign rows show "制作中" while the M2 / M3 scenes are missing.
## D-54: the real table is the five D-54 missions (钟楼断讯 …); M1 is d54_belfry with its intro shot.
## The old-settings fixture keeps pre-D-54 ids (v2_hall …) on purpose: it checks an old file.
## Settings: the game's settings are saved before and restored after; the old-format fixture
## (training_done only) lives in user://d40_campaign_fixture/ and never touches the real file.
## User arg `layout`: only the main menu / mission select / end-screen layout + screenshots.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_campaign_check.gd \
##       --label D40-CAMP-check
##   engine-cli check run ... --resolution 844x390 --label D40-CAMP-layout -- layout

const Util = preload("res://tests/doom/check_util.gd")
const SettingsScript := preload("res://game/hud/game_settings.gd")
const FIXTURE_M2 := "res://tests/v2/fixtures/FixtureM2.tscn"
const FIXTURE_M3 := "res://tests/v2/fixtures/FixtureM3.tscn"
const FIXTURE_DIR := "user://d40_campaign_fixture"

var u: Util
var game: Node
var menus: Node
var settings: Node
var player: CharacterBody3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	settings = game.get_node("GameSettings")
	player = game.get("player")
	u.data["user_dir"] = OS.get_user_data_dir()
	var original := {
		"unlocked": int(settings.get("campaign_unlocked")),
		"best": (settings.get("campaign_best") as Dictionary).duplicate(),
		"training_done": bool(settings.get("training_done")),
	}
	var real_campaign: Resource = game.get("campaign")
	await _wait(0.5)
	if OS.get_cmdline_user_args().has("layout"):
		await _layout_only()
		_restore(original, real_campaign)
		await _quit()
		return
	settings.call(&"set_value", &"campaign_unlocked", 1)
	settings.call(&"set_value", &"campaign_best", {})
	settings.call(&"set_value", &"training_done", true)
	game.set("campaign", _fixture_campaign(real_campaign))
	game.call(&"open_main_menu")
	await _frames(3)
	await _first_entry()
	await _m1_win_and_replay()
	await _m2_checkpoint_fail_restart()
	await _m2_win_m3_campaign()
	await _menu_after_campaign(real_campaign)
	_old_settings_fixture()
	_restore(original, real_campaign)
	await _quit()


# ---------- Fresh campaign: main menu, mission select, first entry ----------


func _first_entry() -> void:
	var start: Button = menus.call(&"start_mission_button")
	var select: Button = menus.call(&"select_button")
	var training: Button = menus.call(&"training_button")
	u.check(start.text == "开始任务", "fresh campaign: Start mission reads 开始任务 (%s)" % start.text)
	u.check(
			select != null and select.is_visible_in_tree() and select.text == "任务选择",
			"main menu has a 任务选择 row"
	)
	u.check(
			select.get_global_rect().position.y > start.get_global_rect().position.y
			and select.get_global_rect().position.y < training.get_global_rect().position.y,
			"任务选择 sits between 开始任务 and 新兵训练"
	)
	# Mission select page: M1 open, M2 / M3 locked with the unlock hint.
	var page: Control = menus.call(&"mission_select")
	await _click(select)
	await _frames(3)
	u.check(page.is_visible_in_tree(), "任务选择 opens the mission select page")
	var rows: Array[Button] = [
		page.call(&"mission_button", 0),
		page.call(&"mission_button", 1),
		page.call(&"mission_button", 2),
	]
	u.check(
			not rows[0].disabled and rows[1].disabled and rows[2].disabled,
			"fresh: only mission 1 is enterable"
	)
	u.check(String(page.call(&"info_text", 1)) == "完成上一关解锁", "locked row says 完成上一关解锁")
	u.check(
			rows[0].text.contains("钟楼断讯")
			and rows[1].text.contains("炉心截流")
			and rows[2].text.contains("运棺铁轨"),
			"rows list the first three D-54 mission names"
	)
	u.check(root.gui_get_focus_owner() == rows[0], "focus starts on the first playable mission")
	await _wait(0.3)
	u.data["shot_select"] = await u.screenshot("d40_select_fresh")
	var level_before: Node = game.get("level")
	await _click(rows[1])
	await _wait(0.6)
	u.check(
			page.is_visible_in_tree() and game.get("level") == level_before,
			"clicking a locked mission does nothing"
	)
	game.call(&"start_campaign_mission", 1)
	await _frames(2)
	u.check(game.get("level") == level_before, "start_campaign_mission refuses a locked mission")
	await _key(KEY_ESCAPE)
	await _frames(3)
	u.check(
			not page.is_visible_in_tree() and bool(menus.call(&"v2_menu_visible")),
			"Esc returns from mission select to the main menu"
	)
	u.check(root.gui_get_focus_owner() == select, "focus returns to the 任务选择 row")
	# Start mission (real button) = continue the campaign = M1 with its intro shot.
	start.grab_focus()
	start.pressed.emit()
	for i in 120:
		if not bool(menus.call(&"v2_menu_visible")):
			break
		await process_frame
	await u.frames(5)
	var level: Node = game.get("level")
	u.check(
			String(level.get("level_id")) == "d54_belfry" and int(game.get("campaign_index")) == 0,
			"开始任务 loads campaign mission 1 (d54_belfry)"
	)
	u.check(bool(game.call(&"v2_intro_playing")), "first entry plays the M1 intro shot")
	var card: Control = game.call(&"mission_title_card")
	u.check(not bool(card.call(&"showing")), "no title card during the intro")
	level.get_node("IntroShot").call(&"skip")
	await _wait(0.6)
	u.check(
			bool(card.call(&"showing")) and String(card.call(&"card_text")) == "任务 1 · 钟楼断讯",
			"title card 任务 1 · 钟楼断讯 after the intro (%s)" % String(card.call(&"card_text"))
	)
	u.check(
			card.mouse_filter == Control.MOUSE_FILTER_IGNORE and not card.call(&"has_focus"),
			"title card ignores input"
	)
	var cr := card.get_node("Column").get_global_rect() as Rect2
	u.check(
			cr.get_center().y < root.get_visible_rect().size.y * 0.4
			and absf(cr.get_center().x - root.get_visible_rect().size.x * 0.5) < 4.0,
			"title card sits top-centre"
	)
	u.data["shot_title_card"] = await u.screenshot("d40_title_card")
	await _wait(1.8)
	u.check(not bool(card.call(&"showing")), "title card gone after 2 s")


# ---------- M1 win -> interstage -> replay -> win slower ----------


func _m1_win_and_replay() -> void:
	var weapons: Object = player.get("weapons")
	weapons.call(&"give_weapon", &"ak74n")
	get_root_node("GameState").call(&"give_key", &"red")
	u.check(bool(weapons.call(&"has_weapon", &"ak74n")), "fixture: pickup weapon given in M1")
	var mission: Node = (game.get("level") as Node).get_node("Mission")
	mission.emit_signal(&"completed", _stats(200.0, 30, 150.0))
	await _frames(3)
	u.check(bool(menus.call(&"v2_end_visible")), "M1 win shows the interstage results")
	var text := String(menus.call(&"v2_end_text"))
	var data: Dictionary = menus.call(&"v2_end_data")
	u.check(text.contains("任务完成：钟楼断讯"), "interstage title 任务完成：<关名>")
	u.check(
			text.contains("（新纪录）") and text.contains("用时 3:20") and text.contains("击杀 30"),
			"interstage stats: time, kills, new record"
	)
	u.check(
			String(data.get("rating", "")) == "S" and text.contains("评级 S"),
			"rating S (200 s <= par 360, damage 150 <= 200)"
	)
	var next: Button = menus.call(&"v2_end_button", &"next")
	var retry: Button = menus.call(&"v2_end_button", &"retry")
	var cp: Button = menus.call(&"v2_end_button", &"checkpoint")
	u.check(next.is_visible_in_tree() and next.text == "下一关", "interstage has 下一关")
	u.check(
			retry.text == "重玩本关" and not cp.is_visible_in_tree(),
			"interstage: 重玩本关, no checkpoint button"
	)
	await _frames(2)
	u.check(root.gui_get_focus_owner() == next, "下一关 is the focused primary button")
	u.check(int(settings.get("campaign_unlocked")) == 2, "win unlocks mission 2")
	u.check(
			is_equal_approx(float(settings.call(&"campaign_best_time", &"d54_belfry")), 200.0),
			"best time 200 s written"
	)
	u.check(
			_inside(
					(menus.call(&"v2_end_panel") as Control).get_global_rect(),
					root.get_visible_rect()
			),
			"interstage panel inside the viewport"
	)
	u.data["shot_interstage"] = await u.screenshot("d40_interstage_1280x720")
	# 重玩本关: fresh hall, no intro, title card again; load timing.
	var old_level: Node = game.get("level")
	u.data["replay_load"] = await _measure(func() -> void: retry.pressed.emit())
	var level: Node = game.get("level")
	u.check(
			level != old_level and String(level.get("level_id")) == "d54_belfry",
			"重玩本关 rebuilds M1"
	)
	u.check(
			not bool(game.call(&"v2_intro_playing"))
			and StringName(level.get_node("Mission").get("phase")) == &"approach",
			"replay: no intro, mission running"
	)
	u.check(
			bool((game.call(&"mission_title_card") as Control).call(&"showing")),
			"replay shows the title card"
	)
	u.check(not bool(weapons.call(&"has_weapon", &"ak74n")), "replay: pickup weapon gone")
	level.get_node("Mission").emit_signal(&"completed", _stats(260.0, 41, 300.0))
	await _frames(3)
	text = String(menus.call(&"v2_end_text"))
	u.check(
			is_equal_approx(float(settings.call(&"campaign_best_time", &"d54_belfry")), 200.0),
			"slower run keeps the best time"
	)
	u.check(
			text.contains("（最佳 3:20）") and not text.contains("新纪录"),
			"slower run shows the kept best"
	)
	u.check(
			String((menus.call(&"v2_end_data") as Dictionary).get("rating", "")) == "A",
			"rating A (260 s <= par but damage 300 > 200; <= 500)"
	)


# ---------- Fixture M2: standard kit, checkpoint continue, failure, restart ----------


func _m2_checkpoint_fail_restart() -> void:
	var weapons: Object = player.get("weapons")
	weapons.call(&"give_weapon", &"ak74n")
	get_root_node("GameState").call(&"give_key", &"red")
	var next: Button = menus.call(&"v2_end_button", &"next")
	u.data["next_load"] = await _measure(func() -> void: next.pressed.emit())
	var level: Node = game.get("level")
	u.check(
			String(level.get("level_id")) == "fixture_m2" and int(game.get("campaign_index")) == 1,
			"下一关 loads campaign mission 2"
	)
	u.check(not bool(get_root_node("GameState").call(&"has_key", &"red")), "keys do not carry over")
	u.check(not bool(weapons.call(&"has_weapon", &"ak74n")), "pickup weapons do not carry over")
	u.check(
			bool(weapons.call(&"has_weapon", &"bolter"))
			and bool(weapons.call(&"has_weapon", &"chainsword")),
			"standard kit: bolter + chainsword"
	)
	u.check(
			is_equal_approx(float(player.get("armor")), 100.0)
			and is_equal_approx(float(player.get("health")), 100.0),
			"full health and armour at mission start"
	)
	var card: Control = game.call(&"mission_title_card")
	await _wait(0.5)
	u.check(
			String(card.call(&"card_text")) == "任务 2 · 炉心截流" and bool(card.call(&"showing")),
			"title card 任务 2 · 炉心截流"
	)
	await _wait(1.8)
	# Checkpoint, then death.
	var mission: Node = level.get_node("Mission")
	mission.call(&"reach_checkpoint", &"cp_blue_key", Vector3(6.0, 0.6, -4.0))
	u.check(
			StringName(game.get("last_checkpoint")) == &"cp_blue_key",
			"game root hears checkpoint_reached"
	)
	player.global_position = Vector3(-8.0, 0.6, 8.0)
	player.call(&"take_damage", 5000.0, player.global_position + Vector3.FORWARD, &"xeno")
	u.check(not bool(player.get("alive")), "fixture: the marine dies")
	for i in 400:
		if bool(menus.call(&"v2_end_visible")):
			break
		await process_frame
	u.check(
			bool(menus.call(&"v2_end_visible"))
			and String(menus.call(&"v2_end_text")).contains("阵亡"),
			"death screen shows"
	)
	var cp: Button = menus.call(&"v2_end_button", &"checkpoint")
	var retry: Button = menus.call(&"v2_end_button", &"retry")
	u.check(cp.is_visible_in_tree() and cp.text == "从检查点继续", "death screen offers 从检查点继续")
	u.check(
			retry.text == "重新开始本关"
			and not (menus.call(&"v2_end_button", &"next") as Button).is_visible_in_tree(),
			"death screen: 重新开始本关, no 下一关"
	)
	await _frames(2)
	u.check(root.gui_get_focus_owner() == cp, "从检查点继续 is focused")
	u.data["shot_death_checkpoint"] = await u.screenshot("d40_death_checkpoint")
	cp.pressed.emit()
	await u.frames(3)
	u.check(game.get("level") == level, "checkpoint continue keeps the level (not rebuilt)")
	u.check(
			bool(player.get("alive"))
			and is_equal_approx(float(player.get("health")), 100.0)
			and is_equal_approx(float(player.get("armor")), 100.0),
			"continue: alive, full health and armour"
	)
	u.check(
			int(mission.get("restore_count")) == 1 and int(mission.get("start_count")) == 1,
			"restore_checkpoint called once, mission not restarted"
	)
	var flat := Vector2(player.global_position.x - 6.0, player.global_position.z + 4.0)
	u.check(
			flat.length() < 0.5,
			"the mission put the marine at its checkpoint (%s)" % str(player.global_position)
	)
	u.check(
			not paused
			and not bool(menus.call(&"is_open"))
			and bool(game.call(&"gameplay_hud_visible")),
			"continue: unpaused, menus closed, HUD back"
	)
	u.check(
			not bool(game.get_node("Player/DesktopInput").get("blocked")),
			"continue: input unblocked"
	)
	# Objective failure (M3 terminal style).
	mission.call(&"fail", "终端被毁")
	await _frames(3)
	var text := String(menus.call(&"v2_end_text"))
	u.check(
			bool(menus.call(&"v2_end_visible")) and text.contains("任务失败：终端被毁"),
			"failed -> 任务失败：<原因>"
	)
	u.check(cp.is_visible_in_tree(), "failure screen offers the checkpoint too")
	u.check(not text.contains("评级"), "no rating on failure")
	retry.pressed.emit()
	await u.frames(3)
	var fresh: Node = game.get("level")
	var fresh_mission: Node = fresh.get_node("Mission")
	u.check(
			fresh != level and String(fresh.get("level_id")) == "fixture_m2",
			"重新开始本关 rebuilds the mission"
	)
	u.check(
			not bool(fresh_mission.call(&"has_checkpoint"))
			and int(fresh_mission.get("start_count")) == 1,
			"restart: fresh mission state, no checkpoint"
	)
	u.check(
			bool(player.get("alive")) and is_equal_approx(float(player.get("health")), 100.0),
			"restart: full health"
	)


# ---------- M2 win -> M3 -> campaign complete ----------


func _m2_win_m3_campaign() -> void:
	var mission: Node = (game.get("level") as Node).get_node("Mission")
	mission.call(
			&"win",
			300.0,
			40,
			120.0,
			{ "secrets_found": 2, "secrets_total": 4, "finishers": 3 }
	)
	await _frames(3)
	var text := String(menus.call(&"v2_end_text"))
	u.check(
			text.contains("任务完成：炉心截流") and text.contains("秘密 2/4") and text.contains("处决 3"),
			"M2 results show secrets and finishers"
	)
	u.check(int(settings.get("campaign_unlocked")) == 3, "M2 win unlocks mission 3")
	(menus.call(&"v2_end_button", &"next") as Button).pressed.emit()
	await u.frames(3)
	var level: Node = game.get("level")
	u.check(
			String(level.get("level_id")) == "fixture_m3" and int(game.get("campaign_index")) == 2,
			"下一关 loads campaign mission 3"
	)
	await _wait(0.5)
	u.check(
			String((game.call(&"mission_title_card") as Control).call(&"card_text"))
			== "任务 3 · 运棺铁轨",
			"title card 任务 3 · 运棺铁轨"
	)
	level.get_node("Mission").call(&"win", 420.0, 120, 600.0)
	await _frames(3)
	text = String(menus.call(&"v2_end_text"))
	var data: Dictionary = menus.call(&"v2_end_data")
	u.check(
			StringName(data.get("kind", &"")) == &"campaign" and text.contains("战役完成"),
			"M3 win shows 战役完成"
	)
	u.check(
			text.contains("任务 1 · 钟楼断讯")
			and text.contains("4:20")
			and text.contains("任务 2 · 炉心截流")
			and text.contains("5:00")
			and text.contains("任务 3 · 运棺铁轨")
			and text.contains("7:00"),
			"campaign table: each mission with its time"
	)
	u.check(
			text.contains("合计") and text.contains("16:20") and text.contains("击杀 201"),
			"campaign total time 16:20 and kills 201"
	)
	u.check(
			not (menus.call(&"v2_end_button", &"next") as Button).is_visible_in_tree(),
			"no 下一关 after the campaign"
	)
	await _frames(2)
	u.check(
			root.gui_get_focus_owner() == menus.call(&"v2_end_button", &"menu"),
			"返回主菜单 focused on the campaign screen"
	)
	u.check(
			_inside(
					(menus.call(&"v2_end_panel") as Control).get_global_rect(),
					root.get_visible_rect()
			),
			"campaign panel inside the viewport"
	)
	u.data["shot_campaign"] = await u.screenshot("d40_campaign_complete_1280x720")


# ---------- Back on the menu: continue, persisted progress, mission select ----------


func _menu_after_campaign(real_campaign: Resource) -> void:
	(menus.call(&"v2_end_button", &"menu") as Button).pressed.emit()
	await _frames(4)
	var start: Button = menus.call(&"start_mission_button")
	u.check(
			bool(menus.call(&"v2_menu_visible")) and start.text == "继续战役 · 运棺铁轨",
			"main menu: 继续战役 · <furthest> (%s)" % start.text
	)
	# "Restart": a fresh GameSettings reads the same file.
	var reread: Node = SettingsScript.new()
	reread.set("path", String(settings.get("path")))
	root.add_child(reread)
	var best: Dictionary = reread.get("campaign_best")
	u.check(int(reread.get("campaign_unlocked")) == 3, "saved: campaign_unlocked = 3")
	u.check(
			is_equal_approx(float(best.get("d54_belfry", 0.0)), 200.0)
			and is_equal_approx(float(best.get("d54_foundry", 0.0)), 300.0)
			and is_equal_approx(float(best.get("d54_railyard", 0.0)), 420.0),
			"saved: best times per mission (%s)" % str(best)
	)
	reread.queue_free()
	var page: Control = menus.call(&"mission_select")
	menus.call(&"v2_main_menu").call(&"open_mission_select")
	await _frames(3)
	u.check(
			not (page.call(&"mission_button", 2) as Button).disabled
			and String(page.call(&"info_text", 2)) == "最佳 7:00",
			"unlocked mission 3 shows its best time"
	)
	await _wait(0.3)
	u.data["shot_select_progress"] = await u.screenshot("d40_select_progress_1280x720")
	# Unlocked mission 1 from the select page (real click, fade): hall, no intro (seen), title card.
	await _click(page.call(&"mission_button", 0))
	await _wait(0.7)
	await u.frames(3)
	u.check(
			String((game.get("level") as Node).get("level_id")) == "d54_belfry"
			and int(game.get("campaign_index")) == 0,
			"mission select starts an unlocked mission"
	)
	u.check(
			not bool(game.call(&"v2_intro_playing")),
			"intro only on the first entry of the session"
	)
	# Real campaign table: missing M2 / M3 scenes read 制作中 and are skipped by continue.
	game.set("campaign", real_campaign)
	game.call(&"open_main_menu")
	await _frames(3)
	var expect_index: int = 0
	for i in range(2, -1, -1):
		if bool(real_campaign.call(&"available", i)):
			expect_index = i
			break
	var expect_name := String(real_campaign.call(&"mission", expect_index).call(&"display_name"))
	u.check(
			start.text == "继续战役 · %s" % expect_name,
			"real campaign: continue = furthest existing mission (%s)" % start.text
	)
	for i in 3:
		var exists := bool(real_campaign.call(&"available", i))
		var row: Button = page.call(&"mission_button", i)
		u.check(
				row.disabled != exists and (exists or String(page.call(&"info_text", i)) == "制作中"),
				"real campaign row %d: %s" % [i + 1, "playable" if exists else "制作中, disabled"]
		)
	(
			u.data["real_available"]
	) = [
		real_campaign.call(&"available", 0),
		real_campaign.call(&"available", 1),
		real_campaign.call(&"available", 2),
	]


# ---------- Old settings file (training_done only) ----------


func _old_settings_fixture() -> void:
	DirAccess.make_dir_recursive_absolute(FIXTURE_DIR)
	var old_path := FIXTURE_DIR.path_join("old.cfg")
	var old := ConfigFile.new()
	old.set_value("meta", "version", 1)
	old.set_value("audio", "Master", 0.35)
	old.set_value("audio", "Music", 0.2)
	old.set_value("input", "mouse_sensitivity", 1.7)
	old.set_value("progress", "training_done", true)
	old.set_value("custom", "keep", "yes")
	old.save(old_path)
	var gs: Node = SettingsScript.new()
	gs.set("path", old_path)
	root.add_child(gs)
	u.check(
			int(gs.get("campaign_unlocked")) == 1
			and (gs.get("campaign_best") as Dictionary).is_empty(),
			"old file: missing keys read unlocked 1, best {}"
	)
	u.check(
			bool(gs.get("training_done"))
			and is_equal_approx(float((gs.get("volume") as Dictionary)[&"Master"]), 0.35),
			"old file: training_done and volume read"
	)
	u.check(
			bool(gs.call(&"record_campaign_win", &"v2_hall", 2, 250.0)),
			"old file: first win is a new best"
	)
	gs.call(&"record_campaign_win", &"v2_hall", 1, 300.0)
	var saved := ConfigFile.new()
	saved.load(old_path)
	u.check(
			bool(saved.get_value("progress", "training_done", false))
			and is_equal_approx(float(saved.get_value("audio", "Master", 0.0)), 0.35)
			and is_equal_approx(float(saved.get_value("audio", "Music", 0.0)), 0.2)
			and is_equal_approx(float(saved.get_value("input", "mouse_sensitivity", 0.0)), 1.7),
			"old file after save: training_done, volumes, sensitivity kept"
	)
	u.check(
			String(saved.get_value("custom", "keep", "")) == "yes"
			and int(saved.get_value("meta", "version", 0)) == 1,
			"old file after save: unknown key kept, version still 1"
	)
	u.check(
			int(saved.get_value("progress", "campaign_unlocked", 0)) == 2,
			"unlock never goes down (2 after a later 1)"
	)
	u.check(
			is_equal_approx(
					float(
							(
									saved.get_value("progress", "campaign_best", {}) as Dictionary
							).get("v2_hall", 0.0)
					),
					250.0
			),
			"best only gets smaller (250 kept over 300)"
	)
	gs.queue_free()
	# Bad values: skip the entry, keep the rest, preserve unreadable entries in the file.
	var bad := ConfigFile.new()
	bad.set_value("meta", "version", 1)
	bad.set_value("progress", "campaign_unlocked", 9)
	bad.set_value("progress", "campaign_best", { "v2_hall": "abc", "v2_bastion": 300.0 })
	var bad_path := FIXTURE_DIR.path_join("bad.cfg")
	bad.save(bad_path)
	var gs2: Node = SettingsScript.new()
	gs2.set("path", bad_path)
	root.add_child(gs2)
	var best2: Dictionary = gs2.get("campaign_best")
	u.check(int(gs2.get("campaign_unlocked")) == 5, "unlock clamped to 5 (D-40b five missions)")
	u.check(
			best2.size() == 1 and is_equal_approx(float(best2.get("v2_bastion", 0.0)), 300.0),
			"a non-number best entry is skipped, the rest kept"
	)
	gs2.call(&"record_campaign_win", &"v2_reliquary", 3, 500.0)
	var bad_saved := ConfigFile.new()
	bad_saved.load(bad_path)
	var stored: Dictionary = bad_saved.get_value("progress", "campaign_best", {})
	u.check(
			String(stored.get("v2_hall", "")) == "abc"
			and stored.has("v2_reliquary")
			and stored.has("v2_bastion"),
			"save keeps the unreadable entry untouched"
	)
	gs2.queue_free()
	var not_dict := ConfigFile.new()
	not_dict.set_value("progress", "campaign_best", "garbage")
	not_dict.set_value("progress", "campaign_unlocked", 0)
	var nd_path := FIXTURE_DIR.path_join("not_dict.cfg")
	not_dict.save(nd_path)
	var gs3: Node = SettingsScript.new()
	gs3.set("path", nd_path)
	root.add_child(gs3)
	u.check(
			(gs3.get("campaign_best") as Dictionary).is_empty()
			and int(gs3.get("campaign_unlocked")) == 1,
			"non-Dictionary best reads {}, unlock 0 clamps to 1"
	)
	gs3.queue_free()
	u.check(
			String(settings.get("path")) == "user://brainrot_settings.cfg",
			"game settings path unchanged"
	)


# ---------- Layout only (per resolution) ----------


func _layout_only() -> void:
	var view := root.get_visible_rect()
	var tag := "%dx%d" % [int(view.size.x), int(view.size.y)]
	var entries: Array[Dictionary] = [
		{ "number": 1, "name": "钟楼断讯", "available": true, "unlocked": true, "best": 201.0 },
		{ "number": 2, "name": "炉心截流", "available": true, "unlocked": true, "best": -1.0 },
		{ "number": 3, "name": "运棺铁轨", "available": false, "unlocked": false, "best": -1.0 },
	]
	menus.call(&"set_campaign", entries, "炉心截流")
	var start: Button = menus.call(&"start_mission_button")
	await _frames(3)
	var menu: Control = menus.call(&"v2_main_menu")
	for b: Button in menu.call(&"buttons"):
		u.check(_inside(b.get_global_rect(), view), "%s: menu row inside (%s)" % [tag, b.text])
	u.check(_inside(menu.get_node("%Banner").get_global_rect(), view), "%s: banner inside" % tag)
	await _wait(0.3)
	u.data["shot_menu"] = await u.screenshot("d40_menu_continue_%s" % tag)
	u.check(start.text == "继续战役 · 炉心截流", "%s: continue text" % tag)
	menu.call(&"open_mission_select")
	await _frames(3)
	var page: Control = menus.call(&"mission_select")
	var named: Array[Control] = [page.get_node("TitleBlock")]
	for b: Button in page.call(&"all_buttons"):
		named.append(b)
	for i in 3:
		named.append(page.get_node("%%Info%d" % (i + 1)))
	for c in named:
		u.check(_inside(c.get_global_rect(), view), "%s: select %s inside" % [tag, c.name])
	for i in named.size():
		for j in range(i + 1, named.size()):
			u.check(
					not named[i]
					.get_global_rect()
					.grow(-0.5)
					.intersects(named[j].get_global_rect().grow(-0.5)),
					"%s: %s / %s apart" % [tag, named[i].name, named[j].name]
			)
	await _wait(0.3)
	u.data["shot_select"] = await u.screenshot("d40_select_%s" % tag)
	menu.call(&"close_mission_select")
	var stats := _stats(201.0, 52, 180.0)
	stats.merge({ "secrets_found": 3, "secrets_total": 4, "finishers": 5 })
	menus.call(
			&"show_v2_result",
			{
				"kind": &"won",
				"stats": stats,
				"campaign_index": 1,
				"mission_number": 2,
				"mission_name": "炉心截流",
				"rating": "S",
				"has_next": true,
				"new_best": true,
				"best": 201.0,
			}
	)
	await _frames(4)
	_check_end_layout(tag, "interstage")
	u.data["shot_interstage"] = await u.screenshot("d40_interstage_%s" % tag)
	menus.call(
			&"show_v2_result",
			{
				"kind": &"campaign",
				"stats": _stats(420.0, 120, 600.0),
				"campaign_index": 2,
				"mission_number": 3,
				"mission_name": "运棺铁轨",
				"rating": "B",
				"has_next": false,
				"campaign": {
					"rows": [
						{
							"number": 1,
							"name": "钟楼断讯",
							"played": true,
							"time": 201.0,
							"kills": 52,
						},
						{ "number": 2, "name": "炉心截流", "played": true, "time": 640.0, "kills": 88 },
						{
							"number": 3,
							"name": "运棺铁轨",
							"played": true,
							"time": 702.0,
							"kills": 141,
						},
					],
					"time": 1543.0,
					"kills": 281,
				},
			}
	)
	await _frames(4)
	_check_end_layout(tag, "campaign")
	u.data["shot_campaign"] = await u.screenshot("d40_campaign_complete_%s" % tag)
	menus.call(
			&"show_v2_result",
			{
				"kind": &"dead",
				"stats": _stats(95.0, 12, 260.0),
				"campaign_index": 1,
				"mission_number": 2,
				"mission_name": "炉心截流",
				"has_checkpoint": true,
				"killer": &"xeno",
			}
	)
	await _frames(4)
	_check_end_layout(tag, "death")
	u.data["shot_death"] = await u.screenshot("d40_death_checkpoint_%s" % tag)


func _check_end_layout(tag: String, what: String) -> void:
	var view := root.get_visible_rect()
	u.check(
			_inside((menus.call(&"v2_end_panel") as Control).get_global_rect(), view),
			"%s: %s panel inside" % [tag, what]
	)
	for role in [&"next", &"checkpoint", &"retry", &"menu"]:
		var b: Button = menus.call(&"v2_end_button", role)
		if b.is_visible_in_tree():
			u.check(
					_inside(b.get_global_rect(), view) and b.size.y >= 44.0,
					"%s: %s %s button inside, touch height" % [tag, what, role]
			)


# ---------- Helpers ----------


func _fixture_campaign(real: Resource) -> Resource:
	var mission_script: GDScript = load("res://game/v2/campaign/v2_campaign_mission.gd")
	var copy: Resource = (load("res://game/v2/campaign/v2_campaign.gd") as GDScript).new()
	for prop in [
		"s_time_ratio",
		"a_time_ratio",
		"b_time_ratio",
		"s_damage_max",
		"a_damage_max",
		"b_damage_max",
	]:
		copy.set(prop, real.get(prop))
	var list: Array = copy.get("missions")
	list.append(real.call(&"mission", 0))
	for spec in [[1, FIXTURE_M2], [2, FIXTURE_M3]]:
		var src: Resource = real.call(&"mission", spec[0])
		var m: Resource = mission_script.new()
		for prop in ["id", "name_key", "name_default", "par_time"]:
			m.set(prop, src.get(prop))
		m.set("scene_path", spec[1])
		list.append(m)
	return copy


func _stats(time: float, kills: int, damage: float) -> Dictionary:
	return {
		"time": time,
		"kills": kills,
		"melee_kills": kills / 3,
		"damage_taken": damage,
		"armor_gained": 40.0,
		"peak_alive": 9,
		"seed": 37,
	}


## Frame gaps from a level switch call through 30 rendered frames.
func _measure(action: Callable) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	action.call()
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var gaps: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 30:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	return {
		"call_ms": snappedf(call_ms, 0.1),
		"first_frame_ms": gaps[0],
		"max_gap_ms": gaps.max(),
		"over_500ms": gaps.filter(func(g: float) -> bool: return g > 500.0).size(),
	}


func _restore(original: Dictionary, real_campaign: Resource) -> void:
	game.set("campaign", real_campaign)
	settings.call(&"set_value", &"campaign_unlocked", int(original["unlocked"]))
	settings.call(&"set_value", &"campaign_best", original["best"])
	settings.call(&"set_value", &"training_done", bool(original["training_done"]))


func get_root_node(name: String) -> Node:
	return root.get_node(name)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(2)


func _screen_point(c: Control) -> Vector2:
	return root.get_final_transform() * c.get_global_rect().get_center()


func _click(c: Control) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = _screen_point(c)
	motion.global_position = motion.position
	motion.relative = Vector2(4, 0)
	Input.parse_input_event(motion)
	await _frames(1)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = _screen_point(c)
		ev.global_position = ev.position
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(2)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout


func _inside(rect: Rect2, view: Rect2) -> bool:
	return (
			rect.position.x >= view.position.x - 0.5
			and rect.position.y >= view.position.y - 0.5
			and rect.end.x <= view.end.x + 0.5
			and rect.end.y <= view.end.y + 0.5
	)


func _quit() -> void:
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_CAMPAIGN_RESULT")
