extends SceneTree
## D-28 optional rifts: real scene instances, CombatRules kills, wave pause/resume and rewards.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var player: Node3D
var level: Node3D
var arena: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	player = game.get("player")
	player.call(&"set_input_owner", &"script")
	player.set("invulnerable", true)
	level = game.get("level")
	_disable_main_enemies()
	arena = level.get_node("ChallengeArena")
	var portal: Node = level.get_node("ChallengeEntrance")
	u.check(arena != null and portal != null, "C1 has an editable arena and entrance")
	u.check(
			int(arena.get("total_enemies")) == 15,
			"C1 contains fifteen challenge enemies in three waves"
	)
	var kills_budget: int = root.get_node("GameState").get("kills_total")
	var treasure_budget: int = root.get_node("GameState").get("treasure_total")
	var clear_before: int = game.get("objective").call(&"clear_targets").size()
	u.check(
			not bool(arena.call(&"claim_reward", player)),
			"locked cache cannot grant an early reward"
	)
	u.check(
			int(root.get_node("GameState").get("kills_total")) == kills_budget,
			"skipping the rift adds no kill budget"
	)
	u.check(
			int(root.get_node("GameState").get("treasure_total")) == treasure_budget,
			"skipping the rift adds no treasure budget"
	)
	_aim_player_at(portal)
	await u.frames(3)
	portal.set("_time", float(portal.get("hint_delay")) + 0.1)
	portal.call(&"_process", 0.0)
	u.check(
			bool(root.get_node("GameState").call(&"has_seen_hint", &"rift")),
			"looking at the entrance reveals its short hint"
	)
	var target: Node = player.call(&"interact_target")
	u.check(target == portal, "ordinary interaction ray selects the rift portal")
	if target != null:
		target.call(&"interact", player)
	await u.frames(70)
	u.check(bool(arena.get("inside")), "portal enters the challenge")
	u.check(
			String(game.get("objective").get("step_id")) == "rift_wave",
			"HUD objective follows the live rift wave"
	)
	u.check(
			int(root.get_node("GameState").get("kills_total")) == kills_budget + 15,
			"first entry registers the whole challenge once"
	)
	u.check(arena.get("live_enemies").size() == 4, "C1 wave one spawns four real enemies")
	u.check(player.is_on_floor(), "arrival is supported by the arena floor")
	_check_navigation()
	arena.call(&"leave", player)
	u.check(
			arena.get("live_enemies").size() == 4,
			"leaving before a kill preserves the live encounter"
	)
	for enemy in arena.get("live_enemies"):
		u.check(
				enemy.process_mode == Node.PROCESS_MODE_DISABLED,
				"live enemies pause outside the rift"
		)
	arena.call(&"enter", player)
	await _clear_wave()
	var after_first_budget: int = root.get_node("GameState").get("kills_total")
	arena.call(&"leave", player)
	var return_position := player.global_position
	u.check(not bool(arena.get("inside")), "return portal restores the main-level state")
	u.check(
			return_position.distance_to(portal.global_position) < 3.0,
			"return restores a position near the main entrance"
	)
	await u.frames(145)
	u.check(
			arena.get("live_enemies").is_empty() and int(arena.get("wave_index")) == 1,
			"next wave does not advance while the player is away"
	)
	arena.call(&"enter", player)
	await u.frames(130)
	u.check(
			int(root.get_node("GameState").get("kills_total")) == after_first_budget,
			"re-entry does not duplicate the kill budget"
	)
	u.check(arena.get("live_enemies").size() == 4, "wave two resumes after returning")
	await _clear_wave()
	await u.frames(130)
	u.check(arena.get("live_enemies").size() == 7, "wave three spawns the full mixed encounter")
	await _clear_wave()
	await u.frames(130)
	u.check(bool(arena.get("finished")), "third real kill sequence completes the rift")
	u.check(
			String(game.get("objective").get("step_id")) == "rift_cache",
			"HUD objective points to the unlocked cache"
	)
	u.check(arena.get_node("RewardCache").visible, "completion reveals the occult cache")
	u.check(arena.get_node("RewardTreasure").visible, "completion reveals the treasure")
	u.check(
			int(root.get_node("GameState").get("treasure_total")) == treasure_budget + 1,
			"reward registration happens only at completion"
	)
	player.set("health", 50.0)
	var reserve_before: int = player.get("weapons").call(&"reserve_for", &"9x19")
	u.check(bool(arena.call(&"claim_reward", player)), "completed cache grants its reward")
	u.check(float(player.get("health")) == 75.0, "cache restores twenty-five health")
	u.check(
			int(player.get("occult").call(&"level_of", &"garlic_aura")) == 1,
			"cache upgrades the lowest-level occult weapon"
	)
	u.check(
			int(player.get("weapons").call(&"reserve_for", &"9x19")) == reserve_before + 17,
			"cache supplies one real magazine"
	)
	u.check(not bool(arena.call(&"claim_reward", player)), "cache cannot be claimed twice")
	await u.frames(2)
	u.check(
			String(game.get("objective").get("step_id")) == "rift_treasure",
			"HUD objective then points to the treasure"
	)
	player.global_position = arena.get_node("RewardTreasure").global_position
	await u.frames(5)
	u.check(
			int(root.get_node("GameState").get("treasure")) == 1,
			"revealed treasure uses the real collection path"
	)
	u.check(
			game.get("objective").call(&"clear_targets").size() == clear_before,
			"challenge never changes the main clear set"
	)
	arena.call(&"leave", player)
	await u.frames(2)
	u.check(
			String(game.get("objective").get("step_id")) != "rift_treasure",
			"leaving restores the main objective"
	)

	for spec in [
		["res://game/levels/C2M1.tscn", 2, 15, 5],
		["res://game/levels/C3M1.tscn", 3, 18, 5],
		["res://game/levels/C4M1.tscn", 4, 19, 6],
	]:
		game.call(&"start_level", load(spec[0]) as PackedScene, false)
		await u.frames(5)
		level = game.get("level")
		arena = level.get_node("ChallengeArena")
		player = game.get("player")
		player.call(&"set_input_owner", &"script")
		player.set("invulnerable", true)
		_disable_main_enemies()
		var base: int = root.get_node("GameState").get("kills_total")
		u.check(int(arena.get("chapter")) == int(spec[1]), "arena uses its owning chapter")
		u.check(
				int(arena.get("total_enemies")) == int(spec[2]),
				"chapter challenge has the planned enemy budget"
		)
		u.check(
				int(root.get_node("GameState").get("kills_total")) == base,
				"unchosen chapter challenge stays optional"
		)
		arena.call(&"enter", player)
		await u.frames(70)
		u.check(
				arena.get("live_enemies").size() == int(spec[3]),
				"chapter wave one uses its distinct encounter size"
		)
		u.check(
				int(root.get_node("GameState").get("kills_total")) == base + int(spec[2]),
				"chapter entry registers its budget once"
		)
		arena.call(&"leave", player)
	u.finish("M4_RIFTS_RESULT")


func _clear_wave() -> void:
	var bus: Node = root.get_node("CombatEvents")
	var rules: Script = load("res://game/core/combat_rules.gd")
	var info_script: Script = load("res://game/core/hit_info.gd")
	for enemy in arena.get("live_enemies").duplicate():
		var info: RefCounted = info_script.new()
		info.attacker = player
		info.target = enemy
		info.position = enemy.call(&"aim_point")
		info.direction = Vector3.FORWARD
		info.damage = 10000.0
		info.weapon_id = &"axe"
		rules.call(&"resolve", info, false, false)
	await u.frames(3)
	u.check(arena.get("live_enemies").is_empty(), "real CombatRules kills clear the current wave")
	u.check(bus != null, "combat event bus remains available")


func _aim_player_at(portal: Node3D) -> void:
	var front := -portal.global_basis.z
	player.global_position = portal.global_position + front * 2.4
	var direction: Vector3 = (portal.call(&"aim_point") - player.call(&"eye_position")).normalized()
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.set("pitch", asin(clampf(direction.y, -1.0, 1.0)))
	player.get_node("Head").rotation.x = player.get("pitch")


func _disable_main_enemies() -> void:
	for enemy in level.call(&"members", &"enemy"):
		if not (enemy as Node).has_meta(&"challenge_arena"):
			(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _check_navigation() -> void:
	var region := arena.get_node("Navigation") as NavigationRegion3D
	u.check(
			region.navigation_mesh.get_polygon_count() > 0,
			"arena has a real prebaked navigation mesh"
	)
	var map: RID = region.get_navigation_map()
	var from: Vector3 = arena.get_node("SpawnPoints/S3").global_position
	var to: Vector3 = arena.get_node("Arrival").global_position
	var path := NavigationServer3D.map_get_path(map, from, to, true)
	u.check(path.size() >= 2, "spawn and arrival are connected by navigation")
	var clear := path.size() >= 2
	for index in range(path.size() - 1):
		var a: Vector3 = path[index] + Vector3.UP * 0.4
		var b: Vector3 = path[index + 1] + Vector3.UP * 0.4
		var query := PhysicsRayQueryParameters3D.create(a, b, 1)
		if not arena.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			clear = false
	u.check(clear, "navigation path segments do not cross arena cover")
