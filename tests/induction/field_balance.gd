extends "res://tests/d54/m1_check.gd"
## Exercise the shipped profiles and the mission's reward hook in an isolated run.
## This fixture injects synchronous contacts. field_run.gd checks real encounters.


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/balance")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	await u.frames(20)
	level.get_node("Orders").skip()
	await u.frames(3)
	u.check(not paused and mission.phase == &"approach", "lesson started")
	_check_waves()
	_check_feedback()
	_check_armor()
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_BALANCE_RESULT")


func _count(counts: Dictionary) -> int:
	var total: int = 0
	for kind: StringName in counts:
		u.check(mission.KIND_PATHS.has(kind) and int(counts[kind]) > 0, "spawnable %s" % kind)
		total += int(counts[kind])
	return total


func _check_waves() -> void:
	u.check(mission.rim_spitters == 0 and mission.gallery_xenos == 2, "quiet entry then pair")
	var scouts: int = level.get_node("Forecourt").get_child_count()
	u.check(scouts == 3, "three feeding scouts at the entry")
	u.check(mission.gallery_beat2_at_alive == 0 and mission.gallery_beat2.size() == 1
		and mission.gallery_beat2.has(&"xeno"), "isolated melee lesson")
	u.check(mission.gallery_beat3.has(&"spitter"), "mixed threats after reload")
	u.check(mission.reload_practice_seconds > game.v2_bolter.empty_reload_time, "reload fits")
	var total: int = mission.gallery_xenos + mission.bank_xenos + mission.bank_bloaters
	for batch: Dictionary in [mission.gallery_beat2, mission.gallery_beat3, mission.gallery_wake,
			mission.bridgehead, mission.bank_beat2, mission.bank_beat3, mission.bank_beat4, mission.bank_beat5]:
		var size: int = _count(batch)
		total += size
		u.check(size <= mission.alive_cap, "single batch fits cap")
	var last: float = -1.0
	var elites: int = 0
	for row: Array in mission.relay_waves:
		var size: int = _count(row[2])
		total += size
		elites += int(row[2].get(&"elite", 0))
		u.check(float(row[0]) > last, "relay cues do not overlap prior scheduled arrivals")
		last = float(row[0]) + mission.cue_lead + (size - 1) * mission.spawn_stagger
	u.check(last <= mission.relay_seconds and elites == 1, "elite and final wave within hold")
	u.check(total == 64 and mission.alive_cap <= 7, "lesson population budget")
	u.data["scheduled"] = total + scouts
	u.data["relay_last_scheduled"] = last


func _check_feedback() -> void:
	var fx: Node = game.feedback
	var light: Resource = fx.weapon_feels.profile_for(&"bolter")
	var heavy: Resource = fx.weapon_feels.profile_for(&"chainsword")
	var period: float = 60.0 / game.v2_bolter.rpm
	u.check(period < light.burst_refractory and light.burst_refractory < 2.0 * period, "two-hit pacing")
	u.check(heavy.burst_refractory < game.v2_chainsword.swing_time, "next swing can trigger feedback")
	var hit: RefCounted = load("res://game/core/hit_info.gd").new()
	hit.weapon_id = &"bolter"
	fx.reset()
	fx._on_hit(hit)
	var normal: Dictionary = fx.last_hit_feel
	fx._process(period)
	fx._on_hit(hit)
	u.check(normal.burst and not fx.last_hit_feel.burst, "second impulse suppressed")
	fx._process(period)
	fx._on_hit(hit)
	u.check(fx.last_hit_feel.burst, "third impulse restored")
	hit.weapon_id = &"chainsword"
	hit.is_melee = true
	hit.tier = 2
	fx._on_hit(hit)
	var close: Dictionary = fx.last_hit_feel
	u.check(close.burst and close.freeze >= 2.0 * normal.freeze and close.freeze <= 0.1, "brief strong contact")
	u.check(close.kick > normal.kick and close.roll > normal.roll, "melee silhouette in motion")
	fx._on_hit(hit)
	u.check(not fx.last_hit_feel.burst and fx.last_hit_feel.freeze == close.freeze, "one shared impulse per sweep")
	hit.weapon_id = &"rail"
	hit.is_melee = false
	fx._on_hit(hit)
	var focused: Dictionary = fx.last_hit_feel
	u.check(focused.burst and focused.freeze > normal.freeze and focused.freeze < close.freeze,
		"precision target stop falls between light and close contact")
	fx._on_hit(hit)
	u.check(not fx.last_hit_feel.burst, "single camera response to a multi-target contact")
	u.data["precision_contact"] = focused
	u.check(fx.time_effects_applied == 0 and Engine.time_scale == 1.0, "no global time tax")
	u.data["first_contact"] = normal
	u.data["melee_contact"] = close
	fx.reset()


func _check_armor() -> void:
	var reward: float = player.melee_kill_armor
	var cap: float = player.max_armor
	u.check(reward > 0.0 and cap >= reward * 2.0, "positive bounded armor award")
	var enemy: Node3D = mission._spawn_enemy(player.global_position + Vector3.FORWARD * 4.0, &"xeno", &"gallery", false)
	var hit: RefCounted = load("res://game/core/hit_info.gd").new()
	hit.attacker = player
	hit.is_melee = true
	hit.killed = true
	hit.weapon_id = &"parry"
	player.armor = cap - reward * 2.0
	mission._on_enemy_killed(enemy, hit)
	u.check(mission.stats.armor_gained == 0.0, "no second parry reward")
	hit.weapon_id = &"chainsword"
	mission._on_enemy_killed(enemy, hit)
	u.check(is_equal_approx(player.armor, cap - reward), "normal melee award")
	player.armor = cap - reward * 0.5
	mission._on_enemy_killed(enemy, hit)
	mission._on_enemy_killed(enemy, hit)
	u.check(player.armor == cap and is_equal_approx(mission.stats.armor_gained, reward * 1.5), "count only actual restoration")
	u.data["armor_per_kill"] = reward
