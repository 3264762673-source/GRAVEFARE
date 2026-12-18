extends SceneTree
## D-24 UI content layer: chapter cards carry a real briefing (theme, one-line mission, par time
## that matches the level), the results screen explains score composition and names the weakest
## axis, the ending lists only finished chapters, and the gameplay HUD is hidden while a menu
## owns the screen. Rendered at desktop and phone-landscape sizes for the screenshots.
##   engine-cli check run --project <game> --script <game>/tests/doom/m4_ui24_content.gd --label UI-CONTENT-01 --resolution 1280x720
##   engine-cli check run --project <game> --script <game>/tests/doom/m4_ui24_content.gd --label UI-CONTENT-01 --resolution 844x390

const Util = preload("res://tests/doom/check_util.gd")

const CARDS: Array[Array] = [
	["c1_m1", "第一章 · 信息茧房", "霓虹暗网", "顺着推送走廊清到电梯口", 240.0, "4:00"],
	["c2_m1", "第二章 · 终端坟场", "CRT 终端", "拔掉旧主机，从坟场底层出去", 300.0, "5:00"],
	["c3_m1", "第三章 · 童话书堡", "童话书堡", "穿过书墙彩窗，读到故事尽头", 360.0, "6:00"],
	["c4_m1", "第四章 · 废土朋克", "废土朋克", "跨过锈蚀集装箱，走到信号塔下", 360.0, "6:00"],
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var viewport := root.get_visible_rect()
	var window := DisplayServer.window_get_size()
	u.data["window"] = "%dx%d" % [window.x, window.y]

	# 1. Chapter briefing: title, theme, one-line brief and par; par must equal the level's truth.
	for entry in CARDS:
		var id: String = entry[0]
		var card: Button = menus.call(&"map_card", id) as Button
		u.check(card != null, "chapter card exists: %s" % id)
		if card == null:
			continue
		u.check(
				String(menus.call(&"map_card_title", id)) == String(entry[1]),
				"card keeps its chapter title: %s" % id
		)
		u.check(
				String(card.call(&"theme_text")).contains(String(entry[2])),
				"card names its art theme: %s" % id
		)
		u.check(
				String(card.call(&"brief_text")) == String(entry[3]),
				"card shows its one-line brief: %s" % id
		)
		u.check(
				String(card.call(&"par_text")).contains(String(entry[5])),
				"card shows the par time: %s" % id
		)
		var par: float = float(card.call(&"par_seconds"))
		u.check(is_equal_approx(par, float(entry[4])), "card par matches the design value: %s" % id)
		var scene := load(String(_map_path(id))) as PackedScene
		var level: Node = scene.instantiate()
		u.check(
				is_equal_approx(float(level.get("par_time")), par),
				"card par matches the level scene: %s" % id
		)
		level.free()
		u.check(
				card.size.x >= 80.0 and card.size.y >= 80.0,
				"chapter card keeps a touch target: %s" % id
		)
		var column := card.find_child("Column", true, false) as Control
		u.data["card_%s" % id] = "%s / %s" % [str(card.get_global_rect()), str(column.get_global_rect())]
		u.check(
				column != null and _inside(column.get_global_rect(), card.get_global_rect().grow(0.5)),
				"card content stays inside the card: %s" % id
		)
		for label_name in ["CardTitle", "CardTheme", "CardBrief", "CardPar"]:
			var label := card.find_child(label_name, true, false) as Label
			u.check(
					label != null and label.is_visible_in_tree(),
					"%s is visible: %s" % [label_name, id]
			)
			if label == null:
				continue
			u.check(
					_inside(label.get_global_rect(), viewport),
					"%s stays on screen: %s" % [label_name, id]
			)
			u.check(_fits(label), "%s is not clipped: %s" % [label_name, id])
			u.check(
					_covered(label, label.text),
					"%s has glyphs for its text: %s" % [label_name, id]
			)
		var mark: Control = menus.call(&"map_start_mark", id) as Control
		u.check(mark != null and mark.is_visible_in_tree(), "card keeps its start glyph: %s" % id)
		u.check(card.tooltip_text.contains("开始"), "card keeps its start tooltip: %s" % id)

	u.data["shot_menu"] = await u.screenshot("ui24_menu_%dx%d" % [window.x, window.y])
	u.check(
			not bool(game.call(&"gameplay_hud_visible")),
			"gameplay HUD is hidden behind the main menu"
	)

	# 2. Play chapter 1 through the real card path; the HUD comes back for gameplay.
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(8)
	u.check(bool(game.call(&"gameplay_hud_visible")), "gameplay HUD returns once a level starts")
	var level: Node = game.get("level")
	var exits: Array = level.call(&"members", &"exit")
	u.check(not exits.is_empty(), "chapter 1 exposes an exit")
	if exits.is_empty():
		u.finish("UI24_CONTENT_RESULT")
		return
	(exits[0] as Node).emit_signal(&"reached")
	await u.frames(6)
	u.check(bool(menus.call(&"results_visible")), "exit opens the results screen")
	u.check(
			not bool(game.call(&"gameplay_hud_visible")),
			"gameplay HUD is hidden behind the results screen"
	)
	var tutorial: Node = game.get_node("TutorialLayer/Tutorial")
	u.check(not bool(tutorial.call(&"is_active")), "finishing the level closes the teaching card")
	u.check(not bool(tutorial.call(&"card_visible")), "teaching card does not show through the results")

	var breakdown := menus.call(&"results_breakdown") as Control
	u.check(
			breakdown != null and breakdown.is_visible_in_tree(),
			"results show the score breakdown"
	)
	if breakdown != null:
		var weights := String(breakdown.call(&"weights_text"))
		u.check(
				weights.contains("75") and weights.contains("25"),
				"breakdown shows the 75/25 weights"
		)
		var score_line := String(breakdown.call(&"score_text"))
		u.check(
				score_line.contains("基础") and score_line.contains("时间奖励"),
				"breakdown splits base score and time bonus"
		)
		u.check(
				String(breakdown.call(&"advice_line")).contains("建议"),
				"breakdown carries one suggestion"
		)
		for node in breakdown.find_children("*", "Label", true, false):
			var text_label := node as Label
			u.check(
					text_label != null and _covered(text_label, text_label.text),
					"breakdown label renders with its font: %s"
					% String(text_label.text).substr(0, 8)
			)

	u.data["shot_results"] = await u.screenshot("ui24_results_%dx%d" % [window.x, window.y])

	# Advice branches stay deterministic and cover every collected axis plus the clean fallback.
	if breakdown != null:
		u.check(
				String(
						breakdown.call(
								&"weakest_branch",
								{
									"kill_ratio": 1.0,
									"secret_ratio": 0.2,
									"treasure_ratio": 1.0,
									"time_factor": 1.0,
								}
						)
				)
				== "secrets",
				"lowest secrets branch"
		)
		u.check(
				String(
						breakdown.call(
								&"weakest_branch",
								{
									"kill_ratio": 1.0,
									"secret_ratio": 1.0,
									"treasure_ratio": 0.1,
									"time_factor": 1.0,
								}
						)
				)
				== "treasure",
				"lowest treasure branch"
		)
		u.check(
				String(
						breakdown.call(
								&"weakest_branch",
								{
									"kill_ratio": 0.1,
									"secret_ratio": 1.0,
									"treasure_ratio": 1.0,
									"time_factor": 1.0,
								}
						)
				)
				== "kills",
				"lowest kills branch"
		)
		u.check(
				String(
						breakdown.call(
								&"weakest_branch",
								{
									"kill_ratio": 1.0,
									"secret_ratio": 1.0,
									"treasure_ratio": 1.0,
									"time_factor": 0.2,
								}
						)
				)
				== "time",
				"slowest time branch"
		)
		u.check(
				String(
						breakdown.call(
								&"weakest_branch",
								{
									"kill_ratio": 1.0,
									"secret_ratio": 1.0,
									"treasure_ratio": 1.0,
									"time_factor": 1.0,
								}
						)
				)
				== "clean",
				"clean fallback when nothing is missing"
		)
		u.check(
				String(
						breakdown.call(
								&"weakest_branch",
								{
									"kill_ratio": 0.5,
									"secret_ratio": 0.5,
									"treasure_ratio": 0.5,
									"time_factor": 0.5,
								}
						)
				)
				== "kills",
				"ties resolve in the fixed kills-first order"
		)
		breakdown.call(
				&"present",
				{
					"kill_ratio": 0.5,
					"secret_ratio": 0.25,
					"treasure_ratio": 0.5,
					"time": 300.0,
					"par_time": 240.0,
					"time_factor": 0.75,
					"rating": "B",
					"score": 1000,
					"time_bonus": 120,
				}
		)
		u.check(
				String(breakdown.call(&"score_text")).contains("880"),
				"breakdown derives the base score from score minus time bonus"
		)

	# 3. Ending ledger uses only the chapter finished in this run.
	menus.emit_signal(&"ending_requested")
	await u.frames(3)
	u.check(bool(menus.call(&"ending_visible")), "ending opens from the results screen")
	u.check(not bool(menus.call(&"results_visible")), "ending replaces the results screen")
	u.check(
			not bool(game.call(&"gameplay_hud_visible")),
			"gameplay HUD stays hidden behind the ending"
	)
	u.check(not bool(tutorial.call(&"card_visible")), "teaching card does not show through the ending")
	var ledger := menus.call(&"ending_ledger") as Control
	u.check(ledger != null and ledger.is_visible_in_tree(), "ending shows the chapter ledger")
	if ledger != null:
		u.check(
				int(ledger.call(&"row_count")) == 1,
				"one finished chapter makes exactly one ledger row"
		)
		var row := String(ledger.call(&"row_text", 0))
		u.check(row.contains("第一章"), "ledger row names the finished chapter")
		u.check(
				row.contains("击杀") and row.contains("秘密") and row.contains("得分"),
				"ledger row carries that chapter's numbers and score"
		)
		var rating := String(ledger.call(&"row_rating", 0))
		u.check(rating in ["S", "A", "B", "C"], "ledger row carries a rating letter")
		u.check(
				String(ledger.call(&"header_text")).contains("1"),
				"ledger header counts one chapter"
		)

	u.data["shot_ending"] = await u.screenshot("ui24_ending_%dx%d" % [window.x, window.y])

	# 4. Returning to the menu keeps the HUD hidden; restarting a level restores it.
	(menus.call(&"ending_menu_button") as Button).pressed.emit()
	await u.frames(3)
	u.check(bool(menus.call(&"main_menu_visible")), "ending returns to the main menu")
	u.check(
			not bool(game.call(&"gameplay_hud_visible")),
			"HUD stays hidden after returning to the menu"
	)
	var hittable: Button = menus.call(&"map_button", "c1_m1") as Button
	u.check(
			hittable != null and hittable.get_focus_mode_with_override() == Control.FOCUS_ALL,
			"chapter card still takes keyboard focus after the round trip"
	)
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(8)
	u.check(
			bool(game.call(&"gameplay_hud_visible")),
			"restarting a level restores the gameplay HUD"
	)

	u.finish("UI24_CONTENT_RESULT")


func _map_path(id: String) -> String:
	return "res://game/levels/%s.tscn" % id.to_upper().replace("_", "")


func _inside(rect: Rect2, viewport: Rect2) -> bool:
	return (
			rect.position.x >= viewport.position.x - 0.5
			and rect.position.y >= viewport.position.y - 0.5
			and rect.end.x <= viewport.end.x + 0.5
			and rect.end.y <= viewport.end.y + 0.5
	)


## Uses the font that actually renders the label, including its fallback chain.
func _fits(label: Label) -> bool:
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	var width := label.size.x if label.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0
	var text_size := font.get_multiline_string_size(
			label.text,
			HORIZONTAL_ALIGNMENT_LEFT,
			width,
			size
	)
	return text_size.y <= label.size.y + 1.0 and text_size.x <= label.size.x + 1.0


func _covered(label: Label, text: String) -> bool:
	if label == null or text.is_empty():
		return true
	var font := label.get_theme_font("font")
	for i in text.length():
		var code := text.unicode_at(i)
		if code <= 32:
			continue
		if not font.has_char(code):
			return false
	return true
