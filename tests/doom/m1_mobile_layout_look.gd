extends SceneTree
## IMP-10 rendered mobile screenshots: touch buttons, compact reading, left HUD block, chapter-2
## status bar and the portrait rotate hint. Run at 844x390 (main target) and 1024x512.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_mobile_layout_look.gd --label IMP-10 --resolution 844x390

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var shots: Array[String] = []
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(12)
	var touch: Control = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(4)
	shots.append(await u.screenshot("mobile_c1"))

	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(12)
	touch = game.get_node("HudLayer/TouchControls")
	touch.set(&"force_visible", true)
	touch.visible = true
	touch.call(&"refresh_layout")
	await u.frames(4)
	shots.append(await u.screenshot("mobile_c2"))

	root.size = Vector2i(390, 844)
	await u.frames(6)
	shots.append(await u.screenshot("mobile_portrait_hint"))
	u.check((game.get_node("HudLayer/Hud").get_node("%RotateHint") as Control).visible, "portrait screenshot shows the rotate hint")
	u.data["shots"] = shots
	u.finish("M1_MOBILE_LAYOUT_LOOK_RESULT")
