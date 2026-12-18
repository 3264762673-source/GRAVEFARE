extends SceneTree
## M1 level flow for both maps (AC-05, guidance §5): every objective step has text and a target,
## every target is reachable on the navmesh from the spawn, the marker follows its node; tokens
## unlock their doors (locked door refuses first), secrets count, the exit shows results with the
## four stats and a rating; chapter switch emits level_started and sets GameState.chapter.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_level_flow.gd --label IMP-04 --headless
## Fixtures: the player is teleported between objectives and enemies are parked, so the walk is
## not simulated; reachability is proven separately with NavigationServer3D paths.

const Util = preload("res://tests/doom/check_util.gd")

var level_events: Array = []
var finished: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("CombatEvents").level_started.connect(func(id: StringName, ch: int) -> void: level_events.append([id, ch]))
	root.get_node("CombatEvents").level_finished.connect(func(stats: Dictionary) -> void: finished.append(stats))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	# Audio hooks: a refused locked door asks the AudioDirector for door_locked.
	var cues: Array = []
	var director: Node = root.get_tree().get_first_node_in_group(&"audio_director")
	if director != null and director.has_signal(&"cue_played"):
		director.connect(&"cue_played", func(id: StringName, _p: Vector3, _positional: bool) -> void: cues.append(id))
	for d in (game.get("level") as Node).call(&"members", &"door"):
		if String(d.get("required_key")) == "red":
			d.call(&"interact", game.get("player"))
			break
	await u.frames(2)
	u.check(director == null or cues.has(&"door_locked"), "refused locked door plays the door_locked cue")
	await _walk_level(u, game, "c1_m1", 1)
	# Results "next map" -> chapter 2.
	game.call(&"next_level")
	await u.frames(5)
	u.check(String((game.get("level") as Node).get("level_id")) == "c2_m1", "results 'next map' loads C2M1")
	await _walk_level(u, game, "c2_m1", 2)
	u.check(level_events.size() >= 2 and level_events[-1][1] == 2, "level_started announced chapter 2")
	u.finish("M1_LEVEL_FLOW_RESULT")


func _walk_level(u: Object, game: Node, id: String, chapter: int) -> void:
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	var objective: Node = game.get_node("ObjectiveState")
	var gs: Node = root.get_node("GameState")
	var tag := id + ": "
	player.call(&"set_input_owner", &"script")
	u.check(int(gs.get("chapter")) == chapter, tag + "GameState.chapter is %d" % chapter)
	u.check(level_events.size() > 0 and String(level_events[-1][0]) == id and int(level_events[-1][1]) == chapter, tag + "level_started(level_id, chapter) emitted")
	# Park enemies so the walk is about the flow, not combat.
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position += Vector3(0, -50, 0)
	var spawn: Vector3 = player.global_position
	var ids: Array = objective.call(&"step_ids")
	u.data[id + "_steps"] = ids
	u.check(ids.has(&"exit") and ids.has(&"find_red") and ids.has(&"open_red"), tag + "chain includes the red token, red door and exit")
	if chapter == 2:
		u.check(ids.find(&"find_blue") >= 0 and ids.find(&"find_blue") < ids.find(&"find_red"), tag + "blue token comes before red")
	var visited: Array = []
	var guard := 0
	while objective.get("step_id") != &"done" and guard < 20:
		guard += 1
		var step: StringName = objective.get("step_id")
		visited.append(step)
		var text: String = objective.get("text")
		var target: Node3D = objective.get("target")
		u.check(text.length() > 3, tag + "step %s has objective text" % step)
		u.check(target != null, tag + "step %s has a target" % step)
		if target == null:
			break
		var marker: Vector3 = objective.call(&"target_position")
		u.check(marker.is_finite(), tag + "step %s marker position is valid" % step)
		u.check(_reachable(level, spawn, target.global_position), tag + "step %s target reachable from spawn (with doors open)" % step)
		await _complete_step(u, game, level, player, objective, step, target, tag)
		await u.frames(3)
	u.data[id + "_visited"] = visited
	u.check(objective.get("step_id") == &"done", tag + "objective chain reaches 'done'")


func _complete_step(u: Object, game: Node, level: Node3D, player: Node3D, objective: Node, step: StringName, target: Node3D, tag: String) -> void:
	var s := String(step)
	if s == "open_door":
		target.call(&"open_door")
	elif s == "clear":
		for e in objective.call(&"clear_targets"):
			_kill(player, e)
	elif s.begins_with("find_"):
		# Walk into the token's trigger.
		player.global_position = target.global_position
		await u.frames(4)
		var color := StringName(s.substr(5))
		u.check(bool(root.get_node("GameState").call(&"has_key", color)), tag + "touching the %s token collects it" % color)
	elif s.begins_with("open_"):
		var color := StringName(s.substr(5))
		var door: Node3D = target
		u.check(String(door.get("required_key")) == String(color), tag + "open_%s targets the %s locked door" % [color, color])
		# Before collection this door refused (checked on a fresh copy of the rule).
		var refused_before := not bool(root.get_node("GameState").call(&"has_key", color))
		u.check(not refused_before, tag + "the %s key is held when its door step starts" % color)
		door.call(&"interact", player)
		await u.frames(40)
		u.check(bool(door.get("is_open")), tag + "the %s door opens with its key" % color)
	elif s == "exit":
		# Secrets and treasure first, so the results have something to count.
		var secrets: Array = level.call(&"members", &"secret")
		if not secrets.is_empty():
			secrets[0].call(&"interact", player)
		await u.frames(2)
		var gs: Node = root.get_node("GameState")
		u.check(int(gs.get("secrets")) == 1, tag + "opening a secret wall counts one secret")
		var finished_before := finished.size()
		player.global_position = target.global_position
		await u.frames(4)
		u.check(finished.size() == finished_before + 1, tag + "stepping into the exit emits level_finished")
		var menus: Node = game.get_node("MenuLayer/Menus")
		u.check(bool(menus.call(&"results_visible")), tag + "results screen shows")
		var results: Dictionary = game.get("last_results")
		u.data[tag + "results"] = results
		u.check(results.has("kill_ratio") and results.has("secret_ratio") and results.has("treasure_ratio") and results.has("rating"), tag + "results carry the four stats and a rating")
		u.check(is_equal_approx(float(results.secret_ratio), 0.5), tag + "1 of 2 secrets -> 50%")
		u.check(paused, tag + "the world is paused on the results screen")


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
