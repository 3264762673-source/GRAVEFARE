extends SceneTree
## SQ-BOT acceptance (docs/execution/SQ-BOT.md): AI teammates drive their SquadHero only through
## HeroIntent. Checks follow distance, visible vs walled-off targets, reviving the downed player
## within 6 s, leaving red circles, holding the charging teleporter circle, PATCH judgment when
## hurt, DAEMON turret during a charge, stuck recovery without teleporting, clear() / single
## writer, default teammate order, name plate, then a 3-minute bots-only session (no stalls, no
## wall clipping, no errors) with per-frame AI cost.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_bot_check.gd --label SQ-BOT --headless --timeout 600
## Fixture notes: heroes, enemies and health are placed/set directly as test setup; every bot
## action goes through BotBrain -> HeroIntent -> SquadHero. The idle player is script-owned.

const SCENE := "res://tests/squad/SqBotTest.tscn"
const HEROES := {
	&"root": "res://game/squad/heroes/HeroRoot.tscn",
	&"sudo": "res://game/squad/heroes/HeroSudo.tscn",
	&"daemon": "res://game/squad/heroes/HeroDaemon.tscn",
	&"patch": "res://game/squad/heroes/HeroPatch.tscn",
}
const CHASER := "res://tests/squad/fixtures/ChaserEnemy.tscn"

var out_dir: String = OS.get_environment("CHECK_OUT")
var data: Dictionary = {}
var failures: Array[String] = []
var passes: int = 0
var scene: Node3D
var brain_script: GDScript
var dummy: Node3D
var chaser: Node3D
var tp: Node3D
var used: Array = []
var teleports: int = 0


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func seconds(s: float) -> void:
	await frames(int(ceil(s * 60.0)))


func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	brain_script = load("res://game/squad/bots/bot_brain.gd") as GDScript
	scene = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	var region: NavigationRegion3D = scene.get_node("NavigationRegion3D")
	region.bake_navigation_mesh(false)
	await frames(3)
	data["navmesh_polygons"] = region.navigation_mesh.get_polygon_count()
	check(region.navigation_mesh.get_polygon_count() > 0, "test navmesh baked")
	dummy = scene.get_node("Enemies/Dummy")
	chaser = scene.get_node("Enemies/Chaser")
	tp = scene.get_node("Teleporter")
	root.get_node("SquadEvents").skill_used.connect(func(h: Node3D, slot: StringName, id: StringName) -> void: used.append([h, slot, id]))
	_test_static()
	await _test_follow()
	await _test_sight()
	await _test_revive()
	await _test_evade()
	await _test_zone()
	await _test_skills()
	await _test_stuck()
	await _test_handover()
	if not OS.get_cmdline_user_args().has("--no-session"):
		await _test_session()
	else:
		data["session"] = "skipped (--no-session)"
	await _shot()
	_finish()


# --- Fixture helpers ----------------------------------------------------------------------------

func spawn_hero(id: StringName, pos: Vector3, bot: bool, seed_value: int = 5) -> Node3D:
	var hero: Node3D = (load(HEROES[id]) as PackedScene).instantiate() as Node3D
	hero.set(&"rng_seed", seed_value)
	scene.get_node("Heroes").add_child(hero)
	hero.global_position = pos
	if bot:
		var brain: Node = (load("res://game/squad/bots/BotBrain.tscn") as PackedScene).instantiate()
		brain.set(&"rng_seed", seed_value * 7 + 1)
		hero.add_child(brain)
	else:
		hero.call(&"set_input_owner", &"script")
	await frames(3)
	return hero


func brain_of(hero: Node3D) -> Node:
	for c in hero.get_children():
		if c.get_script() == brain_script:
			return c
	return null


func clear_heroes() -> void:
	for h in scene.get_node("Heroes").get_children():
		h.queue_free()
	for n in scene.get_node("Heroes").get_parent().get_children():
		if n.is_in_group(&"squad_deployable") or n.has_method(&"launch"):
			n.queue_free()
	await frames(2)


func park_enemies() -> void:
	dummy.call(&"reset_dummy")
	dummy.global_position = Vector3(200, 0, 200)
	chaser.global_position = Vector3(210, 0, 200)
	chaser.set(&"chase", false)


## Max flat distance moved in one physics frame while sampling (wall clipping / teleport check).
func track_step(heroes: Array, seconds_total: float, sample: Callable = Callable()) -> float:
	var last: Array[Vector3] = []
	for h in heroes:
		last.append((h as Node3D).global_position)
	var worst: float = 0.0
	for i in int(seconds_total * 60.0):
		await physics_frame
		for k in heroes.size():
			var h: Node3D = heroes[k]
			if not is_instance_valid(h):
				continue
			var step: float = flat(h.global_position, last[k])
			if step > worst:
				worst = step
				data["worst_step_detail"] = {"hero": String(h.get(&"hero_id")), "frame": i, "from": last[k], "to": h.global_position}
			if step > 0.45:
				var log: Array = data.get("big_steps", [])
				if log.size() < 12:
					log.append([String(h.get(&"hero_id")), i, snappedf(step, 0.01), h.global_position])
				data["big_steps"] = log
			last[k] = h.global_position
		if sample.is_valid():
			sample.call(i)
	return worst


# --- Tests --------------------------------------------------------------------------------------

func _test_static() -> void:
	var ids: Array[StringName] = brain_script.call(&"default_bot_ids", &"root")
	check(ids == [&"patch", &"daemon"], "default bots for ROOT: patch, daemon")
	ids = brain_script.call(&"default_bot_ids", &"patch")
	check(ids == [&"root", &"daemon"], "default bots for PATCH: root, daemon")
	ids = brain_script.call(&"default_bot_ids", &"sudo")
	check(ids == [&"patch", &"root"], "default bots for SUDO: patch, root")


func _test_follow() -> void:
	park_enemies()
	var player: Node3D = await spawn_hero(&"sudo", Vector3(0, 0, 0), false)
	var bot: Node3D = await spawn_hero(&"root", Vector3(25, 0, 0), true, 3)
	var brain: Node = brain_of(bot)
	check(brain != null and bot.get(&"input_owner") == &"bot" and bool(bot.get(&"is_bot")), "brain attaches: input_owner bot, is_bot")
	var plate: Node = bot.get_node_or_null("BotNameplate")
	check(plate != null and String(plate.get(&"text")).contains("(AI)") or (plate != null and String(plate.get(&"text")).contains("（AI）")), "bot name plate shows (AI)")
	data["nameplate"] = String(plate.get(&"text")) if plate != null else ""
	await seconds(5.0)
	var d0: float = flat(bot.global_position, player.global_position)
	check(d0 >= 6.0 and d0 <= 14.5, "bot closes in to 6-14 m (%.1f)" % d0)
	# Player walks 30 m; bot keeps up and settles in the band.
	player.call(&"set_camera_basis", Basis.IDENTITY)
	player.get(&"intent").set(&"move", Vector2(0, 1))
	await seconds(4.0)
	player.get(&"intent").set(&"move", Vector2.ZERO)
	var samples: Array[float] = []
	for i in 8:
		await seconds(0.5)
		samples.append(flat(bot.global_position, player.global_position))
	data["follow_samples"] = samples
	var settled: Array[float] = samples.slice(2)
	check(settled.all(func(x: float) -> bool: return x >= 5.5 and x <= 14.5), "follow distance stays in 6-14 m after the player moves")
	await clear_heroes()


func _test_sight() -> void:
	park_enemies()
	# Wall at (20, 2, -20), 14 m wide along x. Bot south of the wall, dummy north of it.
	var player: Node3D = await spawn_hero(&"sudo", Vector3(20, 0, -10), false)
	var bot: Node3D = await spawn_hero(&"daemon", Vector3(22, 0, -12), true, 4)
	dummy.call(&"reset_dummy")
	dummy.global_position = Vector3(20, 0, -30)
	await seconds(3.0)
	var brain: Node = brain_of(bot)
	var known: Dictionary = brain.get(&"senses").get(&"known")
	check(not known.has(dummy), "dummy behind the wall is not known")
	check((dummy.get(&"hits") as Array).is_empty(), "dummy behind the wall is not shot")
	# Move the dummy into view: the bot shoots it.
	dummy.global_position = Vector3(32, 0, -14)
	var trace: Array = []
	for i in 6:
		await seconds(0.5)
		var b: Node = brain_of(bot)
		trace.append([b.call(&"goal_name"), snappedf(rad_to_deg(float(b.get(&"_yaw"))), 1.0), bool(bot.get(&"intent").get(&"primary")), b.get(&"senses").get(&"known").has(dummy), bot.global_position.snapped(Vector3(0.1, 0.1, 0.1))])
	data["sight_trace"] = trace
	var hits: int = (dummy.get(&"hits") as Array).size()
	data["visible_dummy_hits"] = hits
	check(hits > 5, "visible dummy is attacked (%d hits)" % hits)
	# Move it back behind the wall: the bot stops hitting it within its memory / no LOS.
	dummy.global_position = Vector3(20, 0, -30)
	dummy.call(&"reset_dummy")
	await seconds(1.0)
	var aim: Vector3 = bot.get(&"intent").get(&"aim_point")
	dummy.call(&"reset_dummy")
	await seconds(1.0)
	check((dummy.get(&"hits") as Array).is_empty(), "no hits through the wall after the dummy hides")
	data["aim_after_hide"] = aim
	await clear_heroes()


func _test_revive() -> void:
	park_enemies()
	var player: Node3D = await spawn_hero(&"root", Vector3(0, 0, 0), false)
	var bot: Node3D = await spawn_hero(&"patch", Vector3(10, 0, 5), true, 6)
	await seconds(2.0)
	player.call(&"take_damage", 9999.0, player.global_position + Vector3(0, 1, -3), &"test")
	check(bool(player.call(&"is_downed")), "player downed")
	var t: float = 0.0
	var revived_at: float = -1.0
	var brain: Node = brain_of(bot)
	var saw_revive_goal: bool = false
	while t < 8.0:
		await physics_frame
		t += 1.0 / 60.0
		if brain.call(&"goal_name") == &"revive":
			saw_revive_goal = true
		if not bool(player.call(&"is_downed")):
			revived_at = t
			break
	data["revive_seconds"] = revived_at
	check(saw_revive_goal, "bot switches to the revive goal")
	check(revived_at > 0.0 and revived_at <= 6.0, "bot revives the downed player within 6 s (%.2f s)" % revived_at)
	await seconds(0.5)
	check(not bool(bot.get(&"intent").get(&"interact")), "bot releases interact once the ally stands")
	await clear_heroes()


func _test_evade() -> void:
	park_enemies()
	var player: Node3D = await spawn_hero(&"root", Vector3(0, 0, 0), false)
	var bot: Node3D = await spawn_hero(&"sudo", Vector3(8, 0, 0), true, 7)
	await seconds(2.0)
	var c: Vector3 = bot.global_position
	root.get_node("SquadEvents").telegraph.emit(chaser, &"slam", c, 4.0, 2.0)
	await seconds(1.9)
	var out: float = flat(bot.global_position, c)
	data["evade_distance"] = out
	check(out > 4.0, "bot leaves the red circle before it lands (%.1f m from centre)" % out)
	await clear_heroes()


func _test_zone() -> void:
	park_enemies()
	var tpos: Vector3 = tp.global_position
	var player: Node3D = await spawn_hero(&"root", tpos + Vector3(5, 0, 0), false)
	var bot: Node3D = await spawn_hero(&"daemon", tpos + Vector3(30, 0, 10), true, 8)
	tp.set(&"charging", true)
	var t0: int = used.size()
	await seconds(8.0)
	var d: float = flat(bot.global_position, tpos)
	data["zone_distance"] = d
	check(d <= 16.0, "bot returns inside the 18 m teleporter circle (%.1f m)" % d)
	# Player leaves the circle: the bot stays in.
	player.global_position = tpos + Vector3(40, 0, 0)
	await seconds(4.0)
	d = flat(bot.global_position, tpos)
	check(d <= 18.0, "bot holds the circle while the player is outside (%.1f m)" % d)
	var turret: bool = false
	for e in used.slice(t0):
		if (e as Array)[0] == bot and (e as Array)[1] == &"mobility":
			turret = true
	check(turret, "DAEMON deploys a turret during the teleporter charge")
	tp.set(&"charging", false)
	await clear_heroes()


func _test_skills() -> void:
	park_enemies()
	var player: Node3D = await spawn_hero(&"root", Vector3(0, 0, 10), false)
	var bot: Node3D = await spawn_hero(&"patch", Vector3(4, 0, 12), true, 9)
	await seconds(1.0)
	var t0: int = used.size()
	bot.set(&"health", float(bot.call(&"max_health")) * 0.3)
	await seconds(1.5)
	var judged: bool = false
	for e in used.slice(t0):
		if (e as Array)[0] == bot and (e as Array)[1] == &"secondary":
			judged = true
	check(judged, "PATCH casts judgment when hurt")
	# Burst rule: ROOT bot with full burst and 6 enemies close -> slam.
	await clear_heroes()
	var p2: Node3D = await spawn_hero(&"sudo", Vector3(0, 0, -40), false)
	var rb: Node3D = await spawn_hero(&"root", Vector3(0, 0, -36), true, 10)
	var pack: Array[Node3D] = []
	for i in 6:
		var e: Node3D = (load(CHASER) as PackedScene).instantiate() as Node3D
		e.set(&"chase", false)
		e.set(&"max_health", 5000.0)
		scene.get_node("Enemies").add_child(e)
		e.global_position = rb.global_position + Vector3(cos(i) * 4.0, 0, -3.0 + sin(i) * 3.0)
		pack.append(e)
	rb.set(&"burst", 100.0)
	t0 = used.size()
	await seconds(2.0)
	var slammed: bool = false
	for e in used.slice(t0):
		if (e as Array)[0] == rb and (e as Array)[1] == &"burst":
			slammed = true
	check(slammed, "bot bursts with 6 enemies within 10 m")
	for e in pack:
		e.queue_free()
	await clear_heroes()


func _test_stuck() -> void:
	park_enemies()
	# Navigation off for this bot (empty map) so it walks straight into the wall and must recover.
	var player: Node3D = await spawn_hero(&"sudo", Vector3(20, 0, -34), false)
	var bot: Node3D = await spawn_hero(&"root", Vector3(20, 0, -8), true, 11)
	var brain: Node = brain_of(bot)
	var agent: NavigationAgent3D = bot.get_node("BotNavAgent")
	var empty_map: RID = NavigationServer3D.map_create()
	agent.set_navigation_map(empty_map)
	# Wall body: centre (20, -20), 14 x 1 m. Any frame with the capsule centre inside it = clipping.
	var inside: Array = [0]
	var probe := func(_i: int) -> void:
		var p: Vector3 = bot.global_position
		if absf(p.x - 20.0) < 7.0 and absf(p.z + 20.0) < 0.5:
			inside[0] += 1
	var worst: float = await track_step([bot], 14.0, probe)
	data["stuck_recoveries"] = int(brain.get(&"recover_count"))
	data["stuck_max_step"] = worst
	check(int(brain.get(&"recover_count")) >= 1, "stuck bot starts recovery")
	check(worst < 0.5, "recovery never teleports (max step %.2f m)" % worst)
	data["stuck_frames_inside_wall"] = inside[0]
	check(inside[0] == 0, "bot never enters the wall body")
	# With navigation back, it routes around the wall to the player.
	agent.set_navigation_map(bot.get_world_3d().navigation_map)
	NavigationServer3D.free_rid(empty_map)
	await seconds(10.0)
	var d: float = flat(bot.global_position, player.global_position)
	data["stuck_after_nav"] = d
	check(d <= 15.0, "with navigation the bot routes around the wall (%.1f m)" % d)
	await clear_heroes()


func _test_handover() -> void:
	park_enemies()
	var player: Node3D = await spawn_hero(&"root", Vector3(0, 0, 0), false)
	var bot: Node3D = await spawn_hero(&"daemon", Vector3(10, 0, 0), true, 12)
	dummy.global_position = Vector3(14, 0, -6)
	await seconds(2.0)
	var brain: Node = brain_of(bot)
	check(bool(bot.get(&"intent").get(&"primary")), "bot is firing before handover")
	# Another writer takes the hero: the brain stops writing.
	bot.call(&"set_input_owner", &"script")
	await frames(3)
	var it: Object = bot.get(&"intent")
	check(not bool(it.get(&"primary")) and (it.get(&"move") as Vector2) == Vector2.ZERO, "handover clears held input")
	await frames(10)
	check(not bool(it.get(&"primary")), "brain does not write while another owner holds the hero")
	bot.call(&"set_input_owner", &"bot")
	await seconds(1.0)
	brain.call(&"detach")
	await frames(2)
	check(not bool(it.get(&"primary")) and not bool(it.get(&"interact")) and (it.get(&"move") as Vector2) == Vector2.ZERO and bot.get(&"input_owner") == &"none", "detach() clears all input and releases ownership")
	await clear_heroes()


func _test_session() -> void:
	park_enemies()
	var player: Node3D = await spawn_hero(&"sudo", Vector3(0, 0, 0), false)
	var b1: Node3D = await spawn_hero(&"patch", Vector3(-6, 0, 6), true, 21)
	var b2: Node3D = await spawn_hero(&"daemon", Vector3(6, 0, 6), true, 22)
	var enemies: Array[Node3D] = []
	var spots: Array[Vector3] = [Vector3(30, 0, 30), Vector3(-30, 0, 10), Vector3(10, 0, -40), Vector3(-25, 0, -25), Vector3(35, 0, -10), Vector3(0, 0, 40)]
	for s in spots:
		var e: Node3D = (load(CHASER) as PackedScene).instantiate() as Node3D
		e.set(&"respawn", true)
		e.set(&"speed", 2.5)
		e.set(&"damage", 3.0)
		scene.get_node("Enemies").add_child(e)
		e.global_position = s
		enemies.append(e)
	var brains: Array[Node] = [brain_of(b1), brain_of(b2)]
	for b in brains:
		b.set(&"cost_max_usec", 0)
		b.set(&"cost_total_usec", 0)
		b.set(&"cost_samples", 0)
	var downs: Array = [0]
	var revives: Array = [0]
	root.get_node("SquadEvents").hero_downed.connect(func(_h: Node3D) -> void: downs[0] += 1)
	root.get_node("SquadEvents").hero_revived.connect(func(_h: Node3D, _b: Node3D) -> void: revives[0] += 1)
	var stall: Array = [0.0, 0.0]
	var stall_max: Array = [0.0, 0.0]
	var lastp: Array[Vector3] = [b1.global_position, b2.global_position]
	var goals: Dictionary = {}
	var bots: Array = [b1, b2]
	# Player wanders between waypoints every 20 s; once every minute a red circle lands on a bot.
	var waypoints: Array[Vector3] = [Vector3(0, 0, 0), Vector3(25, 0, -5), Vector3(-15, 0, 25), Vector3(-30, 0, -30), Vector3(15, 0, 30), Vector3(0, 0, -20)]
	var frame_cb := func(i: int) -> void:
		var t: float = float(i) / 60.0
		var wp: Vector3 = waypoints[int(t / 20.0) % waypoints.size()]
		var to: Vector3 = wp - player.global_position
		to.y = 0.0
		player.call(&"set_camera_basis", Basis.IDENTITY)
		player.get(&"intent").set(&"move", Vector2(to.x, -to.z).normalized() * 0.8 if to.length() > 2.0 else Vector2.ZERO)
		if i % 3600 == 1800:
			root.get_node("SquadEvents").telegraph.emit(enemies[0], &"slam", b1.global_position, 4.0, 1.8)
		# Twice per session the idle player is downed (fixture): the bots must come and revive.
		if i == 2400 or i == 7200:
			player.call(&"take_damage", 99999.0, player.global_position + Vector3(0, 1, -2), &"test")
		if i % 30 == 0:
			for k in 2:
				var b: Node3D = bots[k]
				var g: StringName = brains[k].call(&"goal_name")
				goals[g] = int(goals.get(g, 0)) + 1
				var moved: float = flat(b.global_position, lastp[k])
				lastp[k] = b.global_position
				var wants_move: bool = brains[k].get(&"move_target") != Vector3.INF
				if wants_move and moved < 0.2 and bool(b.call(&"is_alive")) and not bool(b.call(&"is_downed")):
					stall[k] += 0.5
					stall_max[k] = maxf(stall_max[k], stall[k])
				else:
					stall[k] = 0.0
	# Settle spawn overlap first, then measure the bots only (the idle player is not the subject).
	await frames(10)
	lastp = [b1.global_position, b2.global_position]
	var worst: float = await track_step([b1, b2], 180.0, frame_cb)
	var r: Dictionary = {}
	r["max_step_m"] = worst
	r["stall_max_s"] = stall_max
	r["goal_samples"] = goals
	r["downs"] = downs[0]
	r["revives"] = revives[0]
	var kills: int = 0
	for e in enemies:
		kills += int(e.get(&"hits"))
	r["enemy_hits_taken"] = kills
	var costs: Array = []
	for b in brains:
		var samples: int = maxi(int(b.get(&"cost_samples")), 1)
		costs.append({"avg_usec": float(b.get(&"cost_total_usec")) / float(samples), "max_usec": int(b.get(&"cost_max_usec")), "samples": samples, "recoveries": int(b.get(&"recover_count"))})
	r["ai_cost"] = costs
	data["session"] = r
	# Fastest legit move for PATCH/DAEMON is the light leap: 7 m / 0.3 s = 0.39 m per frame.
	check(worst < 0.5, "3 min session: no teleport / wall clip (max step %.2f m)" % worst)
	check(stall_max[0] < 6.0 and stall_max[1] < 6.0, "3 min session: no bot stalls over 6 s (%s)" % str(stall_max))
	check(kills > 30, "3 min session: bots fight (%d hits on enemies)" % kills)
	check(bool(b1.call(&"is_alive")) or bool(b2.call(&"is_alive")), "3 min session: squad alive at the end")
	check(revives[0] >= 2 and bool(player.call(&"is_alive")) and not bool(player.call(&"is_downed")), "3 min session: bots revive the downed player both times (%d revives)" % revives[0])
	for b in brains:
		check(float(b.get(&"cost_total_usec")) / float(maxi(int(b.get(&"cost_samples")), 1)) < 1500.0, "AI average cost per frame under 1.5 ms")
	for e in enemies:
		e.queue_free()
	await clear_heroes()


func _shot() -> void:
	if DisplayServer.get_name() == "headless":
		data["screenshot"] = "skipped (headless)"
		return
	park_enemies()
	var player: Node3D = await spawn_hero(&"sudo", Vector3(0, 0, 0), false)
	var b1: Node3D = await spawn_hero(&"patch", Vector3(-8, 0, 8), true, 31)
	var b2: Node3D = await spawn_hero(&"daemon", Vector3(8, 0, 8), true, 32)
	dummy.global_position = Vector3(4, 0, -12)
	await seconds(3.0)
	var cam: Camera3D = scene.get_node("Camera3D")
	var mid: Vector3 = (player.global_position + b1.global_position + b2.global_position) / 3.0
	cam.global_position = mid + Vector3(0, 9, 22)
	cam.look_at(mid + Vector3(0, 1, -2), Vector3.UP)
	await process_frame
	await RenderingServer.frame_post_draw
	var path: String = out_dir.path_join("sq_bot_squad.png")
	root.get_viewport().get_texture().get_image().save_png(path)
	data["screenshot"] = path
	data["bots_in_shot"] = [b1.global_position, b2.global_position]
	# Close-up of a bot name plate (robot mark + hero name + AI tag).
	cam.global_position = b2.global_position + Vector3(0, 2.4, 4.5)
	cam.look_at(b2.global_position + Vector3(0, 1.8, 0), Vector3.UP)
	await process_frame
	await RenderingServer.frame_post_draw
	var close: String = out_dir.path_join("sq_bot_nameplate.png")
	root.get_viewport().get_texture().get_image().save_png(close)
	data["screenshot_nameplate"] = close


func _finish() -> void:
	data["passes"] = passes
	data["failures"] = failures
	var ok: bool = failures.is_empty()
	var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": ok, "data": data}))
	file.close()
	print("SQ_BOT_RESULT checks=%d failures=%d" % [passes + failures.size(), failures.size()])
	quit(0 if ok else 1)
