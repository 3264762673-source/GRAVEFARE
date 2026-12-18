extends SceneTree
## D-24 menu presentation: HUD, touch controls and the tutorial layer share one visibility gate.
## Real chapter/pause input is used for the main flow; death/results use the existing fixtures.
const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var hud: Control = game.get_node("HudLayer/Hud")
	var touch: Control = game.get_node("HudLayer/TouchControls")
	var tutorial_layer: CanvasLayer = game.get_node("TutorialLayer")
	var tutorial: Node = game.get_node("TutorialLayer/Tutorial")
	var intent: Object = game.get("player").get("intent")
	var shots: Array = []
	root.get_node("CombatEvents").weapon_fired.connect(func(_id: StringName, _m: Transform3D) -> void: shots.append(1))
	touch.set(&"force_visible", true)
	touch.call(&"refresh_layout")
	await u.frames(4)
	u.check(not hud.visible and not touch.visible and not tutorial_layer.visible,
		"main menu hides HUD, touch controls and tutorial layer")

	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(10)
	u.check(hud.visible and touch.visible and tutorial_layer.visible,
		"chapter start restores all three presentation layers")
	u.check(bool(tutorial.get("active")), "the first chapter tutorial is active")
	var first_step: StringName = tutorial.call(&"step_id")
	game.call(&"pause")
	await u.frames(4)
	u.check(not hud.visible and not touch.visible and not tutorial_layer.visible,
		"pause hides every gameplay presentation layer")
	u.check(tutorial.call(&"step_id") == first_step, "pause preserves the tutorial step")
	await _touch_fire(touch, intent, false)
	u.check(not bool(intent.get(&"fire")) and not bool(intent.get(&"fire_pressed")),
		"hidden touch controls cannot fire through the pause menu")
	u.check(shots.is_empty(), "no shot is emitted while the touch layer is hidden")

	game.call(&"resume")
	await u.frames(4)
	u.check(hud.visible and touch.visible and tutorial_layer.visible,
		"resume restores HUD, touch controls and the unfinished tutorial")
	u.check(tutorial.call(&"step_id") == first_step, "resume keeps the same tutorial step")
	await _touch_fire(touch, intent, true)
	u.check(shots.size() == 1, "touch input fires again after resume")
	await _touch_release(touch, intent)
	u.check(not bool(intent.get(&"fire")), "touch release clears held fire")

	game.call(&"_on_player_died", &"scroller")
	game.set(&"_death_timer", 0.01)
	await u.frames(12)
	u.check(bool(menus.call(&"death_visible")), "death fixture reaches the death screen")
	u.check(not hud.visible and not touch.visible and not tutorial_layer.visible,
		"death screen hides every gameplay presentation layer")
	game.call(&"restart_level")
	await u.frames(10)
	u.check(hud.visible and touch.visible and tutorial_layer.visible,
		"restart restores all presentation layers")

	game.call(&"_on_exit_reached")
	await u.frames(4)
	u.check(bool(menus.call(&"results_visible")), "exit fixture reaches results")
	u.check(not hud.visible and not touch.visible and not tutorial_layer.visible,
		"results hide every gameplay presentation layer")
	menus.call(&"choose_and_start", &"root", "c4_m1")
	await u.frames(10)
	game.call(&"_on_exit_reached")
	await u.frames(4)
	game.call(&"_show_ending")
	await u.frames(4)
	u.check(bool(menus.call(&"ending_visible")), "final-chapter fixture reaches the ending")
	u.check(not hud.visible and not touch.visible and not tutorial_layer.visible,
		"ending hides every gameplay presentation layer")
	game.call(&"open_main_menu")
	await u.frames(4)
	u.check(not hud.visible and not touch.visible and not tutorial_layer.visible,
		"returning to the main menu keeps all layers hidden")

	var breakdown: Object = load("res://game/hud/results_breakdown.gd").new()
	var advice: String = String(breakdown.call(&"advice_text", {"kill_ratio": 0.0, "secret_ratio": 1.0, "treasure_ratio": 1.0, "time_factor": 1.0}))
	u.check(advice.contains("下一局"), "kills advice speaks about the next attempt instead of contradicting completion")
	breakdown.free()
	u.finish("UI24_MENU_LAYERS_RESULT")


func _touch_fire(touch: Control, intent: Object, pressed: bool) -> void:
	var button: Button = touch.get("_buttons")[&"fire"] as Button
	var point: Vector2 = get_root().get_final_transform() * button.get_global_rect().get_center()
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	event.global_position = point
	Input.parse_input_event(event)
	await process_frame
	await process_frame


func _touch_release(touch: Control, intent: Object) -> void:
	await _touch_fire(touch, intent, false)
