extends SceneTree
## M1 enemies (AC-08): keyboard warrior keeps 8-14 m and retreats, fires only after the 0.6 s
## windup, bolt speed/damage and lateral dodge, keyboard shatters at 30 damage and switches to
## smash, ranged token cap; attack tokens and state events. Colossus checks live in
## m1_enemies_colossus.gd (same arena helper).
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_enemies.gd --label IMP-03 --headless
## Fixture: the level is moved aside and a flat test floor is added; enemies are real scenes.

const Util = preload("res://tests/doom/check_util.gd")
const KEYBOARD := "res://game/enemies/KeyboardWarrior.tscn"
const KEYBOARD_C1 := "res://game/enemies/KeyboardWarriorC1.tscn"

var states: Array = []
var cues: Array = []
var hurt: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.enemy_state_changed.connect(func(e: Node3D, s: StringName) -> void: states.append([e, s]))
	bus.enemy_cue.connect(func(e: Node3D, c: StringName) -> void: cues.append([e, c]))
	bus.player_damaged.connect(func(a: float, _d: Vector3, s: StringName) -> void: hurt.append([a, s]))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var world: Node3D = game.get_node("World")
	player.call(&"set_input_owner", &"script")
	for e in level.call(&"members", &"enemy"):
		(e as Node3D).global_position = Vector3(900, 0, 900)
		(e as Node).process_mode = Node.PROCESS_MODE_DISABLED
	level.position = Vector3(600, 0, 600)
	_build_floor(world)
	await u.frames(2)

	# Scene variants load and use the real data resource.
	var scene_c2 := load(KEYBOARD) as PackedScene
	var scene_c1 := load(KEYBOARD_C1) as PackedScene
	u.check(scene_c2 != null and scene_c1 != null, "keyboard warrior C1/C2 scenes load")
	var c1_instance := scene_c1.instantiate() as Node3D
	world.add_child(c1_instance)
	u.check(c1_instance.get_node_or_null("Model") != null and String((c1_instance.get("data") as Resource).get("id")) == "keyboard", "keyboard C1 variant instantiates with the C1 model")
	u.check(c1_instance.get_node("Model").scene_file_path.ends_with("ENM-KEYBOARD-C1.tscn"), "keyboard C1 variant uses the C1 appearance model")
	u.check(c1_instance.find_child("ScreenGlitch", true, false) != null, "keyboard C1 gets the FX-02 screen head")
	c1_instance.queue_free()
	await u.frames(2)
	var kb: Node3D = _spawn(world, KEYBOARD, Vector3(0, 0, 10))
	u.check(String((kb.get("data") as Resource).get("id")) == "keyboard", "keyboard scene uses the keyboard data id")
	u.check(kb.find_child("ScreenGlitch", true, false) != null, "keyboard screen gets the FX-02 screen head")
	var head: Node = kb.get_node("HeadHitbox")
	u.check(head.is_in_group(&"weakpoint"), "monitor head is a weak point hitbox")
	u.check(kb.has_method(&"on_kicked") and kb.has_method(&"apply_knockback"), "enemy exposes kick/knockback API")

	# Idle -> notice -> keep distance: at 5 m it backs off, at 16 m it closes in.
	player.global_position = Vector3(0, 0.1, 5.0)
	kb.global_position = Vector3(0, 0, 0)
	kb.set("target", player)
	kb.call(&"_set_state", &"chase")
	await u.frames(180)
	u.data["retreat_distance"] = _flat(player, kb)
	u.check(_flat(player, kb) >= 7.5, "keyboard backs off towards its 8 m minimum (5 m -> %.2f)" % _flat(player, kb))
	player.global_position = Vector3(0, 0.1, 16.0)
	kb.global_position = Vector3(0, 0, 0)
	kb.set("target", player)
	kb.call(&"_set_state", &"chase")
	await u.frames(120)
	u.data["approach_distance"] = _flat(player, kb)
	u.check(_flat(player, kb) <= 15.0, "keyboard approaches from beyond 14 m")

	# Windup: no bolt before 0.6 s; a bolt exists after the 0.75 s fire marker.
	_cleanup_bolts()
	await u.frames(2)
	player.global_position = Vector3(0, 0.1, 0)
	kb.global_position = Vector3(0, 0, 10)
	kb.set("target", player)
	kb.set("_attack_cooldown", 0.0)
	kb.call(&"_set_state", &"chase")
	var windup_seen := states.size()
	var waited := 0
	while StringName(kb.get("state")) != &"windup" and waited < 90:
		await physics_frame
		waited += 1
	u.check(StringName(kb.get("state")) == &"windup", "keyboard starts a ranged windup at 10 m")
	var early_bolt := false
	for f in 33:
		await physics_frame
		if not _bolts().is_empty():
			early_bolt = true
	u.check(not early_bolt, "no bolt during the first 0.55 s of the windup")
	u.check(_has_state(kb, &"windup", windup_seen), "enemy_state_changed(windup) is emitted")
	await u.frames(20)
	var bolts := _bolts()
	u.check(not bolts.is_empty(), "keyboard fires its bolt after the windup")
	var bolt: Node3D = bolts[0] if not bolts.is_empty() else null
	if bolt != null:
		var p0 := bolt.global_position
		await u.frames(30)
		if is_instance_valid(bolt):
			var travelled := bolt.global_position.distance_to(p0)
			u.data["bolt_speed_measured"] = travelled / 0.5
			u.check(travelled >= 3.4 and travelled <= 4.6, "bolt travels ~8 m/s")

	# Bolt damage 14 and a lateral step dodges the next bolt.
	player.set("health", 100.0)
	hurt.clear()
	var t := 0
	while hurt.is_empty() and t < 180:
		await physics_frame
		t += 1
	u.data["bolt_hit_frames"] = t
	u.check(not hurt.is_empty() and is_equal_approx(float(hurt[0][0]), 14.0), "glitch bolt deals 14 damage")
	hurt.clear()
	kb.set("_attack_cooldown", 0.0)
	kb.call(&"_set_state", &"chase")
	while _bolts().is_empty() and t < 240:
		await physics_frame
		t += 1
	var dodge_bolt: Node3D = _bolts()[0] if not _bolts().is_empty() else null
	if dodge_bolt != null:
		player.global_position = Vector3(3.0, 0.1, player.global_position.z)
	await u.frames(60)
	u.check(hurt.is_empty(), "stepping sideways dodges the straight bolt")

	# Keyboard shatters at 30 damage (keyboard hitbox), then only smash remains.
	_cleanup_bolts()
	kb.set("health", 65.0)
	var kb_hitbox: Node3D = kb.get_node("KeyboardHitbox")
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", player)
	info.set("target", kb)
	info.set("position", kb_hitbox.global_position)
	info.set("normal", Vector3.FORWARD)
	info.set("direction", Vector3.FORWARD)
	info.set("damage", 30.0)
	info.set("weapon_id", &"glock17")
	info.set("distance", 3.0)
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)
	await u.frames(2)
	u.check(not bool(kb.get("_has_keyboard")), "30 damage to the keyboard hitbox shatters it")
	u.check(cues.any(func(c: Array) -> bool: return c[0] == kb and c[1] == &"keyboard_broken"), "keyboard_broken cue is emitted")
	var kb_screen := kb.find_child("ScreenGlitch", true, false)
	u.check(kb_screen != null and bool(kb_screen.get("_broken")), "keyboard screen head reacts to keyboard_broken")
	var keyboard_mesh: Node3D = kb.find_child("Keyboard", true, false)
	var shard: Node3D = kb.find_child("KeyboardShard", true, false)
	u.check(keyboard_mesh != null and not keyboard_mesh.visible and shard != null and shard.visible, "keyboard mesh swaps to the shard")
	# Smash: stand close, wait for the 1.53 s hit marker.
	player.global_position = Vector3(0, 0.1, 0)
	kb.global_position = Vector3(0, 0, 1.5)
	kb.set("target", player)
	kb.set("_attack_cooldown", 0.0)
	kb.call(&"_set_state", &"chase")
	player.set("health", 100.0)
	hurt.clear()
	t = 0
	while hurt.is_empty() and t < 150:
		await physics_frame
		t += 1
	u.data["smash_frames"] = t
	u.check(not hurt.is_empty() and is_equal_approx(float(hurt[0][0]), 15.0), "shattered keyboard only has the close smash (15)")
	u.check(t >= 85, "smash lands only after its ~1.53 s animation hit marker")

	# Ranged token pool: three keyboards at 10 m, at most two wind up together.
	_cleanup_bolts()
	for i in 2:
		var extra: Node3D = _spawn(world, KEYBOARD, Vector3(cos(i * 1.4) * 10.0, 0, sin(i * 1.4) * 10.0))
		extra.set("target", player)
		extra.call(&"hear_noise", player.global_position, player)
	player.global_position = Vector3(0, 0.1, 0)
	kb.global_position = Vector3(0, 0, 10)
	kb.set("health", 65.0)
	kb.set("target", player)
	kb.set("_has_keyboard", true)
	kb.set("_attack_cooldown", 0.0)
	kb.call(&"hear_noise", player.global_position, player)
	var tokens: Node = game.get_node("AttackTokens")
	var max_attackers := 0
	for f in 120:
		await physics_frame
		var attacking := 0
		for e in get_nodes_in_group(&"enemy"):
			if e == null or not is_instance_valid(e) or not (e as Node).is_inside_tree():
				continue
			var st := StringName((e as Node).get("state"))
			if st == &"windup" or st == &"attack":
				attacking += 1
		max_attackers = maxi(max_attackers, attacking)
	u.data["max_ranged_attackers"] = max_attackers
	u.check(max_attackers >= 1 and max_attackers <= 2, "ranged tokens cap keyboard attackers at 2")
	u.check(int(tokens.call(&"count", &"ranged")) <= 2, "ranged token pool never exceeds capacity")

	# Keyboard kick: interrupt, slide about 3 m, clear the meta when the slide ends.
	var kicked: Node3D = _spawn(world, KEYBOARD, Vector3(40, 0, 40))
	kicked.set("target", player)
	kicked.call(&"_set_state", &"windup")
	var kick_before := kicked.global_position
	kicked.call(&"on_kicked", Vector3(0, 0, 1), player)
	u.check(StringName(kicked.get("state")) == &"stagger" and kicked.has_meta(&"kicked"), "keyboard kick interrupts and marks the enemy for the cabinet sensor")
	await u.frames(30)
	u.data["keyboard_kick_distance"] = _flat_v(kick_before, kicked.global_position)
	u.check(_flat_v(kick_before, kicked.global_position) > 1.2, "keyboard is knocked back about 3 m")
	await u.frames(20)
	u.check(not kicked.has_meta(&"kicked"), "keyboard kicked meta clears when the slide ends")

	# Scroller death presentation: normal kill leaves a ragdoll, a preset overkill bursts it.
	var normal: Node3D = _spawn(world, "res://game/enemies/Scroller.tscn", Vector3(100, 0, 100))
	normal.set("health", 5.0)
	var corpse_before := world.find_children("ScrollerCorpse*", "", true, false).size()
	var normal_info := _info(player, normal, 6.0, false)
	load("res://game/core/combat_rules.gd").call(&"resolve", normal_info, false, false)
	await u.frames(3)
	u.check(int(normal_info.get("tier")) == 3 and world.find_children("ScrollerCorpse*", "", true, false).size() == corpse_before + 1, "normal scroller kill leaves a ragdoll after the deferred death step")
	var burst: Node3D = _spawn(world, "res://game/enemies/Scroller.tscn", Vector3(110, 0, 100))
	burst.set("health", 5.0)
	var corpse_count := world.find_children("ScrollerCorpse*", "", true, false).size()
	var burst_info := _info(player, burst, 6.0, true)
	load("res://game/core/combat_rules.gd").call(&"resolve", burst_info, false, false)
	await u.frames(3)
	u.data["preset_overkill"] = burst_info.get("overkill")
	u.check(bool(burst_info.get("overkill")) and int(burst_info.get("tier")) == 4, "a preset overkill is kept and resolves to T4")
	u.check(not burst.visible and world.find_children("ScrollerCorpse*", "", true, false).size() == corpse_count, "overkill hides the body and spawns no corpse")

	# Kicked enemy into a real power cabinet: the meta-driven sensor detonates it.
	var box: Node3D = _spawn(world, "res://game/level/PowerBox.tscn", Vector3(40, 0, 40))
	var flung: Node3D = _spawn(world, "res://game/enemies/Scroller.tscn", Vector3(40, 1.0, 43))
	await u.frames(2)
	flung.set("target", player)
	flung.call(&"on_kicked", Vector3(0, 0, -1), player)
	await u.frames(50)
	u.check(bool(box.get("is_exploded")), "a kicked enemy flung into a power cabinet detonates it")
	u.finish("M1_ENEMIES_RESULT")


func _build_floor(world: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	body.add_child(shape)
	world.add_child(body)


func _spawn(world: Node3D, path: String, at: Vector3) -> Node3D:
	var node: Node3D = (load(path) as PackedScene).instantiate() as Node3D
	world.add_child(node)
	node.global_position = at
	return node


func _bolts() -> Array:
	var got: Array = []
	for n in get_nodes_in_group(&"enemy_projectile"):
		if is_instance_valid(n):
			got.append(n)
	return got


func _cleanup_bolts() -> void:
	for n in _bolts():
		(n as Node).queue_free()


func _flat(a: Node3D, b: Node3D) -> float:
	var d := a.global_position - b.global_position
	d.y = 0.0
	return d.length()


func _flat_v(a: Vector3, b: Vector3) -> float:
	var d := a - b
	d.y = 0.0
	return d.length()


func _has_state(enemy: Node3D, state_name: StringName, from_index: int) -> bool:
	for i in range(from_index, states.size()):
		if states[i][0] == enemy and states[i][1] == state_name:
			return true
	return false


func _info(attacker: Node3D, target: Node3D, damage: float, overkill: bool) -> Object:
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", attacker)
	info.set("target", target)
	info.set("position", target.call(&"aim_point"))
	info.set("normal", Vector3.UP)
	info.set("direction", Vector3.FORWARD)
	info.set("damage", damage)
	info.set("weapon_id", &"glock17")
	info.set("distance", 3.0)
	info.set("overkill", overkill)
	return info
