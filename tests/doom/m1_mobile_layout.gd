extends SceneTree
## IMP-10 mobile-landscape layout checks: 844x390 aspect, large non-overlapping button arc,
## compact weapon reading, clear left-thumb HUD block, chapter-2 status bar avoidance, safe-area
## insets, and the portrait rotate hint. Touch behavior itself stays in m1_level_touch.gd.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_mobile_layout.gd --label IMP-10 --headless

const Util = preload("res://tests/doom/check_util.gd")

const ACTIONS: Array[StringName] = [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock", &"interact"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	root.size = Vector2i(844, 390)
	await u.frames(5)
	var game: Node = u.game_root()
	var touch: Control = game.get_node("HudLayer/TouchControls")
	var hud: Control = game.get_node("HudLayer/Hud")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(3)

	u.check(bool(touch.call(&"is_mobile_layout")), "844x390 uses the mobile landscape layout")
	var fire_button: Button = touch.call(&"button", &"fire")
	var aim_button: Button = touch.call(&"button", &"aim")
	u.check(bool(fire_button.call(&"is_circle_button")) and bool(aim_button.call(&"is_circle_button")), "mobile actions use circular buttons")
	u.check(fire_button.size.x > aim_button.size.x, "fire is larger than the secondary aim button")
	var view: Rect2 = root.get_visible_rect()
	var fire_rect := (touch.call(&"button", &"fire") as Control).get_global_rect()
	var largest := true
	var inside := true
	var overlaps := false
	var rects: Array[Rect2] = []
	for action in ACTIONS:
		var r := (touch.call(&"button", action) as Control).get_global_rect()
		rects.append(r)
		if not view.encloses(r):
			inside = false
		if r.size.x < 80.0 or r.size.y < 80.0:
			largest = false
		for other in rects:
			if other != r and other.intersects(r):
				overlaps = true
	u.check(inside, "all mobile buttons stay inside the 844x390 view")
	u.check(largest, "all mobile buttons are at least 80 design units")
	u.check(not overlaps, "mobile buttons do not overlap each other")
	u.check(fire_rect.size.x >= 150.0 and fire_rect.size.y >= 150.0, "fire is the largest action button")

	var list: Control = hud.get_node("%WeaponList")
	u.check(bool(list.call(&"is_compact")), "touch mode compacts the floating weapon list")
	var visible_rows := 0
	for i in int(list.call(&"row_count")):
		if bool(list.call(&"row_visible", i)):
			visible_rows += 1
	u.check(visible_rows == 1 and String(list.call(&"row_text", 0)) == "17", "compact list shows only the current firearm with 17 rounds")
	var list_rect := list.get_global_rect()
	var hides_weapon := false
	for r in rects:
		if r.intersects(list_rect):
			hides_weapon = true
	u.check(not hides_weapon, "buttons do not cover the compact weapon reading")

	var utility := hud.get_node("%Utility") as Control
	u.check(utility.get_global_rect().position.y < view.size.y * 0.5, "battery/cooldowns move out of the lower-left stick area")
	var block: Rect2 = touch.call(&"stick_block_rect")
	u.check(block.has_area(), "touch layout exposes a left-thumb HUD exclusion block")
	var touch_event := InputEventScreenTouch.new()
	touch_event.index = 0
	touch_event.position = root.get_final_transform() * block.get_center()
	touch_event.pressed = true
	Input.parse_input_event(touch_event)
	await u.frames(2)
	u.check(int(touch.get("_stick_index")) == -1, "a touch on the HUD block does not start the floating stick")
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.position = root.get_final_transform() * block.get_center()
	release.pressed = false
	Input.parse_input_event(release)
	await u.frames(2)

	u.check((hud.get_node("%HealthValue") as Label).get_theme_font_size("font_size") >= 36, "mobile health/overclock readout uses a larger font")
	u.check((hud.get_node("%NotificationCard") as Control).call(&"is_mobile"), "mobile push card switches to its larger style")
	u.check(bool((hud.get_node("%NotificationCard") as Control).call(&"is_mobile")), "push card reports mobile layout")

	var safe_hud: Control = hud
	safe_hud.call(&"apply_touch_mode", true, true, Vector4(24, 10, 30, 20))
	await u.frames(2)
	u.check((safe_hud.get_node("%Utility") as Control).offset_left >= 52.0, "safe-area left inset moves the battery block")
	u.check((safe_hud.get_node("%StatusBar") as Control).offset_bottom <= -19.0, "safe-area bottom inset lifts the status bar")
	u.check(float((safe_hud.get_node("%Badge") as Control).call(&"motion_strength")) <= 0.63, "mobile badge motion is smaller than desktop")
	var meter_rect := (safe_hud.get_node("%HealthMeter") as Control).get_global_rect()
	u.check((safe_hud.get_node("%ReadoutBar") as Control).get_global_rect().encloses(meter_rect), "mobile health meter stays inside the readout bar")
	safe_hud.call(&"apply_touch_mode", true, true, Vector4.ZERO)
	await u.frames(2)

	game.call(&"start_level", load("res://game/levels/C2M1.tscn"))
	await u.frames(4)
	touch.call(&"refresh_layout")
	await u.frames(3)
	var bar_top := (hud.get_node("%StatusBar") as Control).get_global_rect().position.y
	var bar_clear := true
	for action in ACTIONS:
		var r := (touch.call(&"button", action) as Control).get_global_rect()
		if r.end.y > bar_top + 0.5:
			bar_clear = false
	u.check(bar_clear, "mobile buttons stay above the chapter-2 status bar")
	var bar_list := hud.get_node("%BarWeaponList") as Control
	var bar_cover := false
	for action in ACTIONS:
		var r := (touch.call(&"button", action) as Control).get_global_rect()
		if r.intersects(bar_list.get_global_rect()):
			bar_cover = true
	u.check(not bar_cover, "buttons do not cover the status-bar ammo cell")
	u.check((hud.get_node("%BarBatteryValue") as Label).get_theme_font_size("font_size") >= 22, "chapter-2 battery value uses a readable mobile font")

	root.size = Vector2i(390, 844)
	await u.frames(5)
	u.check((hud.get_node("%RotateHint") as Control).visible, "portrait orientation shows the rotate hint")
	root.size = Vector2i(844, 390)
	await u.frames(5)
	u.check(not (hud.get_node("%RotateHint") as Control).visible, "landscape hides the rotate hint")
	var safe_values: Vector4 = touch.call(&"safe_insets")
	u.check(safe_values == Vector4.ZERO, "desktop preview reports no fabricated safe insets")
	u.finish("M1_MOBILE_LAYOUT_RESULT")
