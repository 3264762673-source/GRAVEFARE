extends SceneTree
## D40-ELITE check (docs/execution/D40-ELITE.md; design_v2.md §16.2-16.4, §17.2; AC-05, AC-06).
## Drives the real XenoBrute / XenoBruteBoss attacks and the marine's block / dodge / melee
## intents in M1 (V2Hall), then the F finisher through the real FinisherStage.
## Run rendered: engine-cli check run --project <game> --script <game>/tests/v2/v2_elite_check.gd
## Prints V2_ELITE_RESULT checks=N failures=M and saves screenshots to the check output dir.

const Util = preload("res://tests/doom/check_util.gd")
const BRUTE := "res://game/v2/enemies/XenoBrute.tscn"
const BOSS := "res://game/v2/enemies/XenoBruteBoss.tscn"
const XENO := "res://game/v2/enemies/Xeno.tscn"
const DRILL_XENO := "res://game/v2/training/TrainingXeno.tscn"

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var enemies: Node
var cues: Array = []
var events: Array = []
var home := Vector3(30, 0.05, 40.5)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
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
		# Keep the M1 swarm director from spawning into the fixture.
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
	await _circle_check()
	await _combo_parry_finisher_check()
	await _finisher_variants_check()
	await _sweep_check()
	await _sweep_perfect_dodge_check()
	await _charge_check()
	await _low_health_check()
	await _chainsword_check()
	await _boss_check()
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0 at the end")
	u.finish("V2_ELITE_RESULT")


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
	# Face the marine (who looks down -Z from home).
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


func _events_for(e: Node3D) -> Array:
	return events.filter(func(ev: Array) -> bool: return ev[1] == e)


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
	var anim: AnimationPlayer = e.get_node("Model/AnimationPlayer")
	return String(anim.current_animation)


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


# ---------- scenarios ----------


func _data_check() -> void:
	var b := _spawn(BRUTE, "DataBrute", Vector3(0, 0, -12))
	await u.frames(3)
	u.check(
			b.get_script().get_global_name() == &"XenoBrute"
			and b.is_in_group(&"enemy")
			and b.is_in_group(&"xeno_brute"),
			"XenoBrute scene and groups"
	)
	var data: Resource = b.get("data")
	u.check(
			is_equal_approx(float(b.get("health")), 600.0)
			and is_equal_approx(float(data.get("max_health")), 600.0),
			"elite health 600"
	)
	u.check(is_equal_approx(float(data.get("move_speed")), 4.0), "elite move speed 4.0")
	u.check(b.call(&"finisher_kind") == &"cinematic", "elite finisher_kind is cinematic")
	u.check(not bool(b.call(&"is_executable")), "fresh elite is not executable")
	var height := _model_height(b)
	u.data["elite_height"] = height
	u.check(
			height > 2.1 and height < 3.0,
			"elite rest pose about 2.6 m tall (head bone %.2f)" % height
	)
	b.queue_free()
	await u.frames(3)


## Rest-pose (T-pose) height of the head top bone above the brute's feet.
func _model_height(e: Node3D) -> float:
	var sk := (
			(
					e.get_node("Model") as Node3D
			).find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	)
	var top := -INF
	for i in sk.get_bone_count():
		top = maxf(top, (sk.global_transform * sk.get_bone_global_rest(i)).origin.y)
	return top - e.global_position.y


## Circles at 3-6 m: closes from 11 m at about the move speed, then strafes and attacks.
func _circle_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var b := _spawn(BRUTE, "CircleBrute", Vector3(0, 0, -11))
	await u.frames(2)
	# Hold the circling phase for ~3 s so the 3-6 m band can be sampled.
	b.set(&"circle_time_min", 3.0)
	b.set(&"circle_time_max", 3.0)
	b.call(&"setup_swarm", player, false, Vector3.INF)
	# It may already have spotted the marine in the two frames since it spawned.
	b.set(&"_circle_left", 3.0)
	var start: Vector3 = b.global_position
	await u.frames(30)
	var speed: float = (
			Vector2(b.global_position.x - start.x, b.global_position.z - start.z).length()
			/ 0.5
	)
	u.data["approach_speed"] = speed
	u.check(speed > 3.0 and speed < 4.6, "closes in at about 4 m/s (%.2f)" % speed)
	u.check(_clip(b) == "walk_strafe", "moving brute plays walk_strafe (%s)" % _clip(b))
	var attacked := false
	var min_d := INF
	var max_d := 0.0
	for i in 240:
		await u.frames(1)
		var d: float = Vector2(b.global_position.x - home.x, b.global_position.z - home.z).length()
		if i > 60 and b.get("state") == &"chase":
			min_d = minf(min_d, d)
			max_d = maxf(max_d, d)
		if b.get("state") in [&"close_in", &"combo", &"sweep", &"charge_windup", &"charge"]:
			attacked = true
			break
		player.global_position = home
	u.data["circle_band"] = [min_d if min_d < 999.0 else -1.0, max_d]
	u.check(
			min_d < 999.0 and min_d > 2.5 and max_d < 7.5,
			"circles inside the 3-6 m band (%.1f-%.1f)" % [min_d, max_d]
	)
	u.check(attacked, "chooses an attack after circling")
	await _clear_enemies()


## Combo: hits 1-2 normal (a parry of hit 1 does not stagger), hit 3 blue; parry it ->
## finisher_ready; F -> FinisherStage (camera, actor, letterbox, invulnerable, others frozen),
## then the elite dies, armour refills, camera / view model return, nearby enemy shoved.
func _combo_parry_finisher_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var b := _spawn(BRUTE, "ComboBrute", Vector3(0, 0, -2.0))
	await u.frames(2)
	_look_at(b)
	b.call(&"setup_swarm", player, false, Vector3.INF)
	b.call(&"force_attack", &"combo")
	await _wait(func() -> bool: return b.get("state") == &"combo", 60)
	u.check(b.get("state") == &"combo", "forced combo starts")
	u.check(_clip(b) == "attack_combo", "combo plays attack_combo (%s)" % _clip(b))
	# Hit 1: press block right before it (inside the parry window).
	await u.frames(maxi(0, int(float(b.call(&"combo_hit_time", 0)) * 60.0) - 8))
	intent.set(&"block", true)
	await _wait(func() -> bool: return _events_for(b).size() >= 1, 30)
	var ev1: Array = _events_for(b)
	u.check(
			ev1.size() >= 1 and ev1[0][0] == &"blocked",
			"hit 1 (plain combo hit) met with a parry window only counts as a block (%s)" % [ev1[0][0] if ev1.size() > 0 else "none"]
	)
	u.check(_cue_count(b, &"telegraph_parry") == 0, "hit 1 has no blue telegraph")
	await u.frames(2)
	u.check(
			b.get("state") == &"combo" and not bool(b.call(&"finisher_window_open")),
			"parrying hit 1 does not stagger or open a finisher"
	)
	intent.set(&"block", false)
	# Hit 2: take it.
	var pool2 := _pool()
	await _wait(func() -> bool: return _events_for(b).size() >= 2, 60)
	var ev2: Array = _events_for(b)
	u.check(ev2.size() >= 2 and ev2[1][0] == &"hit", "hit 2 lands as a normal hit")
	u.data["combo_hit2_damage"] = pool2 - _pool()
	u.check(absf(pool2 - _pool() - 18.0) < 0.6, "combo hit deals 18 (%.1f)" % (pool2 - _pool()))
	# Hit 3: blue telegraph, parried inside the window.
	await _wait(func() -> bool: return b.call(&"telegraph_kind") == &"parry", 60)
	u.check(
			b.call(&"telegraph_kind") == &"parry" and _cue_count(b, &"telegraph_parry") == 1,
			"hit 3 telegraphs blue (telegraph_parry once)"
	)
	await u.frames(3)
	var blue := _glow_color(b)
	u.data["blue_color"] = str(blue)
	u.check(_is_blue(blue), "blue glow colour %s" % str(blue))
	await u.screenshot("elite_blue")
	var windup := float(b.get("blue_windup"))
	await u.frames(maxi(0, int(windup * 60.0) - 3 - 10))
	intent.set(&"block", true)
	await _wait(func() -> bool: return _events_for(b).size() >= 3, 40)
	var ev3: Array = _events_for(b)
	u.check(
			ev3.size() >= 3 and ev3[2][0] == &"parried",
			"hit 3 parried (%s)" % [ev3[2][0] if ev3.size() >= 3 else "none"]
	)
	await u.frames(2)
	u.check(
			b.get("state") == &"stagger" and _clip(b) == "stagger",
			"parried elite staggers (%s / %s)" % [b.get("state"), _clip(b)]
	)
	u.check(
			bool(b.call(&"finisher_window_open")) and _cue_count(b, &"finisher_ready") >= 1,
			"parry opens finisher_ready"
	)
	u.check(bool(b.call(&"is_executable")), "elite executable in the window")
	intent.set(&"block", false)
	await u.frames(6)
	# F -> cinematic finisher.
	player.set(&"armor", 20.0)
	var cam_fp: Camera3D = player.get("camera")
	var view_model: Node3D = player.get("view_model")
	# A live swarm xeno joins at F: it must not attack during the shot and is shoved at the end.
	var bystander := _spawn(
			XENO,
			"Bystander",
			(player.global_position - home) + Vector3(2.6, 0, 0.8)
	)
	bystander.call(&"setup_swarm", player, false, Vector3.INF)
	var events_before := events.size()
	intent.set(&"melee", true)
	# First use of the stage in this run: measure the frame intervals around the F press.
	var t_prev := Time.get_ticks_usec()
	var worst_ms := 0.0
	for i in 2:
		await u.frames(1)
		var t_now := Time.get_ticks_usec()
		worst_ms = maxf(worst_ms, float(t_now - t_prev) / 1000.0)
		t_prev = t_now
	u.data["finisher_first_use_max_frame_ms"] = worst_ms
	u.check(worst_ms < 500.0, "first finisher frame interval under 500 ms (%.1f ms)" % worst_ms)
	u.check(
			player.get("execution_kind") == &"cinematic" and bool(player.get("locked")),
			"F starts the cinematic finisher"
	)
	var stage: Node = player.get("_execution_stage")
	u.check(
			stage != null and stage.scene_file_path == "res://game/v2/finisher/FinisherStage.tscn",
			"real FinisherStage instanced"
	)
	if stage == null:
		return
	u.check(bool(stage.get("active")), "stage active")
	var start_frame := Engine.get_physics_frames() - 2
	u.check(Engine.time_scale < 0.5, "time slows as the shot opens (%.2f)" % Engine.time_scale)
	# ~0.27 s: bars in, camera pulling out of the helmet toward the 45° rear-side shot.
	await u.frames(16)
	await u.screenshot("finisher_start")
	var stage_cam: Camera3D = stage.get_node("Camera")
	u.check(root.get_viewport().get_camera_3d() == stage_cam, "stage camera is current")
	u.check(not view_model.visible, "first-person view model hidden")
	u.check(
			float((stage.get_node("Letterbox/Top") as Control).anchor_bottom) > 0.02,
			"letterbox bars shown"
	)
	u.check(
			String(player.call(&"resolve_enemy_attack", b, 20.0, &"normal", &"xeno_brute"))
			== "immune",
			"player invulnerable during the finisher"
	)
	await _wait(func() -> bool: return int(stage.get("contacts")) >= 1, 60)
	await u.screenshot("finisher_contact")
	var marine_actor: Node3D = stage.get_node("Actor")
	u.check(marine_actor.visible, "full-body marine actor visible")
	var actor_anim: AnimationPlayer = stage.get_node("Actor/Marine/AnimationPlayer")
	var played_clip: StringName = actor_anim.current_animation
	var allowed_variants: Array = stage.get("finisher_variants")
	u.check(
			allowed_variants.has(played_clip)
			and played_clip == stage.call(&"selected_variant"),
			"actor plays a finisher variant (%s)" % played_clip
	)
	var cam_off: Vector3 = stage_cam.global_position - player.global_position
	var fwd: Vector3 = -player.global_basis.z
	var flat_off := Vector2(cam_off.x, cam_off.z)
	u.data["finisher_cam_offset"] = flat_off.length()
	u.check(
			flat_off.length() > 2.5 and Vector2(fwd.x, fwd.z).dot(flat_off) < 0.0,
			"third-person camera behind the marine (%.2f m)" % flat_off.length()
	)
	u.check(_clip(b) == "executed", "elite plays executed on contact (%s)" % _clip(b))
	u.check(bool(b.call(&"is_alive")), "stage itself deals no damage")
	await _wait(func() -> bool: return float(stage.get("elapsed")) >= 1.32, 80)
	await u.screenshot("finisher_end")
	var bystander_attacked := false
	var bystander_d0 := 0.0
	var guard: int = 0
	while bool(player.get("locked")) and guard < 120:
		bystander_d0 = bystander.global_position.distance_to(player.global_position)
		if bystander.get("state") in [&"windup", &"attack", &"lunge"]:
			bystander_attacked = true
		await u.frames(1)
		guard += 1
	for i in range(events_before, events.size()):
		if events[i][1] == bystander:
			bystander_attacked = true
	var stage_seconds := (
			float(Engine.get_physics_frames() - start_frame)
			/ float(Engine.physics_ticks_per_second)
	)
	u.data["finisher_seconds"] = stage_seconds
	u.check(
			stage_seconds > 1.4 and stage_seconds < 1.85,
			"finisher lasts about 1.6 s (%.2f)" % stage_seconds
	)
	u.check(not bystander_attacked, "other enemies do not attack during the finisher")
	u.check(
			not bool(player.get("locked")) and not bool(b.call(&"is_alive")),
			"elite dies, control returns"
	)
	u.check(
			is_equal_approx(float(player.get("armor")), float(player.get("max_armor"))),
			"armour refilled"
	)
	await u.frames(3)
	u.check(root.get_viewport().get_camera_3d() == cam_fp, "first-person camera restored")
	u.check(view_model.visible, "view model restored")
	u.check(stage == null or not is_instance_valid(stage), "stage freed")
	await u.frames(27)
	var bystander_d1: float = bystander.global_position.distance_to(player.global_position)
	u.data["bystander_shove"] = [bystander_d0, bystander_d1]
	u.check(
			bystander_d1 > bystander_d0 + 1.5,
			"nearby enemy shoved back (%.2f -> %.2f)" % [bystander_d0, bystander_d1]
	)
	await _clear_enemies()


## D47-ANIM: the real FinisherStage plays each Meshy execution variant on the HD 24-bone actor.
## D48-ANIM2 adds the re-cut heavy beats (sweep/hook) and enables the leap: the stage must cancel
## the leap's 1.54 m Hips root travel so the actor stays inside the fixed shot.
## Forces one variant per execution so coverage does not depend on the random bag order; the
## contact frame of each is captured for docs/execution/D47-ANIM and D48-ANIM2.
func _finisher_variants_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var level: Node = game.get("level")
	var stage_scene: PackedScene = load("res://game/v2/finisher/FinisherStage.tscn")
	var variants: Array[StringName] = [
		&"finisher_stomp", &"finisher_combo", &"finisher_hammer",
		&"finisher_sweep", &"finisher_hook", &"finisher_leap"
	]
	var seen: Array[StringName] = []
	var lengths: Dictionary = {}
	var leap_offset: float = 0.0
	var leap_compensated: bool = false
	var configured: Array = []
	for variant: StringName in variants:
		var victim := _spawn(XENO, "VariantVictim_%s" % String(variant), Vector3(0, 0, -2.2))
		victim.call(&"setup_swarm", player, false, Vector3.INF)
		await u.frames(4)
		_place_player()
		var stage: Node = stage_scene.instantiate()
		level.add_child(stage)
		if configured.is_empty():
			configured = stage.get("finisher_variants")
		stage.call(&"play", player, victim, variant)
		await u.frames(2)
		var actor_anim: AnimationPlayer = stage.get_node("Actor/Marine/AnimationPlayer")
		var started: StringName = stage.call(&"execution_clip_name")
		lengths[String(variant)] = snappedf(actor_anim.get_animation(variant).length, 0.001) if actor_anim.has_animation(variant) else -1.0
		var guard: int = 0
		while int(stage.get("contacts")) < 1 and guard < 120:
			await u.frames(1)
			guard += 1
		await u.screenshot("finisher_%s" % String(variant))
		var contacts := int(stage.get("contacts"))
		u.check(
				started == variant and stage.call(&"execution_clip_name") == variant
				and actor_anim.current_animation == variant and contacts >= 1,
				"%s plays on the HD actor (contacts %d)" % [variant, contacts]
		)
		if variant == &"finisher_leap":
			var state: Dictionary = stage.call(&"stage_state")
			leap_compensated = bool(state.get("root_compensation"))
			var root_off: Vector3 = state.get("root_offset", Vector3.ZERO)
			leap_offset = root_off.length()
		seen.append(stage.call(&"execution_clip_name"))
		guard = 0
		while bool(stage.get("active")) and guard < 180:
			await u.frames(1)
			guard += 1
		stage.queue_free()
		victim.queue_free()
		await u.frames(6)
	u.data["finisher_variant_lengths"] = lengths
	u.data["finisher_variants_seen"] = seen
	u.data["finisher_leap_offset"] = leap_offset
	u.check(
			configured.size() >= 6 and configured.has(&"finisher_leap"),
			"at least six finisher variants with leap enabled (%s)" % [configured]
	)
	u.check(
			leap_compensated and leap_offset > 0.6,
			"leap root travel is compensated inside the shot (%.2f m)" % leap_offset
	)
	u.check(
			seen.size() == variants.size() and seen == variants,
			"multiple executions cover every finisher variant (%s)" % [seen]
	)


## Red sweep: fan warning, red glow, block does nothing (30 damage + knockback).
func _sweep_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var b := _spawn(BRUTE, "SweepBrute", Vector3(0, 0, -1.8))
	await u.frames(2)
	_look_at(b, -0.3)
	b.call(&"setup_swarm", player, false, Vector3.INF)
	b.call(&"force_attack", &"sweep")
	await _wait(func() -> bool: return b.get("state") == &"sweep", 60)
	await u.frames(4)
	u.check(_cue_count(b, &"telegraph_unblockable") == 1, "sweep cue telegraph_unblockable")
	u.check(_is_red(_glow_color(b)), "sweep glow red %s" % str(_glow_color(b)))
	u.check(_clip(b) == "attack_sweep", "sweep plays attack_sweep (%s)" % _clip(b))
	var ws: Dictionary = (b.call(&"warning") as Node).call(&"warning_state")
	u.check(
			ws["visible"]
			and ws["shape"] == &"fan"
			and absf((ws["size"] as Vector2).x - 2.5) < 0.01,
			"red fan ground warning, radius 2.5"
	)
	await u.frames(14)
	await u.screenshot("sweep_warning")
	intent.set(&"block", true)
	var pool0 := _pool()
	var pos0: Vector3 = player.global_position
	await _wait(func() -> bool: return _events_for(b).size() >= 1, 60)
	var ev: Array = _events_for(b)
	u.check(
			ev.size() >= 1 and ev[0][0] == &"hit",
			"blocking the red sweep fails (%s)" % [ev[0][0] if ev.size() > 0 else "none"]
	)
	u.data["sweep_damage"] = pool0 - _pool()
	u.check(absf(pool0 - _pool() - 30.0) < 0.6, "sweep deals 30 (%.1f)" % (pool0 - _pool()))
	await u.frames(16)
	var pushed: float = Vector2(
			player.global_position.x - pos0.x,
			player.global_position.z - pos0.z
	).length()
	u.data["sweep_push"] = pushed
	u.check(pushed > 1.5, "sweep knocks the marine back (%.2f m)" % pushed)
	intent.set(&"block", false)
	await u.frames(4)
	u.check(not bool((b.call(&"warning") as Node3D).visible), "warning hidden after the swing")
	await _clear_enemies()


## Perfect dodge of the red sweep -> stagger + finisher_ready.
func _sweep_perfect_dodge_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var b := _spawn(BRUTE, "DodgeBrute", Vector3(0, 0, -1.8))
	await u.frames(2)
	_look_at(b)
	b.call(&"setup_swarm", player, false, Vector3.INF)
	b.call(&"force_attack", &"sweep")
	await _wait(func() -> bool: return b.get("state") == &"sweep", 60)
	var hit_frame := int((float(b.get("red_windup")) + 0.05) * 60.0)
	await u.frames(maxi(0, hit_frame - 6))
	var pool0 := _pool()
	intent.set(&"dodge", true)
	await _wait(func() -> bool: return _events_for(b).size() >= 1, 40)
	var ev: Array = _events_for(b)
	u.check(
			ev.size() >= 1 and ev[0][0] == &"perfect_dodge",
			"sweep perfect-dodged (%s)" % [ev[0][0] if ev.size() > 0 else "none"]
	)
	u.check(is_equal_approx(pool0, _pool()), "dodged sweep deals 0")
	await u.frames(2)
	u.check(
			b.get("state") == &"stagger" and bool(b.call(&"finisher_window_open")),
			"perfect dodge staggers and opens the finisher"
	)
	await _settle()
	await _clear_enemies()


## Red charge: straight 8 m line warning, 35 damage on contact; a marine off the line is missed.
func _charge_check() -> void:
	for off_line in [false, true]:
		await _settle()
		_place_player()
		await u.frames(10)
		var b := _spawn(BRUTE, "ChargeBrute%d" % int(off_line), Vector3(0, 0, -6.5))
		await u.frames(2)
		_look_at(b)
		b.call(&"setup_swarm", player, false, Vector3.INF)
		b.call(&"force_attack", &"charge")
		await _wait(func() -> bool: return b.get("state") == &"charge_windup", 60)
		await u.frames(3)
		var ws: Dictionary = (b.call(&"warning") as Node).call(&"warning_state")
		if not off_line:
			u.check(
					_cue_count(b, &"telegraph_unblockable") == 1 and _is_red(_glow_color(b)),
					"charge telegraphs red"
			)
			u.check(
					ws["visible"]
					and ws["shape"] == &"line"
					and absf((ws["size"] as Vector2).y - 8.0) < 0.01,
					"red 8 m line ground warning"
			)
		await _wait(func() -> bool: return b.get("state") == &"charge", 80)
		var from: Vector3 = b.global_position
		var dir: Vector3 = b.get("_charge_dir")
		if off_line:
			player.global_position = home + Vector3(dir.z, 0, -dir.x) * 3.0
		var pool0 := _pool()
		await u.frames(8)
		if not off_line:
			u.check(
					_clip(b) == "attack_charge" and _is_red(_glow_color(b)),
					"charge run plays attack_charge with the red glow"
			)
			await u.screenshot("charge")
		await _wait(func() -> bool: return b.get("state") != &"charge", 90)
		var travelled: Vector3 = b.global_position - from
		travelled.y = 0.0
		var lateral := absf(travelled.dot(Vector3(dir.z, 0, -dir.x)))
		var ev: Array = _events_for(b)
		if off_line:
			u.data["charge_off_line"] = [travelled.length(), lateral]
			u.check(
					ev.is_empty() and is_equal_approx(pool0, _pool()),
					"charge misses a marine 3 m off the line"
			)
			u.check(
					travelled.length() > 6.5 and lateral < 0.3,
					"charge runs straight about 8 m (%.2f, lateral %.2f)"
					% [travelled.length(), lateral]
			)
		else:
			u.data["charge_damage"] = pool0 - _pool()
			u.check(
					ev.size() >= 1 and ev[0][0] == &"hit" and absf(pool0 - _pool() - 35.0) < 0.6,
					"charge hits for 35 (%.1f)" % (pool0 - _pool())
			)
			u.check(lateral < 0.3, "charge stays on its line (lateral %.2f)" % lateral)
		await _clear_enemies()


## <= 15 % health: stagger and a 3 s finisher window, announced by finisher_ready.
func _low_health_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var b := _spawn(BRUTE, "LowBrute", Vector3(0, 0, -4.0))
	await u.frames(3)
	_hit(b, 515.0)
	await u.frames(2)
	var hp := float(b.get("health"))
	u.data["low_health_hp"] = hp
	u.check(hp > 0.0 and hp <= 90.0, "elite at <= 15 %% health (%.1f)" % hp)
	u.check(
			bool(b.call(&"finisher_window_open")) and _cue_count(b, &"finisher_ready") >= 1,
			"low health opens finisher_ready"
	)
	await u.frames(150)
	u.check(bool(b.call(&"is_executable")), "still executable after 2.5 s")
	await u.frames(50)
	u.check(not bool(b.call(&"is_executable")), "window closes after about 3 s")
	await _clear_enemies()


## The real chainsword swing (F) damages but never pushes the elite.
func _chainsword_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var b := _spawn(BRUTE, "SawBrute", Vector3(0, 0, -1.9))
	await u.frames(3)
	_look_at(b, -0.1)
	var hp0 := float(b.get("health"))
	intent.set(&"melee", true)
	await _wait(func() -> bool: return float(b.get("health")) < hp0, 40)
	# Measured from the hit frame (before it the brute may step back to keep its distance).
	var pos0: Vector3 = b.global_position
	u.check(
			float(b.get("health")) < hp0,
			"chainsword swing hits the elite (%.0f -> %.0f)" % [hp0, float(b.get("health"))]
	)
	await u.frames(12)
	var moved: float = Vector2(b.global_position.x - pos0.x, b.global_position.z - pos0.z).length()
	u.data["chainsword_push"] = moved
	u.check(moved < 0.15, "elite not pushed by the chainsword (%.2f m)" % moved)
	u.check(b.get("state") == &"stagger", "elite only staggers")
	await _clear_enemies()


## Boss: 1.25x model, red back stripes, 1800 health, red slam with a 4 m circle warning.
func _boss_check() -> void:
	await _settle()
	_place_player()
	await u.frames(10)
	var b := _spawn(BOSS, "Boss", Vector3(0, 0, -3.0))
	await u.frames(3)
	_look_at(b, 0.05)
	u.check(
			is_equal_approx(float(b.get("health")), 1800.0) and bool(b.get("boss")),
			"boss health 1800"
	)
	var model: Node3D = b.get_node("Model")
	u.check(is_equal_approx(model.scale.x, 1.25), "boss model scaled 1.25")
	var height := _model_height(b)
	u.data["boss_height"] = height
	u.data["boss_to_elite"] = height / maxf(float(u.data.get("elite_height", 1.0)), 0.01)
	u.check(
			absf(height / maxf(float(u.data.get("elite_height", 1.0)), 0.01) - 1.25) < 0.02,
			"boss 1.25x the elite height (head bone %.2f)" % height
	)
	u.check(bool(b.call(&"has_armor_stripes")), "boss carries the red back stripes")
	u.check(b.call(&"finisher_kind") == &"cinematic", "boss finisher is cinematic")
	b.call(&"setup_swarm", player, false, Vector3.INF)
	b.call(&"force_attack", &"slam")
	await _wait(func() -> bool: return b.get("state") == &"slam", 60)
	await u.frames(20)
	var ws: Dictionary = (b.call(&"warning") as Node).call(&"warning_state")
	u.check(
			_cue_count(b, &"telegraph_unblockable") == 1 and _is_red(_glow_color(b)),
			"slam telegraphs red"
	)
	u.check(
			ws["visible"]
			and ws["shape"] == &"circle"
			and absf((ws["size"] as Vector2).x - 4.0) < 0.01,
			"red 4 m circle ground warning"
	)
	u.check(_clip(b) == "attack_slam", "slam plays attack_slam (%s)" % _clip(b))
	await u.screenshot("boss_slam")
	var pool0 := _pool()
	await _wait(func() -> bool: return _events_for(b).size() >= 1, 60)
	var ev: Array = _events_for(b)
	u.check(
			ev.size() >= 1 and ev[0][0] == &"hit" and pool0 - _pool() > 30.0,
			"slam hits inside the circle (%.1f)" % (pool0 - _pool())
	)
	# Back view for the stripes.
	await _settle()
	b.set_physics_process(false)
	b.rotation.y = 0.0
	_place_player(home + Vector3(0.6, 0, 1.5))
	_look_at(b, 0.1)
	await u.frames(4)
	await u.screenshot("boss_back")
	await _clear_enemies()
