extends "res://tests/induction/field_phone.gd"
## Drive the station controls with touch events. A rendered run also records
## each settings section and the two rescue-card layouts.

var _page: Control
var _roll: ScrollContainer
var _audio_before: float
var _messages: Dictionary


func _run() -> void:
	i18n.set_language(_arg("--language", "en"))
	await _enter_phone()
	_messages = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json")).messages
	_page = game.pause_menu
	_roll = _page._scroll
	game.settings.path = u.out_dir.path_join("station-settings.cfg")
	var previous: int = player.weapons.rounds()
	game.pause()
	await _settle()
	_check_pause()
	await u.screenshot("station_pause")
	await _rotate_pause()
	await _touch(_page._buttons[&"settings"])
	u.check(paused and _page.settings_open() and not pad.visible, "settings owns input")
	await _settings()
	await _touch(_page._buttons[&"back"])
	u.check(not _page.settings_open() and paused, "back keeps the map suspended")
	await _touch(_page._buttons[&"resume"])
	u.check(not paused and not _page.is_open() and pad.visible, "single tap to resume")
	u.check(not intent.fire and previous == player.weapons.rounds(), "no gesture leaked")
	await _rescue()
	await _classic()
	game.open_main_menu()
	await _settle()
	game.open_menu_settings()
	await _settle()
	u.check(_page.settings_open() and _page._station, "entry settings use station art")
	await _touch(_page._buttons[&"back"])
	u.check(menus.v2_menu_visible() and not _page.is_open(), "back to the five stations")
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("STATION_MENUS_RESULT")


func _settle() -> void:
	for frame in 5:
		await process_frame


func _safe() -> Rect2:
	var inset: Vector4 = pad.safe_insets()
	return root.get_visible_rect().grow_individual(-inset.x, -inset.y, -inset.z, -inset.w)


func _touch(action: Control) -> void:
	u.check(action.is_visible_in_tree(), "visible " + action.name)
	var point: Vector2 = action.get_global_rect().get_center()
	u.check(_safe().has_point(point), "safe centre " + action.name)
	_tap(2, point, true)
	_tap(2, point, false)
	await _settle()


func _check_pause() -> void:
	var panel: PanelContainer = _page._pause.panel
	var entry: Button = _page._pause.root.get_node("QuestLog/OpenLog")
	u.check(paused and _page._station, "ordinary station pause")
	u.check(_safe().encloses(panel.get_global_rect()), "pause inside cutouts")
	u.check(not entry.get_global_rect().intersects(panel.get_global_rect()), "log above pause")
	u.check(panel.get_theme_stylebox(&"panel") is StyleBoxTexture, "case texture")
	for key: StringName in [&"resume", &"restart", &"settings", &"menu"]:
		var action: Button = _page._buttons[key]
		u.check(action.get_theme_stylebox(&"normal") is StyleBoxTexture, "plate " + key)
		u.check(panel.get_global_rect().encloses(action.get_global_rect()), "in case " + key)
		u.check(action.get_minimum_size().x <= action.size.x, "caption fits " + key)


func _target_height(action: Control) -> void:
	var scale_y: float = root.size.y / root.get_visible_rect().size.y
	var height: float = action.get_global_rect().size.y * scale_y
	u.check(height >= 43.99, "touch height %s %.1f" % [action.name, height])


func _rotate_pause() -> void:
	var original: Vector2i = root.size
	root.size = Vector2i(390, 844)
	await _settle()
	_check_pause()
	for key: StringName in [&"resume", &"restart", &"settings", &"menu"]:
		_target_height(_page._buttons[key])
	await u.screenshot("station_pause_rotated")
	root.size = original
	await _settle()
	_check_pause()


func _reveal(key: StringName) -> void:
	var control: Control = _page._controls[key]
	_roll.ensure_control_visible(control)
	await _settle()
	u.check(_roll.get_global_rect().grow(1).encloses(control.get_global_rect()), "scroll to " + key)


func _settings() -> void:
	var panel: PanelContainer = _page._settings_page.panel
	var meter: HSlider = _page._controls[&"Master"]
	_audio_before = game.settings.volume[&"Master"]
	u.check(panel.get_theme_stylebox(&"panel") is StyleBoxTexture, "settings case")
	u.check(_safe().encloses(panel.get_global_rect()), "settings inside cutouts")
	u.check(meter.get_theme_icon(&"grabber") is AtlasTexture, "brass fastener")
	await _touch(_page._tabs[&"audio"])
	await _reveal(&"Master")
	await _touch(meter)
	u.check(absf(game.settings.volume[&"Master"] - 0.5) < 0.03, "touch reaches volume")
	u.check(_page._values[&"Master"].text == "50%", "percentage follows touch")
	await u.screenshot("station_audio")
	_strokes(meter)
	meter.value = _audio_before
	await _touch(_page._tabs[&"controls"])
	await _reveal(&"touch_sensitivity")
	var look: HSlider = _page._controls[&"touch_sensitivity"]
	var initial: float = look.value
	look.value = 1.65
	u.check(_page._values[&"touch_sensitivity"].text == "1.65×", "sensitivity readout")
	look.value = initial
	# A long sensor note exercises scrolling even when all default rows fit.
	var note: Label = _page._captions[&"native"]
	var previous_note: Vector2 = note.custom_minimum_size
	note.custom_minimum_size.y = _roll.size.y * 0.5
	await _settle()
	var start: Vector2 = look.get_global_rect().get_center()
	var up: Vector2 = start + Vector2.UP * 85.0
	var bar: VScrollBar = _roll.get_v_scroll_bar()
	var available: float = bar.max_value - bar.page
	_tap(3, start, true)
	_drag(3, up, up - start)
	_tap(3, up, false)
	# ScrollContainer uses local units. Compare visual displacement and finger movement
	# in the same viewport coordinates across all display scales.
	var scale_y := _roll.get_global_transform().get_scale().y
	var moved := _roll.scroll_vertical * scale_y
	u.check(available > 0.0 and moved >= minf(80.0, (available - 1) * scale_y), "vertical stroke scrolls from the track")
	u.check(is_equal_approx(look.value, initial), "vertical stroke leaves sensitivity alone")
	note.custom_minimum_size = previous_note
	_roll.scroll_vertical = 0
	await _settle()
	await _reveal(&"touch_layout")
	await u.screenshot("station_touch")
	await _touch(_page._controls[&"touch_layout"])
	var editor: Control = pad._layout_editor
	u.check(is_instance_valid(editor) and editor.is_visible_in_tree(), "layout editor opens")
	if is_instance_valid(editor) and editor.is_visible_in_tree():
		await _touch(editor.get_node("Header/Cancel"))
	u.check(_page.settings_open(), "layout editor returns to settings")
	for key: StringName in [&"impact_detail", &"vibration", &"easy_fire"]:
		await _touch(_page._tabs[&"display" if key == &"impact_detail" else &"game"])
		await _reveal(key)
		var action: CheckButton = _page._controls[key]
		var value: bool = game.settings.get(key)
		var caption: String = action.text
		await _touch(action)
		u.check(game.settings.get(key) != value and action.text != caption, "tap toggles " + key)
		var translated: String = action.text
		var position: int = _roll.scroll_vertical
		GameText.language_changed.emit()
		await _settle()
		u.check(action.text == translated and action.button_pressed != value, "refresh " + key)
		u.check(_roll.scroll_vertical == position, "scroll kept on refresh " + key)
		if key == &"impact_detail":
			await u.screenshot("station_feedback")
		await _touch(action)
		u.check(game.settings.get(key) == value, "tap restores " + key)
	await _touch(_page._tabs[&"display"])
	var lens: HSlider = _page._controls[&"fov"]
	var angle: float = lens.value
	lens.value = 70.0
	u.check(_page._fov_label.text.contains("102"), "horizontal conversion")
	await u.screenshot("station_graphics")
	lens.value = angle
	var previous: Vector2i = root.size
	root.size = Vector2i(390, 844)
	await _settle()
	u.check(_safe().encloses(panel.get_global_rect()), "rotated settings case")
	u.check(_safe().encloses(_page._buttons[&"back"].get_global_rect()), "rotate with back")
	for pair: Array in [[&"display", &"fov"], [&"display", &"quality"], [&"game", &"easy_fire"], [&"controls", &"touch_layout"]]:
		await _touch(_page._tabs[pair[0]])
		_target_height(_page._controls[pair[1]])
	_target_height(_page._buttons[&"back"])
	await u.screenshot("station_rotated")
	root.size = previous
	await _settle()
	u.check(_safe().encloses(panel.get_global_rect()), "settings restored")


func _strokes(meter: HSlider) -> void:
	var start: Vector2 = meter.get_global_rect().get_center()
	var end: Vector2 = start + Vector2.RIGHT * 96.0
	var idle: Texture2D = meter.get_theme_icon(&"grabber")
	_tap(3, start, true)
	_drag(3, end, end - start)
	u.check(meter.get_theme_icon(&"grabber") != idle, "contact lights the thumb")
	u.check(meter.value > 0.65, "horizontal stroke sets the value")
	_tap(3, end, false, true)
	u.check(is_equal_approx(meter.value, 0.5), "cancel restores initial volume")
	u.check(meter.get_theme_icon(&"grabber") == idle, "cancel retires the highlight")
	_tap(3, start, true)
	_drag(3, end, end - start)
	_page.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_tap(3, end, false)
	u.check(is_equal_approx(meter.value, 0.5), "interruption retires the contact")


func _rescue() -> void:
	game.pause()
	_page.close()
	var stats: Dictionary = mission.stats.duplicate(true)
	stats.merge({ "seed": 4321, "damage_taken": 218.9, "time": 75.5, "finishers": 9 }, true)
	for checkpoint: bool in [false, true]:
		var data := {
			"kind": &"dead",
			"stats": stats,
			"killer": &"xeno",
			"has_checkpoint": checkpoint,
		}
		menus.show_v2_result(data)
		await _settle()
		var retry: Button = menus.v2_end_button(&"retry")
		var restore: Button = menus.v2_end_button(&"checkpoint")
		var back: Button = menus.v2_end_button(&"menu")
		u.check(restore.is_visible_in_tree() == checkpoint, "only offer real checkpoints")
		u.check((restore if checkpoint else retry).has_focus(), "right primary")
		u.check(not menus.v2_end_text().contains("4321"), "run seed is internal")
		u.check(menus.v2_end_text().contains("219"), "damage rounded")
		back.grab_focus()
		GameText.language_changed.emit()
		await _settle()
		u.check(back.has_focus() and menus.v2_end_data() == data, "retranslate without focus loss")
		for action: Button in [restore, retry, back]:
			if action.is_visible_in_tree():
				u.check(_safe().encloses(action.get_global_rect()), "action clear of cutouts")
				u.check(action.get_theme_stylebox(&"normal") is StyleBoxTexture, "rescue plate")
		await u.screenshot("station_checkpoint" if checkpoint else "station_restart")
	var sources: Array[StringName] = [&"xeno_bloater", &"xeno_spitter", &"xeno_brute", &"d54_steam"]
	var cues: Array[String] = ["station.retry.bloater", "station.retry.spitter", "station.retry.brute", "station.steam"]
	for i: int in sources.size():
		var sample: Dictionary = stats.duplicate()
		if sources[i] == &"d54_steam":
			sample["mission_id"] = &"field_foundry"
		menus.show_v2_result(
				{
					"kind": &"dead",
					"killer": sources[i],
					"stats": sample,
					"has_checkpoint": true,
				}
		)
		await _settle()
		var note: String = menus.v2_end_text()
		u.check(not note.contains(String(sources[i])), "no raw cause " + String(sources[i]))
		u.check(note.contains(_messages[cues[i]].translations[GameText.language()]), "specific field cue " + cues[i])
		u.check(not note.contains("press Q"), "no legacy guard prompt")
		if sources[i] == &"d54_steam":
			await u.screenshot("station_steam")
	var original: Vector2i = root.size
	root.size = Vector2i(390, 844)
	await _settle()
	u.check(_safe().encloses(menus.v2_end_panel().get_global_rect()), "rotated rescue")
	await u.screenshot("station_rescue_portrait")
	root.size = original
	menus.hide_all()
	game.resume()
	await _settle()


func _classic() -> void:
	await _enter(false)
	await _settle()
	game.pause()
	await _settle()
	u.check(paused and not _page._station, "classic mode")
	u.check(
			not (_page._pause.panel.get_theme_stylebox(&"panel") is StyleBoxTexture),
			"classic case"
	)
	u.check(
			not (_page._buttons[&"resume"].get_theme_stylebox(&"normal") is StyleBoxTexture),
			"classic action"
	)
	await _touch(_page._buttons[&"settings"])
	u.check(_page._settings_page.panel.get_theme_stylebox(&"panel") is StyleBoxTexture, "shared case above classic pause")
	u.check(_safe().encloses(_page._settings_page.panel.get_global_rect()), "classic settings within safe area")
	await _touch(_page._tabs[&"audio"])
	u.check(_page._values[&"Master"].is_visible_in_tree(), "shared meters above classic pause")
	u.check(_page._controls[&"Master"].custom_minimum_size == Vector2(190, 88), "shared slider")
	u.check(_page._controls[&"Master"].get_theme_icon(&"grabber") is AtlasTexture, "shared brass fastener")
	await _touch(_page._buttons[&"back"])
	await _touch(_page._buttons[&"resume"])
	u.check(not paused and not _page.is_open(), "classic resume")
