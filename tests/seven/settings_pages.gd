extends "res://tests/induction/field_phone.gd"
## Exercise the live menu with touch and mouse packets in one process. Use
## CHECK_OUT and an isolated HOME because GameText.select stores preferences.

const SECTIONS := {
	&"display": [&"quality", &"fov", &"flash_strength", &"impact_detail"],
	&"game": [&"language", &"aim_toggle", &"easy_fire", &"camera_strength", &"vibration"],
	&"controls": [&"touch_layout", &"mouse_sensitivity", &"touch_sensitivity",
			&"gyro_mode", &"gyro_sensitivity", &"gyro_invert_y"],
	&"audio": [&"Master", &"Music", &"SFX", &"Ambience", &"Voice"],
}
var _menu: Control
var _scroll: ScrollContainer


func _run() -> void:
	if OS.get_environment("CHECK_OUT").is_empty():
		push_error("Supply an isolated CHECK_OUT")
		quit(2)
		return
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	await _enter_phone()
	_menu = game.pause_menu
	_scroll = _menu._scroll
	var settings: Node = game.settings
	settings.path = u.out_dir.path_join("settings.cfg")
	_config(settings)
	var rounds: int = player.weapons.rounds()
	game.pause()
	await u.frames(4)
	await _choose(_menu._buttons[&"settings"], true)
	u.check(paused and _menu.settings_open() and not pad.visible, "pause menu owns input")
	Input.emulate_touch_from_mouse = true
	for language: String in ["zh", "en"]:
		GameText.select(language)
		await _pages(language, true)
	await _drag_from_button()
	await _choose(_menu._buttons[&"back"], true)
	await _choose(_menu._buttons[&"resume"], true)
	u.check(not paused and not _menu.is_open() and not intent.fire
			and player.weapons.rounds() == rounds, "no hidden fire")
	Input.emulate_touch_from_mouse = false
	pad.force_visible = false
	pad.safe_insets_override = Vector4.ZERO
	root.size = Vector2i(1280, 720)
	pad.refresh_layout()
	GameText.select("zh")
	await u.frames(5)
	await _desktop_pause(false)
	game.open_main_menu()
	await u.frames(8)
	await _choose(menus.settings_button(), false)
	_check_desktop("main menu")
	for language: String in ["zh", "en"]:
		GameText.select(language)
		await _pages(language, false)
	await _keyboard_tabs()
	await _choose(_menu._buttons[&"back"], false)
	u.check(menus.v2_menu_visible() and not _menu.is_open(), "back to station list")
	u.check(menus.v2_main_menu().is_ancestor_of(root.gui_get_focus_owner()), "main menu regains focus")
	await _enter(false)
	await _desktop_pause(true)
	game.open_main_menu()
	await u.frames(5)
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("SETTINGS_PAGES_RESULT")


func _check_desktop(tag: String) -> void:
	u.check(_menu.settings_open() and _menu._tabs[&"display"].button_pressed, tag + " opens display")
	u.check(_menu._settings_page.panel.get_theme_stylebox(&"panel") is StyleBoxTexture, tag + " station case")
	u.check(_menu._captions[&"tab_keys"].is_visible_in_tree(), tag + " keyboard shortcuts")
	u.check(root.get_visible_rect().encloses(_menu._settings_page.panel.get_global_rect()), tag + " fits screen")
	for key: StringName in SECTIONS:
		var tab: Button = _menu._tabs[key]
		u.check(tab.is_visible_in_tree() and tab.get_theme_stylebox(&"pressed") is StyleBoxTexture,
				tag + " plated tab " + key)


func _desktop_pause(classic: bool) -> void:
	var tag := "desktop_classic" if classic else "desktop_zh_pause"
	player.set_input_owner(&"desktop")
	var rounds: int = player.weapons.rounds()
	game.pause()
	await u.frames(5)
	u.check(paused and _menu._station != classic, tag + " pause type")
	await _choose(_menu._buttons[&"settings"], false)
	_check_desktop(tag)
	await u.screenshot(tag)
	await _choose(_menu._tabs[&"controls"], false)
	var gain: HSlider = _menu._controls[&"mouse_sensitivity"]
	u.check(gain.is_visible_in_tree() and _menu._values[&"mouse_sensitivity"].is_visible_in_tree(),
			tag + " mouse sensitivity and value")
	u.check(gain.get_theme_icon(&"grabber") is AtlasTexture, tag + " brass slider")
	await u.screenshot(tag + "_controls")
	await _choose(_menu._tabs[&"audio"], false)
	await _keyboard_tabs()
	await _key_press(KEY_ESCAPE)
	u.check(paused and _menu._pause.root.is_top() and not _menu.settings_open(), tag + " escape stays paused")
	u.check(_menu._buttons[&"settings"].has_focus(), tag + " focus returns to settings")
	await _choose(_menu._buttons[&"resume"], false)
	u.check(not paused and not _menu.is_open() and not intent.fire and player.weapons.rounds() == rounds,
			tag + " no input leaks on resume")


func _config(settings: Node) -> void:
	var legacy := ConfigFile.new()
	legacy.set_value("meta", "version", 1)
	legacy.set_value("progress", "campaign_unlocked", 4)
	legacy.set_value("input", "unknown", "retain")
	u.check(legacy.save(settings.path) == OK, "legacy fixture")
	settings.load_settings()
	u.check(settings.aim_toggle and settings.gyro_mode == &"off"
			and settings.gyro_sensitivity == 1.0 and not settings.gyro_invert_y, "legacy defaults")
	settings.set_value(&"aim_toggle", false)
	settings.set_value(&"gyro_mode", &"ads")
	settings.set_value(&"gyro_sensitivity", 1.75)
	settings.set_value(&"gyro_invert_y", true)
	var copy: Node = settings.get_script().new()
	copy.path = settings.path
	copy.load_settings()
	u.check(not copy.aim_toggle and copy.gyro_mode == &"ads" and copy.gyro_invert_y
			and is_equal_approx(copy.gyro_sensitivity, 1.75), "settings round trip")
	u.check(copy.campaign_unlocked == 4 and legacy.load(settings.path) == OK
			and legacy.get_value("input", "unknown") == "retain", "progress and unknown keys survive")
	copy.path = u.out_dir.path_join("future.cfg")
	legacy.set_value("meta", "version", settings.VERSION + 1)
	legacy.set_value("input", "gyro_mode", "unsupported")
	legacy.set_value("input", "gyro_sensitivity", 400)
	u.check(legacy.save(copy.path) == OK, "future fixture")
	var contents := FileAccess.get_file_as_bytes(copy.path)
	copy.load_settings()
	u.check(copy.gyro_mode == &"off" and copy.gyro_sensitivity == 3.0, "reject invalid input")
	copy.set_value(&"aim_toggle", true)
	u.check(not copy.can_save and copy.save_settings() == ERR_UNAVAILABLE
			and contents == FileAccess.get_file_as_bytes(copy.path), "future file unchanged")
	copy.free()


func _choose(button: Button, touch: bool) -> void:
	u.check(button.is_visible_in_tree() and not button.disabled, "reachable " + button.name)
	var center: Vector2 = button.get_global_rect().get_center()
	if touch:
		_tap(8, center, true)
		_drag(8, center + Vector2(3, 0), Vector2(3, 0))
		_tap(8, center + Vector2(3, 0), false)
	else:
		for down: bool in [true, false]:
			var click := InputEventMouseButton.new()
			click.position = center
			click.global_position = center
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = down
			root.push_input(click, true)
	await u.frames(5)


func _pages(language: String, touch: bool) -> void:
	await u.frames(5)
	var prefix := ("phone_" if touch else "desktop_") + language + "_"
	var safe := root.get_visible_rect()
	if touch:
		safe = safe.grow_individual(-68, 0, -68, -24)
	u.check(GameText.language() == language, prefix + "language applied")
	for section: StringName in SECTIONS:
		var tab: Button = _menu._tabs[section]
		await _choose(tab, touch)
		var tag := prefix + String(section)
		var panel: Rect2 = _menu._settings_page.panel.get_global_rect()
		u.check(safe.grow(1.0).encloses(panel), tag + " panel " + str(panel))
		u.check(panel.encloses(tab.get_global_rect()) and not tab.text.is_empty(), tag + " tab")
		u.check(_menu._rows.size.x <= _scroll.size.x + 1.0, tag + " no horizontal clipping")
		for key: StringName in _menu._controls:
			var active: bool = key in SECTIONS[section]
			var control: Control = _menu._controls[key]
			u.check(control.is_visible_in_tree() == active, tag + " visibility " + key)
		await u.screenshot(tag)
		if section == &"game":
			var previous: bool = game.settings.aim_toggle
			await _choose(_menu._controls[&"aim_toggle"], touch)
			u.check(game.settings.aim_toggle != previous, tag + " change aim mode")
		if section == &"controls":
			var selector: OptionButton = _menu._controls[&"gyro_mode"]
			u.check(selector.item_count == 3 and selector.selected == 1, tag + " gyro restored")
			# Native popup windows are separate from the viewport under test.
			# Replay their selection signal and verify the settings binding.
			for index: int in [2, 0, 1]:
				selector.select(index)
				selector.item_selected.emit(index)
				u.check(game.settings.gyro_mode == [&"off", &"ads", &"always"][index],
						tag + " gyro mode " + str(index))
			_scroll.ensure_control_visible(_menu._controls[&"gyro_invert_y"])
			await u.frames(4)
			await u.screenshot(tag + "_gyro")
			var sensitivity: HSlider = _menu._controls[&"gyro_sensitivity"]
			var gain: float = sensitivity.value
			sensitivity.value = 2.25
			u.check(game.settings.gyro_sensitivity == 2.25
					and _menu._values[&"gyro_sensitivity"].text == "2.25×", tag + " gyro gain")
			sensitivity.value = gain
			var previous: bool = game.settings.gyro_invert_y
			await _choose(_menu._controls[&"gyro_invert_y"], touch)
			u.check(game.settings.gyro_invert_y != previous, tag + " change inversion")


func _drag_from_button() -> void:
	await _choose(_menu._tabs[&"controls"], true)
	# Force overflow even on displays that fit every row at normal text size.
	var note: Label = _menu._captions[&"native"]
	var previous: Vector2 = note.custom_minimum_size
	note.custom_minimum_size.y = _scroll.size.y * 0.5
	await u.frames(4)
	var action: Button = _menu._controls[&"touch_layout"]
	var at: Vector2 = action.get_global_rect().get_center()
	var start: int = _scroll.scroll_vertical
	_tap(7, at, true)
	for i in 5:
		at.y -= 24.0
		_drag(7, at, Vector2.UP * 24.0)
		await u.frames(1)
	_tap(7, at, false)
	await u.frames(4)
	u.check(_scroll.scroll_vertical > start, "swipe from layout button scrolls")
	u.check(not is_instance_valid(pad._layout_editor) or not pad._layout_editor.visible,
			"swipe does not launch layout")
	note.custom_minimum_size = previous


func _key_press(code: Key) -> void:
	for down: bool in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = down
		root.push_input(key, true)
	await u.frames(3)


func _keyboard_tabs() -> void:
	for pair: Array in [[KEY_E, &"display"], [KEY_PAGEUP, &"audio"], [KEY_Q, &"controls"], [KEY_PAGEDOWN, &"audio"]]:
		await _key_press(pair[0])
		var tab: Button = _menu._tabs[pair[1]]
		u.check(tab.button_pressed and tab.has_focus(), "keyboard tab " + pair[1])
