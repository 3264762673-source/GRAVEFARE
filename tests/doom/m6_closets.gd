extends SceneTree
## D-30 monster closets: every chapter has Doom-style hidden packs of all three enemy types that
## only exist after a door opens, a key is taken, a secret wall is pushed or a zone is entered.
##   engine-cli check run --project <game> --script <game>/tests/doom/m6_closets.gd --label D30 --headless

const Util = preload("res://tests/doom/check_util.gd")
const CHAPTERS: Array = ["C1M1", "C2M1", "C3M1", "C4M1"]

var u: Object


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	var gs: Node = root.get_node("GameState")
	var summary: Dictionary = {}
	for chapter in CHAPTERS:
		game.call(&"start_level", load("res://game/levels/%s.tscn" % chapter) as PackedScene)
		await u.frames(8)
		var level: Node3D = game.get("level")
		var player: Node3D = game.get("player")
		player.call(&"set_input_owner", &"script")
		player.set(&"invulnerable", true)
		var closets: Array = get_nodes_in_group(&"closet").filter(func(n: Node) -> bool: return level.is_ancestor_of(n))
		u.check(closets.size() >= 5, "%s has %d closets" % [chapter, closets.size()])
		var enemies_before: int = (level.call(&"members", &"enemy") as Array).size()
		var total_before: int = int(gs.get("kills_total"))
		u.check(total_before == enemies_before, "%s: kills_total counts only the enemies placed at load (%d/%d)" % [chapter, total_before, enemies_before])
		# Hidden: none of the closet packs exist before a trigger.
		for c in closets:
			u.check((c.get("spawned") as Array).is_empty() and not bool(c.get("fired")), "%s/%s starts empty" % [chapter, c.name])
		# Walking around alone does not spring door/key/secret closets.
		await u.frames(10)
		u.check((level.call(&"members", &"enemy") as Array).size() == enemies_before, "%s: no enemy appears before an interaction" % chapter)
		# Composition + trigger kinds.
		var kinds: Dictionary = {}
		var types: Dictionary = {"scroller": 0, "keyboard": 0, "colossus": 0}
		for c in closets:
			kinds[int(c.get("trigger_kind"))] = int(kinds.get(int(c.get("trigger_kind")), 0)) + 1
			for s in (c.get("scenes") as Array):
				var path: String = (s as PackedScene).resource_path
				if path.contains("Scroller"):
					types["scroller"] += 1
				elif path.contains("Keyboard"):
					types["keyboard"] += 1
				elif path.contains("Colossus"):
					types["colossus"] += 1
		u.check(int(types["scroller"]) >= 8 and int(types["keyboard"]) >= 3 and int(types["colossus"]) >= 1, "%s closets hold every enemy type %s" % [chapter, str(types)])
		u.check(kinds.size() >= 2, "%s mixes trigger kinds %s" % [chapter, str(kinds)])
		# Real triggers.
		var expected_new: int = 0
		var sprung_by: Dictionary = {}
		for c in closets:
			var kind: int = int(c.get("trigger_kind"))
			var count: int = mini((c.get("scenes") as Array).size(), (c.get("offsets") as Array).size())
			match kind:
				0:
					var door: Node = _door_at(level, c.get("door_cell"))
					u.check(door != null, "%s/%s: door cell %s exists" % [chapter, c.name, str(c.get("door_cell"))])
					if door != null:
						door.call(&"open_door")
				1:
					root.get_node("CombatEvents").emit_signal(&"pickup_collected", StringName("key_%s" % String(c.get("key_color"))), 1)
				2:
					root.get_node("CombatEvents").emit_signal(&"secret_found", int(c.get("secret_index")))
				4:
					player.global_position = (c as Node3D).global_position
			await u.frames(3)
			u.check(bool(c.get("fired")), "%s/%s springs through its real trigger (kind %d)" % [chapter, c.name, kind])
			sprung_by[kind] = int(sprung_by.get(kind, 0)) + 1
			expected_new += count
		await u.frames(180)
		var enemies_after: int = (level.call(&"members", &"enemy") as Array).size()
		u.check(enemies_after == enemies_before + expected_new, "%s: %d enemies appear (%d)" % [chapter, expected_new, enemies_after - enemies_before])
		u.check(int(gs.get("kills_total")) == total_before + expected_new, "%s: spawns are registered as kills" % chapter)
		var aggro: int = 0
		var clear_floor: int = 0
		var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
		for c in closets:
			for e in (c.get("spawned") as Array):
				if is_instance_valid(e) and e.get("target") == player:
					aggro += 1
			for p: Vector3 in (c.get("spawn_points") as Array):
				var down := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.0, 0), p + Vector3(0, -1.0, 0), 1)
				var open: bool = not space.intersect_ray(down).is_empty()
				for dir in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
					var side := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.0, 0), p + Vector3(0, 1.0, 0) + dir * 0.5, 1)
					if not space.intersect_ray(side).is_empty():
						open = false
				if open:
					clear_floor += 1
				else:
					print("BLOCKED spawn ", chapter, c.name, p)
		u.check(aggro == expected_new, "%s: every closet enemy hunts at once (%d/%d)" % [chapter, aggro, expected_new])
		u.check(clear_floor == expected_new, "%s: every spawn stands on open floor, clear of walls (%d/%d)" % [chapter, clear_floor, expected_new])
		# Single-fire: re-opening does not spawn more.
		for door in get_nodes_in_group(&"door"):
			if level.is_ancestor_of(door) and not bool(door.get("is_open")) and String(door.get("required_key")) == "":
				door.call(&"open_door")
		await u.frames(120)
		u.check((level.call(&"members", &"enemy") as Array).size() == enemies_after, "%s: closets fire only once" % chapter)
		summary[chapter] = {"closets": closets.size(), "new": expected_new, "types": types, "kinds": kinds}
	u.data["summary"] = summary
	await _test_reward(game)
	u.finish("M6_CLOSETS_RESULT")


func _door_at(level: Node, cell: Vector2i) -> Node:
	for door in get_nodes_in_group(&"door"):
		if level.is_ancestor_of(door) and door.get_meta(&"cell", Vector2i(-2, -2)) == cell:
			return door
	return null


## Clearing a whole closet pack drops an ammo box (+ a health pack for 3+ enemies).
func _test_reward(game: Node) -> void:
	game.call(&"start_level", load("res://game/levels/C1M1.tscn") as PackedScene)
	await u.frames(8)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var closet: Node = null
	for c in get_nodes_in_group(&"closet"):
		if level.is_ancestor_of(c) and (c.get("scenes") as Array).size() >= 3 and int(c.get("trigger_kind")) == 0:
			closet = c
			break
	u.check(closet != null, "a 3+ enemy door closet exists in C1M1")
	if closet == null:
		return
	var pickups_before: int = get_nodes_in_group(&"pickup").size()
	closet.call(&"spring", player)
	await u.frames(120)
	var killer: Object = load("res://game/core/hit_info.gd").new()
	for e in (closet.get("spawned") as Array):
		if is_instance_valid(e) and bool(e.call(&"is_alive")):
			killer.set("attacker", player)
			killer.set("target", e)
			killer.set("position", (e as Node3D).global_position + Vector3(0, 1.0, 0))
			killer.set("normal", Vector3.UP)
			killer.set("direction", Vector3.FORWARD)
			killer.set("damage", 99999.0)
			killer.set("weapon_id", &"glock17")
			killer.set("distance", 3.0)
			load("res://game/core/combat_rules.gd").call(&"resolve", killer, false, false)
	await u.frames(30)
	u.check(bool(closet.get("rewarded")), "clearing the pack pays the reward once")
	u.check(get_nodes_in_group(&"pickup").size() >= pickups_before + 2, "an ammo box and a health pack were dropped (%d -> %d)" % [pickups_before, get_nodes_in_group(&"pickup").size()])
