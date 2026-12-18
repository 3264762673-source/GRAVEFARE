extends SceneTree
## SQ-AUD check (docs/execution/SQ-AUD.md 验收): every squad cue is routed from its real event.
## Loads tests/squad/SqAudTest.tscn (SquadAudioDirector.tscn instanced under Audio, a real
## HeroDaemon / HeroRoot / HeroPatch / HeroSudo and the real enemy scenes) and checks:
##  - library: every SfxCue has streams, a project bus under SFX, loads; every music track and
##    bed loads with the right loop flag, length, tempo grid and the Music / Ambience bus;
##  - skills: real SquadHero.use_skill / primary for all four heroes -> cue at the hero position
##    (3D, so teammates are heard with direction); minigun spin-up -> loop -> spin-down; ROOT
##    third swing heavy; PATCH form change; charged bolt;
##  - enemies: real enemy scenes -> spawn, telegraph-synced windup, attack, hurt, death cues
##    (cartoon shatter by size), bosses roar on spawn / phase;
##  - world / UI: coins with pitch chain, chest white / green / red, upgrade, node activate /
##    charge loop / charged, downed / revived, level up, threat tier, overclock on / off, drop-in;
##  - music state: map 1..4 sets, explore -> combat on engaged enemies (bar-quantised),
##    charge / overclock add-layers, guardian and final boss music, ending / fail, ducking on
##    weapon fire and explosions; ambience bed per map;
##  - negative cases: unknown skill / enemy ids and friendly targets play nothing.
## Rendered run (not --headless): the Dummy driver is used only with set_active_for_tests().
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_aud_check.gd --label SQ-AUD
## Prints SQ_AUD_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const SCENE := "res://tests/squad/SqAudTest.tscn"
const HEROES := {
	&"root": "res://game/squad/heroes/HeroRoot.tscn", &"sudo": "res://game/squad/heroes/HeroSudo.tscn",
	&"daemon": "res://game/squad/heroes/HeroDaemon.tscn", &"patch": "res://game/squad/heroes/HeroPatch.tscn",
}
const ENEMIES := {
	&"imp": "res://game/squad/enemies/Imp.tscn", &"flyer": "res://game/squad/enemies/Flyer.tscn",
	&"keyboard": "res://game/squad/enemies/KeyboardWarrior.tscn", &"admin": "res://game/squad/enemies/ShieldAdmin.tscn",
	&"colossus": "res://game/squad/enemies/Colossus.tscn", &"trending": "res://game/squad/enemies/TrendingBeast.tscn",
	&"algorithm": "res://game/squad/enemies/Algorithm.tscn",
}
const SFX_BUSES: Array[StringName] = [&"Weapons", &"Impacts", &"Enemies", &"UI"]

var u: Variant
var scene: Node3D
var director: Node
var music: Node
var ambience: Node
var squad: Node
var combat: Node
var played: Array[Dictionary] = []
var hit_info_script: Script


func _initialize() -> void:
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await process_frame


func seconds(s: float) -> void:
	var until: int = Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame


func _run() -> void:
	u = Util.new(self)
	hit_info_script = load("res://game/core/hit_info.gd")
	squad = root.get_node("SquadEvents")
	combat = root.get_node("CombatEvents")
	scene = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	director = scene.get_node("Audio/SquadAudioDirector")
	music = director.get_node("Music")
	ambience = director.get_node("Ambience")
	director.call(&"set_active_for_tests")
	director.cue_played.connect(func(id: StringName, pos: Vector3, positional: bool) -> void:
		played.append({"id": id, "pos": pos, "positional": positional, "t": Time.get_ticks_msec()}))
	u.data["audio_driver"] = AudioServer.get_driver_name()
	await frames(3)
	_library()
	_music_assets()
	u.check(StringName(music.call(&"state")) == &"menu", "menu theme while the hero select is open (menu_on_ready)")
	await _skills()
	await _enemies()
	await _world()
	await _music_state()
	await _negatives()
	u.data["cues_seen"] = _seen_ids()
	u.finish("SQ_AUD_RESULT")


# --- helpers ------------------------------------------------------------------------------------

func mark() -> int:
	return played.size()


func since(m: int) -> Array[Dictionary]:
	return played.slice(m)


func ids_since(m: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for p in since(m):
		out.append(p["id"])
	return out


func find(m: int, id: StringName) -> Dictionary:
	for p in since(m):
		if p["id"] == id:
			return p
	return {}


func expect(m: int, id: StringName, label: String, near: Vector3 = Vector3.INF, tolerance: float = 2.5) -> void:
	var p: Dictionary = find(m, id)
	u.check(not p.is_empty(), "%s -> %s (got %s)" % [label, id, ids_since(m)])
	if p.is_empty() or near == Vector3.INF:
		return
	u.check(bool(p["positional"]), "%s: %s positional" % [label, id])
	u.check((p["pos"] as Vector3).distance_to(near) <= tolerance, "%s: %s at %s, expected near %s" % [label, id, p["pos"], near])


func _seen_ids() -> Array:
	var seen: Dictionary = {}
	for p in played:
		seen[String(p["id"])] = true
	return seen.keys()


func spawn_hero(id: StringName, pos: Vector3) -> Node3D:
	var hero: Node3D = (load(HEROES[id]) as PackedScene).instantiate() as Node3D
	hero.set(&"rng_seed", 5)
	scene.get_node("Heroes").add_child(hero)
	hero.global_position = pos
	hero.call(&"set_input_owner", &"script")
	await frames(2)
	return hero


func spawn_enemy(id: StringName, pos: Vector3) -> Node3D:
	var enemy: Node3D = (load(ENEMIES[id]) as PackedScene).instantiate() as Node3D
	if id == &"trending":
		enemy.set(&"drop_height", 0.0)
	scene.get_node("Actors").add_child(enemy)
	enemy.global_position = pos
	await frames(3)
	return enemy


func hit(enemy: Node3D, damage: float, weapon_id: StringName, attacker: Node3D = null, weak: bool = false) -> Object:
	var info: Object = hit_info_script.new()
	info.set(&"attacker", attacker)
	info.set(&"target", enemy)
	info.set(&"position", enemy.global_position + Vector3.UP)
	info.set(&"damage", damage)
	info.set(&"weapon_id", weapon_id)
	info.set(&"is_weakpoint", weak)
	return load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)


func aim(hero: Node3D, point: Vector3) -> void:
	hero.get(&"intent").set(&"aim_point", point)
	hero.call(&"face_point", point)


func hold_primary(hero: Node3D, s: float) -> void:
	hero.get(&"intent").set(&"primary", true)
	await seconds(s)
	hero.get(&"intent").set(&"primary", false)


# --- assets -------------------------------------------------------------------------------------

func _library() -> void:
	var lib: Resource = director.get(&"library")
	u.check(lib != null, "director has a library")
	var cues: Array = lib.get(&"cues")
	u.check(cues.size() >= 95, "library has >= 95 cues (%d)" % cues.size())
	var bad: Array[String] = []
	for c in cues:
		var streams: Array = c.get(&"streams")
		if streams.is_empty() or streams.has(null):
			bad.append("%s streams" % c.get(&"id"))
		if not SFX_BUSES.has(StringName(c.get(&"bus"))):
			bad.append("%s bus %s" % [c.get(&"id"), c.get(&"bus")])
		elif AudioServer.get_bus_index(StringName(c.get(&"bus"))) < 0:
			bad.append("%s bus missing" % c.get(&"id"))
		elif AudioServer.get_bus_send(AudioServer.get_bus_index(StringName(c.get(&"bus")))) != &"SFX":
			bad.append("%s bus not under SFX" % c.get(&"id"))
	u.check(bad.is_empty(), "every cue has streams and an SFX sub-bus: %s" % [bad])
	for id: StringName in [&"daemon_spin_loop", &"teleporter_charge_loop"]:
		var c: Resource = director.call(&"cue", id)
		var s: AudioStreamWAV = (c.get(&"streams") as Array)[0] as AudioStreamWAV
		u.check(s != null and s.loop_mode == AudioStreamWAV.LOOP_FORWARD and s.loop_end > s.loop_begin,
			"%s imports as a forward loop" % id)
	# Skill cues come in 2-4 variants where the card asks for variants (single files are reused
	# AUD-01 one-offs: reload steps, overclock, spin up/down, UI, chest tiers, form change).
	var single_ok: Array[StringName] = [&"sudo_reload", &"sudo_reload_done", &"daemon_reload", &"daemon_reload_done",
		&"daemon_spin_up", &"daemon_spin_down", &"daemon_spin_loop", &"overclock_start", &"overclock_end",
		&"ui_move", &"ui_confirm", &"ui_back", &"chest_white", &"chest_green", &"teleporter_charge_loop",
		&"patch_form_spell", &"patch_form_hammer"]
	var few: Array[String] = []
	for c in cues:
		var n: int = (c.get(&"streams") as Array).size()
		if not single_ok.has(StringName(c.get(&"id"))) and (n < 2 or n > 4):
			few.append("%s=%d" % [c.get(&"id"), n])
	u.check(few.is_empty(), "variant counts 2-4: %s" % [few])


func _music_assets() -> void:
	var maps: Array = music.get(&"maps")
	u.check(maps.size() == 4, "4 map music sets")
	for i in maps.size():
		var s: Resource = maps[i]
		var lengths: Array[float] = []
		var bpms: Array[float] = []
		for layer in ["explore", "combat", "charge", "overclock"]:
			var t: Resource = s.get(layer)
			var stream: AudioStreamOggVorbis = t.get(&"stream") as AudioStreamOggVorbis
			u.check(stream != null and stream.loop, "map %d %s loops" % [i + 1, layer])
			if stream != null:
				lengths.append(stream.get_length())
			bpms.append(float(t.get(&"bpm")))
		u.check(lengths.size() == 4 and absf(lengths.max() - lengths.min()) < 0.01,
			"map %d layers share the length %s" % [i + 1, lengths])
		u.check(bpms.max() == bpms.min() and bpms[0] > 0.0, "map %d layers share the tempo %s" % [i + 1, bpms])
		var t0: Resource = s.get(&"combat")
		var bars: float = lengths[0] / float(t0.call(&"bar_seconds"))
		u.check(absf(bars - roundf(bars)) < 0.02, "map %d loop is a whole number of bars (%.3f)" % [i + 1, bars])
	for prop in ["menu_track", "guardian_track", "guardian_overclock", "final_track", "final_overclock", "ending_track"]:
		var t: Resource = music.get(prop)
		var stream: AudioStreamOggVorbis = t.get(&"stream") as AudioStreamOggVorbis if t != null else null
		u.check(stream != null and stream.loop, "%s loops" % prop)
	var fail: Resource = music.get(&"fail_track")
	u.check(fail != null and not (fail.get(&"stream") as AudioStreamOggVorbis).loop, "fail cue does not loop")
	for v in music.get_children():
		if v is AudioStreamPlayer:
			u.check((v as AudioStreamPlayer).bus == &"Music", "music voice %s on Music" % v.name)
	var beds: Array = ambience.get(&"beds")
	u.check(beds.size() == 4, "4 ambience beds")
	for i in beds.size():
		var b: AudioStreamOggVorbis = beds[i] as AudioStreamOggVorbis
		u.check(b != null and b.loop and b.get_length() >= 60.0, "bed %d loops and is >= 60 s (%.1f)" % [i + 1, b.get_length() if b != null else 0.0])
	for name in ["BedA", "BedB", "Spot"]:
		u.check(StringName(ambience.get_node(name).get(&"bus")) == &"Ambience", "ambience %s on Ambience" % name)


# --- skills -------------------------------------------------------------------------------------

func _skills() -> void:
	var target := Vector3(0, 1, -20)
	var spots := {&"root": Vector3(-6, 0, 0), &"sudo": Vector3(-2, 0, 0), &"daemon": Vector3(2, 0, 0), &"patch": Vector3(6, 0, 0)}
	var expected := {
		&"root": {&"secondary": &"root_cannon", &"mobility": &"root_charge", &"utility": &"root_firewall", &"burst": &"root_slam_rise"},
		&"sudo": {&"secondary": &"sudo_kunai", &"mobility": &"sudo_blink", &"utility": &"sudo_trap", &"burst": &"sudo_mark"},
		&"daemon": {&"secondary": &"daemon_rocket", &"mobility": &"daemon_turret_deploy", &"utility": &"daemon_wall", &"burst": &"daemon_orbital_call"},
		&"patch": {&"secondary": &"patch_judgment_mark", &"mobility": &"patch_leap", &"utility": &"patch_form_hammer", &"burst": &"patch_descent"},
	}
	for id: StringName in expected:
		var hero: Node3D = await spawn_hero(id, spots[id])
		aim(hero, target)
		for slot: StringName in expected[id]:
			if slot == &"burst":
				hero.call(&"add_burst", 100.0)
			var at: Vector3 = hero.global_position + Vector3.UP
			var m: int = mark()
			var used: bool = bool(hero.call(&"use_skill", slot))
			await frames(3)
			if id == &"sudo" and slot == &"mobility":
				at = hero.global_position + Vector3.UP  # blink: the poof plays where she lands
			u.check(used, "%s %s used" % [id, slot])
			expect(m, expected[id][slot], "%s %s" % [id, slot], at, 3.5)
			if slot == &"burst":
				expect(m, &"overclock_start", "%s burst_started" % id)
		await seconds(0.3)
		hero.queue_free()
		await frames(3)
	# Burst ends -> overclock_end cue (force the end through the hero's own timer).
	var r: Node3D = await spawn_hero(&"root", Vector3(-6, 0, 0))
	r.call(&"add_burst", 100.0)
	r.call(&"use_skill", &"burst")
	var m_end: int = mark()
	await seconds(8.6)
	expect(m_end, &"overclock_end", "burst_ended")
	# ROOT three-swing combo: two light swings then the heavy third.
	var m: int = mark()
	aim(r, r.global_position + Vector3(0, 1, -3))
	await hold_primary(r, 1.5)
	var swings: Array[StringName] = []
	for p in since(m):
		if p["id"] in [&"root_slash", &"root_slash_heavy"]:
			swings.append(p["id"])
	u.check(swings.size() >= 3 and swings[2] == &"root_slash_heavy" and swings[0] == &"root_slash",
		"ROOT combo: light, light, heavy (%s)" % [swings])
	r.queue_free()
	# SUDO crossbow, charged bolt (held >= 1 s) and reload sounds.
	var s: Node3D = await spawn_hero(&"sudo", Vector3(-2, 0, 0))
	aim(s, target)
	m = mark()
	await hold_primary(s, 1.4)
	expect(m, &"sudo_bolt", "SUDO crossbow shot", s.global_position + Vector3.UP, 3.0)
	expect(m, &"sudo_bolt_charged", "SUDO charged bolt")
	expect(m, &"sudo_charge", "SUDO charge layer")
	m = mark()
	await hold_primary(s, 4.5)
	expect(m, &"sudo_reload", "SUDO reload_started")
	await seconds(1.6)
	expect(m, &"sudo_reload_done", "SUDO reload_finished")
	s.queue_free()
	# DAEMON minigun: spin-up, loop while firing, spin-down after release.
	var d: Node3D = await spawn_hero(&"daemon", Vector3(2, 0, 0))
	aim(d, target)
	m = mark()
	d.get(&"intent").set(&"primary", true)
	await seconds(1.2)
	expect(m, &"daemon_spin_up", "DAEMON spin-up", d.global_position + Vector3.UP, 3.0)
	expect(m, &"daemon_minigun_shot", "DAEMON minigun shots")
	expect(m, &"daemon_spin_loop", "DAEMON spin loop starts", d.global_position + Vector3.UP, 3.0)
	u.check(int(director.call(&"minigun_loops")) == 1, "DAEMON spin loop running while firing")
	var ups: int = ids_since(m).count(&"daemon_spin_up")
	u.check(ups == 1, "one spin-up per burst (%d)" % ups)
	d.get(&"intent").set(&"primary", false)
	await seconds(0.5)
	expect(m, &"daemon_spin_down", "DAEMON spin-down on release")
	u.check(int(director.call(&"minigun_loops")) == 0, "DAEMON spin loop stopped after release")
	var loop_cue: Resource = director.call(&"cue", &"daemon_spin_loop")
	u.check(loop_cue != null and (loop_cue.get(&"streams") as Array)[0] is AudioStreamWAV, "spin loop voice uses the daemon_spin_loop cue")
	# Drum empties (150 rounds at 12/s) -> reload start / finish.
	m = mark()
	await hold_primary(d, 13.5)
	expect(m, &"daemon_reload", "DAEMON reload_started")
	await seconds(2.8)
	expect(m, &"daemon_reload_done", "DAEMON reload_finished")
	# Orbital strike: incoming whistles over the strike window, at the target area.
	d.call(&"add_burst", 100.0)
	m = mark()
	d.call(&"use_skill", &"burst")
	await seconds(3.5)
	u.check(ids_since(m).count(&"daemon_orbital_incoming") >= 3, "orbital incoming whistles (%d)" % ids_since(m).count(&"daemon_orbital_incoming"))
	await seconds(5.5)
	# Turret shots (deployed turret firing at a dummy enemy).
	var imp: Node3D = await spawn_enemy(&"imp", Vector3(2, 0, -8))
	imp.set_physics_process(false)
	m = mark()
	d.call(&"use_skill", &"mobility")
	await seconds(1.5)
	expect(m, &"daemon_turret_shot", "DAEMON turret fires")
	imp.queue_free()
	d.queue_free()
	# PATCH: holy bolts, form change back to spell, hammer heavy third swing.
	var p: Node3D = await spawn_hero(&"patch", Vector3(6, 0, 0))
	aim(p, target)
	m = mark()
	await hold_primary(p, 0.6)
	expect(m, &"patch_bolt", "PATCH holy bolt", p.global_position + Vector3.UP, 3.0)
	m = mark()
	p.call(&"use_skill", &"utility")
	await frames(3)
	expect(m, &"patch_form_hammer", "PATCH form -> hammer")
	await seconds(1.1)
	m = mark()
	aim(p, p.global_position + Vector3(0, 1, -3))
	await hold_primary(p, 2.2)
	var hs: Array[StringName] = []
	for e in since(m):
		if e["id"] in [&"patch_hammer", &"patch_hammer_heavy"]:
			hs.append(e["id"])
	u.check(hs.size() >= 3 and hs[2] == &"patch_hammer_heavy", "PATCH hammer combo ends heavy (%s)" % [hs])
	m = mark()
	p.call(&"use_skill", &"utility")
	await frames(3)
	expect(m, &"patch_form_spell", "PATCH form -> spell")
	p.queue_free()
	await frames(3)
	# Teammate direction: an AI hero far to the left is heard from the left.
	var ally: Node3D = await spawn_hero(&"root", Vector3(-25, 0, 0))
	ally.set(&"is_bot", true)
	aim(ally, Vector3(-25, 1, -10))
	m = mark()
	ally.call(&"use_skill", &"mobility")
	await frames(3)
	var e2: Dictionary = find(m, &"root_charge")
	u.check(not e2.is_empty() and (e2["pos"] as Vector3).x < -20.0, "teammate skill plays at the teammate (x %.1f)" % [(e2.get("pos", Vector3.ZERO) as Vector3).x])
	ally.queue_free()
	# Skill hit sounds: melee hit, charge hit, area impact once per frame.
	var dummy: Node3D = await spawn_enemy(&"keyboard", Vector3(0, 0, -6))
	dummy.set_physics_process(false)
	for pair in [[&"root_slash", &"root_slash_hit"], [&"root_charge", &"root_charge_hit"], [&"patch_hammer", &"patch_hammer_hit"],
			[&"sudo_bolt", &"hit_bullet"]]:
		m = mark()
		hit(dummy, 1.0, pair[0])
		await frames(1)
		expect(m, pair[1], "hit_landed %s" % pair[0], dummy.global_position + Vector3.UP, 1.5)
	m = mark()
	hit(dummy, 1.0, &"root_slam")
	hit(dummy, 1.0, &"root_slam")
	await frames(1)
	u.check(ids_since(m).count(&"root_slam_impact") == 1, "area impact once per frame (%s)" % [ids_since(m)])
	m = mark()
	hit(dummy, 1.0, &"patch_judgment")
	await frames(1)
	expect(m, &"patch_judgment_strike", "judgment strike impact")
	m = mark()
	hit(dummy, 1.0, &"daemon_rocket")
	await frames(1)
	expect(m, &"rocket_blast", "rocket blast impact")
	m = mark()
	hit(dummy, 1.0, &"daemon_orbital")
	await frames(1)
	expect(m, &"boss_slam", "orbital shell impact")
	await seconds(0.15)
	m = mark()
	hit(dummy, 1.0, &"sudo_bolt", null, true)
	await frames(1)
	expect(m, &"hit_weakpoint", "weak point hit")
	expect(m, &"keyboard_hurt", "keyboard hurt")
	m = mark()
	combat.enemy_cue.emit(dummy, &"trapped")
	await frames(1)
	expect(m, &"sudo_trap_snap", "trap snaps on an enemy")
	dummy.queue_free()
	await frames(3)


# --- enemies ------------------------------------------------------------------------------------

func _enemies() -> void:
	var hero: Node3D = await spawn_hero(&"root", Vector3(0, 0, 6))
	var table := {
		&"imp": [&"imp_spawn", &"imp_windup", &"imp_bite", &"small_hurt", &"small_death"],
		&"flyer": [&"flyer_spawn", &"flyer_windup", &"flyer_shot", &"small_hurt", &"small_death"],
		&"keyboard": [&"keyboard_spawn", &"keyboard_windup", &"keyboard_laser", &"keyboard_hurt", &"medium_death"],
		&"admin": [&"admin_spawn", &"keyboard_windup", &"admin_bolt", &"admin_hurt", &"medium_death"],
		&"colossus": [&"colossus_spawn", &"colossus_windup", &"colossus_slam", &"colossus_hurt", &"large_death"],
	}
	# Any of these attack cues completes the enemy's first windup (the colossus may charge
	# before it slams; the keyboard warrior may slam before it fires).
	var attack_any := {
		&"imp": [&"imp_bite"], &"flyer": [&"flyer_shot"], &"keyboard": [&"keyboard_laser", &"keyboard_slam"],
		&"admin": [&"admin_bolt"], &"colossus": [&"colossus_slam", &"colossus_charge"],
	}
	for id: StringName in table:
		var cues: Array = table[id]
		var m: int = mark()
		var start := Vector3(0, 0, -4) if id in [&"imp", &"colossus", &"keyboard"] else Vector3(0, 0, -12)
		hero.call(&"revive_full", 1.0)
		var e: Node3D = await spawn_enemy(id, start)
		expect(m, cues[0], "%s spawn" % id, e.global_position + Vector3.UP, 2.5)
		e.call(&"alert", hero)
		var tele_at: int = -1
		var attack_at: int = -1
		var attack_id: StringName = &""
		var waited: float = 0.0
		while waited < 9.0 and attack_at < 0:
			await seconds(0.1)
			waited += 0.1
			for p in since(m):
				if attack_at < 0 and (attack_any[id] as Array).has(p["id"]):
					attack_at = int(p["t"])
					attack_id = p["id"]
			if attack_at > 0:
				# The windup that opened this attack: the last windup cue before it.
				for p in since(m):
					if p["id"] == cues[1] and int(p["t"]) <= attack_at:
						tele_at = int(p["t"])
		u.check(tele_at > 0, "%s windup cue on telegraph (%s)" % [id, ids_since(m)])
		u.check(attack_at > 0, "%s attack cue %s (%s)" % [id, attack_id, ids_since(m)])
		if tele_at > 0 and attack_at > 0:
			var lead: float = float(attack_at - tele_at) / 1000.0
			var windup: float = float((e.get(&"def") as Resource).get(&"telegraph_time"))
			u.check(absf(lead - windup) <= 0.25, "%s windup cue leads the attack by the telegraph time (%.2f vs %.2f)" % [id, lead, windup])
			u.data["windup_lead_%s" % id] = lead
		m = mark()
		hit(e, 1.0, &"sudo_bolt", hero)
		await frames(1)
		expect(m, cues[3], "%s hurt" % id)
		m = mark()
		hit(e, 1e6, &"sudo_bolt", hero)
		await frames(2)
		expect(m, cues[4], "%s death (cartoon shatter)" % id, Vector3.INF)
		expect(m, &"kill_confirm", "%s kill confirm" % id)
		await seconds(1.2)
	# Bosses: roar on spawn and on every phase change; boss music.
	for id: StringName in [&"trending", &"algorithm"]:
		var roar: StringName = &"boss_roar_trending" if id == &"trending" else &"boss_roar_algorithm"
		var m: int = mark()
		var b: Node3D = await spawn_enemy(id, Vector3(0, 0, -25))
		await frames(3)
		expect(m, roar, "%s spawn roar" % id, b.global_position + Vector3.UP, 4.0)
		u.check(StringName(music.call(&"state")) == &"boss", "%s spawn switches to boss music" % id)
		var oc: AudioStream = music.call(&"voice_stream", &"boss")
		var want: Resource = music.get(&"final_track" if id == &"algorithm" else &"guardian_track")
		u.check(oc == want.get(&"stream"), "%s plays its own boss track" % id)
		m = mark()
		squad.boss_phase.emit(b, 2)
		await frames(1)
		expect(m, roar, "%s phase roar" % id)
		b.call(&"alert", hero)
		var waited: float = 0.0
		while waited < 7.0 and find(m, &"boss_windup").is_empty() and find(m, &"tile_alarm").is_empty() and find(m, &"falling_whistle").is_empty():
			await seconds(0.1)
			waited += 0.1
		u.check(not find(m, &"boss_windup").is_empty() or not find(m, &"tile_alarm").is_empty() or not find(m, &"falling_whistle").is_empty(),
			"%s move telegraph cue (%s)" % [id, ids_since(m)])
		m = mark()
		hit(b, 1e7, &"sudo_bolt", hero)
		await frames(2)
		expect(m, &"boss_death", "%s death" % id)
		await seconds(1.2)
	# Telegraph kinds with their own cue.
	var dummy: Node3D = await spawn_enemy(&"algorithm", Vector3(0, 0, -30))
	dummy.set_physics_process(false)
	# Windup playback rate follows the telegraph duration (short telegraph -> faster windup).
	var col: Node3D = await spawn_enemy(&"colossus", Vector3(10, 0, -30))
	col.set_physics_process(false)
	await seconds(0.3)
	squad.telegraph.emit(col, &"colossus_slam", col.global_position, 8.0, 0.8)
	var fast: float = float(director.last_pitch.get(&"colossus_windup", 0.0))
	await seconds(0.3)
	squad.telegraph.emit(col, &"colossus_slam", col.global_position, 8.0, 2.0)
	var slow: float = float(director.last_pitch.get(&"colossus_windup", 0.0))
	u.check(fast > slow and slow >= 0.74, "windup rate follows the telegraph duration (%.2f for 0.8 s, %.2f for 2.0 s)" % [fast, slow])
	col.queue_free()
	for pair in [[&"algorithm_tiles", &"tile_alarm"], [&"trending_landing", &"falling_whistle"], [&"admin_link", &"admin_link"]]:
		var m: int = mark()
		squad.telegraph.emit(dummy, pair[0], Vector3(3, 0, -3), 4.0, 1.5)
		await frames(1)
		expect(m, pair[1], "telegraph %s" % pair[0])
	# Every boss attack id has a cue.
	for attack: StringName in [&"trending_slam", &"trending_missiles", &"trending_summon", &"trending_sweep", &"trending_rings",
			&"trending_landing", &"algorithm_ring_laser", &"algorithm_blocks", &"algorithm_tentacles", &"algorithm_tiles", &"algorithm_summon"]:
		var m: int = mark()
		combat.enemy_attack.emit(dummy, attack)
		await seconds(0.1)
		u.check(since(m).size() >= 1, "enemy_attack %s plays a cue" % attack)
	await seconds(0.3)
	var m2: int = mark()
	combat.enemy_attack.emit(dummy, &"keyboard_slam")
	await frames(1)
	expect(m2, &"keyboard_slam", "keyboard slam cue")
	m2 = mark()
	combat.enemy_attack.emit(dummy, &"colossus_charge")
	await frames(1)
	expect(m2, &"colossus_charge", "colossus charge cue")
	m2 = mark()
	hit(dummy, 1.0, &"sudo_bolt")
	await frames(1)
	expect(m2, &"boss_hurt", "boss hurt")
	dummy.queue_free()
	hero.queue_free()
	await frames(3)


# --- world and UI -------------------------------------------------------------------------------

func _world() -> void:
	var m: int = mark()
	squad.run_started.emit([&"root", &"patch", &"daemon"] as Array[StringName], &"standard")
	await frames(1)
	expect(m, &"drop_in", "run_started drop-in")
	# Coin chain: rapid pickups rise in pitch, a pause resets.
	var pitches: Array[float] = []
	for i in 5:
		m = mark()
		squad.coins_changed.emit(10 + i, 1)
		await seconds(0.07)
		pitches.append(float(director.call(&"coin_chain_step")))
		expect(m, &"coin", "coin pickup %d" % i)
	u.check(pitches == [0.0, 1.0, 2.0, 3.0, 4.0], "coin chain steps rise %s" % [pitches])
	await seconds(0.8)
	squad.coins_changed.emit(20, 1)
	await frames(1)
	u.check(int(director.call(&"coin_chain_step")) == 0, "coin chain resets after a pause")
	m = mark()
	squad.coins_changed.emit(10, -25)
	await frames(1)
	u.check(find(m, &"coin").is_empty(), "spending coins plays no pickup")
	# Chests by rarity.
	var chest := Node3D.new()
	scene.add_child(chest)
	chest.global_position = Vector3(4, 0, -4)
	# Rarity comes from UpgradeCatalog.rarity() (SQ-RUN). Without it in this branch, a stub
	# with the same static API is injected through the director's upgrade_catalog_path.
	var rarity_ids: Array = [&"overclock_chip", &"chain_lightning", &"mirror_clone"]
	var catalog_present: bool = ResourceLoader.exists("res://game/squad/run/upgrade_catalog.gd")
	if not catalog_present:
		director.set(&"upgrade_catalog_path", "res://tests/squad/sq_aud_catalog_stub.gd")
	u.data["chest_catalog_present"] = catalog_present
	for r in 3:
		m = mark()
		squad.chest_opened.emit(chest, rarity_ids[r])
		await frames(1)
		expect(m, &"chest_lid", "chest lid", chest.global_position + Vector3.UP, 1.5)
		expect(m, [&"chest_white", &"chest_green", &"chest_red"][r], "chest rarity %d" % r)
	m = mark()
	squad.chest_opened.emit(chest, &"")
	await frames(1)
	expect(m, &"chest_white", "chest with an unknown upgrade falls back to white")
	chest.queue_free()
	for pair in [[&"upgrade_gained", func() -> void: squad.upgrade_gained.emit(&"sharpen_algo", 2)],
			[&"level_up", func() -> void: squad.level_up.emit(3)]]:
		m = mark()
		(pair[1] as Callable).call()
		await frames(1)
		expect(m, pair[0], String(pair[0]))
	# Threat tier rises play a sting; a drop does not.
	m = mark()
	squad.threat_changed.emit(1, 2.1)
	await frames(1)
	expect(m, &"threat_up", "threat tier up")
	m = mark()
	squad.threat_changed.emit(1, 2.2)
	squad.threat_changed.emit(0, 1.0)
	await frames(1)
	u.check(find(m, &"threat_up").is_empty(), "same / lower tier plays nothing")
	# Teleporter node: activate (+ charge loop + charge music layer) -> charged.
	var tp := Node3D.new()
	scene.add_child(tp)
	tp.global_position = Vector3(-8, 0, -8)
	squad.map_started.emit(1, &"neon_city")
	await frames(2)
	m = mark()
	squad.teleporter_activated.emit(tp)
	await frames(2)
	expect(m, &"teleporter_activate", "teleporter activated", tp.global_position + Vector3.UP, 1.5)
	expect(m, &"teleporter_charge_loop", "charge loop starts at the node", tp.global_position + Vector3.UP, 1.5)
	u.check(bool(music.call(&"is_charge_layer_on")), "charge music layer on while charging")
	u.check(_loop_node_playing(&"teleporter_charge_loop"), "charge loop voice playing")
	m = mark()
	squad.teleporter_charged.emit(tp)
	await frames(2)
	expect(m, &"teleporter_charged", "teleporter charged")
	u.check(not bool(music.call(&"is_charge_layer_on")), "charge music layer off when charged")
	u.check(not _loop_node_playing(&"teleporter_charge_loop"), "charge loop stopped when charged")
	tp.queue_free()
	# Downed / revived at the hero.
	var h: Node3D = await spawn_hero(&"patch", Vector3(5, 0, 5))
	m = mark()
	h.call(&"take_damage", 99999.0, Vector3(5, 0, 0), &"test")
	await frames(2)
	expect(m, &"hero_downed", "hero downed", h.global_position + Vector3.UP, 2.0)
	m = mark()
	h.call(&"revive_full", 1.0)
	await frames(2)
	expect(m, &"hero_revived", "hero revived", h.global_position + Vector3.UP, 2.0)
	h.queue_free()
	# UI.
	for name: StringName in [&"move", &"confirm", &"back"]:
		m = mark()
		director.call(&"play_ui", name)
		await frames(1)
		expect(m, StringName("ui_" + String(name)), "UI %s" % name)
	u.check((director.call(&"cue", &"ui_confirm") as Resource).get(&"bus") == &"UI", "UI cues on the UI bus")
	await frames(2)


func _loop_node_playing(id: StringName) -> bool:
	for c in director.get_children(true):
		if c is AudioStreamPlayer3D and c.name == String(id):
			return (c as AudioStreamPlayer3D).playing
	return false


# --- music and ambience state -------------------------------------------------------------------

func _music_state() -> void:
	var maps: Array = music.get(&"maps")
	for i in range(1, 5):
		squad.map_started.emit(i, StringName("map%d" % i))
		await frames(3)
		u.check(int(music.call(&"map_index")) == i and StringName(music.call(&"state")) == &"map", "map %d music state" % i)
		var s: Resource = maps[i - 1]
		u.check(music.call(&"voice_stream", &"explore") == (s.get(&"explore") as Resource).get(&"stream"), "map %d explore stream" % i)
		u.check(music.call(&"voice_stream", &"charge") == (s.get(&"charge") as Resource).get(&"stream"), "map %d charge stream" % i)
		u.check(bool(music.call(&"voice_playing", &"explore")) and bool(music.call(&"voice_playing", &"combat")), "map %d explore+combat run in sync" % i)
		u.check(int(ambience.call(&"current_map")) == i and ambience.call(&"current_stream") == (ambience.get(&"beds") as Array)[i - 1], "map %d ambience bed" % i)
	# Spot sounds of the current map are scheduled around the listener (map 3: page flips).
	squad.map_started.emit(3, &"garden")
	await frames(2)
	var spots: Array = ambience.call(&"spots_for", 3)
	u.check(spots.size() == 1, "map 3 has a spot sound")
	var heard: Array[StringName] = []
	var on_spot := func(id: StringName, _at: Vector3) -> void: heard.append(id)
	ambience.spot_played.connect(on_spot)
	var keep_min: float = float(spots[0].get(&"interval_min"))
	var keep_max: float = float(spots[0].get(&"interval_max"))
	spots[0].set(&"interval_min", 0.1)
	spots[0].set(&"interval_max", 0.2)
	ambience.set(&"_spot_left", {})
	await seconds(0.6)
	spots[0].set(&"interval_min", keep_min)
	spots[0].set(&"interval_max", keep_max)
	ambience.spot_played.disconnect(on_spot)
	u.check(heard.has(&"page_flip"), "map 3 spot sound plays (%s)" % [heard])
	# Explore -> combat when an enemy engages (bar-quantised), back after the calm delay.
	squad.map_started.emit(1, &"neon_city")
	await seconds(0.3)
	u.check(not bool(music.call(&"is_combat")), "explore after map start")
	var hero: Node3D = await spawn_hero(&"root", Vector3(0, 0, 6))
	var imp: Node3D = await spawn_enemy(&"imp", Vector3(0, 0, -6))
	var t0: int = Time.get_ticks_msec()
	imp.call(&"alert", hero)
	var waited: float = 0.0
	while waited < 4.0 and not bool(music.call(&"is_combat")):
		await frames(1)
		waited = float(Time.get_ticks_msec() - t0) / 1000.0
	var bar: float = float((maps[0].get(&"combat") as Resource).call(&"bar_seconds"))
	u.check(bool(music.call(&"is_combat")) and waited <= bar + 0.3, "combat layer within one bar (%.2f s, bar %.2f)" % [waited, bar])
	u.data["combat_switch_s"] = waited
	u.check(float(music.call(&"voice_target_db", &"combat")) > -40.0 and float(music.call(&"voice_target_db", &"explore")) <= -79.0, "crossfade explore -> combat")
	director.set(&"calm_delay", 0.5)
	hit(imp, 1e6, &"sudo_bolt", hero)
	await seconds(0.8)
	var back: float = 0.0
	while back < 4.0 and bool(music.call(&"is_combat")):
		await seconds(0.1)
		back += 0.1
	u.check(not bool(music.call(&"is_combat")), "back to explore after the calm delay")
	director.set(&"calm_delay", 5.0)
	# Overclock add-layer: on with the first hero, off when the last hero ends.
	var other: Node3D = await spawn_hero(&"patch", Vector3(4, 0, 6))
	squad.burst_started.emit(hero)
	squad.burst_started.emit(other)
	await frames(1)
	u.check(bool(music.call(&"is_overclock_layer_on")) and float(music.call(&"voice_target_db", &"overclock")) > -40.0, "overclock layer on")
	squad.burst_ended.emit(hero)
	await frames(1)
	u.check(bool(music.call(&"is_overclock_layer_on")), "overclock layer stays while a teammate is overclocked")
	squad.burst_ended.emit(other)
	await frames(1)
	u.check(not bool(music.call(&"is_overclock_layer_on")), "overclock layer off when nobody is overclocked")
	# Ducking on weapon fire and explosions.
	combat.weapon_fired.emit(&"daemon_rocket", Transform3D(Basis(), Vector3(0, 1, 0)))
	await seconds(0.1)
	var duck_shot: float = float(music.call(&"duck_depth_db"))
	await seconds(0.8)
	combat.explosion.emit(Vector3(0, 0, -5), 4.0)
	await seconds(0.1)
	var duck_blast: float = float(music.call(&"duck_depth_db"))
	u.check(duck_shot < -1.0, "music ducks under weapon fire (%.2f dB)" % duck_shot)
	u.check(duck_blast < duck_shot - 1.0, "explosions duck deeper (%.2f dB)" % duck_blast)
	await seconds(1.0)
	u.check(float(music.call(&"duck_depth_db")) > -0.5, "duck releases")
	# Guardian: boss music, then back to the map layers when defeated.
	var g: Node3D = await spawn_enemy(&"trending", Vector3(0, 0, -30))
	await frames(3)
	u.check(StringName(music.call(&"state")) == &"boss", "guardian boss music")
	squad.burst_started.emit(hero)
	await frames(1)
	u.check(float(music.call(&"voice_target_db", &"overclock")) > -40.0 and music.call(&"voice_stream", &"overclock") == (music.get(&"guardian_overclock") as Resource).get(&"stream"),
		"guardian overclock layer")
	squad.burst_ended.emit(hero)
	hit(g, 1e7, &"sudo_bolt", hero)
	await frames(3)
	squad.boss_defeated.emit(g)
	await frames(2)
	u.check(StringName(music.call(&"state")) == &"map", "back to map music after the guardian")
	# Menu, ending and fail cues.
	music.call(&"play_menu")
	await frames(2)
	u.check(StringName(music.call(&"state")) == &"menu" and music.call(&"voice_stream", &"menu") == (music.get(&"menu_track") as Resource).get(&"stream"), "menu theme")
	squad.run_won.emit({})
	await frames(2)
	u.check(StringName(music.call(&"state")) == &"stinger" and music.call(&"voice_stream", &"stinger") == (music.get(&"ending_track") as Resource).get(&"stream"), "ending on run_won")
	squad.run_failed.emit({})
	await frames(2)
	u.check(music.call(&"voice_stream", &"stinger") == (music.get(&"fail_track") as Resource).get(&"stream"), "fail cue on run_failed")
	hero.queue_free()
	other.queue_free()
	if is_instance_valid(imp):
		imp.queue_free()
	await frames(3)


# --- negative cases -----------------------------------------------------------------------------

func _negatives() -> void:
	var m: int = mark()
	squad.skill_used.emit(null, &"secondary", &"unknown_skill")
	combat.weapon_fired.emit(&"glock17", Transform3D())
	combat.enemy_attack.emit(null, &"unknown_attack")
	var info: Object = hit_info_script.new()
	var friend := Node3D.new()
	scene.add_child(friend)
	info.set(&"target", friend)
	info.set(&"weapon_id", &"sudo_bolt")
	combat.hit_landed.emit(info)
	combat.enemy_killed.emit(friend, info)
	await frames(2)
	u.check(since(m).is_empty(), "unknown ids, classic weapons and non-squad targets play nothing (%s)" % [ids_since(m)])
	friend.queue_free()
	director.call(&"stop_all")
	music.call(&"stop_music")
	await frames(2)
