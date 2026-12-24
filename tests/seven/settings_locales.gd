extends "res://tests/induction/field_phone.gd"
## Inspect live values as well as catalog coverage. Run with an isolated profile.

const LABELS := {
	&"settings": "settings.title", &"quality": "settings.quality", &"fov": "settings.fov",
	&"flash_strength": "field.grip.flash", &"impact_detail": "field.grip.detail",
	&"language": "settings.language", &"aim_toggle": "settings.aim", &"easy_fire": "station.auto",
	&"camera_strength": "settings.camera", &"vibration": "field.grip.vibration",
	&"mouse_sensitivity": "settings.mouse", &"touch_sensitivity": "settings.touch",
	&"gyro_mode": "settings.gyro", &"gyro_sensitivity": "settings.gyro.sensitivity",
	&"gyro_invert_y": "settings.gyro.invert", &"native": "settings.gyro.native",
	&"Master": "settings.bus.master", &"Music": "settings.bus.music", &"SFX": "settings.bus.sfx",
	&"Ambience": "settings.bus.ambience", &"Voice": "settings.bus.voice",
}
const GYRO := ["station.off", "settings.gyro.ads", "settings.gyro.always"]
var page: Control
var catalog: Dictionary
var tag: String


func _run() -> void:
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	await _enter_phone()
	catalog = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json")).messages
	page = game.pause_menu
	game.pause()
	page.open_settings()
	for screen: Vector2i in [Vector2i(640, 360), Vector2i(844, 390), Vector2i(1280, 720)]:
		root.size = screen
		pad.force_visible = screen.x < 1000
		pad.safe_insets_override = Vector4(68, 0, 68, 24) if pad.force_visible else Vector4.ZERO
		pad.refresh_layout()
		await u.frames(4)
		for code: String in GameText.OPTIONS.keys().slice(1):
			tag = "%d_%s_" % [screen.x, code]
			GameText.select(code)
			await u.frames(4)
			_check_copy(code)
			for key: StringName in page.PAGES:
				page.select_tab(key)
				await u.frames(4)
				var safe := root.get_visible_rect()
				if pad.force_visible:
					safe = safe.grow_individual(-68, 0, -68, -24)
				u.check(safe.grow(1).encloses(page._settings_page.panel.get_global_rect()), tag + str(key) + " panel")
				u.check(page._rows.size.x <= page._scroll.size.x + 1, tag + str(key) + " scroll")
				u.check(page._tabs[key].text == catalog["settings.tab." + str(key)].translations[code], tag + str(key))
				if screen.x == 844:
					await u.screenshot(tag + str(key))
		page.select_tab(&"game")
		GameText.select("")
		for code: String in GameText.OPTIONS.keys().slice(1):
			i18n._receive_language(code)
			await u.frames(4)
			tag = "%d_%s_follow" % [screen.x, code]
			var language: OptionButton = page._controls[&"language"]
			u.check(language.selected == 0 and language.text == catalog["settings.follow"].translations[GameText.language()], tag + " text")
			var safe := root.get_visible_rect()
			if pad.force_visible:
				safe = safe.grow_individual(-68, 0, -68, -24)
			u.check(safe.grow(1).encloses(page._settings_page.panel.get_global_rect()), tag + " panel")
			if screen.x == 640 and code in ["de", "ru", "id", "fr", "en"]:
				await u.screenshot(tag)
		if pad.force_visible:
			page.select_tab(&"controls")
			await u.frames(3)
			pad.open_layout()
			var editor: Control = pad._layout_editor
			for code: String in GameText.OPTIONS.keys().slice(1):
				tag = "%d_%s_layout" % [screen.x, code]
				GameText.select(code)
				await u.frames(4)
				u.check(editor.is_visible_in_tree() and editor._name_for(&"minimap") == catalog["field.grip.minimap"].translations[code], tag)
				u.check(editor._grip.safe.encloses(editor._header.get_global_rect()), tag + " header " + str(editor._header.get_global_rect()))
				u.check(editor._grip.safe.encloses(editor._dial.get_global_rect()), tag + " dial")
				var preview: Rect2 = editor.get_node("Faces").get_global_transform() * editor._grip.safe
				u.check(not editor._header.get_global_rect().intersects(preview), tag + " unobstructed map")
				u.check(not editor._dial.get_global_rect().intersects(preview), tag + " unobstructed actions")
				if screen.x == 844 or code in ["de", "ru"]:
					await u.screenshot(tag)
			editor.hide()
	GameText.select("")
	page.close()
	game.open_main_menu()
	await u.frames(5)
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("SETTINGS_LOCALES_RESULT")


func _check_copy(code: String) -> void:
	u.check(GameText.language() == code and paused and page.settings_open(), tag + " retained")
	for key: StringName in LABELS:
		u.check(page._captions[key].text == catalog[LABELS[key]].translations[code], tag + str(key))
	var quality: OptionButton = page._controls[&"quality"]
	var gyro: OptionButton = page._controls[&"gyro_mode"]
	for i in GameSettings.QUALITY_LEVELS.size():
		var key := "settings.quality." + String(GameSettings.QUALITY_LEVELS[i])
		u.check(quality.get_item_text(i) == catalog[key].translations[code], tag + key)
	for i in GYRO.size():
		u.check(gyro.get_item_text(i) == catalog[GYRO[i]].translations[code], tag + GYRO[i])
	for picker: OptionButton in [quality, gyro, page._controls[&"language"]]:
		u.check(picker.text == picker.get_item_text(picker.selected), tag + " selected " + picker.text)
	for key: StringName in page.SWITCHES:
		var button: CheckButton = page._controls[key]
		var term := "station.on" if button.button_pressed else "station.off"
		if key == &"aim_toggle":
			term = "settings.aim.toggle" if button.button_pressed else "settings.aim.hold"
		u.check(button.text == catalog[term].translations[code], tag + term)
		u.check(button.accessibility_name == page._captions[key].text + " · " + button.text, tag + str(key))
