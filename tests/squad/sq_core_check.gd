extends SceneTree
## SQ-CORE acceptance (docs/execution/SQ-CORE.md): every skill of the four heroes hits training
## dummies through HitInfo + CombatRules with design.md §4 damage (±1), cooldown lengths,
## overclock keeps ammo, downed -> revived at 40 %, stealth not targetable, strafe faces the
## crosshair, plus movement, armor, reload and revive timing. One rendered screenshot at the end.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_core_check.gd --label SQ-CORE
## (add --headless for the logic only; the screenshot needs a rendered run).
## Fixture notes: heroes and dummies are placed directly, burst is filled directly and skills are
## triggered through HeroIntent one-shots (the same path the input layers use). The input layers
## themselves (pointer lock, touch buttons) are not exercised here.

const SCENE := "res://tests/squad/SqCoreTest.tscn"
const HEROES := {
	&"root": "res://game/squad/heroes/HeroRoot.tscn",
	&"sudo": "res://game/squad/heroes/HeroSudo.tscn",
	&"daemon": "res://game/squad/heroes/HeroDaemon.tscn",
	&"patch": "res://game/squad/heroes/HeroPatch.tscn",
}
const BASE := 12.0

var out_dir: String = OS.get_environment("CHECK_OUT")
var data: Dictionary = {}
var failures: Array[String] = []
var passes: int = 0
var scene: Node3D
var dummies: Array[Node] = []
var events: Dictionary = {}
var bus: Node
var combat_bus: Node


func _initialize() -> void:
	_run.call_deferred()


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


func near(a: float, b: float, tol: float = 1.0) -> bool:
	return absf(a - b) <= tol


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func seconds(s: float) -> void:
	await frames(int(ceil(s * 60.0)))


func _count(sig: String) -> int:
	return (events.get(sig, []) as Array).size()


func _log(sig: String, entry: Variant) -> void:
	if not events.has(sig):
		events[sig] = []
	(events[sig] as Array).append(entry)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	scene = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	bus = root.get_node("SquadEvents")
	combat_bus = root.get_node("CombatEvents")
	for s in ["skill_used", "skill_ready", "hero_damaged", "hero_downed", "hero_revived", "hero_died", "burst_started", "burst_ended", "form_changed"]:
		bus.connect(s, func(a: Variant = null, b: Variant = null, c: Variant = null) -> void: _log(s, [a, b, c]))
	combat_bus.connect("reload_started", func(id: StringName, _e: bool) -> void: _log("reload_started", id))
	combat_bus.connect("reload_finished", func(id: StringName) -> void: _log("reload_finished", id))
	combat_bus.connect("hit_landed", func(info: Object) -> void: _log("hit_landed", info.get("weapon_id")))
	for d in scene.get_node("Dummies").get_children():
		dummies.append(d)
	await frames(3)

	await _test_root()
	await _test_sudo()
	await _test_daemon()
	await _test_patch()
	await _test_common()
	await _test_input()
	await _shot()
	_finish()


# --- Fixture helpers ----------------------------------------------------------------------------

func spawn_hero(id: StringName, pos: Vector3 = Vector3.ZERO) -> Node3D:
	var hero: Node3D = (load(HEROES[id]) as PackedScene).instantiate() as Node3D
	hero.set(&"rng_seed", 11)
	scene.get_node("Heroes").add_child(hero)
	hero.global_position = pos
	hero.call(&"set_input_owner", &"script")
	await frames(2)
	return hero


func remove_hero(hero: Node3D) -> void:
	hero.queue_free()
	for n in scene.get_children():
		if n.has_method(&"launch") or n.is_in_group(&"squad_deployable"):
			n.queue_free()
	await frames(2)


## Dummy i at `pos`, cleared. Unused dummies are parked far away.
func place(positions: Array) -> void:
	for i in dummies.size():
		var d: Node3D = dummies[i]
		d.call(&"reset_dummy")
		d.global_position = positions[i] if i < positions.size() else Vector3(200.0 + 10.0 * i, 0.0, 200.0)


func clear_dummies() -> void:
	for d in dummies:
		d.call(&"reset_dummy")


func aim_at(hero: Node3D, point: Vector3) -> void:
	var intent: Object = hero.get(&"intent")
	intent.set(&"aim_point", point)
	hero.call(&"face_point", point)
	var to: Vector3 = point - hero.global_position
	hero.set(&"view_yaw", atan2(-to.x, -to.z))


func press(hero: Node3D, field: String) -> void:
	hero.get(&"intent").set(field, true)
	await frames(1)


func dmg(d: Node, id: StringName) -> Array:
	return d.call(&"damage_by", id)


func total(a: Array) -> float:
	var t: float = 0.0
	for x in a:
		t += float(x)
	return t


func all_near(a: Array, value: float) -> bool:
	if a.is_empty():
		return false
	for x in a:
		if not near(float(x), value):
			return false
	return true


func cd_total(hero: Node3D, slot: StringName) -> float:
	var v: Vector2 = hero.call(&"skill_cooldown", slot)
	return v.y


func cd_left(hero: Node3D, slot: StringName) -> float:
	var v: Vector2 = hero.call(&"skill_cooldown", slot)
	return v.x


func fill_burst(hero: Node3D) -> void:
	hero.set(&"burst", 100.0)


# --- ROOT ---------------------------------------------------------------------------------------

func _test_root() -> void:
	var hero: Node3D = await spawn_hero(&"root")
	var r: Dictionary = {}
	check(near(float(hero.get(&"health")), 180.0, 0.01), "root base health 180")
	# Primary: three-hit combo 120/120/220 % on a dummy 2.5 m ahead; third hit knocks back.
	place([Vector3(0, 0, -2.5)])
	aim_at(hero, Vector3(0, 1, -2.5))
	hero.get(&"intent").set(&"primary", true)
	await seconds(1.45)
	hero.get(&"intent").set(&"primary", false)
	var slash: Array = dmg(dummies[0], &"root_slash")
	r["slash"] = slash
	check(slash.size() >= 3 and near(slash[0], 14.4) and near(slash[1], 14.4) and near(slash[2], 26.4), "root slash combo 14.4/14.4/26.4")
	check((dummies[0].get(&"knockbacks") as Array).size() >= 1, "root third slash knocks back")
	check(_count("hit_landed") >= 3, "root slash goes through CombatRules (hit_landed)")
	await seconds(1.0)
	# Secondary: 8 pellets x 40 % at 6 m.
	place([Vector3(0, 0, -6)])
	aim_at(hero, Vector3(0, 1.1, -6))
	await press(hero, "secondary_pressed")
	await frames(2)
	var pellets: Array = dmg(dummies[0], &"root_cannon")
	r["cannon"] = pellets
	check(pellets.size() >= 6 and all_near(pellets, 4.8), "root cannon pellets 4.8 each (>=6 of 8 at 6 m)")
	check(near(cd_total(hero, &"secondary"), 3.0, 0.01) and cd_left(hero, &"secondary") > 2.8, "root cannon cooldown 3 s")
	# Mobility: 8 m charge in 0.35 s, 200 % to the dummy in its path, 50 % damage taken while charging.
	place([Vector3(0, 0, -4)])
	hero.global_position = Vector3.ZERO
	aim_at(hero, Vector3(0, 1, -10))
	var start: Vector3 = hero.global_position
	await press(hero, "mobility_pressed")
	await frames(3)
	var hp0: float = float(hero.get(&"health"))
	hero.call(&"take_damage", 20.0, hero.global_position + Vector3(0, 0, -3), &"test")
	r["charge_damage_taken"] = hp0 - float(hero.get(&"health"))
	await seconds(0.45)
	var moved: float = (hero.global_position - start).length()
	r["charge_distance"] = moved
	check(moved > 7.0 and moved < 9.0, "root charge travels ~8 m (%.2f)" % moved)
	check(all_near(dmg(dummies[0], &"root_charge"), 24.0), "root charge 200 % = 24")
	check(near(float(r["charge_damage_taken"]), 20.0 * (100.0 / 120.0) * 0.5, 0.05), "root charge halves damage (armor 20 then 50 %)")
	check(near(cd_total(hero, &"mobility"), 6.0, 0.01), "root charge cooldown 6 s")
	hero.call(&"heal", 999.0, &"test")
	# Utility: firewall taunt 10 m for 4 s + shield on layer 9.
	await press(hero, "utility_pressed")
	await frames(1)
	check(hero.is_in_group(&"taunt_source") and near(float(hero.get_meta(&"taunt_radius", 0.0)), 10.0, 0.01), "root firewall taunts (group + 10 m meta)")
	var shield: Node = null
	for c in hero.get_children():
		if c.is_in_group(&"squad_deployable"):
			shield = c
	check(shield != null and int(shield.get_node("Body").get(&"collision_layer")) == 256 and int(shield.get_node("Body").get(&"collision_mask")) == 128, "firewall shield on layer 9, masks only layer 8")
	check(near(cd_total(hero, &"utility"), 10.0, 0.01), "root firewall cooldown 10 s")
	await seconds(4.1)
	check(not hero.is_in_group(&"taunt_source"), "root taunt ends after 4 s")
	# Burst: slam 9 m radius 800 % = 96; dummy at 8 m is hit, dummy at 14 m is not; guard 3 s.
	place([Vector3(0, 0, -8), Vector3(0, 0, -14)])
	hero.global_position = Vector3.ZERO
	fill_burst(hero)
	await press(hero, "burst_pressed")
	await seconds(1.2)
	var slam: Array = dmg(dummies[0], &"root_slam")
	r["slam"] = slam
	check(all_near(slam, 96.0) and slam.size() == 1, "root slam 800 % = 96 at 8 m")
	check(dmg(dummies[1], &"root_slam").is_empty(), "root slam misses at 14 m")
	check(bool(hero.call(&"has_buff", &"guard")), "root slam leaves a damage guard")
	check(bool(hero.call(&"is_overclocked")), "burst starts overclock")
	# Passive: armor +30 below 50 % health.
	hero.set(&"health", 80.0)
	check(near(float(hero.call(&"armor")), 50.0, 0.01), "root passive armor +30 below half health")
	hero.set(&"health", 180.0)
	check(near(float(hero.call(&"armor")), 20.0, 0.01), "root armor 20 at full health")
	data["root"] = r
	await remove_hero(hero)


# --- SUDO ---------------------------------------------------------------------------------------

func _test_sudo() -> void:
	var hero: Node3D = await spawn_hero(&"sudo")
	var r: Dictionary = {}
	# Primary: 3 bolts/s x 90 % (10.8). Magazine 12, reload 1.4 s.
	place([Vector3(0, 0, -15)])
	aim_at(hero, Vector3(0, 1, -15))
	hero.get(&"intent").set(&"primary", true)
	await seconds(0.95)
	hero.get(&"intent").set(&"primary", false)
	await seconds(0.5)
	var bolts: Array = dmg(dummies[0], &"sudo_bolt")
	r["bolts"] = bolts
	check(bolts.size() == 3, "sudo fires 3 bolts in ~1 s (%d)" % bolts.size())
	check(all_near(bolts, 10.8) or _crit_ok(bolts, 10.8), "sudo bolt 90 % = 10.8 (crits x2)")
	check(int(hero.call(&"ammo_count")) == 9, "sudo magazine 12 -> 9 after 3 shots")
	# Charged bolt: hold > 1 s -> piercing 450 % (54) through two dummies in a line.
	place([Vector3(0, 0, -8), Vector3(0, 0, -16)])
	hero.get(&"kit").set(&"ammo", 12)
	hero.set(&"rng_seed", 0)
	aim_at(hero, Vector3(0, 1, -16))
	hero.get(&"intent").set(&"primary", true)
	await seconds(1.2)
	hero.get(&"intent").set(&"primary", false)
	await seconds(0.5)
	var c1: Array = dmg(dummies[0], &"sudo_bolt_charged")
	var c2: Array = dmg(dummies[1], &"sudo_bolt_charged")
	r["charged"] = [c1, c2]
	check(c1.size() == 1 and c2.size() == 1, "sudo charged bolt pierces both dummies")
	check((all_near(c1, 54.0) or _crit_ok(c1, 54.0)) and (all_near(c2, 54.0) or _crit_ok(c2, 54.0)), "sudo charged bolt 450 % = 54")
	# Reload: the last round starts the reload (reload_started with the skill id); done at 1.4 s.
	await seconds(0.5)
	hero.get(&"kit").set(&"ammo", 1)
	var rs0: int = _count("reload_started")
	hero.get(&"intent").set(&"primary", true)
	await frames(2)
	hero.get(&"intent").set(&"primary", false)
	check(_count("reload_started") == rs0 + 1 and (events["reload_started"] as Array).back() == &"sudo_bolt", "sudo empty magazine starts reload (weapon_id sudo_bolt)")
	await seconds(1.2)
	check(bool(hero.call(&"is_reloading")), "sudo still reloading at 1.0 s")
	await seconds(0.3)
	check(not bool(hero.call(&"is_reloading")) and int(hero.call(&"ammo_count")) == 12, "sudo reload done after 1.4 s, magazine 12")
	# Secondary: 5 kunai, 15 deg apart, 160 % (19.2). Close dummy takes the middle ones.
	place([Vector3(0, 0, -5), Vector3(-2.2, 0, -4.5), Vector3(2.2, 0, -4.5)])
	aim_at(hero, Vector3(0, 1, -5))
	await press(hero, "secondary_pressed")
	await seconds(0.4)
	var kunai: Array = []
	for d in dummies:
		kunai.append_array(dmg(d, &"sudo_kunai"))
	r["kunai"] = kunai
	check(kunai.size() >= 3 and (all_near(kunai, 19.2) or _crit_ok(kunai, 19.2)), "sudo kunai fan 160 %% = 19.2 (%d hits)" % kunai.size())
	check(near(cd_total(hero, &"secondary"), 4.0, 0.01), "sudo kunai cooldown 4 s")
	# Mobility: 10 m blink + 2 s stealth (not targetable), cooldown 7 s.
	place([])
	hero.global_position = Vector3.ZERO
	aim_at(hero, Vector3(0, 1, -20))
	await press(hero, "mobility_pressed")
	await frames(2)
	var blink: float = hero.global_position.length()
	r["blink"] = blink
	check(blink > 9.0 and blink < 10.5, "sudo blink ~10 m (%.2f)" % blink)
	check(not bool(hero.call(&"is_targetable")), "sudo stealth: not targetable")
	check(near(cd_total(hero, &"mobility"), 7.0, 0.01), "sudo blink cooldown 7 s")
	await seconds(2.1)
	check(bool(hero.call(&"is_targetable")), "sudo targetable again after 2 s")
	# Kill passive: mobility cooldown -1 s per kill.
	var before_cd: float = cd_left(hero, &"mobility")
	var mortal: Node3D = dummies[0]
	mortal.set(&"immortal", false)
	mortal.set(&"max_health", 5.0)
	mortal.call(&"reset_dummy")
	mortal.global_position = hero.global_position + Vector3(0, 0, -6)
	aim_at(hero, mortal.global_position + Vector3(0, 1, 0))
	hero.get(&"intent").set(&"primary", true)
	await seconds(0.3)
	hero.get(&"intent").set(&"primary", false)
	var after_cd: float = cd_left(hero, &"mobility")
	r["kill_refund"] = [before_cd, after_cd]
	check(not bool(mortal.call(&"is_alive")) and before_cd - after_cd > 1.2, "sudo kill shortens blink cooldown by 1 s")
	mortal.set(&"immortal", true)
	mortal.set(&"max_health", 100000.0)
	mortal.call(&"reset_dummy")
	# Utility: trap roots for 3 s, cooldown 8 s.
	place([Vector3(0, 0, -36)])
	hero.global_position = Vector3(0, 0, -30)
	aim_at(hero, Vector3(0, 0, -36))
	await press(hero, "utility_pressed")
	await seconds(0.5)
	check(int(dummies[0].get(&"root_calls")) == 1 and near(float(dummies[0].get(&"rooted_for")), 3.0, 0.5), "sudo trap roots the dummy for 3 s")
	check(near(cd_total(hero, &"utility"), 8.0, 0.01), "sudo trap cooldown 8 s")
	# Passive crit +25 %.
	check(near(float(hero.call(&"stat", &"crit")), 0.25, 0.001), "sudo passive crit +25 %")
	# Burst: mark up to 8 visible enemies, 4 x 300 % (36) homing shots over 2.5 s.
	place([Vector3(-3, 0, -40), Vector3(3, 0, -42), Vector3(0, 0, -45)])
	hero.global_position = Vector3(0, 0, -30)
	aim_at(hero, Vector3(0, 1, -42))
	fill_burst(hero)
	await press(hero, "burst_pressed")
	await seconds(3.2)
	var marks: Array = []
	var per: Array = []
	for i in 3:
		var m: Array = dmg(dummies[i], &"sudo_mark")
		per.append(m.size())
		marks.append_array(m)
	r["mark_hits_per_dummy"] = per
	check(per == [4, 4, 4], "sudo mark: 4 homing shots on each of 3 marked dummies")
	check(all_near(marks, 36.0) or _crit_ok(marks, 36.0), "sudo mark 300 % = 36")
	data["sudo"] = r
	await remove_hero(hero)


func _crit_ok(a: Array, base: float) -> bool:
	if a.is_empty():
		return false
	for x in a:
		if not (near(float(x), base) or near(float(x), base * 2.0)):
			return false
	return true


# --- DAEMON -------------------------------------------------------------------------------------

func _test_daemon() -> void:
	var hero: Node3D = await spawn_hero(&"daemon")
	var r: Dictionary = {}
	# Primary: 0.4 s spin-up, then 12 shots/s x 35 % (4.2); moving x0.7 while firing.
	place([Vector3(0, 0, -8)])
	aim_at(hero, Vector3(0, 1.1, -8))
	hero.get(&"intent").set(&"primary", true)
	await seconds(0.3)
	var early: int = dmg(dummies[0], &"daemon_minigun").size()
	await seconds(1.1)
	hero.get(&"intent").set(&"primary", false)
	var shots: Array = dmg(dummies[0], &"daemon_minigun")
	r["minigun_hits"] = shots.size()
	r["minigun_early"] = early
	check(early == 0, "daemon minigun spins up 0.4 s before firing")
	check(shots.size() >= 10 and shots.size() <= 14 and all_near(shots, 4.2), "daemon minigun ~12 hits/s x 4.2 (%d)" % shots.size())
	var ammo: int = int(hero.call(&"ammo_count"))
	check(ammo < 150 and ammo >= 135, "daemon drum 150 drains (%d)" % ammo)
	# Firing slows movement to 0.7 x 5.8.
	await frames(2)
	check(near(float(hero.call(&"move_speed")), 5.8, 0.01), "daemon move speed 5.8 when not firing")
	hero.get(&"intent").set(&"primary", true)
	await frames(2)
	check(near(float(hero.call(&"move_speed")), 5.8 * 0.7, 0.01), "daemon firing move speed x0.7")
	hero.get(&"intent").set(&"primary", false)
	await frames(1)
	# Overclock: ammo does not drop, no reload.
	fill_burst(hero)
	hero.get(&"kit").set(&"ammo", 5)
	place([Vector3(0, 0, -30)])
	aim_at(hero, Vector3(0, 0, -30))
	await press(hero, "burst_pressed")
	check(bool(hero.call(&"is_overclocked")), "daemon overclock active")
	var oc_ammo: int = int(hero.call(&"ammo_count"))
	place([Vector3(0, 0, -8)])
	aim_at(hero, Vector3(0, 1.1, -8))
	var rs0: int = _count("reload_started")
	hero.get(&"intent").set(&"primary", true)
	await seconds(1.5)
	hero.get(&"intent").set(&"primary", false)
	r["overclock_hits"] = dmg(dummies[0], &"daemon_minigun").size()
	check(int(hero.call(&"ammo_count")) == oc_ammo and oc_ammo == 150, "overclock: magazine refilled and not consumed")
	check(_count("reload_started") == rs0, "overclock: no reload")
	check(dmg(dummies[0], &"daemon_minigun").size() > 14, "overclock +30 %% attack speed (%d hits in 1.5 s)" % dmg(dummies[0], &"daemon_minigun").size())
	# Overclock: cooldowns tick x3. Orbital shells land meanwhile far away (dummy parked).
	hero.call(&"refresh_skills")
	await press(hero, "utility_pressed")
	await seconds(2.0)
	r["wall_cd_after_2s_overclock"] = cd_left(hero, &"utility")
	check(near(cd_left(hero, &"utility"), 14.0 - 6.0, 0.3), "overclock cooldown speed x3 (wall 14 s -> %.2f after 2 s)" % cd_left(hero, &"utility"))
	await seconds(6.2)
	check(not bool(hero.call(&"is_overclocked")), "overclock ends after 8 s")
	check(_count("burst_ended") >= 1, "burst_ended emitted")
	# Orbital: 12 shells x 400 % (48) inside the 12 m wide target area within ~3 s.
	var orb: Array = dmg(dummies[0], &"daemon_orbital")
	r["orbital_on_moved_dummy"] = orb.size()
	place([Vector3(0, 0, -30)])
	hero.call(&"refresh_skills")
	fill_burst(hero)
	aim_at(hero, Vector3(0, 0, -30))
	var booms: Array = []
	var on_boom := func(p: Vector3, _rad: float) -> void: booms.append(p)
	combat_bus.connect("explosion", on_boom)
	await press(hero, "burst_pressed")
	await seconds(3.5)
	combat_bus.disconnect("explosion", on_boom)
	var inside: int = 0
	for p in booms:
		if Vector2((p as Vector3).x, (p as Vector3).z + 30.0).length() <= 6.01:
			inside += 1
	r["orbital_explosions_in_area"] = inside
	check(booms.size() == 12 and inside == 12, "daemon orbital drops 12 shells inside the 12 m area (%d/%d)" % [inside, booms.size()])
	var shells: Array = dmg(dummies[0], &"daemon_orbital")
	r["orbital"] = shells
	check(shells.size() >= 1 and all_near(shells, 48.0), "daemon orbital shells 400 %% = 48 (%d on the dummy)" % shells.size())
	await seconds(5.0)
	# Secondary: 3 stored rockets, direct 600 % (72) + 4 m splash 300 % (36) to the direct target
	# and 36 to a neighbour; 5 s recharge each.
	hero.call(&"refresh_skills")
	place([Vector3(0, 0, -10), Vector3(2.5, 0, -10)])
	aim_at(hero, Vector3(0, 1, -10))
	await press(hero, "secondary_pressed")
	await seconds(0.6)
	var direct: Array = dmg(dummies[0], &"daemon_rocket")
	var side: Array = dmg(dummies[1], &"daemon_rocket")
	r["rocket_direct"] = direct
	r["rocket_side"] = side
	check(direct.size() == 2 and near(direct[0], 72.0) and near(direct[1], 36.0), "daemon rocket direct 72 + splash 36")
	check(all_near(side, 36.0) and side.size() == 1, "daemon rocket splash 36 to neighbour")
	var ch: Vector2i = hero.call(&"skill_charges", &"secondary")
	check(ch == Vector2i(2, 3), "daemon rockets: 3 charges, 2 left")
	await press(hero, "secondary_pressed")
	await press(hero, "secondary_pressed")
	await press(hero, "secondary_pressed")
	ch = hero.call(&"skill_charges", &"secondary")
	check(ch.x == 0, "daemon rockets: fourth press refused at 0 charges")
	await seconds(5.1)
	ch = hero.call(&"skill_charges", &"secondary")
	check(ch.x == 1, "daemon rocket recharges one per 5 s")
	# Mobility: turret 8 shots/s x 30 % (3.6), max 2 turrets, 20 s life, layer 9.
	place([Vector3(0, 0, -12)])
	hero.global_position = Vector3.ZERO
	aim_at(hero, Vector3(0, 1, -12))
	hero.call(&"refresh_skills")
	await press(hero, "mobility_pressed")
	await seconds(1.0)
	var tur: Array = dmg(dummies[0], &"daemon_turret")
	r["turret_hits_1s"] = tur.size()
	check(tur.size() >= 6 and tur.size() <= 9 and all_near(tur, 3.6), "daemon turret ~8 hits/s x 3.6 (%d)" % tur.size())
	var turrets: Array = hero.get(&"kit").get(&"turrets")
	check(turrets.size() == 1 and int((turrets[0] as Node).get(&"collision_layer")) == 256 and int((turrets[0] as Node).get(&"collision_mask")) == 128, "turret on layer 9, masks only layer 8")
	check(near(cd_total(hero, &"mobility"), 12.0, 0.01), "daemon turret cooldown 12 s")
	hero.call(&"refresh_skills")
	await press(hero, "mobility_pressed")
	hero.call(&"refresh_skills")
	await press(hero, "mobility_pressed")
	await frames(2)
	var live: int = 0
	for t in hero.get(&"kit").get(&"turrets"):
		if is_instance_valid(t) and not (t as Node).is_queued_for_deletion():
			live += 1
	check(live == 2, "daemon keeps at most 2 turrets")
	# Utility: cover wall 6 m wide, 12 s, layer 9.
	hero.call(&"refresh_skills")
	await press(hero, "utility_pressed")
	await frames(1)
	var wall: Node = null
	for n in hero.get_parent().get_children():
		if n.name.begins_with("CoverWall"):
			wall = n
	check(wall != null and near(float(wall.get(&"lifetime")), 12.0, 0.01) and int(wall.get_node("Body").get(&"collision_layer")) == 256, "daemon cover wall 12 s on layer 9")
	# Passive: braced when still (20 % less damage).
	hero.set(&"velocity", Vector3.ZERO)
	var hp0: float = float(hero.get(&"health"))
	hero.call(&"take_damage", 22.0, hero.global_position + Vector3(0, 0, -3), &"test")
	r["still_taken"] = hp0 - float(hero.get(&"health"))
	check(near(float(r["still_taken"]), 22.0 * (100.0 / 110.0) * 0.8, 0.05), "daemon passive: still -> 20 % less damage")
	data["daemon"] = r
	await remove_hero(hero)


# --- PATCH --------------------------------------------------------------------------------------

func _test_patch() -> void:
	var hero: Node3D = await spawn_hero(&"patch")
	var r: Dictionary = {}
	# Spell form: 2.5 bolts/s x 140 % (16.8), 2 m splash.
	place([Vector3(0, 0, -10), Vector3(1.4, 0, -10)])
	aim_at(hero, Vector3(0, 1, -10))
	hero.get(&"intent").set(&"primary", true)
	await seconds(1.0)
	hero.get(&"intent").set(&"primary", false)
	await seconds(0.5)
	var bolts: Array = dmg(dummies[0], &"patch_bolt")
	var splash: Array = dmg(dummies[1], &"patch_bolt")
	r["bolts"] = bolts
	r["splash"] = splash
	check(bolts.size() == 3 and all_near(bolts, 16.8), "patch holy bolt 140 % = 16.8, 3 in 1 s")
	check(splash.size() == 3 and all_near(splash, 16.8), "patch holy bolt 2 m splash hits the neighbour")
	# Utility: switch to hammer form (1 s cooldown), form_changed.
	await press(hero, "utility_pressed")
	check(StringName(hero.get(&"kit").get(&"form")) == &"hammer" and _count("form_changed") == 1, "patch switches to hammer form")
	check(near(cd_total(hero, &"utility"), 1.0, 0.01), "patch form switch cooldown 1 s")
	check((hero.get_node("hand_r/Mace") as Node3D).visible and not (hero.get_node("hand_r/Tome") as Node3D).visible, "hammer form shows mace, hides tome")
	# Hammer combo 150/150/280 % = 18/18/33.6.
	place([Vector3(0, 0, -2.4)])
	aim_at(hero, Vector3(0, 1, -2.4))
	hero.get(&"intent").set(&"primary", true)
	await seconds(1.55)
	hero.get(&"intent").set(&"primary", false)
	var ham: Array = dmg(dummies[0], &"patch_hammer")
	r["hammer"] = ham
	check(ham.size() >= 3 and near(ham[0], 18.0) and near(ham[1], 18.0) and near(ham[2], 33.6), "patch hammer combo 18/18/33.6")
	# Front guard: 50 % from the front, full from behind.
	var hp0: float = float(hero.get(&"health"))
	hero.call(&"take_damage", 22.0, hero.global_position + Vector3(0, 1, -3), &"test")
	var front: float = hp0 - float(hero.get(&"health"))
	hp0 = float(hero.get(&"health"))
	hero.call(&"take_damage", 22.0, hero.global_position + Vector3(0, 1, 3), &"test")
	var back: float = hp0 - float(hero.get(&"health"))
	r["guard"] = [front, back]
	check(near(front, 22.0 * (100.0 / 110.0) * 0.5, 0.05) and near(back, 22.0 * (100.0 / 110.0), 0.05), "patch hammer form halves frontal damage")
	await seconds(1.1)
	await press(hero, "utility_pressed")
	check(StringName(hero.get(&"kit").get(&"form")) == &"spell", "patch switches back to spell form")
	# Secondary: judgment 0.6 s delay, 4 m radius 500 % (60), heals allies 15 %.
	var ally: Node3D = await spawn_hero(&"root", Vector3(-6, 0, -12))
	ally.set(&"health", 100.0)
	place([Vector3(-3, 0, -12), Vector3(-3, 0, -18)])
	aim_at(hero, Vector3(-4, 0, -12))
	await press(hero, "secondary_pressed")
	await seconds(0.4)
	check(dmg(dummies[0], &"patch_judgment").is_empty(), "patch judgment waits before striking")
	await seconds(0.4)
	var jd: Array = dmg(dummies[0], &"patch_judgment")
	r["judgment"] = jd
	check(all_near(jd, 60.0) and jd.size() == 1, "patch judgment 500 % = 60")
	check(dmg(dummies[1], &"patch_judgment").is_empty(), "patch judgment misses outside 4 m")
	r["ally_after_judgment"] = float(ally.get(&"health"))
	check(near(float(ally.get(&"health")), 100.0 + 180.0 * 0.15, 0.6), "patch judgment heals ally 15 %")
	check(near(cd_total(hero, &"secondary"), 6.0, 0.01), "patch judgment cooldown 6 s")
	# Passive prayer: allies within 8 m regain 1 %/s.
	ally.global_position = hero.global_position + Vector3(3, 0, 0)
	ally.set(&"health", 100.0)
	await seconds(2.05)
	var prayed: float = float(ally.get(&"health")) - 100.0
	r["prayer_2s"] = prayed
	check(prayed >= 1.8 * 0.99 and prayed <= 1.8 * 3.0 + 0.1, "patch prayer heals ~1 %%/s within 8 m (%.2f in 2 s)" % prayed)
	# Mobility: 7 m leap with a healing trail; cooldown 7 s.
	ally.global_position = Vector3(30, 0, 30)
	hero.global_position = Vector3(20, 0, 20)
	aim_at(hero, Vector3(20, 1, 10))
	var start: Vector3 = hero.global_position
	await press(hero, "mobility_pressed")
	await seconds(0.45)
	var leap: float = (hero.global_position - start).length()
	r["leap"] = leap
	check(leap > 6.3 and leap < 7.7, "patch leap ~7 m (%.2f)" % leap)
	var trail: Node = null
	for n in hero.get_parent().get_children():
		if n.name.begins_with("HealTrail"):
			trail = n
	check(trail != null, "patch leap leaves a healing trail")
	check(near(cd_total(hero, &"mobility"), 7.0, 0.01), "patch leap cooldown 7 s")
	# Burst: divine descent heals 50 %, revives downed allies within 20 m, +30 % damage 6 s.
	ally.global_position = hero.global_position + Vector3(5, 0, 0)
	ally.call(&"take_damage", 9999.0, ally.global_position, &"test")
	check(bool(ally.call(&"is_downed")), "ally downed for descent test")
	fill_burst(hero)
	hero.set(&"health", 40.0)
	await press(hero, "burst_pressed")
	check(not bool(ally.call(&"is_downed")) and near(float(ally.get(&"health")), 90.0, 0.6), "patch descent revives a downed ally at 50 %")
	check(near(float(hero.get(&"health")), 40.0 + 70.0, 0.6), "patch descent heals 50 %")
	check(bool(hero.call(&"has_buff", &"damage_up")) and near(float(hero.call(&"current_damage")), 15.6, 0.01), "patch descent +30 % damage")
	data["patch"] = r
	await remove_hero(ally)
	await remove_hero(hero)


# --- Common rules -------------------------------------------------------------------------------

func _test_common() -> void:
	var r: Dictionary = {}
	var a: Node3D = await spawn_hero(&"root", Vector3(0, 0, 0))
	var b: Node3D = await spawn_hero(&"sudo", Vector3(1.5, 0, 0))
	place([])
	# Movement relative to camera_basis at hero speed; facing follows the move when not aiming.
	a.call(&"set_camera_basis", Basis(Vector3.UP, PI * 0.5))
	a.get(&"intent").set(&"move", Vector2(0, 1))
	await seconds(1.0)
	var v: Vector3 = a.get(&"velocity")
	r["velocity"] = v
	check(near(Vector2(v.x, v.z).length(), 6.5, 0.05) and v.x < -6.0, "move forward follows camera_basis at 6.5 m/s")
	var fwd: Vector3 = -a.global_transform.basis.z
	check(fwd.x < -0.95, "not aiming: body faces the movement direction")
	# Strafe while aiming: body faces the crosshair, moves sideways.
	a.call(&"set_camera_basis", Basis.IDENTITY)
	a.global_position = Vector3.ZERO
	a.get(&"intent").set(&"move", Vector2(1, 0))
	a.get(&"intent").set(&"aim_point", Vector3(0, 1, -20))
	a.get(&"intent").set(&"primary", true)
	await seconds(0.6)
	a.get(&"intent").set(&"primary", false)
	fwd = -a.global_transform.basis.z
	var to_aim: Vector3 = (Vector3(0, 0, -20) - a.global_position)
	to_aim.y = 0.0
	r["strafe_facing_dot"] = fwd.dot(to_aim.normalized())
	check(fwd.dot(to_aim.normalized()) > 0.97 and float((a.get(&"velocity") as Vector3).x) > 5.0, "strafe while attacking: faces the crosshair, moves right")
	a.get(&"intent").set(&"move", Vector2.ZERO)
	a.get(&"intent").set(&"aim_point", Vector3.ZERO)
	await seconds(0.8)
	# Jump and coyote time.
	a.get(&"intent").set(&"jump_pressed", true)
	await seconds(0.25)
	check(a.global_position.y > 0.8, "jump lifts the hero (%.2f m)" % a.global_position.y)
	await seconds(1.0)
	check(bool(a.call(&"is_on_floor")), "hero lands")
	# Armor: 20 armor -> 100/120 of the damage; hero_damaged emitted.
	a.call(&"heal", 999.0, &"test")
	var hd0: int = _count("hero_damaged")
	a.call(&"take_damage", 60.0, Vector3(0, 1, -5), &"test")
	check(near(float(a.get(&"health")), 180.0 - 50.0, 0.01) and _count("hero_damaged") == hd0 + 1, "armor 20 reduces 60 to 50, hero_damaged emitted")
	# Burst from damage: 1 % health lost = +0.8.
	r["burst_after_50"] = float(a.get(&"burst"))
	check(near(float(a.get(&"burst")), 50.0 / 180.0 * 100.0 * 0.8, 0.05), "burst +0.8 per 1 % health lost")
	# Downed -> crawl -> revive by holding interact 3 s within 2.5 m -> 40 % health.
	a.call(&"take_damage", 9999.0, Vector3(0, 1, -5), &"test")
	check(bool(a.call(&"is_downed")) and not bool(a.call(&"is_targetable")) and _count("hero_downed") >= 1, "zero health -> downed, not targetable")
	a.get(&"intent").set(&"move", Vector2(0, 1))
	var p0: Vector3 = a.global_position
	await seconds(1.0)
	a.get(&"intent").set(&"move", Vector2.ZERO)
	var crawl: float = (a.global_position - p0).length()
	r["crawl_1s"] = crawl
	check(near(crawl, 1.5, 0.15), "downed crawl 1.5 m/s (%.2f)" % crawl)
	b.global_position = a.global_position + Vector3(2.0, 0, 0)
	b.get(&"intent").set(&"interact", true)
	await seconds(2.5)
	check(bool(a.call(&"is_downed")), "still downed after 2.5 s of reviving")
	await seconds(0.6)
	b.get(&"intent").set(&"interact", false)
	check(not bool(a.call(&"is_downed")) and near(float(a.get(&"health")), 72.0, 0.6), "revived after 3 s at 40 % health (72)")
	var rev: Array = events.get("hero_revived", [])
	check(not rev.is_empty() and (rev.back() as Array)[1] == b, "hero_revived names the reviver")
	# Out of range: reviver at 3 m does nothing.
	a.call(&"take_damage", 9999.0, Vector3(0, 1, -5), &"test")
	b.global_position = a.global_position + Vector3(3.0, 0, 0)
	b.get(&"intent").set(&"interact", true)
	await seconds(3.2)
	b.get(&"intent").set(&"interact", false)
	check(bool(a.call(&"is_downed")), "no revive from 3 m away")
	# Bleed out after 15 s -> dead; revive_full brings back at the ratio.
	await seconds(12.2)
	check(not bool(a.call(&"is_alive")) and _count("hero_died") >= 1, "downed 15 s -> dead")
	a.call(&"revive_full", 0.5)
	check(bool(a.call(&"is_alive")) and near(float(a.get(&"health")), 90.0, 0.01), "revive_full(0.5) -> alive at 50 %")
	# skill_used / skill_ready events.
	var used0: int = _count("skill_used")
	var ready0: int = _count("skill_ready")
	a.call(&"refresh_skills")
	a.get(&"intent").set(&"secondary_pressed", true)
	await seconds(3.1)
	check(_count("skill_used") > used0, "skill_used emitted")
	var readies: Array = []
	for e in (events.get("skill_ready", []) as Array).slice(ready0):
		readies.append((e as Array)[1])
	check(readies.has(&"secondary"), "skill_ready emitted when the cooldown completes")
	# Upgrade hook: without UpgradeCatalog the modifiers are 0 / cooldown scale 1.
	check(near(float(a.call(&"stat", &"cooldown_scale")), 1.0, 0.0001) and near(float(a.call(&"stat", &"attack_speed")), 0.0, 0.0001), "stat() fallback without upgrades")
	# RunState basics used by heroes.
	var rs: Node = scene.get_node("RunState")
	rs.set(&"coins", 30)
	check(bool(rs.call(&"spend", 25)) and not bool(rs.call(&"spend", 25)) and int(rs.get(&"coins")) == 5, "RunState.spend")
	rs.call(&"add_upgrade", &"overclock_chip")
	check(int(rs.call(&"upgrade_stacks", &"overclock_chip")) == 1, "RunState.add_upgrade / upgrade_stacks")
	rs.set(&"level", 3)
	check(near(float(a.call(&"current_damage")), 12.0 * 1.2, 0.001) and near(float(a.call(&"max_health")), 180.0 * 1.24, 0.001), "level 3: damage +20 %, health +24 %")
	rs.set(&"level", 1)
	# Enemy-side hooks used by SQ-ENEMY: root stops movement, knockback pushes then decays.
	a.call(&"heal", 999.0, &"test")
	a.call(&"apply_root", 0.5)
	a.get(&"intent").set(&"move", Vector2(0, 1))
	var rp: Vector3 = a.global_position
	await seconds(0.4)
	check((a.global_position - rp).length() < 0.3, "apply_root stops movement")
	await seconds(0.6)
	check((a.global_position - rp).length() > 1.0, "movement resumes after the root")
	a.get(&"intent").set(&"move", Vector2.ZERO)
	await seconds(0.5)
	var kp: Vector3 = a.global_position
	a.call(&"apply_knockback", Vector3(10, 3, 0))
	await seconds(1.0)
	var pushed: float = a.global_position.x - kp.x
	r["knockback_1s"] = pushed
	var hv: Vector3 = a.get(&"velocity")
	check(pushed > 1.0 and pushed < 4.0 and Vector2(hv.x, hv.z).length() < 0.5, "apply_knockback pushes then stops (%.2f m)" % pushed)
	data["common"] = r
	await remove_hero(a)
	await remove_hero(b)


func _shot() -> void:
	if DisplayServer.get_name() == "headless":
		data["screenshot"] = "skipped (headless)"
		return
	var x: float = -4.5
	var shown: Array[Node3D] = []
	for id in [&"root", &"sudo", &"daemon", &"patch"]:
		var h: Node3D = await spawn_hero(id, Vector3(x, 0, 0))
		h.rotation.y = 0.5
		shown.append(h)
		x += 3.0
	place([Vector3(-3, 0, -5), Vector3(0, 0, -7), Vector3(3, 0, -5)])
	var cam: Camera3D = scene.get_node("Camera3D")
	cam.global_position = Vector3(0, 3.2, 7.5)
	cam.look_at(Vector3(0, 1.0, -1.5), Vector3.UP)
	# PATCH in hammer form, DAEMON with a turret, ROOT firewall up.
	shown[3].get(&"kit").call(&"set_form", &"hammer")
	aim_at(shown[2], Vector3(0, 1, -7))
	shown[2].call(&"refresh_skills")
	shown[2].get(&"intent").set(&"mobility_pressed", true)
	aim_at(shown[0], Vector3(-3, 1, -5))
	shown[0].call(&"refresh_skills")
	shown[0].get(&"intent").set(&"utility_pressed", true)
	await frames(20)
	await process_frame
	await RenderingServer.frame_post_draw
	var path: String = out_dir.path_join("sq_core_heroes.png")
	root.get_viewport().get_texture().get_image().save_png(path)
	data["screenshot"] = path


# --- Input layers -------------------------------------------------------------------------------

func _test_input() -> void:
	var r: Dictionary = {}
	var hero: Node3D = await spawn_hero(&"root", Vector3(10, 0, 10))
	place([])
	# Desktop: InputMap actions -> HeroIntent -> movement and skills.
	var desk: Node = (load("res://game/squad/input/squad_desktop_input.gd") as GDScript).new()
	hero.add_child(desk)
	hero.call(&"set_input_owner", &"desktop")
	hero.call(&"set_camera_basis", Basis.IDENTITY)
	Input.action_press("move_forward")
	await seconds(0.5)
	Input.action_release("move_forward")
	var v: Vector3 = hero.get(&"velocity")
	r["desktop_velocity"] = v
	check(v.z < -6.0, "desktop: W moves forward along camera_basis")
	var used0: int = _count("skill_used")
	var ev := InputEventAction.new()
	ev.action = &"sq_utility"
	ev.pressed = true
	Input.parse_input_event(ev)
	await frames(3)
	var ev_up := InputEventAction.new()
	ev_up.action = &"sq_utility"
	ev_up.pressed = false
	Input.parse_input_event(ev_up)
	var used: Array = (events.get("skill_used", []) as Array).slice(used0)
	check(used.any(func(e: Array) -> bool: return e[1] == &"utility"), "desktop: E (sq_utility) fires the utility skill")
	# Another writer is ignored while desktop owns the hero; handover clears held input.
	hero.call(&"set_input_owner", &"touch")
	Input.action_press("move_forward")
	await frames(3)
	Input.action_release("move_forward")
	check((hero.get(&"intent").get(&"move") as Vector2) == Vector2.ZERO, "desktop input ignored after handing the hero to touch")
	desk.queue_free()
	# Touch logic: set_move / press / release / add_look.
	var touch: Node = (load("res://game/squad/input/squad_touch_input.gd") as GDScript).new()
	hero.add_child(touch)
	await frames(1)
	touch.call(&"set_move", Vector2(1, 0))
	await seconds(0.5)
	v = hero.get(&"velocity")
	r["touch_velocity"] = v
	var half_speed := float(hero.call(&"move_speed")) * 0.5
	check(is_equal_approx(v.x, half_speed), "touch: full push moves right at half speed")
	touch.call(&"set_move", Vector2(0.15, 0))
	await frames(3)
	check(is_equal_approx((hero.get(&"velocity") as Vector3).x, half_speed), "touch: light push keeps speed")
	touch.call(&"set_move", Vector2.ZERO)
	var yaw0: float = float(hero.get(&"view_yaw"))
	touch.call(&"add_look", Vector2(100, 0))
	await frames(1)
	check(float(hero.get(&"view_yaw")) < yaw0 - 0.3, "touch: look drag turns the view")
	hero.call(&"refresh_skills")
	used0 = _count("skill_used")
	touch.call(&"press", &"secondary")
	await frames(2)
	touch.call(&"release", &"secondary")
	used = (events.get("skill_used", []) as Array).slice(used0)
	check(used.any(func(e: Array) -> bool: return e[1] == &"secondary"), "touch: skill button fires the secondary")
	check(bool(hero.get(&"aim_assist")), "touch owner enables melee aim assist")
	touch.call(&"press", &"primary")
	await frames(2)
	check(bool(hero.get(&"intent").get(&"primary")), "touch: holding attack holds primary")
	touch.call(&"reset")
	await frames(1)
	check(not bool(hero.get(&"intent").get(&"primary")), "touch reset releases everything")
	# Aim assist pulls a 4-degree-off crosshair toward a dummy, ignores one 20 degrees off.
	var assist: GDScript = load("res://game/squad/input/squad_aim_assist.gd") as GDScript
	place([Vector3(10, 0, -10)])
	var origin := Vector3(10, 1, 10)
	var target := Vector3(10, 1, -10)
	var off4: Vector3 = origin + (target - origin).rotated(Vector3.UP, deg_to_rad(4.0))
	var pulled: Vector3 = assist.call(&"assist", hero.get_tree(), hero.get_world_3d().direct_space_state, origin, off4)
	var a_before: float = rad_to_deg((off4 - origin).angle_to(target - origin))
	var a_after: float = rad_to_deg((pulled - origin).angle_to(target - origin))
	r["assist_deg"] = [a_before, a_after]
	check(a_after < a_before * 0.6, "aim assist pulls toward an enemy inside 6 deg")
	var off20: Vector3 = origin + (target - origin).rotated(Vector3.UP, deg_to_rad(20.0))
	var kept: Vector3 = assist.call(&"assist", hero.get_tree(), hero.get_world_3d().direct_space_state, origin, off20)
	check(kept.is_equal_approx(off20), "aim assist ignores enemies outside the cone")
	touch.queue_free()
	data["input"] = r
	await remove_hero(hero)


func _finish() -> void:
	data["passes"] = passes
	data["failures"] = failures
	var ok: bool = failures.is_empty()
	var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"ok": ok, "data": data}))
	file.close()
	print("SQ_CORE_RESULT checks=%d failures=%d" % [passes + failures.size(), failures.size()])
	quit(0 if ok else 1)
