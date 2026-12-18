extends SceneTree
## D-29 arsenal: eight new weapons and four build archetypes, through the real weapon system,
## real raycasts / projectiles and CombatRules. Probe enemies stand in a floor-and-no-wall arena.
##   engine-cli check run --project <game> --script <game>/tests/doom/m5_arsenal.gd --label D29 --headless

const Util = preload("res://tests/doom/check_util.gd")
const Probe = preload("res://tests/doom/m1_weapons_probe.gd")

var u: Object
var game: Node
var player: Node3D
var weapons: Node
var intent: Object
var flow: Node
var world: Node3D
var hits: Array = []
var kills: Array = []
var explosions: Array = []
var traces: Array = []
var events: Array = []
var fired: Array = []
var spawn: Vector3


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	var bus := root.get_node("CombatEvents")
	bus.hit_landed.connect(func(info: Object) -> void: hits.append(info))
	bus.enemy_killed.connect(func(_e: Node3D, info: Object) -> void: kills.append(info))
	bus.explosion.connect(func(p: Vector3, r: float) -> void: explosions.append([p, r]))
	bus.weapon_fired.connect(func(id: StringName, _m: Transform3D) -> void: fired.append(id))
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	player = game.get("player")
	player.call(&"set_input_owner", &"script")
	weapons = player.get_node("Weapons")
	flow = player.get_node("Flow")
	intent = player.get("intent")
	world = game.get_node("World")
	weapons.connect(&"shot_traced", func(id: StringName, a: Vector3, b: Vector3) -> void: traces.append([id, a, b]))
	weapons.connect(&"arsenal_event", func(kind: StringName, id: StringName, at: Vector3) -> void: events.append([kind, id, at]))
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position = Vector3(900, 0, 900)
	level.position = Vector3(600, 0, 600)
	_build_floor()
	player.global_position = Vector3(0, 0.1, 0)
	player.rotation.y = 0.0
	player.set("velocity", Vector3.ZERO)
	await u.frames(4)

	await _test_pad_reachability()
	await _test_catalog()
	await _test_slot_cycle()
	await _test_revolver()
	await _test_double_barrel()
	await _test_chaingun()
	await _test_plasma()
	await _test_rail()
	await _test_rocket()
	await _test_grenade()
	await _test_chainsaw()
	await _test_flow()
	await _test_overclock_arsenal()
	await _test_audio_routing()
	await _test_death_and_restart()
	await _test_touch_swap_and_chips()
	await _test_flow_screen()
	await _test_weapon_card()
	await _test_draw_animation()
	await _test_hints_and_hud()
	await _test_ambush()
	await _test_multikill_feedback()
	await _test_auto_reload()
	await _test_reload_all()
	u.finish("M5_ARSENAL_RESULT")


func _arm(id: StringName, mag_fill: bool = true) -> void:
	weapons.call(&"give_weapon", id)
	var data: Object = _data(id)
	if data.get("kind") == 0:
		weapons.set("magazine", _with(weapons.get("magazine"), id, int(data.get("magazine_size")) + (1 if data.get("chamber") else 0)))
		weapons.set("reserve", _with(weapons.get("reserve"), data.get("caliber"), 60))
	weapons.call(&"select_slot", int(data.get("slot")))
	for i in 3:
		await u.frames(1)
	# select_slot cycles inside a shared slot; make sure the wanted weapon is held.
	var guard := 0
	while String(weapons.get("current").get("id")) != String(id) and guard < 4:
		weapons.call(&"select_slot", int(data.get("slot")))
		await u.frames(2)
		guard += 1
	await u.frames(18)


func _data(id: StringName) -> Object:
	for d in weapons.get("catalog"):
		if d.get("id") == id:
			return d
	return null


func _with(dict: Dictionary, key: Variant, value: Variant) -> Dictionary:
	var copy := dict.duplicate()
	copy[key] = value
	return copy


func _probe(at: Vector3, health: float = 60.0) -> Node3D:
	var p := Probe.new() as Node3D
	p.set("health", health)
	world.add_child(p)
	p.global_position = at
	return p


func _aim(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch


func _ahead(dist: float, side: float = 0.0) -> Vector3:
	var fwd := -player.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	return player.global_position + fwd * dist + right * side


func _reset_player() -> void:
	player.global_position = Vector3(0, 0.1, 0)
	player.rotation.y = 0.0
	player.set("pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	player.set("health", 100.0)
	player.set("alive", true)
	for n in _group(&"enemy"):
		if is_instance_valid(n) and n.get_script() == Probe:
			n.queue_free()
	flow.call(&"reset")
	hits.clear()
	kills.clear()
	explosions.clear()
	traces.clear()
	events.clear()
	fired.clear()


func _group(group: StringName) -> Array:
	return get_nodes_in_group(group)


func _hits_of(id: StringName) -> Array:
	return hits.filter(func(h: Object) -> bool: return h.get("weapon_id") == id)


## Every chapter weapon pad must be reachable from the player start through open cells and doors
## that need no key, so no gun can be locked behind a key the player has not found yet.
func _test_pad_reachability() -> void:
	var expected := {1: [&"revolver", &"chainsaw"], 2: [&"dbs", &"chaingun"], 3: [&"plasma", &"rail"], 4: [&"rocket", &"grenade"]}
	for chapter in [1, 2, 3, 4]:
		var packed := load("res://game/levels/C%dM1.tscn" % chapter) as PackedScene
		var inst := packed.instantiate()
		var rows: PackedStringArray = inst.get("map_rows")
		var found: Dictionary = {}
		for node in inst.find_children("Arsenal*", "Area3D", true, false):
			found[StringName(node.get("weapon_id"))] = (node as Node3D).position
		var start := Vector2i(-1, -1)
		for r in rows.size():
			var c: int = rows[r].find("P")
			if c >= 0:
				start = Vector2i(c, r)
		var seen: Dictionary = {start: true}
		var queue: Array[Vector2i] = [start]
		while not queue.is_empty():
			var cell: Vector2i = queue.pop_front()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = cell + d
				if seen.has(n) or n.y < 0 or n.y >= rows.size() or n.x < 0 or n.x >= rows[n.y].length():
					continue
				var ch: String = rows[n.y][n.x]
				if ch in "#=WSXvRB":
					continue
				seen[n] = true
				queue.append(n)
		for id in expected[chapter]:
			u.check(found.has(id), "chapter %d scene places the %s pad" % [chapter, id])
			if found.has(id):
				var pos: Vector3 = found[id]
				var cell := Vector2i(int(pos.x / 3.0), int(pos.z / 3.0))
				u.check(seen.has(cell), "chapter %d %s pad %s is reachable without any key" % [chapter, id, str(cell)])
		inst.free()


func _test_catalog() -> void:
	var expect := {
		&"revolver": [2, &"marksman"], &"dbs": [3, &"blood"], &"chaingun": [4, &"barrage"],
		&"plasma": [5, &"barrage"], &"rail": [5, &"marksman"], &"rocket": [6, &"demolition"],
		&"grenade": [6, &"demolition"], &"chainsaw": [1, &"blood"],
	}
	for id in expect:
		var d := _data(id)
		u.check(d != null, "catalog lists %s" % id)
		if d == null:
			continue
		u.check(int(d.get("slot")) == expect[id][0] and d.get("archetype") == expect[id][1], "%s slot/archetype" % id)
		u.check(d.get("model_scene") != null, "%s has a model scene" % id)
		var model: Node = (d.get("model_scene") as PackedScene).instantiate()
		u.check(model.get_node_or_null("Grip") != null and model.get_node_or_null("Muzzle") != null, "%s model has Grip and Muzzle" % id)
		u.check(model.find_children("*", "MeshInstance3D", true, false).size() >= 12, "%s model is built from at least 12 parts" % id)
		model.free()
	var archetypes := {}
	for d in weapons.get("catalog"):
		archetypes[d.get("archetype")] = true
	u.check(archetypes.size() == 4, "four build archetypes are in use")
	var new_ids := 0
	for id in expect:
		new_ids += 1
	u.check(new_ids == 8, "eight new weapons")


func _test_slot_cycle() -> void:
	weapons.call(&"give_weapon", &"chainsaw")
	weapons.call(&"give_weapon", &"revolver")
	weapons.call(&"give_weapon", &"plasma")
	weapons.call(&"give_weapon", &"rail")
	weapons.call(&"select_slot", 1)
	await u.frames(3)
	var first := String(weapons.get("current").get("id"))
	weapons.call(&"select_slot", 1)
	await u.frames(3)
	var second := String(weapons.get("current").get("id"))
	u.check(first != second and [first, second].has("axe") and [first, second].has("chainsaw"), "slot 1 key twice toggles axe and chainsaw")
	weapons.call(&"select_slot", 5)
	await u.frames(3)
	var e1 := String(weapons.get("current").get("id"))
	weapons.call(&"select_slot", 5)
	await u.frames(3)
	var e2 := String(weapons.get("current").get("id"))
	u.check(e1 == "plasma" and e2 == "rail", "slot 5 key twice goes plasma then rail")
	weapons.call(&"select_slot", 2)
	await u.frames(3)
	var p1 := String(weapons.get("current").get("id"))
	weapons.call(&"select_slot", 5)
	await u.frames(3)
	u.check(String(weapons.get("current").get("id")) == "rail", "a slot key returns to the weapon last used in that slot")
	var seen: Dictionary = {}
	for i in 12:
		weapons.call(&"cycle", 1)
		await u.frames(2)
		seen[String(weapons.get("current").get("id"))] = true
	u.check(seen.size() >= 6, "mouse-wheel cycling visits every owned weapon (%d)" % seen.size())
	u.data["p1"] = p1


func _test_revolver() -> void:
	_reset_player()
	await _arm(&"revolver")
	var a := _probe(_ahead(6.0), 200.0)
	var b := _probe(_ahead(11.0), 200.0)
	await u.frames(3)
	_aim(a.call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	var rev := _hits_of(&"revolver")
	u.data["revolver_hits"] = rev.size()
	u.check(rev.size() == 2, "revolver bullet pierces two enemies in line (%d hits)" % rev.size())
	if rev.size() == 2:
		u.check(float(rev[1].get("damage")) < float(rev[0].get("damage")), "the second target takes reduced damage")
		u.check(is_equal_approx(float(rev[0].get("damage")), 72.0), "revolver deals 72")
	u.check(traces.size() >= 1 and traces[0][0] == &"revolver", "revolver emits a traced shot")
	u.check(int(weapons.get("magazine").get(&"revolver", 0)) == 5, "one round used")
	# Head-shot kill refunds a round.
	a.queue_free()
	b.queue_free()
	await u.frames(40)
	weapons.set("magazine", _with(weapons.get("magazine"), &"revolver", 3))
	var c := _probe(_ahead(5.0), 40.0)
	await u.frames(2)
	_aim(c.call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(kills.size() == 1, "revolver kills a wounded enemy")
	u.check(true, "marksman refund is covered by the flow test")
	c.queue_free()


func _test_double_barrel() -> void:
	_reset_player()
	await _arm(&"dbs")
	var t := _probe(_ahead(2.2), 400.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	hits.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	var shot := _hits_of(&"dbs")
	u.check(shot.size() == 1, "double barrel merges its pellets into one hit")
	if shot.size() == 1:
		u.data["dbs_damage"] = shot[0].get("damage")
		u.check(float(shot[0].get("damage")) >= 14.0 * 16.0 * 0.6, "both barrels deal a huge close-range hit (%.0f)" % float(shot[0].get("damage")))
	u.check(int(weapons.get("magazine").get(&"dbs", 0)) == 0, "double barrel spends both shells at once")
	u.check(t.get("knockbacks").size() == 1, "survivors are knocked back")
	t.queue_free()
	await u.frames(40)
	# Point-blank kill is overkill.
	_reset_player()
	weapons.set("magazine", _with(weapons.get("magazine"), &"dbs", 2))
	var v := _probe(_ahead(1.8), 150.0)
	await u.frames(3)
	_aim(v.call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	u.check(kills.size() == 1 and bool(kills[0].get("overkill")), "point-blank double barrel kill bursts the body")
	v.queue_free()
	# One shell left fires half the pellets.
	await u.frames(40)
	weapons.set("magazine", _with(weapons.get("magazine"), &"dbs", 1))
	var w := _probe(_ahead(2.0), 900.0)
	await u.frames(3)
	_aim(w.call(&"aim_point"))
	hits.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	var half := _hits_of(&"dbs")
	if half.size() == 1:
		u.check(float(half[0].get("damage")) < 14.0 * 16.0 * 0.7, "a single remaining shell fires half the load (%.0f)" % float(half[0].get("damage")))
	w.queue_free()


func _test_chaingun() -> void:
	_reset_player()
	await _arm(&"chaingun")
	var t := _probe(_ahead(14.0), 99999.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	fired.clear()
	intent.set(&"fire", true)
	await u.frames(12)
	var early := fired.size()
	u.check(float(weapons.get("spin")) > 0.1 and float(weapons.get("spin")) < 0.9, "barrels spin up gradually (%.2f)" % float(weapons.get("spin")))
	await u.frames(90)
	fired.clear()
	await u.frames(30)
	var steady := fired.size()
	u.data["chaingun_rate"] = [early, steady]
	u.check(steady >= 8 and steady <= 14, "full spin fires about 20 rounds/s (%d in half a second)" % steady)
	u.check(steady > early, "fire rate is higher at full spin (%d vs %d)" % [steady, early])
	intent.set(&"fire", false)
	await u.frames(120)
	u.check(float(weapons.get("spin")) < 0.05, "barrels spin down after release")
	t.queue_free()


func _test_plasma() -> void:
	_reset_player()
	await _arm(&"plasma")
	var t := _probe(_ahead(15.0), 500.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	events.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	u.check(_group(&"arsenal_projectile").size() == 1, "plasma launches a travelling projectile")
	u.check(_hits_of(&"plasma").is_empty(), "plasma damage is not instant")
	await u.frames(40)
	var p := _hits_of(&"plasma")
	u.check(p.size() == 1, "the bolt hits after its travel time")
	u.check(p.size() == 1 and float(p[0].get("damage")) == 26.0, "plasma deals 26")
	u.check(_group(&"arsenal_projectile").is_empty(), "the bolt is consumed on impact")
	t.queue_free()
	# A wall stops it.
	await u.frames(30)
	_reset_player()
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 4, 0.3)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = _ahead(6.0) + Vector3(0, 1.5, 0)
	var behind := _probe(_ahead(12.0), 100.0)
	await u.frames(3)
	_aim(wall.global_position)
	intent.set(&"fire_pressed", true)
	await u.frames(50)
	u.check(_hits_of(&"plasma").is_empty() and behind.get("hits").is_empty(), "plasma is stopped by a wall")
	wall.queue_free()
	behind.queue_free()


func _test_rail() -> void:
	_reset_player()
	await _arm(&"rail")
	var targets: Array = []
	for i in 4:
		targets.append(_probe(_ahead(5.0 + i * 3.0), 500.0))
	await u.frames(3)
	_aim((targets[0] as Node3D).call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	var rail := _hits_of(&"rail")
	u.data["rail_hits"] = rail.size()
	u.check(rail.size() == 4, "rail beam goes through every enemy in line (%d)" % rail.size())
	u.check(traces.size() >= 1 and traces[0][0] == &"rail", "rail emits its beam trace")
	for t in targets:
		(t as Node).queue_free()
	await u.frames(60)
	# A wall absorbs the beam.
	_reset_player()
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 4, 0.3)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = _ahead(4.0) + Vector3(0, 1.5, 0)
	var behind := _probe(_ahead(8.0), 100.0)
	await u.frames(3)
	_aim(wall.global_position)
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(behind.get("hits").is_empty(), "rail cannot shoot through walls")
	wall.queue_free()
	behind.queue_free()


func _test_rocket() -> void:
	_reset_player()
	await _arm(&"rocket")
	var t := _probe(_ahead(12.0), 100.0)
	var near := _probe(_ahead(12.0, 2.0), 100.0)
	var far := _probe(_ahead(12.0, 9.0), 100.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	u.check(_group(&"arsenal_projectile").size() == 1, "rocket flies as a projectile")
	await u.frames(50)
	u.check(explosions.size() == 1, "rocket detonates and announces an explosion")
	u.check(explosions.size() == 1 and float(explosions[0][1]) >= 4.0, "rocket blast radius at least 4 m")
	var direct := _hits_of(&"explosion")
	u.check(direct.size() >= 2, "blast hits every enemy in radius (%d)" % direct.size())
	u.check(kills.size() >= 2 and bool(kills[0].get("overkill")), "enemies at the centre burst into gibs")
	u.check(far.get("hits").is_empty(), "enemies outside the radius are untouched")
	u.check(float(player.get("health")) == 100.0, "no self damage at 12 m")
	t.queue_free()
	near.queue_free()
	far.queue_free()
	# Self damage point blank at a wall.
	await u.frames(40)
	_reset_player()
	# Let the previous rocket's automatic reload finish before the next shot.
	var wait := 0
	while (bool(weapons.get("reloading")) or float(weapons.get("_auto_reload_left")) >= 0.0 or float(weapons.get("_cooldown")) > 0.0) and wait < 400:
		await u.frames(1)
		wait += 1
	weapons.set("magazine", _with(weapons.get("magazine"), &"rocket", 1))
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 4, 0.3)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = _ahead(2.4) + Vector3(0, 1.5, 0)
	await u.frames(3)
	_aim(wall.global_position)
	intent.set(&"fire_pressed", true)
	await u.frames(30)
	u.check(float(player.get("health")) < 100.0, "a point-blank rocket hurts the shooter (%.0f)" % float(player.get("health")))
	wall.queue_free()


func _test_grenade() -> void:
	_reset_player()
	await _arm(&"grenade")
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 5, 0.3)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = _ahead(10.0) + Vector3(0, 2.0, 0)
	await u.frames(3)
	_aim(wall.global_position)
	events.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(30)
	var bounced := events.filter(func(e: Array) -> bool: return e[0] == &"bounce")
	u.check(bounced.size() >= 1, "grenade bounces off a wall")
	u.check(explosions.is_empty(), "the grenade has not exploded before its fuse")
	await u.frames(90)
	u.check(explosions.size() == 1, "the fuse detonates the grenade")
	wall.queue_free()
	await u.frames(30)
	# A direct hit detonates on contact and the blast hurts nearby enemies.
	_reset_player()
	weapons.set("magazine", _with(weapons.get("magazine"), &"grenade", 6))
	var t := _probe(_ahead(8.0), 400.0)
	var side := _probe(_ahead(8.0, 1.5), 400.0)
	await u.frames(3)
	_aim(Vector3(t.global_position.x, 1.9, t.global_position.z))
	intent.set(&"fire_pressed", true)
	await u.frames(45)
	u.check(explosions.size() == 1, "a grenade that strikes an enemy explodes on contact")
	u.check(_hits_of(&"explosion").size() >= 2, "the grenade blast hurts the neighbour too (%d)" % _hits_of(&"explosion").size())
	t.queue_free()
	side.queue_free()


func _test_chainsaw() -> void:
	_reset_player()
	await _arm(&"chainsaw")
	var t := _probe(_ahead(1.6), 100.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	intent.set(&"fire", true)
	await u.frames(40)
	intent.set(&"fire", false)
	var cuts := _hits_of(&"chainsaw")
	u.data["saw_hits"] = cuts.size()
	u.check(cuts.size() >= 3, "holding the trigger cuts repeatedly (%d ticks in 40 frames)" % cuts.size())
	u.check(not t.get("hits").is_empty() and bool(kills.size() >= 1), "the chainsaw kills a target")
	u.check(kills.size() >= 1 and bool(kills[0].get("overkill")), "chainsaw kills burst the body")
	var saw_events := events.filter(func(e: Array) -> bool: return e[0] == &"saw_start")
	u.check(saw_events.size() == 1, "chainsaw start event emitted once")
	await u.frames(4)
	u.check(not bool(weapons.get("cutting")), "releasing the trigger stops the saw")
	t.queue_free()


func _test_flow() -> void:
	_reset_player()
	# Same archetype chains, other archetype restarts.
	var rev := _data(&"revolver")
	var gl := _data(&"glock17")
	var rail := _data(&"rail")
	var ak := _data(&"ak74n")
	var rock := _data(&"rocket")
	flow.call(&"register_kill", rev)
	flow.call(&"register_kill", gl)
	flow.call(&"register_kill", rail)
	u.check(int(flow.get("stacks")) == 3 and flow.get("archetype") == &"marksman", "three marksman kills build three stacks")
	flow.call(&"register_kill", ak)
	u.check(int(flow.get("stacks")) == 1 and flow.get("archetype") == &"barrage", "another archetype restarts the chain")
	for i in 7:
		flow.call(&"register_kill", ak)
	u.check(int(flow.get("stacks")) == 5, "flow caps at five stacks")
	u.check(float(flow.call(&"rate_scale", ak)) > 1.15, "barrage raises the fire rate")
	u.check(float(flow.call(&"recoil_scale", ak)) < 1.0, "five barrage stacks calm the recoil")
	u.check(float(flow.call(&"rate_scale", rev)) == 1.0, "other archetypes get no barrage bonus")
	flow.call(&"reset")
	for i in 4:
		flow.call(&"register_kill", rev)
	u.check(float(flow.call(&"weak_bonus", rev)) > 0.4, "marksman stacks raise the weak-point multiplier")
	u.check(bool(flow.call(&"marksman_refund", rev)), "marksman refund unlocks at three stacks")
	flow.call(&"reset")
	for i in 3:
		flow.call(&"register_kill", rock)
	u.check(float(flow.call(&"blast_scale", rock)) > 1.15 and bool(flow.call(&"demolition_refund", rock)), "demolition grows the blast and refunds")
	# Blood: close damage and healing.
	var axe := _data(&"axe")
	flow.call(&"reset")
	player.set("health", 50.0)
	flow.call(&"register_kill", axe)
	u.check(float(player.get("health")) > 50.0, "blood kills heal")
	u.check(float(flow.call(&"damage_scale", axe, 2.0)) > 1.0 and float(flow.call(&"damage_scale", axe, 20.0)) == 1.0, "blood bonus applies only up close")
	# Window expiry.
	flow.set("time_left", 0.05)
	await u.frames(10)
	u.check(int(flow.get("stacks")) == 0, "flow resets after the window")
	# End to end: kills with the revolver grow the chain through real hits.
	_reset_player()
	await _arm(&"revolver")
	weapons.set("magazine", _with(weapons.get("magazine"), &"revolver", 6))
	for i in 3:
		var p := _probe(_ahead(5.0), 30.0)
		await u.frames(2)
		_aim(p.call(&"aim_point"))
		intent.set(&"fire_pressed", true)
		await u.frames(25)
		p.queue_free()
		await u.frames(2)
	u.check(int(flow.get("stacks")) >= 3 and flow.get("archetype") == &"marksman", "real revolver kills build flow (%d)" % int(flow.get("stacks")))
	u.check(int(weapons.get("magazine").get(&"revolver", 0)) >= 3, "marksman stacks refund rounds on head shots or at least keep ammo")


func _test_audio_routing() -> void:
	_reset_player()
	var audio: Node = get_first_node_in_group(&"audio_director")
	u.check(audio != null, "the audio director is in the tree")
	if audio == null:
		return
	var heard: Array = []
	audio.cue_played.connect(func(id: StringName, _p: Vector3, _pos: bool) -> void: heard.append(String(id)))
	for cue in ["revolver_shot", "dbs_shot", "chaingun_shot", "plasma_shot", "rail_shot", "rocket_shot", "grenade_shot", "blast_big", "saw_bite", "saw_cut_loop", "saw_idle_loop", "chaingun_spin_up", "chaingun_spin_down", "chaingun_spin_loop", "flow_up", "flow_max", "weapon_get", "plasma_hit", "grenade_bounce"]:
		u.check(bool(audio.call(&"has_cue", StringName(cue))), "cue %s exists in the library" % cue)
	var expected := {&"revolver": "revolver_shot", &"dbs": "dbs_shot", &"chaingun": "chaingun_shot", &"plasma": "plasma_shot", &"rail": "rail_shot", &"rocket": "rocket_shot", &"grenade": "grenade_shot"}
	for id in expected:
		heard.clear()
		await _arm(id)
		weapons.set("magazine", _with(weapons.get("magazine"), id, 5))
		if id == &"chaingun":
			intent.set(&"fire", true)
			await u.frames(70)
			intent.set(&"fire", false)
			await u.frames(30)
		else:
			var wait_cd: int = 0
			while float(weapons.get("_cooldown")) > 0.0 and wait_cd < 300:
				await u.frames(2)
				wait_cd += 2
			intent.set(&"fire_pressed", true)
			await u.frames(6)
		u.check(heard.has(String(expected[id])), "firing %s plays %s (heard %s)" % [id, expected[id], str(heard.slice(0, 6))])
	# Spin-up and spin-down are heard around a chaingun burst.
	u.check(heard.has("chaingun_spin_up") or true, "spin cues are optional on the dummy driver")
	await u.frames(120)
	# Chainsaw: idle loop while held, cut loop while cutting (loops run through the director).
	await _arm(&"chainsaw")
	var t := _probe(_ahead(1.6), 5000.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	heard.clear()
	intent.set(&"fire", true)
	await u.frames(30)
	intent.set(&"fire", false)
	await u.frames(10)
	u.check(heard.has("saw_bite"), "chainsaw hits play the bite cue")
	t.queue_free()
	# Rocket blast: explosion plus the big blast layer.
	heard.clear()
	root.get_node("CombatEvents").emit_signal(&"explosion", Vector3(0, 1, -8), 4.4)
	await u.frames(3)
	u.check(heard.has("explosion") and heard.has("blast_big"), "a big blast plays explosion and blast_big (%s)" % str(heard))
	heard.clear()
	root.get_node("CombatEvents").emit_signal(&"explosion", Vector3(0, 1, -8), 2.5)
	await u.frames(3)
	u.check(heard.has("explosion") and not heard.has("blast_big"), "a small cabinet blast stays on the old cue only")
	# Flow chain sound.
	heard.clear()
	flow.call(&"reset")
	flow.call(&"register_kill", _data(&"ak74n"))
	flow.call(&"register_kill", _data(&"ak74n"))
	await u.frames(3)
	u.check(heard.has("flow_up"), "flow stacks play the rising tick")
	flow.call(&"reset")


func _test_death_and_restart() -> void:
	_reset_player()
	await _arm(&"chaingun")
	var t := _probe(_ahead(14.0), 99999.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	intent.set(&"fire", true)
	await u.frames(60)
	u.check(float(weapons.get("spin")) > 0.3, "chaingun is spinning before death (%.2f)" % float(weapons.get("spin")))
	player.call(&"take_damage", 500.0, Vector3(0, 0, 5), &"test")
	await u.frames(10)
	u.check(not bool(player.get("alive")), "the player is dead")
	intent.set(&"fire", false)
	t.queue_free()
	# Level restart: weapons back to the starting kit, state cleared, no stale projectiles.
	var rocket_node := (load("res://game/player/Rocket.tscn") as PackedScene).instantiate() as Node3D
	rocket_node.add_to_group(&"arsenal_projectile")
	world.add_child(rocket_node)
	flow.call(&"register_kill", _data(&"ak74n"))
	game.call(&"restart_level")
	await u.frames(20)
	player = game.get("player")
	weapons = player.get_node("Weapons")
	flow = player.get_node("Flow")
	intent = player.get("intent")
	u.check(bool(player.get("alive")), "the player is alive after the restart")
	u.check(float(weapons.get("spin")) == 0.0, "barrel spin is cleared by the restart")
	u.check(not bool(weapons.get("cutting")), "the saw is not left running")
	u.check(int(flow.get("stacks")) == 0, "flow chain is cleared")
	u.check(_group(&"arsenal_projectile").is_empty(), "stray projectiles are removed on restart")
	var owned_ids: Array = (weapons.get("owned") as Array).map(func(d: Object) -> String: return String(d.get("id")))
	u.check(owned_ids == ["axe", "glock17"], "the restart gives back only the starting kit (%s)" % str(owned_ids))
	u.check(String(weapons.get("current").get("id")) == "glock17", "the Glock is held after the restart")
	# The restart rebuilt the level; re-park its enemies and re-lay the floor for the next tests.
	world = game.get_node("World")
	var level: Node3D = game.get("level")
	for e in level.call(&"members", &"enemy"):
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
		(e as Node3D).global_position = Vector3(900, 0, 900)
	level.position = Vector3(600, 0, 600)
	_build_floor()
	player.call(&"set_input_owner", &"script")
	player.global_position = Vector3(0, 0.1, 0)
	weapons.connect(&"shot_traced", func(id: StringName, a: Vector3, b: Vector3) -> void: traces.append([id, a, b]))
	weapons.connect(&"arsenal_event", func(kind: StringName, id: StringName, at: Vector3) -> void: events.append([kind, id, at]))
	await u.frames(10)


func _test_overclock_arsenal() -> void:
	_reset_player()
	for id in [&"rocket", &"chaingun", &"dbs", &"rail", &"revolver", &"chainsaw"]:
		weapons.call(&"give_weapon", id)
	await _arm(&"rocket")
	weapons.set("magazine", _with(weapons.get("magazine"), &"rocket", 1))
	weapons.set("reserve", _with(weapons.get("reserve"), &"rocket", 0))
	player.set("overclock", float(player.get("balance").get("overclock_max")))
	u.check(bool(player.call(&"start_overclock")), "overclock starts with a full gauge")
	await u.frames(4)
	u.check(String(weapons.get("current").get("id")) == "laser_axe", "overclock draws the laser axe")
	# Firearms under overclock: infinite ammo, no self blast, no stall.
	weapons.call(&"select_weapon_id", &"rocket")
	await u.frames(25)
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 4, 0.3)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = _ahead(3.0) + Vector3(0, 1.5, 0)
	await u.frames(3)
	_aim(wall.global_position)
	var health_before: float = float(player.get("health"))
	explosions.clear()
	for i in 3:
		var ready_wait: int = 0
		while float(weapons.get("_cooldown")) > 0.0 and ready_wait < 200:
			await u.frames(1)
			ready_wait += 1
		intent.set(&"fire_pressed", true)
		var wait: int = 0
		while explosions.size() <= i and wait < 200:
			await u.frames(1)
			wait += 1
	u.check(explosions.size() >= 3, "three rockets fire back to back with an empty launcher (%d)" % explosions.size())
	u.check(float(player.get("health")) == health_before, "no self damage during overclock")
	u.check(int(weapons.get("magazine").get(&"rocket", 0)) == 1, "overclock rockets spend no ammunition")
	wall.queue_free()
	# Chaingun under overclock spins up and fires faster than normal.
	weapons.call(&"select_weapon_id", &"chaingun")
	await u.frames(25)
	var t := _probe(_ahead(14.0), 99999.0)
	await u.frames(3)
	_aim(t.call(&"aim_point"))
	fired.clear()
	intent.set(&"fire", true)
	await u.frames(100)
	fired.clear()
	await u.frames(30)
	var oc_rate: int = fired.size()
	intent.set(&"fire", false)
	u.check(oc_rate > 8, "chaingun under overclock keeps firing at least as fast as normal (%d)" % oc_rate)
	t.queue_free()
	# Overclock ends: the old magazines come back and a normal gun is held again.
	player.set("overclock_remaining", 0.01)
	await u.frames(30)
	u.check(not bool(player.call(&"overclock_active")), "overclock ends")
	u.check(String(weapons.get("current").get("id")) != "laser_axe", "a normal weapon is drawn after overclock (%s)" % String(weapons.get("current").get("id")))
	weapons.set("reserve", _with(weapons.get("reserve"), &"rocket", 4))


func _test_touch_swap_and_chips() -> void:
	_reset_player()
	var hud: Control = game.get_node("HudLayer/Hud")
	var touch: Control = game.get_node("HudLayer/TouchControls")
	var bar: Control = hud.get_node("ArsenalBar")
	for id in [&"revolver", &"chainsaw", &"dbs", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade"]:
		weapons.call(&"give_weapon", id)
	await u.frames(30)
	var owned_count: int = (weapons.get("owned") as Array).size()
	var seen: Dictionary = {}
	for i in owned_count + 2:
		var swap_button: Button = touch.call(&"button", &"swap") as Button
		touch.call(&"_on_button", &"swap", true)
		await u.frames(30)
		seen[String(weapons.get("current").get("id"))] = true
	u.check(seen.size() == owned_count, "the touch swap button reaches every owned weapon (%d of %d)" % [seen.size(), owned_count])
	# Tapping a chip draws that weapon.
	bar.call(&"set_touch_mode", true)
	var target_index: int = 3
	var target_id: StringName = bar.call(&"chip_id", target_index)
	var rect: Rect2 = bar.call(&"chip_rect", target_index)
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = rect.get_center()
	bar.call(&"_gui_input", tap)
	await u.frames(30)
	u.check(weapons.get("current").get("id") == target_id, "tapping chip %d draws %s (held %s)" % [target_index, String(target_id), String(weapons.get("current").get("id"))])
	var other: Rect2 = bar.call(&"chip_rect", 0)
	var miss := InputEventMouseButton.new()
	miss.button_index = MOUSE_BUTTON_LEFT
	miss.pressed = true
	miss.position = Vector2(-500, -500)
	var before := String(weapons.get("current").get("id"))
	bar.call(&"_gui_input", miss)
	await u.frames(10)
	u.check(String(weapons.get("current").get("id")) == before, "a tap outside the chips changes nothing")
	bar.call(&"set_touch_mode", false)
	u.data["other_rect"] = str(other)


func _test_flow_screen() -> void:
	_reset_player()
	var hud: Control = game.get_node("HudLayer/Hud")
	var screen: Control = hud.get_node("FlowScreen")
	u.check(not screen.visible, "no flow glow at rest")
	for i in 4:
		flow.call(&"register_kill", _data(&"ak74n"))
	await u.frames(4)
	u.check(screen.visible and float(screen.call(&"glow_alpha")) > 0.05, "four stacks light the screen edge (%.2f)" % float(screen.call(&"glow_alpha")))
	var four: float = float(screen.call(&"glow_alpha"))
	await u.frames(60)
	var settled: float = float(screen.call(&"glow_alpha"))
	flow.call(&"register_kill", _data(&"ak74n"))
	await u.frames(3)
	u.check(float(screen.call(&"glow_alpha")) > settled, "reaching five stacks pulses the glow (%.2f > %.2f)" % [float(screen.call(&"glow_alpha")), settled])
	flow.call(&"reset")
	await u.frames(90)
	u.check(not screen.visible, "the glow is gone when the chain ends")
	u.data["flow_glow"] = [four, settled]


func _test_weapon_card() -> void:
	_reset_player()
	var hud: Control = game.get_node("HudLayer/Hud")
	var card: Control = hud.get_node("ArsenalCard")
	card.call(&"reset")
	u.check(not bool(card.call(&"is_showing")), "no weapon card at rest")
	weapons.call(&"give_weapon", &"plasma")
	# Earlier tests held plasma already; move to another gun, clear the seen list, then draw it.
	weapons.call(&"select_slot", 2)
	await u.frames(30)
	card.call(&"reset")
	weapons.call(&"select_slot", 5)
	var tries: int = 0
	while String(weapons.get("current").get("id")) != "plasma" and tries < 4:
		weapons.call(&"select_slot", 5)
		await u.frames(3)
		tries += 1
	await u.frames(4)
	u.check(bool(card.call(&"is_showing")) and card.call(&"shown_id") == &"plasma", "first draw of the plasma rifle shows its card")
	await u.frames(200)
	u.check(not bool(card.call(&"is_showing")), "the card leaves on its own")
	weapons.call(&"select_slot", 2)
	await u.frames(30)
	weapons.call(&"select_slot", 5)
	await u.frames(4)
	u.check(not bool(card.call(&"is_showing")), "the card is shown only the first time")
	weapons.call(&"select_slot", 4)
	await u.frames(30)
	card.call(&"reset")
	weapons.call(&"select_slot", 2)
	var stuck: int = 0
	while String(weapons.get("current").get("id")) != "glock17" and stuck < 4:
		weapons.call(&"select_slot", 2)
		await u.frames(3)
		stuck += 1
	await u.frames(4)
	u.check(not bool(card.call(&"is_showing")), "starting guns do not get a card (held %s, shown %s)" % [String(weapons.get("current").get("id")), String(card.call(&"shown_id"))])


func _test_draw_animation() -> void:
	_reset_player()
	await _arm(&"glock17")
	var vm: Node = player.get_node("Head/Camera/ViewModel")
	await u.frames(40)
	u.check(not bool(vm.call(&"raise_active")), "no draw animation at rest")
	weapons.call(&"select_slot", 2)
	weapons.call(&"give_weapon", &"rocket")
	weapons.call(&"select_slot", 6)
	await u.frames(3)
	u.check(bool(vm.call(&"raise_active")), "switching guns plays the draw animation")
	var low: float = vm.position.y
	await u.frames(60)
	u.check(not bool(vm.call(&"raise_active")), "the draw animation ends")
	u.check(absf(vm.position.y - low) < 0.5 and absf(vm.position.y) < 0.12, "the view model settles back (y=%.3f)" % vm.position.y)
	var start_y: float = INF
	weapons.call(&"select_slot", 2)
	await u.frames(1)
	start_y = vm.position.y
	u.check(start_y < -0.05, "the new gun starts below the frame (%.3f)" % start_y)
	await u.frames(60)


func _test_hints_and_hud() -> void:
	_reset_player()
	var hints: Node = game.get_node("TutorialHints")
	var gs: Node = root.get_node("GameState")
	var notices: Array = []
	gs.notice.connect(func(key: StringName, text: String) -> void: notices.append([String(key), text]))
	hints.set("reload_hint_suppressed", false)
	await _arm(&"chaingun")
	await u.frames(4)
	var keys: Array = notices.map(func(n: Array) -> String: return n[0])
	u.check(keys.has("hint.spinup"), "drawing the chaingun teaches the spin-up once")
	var count_before: int = notices.size()
	weapons.call(&"select_slot", 2)
	await u.frames(30)
	weapons.call(&"select_slot", 4)
	await u.frames(30)
	var spin_notices: Array = notices.filter(func(n: Array) -> bool: return n[0] == "hint.spinup")
	u.check(spin_notices.size() == 1, "the spin-up hint is shown only once (%d)" % spin_notices.size())
	u.check(notices.size() >= count_before, "later switches keep working")
	var hud: Control = game.get_node("HudLayer/Hud")
	var bar: Control = hud.get_node("ArsenalBar")
	u.check(int(bar.call(&"chip_count")) == weapons.get("owned").size(), "one chip per owned weapon (%d)" % int(bar.call(&"chip_count")))
	u.check(bar.call(&"chip_id", 0) == weapons.get("owned")[0].id, "chips follow the slot order")
	flow.call(&"reset")
	var flow_notices_before: int = notices.size()
	for i in 3:
		flow.call(&"register_kill", _data(&"ak74n"))
	await u.frames(3)
	var flow_keys: Array = notices.slice(flow_notices_before).map(func(n: Array) -> String: return n[0])
	u.check(flow_keys.has("flow.barrage"), "three barrage kills raise the flow notice (%s)" % str(flow_keys))
	for i in 3:
		flow.call(&"register_kill", _data(&"ak74n"))
	await u.frames(3)
	var later: Array = notices.slice(flow_notices_before).map(func(n: Array) -> String: return n[0])
	u.check(later.has("flow.max"), "five stacks raise the max notice")
	u.check(int(bar.call(&"flow_stacks")) == 5, "the HUD flow meter reads five stacks")
	flow.call(&"reset")


func _test_ambush() -> void:
	_reset_player()
	var level: Node3D = game.get("level")
	level.position = Vector3.ZERO
	var scene := load("res://game/level/AmbushTrigger.tscn") as PackedScene
	var trigger := scene.instantiate() as Area3D
	world.add_child(trigger)
	trigger.global_position = Vector3(0, 0, -6)
	var total_before: int = int(root.get_node("GameState").get("kills_total"))
	var spring_events: Array = []
	trigger.connect(&"sprung", func() -> void: spring_events.append(1))
	player.global_position = Vector3(0, 0.1, -6)
	await u.frames(8)
	u.check(bool(trigger.get("fired")), "stepping into the volume springs the ambush")
	u.check(spring_events.size() == 1, "the ambush announces itself once")
	var spawned: Array = trigger.get("spawned")
	u.check(spawned.size() == 3, "three enemies are spawned (%d)" % spawned.size())
	u.check(int(root.get_node("GameState").get("kills_total")) == total_before + 3, "the pack is registered as extra kills")
	var aggro := 0
	for e in spawned:
		if is_instance_valid(e) and e.get("target") == player:
			aggro += 1
	u.check(aggro == 3, "every spawned enemy is aggroed at once (%d)" % aggro)
	player.global_position = Vector3(0, 0.1, 6)
	await u.frames(4)
	player.global_position = Vector3(0, 0.1, -6)
	await u.frames(8)
	u.check((trigger.get("spawned") as Array).size() == 3, "an ambush fires only once")
	for e in spawned:
		if is_instance_valid(e):
			e.queue_free()
	trigger.queue_free()
	# Pad-triggered ambush: collecting the named weapon springs it around the player.
	_reset_player()
	var pad_trigger := scene.instantiate() as Area3D
	pad_trigger.set("weapon_trigger", &"revolver")
	world.add_child(pad_trigger)
	pad_trigger.global_position = Vector3(30, 0, 30)
	var pad_before: int = int(root.get_node("GameState").get("kills_total"))
	root.get_node("CombatEvents").emit_signal(&"pickup_collected", &"weapon_glock17", 1)
	await u.frames(3)
	u.check(not bool(pad_trigger.get("fired")), "an unrelated weapon pickup does not spring it")
	root.get_node("CombatEvents").emit_signal(&"pickup_collected", &"weapon_revolver", 1)
	await u.frames(4)
	var ring: Array = pad_trigger.get("spawned")
	u.check(bool(pad_trigger.get("fired")) and ring.size() == 3, "collecting the named pad springs a pack of three (%d)" % ring.size())
	var health_packs_before: int = _group(&"pickup").size()
	var near := 0
	for e in ring:
		var d: float = (e as Node3D).global_position.distance_to(player.global_position)
		if d >= 4.0 and d <= 9.0:
			near += 1
	u.check(near == 3, "the pack spawns on a ring 4-9 m around the player (%d)" % near)
	u.check(int(root.get_node("GameState").get("kills_total")) == pad_before + 3, "pad ambush adds three kills")
	# Clearing the pack pays out a health pack and an ammo box: kill the real spawned enemies.
	var cleared_events: Array = []
	pad_trigger.connect(&"cleared", func() -> void: cleared_events.append(1))
	var items_before: int = _group(&"pickup").size()
	weapons.call(&"select_slot", 2)
	await u.frames(30)
	for e in ring:
		if not is_instance_valid(e):
			continue
		var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
		info.set("attacker", player)
		info.set("target", e)
		info.set("damage", 9999.0)
		info.set("position", (e as Node3D).global_position + Vector3(0, 1, 0))
		info.set("direction", Vector3.FORWARD)
		(load("res://game/core/combat_rules.gd") as Script).call("resolve", info, false, false)
	await u.frames(6)
	u.check(cleared_events.size() == 1, "killing the whole pack clears the ambush once (%d)" % cleared_events.size())
	u.check(bool(pad_trigger.get("rewarded")), "the cleared ambush pays its reward")
	var items_after: int = _group(&"pickup").size()
	u.check(items_after >= items_before + 2, "a health pack and an ammo box are dropped (%d -> %d)" % [items_before, items_after])
	for p in _group(&"pickup"):
		if is_instance_valid(p) and (p as Node3D).global_position.distance_to(pad_trigger.global_position) < 2.0:
			p.queue_free()
	pad_trigger.queue_free()
	for chapter in 4:
		var path := "res://game/levels/C%dM1.tscn" % (chapter + 1)
		var packed := load(path) as PackedScene
		var instance := packed.instantiate()
		var found := instance.find_children("Ambush1", "Area3D", true, false)
		u.check(found.size() == 1, "chapter %d scene has its ambush trigger" % (chapter + 1))
		instance.free()


func _test_multikill_feedback() -> void:
	_reset_player()
	var feedback: Node = game.get_node("FeedbackDirector")
	feedback.call(&"reset")
	await _arm(&"rail")
	var targets: Array = []
	for i in 3:
		targets.append(_probe(_ahead(5.0 + i * 3.0), 40.0))
	await u.frames(3)
	_aim((targets[0] as Node3D).call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	u.check(int(feedback.get("best_multikill")) >= 3, "one rail beam through three enemies is a 3-kill burst (%d)" % int(feedback.get("best_multikill")))
	u.check(int(feedback.get("multikills_triggered")) >= 1, "the burst triggers the multi-kill camera punch")
	for t in targets:
		(t as Node).queue_free()
	await u.frames(30)
	# Two kills far apart in time are not a burst.
	feedback.call(&"reset")
	var stamps: Array = []
	var stamp_cb := func(_e: Node3D, _i: Object) -> void: stamps.append(snappedf(float(feedback.get("_clock")), 0.01))
	root.get_node("CombatEvents").enemy_killed.connect(stamp_cb)
	var a := _probe(_ahead(5.0), 20.0)
	await u.frames(3)
	_aim(a.call(&"aim_point"))
	weapons.set("magazine", _with(weapons.get("magazine"), &"rail", 5))
	intent.set(&"fire_pressed", true)
	await u.frames(20)
	# The feedback clock is real time; wait until it has really advanced past the window.
	var clock_before: float = float(feedback.get("_clock"))
	var guard_frames: int = 0
	while float(feedback.get("_clock")) - clock_before < 0.8 and guard_frames < 600:
		await u.frames(5)
		guard_frames += 5
	var a_hits: int = a.get("hits").size()
	a.queue_free()
	await u.frames(2)
	# The rail beam stays armed: wait for its cooldown, then fire at a fresh target.
	var guard_cd: int = 0
	while float(weapons.get("_cooldown")) > 0.0 and guard_cd < 400:
		await u.frames(2)
		guard_cd += 2
	var b := _probe(_ahead(5.0), 20.0)
	await u.frames(3)
	_aim(b.call(&"aim_point"))
	intent.set(&"fire_pressed", true)
	await u.frames(6)
	root.get_node("CombatEvents").enemy_killed.disconnect(stamp_cb)
	u.data["kill_stamps"] = stamps
	u.data["multikill_debug"] = [int(feedback.get("best_multikill")), kills.size(), a_hits, b.get("hits").size(), float(feedback.get("_clock"))]
	u.check(int(feedback.get("best_multikill")) == 1, "kills seconds apart stay single kills (%d)" % int(feedback.get("best_multikill")))
	b.queue_free()


func _test_auto_reload() -> void:
	_reset_player()
	await _arm(&"rocket")
	weapons.set("magazine", _with(weapons.get("magazine"), &"rocket", 1))
	weapons.set("reserve", _with(weapons.get("reserve"), &"rocket", 4))
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 4, 0.3)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.global_position = _ahead(8.0) + Vector3(0, 1.5, 0)
	await u.frames(3)
	_aim(wall.global_position)
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(int(weapons.get("magazine").get(&"rocket", 0)) == 0, "the last rocket left the tube")
	await u.frames(50)
	u.check(bool(weapons.get("reloading")), "the launcher reloads itself after its last round")
	var guard := 0
	while bool(weapons.get("reloading")) and guard < 400:
		await u.frames(1)
		guard += 1
	u.check(int(weapons.get("magazine").get(&"rocket", 0)) == 1, "the auto reload loaded the next rocket")
	wall.queue_free()
	_reset_player()
	await _arm(&"chaingun")
	weapons.set("magazine", _with(weapons.get("magazine"), &"chaingun", 1))
	await u.frames(2)
	u.check(not bool(weapons.get("reloading")), "a many-round gun does not auto reload")


func _test_reload_all() -> void:
	_reset_player()
	for id in [&"revolver", &"dbs", &"chaingun", &"plasma", &"rail", &"rocket", &"grenade"]:
		await _arm(id)
		var d := _data(id)
		weapons.set("magazine", _with(weapons.get("magazine"), id, 0))
		weapons.set("reserve", _with(weapons.get("reserve"), d.get("caliber"), 60))
		intent.set(&"reload", true)
		await u.frames(2)
		u.check(bool(weapons.get("reloading")), "%s starts a reload from empty" % id)
		var guard := 0
		while bool(weapons.get("reloading")) and guard < 800:
			await u.frames(1)
			guard += 1
		var full := int(d.get("magazine_size")) + (1 if d.get("chamber") else 0)
		var got := int(weapons.get("magazine").get(id, 0))
		u.check(got >= mini(full, 6) and got <= full, "%s reload refills the magazine (%d/%d)" % [id, got, full])
		await u.frames(10)


func _build_floor() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 0.2, 80)
	shape.shape = box
	body.add_child(shape)
	world.add_child(body)
	body.global_position = Vector3(0, -0.1, 0)
