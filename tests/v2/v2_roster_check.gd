extends SceneTree
## D40-ROSTER check (docs/execution/D40-ROSTER.md; design_v2.md 18.1, 16.6). Rendered.
## M1: the first heavy xeno enters alone late in the relay defence, a second joins a later wave.
## M2: the first spitter appears alone on the water-vault walkway, spitters then join the arena.
## M3: the first bloater runs down the wall walk alone, bloaters then join the plaza and the hold.
## Defence hints (blue / red / finisher) show once each, only in V2; classic chapters show none.
## Run: engine-cli check run --project <game> --script <game>/tests/v2/v2_roster_check.gd
## Prints V2_ROSTER_RESULT checks=N failures=M and saves screenshots to the check output dir.

const Util = preload("res://tests/doom/check_util.gd")
const M2_PATH := "res://game/v2/reliquary/V2Reliquary.tscn"
const M3_PATH := "res://game/v2/bastion/V2Bastion.tscn"
const C1_PATH := "res://game/levels/C1M1.tscn"
const XENO := "res://game/v2/enemies/Xeno.tscn"
const BRUTE := "res://game/v2/enemies/XenoBrute.tscn"
const HINTS_PATH := "res://game/v2/hud/defence_hints.gd"
const INTRO_PATH := "res://game/v2/enemies/monster_intro.gd"
const WALK_Y := 4.8

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var level: Node3D
var mission: Node
var notices: Array = []
var shots: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	shots = DisplayServer.get_name() != "headless"
	(load(HINTS_PATH) as Script).call(&"reset")
	(load(INTRO_PATH) as Script).call(&"reset")
	await u.enter_main(false)
	game = u.game_root()
	root.get_node("/root/GameState").connect(
			&"notice",
			func(
					key: StringName,
					text: String
			) -> void: notices.append([key, text, Engine.get_physics_frames()])
	)
	await _m1_check()
	await _hints_check()
	await _m2_check()
	await _m3_check()
	await _classic_check()
	u.finish("V2_ROSTER_RESULT")
	quit()


# ---------- helpers ----------


func _start_level(path: String) -> void:
	game.get_node("MenuLayer/Menus").call(&"hide_all")
	paused = false
	game.call(&"_set_gameplay_blocked", false)
	game.call(&"_set_gameplay_hud_visible", true)
	game.call(&"start_level", load(path), false)
	await u.frames(30)
	level = game.get("level")
	mission = level.get_node_or_null("Mission")
	player = game.get("player")
	intent = player.get("intent")
	player.set(&"invulnerable", true)


func _notice_count(key: String) -> int:
	return notices.filter(func(n: Array) -> bool: return String(n[0]) == key).size()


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


func _kill_all(holder: Node, keep_kind: StringName = &"") -> void:
	for e in holder.get_children():
		if (
				e.has_method(&"is_alive")
				and not e.has_meta(&"boss")
				and (keep_kind == &"" or e.get_meta(&"kind", &"") != keep_kind)
		):
			_kill(e)


func _alive_kind(holder: Node, kind: StringName) -> int:
	var n := 0
	for e in holder.get_children():
		if (
				e.get_meta(&"kind", &"") == kind
				and e.has_method(&"is_alive")
				and bool(e.call(&"is_alive"))
		):
			n += 1
	return n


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


func _wait(cond: Callable, limit: int) -> int:
	var n: int = 0
	while not bool(cond.call()) and n < limit:
		await u.frames(1)
		n += 1
	return n


# ---------- M1: first heavy xeno ----------


func _m1_check() -> void:
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	level = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(6)
	mission = level.get_node("Mission")
	player = game.get("player")
	intent = player.get("intent")
	player.set(&"invulnerable", true)
	var enemies: Node = level.get_node("Enemies")
	# D47-M1: elite 1 no longer debuts on a 15 s timer; it enters 2.5 s after W2 opens.
	u.check(
			bool(mission.get("elite_enabled")) and float(mission.get("elite_debut_time")) <= 0.0
			and is_equal_approx(float(mission.get("elite_w2_delay")), 2.5),
			"M1 elite 1 is configured as W2 + 2.5 s"
	)
	var relay: Node3D = mission.get("relay")
	(
			await _teleport(
					relay.global_position + Vector3(0, 0, 2.5),
					relay.global_position + Vector3(0, 1.2, 0)
			)
	)
	mission.call(&"_on_relay_activated")
	await u.frames(4)
	u.check(mission.get("phase") == &"defend", "M1 defence started")
	# Keep the swarm thin so the debut is readable: kill every plain xeno as it comes. The
	# W2 open time is sampled from the wave index; the elite is queued for +elite_w2_delay
	# on the same mission clock, so the debut time can be checked against it directly.
	var w2_clock := -1.0
	var guard := 0
	# W1 (first delay) + clear gate + W2 + the elite delay, with margin; 10 frames per poll.
	var guard_limit: int = int((float(mission.get("wave_first_delay")) + 18.0) * 6.0)
	while (mission.get("elite_debut") as Dictionary).is_empty() and guard < guard_limit:
		if w2_clock < 0.0 and int(mission.get("_wave_index")) >= 2:
			w2_clock = float(mission.get("_clock"))
		for e in enemies.get_children():
			if not e.has_meta(&"elite"):
				_kill(e)
		await u.frames(10)
		guard += 1
	var debut: Dictionary = mission.get("elite_debut")
	u.data["m1_elite_debut"] = str(debut)
	u.data["m1_elite_w2_clock"] = w2_clock
	u.check(not debut.is_empty(), "M1: the first heavy xeno appears during the defence")
	u.check(
			int(debut.get("alive_same_kind", -1)) == 0,
			"M1: it appears alone (no other heavy xeno alive)"
	)
	var debut_delta := float(debut.get("time", 0.0)) - w2_clock if w2_clock >= 0.0 else -1.0
	u.check(
			w2_clock >= 0.0 and debut_delta >= 1.5 and debut_delta <= 4.0,
			"M1: it appears 2.5 s after W2 opens (%.2f s after W2)" % debut_delta
	)
	u.check(_notice_count("v2.monster.brute") == 1, "M1: heavy xeno first-appearance notice once")
	var brute: Node3D = null
	for e in enemies.get_children():
		if e.has_meta(&"elite") and bool(e.call(&"is_alive")):
			brute = e
	u.check(brute != null and brute.scene_file_path == BRUTE, "M1: it is the real XenoBrute")
	if brute != null and shots:
		# Look at the side gate it walks out of, from a few metres away.
		await u.frames(60)
		var to := player.global_position - brute.global_position
		to.y = 0.0
		player.global_position = brute.global_position + to.normalized() * minf(to.length(), 7.0)
		await u.frames(2)
		_face(brute.global_position + Vector3(0, 1.4, 0))
		await u.frames(2)
		u.data["shot_m1"] = await u.screenshot("m1_elite_debut")
	# Second elite joins a later wave once the first is down.
	_kill(brute)
	var seen_second := false
	guard = 0
	while not seen_second and guard < 160:
		for e in enemies.get_children():
			if e.has_meta(&"elite") and e != brute and is_instance_valid(e):
				seen_second = true
			elif not e.has_meta(&"elite"):
				_kill(e)
		await u.frames(10)
		guard += 1
	u.check(seen_second, "M1: a second heavy xeno joins a later wave")
	u.check(_notice_count("v2.monster.brute") == 1, "M1: the notice does not repeat")


# ---------- defence hints ----------


func _hints_check() -> void:
	var enemies: Node = level.get_node("Enemies")
	for e in enemies.get_children():
		e.queue_free()
	mission.set_physics_process(false)
	await u.frames(4)
	var hints: Node = null
	for n in game.get_node("HudLayer/V2Hud").get_children():
		if n.get_script() == load(HINTS_PATH):
			hints = n
	u.check(hints != null, "defence hints are mounted under the V2 HUD")
	var bus: Node = root.get_node("/root/CombatEvents")
	var x: Node3D = (load(XENO) as PackedScene).instantiate()
	x.name = "HintXeno"
	enemies.add_child(x)
	x.global_position = player.global_position + Vector3(0, 0, -6)
	await u.frames(2)
	for i in 3:
		bus.emit_signal(&"enemy_cue", x, &"telegraph_parry")
	await u.frames(6)
	u.check(_notice_count("v2.hint.parry") == 1, "blue telegraph hint shows once")
	if shots:
		u.data["shot_hint_parry"] = await u.screenshot("hint_parry")
	await u.frames(200)
	bus.emit_signal(&"enemy_cue", x, &"telegraph_unblockable")
	bus.emit_signal(&"enemy_cue", x, &"telegraph_unblockable")
	await u.frames(6)
	u.check(_notice_count("v2.hint.dodge") == 1, "red telegraph hint shows once")
	if shots:
		u.data["shot_hint_dodge"] = await u.screenshot("hint_dodge")
	await u.frames(200)
	bus.emit_signal(&"enemy_cue", x, &"finisher_ready")
	await u.frames(6)
	bus.emit_signal(&"enemy_cue", x, &"finisher_ready")
	await u.frames(6)
	u.check(_notice_count("v2.hint.finisher") == 1, "finisher hint shows once")
	if shots:
		u.data["shot_hint_finisher"] = await u.screenshot("hint_finisher")
	# Armour stage hint in the same moment: the defence hint waits 1.5 s.
	(load(HINTS_PATH) as Script).call(&"reset")
	var gs: Node = root.get_node("/root/GameState")
	var f0 := Engine.get_physics_frames()
	gs.call(&"notify", &"v2.armor.mk2.hint", "测试阶段提示", {})
	bus.emit_signal(&"enemy_cue", x, &"telegraph_parry")
	await u.frames(30)
	u.check(
			_notice_count("v2.hint.parry") == 1,
			"with a stage hint in the same frame the defence hint waits"
	)
	await u.frames(90)
	var later := notices.filter(
			func(n: Array) -> bool: return String(n[0]) == "v2.hint.parry" and int(n[2]) > f0
	)
	u.check(
			later.size() == 1 and int(later[0][2]) - f0 >= 80,
			"...and shows about 1.5 s later (%d frames)"
			% (int(later[0][2]) - f0 if later.size() > 0 else -1)
	)
	x.queue_free()
	mission.set_physics_process(true)
	await u.frames(4)


# ---------- M2: first spitter ----------


func _m2_check() -> void:
	await _start_level(M2_PATH)
	var enc: Node = level.get_node("Encounters")
	u.check(bool(mission.get("spitter_enabled")), "M2 spitter debut is configured")
	u.check(_alive_kind(enc, &"spitter") == 0, "M2: no spitter before the vault")
	# Open the blue door the way the game does (door opened signal), then walk into the vault.
	mission.set(&"blue_door_opened", true)
	_kill_all(enc)
	await _teleport(Vector3(22.0, 0, 40.5), Vector3(8.0, 1.6, 30.0))
	(
			await _wait(
					func() -> bool: return (
							mission.get("monster_debuts") as Dictionary
					).has(&"spitter"),
					60
			)
	)
	var debut: Dictionary = (mission.get("monster_debuts") as Dictionary).get(&"spitter", {})
	u.data["m2_spitter_debut"] = str(debut)
	u.check(
			not debut.is_empty(),
			"M2: the first spitter appears when the marine enters the water vault"
	)
	u.check(
			int(debut.get("alive_same_kind", -1)) == 0 and _alive_kind(enc, &"spitter") == 1,
			"M2: it appears alone (one spitter)"
	)
	u.check(
			float(debut.get("distance", 0.0)) >= 10.0,
			"M2: at a safe distance (%.1f m)" % float(debut.get("distance", 0.0))
	)
	u.check(_notice_count("v2.monster.spitter") == 1, "M2: spitter first-appearance notice once")
	var spitter: Node3D = null
	for e in enc.get_children():
		if e.get_meta(&"kind", &"") == &"spitter":
			spitter = e
	u.check(
			spitter != null and spitter.global_position.y > 0.9,
			"M2: it stands on the raised walkway (y %.2f)"
			% (spitter.global_position.y if spitter != null else -1.0)
	)
	if spitter != null and shots:
		await u.frames(40)
		_face(spitter.global_position + Vector3(0, 1.0, 0))
		await u.frames(2)
		u.data["shot_m2"] = await u.screenshot("m2_spitter_debut")
	await u.frames(120)
	u.check(
			spitter != null and is_instance_valid(spitter) and int(spitter.get("shots_fired")) > 0,
			"M2: the walkway spitter spits at the marine"
	)
	# Arena waves bring spitters.
	_kill_all(enc)
	mission.set(&"red_door_opened", true)
	await _teleport(Vector3(40.5, 0, 19.0), Vector3(40.5, 1.2, 8.0))
	await _wait(func() -> bool: return mission.get("arena_state") == &"fighting", 120)
	u.check(mission.get("arena_state") == &"fighting", "M2: arena started")
	var arena_spitters := {}
	var guard := 0
	while mission.get("arena_state") == &"fighting" and guard < 200:
		for e in enc.get_children():
			if e.get_meta(&"kind", &"") == &"spitter":
				arena_spitters[e.get_instance_id()] = true
		_kill_all(enc)
		await u.frames(30)
		guard += 1
	u.data["m2_arena_spitters"] = arena_spitters.size()
	u.check(
			arena_spitters.size() >= 3,
			"M2: spitters join the arena waves (%d)" % arena_spitters.size()
	)
	u.check(mission.get("arena_state") == &"cleared", "M2: arena still clears with the spitters")
	u.check(_notice_count("v2.monster.spitter") == 1, "M2: the spitter notice does not repeat")


# ---------- M3: first bloater ----------


func _m3_check() -> void:
	await _start_level(M3_PATH)
	var enc: Node = level.get_node("Encounters")
	u.check(bool(mission.get("bloater_enabled")), "M3 bloater debut is configured")
	await _teleport(Vector3(3.3, WALK_Y, 99.0), Vector3(3.3, WALK_Y, 80.0))
	await u.frames(30)
	# First climbers (WaveA at z 97): clear them, then walk on.
	var guard := 0
	while not (mission.get("monster_debuts") as Dictionary).has(&"bloater") and guard < 40:
		_kill_all(enc, &"bloater")
		var p := player.global_position
		await _teleport(Vector3(3.3, WALK_Y, p.z - 1.5), Vector3(3.3, WALK_Y, p.z - 12.0))
		await u.frames(10)
		guard += 1
	var debut: Dictionary = (mission.get("monster_debuts") as Dictionary).get(&"bloater", {})
	u.data["m3_bloater_debut"] = str(debut)
	u.check(not debut.is_empty(), "M3: the first bloater appears on the wall walk")
	u.check(
			int(debut.get("alive_same_kind", -1)) == 0 and _alive_kind(enc, &"bloater") == 1,
			"M3: it appears alone (one bloater)"
	)
	u.check(
			float(debut.get("distance", 0.0)) >= 15.0,
			"M3: far enough to shoot or dodge (%.1f m)" % float(debut.get("distance", 0.0))
	)
	u.check(_notice_count("v2.monster.bloater") == 1, "M3: bloater first-appearance notice once")
	var bloater: Node3D = null
	for e in enc.get_children():
		if e.get_meta(&"kind", &"") == &"bloater":
			bloater = e
	u.check(
			bloater != null and bloater.scene_file_path.ends_with("XenoBloater.tscn"),
			"M3: it is the real XenoBloater"
	)
	if bloater != null:
		var d0 := player.global_position.distance_to(bloater.global_position)
		# Let it run in to about 9 m (readable size, climber gore settled), then frame it.
		(
				await _wait(
						func() -> bool: return (
								not is_instance_valid(bloater)
								or player.global_position.distance_to(bloater.global_position)
								<= 9.0
						),
						150
				)
		)
		if shots and is_instance_valid(bloater):
			_face(bloater.global_position + Vector3(0, 0.6, 0))
			await u.frames(1)
			u.data["shot_m3"] = await u.screenshot("m3_bloater_debut")
		var d1 := (
				player.global_position.distance_to(
						bloater.global_position
				) if is_instance_valid(bloater)
				else 0.0
		)
		u.check(d1 < d0 - 2.0, "M3: the bloater runs at the marine (%.1f -> %.1f m)" % [d0, d1])
	_kill_all(enc)
	await u.frames(30)
	# Plaza waves bring bloaters.
	for marker in level.call(&"members", &"v2b_wave"):
		(mission.get("_fired_waves") as Dictionary)[String(marker.name)] = true
	await _teleport(Vector3(3.3, WALK_Y, 30.0), Vector3(9.0, WALK_Y, 20.0))
	await _wait(func() -> bool: return mission.get("plaza_state") == &"fighting", 120)
	u.check(mission.get("plaza_state") == &"fighting", "M3: plaza started")
	var plaza_bloaters := {}
	guard = 0
	while mission.get("plaza_state") == &"fighting" and guard < 200:
		for e in enc.get_children():
			if e.get_meta(&"kind", &"") == &"bloater":
				plaza_bloaters[e.get_instance_id()] = true
		_kill_all(enc)
		await u.frames(30)
		guard += 1
	u.data["m3_plaza_bloaters"] = plaza_bloaters.size()
	u.check(
			plaza_bloaters.size() >= 2,
			"M3: bloaters join the plaza waves (%d)" % plaza_bloaters.size()
	)
	u.check(mission.get("plaza_state") == &"cleared", "M3: plaza still clears with the bloaters")
	u.check(_notice_count("v2.monster.bloater") == 1, "M3: the bloater notice does not repeat")


# ---------- classic chapter: no defence hints ----------


func _classic_check() -> void:
	(load(HINTS_PATH) as Script).call(&"reset")
	await _start_level(C1_PATH)
	u.check(not bool(game.get("v2_mode")), "classic chapter is not V2")
	var before := notices.size()
	var bus: Node = root.get_node("/root/CombatEvents")
	var holder: Node = level.get_node_or_null("Enemies")
	if holder == null:
		holder = level
	var x: Node3D = (load(XENO) as PackedScene).instantiate()
	holder.add_child(x)
	x.global_position = player.global_position + Vector3(0, 0, -6)
	await u.frames(2)
	for cue: StringName in [&"telegraph_parry", &"telegraph_unblockable", &"finisher_ready"]:
		bus.emit_signal(&"enemy_cue", x, cue)
	await u.frames(10)
	var hint_notices := notices.slice(
			before
	).filter(func(n: Array) -> bool: return String(n[0]).begins_with("v2.hint."))
	u.check(
			hint_notices.is_empty(),
			"classic chapter shows no defence hints (%d)" % hint_notices.size()
	)
	x.queue_free()
