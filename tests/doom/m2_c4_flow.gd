extends SceneTree
## C4M1 flow (C4-LEVEL): the wasteland floor is reachable from spawn to exit, every objective
## step has text, a target and an off-screen arrow, the red token opens its door, both secret
## walls count, all five treasures count, and the results carry the four ratios and rating.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c4_flow.gd --label C4-LEVEL --headless
## Fixtures: the player is teleported between objectives and enemies are killed through
## CombatRules, so this proves the chain and navigation, not the live walk.

const Util = preload("res://tests/doom/check_util.gd")

var level_events: Array = []
var finished: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("CombatEvents").level_started.connect(
		func(id: StringName, ch: int) -> void: level_events.append([id, ch]))
	root.get_node("CombatEvents").level_finished.connect(
		func(stats: Dictionary) -> void: finished.append(stats))
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"hide_all")
	game.call(&"_on_start_requested", &"root", "res://game/levels/C4M1.tscn")
	await u.frames(6)
	var level: Node3D = game.get("level") as Node3D
	var player: Node3D = game.get("player") as Node3D
	var objective: Node = game.get_node("ObjectiveState")
	var hud: Control = game.get_node("HudLayer/Hud")
	var gs: Node = root.get_node("GameState")
	player.call(&"set_input_owner", &"script")

	u.check(String(level.get("level_id")) == "c4_m1", "C4M1 loads as level c4_m1")
	u.check(int(level.get("chapter")) == 4 and int(gs.get("chapter")) == 4, "C4M1 starts as chapter 4")
	u.check(level_events.size() > 0 and String(level_events[-1][0]) == "c4_m1"
		and int(level_events[-1][1]) == 4, "level_started(c4_m1, 4) is emitted")
	u.check(String(level.get("display_name")) == "废土朋克", "level display name is 废土朋克")
	u.check(is_equal_approx(float(level.get("par_time")), 360.0), "par time is 6:00")
	u.check(String(level.get("next_level_path")) == "", "next level chain is left to the lead")
	u.check((level.get("map_rows") as PackedStringArray).size() == 22
		and String((level.get("map_rows") as PackedStringArray)[0]).length() == 26,
		"map is 26x22 cells")
	var theme: Resource = gs.get("chapter_theme")
	u.check(theme != null and String(theme.get("title")) == "废土朋克", "chapter theme is 废土朋克")
	u.check(hud.call(&"layout_name") == "status_bar", "chapter 4 uses the status-bar HUD")
	u.check(level.call(&"members", &"door").size() == 3, "C4M1 has two normal doors and the red door")
	u.check(level.call(&"members", &"secret").size() == 2, "C4M1 has two secret walls")
	u.check(level.call(&"members", &"treasure").size() == 5, "C4M1 has five treasures")
	u.check(level.call(&"members", &"power_box").size() == 3, "C4M1 has three power cabinets")
	u.check(level.call(&"members", &"enemy").size() == 5, "C4M1 has five enemies")
	u.check(level.call(&"members", &"exit").size() == 1, "C4M1 has one exit elevator")
	_test_enemy_variants(u, level)
	_test_dressing(u, level)
	_test_vista(u, level)
	_test_first_door(u, objective)
	_test_locked_door_refusal(u, level, player, gs)

	# Park the two enemies outside the first hall; the clear step only owns the hall group.
	var clear_targets: Array = objective.call(&"clear_targets")
	u.check(clear_targets.size() == 3, "the clear step owns the three alley/hall enemies")
	for enemy in level.call(&"members", &"enemy"):
		var parked := true
		for target in clear_targets:
			if enemy == target:
				parked = false
		if parked:
			(enemy as Node3D).global_position = Vector3(90, 0, 90)
			(enemy as Node).set(&"target", null)
			(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
	await u.frames(2)
	var spawn: Vector3 = player.global_position
	var visited: Array = []
	var guard := 0
	while objective.get("step_id") != &"done" and guard < 20:
		guard += 1
		var step: StringName = objective.get("step_id")
		visited.append(step)
		var text: String = String(objective.get("text"))
		var target: Node3D = objective.get("target") as Node3D
		u.check(text.length() > 3, "step %s has objective text" % step)
		u.check(target != null, "step %s has a target" % step)
		if target == null:
			break
		var marker: Vector3 = objective.call(&"target_position")
		u.check(marker.is_finite(), "step %s marker position is valid" % step)
		u.check(_reachable(level, spawn, target.global_position),
			"step %s target is reachable from spawn" % step)
		await _check_edge_arrow(u, game, player, step)
		if String(step) == "exit":
			await _collect_secrets(u, level, player, gs)
			await _collect_treasures(u, level, player, gs)
			await _kill_remaining(u, level, player, gs)
		await _complete_step(u, game, level, player, objective, step, target)
		await u.frames(3)
	u.data["visited"] = visited
	u.check(objective.get("step_id") == &"done", "objective chain reaches done")
	u.check(visited == [&"open_door", &"clear", &"find_red", &"open_red", &"exit"],
		"chain order is open_door -> clear -> find_red -> open_red -> exit")
	await u.frames(4)
	u.check(finished.size() == 1, "stepping into the exit emits level_finished once")
	var results: Dictionary = game.get("last_results")
	u.data["results"] = results
	u.check(is_equal_approx(float(results.get("kill_ratio", -1.0)), 1.0), "kill ratio is 100%")
	u.check(is_equal_approx(float(results.get("secret_ratio", -1.0)), 1.0), "secret ratio is 2/2")
	u.check(is_equal_approx(float(results.get("treasure_ratio", -1.0)), 1.0), "treasure ratio is 5/5")
	u.check(is_equal_approx(float(results.get("time_factor", -1.0)), 1.0) and float(results.get("time", 9999.0)) > 0.0,
		"time is measured and under par")
	u.check(String(results.get("rating", "")) == "S", "full collection under par rates S")
	var kill_total: int = int(gs.get("kills_total"))
	u.check(int(results.get("score", 0)) - int(results.get("time_bonus", 0)) == kill_total * 100 + 2 * 1000 + 5 * 500,
		"base score is %d kills x 100 + 2 secrets + 5 treasures" % kill_total)
	u.check(bool((game.get_node("MenuLayer/Menus") as Node).call(&"results_visible")), "results screen shows")
	u.check(paused, "the world pauses on results")
	u.finish("M2_C4_FLOW_RESULT")


func _test_enemy_variants(u: Object, level: Node3D) -> void:
	var scrollers := 0
	var keyboards := 0
	var colossi := 0
	for enemy in level.call(&"members", &"enemy"):
		var scene_path := String((enemy as Node).scene_file_path)
		if scene_path.ends_with("ScrollerC4.tscn"):
			scrollers += 1
			u.check((enemy as Node).find_child("GlitchHead", true, false) != null,
				"%s carries the glitch head" % (enemy as Node).name)
		elif scene_path.ends_with("KeyboardWarrior.tscn"):
			keyboards += 1
			u.check((enemy as Node).find_child("ScreenGlitch", true, false) != null,
				"%s carries the screen glitch" % (enemy as Node).name)
		elif scene_path.ends_with("Colossus.tscn"):
			colossi += 1
			u.check((enemy as Node).find_child("ScreenGlitch", true, false) != null,
				"%s carries the screen glitch" % (enemy as Node).name)
		u.check((enemy as Node).get_node_or_null("SilhouetteFill") != null,
			"%s keeps its silhouette fill" % (enemy as Node).name)
	u.check(scrollers == 2, "two scrollers use the C4 skin")
	u.check(keyboards == 2, "two keyboard warriors are placed")
	u.check(colossi == 1, "one colossus is placed")


func _test_dressing(u: Object, level: Node3D) -> void:
	var actors := level.get_node_or_null("Generated/Actors")
	u.check(actors != null, "generated actors exist")
	if actors == null:
		return
	var null_signs := 0
	var scraps := 0
	var barricades := 0
	var antennas := 0
	for child in actors.get_children():
		var scene_path := String((child as Node).scene_file_path)
		if scene_path.ends_with("PROP-C4-NULL-SIGN.tscn"):
			null_signs += 1
		elif scene_path.ends_with("PROP-C4-SCRAP.tscn"):
			scraps += 1
		elif scene_path.ends_with("PROP-C4-BARRICADE.tscn"):
			barricades += 1
		elif scene_path.ends_with("PROP-C4-ANTENNA.tscn"):
			antennas += 1
	u.check(null_signs == 1, "one NULL sign stands in the courtyard")
	u.check(scraps >= 4, "scrap piles mark the alley and courtyard")
	u.check(barricades == 1, "one scrap barricade gives courtyard cover")
	u.check(antennas == 1, "one antenna rises over the courtyard")
	u.data["dressing"] = {"null_signs": null_signs, "scraps": scraps, "barricades": barricades, "antennas": antennas}


func _test_vista(u: Object, level: Node3D) -> void:
	var tower := level.get_node_or_null("Backdrop/CoolingTower") as Node3D
	u.check(tower != null, "cooling tower stands outside the north wall")
	if tower != null:
		u.check(tower.global_position.z < -20.0, "cooling tower is far enough to read as a backdrop")
		u.check(tower.find_child("BeaconTop", true, false) != null, "cooling tower keeps its beacon marker")
	u.check(level.get_node_or_null("Backdrop/DustSun") is DirectionalLight3D, "courtyard has a dust sun")
	u.check(level.get_node_or_null("Generated/Ceilings/Ceil_16_2") == null, "courtyard ceiling is removed")
	u.check(level.get_node_or_null("Generated/Lights/Light_14_2") == null, "courtyard ceiling lamps are removed")
	u.check(level.get_node_or_null("Generated/Ceilings/Ceil_16_10") != null, "indoor ceilings stay")
	var env := level.get_node_or_null("WorldEnvironment") as WorldEnvironment
	u.check(env != null and env.environment != null and env.environment.fog_enabled, "dust fog is enabled")


func _test_first_door(u: Object, objective: Node) -> void:
	u.check(objective.get("step_id") == &"open_door", "first objective is to open the door")
	var door := objective.get("target") as Node3D
	u.check(door != null and door.is_in_group(&"door"), "first target is a door")
	if door != null:
		u.check(door.get_meta(&"cell", Vector2i(-1, -1)) == Vector2i(8, 19),
			"first door is the spawn-room exit")


func _test_locked_door_refusal(u: Object, level: Node3D, player: Node3D, gs: Node) -> void:
	var red_door: Node3D = null
	for door in level.call(&"members", &"door"):
		if String((door as Node).get(&"required_key")) == "red":
			red_door = door as Node3D
	u.check(red_door != null, "C4M1 has a red locked door")
	if red_door == null:
		return
	u.check(not bool(gs.call(&"has_key", &"red")), "the red token is not held at start")
	red_door.call(&"interact", player)
	u.check(not bool(red_door.get(&"is_open")), "the red door refuses access without the token")


func _complete_step(u: Object, _game: Node, level: Node3D, player: Node3D, objective: Node,
		step: StringName, target: Node3D) -> void:
	var id := String(step)
	if id == "open_door":
		target.call(&"open_door")
	elif id == "clear":
		for enemy in objective.call(&"clear_targets"):
			_kill(player, enemy)
	elif id.begins_with("find_"):
		player.global_position = target.global_position
		await u.frames(4)
		var color := StringName(id.substr(5))
		u.check(bool(root.get_node("GameState").call(&"has_key", color)),
			"touching the %s token collects it" % color)
	elif id.begins_with("open_"):
		var color := StringName(id.substr(5))
		u.check(String(target.get(&"required_key")) == String(color),
			"open_%s targets the %s locked door" % [color, color])
		target.call(&"interact", player)
		await u.frames(40)
		u.check(bool(target.get(&"is_open")), "the red door opens with its token")
	elif id == "exit":
		player.global_position = target.global_position
		await u.frames(6)


func _collect_secrets(u: Object, level: Node3D, player: Node3D, gs: Node) -> void:
	var secrets: Array = level.call(&"members", &"secret")
	u.check(secrets.size() == 2, "both secret walls are present before the exit")
	for i in secrets.size():
		var secret := secrets[i] as Node3D
		secret.call(&"interact", player)
		await u.frames(2)
		u.check(bool(secret.get(&"found")), "secret %d is found" % i)
		u.check(int(gs.get("secrets")) == i + 1, "secret %d increments the secret count" % i)
	u.check(int(gs.get("secrets_total")) == 2, "secret total is two")


func _collect_treasures(u: Object, level: Node3D, player: Node3D, gs: Node) -> void:
	var treasures: Array = level.call(&"members", &"treasure")
	u.check(treasures.size() == 5, "all five treasures exist before the exit")
	for i in treasures.size():
		var coin := treasures[i] as Node3D
		player.global_position = coin.global_position
		await u.frames(4)
		u.check(int(gs.get("treasure")) == i + 1, "treasure %d is collected" % i)
	u.check(int(gs.get("treasure_total")) == 5, "treasure total is five")
	u.check(level.call(&"members", &"treasure").is_empty(), "collected treasures leave the level")


func _kill_remaining(u: Object, level: Node3D, player: Node3D, gs: Node) -> void:
	for enemy in level.call(&"members", &"enemy"):
		if bool((enemy as Node).call(&"is_alive")):
			_kill(player, enemy)
	# D-30: doors opened on the way spring closets; wait for the staggered spawns, then kill them too.
	await u.frames(180)
	for enemy in level.call(&"members", &"enemy"):
		if bool((enemy as Node).call(&"is_alive")):
			_kill(player, enemy)
	u.check(int(gs.get("kills")) == int(gs.get("kills_total")) and int(gs.get("kills")) >= 5, "all enemies, including closet spawns, count as kills")


func _kill(player: Node3D, enemy: Node) -> void:
	if not bool(enemy.call(&"is_alive")):
		return
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", player)
	info.set("target", enemy)
	info.set("damage", 9999.0)
	info.set("distance", 30.0)
	info.set("weapon_id", &"glock17")
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)


func _check_edge_arrow(u: Object, game: Node, player: Node3D, step: StringName) -> void:
	var objective: Node = game.get_node("ObjectiveState")
	var target := objective.get("target") as Node3D
	if target == null:
		return
	var to := target.global_position - player.global_position
	if Vector2(to.x, to.z).length() < 1.0:
		return
	player.rotation.y = atan2(to.x, to.z)
	await u.frames(3)
	var hud: Control = game.get_node("HudLayer/Hud")
	var state: Dictionary = hud.call(&"objective_screen_state")
	u.check(bool(state.get("has_target")), "step %s keeps an objective target on screen" % step)
	u.check(not bool(state.get("on_screen")), "step %s shows an off-screen arrow when facing away" % step)
	u.check(Vector2(state.get("dir", Vector2.ZERO)).length() > 0.5,
		"step %s arrow has a direction" % step)


func _reachable(level: Node3D, from: Vector3, to: Vector3) -> bool:
	var map := level.get_world_3d().navigation_map
	var start := NavigationServer3D.map_get_closest_point(map, from)
	var path := NavigationServer3D.map_get_path(map, start, to, true)
	if path.is_empty():
		return false
	var end: Vector3 = path[path.size() - 1]
	return Vector2(end.x - to.x, end.z - to.z).length() < 1.6
