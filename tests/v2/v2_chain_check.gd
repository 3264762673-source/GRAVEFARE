extends SceneTree
## D40-CHAIN five-mission chain (docs/execution/D40-CHAIN.md; design_v2.md §15.2, §18.1, §18.2;
## D40-AC-01 / AC-08). Rendered, from the real entry scene with isolated settings
## (user://d40_chain_fixture/play.cfg, fresh progress): main menu 开始任务 -> M1 (intro skipped)
## -> each mission is brought to `completed` through its own evac / completion handler (the gating
## state is set the way the mission sets it; no mission code changes) -> interstage results
## (mission name, rating, unlock) -> 下一关 -> ... -> M5 -> 战役完成 with five mission times.
## Per mission: title card text, campaign_unlocked +1, armor_tier +1, one upgrade card per stage,
## and the load timing of each switch (call ms, first frame, max frame gap over 60 frames).
## Run: engine-cli check run --project <game> --script <game>/tests/v2/v2_chain_check.gd
## Prints V2_CHAIN_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const SettingsScript := preload("res://game/hud/game_settings.gd")
const FIXTURE_DIR := "user://d40_chain_fixture"
const NAMES := ["修道院中继站", "圣骸库", "城墙炮台", "熔炉圣殿", "异巢尖塔"]
const LEVEL_IDS := ["v2_hall", "v2_reliquary", "v2_bastion", "v2_foundry", "v2_spire"]
## Mission clock written before completion (seconds): rows in the campaign table show these.
const TIMES := [200.0, 500.0, 520.0, 540.0, 560.0]

var u: Util
var game: Node
var menus: Node
var settings: Node
var cards_shown: Array[int] = []
var loads: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.get_node("MenuLayer/Menus")
	settings = game.get_node("GameSettings")
	# D40-MENUFIX: the cold launch stages the hall and the menu prewarm behind a loading veil; a
	# player presses Start once the menu shows, so wait for the veil before timing the M1 entry.
	var veil_frames := 0
	while game.has_method(&"boot_loading") and bool(game.call(&"boot_loading")) and veil_frames < 1200:
		await process_frame
		veil_frames += 1
	u.data["boot_veil_frames"] = veil_frames
	DirAccess.make_dir_recursive_absolute(FIXTURE_DIR)
	var fresh_path := FIXTURE_DIR.path_join("play.cfg")
	var fresh := ConfigFile.new()
	fresh.set_value("meta", "version", 1)
	fresh.set_value("progress", "training_done", true)
	fresh.save(fresh_path)
	settings.set("path", fresh_path)
	settings.call(&"load_settings")
	u.check(
			int(settings.get("campaign_unlocked")) == 1 and int(settings.get("armor_tier")) == 1,
			"isolated settings: fresh progress (mission 1, Mk.I)"
	)
	(game.call(&"armor_upgrade_card") as Node).connect(&"shown", func(t: int) -> void: cards_shown.append(t))
	game.call(&"open_main_menu")
	await _frames(5)
	var start: Button = menus.call(&"start_mission_button")
	u.check(start != null and start.text == "开始任务", "main menu: 开始任务")
	var t0 := Time.get_ticks_usec()
	start.pressed.emit()
	await _measure_entry(0, t0)
	var intro: Node = (game.get("level") as Node).get_node_or_null("IntroShot")
	if intro != null and bool(intro.get(&"active")):
		intro.call(&"skip")
	for i in 5:
		await _play_mission(i)
	u.data["loads"] = loads
	u.data["cards_shown"] = cards_shown
	settings.set("path", String(SettingsScript.PATH))
	settings.call(&"load_settings")
	u.finish("V2_CHAIN_RESULT")
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout


## Frame intervals right after a level switch (the switch call itself is timed by the caller).
func _measure_entry(index: int, t0: int) -> void:
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var gaps: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 60:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	var row := {
		"mission": index + 1,
		"call_ms": snappedf(call_ms, 0.1),
		"first_frame_ms": gaps[0],
		"max_gap_ms": gaps.max(),
		# The synchronous switch call runs inside one frame: count it as a frame interval too.
		"over_500": gaps.filter(func(g: float) -> bool: return g > 500.0).size() + (1 if call_ms > 500.0 else 0),
	}
	loads.append(row)
	print("V2_CHAIN_LOAD %s" % str(row))
	u.check(
			int(row["over_500"]) == 0,
			"M%d entry: no frame over 500 ms (switch call %.1f ms, max gap %.1f ms)"
			% [index + 1, call_ms, float(row["max_gap_ms"])]
	)


func _play_mission(i: int) -> void:
	var level: Node = game.get("level")
	var mission: Node = level.get_node("Mission")
	var player: Node3D = game.get("player")
	player.set(&"invulnerable", true)
	u.check(
			String(level.get("level_id")) == LEVEL_IDS[i] and int(game.get("campaign_index")) == i,
			"M%d loaded (%s)" % [i + 1, String(level.get("level_id"))]
	)
	await _wait(0.6)
	var card: Control = game.call(&"mission_title_card")
	u.check(
			String(card.call(&"card_text")) == "任务 %d · %s" % [i + 1, NAMES[i]],
			"M%d title card (%s)" % [i + 1, String(card.call(&"card_text"))]
	)
	if i >= 1:
		# The stage unlocked by the previous win shows its card once, after the title card.
		await _wait(2.4)
		u.check(cards_shown.count(i + 1) == 1, "M%d: armour upgrade card Mk.%d shown once (%s)" % [i + 1, i + 1, str(cards_shown)])
	u.check(int(player.get("armor_tier")) == i + 1, "M%d plays at stage %d (%d)" % [i + 1, i + 1, int(player.get("armor_tier"))])
	# Bring the mission to completion through its own handler.
	mission.set(&"_clock", TIMES[i])
	match i:
		0:
			mission.set(&"phase", &"evac")
			mission.call(&"_on_evac_reached")
		1:
			mission.set(&"arena_state", &"cleared")
			mission.call(&"_on_evac_reached")
		2:
			mission.set(&"hold_state", &"done")
			mission.call(&"_on_evac_reached")
		3:
			mission.set(&"lift_state", &"top")
			mission.call(&"_on_evac_reached")
		4:
			mission.call(&"_complete")
	await _frames(4)
	u.check(bool(menus.call(&"v2_end_visible")), "M%d completed -> results screen" % [i + 1])
	var text := String(menus.call(&"v2_end_text"))
	var data: Dictionary = menus.call(&"v2_end_data")
	u.data["end_%d" % (i + 1)] = text
	u.check(String(data.get("rating", "")) != "", "M%d rating shown (%s)" % [i + 1, String(data.get("rating", ""))])
	u.check(int(settings.get("campaign_unlocked")) == mini(i + 2, 5), "M%d win: campaign_unlocked %d" % [i + 1, int(settings.get("campaign_unlocked"))])
	u.check(int(settings.get("armor_tier")) == mini(i + 2, 5), "M%d win: armor_tier %d" % [i + 1, int(settings.get("armor_tier"))])
	var saved := ConfigFile.new()
	saved.load(String(settings.get("path")))
	u.check(
			int(saved.get_value("progress", "campaign_unlocked", 0)) == mini(i + 2, 5)
			and int(saved.get_value("progress", "armor_tier", 0)) == mini(i + 2, 5),
			"M%d win saved to the isolated settings file" % [i + 1]
	)
	if i < 4:
		u.check(text.contains("任务完成：%s" % NAMES[i]), "M%d interstage title names the mission" % [i + 1])
		u.check(text.contains("解锁") and text.contains("Mk."), "M%d interstage lists the unlocked stage" % [i + 1])
		var next: Button = menus.call(&"v2_end_button", &"next")
		u.check(next.is_visible_in_tree() and next.text == "下一关", "M%d interstage offers 下一关" % [i + 1])
		var t0 := Time.get_ticks_usec()
		next.pressed.emit()
		await _measure_entry(i + 1, t0)
		return
	# Campaign complete.
	u.check(StringName(data.get("kind", &"")) == &"campaign" and text.contains("战役完成"), "M5 win shows 战役完成")
	var all_rows := true
	for k in 5:
		all_rows = all_rows and text.contains("任务 %d · %s" % [k + 1, NAMES[k]])
	u.check(all_rows, "campaign table lists the five missions")
	var times_ok := true
	for t: float in TIMES:
		times_ok = times_ok and text.contains("%d:%02d" % [int(t) / 60, int(t) % 60])
	u.check(times_ok, "campaign table shows each mission time")
	var summary: Dictionary = data.get("campaign", {})
	u.check(absf(float(summary.get("time", 0.0)) - 2320.0) < 0.5, "campaign total time 38:40 (%.0f s)" % float(summary.get("time", 0.0)))
	u.check(not (menus.call(&"v2_end_button", &"next") as Button).is_visible_in_tree(), "no 下一关 after the campaign")
	u.check(cards_shown == [2, 3, 4, 5], "upgrade cards Mk.II..Mk.V each exactly once (%s)" % str(cards_shown))
	u.data["shot_campaign"] = await u.screenshot("chain_campaign_complete")
