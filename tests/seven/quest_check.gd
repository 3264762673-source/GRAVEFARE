extends "res://tests/induction/field_phone.gd"
## Live gesture and menu ownership on both chapters. Use chapter=1 or 2,
## width=640 height=360 for the narrow layout, and --language=en for English.

var _tab: Button
var _log: Control
var _sheet: Control
var _menu: Control
var _resume: Button


func _run() -> void:
	await _enter_phone()
	var pause_menu: Control = game.pause_menu
	_tab = game.get_node("HudLayer/QuestTab")
	_log = pause_menu._pause.root.get_node("QuestLog")
	_sheet = _log.get_node("Sheet")
	_menu = pause_menu._pause.panel
	_resume = pause_menu._pause.body.get_child(1)
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _t: Transform3D) -> void: _shots += 1)
	await u.frames(4)
	await u.screenshot("route")
	var zone: Rect2 = game.v2_hud.get_node("ObjectiveZone").get_global_rect()
	u.check(zone.size.x > zone.size.y * 3.0, "wide visor mission panel")
	u.check(zone.position.x < pad.size.x * 0.2, "objective follows the left safe edge")
	if pad.size.x > 980.0:
		u.check(zone.end.x < pad.size.x * 0.5 - 104.0, "centre bearing stays clear")
	u.check(_tab.get_global_rect() == zone, "objective is the existing hit area")
	var caption: Label = game.v2_hud._objective_label
	var ink: Rect2 = caption.get_global_rect().grow(caption.get_theme_constant("outline_size"))
	u.check(ink.position.x >= zone.position.x + 53.0, "outlined objective clears station mark")
	u.check(ink.end.x <= zone.end.x - _tab.DIVIDER - 2.0, "outlined objective clears log divider")
	u.check(_tab.focus_mode == Control.FOCUS_NONE, "HUD never consumes action keys")
	for action: StringName in pad.SLOTS:
		u.check(not zone.intersects(pad.button(action).get_global_rect()), "clear of " + action)
	var point: Vector2 = zone.get_center() + Vector2(68, 0)
	var yaw: float = player.rotation.y
	var ammo: int = player.weapons.rounds()
	_tap(1, point, true)
	_tap(1, point, false, true)
	_tap(1, point, true)
	_drag(1, point + Vector2.RIGHT * 50, Vector2.RIGHT * 50)
	_tap(1, point, false)
	_tap(1, point, true)
	_tab.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_tap(1, point, false)
	await u.frames(2)
	u.check(not paused and is_equal_approx(player.rotation.y, yaw), "cancel, drag and lost focus")
	_tap(0, Vector2(190, 380), true)
	_drag(0, Vector2(190, 315), Vector2(0, -65))
	_tap(1, point, true)
	await u.frames(2)
	u.check(not paused and intent.move.length() > 0.25, "other thumb keeps moving before release")
	_tap(1, point, false)
	_tap(0, Vector2(190, 315), false)
	await u.frames(6)
	_check_reading("tap")
	await u.screenshot("journal")
	await _rotate_while_reading()
	_touch_button(pause_menu._pause.body.get_child(3))
	await u.frames(6)
	u.check(
			paused and pause_menu.settings_open() and not _log.is_visible_in_tree(),
			"settings owns the screen"
	)
	await u.screenshot("settings")
	_escape()
	await u.frames(4)
	_check_reading("settings closed")
	_touch_button(_resume)
	await u.frames(4)
	u.check(not paused and _tab.is_visible_in_tree() and not _sheet.visible, "one tap resumes")
	u.check(_shots == 0 and player.weapons.rounds() == ammo, "no shot on review or return")
	u.check(not intent.fire and intent.move.is_zero_approx(), "no held intent after review")
	_map_key()
	await u.frames(4)
	_check_reading("M")
	_map_key()
	await u.frames(4)
	u.check(not paused and not _sheet.visible and not intent.fire, "M returns to game without firing")
	_press(&"fire")
	await u.frames(18)
	u.check(_shots == 1, "new action after reading")
	_tap(2, _point(&"fire"), true)
	_tap(1, zone.get_center(), true)
	_tap(1, zone.get_center(), false)
	await u.frames(4)
	_check_reading("held fire")
	_tap(2, _point(&"fire"), false)
	_escape()
	await u.frames(18)
	u.check(not paused and _shots == 1 and not intent.fire, "held fire cancelled by real pause")
	_escape()
	await u.frames(4)
	var entry: Button = _log.get_node("OpenLog")
	u.check(paused and entry.is_visible_in_tree(), "regular pause offers log")
	u.check(
			not entry.get_global_rect().intersects(_menu.get_global_rect()),
			"separate pause buttons"
	)
	u.check(
			_menu.size.x == 520 and _menu.position.x == roundf((pad.size.x - 520) / 2),
			"regular pause position"
	)
	await u.screenshot("ordinary_pause")
	_touch_button(entry)
	await u.frames(5)
	_check_reading("regular pause")
	_touch_button(_resume)
	await u.frames(3)
	# Load a non-field mission into the same GameRoot to detect persistent changes.
	await _enter(false)
	await u.frames(4)
	game.pause()
	await u.frames(4)
	u.check(
			paused and not _tab.is_visible_in_tree() and not _log.is_visible_in_tree(),
			"classic has no log"
	)
	u.check(_menu.size.x == 520 and _resume.is_visible_in_tree(), "original pause layout restored")
	_touch_button(_resume)
	await u.frames(4)
	u.check(not paused and not _tab.is_visible_in_tree(), "classic resume preserved")
	u.finish("SEVEN_QUEST_RESULT")


func _rotate_while_reading() -> void:
	var original: Vector2i = root.size
	var margins: Vector4 = pad.safe_insets_override
	var aspect := root.content_scale_aspect
	# Simulate a phone canvas instead of a letterboxed desktop viewport.
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(390, 844)
	await u.frames(8)
	_check_reading("portrait")
	u.check(_sheet.get_global_rect().end.y < _menu.get_global_rect().position.y, "stacked menu")
	await u.screenshot("portrait")
	root.size = Vector2i(768, 430)
	pad.safe_insets_override = Vector4(108, 12, 102, 19)
	pad.refresh_layout()
	await u.frames(8)
	_check_reading("different safe area")
	root.size = original
	root.content_scale_aspect = aspect
	pad.safe_insets_override = margins
	pad.refresh_layout()
	await u.frames(8)
	_check_reading("landscape again")


func _check_reading(label: String) -> void:
	u.check(
			paused
			and game.is_paused()
			and _sheet.is_visible_in_tree()
			and _resume.is_visible_in_tree(),
			"log open " + label
	)
	u.check(not pad.visible and not _tab.is_visible_in_tree(), "no gameplay HUD " + label)
	u.check(
			not _sheet.get_global_rect().intersects(_menu.get_global_rect()),
			"no overlaps " + label
	)
	u.check(
			_sheet.get_node("Page/Aim").text == mission.objective_info().text,
			"original route " + label
	)
	var chart: Control = _sheet.get_node("Page/Plan/Map/Chart")
	var lanes: int = 2 if _arg("chapter", "1") == "2" else 1
	u.check(chart.is_visible_in_tree() and chart._floor.size() > 0 and chart._marks.size() == lanes, "mission map and live pins " + label)
	u.check(chart._trails.size() == lanes and chart._trails[0].size() > 1, "navigation path " + label)
	u.check(not chart.get_global_rect().intersects(_sheet.get_node("Page/Plan/Route").get_global_rect()), "map clears route " + label)
	var bounds: Rect2 = _sheet.get_global_rect()
	var safe: Vector4 = pad.safe_insets()
	var view := Rect2(Vector2(safe.x, safe.y), pad.size - Vector2(safe.x + safe.z, safe.y + safe.w))
	u.check(
			view.encloses(bounds) and view.encloses(_menu.get_global_rect()),
			"safe screen " + label
	)
	for line: Label in _sheet.find_children("*", "Label", true, false):
		if not line.is_visible_in_tree():
			continue
		u.check(
				bounds.encloses(line.get_global_rect())
				and line.get_visible_line_count() == line.get_line_count(),
				"legible " + line.text
		)


func _touch_button(button: Button) -> void:
	u.check(button.is_visible_in_tree() and not button.disabled, "available " + button.name)
	var point: Vector2 = button.get_global_rect().get_center()
	_tap(0, point, true)
	_tap(0, point, false)


func _map_key() -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_M
		event.pressed = down
		root.push_input(event, true)


func _escape() -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.physical_keycode = KEY_ESCAPE
		event.pressed = down
		root.push_input(event, true)
