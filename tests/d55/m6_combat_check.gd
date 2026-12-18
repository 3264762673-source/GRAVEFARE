extends SceneTree
## Collision-walked M6 combat check through the real GameRoot and normal PlayerIntent.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://game/d55/m6_ashen_causeway/D55AshenCauseway.tscn"

var u: Util
var game: Node
var level: Node3D
var mission: Node
var player: Variant
var intent: PlayerIntent
var route: String = "high"
var hits: Array[Dictionary] = []
var pickups: Array[Array] = []
var ranged_attacks: int = 0
var fired_weapons: Array[StringName] = []
var completion: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--d55-route="):
			route = arg.trim_prefix("--d55-route=")
	await u.enter_main(false)
	paused = false
	game = u.game_root()
	# Let the normal menu boot finish before replacing its level in a rendered run.
	if DisplayServer.get_name() != "headless":
		for frame in 480:
			if not bool(game.call(&"boot_loading")):
				break
			await RenderingServer.frame_post_draw
	var bus := root.get_node("CombatEvents")
	bus.connect(&"hit_landed", _on_hit)
	bus.connect(&"pickup_collected", _on_pickup)
	bus.connect(&"enemy_attack", _on_enemy_attack)
	bus.connect(&"weapon_fired", _on_weapon_fired)
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	game.call(&"start_level", load(SCENE), false)
	for i in 360:
		if not bool(game.call(&"boot_loading")):
			break
		await process_frame
	level = game.get(&"level") as Node3D
	mission = level.get_node("Mission")
	player = game.get(&"player")
	player.call(&"set_input_owner", &"script")
	intent = player.intent
	mission.connect(&"completed", func(result: Dictionary) -> void: completion = result)
	if DisplayServer.get_name() != "headless":
		await _wait_frames(20)
		u.data["entry_image"] = await u.screenshot("entry")

	u.check(level.get(&"level_id") == &"d55_ashen_causeway", "real GameRoot starts M6")
	u.check(player.weapons.has_weapon(&"bolter"), "ordinary route begins with the standard bolter")
	if route == "trench":
		await _run_trench()
	else:
		await _run_high()
	# A real PlayerIntent relay interaction creates the checkpoint and opens the breach.
	var relay_a := level.get_node("Interact/TowerARelay") as Node3D
	u.check(await _interact_with(relay_a), "Tower A accepts normal interaction after combat")
	u.check(mission.get(&"checkpoint_id") == &"tower_a", "Tower A records checkpoint A")
	if route == "trench":
		u.check(player.weapons.has_weapon(&"mp133"), "MP-133 remains owned at checkpoint A")
		u.check(
				pickups.any(func(row: Array) -> bool: return row[0] == &"weapon_mp133"),
				"weapon pickup event was emitted"
		)
	game.call(&"continue_from_checkpoint")
	await physics_frame
	u.check(mission.get(&"phase") == &"tower_b", "GameRoot recovery resumes the next objective")
	u.check(
			bool((level.get_node("Gates/GateA/Barrier/Collision") as CollisionShape3D).disabled),
			"checkpoint recovery leaves Gate A open"
	)
	if route == "trench":
		u.check(
				player.weapons.has_weapon(&"mp133"),
				"GameRoot checkpoint recovery preserves the shotgun"
		)

	for point in [
		Vector3(0, 0, -35),
		Vector3(0, 0, -47),
		Vector3(0, 0, -55),
		Vector3(-5, 0, -59),
		Vector3(-5, 0, -72.5),
		Vector3(0, 0, -72.5),
	]:
		u.check(
				await _walk_to(point, "breach"),
				"collision-walked breach segment reaches %s" % point
		)
	await _wait_frames(15)
	var relay_b := level.get_node("Interact/TowerBRelay") as Node3D
	u.check(await _interact_with(relay_b), "Tower B accepts normal interaction")
	u.check(mission.get(&"checkpoint_id") == &"tower_b", "Tower B records checkpoint B")
	game.call(&"continue_from_checkpoint")
	await physics_frame
	u.check(mission.get(&"phase") == &"exit", "GameRoot recovery resumes the real exit objective")
	u.check(
			bool((level.get_node("Gates/GateB/Barrier/Collision") as CollisionShape3D).disabled),
			"checkpoint recovery leaves Gate B open"
	)
	u.check(await _walk_to(Vector3(0, 0, -88), "real exit"), "player walks through the real exit")
	if DisplayServer.get_name() != "headless":
		u.data["exit_image"] = await u.screenshot("exit")
	u.check(not completion.is_empty(), "the real exit completes the mission")
	u.check(StringName(mission.get(&"phase")) == &"done", "completion is latched")
	u.data["route"] = route
	u.data["hits"] = hits
	u.data["pickups"] = pickups
	u.data["ranged_attacks"] = ranged_attacks
	u.data["fired_weapons"] = fired_weapons
	u.data["completion"] = completion
	u.data["checkpoint_recovery"] = "GameRoot.continue_from_checkpoint at A and B"
	u.finish("D55_M6_COMBAT_RESULT")


func _run_high() -> void:
	u.check(
			not player.weapons.has_weapon(&"mp133"),
			"high route starts without the optional MP-133"
	)
	var shotgun: Node = level.get_node("Combat/Shotgun")
	u.check(shotgun.is_inside_tree(), "optional shotgun pickup remains in the trench branch")
	u.check(
			await _walk_to(Vector3(-7, 0, 10), "high approach"),
			"high approach is physically traversed"
	)
	u.check(
			await _walk_to(Vector3(-7, 0, -7), "high deck"),
			"player reaches the collision-backed high deck"
	)
	await _wait_for_guard("DeckSpitter")
	await _wait_frames(125)
	var guard: Node3D = level.get_node("Combat/Actors/DeckSpitter") as Node3D
	ranged_attacks += int(guard.get(&"shots_fired"))
	u.check(ranged_attacks > 0, "the high-lane ranged guard fires during the encounter")
	await _shoot_at(guard, &"bolter", 3)
	u.check(
			hits.any(func(row: Dictionary) -> bool: return row.get("weapon") == &"bolter"),
			"ordinary bolter lands a real enemy hit"
	)
	u.check(shotgun.is_inside_tree(), "the ordinary high route leaves the shotgun pickup untouched")
	u.check(
			not player.weapons.has_weapon(&"mp133"),
			"high route completes its fight without requiring the shotgun"
	)
	u.check(
			await _walk_to(Vector3(-7, 0, -21.5), "high descent"),
			"player descends to the relay terrace on foot"
	)
	u.check(
			await _walk_to(Vector3(-1.5, 0, -25.5), "high relay approach"),
			"high route reaches Tower A"
	)


func _run_trench() -> void:
	var ammo_before: int = player.weapons.reserve_for(&"12x70")
	u.check(
			await _walk_to(Vector3(4, 0, 4.5), "trench entry"),
			"player walks into the lower branch"
	)
	u.check(player.weapons.has_weapon(&"mp133"), "walking through the optional pad acquires MP-133")
	u.check(
			player.weapons.reserve_for(&"12x70") > ammo_before,
			"the compatible 12-gauge pickup actually increases reserve ammunition"
	)
	var ammo_pickup_seen := false
	for row in pickups:
		if row[0] == &"ammo_12x70":
			ammo_pickup_seen = true
	u.check(ammo_pickup_seen, "the real 12-gauge pickup event is observed")
	await _wait_for_guard("FrontBiter")
	u.check(
			await _walk_to(Vector3(4, 0, -0.3), "close trench engagement"),
			"player closes distance on foot"
	)
	var weapon: Node = player.get_node("Weapons")
	u.check(bool(weapon.call(&"select_weapon_id", &"mp133")), "player selects the acquired MP-133")
	await _wait_frames(40)
	var guard: Node3D = level.get_node_or_null("Combat/Actors/FrontBiter") as Node3D
	var guard_alive: bool = guard != null and bool(guard.call(&"is_alive"))
	u.check(guard_alive, "the trench melee enemy is alive for the close fight")
	if guard_alive:
		await _shoot_at(guard, &"mp133", 1)
		u.data["trench_aim_query"] = player.get_node("Weapons").call(&"aim_query")
		u.data["trench_guard_position"] = guard.global_position
		u.data["trench_player_position"] = player.global_position
		u.data["trench_player_pitch"] = player.get(&"pitch")
	var close_shotgun_hit := false
	for row in hits:
		if row.get("weapon") == &"mp133" and float(row.get("distance", 999.0)) <= 3.0:
			close_shotgun_hit = true
	u.check(close_shotgun_hit, "MP-133 lands a real hit at three metres or closer")
	for point in [
		Vector3(4, 0, -14.5),
		Vector3(4, 0, -18.5),
		Vector3(4, 0, -26),
		Vector3(-1.5, 0, -26),
	]:
		u.check(
				await _walk_to(point, "trench return"),
				"trench route climbs the physical return to %s" % point
		)


func _shoot_at(enemy: Node3D, weapon_id: StringName, bursts: int) -> void:
	var weapons: Node = player.get_node("Weapons")
	u.check(
			bool(weapons.call(&"select_weapon_id", weapon_id)),
			"draw requested real weapon %s" % weapon_id
	)
	_face_enemy(enemy)
	await physics_frame
	# The melee guard is closing while the shotgun is readied. Re-aim against its
	# current transform immediately before firing rather than shooting at a stale point.
	_face_enemy(enemy)
	await physics_frame
	if weapon_id == &"mp133":
		u.data["trench_aim_before_fire"] = weapons.call(&"aim_query")
	intent.aim = true
	await physics_frame
	intent.fire = true
	intent.fire_pressed = true
	await physics_frame
	intent.fire_pressed = false
	if weapon_id == &"mp133" and DisplayServer.get_name() != "headless":
		u.data["shot_image"] = await u.screenshot("trench_shot")
	await _wait_frames(maxi(bursts, 1) * 12)
	intent.fire = false
	intent.aim = false
	await physics_frame


func _face_enemy(enemy: Node3D) -> void:
	var aim_point: Vector3 = enemy.global_position + Vector3.UP * 0.9
	var delta: Vector3 = aim_point - (player.call(&"eye_position") as Vector3)
	var flat := Vector2(delta.x, delta.z)
	player.rotation.y = atan2(-delta.x, -delta.z)
	var desired_pitch := atan2(delta.y, flat.length())
	intent.look = Vector2(0.0, float(player.get(&"pitch")) - desired_pitch)


func _wait_for_guard(node_name: String) -> void:
	for i in 90:
		if level.get_node_or_null("Combat/Actors/" + node_name) != null:
			return
		await physics_frame
	u.check(false, "route trigger spawns the expected real enemy " + node_name)


func _wait_frames(count: int) -> void:
	for i in count:
		await physics_frame


func _walk_to(destination: Vector3, label: String) -> bool:
	for frame in 900:
		var offset := Vector2(
				destination.x - player.global_position.x,
				destination.z - player.global_position.z
		)
		if offset.length() <= 0.65:
			intent.move = Vector2.ZERO
			return true
		var direction := Vector3(offset.x, 0, offset.y).normalized()
		player.rotation.y = atan2(-direction.x, -direction.z)
		intent.move = Vector2(0, 1)
		intent.jump = false
		await physics_frame
		if label == "real exit" and StringName(mission.get(&"phase")) == &"done":
			intent.move = Vector2.ZERO
			return true
	intent.move = Vector2.ZERO
	push_warning("M6 route waypoint timed out: " + label)
	return (
			Vector2(
					destination.x - player.global_position.x,
					destination.z - player.global_position.z
			).length()
			<= 0.65
	)


func _interact_with(target: Node3D) -> bool:
	var to_target: Vector3 = target.global_position - player.global_position
	to_target.y = 0
	if to_target.length() > 0.01:
		player.rotation.y = atan2(-to_target.x, -to_target.z)
		await physics_frame
	if player.call(&"interact_target") != target:
		return false
	intent.interact = true
	await physics_frame
	return not bool(target.get(&"active"))


func _on_hit(info: Variant) -> void:
	if info.target != null and level != null and level.is_ancestor_of(info.target):
		hits.append(
				{
					"weapon": info.weapon_id,
					"target": info.target.name,
					"distance": info.distance,
					"damage": info.damage,
				}
		)


func _on_pickup(kind: StringName, amount: int) -> void:
	pickups.append([kind, amount])


func _on_enemy_attack(enemy: Node3D, _attack_id: StringName) -> void:
	if level != null and level.is_ancestor_of(enemy):
		ranged_attacks += 1


func _on_weapon_fired(weapon_id: StringName, _muzzle: Transform3D) -> void:
	fired_weapons.append(weapon_id)
