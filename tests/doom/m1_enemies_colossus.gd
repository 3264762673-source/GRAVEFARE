extends SceneTree
## Traffic colossus and C2 scroller (AC-08): 1.0 s charge windup then 10 m/s charge, wall hit
## stuns for 2 s, heavy footfall cues, server pack x2.5 / 150 damage gate / pack_broken cue,
## execution only after the pack, heavy punch at the slam hit marker, heavy token cap,
## kick interrupts without displacement and clears its meta; death is always a T4 burst.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_enemies_colossus.gd --label IMP-03 --headless

const Util = preload("res://tests/doom/check_util.gd")
const COLOSSUS := "res://game/enemies/Colossus.tscn"
const SCROLLER_C2 := "res://game/enemies/ScrollerC2.tscn"

var states: Array = []
var cues: Array = []
var hurt: Array = []
var kills: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.enemy_state_changed.connect(func(e: Node3D, s: StringName) -> void: states.append([e, s]))
	bus.enemy_cue.connect(func(e: Node3D, c: StringName) -> void: cues.append([e, c]))
	bus.player_damaged.connect(func(a: float, _d: Vector3, s: StringName) -> void: hurt.append([a, s]))
	bus.enemy_killed.connect(func(e: Node3D, info: Object) -> void: kills.append([e, info]))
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
	_add_wall(world, Vector3(0, 1.5, -3.0), Vector3(10, 3, 1))
	await u.frames(2)

	var scene := load(COLOSSUS) as PackedScene
	u.check(scene != null, "colossus scene loads")
	var col: Node3D = _spawn(world, COLOSSUS, Vector3(0, 0, 10))
	u.check(String((col.get("data") as Resource).get("id")) == "colossus", "colossus uses the colossus data id")
	u.check(bool(col.get("death_bursts")), "colossus death is a T4 burst")
	u.check(col.get_node_or_null("PackHitbox") != null and col.get_node_or_null("PackHitbox").is_in_group(&"part_pack"), "colossus has a server pack hitbox")
	u.check(col.find_child("ScreenGlitch", true, false) != null, "colossus screen gets the FX-02 LOADING screen head")

	# Walk and heavy-step cues (charge disabled).
	player.global_position = Vector3(0, 0.1, 0)
	col.global_position = Vector3(0, 0, 12)
	col.set("target", player)
	col.set("_charge_cool", 99.0)
	col.call(&"hear_noise", player.global_position, player)
	await u.frames(90)
	var steps := cues.filter(func(c: Array) -> bool: return c[0] == col and c[1] == &"heavy_step")
	u.data["heavy_steps"] = steps.size()
	u.check(steps.size() >= 1, "walking colossus emits heavy_step footfall cues")

	# Charge windup: at least 1.0 s stationary, then ~10 m/s.
	col.global_position = Vector3(0, 0, 10)
	col.set("_charge_cool", 0.0)
	col.set("_attack_cooldown", 99.0)
	col.set("target", player)
	col.call(&"_set_state", &"chase")
	var waited := 0
	while StringName(col.get("state")) != &"windup" and waited < 90:
		await physics_frame
		waited += 1
	u.check(StringName(col.get("state")) == &"windup", "colossus starts the charge windup")
	var start_pos := col.global_position
	for f in 55:
		await physics_frame
	u.check(_flat(start_pos, col.global_position) < 0.25, "colossus holds still during the 1.0 s charge windup")
	u.check(_has_state(col, &"windup", 0), "enemy_state_changed(windup) is emitted for the charge")
	u.check(_has_cue(col, &"heavy_step"), "charge start emits a stomp cue")
	var windup_frames := 55
	waited = 0
	while StringName(col.get("state")) != &"attack" and waited < 60:
		await physics_frame
		waited += 1
	windup_frames += waited
	u.data["charge_windup_frames"] = windup_frames
	u.data["charge_state"] = String(col.get("state"))
	u.data["attack_clock"] = col.get("_attack_clock")
	u.data["attack_kind"] = String(col.get("_attack_kind"))
	u.data["charge_left"] = col.get("_charge_left")
	u.check(StringName(col.get("state")) == &"attack", "charge starts after the windup")
	u.check(windup_frames >= 55 and windup_frames <= 70, "charge windup lasts about 1.0 s")
	# Move the player out of the lane so the colossus reaches the wall behind them.
	player.global_position = Vector3(12, 0.1, 12)
	var p0 := col.global_position
	await u.frames(30)
	var charge_distance := _flat(p0, col.global_position)
	u.data["charge_speed_measured"] = charge_distance / 0.5
	u.check(charge_distance >= 4.0 and charge_distance <= 5.6, "charge travels ~10 m/s")
	waited = 0
	while StringName(col.get("state")) != &"stunned" and waited < 120:
		await physics_frame
		waited += 1
	u.check(StringName(col.get("state")) == &"stunned", "charge into a wall stuns the colossus")
	u.check(_has_cue(col, &"wall_impact"), "wall_impact cue is emitted")
	var stunned_start := 0
	for f in 110:
		await physics_frame
		if StringName(col.get("state")) == &"stunned":
			stunned_start += 1
	u.check(stunned_start >= 100, "stun lasts about 2 s")
	waited = 0
	while StringName(col.get("state")) == &"stunned" and waited < 80:
		await physics_frame
		waited += 1
	u.check(StringName(col.get("state")) != &"stunned", "colossus recovers after the stun")

	# Server pack: x2.5, 150 cumulative damage, pack_broken cue, then execution gate.
	var packed: Node3D = _spawn(world, COLOSSUS, Vector3(20, 0, 20))
	packed.set("target", null)
	var pack_hitbox: Node3D = packed.get_node("PackHitbox")
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("attacker", player)
	info.set("target", packed)
	info.set("position", pack_hitbox.global_position)
	info.set("normal", Vector3.FORWARD)
	info.set("direction", Vector3.FORWARD)
	info.set("damage", 10.0)
	info.set("weapon_id", &"glock17")
	info.set("distance", 4.0)
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)
	await u.frames(2)
	u.check(is_equal_approx(float(info.get("damage")), 25.0) and bool(info.get("is_weakpoint")) and StringName(info.get("region")) == &"backpack", "server pack multiplies ranged damage by 2.5 (10 -> 25)")
	u.check(is_equal_approx(float(packed.get("health")), 425.0), "pack hit also damages the colossus body")
	var melee: Object = load("res://game/core/hit_info.gd").new()
	melee.set("attacker", player)
	melee.set("target", packed)
	melee.set("position", pack_hitbox.global_position)
	melee.set("normal", Vector3.FORWARD)
	melee.set("direction", Vector3.FORWARD)
	melee.set("damage", 10.0)
	melee.set("weapon_id", &"axe")
	melee.set("is_melee", true)
	melee.set("distance", 2.0)
	load("res://game/core/combat_rules.gd").call(&"resolve", melee, false, false)
	await u.frames(1)
	u.check(is_equal_approx(float(melee.get("damage")), 10.0) and not bool(melee.get("is_weakpoint")), "melee hits do not count as a server pack region hit")
	# Intact pack still blocks execution at <=25 % health.
	packed.set("health", 100.0)
	u.check(not bool(packed.call(&"is_executable")), "colossus cannot be executed while the server pack is intact")
	packed.set("health", 450.0)
	for i in 5:
		var hit: Object = load("res://game/core/hit_info.gd").new()
		hit.set("attacker", player)
		hit.set("target", packed)
		hit.set("position", pack_hitbox.global_position)
		hit.set("normal", Vector3.FORWARD)
		hit.set("direction", Vector3.FORWARD)
		hit.set("damage", 10.0)
		hit.set("weapon_id", &"glock17")
		hit.set("distance", 4.0)
		load("res://game/core/combat_rules.gd").call(&"resolve", hit, false, false)
		await u.frames(1)
	u.check(bool(packed.get("_pack_broken")), "150 cumulative pack damage breaks the pack")
	u.check(_has_cue(packed, &"pack_broken"), "pack_broken cue is emitted")
	var pack_mesh: Node3D = packed.find_child("ServerPack", true, false)
	u.check(pack_mesh != null and not pack_mesh.visible, "server pack mesh is hidden")
	packed.set("health", 100.0)
	u.check(bool(packed.call(&"is_executable")), "destroyed pack allows execution at <=25 % health")

	# Heavy punch at the slam hit marker (20 damage).
	var puncher: Node3D = _spawn(world, COLOSSUS, Vector3(-20, 0, 20))
	player.global_position = Vector3(-20, 0.1, 18)
	puncher.set("target", player)
	puncher.set("_charge_cool", 99.0)
	puncher.set("_attack_cooldown", 0.0)
	puncher.call(&"_set_state", &"chase")
	player.set("health", 100.0)
	hurt.clear()
	waited = 0
	while StringName(puncher.get("state")) != &"windup" and waited < 60:
		await physics_frame
		waited += 1
	u.check(StringName(puncher.get("state")) == &"windup", "colossus winds up the heavy punch in melee range")
	waited = 0
	while hurt.is_empty() and waited < 150:
		await physics_frame
		waited += 1
	u.data["punch_frames"] = waited
	u.check(not hurt.is_empty() and is_equal_approx(float(hurt[0][0]), 20.0), "heavy punch deals 20 damage")
	u.check(waited >= 100, "punch lands only after its ~1.8 s animation hit frame")

	# Heavy token: at most one colossus winds up / charges at a time.
	player.global_position = Vector3(0, 0.1, 0)
	player.set("health", 100.0)
	var first: Node3D = _spawn(world, COLOSSUS, Vector3(0, 0, 10))
	var second: Node3D = _spawn(world, COLOSSUS, Vector3(2, 0, 10))
	for c in [first, second]:
		(c as Node3D).set("target", player)
		(c as Node3D).set("_charge_cool", 0.0)
		(c as Node3D).call(&"hear_noise", player.global_position, player)
	var tokens: Node = game.get_node("AttackTokens")
	var max_attackers := 0
	for f in 120:
		await physics_frame
		var attacking := 0
		for c in [first, second]:
			if not is_instance_valid(c):
				continue
			var st := StringName((c as Node).get("state"))
			if st == &"windup" or st == &"attack":
				attacking += 1
		max_attackers = maxi(max_attackers, attacking)
	u.data["max_heavy_attackers"] = max_attackers
	u.check(max_attackers >= 1 and max_attackers <= 1, "heavy tokens allow one colossus attack at a time")
	u.check(int(tokens.call(&"count", &"heavy")) <= 1, "heavy token pool never exceeds capacity")

	# Kick: interrupt, no displacement, meta cleared after ~0.6 s; overclock shove moves it a little.
	var kicked: Node3D = _spawn(world, COLOSSUS, Vector3(40, 0, 20))
	kicked.set("target", player)
	kicked.call(&"_set_state", &"windup")
	var before := kicked.global_position
	kicked.call(&"on_kicked", Vector3(0, 0, 1), player)
	u.check(StringName(kicked.get("state")) == &"stagger", "colossus kick interrupts its attack")
	u.check(bool(kicked.get_meta(&"kicked", false)), "kicked meta is set for the cabinet sensor")
	await u.frames(40)
	u.check(_flat(before, kicked.global_position) < 0.25, "colossus kick does not knock it back")
	u.check(not kicked.has_meta(&"kicked"), "kicked meta clears after the flinch")
	before = kicked.global_position
	kicked.call(&"apply_knockback", Vector3(6, 0, 0))
	await u.frames(18)
	var shove := _flat(before, kicked.global_position)
	u.data["colossus_knockback"] = shove
	u.check(shove > 0.1 and shove < 1.5, "overclock knockback pushes the colossus a little")

	# Death: always T4 overkill, no ragdoll corpse.
	var victim: Node3D = _spawn(world, COLOSSUS, Vector3(60, 0, 20))
	var before_kills := kills.size()
	var kill_info: Object = load("res://game/core/hit_info.gd").new()
	kill_info.set("attacker", player)
	kill_info.set("target", victim)
	kill_info.set("position", victim.call(&"aim_point"))
	kill_info.set("normal", Vector3.UP)
	kill_info.set("direction", Vector3.FORWARD)
	kill_info.set("damage", 1000.0)
	kill_info.set("weapon_id", &"ak74n")
	kill_info.set("distance", 5.0)
	load("res://game/core/combat_rules.gd").call(&"resolve", kill_info, false, false)
	await u.frames(3)
	u.check(kills.size() == before_kills + 1 and int(kills[-1][1].get("tier")) == 4 and bool(kills[-1][1].get("overkill")), "colossus death is a T4 overkill")
	u.check(not victim.visible, "colossus body hides on the burst death")
	u.check(world.find_children("*ScrollerCorpse*", "", true, false).is_empty(), "burst death spawns no ragdoll corpse")
	var col_screen := victim.find_child("ScreenGlitch", true, false)
	u.check(col_screen != null and bool(col_screen.get("_dead")), "colossus LOADING screen bursts on death")

	# C2 scroller: same behaviour, C2 model, C2 ragdoll, base kick/knockback.
	var c2: Node3D = _spawn(world, SCROLLER_C2, Vector3(80, 0, 20))
	u.check(String((c2.get("data") as Resource).get("id")) == "scroller" and c2.get("ragdoll_scene") != null, "C2 scroller uses the scroller data id and a corpse scene")
	u.check(c2.get_node("HeadHitbox").is_in_group(&"weakpoint"), "C2 scroller head is a weak point")
	c2.set("target", player)
	c2.call(&"_set_state", &"windup")
	var c2_before := c2.global_position
	c2.call(&"on_kicked", Vector3(0, 0, 1), player)
	u.check(StringName(c2.get("state")) == &"stagger", "scroller kick interrupts its windup")
	await u.frames(30)
	u.data["scroller_kick_distance"] = _flat(c2_before, c2.global_position)
	u.check(_flat(c2_before, c2.global_position) > 1.2, "scroller is knocked back about 3 m")
	await u.frames(20)
	u.data["scroller_kick_left"] = c2.get("_kick_left")
	u.data["scroller_state"] = String(c2.get("state"))
	u.check(not c2.has_meta(&"kicked"), "scroller kicked meta clears when the slide ends")
	c2_before = c2.global_position
	c2.call(&"apply_knockback", Vector3(8, 0, 0))
	await u.frames(12)
	u.check(_flat(c2_before, c2.global_position) > 0.3, "overclock knockback pushes the scroller")

	u.finish("M1_ENEMIES_COLOSSUS_RESULT")


func _build_floor(world: Node3D) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(120, 1, 120)
	shape.shape = box
	shape.position = Vector3(0, -0.5, 0)
	body.add_child(shape)
	world.add_child(body)


func _add_wall(world: Node3D, at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	world.add_child(body)
	body.global_position = at


func _spawn(world: Node3D, path: String, at: Vector3) -> Node3D:
	var node: Node3D = (load(path) as PackedScene).instantiate() as Node3D
	world.add_child(node)
	node.global_position = at
	return node


func _flat(a: Vector3, b: Vector3) -> float:
	var d := a - b
	d.y = 0.0
	return d.length()


func _has_state(enemy: Node3D, state_name: StringName, from_index: int) -> bool:
	for i in range(from_index, states.size()):
		if states[i][0] == enemy and states[i][1] == state_name:
			return true
	return false


func _has_cue(enemy: Node3D, cue: StringName) -> bool:
	for c in cues:
		if c[0] == enemy and c[1] == cue:
			return true
	return false
