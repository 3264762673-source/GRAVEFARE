extends SceneTree
## Pause and settings (design.md 暂停, ui.md §4): a real Esc key opens the pause menu, the world
## and the run timer stop, enemies stop moving, gameplay keys do nothing while paused (control
## first: they work while unpaused), focus lands on Continue, Esc inside Settings closes only
## Settings, Esc again resumes; settings apply (camera strength, mouse sensitivity, quality) and
## persist to user://.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_level_pause.gd --label IMP-04 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var pause_menu: Node = game.get_node("MenuLayer/PauseMenu")
	var gs: Node = root.get_node("GameState")
	var level: Node3D = game.get("level")
	# An enemy that is chasing, so "frozen" is observable.
	var enemy: Node3D = (level.call(&"members", &"enemy") as Array)[0]
	enemy.call(&"hear_noise", enemy.global_position, player)
	await u.frames(10)
	# Control: the reload key works while unpaused (fire one shot first so reload has work).
	var reloads: Array = []
	root.get_node("CombatEvents").reload_started.connect(func(_id: StringName, _e: bool) -> void: reloads.append(1))
	player.get("intent").set(&"fire_pressed", true)
	await u.frames(5)
	_key(KEY_R, true)
	await u.frames(2)
	_key(KEY_R, false)
	await u.frames(2)
	u.check(reloads.size() == 1, "control: R reloads while the game runs")
	await u.frames(120)

	var t0: float = float(gs.get("run_time"))
	_key(KEY_ESCAPE, true)
	await process_frame
	_key(KEY_ESCAPE, false)
	await u.frames(3)
	u.check(bool(game.call(&"is_paused")) and paused, "Esc pauses the game (tree paused)")
	u.check(bool(pause_menu.call(&"is_open")), "pause menu is shown")
	var focus := root.gui_get_focus_owner()
	u.check(focus is Button and (focus as Button).text.contains("继续"), "keyboard focus starts on Continue")
	var enemy_pos := enemy.global_position
	var t_paused: float = float(gs.get("run_time"))
	await u.frames(30)
	u.check(enemy.global_position.distance_to(enemy_pos) < 0.001, "enemies are frozen while paused")
	u.check(is_equal_approx(float(gs.get("run_time")), t_paused), "the run timer stops while paused")
	u.check(t_paused >= t0, "timer did not go backwards")
	_key(KEY_R, true)
	await u.frames(2)
	_key(KEY_R, false)
	await u.frames(2)
	u.check(reloads.size() == 1, "gameplay keys do nothing while paused")
	# Settings page: Esc closes only the settings layer.
	pause_menu.call(&"open_settings")
	await u.frames(3)
	u.check(bool(pause_menu.call(&"settings_open")), "settings page opens from the pause menu")
	_key(KEY_ESCAPE, true)
	await process_frame
	_key(KEY_ESCAPE, false)
	await u.frames(3)
	u.check(not bool(pause_menu.call(&"settings_open")) and bool(game.call(&"is_paused")), "Esc in Settings closes only Settings; still paused")
	# Settings apply.
	var settings: Node = game.get_node("GameSettings")
	settings.call(&"set_value", &"camera_strength", 0.0)
	settings.call(&"set_value", &"mouse_sensitivity", 2.0)
	settings.call(&"set_value", &"quality", &"low")
	await u.frames(2)
	u.check(is_equal_approx(float(game.get_node("FeedbackDirector").get("camera_strength")), 0.0), "camera feedback strength 0 reaches the FeedbackDirector")
	u.check(is_equal_approx(float(game.get_node("Player/DesktopInput").get("mouse_sensitivity")), 0.0048), "mouse sensitivity x2 reaches the desktop input layer")
	u.check(game.get_node("GraphicsQuality").get("tier") == &"low" and root.msaa_3d == Viewport.MSAA_DISABLED, "low quality applies (MSAA off)")
	settings.call(&"set_value", &"quality", &"high")
	var cfg := ConfigFile.new()
	u.check(cfg.load("user://brainrot_settings.cfg") == OK and is_equal_approx(float(cfg.get_value("input", "mouse_sensitivity", 0.0)), 2.0), "settings are saved to user://brainrot_settings.cfg")
	# Resume.
	_key(KEY_ESCAPE, true)
	await process_frame
	_key(KEY_ESCAPE, false)
	await u.frames(5)
	u.check(not bool(game.call(&"is_paused")) and not paused and not bool(pause_menu.call(&"is_open")), "Esc again resumes")
	await u.frames(30)
	u.check(float(gs.get("run_time")) > t_paused, "the run timer continues after resume")
	u.finish("M1_LEVEL_PAUSE_RESULT")


func _key(code: int, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)
