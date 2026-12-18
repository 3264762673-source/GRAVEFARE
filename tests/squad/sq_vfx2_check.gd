extends SceneTree
## SQ-VFX2 check (rendered; do not pass --headless): monster hit / death feedback and hit effects.
##
## Part A (controlled, tests/squad/SqEnemyTest.tscn + SquadHitFx.tscn): toon hit-flash curve and
##   `feel.flash_ms` live change, non-toon fallback, stepped death dissolve per size class (visible
##   while dissolving, monotonic, hidden then freed, collision off at once), colossus large death
##   (shock ring + coins + shake), short flinch while moving with a 0.35 s replay gap, wind-up not
##   interrupted, stagger lean and return, wind-up glow rising and reset, four class hit colours,
##   streak direction, crit number style, boss strip segment drop, budgets / low quality, skill
##   three-stage (charge -> impact -> dissipate) and screenshots.
##   Toon materials: SQ-LOOK is not merged here, so the check gives the tested enemies toon_body
##   materials itself (material_override from each surface's albedo), as the card requires.
## Part C (real map 1): menu -> 英雄小队 -> 开始清理, a pilot that writes only the player's
##   HeroIntent fights; live captures of hits / dissolve / wind-up / skill and frame timing with
##   ~30 enemies plus a hit burst.
##
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_vfx2_check.gd --label sq-vfx2 --realtime
## Prints SQ_VFX2_RESULT checks=N failures=M and writes result.json to $CHECK_OUT.

const FX_SCENE := "res://effects/squad/hit/SquadHitFx.tscn"
const SKILL_SCENE := "res://effects/squad/skills/SquadSkillFx.tscn"
const TEST_SCENE := "res://tests/squad/SqEnemyTest.tscn"
const TOON_SHADER := "res://effects/squad/toon/toon_body.gdshader"
const E := "res://game/squad/enemies/"
const STEP := 1.0 / 60.0
const TURN_RATE := 540.0
const FIGHT_RANGE := 40.0

var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []
var _out: String = OS.get_environment("CHECK_OUT")
var _args: PackedStringArray = OS.get_cmdline_user_args()

var _scene: Node3D
var _actors: Node3D
var _cam: Camera3D
var _fx: Variant = null
var _skill: Node
var _rules: Script
var _toon: Shader
var _toon_cache: Dictionary = {}

# Part C
var _squad: Node = null
var _hero: CharacterBody3D = null
var _camera: Camera3D = null
var _pilot_on: bool = false
var _target: Node3D = null
var _retarget: float = 0.0
var _taken: Dictionary = {}
var _live: Array[String] = []
var _watch: bool = false
var _last_us: int = 0
var _gaps: Array[float] = []
var _combat: Node = null
var _events: Node = null


func _initialize() -> void:
	if _out.is_empty():
		_out = "res://docs/execution/SQ-VFX2/shots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		print("  FAIL: ", label)


func _frames(count: int) -> void:
	for i: int in count:
		await process_frame


func _seconds(s: float) -> void:
	var until: int = Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame


func _rendered() -> bool:
	return DisplayServer.get_name() != "headless"


func _shot(shot_name: String) -> void:
	if not _rendered():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(shot_name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _process(_delta: float) -> bool:
	if _watch:
		var now: int = Time.get_ticks_usec()
		if _last_us > 0:
			_gaps.append(float(now - _last_us) / 1000.0)
		_last_us = now
	return false


func _run() -> void:
	_rules = load("res://game/core/combat_rules.gd")
	_toon = load(TOON_SHADER) as Shader
	await _part_a()
	if _rendered() and not "no-game" in _args:
		await _part_c()
	_finish()


# ------------------------------------------------------------------ helpers

func _spawn(scene_name: String, pos: Vector3, props: Dictionary = {}) -> Node3D:
	var node: Node3D = (load(E + scene_name + ".tscn") as PackedScene).instantiate() as Node3D
	for key: String in props:
		node.set(key, props[key])
	_actors.add_child(node)
	node.global_position = pos
	return node


func _hero_at(pos: Vector3) -> Node3D:
	var hero: Node3D = (load("res://tests/squad/TestHero.tscn") as PackedScene).instantiate() as Node3D
	_actors.add_child(hero)
	hero.global_position = pos
	return hero


func _clear_actors() -> void:
	for child: Node in _actors.get_children():
		child.queue_free()
	_fx.clear()
	await _frames(3)


## Stand-in for SQ-LOOK: every mesh under `node` renders with toon_body built from its albedo.
func _apply_toon(node: Node) -> int:
	var count: int = 0
	for n: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh == null or String(mi.name).begins_with("TelegraphGlow"):
			continue
		if SquadToonFx.uses_toon(mi):
			count += 1 # Already toon (SQ-LOOK materials after its merge).
			continue
		var src: Material = mi.get_active_material(0)
		var mat: ShaderMaterial = _toon_cache.get(src, null) as ShaderMaterial
		if mat == null:
			mat = ShaderMaterial.new()
			mat.shader = _toon
			var std: BaseMaterial3D = src as BaseMaterial3D
			if std != null:
				if std.albedo_texture != null:
					mat.set_shader_parameter(&"albedo_texture", std.albedo_texture)
				mat.set_shader_parameter(&"albedo_tint", std.albedo_color)
			if src != null:
				_toon_cache[src] = mat
		mi.material_override = mat
		count += 1
	return count


func _hit(target: Node3D, damage: float, weapon: StringName, tier: int = HitInfo.TIER_LIGHT,
		dir: Vector3 = Vector3(0, 0, -1), weak: bool = false) -> HitInfo:
	var info := HitInfo.new()
	info.target = target
	info.damage = damage
	info.position = target.call(&"aim_point") as Vector3 if target.has_method(&"aim_point") else target.global_position + Vector3.UP
	info.direction = dir
	info.normal = -dir
	info.weapon_id = weapon
	info.tier = tier
	info.is_weakpoint = weak
	return info


## Real damage path (CombatRules.resolve emits hit_landed / enemy_killed on the real buses).
func _strike(target: Node3D, damage: float, weapon: StringName = &"root_slash", tier: int = HitInfo.TIER_LIGHT) -> HitInfo:
	var info: HitInfo = _hit(target, damage, weapon, tier)
	info.attacker = null
	_rules.call(&"resolve", info)
	return info


func _look_at_enemy(e: Node3D, dist: float = 3.6, height: float = 1.2) -> void:
	var center: Vector3 = e.call(&"aim_point") as Vector3
	_cam.global_position = center + Vector3(0.8, height * 0.35, dist)
	_cam.look_at(center)


func _luma_around(point: Vector3, half: int = 24) -> float:
	if not _rendered():
		return 0.0
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var px: Vector2 = _cam.unproject_position(point)
	var total: float = 0.0
	var n: int = 0
	for y: int in range(int(px.y) - half, int(px.y) + half, 3):
		for x: int in range(int(px.x) - half, int(px.x) + half, 3):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			total += img.get_pixel(x, y).get_luminance()
			n += 1
	return total / maxf(1.0, float(n))


# ------------------------------------------------------------------ Part A

func _part_a() -> void:
	_scene = (load(TEST_SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(_scene)
	current_scene = _scene
	_actors = _scene.get_node("Actors") as Node3D
	_cam = _scene.get_node("Camera3D") as Camera3D
	_fx = (load(FX_SCENE) as PackedScene).instantiate()
	_scene.add_child(_fx)
	_skill = (load(SKILL_SCENE) as PackedScene).instantiate()
	_scene.add_child(_skill)
	await _frames(4)
	_check(_fx != null and _fx.hit_ring_scene != null and _fx.screen_shock_scene != null, "SquadHitFx carries the SQ-VFX2 scenes")
	await _check_flash()
	await _check_fallback()
	await _check_dissolve()
	await _check_large_death()
	await _check_reactions()
	await _check_windup()
	await _check_hit_fx()
	await _check_boss_strip()
	await _check_budget()
	await _check_skills()
	await _clear_actors()
	_scene.queue_free()
	_scene = null
	await _frames(3)


func _check_flash() -> void:
	var imp: Node3D = _spawn("Imp", Vector3(0, 0, 0))
	await _frames(2)
	imp.process_mode = Node.PROCESS_MODE_DISABLED
	imp.rotation.y = PI - 0.4
	var meshes: int = _apply_toon(imp)
	_check(meshes > 0, "test imp wears toon_body (%d meshes)" % meshes)
	_look_at_enemy(imp)
	# Let the toon shader compile / exposure settle before the reference sample.
	await _frames(30)
	var center: Vector3 = imp.call(&"aim_point") as Vector3
	var before: float = await _luma_around(center)
	await _shot("flash_before")
	var info: HitInfo = _hit(imp, 5.0, &"root_slash", HitInfo.TIER_HEAVY)
	_fx.spawn_hit(info)
	var body: SquadBodyFx = imp.get_node_or_null(^"SquadBodyFx") as SquadBodyFx
	_check(body != null and body.toon, "hit creates SquadBodyFx on the toon path")
	var mi: MeshInstance3D = SquadToonFx.toon_meshes(imp)[0]
	_check(float(mi.get_instance_shader_parameter(&"hit_flash")) > 0.3, "instance parameter hit_flash set on the mesh")
	await _frames(1)
	var peak_luma: float = await _luma_around(center)
	var peak: float = body.flash_value if body != null else 0.0
	await _shot("flash_peak")
	_data["flash_luma"] = {"before": snappedf(before, 0.001), "peak": snappedf(peak_luma, 0.001)}
	_check(not _rendered() or peak_luma > before + 0.05, "peak flash frame is brighter (%.3f -> %.3f)" % [before, peak_luma])
	_check(peak > 0.5, "hit_flash is high right after the hit (%.2f)" % peak)
	_check(is_equal_approx(_fx.last_flash_seconds, 0.08), "heavy hit flash = feel.flash_ms 80 ms (%.3f)" % _fx.last_flash_seconds)
	await _seconds(0.11)
	_check(body != null and body.flash_value == 0.0 and float(mi.get_instance_shader_parameter(&"hit_flash")) == 0.0,
		"hit_flash back to 0 after feel.flash_ms")
	# Ratio per hit class (§2.3: light 50 / heavy 80 / kill 100 / boss 120 ms).
	_fx.spawn_hit(_hit(imp, 1.0, &"root_slash", HitInfo.TIER_LIGHT))
	_check(is_equal_approx(_fx.last_flash_seconds, 0.05), "light hit flash 50 ms (%.3f)" % _fx.last_flash_seconds)
	var kill_info: HitInfo = _hit(imp, 1.0, &"root_slash", HitInfo.TIER_KILL)
	kill_info.killed = true
	_check(is_equal_approx(_fx.flash_seconds_for(kill_info), 0.1), "kill flash 100 ms")
	# Live change of feel.flash_ms through GameTuning.
	var tuning: Node = root.get_node_or_null(^"GameTuning")
	_check(tuning != null, "GameTuning autoload present")
	if tuning != null:
		var table: Dictionary = (load("res://tuning/gameplay.json") as JSON).data.duplicate(true)
		var original: Dictionary = table.duplicate(true)
		for f: Dictionary in table["fields"]:
			if f["key"] == "feel.flash_ms":
				f["value"] = 160.0
		tuning.call(&"_accept", table, "sq-vfx2-test", false)
		await _seconds(0.1)
		_fx.spawn_hit(_hit(imp, 5.0, &"root_slash", HitInfo.TIER_HEAVY))
		_check(is_equal_approx(_fx.last_flash_seconds, 0.16), "feel.flash_ms 160 takes effect live (%.3f)" % _fx.last_flash_seconds)
		var states: Dictionary = tuning.get(&"_states")
		_check(str(states.get(&"feel.flash_ms", "")) == "applied", "feel.flash_ms reported applied (%s)" % str(states.get(&"feel.flash_ms", "")))
		await _seconds(0.12)
		_check(body.flash_value > 0.0, "160 ms flash still lit after 120 ms")
		await _seconds(0.08)
		_check(body.flash_value == 0.0, "160 ms flash ends")
		tuning.call(&"_accept", original, "sq-vfx2-restore", false)
	await _clear_actors()


func _check_fallback() -> void:
	var imp: Node3D = _spawn("Imp", Vector3(0, 0, 0))
	await _frames(2)
	imp.process_mode = Node.PROCESS_MODE_DISABLED
	# Force the pre-SQ-LOOK look: plain StandardMaterial3D on every mesh (non-toon path).
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color(0.6, 0.5, 0.8)
	for n: Node in imp.find_children("*", "MeshInstance3D", true, false):
		if not String(n.name).begins_with("TelegraphGlow"):
			(n as MeshInstance3D).material_override = plain
	_fx.spawn_hit(_hit(imp, 5.0, &"daemon_minigun", HitInfo.TIER_HEAVY))
	var body: SquadBodyFx = imp.get_node_or_null(^"SquadBodyFx") as SquadBodyFx
	var overlaid: int = 0
	for n: Node in imp.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).material_overlay == body.fallback_flash:
			overlaid += 1
	_check(body != null and not body.toon and overlaid > 0, "non-toon body flashes with the overlay fallback (%d meshes)" % overlaid)
	await _seconds(0.2)
	var left: int = 0
	for n: Node in imp.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).material_overlay == body.fallback_flash:
			left += 1
	_check(left == 0, "fallback overlay restored after the flash (left %d, flash %.3f s, saved %d)" % [left, _fx.last_flash_seconds, body._overlay_saved.size()])
	# Non-toon death still dissolves (temporary toon conversion) and hides at the end.
	var info: HitInfo = _strike(imp, 1.0e6, &"daemon_minigun")
	_check(info.killed and body.dissolving, "non-toon body dissolves on death (converted)")
	await _seconds(0.6)
	_check(not is_instance_valid(imp) or not (imp.get_node(^"Model") as Node3D).visible, "non-toon body hidden after the dissolve")
	await _clear_actors()


func _check_dissolve() -> void:
	var want: Dictionary = {"Imp": 0.35, "KeyboardWarrior": 0.5, "Colossus": 0.8, "TrendingBeast": 1.2}
	var measured: Dictionary = {}
	for scene_name: String in want:
		var props: Dictionary = {"drop_height": 0.0} if scene_name == "TrendingBeast" else {}
		var e: Node3D = _spawn(scene_name, Vector3(0, 0, 0), props)
		await _frames(2)
		e.process_mode = Node.PROCESS_MODE_DISABLED
		e.rotation.y = PI - 0.4
		_apply_toon(e)
		var dist: float = 3.6 if scene_name == "Imp" else (5.0 if scene_name == "KeyboardWarrior" else 9.0)
		_look_at_enemy(e, dist)
		await _frames(2)
		e.process_mode = Node.PROCESS_MODE_INHERIT
		var model: Node3D = e.get_node(^"Model") as Node3D
		var info: HitInfo = _strike(e, 1.0e7, &"sudo_bolt", HitInfo.TIER_KILL)
		var label: String = scene_name
		_check(info.killed, label + ": killed through CombatRules")
		_check((e as CollisionObject3D).collision_layer == 0 and (e as CollisionObject3D).collision_mask == 0,
			label + ": collision off at once")
		var body: SquadBodyFx = e.get_node_or_null(^"SquadBodyFx") as SquadBodyFx
		_check(body != null and body.dissolving and model.visible, label + ": body visible and dissolving after the kill")
		var t0: int = Time.get_ticks_msec()
		var mid_shot: bool = false
		var values: Array[float] = []
		var mono_seen: bool = true
		var hidden_at_end: bool = false
		while is_instance_valid(body) and body.dissolving and Time.get_ticks_msec() - t0 < 3000:
			values.append(body.dissolve_value)
			mono_seen = body.dissolve_monotonic
			if not mid_shot and body.dissolve_value >= 0.4:
				mid_shot = true
				if scene_name == "Imp":
					await _shot("dissolve_small")
				elif scene_name == "Colossus":
					await _shot("collapse_colossus")
				elif scene_name == "TrendingBeast":
					await _shot("collapse_boss")
				else:
					await _shot("dissolve_medium")
			await process_frame
			if is_instance_valid(body) and not body.dissolving:
				hidden_at_end = not model.visible
		var took: float = float(Time.get_ticks_msec() - t0) / 1000.0
		measured[label] = snappedf(took, 0.01)
		var mono: bool = mono_seen and values.size() > 2
		var distinct: Dictionary = {}
		for v: float in values:
			distinct[snappedf(v, 0.001)] = true
		_check(mono and values[values.size() - 1] > values[0], label + ": dissolve rises monotonically (%d samples)" % values.size())
		_check(distinct.size() >= 4, label + ": dissolve advances in steps (%d values)" % distinct.size())
		var target: float = float(want[scene_name]) + 0.08
		_check(absf(took - target) < 0.12, label + ": dissolve lasts %.2f s (want %.2f)" % [took, target])
		_check(hidden_at_end or not is_instance_valid(model) or not model.visible, label + ": hidden when the dissolve ends")
		await _seconds(1.3)
		_check(not is_instance_valid(e), label + ": corpse freed after the dissolve")
		await _clear_actors()
	_data["dissolve_seconds"] = measured


func _check_large_death() -> void:
	var col: Node3D = _spawn("Colossus", Vector3(0, 0, 0))
	await _frames(2)
	col.process_mode = Node.PROCESS_MODE_DISABLED
	var shakes: Array[float] = []
	var cb: Callable = func(amount: float, _s: float) -> void: shakes.append(amount)
	_fx.shake_requested.connect(cb)
	var rings_before: int = _fx.ground_rings_spawned
	col.process_mode = Node.PROCESS_MODE_INHERIT
	_strike(col, 1.0e7, &"root_slash", HitInfo.TIER_KILL)
	var coins: int = 0
	for child: Node in _fx.get_node(^"Chunks").get_children():
		if int(child.get(&"kind")) == SquadDataChunk.Kind.COIN:
			coins += 1
	_check(StringName(_fx.last_death.get("size_class", &"")) == &"large", "colossus death uses the large class")
	_check(_fx.ground_rings_spawned > rings_before, "colossus death draws a ground shock ring")
	_check(coins > 0, "colossus death plays a coin fountain (%d)" % coins)
	_check(not shakes.is_empty(), "colossus death requests a screen shake")
	await _seconds(0.3)
	_check(int(_fx.last_death.get("stages_played", 1)) >= 2, "colossus breaks up in two stages (upper body first)")
	_fx.shake_requested.disconnect(cb)
	# Boss: three stages + full-screen ring.
	_fx.clear()
	var trending: Node3D = _spawn("TrendingBeast", Vector3(0, 0, -6), {"drop_height": 0.0})
	await _frames(2)
	trending.process_mode = Node.PROCESS_MODE_DISABLED
	var boss_info: HitInfo = _hit(trending, 10.0, &"patch_bolt", HitInfo.TIER_KILL)
	boss_info.killed = true
	_cam.global_position = Vector3(0, 6, 14)
	_cam.look_at(Vector3(0, 4, -6))
	var shock: SquadScreenShock = null
	for c: Node in _fx.get_children():
		if c is SquadScreenShock:
			shock = c as SquadScreenShock
	var plays: int = shock.plays if shock != null else 0
	_fx.spawn_death(trending, boss_info)
	_check(StringName(_fx.last_death.get("size_class", &"")) == &"boss" and bool(_fx.last_death.get("screen_ring", false)),
		"boss death plans a full-screen ring")
	_check(shock != null and shock.plays == plays + 1 and shock.active, "boss full-screen shock ring plays")
	await _frames(4)
	await _shot("boss_screen_ring")
	await _seconds(1.0)
	_check(int(_fx.last_death.get("stages_played", 1)) >= 3, "boss collapse runs three stages over ~1 s")
	await _clear_actors()


func _check_reactions() -> void:
	var hero: Node3D = _hero_at(Vector3(0, 0, 12))
	var imp: Node3D = _spawn("Imp", Vector3(0, 0, -6))
	await _frames(2)
	imp.call(&"alert", hero)
	var anim: EnemyAnimator = imp.get_node(^"Animator") as EnemyAnimator
	var moving: bool = false
	for i: int in 120:
		await physics_frame
		if imp.get(&"state") == &"chase" and Vector2(imp.velocity.x, imp.velocity.z).length() > 1.0:
			moving = true
			break
	_check(moving, "imp chases (moving) before the hit")
	var n0: int = anim.flinch_count
	_strike(imp, 0.5)
	_check(anim.flinch_count == n0 + 1 and anim.mode == &"hit", "moving imp plays the short flinch")
	_check(anim._hit_left <= 0.3 + 0.001, "flinch is short (%.2f s)" % anim._hit_left)
	await _seconds(0.15)
	_strike(imp, 0.5)
	_check(anim.flinch_count == n0 + 1, "no replay within 0.35 s")
	await _seconds(0.3)
	_strike(imp, 0.5)
	_check(anim.flinch_count == n0 + 2, "flinch replays after 0.35 s")
	# Wind-up is not interrupted.
	hero.global_position = imp.global_position + Vector3(0, 0, 1.2)
	var wound: bool = false
	for i: int in 300:
		await physics_frame
		if imp.get(&"state") == &"windup":
			wound = true
			break
	_check(wound, "imp winds up next to the hero")
	if wound:
		await _seconds(0.36)
		var n1: int = anim.flinch_count
		if imp.get(&"state") == &"windup":
			_strike(imp, 0.5)
			_check(imp.get(&"state") == &"windup" and anim.flinch_count == n1 and anim.mode == &"cue",
				"hit during the wind-up keeps the wind-up")
	await _clear_actors()
	# Stagger lean (keyboard warrior: stagger_fraction 0.3).
	var kb: Node3D = _spawn("KeyboardWarrior", Vector3(0, 0, 0))
	await _frames(2)
	var kanim: EnemyAnimator = kb.get_node(^"Animator") as EnemyAnimator
	var model: Node3D = kb.get_node(^"Model") as Node3D
	var rest_x: float = model.rotation.x
	_strike(kb, float(kb.get(&"max_health")) * 0.35)
	_check(kb.get(&"state") == &"stagger", "heavy hit staggers the keyboard warrior")
	await physics_frame
	_check(kanim.lean_angle > deg_to_rad(5.0) and model.rotation.x < rest_x - deg_to_rad(4.0),
		"stagger leans the body back (%.1f deg)" % rad_to_deg(kanim.lean_angle))
	_look_at_enemy(kb, 5.0)
	await _shot("stagger_lean")
	await _seconds(0.35)
	_check(kanim.lean_angle == 0.0 and is_equal_approx(model.rotation.x, rest_x), "lean returns to rest")
	await _clear_actors()


func _check_windup() -> void:
	var hero: Node3D = _hero_at(Vector3(0, 0, 1.4))
	var imp: Node3D = _spawn("Imp", Vector3(0, 0, 0))
	await _frames(2)
	_apply_toon(imp)
	imp.rotation.y = PI
	imp.call(&"alert", hero)
	var body: SquadBodyFx = null
	var samples: Array[float] = []
	var shot: bool = false
	for i: int in 400:
		await physics_frame
		if imp.get(&"state") == &"windup":
			body = imp.get_node_or_null(^"SquadBodyFx") as SquadBodyFx
			if body != null:
				samples.append(body.windup_value)
			if not shot and samples.size() > 12:
				shot = true
				_cam.global_position = imp.global_position + Vector3(1.5, 1.4, -3.0)
				_cam.look_at(imp.call(&"aim_point") as Vector3)
				await _shot("windup_glow")
		elif not samples.is_empty():
			break
	_check(samples.size() > 3, "wind-up glow sampled (%d)" % samples.size())
	if samples.size() > 3:
		_check(samples[samples.size() - 1] > samples[0] + 0.2, "wind-up glow rises with progress (%.2f -> %.2f)" % [samples[0], samples[samples.size() - 1]])
	await _frames(2)
	_check(body != null and body.windup_value == 0.0, "wind-up glow back to 0 after the attack")
	var mi: MeshInstance3D = SquadToonFx.toon_meshes(imp)[0]
	_check(float(mi.get_instance_shader_parameter(&"windup_glow")) == 0.0, "windup_glow instance parameter reset")
	_check(mi.material_overlay == null, "toon body does not also take the overlay highlight (no over-exposure)")
	await _clear_actors()


func _check_hit_fx() -> void:
	var imp: Node3D = _spawn("Imp", Vector3(0, 0, 0))
	await _frames(2)
	imp.process_mode = Node.PROCESS_MODE_DISABLED
	imp.rotation.y = PI - 0.4
	_apply_toon(imp)
	_look_at_enemy(imp, 3.4)
	await _frames(2)
	var colors: Dictionary = {}
	for weapon: StringName in [&"root_slash", &"sudo_bolt", &"daemon_minigun", &"patch_bolt"]:
		_fx.clear()
		await _frames(1)
		var info: HitInfo = _hit(imp, 12.0, weapon, HitInfo.TIER_HEAVY, Vector3(-0.3, 0.0, -1.0).normalized())
		_fx.spawn_hit(info)
		colors[String(weapon)] = _fx.last_hit_color
		var aligned: bool = not _fx.last_streak_dirs.is_empty()
		for d: Vector3 in _fx.last_streak_dirs:
			if d.dot(info.direction) < 0.8:
				aligned = false
		_check(aligned and _fx.last_streak_dirs.size() >= 2 and _fx.last_streak_dirs.size() <= 4,
			"%s: %d streaks along info.direction" % [weapon, _fx.last_streak_dirs.size()])
		await _shot("hit_%s" % String(weapon).get_slice("_", 0))
	var unique: Dictionary = {}
	for k: String in colors:
		unique[(colors[k] as Color).to_html()] = true
	_check(unique.size() == 4, "four class hit colours differ " + str(unique.keys()))
	_check(colors["root_slash"] == SquadHitPalette.ROOT and colors["patch_bolt"] == SquadHitPalette.PATCH, "sword cyan / holy gold")
	# Light vs heavy streak count.
	_fx.spawn_hit(_hit(imp, 2.0, &"daemon_minigun", HitInfo.TIER_LIGHT))
	var light_n: int = _fx.last_streak_dirs.size()
	_fx.spawn_hit(_hit(imp, 2.0, &"daemon_minigun", HitInfo.TIER_HEAVY))
	_check(_fx.last_streak_dirs.size() > light_n, "heavy hits draw more streaks (%d > %d)" % [_fx.last_streak_dirs.size(), light_n])
	# Weak point ring.
	_fx.clear()
	await _frames(1)
	var w0: int = _fx.weak_rings_spawned
	_fx.spawn_hit(_hit(imp, 30.0, &"sudo_bolt", HitInfo.TIER_HEAVY, Vector3(0, 0, -1), true))
	_check(_fx.weak_rings_spawned == w0 + 1, "weak point hit adds the yellow outline ring")
	await _shot("hit_weakpoint")
	# Crit number.
	_fx.clear()
	await _frames(1)
	var normal: HitInfo = _hit(imp, 11.0, &"root_slash", HitInfo.TIER_LIGHT)
	_fx.spawn_hit(normal)
	var crit: HitInfo = _hit(imp, 88.0, &"root_slash", HitInfo.TIER_HEAVY)
	crit.set_meta(&"crit", true)
	_fx.spawn_hit(crit)
	var nums: Array[Node] = _fx.get_node(^"Numbers").get_children()
	var light_num: SquadDamageNumber = nums[0] as SquadDamageNumber
	var crit_num: SquadDamageNumber = nums[nums.size() - 1] as SquadDamageNumber
	_check(crit_num.style == SquadDamageNumber.Style.CRIT and crit_num.modulate.r > 0.9 and crit_num.modulate.b < 0.4,
		"crit meta -> yellow crit number")
	_check(crit_num.font_size > light_num.font_size and crit_num.scale.x > 1.3, "crit number larger and starts at ~1.4x (%.2f)" % crit_num.scale.x)
	_check(light_num.modulate.b > 0.9 and light_num.style == SquadDamageNumber.Style.LIGHT, "plain light hit -> small white number")
	await _shot("crit_number")
	await _seconds(0.2)
	_check(is_instance_valid(crit_num) and absf(crit_num.scale.x - 1.0) < 0.1, "crit number settles to ~1.0 (%.2f)" % (crit_num.scale.x if is_instance_valid(crit_num) else -1.0))
	var no_meta: HitInfo = _hit(imp, 50.0, &"root_slash", HitInfo.TIER_HEAVY, Vector3(0, 0, -1), true)
	_fx.spawn_hit(no_meta)
	var last_num: SquadDamageNumber = _fx.get_node(^"Numbers").get_child(_fx.get_node(^"Numbers").get_child_count() - 1) as SquadDamageNumber
	_check(last_num.style == SquadDamageNumber.Style.HEAVY and last_num.modulate.b > 0.9, "weak point without crit meta -> large white number")
	var kill: HitInfo = _hit(imp, 40.0, &"root_slash", HitInfo.TIER_KILL)
	kill.killed = true
	_fx.spawn_hit(kill)
	var kill_num: SquadDamageNumber = _fx.get_node(^"Numbers").get_child(_fx.get_node(^"Numbers").get_child_count() - 1) as SquadDamageNumber
	var y0: float = kill_num.global_position.y
	await _seconds(0.1)
	_check(kill_num.style == SquadDamageNumber.Style.KILL and kill_num.global_position.y - y0 > 0.3, "kill number pops up quickly")
	await _clear_actors()


func _check_boss_strip() -> void:
	var boss: Node3D = _spawn("TrendingBeast", Vector3(0, 0, -6), {"drop_height": 0.0})
	await _frames(3)
	boss.process_mode = Node.PROCESS_MODE_DISABLED
	var bar: Variant = _fx.get_node(^"BossBar")
	_check(bar.health != null and bar.health.visible and bar.health.boss == boss, "boss strip shows on boss_spawned")
	var d0: int = bar.health.drops
	boss.process_mode = Node.PROCESS_MODE_INHERIT
	_strike(boss, float(boss.get(&"max_health")) * 0.13, &"patch_bolt")
	_check(bar.health.drops == d0 + 1 and bar.health.blink_left > 0.0, "a hit crossing a segment blinks the dropped segment")
	_check(bar.health.lag_ratio > bar.health.ratio, "white lag chunk trails the health")
	await _frames(2)
	await _shot("boss_strip_drop")
	await _clear_actors()


func _check_budget() -> void:
	_fx.set_quality(&"high")
	var fakes: Array[Node3D] = []
	for i: int in 30:
		var e := Node3D.new()
		_actors.add_child(e)
		e.global_position = Vector3(float(i % 6) - 3.0, 0.0, -float(i / 6) - 2.0)
		fakes.append(e)
	var t0: int = Time.get_ticks_usec()
	for e: Node3D in fakes:
		var info: HitInfo = _hit(e, 20.0, &"daemon_minigun", HitInfo.TIER_KILL)
		info.killed = true
		_fx.spawn_death(e, info)
	for i: int in 40:
		_fx.spawn_hit(_hit(fakes[i % 30], 9.0, &"root_slash", HitInfo.TIER_HEAVY))
	_data["burst_spawn_ms"] = snappedf(float(Time.get_ticks_usec() - t0) / 1000.0, 0.01)
	var s: Dictionary = _fx.stats()
	_check(int(s["chunks_active"]) <= int(s["chunk_limit"]) and int(s["stars_active"]) <= int(s["star_limit"])
		and int(s["numbers_active"]) <= int(s["number_limit"]), "30 deaths + 40 hits stay within budgets " + str(s))
	_check(_fx._streaks.size() <= _fx._limit(_fx.max_stars * 2), "streaks stay within budget (%d)" % _fx._streaks.size())
	_fx.set_quality(&"low")
	var low: Dictionary = _fx.stats()
	_check(int(low["chunk_limit"]) == 30 and int(low["star_limit"]) == 6 and int(low["number_limit"]) == 12, "low quality halves budgets")
	_fx.spawn_hit(_hit(fakes[0], 9.0, &"root_slash", HitInfo.TIER_HEAVY))
	_check(_fx.last_streak_dirs.size() <= 2, "low quality halves streaks (%d)" % _fx.last_streak_dirs.size())
	_fx.set_quality(&"high")
	await _clear_actors()


func _check_skills() -> void:
	var hero: Node3D = _hero_at(Vector3(0, 0, 0))
	await _frames(2)
	hero.process_mode = Node.PROCESS_MODE_DISABLED
	_cam.global_position = Vector3(3.0, 3.0, 5.0)
	_cam.look_at(Vector3(0, 1.0, 0))
	var bus: Node = root.get_node(^"SquadEvents")
	var ids: Array = (_skill.get(&"THREE_PHASE") as Dictionary).keys()
	_check(ids.size() == 8, "eight skills get the three stages (2 per class)")
	for id: StringName in ids:
		bus.emit_signal(&"skill_used", hero, &"burst", id)
		if id == &"root_slam":
			await _frames(1)
			await _shot("skill_root_slam_1_charge")
			await _seconds(0.08)
			await _shot("skill_root_slam_2_impact")
			await _seconds(0.22)
			await _shot("skill_root_slam_3_dissipate")
	await _seconds(0.7)
	var log: Dictionary = _skill.get(&"phase_log")
	var missing: Array[String] = []
	for id: StringName in ids:
		var rec: Dictionary = log.get(id, {})
		if int(rec.get("charge", 0)) < 1 or int(rec.get("impact", 0)) < 1 or int(rec.get("dissipate", 0)) < 1:
			missing.append(String(id))
	_check(missing.is_empty(), "every selected skill ran charge -> impact -> dissipate " + str(missing))
	_data["skill_phases"] = log
	await _clear_actors()


# ------------------------------------------------------------------ Part C: real map 1

func _part_c() -> void:
	change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))
	while current_scene == null:
		await process_frame
	await _frames(4)
	var classic: Node = current_scene.get_node_or_null("GameRoot")
	_check(classic != null, "real game: menu first")
	if classic == null:
		return
	var button: Button = classic.get_node("MenuLayer/Menus").call(&"squad_button") as Button
	button.pressed.emit()
	var squad: Node = null
	for i: int in 900:
		await process_frame
		squad = current_scene.get_node_or_null("SquadRoot")
		if squad != null:
			await _frames(2)
			(squad.get_node("MenuLayer/HeroSelect").get_node("%StartButton") as Button).pressed.emit()
			break
	_check(squad != null, "real game: squad mode entered")
	if squad == null:
		return
	_squad = squad
	var run: Node = squad.get_node_or_null(^"Run")
	var playing: bool = false
	for i: int in 2400:
		await process_frame
		if run != null and int(run.get(&"state")) == 3:
			playing = true
			break
	_check(playing, "real game: map 1 reaches PLAYING")
	_hero = squad.get(&"player_hero") as CharacterBody3D
	_camera = root.get_viewport().get_camera_3d()
	if _hero == null or _camera == null:
		_check(false, "real game: hero and camera")
		return
	_combat = root.get_node(^"CombatEvents")
	_events = root.get_node(^"SquadEvents")
	_combat.connect(&"hit_landed", _on_live_hit)
	_combat.connect(&"enemy_killed", _on_live_kill)
	_combat.connect(&"enemy_state_changed", _on_live_state)
	_events.connect(&"skill_used", _on_live_skill)
	_events.connect(&"enemy_spawned", _on_live_spawn)
	for e: Node in get_nodes_in_group(&"squad_enemy"):
		_on_live_spawn(e as Node3D)
	var director: Node = squad.get_node_or_null(^"Run/SpawnDirector")
	if director != null:
		director.call(&"spawn_wave_at", _hero.global_position, 7.0)
	_pilot_on = true
	var t0: int = Time.get_ticks_msec()
	while _live.size() < 7 and Time.get_ticks_msec() - t0 < 60000:
		await _frames(4)
		if director != null and get_nodes_in_group(&"squad_enemy").size() < 4:
			director.call(&"spawn_wave_at", _hero.global_position, 7.0)
	_data["live_shots"] = _live.duplicate()
	_check(_live.size() >= 6, "real map 1: >= 6 pilot-driven captures (%d: %s)" % [_live.size(), str(_live)])
	var body_count: int = 0
	for e: Node in get_nodes_in_group(&"squad_enemy"):
		if e.get_node_or_null(^"SquadBodyFx") != null:
			body_count += 1
	_data["live_bodies_with_fx"] = body_count
	await _measure_frames(director)
	_pilot_on = false


func _on_live_spawn(e: Node3D) -> void:
	if e != null and is_instance_valid(e):
		_apply_toon.call_deferred(e)


func _on_screen(point: Vector3) -> bool:
	if _camera == null or _camera.is_position_behind(point):
		return false
	return root.get_viewport().get_visible_rect().grow(-60.0).has_point(_camera.unproject_position(point)) \
		and _camera.global_position.distance_to(point) < 26.0


func _live_take(shot_name: String) -> void:
	if _taken.has(shot_name):
		return
	_taken[shot_name] = true
	_live.append(shot_name)
	await _shot("game_" + shot_name)


func _on_live_hit(info: HitInfo) -> void:
	if not _pilot_on or info == null or not _on_screen(info.position):
		return
	var cls: String = SquadHitPalette.class_of(info.weapon_id)
	if cls != "" and not info.killed:
		_live_take("hit_" + cls)
	if info.is_weakpoint:
		_live_take("hit_weakpoint")


func _on_live_kill(enemy: Node3D, _info: HitInfo) -> void:
	if not _pilot_on or _taken.has("dissolve") or not is_instance_valid(enemy):
		return
	if not _on_screen(enemy.global_position + Vector3.UP):
		return
	_taken["dissolve"] = true
	var body: SquadBodyFx = enemy.get_node_or_null(^"SquadBodyFx") as SquadBodyFx
	var deadline: int = Time.get_ticks_msec() + 600
	while is_instance_valid(enemy) and body != null and body.dissolve_value < 0.3 and Time.get_ticks_msec() < deadline:
		await process_frame
	_live.append("dissolve")
	_data["live_dissolve_value"] = body.dissolve_value if is_instance_valid(body) else -1.0
	await _shot("game_dissolve")


func _on_live_state(enemy: Node3D, state: StringName) -> void:
	if not _pilot_on or state != &"windup" or _taken.has("windup") or not is_instance_valid(enemy):
		return
	if not _on_screen(enemy.global_position + Vector3.UP):
		return
	_taken["windup"] = true
	await _seconds(0.3)
	_live.append("windup")
	await _shot("game_windup")


func _on_live_skill(hero: Node3D, _slot: StringName, skill_id: StringName) -> void:
	if not _pilot_on or hero != _hero or not is_instance_valid(hero):
		return
	var phased: Dictionary = {&"root_cannon": true, &"root_slam": true}
	if phased.has(skill_id) and not _taken.has("skill"):
		_taken["skill"] = true
		await _frames(1)
		_live.append("skill")
		await _shot("game_skill_" + String(skill_id))


func _measure_frames(director: Node) -> void:
	if director == null:
		return
	var center: Vector3 = _hero.global_position
	var peak: int = 0
	for attempt: int in 6:
		director.call(&"spawn_wave_at", center, 80.0)
		await _seconds(0.25)
		peak = maxi(peak, int(director.call(&"alive_count")))
		if peak >= 30:
			break
	_gaps.clear()
	_last_us = Time.get_ticks_usec()
	_watch = true
	var frames: int = int(2.5 / STEP)
	for f: int in frames:
		if f == 0:
			for i: int in 20:
				var a: float = TAU * float(i) / 20.0
				var info := HitInfo.new()
				info.position = center + Vector3(cos(a), 1.2, sin(a)) * 5.0
				info.direction = Vector3(-cos(a), 0.0, -sin(a))
				info.damage = 20.0
				info.weapon_id = [&"root_slash", &"sudo_bolt", &"daemon_minigun", &"patch_bolt"][i % 4]
				info.tier = HitInfo.TIER_HEAVY
				_combat.emit_signal(&"hit_landed", info)
		elif f % 30 == 0:
			director.call(&"spawn_wave_at", center, 40.0)
		peak = maxi(peak, int(director.call(&"alive_count")))
		await physics_frame
	_watch = false
	var sorted: Array[float] = _gaps.duplicate()
	sorted.sort()
	var total: float = 0.0
	for g: float in _gaps:
		total += g
	if not sorted.is_empty():
		_data["frame_time"] = {"frames": sorted.size(), "avg_ms": snappedf(total / float(sorted.size()), 0.1),
			"p95_ms": snappedf(sorted[int(float(sorted.size()) * 0.95)], 0.1), "max_ms": snappedf(sorted[sorted.size() - 1], 0.1)}
	_data["peak_enemies"] = peak
	_check(not sorted.is_empty() and peak >= 25, "frame time measured with ~30 enemies (peak %d)" % peak)


# --- Pilot (writes the player's HeroIntent only) --------------------------------------------------

func _physics_process(delta: float) -> bool:
	if not _pilot_on or _hero == null or not is_instance_valid(_hero):
		return false
	if _hero.get(&"input_owner") == &"desktop" or _hero.get(&"input_owner") == &"touch":
		_hero.call(&"set_input_owner", &"pilot")
	var intent: Object = _hero.get(&"intent")
	if intent == null:
		return false
	_retarget -= delta
	if _retarget <= 0.0:
		_retarget = 0.25
		_target = _pick_target()
	if _target != null and (not is_instance_valid(_target) or not bool(_target.call(&"is_alive"))):
		_target = null
	var eye: Vector3 = _hero.call(&"aim_origin") as Vector3
	var dir: Vector3 = Vector3.ZERO
	var look: Vector3 = Vector3.INF
	if _target != null:
		var point: Vector3 = _target.call(&"aim_point") as Vector3
		look = point
		dir = point - eye
		dir.y = 0.0
		dir = dir.normalized()
		if eye.distance_to(point) < 3.0:
			dir = -dir
		elif eye.distance_to(point) < 6.0:
			dir = Vector3.ZERO
	var turned: bool = false
	if look != Vector3.INF:
		turned = _turn(look, delta, intent)
	intent.set(&"move", _hero.call(&"world_to_move", dir) if dir != Vector3.ZERO else Vector2.ZERO)
	intent.set(&"aim_point", look if _target != null else Vector3.ZERO)
	intent.set(&"primary", _target != null and turned)
	var secondary: Vector2 = _hero.call(&"skill_cooldown", &"secondary") as Vector2
	if _target != null and turned and secondary.x <= 0.0 and randf() < 0.05:
		intent.set(&"secondary_pressed", true)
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
	var eye: Vector3 = _hero.call(&"aim_origin") as Vector3
	var best: Node3D = null
	var best_d: float = FIGHT_RANGE
	for node: Node in get_nodes_in_group(&"enemy"):
		var e: Node3D = node as Node3D
		if e == null or not e.has_method(&"is_alive") or not bool(e.call(&"is_alive")):
			continue
		var d: float = eye.distance_to(e.call(&"aim_point") as Vector3)
		if d < best_d:
			best_d = d
			best = e
	return best


# ------------------------------------------------------------------ finish

func _finish() -> void:
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["shots"] = _shots
	print("SQ_VFX2_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _failures.is_empty():
		print("SQ_VFX2_FAILURES ", _failures)
	print("SQ_VFX2_DATA ", JSON.stringify(_data))
	var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	_pilot_on = false
	for pair: Array in [[_combat, [&"hit_landed", _on_live_hit], [&"enemy_killed", _on_live_kill], [&"enemy_state_changed", _on_live_state]],
			[_events, [&"skill_used", _on_live_skill], [&"enemy_spawned", _on_live_spawn]]]:
		var bus: Node = pair[0]
		if bus == null:
			continue
		for i: int in range(1, pair.size()):
			var entry: Array = pair[i]
			if bus.is_connected(entry[0], entry[1]):
				bus.disconnect(entry[0], entry[1])
	if current_scene != null:
		current_scene.queue_free()
	for i: int in 3:
		await process_frame
	quit(1 if not _failures.is_empty() else 0)
