extends SceneTree
## FINAL-01 ending: chapter 4 results offer "view ending"; the ending reports only chapters
## actually finished this run, keeps a single ledger entry per chapter, and returns to the menu or
## replays the final chapter. A direct C4 start must report 1/4, never 4/4.
##   engine-cli check run --project <game> --script <game>/tests/doom/m3_ending.gd --label FINAL-01 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var tutorial: Node = game.get_node("TutorialLayer/Tutorial")
	var gs: Node = root.get_node("GameState")

	# Direct chapter-4 start: one real chapter, not a fake 4/4.
	menus.call(&"choose_and_start", &"root", "c4_m1")
	await u.frames(8)
	u.check(
			not bool(tutorial.call(&"is_active")),
			"chapter 4 does not auto-show the chapter-1 tutorial"
	)
	await _finish_level(u, game)
	u.check(bool(menus.call(&"results_visible")), "C4 exit opens the results screen")
	u.check(
			String((menus.call(&"results_primary_button") as Button).text) == "查看结局",
			"C4 results primary button opens the ending"
	)
	u.check(
			(game.call(&"run_ledger") as Dictionary).size() == 1,
			"direct C4 records exactly one chapter"
	)

	(menus.call(&"results_primary_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(bool(menus.call(&"ending_visible")), "results ending button shows the ending")
	u.check(not bool(menus.call(&"results_visible")), "ending replaces the results screen")
	u.check(String(menus.call(&"ending_text")).contains("1/4"), "direct C4 ending reports 1/4")
	u.check(
			String(menus.call(&"ending_text")).contains("露特"),
			"ending names the chosen protagonist"
	)
	u.check(String(menus.call(&"ending_text")).contains("击杀"), "ending reports run statistics")
	var ending_ledger: Control = menus.call(&"ending_ledger") as Control
	u.check(ending_ledger != null and ending_ledger.is_visible_in_tree(), "ending shows a per-chapter ledger")
	if ending_ledger != null:
		u.check(
				int(ending_ledger.call(&"row_count")) == 1,
				"direct C4 ending lists exactly one finished chapter"
		)
		u.check(
				String(ending_ledger.call(&"row_text", 0)).contains("第四章"),
				"the ledger row names chapter four"
		)
		u.check(
				String(ending_ledger.call(&"row_rating", 0)) in ["S", "A", "B", "C"],
				"the ledger row carries a rating"
		)
	u.check(paused, "ending freezes gameplay")
	if DisplayServer.get_name() != "headless":
		u.check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "ending releases the mouse")

	# hide_all covers the ending and every other modal.
	menus.call(&"hide_all")
	u.check(not bool(menus.call(&"ending_visible")), "hide_all hides the ending")
	menus.call(&"show_ending", game.call(&"ending_data"))
	u.check(bool(menus.call(&"ending_visible")), "ending can be shown again from the ledger")
	u.check(menus.call(&"ending_panel") != null, "ending panel accessor returns a Control")
	menus.call(&"show_death", null, {})
	u.check(bool(menus.call(&"death_visible")), "death screen opens over the ending state")
	u.check(not bool(menus.call(&"ending_visible")), "death screen hides the ending")
	menus.call(&"show_ending", game.call(&"ending_data"))

	# Replaying the final chapter drops only chapter 4's old snapshot.
	(menus.call(&"ending_retry_button") as Button).pressed.emit()
	await u.frames(8)
	u.check(
			StringName((game.get("level") as Node).get("level_id")) == &"c4_m1",
			"ending retry reloads chapter 4"
	)
	u.check(not bool(menus.call(&"ending_visible")), "ending retry hides the ending")
	u.check(
			(game.call(&"run_ledger") as Dictionary).is_empty(),
			"retrying the final chapter clears only its snapshot"
	)
	u.check(not paused, "ending retry resumes gameplay")

	# Full campaign: C1 -> C2 -> C3 -> C4, one completion each, then the ending at 4/4.
	menus.call(&"choose_and_start", &"sudo", "c1_m1")
	await u.frames(8)
	for chapter: int in [1, 2, 3]:
		var level: Node = game.get("level")
		u.check(int(level.get("chapter")) == chapter, "campaign reaches chapter %d" % chapter)
		await _finish_level(u, game)
		var ledger: Dictionary = game.call(&"run_ledger")
		u.check(ledger.size() == chapter, "completing chapter %d adds one ledger entry" % chapter)
		# A repeated exit signal on the frozen results screen must not count twice.
		var exits: Array = level.call(&"members", &"exit")
		if not exits.is_empty():
			(exits[0] as Node).emit_signal(&"reached")
		await u.frames(2)
		u.check(
				(game.call(&"run_ledger") as Dictionary).size() == chapter,
				"repeated chapter completion is ignored"
		)
		game.call(&"next_level")
		await u.frames(8)

	var c4: Node = game.get("level")
	u.check(int(c4.get("chapter")) == 4, "campaign reaches chapter 4")
	await _finish_level(u, game)
	u.check(
			(game.call(&"run_ledger") as Dictionary).size() == 4,
			"full campaign records four chapters"
	)
	var data: Dictionary = game.call(&"ending_data")
	u.check(int(data.get("chapters", 0)) == 4, "full-campaign ending reports four chapters")
	u.check(
			int(data.get("kills", 0)) >= 0 and float(data.get("time", 0.0)) >= 0.0,
			"ending totals are numeric"
	)

	(menus.call(&"results_primary_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(String(menus.call(&"ending_text")).contains("4/4"), "full-campaign ending reports 4/4")
	var info: Dictionary = gs.call(&"protagonist_info")
	u.check(
			String(menus.call(&"ending_text")).contains(String(info.get("name"))),
			"ending uses the currently chosen hero"
	)
	var full_ledger: Control = menus.call(&"ending_ledger") as Control
	u.check(
			full_ledger != null and int(full_ledger.call(&"row_count")) == 4,
			"full-campaign ending lists four chapter rows"
	)
	for index in 4:
		u.check(
				String(full_ledger.call(&"row_rating", index)) in ["S", "A", "B", "C"],
				"full-campaign ledger row %d carries a rating" % index
		)

	(menus.call(&"ending_menu_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(bool(menus.call(&"main_menu_visible")), "ending returns to the main menu")
	u.check(not bool(menus.call(&"ending_visible")), "returning to the menu hides the ending")
	u.check(
			StringName((game.get("level") as Node).get("level_id")) == &"c4_m1",
			"menu keeps chapter 4 loaded underneath"
	)

	u.finish("M3_ENDING_RESULT")


func _finish_level(u, game: Node) -> void:
	var level: Node = game.get("level")
	var exits: Array = level.call(&"members", &"exit")
	u.check(not exits.is_empty(), "level %s exposes an exit" % String(level.get("level_id")))
	if exits.is_empty():
		return
	(exits[0] as Node).emit_signal(&"reached")
	await u.frames(5)
