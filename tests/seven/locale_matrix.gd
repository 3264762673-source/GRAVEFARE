extends SceneTree
## Run without a native language override for the live-switch matrix. Use
## -- --language=... --probe for individual cold-start checks.

const Util = preload("res://tests/doom/check_util.gd")
const Text = preload("res://game/core/game_text.gd")
const Line = preload("res://game/greyline/through/grey_line.gd")
const Story = preload("res://game/induction/last_train_story.gd")
const Mail = preload("res://game/greyline/through/mail_run.gd")
const MARK: String = "GRAVEFARE_LOCALE_RESULT"
const SIZES: Array[Vector2i] = [Vector2i(640, 360), Vector2i(844, 390), Vector2i(780, 360), Vector2i(800, 360)]
var u: RefCounted
var game: Node
var main: Control
var messages: Dictionary
var cases: int = 0
var stress: bool = false


class RouteState extends Node:
	var s1_thrown: bool = false
	var s2_thrown: bool = false
	var core_taken: bool = false
	var stage: StringName = &""
	var extract_progress: float = 0.998
	var lever: Dictionary = {"used": false}
	var core_loaded: bool = false
	var bridge_down: bool = false
	var lever_pulled: bool = false
	var departed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	messages = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json")).messages
	if "--probe" in OS.get_cmdline_user_args():
		print("GRAVEFARE_PROBE ", Text.language(), " ", Text.text("menu.start", "Play"), " ", Text.text("train.menu.one", "01   Belfry"))
		quit()
		return
	_check_bundled_typefaces()
	stress = "--stress" in OS.get_cmdline_user_args()
	if stress:
		ProjectSettings.set_setting("internationalization/pseudolocalization/expansion_ratio", 0.35)
		ProjectSettings.set_setting("internationalization/pseudolocalization/replace_with_accents", false)
		TranslationServer.reload_pseudolocalization()
		TranslationServer.pseudolocalization_enabled = true
		var sample: String = TranslationServer.pseudolocalize("Reload weapon")
		u.check(sample.length() >= 17, "expanded text " + sample)
	root.size = SIZES[1]
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	for frame: int in 900:
		if not game.boot_loading():
			break
		await process_frame
	main = game.menus.v2_main_menu()
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await u.frames(12)
	for code: String in ["id", "zh-TW", "ja", "fil", "ko", "zh", ""]:
		i18n._receive_language(code)
		var expected: String = code if code in ["ja", "id", "ko"] else "en"
		u.check(Text.language() == expected, "effective " + code)
		u.check(main.induction_button.text == messages["train.menu.one"].translations[expected], "live " + code)
		u.check(main.get_node("%TagLabel").text == messages["menu.start"].translations[expected], "Play " + code)
		u.check(root.title == messages["rail.window_title"].translations[expected], "window title " + code)
		main._open_log()
		var later: Control = main.get_node("RouteLog")
		u.check(later.get_node("%Back").text == messages["log.back"].translations[expected], "next screen " + code)
		later.hide()
	u.check(Text.resolve("  PT_br ") == "pt" and Text.resolve("ZH_Hant") == "en", "normalized")
	u.check(Text.resolve("pl-PL") == "pl" and Text.resolve("it_IT") == "it", "regional")
	for bad: String in ["  ", "fil", "zxx", "zh-Hans-CN", "zh_TW", "ja@@", "id-", "de--DE"]:
		u.check(Text.resolve(bad) == "en", "fallback for " + bad)
	u.check(Text.text("prompt.interact", "[E] {action}", {"action": "{action}"}) == "[E] {action}", "one pass")
	# Simulate missing strings and a missing pack in an isolated QA preview.
	var entry: Dictionary = Text._catalog["menu.start"].translations
	var saved: String = entry.id
	entry.id = "  "
	Text.preview("id")
	u.check(main.get_node("%TagLabel").text == "Play", "blank translation uses English")
	u.check(main.settings_button.text == messages["v2.menu.settings"].translations.id, "other items still translated")
	entry.erase("id")
	u.check(Text.text("menu.start", "Play") == "Play", "missing entry uses English")
	entry.id = "{invented}"
	u.check(Text.text("menu.start", "Play") == "Play", "invalid placeholder uses English")
	entry.id = saved
	Text._available.erase("id")
	Text.preview("id")
	u.check(Text.language() == "en", "missing pack falls back to English")
	Text._available.id = true
	Text.preview()
	_check_live_feedback()
	await _matrix("main", main)
	main.show_checkpoint(true)
	await _matrix("bookmark", main)
	main.show_checkpoint(false)
	main._open_log()
	var board: Control = main.get_node("RouteLog")
	for digit: String in "7648901":
		board._add(digit)
	await _matrix("route", board)
	u.check(board._digits == "7648901" and not board.get_node("%Merge").disabled, "seven-digit transfer input retained")
	board.hide()
	var ticket: Control = game.ticket
	# Render the real controls without submitting a checkpoint to the platform.
	var fixture: RefCounted = await load("res://tests/seven/night_ticket.gd").open(game)
	ticket._present(2, false)
	ticket.waiting = true
	ticket._refresh()
	await _matrix("pending", ticket)
	ticket.waiting = false
	ticket._tried = true
	ticket._refresh()
	await u.frames(20)
	Text.preview()
	ticket.leave.grab_focus()
	var serial: int = ticket._serial
	for code: String in ["id", "zh-TW", "ja", "fil"]:
		i18n._receive_language(code)
		var expected: String = code if code in ["ja", "id"] else "en"
		u.check(ticket.get_node("%Detail").text == messages["ticket.detail"].translations[expected], "ticket " + code)
		u.check(ticket.leave.has_focus() and ticket._serial == serial, "choice and dialog retained " + code)
		u.check(fixture.calls.is_empty(), "no new access request " + code)
	i18n._receive_language("")
	await _matrix("ticket", ticket)
	ticket._close(false)
	fixture.preview = true
	ticket._present(5, false)
	ticket._refresh()
	await _matrix("preview", ticket)
	ticket._close(false)
	fixture.preview = false
	ticket._present(2, true)
	ticket._refresh()
	await _matrix("resume", ticket)
	ticket._close(false)
	Text.preview("ja")
	game.start_induction(1)
	for frame: int in 600:
		await process_frame
		if is_instance_valid(game.level) and game.level.has_node("Orders"):
			if game.level.get_node("Orders").elapsed > 0.60:
				break
	var film: Node = game.level.get_node("Orders")
	u.check(film.active, "opening active")
	var radio: Control = film.get_node("HudLayer/Film/Radio")
	radio.get_node("Top/Auto").pressed.emit()
	await _matrix("intro", film.get_node("HudLayer/Film"))
	_check_dialogue(film)
	for beat: RefCounted in film._story.sequences[0]:
		radio.current(beat, true)
		film.transmission.remember(beat)
	radio.get_node("Top/Record").pressed.emit()
	u.check(radio.reviewing(), "review open")
	radio._turn(-1)
	var page: int = radio._page
	await _matrix("review", radio)
	u.check(radio._page == page and radio._rows[2].visible, "full review page preserved")
	radio.get_node("Review/Sheet/Titlebar/Back").pressed.emit()
	film.skip()
	await u.frames(10)
	var map: Control = film.get_node("HudLayer/Minimap")
	map._legend = 60.0
	await _matrix("hud", game)
	film.transmission.message("field.winch", 45.0)
	await u.frames(12)
	await _matrix("live", game)
	game.pause()
	var book: Control = game.pause_menu._pause.root.get_node("QuestLog")
	book.get_node("OpenLog").pressed.emit()
	await _matrix("journal", game.pause_menu._pause.root)
	book._toggle_calls()
	await _matrix("calls", game.pause_menu._pause.root)
	u.check(book._reading and book._calls.get_line_count() > 1, "mission radio visible")
	book._toggle_calls()
	_check_routes(book)
	game.pause_menu.open_settings()
	await _matrix("settings", game.pause_menu._settings_page.root)
	game.touch.open_layout()
	await _matrix("controls", game.touch._layout_editor)
	game.touch._layout_editor.hide()
	var scroll: ScrollContainer = game.pause_menu._scroll
	scroll.scroll_vertical = roundi(scroll.get_v_scroll_bar().max_value)
	await _matrix("graphics", game.pause_menu._settings_page.root)
	game.resume()
	var mission: Node = game.level.get_node("Mission")
	var score: Dictionary = mission.stats.duplicate()
	score.merge({"kills": 987, "melee_kills": 123, "time": 367.0, "damage_taken": 12345, "armor_gained": 9999, "peak_alive": 128, "secrets_total": 3, "secrets_found": 2}, true)
	mission.completed.emit(score)
	await u.frames(25)
	await _matrix("win", game.menus._field_end)
	for chapter: int in range(2, 6):
		score.mission_id = Line.IDS[chapter - 1]
		game.menus.show_v2_end(true, score, &"")
		await _matrix("end%d" % chapter, game.menus._field_end)
	u.check(not game.menus._field_end.forward.visible, "no sixth chapter")
	game.menus.show_v2_end(false, score, &"xeno")
	await _matrix("loss", game.menus._v2_end.root)
	Text.preview()
	u.check(Text.language() == "en", "preview cleared")
	u.data["cases"] = cases
	print("GRAVEFARE_LAYOUT_CASES ", cases)
	u.finish(MARK)


## A FontVariation nested under another fallback can lose the base font's
## own fallbacks. The project theme alone cannot prove coverage in the visor.
func _check_bundled_typefaces() -> void:
	var distinct: Dictionary[int, bool] = {}
	for record: Dictionary in messages.values():
		for line: String in record.translations.values():
			for index: int in line.length():
				var point: int = line.unicode_at(index)
				if point >= 32 and point not in [0x200B, 0x200C, 0x200D, 0x200E, 0x200F]:
					distinct[point] = true
	var faces: Array[Font] = [
		ThemeDB.get_project_theme().default_font,
		ThemeDB.get_project_theme().get_font("font", "Heading"),
		load("res://game/hud/visor/instrument.tres"),
		load("res://game/greyline/dials/Engraved.tres")
	]
	for face: Font in faces:
		preload("res://client/ui_fonts.gd").disable_system_fallback(face)
		var missing: PackedStringArray = []
		for point: int in distinct:
			if not face.has_char(point):
				missing.append("U+%04X" % point)
		u.check(missing.is_empty(), "%s missing %d glyphs %s" % [face.resource_path, missing.size(), ", ".join(missing.slice(0, 6))])
	print("GRAVEFARE_FONT_CASES ", distinct.size(), " x ", faces.size())


func _check_dialogue(film: Node) -> void:
	var body: Label = film.get_node("HudLayer/Film/Caption/Line")
	var font: Font = body.get_theme_font("font")
	var px: int = body.get_theme_font_size("font_size")
	var letters: RefCounted = Mail.new()
	var lines: int = 0
	for code: String in Text.LANGUAGES:
		if stress and code != "en":
			continue
		Text.preview(code)
		for run: RefCounted in [film._story, letters]:
			for segment: Array in run.sequences.values():
				for beat: Story.Beat in segment:
					var key: String = "train.line." + beat.id
					var nameplate: String = messages["train." + String(beat.role)].translations[code]
					var spoken: String = messages[key].translations[code]
					var speaker: String = nameplate.split(" / ")[0].split(" · ")[0]
					u.check(Story.transcript(beat) == speaker + "    " + spoken, key + " transcript " + code)
					var rendered: String = body.tr(spoken) if stress else spoken
					var bounds: Vector2 = font.get_multiline_string_size(rendered, HORIZONTAL_ALIGNMENT_CENTER, body.size.x, px)
					u.check(bounds.y <= font.get_height(px) * 4.0 + 1.0, key + " subtitle height " + code)
					lines += 1
	u.check(lines >= 52 * (1 if stress else Text.LANGUAGES.size()), "story coverage")
	print("GRAVEFARE_DIALOGUE_CASES ", lines)


func _check_routes(book: Control) -> void:
	for code: String in Text.LANGUAGES:
		if stress and code != "en":
			continue
		Text.preview(code)
		var route: RouteState = RouteState.new()
		_check_hint(book, route, 3, "quest.yardpath")
		route.s1_thrown = true
		_check_hint(book, route, 3, "train.hint.31")
		route.s1_thrown = false
		route.s2_thrown = true
		_check_hint(book, route, 3, "train.hint.31")
		route.s1_thrown = true
		_check_hint(book, route, 3, "quest.yardlast")
		_check_hint(book, route, 4, "quest.archivepath")
		route.core_taken = true
		_check_hint(book, route, 4, "quest.archivelast")
		route.stage = &"lever"
		_check_hint(book, route, 4, "quest.archivetop")
		route.lever.used = true
		_check_hint(book, route, 4, "archive.rising")
		route.stage = &"open"
		_check_hint(book, route, 4, "quest.archiveout")
		_check_hint(book, route, 5, "quest.dawnpath")
		route.core_loaded = true
		_check_hint(book, route, 5, "quest.dawnguard")
		route.lever_pulled = true
		_check_hint(book, route, 5, "quest.dawnlast")
		route.bridge_down = true
		route.departed = true
		_check_hint(book, route, 5, "quest.dawnride")
		route.free()
	book._refresh()


func _check_hint(book: Control, route: RouteState, chapter: int, key: String) -> void:
	book._mail_run(chapter, route)
	var label: Label = book.get_node("Sheet/Page/Plan/Route")
	var code: String = Text.language()
	u.check(label.text == messages[key].translations[code], key + " route " + code)


func _check_live_feedback() -> void:
	var state: Node = root.get_node("GameState")
	var card: Control = game.hud.notice_card
	var subtitle: Label = game.hud.subtitle
	var voice: Node = get_first_node_in_group(&"voice_player")
	card.clear_for_transfer()
	state.notify(&"flow.blood", "Blood chain ×{stacks}", {"stacks": 3})
	state.notify(&"secret.found", "Secret found!", {})
	u.check(card.queue_size() == 1, "second notice queued")
	if voice != null:
		subtitle.find_voice()
		voice.line_started.emit(&"root", &"root_kill_1", "Read. No reply.")
	var hold: float = subtitle._left
	Text.preview("ja")
	var notice: String = messages["flow.blood"].translations.ja
	u.check(card.current_notice() == notice.replace("{stacks}", "3"), "active notice updated")
	u.check(not card._queue.is_empty() and card._queue[0].text == messages["secret.found"].translations.ja, "queued notice updated")
	if voice != null:
		u.check(subtitle.text == messages["voice.root_kill_1"].translations.ja, "live subtitle updated")
		u.check(subtitle._left == hold, "subtitle time preserved")
		subtitle.hide()
	card.clear_for_transfer()
	Text.preview()
	var weapon: Script = load("res://game/level/weapon_pickup.gd")
	var pistol: Resource = load("res://game/data/weapons/glock17.tres")
	var token: Script = load("res://game/level/key_token.gd")
	var weapon_name: Callable = Callable(weapon, "notice_name").bind(&"glock17", pistol, true)
	var color: Callable = Callable(token, "color_label").bind(&"blue")
	state.notify(&"weapon.new", "New weapon · {name}", {"name": weapon_name})
	state.notify(&"key.collected", "Got the {color} access token", {"color": color})
	for code: String in ["ja", "id", "ko", "zh-TW", "en"]:
		Text.preview(code)
		var pickup: String = messages["weapon.new"].translations[code]
		var access: String = messages["key.collected"].translations[code]
		u.check(card.current_notice() == pickup.replace("{name}", messages["field.night_pass"].translations[code]), "weapon name " + code)
		u.check(card.queue_size() == 1 and card._queue[0].text == access.replace("{color}", messages["v2.key.blue"].translations[code]), "queued key " + code)
	card.clear_for_transfer()
	Text.preview()


func _matrix(page: String, panel: Node) -> void:
	for size: Vector2i in SIZES:
		root.size = size
		await u.frames(3)
		for code: String in Text.LANGUAGES:
			if stress and code != "en":
				continue
			Text.preview(code)
			for frame: int in 4:
				await process_frame
			var tag: String = "%s_%s_%d" % [page, code, size.x]
			u.check(Text.language() == code and (panel == game or panel.is_visible_in_tree()), tag + " visible")
			if page == "main" or page == "bookmark":
				u.check(main.settings_button.text == messages["v2.menu.settings"].translations[code], tag + " translated")
				_check_menu(tag, code, page == "bookmark")
			elif page in ["ticket", "resume", "preview", "pending"]:
				var key: String = "ticket.resume.title" if page == "resume" else "ticket.title"
				u.check(panel.get_node("%Title").text == messages[key].translations[code], tag + " ticket")
				var state: String = {"pending": "ticket.waiting", "ticket": "ticket.closed", "resume": "ticket.resume.hint", "preview": "ticket.preview"}[page]
				u.check(panel.get_node("%State").text.begins_with(messages[state].translations[code]), tag + " ticket status")
				u.check(not panel.proceed.get_global_rect().intersects(panel.leave.get_global_rect()), tag + " separate actions")
				if page == "pending":
					u.check(panel.waiting and panel.proceed.disabled and panel.leave.disabled, tag + " pending")
			elif page == "review":
				for row: Button in panel._rows:
					u.check(row.visible and row.get_node("Flow/Speech").text != "", tag + " voice history")
			elif page == "calls":
				var calls: RichTextLabel = panel.get_node("QuestLog/Sheet/Page/Calls")
				u.check(calls.is_visible_in_tree() and not calls.get_parsed_text().is_empty(), tag + " transcript")
				u.check(calls.get_content_height() <= calls.size.y + 2 or calls.scroll_active, tag + " transcript height")
			elif page == "controls":
				var apply_button: Button = panel.get_node("Header/Apply")
				u.check(panel._grip.safe.encloses(Rect2(apply_button.position + apply_button.get_parent().position, apply_button.size)), tag + " Apply in safe area")
			elif page == "hud":
				u.check(game.touch.button(&"fire").label_text == messages["touch.fire"].translations[code], tag + " fire")
				var legend: Label = game.level.get_node("Orders/HudLayer/Minimap/Legend")
				u.check(legend.is_visible_in_tree() and legend.text == messages["field.minimap_hold"].translations[code], tag + " map hint")
				u.check(legend.get_line_count() <= 2, tag + " map hint lines")
			elif page == "live":
				var speech: Label = game.level.get_node("Orders/HudLayer/Transmission")
				u.check(speech.is_visible_in_tree() and speech.text == messages["field.winch"].translations[code], tag + " live call")
			elif page == "win" or page.begins_with("end"):
				var chapter: int = 1 if page == "win" else int(page[-1])
				u.check(panel.get_node("%Title").text == messages["through.win.%d" % chapter].translations[code], tag + " result")
				_check_result(panel, tag)
			_check_layout(tag, panel)
			cases += 1
			if (size == SIZES[1] or "--all-sizes" in OS.get_cmdline_user_args()) and not u.out_dir.is_empty():
				await u.screenshot(tag)
	print("GRAVEFARE_PAGE ", page, " ", cases)


func _check_result(report: Control, tag: String) -> void:
	var heading: Label = report.get_node("%Title")
	var ticket: ColorRect = report.get_node("%Ticket")
	var sheet: Rect2 = report.get_node("Safe/Report").get_global_rect()
	var stamp: Rect2 = ticket.get_global_rect()
	u.check(ticket.is_visible_in_tree() and stamp.size.x >= 96.0 and sheet.encloses(stamp), tag + " passenger count")
	u.check(stamp.position.x >= heading.get_global_rect().end.x + 12.0, tag + " ticket gutter")
	u.check(heading.get_line_count() <= 2 and heading.get_line_count() == heading.get_visible_line_count(), tag + " complete outcome")
	var safe: Rect2 = report.get_global_rect().grow_individual(-68, 0, -68, -24)
	u.check(safe.grow(1.0).encloses(sheet), tag + " report respects insets")
	var portrait: Rect2 = report.get_node("Passenger").get_global_rect()
	var gestures: Rect2 = report.get_node("Passenger/Turn/Band/Plate").get_global_rect()
	u.check(not portrait.intersects(sheet) and not gestures.intersects(sheet), tag + " model and gestures clear the score")
	var actions: Control = report.get_node("Safe/Report/Actions")
	for button: Button in actions.get_children():
		if button.visible:
			u.check(button.get_global_rect().size.y * root.size.y / report.size.y >= 44, tag + " touch target " + button.name)


func _check_menu(tag: String, code: String, bookmark: bool) -> void:
	var badge: Label = main.get_node("%TagLabel")
	var settings: Button = main.settings_button
	var route: Button = main.get_node("%LogButton")
	var play: Button = main.induction_button
	var title: Label = main.get_node("%Title")
	u.check(badge.text == messages["menu.start"].translations[code], tag + " Play")
	var foundry: String = "ticket.pickup" if bookmark else "train.menu.two"
	u.check(main.foundry_button.text == messages[foundry].translations[code], tag + " Foundry label")
	u.check(not route.get_global_rect().intersects(settings.get_global_rect()), tag + " header buttons")
	u.check(title.size.x <= 620.0, tag + " title leaves the character clear")
	u.check(play.get_global_rect().encloses(badge.get_global_rect()), tag + " Play in button")
	var play_edge: float = play.get_theme_stylebox("normal").get_margin(SIDE_LEFT) + _width(play)
	u.check(play_edge < main.recommend_tag.position.x, tag + " Play badge gutter")
	for row: Button in [main.foundry_button, main.yard_button, main.registry_button, main.dawn_button]:
		u.check(is_equal_approx(row.size.x, play.size.x), tag + " aligned station plates " + row.name)
	for plate: Button in [main.yard_button, main.registry_button, main.dawn_button]:
		var edge: float = plate.get_theme_stylebox("normal").get_margin(SIDE_LEFT) + _width(plate)
		# line_button draws a 25-unit lock centred 69 units from the right.
		u.check(edge <= plate.size.x - 86, tag + " padlock gutter " + plate.name)


func _width(item: Control) -> float:
	var font: Font = item.get_theme_font("font")
	var px: int = item.get_theme_font_size("font_size")
	if item is Label and item.label_settings != null:
		if item.label_settings.font != null:
			font = item.label_settings.font
		px = item.label_settings.font_size
	var rendered: String = item.tr(item.text) if stress else item.text
	return font.get_multiline_string_size(rendered, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


func _check_layout(tag: String, panel: Node) -> void:
	var contents: int = 0
	for item: Control in panel.find_children("*", "Control", true, false):
		if not (item is Label or item is Button) or not item.is_visible_in_tree() or item.text.is_empty():
			continue
		if item.modulate.a < 0.01 or item.self_modulate.a < 0.01:
			continue
		var viewport: Rect2 = root.get_visible_rect()
		var bounds: Rect2 = item.get_global_rect()
		if not viewport.intersects(bounds):
			continue
		contents += 1
		u.check(not item.text.contains("{") and not item.text.contains("�"), tag + " " + item.name)
		if item is Label and item.autowrap_mode != TextServer.AUTOWRAP_OFF:
			if item.get_line_count() > item.get_visible_line_count() and (item.clip_text or item.max_lines_visible > 0):
				u.check(false, "%s clipped lines in %s (%s)" % [tag, item.name, item.text])
		elif not item is OptionButton:
			var padding: float = item.get_theme_stylebox("normal").get_minimum_size().x
			var width: float = _width(item)
			if width + padding > item.size.x + 3.0:
				u.check(false, "%s text too wide in %s (%s, needs %.1f, has %.1f)" % [tag, item.name, item.text, width + padding, item.size.x])
		var ancestor: Node = item.get_parent()
		while ancestor is Control:
			if ancestor is ScrollContainer:
				break
			if ancestor.clip_contents and not ancestor.get_global_rect().grow(2).encloses(bounds):
				u.check(false, "%s %s clips %s (%s)" % [tag, ancestor.name, item.name, item.text])
			ancestor = ancestor.get_parent()
		if not viewport.grow(2).encloses(bounds) and not tag.begins_with("settings") and not tag.begins_with("graphics"):
			u.check(false, "%s outside viewport at %s (%s)" % [tag, item.name, item.text])
	u.check(contents > 0, tag + " nonblank")
