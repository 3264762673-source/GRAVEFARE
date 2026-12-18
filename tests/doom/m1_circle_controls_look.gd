extends SceneTree
## IMP-12 rendered evidence: both chapters at 844x390 and 1024x512 with the circular, tiered
## 3x3 touch grid. Asserts every circle stays on screen and clear of the HUD.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_circle_controls_look.gd --label IMP-12 --resolution 844x390

const Util = preload("res://tests/doom/check_util.gd")
const ACTIONS: Array[StringName] = [&"fire", &"aim", &"melee", &"kick", &"reload", &"jump", &"swap", &"overclock"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var shots: Array[String] = []

	root.size = Vector2i(844, 390)
	await u.frames(5)
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(18)
	var touch: Control = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(4)
	var hud: Control = game.get_node("HudLayer/Hud")
	u.check(_layout_ok(touch, hud), "844x390 chapter 1 shows the circular grid clear of the HUD")
	shots.append(await u.screenshot("circle_c1_844x390"))

	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(18)
	touch = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(4)
	hud = game.get_node("HudLayer/Hud")
	u.check(_layout_ok(touch, hud), "844x390 chapter 2 shows the circular grid above the status bar")
	shots.append(await u.screenshot("circle_c2_844x390"))

	root.size = Vector2i(1024, 512)
	await u.frames(5)
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(18)
	touch = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(4)
	hud = game.get_node("HudLayer/Hud")
	u.check(_layout_ok(touch, hud), "1024x512 chapter 1 shows the same regular circle grid")
	shots.append(await u.screenshot("circle_c1_1024x512"))

	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(18)
	touch = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(4)
	hud = game.get_node("HudLayer/Hud")
	u.check(_layout_ok(touch, hud), "1024x512 chapter 2 keeps the grid clear of the status bar")
	shots.append(await u.screenshot("circle_c2_1024x512"))

	u.data["shots"] = shots
	u.finish("M1_CIRCLE_CONTROLS_LOOK_RESULT")


func _layout_ok(touch: Control, hud: Control) -> bool:
	var view := root.get_visible_rect().grow(1.0)
	var bar_top := (hud.get_node("%StatusBar") as Control).get_global_rect().position.y
	var status_visible := (hud.get_node("%StatusBar") as Control).visible
	for action in ACTIONS:
		var button: Button = touch.call(&"button", action)
		if not button.visible or not view.encloses(button.get_global_rect()):
			return false
		if status_visible and button.get_global_rect().end.y > bar_top + 0.5:
			return false
	var pause: Button = touch.call(&"pause_button")
	return pause.visible and view.encloses(pause.get_global_rect())
