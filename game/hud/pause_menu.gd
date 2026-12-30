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

const PAGES: Array[StringName] = [&"display", &"game", &"controls", &"audio"]
const SWITCHES: Array[StringName] = [&"impact_detail", &"aim_toggle", &"easy_fire", &"vibration", &"gyro_invert_y"]

var settings: GameSettings
var _pause: Dictionary = {}
var _settings_page: Dictionary = {}
var _controls: Dictionary = {}
var _captions: Dictionary[StringName, Label] = {}
var _buttons: Dictionary[StringName, Button] = {}
var _fov_label: Label
var _scroll: ScrollContainer
var _rows: VBoxContainer
var _tabs: Dictionary[StringName, Button] = {}
var _pages: Dictionary[StringName, VBoxContainer] = {}
var _selected_tab: StringName = &"display"
var _rail: VBoxContainer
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
	var frame_source: Node = get_node_or_null("../../HudLayer/TouchControls")
	if frame_source != null and frame_source.has_signal(&"safe_frame_changed"):
		frame_source.connect(&"safe_frame_changed", _layout_station, CONNECT_DEFERRED)
	GameText.language_changed.connect(_refresh_text)
	_refresh_text()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_clear_contact()


func _settings_toggled() -> void:
	_clear_contact()
	set_process_input(settings_open())
	_layout_station.call_deferred()


## Some embedded clients deliver screen events without synthesizing a mouse.
## A sideways stroke adjusts one meter. Moving vertically over that same
## brass track scrolls the settings list without changing the value.
func _input(event: InputEvent) -> void:
	if not _settings_page.root.is_top():
		_clear_contact()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if code in [KEY_Q, KEY_E, KEY_PAGEUP, KEY_PAGEDOWN]:
			var step := -1 if code in [KEY_Q, KEY_PAGEUP] else 1
			select_tab(PAGES[posmod(PAGES.find(_selected_tab) + step, PAGES.size())])
			get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if not _scroll.get_global_rect().has_point(event.position):
				return
			for control: Control in _controls.values():
				if control is HSlider and control.is_visible_in_tree() and control.get_global_rect().has_point(event.position):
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
	# The mission journal owns chapter voice references, unlike the menu settings.
	var logbook: Control = load("res://game/seven/quest/QuestLog.tscn").instantiate()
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
	select_tab(&"display")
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
	_settings_page = UiKit.modal(self, Color(0.0, 0.02, 0.04, 0.62), 1080.0)
	var deck := UiKit.hbox(_settings_page.body, 30)
	_rail = UiKit.vbox(deck, 6)
	_rail.custom_minimum_size.x = 244.0
	_captions[&"settings"] = UiKit.label(_rail, "", "Title", HORIZONTAL_ALIGNMENT_CENTER)
	_scroll = UiKit.scroll(deck, 530.0)
	_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.scroll_deadzone = 14
	_rows = UiKit.vbox(_scroll)
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.size_flags_vertical = SIZE_EXPAND_FILL
	var group := ButtonGroup.new()
	for key: StringName in PAGES:
		var tab := UiKit.button(_rail, "", "", select_tab.bind(key))
		tab.toggle_mode = true
		tab.button_group = group
		tab.clip_text = true
		_tabs[key] = tab
		var page := UiKit.vbox(_rows, 8)
		page.size_flags_vertical = SIZE_EXPAND_FILL
		page.alignment = BoxContainer.ALIGNMENT_CENTER
		_pages[key] = page
	var footer := UiKit.vbox(_rail)
	footer.size_flags_vertical = SIZE_EXPAND_FILL
	_captions[&"tab_keys"] = UiKit.label(footer, "", "Caption", HORIZONTAL_ALIGNMENT_CENTER)
	_captions[&"tab_keys"].size_flags_vertical = SIZE_EXPAND_FILL
	_captions[&"tab_keys"].vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_captions[&"tab_keys"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_buttons[&"back"] = UiKit.button(_rail, "", "PrimaryButton", _settings_page.root.hide)
	_settings_page.root.default_focus = _tabs[&"display"]
	_settings_page.root.cancelled.connect(_settings_page.root.hide)

	var display: VBoxContainer = _pages[&"display"]
	_choice(display, &"quality", GameSettings.QUALITY_LEVELS)
	_controls[&"ui_scale"] = _slider(display, &"ui_scale", 1.0, 1.35, 0.05, func(v: float) -> void:
		settings.set_value(&"ui_scale", v))
	_controls[&"fov"] = _slider(display, &"fov", GameSettings.FOV_MIN, GameSettings.FOV_MAX, 1.0, func(v: float) -> void:
		settings.set_value(&"fov", v)
		_refresh_fov_label(v))
	_controls[&"flash_strength"] = _slider(display, &"flash_strength", 0.0, 1.0, 0.05, func(v: float) -> void: settings.set_value(&"flash_strength", v))
	_switch(display, &"impact_detail")

	var game: VBoxContainer = _pages[&"game"]
	if not GameText.OPTIONS.is_empty():
		var picker := _picker(game, &"language")
		for code: String in GameText.OPTIONS:
			picker.add_item(GameText.OPTIONS[code])
			picker.set_item_metadata(picker.item_count - 1, code)
		picker.item_selected.connect(func(index: int) -> void: GameText.select(picker.get_item_metadata(index)))
	_switch(game, &"aim_toggle")
	_switch(game, &"easy_fire")
	_controls[&"camera_strength"] = _slider(game, &"camera_strength", 0.0, 1.0, 0.05, func(v: float) -> void: settings.set_value(&"camera_strength", v))
	_switch(game, &"vibration")

	var controls: VBoxContainer = _pages[&"controls"]
	_controls[&"touch_layout"] = UiKit.button(controls, "", "", _open_layout)
	_controls[&"touch_layout"].hide()
	_sensitivity(controls, &"mouse_sensitivity")
	_sensitivity(controls, &"touch_sensitivity")
	_choice(controls, &"gyro_mode", GameSettings.GYRO_MODES)
	_captions[&"native"] = UiKit.label(controls, "", "Caption")
	_captions[&"native"].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sensitivity(controls, &"gyro_sensitivity")
	_switch(controls, &"gyro_invert_y")

	for bus: StringName in GameSettings.BUSES:
		_controls[bus] = _slider(_pages[&"audio"], bus, 0.0, 1.0, 0.05, func(v: float) -> void: settings.set_volume(bus, v))
	for control: Control in _controls.values():
		control.mouse_filter = MOUSE_FILTER_PASS
		if control is Button:
			control.size_flags_horizontal = SIZE_EXPAND_FILL
			control.alignment = HORIZONTAL_ALIGNMENT_CENTER
			PressSkin.fit(control, false, false, 4.0)
	_style_settings()
	select_tab(&"display")


func select_tab(key: StringName) -> void:
	if not _tabs.has(key):
		return
	_clear_contact()
	_selected_tab = key
	for name_key: StringName in PAGES:
		_pages[name_key].visible = name_key == key
	_tabs[key].button_pressed = true
	_scroll.scroll_vertical = 0
	if settings_open() and _settings_page.root.is_top():
		_tabs[key].grab_focus()


func _row(parent: Node, key: StringName) -> HBoxContainer:
	var row := UiKit.hbox(parent, 16)
	var strip := UiKit.vbox(row, 0)
	strip.custom_minimum_size.x = 298.0
	strip.alignment = BoxContainer.ALIGNMENT_CENTER
	_captions[key] = UiKit.label(strip, "", "")
	_captions[key].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if key == &"fov":
		_fov_label = UiKit.label(strip, "", "Caption")
		_fov_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return row


func _picker(parent: Node, key: StringName) -> OptionButton:
	var picker := OptionButton.new() # ui-kit: allow native selectable popup with keyboard support
	picker.fit_to_longest_item = false
	picker.focus_mode = Control.FOCUS_ALL
	_row(parent, key).add_child(picker)
	_controls[key] = picker
	return picker


func _choice(parent: Node, key: StringName, choices: Array[StringName]) -> void:
	var picker := _picker(parent, key)
	for choice: StringName in choices:
		picker.add_item(String(choice))
	picker.item_selected.connect(func(index: int) -> void: settings.set_value(key, choices[index]))


func _switch(parent: Node, key: StringName) -> void:
	var button := CheckButton.new() # ui-kit: allow native toggle semantics for assistive devices
	button.focus_mode = Control.FOCUS_ALL
	button.toggled.connect(func(on: bool) -> void: settings.set_value(key, on))
	button.toggled.connect(_switch_text.bind(key))
	_row(parent, key).add_child(button)
	_controls[key] = button


func _sensitivity(parent: Node, key: StringName) -> void:
	_controls[key] = _slider(parent, key, 0.1, 3.0, 0.05, func(v: float) -> void: settings.set_value(key, v))


## The shared settings page keeps its own skin even above a classic pause.
func _style_settings() -> void:
	_station_case(_settings_page.panel, _captions[&"settings"])
	_settings_page.panel.theme = _meter_theme()
	PressSkin.fit(_buttons[&"back"], false, true, 4.0)
	for tab: Button in _tabs.values():
		PressSkin.fit(tab, false, true, 4.0)
		for state: StringName in [&"pressed", &"hover_pressed"]:
			tab.add_theme_stylebox_override(state, PressSkin.face(2, true, 4.0))
	for control: Control in _controls.values():
		if control is OptionButton:
			_style_picker(control)
	_fov_label.add_theme_color_override(&"font_color", PressSkin.BRASS)


func _style_picker(picker: OptionButton) -> void:
	## OptionButton opens a separate PopupMenu window. Style both surfaces so the
	## selector remains legible on the station plate and on narrow mobile views.
	picker.size_flags_horizontal = SIZE_EXPAND_FILL
	picker.custom_minimum_size.x = 256.0
	PressSkin.fit(picker, false, true, 4.0)
	var popup: PopupMenu = picker.get_popup()
	popup.theme = _meters
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("101820")
	panel.border_color = PressSkin.BRASS
	panel.set_border_width_all(2)
	panel.set_corner_radius_all(6)
	panel.content_margin_left = 16.0
	panel.content_margin_right = 16.0
	panel.content_margin_top = 10.0
	panel.content_margin_bottom = 10.0
	popup.add_theme_stylebox_override(&"panel", panel)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color("3a2b1e")
	hover.border_color = Color("d89e4b")
	hover.set_border_width_all(1)
	hover.set_corner_radius_all(4)
	popup.add_theme_stylebox_override(&"hover", hover)
	popup.add_theme_color_override(&"font_color", PressSkin.INK)
	popup.add_theme_color_override(&"font_hover_color", Color.WHITE)
	popup.add_theme_color_override(&"font_pressed_color", PressSkin.BRASS)
	popup.add_theme_color_override(&"font_outline_color", Color("0e141a"))
	popup.add_theme_constant_override(&"outline_size", 4)
	popup.add_theme_constant_override(&"v_separation", 18)
	popup.add_theme_font_size_override(&"font_size", 27)


func _station_case(panel: PanelContainer, title: Label) -> void:
	panel.add_theme_stylebox_override(&"panel", StationPanel)
	panel.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	panel.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	title.add_theme_font_override(&"font", UiKit.font("bold"))
	title.add_theme_color_override(&"font_color", PressSkin.BRASS)
	title.add_theme_font_size_override(&"font_size", 36)


func _station_mode() -> void:
	var game: Node = get_node_or_null("../..")
	var field: bool = game != null and game.has_method(&"is_field_level") and (
			game.is_field_level() or game.menus.v2_menu_visible()
	)
	if _station == field:
		return
	_station = field
	var panel: PanelContainer = _pause.panel
	var title: Label = _captions[&"pause"]
	if field:
		_station_case(panel, title)
	else:
		panel.remove_theme_stylebox_override(&"panel")
		panel.scale = Vector2.ONE
		panel.pivot_offset = Vector2.ZERO
		panel.texture_filter = TEXTURE_FILTER_PARENT_NODE
		panel.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_PARENT_NODE
		panel.custom_minimum_size.x = 520.0
		UiKit.pin(panel, PRESET_CENTER)
		title.remove_theme_font_override(&"font")
		title.remove_theme_color_override(&"font_color")
		title.remove_theme_font_size_override(&"font_size")
	_pause.body.add_theme_constant_override(&"separation", 7 if field else 14)
	for key: StringName in [&"resume", &"restart", &"settings", &"menu"]:
		var action: Button = _buttons[key]
		if field:
			PressSkin.fit(action, key == &"resume", true, 4.0)
		else:
			PressSkin.reset(action)
			action.custom_minimum_size.y = float(UiKit.token("touch_min"))
			action.remove_theme_font_size_override(&"font_size")
	if field:
		_size_pause(1.0)
	_refresh_text()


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
	var ratio := rail.texture.get_size() / Vector2(1621, 970)
	rail.region_rect = Rect2(Vector2(190, 797) * ratio, Vector2(1070, 152) * ratio)
	rail.content_margin_top = 9
	rail.content_margin_bottom = 9
	_meters.set_stylebox(&"slider", &"HSlider", rail)
	var lamp: StyleBoxTexture = PressSkin.face(2)
	lamp.region_rect = Rect2(Vector2(176, 413) * ratio, Vector2(1258, 18) * ratio)
	# The strip is wider than every rail. Tile mode crops the first copy at
	# the native slider fill edge so the lit brass never scales with value.
	lamp.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	_meters.set_stylebox(&"grabber_area", &"HSlider", lamp)
	_meters.set_stylebox(&"grabber_area_highlight", &"HSlider", lamp)
	# Match the vertical lamp recesses on the station switches. The hit area
	# includes the gap on the left, keeping the brass clear of nearby plates.
	for state: StringName in [&"scroll", &"grabber", &"grabber_highlight", &"grabber_pressed"]:
		var slot := PressSkin.face(2)
		slot.region_rect = Rect2(Vector2(105, 820 if state == &"scroll" else 443) * ratio, Vector2(32, 108) * ratio)
		slot.content_margin_left = 12.0
		slot.content_margin_right = 12.0
		slot.expand_margin_left = -10.0
		_meters.set_stylebox(state, &"VScrollBar", slot)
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
	if not settings_open() and not (_station and _pause.root.visible):
		return
	var pad: Control = get_node_or_null("../../HudLayer/TouchControls")
	var safe: Vector4 = pad.safe_insets() if pad != null else Vector4.ZERO
	var room: Vector2 = size - Vector2(safe.x + safe.z, safe.y + safe.w)
	var portrait: bool = room.y > room.x
	if not settings_open():
		_fit_pause(room, portrait, safe)
		return
	var panel: PanelContainer = _settings_page.panel
	_captions[&"tab_keys"].visible = not (OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()
			or (pad != null and pad.force_visible))
	var preferred: float = settings.ui_scale if settings != null else 1.0
	var zoom := clampf(minf((room.x - 44.0) / 1080.0, (room.y - 32.0) / (925.0 if portrait else 589.0)), 0.2, preferred)
	_fit_controls(portrait)
	panel.custom_minimum_size.x = clampf((room.x - 58.0) / zoom, 1080.0, 1230.0)
	_scroll.custom_minimum_size.y = maxf(188.0, minf((room.y - 40.0) / zoom - 68.0, 1110.0 if portrait else 590.0))
	var required := panel.get_combined_minimum_size()
	zoom = minf(zoom, minf((room.x - 32.0) / required.x, (room.y - 32.0) / required.y))
	panel.pivot_offset = panel.get_combined_minimum_size() * 0.5
	panel.scale = Vector2.ONE * zoom
	UiKit.pin(panel, PRESET_CENTER, Vector2(safe.x - safe.z, safe.y - safe.w) * 0.5)


## The mission log owns this same panel while the two pages are open.
func _fit_pause(room: Vector2, portrait: bool, safe: Vector4) -> void:
	var sheet: Control = _pause.root.get_node_or_null("QuestLog/Sheet")
	if sheet != null and sheet.visible:
		return
	var panel: PanelContainer = _pause.panel
	var zoom := clampf(minf((room.x - 32.0) / 520.0, room.y / 930.0), 1.0, 2.0) if portrait else 1.0
	panel.custom_minimum_size.x = roundf(520.0 * zoom)
	_size_pause(zoom)
	var extent := panel.get_combined_minimum_size()
	var gap := minf(room.y * 0.24, (164.0 if portrait and room.y > 1460.0 else 92.0))
	var extra := minf((room.y - gap - 22.0) / extent.y, (room.x - 40.0) / extent.x)
	var preferred: float = settings.ui_scale if settings != null else 1.0
	panel.pivot_offset = extent * 0.5
	panel.scale = Vector2.ONE * minf(extra, 1.02 if portrait else preferred)
	UiKit.pin(panel, PRESET_CENTER, Vector2(safe.x - safe.z, safe.y - safe.w + gap - 10.0) * 0.5)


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
	var size_px: int = 34 if portrait else 28
	var target := 148.0 if portrait else 88.0
	for tab: Button in _tabs.values():
		tab.custom_minimum_size.y = target
		var px := size_px
		var font := tab.get_theme_font(&"font")
		while px > 18 and font.get_string_size(tab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > _rail.custom_minimum_size.x - 64.0:
			px -= 1
		tab.add_theme_font_size_override(&"font_size", px)
	for page: VBoxContainer in _pages.values():
		page.add_theme_constant_override(&"separation", 16 if portrait else 10)
	if not portrait:
		_pages[&"controls"].add_theme_constant_override(&"separation", 3)
	_meters.set_font_size(&"font_size", &"Label", 33 if portrait else 27)
	_buttons[&"back"].custom_minimum_size.y = target
	_buttons[&"back"].add_theme_font_size_override(&"font_size", size_px)
	for control: Control in _controls.values():
		control.custom_minimum_size.y = target
		if control is Button:
			control.add_theme_font_size_override(&"font_size", size_px)
	for label: Label in _values.values():
		label.add_theme_font_size_override(&"font_size", size_px)
	_fov_label.add_theme_font_size_override(&"font_size", 27 if portrait else 23)


func _readout(value: float, key: StringName) -> void:
	if key in [&"mouse_sensitivity", &"touch_sensitivity", &"gyro_sensitivity"]:
		_values[key].text = "%.2f×" % value
	else:
		_values[key].text = "%d%%" % roundi(value * 100.0)


func _switch_text(enabled: bool, key: StringName) -> void:
	var state: String = GameText.text("station.on", "On", {}) if enabled else GameText.text("station.off", "Off", {})
	if key == &"aim_toggle":
		state = GameText.text("settings.aim.toggle", "Toggle", {}) if enabled else GameText.text("settings.aim.hold", "Hold", {})
	_controls[key].text = state
	_controls[key].accessibility_name = _captions[key].text + " · " + state


func _refresh_meters() -> void:
	for key: StringName in _values:
		_readout(_controls[key].value, key)
	for key: StringName in SWITCHES:
		_switch_text(_controls[key].button_pressed, key)


func _open_layout() -> void:
	_clear_contact()
	var pad: Node = get_node_or_null("../../HudLayer/TouchControls")
	if pad != null and pad.has_method(&"open_layout"):
		pad.open_layout()


## Refresh the open controls in place. Keep slider values, keyboard focus and the journal intact.
func _refresh_text() -> void:
	_tabs[&"display"].text = GameText.text("settings.tab.display", "Display", {})
	_tabs[&"game"].text = GameText.text("settings.tab.game", "Gameplay", {})
	_tabs[&"controls"].text = GameText.text("settings.tab.controls", "Controls", {})
	_tabs[&"audio"].text = GameText.text("settings.tab.audio", "Audio", {})
	_captions[&"tab_keys"].text = GameText.text("settings.tab.keys", "Q / E   Switch tabs", {})
	_captions[&"aim_toggle"].text = GameText.text("settings.aim", "Aim mode", {})
	_captions[&"gyro_mode"].text = GameText.text("settings.gyro", "Phone gyroscope", {})
	_captions[&"gyro_sensitivity"].text = GameText.text("settings.gyro.sensitivity", "Gyro sensitivity", {})
	_captions[&"gyro_invert_y"].text = GameText.text("settings.gyro.invert", "Invert gyro Y", {})
	_captions[&"native"].text = GameText.text("settings.gyro.native", "Gyro requires a compatible phone app and sensor.", {})
	var gyro: OptionButton = _controls[&"gyro_mode"]
	gyro.set_item_text(0, GameText.text("station.off", "Off", {}))
	gyro.set_item_text(1, GameText.text("settings.gyro.ads", "When aiming", {}))
	gyro.set_item_text(2, GameText.text("settings.gyro.always", "Always on", {}))
	if _controls.has(&"language"):
		_captions[&"language"].text = GameText.text("settings.language", "Language")
		var picker: OptionButton = _controls[&"language"]
		picker.set_item_text(0, GameText.text("settings.follow", "Follow GameWave"))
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
	_captions[&"ui_scale"].text = GameText.text("settings.ui_scale", "Interface size", {})
	_captions[&"flash_strength"].text = GameText.text("field.grip.flash", "Flash intensity", {})
	_captions[&"vibration"].text = GameText.text("field.grip.vibration", "Phone vibration", {})
	_captions[&"impact_detail"].text = GameText.text("field.grip.detail", "Extra impact and scan effects", {})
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
	_captions[&"easy_fire"].text = GameText.text("station.auto", "Easy fire", {})
	_refresh_meters()
	_buttons[&"back"].text = GameText.text("settings.back", "Back", {})
	if _station:
		_buttons[&"restart"].text = GameText.text("station.restart", "Restart chapter", {})
	_layout_station.call_deferred()


func _slider(parent: Node, key: StringName, lo: float, hi: float, step: float, on_change: Callable) -> HSlider:
	var row := _row(parent, key)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.focus_mode = Control.FOCUS_ALL
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(190, 88)
	slider.value_changed.connect(on_change)
	row.add_child(slider)
	if key != &"fov":
		var meter: Label = UiKit.label(row, "", "Title", HORIZONTAL_ALIGNMENT_CENTER)
		meter.custom_minimum_size.x = 112.0
		meter.add_theme_color_override(&"font_color", PressSkin.BRASS)
		meter.add_theme_font_size_override(&"font_size", 25)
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
	(_controls[&"ui_scale"] as HSlider).set_value_no_signal(settings.ui_scale)
	(_controls[&"flash_strength"] as HSlider).set_value_no_signal(settings.flash_strength)
	(_controls[&"vibration"] as CheckButton).set_pressed_no_signal(settings.vibration)
	(_controls[&"impact_detail"] as CheckButton).set_pressed_no_signal(settings.impact_detail)
	(_controls[&"fov"] as HSlider).set_value_no_signal(settings.fov)
	_refresh_fov_label(settings.fov)
	(_controls[&"quality"] as OptionButton).select(GameSettings.QUALITY_LEVELS.find(settings.quality))
	(_controls[&"easy_fire"] as CheckButton).set_pressed_no_signal(settings.easy_fire)
	(_controls[&"aim_toggle"] as CheckButton).set_pressed_no_signal(settings.aim_toggle)
	(_controls[&"gyro_mode"] as OptionButton).select(GameSettings.GYRO_MODES.find(settings.gyro_mode))
	(_controls[&"gyro_sensitivity"] as HSlider).set_value_no_signal(settings.gyro_sensitivity)
	(_controls[&"gyro_invert_y"] as CheckButton).set_pressed_no_signal(settings.gyro_invert_y)
	_refresh_meters()
