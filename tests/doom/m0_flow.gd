extends SceneTree
## Movement, doors and guidance (AC-01, AC-03 HUD part, AC-V1 movement/camera, guidance §5):
## intent-driven movement follows the camera, walls block, a closed door blocks until opened with
## interact, then lets the player through; objective chain open_door -> clear -> find_token with
## text, marker target, off-screen arrow state and navigation reachability; HUD mirrors health,
## ammo "+1" and portrait expression.
##   engine-cli check run --project <game> --script <game>/tests/doom/m0_flow.gd --label IMP-01 --headless
## Fixtures: teleports for setup, and the "clear" stage is completed by fixture kills through
## CombatRules (bypasses aiming; combat itself is covered by m0_combat.gd).

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main()
	var game: Node = u.game_root()
	var player: CharacterBody3D = game.get("player")
	var level: Node3D = game.get("level")
	var objective: Node = game.get_node("ObjectiveState")
	var hud: Control = game.get_node("HudLayer/Hud")
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	# Keep enemies out of the way for the movement part.
	var enemies: Array = level.call(&"members", &"enemy")
	var homes: Array = []
	for e in enemies:
		homes.append((e as Node3D).global_position)
		(e as Node3D).global_position = Vector3(60, 0, 60)
	await u.frames(3)
	var spawn: Vector3 = player.global_position

	# --- Movement follows the camera.
	# Look intent turns the player (positive x turns right = yaw decreases).
	var yaw_before := player.rotation.y
	intent.set(&"look", Vector2(0.5, 0.0))
	await u.frames(2)
	u.check(absf((yaw_before - player.rotation.y) - 0.5) < 0.01, "look intent turns the player right by the requested angle")
	player.rotation.y = 0.7
	await u.frames(1)
	var forward: Vector3 = player.call(&"forward_dir")
	forward.y = 0.0
	forward = forward.normalized()
	var before := player.global_position
	intent.set(&"move", Vector2(0, 1))
	await u.frames(20)
	intent.set(&"move", Vector2.ZERO)
	var moved := player.global_position - before
	moved.y = 0.0
	u.data["moved"] = moved.length()
	u.check(moved.length() > 1.0, "forward intent moves the player")
	u.check(moved.normalized().dot(forward) > 0.95, "movement direction matches the camera facing")

	# --- Walls block: walk north into the start room's north wall (face at z = 3).
	player.global_position = spawn
	player.rotation.y = 0.0
	intent.set(&"move", Vector2(0, 1))
	await u.frames(120)
	intent.set(&"move", Vector2.ZERO)
	u.data["north_wall_z"] = player.global_position.z
	u.check(player.global_position.z > 3.3 and player.global_position.z < 4.0, "the north wall stops the player (z stays above 3.3)")

	# --- Objective stage 1: open the first door.
	u.check(objective.get("step_id") == &"open_door", "first objective is to open the door")
	var door: Node3D = objective.get("target")
	u.check(door != null and door.is_in_group(&"door"), "objective target is a door")
	u.check(String(objective.get("text")).length() > 3, "objective text is not empty")
	await u.frames(2)
	u.check((hud.get_node("%ObjectiveLabel") as Label).text == objective.get("text"), "HUD objective text comes from ObjectiveState")
	var marker_pos: Vector3 = objective.call(&"target_position")
	u.check(marker_pos.distance_to(door.global_position + Vector3(0, 1.6, 0)) < 0.01, "marker position follows the door node")
	# Facing the door: on screen. Facing away: edge arrow state.
	_face(player, door.global_position)
	await u.frames(2)
	var screen: Dictionary = hud.call(&"objective_screen_state")
	u.check(screen.has_target and screen.on_screen, "door marker is on screen when facing it")
	player.rotation.y += PI
	await u.frames(2)
	screen = hud.call(&"objective_screen_state")
	u.check(screen.has_target and not screen.on_screen and Vector2(screen.dir).length() > 0.9, "door off screen -> edge arrow with a direction")
	player.rotation.y -= PI * 0.5
	await u.frames(2)
	screen = hud.call(&"objective_screen_state")
	var cam: Camera3D = player.get_node("Head/Camera")
	var local := cam.global_transform.affine_inverse() * marker_pos
	u.check(not screen.on_screen and signf(Vector2(screen.dir).x) == signf(local.x), "arrow points to the side the door is on")
	u.check(_reachable(level, spawn, door.global_position), "door is reachable on the navigation mesh")

	# --- Closed door blocks; interact opens; the player walks through.
	var door_dir := Vector3(1, 0, 0)
	player.global_position = Vector3(door.global_position.x - 2.4, 0.0, door.global_position.z)
	_face(player, player.global_position + door_dir)
	await u.frames(2)
	intent.set(&"move", Vector2(0, 1))
	await u.frames(60)
	intent.set(&"move", Vector2.ZERO)
	u.data["blocked_x"] = player.global_position.x
	u.check(player.global_position.x < door.global_position.x - 0.3, "closed door blocks the player")
	u.check(bool(door.get("is_open")) == false, "door stays closed until interacted with")
	var prompt_target: Node = player.call(&"interact_target")
	u.check(prompt_target == door, "looking at the door targets it for interaction")
	intent.set(&"interact", true)
	await u.frames(50)
	u.check(bool(door.get("is_open")), "interact opens the door")
	intent.set(&"move", Vector2(0, 1))
	await u.frames(50)
	intent.set(&"move", Vector2.ZERO)
	u.data["through_x"] = player.global_position.x
	u.check(player.global_position.x > door.global_position.x + 1.2, "the player passes through the open door")
	await u.frames(5)

	# --- Objective stage 2: clear the scrollers near the opening rooms.
	for i in enemies.size():
		(enemies[i] as Node3D).global_position = homes[i]
	await u.frames(5)
	u.check(objective.get("step_id") == &"clear", "after the door opens the objective becomes clearing enemies")
	var enemy_target: Node3D = objective.get("target")
	u.check(enemy_target != null and enemy_target.is_in_group(&"enemy"), "clear objective targets the nearest scroller")
	u.check(String(objective.get("text")).contains("剩余"), "clear objective shows the remaining count")
	if enemy_target != null:
		u.check(_reachable(level, player.global_position, enemy_target.global_position), "targeted scroller is reachable")
	var rules: Script = load("res://game/core/combat_rules.gd")
	var clear_set: Array = objective.call(&"clear_targets")
	u.data["clear_set_size"] = clear_set.size()
	u.check(clear_set.size() >= 2, "the hall behind the first door holds several scrollers to clear")
	for e in clear_set:
		if bool(e.call(&"is_alive")):
			var info: Object = load("res://game/core/hit_info.gd").new()
			info.set("attacker", player)
			info.set("target", e)
			info.set("damage", 999.0)
			info.set("distance", 30.0)
			info.set("weapon_id", &"glock17")
			info.set("position", (e as Node3D).global_position + Vector3(0, 1.2, 0))
			rules.call(&"resolve", info, false, false)
	await u.frames(5)
	u.check(objective.get("step_id") == &"find_red", "with the opening rooms clear the objective becomes the red token")
	var token_target: Node3D = objective.get("target")
	u.check(token_target != null, "red token objective has a target anchor")
	if token_target != null:
		u.check(_reachable(level, spawn, token_target.global_position), "red token anchor is reachable from the spawn")
	u.check(String(objective.get("text")).length() > 3, "token objective text is not empty")

	# --- HUD mirrors player state.
	# Let the new kill-face window (D-15: 0.65 s, above pain) elapse so this check still covers pain.
	await u.frames(45)
	var health_label := hud.get_node("%HealthValue") as Label
	player.call(&"take_damage", 25.0, player.global_position + Vector3(2, 0, 0), &"scroller")
	await u.frames(3)
	u.check(health_label.text == str(ceili(float(player.get("health")))), "HUD health shows the player's health")
	var portrait := hud.get_node("%PortraitImage") as TextureRect
	var expr_path := portrait.texture.resource_path if portrait.texture else ""
	u.data["portrait_after_hit"] = expr_path
	u.check(expr_path.ends_with("pain.png"), "a 25-damage hit switches the portrait to the pain face")
	u.check((hud.get_node("%PortraitOverlay") as TextureRect).visible, "health below 80 shows a damage overlay on the portrait")
	var list: Control = hud.get_node("%WeaponList")
	u.check(String(list.call(&"row_text", 0)) == "17" and String(list.call(&"row_chamber_text", 0)) == "+1", "HUD ammo shows 17 +1 at the start")

	# --- Pickups (trigger volumes): a health pack overheals (100 -> 125, cap 150, decays 1/s) and is
	# consumed; an ammo box adds a magazine.
	var pickups: Array = level.call(&"members", &"pickup")
	u.data["pickups"] = pickups.size()
	var health_pack: Node3D = null
	var ammo_box: Node3D = null
	for p in pickups:
		if int(p.get("kind")) == 0 and health_pack == null:
			health_pack = p
		elif int(p.get("kind")) == 1 and ammo_box == null:
			ammo_box = p
	u.check(health_pack != null and ammo_box != null, "C1M1 has health and ammo pickups placed from the map")
	if health_pack != null:
		player.set("health", 100.0)
		player.global_position = health_pack.global_position
		await u.frames(6)
		u.data["health_after_pack"] = player.get("health")
		u.check(absf(float(player.get("health")) - 125.0) < 0.5, "health pack overheals full health to ~125 (cap 150)")
		u.check(not is_instance_valid(health_pack) or health_pack.is_queued_for_deletion(), "collected health pack disappears")
	if ammo_box != null:
		var weapons: Node = player.get_node("Weapons")
		var before_reserve: int = weapons.call(&"reserve_for", &"9x19")
		player.global_position = ammo_box.global_position
		await u.frames(6)
		var after_reserve: int = weapons.call(&"reserve_for", &"9x19")
		u.check(after_reserve - before_reserve == 17, "ammo box adds one Glock magazine (17) to the 9x19 reserve")
		u.check(not is_instance_valid(ammo_box) or ammo_box.is_queued_for_deletion(), "collected ammo box disappears")
	u.finish("M0_FLOW_RESULT")


func _face(player: Node3D, point: Vector3) -> void:
	var to := point - player.global_position
	player.rotation.y = atan2(-to.x, -to.z)


func _reachable(level: Node3D, from: Vector3, to: Vector3) -> bool:
	var map := level.get_world_3d().navigation_map
	var start := NavigationServer3D.map_get_closest_point(map, from)
	var path := NavigationServer3D.map_get_path(map, start, to, true)
	if path.is_empty():
		return false
	var end: Vector3 = path[path.size() - 1]
	return Vector2(end.x - to.x, end.z - to.z).length() < 1.6
