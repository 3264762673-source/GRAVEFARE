extends SceneTree
## Combat rules (AC-02 events/tiers, AC-03 close-kill heal): Glock hit -> hit_landed tier 1,
## head shot -> tier 2 weak point, kill -> enemy_killed tier 3 and +10 health within 5 m,
## wounded -> execution (tier 4, +25 health, invulnerable), Scroller slap damages the player,
## attack tokens cap simultaneous melee attackers at 2.
##   engine-cli check run --project <game> --script <game>/tests/doom/m0_combat.gd --label IMP-01 --headless
## Fixture: enemies are teleported in front of the player and player health is set directly
## (setup only); every hit goes through the real aim ray, weapon and CombatRules path.

const Util = preload("res://tests/doom/check_util.gd")

var hits: Array = []
var kills: Array = []
var player_hurt: Array = []
var exec_events: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	await u.enter_main()
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var bus: Node = root.get_node("CombatEvents")
	bus.hit_landed.connect(func(info: Object) -> void: hits.append({"tier": info.get("tier"), "weak": info.get("is_weakpoint"), "killed": info.get("killed"), "weapon": info.get("weapon_id"), "damage": info.get("damage")}))
	bus.enemy_killed.connect(func(_e: Node3D, info: Object) -> void: kills.append(info.get("tier")))
	bus.player_damaged.connect(func(amount: float, _dir: Vector3, source: StringName) -> void: player_hurt.append([amount, source]))
	bus.execution_started.connect(func(_e: Node3D) -> void: exec_events.append("start"))
	bus.execution_finished.connect(func(_e: Node3D) -> void: exec_events.append("finish"))
	player.call(&"set_input_owner", &"script")
	var intent: Object = player.get("intent")
	var weapons: Node = player.get_node("Weapons")
	weapons.call(&"set_seed", 7)
	# The whole map now also has keyboard warriors and a colossus (IMP-03); this check is
	# about Scroller rules, so select them by data.id instead of by array position.
	var enemies: Array = level.call(&"members", &"enemy").filter(func(e: Node) -> bool:
		var data: Object = e.get("data")
		return data != null and String(data.get("id")).begins_with("scroller"))
	u.data["enemies_in_level"] = enemies.size()
	u.check(enemies.size() >= 3, "C1M1 has Scrollers placed from the map")
	# Park every enemy far away so only the one under test acts.
	for e in enemies:
		_park(e)
	await u.frames(2)

	# --- Body shot at 4 m: tier 1, enemy survives.
	var a: Node3D = enemies[0]
	_place_in_front(player, a, 4.0)
	await u.frames(3)
	_aim_at(player, a.global_position + Vector3(0, 1.1, 0))
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(hits.size() == 1, "Glock shot hits the Scroller and emits hit_landed")
	if hits.size() >= 1:
		u.check(hits[0].tier == 1 and not hits[0].weak and hits[0].weapon == &"glock17", "body shot is tier 1 (light)")
	# --- Head shot: weak point, tier 2. (45 hp Scroller: restore full health so 36 leaves 9 = wounded.)
	a.set("health", 45.0)
	await u.frames(20)
	_aim_at(player, a.global_position + Vector3(0, 1.8, 0))
	intent.set(&"fire_pressed", true)
	await u.frames(3)
	u.check(hits.size() == 2 and hits[1].weak and hits[1].tier == 2, "head (glitch block) shot is a tier 2 weak-point hit")
	if hits.size() >= 2:
		u.check(is_equal_approx(float(hits[1].damage), 36.0), "weak point doubles Glock damage (18 -> 36)")
	# 36 of 45 -> 9 left -> wounded (<= 25 %) and executable.
	await u.frames(2)
	u.check(a.get("state") == &"wounded" and bool(a.call(&"is_executable")), "Scroller at <=25% health is wounded and executable")

	# --- Execution with the melee key: tier 4, heal +25, invulnerable while it plays.
	player.set("health", 50.0)
	_place_in_front(player, a, 1.6)
	await u.frames(2)
	_aim_at(player, a.global_position + Vector3(0, 1.2, 0))
	intent.set(&"melee", true)
	await u.frames(3)
	u.check(exec_events.has("start") and bool(player.get("invulnerable")), "melee key on a wounded Scroller starts an execution (player invulnerable)")
	await u.frames(45)
	u.check(exec_events.has("finish"), "execution finishes after ~0.6 s")
	u.check(kills.size() == 1 and kills[0] == 4, "execution kill is tier 4")
	u.check(is_equal_approx(float(player.get("health")), 75.0), "execution heals +25 (50 -> 75)")
	u.check(not bool(player.get("invulnerable")) and not bool(player.get("locked")), "control returns after the execution")

	# --- Close kill with the Glock: tier 3, +10 health within 5 m.
	var b: Node3D = enemies[1]
	player.set("health", 60.0)
	_place_in_front(player, b, 3.0)
	await u.frames(3)
	var kills_before := kills.size()
	for shot in 8:
		if kills.size() > kills_before:
			break
		_aim_at(player, b.global_position + Vector3(0, 1.1, 0))
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	u.check(kills.size() == kills_before + 1 and kills[-1] == 3, "Glock kill emits enemy_killed with tier 3")
	u.check(is_equal_approx(float(player.get("health")), 70.0), "kill within 5 m heals +10 (60 -> 70)")
	u.check(not bool(b.call(&"is_alive")), "killed Scroller is dead")

	# --- Far kill: no heal.
	var c: Node3D = enemies[2]
	player.set("health", 60.0)
	_place_in_front(player, c, 9.0)
	await u.frames(3)
	kills_before = kills.size()
	for shot in 10:
		if kills.size() > kills_before:
			break
		_aim_at(player, c.global_position + Vector3(0, 1.1, 0))
		intent.set(&"fire_pressed", true)
		await u.frames(10)
	u.check(kills.size() == kills_before + 1, "far Scroller dies to Glock fire")
	u.check(is_equal_approx(float(player.get("health")), 60.0), "kill beyond 5 m does not heal")

	# --- A Scroller attacks: windup then slap for 12.
	if enemies.size() >= 4:
		var d: Node3D = enemies[3]
		player.set("health", 100.0)
		_place_in_front(player, d, 1.4)
		d.call(&"hear_noise", player.global_position, player)
		var waited := 0
		while player_hurt.is_empty() and waited < 240:
			await physics_frame
			waited += 1
		u.data["slap_frames"] = waited
		u.check(not player_hurt.is_empty() and is_equal_approx(float(player_hurt[0][0]), 12.0), "Scroller slap deals 12 damage")
		u.check(waited >= 25, "slap lands only after the ~0.5 s windup")
		_park(d)

	# --- Attack tokens: at most 2 Scrollers attack at once.
	if enemies.size() >= 7:
		var tokens: Node = game.get_node("AttackTokens")
		var crowd: Array = [enemies[4], enemies[5], enemies[6]]
		player.set("health", 100.0)
		var max_attackers := 0
		for i in crowd.size():
			var e: Node3D = crowd[i]
			e.global_position = player.global_position + Vector3(cos(i * 2.1), 0, sin(i * 2.1)) * 1.3
			e.call(&"hear_noise", player.global_position, player)
		for f in 120:
			await physics_frame
			var attacking := 0
			for e in crowd:
				if e.get("state") == &"windup" or e.get("state") == &"attack":
					attacking += 1
			max_attackers = maxi(max_attackers, attacking)
		u.data["max_simultaneous_attackers"] = max_attackers
		u.check(max_attackers >= 1 and max_attackers <= 2, "attack tokens allow at most 2 melee attackers at once")
		u.check(int(tokens.call(&"count", &"melee")) <= 2, "token pool never exceeds capacity")
	u.data["hits"] = hits
	u.finish("M0_COMBAT_RESULT")


func _park(e: Node3D) -> void:
	e.global_position = Vector3(60, 0, 60) + Vector3(randf() * 4.0, 0, randf() * 4.0)
	e.set("target", null)
	e.call(&"_set_state", &"idle")


## Stand the enemy `dist` metres in front of the player's current facing, facing the player.
func _place_in_front(player: Node3D, e: Node3D, dist: float) -> void:
	var forward := -player.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	e.global_position = player.global_position + forward * dist
	e.rotation.y = atan2(forward.x, forward.z)
	e.set("velocity", Vector3.ZERO)


## Point the camera at a world point (sets yaw and pitch directly; test setup only).
func _aim_at(player: Node3D, point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var to := point - eye
	player.rotation.y = atan2(-to.x, -to.z)
	var flat := Vector2(to.x, to.z).length()
	var pitch := atan2(to.y, flat)
	player.set("pitch", pitch)
	(player.get_node("Head") as Node3D).rotation.x = pitch
