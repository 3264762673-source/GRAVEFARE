extends SceneTree
## Render the first two Grey Line chapters in a fresh process with an isolated HOME.
## Read the actual controls, including the labels painted by the touch dials.
## The mission completion signal supplies a known score without a full playthrough.

const Util = preload("res://tests/doom/check_util.gd")
const MARK: String = "SEVEN_ENGLISH_RESULT"
const PHONE := Vector2i(844, 390)

var u: RefCounted
var game: Node
var menus: Control
# A middle dot is also used in several East Asian scripts. Test letters,
# unresolved placeholders and replacement glyphs separately from punctuation.
var _bad: RegEx = RegEx.create_from_string(
		"(?![A-Za-z])\\p{L}|[{}�]|%[0-9.]*[sdf]|\\b(?:train|rail|seven|quest|field)\\.[a-z_]+"
)
var _seen: Dictionary[String, String] = {}
var _words: RegEx = RegEx.create_from_string("[A-Za-z]{2,}")
var _screens: Dictionary[String, PackedStringArray] = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/english_gate/run")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "use a rendered viewport")
		u.finish(MARK)
		return
	for broken: String in ["Start 英", "Level {name}", "%02d", "train.line.dark", "�"]:
		u.check(_bad.search(broken) != null, "reject " + broken)
	u.check(_bad.search("GREY LINE · 1:07") == null, "allow score punctuation")
	root.size = PHONE
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	for frame: int in 900:
		if not game.boot_loading():
			break
		await process_frame
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await u.frames(20)
	var main: Control = menus.v2_main_menu()
	u.check(menus.v2_menu_visible(), "main menu opened")
	await _page("main", ["GRAVEFARE", "Belfry", "Foundry", "Mail Yard", "The Registry", "First Light", "Settings"])
	u.check(main.buttons() == [
			main.induction_button, main.foundry_button, main.yard_button,
			main.registry_button, main.dawn_button, main.settings_button,
	], "only current field choices")
	for retired: Button in [main.start_button, main.select_button, main.training_button]:
		u.check(not retired.is_visible_in_tree(), "retired choice hidden")
	u.check(not main.mission_select_open(), "no campaign selector on the field release")
	for chapter: int in [1, 2]:
		_tap(main.induction_button if chapter == 1 else main.foundry_button)
		for frame: int in 300:
			await process_frame
			if not menus.v2_menu_visible() and game.level.has_node("Orders"):
				break
		if menus.v2_menu_visible() or not game.level.has_node("Orders"):
			u.check(false, "could not enter chapter %d" % chapter)
			break
		await _chapter(chapter)
		_tap(menus.v2_end_button(&"menu"))
		await u.frames(20)
		u.check(menus.v2_menu_visible(), "return to main menu")
	u.check(_seen.size() == 32, "all 32 spoken lines sampled")
	u.data["lines"] = _seen
	u.data["screens"] = _screens
	u.finish(MARK)


func _chapter(chapter: int) -> void:
	var prefix: String = "ch%d_" % chapter
	var film: Node = game.level.get_node("Orders")
	var mission: Node = game.level.get_node("Mission")
	var radio: Control = film.get_node("HudLayer/Film/Radio")
	var book: Control = game.pause_menu._pause.root.get_node("QuestLog")
	var outline: Control = game.pause_menu._pause.body
	for frame: int in 300:
		await process_frame
		if not film.preparing and film.elapsed > 0.55:
			break
	u.check(film.active and radio.is_visible_in_tree(), prefix + "opening")
	await _page(prefix + "opening", ["Log", "Auto", "Skip"])
	var line: Label = film.get_node("HudLayer/Film/Caption/Line")
	u.check(_words.search(line.text) != null, prefix + "subtitle")
	_tap(radio.get_node("Top/Auto"))
	_tap(radio.get_node("Top/Record"))
	await u.frames(5)
	u.check(radio.reviewing(), prefix + "review")
	await _page(prefix + "review", ["calls", "Resume", line.text])
	_tap(radio.get_node("Review/Sheet/Titlebar/Back"))
	await u.frames(5)
	await _page(prefix + "manual", ["Manual"])
	root.size = Vector2i(PHONE.y, PHONE.x)
	await u.frames(6)
	await _page(prefix + "rotate", ["Rotate"])
	root.size = PHONE
	await u.frames(8)
	_tap(radio.get_node("Top/Auto"))
	film.skip()
	await u.frames(12)
	u.check(not paused and game.touch.visible and game.touch.field_mode, prefix + "gameplay")
	var aim: String = mission.objective_info().text
	u.check(
			_words.search(aim) != null and game.v2_hud.objective_text() == aim,
			prefix + "objective"
	)
	await _page(prefix + "play", [aim, "Health", "Armour", "Log", "Fire", "Dash"])
	game.pause()
	await u.frames(6)
	await _page(prefix + "pause", ["Paused", "Resume", "Mission log"])
	_tap(book.get_node("OpenLog"))
	await u.frames(6)
	await _page(prefix + "journal", ["notes", aim])
	_tap(outline.get_child(3))
	await u.frames(6)
	u.check(game.pause_menu.settings_open(), prefix + "settings")
	var scroll: ScrollContainer = game.pause_menu._settings_page.body.get_child(1)
	scroll.scroll_vertical = 0
	await u.frames(3)
	await _page(prefix + "settings", ["Master volume", "Music", "Back"])
	# Anchor to the actual rows. Layout controls can change the total height.
	scroll.ensure_control_visible(game.pause_menu._controls[&"touch_layout"])
	await u.frames(3)
	await _page(prefix + "sensitivity", ["Voice", "Touch sensitivity", "Touch layout"])
	scroll.ensure_control_visible(game.pause_menu._controls[&"impact_detail"])
	await u.frames(3)
	await _page(prefix + "feedback", ["Flash intensity", "Phone vibration", "Extra impact and scan effects"])
	scroll.scroll_vertical = roundi(scroll.get_v_scroll_bar().max_value)
	await u.frames(3)
	await _page(prefix + "graphics", ["horizontal", "Graphics quality", "Easy fire"])
	_tap(game.pause_menu._settings_page.body.get_child(-1))
	await u.frames(4)
	_tap(outline.get_child(1))
	await u.frames(6)
	u.check(not paused, prefix + "resume")
	await _story(chapter, film, radio, line)
	var score: Dictionary = mission.stats.duplicate()
	score.merge(
			{ "time": 67.9, "seed": 154, "kills": 17, "secrets_total": 3, "secrets_found": 2 },
			true
	)
	mission.completed.emit(score)
	await u.frames(24)
	u.check(paused and menus.v2_end_visible(), prefix + "report")
	(
			await _page(
					prefix + "result",
					[
						"%d / 5" % chapter,
						"2/3",
						"Replay mission",
						"Evacuated" if chapter == 1 else "Window Seat",
					]
			)
	)

	u.check(not "\n".join(_screens[prefix + "result"]).contains("154"), "seed stays off the report")
	u.check(menus.v2_end_data().stats.seed == 154, "original score preserved")
	menus.show_v2_end(false, score, &"xeno")
	await u.frames(6)
	await _page(prefix + "defeat", ["Armour breached", "Killed", "Tap Melee", "Restart chapter", "Main menu"])
	u.check(not "\n".join(_screens[prefix + "defeat"]).to_lower().contains("seed"), "no technical retry labels")


func _timeline(radio: Control, cue: String) -> void:
	var film: Control = radio.get_parent()
	var matte: Control = film.get_node("Lower")
	var time_bar: Control = film.get_node("Time")
	var rect: Rect2 = time_bar.get_global_rect()
	u.check(
			time_bar.is_visible_in_tree() and rect.size.y >= 5.99
			and rect.size.x > 0.0 and rect.position.y >= matte.get_global_rect().position.y
			and rect.end.y < film.get_global_rect().end.y - 34.0,
			"time bar inside the lower matte " + cue
	)


## Exercise the real chapter's captions, log pagination and unvoiced lesson cards.
## Seek just inside each line. This covers both mutually exclusive foundry routes.
func _story(chapter: int, film: Node, radio: Control, line: Label) -> void:
	var history: PackedStringArray = []
	var orders: Array = range(13) if chapter == 1 else range(20, 25)
	for order: int in orders:
		game.level.get_node("Mission").staging.emit(true)
		film.play_order(order, game.player)
		var sequence: Array = film._story.sequences.get(order, [])
		var prefix: String = "order_%02d_" % order
		if sequence.is_empty():
			film.elapsed = 0.72
			await u.frames(3)
			_timeline(radio, prefix + "card")
			u.check(line.is_visible_in_tree() and _words.search(line.text) != null, prefix + "card")
			await _page(prefix + "lesson", [line.text])
		else:
			var elapsed: float = 0.0
			for beat: RefCounted in sequence:
				film.elapsed = elapsed + 0.68
				await u.frames(4)
				_timeline(radio, beat.id)
				u.check(film._beat == beat and line.is_visible_in_tree(), prefix + beat.id)
				u.check(_words.search(line.text) != null, "English caption " + beat.id)
				var matte: Control = radio.get_parent()
				var safe: Vector4 = game.touch.safe_insets()
				var mid: float = (matte.size.x + safe.x - safe.z) * 0.5
				u.check(
						radio.get_global_rect().is_equal_approx(matte.get_global_rect()),
						"full call overlay " + beat.id
				)
				u.check(
						absf(line.get_global_rect().get_center().x - mid) < 1.0
						and line.size.x > 920.0,
						"centred spoken line " + beat.id
				)
				u.check(
						line.get_line_count() == line.get_visible_line_count(),
						"complete caption " + beat.id
				)
				u.check(
						root.get_visible_rect().encloses(line.get_global_rect()),
						"caption in frame " + beat.id
				)
				_seen[beat.id] = line.text
				history.append(line.text)
				await _page(prefix + beat.id, [line.text, "Log"])
				elapsed += beat.duration
			if order == orders.back():
				await _review(radio, history, prefix)
		for frame: int in 18:
			if film._skip_age >= film.skip_guard:
				break
			await process_frame
		film.skip()
		u.check(not film.active, prefix + "returned to play")
		await u.frames(3)
		await _page(prefix + "hint", ["Log"])


## Each chapter keeps a single call history, including earlier sequences.
func _review(radio: Control, history: PackedStringArray, prefix: String) -> void:
	_tap(radio.get_node("Top/Record"))
	await u.frames(4)
	u.check(radio.reviewing() and radio._history.size() == history.size(), prefix + "review")
	var review: Control = radio.get_node("Review")
	u.check(review.get_global_rect().is_equal_approx(radio.get_global_rect()), prefix + "review area")
	var takes: Control = radio.get_node("Review/Sheet/Takes")
	var pages: int = ceili(history.size() / 3.0)
	for page: int in range(pages - 1, -1, -1):
		var start: int = page * 3
		for i: int in mini(3, history.size() - start):
			var row: Label = takes.get_child(i).get_node("Flow/Speech")
			var caption: String = history[start + i]
			u.check(row.is_visible_in_tree() and row.text == caption, "replay " + caption)
			u.check(row.size.x > 760 and review.get_global_rect().encloses(row.get_global_rect()),
					"replay row inside panel " + caption)
			u.check(
					row.get_line_count() == row.get_visible_line_count(),
					"complete replay " + caption
			)
		await _page(prefix + "review_%d" % page, ["calls", "Tap a line"])
		if page > 0:
			_tap(radio.get_node("Review/Sheet/Pages/Earlier"))
			await u.frames(4)
	_tap(radio.get_node("Review/Sheet/Titlebar/Back"))


func _page(tag: String, required: Array[String]) -> void:
	await RenderingServer.frame_post_draw
	var texts: PackedStringArray = []
	for node: Control in game.find_children("*", "Control", true, false):
		if not _on_screen(node):
			continue
		if node is Label or node is Button:
			_text(tag, node, node.text, texts)
		if node is RichTextLabel:
			_text(tag, node, node.get_parsed_text(), texts)
		if node is OptionButton:
			for i: int in node.item_count:
				_text(tag, node, node.get_item_text(i), texts)
		if "label_text" in node:
			_text(tag, node, node.label_text, texts)
	_screens[tag] = texts
	var all: String = "\n".join(texts)
	for item: String in required:
		u.check(not item.is_empty() and all.contains(item), tag + " missing " + item)
	var shot: Image = root.get_texture().get_image()
	u.check(shot.save_png(u.out_dir.path_join(tag + ".png")) == OK, tag + " screenshot")
	print("ENGLISH_SCREEN ", tag, " ", JSON.stringify(texts))


func _on_screen(node: Control) -> bool:
	if not node.is_visible_in_tree() or node.self_modulate.a <= 0.01:
		return false
	var area: Rect2 = node.get_global_rect().intersection(root.get_visible_rect())
	var parent: CanvasItem = node
	while parent != null:
		if parent.modulate.a <= 0.01:
			return false
		if parent is Control and parent.clip_contents:
			area = area.intersection(parent.get_global_rect())
		parent = parent.get_parent() as CanvasItem
	return area.has_area()


func _text(tag: String, node: Node, value: String, texts: PackedStringArray) -> void:
	if value.strip_edges().is_empty():
		return
	texts.append(value.strip_edges())
	u.check(_bad.search(value) == null, "%s %s %s" % [tag, node.get_path(), value])


func _tap(button: Button) -> void:
	u.check(button.is_visible_in_tree() and not button.disabled, "tap " + button.name)
	for down: bool in [true, false]:
		var event: InputEventScreenTouch = InputEventScreenTouch.new()
		event.index = 2
		event.position = button.get_global_rect().get_center()
		event.pressed = down
		root.push_input(event, true)
