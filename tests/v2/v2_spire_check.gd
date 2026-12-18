extends SceneTree
## D40-M5 "异巢尖塔" (docs/design_v2.md §18.1 M5, §18.3; docs/execution/D40-M5.md; D40-AC-12 M5 part
## and D40-AC-13). Enters M5 from the real GameRoot (start_level, V2 mode): load timing; objective
## chain (id / HUD text / target) plaza -> ramp 1..3 -> boss -> done; the three mixed ramp
## encounters (kinds per segment); checkpoints after ramps 1, 2 and at the arena; the witch:
## phase thresholds (1000 each), bolt blockable (block multiplier), spear parried -> 150 to her and
## a 1.5 s stagger, nova: block does nothing, a dodge avoids it, pillars inside break; summon counts
## per phase; teleport warning cue + afterimage; phase executions through the real FinisherStage
## (camera switch and return, non-lethal: she lives and enters the next phase); the third
## execution is lethal -> spore dissolve, no gore -> completed(stats); checkpoint restore (boss
## fight from phase 1, pillars whole); a fresh second entry. Review screenshots.
## Fixtures: the marine is invulnerable outside the defence probes; adds are killed through
## CombatRules.resolve; the witch's attack loop is held while a probe drives one attack.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_spire_check.gd --label D40-M5 --timeout 600

const Util = preload("res://tests/doom/check_util.gd")
const M5_PATH := "res://game/v2/spire/V2Spire.tscn"
const TOP_Y := 23.4

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var objective: Node
var level: Node3D
var mission: Node
var cues: Array = []
var kills: Array = []
## Defence results against the marine: [result, attacker].
var defence: Array = []
## Damage the marine took: [amount, source_id].
var damage: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	intent = player.get("intent")
	objective = game.get_node("ObjectiveState")
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"enemy_cue", func(e: Node3D, cue: StringName) -> void: cues.append([e, cue]))
	bus.connect(
			&"enemy_killed",
			func(
					e: Node3D,
					info: Object
			) -> void: kills.append([e, int(info.get("tier")), bool(info.get("overkill"))])
	)
	bus.connect(
			&"player_damaged",
			func(
					amount: float,
					_dir: Vector3,
					source: StringName
			) -> void: damage.append([amount, source])
	)
	player.connect(
			&"defence_event",
			func(result: StringName, attacker: Node3D) -> void: defence.append([result, attacker])
	)
	u.check(ResourceLoader.exists(M5_PATH), "M5 scene exists at the contract path")
	await _enter(true)
	u.check(String(level.get("level_id")) == "v2_spire", "level_id v2_spire")
	u.check(bool(game.get("v2_mode")), "M5 runs in V2 mode")
	var campaign: Resource = game.get("campaign")
	u.check(
			int(campaign.call(&"index_of_path", M5_PATH)) == 4
			and bool(campaign.call(&"available", 4)),
			"campaign mission 5 points at V2Spire.tscn and is available"
	)
	u.check(
			String((mission.get("stats") as Dictionary).get("mission_id", "")) == "v2_spire",
			"stats.mission_id v2_spire"
	)
	u.data["shot_plaza"] = await _shot("d40_m5_plaza", Vector3(4, 1.65, 33), Vector3(4, 8, 0))
	await _plaza()
	await _ramp()
	await _boss()
	await _checkpoints()
	await _second_entry()
	u.finish("V2_SPIRE_RESULT")


# ---------- Segments ----------


func _plaza() -> void:
	await _wait_spawned(&"plaza")
	_check_step(&"m5_plaza")
	var plaza := _alive(&"plaza")
	u.check(plaza.size() == 6, "plaza teaching group: 6 xenos (%d)" % plaza.size())
	_kill_segment(&"plaza")
	await _frames(4)
	_check_step(&"m5_ramp")
	u.check(int(mission.get("segment")) == 1, "plaza cleared -> ramp segment 1 armed")


func _ramp() -> void:
	await _wait_spawned(&"ramp1")
	var kinds1 := _kinds(&"ramp1")
	u.check(
			kinds1.get(&"xeno", 0) == 4 and kinds1.get(&"spitter", 0) == 2,
			"ramp 1: 4 xenos + 2 spitters on the landing above (%s)" % str(kinds1)
	)
	var info: Dictionary = mission.call(&"objective_info")
	u.check(
			String(info.get("text")).contains("第 1/3 段"),
			"ramp objective names segment 1/3 (%s)" % String(info.get("text"))
	)
	# Walk the real ramp from the tower foot to landing L2 (two flights) with the real controller.
	player.set(&"invulnerable", true)
	player.global_position = Vector3(15.5, 0.1, 15.5)
	await _walk_to(Vector3(-15.5, 0.0, 15.5), 260)
	await _walk_to(Vector3(-15.5, 0.0, -15.5), 260)
	u.check(
			player.global_position.y > 2.0 * 2.6 - 0.6,
			"the marine walks the spiral ramp up two flights (y %.2f)" % player.global_position.y
	)
	_kill_segment(&"ramp1")
	player.global_position = level.get_node("Waypoints/L3").global_position + Vector3(0, 0.3, 0)
	await _frames(6)
	u.check(
			mission.get("checkpoint_id") == &"m5_ramp1" and int(mission.get("segment")) == 2,
			"landing L3: checkpoint 1 + segment 2"
	)
	await _wait_spawned(&"ramp2")
	var kinds2 := _kinds(&"ramp2")
	u.check(
			kinds2.get(&"bloater", 0) == 2
			and kinds2.get(&"xeno", 0) == 3
			and kinds2.get(&"winged", 0) == 1,
			"ramp 2: 2 bloaters + 3 xenos + 1 winged (%s)" % str(kinds2)
	)
	(
			u.data["shot_ramp"]
	) = await _shot("d40_m5_ramp", Vector3(-15.5, 9.6, 14.0), Vector3(-15.5, 12.0, -6.0))
	_kill_segment(&"ramp2")
	player.global_position = level.get_node("Waypoints/L6").global_position + Vector3(0, 0.3, 0)
	await _frames(6)
	u.check(
			mission.get("checkpoint_id") == &"m5_ramp2" and int(mission.get("segment")) == 3,
			"landing L6: checkpoint 2 + segment 3"
	)
	await _wait_spawned(&"ramp3")
	var kinds3 := _kinds(&"ramp3")
	u.check(
			kinds3.get(&"elite", 0) == 1
			and kinds3.get(&"winged", 0) == 2
			and kinds3.get(&"spitter", 0) == 2,
			"ramp 3: elite guard + 2 winged + 2 spitters (%s)" % str(kinds3)
	)
	_kill_segment(&"ramp3")
	await _frames(4)


func _boss() -> void:
	player.global_position = Vector3(-15.5, TOP_Y + 0.3, 9.0)
	await _frames(6)
	u.check(mission.get("checkpoint_id") == &"m5_boss", "arena entrance: checkpoint 3")
	var witch: Node3D = mission.get("witch")
	u.check(witch != null and witch.is_in_group(&"xeno_witch"), "the witch spawns on the tower top")
	if witch == null:
		return
	_check_step(&"m5_boss")
	await _wait_spawned(&"boss")
	u.check(
			int((mission.get("stats") as Dictionary).get("summoned_1", 0)) == 6,
			"phase 1 summons 6 xenos"
	)
	_kill_all_adds()
	witch.set(&"hold_attacks", true)
	await _frames(30)
	var info: Dictionary = mission.call(&"objective_info")
	u.check(
			String(info.get("text")).contains("第 1/3 阶段")
			and is_equal_approx(float(info.get("progress")), 1.0),
			"boss objective: phase 1/3, progress 1.0"
	)
	u.check(is_equal_approx(float(witch.get("health")), 1000.0), "phase health 1000")
	_face(witch)
	u.data["shot_arena"] = await u.screenshot("d40_m5_arena")
	await _bolt_probe(witch)
	await _spear_probe(witch)
	await _nova_probe(witch)
	await _teleport_probe(witch)
	# Phase 1 -> kneel -> non-lethal execution -> phase 2.
	await _empty_phase(witch, 1)
	await _execute(witch, false, 1)
	await _frames(60)
	await _wait_spawned(&"boss")
	u.check(
			int(witch.get("phase")) == 2 and witch.call(&"is_alive"),
			"after the phase-1 execution she lives in phase 2"
	)
	u.check(
			int((mission.get("stats") as Dictionary).get("summoned_2", 0)) == 7,
			"phase 2 summons 5 xenos + 2 spitters"
	)
	_kill_all_adds()
	info = mission.call(&"objective_info")
	u.check(
			String(info.get("text")).contains("第 2/3 阶段")
			and absf(float(info.get("progress")) - 2.0 / 3.0) < 0.01,
			"objective phase 2/3, progress 0.67"
	)
	await _empty_phase(witch, 2)
	await _execute(witch, false, 2)
	await _frames(60)
	await _wait_spawned(&"boss")
	u.check(int(witch.get("phase")) == 3, "after the phase-2 execution she enters phase 3")
	var s3: Dictionary = mission.get("stats")
	u.check(
			int(s3.get("summoned_3", 0)) == 7
			and _kinds(&"boss").get(&"elite", 0) == 1
			and _kinds(&"boss").get(&"winged", 0) == 2,
			"phase 3 summons 4 xenos + 2 winged + 1 elite"
	)
	_kill_all_adds()
	await _empty_phase(witch, 3)
	var done: Array = []
	mission.connect(&"completed", func(s: Dictionary) -> void: done.append(s), CONNECT_ONE_SHOT)
	var bodies_before: Dictionary = {}
	for n in root.find_children("*", "RigidBody3D", true, false):
		bodies_before[n.get_instance_id()] = true
	await _execute(witch, true, 3)
	u.check(not bool(witch.call(&"is_alive")), "the third execution is lethal")
	var k := kills.filter(func(e: Array) -> bool: return e[0] == witch)
	u.check(k.size() == 1, "her death is announced once (enemy_killed)")
	u.check(
			not witch.is_in_group(&"enemy"),
			"no gore: she left the enemy group before the kill (GoreFX bleeds enemies only)"
	)
	await _frames(50)
	u.data["shot_dissolve"] = await u.screenshot("d40_m5_dissolve")
	var gibs := 0
	for n in root.find_children("*", "RigidBody3D", true, false):
		if not bodies_before.has(n.get_instance_id()):
			gibs += 1
	u.check(gibs == 0, "no gib bodies from her death (%d new)" % gibs)
	await _frames(150)
	u.check(done.size() == 1, "completed(stats) after the dissolve")
	if not done.is_empty():
		var s: Dictionary = done[0]
		u.check(
				String(s.get("mission_id")) == "v2_spire" and int(s.get("finishers", 0)) >= 3,
				"completed stats: v2_spire, 3 finishers (%d)" % int(s.get("finishers", 0))
		)
	_check_step(&"done")
	await _frames(10)


## Plain bolt: blocked takes block_damage_multiplier of 10.
func _bolt_probe(witch: Node3D) -> void:
	_near(witch, 6.0)
	_face(witch)
	player.set(&"invulnerable", false)
	player.call(&"set_armor_capacity", 150.0)
	player.set(&"health", 100.0)
	intent.set(&"block", true)
	await _frames(30)
	var pool := _pool()
	var results := await _attack(witch, &"volley", 150)
	u.check(
			results.size() >= 3
			and results.all(func(r: StringName) -> bool: return r == &"blocked"),
			"bolt volley: 3 bolts, all blocked (%s)" % str(results)
	)
	var mult := float(player.get("block_damage_multiplier"))
	u.check(
			absf((pool - _pool()) - 3.0 * 10.0 * mult) < 0.6,
			"blocked bolts deal the block share (%.1f)" % (pool - _pool())
	)
	intent.set(&"block", false)
	await _frames(30)


## Blue spear: parried -> 150 to her and a 1.5 s stagger.
func _spear_probe(witch: Node3D) -> void:
	_near(witch, 6.0)
	_face(witch)
	var before := float(witch.get("health"))
	witch.set(&"forced_attack", &"spear")
	defence.clear()
	witch.call(&"start_attack", &"spear")
	await _frames(2)
	u.check(
			witch.call(&"telegraph_kind") == &"parry" and _cue(witch, &"telegraph_parry"),
			"spear: blue telegraph"
	)
	await _frames(int(0.7 * 60.0) - 4)
	u.data["shot_spear"] = await u.screenshot("d40_m5_spear_blue")
	intent.set(&"block", true)
	var results := await _wait_bolts(witch, 40)
	u.check(results.has(&"parried"), "spear parried (%s)" % str(results))
	await _frames(2)
	u.check(
			absf(before - float(witch.get("health")) - 150.0) < 0.5,
			"reflected spear deals her 150 (%.0f)" % (before - float(witch.get("health")))
	)
	u.check(
			witch.get("state") == &"stagger"
			and is_equal_approx(float(witch.get("_stagger_override")), 1.5),
			"she staggers 1.5 s"
	)
	u.check(_cue(witch, &"witch_spear_reflected"), "cue witch_spear_reflected")
	intent.set(&"block", false)
	await _frames(100)
	witch.set(&"forced_attack", &"")


## Red nova: blocked -> full damage; a dodge out avoids it; pillars inside break.
func _nova_probe(witch: Node3D) -> void:
	var pillar: Node3D = level.get_node("Pillars/Pillar_2")
	witch.global_position = pillar.global_position + Vector3(2.0, 0, 2.0)
	await _frames(4)
	_face(witch)
	player.global_position = witch.global_position + Vector3(0, 0.3, 3.0)
	player.call(&"set_armor_capacity", 150.0)
	player.set(&"health", 100.0)
	intent.set(&"block", true)
	await _frames(30)
	var pool := _pool()
	witch.call(&"start_attack", &"nova")
	await _frames(2)
	u.check(
			witch.call(&"telegraph_kind") == &"unblockable"
			and _cue(witch, &"telegraph_unblockable"),
			"nova: red telegraph"
	)
	var ring: Node3D = witch.get_node("NovaRing")
	u.check(ring.visible, "nova: red ground ring shown")
	await _frames(40)
	u.data["shot_nova"] = await u.screenshot("d40_m5_nova_red")
	await _frames(30)
	u.check(
			absf(pool - _pool() - float(witch.get("nova_damage"))) < 0.6,
			"nova through a block: full damage (%.1f)" % (pool - _pool())
	)
	u.check(bool(pillar.get("broken")), "a pillar inside the ring breaks into a stump")
	intent.set(&"block", false)
	await _frames(60)
	# Dodge: start the nova, dodge back out of the ring just before it lands.
	player.global_position = witch.global_position + Vector3(0, 0.3, 4.5)
	_face(witch)
	await _frames(4)
	pool = _pool()
	damage.clear()
	defence.clear()
	witch.call(&"start_attack", &"nova")
	await _frames(int(1.0 * 60.0) - 6)
	intent.set(&"dodge", true)
	await _frames(50)
	var flat := Vector2(
			player.global_position.x - witch.global_position.x,
			player.global_position.z - witch.global_position.z
	).length()
	u.data["nova_dodge_damage"] = str(damage)
	u.data["nova_dodge_defence"] = str(defence.map(func(e: Array) -> String: return String(e[0])))
	u.check(
			is_equal_approx(pool, _pool()),
			"nova dodged: no damage (out at %.1f m; %s)" % [flat, str(damage)]
	)
	player.set(&"invulnerable", true)
	await _frames(40)


## Close for 3 s -> teleport with a warning cue and an afterimage, reappearing far away.
func _teleport_probe(witch: Node3D) -> void:
	witch.set(&"hold_attacks", false)
	witch.set(&"forced_attack", &"volley")
	var count := int(witch.get("teleport_count"))
	var from := witch.global_position
	player.global_position = witch.global_position + Vector3(0, 0.3, 2.5)
	var warned := false
	var ghost := false
	for i in 260:
		await physics_frame
		(
				player.global_position
		) = (
				Vector3(
						witch.global_position.x,
						player.global_position.y,
						witch.global_position.z + 2.5
				) if int(witch.get("teleport_count")) == count
				else player.global_position
		)
		if _cue(witch, &"witch_teleport_warn"):
			warned = true
		if root.find_child("WitchAfterimage", true, false) != null:
			ghost = true
		if int(witch.get("teleport_count")) > count:
			break
	u.check(warned and ghost, "teleport: warning cue and afterimage before she vanishes")
	u.check(
			int(witch.get("teleport_count")) > count
			and witch.global_position.distance_to(from) > 6.0,
			"close for 3 s: she teleports across the arena (%.1f m)"
			% witch.global_position.distance_to(from)
	)
	witch.set(&"hold_attacks", true)
	witch.set(&"forced_attack", &"")
	await _frames(40)


## Damage the phase to zero through CombatRules: she kneels, executable, 4 s window.
func _empty_phase(witch: Node3D, ph: int) -> void:
	witch.set(&"hold_attacks", true)
	witch.set(&"teleport_damage", 99999.0)
	await _frames(10)
	var hits := 0
	while bool(witch.call(&"is_alive")) and witch.get("state") != &"kneel" and hits < 30:
		_hit(witch, 120.0)
		hits += 1
		await _frames(1)
	u.check(
			witch.get("state") == &"kneel" and bool(witch.call(&"is_executable")),
			"phase %d emptied: she kneels and is executable" % ph
	)
	u.check(_cue(witch, &"finisher_ready"), "phase %d: finisher_ready cue" % ph)
	if ph == 1:
		var hover: Node3D = witch.get_node("Model/Hover")
		u.check(is_equal_approx(hover.position.y, 0.0), "kneeling lowers the hover to the floor")
		var info: Dictionary = mission.call(&"objective_info")
		u.check(String(info.get("text")).contains("按 F 处决"), "objective: press F to execute")


func _execute(witch: Node3D, lethal: bool, ph: int) -> void:
	player.global_position = witch.global_position + Vector3(0, 0.3, 2.0)
	_face(witch)
	await _frames(3)
	var fp_cam: Camera3D = player.get("camera")
	var target: Node3D = player.call(&"find_execution_target")
	u.check(target == witch, "phase %d: she is the execution target" % ph)
	intent.set(&"melee", true)
	await _frames(6)
	u.check(
			player.get("execution_kind") == &"cinematic",
			"phase %d: third-person cinematic finisher" % ph
	)
	var vp_cam := root.get_viewport().get_camera_3d()
	u.check(vp_cam != null and vp_cam != fp_cam, "phase %d: the stage camera takes over" % ph)
	if ph == 1:
		await _frames(40)
		u.data["shot_execution"] = await u.screenshot("d40_m5_phase_execution")
	if ph == 3:
		await _frames(40)
		u.data["shot_final"] = await u.screenshot("d40_m5_final_execution")
	var guard := 0
	while player.get("execution_kind") != &"none" and guard < 400:
		await physics_frame
		guard += 1
	await _frames(2)
	u.check(
			root.get_viewport().get_camera_3d() == fp_cam and not bool(player.get("locked")),
			"phase %d: the first-person camera is back and control returns" % ph
	)
	if not lethal:
		u.check(
				bool(witch.call(&"is_alive")) and _cue(witch, &"witch_scream"),
				"phase %d execution is non-lethal: she screams and lives" % ph
		)


func _checkpoints() -> void:
	# Boss checkpoint: the fight restarts from phase 1, pillars whole.
	mission.call(&"restore_checkpoint", player)
	await _frames(10)
	var witch: Node3D = mission.get("witch")
	u.check(
			witch != null
			and int(witch.get("phase")) == 1
			and is_equal_approx(float(witch.get("health")), 1000.0),
			"boss checkpoint: a fresh witch in phase 1"
	)
	var whole := true
	for p in level.call(&"members", &"witch_pillar"):
		whole = whole and not bool(p.get("broken"))
	u.check(whole, "boss checkpoint: pillars whole again")
	u.check(
			absf(player.global_position.y - TOP_Y) < 0.6,
			"boss checkpoint: the marine is at the arena entrance"
	)
	_check_step(&"m5_boss")


func _second_entry() -> void:
	await _enter(false)
	u.check(
			mission.get("phase") == &"plaza"
			and mission.get("boss_state") == &"none"
			and int(mission.get("segment")) == 0,
			"second entry is fresh (plaza, no boss)"
	)
	u.check(not bool(mission.call(&"has_checkpoint")), "second entry: no checkpoint")


# ---------- Helpers ----------


func _enter(timed: bool) -> void:
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var t0 := Time.get_ticks_usec()
	game.call(&"start_level", load(M5_PATH), false)
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var gaps: Array[float] = []
	var last := Time.get_ticks_usec()
	# 150 frames: covers the staged reveal and the background boss / monster loads with warm-up.
	for i in 150:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	var key := "entry" if timed else "reentry"
	u.data[key + "_call_ms"] = snappedf(call_ms, 0.1)
	u.data[key + "_first_frame_ms"] = gaps[0]
	u.data[key + "_max_gap_ms"] = gaps.max()
	u.data[key + "_over_500ms"] = gaps.filter(func(g: float) -> bool: return g > 500.0).size()
	var sorted_gaps := gaps.duplicate()
	sorted_gaps.sort()
	u.data[key + "_gaps_top"] = sorted_gaps.slice(-5)
	level = game.get("level")
	mission = level.get_node("Mission")
	player = game.get("player")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	if timed:
		var stager: Node = level.get_node("LoadStager")
		u.check(
				int(stager.call(&"loaded_count")) >= 10 and bool(stager.call(&"is_done")),
				"background boss / monster loads finished and warmed (%d)" % int(stager.call(&"loaded_count"))
		)
		u.check(
				gaps.max() < 500.0 and call_ms < 500.0,
				"cold entry: call %.0f ms, max frame gap %.0f ms (< 500)" % [call_ms, gaps.max()]
		)


func _check_step(id: StringName) -> void:
	objective.call(&"_refresh_mission")
	var info: Dictionary = mission.call(&"objective_info")
	u.check(
			info.get("id") == id and objective.get("step_id") == id,
			"%s is the current objective (mission %s / state %s)"
			% [id, str(info.get("id")), str(objective.get("step_id"))]
	)
	u.check(
			not String(objective.get("text")).is_empty()
			and String(objective.get("text")) == String(info.get("text")),
			"%s objective text on the HUD (%s)" % [id, String(info.get("text"))]
	)
	if id != &"done":
		u.check(info.get("target") is Node3D, "%s objective has a world target" % id)


func _alive(seg: StringName) -> Array[Node]:
	var out: Array[Node] = []
	for e in level.get_node("Encounters").get_children():
		if (
				e.get_meta(&"segment", &"") == seg
				and e.has_method(&"is_alive")
				and bool(e.call(&"is_alive"))
		):
			out.append(e)
	return out


func _kinds(seg: StringName) -> Dictionary:
	var out: Dictionary = {}
	for e in level.get_node("Encounters").get_children():
		if e.get_meta(&"segment", &"") == seg:
			var k: StringName = e.get_meta(&"kind", &"")
			out[k] = int(out.get(k, 0)) + 1
	return out


func _kill_segment(seg: StringName) -> void:
	for e in _alive(seg):
		_kill(e)


## Wait until the mission's spawn queue holds nothing for `seg` (max ~6 s).
func _wait_spawned(seg: StringName) -> void:
	for i in 360:
		await physics_frame
		if int(mission.call(&"_queued", seg)) == 0 and i > 20:
			break
	await _frames(4)


func _kill_all_adds() -> void:
	for e in level.get_node("Encounters").get_children():
		if (
				e.has_method(&"is_alive")
				and not e.is_in_group(&"xeno_witch")
				and bool(e.call(&"is_alive"))
		):
			_kill(e)


func _kill(e: Node) -> void:
	_hit(e, 99999.0)


func _hit(e: Node, damage: float) -> void:
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set(&"attacker", player)
	info.set(&"target", e)
	info.set(&"damage", damage)
	info.set(&"weapon_id", &"bolter")
	info.set(&"direction", Vector3.FORWARD)
	info.set(&"position", (e as Node3D).global_position + Vector3(0, 1.2, 0))
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)


func _pool() -> float:
	return float(player.get("armor")) + float(player.get("health"))


func _cue(e: Node3D, cue: StringName) -> bool:
	for c in cues:
		if c[0] == e and c[1] == cue:
			return true
	return false


func _face(target: Node3D) -> void:
	var to := target.global_position - player.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	player.set(&"pitch", 0.05)
	(player.get("head") as Node3D).rotation.x = 0.05


## Start one attack and collect the bolts' defence results until they are gone.
func _attack(witch: Node3D, kind: StringName, frames: int) -> Array:
	witch.call(&"start_attack", kind)
	return await _wait_bolts(witch, frames)


func _wait_bolts(_witch: Node3D, frames: int) -> Array:
	defence.clear()
	for i in frames:
		await physics_frame
	return defence.filter(
			func(e: Array) -> bool: return e[1] == _witch
	).map(func(e: Array) -> StringName: return e[0])


## Put the marine `dist` metres from the witch (towards the arena centre side), facing her.
func _near(witch: Node3D, dist: float) -> void:
	var dir := Vector3(0, 0, 1)
	var to_centre := Vector3(-witch.global_position.x, 0, -witch.global_position.z)
	if to_centre.length() > 0.5:
		dir = to_centre.normalized()
	player.global_position = witch.global_position + dir * dist + Vector3(0, 0.3, 0)
	player.set(&"velocity", Vector3.ZERO)


## Walk with the real controller toward `goal` (x/z) for up to `frames` physics frames.
func _walk_to(goal: Vector3, frames: int) -> void:
	for i in frames:
		var to := Vector3(goal.x - player.global_position.x, 0, goal.z - player.global_position.z)
		if to.length() < 1.2:
			break
		player.rotation.y = atan2(-to.x, -to.z)
		intent.set(&"move", Vector2(0, 1))
		await physics_frame
	intent.set(&"move", Vector2.ZERO)
	await _frames(4)


func _shot(shot_name: String, from: Vector3, at: Vector3) -> String:
	var cam := Camera3D.new()
	level.add_child(cam)
	cam.global_position = from
	cam.look_at(at, Vector3.UP)
	var before := root.get_viewport().get_camera_3d()
	cam.current = true
	await _frames(4)
	var path := await u.screenshot(shot_name)
	cam.current = false
	if before != null:
		before.current = true
	cam.queue_free()
	return path


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
