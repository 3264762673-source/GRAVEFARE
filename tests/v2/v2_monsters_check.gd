extends SceneTree
## D40-MONSTERS check (docs/execution/D40-MONSTERS.md; design_v2.md 18.4, 16.2; D40-AC-11).
## Drives the real XenoSpitter / XenoBloater / XenoWinged with the marine's block / dodge / melee
## intents in M1 (V2Hall), with the M1 swarm director stopped.
## Run rendered: engine-cli check run --project <game> --script <game>/tests/v2/v2_monsters_check.gd
## Prints V2_MONSTERS_RESULT checks=N failures=M and saves screenshots to the check output dir.

const Util = preload("res://tests/doom/check_util.gd")
const SPITTER := "res://game/v2/enemies/XenoSpitter.tscn"
const BLOATER := "res://game/v2/enemies/XenoBloater.tscn"
const WINGED := "res://game/v2/enemies/XenoWinged.tscn"
const ACID := "res://game/v2/enemies/XenoAcid.tscn"
const DRILL_XENO := "res://game/v2/training/TrainingXeno.tscn"

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var enemies: Node
var cues: Array = []
var events: Array = []
var explosions: Array = []
var home := Vector3(30, 0.05, 40.5)
var shots: bool = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	shots = DisplayServer.get_name() != "headless"
	await u.enter_main(false)
	game = u.game_root()
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	var level: Node = game.get("level")
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null:
		intro.call(&"skip")
	await u.frames(4)
	player = game.get("player")
	intent = player.get("intent")
	enemies = level.get_node("Enemies")
	for node in enemies.get_children():
		node.queue_free()
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(
			&"enemy_cue",
			func(
					e: Node3D,
					cue: StringName
			) -> void: cues.append([e, cue, Engine.get_physics_frames()])
	)
	bus.connect(
			&"explosion",
			func(
					p: Vector3,
					r: float
			) -> void: explosions.append([p, r, Engine.get_physics_frames()])
	)
	player.connect(
			&"defence_event",
			func(
					r: StringName,
					a: Node3D
			) -> void: events.append([r, a, Engine.get_physics_frames()])
	)
	player.set(&"defence_enabled", true)
	player.call(&"set_input_owner", &"script")
	await u.frames(4)

	await _data_check()
	await _spitter_range_check()
	await _acid_hit_block_check()
	await _acid_dodge_check()
	await _spitter_retreat_check()
	await _spitter_chainsword_check()
	await _bloater_rush_check()
	await _bloater_dodge_check()
	await _bloater_shot_early_check()
	await _bloater_chainsword_check()
	if ResourceLoader.exists(WINGED):
		await _winged_checks()
	await _intro_check()
	await _leftover_check()
	await _perf_check()
	await _settle()
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0 at the end")
	u.finish("V2_MONSTERS_RESULT")
	quit()


# ---------- helpers ----------


func _place_player(at: Vector3 = Vector3.INF) -> void:
	player.global_position = home if at == Vector3.INF else at
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.set(&"velocity", Vector3.ZERO)
	player.call(&"set_armor_capacity", 100.0)
	player.set(&"armor", 50.0)
	player.set(&"health", 100.0)
	player.set(&"invulnerable", false)
	intent.call(&"clear")


func _spawn(path: String, node_name: String, offset: Vector3) -> Node3D:
	var e: Node3D = (load(path) as PackedScene).instantiate()
	e.name = node_name
	if path == DRILL_XENO:
		e.set(&"stationary", true)
	enemies.add_child(e)
	e.global_position = home + offset
	var to := home - e.global_position
	e.rotation.y = atan2(-to.x, -to.z) if Vector2(to.x, to.z).length() > 0.01 else 0.0
	return e


func _settle(extra: int = 6) -> void:
	var guard: int = 0
	while (Engine.time_scale < 0.999 or bool(player.get("locked"))) and guard < 400:
		await u.frames(1)
		guard += 1
	await u.frames(extra)


func _clear_enemies() -> void:
	for node in enemies.get_children():
		node.queue_free()
	intent.call(&"clear")
	await u.frames(6)


func _wait(cond: Callable, limit: int) -> int:
	var n: int = 0
	while not bool(cond.call()) and n < limit:
		await u.frames(1)
		n += 1
	return n


func _pool() -> float:
	return float(player.get("armor")) + float(player.get("health"))


func _cue_count(e: Node3D, cue: StringName) -> int:
	return cues.filter(func(c: Array) -> bool: return c[0] == e and c[1] == cue).size()


func _glow_color(e: Node3D) -> Color:
	var glow: Node = e.get_node_or_null("TelegraphGlow")
	if glow == null:
		return Color.BLACK
	return (glow.call(&"glow_state") as Dictionary).get("color", Color.BLACK)


func _is_blue(c: Color) -> bool:
	return c.b > 0.8 and c.r < 0.5


func _is_red(c: Color) -> bool:
	return c.r > 0.8 and c.b < 0.3


func _clip(e: Node3D) -> String:
	var anim: AnimationPlayer = e.get_node_or_null("Model/AnimationPlayer")
	return String(anim.current_animation) if anim != null else ""


func _hit(e: Node3D, damage: float, melee: bool = false) -> Object:
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.attacker = player
	info.target = e
	info.position = e.call(&"aim_point")
	info.direction = Vector3(0, 0, -1)
	info.damage = damage
	info.weapon_id = &"chainsword" if melee else &"bolter"
	info.is_melee = melee
	info.distance = 2.0
	load("res://game/core/combat_rules.gd").call(&"resolve", info, false, false)
	return info


func _look_at(e: Node3D, pitch: float = -0.12) -> void:
	var to := e.global_position - player.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _flat_dist(a: Node3D, b: Node3D) -> float:
	var d := a.global_position - b.global_position
	d.y = 0.0
	return d.length()


func _acid_count() -> int:
	return int((load("res://game/v2/enemies/xeno_acid.gd") as Script).call(&"live_count"))


func _events_since(frame: int) -> Array:
	return events.filter(func(ev: Array) -> bool: return ev[2] >= frame)


func _first_result(frame: int) -> StringName:
	var ev := _events_since(frame)
	return ev[0][0] if ev.size() > 0 else &"none"


# ---------- data ----------


func _data_check() -> void:
	var s := _spawn(SPITTER, "DataSpitter", Vector3(0, 0, -30))
	var b := _spawn(BLOATER, "DataBloater", Vector3(4, 0, -30))
	await u.frames(3)
	var sd: Resource = s.get("data")
	var bd: Resource = b.get("data")
	u.check(
			is_equal_approx(float(s.get("health")), 80.0)
			and is_equal_approx(float(sd.get("move_speed")), 3.5),
			"spitter: 80 hp, 3.5 m/s"
	)
	u.check(
			is_equal_approx(float(sd.get("attack_damage")), 12.0)
			and String(sd.get("killer_rule")) != "",
			"spitter: 12 acid damage, killer rule"
	)
	u.check(
			is_equal_approx(float(b.get("health")), 40.0)
			and is_equal_approx(float(bd.get("move_speed")), 6.0),
			"bloater: 40 hp, 6 m/s"
	)
	u.check(
			is_equal_approx(float(b.get("blast_radius")), 3.5)
			and is_equal_approx(float(b.get("blast_damage")), 40.0)
			and is_equal_approx(float(b.get("swell_time")), 0.8),
			"bloater: blast 3.5 m / 40 dmg, swell 0.8 s"
	)
	u.check(
			s.is_in_group(&"enemy") and b.is_in_group(&"xeno"),
			"new monsters join the enemy / xeno groups"
	)
	u.check(
			not bool(s.get("charger")) and not bool(b.get("charger")),
			"new monsters never roll the charged pounce"
	)
	u.check(String(bd.get("killer_advice")) != "", "bloater death-screen advice")
	await _clear_enemies()


# ---------- spitter ----------


func _spitter_range_check() -> void:
	_place_player()
	await u.frames(2)
	var far := _spawn(SPITTER, "FarSpitter", Vector3(0, 0, -20))
	far.call(&"_notice", player)
	await u.frames(30)
	u.check(
			far.get("move_mode") == &"approach",
			"spitter beyond 14 m walks in (%s)" % far.get("move_mode")
	)
	u.check(_clip(far) == "walk", "walk clip while approaching (%s)" % _clip(far))
	await _wait(func() -> bool: return far.get("state") == &"windup", 360)
	var d := _flat_dist(far, player)
	u.check(
			far.get("state") == &"windup" and d >= 7.5 and d <= 14.5,
			"spitter winds up inside its 8-14 m band (%.2f m)" % d
	)
	var light: Node3D = far.get_node("SpitGlow")
	await u.frames(10)
	u.check(light.visible, "green throat glow while the spit winds up")
	u.check(_clip(far) == "spit", "spit clip plays during the windup (%s)" % _clip(far))
	if shots:
		_look_at(far, -0.03)
		await u.frames(1)
		u.data["shot_spitter_windup"] = await u.screenshot("spitter_spit")
	await _wait(func() -> bool: return int(far.get("shots_fired")) > 0, 60)
	u.check(int(far.get("shots_fired")) > 0 and _acid_count() > 0, "spitter releases an acid glob")
	if shots:
		await u.frames(10)
		u.data["shot_acid"] = await u.screenshot("spitter_acid")
	await u.frames(30)
	u.check(
			_flat_dist(far, player) >= 7.5,
			"spitter holds its distance after spitting (%.2f m)" % _flat_dist(far, player)
	)
	await _clear_enemies()
	await _settle()


func _acid_hit_block_check() -> void:
	_place_player()
	var s := _spawn(SPITTER, "AcidSpitter", Vector3(0, 0, -11))
	s.call(&"_notice", player)
	_look_at(s, 0.0)
	var before := _pool()
	var start := Engine.get_physics_frames()
	await _wait(func() -> bool: return _events_since(start).size() > 0, 240)
	u.check(
			_first_result(start) == &"hit",
			"acid glob reaches the marine through resolve_enemy_attack (%s)" % _first_result(start)
	)
	var lost := before - _pool()
	u.check(absf(lost - 12.0) < 0.6, "acid hit costs 12 (%.1f)" % lost)
	intent.set(&"block", true)
	await u.frames(20)
	before = _pool()
	start = Engine.get_physics_frames()
	await _wait(func() -> bool: return _events_since(start).size() > 0, 240)
	u.check(
			_first_result(start) == &"blocked",
			"held block blocks the acid (%s)" % _first_result(start)
	)
	lost = before - _pool()
	u.check(absf(lost - 2.4) < 0.6, "blocked acid costs 20 %% (%.1f)" % lost)
	u.check(s.is_alive(), "blocking a glob does not hurt the distant spitter")
	intent.set(&"block", false)
	await _clear_enemies()
	await _settle()


func _acid_dodge_check() -> void:
	_place_player()
	await u.frames(2)
	var acid: Node3D = (load(ACID) as PackedScene).instantiate()
	enemies.add_child(acid)
	var before := _pool()
	var start := Engine.get_physics_frames()
	# The no-input dodge goes backwards (+Z) faster than a glob, so the glob comes from behind
	# and meets the marine inside the invulnerability frames.
	intent.set(&"dodge", true)
	await u.frames(2)
	intent.set(&"dodge", false)
	var chest: Vector3 = player.global_position + Vector3(0, 0.95, 0)
	var from := chest + Vector3(0, 0, 3.0)
	acid.call(&"launch", from, chest - from, null)
	await _wait(func() -> bool: return _acid_count() == 0, 200)
	var r := _first_result(start)
	u.check(r == &"dodged" or r == &"perfect_dodge", "dodging into an acid glob evades it (%s)" % r)
	u.check(_pool() >= before - 0.01, "dodged acid does no damage")
	await _settle()


func _spitter_retreat_check() -> void:
	_place_player()
	var s := _spawn(SPITTER, "RetreatSpitter", Vector3(0, 0, -3.0))
	s.call(&"_notice", player)
	await u.frames(10)
	var d0 := _flat_dist(s, player)
	u.check(
			s.get("move_mode") == &"retreat",
			"spitter closer than 8 m backs off (%s)" % s.get("move_mode")
	)
	u.check(_clip(s) == "retreat", "retreat clip plays (%s)" % _clip(s))
	if shots:
		_look_at(s, -0.05)
		await u.frames(1)
		u.data["shot_spitter_idle"] = await u.screenshot("spitter_retreat")
	await u.frames(25)
	var d1 := _flat_dist(s, player)
	u.check(d1 > d0 + 1.0, "spitter gains distance while retreating (%.2f -> %.2f m)" % [d0, d1])
	u.check(int(s.get("shots_fired")) == 0, "no spit while backing off inside 5 m")
	await _clear_enemies()


func _spitter_chainsword_check() -> void:
	_place_player()
	var s := _spawn(SPITTER, "SawSpitter", Vector3(0, 0, -1.9))
	await u.frames(3)
	_look_at(s, -0.1)
	var hp := float(s.get("health"))
	intent.set(&"melee", true)
	await u.frames(2)
	intent.set(&"melee", false)
	await _wait(func() -> bool: return float(s.get("health")) < hp or not s.is_alive(), 60)
	u.check(float(s.get("health")) < hp or not s.is_alive(), "chainsword swing damages the spitter")
	if s.is_alive():
		_hit(s, 500.0, true)
	await u.frames(4)
	u.check(not s.is_alive(), "chainsword kills the spitter")
	await u.frames(10)
	await _clear_enemies()
	await _settle()


# ---------- bloater ----------


func _bloater_rush_check() -> void:
	_place_player()
	await u.frames(2)
	var b := _spawn(BLOATER, "RushBloater", Vector3(0, 0, -9.0))
	var mate := _spawn(DRILL_XENO, "BlastMate", Vector3(1.6, 0, -1.2))
	var far_mate := _spawn(DRILL_XENO, "FarMate", Vector3(-6.0, 0, -1.0))
	b.call(&"_notice", player)
	_look_at(b, -0.08)
	var start := Engine.get_physics_frames()
	var start_pos := b.global_position
	await u.frames(30)
	var speed := (b.global_position - start_pos).length() / 0.5
	u.check(speed > 4.0, "bloater rushes in (%.1f m/s)" % speed)
	u.check(_clip(b) == "run", "run clip while rushing (%s)" % _clip(b))
	if shots:
		_look_at(b, -0.1)
		await u.frames(1)
		u.data["shot_bloater_run"] = await u.screenshot("bloater_run")
	await _wait(func() -> bool: return bool(b.get("swelling")), 240)
	u.check(bool(b.get("swelling")), "bloater starts swelling near the marine")
	u.check(
			_flat_dist(b, player) <= 2.2,
			"swell starts within 2 m (%.2f m)" % _flat_dist(b, player)
	)
	var swell_start := Engine.get_physics_frames()
	await u.frames(2)
	u.check(
			b.call(&"telegraph_kind") == &"unblockable" and _is_red(_glow_color(b)),
			"swell shows the red unblockable telegraph"
	)
	u.check(
			_cue_count(b, &"telegraph_unblockable") == 1 and _cue_count(b, &"bloater_swell") == 1,
			"telegraph_unblockable and bloater_swell cues"
	)
	u.check(_clip(b) == "swell", "swell clip plays (%s)" % _clip(b))
	intent.set(&"block", true)
	await u.frames(22)
	var light: OmniLight3D = b.get_node("Model/SwellLight")
	u.check(
			light.visible
			and (b.get_node("Model") as Node3D).scale.length() > Vector3.ONE.length() * 1.05,
			"core glow grows and the body swells"
	)
	if shots:
		_look_at(b, -0.2)
		await u.frames(1)
		u.data["shot_bloater_swell"] = await u.screenshot("bloater_swell")
	var before := _pool()
	var mate_hp := float(mate.get("health"))
	var far_hp := float(far_mate.get("health"))
	await _wait(func() -> bool: return not b.is_alive(), 120)
	var swell_frames := Engine.get_physics_frames() - swell_start
	await u.frames(2)
	u.check(
			swell_frames >= 44 and swell_frames <= 58,
			"burst about 0.8 s after the swell started (%d frames)" % swell_frames
	)
	u.check(
			_first_result(swell_start) == &"hit",
			"held block does not stop the burst (%s)" % _first_result(swell_start)
	)
	var lost := before - _pool()
	u.check(absf(lost - 40.0) < 1.0, "burst costs the marine 40 (%.1f)" % lost)
	u.check(
			explosions.size() > 0 and absf(float(explosions[-1][1]) - 3.5) < 0.01,
			"CombatEvents.explosion with radius 3.5"
	)
	u.check(
			float(mate.get("health")) < mate_hp or not bool(mate.call(&"is_alive")),
			"burst damages a xeno within 3.5 m"
	)
	u.check(is_equal_approx(float(far_mate.get("health")), far_hp), "xeno 6 m away is untouched")
	u.check(not b.is_alive(), "bloater dies in its own burst")
	intent.set(&"block", false)
	await _clear_enemies()
	await _settle()


func _bloater_dodge_check() -> void:
	_place_player()
	var b := _spawn(BLOATER, "DodgeBloater", Vector3(0, 0, -1.8))
	b.call(&"_notice", player)
	await u.frames(2)
	b.call(&"start_swell")
	var start := Engine.get_physics_frames()
	var before := _pool()
	# Dodge late in the swell (0.8 s = 48 frames): the burst lands inside the invulnerability.
	await u.frames(42)
	intent.set(&"dodge", true)
	await u.frames(2)
	intent.set(&"dodge", false)
	await _wait(func() -> bool: return not b.is_alive(), 60)
	await u.frames(2)
	var r := _first_result(start)
	u.check(r == &"dodged" or r == &"perfect_dodge", "dodge avoids the burst (%s)" % r)
	u.check(_pool() >= before - 0.01, "dodged burst does no damage")
	await _clear_enemies()
	await _settle()


func _bloater_shot_early_check() -> void:
	_place_player()
	var b := _spawn(BLOATER, "ShotBloater", Vector3(0, 0, -7.0))
	var mate := _spawn(DRILL_XENO, "ShotMate", Vector3(1.5, 0, -7.5))
	await u.frames(3)
	var at := b.global_position
	var before := _pool()
	var n0 := explosions.size()
	var mate_hp := float(mate.get("health"))
	_hit(b, 60.0)
	u.check(not b.is_alive(), "shot bloater dies")
	await u.frames(4)
	u.check(explosions.size() == n0, "burst waits ~0.15 s after the kill")
	await u.frames(12)
	u.check(explosions.size() == n0 + 1, "shot bloater bursts after the delay")
	if explosions.size() > n0:
		var p: Vector3 = explosions[-1][0]
		u.check(Vector2(p.x - at.x, p.z - at.z).length() < 0.3, "burst happens where it died")
	u.check(
			float(mate.get("health")) < mate_hp or not bool(mate.call(&"is_alive")),
			"early burst damages a nearby xeno"
	)
	u.check(is_equal_approx(_pool(), before), "marine 7 m away is untouched")
	await _clear_enemies()
	await _settle()


func _bloater_chainsword_check() -> void:
	_place_player()
	var b := _spawn(BLOATER, "SawBloater", Vector3(0, 0, -1.9))
	await u.frames(3)
	_look_at(b, -0.15)
	var start := Engine.get_physics_frames()
	var n0 := explosions.size()
	intent.set(&"melee", true)
	await u.frames(2)
	intent.set(&"melee", false)
	await _wait(func() -> bool: return not b.is_alive(), 60)
	u.check(not b.is_alive(), "chainsword kills the bloater (40 hp)")
	await u.frames(20)
	u.check(explosions.size() == n0 + 1, "point-blank chainsword kill still bursts")
	u.check(_first_result(start) == &"hit", "...and the marine eats it (%s)" % _first_result(start))
	await _clear_enemies()
	await _settle()


# ---------- winged ----------


func _winged_checks() -> void:
	await _winged_hover_check()
	await _winged_parry_check()
	await _winged_grab_block_check()
	await _winged_chainsword_check()


func _ground_y(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.3, 0), at + Vector3(0, -30, 0), 1)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	return (hit.position as Vector3).y if not hit.is_empty() else 0.0


## Free height above the floor at `at` (to the first ceiling, or 99).
func _clearance(at: Vector3) -> float:
	var floor_y := _ground_y(at)
	var from := Vector3(at.x, floor_y + 0.5, at.z)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0, 20, 0), 1)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	return (hit.position as Vector3).y - floor_y if not hit.is_empty() else 99.0


func _winged_hover_check() -> void:
	_place_player()
	var w := _spawn(WINGED, "HoverWinged", Vector3(0, 2.5, -8.0))
	w.call(&"setup_swarm", player, false, Vector3.INF)
	w.call(&"delay_dive", 30.0)
	await u.frames(120)
	var h: float = w.global_position.y - _ground_y(w.global_position)
	var room := _clearance(player.global_position)
	u.data["m1_clearance"] = room
	var low := minf(3.6, room - 1.9)
	u.check(
			h >= low and h <= 6.4 and h <= room - 1.0,
			"winged circles 4-6 m up, under the %.1f m ceiling (%.2f m)" % [room, h]
	)
	u.check(
			w.get("flight") == &"circle" and w.get("state") == &"chase",
			"winged is circling (%s/%s)" % [w.get("flight"), w.get("state")]
	)
	var p0 := w.global_position
	var a0 := float(w.get_node("Model").call(&"wing_angle"))
	await u.frames(20)
	var a1 := float(w.get_node("Model").call(&"wing_angle"))
	var sp := (
			Vector2(w.global_position.x - p0.x, w.global_position.z - p0.z).length()
			/ (20.0 / 60.0)
	)
	u.check(sp > 3.5 and sp < 9.0, "winged flies around at about 7 m/s (%.1f m/s)" % sp)
	u.check(absf(a1 - a0) > 0.05, "procedural wings flap (%.2f -> %.2f rad)" % [a0, a1])
	u.check(
			_flat_dist(w, player) > 4.0,
			"winged keeps its orbit distance (%.2f m)" % _flat_dist(w, player)
	)
	if shots:
		var to: Vector3 = w.global_position - (player.call(&"eye_position") as Vector3)
		player.rotation.y = atan2(-to.x, -to.z)
		var pitch := atan2(to.y, Vector2(to.x, to.z).length())
		player.set(&"pitch", pitch)
		(player.get("head") as Node3D).rotation.x = pitch
		await u.frames(1)
		u.data["shot_winged_fly"] = await u.screenshot("winged_fly")
	await _clear_enemies()


func _winged_parry_check() -> void:
	_place_player()
	var w := _spawn(WINGED, "ParryWinged", Vector3(0, 2.5, -6.0))
	w.call(&"setup_swarm", player, false, Vector3.INF)
	await u.frames(10)
	w.call(&"force_next_dive", &"parry")
	await _wait(func() -> bool: return w.get("state") == &"windup", 240)
	u.check(
			w.get("state") == &"windup" and w.get("dive_kind") == &"parry",
			"blue dive winds up (hover)"
	)
	await u.frames(2)
	u.check(
			w.call(&"telegraph_kind") == &"parry" and _is_blue(_glow_color(w)),
			"blue telegraph on the dive windup"
	)
	u.check(_cue_count(w, &"telegraph_parry") >= 1, "telegraph_parry cue")
	if shots:
		var to: Vector3 = w.global_position - (player.call(&"eye_position") as Vector3)
		player.rotation.y = atan2(-to.x, -to.z)
		var pitch := atan2(to.y, Vector2(to.x, to.z).length())
		player.set(&"pitch", pitch)
		(player.get("head") as Node3D).rotation.x = pitch
		await u.frames(1)
		u.data["shot_winged_blue"] = await u.screenshot("winged_blue_dive")
	await _wait(func() -> bool: return w.get("state") == &"lunge", 60)
	u.check(w.get("state") == &"lunge" and w.get("flight") == &"dive", "winged dives")
	# Tap block just before contact (inside the parry window).
	var start := Engine.get_physics_frames()
	(
			await _wait(
					func() -> bool: return (
							(
									player.global_position
									+ Vector3(0, 0.9, 0)
							).distance_to(w.global_position)
							< 4.5
					),
					60
			)
	)
	intent.set(&"block", true)
	await _wait(func() -> bool: return _events_since(start).size() > 0, 40)
	u.check(_first_result(start) == &"parried", "blue dive parried (%s)" % _first_result(start))
	intent.set(&"block", false)
	await u.frames(2)
	u.check(
			w.is_alive() and w.get("flight") == &"grounded",
			"parried winged crashes down alive (%s)" % w.get("flight")
	)
	await u.frames(40)
	var h: float = w.global_position.y - _ground_y(w.global_position)
	u.check(h < 0.5, "grounded winged is on the floor (%.2f m)" % h)
	u.check(
			bool(w.call(&"is_executable")) and w.call(&"finisher_kind") == &"glory",
			"grounded winged is glory-executable"
	)
	u.check(_cue_count(w, &"finisher_ready") >= 1, "finisher_ready cue")
	# Glory kill through the real F path.
	await _settle(2)
	_look_at(w, -0.3)
	(
			player.global_position
	) = w.global_position + (player.global_position - w.global_position).normalized() * 1.6
	player.global_position.y = home.y
	_look_at(w, -0.3)
	await u.frames(1)
	intent.set(&"melee", true)
	await u.frames(2)
	intent.set(&"melee", false)
	u.check(
			player.get("execution_kind") == &"glory",
			"F starts the glory kill on the grounded winged (%s)" % player.get("execution_kind")
	)
	await _wait(func() -> bool: return not w.is_alive(), 120)
	u.check(not w.is_alive(), "glory kill finishes the winged")
	await _settle()
	await _clear_enemies()


func _winged_grab_block_check() -> void:
	_place_player()
	var w := _spawn(WINGED, "GrabWinged", Vector3(0, 2.5, -6.0))
	w.call(&"setup_swarm", player, false, Vector3.INF)
	await u.frames(10)
	w.call(&"force_next_dive", &"normal")
	await _wait(func() -> bool: return w.get("state") == &"windup", 240)
	u.check(
			w.get("dive_kind") == &"normal" and w.call(&"telegraph_kind") == &"",
			"plain grab has no coloured telegraph"
	)
	# Hold block early (outside the parry window): plain block.
	intent.set(&"block", true)
	var before := _pool()
	var start := Engine.get_physics_frames()
	await _wait(func() -> bool: return _events_since(start).size() > 0, 120)
	u.check(_first_result(start) == &"blocked", "plain grab is blocked (%s)" % _first_result(start))
	var lost := before - _pool()
	u.check(absf(lost - 2.0) < 0.6, "blocked grab costs 20 %% of 10 (%.1f)" % lost)
	intent.set(&"block", false)
	await u.frames(30)
	u.check(
			w.is_alive() and w.get("flight") != &"grounded",
			"blocked winged climbs away (%s)" % w.get("flight")
	)
	# Unblocked grab hits for 10.
	await u.frames(20)
	w.call(&"force_next_dive", &"normal")
	before = _pool()
	start = Engine.get_physics_frames()
	await _wait(func() -> bool: return _events_since(start).size() > 0, 300)
	u.check(_first_result(start) == &"hit", "unblocked grab hits (%s)" % _first_result(start))
	lost = before - _pool()
	u.check(absf(lost - 10.0) < 0.6, "grab costs 10 (%.1f)" % lost)
	await _clear_enemies()
	await _settle()


func _winged_chainsword_check() -> void:
	_place_player()
	var w := _spawn(WINGED, "SawWinged", Vector3(0, 2.5, -6.0))
	w.call(&"setup_swarm", player, false, Vector3.INF)
	await u.frames(10)
	# A bolter hit mid-dive knocks it down.
	w.call(&"force_next_dive", &"normal")
	await _wait(func() -> bool: return w.get("state") == &"lunge", 240)
	_hit(w, 10.0)
	await u.frames(2)
	u.check(
			w.get("flight") == &"grounded",
			"shot during the dive knocks it down (%s)" % w.get("flight")
	)
	await u.frames(40)
	player.global_position = w.global_position + Vector3(0, 0, 1.7)
	player.global_position.y = home.y
	_look_at(w, -0.35)
	await u.frames(1)
	var hp := float(w.get("health"))
	# Grounded and executable: F would glory kill, so swing with a direct chainsword hit.
	_hit(w, 20.0, true)
	await u.frames(2)
	u.check(float(w.get("health")) < hp, "chainsword damages the grounded winged")
	_hit(w, 200.0, true)
	await u.frames(4)
	u.check(not w.is_alive(), "chainsword kills the winged")
	# Recovery: a fresh grounded winged takes off again after ground_time.
	var r := _spawn(WINGED, "RecoverWinged", Vector3(3, 2.5, -6.0))
	r.call(&"setup_swarm", player, false, Vector3.INF)
	await u.frames(5)
	r.call(&"shove", Vector3(0, 0, -1), 0.3)
	await u.frames(2)
	u.check(r.get("flight") == &"grounded", "shoved winged is grounded")
	await u.frames(int(1.2 * 60.0) + 40)
	u.check(
			r.get("flight") != &"grounded",
			"winged takes off again after ~1.2 s (%s)" % r.get("flight")
	)
	await u.frames(60)
	var h: float = r.global_position.y - _ground_y(r.global_position)
	u.check(h > 1.5, "winged climbs back up (%.2f m)" % h)
	await _clear_enemies()
	await _settle()


# ---------- intro, leftovers, perf ----------


func _intro_check() -> void:
	var intro: Script = load("res://game/v2/enemies/monster_intro.gd") as Script
	intro.call(&"reset")
	var notices: Array = []
	var state: Node = root.get_node("/root/GameState")
	var record := func(key: StringName, text: String) -> void: notices.append([key, text])
	state.connect(&"notice", record)
	var first := bool(intro.call(&"announce", player, &"spitter"))
	var second := bool(intro.call(&"announce", player, &"spitter"))
	intro.call(&"announce", player, &"bloater")
	intro.call(&"announce", player, &"winged")
	state.disconnect(&"notice", record)
	u.check(first and not second, "first-appearance notice shows once")
	u.check(
			notices.size() == 3 and notices[0][0] == &"v2.monster.spitter",
			"three monster notices with v2.monster.* keys"
	)
	intro.call(&"reset")


func _leftover_check() -> void:
	_place_player()
	var s := _spawn(SPITTER, "LeftSpitter", Vector3(0, 0, -11))
	var b := _spawn(BLOATER, "LeftBloater", Vector3(3, 0, -10))
	s.call(&"_notice", player)
	await _wait(func() -> bool: return _acid_count() > 0, 200)
	_hit(s, 500.0)
	_hit(b, 500.0)
	await u.frames(150)
	u.check(_acid_count() == 0, "no acid glob left after the spitter died (%d)" % _acid_count())
	var puddle: Script = load("res://game/v2/enemies/xeno_acid_puddle.gd") as Script
	await u.frames(100)
	u.check(int(puddle.call(&"live_count")) == 0, "acid puddles gone after 3 s")
	await _clear_enemies()
	await u.frames(4)
	u.check(enemies.get_child_count() == 0, "no monster node left after clearing")
	await _settle()


func _perf_check() -> void:
	_place_player()
	for i in 10:
		var s := _spawn(SPITTER, "PerfSpitter%d" % i, Vector3(-9.0 + 2.0 * i, 0, -12.0))
		s.call(&"_notice", player)
	for i in 10:
		var b := _spawn(BLOATER, "PerfBloater%d" % i, Vector3(-9.0 + 2.0 * i, 0, -16.0))
		b.call(&"_notice", player)
	player.set(&"invulnerable", true)
	await u.frames(5)
	var worst := 0.0
	var last := Time.get_ticks_usec()
	var total := 0.0
	for i in 150:
		await process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000.0
		last = now
		total += dt
		worst = maxf(worst, dt)
	u.data["perf_worst_frame_ms"] = worst
	u.data["perf_mean_frame_ms"] = total / 150.0
	print(
			"V2_MONSTERS_PERF worst_ms=%.1f mean_ms=%.1f acid=%d"
			% [worst, total / 150.0, _acid_count()]
	)
	u.check(worst < 250.0, "20 monsters on screen: worst frame %.1f ms" % worst)
	player.set(&"invulnerable", false)
	await _clear_enemies()
	await u.frames(160)
