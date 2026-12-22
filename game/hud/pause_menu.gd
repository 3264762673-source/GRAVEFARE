extends Control
## Pause menu (design.md 暂停): continue, restart, settings, main menu. Settings page: volume per
## bus, mouse and touch sensitivity, camera feedback strength 0-1, graphics tier, easy auto-fire.
## Uses UiKit modals so keyboard focus works and Esc closes the top layer. Never touches gameplay
## state; the game root pauses the tree and blocks input while it is open.

signal resume_requested()
signal restart_requested()
signal menu_requested()

enum MeterStroke { NONE, ADJUST, SCROLL }

const PressSkin = preload("res://game/greyline/dials/press_skin.gd")
const StationPanel = preload("res://game/greyline/dials/StationPanel.tres")
const UiKit = preload("res://ui/ui_kit.gd")

var settings: GameSettings
var _pause: Dictionary = {}
var _settings_page: Dictionary = {}
var _controls: Dictionary = {}
var _captions: Dictionary[StringName, Label] = {}
var _buttons: Dictionary[StringName, Button] = {}
var _fov_label: Label
var _scroll: ScrollContainer
var _rows: VBoxContainer
var _station: bool = false
var _meters: Theme
var _values: Dictionary[StringName, Label] = {}
var _meter: HSlider
var _finger: int = -1
var _origin: Vector2
var _value_at_press: float
var _scroll_at_press: int
var _stroke: MeterStroke = MeterStroke.NONE


func _ready() -> void:
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_pause()
	_build_settings()
	set_process_input(false)
	_pause.root.visibility_changed.connect(_layout_station, CONNECT_DEFERRED)
	_settings_page.root.visibility_changed.connect(_settings_toggled)
	resized.connect(_clear_contact)
	resized.connect(_layout_station, CONNECT_DEFERRED)
	GameText.language_changed.connect(_refresh_text)
	_refresh_text()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_clear_contact()


func _settings_toggled() -> void:
	_clear_contact()
	set_process_input(_station and settings_open())
	_layout_station.call_deferred()


## Some embedded clients deliver screen events without synthesizing a mouse.
## A sideways stroke adjusts one meter. Moving vertically over that same
## brass track scrolls the settings list without changing the value.
func _input(event: InputEvent) -> void:
	if not _settings_page.root.is_top():
		_clear_contact()
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if not _scroll.get_global_rect().has_point(event.position):
				return
			for control: Control in _controls.values():
				if control is HSlider and control.get_global_rect().has_point(event.position):
					if _meter == null:
						_meter = control
						_meter.add_theme_icon_override(&"grabber", _meter.get_theme_icon(&"grabber_highlight"))
						_finger = event.index
						_origin = event.position
						_value_at_press = _meter.value
						_scroll_at_press = _scroll.scroll_vertical
					get_viewport().set_input_as_handled()
					return
		elif _meter != null and _finger == event.index:
			if not event.canceled and _stroke != MeterStroke.SCROLL:
				_set_meter(event.position.x)
				_stroke = MeterStroke.NONE
			_clear_contact()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _meter != null and _finger == event.index:
		var shift: Vector2 = event.position - _origin
		if _stroke == MeterStroke.NONE and shift.length() >= 12.0:
			_stroke = MeterStroke.ADJUST if absf(shift.x) > absf(shift.y) else MeterStroke.SCROLL
		if _stroke == MeterStroke.ADJUST:
			_set_meter(event.position.x)
		elif _stroke == MeterStroke.SCROLL:
			var travel: float = shift.y / _settings_page.panel.scale.y
			_scroll.scroll_vertical = _scroll_at_press - roundi(travel)
		get_viewport().set_input_as_handled()


func _set_meter(screen_x: float) -> void:
	var area: Rect2 = _meter.get_global_rect()
	var thumb: float = _meter.get_theme_icon(&"grabber").get_width() * area.size.x / _meter.size.x
	var x: float = clampf((screen_x - area.position.x - thumb * 0.5) / maxf(area.size.x - thumb, 1.0), 0.0, 1.0)
	_meter.ratio = 1.0 - x if _meter.is_layout_rtl() else x


func _clear_contact() -> void:
	if is_instance_valid(_meter):
		_meter.remove_theme_icon_override(&"grabber")
		if _stroke == MeterStroke.ADJUST:
			_meter.value = _value_at_press
	_finger = -1
	_meter = null
	_stroke = MeterStroke.NONE


func bind(new_settings: GameSettings) -> void:
	settings = new_settings
	var pad: Node = get_node_or_null("../../HudLayer/TouchControls")
	if pad != null and pad.has_method(&"bind_layout"):
		pad.bind_layout(settings, _settings_page.root)
		_controls[&"touch_layout"].show()
	_sync_controls()


func is_open() -> bool:
	return (_pause.root as Control).visible or (_settings_page.root as Control).visible


func settings_open() -> bool:
	return (_settings_page.root as Control).visible


## Reuse this modal's input, focus, settings and resume paths for the Grey Line log.
func bind_quest(hud: Control, tab: Button) -> void:
	var logbook: Control = preload("res://game/seven/quest/QuestLog.tscn").instantiate()
	_pause.root.add_child(logbook)
	logbook.bind(hud, tab, _pause.panel, _settings_page.root)
	var sheet: Control = logbook.get_node("Sheet")
	sheet.visibility_changed.connect(_journal_opened.bind(sheet))


func _journal_opened(sheet: Control) -> void:
	if _station and sheet.is_visible_in_tree():
		_size_pause(1.0)


func open() -> void:
	_station_mode()
	(_settings_page.root as Control).hide()
	(_pause.root as Control).show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	(_settings_page.root as Control).hide()
	(_pause.root as Control).hide()


func open_settings() -> void:
	_station_mode()
	_sync_controls()
	(_settings_page.root as Control).show()
	_layout_station()
	_layout_station.call_deferred()


func _build_pause() -> void:
	_pause = UiKit.modal(self, Color(0.0, 0.02, 0.04, 0.7), 520.0)
	var body: VBoxContainer = _pause.body
	_captions[&"pause"] = UiKit.label(body, "", "Display", HORIZONTAL_ALIGNMENT_CENTER)
	_buttons[&"resume"] = UiKit.button(body, "", "PrimaryButton", func() -> void: resume_requested.emit())
	_buttons[&"restart"] = UiKit.button(body, "", "", func() -> void: restart_requested.emit())
	_buttons[&"settings"] = UiKit.button(body, "", "", open_settings)
	_buttons[&"menu"] = UiKit.button(body, "", "", func() -> void: menu_requested.emit())
	(_pause.root as Control).set(&"default_focus", _buttons[&"resume"])
	(_pause.root as Control).connect(&"cancelled", func() -> void: resume_requested.emit())


func _build_settings() -> void:
	_settings_page = UiKit.modal(self, Color(0.0, 0.02, 0.04, 0.55), 640.0)
	var body: VBoxContainer = _settings_page.body
	_captions[&"settings"] = UiKit.label(body, "", "Title", HORIZONTAL_ALIGNMENT_CENTER)
	_scroll = UiKit.scroll(body, 430.0)
	var list := UiKit.vbox(_scroll, 10)
	_rows = list
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_captions[&"language"] = UiKit.label(list, "", "")
	var picker := OptionButton.new()
	picker.fit_to_longest_item = false
	picker.focus_mode = Control.FOCUS_ALL
	for code: String in GameText.OPTIONS:
		picker.add_item(GameText.OPTIONS[code])
		picker.set_item_metadata(picker.item_count - 1, code)
	picker.item_selected.connect(func(index: int) -> void: GameText.select(picker.get_item_metadata(index)))
	list.add_child(picker)
	_controls[&"language"] = picker
	for bus in GameSettings.BUSES:
		_controls[bus] = _slider(list, bus, 0.0, 1.0, 0.05, func(v: float) -> void: settings.set_volume(bus, v))
	_controls[&"mouse_sensitivity"] = _slider(list, &"mouse_sensitivity", 0.1, 3.0, 0.05, func(v: float) -> void: settings.set_value(&"mouse_sensitivity", v))
	_controls[&"touch_sensitivity"] = _slider(list, &"touch_sensitivity", 0.1, 3.0, 0.05, func(v: float) -> void: settings.set_value(&"touch_sensitivity", v))
	_controls[&"touch_layout"] = UiKit.button(list, "", "", _open_layout)
	_controls[&"touch_layout"].hide()
	_controls[&"camera_strength"] = _slider(list, &"camera_strength", 0.0, 1.0, 0.05, func(v: float) -> void: settings.set_value(&"camera_strength", v))
	_controls[&"flash_strength"] = _slider(list, &"flash_strength", 0.0, 1.0, 0.05, func(v: float) -> void: settings.set_value(&"flash_strength", v))
	var haptic := CheckButton.new()
	haptic.focus_mode = Control.FOCUS_ALL
	haptic.toggled.connect(func(on: bool) -> void: settings.set_value(&"vibration", on))
	list.add_child(haptic)
	_controls[&"vibration"] = haptic
	var detail := CheckButton.new()
	detail.focus_mode = Control.FOCUS_ALL
	detail.toggled.connect(func(on: bool) -> void: settings.set_value(&"impact_detail", on))
	list.add_child(detail)
	_controls[&"impact_detail"] = detail
	# D54-FEEL: vertical FOV 55-80 with the matching 16:9 horizontal value next to it.
	_controls[&"fov"] = _slider(list, &"fov", GameSettings.FOV_MIN, GameSettings.FOV_MAX, 1.0, func(v: float) -> void:
		settings.set_value(&"fov", v)
		_refresh_fov_label(v))
	_fov_label = UiKit.label((_controls[&"fov"] as HSlider).get_parent(), "", "")
	_fov_label.custom_minimum_size.x = 150
	var quality_row := UiKit.hbox(list, 12)
	_captions[&"quality"] = UiKit.label(quality_row, "", "")
	var quality := OptionButton.new()
	quality.focus_mode = Control.FOCUS_ALL
	quality.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for tier: StringName in GameSettings.QUALITY_LEVELS:
		quality.add_item(String(tier))
	quality.item_selected.connect(func(index: int) -> void: settings.set_value(&"quality", GameSettings.QUALITY_LEVELS[index]))
	quality_row.add_child(quality)
	_controls[&"quality"] = quality
	var easy := CheckButton.new()
	easy.focus_mode = Control.FOCUS_ALL
	easy.toggled.connect(func(on: bool) -> void: settings.set_value(&"easy_fire", on))
	list.add_child(easy)
	_controls[&"easy_fire"] = easy
	for key: StringName in [&"vibration", &"impact_detail", &"easy_fire"]:
		_controls[key].toggled.connect(_switch_text.bind(key))
	_buttons[&"back"] = UiKit.button(body, "", "PrimaryButton", func() -> void: (_settings_page.root as Control).hide())
	(_settings_page.root as Control).set(&"default_focus", _buttons[&"back"])
	(_settings_page.root as Control).connect(&"cancelled", func() -> void: (_settings_page.root as Control).hide())


## Keep the original controls and settings bindings when switching missions.
## The chapter selector opens this panel before a mission has been loaded.
func _station_mode() -> void:
	var game: Node = get_node_or_null("../..")
	var field: bool = game != null and game.has_method(&"is_field_level") and (
			game.is_field_level() or game.menus.v2_menu_visible()
	)
	if _station == field:
		return
	_station = field
	for modal: Dictionary in [_pause, _settings_page]:
		var panel: PanelContainer = modal.panel
		if field:
			panel.add_theme_stylebox_override(&"panel", StationPanel)
			panel.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			panel.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
		else:
			panel.remove_theme_stylebox_override(&"panel")
			panel.texture_filter = TEXTURE_FILTER_PARENT_NODE
			panel.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_PARENT_NODE
			panel.scale = Vector2.ONE
			panel.pivot_offset = Vector2.ZERO
			UiKit.pin(panel, PRESET_CENTER)
	for key: StringName in [&"pause", &"settings"]:
		var title: Label = _captions[key]
		if field:
			title.add_theme_font_override(&"font", UiKit.font("bold"))
			title.add_theme_color_override(&"font_color", PressSkin.BRASS)
			title.add_theme_font_size_override(&"font_size", 36)
		else:
			title.remove_theme_font_override(&"font")
			title.remove_theme_color_override(&"font_color")
			title.remove_theme_font_size_override(&"font_size")
	_pause.body.add_theme_constant_override(&"separation", 7 if field else 14)
	_settings_page.body.add_theme_constant_override(&"separation", 10 if field else 14)
	for key: StringName in _buttons:
		var action: Button = _buttons[key]
		_face(action, key in [&"back", &"resume"])
	_buttons[&"back"].size_flags_horizontal = SIZE_SHRINK_CENTER if field else SIZE_FILL
	_buttons[&"back"].custom_minimum_size.x = 456.0 if field else float(UiKit.token("touch_min"))
	_settings_page.panel.theme = _meter_theme() if field else UiKit.surface_theme()
	for key: StringName in _controls:
		var control: Control = _controls[key]
		if control is HSlider:
			control.custom_minimum_size = Vector2(190, 88) if field else Vector2(280, 40)
			_captions[key].custom_minimum_size.x = 332.0 if field and key != &"fov" else 200.0
		elif control is Button:
			_face(control, false)
	for label: Label in _values.values():
		label.visible = field
	if field:
		_fov_label.add_theme_color_override(&"font_color", PressSkin.BRASS)
		_fov_label.add_theme_font_size_override(&"font_size", 23)
	else:
		_fov_label.remove_theme_color_override(&"font_color")
		_fov_label.remove_theme_font_size_override(&"font_size")
		_pause.panel.custom_minimum_size.x = 520.0
		_settings_page.panel.custom_minimum_size.x = 640.0
		_scroll.custom_minimum_size.y = 430.0
		_rows.add_theme_constant_override(&"separation", 10)
	_refresh_text()


func _face(button: Button, primary: bool) -> void:
	if button is CheckButton or button is OptionButton:
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER if _station else HORIZONTAL_ALIGNMENT_LEFT
	if _station:
		var short: bool = button in _buttons.values()
		PressSkin.fit(button, primary, short, 4.0)
		button.custom_minimum_size.y = 88.0 if button is CheckButton or button is OptionButton else 96.0
		button.add_theme_font_size_override(&"font_size", 25)
	else:
		PressSkin.reset(button)
		button.custom_minimum_size.y = 0.0 if button is CheckButton or button is OptionButton else float(UiKit.token("touch_min"))
		button.remove_theme_font_size_override(&"font_size")


## The transparent thumb and its lit cap have their own 48-pixel crops.
## Both tracks come from the painted edges of the full station plate.
func _meter_theme() -> Theme:
	if _meters != null:
		return _meters
	_meters = UiKit.surface_theme().duplicate()
	_meters.set_icon(&"grabber", &"HSlider", preload("res://game/greyline/dials/Stud.tres"))
	_meters.set_icon(&"grabber_highlight", &"HSlider", preload("res://game/greyline/dials/StudWarm.tres"))
	_meters.set_constant(&"center_grabber", &"HSlider", 0)
	var rail: StyleBoxTexture = PressSkin.face(4)
	rail.region_rect = Rect2(190, 797, 1070, 152)
	rail.content_margin_top = 9
	rail.content_margin_bottom = 9
	_meters.set_stylebox(&"slider", &"HSlider", rail)
	var lamp: StyleBoxTexture = PressSkin.face(2)
	lamp.region_rect = Rect2(176, 413, 1258, 18)
	_meters.set_stylebox(&"grabber_area", &"HSlider", lamp)
	_meters.set_stylebox(&"grabber_area_highlight", &"HSlider", lamp)
	# The plate has its own pair of live lamps. Leave the native switch slot clear.
	var blank: AtlasTexture = _detail(Rect2(0, 0, 1, 1))
	_meters.set_icon(&"checked", &"CheckButton", blank)
	_meters.set_icon(&"unchecked", &"CheckButton", blank)
	_meters.set_constant(&"arrow_margin", &"OptionButton", 64)
	_meters.set_font(&"font", &"PopupMenu", UiKit.font("bold"))
	_meters.set_font_size(&"font_size", &"PopupMenu", 26)
	_meters.set_constant(&"v_separation", &"PopupMenu", 24)
	return _meters


func _detail(region: Rect2) -> AtlasTexture:
	var icon := AtlasTexture.new()
	icon.atlas = PressSkin.PLATES
	icon.region = region
	icon.filter_clip = true
	return icon


func _layout_station() -> void:
	if not _station:
		return
	var pad: Control = get_node_or_null("../../HudLayer/TouchControls")
	var safe: Vector4 = pad.safe_insets() if pad != null else Vector4.ZERO
	var room: Vector2 = size - Vector2(safe.x + safe.z, safe.y + safe.w)
	var portrait: bool = room.y > room.x
	if not settings_open():
		if _pause.root.visible:
			_fit_pause(room, portrait)
		return
	var panel: PanelContainer = _settings_page.panel
	var zoom: float = clampf((room.x - 32.0) / 970.0, 0.85, 1.3) if portrait else 1.0
	_fit_controls(portrait)
	panel.custom_minimum_size.x = minf(room.x / zoom - 30.0, 970.0)
	var reserve: float = 308.0 if portrait else 256.0
	_scroll.custom_minimum_size.y = clampf(room.y / zoom - reserve, 220.0, 1740.0 if portrait else 940.0)
	panel.pivot_offset = panel.get_combined_minimum_size() * 0.5
	panel.scale = Vector2.ONE * zoom
	UiKit.pin(panel, PRESET_CENTER, Vector2(safe.x - safe.z, safe.y - safe.w) * 0.5)


## The mission log owns this same panel while the two pages are open.
func _fit_pause(room: Vector2, portrait: bool) -> void:
	var sheet: Control = _pause.root.get_node_or_null("QuestLog/Sheet")
	if sheet != null and sheet.visible:
		return
	var panel: PanelContainer = _pause.panel
	var zoom: float = clampf(minf((room.x - 32.0) / 520.0, room.y / 930.0), 1.0, 2.0) if portrait else 1.0
	panel.custom_minimum_size.x = roundf(520.0 * zoom)
	_size_pause(zoom)
	UiKit.pin(panel, PRESET_CENTER)


## Rasterize the type at its final size. Doubling a tiny canvas on a narrow
## phone otherwise turns the counters in the Chinese glyphs into a blur.
func _size_pause(zoom: float) -> void:
	_captions[&"pause"].add_theme_font_size_override(&"font_size", roundi(36.0 * zoom))
	_pause.body.add_theme_constant_override(&"separation", roundi(7.0 * zoom))
	for key: StringName in [&"resume", &"restart", &"settings", &"menu"]:
		_buttons[key].custom_minimum_size.y = roundf(96.0 * zoom)
		_buttons[key].add_theme_font_size_override(&"font_size", roundi(25.0 * zoom))


## A rotated phone has much more space between the caption and the Back action.
## Keep each rail's touch area as tall as the other controls on that screen.
func _fit_controls(portrait: bool) -> void:
	var size_px: int = 32 if portrait else 25
	_rows.add_theme_constant_override(&"separation", 10 if portrait else 2)
	_meters.set_font_size(&"font_size", &"Label", 31 if portrait else int(UiKit.token("size_body")))
	_buttons[&"back"].custom_minimum_size.y = 136.0 if portrait else 96.0
	_buttons[&"back"].add_theme_font_size_override(&"font_size", size_px)
	for control: Control in _controls.values():
		control.custom_minimum_size.y = 136.0 if portrait else 88.0
		if control is Button:
			control.add_theme_font_size_override(&"font_size", size_px)
	for label: Label in _values.values():
		label.add_theme_font_size_override(&"font_size", size_px)
	_fov_label.add_theme_font_size_override(&"font_size", 27 if portrait else 23)


func _readout(value: float, key: StringName) -> void:
	if key in [&"mouse_sensitivity", &"touch_sensitivity"]:
		_values[key].text = "%.2f×" % value
	else:
		_values[key].text = "%d%%" % roundi(value * 100.0)


func _switch_text(enabled: bool, key: StringName) -> void:
	if not _station:
		return
	var state: String = GameText.text("station.on", "On", {}) if enabled else GameText.text("station.off", "Off", {})
	var label: String = GameText.text("station.auto", "Easy fire", {})
	if key == &"impact_detail":
		label = GameText.text("field.grip.detail", "Extra impact and scan effects", {})
	elif key == &"vibration":
		label = GameText.text("field.grip.vibration", "Phone vibration", {})
	_controls[key].text = "%s   ·   %s" % [label, state]


func _refresh_meters() -> void:
	for key: StringName in _values:
		_readout(_controls[key].value, key)
	for key: StringName in [&"vibration", &"impact_detail", &"easy_fire"]:
		_switch_text(_controls[key].button_pressed, key)


func _open_layout() -> void:
	_clear_contact()
	var pad: Node = get_node_or_null("../../HudLayer/TouchControls")
	if pad != null and pad.has_method(&"open_layout"):
		pad.open_layout()


## Refresh the open controls in place. Keep slider values, keyboard focus and the journal intact.
func _refresh_text() -> void:
	_captions[&"language"].text = GameText.text("settings.language", "Language")
	var picker: OptionButton = _controls[&"language"]
	picker.set_item_text(0, GameText.text("settings.follow", GameText.OPTIONS[""]))
	picker.select(GameText.OPTIONS.keys().find(GameText.preference))
	_captions[&"pause"].text = GameText.text("pause.title", "Paused", {})
	_buttons[&"resume"].text = GameText.text("pause.resume", "Resume", {})
	_buttons[&"restart"].text = GameText.text("pause.restart", "Restart map", {})
	_buttons[&"settings"].text = GameText.text("pause.settings", "Settings", {})
	_buttons[&"menu"].text = GameText.text("pause.menu", "Main menu", {})
	_captions[&"settings"].text = GameText.text("settings.title", "Settings", {})
	_captions[&"Master"].text = GameText.text("settings.bus.master", "Master volume", {})
	_captions[&"Music"].text = GameText.text("settings.bus.music", "Music", {})
	_captions[&"SFX"].text = GameText.text("settings.bus.sfx", "Sound effects", {})
	_captions[&"Ambience"].text = GameText.text("settings.bus.ambience", "Ambience", {})
	_captions[&"Voice"].text = GameText.text("settings.bus.voice", "Voice", {})
	_captions[&"mouse_sensitivity"].text = GameText.text("settings.mouse", "Mouse sensitivity", {})
	_captions[&"touch_sensitivity"].text = GameText.text("settings.touch", "Touch sensitivity", {})
	_controls[&"touch_layout"].text = GameText.text("field.grip.layout", "Touch layout", {})
	_captions[&"camera_strength"].text = GameText.text("settings.camera", "Camera feedback strength", {})
	_captions[&"flash_strength"].text = GameText.text("field.grip.flash", "Flash intensity", {})
	_controls[&"vibration"].text = GameText.text("field.grip.vibration", "Phone vibration", {})
	_controls[&"impact_detail"].text = GameText.text("field.grip.detail", "Extra impact and scan effects", {})
	_captions[&"fov"].text = GameText.text("settings.fov", "Field of view (vertical)", {})
	_refresh_fov_label((_controls[&"fov"] as HSlider).value)
	_captions[&"quality"].text = GameText.text("settings.quality", "Graphics quality", {})
	var quality: OptionButton = _controls[&"quality"] as OptionButton
	var tiers: Dictionary[StringName, String] = {
		&"auto": GameText.text("settings.quality.auto", "Auto", {}),
		&"high": GameText.text("settings.quality.high", "High", {}),
		&"medium": GameText.text("settings.quality.medium", "Medium", {}),
		&"low": GameText.text("settings.quality.low", "Low", {}),
	}
	for index: int in GameSettings.QUALITY_LEVELS.size():
		quality.set_item_text(index, tiers[GameSettings.QUALITY_LEVELS[index]])
	(_controls[&"easy_fire"] as CheckButton).text = GameText.text("settings.easy_fire", "Easy fire (auto-fire while the crosshair is on an enemy)", {})
	_buttons[&"back"].text = GameText.text("settings.back", "Back", {})
	if _station:
		_buttons[&"restart"].text = GameText.text("station.restart", "Restart chapter", {})
		_refresh_meters()
		_layout_station.call_deferred()


func _slider(parent: Node, key: StringName, lo: float, hi: float, step: float, on_change: Callable) -> HSlider:
	var row := UiKit.hbox(parent, 12)
	_captions[key] = UiKit.label(row, "", "")
	_captions[key].custom_minimum_size.x = 200
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.focus_mode = Control.FOCUS_ALL
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(280, 40)
	slider.value_changed.connect(on_change)
	row.add_child(slider)
	if key != &"fov":
		var meter: Label = UiKit.label(row, "", "Title", HORIZONTAL_ALIGNMENT_CENTER)
		meter.custom_minimum_size.x = 112.0
		meter.add_theme_color_override(&"font_color", PressSkin.BRASS)
		meter.add_theme_font_size_override(&"font_size", 25)
		meter.hide()
		_values[key] = meter
		slider.value_changed.connect(_readout.bind(key))
	return slider


## "63°（16:9 水平 95°）" beside the FOV slider; raw value kept so a language change re-renders.
func _refresh_fov_label(vertical: float) -> void:
	if _fov_label == null:
		return
	var horizontal := rad_to_deg(2.0 * atan(tan(deg_to_rad(vertical) * 0.5) * 16.0 / 9.0))
	_fov_label.text = GameText.text("settings.fov_value", "{v}° (16:9 horizontal {h}°)", {"v": roundi(vertical), "h": roundi(horizontal)})


func _sync_controls() -> void:
	if settings == null or _controls.is_empty():
		return
	for bus in GameSettings.BUSES:
		(_controls[bus] as HSlider).set_value_no_signal(float(settings.volume[bus]))
	(_controls[&"mouse_sensitivity"] as HSlider).set_value_no_signal(settings.mouse_sensitivity)
	(_controls[&"touch_sensitivity"] as HSlider).set_value_no_signal(settings.touch_sensitivity)
	(_controls[&"camera_strength"] as HSlider).set_value_no_signal(settings.camera_strength)
	(_controls[&"flash_strength"] as HSlider).set_value_no_signal(settings.flash_strength)
	(_controls[&"vibration"] as CheckButton).set_pressed_no_signal(settings.vibration)
	(_controls[&"impact_detail"] as CheckButton).set_pressed_no_signal(settings.impact_detail)
	(_controls[&"fov"] as HSlider).set_value_no_signal(settings.fov)
	_refresh_fov_label(settings.fov)
	(_controls[&"quality"] as OptionButton).select(GameSettings.QUALITY_LEVELS.find(settings.quality))
	(_controls[&"easy_fire"] as CheckButton).set_pressed_no_signal(settings.easy_fire)
	if _station:
		_refresh_meters()
