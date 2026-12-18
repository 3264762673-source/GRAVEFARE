extends SceneTree
## C3M1 flow (AC-05, guidance §5, design D-19): the storybook floor loads as chapter 3 with the
## floating HUD, its objective chain runs from the spawn door through the blue and red tokens to
## the exit, every step has text and a reachable target, the HUD marker/edge arrow follow it,
## two secret walls count, five treasures count, and the results carry all four stats and a rating.
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c3_flow.gd --label C3-LEVEL --headless
## Fixtures: the player is teleported between objectives and enemies are parked, so the walk is not
## simulated; reachability is proven with NavigationServer3D paths.

const Util = preload("res://tests/doom/check_util.gd")

var level_events: Array = []
var finished: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.level_started.connect(func(id: StringName, ch: int) -> void: level_events.append([id, ch]))
	bus.level_finished.connect(func(stats: Dictionary) -> void: finished.append(stats))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.call(&"start_level", load("res://game/levels/C3M1.tscn") as PackedScene)
	await u.frames(6)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	var objective: Node = game.get_node("ObjectiveState")
	var hud: Control = game.get_node("HudLayer/Hud")
	var gs: Node = root.get_node("GameState")
	var objective_label: Label = hud.get("objective_label") as Label
	player.set(&"invulnerable", true)
	u.check(StringName(level.get("level_id")) == &"c3_m1", "C3M1 is loaded")
	u.check(int(level.get("chapter")) == 3, "level declares chapter 3")
	u.check(int(gs.get("chapter")) == 3, "GameState.chapter is 3")
	u.check(level_events.size() > 0 and String(level_events[-1][0]) == "c3_m1" and int(level_events[-1][1]) == 3,
		"level_started(c3_m1, 3) emitted")
	u.check(String(level.get("display_name")) == "童话书堡", "display name is 童话书堡")
	u.check(is_equal_approx(float(level.get("par_time")), 360.0), "par time is 6:00 (large chapter floor)")
	u.check(level.get("next_level_path") == "res://game/levels/C4M1.tscn", "next level is chapter 4")
	var map_rows: PackedStringArray = level.get(&"map_rows")
	u.check(map_rows.size() == 19 and map_rows[0].length() == 24,
		"map is 24x19")
	u.check(hud.call(&"layout_name") == "floating", "chapter 3 uses the floating HUD")
	u.check(objective_label.text == String(objective.get("text")), "HUD objective matches the authority text")

	# Chapter modules and the C3-ART props are actually instanced, not just referenced.
	u.check(_first_scene_begins(level, "Generated/Navigation/Floors", "ENV-C3-FLOOR"), "floors use ENV-C3-FLOOR")
	u.check(_first_scene_begins(level, "Generated/Ceilings", "ENV-C3-CEIL"), "ceilings use ENV-C3-CEIL")
	u.check(_first_scene_begins(level, "Generated/Navigation/Walls", "ENV-C3-WALL"), "walls use the C3 wall kit")
	u.check(_decor_count(level, "k") >= 1 and _decor_scene_begins(level, "k", "PROP-C3-MOON-CRT"),
		"the moon CRT landmark is placed")
	u.check(_decor_count(level, "c") >= 2 and _decor_scene_begins(level, "c", "PROP-C3-BANNERS"),
		"banner groups hang from the ceiling")
	u.check(_decor_count(level, "o") >= 2 and _decor_scene_begins(level, "o", "PROP-C3-ALPHABET"),
		"alphabet blocks are placed")
	u.check(_decor_count(level, "4") >= 1 and _decor_scene_begins(level, "4", "PROP-C3-CARROT-PAD"),
		"the carrot token pedestal is placed")
	u.check(_decor_count(level, "5") >= 2 and _decor_scene_begins(level, "5", "PROP-C3-PAPER-DOLL"),
		"paper doll decorations are placed")
	var moon := _decor(level, "k")
	if moon != null:
		var wall_distance := absf(moon.global_position.z - 3.0)
		u.check(wall_distance >= 0.18, "moon screen front clears the wall by >= 0.18 m")

	var enemies: Array = level.call(&"members", &"enemy")
	u.check(enemies.size() >= 10, "C3M1 places a full enemy roster")
	u.check(_enemy_type_count(level, &"keyboard") >= 2, "keyboard warriors are present")
	u.check(_enemy_type_count(level, &"colossus") >= 1, "a traffic colossus is present")
	u.check(level.call(&"members", &"door").size() >= 6, "ordinary and locked doors are placed")
	u.check(level.call(&"members", &"secret").size() == 2, "two secret walls are placed")
	u.check(level.call(&"members", &"treasure").size() == 5, "five treasures are placed")
	u.check(level.call(&"members", &"power_box").size() == 3, "three power cabinets are placed")
	u.check(level.call(&"members", &"exit").size() == 1, "one exit elevator is placed")
	u.check(level.call(&"members", &"key_token").size() == 2, "blue and red tokens are placed")

	# A locked door refuses before its token is held.
	for d in level.call(&"members", &"door"):
		var required := String((d as Node).get("required_key"))
		if required.is_empty():
			continue
		(d as Node).call(&"interact", player)
		await u.frames(1)
		u.check(not bool((d as Node).get("is_open")), "the %s door refuses without its token" % required)
	u.check(int(gs.get("secrets_total")) == 2 and int(gs.get("treasure_total")) == 5,
		"run totals count the two secrets and five treasures")

	# Park enemy AI but leave the objective's clear set in place.
	for e in enemies:
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node).set("target", null)

	var spawn: Vector3 = player.global_position
	var ids: Array = objective.call(&"step_ids")
	u.data["steps"] = ids
	u.check(ids.has(&"exit") and ids.has(&"find_blue") and ids.has(&"open_blue")
		and ids.has(&"find_red") and ids.has(&"open_red"), "chain includes both tokens, both locked doors and the exit")
	u.check(ids.find(&"find_blue") >= 0 and ids.find(&"find_blue") < ids.find(&"open_blue")
		and ids.find(&"open_blue") < ids.find(&"find_red") and ids.find(&"find_red") < ids.find(&"open_red"),
		"blue token/door come before red token/door")

	var visited: Array = []
	var guard := 0
	while objective.get("step_id") != &"done" and guard < 20:
		guard += 1
		var step: StringName = objective.get("step_id")
		visited.append(step)
		var text: String = objective.get("text")
		var target: Node3D = objective.get("target")
		u.check(text.length() > 3, "step %s has objective text" % step)
		u.check(target != null, "step %s has a target" % step)
		if target == null:
			break
		var marker: Vector3 = objective.call(&"target_position")
		u.check(marker.is_finite(), "step %s marker position is valid" % step)
		u.check(_reachable(level, spawn, target.global_position), "step %s target reachable from spawn (doors open)" % step)
		if visited.size() == 1:
			await _check_arrow(u, game, player, hud, objective)
		await _complete_step(u, game, level, player, objective, step, target)
		await u.frames(3)
	u.data["visited"] = visited
	u.check(objective.get("step_id") == &"done", "objective chain reaches 'done'")
	u.check(visited.has(&"find_blue") and visited.has(&"open_blue") and visited.has(&"find_red") and visited.has(&"open_red"),
		"the walk visited both token/door pairs")
	u.check(objective_label.text == String(objective.get("text")), "HUD followed the final objective text")

	# Results: two secrets, all five treasures, all enemies killed, four stats and a rating.
	var results: Dictionary = game.get("last_results")
	u.data["results"] = results
	u.check(finished.size() == 1, "stepping into the exit emits level_finished once")
	u.check(results.has("kill_ratio") and results.has("secret_ratio") and results.has("treasure_ratio")
		and results.has("rating") and results.has("time") and results.has("score"),
		"results carry kills/secrets/treasure/time/rating/score")
	u.check(is_equal_approx(float(results.get("kill_ratio")), 1.0), "all enemies killed -> 100%")
	u.check(is_equal_approx(float(results.get("secret_ratio")), 1.0), "both secret walls -> 100%")
	u.check(is_equal_approx(float(results.get("treasure_ratio")), 1.0), "all five treasures -> 100%")
	u.check(float(results.get("time")) > 0.0 and float(results.get("time")) < 360.0, "run time is measured under par")
	u.check(String(results.get("rating")) == "S", "full collection under par rates S")
	u.check(paused, "the world is paused on the results screen")
	u.check(bool(game.get_node("MenuLayer/Menus").call(&"results_visible")), "results screen shows")
	u.finish("M2_C3_FLOW_RESULT")


func _check_arrow(u: Object, game: Node, player: Node3D, hud: Control, objective: Node) -> void:
	var state: Dictionary = hud.call(&"objective_screen_state")
	u.check(bool(state.get("has_target")), "HUD sees the objective target")
	u.check(bool(state.get("on_screen")), "the first objective is on screen from the spawn")
	# Turn around: the marker must hand over to the screen-edge arrow with a distance.
	var to: Vector3 = objective.call(&"target_position") - player.call(&"eye_position")
	player.rotation.y = atan2(-to.x, -to.z) + PI
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	state = hud.call(&"objective_screen_state")
	var arrow: Control = hud.get_node("%EdgeArrow")
	u.check(not bool(state.get("on_screen")), "turning away moves the objective off screen")
	u.check(bool(arrow.get_meta(&"shown", false)), "off-screen objective shows the edge arrow")
	var dir: Vector2 = arrow.get_meta(&"direction", Vector2.ZERO)
	u.check(dir.length() > 0.9, "edge arrow carries a direction")
	# Face the target again for the rest of the walk.
	player.rotation.y = atan2(-to.x, -to.z)
	await u.frames(2)


func _complete_step(u: Object, game: Node, level: Node3D, player: Node3D, objective: Node, step: StringName, target: Node3D) -> void:
	var s: String = String(step)
	if s == "open_door":
		target.call(&"open_door")
	elif s == "clear":
		for e in objective.call(&"clear_targets"):
			_kill(player, e)
	elif s.begins_with("find_"):
		player.global_position = target.global_position
		await u.frames(4)
		var color := StringName(s.substr(5))
		u.check(bool(root.get_node("GameState").call(&"has_key", color)), "touching the %s token collects it" % color)
	elif s.begins_with("open_"):
		var color := StringName(s.substr(5))
		var door: Node3D = target
		u.check(String(door.get("required_key")) == String(color), "open_%s targets the %s locked door" % [color, color])
		door.call(&"interact", player)
		await u.frames(40)
		u.check(bool(door.get("is_open")), "the %s door opens with its key" % color)
	elif s == "exit":
		await _open_secrets(u, level, player)
		await _collect_treasures(u, level, player)
		# D-30: closets sprung by the opened doors spawn staggered; wait, then kill them too.
		await u.frames(180)
		for e in level.call(&"members", &"enemy"):
			_kill(player, e)
		await u.frames(2)
		player.global_position = target.global_position
		await u.frames(5)


func _open_secrets(u: Object, level: Node3D, player: Node3D) -> void:
	var gs: Node = root.get_node("GameState")
	var secrets: Array = level.call(&"members", &"secret")
	u.check(secrets.size() == 2, "two secret walls are available")
	for secret in secrets:
		secret.call(&"interact", player)
		await u.frames(3)
	u.check(int(gs.get("secrets")) == 2, "opening both secret walls counts two secrets")
	for secret in secrets:
		u.check(bool(secret.get("found")), "secret wall %s reports found" % String((secret as Node).name))


func _collect_treasures(u: Object, level: Node3D, player: Node3D) -> void:
	var gs: Node = root.get_node("GameState")
	var treasures: Array = level.call(&"members", &"treasure")
	u.check(treasures.size() == 5, "five treasures are available")
	for treasure in treasures:
		player.global_position = (treasure as Node3D).global_position
		await u.frames(3)
	u.check(int(gs.get("treasure")) == 5, "collecting all five treasures counts five")


func _kill(player: Node3D, e: Node) -> void:
	if not bool(e.call(&"is_alive")):
		return
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", player)
	info.set("target", e)
	info.set("damage", 9999.0)
	info.set("distance", 30.0)
	info.set("weapon_id", &"glock17")
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)


func _reachable(level: Node3D, from: Vector3, to: Vector3) -> bool:
	var map := level.get_world_3d().navigation_map
	var start := NavigationServer3D.map_get_closest_point(map, from)
	var path := NavigationServer3D.map_get_path(map, start, to, true)
	if path.is_empty():
		return false
	var end: Vector3 = path[path.size() - 1]
	return Vector2(end.x - to.x, end.z - to.z).length() < 1.6


func _decor(level: Node3D, symbol: String) -> Node3D:
	var actors := level.get_node_or_null("Generated/Actors")
	if actors == null:
		return null
	for child in actors.get_children():
		if child is Node3D and str(child.get_meta(&"symbol", "")) == symbol:
			return child as Node3D
	return null


func _decor_count(level: Node3D, symbol: String) -> int:
	var actors := level.get_node_or_null("Generated/Actors")
	if actors == null:
		return 0
	var count := 0
	for child in actors.get_children():
		if str(child.get_meta(&"symbol", "")) == symbol:
			count += 1
	return count


func _decor_scene_begins(level: Node3D, symbol: String, prefix: String) -> bool:
	var node := _decor(level, symbol)
	if node == null:
		return false
	var path := node.scene_file_path
	return path.get_file().begins_with(prefix) or path.contains(prefix)


func _first_scene_begins(level: Node3D, group_path: String, prefix: String) -> bool:
	var holder := level.get_node_or_null(group_path)
	if holder == null or holder.get_child_count() == 0:
		return false
	for child in holder.get_children():
		if not child is Node3D:
			continue
		var path := (child as Node3D).scene_file_path
		if path.contains(prefix):
			return true
	return false


func _enemy_type_count(level: Node3D, id_prefix: StringName) -> int:
	var count := 0
	for e in level.call(&"members", &"enemy"):
		var data: Resource = (e as Node).get("data")
		if data != null and String(data.get("id")).begins_with(String(id_prefix)):
			count += 1
	return count
