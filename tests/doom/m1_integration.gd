extends SceneTree
## M1 integration (AC-05, AC-09, AC-12/13): formal power cabinet and exit elevator, decorative
## anchors on both maps, universal ammo boxes, deterministic kill drops, chapter-2 loadout, and
## debris caps/freeze. Presentation/audio wiring lives in m1_integration_presentation.gd.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_integration.gd --label IMP-05 --headless

const Util = preload("res://tests/doom/check_util.gd")

var finished: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("CombatEvents").level_finished.connect(func(stats: Dictionary) -> void: finished.append(stats))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.call(&"set_input_owner", &"script")
	_test_i18n_keys(u)
	_test_decor(u, level, {"n": 4, "k": 1}, "C1M1")
	await u.frames(5)
	_test_navigation(u, level, "C1M1")
	_test_enemy_silhouette(u, level, "C1M1")
	await _test_objective_direction(u, game, player)
	await _test_exit_doors(u, level, player)
	await _test_powerbox(u, level, player)
	# The real trigger ends C1 and pauses; continue through the results "next map" path.
	player.global_position = (level.call(&"members", &"exit")[0] as Node3D).global_position
	await u.frames(8)
	u.check(finished.size() == 1, "C1M1 exit trigger emits level_finished once")
	u.check(paused, "C1M1 results pause the world")
	game.call(&"next_level")
	await u.frames(8)
	level = game.get("level")
	player = game.get("player")
	u.check(String(level.get("level_id")) == "c2_m1" and not paused, "next map loads C2M1")
	await _test_c2_loadout(u, game)
	level = game.get("level")
	player = game.get("player")
	_test_decor(u, level, {"o": 8, "x": 5}, "C2M1")
	var c2_boxes: Array = level.call(&"members", &"power_box")
	u.check(not c2_boxes.is_empty() and String((c2_boxes[0] as Node).get_node("Model").scene_file_path).ends_with("PROP-POWERBOX-C2.tscn"), "C2M1 uses the chapter-2 power cabinet")
	await u.frames(5)
	_test_navigation(u, level, "C2M1")
	_test_enemy_silhouette(u, level, "C2M1")
	await _test_universal_ammo(u, level, player)
	await _test_drops(u, game, level, player)
	u.finish("M1_INTEGRATION_RESULT")


func _test_i18n_keys(u: Object) -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json"))
	u.check(parsed is Dictionary, "localization catalog parses")
	if parsed is Dictionary:
		var messages: Dictionary = parsed.get("messages", {})
		for key in ["objective.clear_direction", "direction.back", "direction.left", "direction.right"]:
			u.check(messages.has(key), "localization has %s" % key)


## Dark-hall readability: every enemy owns a small fill light restricted to the enemy's own
## render layer. It never changes the level light preset or brightens walls.
func _test_enemy_silhouette(u: Object, level: Node3D, tag: String) -> void:
	var enemies: Array = level.call(&"members", &"enemy")
	u.check(not enemies.is_empty(), tag + " has enemies for silhouette checks")
	if enemies.is_empty():
		return
	for e in enemies:
		var enemy := e as Node3D
		var fill := enemy.get_node_or_null("SilhouetteFill") as OmniLight3D
		u.check(fill != null and fill.light_energy > 0.0 and fill.light_cull_mask == 512, "%s: %s has a layer-restricted silhouette fill" % [tag, enemy.name])
		var lit := 0
		for node in enemy.get_node("Model").find_children("*", "GeometryInstance3D", true, false):
			var mesh := node as GeometryInstance3D
			if mesh != null and (mesh.layers & 512) != 0:
				lit += 1
		u.check(lit > 0, "%s: %s model meshes receive the fill layer" % [tag, enemy.name])


## The clear objective names the direction when its target is behind the player.
func _test_objective_direction(u: Object, game: Node, player: Node3D) -> void:
	var objective: Node = game.get_node("ObjectiveState")
	objective.call(&"_advance_to", 1)
	var targets: Array = objective.call(&"clear_targets")
	u.check(not targets.is_empty(), "clear step has live targets")
	if targets.is_empty():
		return
	var focus := targets[0] as Node3D
	for other in targets:
		if other != focus:
			(other as Node3D).global_position = Vector3(90, 0, 90)
	player.global_position = focus.global_position + Vector3(0, 0, -4)
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	var text: String = String(objective.get(&"text"))
	u.data["clear_behind_text"] = text
	u.check(text.contains("剩余") and text.contains("身后"), "clear objective names the direction when the target is behind")
	player.rotation.y = PI
	await u.frames(3)
	var front_text: String = String(objective.get(&"text"))
	u.data["clear_front_text"] = front_text
	u.check(not front_text.contains("身后"), "clear objective drops the direction once the target is in front")


func _test_decor(u: Object, level: Node3D, expected: Dictionary, tag: String) -> void:
	var actors := level.get_node_or_null("Generated/Actors")
	u.check(actors != null, tag + " has generated actors")
	if actors == null:
		return
	var counts: Dictionary = {}
	var variants: Dictionary = {}
	var decor_syms := "nkox"
	for child in actors.get_children():
		if not (child is Node3D):
			continue
		var sym := str(child.get_meta(&"symbol", ""))
		if not decor_syms.contains(sym):
			continue
		counts[sym] = int(counts.get(sym, 0)) + 1
		var node := child as Node3D
		var cell: Vector2i = node.get_meta(&"cell")
		var wall_dir: Vector2i = node.get_meta(&"wall_dir")
		var centre := Vector3(cell.x * 3.0 + 1.5, 0, cell.y * 3.0 + 1.5)
		var flat := Vector3(node.global_position.x - centre.x, 0, node.global_position.z - centre.z)
		var expected_offset := 1.5 if sym == "n" else 0.95
		u.check(is_equal_approx(flat.length(), expected_offset), "%s: %s decor is against the cell wall (offset %.2f)" % [tag, sym, flat.length()])
		u.check(flat.normalized().dot(Vector3(wall_dir.x, 0, wall_dir.y)) > 0.98, "%s: %s decor faces the room from its wall" % [tag, sym])
		if sym == "n":
			var visible := ""
			for name in ["Hot", "Follow", "Like"]:
				var part := node.get_node_or_null("Sign/Model/" + name) as Node3D
				if part != null and part.visible:
					visible = name
			u.check(visible != "", tag + ": neon sign shows one variant")
			u.check(visible == String(node.call(&"visible_variant")), tag + ": neon sign applies its saved variant")
			var seen: Array = variants.get("n", [])
			if not seen.has(visible):
				seen.append(visible)
			variants["n"] = seen
		elif sym == "x":
			var visible := ""
			for name in ["FallenRack", "DrivePile", "CablePile"]:
				var part := node.get_node_or_null("Parts/Model/" + name) as Node3D
				if part != null and part.visible:
					visible = name
			u.check(visible != "", tag + ": server debris shows one variant")
			u.check(visible == String(node.call(&"visible_variant")), tag + ": server debris applies its saved variant")
			var seen: Array = variants.get("x", [])
			if not seen.has(visible):
				seen.append(visible)
			variants["x"] = seen
	for key in expected:
		u.check(int(counts.get(key, 0)) == int(expected[key]), "%s: %s decor count %d" % [tag, key, int(expected[key])])
	u.data[tag + "_variants"] = variants
	if expected.has("n"):
		u.check((variants.get("n", []) as Array).size() == 3, tag + ": neon signs rotate Hot/Follow/Like")
	if expected.has("x"):
		u.check((variants.get("x", []) as Array).size() == 3, tag + ": server parts rotate all three variants")
	# Doors and pickups keep a clear approach.
	for door in level.call(&"members", &"door"):
		for child in actors.get_children():
			if not (child is Node3D) or not decor_syms.contains(str(child.get_meta(&"symbol", ""))):
				continue
			var d := Vector2((child as Node3D).global_position.x - (door as Node3D).global_position.x, (child as Node3D).global_position.z - (door as Node3D).global_position.z).length()
			u.check(d > 1.0, "%s: decor %s keeps clear of door %s" % [tag, child.name, door.name])
	for pickup in level.call(&"members", &"pickup"):
		for child in actors.get_children():
			if not (child is Node3D) or not decor_syms.contains(str(child.get_meta(&"symbol", ""))):
				continue
			var d := Vector2((child as Node3D).global_position.x - (pickup as Node3D).global_position.x, (child as Node3D).global_position.z - (pickup as Node3D).global_position.z).length()
			u.check(d > 0.8, "%s: decor %s keeps clear of pickup %s" % [tag, child.name, pickup.name])


func _test_navigation(u: Object, level: Node3D, tag: String) -> void:
	var spawn: Vector3 = level.call(&"spawn_transform").origin
	var exits: Array = level.call(&"members", &"exit")
	u.check(not exits.is_empty(), tag + " has an exit")
	if exits.is_empty():
		return
	var exit := exits[0] as Node3D
	var target: Vector3 = exit.call(&"aim_point")
	var map := level.get_world_3d().navigation_map
	var start := NavigationServer3D.map_get_closest_point(map, spawn)
	var path := NavigationServer3D.map_get_path(map, start, target, true)
	u.check(not path.is_empty(), tag + " navmesh routes spawn to exit with decorations")
	if not path.is_empty():
		var end: Vector3 = path[path.size() - 1]
		u.check(Vector2(end.x - target.x, end.z - target.z).length() < 2.0, tag + " nav path reaches the exit marker")
	u.check(target.distance_to(exit.global_position + Vector3(0, 3.5, 0)) < 3.0, tag + " exit aim point uses MarkerAnchor")


func _test_exit_doors(u: Object, level: Node3D, player: Node3D) -> void:
	var exits: Array = level.call(&"members", &"exit")
	if exits.is_empty():
		u.check(false, "C1M1 has an exit elevator")
		return
	var exit := exits[0] as Node3D
	u.check(exit.get_node_or_null("Model/Model/Shell") != null, "exit elevator uses PROP-EXIT-ELEVATOR")
	u.check(exit.get_node_or_null("Model/ExitTrigger") != null and exit.get_node_or_null("Model/MarkerAnchor") != null, "exit keeps ExitTrigger and MarkerAnchor")
	var door_l := exit.get_node_or_null("Model/Model/DoorL") as Node3D
	var door_r := exit.get_node_or_null("Model/Model/DoorR") as Node3D
	u.check(door_l != null and door_r != null, "exit has both sliding doors")
	if door_l == null or door_r == null:
		return
	var closed_l := door_l.position.x
	var closed_r := door_r.position.x
	player.global_position = exit.global_position + exit.global_basis * Vector3(0, 0.1, -3.1)
	await u.frames(30)
	u.check(bool(exit.get(&"doors_open")), "exit doors open as the player approaches")
	u.check(absf(door_l.position.x - closed_l) > 0.6 and absf(door_r.position.x - closed_r) > 0.6, "both doors slide about 0.68 m along X")
	player.global_position = exit.global_position + exit.global_basis * Vector3(0, 0.1, 20.0)
	await u.frames(45)
	u.check(not bool(exit.get(&"doors_open")) and float(exit.get(&"door_openness")) < 0.05, "exit doors close after the player leaves")


func _test_powerbox(u: Object, level: Node3D, player: Node3D) -> void:
	var boxes: Array = level.call(&"members", &"power_box")
	u.check(boxes.size() == 3, "C1M1 has three power cabinets")
	if boxes.is_empty():
		return
	var box := boxes[0] as Node3D
	u.check(box.get_node_or_null("Model/Intact/Body") != null and box.get_node_or_null("Model/Broken/Stump") != null, "cabinet uses PROP-POWERBOX intact/broken states")
	u.check(not box.has_method(&"_bridge_on_fired") and not box.has_method(&"_router_reaches_me"), "temporary bullet bridge is removed")
	var arc := box.get_node_or_null("Model/Intact/SparkArc") as GeometryInstance3D
	var seen_visible := false
	var seen_hidden := false
	u.check(arc != null, "cabinet has SparkArc")
	if arc != null:
		for i in 30:
			seen_visible = seen_visible or arc.visible
			seen_hidden = seen_hidden or not arc.visible
			await u.frames(1)
		u.check(seen_visible and seen_hidden, "SparkArc flickers on the intact cabinet")
	for enemy in level.call(&"members", &"enemy"):
		(enemy as Node3D).global_position = Vector3(90, 0, 90)
		(enemy as Node).set(&"target", null)
	var forward := Vector3(0, 0, -1)
	player.global_position = box.global_position - forward * 3.4
	player.rotation.y = 0.0
	await u.frames(3)
	_aim_at(player, box.global_position + Vector3(0, 0.9, 0))
	var intent: Object = player.get(&"intent")
	for shot in 3:
		if bool(box.get(&"is_exploded")):
			break
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	await u.frames(3)
	u.check(bool(box.get(&"is_exploded")), "real Glock rays detonate the cabinet without the bridge")
	var debris := get_nodes_in_group(&"debris")
	u.check(debris.size() == 4, "cabinet spawns four debris bodies")
	u.check(debris.size() <= int(box.get(&"max_debris_bodies")), "debris stays under the cap")
	var template: Node = debris[0] if not debris.is_empty() else null
	if template != null:
		u.check(int(template.get(&"collision_layer")) == 32 and int(template.get(&"collision_mask")) == 1, "debris is on layer 6 and collides with the world only")
		u.check((template as RigidBody3D).linear_velocity.length() > 0.5, "debris flies away from the blast")
	await u.frames(180)
	var frozen := 0
	for body in debris:
		if is_instance_valid(body) and bool(body.get(&"freeze")):
			frozen += 1
	u.check(frozen >= 2, "debris freezes after coming to rest")


func _test_c2_loadout(u: Object, game: Node) -> void:
	var player: Node3D = game.get("player")
	var weapons: Node = player.get(&"weapons")
	u.check(bool(weapons.call(&"has_weapon", &"ak74n")) and bool(weapons.call(&"has_weapon", &"mp133")), "C2M1 grants AK-74N and MP-133 at entry")
	u.check(bool(weapons.call(&"has_weapon", &"glock17")) and bool(weapons.call(&"has_weapon", &"axe")), "C2M1 still keeps Glock and axe")
	game.call(&"restart_level")
	await u.frames(8)
	player = game.get("player")
	weapons = player.get(&"weapons")
	u.check(bool(weapons.call(&"has_weapon", &"ak74n")) and bool(weapons.call(&"has_weapon", &"mp133")), "C2M1 restart grants both extra weapons again")


func _test_universal_ammo(u: Object, level: Node3D, player: Node3D) -> void:
	var weapons: Node = player.get(&"weapons")
	weapons.call(&"select_slot", 4, true)
	weapons.set(&"reserve", {&"9x19": 0, &"5.45x39": 0, &"12x70": 0})
	var boxes: Array = level.call(&"members", &"pickup").filter(func(p: Node) -> bool: return p.has_method(&"try_collect") and int(p.get(&"kind")) == 1 and int(p.get(&"amount")) == 0)
	u.check(not boxes.is_empty(), "C2M1 map ammo boxes are universal")
	if boxes.is_empty():
		return
	var box: Node = boxes[0]
	u.check(bool(box.call(&"try_collect", player)), "universal box is consumed when it adds ammo")
	await u.frames(2)
	u.check(int(weapons.call(&"reserve_for", &"5.45x39")) == 30, "universal box gives the held AK one full magazine")
	u.check(int(weapons.call(&"reserve_for", &"12x70")) == 2, "universal box gives MP-133 a third of a magazine")
	u.check(int(weapons.call(&"reserve_for", &"9x19")) == 6, "universal box gives Glock a third of a magazine")
	# A full set of pools leaves the next box on the floor.
	var more: Array = level.call(&"members", &"pickup").filter(func(p: Node) -> bool: return p.has_method(&"try_collect") and int(p.get(&"kind")) == 1 and int(p.get(&"amount")) == 0)
	if more.is_empty():
		return
	# D-29: chapter 2 also carries the revolver, so its caliber pool must be full as well.
	weapons.set(&"reserve", {&"9x19": 120, &"5.45x39": 180, &"12x70": 32, &".357": 36})
	var full_box: Node = more[0]
	u.check(not bool(full_box.call(&"try_collect", player)), "universal box stays when every pool is full")
	u.check(is_instance_valid(full_box) and not full_box.is_queued_for_deletion(), "unused ammo box is not consumed")


func _test_drops(u: Object, _game: Node, level: Node3D, player: Node3D) -> void:
	var enemies: Array = level.call(&"members", &"enemy")
	u.check(enemies.size() >= 3, "C2M1 has enemies for drop checks")
	if enemies.size() < 3:
		return
	for i in enemies.size():
		var e := enemies[i] as Node3D
		if i >= 2:
			e.process_mode = Node.PROCESS_MODE_DISABLED
			e.global_position = Vector3(90, 0, 90)
	# Firearm kill: AK half-magazine of 5.45.
	var gun_enemy := enemies[0] as Node3D
	gun_enemy.set(&"ammo_drop_chance", 1.0)
	var before := _pickup_ids(level)
	_kill(player, gun_enemy, &"ak74n", false)
	await u.frames(4)
	var gun_drops: Array = _new_pickups(level, before)
	u.data["gun_drop"] = _describe_drops(gun_drops)
	u.check(gun_drops.size() == 1 and StringName(gun_drops[0].get(&"caliber")) == &"5.45x39" and int(gun_drops[0].get(&"amount")) == 15, "AK kill drops a 5.45x39 half-magazine")
	u.check(String((gun_drops[0] as Node).get_node("Model").scene_file_path).ends_with("PICK-AMMO-545.tscn"), "5.45 drop uses PICK-AMMO-545")
	# Melee/kick/explosion fallback: 9x19.
	var kick_enemy := enemies[1] as Node3D
	kick_enemy.process_mode = Node.PROCESS_MODE_INHERIT
	kick_enemy.global_position = player.global_position + Vector3(1.5, 0, 0)
	kick_enemy.set(&"ammo_drop_chance", 1.0)
	before = _pickup_ids(level)
	_kill(player, kick_enemy, &"kick", true)
	await u.frames(4)
	var kick_drops: Array = _new_pickups(level, before)
	u.data["kick_drop"] = _describe_drops(kick_drops)
	u.check(kick_drops.size() == 1 and StringName(kick_drops[0].get(&"caliber")) == &"9x19" and int(kick_drops[0].get(&"amount")) == 8, "kick kill falls back to a 9x19 drop")
	u.check(String((kick_drops[0] as Node).get_node("Model").scene_file_path).ends_with("PICK-AMMO-9.tscn"), "9x19 drop uses PICK-AMMO-9")
	await u.frames(120)
	u.check(is_instance_valid(gun_drops[0]) and not gun_drops[0].is_queued_for_deletion(), "ammo drops do not expire")


func _pickup_ids(level: Node3D) -> Dictionary:
	var ids := {}
	for p in level.call(&"members", &"pickup"):
		ids[(p as Node).get_instance_id()] = true
	return ids


func _new_pickups(level: Node3D, before: Dictionary) -> Array:
	var result: Array = []
	for p in level.call(&"members", &"pickup"):
		if not before.has((p as Node).get_instance_id()):
			result.append(p)
	return result


func _describe_drops(drops: Array) -> Array:
	var out: Array = []
	for d in drops:
		out.append({"caliber": String(d.get(&"caliber")), "amount": int(d.get(&"amount")), "pos": str((d as Node3D).global_position)})
	return out


func _kill(player: Node3D, enemy: Node3D, weapon_id: StringName, melee: bool) -> void:
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", player)
	info.set("target", enemy)
	info.set("damage", 9999.0)
	info.set("distance", 1.5)
	info.set("direction", Vector3.FORWARD)
	info.set("weapon_id", weapon_id)
	info.set("is_melee", melee)
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)


func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
