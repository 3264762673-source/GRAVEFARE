extends SceneTree
## TUT-02: the main menu says "a chapter card starts" without a new page, and the movement
## lesson tells a stuck player which half is missing (walk without look / look without walk)
## while still requiring both real measurements before the step can advance.
##   engine-cli check run --project <game> --script <game>/tests/doom/m3_tutorial02_recovery.gd --label TUT-02 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	u.check(bool(menus.call(&"main_menu_visible")), "main menu is open at launch")

	# The chapter heading stays a calm label, but the same row now says what the cards do.
	var hint_text := String(menus.call(&"map_start_hint_text"))
	u.data["map_hint"] = hint_text
	u.check(hint_text.contains("开始"), "map heading explains that a card starts the game")
	var panel: Control = menus.call(&"main_panel") as Control
	var heading: Label = _find_label(panel, "选择地图")
	u.check(heading != null, "map heading label still exists")
	if heading != null:
		u.check(heading.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"map heading is not a fake button dead zone")
	for id: String in ["c1_m1", "c2_m1", "c3_m1", "c4_m1"]:
		var button: Button = menus.call(&"map_button", id) as Button
		u.check(button != null and button.tooltip_text.contains("开始"),
			"chapter card tooltip says it starts: %s" % id)
		var mark: Control = menus.call(&"map_start_mark", id) as Control
		u.check(mark != null and mark.is_visible_in_tree(),
			"chapter card carries a visible start glyph: %s" % id)
	await u.frames(2)
	u.data["shot_menu"] = await u.screenshot("tut02_menu")

	# A real card press still emits the level start request and hides the menu.
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var menus_script: Script = load("res://game/hud/menus.gd") as Script
	var isolated: Control = menus_script.new() as Control
	host.add_child(isolated)
	await u.frames(3)
	var started: Array[String] = []
	isolated.connect(&"start_requested", func(_hero: StringName, path: String) -> void: started.append(path))
	var first_button: Button = isolated.call(&"map_button", "c1_m1") as Button
	first_button.emit_signal("pressed")
	await u.frames(2)
	u.check(started == ["res://game/levels/C1M1.tscn"], "chapter card press requests chapter 1")
	u.check(not bool(isolated.call(&"main_menu_visible")), "chapter card press hides the menu")
	host.queue_free()
	await u.frames(2)

	# Start the real first chapter through the same menu entry the cards use.
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(6)
	game = u.game_root()
	var tutorial: Node = game.get_node("TutorialLayer/Tutorial")
	var player: Node = game.get(&"player")
	u.check(bool(tutorial.call(&"is_active")), "first chapter shows the tutorial")
	u.check(tutorial.call(&"step_id") == &"move", "tutorial starts on movement")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")

	# Walk far enough without touching the view: the step must not advance, and after the short
	# delay the card names the missing half with the eye glyph.
	intent.set(&"move", Vector2(0, 1))
	await u.frames(40)
	intent.set(&"move", Vector2.ZERO)
	u.check(tutorial.call(&"step_id") == &"move", "walking alone does not advance the movement step")
	u.check(not bool(tutorial.call(&"move_hint_active")), "recovery hint waits briefly before nagging")
	await u.frames(80)
	u.check(tutorial.call(&"step_id") == &"move", "walking alone still does not advance")
	u.check(bool(tutorial.call(&"move_hint_active")), "walking alone raises a recovery hint")
	u.check(tutorial.call(&"move_hint_id") == &"need_look", "hint asks for the missing view change")
	u.check(tutorial.call(&"hint_icon_kind") == &"look", "hint uses the view glyph")
	u.check(bool(tutorial.call(&"hint_visible")), "hint row is visible")
	u.check(String(tutorial.call(&"hint_text")).contains("视角"), "hint text names the view change")
	u.data["shot_need_look"] = await u.screenshot("tut02_need_look")

	# Turning completes the step only now that both real measurements exist.
	player.rotation.y += deg_to_rad(12.0)
	await u.frames(4)
	u.check(not bool(tutorial.call(&"move_hint_active")), "completing both halves clears the hint")
	u.check(await _wait_step(tutorial, &"door"), "walk + look advances to the door step")

	# Replay the lesson and do the opposite: look without walking.
	menus.call(&"start_tutorial", &"root")
	await u.frames(8)
	game = u.game_root()
	tutorial = game.get_node("TutorialLayer/Tutorial")
	player = game.get(&"player")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	intent = player.get("intent")
	await u.frames(4)
	player.rotation.y += deg_to_rad(15.0)
	await u.frames(80)
	u.check(tutorial.call(&"step_id") == &"move", "looking alone does not advance the movement step")
	u.check(bool(tutorial.call(&"move_hint_active")), "looking alone raises a recovery hint")
	u.check(tutorial.call(&"move_hint_id") == &"need_move", "hint asks for the missing movement")
	u.check(tutorial.call(&"hint_icon_kind") == &"move", "hint uses the movement glyph")
	u.check(String(tutorial.call(&"hint_text")).contains("走"), "hint text asks the player to walk")
	u.data["shot_need_move"] = await u.screenshot("tut02_need_move")

	# Adding the missing walk completes it; the hint never sends a completion event itself.
	intent.set(&"move", Vector2(0, 1))
	await u.frames(40)
	intent.set(&"move", Vector2.ZERO)
	u.check(await _wait_step(tutorial, &"door"), "look + walk advances to the door step")
	u.check(not bool(tutorial.call(&"move_hint_active")), "step change clears the movement hint")
	u.check(not bool(tutorial.call(&"hint_visible")), "door step starts without a stale hint")

	u.finish("TUT02_RECOVERY_RESULT")


func _wait_step(tutorial: Node, id: StringName, max_frames: int = 120) -> bool:
	for i in max_frames:
		if tutorial.call(&"step_id") == id and not bool(tutorial.call(&"gap_active")):
			return true
		await physics_frame
	return false


func _find_label(root_node: Node, text: String) -> Label:
	if root_node == null:
		return null
	for node in root_node.find_children("*", "Label", true, false):
		var label := node as Label
		if label != null and label.text == text:
			return label
	return null
