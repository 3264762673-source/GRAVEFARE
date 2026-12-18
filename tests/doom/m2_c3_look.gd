extends SceneTree
## Rendered C3M1 captures at 1280x720: spawn, moon hall, red locked door, secret wall, open exit,
## and a real Glock hit in the hall. Run:
##   engine-cli check run --project <game> --script <game>/tests/doom/m2_c3_look.gd --label C3-LEVEL --resolution 1280x720
## The caller copies the PNGs into docs/execution/C3-LEVEL/ and runs ui_art.gd compare.

const Util = preload("res://tests/doom/check_util.gd")

var hits: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("CombatEvents").hit_landed.connect(func(info: Object) -> void: hits.append(info))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.call(&"start_level", load("res://game/levels/C3M1.tscn") as PackedScene)
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	await u.frames(24)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	var gs: Node = root.get_node("GameState")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	u.check(root.size == Vector2i(1280, 720), "rendered at 1280x720")

	# Spawn view (the spawn marker faces the first door).
	await u.frames(8)
	u.data["spawn"] = await u.screenshot("c3_spawn")

	# Moon hall: stand in the hall facing the chapter landmark.
	var moon := _decor(level, "k")
	if moon != null:
		_place_in_front(player, moon, 5.5, 1.8)
		await u.frames(8)
		u.data["moon"] = await u.screenshot("c3_moon_hall")

	# Red locked door from the hall side.
	var red_door: Node3D = _locked_door(level, &"red")
	if red_door != null:
		_place_in_front(player, red_door, 4.2, 1.5)
		await u.frames(6)
		u.data["red_door"] = await u.screenshot("c3_red_door")

	# Secret wall seen from the west library (the wall reads as ordinary books).
	var secret := _first_member(level, &"secret")
	if secret != null:
		player.global_position = secret.global_position + Vector3(0, 0.1, 3.0)
		_look_at(player, secret.global_position + Vector3(0, 1.7, 0))
		await u.frames(6)
		u.data["secret"] = await u.screenshot("c3_secret_wall")

	# Exit elevator, doors open.
	var exit := _first_member(level, &"exit")
	if exit != null:
		gs.call(&"give_key", &"red")
		if red_door != null:
			red_door.call(&"open_door")
		_place_in_front(player, exit, 4.2, 1.7)
		await u.frames(35)
		u.data["exit_open"] = float(exit.get("door_openness"))
		u.data["exit"] = await u.screenshot("c3_exit")
		u.check(float(exit.get("door_openness")) > 0.5, "exit elevator doors are open in the capture")

	# Real fight in the hall: two Scrollers, Glock shot, capture right after the hit.
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position = Vector3(60, 0, 60)
	var scrollers: Array = []
	for e in level.call(&"members", &"enemy"):
		var data: Resource = (e as Node).get("data")
		if data != null and String(data.get("id")).begins_with("scroller"):
			scrollers.append(e)
	if scrollers.size() >= 2:
		player.global_position = Vector3(37.5, 0.1, 16.5)
		player.rotation.y = 0.0
		player.set(&"pitch", 0.0)
		(player.get_node("Head") as Node3D).rotation.x = 0.0
		var one: Node3D = scrollers[0]
		var two: Node3D = scrollers[1]
		one.process_mode = Node.PROCESS_MODE_INHERIT
		two.process_mode = Node.PROCESS_MODE_INHERIT
		one.global_position = Vector3(36.0, 0.05, 10.8)
		two.global_position = Vector3(40.0, 0.05, 11.4)
		one.rotation.y = PI
		two.rotation.y = PI
		for e in [one, two]:
			(e as Node).set("target", player)
			(e as Node).call(&"hear_noise", player.global_position, player)
		await u.frames(10)
		var intent: Object = player.get("intent")
		var before := hits.size()
		for shot in 20:
			_aim_at(player, one.global_position + Vector3(0, 1.2, 0))
			intent.set(&"fire_pressed", true)
			await u.frames(2)
			if hits.size() > before:
				break
		# The starburst lives for two rendered frames; capture without physics waits.
		u.data["combat_hits"] = hits.size() - before
		u.check(hits.size() > before, "the combat capture contains a real hit")
		u.data["combat"] = await u.screenshot("c3_combat")
	u.finish("M2_C3_LOOK_RESULT")


func _decor(level: Node3D, symbol: String) -> Node3D:
	var actors := level.get_node_or_null("Generated/Actors")
	if actors == null:
		return null
	for child in actors.get_children():
		if child is Node3D and str(child.get_meta(&"symbol", "")) == symbol:
			return child as Node3D
	return null


func _first_member(level: Node3D, group: StringName) -> Node3D:
	var members: Array = level.call(&"members", group)
	if members.is_empty():
		return null
	return members[0] as Node3D


func _locked_door(level: Node3D, key: StringName) -> Node3D:
	for d in level.call(&"members", &"door"):
		if StringName((d as Node).get("required_key")) == key:
			return d as Node3D
	return null


func _place_in_front(player: Node3D, target: Node3D, distance: float, look_height: float) -> void:
	var front := -target.global_basis.z
	if front.length_squared() < 0.01:
		front = Vector3.FORWARD
	player.global_position = target.global_position + front.normalized() * distance + Vector3(0, 0.1, 0)
	_look_at(player, target.global_position + Vector3(0, look_height, 0))


func _look_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch


func _aim_at(player: Node3D, point: Vector3) -> void:
	_look_at(player, point)
