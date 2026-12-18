extends SceneTree
## Rendered captures for IMP-04: C1M1 and C2M1 openings (HUD per chapter), results screen, pause
## menu, touch layout (forced visible). Pass --resolution for other windows; `-- c2` starts at C2M1
## only (for the target B comparison).
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_level_look.gd --label IMP-04 [--resolution WxH] [-- c2]

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var only_c2 := "c2" in OS.get_cmdline_user_args()
	var touch_only := "touch" in OS.get_cmdline_user_args()
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	if not only_c2 and not touch_only:
		menus.call(&"choose_and_start", &"root", "c1_m1")
		await u.frames(30)
		u.data["shot_c1"] = await u.screenshot("c1_opening")
		u.check((game.get_node("HudLayer/Hud") as Node).call(&"layout_name") == "floating", "chapter 1 uses the floating HUD")
		game.call(&"pause")
		await u.frames(4)
		u.data["shot_pause"] = await u.screenshot("pause_menu")
		game.call(&"resume")
		await u.frames(2)
	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(30)
	var hud: Node = game.get_node("HudLayer/Hud")
	u.check(hud.call(&"layout_name") == "status_bar", "chapter 2 uses the status-bar HUD")
	if touch_only:
		var touch: Control = game.get_node("HudLayer/TouchControls")
		touch.set(&"force_visible", true)
		touch.visible = true
		if touch.has_method(&"refresh_layout"):
			touch.call(&"refresh_layout")
		await u.frames(4)
		u.data["shot_touch_c2"] = await u.screenshot("touch_c2")
		menus.call(&"choose_and_start", &"root", "c1_m1")
		await u.frames(20)
		touch.visible = true
		if touch.has_method(&"refresh_layout"):
			touch.call(&"refresh_layout")
		await u.frames(4)
		u.data["shot_touch_c1"] = await u.screenshot("touch_c1")
		u.finish("M1_LEVEL_LOOK_RESULT")
		return
	u.data["shot_c2"] = await u.screenshot("c2_opening")
	if not only_c2:
		# Results screen: step into the exit (fixture teleport).
		var level: Node3D = game.get("level")
		var exits: Array = level.call(&"members", &"exit")
		var player: Node3D = game.get("player")
		for e in level.call(&"members", &"enemy"):
			(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
		if not exits.is_empty():
			player.global_position = (exits[0] as Node3D).global_position
		await u.frames(8)
		u.data["shot_results"] = await u.screenshot("results")
	u.finish("M1_LEVEL_LOOK_RESULT")
