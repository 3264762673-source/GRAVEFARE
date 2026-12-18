extends SceneTree
## TUT-01: the six-step card only advances from the action it names. Movement/look reads real
## change, the door reads door_opened, the fire step needs real aim plus a shot, reload waits for
## the same weapon's reload_finished (start, cancel and other weapons do not count), melee/kick
## distinguish a whiff from a real hit, and overclock reads its real event. Also covers first C1,
## death/restart, menu replay, skip, completion, chapter switch and a live main objective.
##   engine-cli check run --project <game> --script <game>/tests/doom/m3_tutorial01_flow.gd --label TUT-01 --headless

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(true)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	var tutorial: Node = game.get_node("TutorialLayer/Tutorial")
	var objective: Node = game.get_node("ObjectiveState")
	var hud: Control = game.get_node("HudLayer/Hud")
	var bus: Node = root.get_node("CombatEvents")
	var player: Node = game.get("player")
	var level: Node = game.get("level")

	# First C1: the card starts on movement while the authoritative objective is already live.
	u.check(bool(tutorial.call(&"is_active")), "first C1 starts the tutorial")
	u.check(tutorial.call(&"step_id") == &"move", "tutorial starts on movement")
	u.check(not String(objective.get("text")).is_empty(), "first objective has text at spawn")
	var objective_state: Dictionary = hud.call(&"objective_screen_state")
	u.check(bool(objective_state.get("has_target")), "first objective has a world target at spawn")
	var objective_dir: Vector2 = objective_state.get("dir", Vector2.ZERO)
	u.check(bool(objective_state.get("on_screen")) or objective_dir.length() > 0.9,
		"first objective has an on-screen marker or a direction at spawn")
	var objective_label: Label = hud.get_node("%ObjectiveLabel") as Label
	u.check(objective_label.is_visible_in_tree() and not objective_label.text.is_empty(),
		"first objective is visible in the HUD at spawn")
	game.call(&"open_main_menu")
	await u.frames(4)
	var menu_tutorial: Button = menus.call(&"tutorial_button") as Button
	u.check(menu_tutorial != null and menu_tutorial.is_visible_in_tree(), "main menu exposes the tutorial entry")
	menus.call(&"choose_and_start", &"root")
	await u.frames(8)
	player = game.get(&"player")
	level = game.get(&"level")
	u.check(bool(tutorial.call(&"is_active")) and tutorial.call(&"step_id") == &"move",
		"first C1 restarts from the menu at step 1")

	# Death hides the unfinished card; restarting C1 teaches from step 1 again.
	game.call(&"_on_player_died", &"scroller")
	await u.frames(2)
	u.check(not bool(tutorial.call(&"is_active")), "death stops the unfinished tutorial")
	u.check(not bool(tutorial.call(&"card_visible")), "death hides the teaching card")
	game.call(&"restart_level")
	await u.frames(8)
	player = game.get(&"player")
	level = game.get(&"level")
	u.check(bool(tutorial.call(&"is_active")), "restart after death teaches again")
	u.check(tutorial.call(&"step_id") == &"move", "restart after death begins at step 1")
	u.check(not String(objective.get("text")).is_empty(), "restart leaves the main objective live")

	# Skip from the real button: the session remembers it and the main objective keeps running.
	var health_before: float = float(player.get("health"))
	var ammo_before: Dictionary = (player.get_node("Weapons").get("magazine") as Dictionary).duplicate()
	var skip: Button = tutorial.call(&"skip_button_node") as Button
	skip.pressed.emit()
	await u.frames(2)
	u.check(not bool(tutorial.call(&"is_active")), "skip button closes the tutorial")
	u.check(bool(tutorial.call(&"skipped")), "skip is recorded for this session")
	u.check(not String(objective.get("text")).is_empty(), "skip leaves a live main objective")
	u.check(is_equal_approx(float(player.get("health")), health_before), "skip does not change health")
	u.check((player.get_node("Weapons").get("magazine") as Dictionary) == ammo_before, "skip does not change ammo")
	await u.frames(50)
	u.check(not bool(tutorial.call(&"card_visible")), "skip card hides after its hold")

	# Menu replay: the game can still teach after the session marked it seen.
	menus.call(&"start_tutorial", &"root")
	await u.frames(8)
	player = game.get(&"player")
	level = game.get(&"level")
	u.check(bool(tutorial.call(&"is_active")), "menu tutorial replay is active")
	u.check(tutorial.call(&"step_id") == &"move", "menu replay starts at step 1")
	u.check(StringName((level as Node).get("level_id")) == &"c1_m1", "menu replay loads chapter 1")

	await _move_to_door(u, tutorial, player)
	u.check(tutorial.call(&"step_id") == &"door", "replay reaches the door step")
	u.check(await _aim_at_door(player, level), "fixture can aim at the first door")
	await _press_interact(u, player)
	u.check(bool(tutorial.call(&"gap_active")), "door success keeps its feedback before the fire step")
	u.check(await _wait_step(tutorial, &"fire"), "door success advances to fire")

	# Fire: a real shot without aim is not the named action while the copy promises aim.
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	u.check(tutorial.call(&"step_id") == &"fire", "shot without aim does not complete fire")
	u.check(String(tutorial.call(&"hint_text")).contains("开镜"), "shot without aim shows the aim recovery")
	u.check(String(tutorial.call(&"goal_text")).contains("开火 ✓"), "fire progress shows the real shot")
	u.check(not String(tutorial.call(&"goal_text")).contains("开镜 ✓"), "fire progress does not claim unearned aim")

	# Real aim locks the camera blend and completes the already-fired half.
	intent.set(&"aim", true)
	await u.frames(20)
	u.check(bool(tutorial.call(&"gap_active")), "real aim completes the shot-plus-aim goal")
	intent.set(&"aim", false)
	u.check(await _wait_step(tutorial, &"reload"), "fire completes into reload")

	# Axe calibration uses the same events but must not satisfy the firearm lesson.
	var weapons: Node = player.get_node("Weapons")
	weapons.call(&"select_slot", 1)
	u.check(bool(weapons.call(&"start_reload")), "axe calibration starts through the real weapon system")
	await u.frames(55)
	u.check(tutorial.call(&"step_id") == &"reload", "axe calibration does not complete the firearm reload lesson")
	u.check(not bool(tutorial.get(&"_reload_busy")), "axe calibration does not arm the firearm lesson")
	weapons.call(&"select_slot", 2)
	await u.frames(2)

	# Reload: start and another weapon's finish do not count; the same weapon's finish does.
	bus.reload_started.emit(&"glock17", false)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"reload", "reload_started alone does not complete reload")
	bus.reload_finished.emit(&"ak74n")
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"reload", "another weapon finishing does not complete reload")
	u.check(String(tutorial.call(&"hint_text")).contains("同一把武器"), "weapon mismatch explains the requirement")
	bus.weapon_fired.emit(&"glock17", Transform3D.IDENTITY)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"reload", "firing during reload does not complete reload")
	u.check(String(tutorial.call(&"hint_text")).contains("换弹中断"), "interrupted reload explains how to retry")
	bus.reload_started.emit(&"glock17", false)
	await u.frames(2)
	bus.melee_swung.emit(&"axe")
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"reload", "a melee swing during reload does not complete reload")
	u.check(String(tutorial.call(&"hint_text")).contains("换弹中断"), "melee interruption explains how to retry")

	# Real reload through the player weapon system: only reload_finished advances.
	u.check(bool(weapons.call(&"start_reload")), "fixture can start a real reload")
	await u.frames(10)
	u.check(tutorial.call(&"step_id") == &"reload", "a real reload in progress does not advance")
	u.check(await _wait_step(tutorial, &"melee", 240), "the same weapon's real reload_finished advances to melee")

	# Melee: a swing is not a hit. Whiff feedback is recoverable and the next real hit advances.
	bus.melee_swung.emit(&"axe")
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"melee", "a swing alone does not complete melee")
	await u.frames(40)
	u.check(String(tutorial.call(&"hint_text")).contains("空挥"), "a whiffed swing explains how to recover")
	bus.kicked.emit(false)
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"melee", "a whiffed kick does not complete melee")
	u.check(String(tutorial.call(&"hint_text")).contains("空踢"), "a whiffed kick explains how to recover")
	var hit: Object = load("res://game/core/hit_info.gd").new()
	hit.set("attacker", player)
	hit.set("is_melee", true)
	bus.hit_landed.emit(hit)
	await u.frames(2)
	u.check(bool(tutorial.call(&"gap_active")), "a real melee hit keeps its feedback")
	u.check(await _wait_step(tutorial, &"overclock"), "a real melee hit advances to overclock")

	# Overclock closes only on its real event; the tutorial grants no charge.
	bus.melee_swung.emit(&"axe")
	await u.frames(2)
	u.check(tutorial.call(&"step_id") == &"overclock", "a late melee swing does not finish overclock")
	bus.overclock_started.emit()
	await u.frames(2)
	u.check(not bool(tutorial.call(&"is_active")), "overclock completion closes the tutorial")
	u.check(bool(tutorial.call(&"finished_once")) and not bool(tutorial.call(&"skipped")),
		"completion is recorded without a skip")
	u.check(not String(objective.get("text")).is_empty(), "completion hands back a live main objective")
	u.check(String(tutorial.call(&"body_text")).contains("主线目标已恢复"), "completion tells the player the main line is back")

	# Completed session: normal C1 entry does not auto-show, chapter 2 never shows it.
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(8)
	u.check(not bool(tutorial.call(&"is_active")), "completed tutorial does not auto-show on C1 re-entry")
	menus.call(&"choose_and_start", &"root", "c2_m1")
	await u.frames(8)
	u.check(not bool(tutorial.call(&"is_active")), "chapter 2 does not show the C1 tutorial")
	u.check(not String(objective.get("text")).is_empty(), "chapter switch leaves a live objective")

	# Menu replay and keyboard T still work after a completed session.
	menus.call(&"start_tutorial", &"sudo")
	await u.frames(8)
	u.check(bool(tutorial.call(&"is_active")) and tutorial.call(&"step_id") == &"move",
		"menu replay after completion starts at step 1")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_T
	key.pressed = true
	Input.parse_input_event(key)
	await u.frames(3)
	u.check(not bool(tutorial.call(&"is_active")), "T skips a replayed tutorial")
	u.check(not String(objective.get("text")).is_empty(), "T skip leaves a live main objective")

	# Localized tutorial copy keeps every placeholder and resolves for every shipped language.
	var defaults := {
		"tutorial.fire.goal": "开镜 {aim} · 开火 {fire}",
		"tutorial.fire.hint.aim": "先按住 {key} 开镜",
		"tutorial.reload.goal": "按 {key} 开始 · 装填完成才算",
		"tutorial.reload.busy": "装填中… 完成才算",
		"tutorial.reload.hint": "换弹中断 · 按 {key} 再试",
		"tutorial.reload.hint.weapon": "同一把武器完成换弹才算",
		"tutorial.reload.overclock": "暴走中免换弹 · 结束后按 {key}",
		"tutorial.melee.goal": "{melee} 挥斧 / {kick} 踢 · 需命中",
		"tutorial.melee.goal.touch": "近战 / 踢 · 靠近敌人命中",
		"tutorial.melee.hint": "空挥 · 靠近敌人再按 {key}",
		"tutorial.melee.hint.kick": "空踢 · 靠近敌人再按 {key}",
		"tutorial.step_done": "✓ 完成：{title}",
	}
	for language: String in ["", "fr", "es"]:
		i18n._receive_language(language)
		for key_name: String in defaults:
			var text := i18n.text(key_name, String(defaults[key_name]), {
				"key": "R", "aim": "○", "fire": "○", "melee": "F", "kick": "Q", "title": "X",
			})
			u.check(not text.is_empty() and not text.contains("{"), "%s resolves for language '%s'" % [key_name, language])
	u.data["objective"] = String(objective.get("text"))
	u.finish("TUT01_FLOW_RESULT")


func _move_to_door(u, tutorial: Node, player: Node) -> void:
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var intent: Object = player.get("intent")
	intent.set(&"move", Vector2(0, 1))
	await u.frames(30)
	player.rotation.y += deg_to_rad(12.0)
	await u.frames(3)
	intent.set(&"move", Vector2.ZERO)
	u.check(await _wait_step(tutorial, &"door"), "movement and look reach the door step")


func _press_interact(u, player: Node) -> void:
	player.call(&"set_input_owner", &"desktop")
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


func _aim_at_door(player: Node, level: Node) -> bool:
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
		await physics_frame
		await physics_frame
		await physics_frame
		if player.call(&"interact_target") == door:
			return true
	return false
