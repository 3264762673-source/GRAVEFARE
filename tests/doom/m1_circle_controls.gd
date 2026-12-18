extends SceneTree
## IMP-12 circle-control checks: circular visuals and hit areas, the four size tiers, a regular
## 3x3 thumb grid with equal centre spacing, no HUD/status-bar/crosshair overlap, pressed /
## cooldown / dimmed / disabled states, real corner-vs-centre hit tests, and both 844x390 and
## 1024x512 layouts.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_circle_controls.gd --label IMP-12 --headless

const Util = preload("res://tests/doom/check_util.gd")

const ACTIONS: Array[StringName] = [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock"]
const COLUMNS := [
	[&"fire", &"jump", &"swap"],
	[&"aim", &"reload", &"overclock"],
	[&"melee", &"kick", &"interact"],
]
const ROWS := [
	[&"fire", &"aim", &"melee"],
	[&"jump", &"reload", &"kick"],
	[&"swap", &"overclock", &"interact"],
]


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
	await u.frames(4)
	var player: Node3D = game.get("player")

	_check_layout(u, touch, hud, 844.0, 390.0)
	await _check_states(u, touch, player)
	await _check_corner_hit(u, game, touch, player)

	game.call(&"start_level", load("res://game/levels/C2M1.tscn"))
	await u.frames(5)
	touch.call(&"refresh_layout")
	await u.frames(3)
	_check_layout(u, touch, hud, 844.0, 390.0)
	var bar_top: float = (hud.get_node("%StatusBar") as Control).get_global_rect().position.y
	var above := true
	for action in ACTIONS:
		if (touch.call(&"button", action) as Control).get_global_rect().end.y > bar_top + 0.5:
			above = false
	u.check(above, "all circle buttons sit above the chapter-2 status bar")
	u.check(not (touch.call(&"button", &"fire") as Control).get_global_rect().intersects((hud.get_node("%BarWeaponList") as Control).get_global_rect()), "fire circle leaves the status-bar ammo cell visible")

	root.size = Vector2i(1024, 512)
	await u.frames(5)
	touch.call(&"refresh_layout")
	await u.frames(4)
	_check_layout(u, touch, hud, 1024.0, 512.0)
	var view_1024 := root.get_visible_rect()
	var inside_1024 := true
	for action in ACTIONS:
		if not view_1024.encloses((touch.call(&"button", action) as Control).get_global_rect()):
			inside_1024 = false
	u.check(inside_1024, "1024x512 keeps every circle inside the view")
	u.data["grid_spacing"] = float(touch.call(&"mobile_center_spacing"))
	u.finish("M1_CIRCLE_CONTROLS_RESULT")


func _check_layout(u: RefCounted, touch: Control, hud: Control, width: float, height: float) -> void:
	var view := root.get_visible_rect()
	var spacing := float(touch.call(&"mobile_center_spacing"))
	var all_circles := true
	var inside := true
	var left_half_clear := true
	for action in ACTIONS:
		var button: Button = touch.call(&"button", action)
		if not bool(button.call(&"is_circle_button")):
			all_circles = false
		if not view.encloses(button.get_global_rect()):
			inside = false
		if button.get_global_rect().get_center().x < view.size.x * 0.5:
			left_half_clear = false
	var pause: Button = touch.call(&"pause_button")
	if not bool(pause.call(&"is_circle_button")) or not view.encloses(pause.get_global_rect()):
		all_circles = false
	u.check(all_circles, "%dx%d action and pause buttons use the circle control" % [int(width), int(height)])
	u.check(inside, "%dx%d circles stay inside the view" % [int(width), int(height)])
	u.check(left_half_clear, "%dx%d buttons leave the left thumb/stick area free" % [int(width), int(height)])

	var fire: Button = touch.call(&"button", &"fire")
	var secondary: Array[Button] = [
		touch.call(&"button", &"aim"), touch.call(&"button", &"reload"),
		touch.call(&"button", &"melee"), touch.call(&"button", &"kick"),
		touch.call(&"button", &"jump"),
	]
	var small: Array[Button] = [touch.call(&"button", &"overclock"), touch.call(&"button", &"swap")]
	var fire_size := fire.size.x
	var secondary_size := (secondary[0] as Button).size.x
	var small_size := (small[0] as Button).size.x
	var same_secondary := true
	for b in secondary:
		if not is_equal_approx((b as Button).size.x, secondary_size):
			same_secondary = false
	u.check(fire_size > secondary_size + 20.0, "fire is visibly the largest action")
	u.check(same_secondary, "aim/reload/melee/kick/jump share one size tier")
	u.check(secondary_size > small_size + 10.0, "overclock and swap are one size below the core actions")
	u.check(pause.size.x < small_size - 10.0, "pause is the smallest independent button")
	u.check(fire_size >= 150.0 and secondary_size >= 95.0 and small_size >= 80.0 and pause.size.x >= 60.0, "every circle keeps a large touch target")

	# Equal centre spacing inside each row and column of the 3x3 grid.
	var spacing_ok := true
	for row in ROWS:
		var a: Rect2 = (touch.call(&"button", row[0]) as Control).get_global_rect()
		var b: Rect2 = (touch.call(&"button", row[1]) as Control).get_global_rect()
		var c: Rect2 = (touch.call(&"button", row[2]) as Control).get_global_rect()
		if absf(a.get_center().distance_to(b.get_center()) - spacing) > 0.6:
			spacing_ok = false
		if absf(b.get_center().distance_to(c.get_center()) - spacing) > 0.6:
			spacing_ok = false
	for col in COLUMNS:
		var a: Rect2 = (touch.call(&"button", col[0]) as Control).get_global_rect()
		var b: Rect2 = (touch.call(&"button", col[1]) as Control).get_global_rect()
		var c: Rect2 = (touch.call(&"button", col[2]) as Control).get_global_rect()
		if absf(a.get_center().distance_to(b.get_center()) - spacing) > 0.6:
			spacing_ok = false
		if absf(b.get_center().distance_to(c.get_center()) - spacing) > 0.6:
			spacing_ok = false
	u.check(spacing_ok, "3x3 action grid uses one centre distance in both axes")

	var edges_clear := true
	for pair in [[&"fire", &"aim"], [&"aim", &"melee"], [&"fire", &"jump"], [&"jump", &"swap"], [&"reload", &"overclock"], [&"overclock", &"swap"], [&"melee", &"kick"]]:
		var a: Button = touch.call(&"button", pair[0])
		var b: Button = touch.call(&"button", pair[1])
		var gap: float = a.get_global_rect().get_center().distance_to(b.get_global_rect().get_center()) - float(a.call(&"circle_radius")) - float(b.call(&"circle_radius"))
		if gap < 7.0:
			edges_clear = false
	u.check(edges_clear, "neighbouring circle edges keep a readable gap")

	# Circular hit geometry: centre and rim inside, square corner outside.
	var hit_ok := true
	for action in ACTIONS:
		var button: Button = touch.call(&"button", action)
		var radius := float(button.call(&"circle_radius"))
		if not bool(button.call(&"_has_point", button.size * 0.5)):
			hit_ok = false
		if not bool(button.call(&"_has_point", button.size * 0.5 + Vector2(radius - 1.0, 0.0))):
			hit_ok = false
		if bool(button.call(&"_has_point", Vector2(2.0, 2.0))):
			hit_ok = false
	u.check(hit_ok, "circle hit area accepts the disc and rejects square corners")

	var center := root.get_visible_rect().size * 0.5
	var crosshair_clear := true
	var crosshair := hud.get_node("Crosshair") as Control
	for action in ACTIONS:
		var button: Button = touch.call(&"button", action)
		if button.get_global_rect().grow(4.0).has_point(center):
			crosshair_clear = false
	u.check(crosshair_clear and crosshair.visible, "button grid stays clear of the crosshair")

	var badge: Control = hud.get_node("%Badge")
	var readout: Control = hud.get_node("%ReadoutBar")
	var card: Control = hud.get_node("%NotificationCard")
	var badge_clear := true
	var notice_clear := true
	for action in ACTIONS:
		var r: Rect2 = (touch.call(&"button", action) as Control).get_global_rect()
		if r.intersects(badge.get_global_rect()) or r.intersects(readout.get_global_rect()):
			badge_clear = false
		if r.intersects(card.get_global_rect().grow(2.0)):
			notice_clear = false
	if pause.get_global_rect().intersects(card.get_global_rect().grow(2.0)):
		notice_clear = false
	u.check(badge_clear, "buttons leave the portrait badge and readout visible")
	u.check(notice_clear, "buttons and pause leave the top-right push card clear")

	var vertical_centre := (fire.get_global_rect().get_center() + (touch.call(&"button", &"swap") as Button).get_global_rect().get_center()).x * 0.5
	u.check(absf(fire.get_global_rect().get_center().x - (touch.call(&"button", &"jump") as Button).get_global_rect().get_center().x) < 0.6, "fire and jump share the right column")
	u.check(absf(vertical_centre - fire.get_global_rect().get_center().x) < 1.0, "right column stays vertically aligned")


func _check_states(u: RefCounted, touch: Control, player: Node3D) -> void:
	var aim: Button = touch.call(&"button", &"aim")
	aim.emit_signal(&"button_down")
	u.check(aim.call(&"visual_state") == &"pressed", "circle button shows its pressed state")
	aim.emit_signal(&"button_up")
	u.check(aim.call(&"visual_state") == &"normal", "circle button returns to normal on release")

	var melee: Button = touch.call(&"button", &"melee")
	melee.call(&"set_cooldown", 0.5)
	u.check(melee.call(&"visual_state") == &"cooldown", "circle button shows the cooldown mask")
	melee.call(&"set_cooldown", 0.0)
	u.check(melee.call(&"visual_state") == &"normal", "cooldown mask clears")

	var swap: Button = touch.call(&"button", &"swap")
	swap.disabled = true
	u.check(swap.call(&"visual_state") == &"disabled", "circle button has a disabled state")
	swap.disabled = false
	u.check(swap.call(&"visual_state") == &"normal", "disabled state clears")

	player.set(&"overclock", 0.0)
	u.check(bool((touch.call(&"button", &"overclock") as Button).call(&"is_dimmed")), "overclock reads dim before the gauge is full")
	player.set(&"overclock", 100.0)
	player.emit_signal(&"overclock_value_changed", 100.0, 100.0)
	# The touch layer refreshes readiness on its next physics tick.
	await physics_frame
	u.check(not bool((touch.call(&"button", &"overclock") as Button).call(&"is_dimmed")), "overclock brightens at a full gauge")
	player.set(&"overclock", 0.0)


func _check_corner_hit(u: RefCounted, game: Node, touch: Control, player: Node3D) -> void:
	var shots: Array = []
	var bus: Node = root.get_node("CombatEvents")
	var callback := func(_id: StringName, _m: Transform3D) -> void: shots.append(1)
	bus.connect(&"weapon_fired", callback)
	await physics_frame
	var fire: Button = touch.call(&"button", &"fire")
	var rect := fire.get_global_rect()
	var xf := root.get_final_transform()
	var before := shots.size()
	var corner := rect.position + Vector2(7.0, 7.0)
	_mouse(xf * corner, true)
	await physics_frame
	_mouse(xf * corner, false)
	await u.frames(4)
	u.check(shots.size() == before, "a click in the square corner outside the circle does not fire")
	var center := rect.get_center()
	_mouse(xf * center, true)
	await physics_frame
	_mouse(xf * center, false)
	await u.frames(4)
	u.check(shots.size() > before, "a click at the circle centre fires")
	bus.disconnect(&"weapon_fired", callback)


func _mouse(pos: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = pos
	e.global_position = pos
	e.pressed = pressed
	Input.parse_input_event(e)
