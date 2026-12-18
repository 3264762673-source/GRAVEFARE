extends SceneTree
## M1 enemies in the real C2 map: keyboard/colossus are placed (not the scroller fallback),
## their teaching hints fire when seen, and the colossus walks through a real open C2 door
## (3.0 m capsule vs 3.0 m lintel). If the door check fails, the capsule is lowered to 2.9 m.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_enemies_level.gd --label IMP-03 --headless
## Prerequisite: game/levels/C2M1.tscn regenerated with build_level_cli.gd (not committed).

const Util = preload("res://tests/doom/check_util.gd")
const COLOSSUS := "res://game/enemies/Colossus.tscn"

var notices: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	root.get_node("GameState").notice.connect(func(k: StringName, _t: String) -> void: notices.append(k))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	game.call(&"start_level", load("res://game/levels/C2M1.tscn") as PackedScene)
	await u.frames(4)
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var world: Node3D = game.get_node("World")
	player.call(&"set_input_owner", &"script")
	u.check(StringName(level.get("level_id")) == &"c2_m1", "C2M1 is loaded")
	var keyboards: Array = []
	var colossi: Array = []
	for e in level.call(&"members", &"enemy"):
		var id := String((e.get("data") as Resource).get("id")) if (e as Node).get("data") != null else ""
		if id.begins_with("keyboard"):
			keyboards.append(e)
		elif id.begins_with("colossus"):
			colossi.append(e)
	u.data["keyboards"] = keyboards.size()
	u.data["colossi"] = colossi.size()
	u.check(keyboards.size() >= 3 and colossi.size() >= 2, "C2M1 places real keyboard warriors and colossi from the map")
	for e in level.call(&"members", &"enemy"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED

	# Teaching hints: stand in view of one of each type.
	for pair in [[&"keyboard", keyboards], [&"colossus", colossi]]:
		var target: Node3D = (pair[1] as Array)[0]
		var spot := _open_spot_near(level, target, 6.0)
		player.global_position = spot + Vector3(0, 0.1, 0)
		var to := target.global_position - player.global_position
		player.rotation.y = atan2(-to.x, -to.z)
		(player.get_node("Head") as Node3D).rotation.x = 0.0
		await u.frames(40)
		var key := StringName("hint.%s" % String(pair[0]))
		u.check(notices.has(key), "C2 teaching hint fires for the real %s" % String(pair[0]))

	# Door passage: a fresh colossus walks through a real normal C2 door towards the player.
	var door: Node3D = null
	for d in level.call(&"members", &"door"):
		if String((d as Node).get("required_key")) == "":
			door = d
			break
	u.check(door != null, "C2M1 has a normal door")
	if door == null:
		u.finish("M1_ENEMIES_LEVEL_RESULT")
		return
	door.set("auto_close_delay", 99.0)
	door.call(&"open_door")
	var normal := door.global_basis.z
	normal.y = 0.0
	normal = normal.normalized()
	player.global_position = door.global_position - normal * 3.2 + Vector3(0, 0.1, 0)
	player.rotation.y = atan2(-normal.x, -normal.z)
	var col: Node3D = (load(COLOSSUS) as PackedScene).instantiate() as Node3D
	world.add_child(col)
	col.global_position = door.global_position + normal * 4.0
	col.set("target", player)
	col.set("_charge_cool", 99.0)
	col.set("_attack_cooldown", 99.0)
	col.call(&"hear_noise", player.global_position, player)
	await u.frames(20)
	var start_side := _side(door, col.global_position)
	var start_dist := _flat(col.global_position, door.global_position)
	var min_dist := start_dist
	var max_cross := start_dist
	var wait := 0
	while wait < 300:
		await physics_frame
		wait += 1
		var dist := _flat(col.global_position, door.global_position)
		min_dist = minf(min_dist, dist)
		max_cross = maxf(max_cross, -_side(door, col.global_position))
		if _side(door, col.global_position) != start_side and dist > 1.0:
			break
	var end_side := _side(door, col.global_position)
	u.data["door_pass_frames"] = wait
	u.data["door_min_distance"] = min_dist
	u.data["door_start_side"] = start_side
	u.data["door_end_side"] = end_side
	u.data["door_end_distance"] = _flat(col.global_position, door.global_position)
	u.check(end_side != start_side and min_dist < 0.4, "colossus walks through an open C2 door (capsule 2.9 m; 3.0 m stalled on the lintel)")
	u.finish("M1_ENEMIES_LEVEL_RESULT")


## A walkable cell 1-2 cells from the enemy, on a straight open line.
func _open_spot_near(level: Node3D, target: Node3D, want: float) -> Vector3:
	var cell: Vector2i = level.call(&"cell_of", target.global_position)
	var best := target.global_position + Vector3(0, 0, 3.0)
	var best_err := INF
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			if dx == 0 and dz == 0:
				continue
			var c: Vector2i = cell + Vector2i(dx, dz)
			if "#=WDRBS".contains(String(level.call(&"map_char", c))):
				continue
			var pos := Vector3(c.x * 3.0 + 1.5, 0.0, c.y * 3.0 + 1.5)
			var dist := Vector2(pos.x - target.global_position.x, pos.z - target.global_position.z).length()
			var err := absf(dist - want)
			if err < best_err:
				best_err = err
				best = pos
	return best


func _side(door: Node3D, at: Vector3) -> float:
	var n := door.global_basis.z
	n.y = 0.0
	return signf((at - door.global_position).dot(n.normalized()))


func _flat(a: Vector3, b: Vector3) -> float:
	var d := a - b
	d.y = 0.0
	return d.length()
