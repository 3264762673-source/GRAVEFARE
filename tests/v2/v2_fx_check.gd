extends SceneTree
## D40-FX check (docs/execution/D40-FX.md; design_v2.md 16.2, 16.5, 17, 18.4). Drives real enemies
## and the marine's block / dodge / melee intents in M1 (V2Hall) and checks that every defence /
## finisher / monster cue reaches the DefenceFX handlers, spawns its presentation nodes, cleans
## them up, restores time scale and the HUD, and leaves nothing behind while paused.
## Run rendered: engine-cli check run --project <game> --script <game>/tests/v2/v2_fx_check.gd
## Prints V2_FX_RESULT checks=N failures=M and saves screenshots to the check output dir.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const BRUTE := "res://game/v2/enemies/XenoBrute.tscn"
const BOSS := "res://game/v2/enemies/XenoBruteBoss.tscn"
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
var fx: Node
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
	bus.connect(&"enemy_cue", func(e: Node3D, cue: StringName) -> void: cues.append([e, cue, Engine.get_physics_frames()]))
	bus.connect(&"explosion", func(p: Vector3, r: float) -> void: explosions.append([p, r, Engine.get_physics_frames()]))
	player.connect(&"defence_event", func(r: StringName, a: Node3D) -> void: events.append([r, a, Engine.get_physics_frames()]))
	player.set(&"defence_enabled", true)
	player.call(&"set_input_owner", &"script")
	fx = root.get_tree().get_first_node_in_group(&"v2_defence_fx")
	await u.frames(4)

	await _wiring_check()
	await _prewarm_check()
	await _telegraph_check()
	await _parry_check()
	await _block_check()
	await _perfect_dodge_check()
	await _vulnerable_check()
	await _glory_check()
	await _cinematic_check()
	await _boss_check()
	await _monster_fx_check()
	await _zeal_check()
	await _pause_check()
	await _settle()
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0 at the end")
	u.check(fx != null and int(fx.call(&"live_count")) == 0, "no D40-FX node left at the end (%d)" % (int(fx.call(&"live_count")) if fx != null else -1))
	u.finish("V2_FX_RESULT")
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


# ---------- fx helpers ----------


func _handled(event: StringName) -> int:
	return int((fx.get("handled") as Dictionary).get(event, 0))


func _live_named(prefix: String) -> int:
	var n: int = 0
	for node: Variant in (fx.get("live") as Array):
		if is_instance_valid(node) and String((node as Node).name).begins_with(prefix):
			n += 1
	return n


func _live_scene(file: String) -> int:
	var n: int = 0
	for node: Variant in (fx.get("live") as Array):
		if is_instance_valid(node) and (node as Node).scene_file_path.ends_with(file):
			n += 1
	return n


func _wait_cleanup(limit: int = 120) -> void:
	await _wait(func() -> bool: return int(fx.call(&"live_count")) == 0, limit)


func _biter(node_name: String, dist: float = 1.4) -> Node3D:
	var x := _spawn(XENO, node_name, Vector3(0, 0, -dist))
	_look_at(x, -0.15)
	return x


# ---------- scenarios ----------


func _wiring_check() -> void:
	u.check(fx != null, "DefenceFX is under EffectsDirector (group v2_defence_fx)")
	var director: Node = root.get_tree().get_first_node_in_group(&"effects_director")
	for event: StringName in [&"enemy_cue", &"execution_started", &"execution_finished", &"enemy_state_changed"]:
		u.check(int(director.call(&"handler_count", event)) >= 1, "handler registered for %s" % event)


func _prewarm_check() -> void:
	_place_player()
	var xf: Transform3D = (player.get("camera") as Camera3D).global_transform
	xf.origin += -xf.basis.z * 3.0
	# The intro shot (and the menu-period prewarm) may already have called prewarm_at, so count the
	# calls made by this scenario rather than the absolute total.
	var before := _handled(&"prewarm")
	var t0 := Time.get_ticks_usec()
	await fx.call(&"prewarm_at", xf, 3)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	u.data["prewarm_ms"] = ms
	u.data["prewarm_calls_before"] = before
	u.check(_handled(&"prewarm") - before == 1, "prewarm_at draws every effect scene once (%.1f ms)" % ms)
	await u.frames(4)
	u.check(int(fx.call(&"live_count")) == 0, "prewarm leaves nothing behind")


func _telegraph_check() -> void:
	_place_player()
	await u.frames(4)
	var x := _biter("FlareBiter", 1.5)
	x.call(&"set_charger", true)
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _wait(func() -> bool: return _handled(&"telegraph_parry") > 0, 120)
	u.check(_handled(&"telegraph_parry") >= 1, "telegraph_parry reaches DefenceFX")
	u.check(_handled(&"flare_blue") >= 1, "blue claw flare spawned")
	await u.frames(1)
	if shots:
		u.data["shot_telegraph_blue"] = await u.screenshot("telegraph_blue")
	intent.set(&"dodge", true)
	await u.frames(2)
	intent.set(&"dodge", false)
	await _clear_enemies()
	await _settle()
	# Red: elite sweep with its ground fan.
	_place_player()
	await u.frames(4)
	var b := _spawn(BRUTE, "FlareBrute", Vector3(0, 0, -2.0))
	_look_at(b, -0.25)
	b.call(&"setup_swarm", player, false, Vector3.INF)
	b.call(&"force_attack", &"sweep")
	var red0 := _handled(&"telegraph_unblockable")
	await _wait(func() -> bool: return _handled(&"telegraph_unblockable") > red0, 180)
	u.check(_handled(&"telegraph_unblockable") > red0, "telegraph_unblockable reaches DefenceFX")
	u.check(_handled(&"flare_red") >= 1, "red flare spawned")
	await u.frames(8)
	if shots:
		u.data["shot_telegraph_red"] = await u.screenshot("telegraph_red_warning")
	intent.set(&"dodge", true)
	await u.frames(2)
	intent.set(&"dodge", false)
	await u.frames(40)
	await _clear_enemies()
	await _settle()
	await _wait_cleanup()
	u.check(int(fx.call(&"live_count")) == 0, "telegraph flares clean up")


func _parry_check() -> void:
	_place_player()
	await u.frames(4)
	var x := _biter("ParryBiter")
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _wait(func() -> bool: return x.get("state") == &"windup", 120)
	await u.frames(8)
	var t0 := Time.get_ticks_usec()
	intent.set(&"block", true)
	var start := Engine.get_physics_frames()
	await _wait(func() -> bool: return _events_since(start).size() > 0, 40)
	u.data["first_parry_frame_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	u.check(_first_result(start) == &"parried", "parry happens (%s)" % _first_result(start))
	u.check(_handled(&"parried") >= 1 and _live_scene("ParryBurst.tscn") >= 1, "parry spawns the ParryBurst")
	if shots:
		u.data["shot_parry"] = await u.screenshot("parry_burst")
	var burst: Node = null
	for node: Variant in (fx.get("live") as Array):
		if is_instance_valid(node) and (node as Node).scene_file_path.ends_with("ParryBurst.tscn"):
			burst = node
	u.check(burst != null and burst.get("variant") == &"parried", "parry burst uses the parried variant")
	intent.set(&"block", false)
	await _settle()
	await _wait_cleanup()
	u.check(_live_scene("ParryBurst.tscn") == 0, "parry burst frees itself")
	await _clear_enemies()


func _block_check() -> void:
	_place_player()
	intent.set(&"block", true)
	await u.frames(30)
	var x := _biter("BlockBiter")
	x.call(&"setup_swarm", player, false, Vector3.INF)
	var start := Engine.get_physics_frames()
	await _wait(func() -> bool: return _events_since(start).size() > 0, 120)
	u.check(_first_result(start) == &"blocked", "plain block happens (%s)" % _first_result(start))
	var burst: Node = null
	for node: Variant in (fx.get("live") as Array):
		if is_instance_valid(node) and (node as Node).scene_file_path.ends_with("ParryBurst.tscn"):
			burst = node
	u.check(burst != null and burst.get("variant") == &"blocked", "block spawns the smaller blocked variant")
	if shots:
		u.data["shot_block"] = await u.screenshot("block_spark")
	intent.set(&"block", false)
	await u.frames(4)
	# Vulnerable yellow flicker right after the block.
	u.check(bool(x.call(&"is_vulnerable")), "blocked biter is vulnerable")
	if shots:
		_look_at(x, -0.2)
		await u.frames(6)
		u.data["shot_vulnerable"] = await u.screenshot("vulnerable_yellow")
	await _clear_enemies()
	await _settle()
	await _wait_cleanup()


func _perfect_dodge_check() -> void:
	_place_player()
	await u.frames(4)
	var x := _biter("DodgeBiter", 1.4)
	x.call(&"set_charger", true)
	x.call(&"setup_swarm", player, false, Vector3.INF)
	await _wait(func() -> bool: return x.get("state") == &"windup", 120)
	var windup: float = float(x.get("windup_time"))
	await u.frames(maxi(0, int(windup * 60.0) - 6))
	var start := Engine.get_physics_frames()
	intent.set(&"dodge", true)
	await u.frames(2)
	intent.set(&"dodge", false)
	await _wait(func() -> bool: return _events_since(start).size() > 0, 40)
	var r := _first_result(start)
	u.check(r == &"perfect_dodge", "perfect dodge happens (%s)" % r)
	var edge: CanvasItem = fx.get("dodge_edge")
	u.check(edge.visible, "cyan edge afterimage shows during the slow motion")
	if shots:
		await u.frames(2)
		u.data["shot_dodge"] = await u.screenshot("perfect_dodge_edge")
	await _settle(30)
	u.check(is_equal_approx(Engine.time_scale, 1.0), "time scale back to 1.0 after the perfect dodge")
	u.check(not edge.visible, "edge afterimage fades out after the slow motion")
	await _clear_enemies()


func _vulnerable_check() -> void:
	_place_player()
	var x := _spawn(DRILL_XENO, "VulnDrill", Vector3(0, 0, -3.0))
	await u.frames(3)
	x.call(&"make_vulnerable", 1.0)
	await u.frames(2)
	var glow: Node = x.get_node_or_null("TelegraphGlow")
	u.check(glow != null and bool((glow.call(&"glow_state") as Dictionary).get("vulnerable")), "vulnerable yellow flicker (TelegraphGlow) is on")
	await u.frames(80)
	u.check(glow != null and not bool((glow.call(&"glow_state") as Dictionary).get("vulnerable")), "vulnerable flicker ends")
	await _clear_enemies()


func _glory_check() -> void:
	_place_player()
	var x := _spawn(DRILL_XENO, "GloryDrill", Vector3(0, 0, -1.8))
	await u.frames(3)
	x.call(&"open_finisher_window", 2.0)
	_look_at(x, -0.2)
	await u.frames(2)
	var t0 := Time.get_ticks_usec()
	intent.set(&"melee", true)
	await u.frames(1)
	u.data["first_glory_frame_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	intent.set(&"melee", false)
	u.check(player.get("execution_kind") == &"glory", "glory kill starts (%s)" % player.get("execution_kind"))
	await _wait(func() -> bool: return _handled(&"glory_contact") > 0, 120)
	u.check(_handled(&"glory_contact") >= 1 and _live_scene("GloryMist.tscn") >= 1, "glory contact spawns the blood mist")
	if shots:
		await u.frames(3)
		u.data["shot_glory"] = await u.screenshot("glory_mist")
	await _settle(10)
	await _wait_cleanup(150)
	u.check(_live_scene("GloryMist.tscn") == 0, "glory mist frees itself")
	await _clear_enemies()


func _cinematic_check() -> void:
	_place_player()
	await u.frames(4)
	var b := _spawn(BRUTE, "CineBrute", Vector3(0, 0, -2.2))
	await u.frames(3)
	_hit(b, 515.0)
	await u.frames(2)
	_look_at(b, -0.2)
	var hud: CanvasLayer = game.get_node("HudLayer")
	u.check(hud.visible, "HUD visible before the finisher")
	var t0 := Time.get_ticks_usec()
	intent.set(&"melee", true)
	await u.frames(1)
	u.data["first_cinematic_frame_ms"] = float(Time.get_ticks_usec() - t0) / 1000.0
	intent.set(&"melee", false)
	await u.frames(2)
	u.check(player.get("execution_kind") == &"cinematic", "cinematic finisher starts (%s)" % player.get("execution_kind"))
	u.check(not hud.visible and bool(fx.call(&"hud_hidden")), "V2 HUD hidden during the cinematic")
	var stage: Node = player.get("_execution_stage")
	u.check(stage != null and stage.get_node_or_null("D40FxFinisherFill") != null, "finisher fill light added to the stage")
	await _wait(func() -> bool: return stage == null or not is_instance_valid(stage) or int(stage.get("contacts")) >= 1, 240)
	await u.frames(1)
	u.check(_handled(&"cinematic_contact") >= 1, "finisher contact: spark replaced by ParryBurst + blood mist")
	if shots:
		u.data["shot_cinematic"] = await u.screenshot("finisher_contact")
	await _wait(func() -> bool: return player.get("execution_kind") == &"none", 600)
	await u.frames(4)
	u.check(hud.visible and not bool(fx.call(&"hud_hidden")), "HUD restored after the cinematic")
	await _settle()
	await _clear_enemies()


func _boss_check() -> void:
	_place_player()
	await u.frames(4)
	var b := _spawn(BOSS, "FxBoss", Vector3(0, 0, -9.0))
	await u.frames(3)
	var glow: Node = b.get_node_or_null("D40BossBackGlow")
	u.check(glow != null, "boss gets the back glow")
	if shots and glow != null:
		b.rotation.y += PI
		await u.frames(3)
		_look_at(b, -0.05)
		await u.frames(2)
		u.data["shot_boss_back"] = await u.screenshot("boss_back_glow")
	_hit(b, 99999.0)
	await u.frames(3)
	u.check(glow == null or not is_instance_valid(glow) or not (glow as Node3D).is_visible_in_tree(), "boss glow gone with the boss")
	await _clear_enemies()
	await _settle()


func _monster_fx_check() -> void:
	# Acid splash on the marine.
	_place_player()
	var s := _spawn(SPITTER, "FxSpitter", Vector3(0, 0, -11.0))
	s.call(&"_notice", player)
	_look_at(s, 0.0)
	var a0 := _handled(&"acid_splash")
	await _wait(func() -> bool: return _handled(&"acid_splash") > a0, 300)
	u.check(_handled(&"acid_splash") > a0, "acid hit spawns the acid splash")
	await _clear_enemies()
	await _settle()
	# Bloater swell glow on Core + red ground circle.
	_place_player()
	var bl := _spawn(BLOATER, "FxBloater", Vector3(0, 0, -2.0))
	bl.call(&"_notice", player)
	_look_at(bl, -0.3)
	await u.frames(2)
	bl.call(&"start_swell")
	await u.frames(20)
	var core: Node = bl.find_child("Core", true, false)
	var on_core := false
	if core != null:
		for child in core.get_children():
			on_core = on_core or child.scene_file_path.ends_with("BloaterCoreGlow.tscn")
	u.check(on_core, "swell glow attached under the Core marker")
	u.check(_live_scene("XenoBruteWarning.tscn") >= 1, "swell shows the red blast-radius circle")
	if shots:
		u.data["shot_bloater"] = await u.screenshot("bloater_swell_fx")
	intent.set(&"dodge", true)
	await u.frames(2)
	intent.set(&"dodge", false)
	await u.frames(60)
	await _clear_enemies()
	await _settle()
	# Winged dive streak.
	_place_player()
	var w := _spawn(WINGED, "FxWinged", Vector3(0, 2.5, -6.0))
	w.call(&"setup_swarm", player, false, Vector3.INF)
	await u.frames(10)
	w.call(&"force_next_dive", &"parry")
	var d0 := _handled(&"winged_dive")
	await _wait(func() -> bool: return _handled(&"winged_dive") > d0, 300)
	u.check(_handled(&"winged_dive") > d0, "winged dive spawns the streak")
	intent.set(&"block", true)
	await u.frames(30)
	intent.set(&"block", false)
	await _clear_enemies()
	await _settle()
	await _wait_cleanup(150)
	u.check(int(fx.call(&"live_count")) == 0, "monster effects clean up (%d)" % int(fx.call(&"live_count")))


func _zeal_check() -> void:
	if not player.has_signal(&"zeal_active_changed"):
		return
	var edge: CanvasItem = fx.get("zeal_edge")
	player.emit_signal(&"zeal_active_changed", true)
	await u.frames(2)
	u.check(edge.visible and _handled(&"zeal_start") >= 1, "zeal start shows the red screen edge")
	player.emit_signal(&"zeal_active_changed", false)
	await u.frames(2)
	u.check(not edge.visible, "zeal end hides the edge")


func _pause_check() -> void:
	_place_player()
	var x := _spawn(DRILL_XENO, "PauseDrill", Vector3(0, 0, -3.0))
	await u.frames(3)
	paused = true
	var burst: Node3D = fx.call(&"burst_at", x.global_position + Vector3.UP, &"blocked")
	var age0: float = float(burst.get("_age")) if burst != null else -1.0
	for i in 20:
		await process_frame
	var age1: float = float(burst.get("_age")) if burst != null and is_instance_valid(burst) else -1.0
	u.check(burst != null and is_equal_approx(age0, age1), "effects do not advance while paused")
	paused = false
	await _wait_cleanup(120)
	u.check(int(fx.call(&"live_count")) == 0, "paused effect cleans up after resume")
	await _clear_enemies()
