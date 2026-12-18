extends SceneTree
## Teaching hints (design.md 教学账本): each appears at its moment and only once — execution
## (enemy turns executable), reload, locked door (refused), power cabinet (in view nearby), secret
## wall (standing next to it), close-kill healing (first close kill). Notices queue: a second
## notice does not replace the first before its minimum time.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_level_hints.gd --label IMP-04 --headless
## Fixtures: teleports and direct event emission for the enemy-state hint.

const Util = preload("res://tests/doom/check_util.gd")

var notices: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("GameState").notice.connect(func(k: StringName, _t: String) -> void: notices.append(k))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	# Isolate the legacy one-time hints from the new chapter-1 tutorial through its public skip path.
	game.get_node("TutorialLayer/Tutorial").call(&"skip")
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var hud: Control = game.get_node("HudLayer/Hud")
	var bus: Node = root.get_node("CombatEvents")
	player.call(&"set_input_owner", &"script")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
	# Execution hint from an enemy turning executable.
	var enemy: Node3D = (level.call(&"members", &"enemy") as Array)[0]
	bus.enemy_state_changed.emit(enemy, &"executable")
	bus.enemy_state_changed.emit(enemy, &"executable")
	await u.frames(2)
	u.check(notices.count(&"hint.execute") == 1, "execution hint shows once when an enemy becomes executable")
	# Axe calibration is not the firearm reload hint, even though it shares reload events.
	var weapons: Node = player.get_node("Weapons")
	weapons.call(&"select_slot", 1)
	u.check(bool(weapons.call(&"start_reload")), "axe calibration starts before the firearm hint fixture")
	await u.frames(55)
	u.check(notices.count(&"hint.reload") == 0, "axe calibration does not show the firearm reload hint")
	weapons.call(&"select_slot", 2)
	# Wait out the real weapon-switch recovery before firing and reloading the pistol.
	await u.frames(20)
	# Reload hint on the first reload.
	player.get("intent").set(&"fire_pressed", true)
	await u.frames(5)
	player.get("intent").set(&"reload", true)
	await u.frames(3)
	u.check(notices.count(&"hint.reload") == 1, "reload hint shows on the first reload")
	# Queue: the reload notice must not have replaced the execution notice immediately.
	u.check(String(hud.call(&"current_notice")).contains("处决"), "a second notice queues behind the first instead of replacing it")
	await u.frames(120)
	u.check(String(hud.call(&"current_notice")).contains("换弹"), "the queued notice shows after the minimum time")
	# Locked door: interacting without the key.
	var red_door: Node3D = null
	for d in level.call(&"members", &"door"):
		if String(d.get("required_key")) == "red":
			red_door = d
	red_door.call(&"interact", player)
	await u.frames(2)
	red_door.call(&"interact", player)
	await u.frames(2)
	u.check(notices.count(&"hint.locked") == 1, "locked-door hint shows once on refusal")
	u.check(notices.count(&"door.denied") == 2, "every refusal still reports access denied")
	# Power cabinet in view nearby.
	var box: Node3D = (level.call(&"members", &"power_box") as Array)[0]
	player.global_position = box.global_position + Vector3(0, 0, 4.0)
	var to := box.global_position - player.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(30)
	u.check(notices.count(&"hint.powerbox") == 1, "power cabinet hint when one is in view nearby")
	# Secret wall when standing next to it.
	var secret: Node3D = (level.call(&"members", &"secret") as Array)[0]
	var cell: Vector2i = secret.get_meta(&"cell")
	var open_spot := Vector3.ZERO
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if not "#=W".contains(String(level.call(&"map_char", cell + d))):
			open_spot = Vector3((cell.x + d.x) * 3.0 + 1.5, 0, (cell.y + d.y) * 3.0 + 1.5)
			break
	player.global_position = open_spot
	await u.frames(30)
	u.check(notices.count(&"hint.secret") == 1, "secret wall hint when standing next to it")
	# Close-kill healing hint (raised by the player on the first close kill that heals).
	player.set("health", 50.0)
	enemy.process_mode = Node.PROCESS_MODE_INHERIT
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", player)
	info.set("target", enemy)
	# Exactly the remaining health: overclock gain counts raw damage (see result notes).
	info.set("damage", float(enemy.get("health")))
	info.set("distance", 2.0)
	info.set("weapon_id", &"axe")
	info.set("is_melee", true)
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)
	await u.frames(2)
	u.check(notices.count(&"hint.close_kill") == 1, "close-kill healing hint on the first close kill")
	u.check(notices.count(&"hint.overclock") == 0, "no overclock hint before the gauge is actually full")
	u.data["notices"] = notices
	u.finish("M1_LEVEL_HINTS_RESULT")
