extends SceneTree
## IMP-07 HUD guidance checks: the main menu shows exactly one selected protagonist with a
## visible check mark, unselected portraits are dimmed, and a damage hit from behind shows the
## "Behind!" cue with a directional arrow for 0.6 s at a 2 s cooldown. Front hits stay silent.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_hud_guidance.gd --label IMP-06 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	u.check(bool(menus.call(&"main_menu_visible")), "main menu is shown at launch")
	menus.call(&"select_protagonist", &"root")
	await u.frames(1)
	var root_button: Button = menus.call(&"protagonist_button", &"root")
	var sudo_button: Button = menus.call(&"protagonist_button", &"sudo")
	u.check(bool(menus.call(&"protagonist_selected", &"root")), "Root is the selected protagonist")
	u.data["root_mark"] = String(menus.call(&"protagonist_mark", &"root"))
	u.data["sudo_mark"] = String(menus.call(&"protagonist_mark", &"sudo"))
	u.check(String(menus.call(&"protagonist_mark", &"root")).contains("已选择"), "selected protagonist shows a check mark")
	u.check(String(menus.call(&"protagonist_mark", &"sudo")).is_empty(), "unselected protagonist has no check mark")
	u.check(root_button.self_modulate == Color.WHITE, "selected portrait is not dimmed")
	u.check(sudo_button.self_modulate != Color.WHITE, "unselected portrait is dimmed")
	menus.call(&"select_protagonist", &"sudo")
	await u.frames(1)
	u.check(bool(menus.call(&"protagonist_selected", &"sudo")) and not bool(menus.call(&"protagonist_selected", &"root")), "only one protagonist stays selected")
	u.check(String(menus.call(&"protagonist_mark", &"sudo")).contains("已选择") and String(menus.call(&"protagonist_mark", &"root")).is_empty(), "check mark moves with the selection")

	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(6)
	var hud: Control = game.get_node("HudLayer/Hud")
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var objective: Node = game.get_node("ObjectiveState")
	var objective_icon: Control = hud.get_node("%ObjectiveIcon") as Control
	hud.call(&"trigger_objective_pulse")
	await u.frames(1)
	u.check(float(hud.call(&"objective_pulse_left")) > 0.0, "objective marker pulses on an objective change")
	u.check(int(hud.call(&"objective_pulse_count")) >= 1, "objective pulse counter advances")
	u.check(String(objective_icon.get("kind")) == "door", "objective strip starts on the door glyph")
	for step_case: Array in [[&"clear", "enemy"], [&"find_blue", "token"], [&"open_red", "locked"], [&"exit", "exit"]]:
		objective.changed.emit(step_case[0], "目标测试")
		await u.frames(1)
		u.check(String(objective_icon.get("kind")) == String(step_case[1]),
			"objective glyph follows step %s" % String(step_case[0]))
	objective.changed.emit(objective.step_id, objective.text)
	await u.frames(1)
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	var cue: Control = hud.get_node("%BehindCue")
	var label: Label = hud.get_node("%BehindLabel")
	var cam: Camera3D = player.get("camera")
	var forward := -cam.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()
	# A hit from the front must not trigger the behind cue.
	root.get_node("CombatEvents").emit_signal(&"player_damaged", 8.0, forward, &"test")
	await u.frames(3)
	u.check(not bool(cue.call(&"showing")), "front damage does not show the behind cue")

	# Behind-right damage: cue, text, direction and duration.
	var from_behind := (-forward + right * 0.45).normalized()
	root.get_node("CombatEvents").emit_signal(&"player_damaged", 14.0, from_behind, &"test")
	await u.frames(2)
	u.check(bool(cue.call(&"showing")) and label.visible, "behind damage shows the cue")
	u.check(label.text == "背后！", "behind cue text is localized")
	var dir: Vector2 = cue.call(&"cue_direction")
	u.check(dir.x > 0.1 and dir.y > 0.1, "behind cue arrow points down-right toward the source")
	u.check(float(cue.call(&"cooldown_left")) > 1.5, "behind cue starts its 2 s cooldown")
	await u.frames(40)
	u.check(not bool(cue.call(&"showing")), "behind cue hides after about 0.6 s")
	root.get_node("CombatEvents").emit_signal(&"player_damaged", 14.0, from_behind, &"test")
	await u.frames(2)
	u.check(not bool(cue.call(&"showing")), "behind cue does not repeat inside the cooldown")
	await u.frames(110)
	root.get_node("CombatEvents").emit_signal(&"player_damaged", 14.0, from_behind, &"test")
	await u.frames(2)
	u.check(bool(cue.call(&"showing")), "behind cue can show again after the cooldown")
	u.finish("M1_HUD_GUIDANCE_RESULT")
