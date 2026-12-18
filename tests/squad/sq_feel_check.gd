extends SceneTree
## SQ-FEEL check (rendered; do not pass --headless): the hit-feedback stack of hero-squad mode
## (docs/execution/SQ-FEEL.md 验收, docs/art/d35_reference_board.md §2.3).
## Part A (tests/squad/SqEnemyTest.tscn + SquadFeel.tscn; real enemies and heroes through
##   CombatRules / SquadCombat): freeze length per tier on the real clock (light / heavy / kill /
##   boss), max not sum, automatic fire freezes only the first hit (+ the last one on release),
##   position and animation hold during a freeze and the melee push starts after it, attacker
##   animation freeze for melee only without slowing movement, boss slow motion keeps
##   Engine.time_scale >= 0.1 and returns to 1.0, a live GameTuning change + applied receipt, crit meta.
## Part B (SquadRoot.tscn without a map): shoulder camera trauma (AI teammate hits do not shake,
##   player hits do, cap 1, off / camera_strength 0 -> no offset, direction signs, aim_point()
##   unchanged, decay) and the crosshair hit marker in both HUDs (three screenshots each).
## Part C (real map 1 through the main menu): HeroIntent-only pilot fights with ROOT and DAEMON, two
##   screenshots at real hit moments each, frame times with ~30 enemies, time_scale 1.0 after
##   leaving squad mode during a slow motion.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_feel_check.gd --label SQ-FEEL --realtime --timeout 600
##   Add `-- only-root` to run just the ROOT fight of Part C (melee pilot diagnosis).
## Prints SQ_FEEL_RESULT checks=N failures=M and writes result.json + screenshots to $CHECK_OUT.

const ARENA := "res://tests/squad/SqEnemyTest.tscn"
const FEEL_SCENE := "res://game/squad/feel/SquadFeel.tscn"
const SQUAD_ROOT := "res://game/squad/SquadRoot.tscn"
const E := "res://game/squad/enemies/"
const H := "res://game/squad/heroes/"
const HEAVY_KEY := &"feel.hitstop_heavy_ms"
const TURN_RATE := 540.0
## Melee pilot: close in to this flat distance, swing inside MELEE_FIRE_RANGE (ROOT reach 3.2 m).
const MELEE_APPROACH := 1.8
const MELEE_FIRE_RANGE := 3.2
## Melee pilot: seconds without a reachable ground target before another wave is spawned nearby.
const MELEE_RESPAWN_AFTER := 1.5
## Real seconds the fight window may take at most (it ends as soon as the shots and hits are in).
const FIGHT_WINDOW_S := 40.0

var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {"tiers": {}, "slowmo": {}, "camera": {}, "markers": {}}
var _shots: Array[String] = []
var _out: String = OS.get_environment("CHECK_OUT")
var _hit_info: Script
var _rules: Script
var _combat_script: Script
var _combat: Node
var _events: Node
var _tuning: Node
var _min_scale: float = 1.0
var _arena: Node3D
var _actors: Node3D
var _feel: Node
# Part C pilot
var _pilot_on: bool = false
var _pilot_melee: bool = false
var _hero: Node3D
var _target: Node3D
var _retarget: float = 0.0
var _hero_tag: String = ""
var _hit_shots: int = 0
var _last_shot_us: int = 0
var _player_hits: int = 0
var _watch: bool = false
var _last_us: int = 0
var _gaps: Array[float] = []
## Melee pilot log: one entry per primary swing of the player hero during the fight window
## {t_ms, target, size, flat_m, dy_m, hit, pushed_m}; hits are matched within 0.3 s.
var _swings: Array[Dictionary] = []
var _fight_start_us: int = 0
var _args: PackedStringArray = OS.get_cmdline_user_args()
## Melee pilot state every 0.5 s: [t_ms, target def id, flat_m, dy_m, turned, firing, hero_speed].
var _pilot_log: Array = []
var _pilot_log_next: float = 0.0
var _pilot_turned: bool = false
var _director: Node = null
var _no_target_s: float = 0.0
var _respawns: int = 0


class FakeIntent extends RefCounted:
	var primary: bool = false


## A non-hero attacker with a HeroIntent-like `intent`; never targetable, so enemies stay calm.
class FakeShooter extends Node3D:
	var intent: FakeIntent = FakeIntent.new()

	func is_targetable() -> bool:
		return false


func _initialize() -> void:
	if _out.is_empty():
		_out = "res://docs/execution/SQ-FEEL/shots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_run.call_deferred()


func _process(_delta: float) -> bool:
	_min_scale = minf(_min_scale, Engine.time_scale)
	if _watch:
		var now: int = Time.get_ticks_usec()
		if _last_us > 0:
			_gaps.append(float(now - _last_us) / 1000.0)
		_last_us = now
	return false


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		print("  FAIL: ", label)


func _frames(count: int) -> void:
	for i: int in count:
		await process_frame


func _wait_ms(ms: float) -> void:
	var until: int = Time.get_ticks_usec() + int(ms * 1000.0)
	while Time.get_ticks_usec() < until:
		await process_frame


func _shot(shot_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _tuned(key: StringName) -> float:
	return float(_tuning.call(&"number_value", key)) if _tuning != null else 0.0


func _run() -> void:
	_hit_info = load("res://game/core/hit_info.gd")
	_rules = load("res://game/core/combat_rules.gd")
	_combat_script = load("res://game/squad/heroes/squad_combat.gd")
	_combat = root.get_node("CombatEvents")
	_events = root.get_node("SquadEvents")
	_tuning = root.get_node_or_null("GameTuning")
	_check(_tuning != null, "GameTuning autoload present")
	if not "only-root" in _args:
		await _part_a()
		await _part_b()
	if DisplayServer.get_name() != "headless":
		await _part_c()
	_finish()


# ------------------------------------------------------------------ Part A: hit-stop rules

func _part_a() -> void:
	_arena = (load(ARENA) as PackedScene).instantiate() as Node3D
	root.add_child(_arena)
	current_scene = _arena
	_actors = _arena.get_node("Actors") as Node3D
	_feel = (load(FEEL_SCENE) as PackedScene).instantiate()
	_arena.add_child(_feel)
	await _frames(3)
	var hero_root: Node3D = _spawn_hero("HeroRoot", Vector3(-8.0, 0.05, 6.0))
	var daemon: Node3D = _spawn_hero("HeroDaemon", Vector3(8.0, 0.05, 6.0))
	var sudo: Node3D = _spawn_hero("HeroSudo", Vector3(0.0, 0.05, 9.0))
	await _frames(6)
	await _tier_lengths(hero_root, daemon)
	await _max_not_sum(hero_root)
	await _auto_fire()
	await _hold_and_knockback(hero_root)
	await _attacker_freeze(hero_root, daemon)
	await _boss_slowmo()
	await _tuning_live(hero_root)
	await _crit_meta(sudo)
	_arena.queue_free()
	_arena = null
	current_scene = null
	await _frames(3)
	_check(is_equal_approx(Engine.time_scale, 1.0), "time_scale is 1.0 after the arena (and its SquadFeel) is freed")


func _spawn_hero(scene_name: String, pos: Vector3) -> Node3D:
	var hero: Node3D = (load(H + scene_name + ".tscn") as PackedScene).instantiate() as Node3D
	_actors.add_child(hero)
	hero.global_position = pos
	# Stealth keeps every enemy idle (no target), so positions only change through the tested paths.
	hero.call(&"add_buff", &"stealth", 9999.0)
	return hero


func _spawn_enemy(scene_name: String, pos: Vector3, props: Dictionary = {}) -> Node3D:
	var node: Node3D = (load(E + scene_name + ".tscn") as PackedScene).instantiate() as Node3D
	for key: String in props:
		node.set(key, props[key])
	_actors.add_child(node)
	node.global_position = pos
	return node


func _fake_shooter() -> FakeShooter:
	var shooter: FakeShooter = FakeShooter.new()
	_actors.add_child(shooter)
	return shooter


func _info(attacker: Node3D, target: Node3D, damage: float, melee: bool, dir: Vector3 = Vector3(0.0, 0.0, -1.0)) -> Object:
	var info: Object = _hit_info.new()
	info.set(&"attacker", attacker)
	info.set(&"target", target)
	info.set(&"damage", damage)
	info.set(&"is_melee", melee)
	info.set(&"direction", dir)
	info.set(&"normal", -dir)
	info.set(&"position", target.call(&"aim_point"))
	info.set(&"weapon_id", &"sq_feel_test")
	return info


## Resolve `info` and follow its target's freeze on the real clock. Times are measured from the
## moment the freeze started (SquadEnemy._freeze_start_usec), so work done inside resolve() before
## hit_landed (death dissolve set-up, effects) does not count against the freeze length.
func _measure_freeze(info: Object) -> Dictionary:
	var target: Node3D = info.get(&"target") as Node3D
	_rules.call(&"resolve", info)
	var t0: int = int(target.get(&"_freeze_start_usec"))
	var deadline: int = int(target.get(&"_freeze_until_usec"))
	var last_frozen: int = t0
	var first_free: int = -1
	while Time.get_ticks_usec() - t0 < 1000000:
		await process_frame
		var now: int = Time.get_ticks_usec()
		if not is_instance_valid(target):
			break
		if bool(target.call(&"is_hit_frozen")):
			last_frozen = now
		else:
			first_free = now
			break
	return {
		"deadline_ms": float(deadline - t0) / 1000.0 if deadline > 0 else -1.0,
		"release_ms": float(first_free - t0) / 1000.0 if first_free > 0 else -1.0,
		"last_frozen_ms": float(last_frozen - t0) / 1000.0,
		"gap_ms": float(first_free - last_frozen) / 1000.0 if first_free > 0 else -1.0,
	}


## Deadline exact to 1 ms; the release seen within one frame after it (a longer frame hitch is
## accepted when the last frozen sample is still before the deadline).
func _tier_ok(tag: String, m: Dictionary, expected: float) -> void:
	var deadline: float = float(m["deadline_ms"])
	var release: float = float(m["release_ms"])
	var last: float = float(m["last_frozen_ms"])
	var gap: float = float(m["gap_ms"])
	var ok: bool = absf(deadline - expected) <= 1.0 and last <= expected + 1.0 and release >= expected - 1.0 \
			and (release - expected <= 18.7 or gap > 18.7)
	_check(ok, "%s freeze %.0f ms on the real clock (deadline %.1f, released at %.1f, frame gap %.1f)"
			% [tag, expected, deadline, release, gap])
	(_data["tiers"] as Dictionary)[tag] = {"expected_ms": expected, "deadline_ms": snappedf(deadline, 0.01),
			"release_ms": snappedf(release, 0.01), "frame_gap_ms": snappedf(gap, 0.01)}


func _tier_lengths(hero_root: Node3D, daemon: Node3D) -> void:
	var imp_a: Node3D = _spawn_enemy("Imp", Vector3(-3.0, 0.0, 0.0))
	var imp_b: Node3D = _spawn_enemy("Imp", Vector3(0.0, 0.0, 0.0))
	var imp_c: Node3D = _spawn_enemy("Imp", Vector3(3.0, 0.0, 0.0))
	await _frames(8)
	var light: Dictionary = await _measure_freeze(_info(_fake_shooter(), imp_a, 1.0, false))
	_tier_ok("light", light, _tuned(&"feel.hitstop_light_ms"))
	var heavy: Dictionary = await _measure_freeze(_info(hero_root, imp_b, 1.0, true))
	_tier_ok("heavy", heavy, _tuned(HEAVY_KEY))
	var kill: Dictionary = await _measure_freeze(_info(daemon, imp_c, 1.0e7, false))
	_check(not bool(imp_c.call(&"is_alive")), "the kill-tier hit kills its target")
	_tier_ok("kill", kill, _tuned(&"feel.hitstop_kill_ms"))


func _max_not_sum(hero_root: Node3D) -> void:
	var heavy_ms: float = _tuned(HEAVY_KEY)
	var imp: Node3D = _spawn_enemy("Imp", Vector3(-3.0, 0.0, -4.0))
	await _frames(8)
	var t0: int = Time.get_ticks_usec()
	_rules.call(&"resolve", _info(hero_root, imp, 1.0, true))
	_rules.call(&"resolve", _info(hero_root, imp, 1.0, true))
	var same: float = float(int(imp.get(&"_freeze_until_usec")) - t0) / 1000.0
	_check(absf(same - heavy_ms) <= 2.0, "two hits in one frame keep one freeze (%.1f ms; a sum would be %.0f)" % [same, heavy_ms * 2.0])
	await _wait_ms(40.0)
	var t1: int = Time.get_ticks_usec()
	_rules.call(&"resolve", _info(hero_root, imp, 1.0, true))
	var deadline: int = int(imp.get(&"_freeze_until_usec"))
	var total: float = float(deadline - t0) / 1000.0
	var from_second: float = float(deadline - t1) / 1000.0
	_check(absf(from_second - heavy_ms) <= 2.0 and total < heavy_ms * 2.0 - 10.0,
			"a second hit 40 ms later keeps the max remaining time (%.1f ms from the second hit, %.1f ms in total)" % [from_second, total])
	_rules.call(&"resolve", _info(_fake_shooter(), imp, 1.0, false))
	_check(int(imp.get(&"_freeze_until_usec")) == deadline, "a light hit during a heavy freeze keeps the longer deadline")
	_data["max_not_sum"] = {"same_frame_ms": snappedf(same, 0.01), "total_ms": snappedf(total, 0.01)}


func _freezes_by(attacker_id: int, since_us: int, kind: StringName) -> int:
	var n: int = 0
	for rec: Dictionary in _feel.get(&"freeze_log") as Array:
		if int(rec["attacker_id"]) == attacker_id and int(rec["usec"]) >= since_us and StringName(rec["kind"]) == kind:
			n += 1
	return n


func _auto_fire() -> void:
	var imp: Node3D = _spawn_enemy("Imp", Vector3(3.0, 0.0, -4.0))
	await _frames(8)
	var shooter: FakeShooter = _fake_shooter()
	var id: int = shooter.get_instance_id()
	var t0: int = Time.get_ticks_usec()
	var suppressed0: int = int(_feel.get(&"light_suppressed"))
	shooter.intent.primary = true
	for i: int in 8:
		_rules.call(&"resolve", _info(shooter, imp, 0.5, false))
		if i < 7:
			await _frames(5)
	var firsts: int = _freezes_by(id, t0, &"hit")
	var suppressed: int = int(_feel.get(&"light_suppressed")) - suppressed0
	_check(firsts == 1 and suppressed == 7, "automatic fire (8 hits ~83 ms apart) freezes only the first hit (%d frozen, %d skipped)" % [firsts, suppressed])
	shooter.intent.primary = false
	await _frames(3)
	var finals: int = _freezes_by(id, t0, &"final")
	var final_target: int = 0
	for rec: Dictionary in _feel.get(&"freeze_log") as Array:
		if int(rec["attacker_id"]) == id and StringName(rec["kind"]) == &"final":
			final_target = int(rec["target_id"])
	_check(finals == 1 and final_target == imp.get_instance_id(), "releasing the trigger freezes the last hit once (%d)" % finals)
	await _wait_ms(400.0)
	_rules.call(&"resolve", _info(shooter, imp, 0.5, false))
	_check(_freezes_by(id, t0, &"hit") == 2, "a new burst after a 0.4 s pause freezes its first hit again")
	_data["auto_fire"] = {"first_freezes": firsts, "skipped": suppressed, "final_freezes": finals}


func _hold_and_knockback(hero_root: Node3D) -> void:
	var imp: Node3D = _spawn_enemy("Imp", Vector3(-6.0, 0.0, -8.0))
	await _frames(30)
	var animator: Node = imp.get(&"animator") as Node
	var anim: AnimationPlayer = animator.get(&"player") as AnimationPlayer if animator != null else null
	var dir: Vector3 = Vector3(1.0, 0.0, 0.0)
	var start: Vector3 = imp.global_position
	var info: Object = _combat_script.call(&"hit", hero_root, imp, 0.02, &"root_slash", imp.call(&"aim_point"), dir, true)
	var frozen0: bool = bool(imp.call(&"is_hit_frozen"))
	var knock0: float = float(imp.get(&"_knock_left"))
	var anim0: float = anim.current_animation_position if anim != null else 0.0
	await _frames(2)
	var frozen1: bool = bool(imp.call(&"is_hit_frozen"))
	var moved: float = imp.global_position.distance_to(start)
	var anim1: float = anim.current_animation_position if anim != null else 0.0
	var knock1: float = float(imp.get(&"_knock_left"))
	_check(not bool(info.get(&"killed")) and frozen0 and frozen1, "a non-lethal melee hit freezes the target")
	_check(moved < 0.002, "the target holds its position during the freeze (%.4f m)" % moved)
	_check(anim != null and absf(anim1 - anim0) < 0.0001, "the target's animation time holds during the freeze (%.4f -> %.4f)" % [anim0, anim1])
	_check(knock0 > 0.0 and is_equal_approx(knock0, knock1), "the short melee push waits for the freeze (%.3f s -> %.3f s)" % [knock0, knock1])
	while bool(imp.call(&"is_hit_frozen")):
		await process_frame
	var free_pos: Vector3 = imp.global_position
	var free_us: int = Time.get_ticks_usec()
	# The animation resumes within a few frames after the deadline (position moves or the hit
	# clip hands over to locomotion).
	var resumed: bool = false
	var prev_pos: float = anim.current_animation_position if anim != null else 0.0
	var prev_clip: StringName = anim.assigned_animation if anim != null else &""
	for i: int in 10:
		await process_frame
		if anim == null:
			break
		if absf(anim.current_animation_position - prev_pos) > 0.001 or anim.assigned_animation != prev_clip:
			resumed = true
			break
	await _wait_ms(maxf(0.0, 250.0 - float(Time.get_ticks_usec() - free_us) / 1000.0))
	var push: float = (imp.global_position - free_pos).dot(dir)
	_check(push > 0.1, "the melee push starts after the freeze (%.2f m along the hit)" % push)
	_check(resumed, "the target's animation resumes after the freeze")
	_data["knockback"] = {"held_m": snappedf(moved, 0.0001), "push_m": snappedf(push, 0.001)}


func _flat_speed(node: Node3D) -> float:
	var v: Vector3 = node.get(&"velocity")
	return Vector2(v.x, v.z).length()


func _attacker_freeze(hero_root: Node3D, daemon: Node3D) -> void:
	var imp: Node3D = _spawn_enemy("Imp", Vector3(6.0, 0.0, -8.0))
	await _frames(8)
	var count0: int = int(_feel.get(&"attacker_freezes"))
	_rules.call(&"resolve", _info(daemon, imp, 1.0, false))
	_check(int(_feel.get(&"attacker_freezes")) == count0 and not bool(_feel.call(&"is_attacker_frozen", daemon)),
			"a ranged hit never freezes the attacker")
	await _wait_ms(150.0)
	var body: AnimationPlayer = hero_root.get_node("Animator").get(&"player") as AnimationPlayer
	var mode0: int = body.callback_mode_process
	var pos0: float = body.current_animation_position
	_rules.call(&"resolve", _info(hero_root, imp, 1.0, true))
	var frozen: bool = bool(_feel.call(&"is_attacker_frozen", hero_root))
	var manual: bool = body.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	await _frames(2)
	var pos1: float = body.current_animation_position
	_check(int(_feel.get(&"attacker_freezes")) == count0 + 1 and frozen and manual, "a melee hit holds the attacker's animation players")
	_check(absf(pos1 - pos0) < 0.0001, "the attacker's body clip does not advance during the freeze")
	await _wait_ms(_tuned(HEAVY_KEY) + 40.0)
	var pos2: float = body.current_animation_position
	_check(not bool(_feel.call(&"is_attacker_frozen", hero_root)) and body.callback_mode_process == mode0 and absf(pos2 - pos1) > 0.001,
			"the attacker's animation resumes on the real clock")
	var intent: Object = hero_root.get(&"intent")
	intent.set(&"move", Vector2(0.0, 1.0))
	await _wait_ms(400.0)
	var v_before: float = _flat_speed(hero_root)
	_rules.call(&"resolve", _info(hero_root, imp, 1.0, true))
	await _frames(3)
	var v_during: float = _flat_speed(hero_root)
	var still: bool = bool(_feel.call(&"is_attacker_frozen", hero_root))
	intent.set(&"move", Vector2.ZERO)
	_check(still and v_before > 1.0 and absf(v_during - v_before) <= 0.1 * v_before,
			"movement speed is unchanged while the attacker animation is frozen (%.2f -> %.2f m/s)" % [v_before, v_during])
	_data["attacker"] = {"speed_before": snappedf(v_before, 0.01), "speed_during": snappedf(v_during, 0.01)}


## Engine.time_scale every process frame for `ms` real milliseconds after `t0`: [[ms, scale], ...].
func _sample_scale(t0: int, ms: float) -> Array:
	var out: Array = []
	while Time.get_ticks_usec() - t0 < int(ms * 1000.0):
		out.append([float(Time.get_ticks_usec() - t0) / 1000.0, Engine.time_scale])
		await process_frame
	out.append([float(Time.get_ticks_usec() - t0) / 1000.0, Engine.time_scale])
	return out


func _scale_curve_ok(tag: String, samples: Array, hold_ms: float, recover_ms: float, slow: float) -> void:
	var hold_ok: bool = true
	var ramp: bool = false
	var min_s: float = 1.0
	for s: Array in samples:
		var t: float = float(s[0])
		var v: float = float(s[1])
		min_s = minf(min_s, v)
		if t < hold_ms - 3.0 and absf(v - slow) > 0.011:
			hold_ok = false
		if t > hold_ms + 3.0 and t < hold_ms + recover_ms - 3.0 and v > slow + 0.02 and v < 0.999:
			ramp = true
	var last: float = float((samples.back() as Array)[1]) if not samples.is_empty() else 0.0
	_check(hold_ok, "%s: time_scale holds %.2f for %.0f ms" % [tag, slow, hold_ms])
	_check(ramp, "%s: time_scale ramps back to 1.0 over %.0f ms" % [tag, recover_ms])
	_check(min_s >= 0.1 and is_equal_approx(last, 1.0), "%s: time_scale stays >= 0.1 (min %.2f) and ends at 1.0 (%.2f)" % [tag, min_s, last])
	(_data["slowmo"] as Dictionary)[tag] = {"min": min_s, "end": last, "samples": samples.size()}


func _boss_slowmo() -> void:
	var boss: Node3D = _spawn_enemy("TrendingBeast", Vector3(0.0, 0.0, -18.0), {"drop_height": 0.0})
	await _frames(10)
	var boss_ms: float = _tuned(&"feel.hitstop_boss_ms")
	var slow: float = float(_feel.get(&"slowmo_scale"))
	var recover_ms: float = float(_feel.get(&"slowmo_recover")) * 1000.0
	var phases: Array[int] = []
	var on_phase: Callable = func(_b: Node3D, p: int) -> void: phases.append(p)
	_events.connect(&"boss_phase", on_phase)
	var shooter: FakeShooter = _fake_shooter()
	var max_hp: float = float(boss.get(&"max_health"))
	var t0: int = Time.get_ticks_usec()
	_rules.call(&"resolve", _info(shooter, boss, max_hp * 0.55, false))
	var blow_ms: float = float(int(boss.get(&"_freeze_until_usec")) - t0) / 1000.0
	var samples: Array = await _sample_scale(t0, boss_ms + recover_ms + 120.0)
	_check(phases.has(2), "the boss blow crosses 50 % and starts phase 2")
	_check(absf(blow_ms - boss_ms) <= 1.5, "a boss blow freezes the boss %.0f ms (%.1f)" % [boss_ms, blow_ms])
	_scale_curve_ok("boss_blow", samples, boss_ms, recover_ms, slow)
	var waited: int = Time.get_ticks_usec()
	while StringName(boss.get(&"state")) == &"phase_shift" and Time.get_ticks_usec() - waited < 5000000:
		await process_frame
	var t1: int = Time.get_ticks_usec()
	_rules.call(&"resolve", _info(shooter, boss, 1.0e9, false))
	var kill_ms: float = float(int(boss.get(&"_freeze_until_usec")) - t1) / 1000.0
	var killed: bool = not bool(boss.call(&"is_alive"))
	var samples2: Array = await _sample_scale(t1, boss_ms + recover_ms + 120.0)
	_check(killed and absf(kill_ms - boss_ms) <= 1.5, "a boss death freezes %.0f ms (%.1f, killed %s)" % [boss_ms, kill_ms, killed])
	_scale_curve_ok("boss_death", samples2, boss_ms, recover_ms, slow)
	_events.disconnect(&"boss_phase", on_phase)
	(_data["tiers"] as Dictionary)["boss"] = {"expected_ms": boss_ms, "blow_ms": snappedf(blow_ms, 0.01), "death_ms": snappedf(kill_ms, 0.01)}


func _tuning_live(hero_root: Node3D) -> void:
	if _tuning == null:
		return
	var table: JSON = load("res://tuning/gameplay.json") as JSON
	var original: Dictionary = (table.data as Dictionary).duplicate(true)
	var changed: Dictionary = original.duplicate(true)
	var original_value: float = -1.0
	for field: Dictionary in changed["fields"]:
		if String(field["key"]) == String(HEAVY_KEY):
			original_value = float(field["value"])
			field["value"] = 140.0
	_tuning.call(&"_accept", changed, "sq-feel-check", false)
	var state_before: String = String((_tuning.get(&"_states") as Dictionary).get(HEAVY_KEY, ""))
	var imp: Node3D = _spawn_enemy("Imp", Vector3(-6.0, 0.0, -3.0))
	await _frames(8)
	var t0: int = Time.get_ticks_usec()
	_rules.call(&"resolve", _info(hero_root, imp, 1.0, true))
	var got: float = float(int(imp.get(&"_freeze_until_usec")) - t0) / 1000.0
	var state_after: String = String((_tuning.get(&"_states") as Dictionary).get(HEAVY_KEY, ""))
	_check(absf(got - 140.0) <= 2.0, "feel.hitstop_heavy_ms changed live to 140: the next heavy hit freezes %.1f ms" % got)
	_check(state_before == "read" and state_after == "applied", "the tuning receipt marks the key applied (%s -> %s)" % [state_before, state_after])
	_tuning.call(&"_accept", original, "", false)
	_check(absf(_tuned(HEAVY_KEY) - original_value) < 0.0001, "the original feel.hitstop_heavy_ms value is restored (%.0f)" % original_value)
	_data["tuning"] = {"live_ms": snappedf(got, 0.01), "state_before": state_before, "state_after": state_after}


func _crit_meta(sudo: Node3D) -> void:
	var imp: Node3D = _spawn_enemy("Imp", Vector3(6.0, 0.0, -3.0))
	await _frames(8)
	var crits: int = 0
	var plain: int = 0
	var bad: int = 0
	var crit_dmg: float = 0.0
	var plain_dmg: float = 0.0
	for i: int in 40:
		var info: Object = _combat_script.call(&"hit", sudo, imp, 0.005, &"sudo_bolt", imp.call(&"aim_point"), Vector3(0.0, 0.0, -1.0), false)
		if info.has_meta(&"crit"):
			if bool(info.get_meta(&"crit")):
				crits += 1
				crit_dmg = float(info.get(&"damage"))
			else:
				bad += 1
		else:
			plain += 1
			plain_dmg = float(info.get(&"damage"))
	_check(crits > 0 and plain > 0 and bad == 0, "crits carry HitInfo meta crit = true, other hits none (%d crit / %d plain)" % [crits, plain])
	_check(plain_dmg > 0.0 and absf(crit_dmg - plain_dmg * 2.0) <= plain_dmg * 0.001, "a crit hit deals 2x (%.4f vs %.4f)" % [crit_dmg, plain_dmg])
	_data["crit"] = {"crits": crits, "plain": plain}


# ------------------------------------------------------------------ Part B: camera and marker

func _bus_hit(attacker: Node3D, at: Vector3, dir: Vector3, melee: bool, killed: bool) -> Object:
	var info: Object = _hit_info.new()
	info.set(&"attacker", attacker)
	info.set(&"position", at)
	info.set(&"direction", dir.normalized())
	info.set(&"normal", -dir.normalized())
	info.set(&"damage", 10.0)
	info.set(&"weapon_id", &"root_slash")
	info.set(&"is_melee", melee)
	info.set(&"killed", killed)
	info.set(&"tier", 3 if killed else (2 if melee else 1))
	return info


func _part_b() -> void:
	var squad: Node = (load(SQUAD_ROOT) as PackedScene).instantiate()
	root.add_child(squad)
	current_scene = squad
	await _frames(3)
	var camera: Node3D = squad.get_node("Camera") as Node3D
	var cam: Camera3D = camera.get(&"camera") as Camera3D
	var heroes: Node3D = squad.get_node("Heroes") as Node3D
	var player: Node3D = (load(H + "HeroRoot.tscn") as PackedScene).instantiate() as Node3D
	player.name = "Player"
	heroes.add_child(player)
	var bot: Node3D = (load(H + "HeroDaemon.tscn") as PackedScene).instantiate() as Node3D
	bot.set(&"is_bot", true)
	bot.name = "Bot1"
	heroes.add_child(bot)
	player.global_position = Vector3.ZERO
	bot.global_position = Vector3(2.0, 0.0, 0.0)
	# No map is loaded: keep both heroes from falling so the camera stays put.
	player.set_physics_process(false)
	bot.set_physics_process(false)
	squad.set(&"player_hero", player)
	camera.call(&"set_target", player)
	await _frames(4)
	await _camera_checks(squad, camera, cam, player, bot)
	await _marker_checks(squad, cam, player, bot)
	squad.queue_free()
	current_scene = null
	await _frames(3)


func _clear_shake(camera: Node3D) -> void:
	camera.call(&"set_shake_enabled", false)
	camera.call(&"set_shake_enabled", true)


## True when the view carries no shake. Roll is compared with a tolerance: the spring arm rewrites
## the camera's global transform every physics frame, so a zero roll reads back as ~1e-8.
func _no_offset(state: Dictionary) -> bool:
	return absf(float(state["h_offset"])) < 1e-6 and absf(float(state["v_offset"])) < 1e-6 \
			and absf(float(state["roll"])) < 1e-5


func _offset_text(state: Dictionary) -> String:
	return "h %.6f v %.6f roll %.7f" % [float(state["h_offset"]), float(state["v_offset"]), float(state["roll"])]


func _camera_checks(squad: Node, camera: Node3D, cam: Camera3D, player: Node3D, bot: Node3D) -> void:
	var settings: Node = squad.get_node("GameSettings")
	var original_strength: float = float(settings.get(&"camera_strength"))
	settings.call(&"set_value", &"camera_strength", 1.0)
	camera.call(&"set_shake_scale", 1.0)
	_clear_shake(camera)
	await _frames(2)
	var aim_rest: Vector3 = camera.call(&"aim_point")
	var right: Vector3 = cam.global_basis.x
	var fwd: Vector3 = -cam.global_basis.z
	var front: Vector3 = cam.global_position + fwd * 6.0
	var light: float = _tuned(&"feel.shake_light")
	# AI teammate hit: nothing.
	_combat.emit_signal(&"hit_landed", _bus_hit(bot, front, fwd, true, true))
	await _frames(1)
	var s0: Dictionary = camera.call(&"shake_state")
	_check(float(s0["trauma"]) == 0.0 and _no_offset(s0), "an AI teammate's hit does not shake the camera (%s)" % _offset_text(s0))
	# Player light hit: trauma = feel.shake_light and the view moves.
	_combat.emit_signal(&"hit_landed", _bus_hit(player, front, fwd, false, false))
	var s1: Dictionary = camera.call(&"shake_state")
	await _frames(1)
	var s1b: Dictionary = camera.call(&"shake_state")
	_check(absf(float(s1["trauma"]) - light) < 0.0001, "a player light hit adds feel.shake_light trauma (%.3f)" % float(s1["trauma"]))
	_check(float(s1b["h_offset"]) != 0.0 or float(s1b["v_offset"]) != 0.0 or float(s1b["roll"]) != 0.0, "a player hit offsets the view")
	# Stacking caps at 1; aim_point() ignores the shake.
	for i: int in 6:
		_combat.emit_signal(&"hit_landed", _bus_hit(player, front, fwd, false, true))
	var s2: Dictionary = camera.call(&"shake_state")
	_check(is_equal_approx(float(s2["trauma"]), 1.0), "six kill-tier hits stack trauma to the cap 1.0 (%.3f)" % float(s2["trauma"]))
	await _frames(1)
	var aim_shaken: Vector3 = camera.call(&"aim_point")
	var s2b: Dictionary = camera.call(&"shake_state")
	_check(absf(float(s2b["h_offset"])) + absf(float(s2b["v_offset"])) > 0.01 and aim_shaken.distance_to(aim_rest) < 0.001,
			"aim_point() is unchanged under a full shake (moved %.5f m)" % aim_shaken.distance_to(aim_rest))
	# Linear decay to zero within ~0.3 s of real time.
	await _wait_ms(float(camera.get(&"trauma_decay_time")) * 1000.0 + 60.0)
	var s3: Dictionary = camera.call(&"shake_state")
	_check(float(s3["trauma"]) == 0.0 and _no_offset(s3),
			"trauma decays to zero in about 0.3 s (trauma %.4f, %s)" % [float(s3["trauma"]), _offset_text(s3)])
	# Direction: shots nudge the view along their screen projection; hurt pushes away from the source.
	_clear_shake(camera)
	_combat.emit_signal(&"hit_landed", _bus_hit(player, front, right, false, false))
	var kr: float = float((camera.call(&"shake_state") as Dictionary)["kick_x"])
	_clear_shake(camera)
	_combat.emit_signal(&"hit_landed", _bus_hit(player, front, -right, false, false))
	var kl: float = float((camera.call(&"shake_state") as Dictionary)["kick_x"])
	_check(kr > 0.0 and kl < 0.0, "a shot to the right nudges the view right, to the left left (%.4f / %.4f)" % [kr, kl])
	_clear_shake(camera)
	_events.emit_signal(&"hero_damaged", player, 20.0, player.global_position + right * 5.0)
	var hurt: Dictionary = camera.call(&"shake_state")
	_check(float(hurt["trauma"]) > 0.0 and float(hurt["kick_x"]) < 0.0, "damage from the right pushes the view left (kick %.4f)" % float(hurt["kick_x"]))
	_clear_shake(camera)
	_events.emit_signal(&"hero_damaged", bot, 20.0, bot.global_position + right * 5.0)
	_check(float((camera.call(&"shake_state") as Dictionary)["trauma"]) == 0.0, "an AI teammate taking damage does not shake the camera")
	# Explosions by distance.
	_combat.emit_signal(&"explosion", player.global_position + Vector3(0.0, 0.0, -3.0), 3.0)
	var near: float = float((camera.call(&"shake_state") as Dictionary)["trauma"])
	_clear_shake(camera)
	_combat.emit_signal(&"explosion", player.global_position + Vector3(0.0, 0.0, -200.0), 3.0)
	var far: float = float((camera.call(&"shake_state") as Dictionary)["trauma"])
	_check(near > 0.3 and far == 0.0, "a nearby explosion shakes (%.2f), a far one does not (%.2f)" % [near, far])
	# Off switch and camera_strength 0: no offset at all.
	camera.call(&"set_shake_enabled", false)
	_combat.emit_signal(&"hit_landed", _bus_hit(player, front, right, true, true))
	await _frames(2)
	var off: Dictionary = camera.call(&"shake_state")
	_check(_no_offset(off) and float(off["trauma"]) == 0.0, "shake switched off: no view offset (%s)" % _offset_text(off))
	camera.call(&"set_shake_enabled", true)
	settings.call(&"set_value", &"camera_strength", 0.0)
	_combat.emit_signal(&"hit_landed", _bus_hit(player, front, right, true, true))
	await _frames(2)
	var zero: Dictionary = camera.call(&"shake_state")
	_check(_no_offset(zero), "camera_strength 0: no view offset (%s)" % _offset_text(zero))
	settings.call(&"set_value", &"camera_strength", original_strength)
	_data["camera"] = {"light_trauma": float(s1["trauma"]), "kick_right": kr, "kick_left": kl, "near_explosion": near}


func _marker_checks(squad: Node, cam: Camera3D, player: Node3D, bot: Node3D) -> void:
	var hud_layer: CanvasLayer = squad.get_node("HudLayer") as CanvasLayer
	hud_layer.visible = true
	# The hero select menu (MenuLayer) would cover the HUD in the screenshots.
	(squad.get_node("MenuLayer") as CanvasLayer).visible = false
	var behind: Vector3 = cam.global_position + cam.global_basis.z * 6.0
	var fwd: Vector3 = -cam.global_basis.z
	for mode: Array in [[2, "pc", "SquadHudPc"], [1, "mobile", "SquadHudMobile"]]:
		squad.call(&"set_hud_mode", int(mode[0]))
		await _frames(4)
		var tag: String = String(mode[1])
		var marker: Control = squad.get_node_or_null("HudLayer/%s/Center/Crosshair/HitMarker" % String(mode[2])) as Control
		_check(marker != null, "%s HUD has Center/Crosshair/HitMarker" % tag)
		if marker == null:
			continue
		_check(marker.mouse_filter == Control.MOUSE_FILTER_IGNORE and marker.focus_mode == Control.FOCUS_NONE,
				"%s marker ignores the mouse and focus" % tag)
		var shown0: int = int(marker.get(&"shown_count"))
		_combat.emit_signal(&"hit_landed", _bus_hit(bot, behind, fwd, true, true))
		await _frames(1)
		_check(int(marker.get(&"shown_count")) == shown0, "%s marker ignores AI teammates' hits" % tag)
		var kinds: Dictionary = {}
		for kind: Array in [["hit", false, false], ["heavy", true, false], ["kill", false, true]]:
			_combat.emit_signal(&"hit_landed", _bus_hit(player, behind, fwd, bool(kind[1]), bool(kind[2])))
			var state: Dictionary = marker.call(&"marker_state")
			_check(StringName(state["kind"]) == StringName(String(kind[0])) and float(state["scale"]) > 1.2,
					"%s marker shows %s with a pop (%s, scale %.2f)" % [tag, String(kind[0]), String(state["kind"]), float(state["scale"])])
			await _shot("hud_%s_%s" % [tag, String(kind[0])])
			kinds[String(kind[0])] = float(state["scale"])
			await _wait_ms(450.0)
			_check(StringName(marker.get(&"kind")) == &"", "%s %s marker fades out within 0.45 s" % [tag, String(kind[0])])
		(_data["markers"] as Dictionary)[tag] = kinds


# ------------------------------------------------------------------ Part C: real map pilot

func _part_c() -> void:
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(4)
	_combat.connect(&"hit_landed", _on_live_hit)
	_events.connect(&"skill_used", _on_live_swing)
	await _fight(&"root", true)
	if not "only-root" in _args:
		await _fight(&"daemon", false)
	_events.disconnect(&"skill_used", _on_live_swing)
	_combat.disconnect(&"hit_landed", _on_live_hit)


func _fight(id: StringName, melee: bool) -> void:
	var tag: String = String(id)
	var classic: Node = current_scene.get_node_or_null("GameRoot") if current_scene != null else null
	_check(classic != null, "%s: classic menu present before squad mode" % tag)
	if classic == null:
		return
	var button: Button = classic.get_node("MenuLayer/Menus").call(&"squad_button") as Button
	button.pressed.emit()
	var squad: Node = null
	for i: int in 900:
		await process_frame
		squad = current_scene.get_node_or_null("SquadRoot")
		if squad != null:
			break
	_check(squad != null, "%s: squad mode entered from the menu" % tag)
	if squad == null:
		return
	await _frames(2)
	var select: Node = squad.get_node("MenuLayer/HeroSelect")
	select.call(&"select_hero", id)
	(select.get_node("%StartButton") as Button).pressed.emit()
	var map: Node = null
	for i: int in 1500:
		await process_frame
		map = squad.call(&"current_map") as Node
		if map != null and bool(map.call(&"is_revealed")):
			break
	var run: Node = squad.get_node("Run")
	var waited: int = Time.get_ticks_usec()
	while int(run.get(&"state")) != 3 and Time.get_ticks_usec() - waited < 40000000:
		await process_frame
	_hero = squad.get(&"player_hero") as Node3D
	_check(map != null and _hero != null and int(run.get(&"state")) == 3, "%s: map 1 reaches PLAYING" % tag)
	if _hero == null:
		return
	await _frames(6)
	var director: Node = squad.get_node("Run/SpawnDirector")
	director.call(&"spawn_wave_at", _hero.global_position, 6.0)
	_director = director
	_no_target_s = 0.0
	_respawns = 0
	_hero_tag = tag
	_pilot_melee = melee
	_hit_shots = 0
	_player_hits = 0
	_last_shot_us = 0
	_target = null
	_swings.clear()
	_pilot_log.clear()
	_pilot_log_next = 0.0
	_fight_start_us = Time.get_ticks_usec()
	_pilot_on = true
	var limit: int = Time.get_ticks_usec() + int(FIGHT_WINDOW_S * 1000000.0)
	while (_hit_shots < 2 or _player_hits < 6) and Time.get_ticks_usec() < limit:
		await process_frame
	await _frames(3)
	_data["window_" + tag] = {"seconds": snappedf(float(Time.get_ticks_usec() - _fight_start_us) / 1000000.0, 0.01),
			"player_hits": _player_hits, "hit_shots": _hit_shots, "respawns": _respawns}
	if melee:
		_data["melee_" + tag] = _swing_summary()
	_check(_hit_shots >= 2, "%s: two screenshots at real hit moments (%d player hits)" % [tag, _player_hits])
	var peak: int = 0
	for attempt: int in 8:
		director.call(&"spawn_wave_at", _hero.global_position, 80.0)
		await _wait_ms(250.0)
		peak = maxi(peak, int(director.call(&"alive_count")))
		if peak >= 30:
			break
	_gaps.clear()
	_last_us = 0
	_watch = true
	var t_end: int = Time.get_ticks_usec() + 3000000
	while Time.get_ticks_usec() < t_end:
		await process_frame
		peak = maxi(peak, int(director.call(&"alive_count")))
	_watch = false
	var stats: Dictionary = _gap_stats()
	stats["peak_enemies"] = peak
	stats["player_hits"] = _player_hits
	_data["fight_" + tag] = stats
	_check(int(stats["frames"]) > 0 and peak >= 25, "%s: frame times sampled with ~30 enemies (peak %d)" % [tag, peak])
	_pilot_on = false
	var feel: Node = squad.get_node_or_null("Effects/SquadFeel")
	_check(feel != null, "%s: SquadFeel is instanced under SquadRoot/Effects" % tag)
	if feel != null:
		feel.call(&"_start_slowmo")
	var scale_in: float = Engine.time_scale
	squad.call(&"return_to_menu")
	var scale_out: float = Engine.time_scale
	await _frames(3)
	_check(scale_in < 0.99 and is_equal_approx(scale_out, 1.0) and is_equal_approx(Engine.time_scale, 1.0),
			"%s: leaving squad mode during a slow motion restores time_scale 1.0 at once (%.2f -> %.2f)" % [tag, scale_in, scale_out])
	await _frames(10)


func _on_live_hit(info: Object) -> void:
	if not _pilot_on or _hero == null or info.get(&"attacker") != _hero:
		return
	_player_hits += 1
	var now_ms: float = float(Time.get_ticks_usec() - _fight_start_us) / 1000.0
	for i: int in range(_swings.size() - 1, -1, -1):
		var s: Dictionary = _swings[i]
		if now_ms - float(s["t_ms"]) <= 300.0 and not bool(s["hit"]):
			s["hit"] = true
			break
	var now: int = Time.get_ticks_usec()
	if _hit_shots < 2 and now - _last_shot_us > 400000:
		_hit_shots += 1
		_last_shot_us = now
		_shot.call_deferred("game_%s_hit_%d" % [_hero_tag, _hit_shots])


## Melee pilot diagnosis: what the hero swung at (the pilot's target) and from how far.
func _on_live_swing(hero: Node3D, slot: StringName, _skill_id: StringName) -> void:
	if not _pilot_on or not _pilot_melee or hero != _hero or slot != &"primary":
		return
	var entry: Dictionary = {"t_ms": snappedf(float(Time.get_ticks_usec() - _fight_start_us) / 1000.0, 1.0),
			"target": "", "size": "", "flat_m": -1.0, "dy_m": 0.0, "hit": false, "pushed_m": -1.0}
	if _target != null and is_instance_valid(_target):
		var off: Vector3 = _target.global_position - _hero.global_position
		entry["target"] = String(_target.name)
		entry["size"] = String(_target.get(&"size_class"))
		entry["flat_m"] = snappedf(Vector2(off.x, off.z).length(), 0.01)
		entry["dy_m"] = snappedf(_enemy_point(_target).y - _hero.global_position.y, 0.01)
		entry["ref"] = weakref(_target)
		entry["from"] = _target.global_position
	_swings.append(entry)


func _swing_summary() -> Dictionary:
	var hits: int = 0
	var rows: Array = []
	var by_target: Dictionary = {}
	for s: Dictionary in _swings:
		if bool(s["hit"]):
			hits += 1
		var key: String = String(s["size"]) if not String(s["size"]).is_empty() else "none"
		by_target[key] = int(by_target.get(key, 0)) + 1
		if rows.size() < 24:
			rows.append([s["t_ms"], s["target"], s["size"], s["flat_m"], s["dy_m"], s["hit"], s["pushed_m"]])
	var summary: Dictionary = {"swings": _swings.size(), "swings_hit": hits, "player_hits": _player_hits,
			"targets": by_target, "rows_t_target_size_flat_dy_hit_pushed": rows, "pilot_log": _pilot_log.slice(0, 60)}
	print("SQ_FEEL_MELEE ", JSON.stringify(summary))
	return summary


func _def_id(e: Node3D) -> String:
	var d: Variant = e.get(&"def")
	if d is Resource and (d as Resource).get(&"id") != null:
		return String((d as Resource).get(&"id"))
	return String(e.name)


func _physics_process(delta: float) -> bool:
	if not _pilot_on or _hero == null or not is_instance_valid(_hero):
		return false
	var now_ms: float = float(Time.get_ticks_usec() - _fight_start_us) / 1000.0
	for s: Dictionary in _swings:
		if float(s["pushed_m"]) < 0.0 and s.has("ref") and now_ms - float(s["t_ms"]) >= 400.0:
			var e: Node3D = (s["ref"] as WeakRef).get_ref() as Node3D
			s["pushed_m"] = snappedf(e.global_position.distance_to(s["from"] as Vector3), 0.01) if e != null else -2.0
	var owner_now: StringName = _hero.get(&"input_owner")
	if owner_now == &"desktop" or owner_now == &"touch":
		_hero.call(&"set_input_owner", &"pilot")
	var intent: Object = _hero.get(&"intent")
	if intent == null:
		return false
	_retarget -= delta
	if _retarget <= 0.0 or _target == null or not _alive(_target):
		_retarget = 0.25
		_target = _pick_target()
	# Melee pilot: AI teammates may clear the wave (or only flyers remain); bring more ground
	# enemies next to the hero so the fight window keeps producing real melee hits.
	if _pilot_melee:
		if _target == null:
			_no_target_s += delta
			if _no_target_s >= MELEE_RESPAWN_AFTER and _director != null and is_instance_valid(_director):
				_no_target_s = 0.0
				_respawns += 1
				_director.call(&"spawn_wave_at", _hero.global_position, 6.0)
		else:
			_no_target_s = 0.0
	var move_dir: Vector3 = Vector3.ZERO
	var aim: Vector3 = Vector3.ZERO
	var fire: bool = false
	if _target != null:
		var eye: Vector3 = _hero.call(&"aim_origin")
		aim = _enemy_point(_target)
		var flat: Vector3 = aim - eye
		flat.y = 0.0
		var dist: float = flat.length()
		if _pilot_melee:
			if dist > MELEE_APPROACH:
				move_dir = flat.normalized()
		elif dist < 6.0:
			move_dir = -flat.normalized()
		var turned: bool = _turn(aim, delta, intent)
		fire = turned and (not _pilot_melee or dist < MELEE_FIRE_RANGE)
		_pilot_turned = turned
	intent.set(&"move", _hero.call(&"world_to_move", move_dir) if move_dir != Vector3.ZERO else Vector2.ZERO)
	intent.set(&"aim_point", aim)
	intent.set(&"primary", fire)
	if _pilot_melee and now_ms >= _pilot_log_next:
		_pilot_log_next = now_ms + 500.0
		var row: Array = [snappedf(now_ms, 1.0), "none", -1.0, 0.0, _pilot_turned, fire,
				snappedf(Vector2((_hero.get(&"velocity") as Vector3).x, (_hero.get(&"velocity") as Vector3).z).length(), 0.01)]
		if _target != null and is_instance_valid(_target):
			var off: Vector3 = _target.global_position - _hero.global_position
			row[1] = _def_id(_target)
			row[2] = snappedf(Vector2(off.x, off.z).length(), 0.01)
			row[3] = snappedf(_enemy_point(_target).y - _hero.global_position.y, 0.01)
		_pilot_log.append(row)
	return false


func _turn(point: Vector3, delta: float, intent: Object) -> bool:
	var to: Vector3 = point - (_hero.call(&"aim_origin") as Vector3)
	var flat: float = Vector2(to.x, to.z).length()
	if flat < 0.05:
		return true
	var yaw: float = float(_hero.get(&"view_yaw"))
	var pitch: float = float(_hero.get(&"view_pitch"))
	var want_yaw: float = atan2(-to.x, -to.z)
	var want_pitch: float = clampf(atan2(to.y, flat), deg_to_rad(-60.0), deg_to_rad(60.0))
	var step: float = deg_to_rad(TURN_RATE) * delta
	var dy: float = clampf(angle_difference(yaw, want_yaw), -step, step)
	var dp: float = clampf(want_pitch - pitch, -step, step)
	intent.set(&"look", Vector2(-dy, -dp))
	return absf(angle_difference(yaw + dy, want_yaw)) < deg_to_rad(8.0)


func _pick_target() -> Node3D:
	var eye: Vector3 = _hero.call(&"aim_origin")
	var best: Node3D = null
	var best_d: float = 40.0
	for node: Node in get_nodes_in_group(&"enemy"):
		var e: Node3D = node as Node3D
		if e == null or not _alive(e):
			continue
		# A melee hero cannot reach flyers (they hover ~3 m up and keep ~15 m away).
		if _pilot_melee and (e.get(&"flying") == true or absf(_enemy_point(e).y - _hero.global_position.y) > 2.5):
			continue
		var d: float = eye.distance_to(_enemy_point(e))
		if d < best_d:
			best_d = d
			best = e
	return best


func _alive(e: Node) -> bool:
	return is_instance_valid(e) and e.is_inside_tree() and (not e.has_method(&"is_alive") or bool(e.call(&"is_alive")))


func _enemy_point(e: Node3D) -> Vector3:
	return e.call(&"aim_point") as Vector3 if e.has_method(&"aim_point") else e.global_position + Vector3.UP


func _gap_stats() -> Dictionary:
	if _gaps.is_empty():
		return {"frames": 0, "max_ms": 0.0, "p95_ms": 0.0, "avg_ms": 0.0}
	var sorted: Array[float] = _gaps.duplicate()
	sorted.sort()
	var total: float = 0.0
	for g: float in _gaps:
		total += g
	var p95: float = sorted[clampi(int(float(sorted.size()) * 0.95), 0, sorted.size() - 1)]
	return {
		"frames": _gaps.size(),
		"avg_ms": snappedf(total / float(_gaps.size()), 0.1),
		"p95_ms": snappedf(p95, 0.1),
		"max_ms": snappedf(sorted[sorted.size() - 1], 0.1),
	}


func _finish() -> void:
	_check(_min_scale >= 0.0999, "Engine.time_scale never reached 0 (min %.3f over the whole run)" % _min_scale)
	Engine.time_scale = 1.0
	_data["min_time_scale"] = _min_scale
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["shots"] = _shots
	print("SQ_FEEL_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _failures.is_empty():
		print("SQ_FEEL_FAILURES ", _failures)
	print("SQ_FEEL_DATA ", JSON.stringify(_data))
	var file: FileAccess = FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	if current_scene != null:
		current_scene.queue_free()
	for i: int in 3:
		await process_frame
	quit(1 if not _failures.is_empty() else 0)
