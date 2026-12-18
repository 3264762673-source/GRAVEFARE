extends SceneTree
## C4M1 rendered evidence (C4-LEVEL): opening, scrap courtyard with the cooling tower, red locked
## door, sliding secret wall, exit elevator and a live fight with glitch heads. 1280x720.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c4_look.gd --label C4-LEVEL --resolution 1280x720

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	game.call(&"_on_start_requested", &"root", "res://game/levels/C4M1.tscn")
	await u.frames(20)
	var level: Node3D = game.get("level") as Node3D
	var player: Node3D = game.get("player") as Node3D
	var objective: Node = game.get_node("ObjectiveState")
	var gs: Node = root.get_node("GameState")
	player.call(&"set_input_owner", &"script")
	var all_enemies: Array = level.call(&"members", &"enemy")
	for enemy in all_enemies:
		(enemy as Node3D).global_position = Vector3(90, 0, 90)
		(enemy as Node).set(&"target", null)
		(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
	await u.frames(3)

	# Opening: the actual spawn and its facing.
	await _place(u, player, level.spawn_transform().origin, level.spawn_transform().basis.get_euler().y, 0.0)
	await u.frames(10)
	u.data["shot_opening"] = await u.screenshot("c4_opening")
	u.check(String(level.get("level_id")) == "c4_m1", "opening shot is C4M1")

	# Courtyard: the open container breach frames the NULL sign and the cooling tower beyond.
	await _place(u, player, Vector3(49.5, 0.0, 18.9), 0.0, 0.06)
	await u.frames(10)
	u.data["shot_vista"] = await u.screenshot("c4_scrapyard_tower")

	# Red locked door, with the objective marker and a held red token.
	gs.call(&"give_key", &"red")
	objective.call(&"_advance_to", 3)
	await _place(u, player, Vector3(55.5, 0.0, 28.5), -PI * 0.5, 0.0)
	await u.frames(10)
	u.data["shot_red_door"] = await u.screenshot("c4_red_door")

	# Exit elevator: the real red door is open and the objective points at the exit.
	var red_door: Node3D = null
	for door in level.call(&"members", &"door"):
		if String((door as Node).get(&"required_key")) == "red":
			red_door = door as Node3D
	u.check(red_door != null, "red door exists for the exit shot")
	if red_door != null:
		red_door.call(&"open_door")
		await u.frames(40)
	objective.call(&"_advance_to", 4)
	await u.frames(10)
	await _place(u, player, Vector3(67.5, 0.0, 54.0), PI, 0.02)
	await u.frames(40)
	u.data["shot_exit"] = await u.screenshot("c4_exit")
	u.data["before_secret"] = {
		"secrets": int(gs.get("secrets")),
		"score": int(gs.get("score")),
		"kills": int(gs.get("kills")),
	}

	# Live fight: C4 scroller plus keyboard warrior, one real shot in flight.
	var scroller: Node3D = null
	var keyboard: Node3D = null
	for enemy in all_enemies:
		if String((enemy as Node).scene_file_path).ends_with("ScrollerC4.tscn") and scroller == null:
			scroller = enemy as Node3D
		elif String((enemy as Node).scene_file_path).ends_with("KeyboardWarrior.tscn") and keyboard == null:
			keyboard = enemy as Node3D
	u.check(scroller != null and keyboard != null, "two enemy types are available for the fight shot")
	if scroller != null and keyboard != null:
		scroller.process_mode = Node.PROCESS_MODE_INHERIT
		keyboard.process_mode = Node.PROCESS_MODE_INHERIT
		scroller.global_position = Vector3(52.5, 0.0, 26.0)
		keyboard.global_position = Vector3(54.5, 0.0, 22.5)
		scroller.set(&"target", null)
		keyboard.set(&"target", null)
		await _place(u, player, Vector3(46.5, 0.0, 25.5), -PI * 0.5, 0.0)
		_aim_at(player, scroller.call(&"aim_point"))
		await u.frames(3)
		u.data["shot_combat_idle"] = await u.screenshot("c4_combat_idle")
		(player.get(&"intent") as Object).set(&"fire_pressed", true)
		await u.frames(1)
		u.data["shot_combat"] = await u.screenshot("c4_combat")

	# Secret wall fully slid open in the alley (kept last so its notice is the only one showing).
	var secrets: Array = level.call(&"members", &"secret")
	var alley_secret: Node3D = null
	for secret in secrets:
		if (secret as Node).get_meta(&"cell", Vector2i(-1, -1)) == Vector2i(8, 14):
			alley_secret = secret as Node3D
	u.check(alley_secret != null, "alley secret exists for the shot")
	if alley_secret != null:
		await _place(u, player, Vector3(29.0, 0.0, 43.5), PI * 0.5, 0.02)
		alley_secret.call(&"interact", player)
		await u.frames(85)
		u.data["shot_secret"] = await u.screenshot("c4_secret_wall")
	u.finish("M2_C4_LOOK_RESULT")


func _place(u: Object, player: Node3D, pos: Vector3, yaw: float, pitch: float) -> void:
	player.global_position = pos
	player.rotation.y = yaw
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
	await u.frames(2)


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
