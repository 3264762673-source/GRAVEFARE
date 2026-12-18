extends SceneTree
## D36-PUSH check (rendered): push-forward drops (docs/design.md §6, docs/execution/D36-PUSH.md).
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_push_check.gd --label D36-PUSH --timeout 600
## Prints SQ_PUSH_RESULT checks=N failures=M and writes $CHECK_OUT/result.json.
## Covers: drop counts per size class; small-enemy chance against missing health over 200 seeded
## rolls (full / half health, melee bonus, cap); boss phase drops; contact pickup (full health
## keeps the core and emits nothing, missing health heals value % and credits the real gain;
## burst cores the same against full burst); lifetime, blink window, expiry signal and release;
## push.auto_credit control (no ground core, player credited, mode auto) and push.enabled = 0;
## pickup ids unique within a run and reset with a new run id; a live GameTuning change of
## push.health_core_value marked applied and restored; an AI teammate walking to a nearby core.
## Fixture: tests/squad/SqBotTest.tscn (floor, navmesh, RunState). The drops node runs without a
## RunFlow parent (require_flow = false); kills go through CombatRules.resolve() with HitInfo.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://tests/squad/SqBotTest.tscn"
const DROPS_SCRIPT := "res://game/squad/run/push_drops.gd"
const CORE_SCENE := "res://game/squad/run/PushCore.tscn"
const TEST_HERO := "res://tests/squad/SqRunHero.tscn"
const DUMMY := "res://tests/squad/RunDummyEnemy.tscn"
const HERO_ROOT := "res://game/squad/heroes/HeroRoot.tscn"
const BOT_BRAIN := "res://game/squad/bots/BotBrain.tscn"
const AUDIO := "res://audio/squad/SquadAudioDirector.tscn"
const GUIDE := "res://game/squad/hud/SquadGuide.tscn"

var u: RefCounted
var scene: Node3D
var drops: Node
var events: Node
var tuning: Node
var player: Node3D
var audio: Node
var guide: Control
var cues: Array = []
var spawned: Array = []
var taken: Array = []
var expired: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	events = root.get_node("/root/SquadEvents")
	tuning = root.get_node_or_null("/root/GameTuning")
	scene = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	var region: NavigationRegion3D = scene.get_node("NavigationRegion3D")
	region.bake_navigation_mesh(false)
	drops = Node.new()
	drops.set_script(load(DROPS_SCRIPT))
	drops.set(&"core_scene", load(CORE_SCENE))
	drops.set(&"require_flow", false)
	drops.name = "PushDrops"
	scene.add_child(drops)
	events.pickup_spawned.connect(_on_spawned)
	events.pickup_taken.connect(_on_taken)
	events.pickup_expired.connect(_on_expired)
	player = (load(TEST_HERO) as PackedScene).instantiate() as Node3D
	scene.get_node("Heroes").add_child(player)
	player.global_position = Vector3(0, 0.1, 0)
	player.call(&"set_input_owner", &"script")
	audio = (load(AUDIO) as PackedScene).instantiate()
	audio.set(&"menu_on_ready", false)
	scene.add_child(audio)
	audio.call(&"set_active_for_tests")
	audio.connect(
			&"cue_played",
			func(id: StringName, _at: Vector3, _positional: bool) -> void: cues.append(id)
	)
	var layer: CanvasLayer = CanvasLayer.new()
	scene.add_child(layer)
	guide = (load(GUIDE) as PackedScene).instantiate() as Control
	layer.add_child(guide)
	await u.frames(4)
	u.check(drops.get_script() != null and tuning != null, "drops node and GameTuning present")

	await _check_rules()
	await _check_kill_path()
	await _check_guide_and_audio()
	await _check_contact_health()
	await _check_contact_burst()
	await _check_lifetime()
	await _check_auto_and_enabled()
	await _check_ids()
	await _check_tuning()
	await _check_trace()
	await _check_bot()
	await _check_tune_boss_ring()
	await _check_tune_bot_yield()
	await _check_tune_supply_heal()
	await _shot()
	_cleanup()
	u.finish("SQ_PUSH_RESULT")


# --- Helpers ------------------------------------------------------------------------------------


func _on_spawned(
		pickup: Node3D,
		id: StringName,
		kind: StringName,
		value: float,
		pos: Vector3
) -> void:
	spawned.append({ "pickup": pickup, "id": id, "kind": kind, "value": value, "pos": pos })


func _on_taken(
		id: StringName,
		kind: StringName,
		hero: Node3D,
		credited: float,
		mode: StringName
) -> void:
	taken.append({ "id": id, "kind": kind, "hero": hero, "credited": credited, "mode": mode })


func _on_expired(id: StringName, kind: StringName, pos: Vector3) -> void:
	expired.append({ "id": id, "kind": kind, "pos": pos, "frame": Engine.get_physics_frames() })


func _reset_logs() -> void:
	spawned.clear()
	taken.clear()
	expired.clear()


func _cores() -> Array[Node]:
	return root.get_tree().get_nodes_in_group(&"push_core")


func _clear_cores() -> void:
	drops.call(&"clear_cores")
	await u.frames(2)


func _set_health_ratio(hero: Node3D, ratio: float) -> void:
	hero.set(&"health", float(hero.call(&"max_health")) * ratio)


## Replace GameTuning values (key -> value) through its own accept path; returns the original.
func _tune(values: Dictionary) -> Dictionary:
	var table: JSON = load("res://tuning/gameplay.json") as JSON
	var original: Dictionary = (table.data as Dictionary).duplicate(true)
	var changed: Dictionary = original.duplicate(true)
	for field: Dictionary in changed["fields"]:
		var key: String = String(field["key"])
		if values.has(key):
			field["value"] = float(values[key])
	tuning.call(&"_accept", changed, "sq-push-check", false)
	return original


func _kill(size: String, at: Vector3, melee: bool) -> void:
	var e: Node3D = (load(DUMMY) as PackedScene).instantiate() as Node3D
	e.set(&"size_name", size)
	e.set(&"active", false)
	scene.get_node("Enemies").add_child(e)
	e.global_position = at
	await u.frames(2)
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set(&"attacker", player)
	info.set(&"target", e)
	info.set(&"damage", 1.0e6)
	info.set(&"is_melee", melee)
	info.set(&"position", at)
	load("res://game/core/combat_rules.gd").call(&"resolve", info)
	await u.frames(1)


# --- Checks -------------------------------------------------------------------------------------


func _check_guide_and_audio() -> void:
	events.run_started.emit([] as Array[StringName], &"normal")
	await u.frames(1)
	_set_health_ratio(player, 1.0)
	var c1: Node3D = drops.call(
			&"spawn_drop",
			&"health",
			Vector3(14, 0.0, -14),
			Vector3.ZERO,
			&"test"
	)
	await u.frames(2)
	u.check(
			not bool(guide.call(&"has_fired", &"push_core")),
			"no push-core prompt while the player is above 90% health"
	)
	_set_health_ratio(player, 0.6)
	var c2: Node3D = drops.call(
			&"spawn_drop",
			&"health",
			Vector3(14, 0.0, -12),
			Vector3.ZERO,
			&"test"
	)
	await u.frames(2)
	var text: String = String(guide.call(&"current_text"))
	u.check(
			bool(guide.call(&"has_fired", &"push_core"))
			and guide.call(&"current_id") == &"push_core",
			"first landed repair core while hurt shows the push-core prompt"
	)
	u.check(
			text == "击杀会掉修复芯：走过去拿回生命" or text.begins_with("Kills drop repair cores"),
			"prompt text comes from i18n (%s)" % text
	)
	u.data["guide_text"] = text
	await _clear_cores()
	cues.clear()
	player.global_position = Vector3(0, 0.1, 0)
	_set_health_ratio(player, 0.5)
	drops.call(&"spawn_drop", &"health", Vector3(0.3, 0.0, 0.3), Vector3.ZERO, &"test")
	await u.frames(45)
	player.set(&"burst", 0.0)
	drops.call(&"spawn_drop", &"burst", Vector3(0.3, 0.0, 0.3), Vector3.ZERO, &"test")
	await u.frames(45)
	u.data["pickup_cues"] = cues.duplicate()
	u.check(
			cues.has(&"hero_revived") and cues.has(&"upgrade_gained"),
			"audio director plays the reused pickup cues (health -> hero_revived, burst -> upgrade_gained): %s"
			% str(cues)
	)
	player.set(&"burst", 0.0)
	await _clear_cores()


func _check_bot() -> void:
	player.global_position = Vector3(-25, 0.1, 25)
	var bot: Node3D = (load(HERO_ROOT) as PackedScene).instantiate() as Node3D
	bot.set(&"is_bot", true)
	scene.get_node("Heroes").add_child(bot)
	bot.global_position = Vector3(-20, 0.1, 20)
	var brain: Node = (load(BOT_BRAIN) as PackedScene).instantiate()
	brain.set(&"rng_seed", 11)
	bot.add_child(brain)
	await u.frames(10)
	bot.set(&"health", float(bot.call(&"max_health")) * 0.4)
	_reset_logs()
	var core: Node3D = drops.call(
			&"spawn_drop",
			&"health",
			Vector3(-14, 0.0, 16),
			Vector3.ZERO,
			&"test"
	)
	var start: int = Engine.get_physics_frames()
	var went: bool = false
	while Engine.get_physics_frames() - start < 300 and taken.is_empty():
		if brain.get(&"goal_node") == core:
			went = true
		await physics_frame
	var secs: float = (
			float(Engine.get_physics_frames() - start)
			/ float(Engine.physics_ticks_per_second)
	)
	u.check(went, "a bot below 60% health targets a repair core within 8 m")
	u.check(
			taken.size() == 1 and taken[0]["hero"] == bot,
			"the bot walks over and takes the core within 5 s (%.2f s)" % secs
	)
	u.data["bot_pickup_s"] = snappedf(secs, 0.01)
	# A healthy bot ignores cores.
	bot.set(&"health", float(bot.call(&"max_health")))
	_reset_logs()
	(
			core
	) = drops.call(
			&"spawn_drop",
			&"health",
			bot.global_position + Vector3(5, 0, 0),
			Vector3.ZERO,
			&"test"
	)
	await u.frames(60)
	u.check(brain.get(&"goal_node") != core, "a bot at full health does not go for a core")
	bot.queue_free()
	await _clear_cores()


## D36-TUNE push.boss_ring: phase cores land outside the boss body on the player's side; the
## control value 0 restores the old scatter around the boss centre.
func _check_tune_boss_ring() -> void:
	await _clear_cores()
	player.global_position = Vector3(0, 0.1, 0)
	_set_health_ratio(player, 0.5)
	var boss: Node3D = Node3D.new()
	var body: CollisionShape3D = CollisionShape3D.new()
	body.name = "Body"
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 4.0
	capsule.height = 10.0
	body.shape = capsule
	boss.add_child(body)
	scene.add_child(boss)
	boss.global_position = Vector3(12, 0, 0)
	var r: float = float(drops.call(&"boss_body_radius", boss))
	u.check(is_equal_approx(r, 4.0), "boss body radius read from its Body capsule (%.1f)" % r)
	_reset_logs()
	events.boss_phase.emit(boss, 2)
	await u.frames(40)
	var outside: int = 0
	var toward: int = 0
	var dists: Array[float] = []
	for s: Dictionary in spawned:
		var core: Node3D = s["pickup"] as Node3D
		if core == null:
			continue
		var land: Vector3 = core.get(&"land_position") as Vector3
		var d: float = Vector2(land.x - 12.0, land.z).length()
		dists.append(snappedf(d, 0.01))
		if d >= 4.0 + 1.0:
			outside += 1
		if land.x < 12.0:
			toward += 1
	u.data["boss_ring_dists"] = dists
	u.check(spawned.size() == 2 and outside == 2, "boss_ring=1: both phase cores land ≥ 1 m outside the 4 m body (%s)" % str(dists))
	u.check(toward == 2, "boss_ring=1: phase cores land on the player's side of the boss")
	await _clear_cores()
	var original: Dictionary = _tune({"push.boss_ring": 0})
	_reset_logs()
	events.boss_phase.emit(boss, 3)
	await u.frames(40)
	var inside: int = 0
	for s: Dictionary in spawned:
		var core: Node3D = s["pickup"] as Node3D
		if core != null:
			var land: Vector3 = core.get(&"land_position") as Vector3
			if Vector2(land.x - 12.0, land.z).length() < 4.0:
				inside += 1
	u.check(spawned.size() == 2 and inside == 2, "boss_ring=0 (control): old scatter inside the body radius")
	tuning.call(&"_accept", original, "sq-push-check", false)
	u.check(int(tuning.call(&"int_value", &"push.boss_ring")) == 1, "push.boss_ring restored to 1")
	boss.queue_free()
	await _clear_cores()


## D36-TUNE push.bot_yield: a hurt bot leaves a 修复芯 to the hurt player within 12 m (neither
## walks to it nor consumes it on contact); with the switch at 0 the bot takes it as before.
func _check_tune_bot_yield() -> void:
	await _clear_cores()
	player.global_position = Vector3(-24, 0.1, 20)
	_set_health_ratio(player, 0.4)
	var bot: Node3D = (load(HERO_ROOT) as PackedScene).instantiate() as Node3D
	bot.set(&"is_bot", true)
	scene.get_node("Heroes").add_child(bot)
	bot.global_position = Vector3(-20, 0.1, 20)
	var brain: Node = (load(BOT_BRAIN) as PackedScene).instantiate()
	brain.set(&"rng_seed", 12)
	bot.add_child(brain)
	await u.frames(10)
	bot.set(&"health", float(bot.call(&"max_health")) * 0.4)
	_reset_logs()
	var core: Node3D = drops.call(&"spawn_drop", &"health", Vector3(-16, 0.0, 20), Vector3.ZERO, &"test")
	await u.frames(20)
	u.check(bool(drops.call(&"reserved_for_player", core, bot)), "bot_yield=1: core 8 m from the hurt player is reserved")
	u.check(not bool(drops.call(&"reserved_for_player", core, player)), "the player's own pickup is never reserved")
	var targeted: bool = false
	for i in 120:
		if brain.get(&"goal_node") == core:
			targeted = true
		await physics_frame
	u.check(not targeted and taken.is_empty(), "bot_yield=1: the hurt bot does not go for the player's core")
	# Contact is refused too: put the bot on the core.
	bot.global_position = Vector3(-16, 0.1, 20)
	await u.frames(10)
	u.check(taken.is_empty() and is_instance_valid(core) and bool(core.call(&"is_available")), "bot_yield=1: bot standing on the core does not consume it")
	var original: Dictionary = _tune({"push.bot_yield": 0})
	await u.frames(10)
	u.check(taken.size() == 1 and taken[0]["hero"] == bot, "bot_yield=0 (control): the bot takes it as before")
	tuning.call(&"_accept", original, "sq-push-check", false)
	u.check(int(tuning.call(&"int_value", &"push.bot_yield")) == 1, "push.bot_yield restored to 1")
	bot.queue_free()
	await _clear_cores()


## D36-TUNE push.supply_heal: the supply station heals the panel percentage and its prompt shows
## it; default 40 matches RunTuning.supply_heal.
func _check_tune_supply_heal() -> void:
	var station: Node3D = Node3D.new()
	station.set_script(load("res://game/squad/run/supply_station.gd"))
	scene.add_child(station)
	await u.frames(1)
	var r0: float = float(station.call(&"heal_ratio"))
	var p0: String = String(station.call(&"prompt_text"))
	u.check(is_equal_approx(r0, 0.4) and p0.contains("40%"), "supply_heal default 40%% (%.2f, %s)" % [r0, p0])
	var original: Dictionary = _tune({"push.supply_heal": 25})
	player.global_position = Vector3(0, 0.1, 0)
	_set_health_ratio(player, 0.5)
	var hp0: float = float(player.get(&"health"))
	var used: bool = bool(station.call(&"interact", player))
	var gained: float = float(player.get(&"health")) - hp0
	var want: float = float(player.call(&"max_health")) * 0.25
	u.check(used and absf(gained - want) < 0.5, "supply_heal=25: station heals 25%% (%.1f of %.1f)" % [gained, want])
	station.set(&"used", false)
	u.check(String(station.call(&"prompt_text")).contains("25%"), "supply_heal=25: prompt shows 25%")
	tuning.call(&"_accept", original, "sq-push-check", false)
	u.check(is_equal_approx(float(tuning.call(&"number_value", &"push.supply_heal")), 40.0), "push.supply_heal restored to 40")
	station.queue_free()
	await u.frames(1)


func _check_rules() -> void:
	var results: Dictionary = {}
	var per_seed: Dictionary = {}
	var seeds: Array[int] = [1, 2, 3, 4, 5, 99, 2026]
	for row: Array in [
		["full", 0.0, false],
		["half", 0.5, false],
		["half_melee", 0.5, true],
		["empty_melee", 1.0, true],
	]:
		# 200 rolls per fixed seed, pooled over 7 seeds (a single seed's 200 rolls has σ ≈ 0.034
		# at p = 0.35; seed 12345 sat 3σ low in the first run, so one seed alone is not a gate).
		var total: int = 0
		var rates: Array = []
		for s in seeds:
			drops.call(&"reseed", s)
			var hits: int = 0
			for i in 200:
				var plan: Dictionary = drops.call(
						&"drops_for",
						&"small",
						bool(row[2]),
						float(row[1])
				)
				hits += int(plan["health"])
			total += hits
			rates.append(float(hits) / 200.0)
		results[row[0]] = float(total) / float(200 * seeds.size())
		per_seed[row[0]] = rates
	u.data["small_rates_pooled_1400"] = results
	u.data["small_rates_per_seed_200"] = per_seed
	u.check(
			absf(float(drops.call(&"small_chance", 0.0, false)) - 0.1) < 1e-5,
			"small chance at full health is 0.10"
	)
	u.check(
			absf(float(drops.call(&"small_chance", 0.5, false)) - 0.35) < 1e-5,
			"small chance at half health is 0.35"
	)
	u.check(
			absf(float(drops.call(&"small_chance", 0.5, true)) - 0.525) < 1e-5,
			"melee kill multiplies the chance by 1.5 (0.525)"
	)
	u.check(
			float(drops.call(&"small_chance", 1.0, true)) <= 0.9 + 1e-5,
			"small chance is capped at 0.9"
	)
	u.check(
			absf(float(results["full"]) - 0.1) <= 0.025,
			"7 seeds × 200 rolls at full health drop about 10%% (%.3f)" % float(results["full"])
	)
	u.check(
			absf(float(results["half"]) - 0.35) <= 0.04,
			"7 seeds × 200 rolls at half health drop about 35%% (%.3f)" % float(results["half"])
	)
	u.check(
			absf(float(results["half_melee"]) - 0.525) <= 0.04,
			"melee kills at half health drop about 52.5%% (×1.5) (%.3f)"
			% float(results["half_melee"])
	)
	u.check(
			absf(float(results["empty_melee"]) - 0.9) <= 0.025,
			"rolls at the cap drop about 90%% (%.3f)" % float(results["empty_melee"])
	)
	# Same seed, same stream: the roll sequence is reproducible.
	drops.call(&"reseed", 777)
	var a: Array = []
	for i in 20:
		a.append(int((drops.call(&"drops_for", &"small", false, 0.5) as Dictionary)["health"]))
	drops.call(&"reseed", 777)
	var b: Array = []
	for i in 20:
		b.append(int((drops.call(&"drops_for", &"small", false, 0.5) as Dictionary)["health"]))
	u.check(a == b, "the same run seed reproduces the same small-drop rolls")
	var med: Dictionary = drops.call(&"drops_for", &"medium", false, 0.0)
	var med_m: Dictionary = drops.call(&"drops_for", &"medium", true, 0.0)
	var large: Dictionary = drops.call(&"drops_for", &"large", false, 0.0)
	u.check(
			int(med["health"]) == 1 and int(med["burst"]) == 0,
			"medium kill: 1 health core (%s)" % str(med)
	)
	u.check(
			int(med_m["health"]) == 1 and int(med_m["burst"]) == 1,
			"medium melee kill: 1 health + 1 burst core (%s)" % str(med_m)
	)
	u.check(
			int(large["health"]) == 3 and int(large["burst"]) == 1,
			"large kill: 3 health + 1 burst core (%s)" % str(large)
	)
	# Boss phase change: 2 health cores; boss kill: none.
	_reset_logs()
	var boss_stub: Node3D = Node3D.new()
	scene.add_child(boss_stub)
	boss_stub.global_position = Vector3(8, 0, 8)
	events.boss_phase.emit(boss_stub, 2)
	await u.frames(1)
	var kinds: Array = spawned.map(func(s: Dictionary) -> StringName: return s["kind"])
	u.check(
			spawned.size() == 2 and kinds.count(&"health") == 2,
			"boss phase change drops 2 health cores (%s)" % str(kinds)
	)
	u.check(
			spawned.all(
					func(s: Dictionary) -> bool:
						return s["pickup"] != null and s["pickup"].get(&"source") == &"boss_phase",
			),
			"boss phase cores carry source boss_phase (EncounterTrace pickup_spawn.source)"
	)
	boss_stub.queue_free()
	await _clear_cores()


func _check_kill_path() -> void:
	_set_health_ratio(player, 1.0)
	_reset_logs()
	await _kill("large", Vector3(10, 0.1, -6), false)
	var kinds: Array = spawned.map(func(s: Dictionary) -> StringName: return s["kind"])
	u.check(
			kinds.count(&"health") == 3 and kinds.count(&"burst") == 1,
			"a real large kill (CombatRules) spawns 3 health + 1 burst cores (%s)" % str(kinds)
	)
	u.check(_cores().size() == 4, "four cores are on the ground (%d)" % _cores().size())
	var sources: Array = spawned.map(
			func(s: Dictionary) -> String:
				return str(s["pickup"].get(&"source")) if s["pickup"] != null else "",
	)
	u.check(
			sources.count("kill_large") == 4 and drops.get(&"last_source") == &"kill_large",
			"large-kill cores carry source kill_large (%s)" % str(sources)
	)
	u.data["sources_large"] = sources
	await u.frames(40)
	var landed_ok: bool = true
	var max_dist: float = 0.0
	for c in _cores():
		(
				landed_ok
		) = (
				landed_ok
				and bool(c.get(&"grounded"))
				and absf((c.get(&"land_position") as Vector3).y) < 0.05
		)
		(
				max_dist
		) = maxf(
				max_dist,
				Vector2(
						(c as Node3D).global_position.x - 10.0,
						(c as Node3D).global_position.z + 6.0
				).length()
		)
	u.check(landed_ok, "every core landed on the floor below its spot (ground ray hit, y ~ 0)")
	u.check(max_dist <= 2.0, "cores land within 2 m of the kill point (%.2f m)" % max_dist)
	u.data["large_drop_max_dist"] = snappedf(max_dist, 0.01)
	await _clear_cores()
	_reset_logs()
	await _kill("medium", Vector3(10, 0.1, -6), true)
	kinds = spawned.map(func(s: Dictionary) -> StringName: return s["kind"])
	u.check(
			kinds.count(&"health") == 1 and kinds.count(&"burst") == 1,
			"a real medium melee kill spawns 1 health + 1 burst core (%s)" % str(kinds)
	)
	await _clear_cores()


func _check_contact_health() -> void:
	player.global_position = Vector3(0, 0.1, 0)
	_set_health_ratio(player, 1.0)
	_reset_logs()
	var core: Node3D = drops.call(
			&"spawn_drop",
			&"health",
			Vector3(0.3, 0.0, 0.3),
			Vector3.ZERO,
			&"test"
	)
	await u.frames(45)
	u.check(
			is_instance_valid(core) and core.is_inside_tree() and not bool(core.get(&"taken")),
			"a full-health hero standing on a health core leaves it on the ground"
	)
	u.check(
			taken.is_empty(),
			"no pickup_taken while the hero is at full health (%d)" % taken.size()
	)
	_set_health_ratio(player, 0.5)
	var before: float = float(player.get(&"health"))
	await u.frames(3)
	var max_hp: float = float(player.call(&"max_health"))
	var gained: float = float(player.get(&"health")) - before
	u.check(taken.size() == 1, "a hurt hero takes the core on contact (%d taken)" % taken.size())
	if taken.size() == 1:
		var t: Dictionary = taken[0]
		u.check(
				absf(gained - max_hp * 0.08) < 0.01,
				"the health core heals 8%% of max health (%.2f of %.0f)" % [gained, max_hp]
		)
		u.check(
				absf(float(t["credited"]) - gained) < 0.01
				and t["mode"] == &"contact"
				and t["hero"] == player
				and t["kind"] == &"health",
				"pickup_taken carries the real gain, mode contact, the hero and kind health"
		)
	await u.frames(60)
	u.check(not is_instance_valid(core), "the taken core is released after its pickup burst")
	# Near full: credited equals the capped gain, not the nominal value.
	_reset_logs()
	player.set(&"health", max_hp - 50.0)
	drops.call(&"spawn_drop", &"health", Vector3(0.3, 0.0, 0.3), Vector3.ZERO, &"test")
	await u.frames(45)
	u.check(
			taken.size() == 1
			and absf(float(taken[0]["credited"]) - 50.0) < 0.01 if taken.size() == 1
			else false,
			"credited equals the health actually restored when the cap cuts the heal (50)"
	)
	await _clear_cores()


func _check_contact_burst() -> void:
	_reset_logs()
	player.set(&"burst", 100.0)
	var core: Node3D = drops.call(
			&"spawn_drop",
			&"burst",
			Vector3(0.3, 0.0, 0.3),
			Vector3.ZERO,
			&"test"
	)
	await u.frames(45)
	u.check(
			is_instance_valid(core) and not bool(core.get(&"taken")) and taken.is_empty(),
			"a hero with full burst leaves a burst core on the ground"
	)
	player.set(&"burst", 20.0)
	await u.frames(3)
	u.check(
			taken.size() == 1
			and taken[0]["kind"] == &"burst"
			and float(taken[0]["credited"]) > 0.0 if taken.size() == 1
			else false,
			"with burst below 100 the core is taken and credits burst"
	)
	if taken.size() == 1:
		u.check(
				absf(float(player.call(&"burst_value")) - 20.0 - float(taken[0]["credited"]))
				< 0.01,
				"burst credited equals the burst actually gained (%.2f)"
				% float(taken[0]["credited"])
		)
		u.data["burst_credit"] = snappedf(float(taken[0]["credited"]), 0.01)
	player.set(&"burst", 0.0)
	await _clear_cores()


func _check_lifetime() -> void:
	_reset_logs()
	var core: Node3D = drops.call(
			&"spawn_drop",
			&"health",
			Vector3(12, 0.0, 12),
			Vector3.ZERO,
			&"test"
	)
	var start: int = Engine.get_physics_frames()
	var lifetime: float = float(core.get(&"lifetime"))
	var blink_at: int = -1
	var blink_model_off: bool = false
	while is_instance_valid(core) and Engine.get_physics_frames() - start < 600:
		if blink_at < 0 and bool(core.get(&"blinking")):
			blink_at = Engine.get_physics_frames() - start
		if (
				blink_at >= 0
				and is_instance_valid(core)
				and not (core.get_node("Model") as Node3D).visible
		):
			blink_model_off = true
		await physics_frame
	var end_frames: int = Engine.get_physics_frames() - start
	var tps: float = float(Engine.physics_ticks_per_second)
	(
			u.data["lifetime"]
	) = {
		"lifetime": lifetime,
		"blink_at_s": float(blink_at) / tps,
		"gone_at_s": float(end_frames) / tps,
	}
	u.check(absf(lifetime - 6.0) < 0.001, "core lifetime follows push.core_lifetime (6 s)")
	u.check(
			blink_at >= 0 and absf(float(blink_at) / tps - (lifetime - 1.5)) <= 0.05,
			"blinking starts 1.5 s before expiry (at %.2f s)" % (float(blink_at) / tps)
	)
	u.check(
			blink_model_off,
			"blinking hides the model in an on/off rhythm (readable without colour)"
	)
	u.check(
			expired.size() == 1 and absf(float(end_frames) / tps - lifetime) <= 0.05,
			"pickup_expired fires once at the lifetime (%.2f s)" % (float(end_frames) / tps)
	)
	u.check(
			not is_instance_valid(core) or not core.is_inside_tree(),
			"the expired core is released"
	)
	u.check(taken.is_empty(), "no pickup_taken for the expired core")


func _check_auto_and_enabled() -> void:
	_set_health_ratio(player, 0.5)
	var original: Dictionary = _tune({ "push.auto_credit": 1.0 })
	_reset_logs()
	var before: float = float(player.get(&"health"))
	var core: Node3D = drops.call(
			&"spawn_drop",
			&"health",
			Vector3(15, 0.0, 15),
			Vector3.ZERO,
			&"test"
	)
	u.check(core == null and _cores().is_empty(), "push.auto_credit = 1: no core on the ground")
	u.check(
			spawned.size() == 1
			and taken.size() == 1
			and taken[0]["mode"] == &"auto"
			and taken[0]["hero"] == player if taken.size() == 1
			else false,
			"auto credit emits pickup_spawned then pickup_taken (mode auto, player hero)"
	)
	u.check(
			absf(float(player.get(&"health")) - before - float(player.call(&"max_health")) * 0.08)
			< 0.01,
			"auto credit heals the player at once"
	)
	_set_health_ratio(player, 1.0)
	_reset_logs()
	drops.call(&"spawn_drop", &"health", Vector3(15, 0.0, 15), Vector3.ZERO, &"test")
	u.check(
			taken.size() == 1
			and float(taken[0]["credited"]) == 0.0
			and taken[0]["mode"] == &"auto" if taken.size() == 1
			else false,
			"auto credit at full health still records one pickup_taken with credited 0"
	)
	tuning.call(&"_accept", original, "", false)
	_reset_logs()
	core = drops.call(&"spawn_drop", &"health", Vector3(15, 0.0, 15), Vector3.ZERO, &"test")
	u.check(core != null and _cores().size() == 1, "push.auto_credit back to 0: cores land again")
	await _clear_cores()
	original = _tune({ "push.enabled": 0.0 })
	_reset_logs()
	await _kill("large", Vector3(10, 0.1, -6), false)
	u.check(
			spawned.is_empty() and _cores().is_empty(),
			"push.enabled = 0: a large kill drops nothing"
	)
	tuning.call(&"_accept", original, "", false)


func _check_ids() -> void:
	var rs: Node = scene.get_node("RunState")
	rs.set(&"run_id", &"runA")
	rs.set(&"run_seed", 4242)
	events.run_started.emit([] as Array[StringName], &"normal")
	u.check(
			int(drops.get(&"counter")) == 0 and int(drops.get(&"seed_used")) == 4242,
			"run_started resets the counter and reseeds from run_seed"
	)
	_reset_logs()
	for i in 5:
		drops.call(&"spawn_drop", &"health", Vector3(15, 0.0, 15), Vector3.ZERO, &"test")
	var ids: Array = spawned.map(func(s: Dictionary) -> String: return String(s["id"]))
	var unique: Dictionary = {}
	for id in ids:
		unique[id] = true
	u.check(
			unique.size() == 5 and ids[0] == "runA:p1" and ids[4] == "runA:p5",
			"ids are unique within the run (%s)" % str(ids)
	)
	await _clear_cores()
	rs.set(&"run_id", &"runB")
	events.run_started.emit([] as Array[StringName], &"normal")
	_reset_logs()
	drops.call(&"spawn_drop", &"health", Vector3(15, 0.0, 15), Vector3.ZERO, &"test")
	u.check(
			spawned.size() == 1 and String(spawned[0]["id"]) == "runB:p1",
			"a new run id restarts the counter with a new prefix (%s)"
			% (String(spawned[0]["id"]) if spawned.size() == 1 else "none")
	)
	await _clear_cores()
	rs.set(&"run_id", &"")
	events.run_started.emit([] as Array[StringName], &"normal")
	_reset_logs()
	drops.call(&"spawn_drop", &"health", Vector3(15, 0.0, 15), Vector3.ZERO, &"test")
	u.check(
			spawned.size() == 1 and String(spawned[0]["id"]) == "local:p1",
			"an empty run id uses the local prefix"
	)
	u.check(_cores().size() == 1, "a core is on the ground before the map change")
	events.map_started.emit(2, &"test_map")
	await u.frames(2)
	u.check(
			_cores().is_empty() and expired.is_empty(),
			"map_started clears ground cores without pickup_expired"
	)
	rs.set(&"run_seed", 0)


func _check_tuning() -> void:
	var original: Dictionary = _tune({ "push.health_core_value": 20.0 })
	var states: Dictionary = tuning.get(&"_states") as Dictionary
	var state_before: String = String(states.get(&"push.health_core_value", ""))
	player.global_position = Vector3(0, 0.1, 0)
	_set_health_ratio(player, 0.5)
	_reset_logs()
	var before: float = float(player.get(&"health"))
	drops.call(&"spawn_drop", &"health", Vector3(0.3, 0.0, 0.3), Vector3.ZERO, &"test")
	await u.frames(45)
	var gained: float = float(player.get(&"health")) - before
	var max_hp: float = float(player.call(&"max_health"))
	var state_after: String = String(
			(tuning.get(&"_states") as Dictionary).get(&"push.health_core_value", "")
	)
	u.check(
			absf(gained - max_hp * 0.2) < 0.01,
			"push.health_core_value 20: the next core heals 20%% (%.1f)" % gained
	)
	u.check(
			state_before == "next_use" and state_after == "applied",
			"the tuning receipt marks push.health_core_value applied (%s -> %s)"
			% [state_before, state_after]
	)
	tuning.call(&"_accept", original, "", false)
	u.check(
			absf(float(drops.call(&"core_value", &"health")) - 8.0) < 0.001,
			"push.health_core_value restored to 8"
	)
	(
			u.data["tuning"]
	) = {
		"gain_pct": snappedf(gained / max_hp * 100.0, 0.01),
		"state_before": state_before,
		"state_after": state_after,
	}
	await _clear_cores()


## EncounterTrace (D36-TRACE) records pickup_spawn with the core's `source` and the run id
## SquadRunState carries; the drops counter restarts per attempt (ids "<run_id>:p<n>").
func _check_trace() -> void:
	var out_dir: String = OS.get_environment("CHECK_OUT")
	var trace: Node = Node.new()
	trace.set_script(load("res://game/squad/run/encounter_trace.gd"))
	trace.set(&"enabled", true)
	trace.set(&"trace_dir", out_dir.path_join("trace"))
	scene.add_child(trace)
	await u.frames(1)
	var rs: Node = scene.get_node("RunState")
	rs.set(&"run_id", &"r_push_check_1")
	rs.set(&"run_seed", 9001)
	events.run_started.emit([&"root"] as Array[StringName], &"standard")
	player.global_position = Vector3(-8, 0.1, -8)
	_set_health_ratio(player, 1.0)
	await _kill("large", Vector3(10, 0.1, -6), false)
	await _clear_cores()
	var path: String = String(trace.call(&"file_path"))
	var spawns: Array = []
	if not path.is_empty() and FileAccess.file_exists(path):
		for line in FileAccess.get_file_as_string(path).split("\n", false):
			var rec: Variant = JSON.parse_string(line)
			if rec is Dictionary and String((rec as Dictionary).get("event", "")) == "pickup_spawn":
				spawns.append(rec)
	var ok_source: bool = spawns.size() == 4
	for rec: Dictionary in spawns:
		(
				ok_source
		) = (
				ok_source
				and String(rec.get("source", "")) == "kill_large"
				and String(rec.get("run", "")) == "r_push_check_1"
				and String(rec.get("pickup_id", "")).begins_with("r_push_check_1:p")
		)
	u.data["trace_pickup_spawns"] = spawns.slice(0, 2)
	u.check(
			ok_source,
			"EncounterTrace writes 4 pickup_spawn lines with source kill_large and run-scoped ids (%d)"
			% spawns.size()
	)
	u.check(int(drops.get(&"seed_used")) == 9001, "drops reseed from the real run_seed (9001)")
	trace.queue_free()
	rs.set(&"run_id", &"")
	rs.set(&"run_seed", 0)
	await u.frames(1)


func _shot() -> void:
	var cam: Camera3D = scene.get_node("Camera3D")
	(
			cam.global_transform
	) = Transform3D(Basis.looking_at(Vector3(0, -0.4, -1).normalized()), Vector3(1.5, 1.9, 2.6))
	cam.current = true
	player.global_position = Vector3(-3, 0.1, 0)
	var h: Node3D = drops.call(
			&"spawn_drop",
			&"health",
			Vector3(0.6, 0.0, -0.5),
			Vector3.ZERO,
			&"shot"
	)
	var b: Node3D = drops.call(
			&"spawn_drop",
			&"burst",
			Vector3(2.4, 0.0, -0.5),
			Vector3.ZERO,
			&"shot"
	)
	await u.frames(50)
	var path: String = await u.screenshot("push_cores_closeup")
	u.data["shot"] = path
	u.check(
			is_instance_valid(h) and is_instance_valid(b),
			"both core looks present for the close-up"
	)


func _cleanup() -> void:
	events.pickup_spawned.disconnect(_on_spawned)
	events.pickup_taken.disconnect(_on_taken)
	events.pickup_expired.disconnect(_on_expired)
	scene.queue_free()
