extends SceneTree
## D-27 automatic occult weapons: real pickups, CombatRules damage, occlusion, cooldowns and reset.

const Util = preload("res://tests/doom/check_util.gd")
const SCROLLER := "res://game/enemies/Scroller.tscn"

var u: Object
var game: Node
var world: Node3D
var player: Node3D
var system: Node
var hits: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	root.get_node("CombatEvents").hit_landed.connect(func(info: Object) -> void: hits.append(info))
	await u.enter_main(true, &"root")
	game = u.game_root()
	game.get_node("TutorialLayer/Tutorial").call(&"stop")
	player = game.get("player")
	player.call(&"set_input_owner", &"script")
	system = player.get_node("Occult")
	world = game.get_node("World")
	var level: Node3D = game.get("level")
	for enemy in level.call(&"members", &"enemy"):
		(enemy as Node).process_mode = Node.PROCESS_MODE_DISABLED
	u.check(system != null, "player owns an independent occult system")
	for id in [&"garlic_aura", &"holy_water", &"orbital_tome", &"holy_bolt"]:
		u.check(
				int(system.call(&"level_of", id)) == 0,
				"no free occult weapon at run start: %s" % id
		)
	var pads: Array = level.call(&"members", &"occult_pickup")
	u.data["c1_pads"] = pads.map(func(pad: Node) -> String: return String(pad.get("occult_id")))
	u.check(pads.size() == 4, "C1 places all four occult pads")
	for pad in pads:
		u.check(bool(pad.call(&"try_collect", player)), "real pad grants %s" % pad.get("occult_id"))
	await u.frames(3)
	u.check(system.get("tomes").size() == 2, "tome pickup creates two orbitals")
	system.call(&"collect", &"garlic_aura")
	system.call(&"collect", &"garlic_aura")
	u.check(
			int(system.call(&"level_of", &"garlic_aura")) == 3,
			"repeat pickups upgrade to level three"
	)
	system.call(&"collect", &"garlic_aura")
	u.check(int(system.call(&"level_of", &"garlic_aura")) == 3, "level three is the cap")
	system.call(&"collect", &"orbital_tome")
	system.call(&"collect", &"orbital_tome")
	await u.frames(3)
	u.check(system.get("tomes").size() == 3, "level-three tome adds a third orbital")
	var hud: Control = game.get_node("HudLayer/Hud")
	var bar: Control = hud.get_node("OccultBar")
	u.check(
			(bar.get_node("Garlic/Level") as Label).text == "3",
			"HUD shows the real upgraded level"
	)
	u.check(
			String(player.get_node("Weapons").get("current").get("id")) == "glock17",
			"occult pickups do not replace the held firearm"
	)
	level.position = Vector3(600, 0, 600)
	_build_floor()
	player.global_position = Vector3(0, 0.1, 0)
	player.set("velocity", Vector3.ZERO)
	await u.frames(3)

	await _test_garlic()
	await _test_water()
	await _test_tome()
	await _test_bolt()
	await _test_chapters()
	u.finish("M4_OCCULT_RESULT")


func _reset() -> void:
	system.call(&"reset_run")
	hits.clear()
	await u.frames(3)


func _enemy(at: Vector3) -> Node3D:
	var enemy := (load(SCROLLER) as PackedScene).instantiate() as Node3D
	world.add_child(enemy)
	enemy.global_position = at
	enemy.set("health", 1000.0)
	enemy.set("ammo_drop_chance", 0.0)
	enemy.set_physics_process(false)
	return enemy


func _test_garlic() -> void:
	await _reset()
	system.call(&"collect", &"garlic_aura")
	var enemy := _enemy(Vector3(0, 0, -2.5))
	await u.frames(28)
	var before := float(enemy.get("health"))
	u.check(before < 1000.0, "garlic automatically damages a nearby enemy")
	u.check(float(enemy.get("_disarm_left")) > 0.0, "garlic applies a timed disarm")
	u.check(_hit_count(&"garlic_aura") > 0, "garlic emits real hit_landed through CombatRules")
	enemy.call(&"_update_disarm", 1.0)
	u.check(
			is_zero_approx(float(enemy.get("_disarm_left"))),
			"disarm expires instead of permanently disabling AI"
	)
	var wall := _wall(Vector3(0, 1.5, -1.25))
	await u.frames(3)
	system.set(
			"cooldowns",
			{ &"garlic_aura": 0.0, &"holy_water": 0.0, &"orbital_tome": 0.0, &"holy_bolt": 0.0 }
	)
	await u.frames(28)
	u.data["garlic_wall_health"] = [before, float(enemy.get("health"))]
	u.check(is_equal_approx(float(enemy.get("health")), before), "wall blocks garlic aura damage")
	wall.queue_free()
	enemy.queue_free()
	await u.frames(2)


func _test_water() -> void:
	await _reset()
	system.call(&"collect", &"holy_water")
	var enemy := _enemy(Vector3(0, 0, -4))
	await u.frames(80)
	u.check(system.get("zones").size() == 1, "holy water creates a persistent zone")
	u.check(float(enemy.get("health")) <= 985.0, "holy water deals repeated damage-over-time ticks")
	u.check(_hit_count(&"holy_water") >= 2, "each water tick resolves a separate real hit")
	for i in 4:
		system.call(&"_fire_water")
	u.check(system.get("zones").size() <= 3, "holy water zones have a hard concurrency cap")
	for zone in system.get("zones"):
		zone.set("remaining", 0.03)
	await u.frames(5)
	system.call(&"prune_transients")
	u.check(
			system.get("zones").is_empty(),
			"expired water zones clean themselves and their registry"
	)
	enemy.queue_free()
	await u.frames(2)


func _test_tome() -> void:
	await _reset()
	system.call(&"collect", &"orbital_tome")
	await u.frames(2)
	var tome: Node3D = system.get("tomes")[0]
	var enemy := _enemy(tome.global_position - Vector3(0, 1.25, 0))
	await u.frames(12)
	u.check(float(enemy.get("health")) < 1000.0, "orbital contact deals real damage")
	var count := _hit_count(&"orbital_tome")
	await u.frames(20)
	u.check(
			_hit_count(&"orbital_tome") == count,
			"same-target tome cooldown prevents per-frame hits"
	)
	enemy.queue_free()
	await u.frames(2)


func _test_bolt() -> void:
	await _reset()
	system.call(&"collect", &"holy_bolt")
	var idle := _enemy(Vector3(-2, 0, -5))
	var attacker := _enemy(Vector3(2, 0, -8))
	attacker.set("state", &"windup")
	var chosen: Node3D = system.call(&"_best_target", 18.0, true)
	u.check(chosen == attacker, "holy bolt prioritizes an attacker over a closer idle enemy")
	attacker.set("state", &"idle")
	await u.frames(80)
	(
			u.data["bolt_debug"]
	) = {
		"hits": _hit_count(&"holy_bolt"),
		"idle_health": idle.get("health"),
		"attacker_health": attacker.get("health"),
		"projectiles": system.get("projectiles").size(),
		"bolt_cooldown": system.call(&"cooldown_of", &"holy_bolt"),
	}
	u.check(_hit_count(&"holy_bolt") > 0, "homing bolt hits a visible enemy")
	u.check(
			float(idle.get("health")) < 1000.0 or float(attacker.get("health")) < 1000.0,
			"homing bolt applies its real damage"
	)
	hits.clear()
	var wall := _wall(Vector3(0, 1.5, -3))
	system.set(
			"cooldowns",
			{ &"garlic_aura": 0.0, &"holy_water": 0.0, &"orbital_tome": 0.0, &"holy_bolt": 0.0 }
	)
	await u.frames(80)
	u.check(_hit_count(&"holy_bolt") == 0, "wall blocks targeting and homing projectile damage")
	wall.queue_free()
	idle.queue_free()
	attacker.queue_free()
	await u.frames(3)
	system.set(
			"cooldowns",
			{ &"garlic_aura": 0.0, &"holy_water": 0.0, &"orbital_tome": 0.0, &"holy_bolt": 0.0 }
	)
	player.set("overclock_on", true)
	u.check(
			float(system.call(&"cooldown_duration", &"holy_bolt"))
			< float(system.get("bolt_cooldown")),
			"overclock accelerates occult cooldowns"
	)
	var enemy := _enemy(Vector3(0, 0, -2))
	system.call(&"deal_hit", enemy, enemy.call(&"aim_point"), &"holy_bolt", 18.0)
	u.check(is_equal_approx(float(enemy.get("health")), 964.0), "overclock doubles occult damage")
	player.set("overclock_on", false)
	enemy.queue_free()
	await _reset()
	u.check(
			system.get("tomes").is_empty()
			and system.get("zones").is_empty()
			and system.get("projectiles").is_empty(),
			"reset removes every transient occult object"
	)


func _test_chapters() -> void:
	for spec in [
		[&"c2_m1", "res://game/levels/C2M1.tscn"],
		[&"c3_m1", "res://game/levels/C3M1.tscn"],
		[&"c4_m1", "res://game/levels/C4M1.tscn"],
	]:
		game.call(&"start_level", load(spec[1]) as PackedScene, false)
		await u.frames(5)
		var level: Node3D = game.get("level")
		var pads: Array = level.call(&"members", &"occult_pickup")
		u.check(pads.size() == 4, "%s places four occult pads" % spec[0])
		u.check(
				int(system.call(&"level_of", &"garlic_aura")) == 0,
				"%s resets the previous level's upgrades" % spec[0]
		)


func _hit_count(id: StringName) -> int:
	return hits.filter(func(info: Object) -> bool: return info.get("weapon_id") == id).size()


func _build_floor() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(50, 0.2, 50)
	shape.shape = box
	body.add_child(shape)
	world.add_child(body)
	body.global_position = Vector3(0, -0.1, 0)


func _wall(at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 3, 0.2)
	shape.shape = box
	body.add_child(shape)
	world.add_child(body)
	body.global_position = at
	return body
