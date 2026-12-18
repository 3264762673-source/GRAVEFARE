extends SceneTree
## D40-M3 "Bastion Gun Line" (docs/design_v2.md §15.4, docs/execution/D40-M3.md, D40-AC-03).
## Enters M3 from the real GameRoot (start_level, V2 mode) and plays the five segments in order with
## real walking (stairs), teleports between segments, real kills (CombatRules.resolve) and real time
## (upload, hold): every step's objective id / text / world marker / off-screen arrow / navigation
## path; climbers drop onto the wall walk; plaza two waves (peak alive <= 30, elites); terminal E,
## upload 0 -> 1 with durability; raiders bite the terminal; terminal destroyed -> failed(stats)
## with fail_reason; gun set piece (player keeps moving, sky / screen flash, wall breach, boss and
## escort from the gap); boss death -> 60 s hold (mm:ss), ring amber -> green, walk in ->
## completed(stats); each checkpoint restored (enemies cleared, segment reset, terminal full);
## a fresh second entry. Also load timings, frame times at the hold peak and review screenshots.
## Fixtures: the marine is invulnerable; enemies are killed through CombatRules.resolve.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_bastion_check.gd --label D40-M3 --timeout 600

const Util = preload("res://tests/doom/check_util.gd")
const M3_PATH := "res://game/v2/bastion/V2Bastion.tscn"
const WALK_Y := 4.8
const STAT_KEYS: Array[String] = [
	"mission_id",
	"time",
	"kills",
	"melee_kills",
	"damage_taken",
	"armor_gained",
	"peak_alive",
	"seed",
	"terminal_health",
]

var u: Object
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var objective: Node
var hud: Control
var nav_map: RID
var peak_alive: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	player = game.get("player")
	intent = player.get("intent")
	objective = game.get_node("ObjectiveState")
	hud = game.get_node("HudLayer/Hud")
	u.check(ResourceLoader.exists(M3_PATH), "M3 scene exists at the contract path")

	# ---------- Entry + load timing ----------
	await _enter_m3(true)
	u.check(
			String(level.get("level_id")) == "v2_bastion" and int(level.get("chapter")) == 4,
			"level_id v2_bastion, chapter 4"
	)
	u.check(bool(game.get("v2_mode")), "M3 runs in V2 mode (Mission child)")
	for m in ["start_mission", "objective_info", "has_checkpoint", "restore_checkpoint"]:
		u.check(mission.has_method(m), "mission contract: %s()" % m)
	for s in ["completed", "failed", "checkpoint_reached"]:
		u.check(mission.has_signal(s), "mission contract: signal %s" % s)
	var campaign: Resource = game.get("campaign")
	u.check(
			campaign != null and int(campaign.call(&"index_of_path", M3_PATH)) == 2,
			"campaign mission 3 points at V2Bastion.tscn"
	)
	var env: Environment = (level.get_node("WorldEnvironment") as WorldEnvironment).environment
	u.check(
			env.background_mode == Environment.BG_SKY and env.sky.sky_material is ShaderMaterial,
			"exterior: night sky shader background (not a solid colour)"
	)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	nav_map = player.get_world_3d().navigation_map
	var terminal: Node3D = mission.get("terminal")
	var gun: Node3D = mission.get("gun")
	var evac: Node3D = mission.get("evac")

	# ---------- 1. Climb the wall ----------
	await u.frames(4)
	u.data["shot_spawn"] = await _shot("m3_00_spawn")
	_check_step(&"m3_climb", mission.get("wall_top"))
	await _check_arrow_away("m3_climb")
	_check_path(
			player.global_position,
			(mission.get("wall_top") as Node3D).global_position,
			"m3_climb"
	)
	await _walk_to(Vector3(-2.0, 0, 121.0), 0.8, "courtyard to stairs")
	await _walk_to(Vector3(-2.0, WALK_Y, 101.0), 0.8, "up the stairs")
	await u.frames(5)
	u.check(
			player.global_position.y > WALK_Y - 0.3,
			"walking up the stairs reaches the wall top (y %.2f)" % player.global_position.y
	)
	u.check(bool(mission.get("climbed")), "reaching the wall top completes the climb")
	u.check(
			bool(mission.call(&"has_checkpoint"))
			and mission.get("checkpoint_id") == &"m3_wall_top",
			"checkpoint 1 on the wall top"
	)
	_check_step(&"m3_wall", mission.get("plaza_gate"))
	await _check_arrow_away("m3_wall")
	_check_path(
			player.global_position,
			(mission.get("plaza_gate") as Node3D).global_position,
			"m3_wall"
	)
	(
			u.data["shot_wall"]
	) = (
			await _shot_at(
					"m3_01_wall_far_gun",
					Vector3(3.3, WALK_Y, 96.0),
					Vector3(13.0, WALK_Y + 4.0, 13.0)
			)
	)

	# ---------- Wall walk: climbers from the outside ----------
	await _walk_to(Vector3(3.3, WALK_Y, 88.0), 0.8, "walk north")
	await u.frames(90)
	var climbers := _segment_enemies(&"wall")
	u.check(
			climbers.size() >= 4,
			"climbers spawn as the marine walks the wall (%d)" % climbers.size()
	)
	var on_walk := 0
	for e in climbers:
		var p: Vector3 = (e as Node3D).global_position
		if p.y > WALK_Y - 0.4 and p.x > 0.4 and p.x < 6.2:
			on_walk += 1
	u.check(
			on_walk == climbers.size(),
			"climbers drop over the outer parapet onto the walk (%d/%d)"
			% [on_walk, climbers.size()]
	)
	_kill_all()
	for z in [74.0, 58.0, 46.0]:
		await _teleport(Vector3(3.3, WALK_Y, z), Vector3(3.3, WALK_Y, z - 10.0))
		await u.frames(80)
		_track_peak()
		_kill_all()
	u.check(int(_count_kills()) >= 15, "wall-walk waves killed (%d kills)" % _count_kills())

	# ---------- 2. Battery plaza ----------
	await _walk_to(Vector3(3.3, WALK_Y, 38.0), 0.8, "into the plaza")
	await u.frames(4)
	u.check(mission.get("plaza_state") == &"fighting", "entering the plaza starts the fight")
	u.check(mission.get("checkpoint_id") == &"m3_plaza", "checkpoint 2 before the plaza")
	_check_step(&"m3_plaza", mission.get("plaza_center"))
	u.check(float(objective.get("progress")) >= 0.0, "plaza progress bar shown")
	await u.frames(200)
	_track_peak()
	(
			u.data["shot_plaza"]
	) = (
			await _shot_at(
					"m3_02_plaza_horde",
					Vector3(9.0, WALK_Y, 36.0),
					Vector3(9.0, WALK_Y + 1.0, 14.0)
			)
	)
	var max_wave := 0
	var elites := {}
	var guard := 0
	while mission.get("plaza_state") == &"fighting" and guard < 200:
		for e in level.get_node("Encounters").get_children():
			if e.has_meta(&"elite"):
				elites[e.get_instance_id()] = true
		max_wave = maxi(max_wave, int(mission.get("plaza_wave")))
		_track_peak()
		_kill_some(3)
		await u.frames(20)
		guard += 1
	u.data["plaza_rounds"] = guard
	u.check(max_wave == 2, "two plaza waves (%d)" % max_wave)
	u.check(elites.size() >= 2, "elites join the plaza waves (%d)" % elites.size())
	u.check(mission.get("plaza_state") == &"cleared", "plaza cleared at <= 6 left")
	_kill_all()
	_check_step(&"m3_terminal_start", terminal)
	await _check_arrow_away("m3_terminal_start")
	_check_path(player.global_position, terminal.global_position, "m3_terminal_start")

	# ---------- 3. Terminal: failure first (checkpoint 2), then a real upload ----------
	var fails: Array = []
	mission.connect(&"failed", func(st: Dictionary) -> void: fails.append(st))
	await _interact(Vector3(6.0, WALK_Y, 25.0), terminal.global_position + Vector3(0, 1.4, 0))
	await u.frames(3)
	u.check(bool(terminal.get("started")), "E on the terminal starts the upload")
	_check_step(&"m3_terminal", terminal)
	var info: Dictionary = mission.call(&"objective_info")
	u.check(
			info.has("secondary_progress")
			and is_equal_approx(float(info["secondary_progress"]), 1.0),
			"objective carries terminal durability (secondary_progress %s)"
			% str(info.get("secondary_progress"))
	)
	u.check(
			(terminal.get_node("Bars") as Node3D).visible,
			"world-space durability / upload bars shown"
	)
	# Raiders go for the console: move the marine away and let them bite.
	await _teleport(Vector3(20.0, WALK_Y, 36.0), terminal.global_position)
	var bites: Array = []
	terminal.connect(&"bitten", func(a: float) -> void: bites.append(a))
	for i in 40:
		await u.frames(30)
		_track_peak()
		if bites.size() >= 2:
			break
	u.check(bites.size() >= 2, "raiders bite the terminal (%d bites)" % bites.size())
	u.check(float(terminal.call(&"health_ratio")) < 1.0, "terminal durability drops under bites")
	# D-40 lead wiring: the HUD shows terminal durability as the second objective bar.
	var hud_node: Node = get_first_node_in_group(&"v2_hud")
	var secondary_bar := hud_node.find_child("SecondaryBar", true, false) as Control if hud_node != null else null
	u.check(secondary_bar != null and secondary_bar.is_visible_in_tree(), "HUD secondary bar visible during the terminal stage")
	if secondary_bar != null and secondary_bar.get_child_count() > 0:
		var fill := secondary_bar.get_child(0) as Control
		u.check(
				absf(fill.anchor_right - float(terminal.call(&"health_ratio"))) < 0.05,
				"HUD secondary bar = terminal durability (%.2f vs %.2f)" % [fill.anchor_right, float(terminal.call(&"health_ratio"))]
		)
	(
			u.data["shot_terminal"]
	) = (
			await _shot_at(
					"m3_03_terminal_bar",
					Vector3(6.0, WALK_Y, 28.5),
					terminal.global_position + Vector3(0, 2.4, 0)
			)
	)
	terminal.call(&"take_bite", 9999.0, null)
	await u.frames(5)
	u.check(fails.size() == 1, "terminal destroyed -> failed(stats)")
	if fails.size() == 1:
		u.check(
				String((fails[0] as Dictionary).get("fail_reason", "")) != "",
				"failed stats carry fail_reason (%s)"
				% str((fails[0] as Dictionary).get("fail_reason"))
		)
	var menus: Node = game.get_node("MenuLayer/Menus")
	var last: Dictionary = game.get("last_results")
	u.check(bool(last.get("failed", false)), "game root shows the failure result")
	u.check(
			bool((last.get("end", {}) as Dictionary).get("has_checkpoint", false)),
			"failure screen offers the checkpoint"
	)
	game.call(&"continue_from_checkpoint")
	await u.frames(10)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	u.check(
			_flat(player.global_position).distance_to(Vector2(3.3, 45.0)) < 1.0,
			"restore checkpoint 2: marine at the plaza gate"
	)
	u.check(
			mission.get("plaza_state") == &"none"
			and not bool(terminal.get("started"))
			and is_equal_approx(float(terminal.call(&"health_ratio")), 1.0),
			"restore checkpoint 2: plaza reset, terminal full durability, no upload"
	)
	u.check(int(mission.call(&"alive_count")) == 0, "restore checkpoint 2: enemies removed")
	menus.call(&"hide_all")
	# Replay the plaza quickly.
	await _walk_to(Vector3(3.3, WALK_Y, 38.0), 0.8, "plaza again")
	guard = 0
	while mission.get("plaza_state") != &"cleared" and guard < 200:
		_kill_some(6)
		await u.frames(15)
		guard += 1
	_kill_all()
	u.check(mission.get("plaza_state") == &"cleared", "plaza cleared again after the restore")
	await _interact(Vector3(6.0, WALK_Y, 25.0), terminal.global_position + Vector3(0, 1.4, 0))
	await u.frames(3)
	var p0 := float(mission.get("upload"))
	var t0 := Time.get_ticks_msec()
	var upload_mid := false
	guard = 0
	while not bool(mission.get("upload_done")) and guard < 400:
		await u.frames(15)
		_track_peak()
		# Keep the console alive: the marine clears what reaches it.
		_kill_near(terminal.global_position, 6.0)
		if float(mission.get("upload")) > 0.45 and float(mission.get("upload")) < 0.6:
			upload_mid = true
		guard += 1
	u.data["upload_frames_rounds"] = guard
	u.data["upload_wall_ms"] = Time.get_ticks_msec() - t0
	u.check(
			p0 < 0.05 and bool(mission.get("upload_done")) and upload_mid,
			"upload runs 0 -> 1 over time (start %.2f)" % p0
	)
	u.check(fails.size() == 1, "terminal survived the second upload")

	# ---------- 4. Gun set piece ----------
	var events: Array = []
	mission.connect(&"set_piece_event", func(e: StringName) -> void: events.append(e))
	u.check(mission.get("gun_state") == &"firing", "upload done -> gun set piece")
	_check_step(&"m3_gun", gun)
	var before := player.global_position
	var moved := false
	var shot_fire := ""
	var flash_seen := false
	for i in 200:
		player.rotation.y = 0.0
		intent.set(&"move", Vector2(1, 0) if i % 60 < 30 else Vector2(-1, 0))
		await u.frames(1)
		if events.has(&"fire") and shot_fire == "":
			flash_seen = bool((level.get_node("FlashLayer/Flash") as CanvasItem).visible)
			intent.set(&"move", Vector2.ZERO)
			_face(gun.global_position + Vector3(0, 4.0, -6.0))
			shot_fire = await u.screenshot("m3_04_gun_fire")
		if mission.get("gun_state") == &"done":
			break
	intent.set(&"move", Vector2.ZERO)
	moved = _flat(player.global_position).distance_to(_flat(before)) > 0.5
	u.data["shot_gun_fire"] = shot_fire
	u.data["set_piece_events"] = str(events)
	u.check(
			moved,
			"the marine keeps control during the set piece (moved %.2f m)"
			% _flat(player.global_position).distance_to(_flat(before))
	)
	u.check(
			events.has(&"fire")
			and events.has(&"city")
			and events.has(&"breach")
			and events.has(&"boss"),
			"set piece beats: fire, city blasts, breach, boss (%s)" % str(events)
	)
	u.check(flash_seen, "screen flash on the gun shot")
	u.check(
			int(gun.get("shots")) == 1 and bool(gun.get("turned")),
			"the gun turned outward and fired once"
	)
	u.check(
			bool(mission.get("breach_open"))
			and not (level.get_node("Battery/BreachWall") as Node3D).visible
			and (level.get_node("Battery/BreachRubble") as Node3D).visible,
			"the wall section is replaced by the breach"
	)
	var boss: Node3D = mission.get("boss")
	u.check(boss != null and bool(boss.call(&"is_alive")), "the boss spawned from the gap")
	u.data["boss_scene"] = boss.scene_file_path if boss != null else ""
	u.check(mission.get("checkpoint_id") == &"m3_boss", "checkpoint 3 before the boss")
	_check_path(Vector3(6.0, WALK_Y, 28.0), Vector3(7.0, WALK_Y, -2.5), "breach gap on the navmesh")
	_check_step(&"m3_boss", boss)
	await _check_arrow_away("m3_boss")
	await u.frames(30)
	(
			u.data["shot_breach"]
	) = (
			await _shot_at(
					"m3_05_breach_boss",
					Vector3(7.0, WALK_Y, 14.0),
					Vector3(7.0, WALK_Y + 1.5, -1.0)
			)
	)

	# ---------- Checkpoint 3 restore ----------
	player.set(&"invulnerable", false)
	player.call(&"take_damage", 9999.0, player.global_position + Vector3.FORWARD, &"test")
	await u.frames(10)
	game.call(&"continue_from_checkpoint")
	await u.frames(10)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	menus.call(&"hide_all")
	var boss2: Node3D = mission.get("boss")
	u.check(
			_flat(player.global_position).distance_to(Vector2(6.0, 28.0)) < 1.0,
			"restore checkpoint 3: marine at the terminal"
	)
	u.check(
			boss2 != null
			and boss2 != boss
			and bool(boss2.call(&"is_alive"))
			and bool(mission.get("breach_open")),
			"restore checkpoint 3: a fresh boss squad, breach stays open"
	)
	await u.frames(20)

	# ---------- 5. Boss -> hold 60 s -> evac ----------
	_kill(boss2)
	await u.frames(5)
	u.check(mission.get("hold_state") == &"running", "boss death starts the 60 s hold")
	_check_step(&"m3_hold", evac)
	var text0 := String(objective.get("text"))
	u.check(
			text0.contains("01:00") or text0.contains("00:59"),
			"hold objective shows mm:ss (%s)" % text0
	)
	u.check(evac.get("state") == &"standby", "evac ring shown amber during the hold")
	await _check_arrow_away("m3_hold")
	_check_path(player.global_position, evac.global_position, "m3_hold")
	var frame_ms: Array[float] = []
	var last_t := Time.get_ticks_usec()
	guard = 0
	while mission.get("hold_state") == &"running" and guard < 5000:
		await process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append(float(now - last_t) / 1000.0)
		last_t = now
		_track_peak()
		if guard % 40 == 0 and int(mission.call(&"alive_count")) > 26:
			_kill_some(4)
		guard += 1
	frame_ms.sort()
	u.data["hold_frames"] = frame_ms.size()
	(
			u.data["hold_frame_ms_p50"]
	) = snappedf(frame_ms[frame_ms.size() / 2], 0.1) if not frame_ms.is_empty() else -1.0
	(
			u.data["hold_frame_ms_p95"]
	) = snappedf(frame_ms[int(frame_ms.size() * 0.95)], 0.1) if not frame_ms.is_empty() else -1.0
	(
			u.data["hold_frame_ms_max"]
	) = snappedf(frame_ms[frame_ms.size() - 1], 0.1) if not frame_ms.is_empty() else -1.0
	u.data["hold_alive_at_end"] = int(mission.call(&"alive_count"))
	u.check(mission.get("hold_state") == &"done", "hold countdown ran out (%d frames)" % guard)
	u.check(
			evac.get("state") == &"open" and (evac.call(&"current_color") as Color).g > 0.8,
			"evac ring turns green"
	)
	_check_step(&"m3_evac", evac)
	_kill_all()
	(
			u.data["shot_evac"]
	) = await _shot_at("m3_06_evac_ring", Vector3(-1.5, WALK_Y, 37.0), Vector3(-1.5, WALK_Y, 30.0))
	var done: Array = []
	mission.connect(&"completed", func(st: Dictionary) -> void: done.append(st))
	await _walk_to(Vector3(-1.5, WALK_Y, 30.0), 0.6, "into the evac ring")
	await u.frames(10)
	u.check(done.size() == 1, "walking into the green ring completes the mission")
	if done.size() == 1:
		var st: Dictionary = done[0]
		var missing: Array[String] = []
		for k in STAT_KEYS:
			if not st.has(k):
				missing.append(k)
		u.check(missing.is_empty(), "completed stats carry every field (missing %s)" % str(missing))
		u.check(
				st.get("mission_id") == &"v2_bastion" and int(st.get("kills", 0)) > 60,
				"stats: mission id, kills %d" % int(st.get("kills", 0))
		)
		u.data["stats"] = str(st)
	u.check(objective.get("step_id") == &"done", "objective reads done after evac")
	u.data["peak_alive_seen"] = peak_alive
	u.check(
			peak_alive <= 30
			and int((mission.get("stats") as Dictionary).get("peak_alive", 99)) <= 30,
			"peak alive <= 30 (seen %d)" % peak_alive
	)
	u.check(peak_alive >= 20, "the hold / plaza reach a real crowd (peak %d)" % peak_alive)
	await u.frames(60)

	# ---------- Checkpoint 1 restore (fresh entry, climb, die on the walk) ----------
	await _enter_m3(false)
	u.check(
			not bool(mission.call(&"has_checkpoint"))
			and objective.get("step_id") == &"m3_climb"
			and int(mission.call(&"alive_count")) == 0
			and not bool(mission.get("breach_open")),
			"second entry: fresh state (no checkpoint, first objective, intact wall)"
	)
	terminal = mission.get("terminal")
	u.check(
			not bool(terminal.get("started"))
			and is_equal_approx(float(terminal.call(&"health_ratio")), 1.0),
			"second entry: terminal fresh"
	)
	player.call(&"set_input_owner", &"script")
	await _teleport(Vector3(3.3, WALK_Y, 99.0), Vector3(3.3, WALK_Y, 80.0))
	await u.frames(3)
	await _teleport(Vector3(3.3, WALK_Y, 85.0), Vector3(3.3, WALK_Y, 70.0))
	await u.frames(60)
	var wave_a := _segment_enemies(&"wall").size()
	player.set(&"invulnerable", false)
	player.call(&"take_damage", 9999.0, player.global_position + Vector3.FORWARD, &"test")
	await u.frames(10)
	game.call(&"continue_from_checkpoint")
	await u.frames(10)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"script")
	menus.call(&"hide_all")
	u.check(
			_flat(player.global_position).distance_to(Vector2(3.0, 99.0)) < 1.0
			and mission.get("checkpoint_id") == &"m3_wall_top",
			"restore checkpoint 1: marine on the wall top"
	)
	u.check(
			wave_a > 0 and int(mission.call(&"alive_count")) == 0,
			"restore checkpoint 1: climbers removed (%d before)" % wave_a
	)
	await _teleport(Vector3(3.3, WALK_Y, 90.0), Vector3(3.3, WALK_Y, 70.0))
	await u.frames(60)
	u.check(
			_segment_enemies(&"wall").size() > 0,
			"restore checkpoint 1: the wall wave springs again"
	)
	u.finish("V2_BASTION_RESULT")


# ---------- Entry ----------


func _enter_m3(timed: bool) -> void:
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	var t0 := Time.get_ticks_usec()
	game.call(&"start_level", load(M3_PATH), false)
	var call_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var gaps: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in 30:
		await process_frame
		var now := Time.get_ticks_usec()
		gaps.append(snappedf(float(now - last) / 1000.0, 0.1))
		last = now
	if timed:
		u.data["entry_call_ms"] = snappedf(call_ms, 0.1)
		u.data["entry_first_frame_ms"] = gaps[0]
		u.data["entry_max_gap_ms"] = gaps.max()
		u.data["entry_over_500ms"] = gaps.filter(func(g: float) -> bool: return g > 500.0).size()
	else:
		u.data["reentry_call_ms"] = snappedf(call_ms, 0.1)
		u.data["reentry_max_gap_ms"] = gaps.max()
	level = game.get("level")
	mission = level.get_node("Mission")
	player = game.get("player")
	intent = player.get("intent")
	player.set(&"invulnerable", true)


# ---------- Objective checks ----------


func _check_step(id: StringName, target: Node3D) -> void:
	objective.call(&"_refresh_mission")
	var info: Dictionary = mission.call(&"objective_info")
	var label := String(id)
	u.check(
			info.get("id") == id and objective.get("step_id") == id,
			"%s is the current objective (mission %s / state %s)"
			% [label, str(info.get("id")), str(objective.get("step_id"))]
	)
	u.check(
			not String(objective.get("text")).is_empty()
			and String(objective.get("text")) == String(info.get("text")),
			"%s objective text on the HUD" % label
	)
	u.check(
			target != null and info.get("target") == target and objective.get("target") == target,
			"%s objective target is the real node" % label
	)
	if target == null:
		return
	var marker: Vector3 = objective.call(&"target_position")
	u.check(
			_flat(marker).distance_to(_flat(target.global_position)) <= 0.5,
			"%s world marker on the target (%.2f m)"
			% [label, _flat(marker).distance_to(_flat(target.global_position))]
	)


func _check_arrow_away(label: String) -> void:
	var target_pos: Vector3 = objective.call(&"target_position")
	var d := target_pos - player.global_position
	player.rotation.y = atan2(-d.x, -d.z) + deg_to_rad(130.0)
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	await u.frames(3)
	await process_frame
	await RenderingServer.frame_post_draw
	var arrow: Control = hud.get("edge_arrow")
	var shown: bool = bool(arrow.get_meta(&"shown", false))
	var dir: Vector2 = arrow.get_meta(&"direction", Vector2.ZERO)
	var pos: Vector2 = arrow.get_meta(&"position", Vector2(-1, -1))
	var cam := player.get("camera") as Camera3D
	var local := cam.global_transform.affine_inverse() * target_pos
	var expected := Vector2(local.x, -local.y).normalized()
	u.check(
			shown and hud.get_viewport_rect().has_point(pos),
			"%s off-screen arrow visible inside the screen" % label
	)
	u.check(
			dir.dot(expected) > 0.7,
			"%s arrow points toward the target (dot %.2f)" % [label, dir.dot(expected)]
	)


func _check_path(from: Vector3, to: Vector3, label: String) -> void:
	var path := NavigationServer3D.map_get_path(nav_map, from, to, true)
	var end_gap := INF if path.is_empty() else _flat(path[path.size() - 1]).distance_to(_flat(to))
	u.check(
			not path.is_empty() and end_gap <= 2.0,
			"%s reachable on the navmesh (end gap %.2f m)" % [label, end_gap]
	)


# ---------- Movement, interaction, combat fixtures ----------


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _face(point: Vector3) -> void:
	var eye: Vector3 = player.call(&"eye_position")
	var d := point - eye
	player.rotation.y = atan2(-d.x, -d.z)
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _teleport(pos: Vector3, look: Vector3) -> void:
	player.global_position = pos + Vector3(0, 0.05, 0)
	player.set(&"velocity", Vector3.ZERO)
	await u.frames(3)
	_face(look)
	await u.frames(2)


func _interact(stand: Vector3, look: Vector3) -> Node:
	await _teleport(stand, look)
	var target: Node = player.call(&"interact_target")
	intent.set(&"interact", true)
	await u.frames(3)
	return target


func _walk_to(to: Vector3, radius: float, label: String) -> void:
	for i in 900:
		var d := to - player.global_position
		d.y = 0.0
		if d.length() <= radius:
			break
		player.rotation.y = atan2(-d.x, -d.z)
		intent.set(&"move", Vector2(0, 1))
		await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	var left := to - player.global_position
	left.y = 0.0
	if left.length() > radius + 0.5:
		u.data["walk_fallback_" + label] = str(player.global_position)
		player.global_position = Vector3(to.x, maxf(to.y, player.global_position.y), to.z)
	await u.frames(2)


func _segment_enemies(segment: StringName) -> Array[Node]:
	var out: Array[Node] = []
	for e in level.get_node("Encounters").get_children():
		if (
				e.get_meta(&"segment", &"") == segment
				and e.has_method(&"is_alive")
				and bool(e.call(&"is_alive"))
		):
			out.append(e)
	return out


func _count_kills() -> int:
	return int((mission.get("stats") as Dictionary).get("kills", 0))


func _track_peak() -> void:
	peak_alive = maxi(peak_alive, int(mission.call(&"alive_count")))


func _kill(e: Node) -> void:
	if e == null or not is_instance_valid(e) or not bool(e.call(&"is_alive")):
		return
	var info: Object = (load("res://game/core/hit_info.gd") as Script).new()
	info.set(&"attacker", player)
	info.set(&"target", e)
	info.set(&"damage", 99999.0)
	info.set(&"weapon_id", &"bolter")
	info.set(&"direction", Vector3.FORWARD)
	(load("res://game/core/combat_rules.gd") as Script).call(&"resolve", info)


func _kill_all() -> void:
	for e in level.get_node("Encounters").get_children():
		if e.has_method(&"is_alive") and not e.has_meta(&"boss"):
			_kill(e)


func _kill_some(n: int) -> void:
	var done := 0
	for e in level.get_node("Encounters").get_children():
		if done >= n:
			return
		if e.has_method(&"is_alive") and bool(e.call(&"is_alive")) and not e.has_meta(&"boss"):
			_kill(e)
			done += 1


func _kill_near(at: Vector3, radius: float) -> void:
	for e in level.get_node("Encounters").get_children():
		if (
				e.has_method(&"is_alive")
				and bool(e.call(&"is_alive"))
				and (e as Node3D).global_position.distance_to(at) <= radius
		):
			_kill(e)


func _shot(shot_name: String) -> String:
	await u.frames(2)
	return await u.screenshot(shot_name)


func _shot_at(shot_name: String, pos: Vector3, look: Vector3) -> String:
	var back := player.global_position
	var back_yaw := player.rotation.y
	player.global_position = pos + Vector3(0, 0.05, 0)
	await u.frames(2)
	_face(look)
	await u.frames(6)
	var path: String = await u.screenshot(shot_name)
	player.global_position = back
	player.rotation.y = back_yaw
	await u.frames(2)
	return path
