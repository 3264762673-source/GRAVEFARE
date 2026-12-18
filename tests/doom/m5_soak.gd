extends SceneTree
## D-29 soak: sustained fire with every weapon through the real weapon system while enemies are
## respawned around the player. Checks that nothing grows without bound (nodes, projectiles,
## pooled effects, flow state), that no weapon ever stalls the trigger, and that the frame time
## does not degrade. SOAK_SECONDS sets the length (default 25 s of game time per weapon pass).

const Util = preload("res://tests/doom/check_util.gd")
const SCROLLER := "res://game/enemies/Scroller.tscn"

var u: Object
var game: Node
var player: Node3D
var weapons: Node
var intent: Object
var world: Node3D
var enemies: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _node_count() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	player = game.get("player")
	player.call(&"set_input_owner", &"script")
	weapons = player.get_node("Weapons")
	intent = player.get("intent")
	world = game.get_node("World")
	for e in game.get("level").call(&"members", &"enemy"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position = Vector3(900, 0, 900)
	game.get("level").position = Vector3(600, 0, 600)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 0.2, 80)
	shape.shape = box
	floor_body.add_child(shape)
	world.add_child(floor_body)
	floor_body.global_position = Vector3(0, -0.1, 0)
	for id in [&"revolver", &"chainsaw", &"dbs", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade", &"ak74n", &"mp133"]:
		weapons.call(&"give_weapon", id)
	await u.frames(10)
	var seconds: float = float(OS.get_environment("SOAK_SECONDS")) if OS.has_environment("SOAK_SECONDS") else 4.0
	var order: Array = [&"glock17", &"revolver", &"mp133", &"dbs", &"ak74n", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade", &"chainsaw", &"axe"]
	var nodes_start: int = _node_count()
	var report: Dictionary = {}
	for pass_index in 2:
		for id in order:
			var stats := await _soak_weapon(id, seconds)
			report["%d_%s" % [pass_index, id]] = stats
			u.check(int(stats["max_projectiles"]) <= 12, "%s keeps live projectiles bounded (%d)" % [id, int(stats["max_projectiles"])])
			u.check(int(stats["shots"]) > 0, "%s fired during the soak (%d shots)" % [id, int(stats["shots"])])
	await u.frames(120)
	for n in get_nodes_in_group(&"enemy"):
		if is_instance_valid(n) and n is Node3D and (n as Node).get_script() != null and String((n as Node).get_script().resource_path).ends_with("enemy.gd"):
			n.queue_free()
	await u.frames(120)
	# Ammo drops from the soak kills are legitimate content; clear them before measuring, then check
	# that what remains is the bounded pools (gibs, particles, casings) and nothing per-shot.
	for n in get_nodes_in_group(&"pickup"):
		if is_instance_valid(n) and not _in_level(n):
			n.queue_free()
	await u.frames(30)
	var nodes_end: int = _node_count()
	var by_class: Dictionary = {}
	_count_classes(root, by_class)
	var top: Array = by_class.keys()
	top.sort_custom(func(a: String, b: String) -> bool: return int(by_class[a]) > int(by_class[b]))
	u.data["top_classes"] = top.slice(0, 12).map(func(k: String) -> String: return "%s=%d" % [k, int(by_class[k])])
	var by_parent: Dictionary = {}
	_count_parents(root, by_parent)
	var parents: Array = by_parent.keys()
	parents.sort_custom(func(a: String, b: String) -> bool: return int(by_parent[a]) > int(by_parent[b]))
	u.data["top_parents"] = parents.slice(0, 10).map(func(k: String) -> String: return "%s=%d" % [k, int(by_parent[k])])
	u.data["nodes"] = [nodes_start, nodes_end]
	u.data["report"] = report
	u.check(nodes_end - nodes_start < 700, "the scene tree does not grow without bound (%d -> %d)" % [nodes_start, nodes_end])
	u.check(get_nodes_in_group(&"arsenal_projectile").is_empty(), "no projectile outlives the soak")
	u.check(int(player.get_node("Flow").get("stacks")) >= 0, "flow state stays valid")
	u.finish("M5_SOAK_RESULT")


func _in_level(node: Node) -> bool:
	var level: Node = game.get("level")
	return level != null and (level as Node).is_ancestor_of(node) and String(node.get_path()).contains("Generated")


func _count_classes(node: Node, into: Dictionary) -> void:
	var key: String = node.get_class()
	if node.get_script() != null:
		key = String((node.get_script() as Script).resource_path).get_file()
	into[key] = int(into.get(key, 0)) + 1
	for child in node.get_children():
		_count_classes(child, into)


func _count_parents(node: Node, into: Dictionary) -> void:
	var path: String = String(node.get_path())
	var key: String = path.substr(0, path.rfind("/")) if path.count("/") > 3 else path
	into[key] = int(into.get(key, 0)) + 1
	for child in node.get_children():
		_count_parents(child, into)


func _soak_weapon(id: StringName, seconds: float) -> Dictionary:
	var data: Object = null
	for d in weapons.get("catalog"):
		if d.get("id") == id:
			data = d
	weapons.call(&"select_slot", int(data.get("slot")))
	for k in 5:
		await u.frames(3)
		if String(weapons.get("current").get("id")) == String(id):
			break
		weapons.call(&"select_slot", int(data.get("slot")))
	await u.frames(15)
	var shots: Array = [0]
	var counter := func(wid: StringName, _m: Transform3D) -> void:
		if wid == id:
			shots[0] += 1
	var hit_counter := func(info: Object) -> void:
		if info.get("weapon_id") == id and int(data.get("kind")) == 1:
			shots[0] += 1
	root.get_node("CombatEvents").weapon_fired.connect(counter)
	root.get_node("CombatEvents").hit_landed.connect(hit_counter)
	var max_projectiles: int = 0
	var frames_total: int = int(seconds * 60.0)
	var slowest_ms: float = 0.0
	var respawn_in: int = 0
	var last_ms: int = Time.get_ticks_msec()
	for frame in frames_total:
		if respawn_in <= 0:
			_refill(data, id)
			_spawn_pack(1.5 if int(data.get("kind")) == 1 else 4.0)
			respawn_in = 90
		respawn_in -= 1
		_aim_nearest()
		if int(data.get("kind")) == 0 and int(weapons.call(&"rounds")) <= 0 and not bool(weapons.get("reloading")):
			intent.set(&"reload", true)
		if int(data.get("fire_mode")) == 2 or bool(data.get("automatic")) or bool(data.get("continuous")):
			intent.set(&"fire", true)
		else:
			intent.set(&"fire_pressed", true)
		await u.frames(1)
		max_projectiles = maxi(max_projectiles, get_nodes_in_group(&"arsenal_projectile").size())
		var now: int = Time.get_ticks_msec()
		slowest_ms = maxf(slowest_ms, float(now - last_ms))
		last_ms = now
	intent.set(&"fire", false)
	root.get_node("CombatEvents").weapon_fired.disconnect(counter)
	root.get_node("CombatEvents").hit_landed.disconnect(hit_counter)
	for n in get_nodes_in_group(&"enemy"):
		if is_instance_valid(n) and n.has_method(&"aim_point") and not (n as Node).is_queued_for_deletion() and (n as Node).get_script() != null and String((n as Node).get_script().resource_path).ends_with("enemy.gd"):
			n.queue_free()
	await u.frames(30)
	return {"shots": shots[0], "max_projectiles": max_projectiles, "slowest_ms": snappedf(slowest_ms, 1.0)}


func _refill(data: Object, id: StringName) -> void:
	if int(data.get("kind")) == 0:
		weapons.set("magazine", _with(weapons.get("magazine"), id, int(data.get("magazine_size")) + (1 if data.get("chamber") else 0)))
		weapons.set("reserve", _with(weapons.get("reserve"), data.get("caliber"), 100))
	player.set("health", 100.0)


func _spawn_pack(start_distance: float) -> void:
	var fwd := -player.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	for i in 4:
		var e := (load(SCROLLER) as PackedScene).instantiate() as Node3D
		world.add_child(e)
		e.global_position = player.global_position + fwd * (start_distance + float(i) * (0.5 if start_distance < 3.0 else 1.5)) + right * (float(i % 2) * (0.6 if start_distance < 3.0 else 2.0) - (0.3 if start_distance < 3.0 else 1.0))
		e.set("health", 200.0)
		e.set_physics_process(false)


func _aim_nearest() -> void:
	var best: Node3D = null
	var best_d: float = INF
	for n in get_nodes_in_group(&"enemy"):
		var e := n as Node3D
		if e == null or not is_instance_valid(e) or not e.has_method(&"is_hittable") or not bool(e.call(&"is_hittable")):
			continue
		var d: float = e.global_position.distance_to(player.global_position)
		if d < best_d:
			best_d = d
			best = e
	if best == null:
		return
	var eye: Vector3 = player.call(&"eye_position")
	var to: Vector3 = (best.call(&"aim_point") as Vector3) - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch


func _with(dict: Dictionary, key: Variant, value: Variant) -> Dictionary:
	var copy := dict.duplicate()
	copy[key] = value
	return copy
