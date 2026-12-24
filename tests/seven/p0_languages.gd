extends "res://tests/induction/field_phone.gd"
## Use an isolated profile: the overlay writes the real language preference.

const LANGS := ["en", "zh", "ja", "ko", "id"]
const SCREENS := [Vector2i(640,360), Vector2i(845,390), Vector2i(800,360)]


func _run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	await _enter_phone()
	film.set_process(false)
	game._field_staging(true)
	film.play_order(0, player)
	film.elapsed = 49.0
	film._sample_timeline(film.elapsed, true)
	var line: Label = film.get_node("HudLayer/Film/Caption/Line")
	var beat: String = film._beat.id
	var speech := film.get_node("Dialogue") as AudioStreamPlayer
	var track := speech.stream
	for screen: Vector2i in SCREENS:
		root.size = screen
		await u.frames(4)
		for code: String in LANGS:
			i18n.set_language(code)
			await u.frames(4)
			u.check(speech.stream == track and film.elapsed == 49.0 and paused, "overlay kept playback " + code)
			u.check(film._beat.id == beat and line.text == GameText.text("train.line." + beat, ""), "live subtitle " + code)
			u.check(line.get_line_count() <= 2 and line.get_line_count() == line.get_visible_line_count(), "subtitle lines " + code)
			u.check(root.get_visible_rect().encloses(line.get_global_rect()), "subtitle bounds " + code)
			if screen.x == 845:
				await u.screenshot(code + "_subtitles")
	film._finish()
	film.set_process(true)
	await u.frames(4)
	game.pause()
	game.pause_menu.open_settings()
	game.pause_menu.select_tab(&"game")
	var page: Control = game.pause_menu
	var picker: OptionButton = page._controls[&"language"]
	var hint: Label = film._guide._hint
	var safe := Vector4(68,0,68,24)
	pad.safe_insets_override = safe
	for screen: Vector2i in SCREENS:
		root.size = screen
		await u.frames(4)
		for code: String in LANGS:
			i18n.set_language(code)
			await u.frames(4)
			var tag := "%s %s " % [screen.x,code]
			u.check(picker.get_item_metadata(picker.selected) == code and paused, tag + "picker")
			var area := root.get_visible_rect().grow_individual(-safe.x,-safe.y,-safe.z,-safe.w)
			var panel: Control = page._settings_page.panel
			u.check(area.encloses(panel.get_global_rect()), tag + "panel " + str(panel.get_global_rect()))
			u.check(page._rows.size.x <= page._scroll.size.x, tag + "rows " + str(page._rows.size))
			for i in 13:
				hint.text = GameText.text("field.%d.touch" % i,"")
				film._guide.fit_hint()
				var font := hint.get_theme_font("font")
				var px := hint.get_theme_font_size("font_size")
				await process_frame
				var height := font.get_multiline_string_size(hint.text,HORIZONTAL_ALIGNMENT_LEFT,film._guide._bar.size.x,px).y
				u.check(height <= font.get_height(px)*2+2,tag+"hint "+str(i)+" "+hint.text)
			if screen.x == 845:
				await u.screenshot(code + "_settings")
	game.pause_menu.close()
	game.open_main_menu()
	var menu: Control = menus.v2_main_menu()
	menu.set_training_recommended(true)
	menu.show_checkpoint(true)
	for screen: Vector2i in SCREENS:
		root.size = screen
		await u.frames(5)
		for code: String in LANGS:
			i18n.set_language(code)
			await u.frames(5)
			var tag := "%s %s " % [screen.x,code]
			for button: Button in menu.buttons():
				u.check(menu.get_global_rect().encloses(button.get_global_rect()),tag+button.text)
			for row: Button in menu.buttons().slice(0,5):
				u.check(is_equal_approx(row.size.x,menu.induction_button.size.x),tag+"plate "+row.text)
				if row.ticket_mark:
					u.check(row.size.x >= row.get_minimum_size().x+45,tag+"lock "+row.text)
			u.check(menu.settings_button.size.x >= menu.settings_button.get_minimum_size().x+40,tag+"gear")
			var first: Rect2 = menu.induction_button.get_global_rect()
			var badge: Rect2 = menu.recommend_tag.get_global_rect()
			u.check(first.encloses(badge) and badge.position.x > first.position.x + menu.induction_button.get_minimum_size().x * menu.menu_area.scale.x,tag+"badge")
			u.check(menu._title_block.get_global_rect().end.y < first.position.y,tag+"title")
			if screen.x == 845:
				await u.screenshot(code + "_menu")
	GameText.select("")
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("P0_LAYOUT_RESULT")
