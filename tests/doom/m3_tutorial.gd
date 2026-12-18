extends SceneTree
## FINAL-02 tutorial: first C1 start shows the teaching card, every step advances only from its
## real event, a repeated event cannot skip two steps, T / the touch button skips, the main
## objective keeps running, the menu can replay the tutorial after completion, and an invalid
## door interaction shows a temporary hint without swallowing input or surviving a step change.
##   engine-cli check run --project <game> --script <game>/tests/doom/m3_tutorial.gd --label FINAL-02 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var tutorial: Node = game.get_node("TutorialLayer/Tutorial")
	var hints: Node = game.get_node("TutorialHints")
	var objective: Node = game.get_node("ObjectiveState")
	var player: Node = game.get("player")
	var level: Node = game.get("level")
	var bus: Node = root.get_node("CombatEvents")
	var hud: Control = game.get_node("HudLayer/Hud")
	var objective_icon: Control = hud.get_node("%ObjectiveIcon") as Control

	u.check(bool(tutorial.call(&"is_active")), "first chapter-1 start shows the tutorial")
	u.check(not paused, "tutorial does not pause combat")
	u.check(tutorial.call(&"step_id") == &"move", "tutorial starts on movement")
	u.check(tutorial.call(&"step_count") == 6, "tutorial declares six steps")
	u.check(bool(tutorial.call(&"card_visible")), "teaching card is visible")
	u.check(tutorial.call(&"step_icon_kind") == &"move", "movement step uses the movement glyph")
	u.check(_keys_are(tutorial, ["WASD", "鼠标"]), "movement step shows keyboard and mouse")
	u.check(String(objective_icon.get("kind")) == "door", "objective icon starts on the door glyph")
	u.check(not String(objective.get("text")).is_empty(), "main objective text is still live")
	u.check(InputMap.has_action(&"tutorial_skip"), "tutorial_skip action is registered")
	u.check(bool(hints.get("reload_hint_suppressed")), "tutorial owns the reload lesson without a duplicate hint")
	var skip: Button = tutorial.call(&"skip_button_node") as Button
	u.check(skip != null and skip.is_visible_in_tree(), "touch skip button is visible")
	u.check(skip != null and skip.focus_mode == Control.FOCUS_NONE, "skip button does not take focus")
	u.check(skip != null and skip.size.y >= 44.0, "skip button keeps a touch target")

	# No input: the first step does not advance by itself.
	await u.frames(8)
	u.check(tutorial.call(&"step_id") == &"move", "movement step waits for real movement")

	# Real movement + look. The script input owner keeps DesktopInput from overwriting intent.
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")
	intent.set(&"move", Vector2(0, 1))
	await u.frames(30)
	player.rotation.y += deg_to_rad(12.0)
	await u.frames(3)
	intent.set(&"move", Vector2.ZERO)
	u.check(tutorial.call(&"step_id") == &"move" and bool(tutorial.call(&"gap_active")), "completed movement keeps its feedback before the door step")
	u.check(await _wait_step(tutorial, &"door"), "movement + look advances to the door step")
	u.check(tutorial.call(&"step_icon_kind") == &"door", "door step uses the door glyph")
	u.check(_keys_are(tutorial, ["E"]), "door step shows the explicit E key")

	# Invalid E: the player is still far from the door and looking past it. The action is consumed
	# normally, the step stays put, and the existing hint area explains how to recover.
	player.call(&"set_input_owner", &"desktop")
	var no_door_target: Node = player.call(&"interact_target")
	u.check(no_door_target == null or not no_door_target.is_in_group(&"door"), "invalid-E fixture starts off the door")
	await _press_interact(u)
	u.check(tutorial.call(&"step_id") == &"door", "invalid E does not advance the door step")
	u.check(bool(tutorial.call(&"door_hint_active")), "invalid E raises the door hint")
	u.check(bool(tutorial.call(&"hint_visible")), "door hint is visible")
	u.check(bool(tutorial.call(&"hint_icon_visible")), "door hint carries a warning icon")
	u.check(String(tutorial.call(&"hint_text")).contains("还没对准门"), "door hint tells the player to follow the marker")
	u.check(not Input.is_action_pressed(&"interact"), "invalid E is released normally")

	# Stop and menu restart clear the warning before the next attempt.
	tutorial.call(&"stop")
	u.check(not bool(tutorial.call(&"door_hint_active")), "stopping the tutorial clears the door hint")
	menus.call(&"start_tutorial", &"root")
	await u.frames(8)
	player = game.get(&"player") as Node
	level = game.get(&"level") as Node
	u.check(bool(tutorial.call(&"is_active")), "menu restart reopens the tutorial")
	u.check(tutorial.call(&"step_id") == &"move", "menu restart returns to the first step")
	u.check(not bool(tutorial.call(&"door_hint_active")), "menu restart clears the door hint")

	# Move once more, then interact with the door in reach. The real door_opened signal must advance
	# the step before the deferred invalid-input check, so no error is reported on success.
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	intent = player.get("intent")
	intent.set(&"move", Vector2(0, 1))
	await u.frames(30)
	player.rotation.y += deg_to_rad(12.0)
	await u.frames(3)
	intent.set(&"move", Vector2.ZERO)
	u.check(await _wait_step(tutorial, &"door"), "restarted tutorial reaches the door step")
	u.check(await _aim_at_door(u, player, level), "test fixture can aim at the first door")
	player.call(&"set_input_owner", &"desktop")
	await _press_interact(u)
	u.check(tutorial.call(&"step_id") == &"door" and bool(tutorial.call(&"gap_active")), "a successful E keeps the door feedback before the fire step")
	u.check(await _wait_step(tutorial, &"fire"), "a successful E interaction advances to the fire step")
	await u.frames(3)
	u.check(tutorial.call(&"step_icon_kind") == &"fire", "fire step uses the fire glyph")
	u.check(_keys_are(tutorial, ["左键", "右键"]), "fire step shows left and right mouse buttons")
	u.check(String(objective_icon.get("kind")) == "enemy", "objective icon follows the live clear step")
	u.check(not bool(tutorial.call(&"door_hint_active")), "a successful door interaction does not show the invalid hint")
	u.check(not String(tutorial.call(&"hint_text")).contains("还没对准门"), "successful door interaction leaves no warning text")

	# Door event.
	var doors: Array = level.call(&"members", &"door")
	u.check(not doors.is_empty(), "chapter 1 exposes a door for the tutorial")

	# A repeated event on the new step is ignored.
	if not doors.is_empty():
		bus.door_opened.emit(doors[0] as Node3D)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"fire", "a repeated door event does not skip the fire step")

	# Firing without aiming is not "shot + aim": the card stays and shows the recovery line.
	bus.weapon_fired.emit(&"glock17", Transform3D.IDENTITY)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"fire", "a shot without real aim does not advance the fire step")
	u.check(String(tutorial.call(&"goal_text")).contains("开火 ✓"), "fire progress records the shot")
	u.check(String(tutorial.call(&"hint_text")).contains("开镜"), "shot without aim explains how to recover")
	# Real aim in the player's camera blend completes the two-part goal.
	player.call(&"set_input_owner", &"script")
	intent = player.get("intent")
	intent.set(&"aim", true)
	await u.frames(20)
	u.check(bool(tutorial.call(&"gap_active")), "real aim after the shot completes the fire step")
	intent.set(&"aim", false)
	u.check(await _wait_step(tutorial, &"reload"), "fire step advances to reload")
	u.check(tutorial.call(&"step_icon_kind") == &"reload", "reload step uses the magazine glyph")
	u.check(_keys_are(tutorial, ["R"]), "reload step shows the explicit R key")
	bus.weapon_fired.emit(&"glock17", Transform3D.IDENTITY)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"reload", "a second shot on the reload step does not advance")

	bus.reload_started.emit(&"glock17", false)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"reload", "starting a reload does not complete the reload step")
	bus.reload_finished.emit(&"ak74n")
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"reload", "another weapon finishing does not complete the reload step")
	u.check(String(tutorial.call(&"hint_text")).contains("同一把武器"), "mismatched reload explains the requirement")
	bus.reload_finished.emit(&"glock17")
	await u.frames(2)
	u.check(bool(tutorial.call(&"gap_active")), "the same weapon finishing keeps reload feedback")
	u.check(await _wait_step(tutorial, &"melee"), "completed reload advances to melee")
	u.check(tutorial.call(&"step_icon_kind") == &"melee", "melee step uses the axe glyph")
	u.check(_keys_are(tutorial, ["F", "Q"]), "melee step shows F and Q")

	bus.melee_swung.emit(&"axe")
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"melee", "a swing alone does not complete the melee step")
	await u.frames(40)
	u.check(String(tutorial.call(&"hint_text")).contains("空挥"), "a whiffed swing explains how to recover")
	bus.kicked.emit(false)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"melee", "a whiffed kick does not complete the melee step")
	u.check(String(tutorial.call(&"hint_text")).contains("空踢"), "a whiffed kick explains how to recover")
	var hit: Object = load("res://game/core/hit_info.gd").new()
	hit.set("attacker", player)
	hit.set("is_melee", true)
	bus.hit_landed.emit(hit)
	await u.frames(2)
	u.check(bool(tutorial.call(&"gap_active")), "a real melee hit keeps its feedback")
	u.check(await _wait_step(tutorial, &"overclock"), "a real melee hit advances to overclock")
	u.check(tutorial.call(&"step_icon_kind") == &"overclock", "overclock step uses the bolt glyph")
	u.check(_keys_are(tutorial, ["X"]), "overclock step shows the explicit X key")
	bus.melee_swung.emit(&"axe")
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"overclock", "a later melee swing does not finish overclock")

	# Tutorial never grants charge; only the real overclock event closes the last step.
	bus.overclock_started.emit()
	await u.frames(2)
	u.check(not bool(tutorial.call(&"is_active")), "overclock completion closes the tutorial")
	u.check(bool(tutorial.call(&"finished_once")), "tutorial reports completion")
	u.check(tutorial.call(&"body_text").contains("主线目标已恢复"), "completion hands the player back to the main objective")
	u.check(bool(tutorial.call(&"card_visible")), "completion card stays briefly")
	u.check(not String(objective.get("text")).is_empty(), "completion leaves a live main objective")

	# Once completed, a normal chapter-1 start does not auto-show it again.
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(8)
	u.check(not bool(tutorial.call(&"is_active")), "completed tutorial does not auto-show again")

	# The menu entry forces a replay, even after completion, and starts chapter 1.
	menus.call(&"start_tutorial", &"sudo")
	await u.frames(8)
	u.check(bool(tutorial.call(&"is_active")), "menu tutorial entry replays the tutorial")
	u.check(tutorial.call(&"step_id") == &"move", "replayed tutorial restarts at step 1")
	u.check(StringName((game.get("level") as Node).get("level_id")) == &"c1_m1", "tutorial entry starts chapter 1")
	u.check(StringName(root.get_node("GameState").get("protagonist")) == &"sudo", "tutorial entry keeps the chosen hero")

	# Skip via the real touch button; gameplay resources must be untouched.
	var health_before: float = float(player.get("health"))
	var ammo_before: Dictionary = (player.get_node("Weapons").get("magazine") as Dictionary).duplicate()
	var keys_before: Dictionary = (root.get_node("GameState").get("keys") as Dictionary).duplicate()
	var touch_skip: Button = tutorial.call(&"skip_button_node") as Button
	touch_skip.pressed.emit()
	await u.frames(2)
	u.check(not bool(tutorial.call(&"is_active")), "touch skip button closes the tutorial")
	u.check(bool(tutorial.call(&"skipped")), "skip is recorded for the session")
	u.check(not bool(hints.get("reload_hint_suppressed")), "skipping restores the normal reload hint")
	u.check(is_equal_approx(float(player.get("health")), health_before), "skip does not change health")
	u.check((player.get_node("Weapons").get("magazine") as Dictionary) == ammo_before, "skip does not change ammo")
	u.check((root.get_node("GameState").get("keys") as Dictionary) == keys_before, "skip does not change keys")
	await u.frames(50)
	u.check(not bool(tutorial.call(&"card_visible")), "skip card hides after its short hold")

	# Keyboard T skips a forced replay through the registered action.
	menus.call(&"start_tutorial", &"root")
	await u.frames(8)
	player = game.get(&"player") as Node
	level = game.get(&"level") as Node
	u.check(bool(tutorial.call(&"is_active")), "second replay is active")
	player.call(&"set_input_owner", &"script")
	intent = player.get("intent")
	intent.set(&"move", Vector2(0, 1))
	await u.frames(30)
	player.rotation.y += deg_to_rad(12.0)
	await u.frames(3)
	intent.set(&"move", Vector2.ZERO)
	u.check(await _wait_step(tutorial, &"door"), "second replay reaches the door step")
	player.call(&"set_input_owner", &"desktop")
	await _press_interact(u)
	u.check(bool(tutorial.call(&"door_hint_active")), "second replay shows the door hint after invalid E")
	var event := InputEventKey.new()
	event.physical_keycode = KEY_T
	event.pressed = true
	Input.parse_input_event(event)
	await u.frames(3)
	u.check(not bool(tutorial.call(&"is_active")), "T skips the active tutorial")
	u.check(not bool(tutorial.call(&"door_hint_active")), "T skip clears the door hint")
	u.check(String(tutorial.call(&"hint_text")).is_empty(), "T skip leaves no warning text")

	u.data["objective"] = String(objective.get("text"))
	u.data["skipped"] = bool(tutorial.call(&"skipped"))
	u.finish("M3_TUTORIAL_RESULT")


func _press_interact(u) -> void:
	var press := InputEventKey.new()
	press.keycode = KEY_E
	press.physical_keycode = KEY_E
	press.pressed = true
	Input.parse_input_event(press)
	await u.frames(1)
	var release := InputEventKey.new()
	release.keycode = KEY_E
	release.physical_keycode = KEY_E
	release.pressed = false
	Input.parse_input_event(release)
	await u.frames(2)


func _wait_step(tutorial: Node, id: StringName, max_frames: int = 120) -> bool:
	for i in max_frames:
		if tutorial.call(&"step_id") == id and not bool(tutorial.call(&"gap_active")):
			return true
		await physics_frame
	return false


func _keys_are(tutorial: Node, expected: Array) -> bool:
	var actual: Array = tutorial.call(&"key_texts")
	if actual.size() != expected.size():
		return false
	for i in actual.size():
		if String(actual[i]) != String(expected[i]):
			return false
	return true


func _aim_at_door(u, player: Node, level: Node) -> bool:
	var doors: Array = level.call(&"members", &"door")
	if doors.is_empty():
		return false
	var door: Node3D = doors[0] as Node3D
	var cell: Vector2i = door.get_meta(&"cell") as Vector2i
	var door_center := Vector3(cell.x * 3.0 + 1.5, 0.0, cell.y * 3.0 + 1.5)
	for offset: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var neighbor: Vector2i = cell + offset
		if "#=WDRBS".contains(String(level.call(&"map_char", neighbor))):
			continue
		var neighbor_center := Vector3(neighbor.x * 3.0 + 1.5, 0.0, neighbor.y * 3.0 + 1.5)
		var direction := (door_center - neighbor_center).normalized()
		player.global_position = neighbor_center + direction * 1.0
		player.rotation.y = atan2(-direction.x, -direction.z)
		var head: Node3D = player.get_node("Head") as Node3D
		head.rotation.x = 0.0
		player.set(&"velocity", Vector3.ZERO)
		await u.frames(3)
		if player.call(&"interact_target") == door:
			return true
	return false
