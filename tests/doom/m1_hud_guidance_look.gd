extends SceneTree
## Rendered evidence for IMP-07 HUD guidance: main-menu selection states and the behind cue.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_hud_guidance_look.gd --label IMP-06 --resolution 1280x720

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"select_protagonist", &"root")
	await u.frames(2)
	u.data["shot_menu_root"] = await u.screenshot("menu_root_selected")
	menus.call(&"select_protagonist", &"sudo")
	await u.frames(2)
	u.data["shot_menu_sudo"] = await u.screenshot("menu_sudo_selected")
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(6)
	var hud: Control = game.get_node("HudLayer/Hud")
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	var cam: Camera3D = player.get("camera")
	var forward := -cam.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var from_behind := (-forward + right * 0.6).normalized()
	root.get_node("CombatEvents").emit_signal(&"player_damaged", 14.0, from_behind, &"test")
	await u.frames(2)
	u.check(bool((hud.get_node("%BehindCue") as Control).call(&"showing")), "behind cue is visible for the capture")
	u.data["shot_behind"] = await u.screenshot("behind_cue")
	u.finish("M1_HUD_GUIDANCE_LOOK_RESULT")
