extends "res://tests/induction/field_actions.gd"
## Render at actual phone sizes with safe insets and through the normal menu entry.
## Select the game language explicitly in an isolated test profile.

var _lang: String
var _hud: Control


func _run() -> void:
	u = Util.new(self)
	_lang = _arg("--language", "zh")
	if not _lang in ["en", "zh"]:
		_lang = "fallback"
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/legibility/" + _lang)
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if _lang in ["zh", "en"]:
		i18n.set_language(_lang)
		u.check(GameText.language() == _lang, "selected field language")
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	pad = game.touch
	pad.force_visible = true
	var menu: Control = menus.v2_main_menu()
	menu.set_training_recommended(true)
	for screen: Vector2i in [Vector2i(844, 390), Vector2i(640, 360)]:
		root.size = screen
		await u.frames(18)
		await u.screenshot("menu_%d" % screen.x)
		var tag: Rect2 = menu.recommend_tag.get_global_rect()
		var first: Rect2 = menu.induction_button.get_global_rect()
		u.check(absf(tag.get_center().y - first.get_center().y) <= 1.0, "recommended on first row")
		u.check(first.encloses(tag) and tag.position.x > first.position.x + menu.induction_button.get_minimum_size().x,
				"recommendation clear of text and clickable")
		u.check(first.position.x >= menu.banner_left + 50, "title clears left arrow")
		for b: Button in menu.buttons():
			u.check(menu.get_global_rect().encloses(b.get_global_rect()), "visible menu item " + b.text)
	menu.set_training_recommended(false)
	u.check(not menu.recommend_tag.visible, "returning player")
	pad.safe_insets_override = Vector4(68, 0, 68, 24)
	menu.induction_button.pressed.emit()
	for i in 300:
		await process_frame
		if game.level_path == game.induction_path:
			break
	level = game.level
	player = game.player
	mission = level.get_node("Mission")
	intent = player.get("intent")
	film = level.get_node("Orders")
	_hud = game.v2_hud
	# The staged opening can span more than 24 draws on a cold phone.
	# Exercise the real skip guard instead of racing the hidden warm-up.
	for frame in 360:
		if film.active and not film.preparing and film.elapsed > 0.22:
			break
		await process_frame
	u.check(film.active and not film.preparing, "opening ready for input")
	film.skip()
	await u.frames(15)
	u.check(not film.active and not paused, "gameplay owns the display")
	for screen: Vector2i in [Vector2i(640, 360), Vector2i(844, 390)]:
		pad.safe_insets_override = Vector4(68, 0, 68, 24) if screen.x == 640 else Vector4.ZERO
		root.size = screen
		pad.refresh_layout()
		await u.frames(8)
		for slot: String in ["rifle", "sniper", "blade"]:
			var key: String = "%s_%d" % [slot, screen.x]
			await u.screenshot(key)
			_check_layout(key)
			var blade: bool = slot == "blade"
			u.check(_hud._field_blade == blade, key + " context")
			u.check((_hud._ammo_label.text in ["击杀回甲", "Armour on kill"]) == blade, key + " readout")
			u.check((pad.button(&"fire").label_text in ["挥击", "Slash"]) == blade, key + " primary action")
			_press(&"swap")
			await u.frames(26)
		await _check_guide_translations(screen.x)
	var gun: Resource = player.weapons.current
	player.weapons.magazine[gun.id] = 2
	await u.frames(4)
	u.check(_hud._mag_ticks == 8 and _hud._mag_fill == 1, "low magazine has one lit segment")
	await u.screenshot("low")
	_press(&"reload")
	await u.frames(26)
	u.check(player.weapons.reloading and _hud._mag_ticks == -1 and _hud._mag_fill > 0, "reload sample")
	await u.screenshot("reloading")
	_check_layout("reloading")
	await u.frames(180)
	u.check(_hud._mag_ticks == 8 and _hud._mag_fill == 8, "reload completion restores all segments")
	await _check_field_names()
	# The HUD is shared with the campaign and must relinquish all field-only styling.
	_check_instruments(true)
	var tab_point: Vector2 = _hud._quest_tab.get_global_rect().get_center()
	await _enter(false)
	await u.frames(8)
	u.check(not _hud._weapon_label.has_theme_font_override("font"), "regular caption restored")
	u.check(_hud._weapon_list.visible and pad.button(&"block").visible, "regular controls restored")
	u.check(pad.button(&"swap")._preview == null and not pad.button(&"swap")._field_face, "no field silhouette")
	_check_instruments(false)
	_check_campaign_buttons(tab_point)
	await u.screenshot("campaign")
	u.finish("FIELD_LEGIBILITY_RESULT")


func _check_instruments(field: bool) -> void:
	var mode: String = "field" if field else "campaign"
	var instrument: Font = preload("res://game/hud/visor/instrument.tres")
	var numerals: Font = preload("res://game/hud/visor/numerals.tres")
	for key: StringName in [&"_armor_label", &"_health_label", &"_weapon_label",
			&"_ammo_label", &"_objective_label", &"_streak_label"]:
		var font := numerals if key in [&"_armor_label", &"_health_label"] else instrument
		var label: Label = _hud.get(key) as Label
		u.check(label.has_theme_font_override(&"font") == field
				and (label.get_theme_font(&"font") == font) == field, mode + " font " + String(key))
	for zone: Panel in [_hud._objective_zone, _hud._vitals_zone, _hud._ammo_zone]:
		var panel: StyleBox = zone.get_theme_stylebox(&"panel")
		var original: StyleBox = _hud._enclosures.get(zone) as StyleBox
		u.check(original != null and (panel != original) == field
				and (not field or panel is StyleBoxEmpty), mode + " frame " + String(zone.name))
	u.check(_hud._gauges.size() == 4, mode + " four meter tracks")
	for meter: Control in _hud._gauges:
		var track: ColorRect = meter.get_parent() as ColorRect
		var fill: ColorRect = track.get_child(0) as ColorRect
		var opacity: float = 0.0 if field else 1.0
		u.check(meter.visible == field and track.self_modulate.a == opacity
				and fill.self_modulate.a == opacity and (field or not meter.is_processing()),
				"%s track %d" % [mode, meter.kind])
	var keeper: Control = _hud._keeper
	var events: Node = root.get_node("CombatEvents")
	u.check(events.is_connected(&"hit_landed", Callable(keeper, &"_landed")) == field,
			mode + " warden subscription")
	var tab: Button = _hud._quest_tab
	u.check(tab.disabled != field and tab.visible == field and tab.is_processing_input() == field,
			mode + " objective input")


func _check_campaign_buttons(point: Vector2) -> void:
	var keeper: Control = _hud._keeper
	u.check(not keeper.visible and not keeper.is_processing() and keeper._heavy == null
			and not keeper.get_node("Meter").is_processing(), "no campaign warden or residual damage")
	var tab: Button = _hud._quest_tab
	# A hidden control can still consume touches through _input. Exercise the
	# old hit area and release as cancelled so no new menu action can fire.
	_tap(1, point, true)
	var captured: bool = tab._finger != -1
	_tap(1, point, false, true)
	u.check(not captured and tab._finger == -1 and tab._sound == null, "old objective releases the finger")
	u.check(not pad.field_mode and not pad._overlay.visible and not pad.button(&"throw").visible,
			"campaign hides relay and thumb overlay")
	u.check(not pad.pause_button()._field_face and pad.button(&"aim").visible, "campaign pause and aim")
	for action: StringName in pad.SLOTS:
		var button: Button = pad.button(action)
		u.check(not button._field_face and button._preview == null and button._field_status == &""
				and button.mouse_filter == Control.MOUSE_FILTER_STOP and button.focus_mode == Control.FOCUS_NONE,
				"campaign button " + String(action))


func _check_field_names() -> void:
	mission.set_physics_process(false)
	mission.gallery_entered = true
	mission._spawn_segment(&"gallery")
	var count: int = mission._left(&"gallery")
	var label: String = GameText.text("field.gallery_dead", "Clear a path to the winch · Wave {count}/3",
			{"count": 1})
	var wave := "第 1/3 波" if _lang == "zh" else "Wave 1/3"
	var info: Dictionary = mission.objective_info()
	u.check(count > 0 and info.id == &"d54_m1_gallery_fight", "gallery objective retained")
	u.check(info.text == label and label.contains(wave), "gallery shows the live wave")
	var receipts: Array[String] = []
	var observe: Callable = func(key: StringName, text: String) -> void:
		if key == &"weapon.new":
			receipts.append(text)
	var state: Node = root.get_node("GameState")
	state.notice.connect(observe)
	u.check(level.get_node("Arsenal/Pickup_glock17").try_collect(player), "sidearm picked up")
	u.check(player.weapons.select_weapon_id(&"glock17"), "sidearm equipped")
	await u.frames(24)
	var name_text: String = "夜行证" if _lang == "zh" else "Night Pass"
	u.check(receipts.size() == 1 and receipts[0].contains(name_text), "matching sidearm receipt")
	u.check(_hud._weapon_label.text == name_text, "field sidearm name")
	await u.screenshot("night_pass")
	_check_layout("night_pass")
	u.check(level.get_node("Arsenal/Pickup_ak74n").try_collect(player), "Rivet picked up")
	state.notice.disconnect(observe)
	await u.frames(24)
	for slot in player.weapons.owned.size():
		if pad._preview == &"ak74n":
			break
		_press(&"swap")
		await u.frames(26)
	var expected: String = "铆钉" if _lang == "zh" else "Rivet"
	u.check(receipts.size() == 2 and receipts[1].contains(expected), "matching Rivet receipt")
	u.check(pad._preview == &"ak74n" and pad.button(&"swap").accessibility_name.contains(expected), "Rivet next")
	await u.screenshot("rivet_next")
	_press(&"swap")
	await u.frames(26)
	u.check(_hud._weapon_label.text == expected, "Rivet after swap")
	await u.screenshot("rivet")
	_check_layout("rivet")


func _check_guide_translations(width: int) -> void:
	var original: int = film.index
	var bar: PanelContainer = film.get_node("HudLayer/Guidance/Bar")
	var hint: Label = bar.get_node("Hint")
	var vitals: Rect2 = _hud._vitals_zone.get_global_rect()
	var ammo: Rect2 = _hud._ammo_zone.get_global_rect()
	for order: int in film.LINES.size():
		film.restore(order)
		await u.frames(5)
		var rect: Rect2 = bar.get_global_rect()
		u.check(not rect.intersects(vitals.grow(5.0)) and not rect.intersects(ammo.grow(5.0)),
				"guide %d clear of panels at %d" % [order, width])
		u.check(hint.get_line_count() <= 2 and hint.get_line_count() == hint.get_visible_line_count(),
				"guide %d readable at %d" % [order, width])
		u.check(rect.size.y <= 60.0 if hint.get_line_count() == 1 else rect.size.y <= 104.0,
				"guide %d shrinks after wrap at %d %s %s %s" % [order, width, rect, hint.get_rect(), hint.text])
		if order == 2:
			await u.screenshot("melee_hint_%d" % width)
	film.restore(original)
	await u.frames(5)


func _check_layout(key: String) -> void:
	var safe: Vector4 = pad.safe_insets()
	var view := Rect2(Vector2(safe.x, safe.y), pad.size - Vector2(safe.x + safe.z, safe.y + safe.w))
	var ammo: Rect2 = _hud._ammo_zone.get_global_rect()
	var vitals: Rect2 = _hud._vitals_zone.get_global_rect()
	var top: Rect2 = _hud._objective_zone.get_global_rect()
	var hint: Rect2 = film.get_node("HudLayer/Guidance/Bar").get_global_rect()
	var caption: Label = _hud._weapon_label
	var scale: float = root.size.x / pad.size.x
	var points: float = scale * caption.get_theme_font_size("font_size")
	var stick: Vector2 = pad._resting_stick_center()
	u.data[key] = {"ammo": str(ammo), "vitals": str(vitals), "top": str(top), "hint": str(hint),
			"notice": str(game.hud.notice_card.get_global_rect()), "weapon": caption.text, "caption_px": points}
	u.check(points >= 10, key + " readable caption")
	u.check(pad.button(&"swap")._preview != null and pad._preview == player.weapons.cycle_target().id,
			key + " preview matches switch")
	u.check(view.encloses(ammo) and view.encloses(vitals) and view.encloses(top), key + " inset zones")
	# The field frame pads both vertical edges by 12 units. Check the
	# content and its frame separately so an oversized label cannot pass.
	var target_height := maxf(36.0, _hud._objective_box.get_combined_minimum_size().y)
	u.check(absf(_hud._objective_box.size.y - target_height) <= 1.0
			and absf(top.size.y - target_height - 24.0) <= 1.0,
			key + " objective panel fits content after resize")
	u.check(not hint.intersects(vitals) and not hint.intersects(ammo), key + " hint clearance")
	var closest := stick.clamp(vitals.position, vitals.end)
	u.check(closest.distance_to(stick) >= pad.stick_radius + 6.0, key + " resting stick clearance")
	u.check(not game.hud.notice_card.visible or not top.intersects(game.hud.notice_card.get_global_rect()),
			key + " objective clear of notice")
	for action: StringName in pad.SLOTS:
		var b: Button = pad.button(action)
		if not b.visible:
			continue
		var box: Rect2 = b.get_global_rect()
		var center: Vector2 = box.get_center()
		var nearest: Vector2 = center.clamp(ammo.position, ammo.end)
		u.check(nearest.distance_to(center) >= box.size.x * 0.5 + 6.0, key + " ammo clear of " + action)
		u.check(view.encloses(box) and b.focus_mode == Control.FOCUS_NONE, key + " safe " + action)
		u.check(center.distance_to(pad.size * 0.5) > box.size.x * 0.5 + 110, key + " sight clear of " + action)
