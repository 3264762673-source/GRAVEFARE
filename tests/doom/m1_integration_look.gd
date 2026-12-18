extends SceneTree
## Rendered M1 integration captures. Run once per resolution:
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_integration_look.gd --label IMP-05 --resolution 1280x720
## Shots: both openings, power-cabinet blast/aftermath, open exit, neon sign + like statue,
## C2 office, overclock, keyboard warrior and colossus combat.

const Util = preload("res://tests/doom/check_util.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var suffix := "%dx%d" % [root.size.x, root.size.y]
	await u.enter_main(false)
	var game: Node = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	menus.call(&"choose_and_start", &"root", "c1_m1")
	await u.frames(25)
	var level: Node3D = game.get("level")
	var player: Node3D = game.get("player")
	player.set(&"invulnerable", true)
	u.data["c1"] = await u.screenshot("c1_opening_" + suffix)
	# Neon sign + like statue.
	var statue := _decor(level, "k")
	if statue != null:
		_place_in_front(player, statue, 5.5, 1.7)
		await u.frames(6)
		u.data["statue"] = await u.screenshot("neon_statue_" + suffix)
	# Exit elevator with its doors open.
	var exits: Array = level.call(&"members", &"exit")
	if not exits.is_empty():
		var exit := exits[0] as Node3D
		_place_in_front(player, exit, 3.0, 1.7)
		await u.frames(35)
		u.data["exit_door_open"] = float(exit.get(&"door_openness"))
		u.data["exit"] = await u.screenshot("exit_elevator_" + suffix)
	# Power cabinet: blast frame and settled aftermath.
	var boxes: Array = level.call(&"members", &"power_box")
	if not boxes.is_empty():
		var box := boxes[0] as Node3D
		_place_in_front(player, box, 4.4, 1.0)
		await u.frames(5)
		box.call(&"explode", player)
		await u.frames(1)
		u.data["blast"] = await u.screenshot("powerbox_blast_" + suffix)
		await u.frames(75)
		u.data["after"] = await u.screenshot("powerbox_after_" + suffix)
	# Overclock screen and deployed laser axe.
	player.global_position = level.call(&"spawn_transform").origin
	player.call(&"set_input_owner", &"script")
	player.set(&"overclock", float(player.get(&"balance").get("overclock_max")))
	player.call(&"start_overclock")
	await u.frames(8)
	u.data["overclock"] = await u.screenshot("overclock_" + suffix)
	# Chapter 2 opening, office, and the two new enemies in combat poses.
	menus.call(&"choose_and_start", &"sudo", "c2_m1")
	await u.frames(25)
	level = game.get("level")
	player = game.get("player")
	player.set(&"invulnerable", true)
	u.data["c2"] = await u.screenshot("c2_opening_" + suffix)
	var office := _decor(level, "o")
	if office != null:
		_place_in_front(player, office, 3.8, 1.0)
		await u.frames(6)
		u.data["office"] = await u.screenshot("office_c2_" + suffix)
	var keyboard := _enemy_of(level, &"keyboard")
	var colossus := _enemy_of(level, &"colossus")
	if keyboard != null:
		await _pose_enemy_shot(u, level, player, keyboard, "keyboard_fight_" + suffix, 4.5)
	if colossus != null:
		if keyboard != null:
			keyboard.process_mode = Node.PROCESS_MODE_DISABLED
			keyboard.global_position += Vector3(50, 0, 0)
		await _pose_enemy_shot(u, level, player, colossus, "colossus_fight_" + suffix, 7.0)
	u.finish("M1_INTEGRATION_LOOK_RESULT")


func _decor(level: Node3D, symbol: String) -> Node3D:
	var actors := level.get_node_or_null("Generated/Actors")
	if actors == null:
		return null
	for child in actors.get_children():
		if child is Node3D and str(child.get_meta(&"symbol", "")) == symbol:
			return child as Node3D
	return null


func _enemy_of(level: Node3D, id: StringName) -> Node3D:
	for node in level.call(&"members", &"enemy"):
		var data: Resource = (node as Node).get(&"data")
		if data != null and StringName(data.get(&"id")) == id:
			return node as Node3D
	return null


func _pose_enemy_shot(u: Object, level: Node3D, player: Node3D, enemy: Node3D, shot_name: String, distance: float) -> void:
	var spawn: Vector3 = level.call(&"spawn_transform").origin
	player.global_position = spawn + Vector3(0, 0.1, 0)
	player.rotation.y = PI
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	enemy.global_position = spawn + Vector3(0, 0.05, distance)
	enemy.rotation.y = 0.0
	enemy.set(&"velocity", Vector3.ZERO)
	enemy.call(&"_set_state", &"windup")
	await u.frames(12)
	u.data[shot_name] = await u.screenshot(shot_name)


func _place_in_front(player: Node3D, target: Node3D, distance: float, look_height: float) -> void:
	# Decor/props face -Z; standing along that axis shows their front in the frame.
	var front := -target.global_basis.z
	if front.length_squared() < 0.01:
		front = Vector3.FORWARD
	player.global_position = target.global_position + front.normalized() * distance + Vector3(0, 0.1, 0)
	var eye: Vector3 = player.call(&"eye_position")
	var to := target.global_position + Vector3(0, look_height, 0) - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set(&"pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
