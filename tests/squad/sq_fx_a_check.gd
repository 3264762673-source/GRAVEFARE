extends SceneTree
## SQ-FX-A check: cartoon hit / death debris, damage numbers, hero hit, telegraphs and boss phase.
##
## Part A (always): instantiates effects/squad/hit/SquadHitFx.tscn in a controlled world and drives
## its public API + the real CombatEvents / SquadEvents buses: hit tier 1-5, weak point, damage
## numbers, small / medium / large debris, all six telegraph kinds, boss phase bar, same-screen
## budgets (chunks 60 / numbers 24 / rings 8) and the low-quality halving.
## Part B (rendered): screenshots of every coverage item from the real camera.
## Part C (rendered): enters the real squad run (menu -> 英雄小队 -> 开始清理), attaches the module
## to SquadRoot/Effects exactly where the lead agent will wire it, and triggers real events for
## in-game screenshots.
##
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_fx_a_check.gd --label sq-fx-a
## Prints SQ_FX_A_RESULT checks=N failures=M.

const FX_SCENE := "res://effects/squad/hit/SquadHitFx.tscn"
const MSG_PATH := "res://localization/messages.json"
const TELEGRAPH_KINDS: Array[StringName] = [&"imp_bite", &"keyboard_laser", &"trending_sweep",
	&"trending_rings", &"algorithm_tiles", &"boss_phase"]

var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []
var _out: String = ""
var _args: PackedStringArray = OS.get_cmdline_user_args()
var _fx: Node3D = null
var _world: Node3D = null
var _camera: Camera3D = null
var _dummies: Array[Node3D] = []


class FakeEnemy extends Node3D:
	var size_class: StringName = &"small"
	var telegraph_direction: Vector3 = Vector3.FORWARD
	var shield: float = 0.0


func _initialize() -> void:
	_out = OS.get_environment("CHECK_OUT")
	if _out.is_empty():
		_out = "res://docs/execution/SQ-FX-A/shots"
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


func _rendered() -> bool:
	return DisplayServer.get_name() != "headless"


func _shot(name: String) -> void:
	if not _rendered():
		return
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(name + ".png")
	var image: Image = root.get_viewport().get_texture().get_image()
	image.save_png(path)
	_shots.append(path)


func _run() -> void:
	if not "no-render" in _args:
		await _part_a_and_b()
	if _rendered() and not "no-game" in _args:
		await _part_c()
	_finish()


# ------------------------------------------------------------------ Part A + B

func _part_a_and_b() -> void:
	_build_world()
	await _frames(2)
	_check(_fx != null, "SquadHitFx instantiates")
	if _fx == null:
		return
	_check(_fx.has_method(&"spawn_hit") and _fx.has_method(&"spawn_death")
		and _fx.has_method(&"spawn_telegraph"), "public API spawn_hit / spawn_death / spawn_telegraph")
	await _check_buses()
	await _check_hits()
	await _check_numbers()
	await _check_deaths()
	await _check_telegraphs()
	await _check_boss_phase()
	await _check_budgets()
	await _check_quality()
	_check_i18n()


func _build_world() -> void:
	_world = Node3D.new()
	_world.name = "FxWorld"
	root.add_child(_world)
	_camera = Camera3D.new()
	_camera.position = Vector3(0.0, 2.4, 6.0)
	_camera.current = true
	_camera.fov = 68.0
	_world.add_child(_camera)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.03, 0.045, 0.09)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.34, 0.4, 0.55)
	e.ambient_light_energy = 0.7
	env.environment = e
	_world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	_world.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80.0, 80.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.1, 0.12, 0.16)
	mat.roughness = 0.9
	floor_mesh.mesh = plane
	floor_mesh.material_override = mat
	_world.add_child(floor_mesh)
	for i: int in 3:
		var dummy := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.4
		capsule.height = 1.8
		dummy.mesh = capsule
		var dmat := StandardMaterial3D.new()
		dmat.albedo_color = Color(0.32, 0.4, 0.5)
		dummy.material_override = dmat
		dummy.position = Vector3(-3.0 + 3.0 * float(i), 0.9, -4.0)
		_world.add_child(dummy)
		_dummies.append(dummy)
	var scene: PackedScene = load(FX_SCENE) as PackedScene
	_fx = scene.instantiate() as Node3D if scene != null else null
	if _fx != null:
		_world.add_child(_fx)


func _bus(name: String) -> Node:
	return root.get_node_or_null(NodePath(name))


func _make_hit(target: Node3D, tier: int, weak: bool, killed: bool, damage: float) -> HitInfo:
	var info: HitInfo = HitInfo.new()
	info.target = target
	info.attacker = null
	info.position = target.global_position + Vector3.UP * 1.1
	info.normal = (_camera.global_position - info.position).normalized()
	info.direction = -info.normal
	info.damage = damage
	info.weapon_id = &"root_slash"
	info.tier = tier
	info.is_weakpoint = weak
	info.is_melee = tier >= HitInfo.TIER_HEAVY
	info.killed = killed
	return info


func _count(parent: String) -> int:
	var node: Node = _fx.get_node_or_null(NodePath(parent)) if _fx != null else null
	return node.get_child_count() if node != null else 0


func _stats() -> Dictionary:
	return _fx.call(&"stats") as Dictionary if _fx != null else {}


func _check_buses() -> void:
	var combat: Node = _bus("CombatEvents")
	var squad: Node = _bus("SquadEvents")
	_check(combat != null and squad != null, "CombatEvents and SquadEvents autoloads present")
	if combat == null or squad == null:
		return
	# A real bus emit must drive the module exactly as gameplay would.
	var before: int = _count("Stars")
	combat.emit_signal(&"hit_landed", _make_hit(_dummies[0], HitInfo.TIER_LIGHT, false, false, 15.0))
	_check(_count("Stars") > before, "hit_landed on the real bus spawns a starburst")
	squad.emit_signal(&"telegraph", _dummies[0], &"imp_bite", _dummies[0].global_position, 4.0, 1.5)
	_check(_count("Rings") >= 1, "SquadEvents.telegraph on the real bus spawns a ground ring")


func _check_hits() -> void:
	_fx.call(&"clear")
	# Close camera (~2.8 m) so the star shape and colours are readable at the captures' scale.
	_camera.position = Vector3(0.0, 1.75, -1.2)
	await _frames(1)
	for tier: int in [1, 2, 3, 4, 5]:
		var info: HitInfo = _make_hit(_dummies[0], tier, false, tier >= 3, 20.0)
		_fx.call(&"spawn_hit", info)
		_check(_count("Stars") >= 1, "tier %d hit shows a starburst" % tier)
		await _shot("tier%d" % tier)
		await _frames(2)
		_fx.call(&"clear")
	var weak: HitInfo = _make_hit(_dummies[1], HitInfo.TIER_HEAVY, true, false, 90.0)
	_fx.call(&"spawn_hit", weak)
	_check(_count("Stars") >= 1, "weak-point hit shows a starburst")
	var numbers: Node = _fx.get_node_or_null(^"Numbers")
	var probe: SquadDamageNumber = SquadDamageNumber.new()
	var crit_font: int = probe.crit_font_size
	probe.free()
	var has_crit: bool = false
	if numbers != null:
		for n: Node in numbers.get_children():
			if int((n as Label3D).font_size) == crit_font:
				has_crit = true
	_check(has_crit, "weak-point number is the larger critical size")
	await _shot("weakpoint")
	await _frames(2)
	_fx.call(&"clear")
	_camera.position = Vector3(0.0, 2.4, 6.0)
	await _frames(1)


func _check_numbers() -> void:
	_fx.call(&"clear")
	await _frames(1)
	for i: int in 6:
		_fx.call(&"spawn_hit", _make_hit(_dummies[i % 3], HitInfo.TIER_LIGHT, false, false, float(7 + i)))
	var numbers: Node = _fx.get_node_or_null(^"Numbers")
	_check(numbers != null and numbers.get_child_count() >= 1, "damage numbers spawn in world space")
	await _shot("numbers")
	# Rise / fade on a long-lived number so the assertion does not depend on the frame rate.
	var probe: SquadDamageNumber = SquadDamageNumber.new()
	_world.add_child(probe)
	probe.play("9", 9.0, Vector3(0.0, 1.2, -3.0), Vector3.ZERO, false, 1.35, 3.0)
	var y0: float = probe.global_position.y
	await _frames(3)
	var moved: bool = is_instance_valid(probe) and probe.global_position.y > y0
	_check(moved, "damage numbers rise over time")
	probe.kill()
	await _frames(1)
	_fx.call(&"clear")
	await _frames(1)
	_check(_count("Numbers") == 0, "clear() drops live numbers")


func _check_deaths() -> void:
	for size_class: StringName in [&"small", &"medium", &"large", &"boss"]:
		_fx.call(&"clear")
		await _frames(1)
		var enemy := FakeEnemy.new()
		enemy.size_class = size_class
		_world.add_child(enemy)
		enemy.global_position = Vector3(0.0, 0.0, -4.0)
		_fx.call(&"spawn_death", enemy, _make_hit(enemy, HitInfo.TIER_KILL, false, true, 30.0))
		var chunks: int = _count("Chunks")
		_check(chunks >= 5, "%s death scatters debris (%d chunks)" % [size_class, chunks])
		_check(chunks <= int(_stats().get("chunk_limit", 60)), "%s death stays within the chunk budget" % size_class)
		await process_frame
		await _shot("death_%s" % str(size_class))
		await _frames(2)
		enemy.queue_free()
	# Sizes differ: small -> many small blocks, large -> fewer bigger glyph shards.
	_fx.call(&"clear")
	await _frames(1)
	var small_enemy := FakeEnemy.new()
	small_enemy.size_class = &"small"
	_world.add_child(small_enemy)
	_fx.call(&"spawn_death", small_enemy, _make_hit(small_enemy, HitInfo.TIER_KILL, false, true, 10.0))
	var small_count: int = _count("Chunks")
	_fx.call(&"clear")
	await _frames(1)
	var large_enemy := FakeEnemy.new()
	large_enemy.size_class = &"large"
	_world.add_child(large_enemy)
	_fx.call(&"spawn_death", large_enemy, _make_hit(large_enemy, HitInfo.TIER_KILL, false, true, 10.0))
	# SQ-VFX2: the colossus (large) now also plays a coin fountain; compare body fragments only.
	var large_count: int = 0
	for child: Node in _fx.get_node(^"Chunks").get_children():
		if int(child.get(&"kind")) != SquadDataChunk.Kind.COIN:
			large_count += 1
	small_enemy.queue_free()
	large_enemy.queue_free()
	_check(small_count > large_count, "small enemy scatters more fragments than a large one (%d > %d)" % [small_count, large_count])
	# The colossus fall: fewer big blocks, a coin fountain and a screen-shake request.
	_fx.call(&"clear")
	await _frames(1)
	var boss_enemy := FakeEnemy.new()
	boss_enemy.size_class = &"boss"
	_world.add_child(boss_enemy)
	var shakes: Array[float] = []
	_fx.connect(&"shake_requested", func(amount: float, _s: float) -> void: shakes.append(amount))
	_fx.call(&"spawn_death", boss_enemy, _make_hit(boss_enemy, HitInfo.TIER_KILL, false, true, 10.0))
	var coins: int = 0
	var blocks: int = 0
	for child: Node in _fx.get_node_or_null(^"Chunks").get_children():
		if int(child.get(&"kind")) == SquadDataChunk.Kind.COIN:
			coins += 1
		else:
			blocks += 1
	_check(coins > 0, "colossus death plays a coin fountain (%d coins)" % coins)
	_check(blocks <= 6, "colossus death uses only a few big blocks (%d)" % blocks)
	_check(not shakes.is_empty(), "colossus death requests a screen shake")
	boss_enemy.queue_free()
	_fx.call(&"clear")
	await _frames(1)


func _check_telegraphs() -> void:
	# Six distinct kinds: circle, aim line, ring outline and boss phase.
	for kind: StringName in TELEGRAPH_KINDS:
		_fx.call(&"clear")
		await _frames(1)
		var enemy := FakeEnemy.new()
		enemy.telegraph_direction = Vector3(1.0, 0.0, 0.0)
		_world.add_child(enemy)
		enemy.global_position = Vector3(0.0, 0.0, -4.0)
		var radius: float = 4.0
		_fx.call(&"spawn_telegraph", enemy, kind, Vector3(0.0, 0.0, -4.0), radius, 1.5)
		var rings: int = _count("Rings")
		var lines: int = _count("Lines")
		_check(rings + lines >= 1, "telegraph %s draws a ground warning" % str(kind))
		if (kind == &"keyboard_laser" or kind == &"trending_sweep"):
			_check(lines >= 1, "directional %s draws an aim line" % str(kind))
			var line: Node3D = _fx.get_node_or_null(^"Lines").get_child(0) as Node3D
			_check(line != null and is_equal_approx(float(line.get(&"length_m")), float(_fx.get(&"line_length"))),
				"aim line uses the configured length")
		else:
			_check(rings >= 1, "telegraph %s draws a ground ring" % str(kind))
			var ring: Node3D = _fx.get_node_or_null(^"Rings").get_child(0) as Node3D
			var want: float = float(_fx.get(&"boss_phase_radius")) if kind == &"boss_phase" else radius
			_check(ring != null and is_equal_approx(float(ring.get(&"radius")), want),
				"ring radius matches the event radius for %s" % str(kind))
		await _shot("telegraph_%s" % str(kind))
		await _frames(2)
		enemy.queue_free()
	_fx.call(&"clear")
	await _frames(1)


func _check_boss_phase() -> void:
	var boss := FakeEnemy.new()
	_world.add_child(boss)
	_bus("SquadEvents").emit_signal(&"boss_phase", boss, 3)
	var bar: Node = _fx.get_node_or_null(^"BossBar")
	var label: Label = bar.get_node_or_null(^"Frame/Label") as Label if bar != null else null
	_check(label != null and not label.text.is_empty(), "boss phase shows a localised warning bar")
	_check(label != null and label.text.contains("3"), "boss phase text carries the phase number")
	await _shot("boss_phase")
	await _frames(2)
	boss.queue_free()


func _check_budgets() -> void:
	_fx.call(&"clear")
	await _frames(1)
	var limit: int = int(_stats().get("chunk_limit", 60))
	var spawn_start: int = Time.get_ticks_usec()
	for i: int in 30:
		var enemy := FakeEnemy.new()
		_world.add_child(enemy)
		_fx.call(&"spawn_death", enemy, _make_hit(enemy, HitInfo.TIER_KILL, false, true, 10.0))
		enemy.queue_free()
	for i: int in 40:
		_fx.call(&"spawn_hit", _make_hit(_dummies[i % 3], HitInfo.TIER_LIGHT, false, false, 12.0))
	for i: int in 20:
		_fx.call(&"spawn_telegraph", _dummies[i % 3], &"imp_bite", Vector3(0.0, 0.0, -4.0), 3.0, 2.0)
	var spawn_us: int = Time.get_ticks_usec() - spawn_start
	await _frames(1)
	var chunk_count: int = _count("Chunks")
	_check(chunk_count <= limit, "30 simultaneous deaths stay within the chunk budget (%d <= %d)" % [chunk_count, limit])
	await _frames(1)
	var number_count: int = _count("Numbers")
	_check(number_count <= int(_stats().get("number_limit", 24)),
		"40 same-frame hits stay within the number budget (%d)" % number_count)
	var ring_count: int = _count("Rings") + _count("Lines")
	_check(ring_count <= int(_stats().get("ring_limit", 8)),
		"20 rings stay within the ring budget (%d)" % ring_count)
	# Same-screen pressure: how long the spawn batch took and the frame times that follow it.
	var frame_ms: Array[float] = []
	var last: int = Time.get_ticks_usec()
	for i: int in 12:
		await process_frame
		var now: int = Time.get_ticks_usec()
		frame_ms.append(float(now - last) / 1000.0)
		last = now
	_data["pressure"] = {
		"spawn_batch_us": spawn_us,
		"chunks": chunk_count, "numbers": number_count, "rings": ring_count,
		"frame_ms": frame_ms,
		"max_frame_ms": frame_ms.max() if not frame_ms.is_empty() else 0.0,
	}
	_check(frame_ms.size() > 0, "same-screen pressure frames measured")
	await _shot("budget_pressure")
	_fx.call(&"clear")
	await _frames(1)


func _check_quality() -> void:
	_fx.call(&"set_quality", &"low")
	var low: Dictionary = _stats()
	var high_numbers: int = int(_fx.get(&"max_numbers"))
	var high_chunks: int = int(_fx.get(&"max_chunks"))
	var high_rings: int = int(_fx.get(&"max_rings"))
	_check(int(low.get("chunk_limit", 0)) == int(high_chunks / 2), "low quality halves the chunk budget (%s)" % str(low.get("chunk_limit")))
	_check(int(low.get("number_limit", 0)) == int(high_numbers / 2), "low quality halves the number budget")
	_check(int(low.get("ring_limit", 0)) == int(high_rings / 2), "low quality halves the ring budget")
	_fx.call(&"set_quality", &"high")
	_check(int(_stats().get("chunk_limit", 0)) == high_chunks, "high quality restores the full budget")


func _check_i18n() -> void:
	var text: String = str(i18n.text("fx.squad.boss_phase", "Boss phase {phase}", {"phase": 3}))
	_check(not text.is_empty() and text.contains("3"), "boss phase text formats through i18n")
	var file := FileAccess.open(MSG_PATH, FileAccess.READ)
	var has_key: bool = file != null and file.get_as_text().contains("fx.squad.boss_phase")
	if file != null:
		file.close()
	_check(has_key, "fx.squad.boss_phase exists in localization/messages.json")


# ------------------------------------------------------------------ Part C (real game)

func _part_c() -> void:
	var main_scene: String = str(ProjectSettings.get_setting("application/run/main_scene"))
	change_scene_to_file(main_scene)
	while current_scene == null:
		await process_frame
	await _frames(4)
	var classic: Node = current_scene.get_node_or_null("GameRoot")
	if classic == null:
		_check(false, "classic GameRoot loads for the squad entry")
		return
	var button: Button = classic.get_node("MenuLayer/Menus").call(&"squad_button") as Button
	if button == null:
		_check(false, "英雄小队 menu button available")
		return
	button.pressed.emit()
	var squad: Node = null
	for i: int in 900:
		await process_frame
		squad = current_scene.get_node_or_null("SquadRoot")
		if squad != null:
			await _frames(2)
			var start: Button = squad.get_node("MenuLayer/HeroSelect").get_node("%StartButton") as Button
			if start != null:
				start.pressed.emit()
			break
	_check(squad != null, "SquadRoot enters the real squad mode")
	if squad == null:
		return
	var map: Node = null
	for i: int in 600:
		await RenderingServer.frame_post_draw
		var entered: Node = current_scene.get_node_or_null("SquadRoot")
		map = entered.call(&"current_map") as Node if entered != null else null
		if map != null and bool(map.call(&"is_revealed")):
			break
	_check(map != null, "map 1 revealed in the real run")
	await _frames(6)
	# Wire the module where the lead agent will: under SquadRoot/Effects.
	var effects: Node = squad.get_node_or_null(^"Effects")
	var scene: PackedScene = load(FX_SCENE) as PackedScene
	if effects == null or scene == null:
		_check(false, "SquadRoot/Effects exists for the module")
		return
	_fx = scene.instantiate() as Node3D
	effects.add_child(_fx)
	await _frames(4)
	_camera = root.get_viewport().get_camera_3d()
	var hero: Node3D = squad.call(&"followed_hero") as Node3D
	_check(_camera != null and hero != null, "real run has a shoulder camera and a hero")
	if _camera == null or hero == null:
		return
	var ground: Vector3 = hero.global_position
	var ahead: Vector3 = ground + (-_camera.global_transform.basis.z) * 6.0
	ahead.y = ground.y
	# A real resolved hit in front of the camera.
	var info: HitInfo = HitInfo.new()
	info.target = null
	info.position = ground + Vector3.UP * 1.2 + (-_camera.global_transform.basis.z) * 5.0
	info.normal = (_camera.global_position - info.position).normalized()
	info.direction = -info.normal
	info.damage = 24.0
	info.weapon_id = &"root_slash"
	info.tier = HitInfo.TIER_HEAVY
	_bus("CombatEvents").emit_signal(&"hit_landed", info)
	await _shot("game_hit")
	# A real telegraph ring on the ground in front of the hero.
	_bus("SquadEvents").emit_signal(&"telegraph", hero, &"colossus_slam", ahead, 4.0, 2.0)
	await _shot("game_telegraph")
	await _frames(2)
	_bus("SquadEvents").emit_signal(&"boss_phase", hero, 2)
	await _shot("game_boss_phase")
	_data["game_shots"] = _shots.size()


# ------------------------------------------------------------------ finish

func _finish() -> void:
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["shots"] = _shots
	print("SQ_FX_A_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	if not _failures.is_empty():
		print("SQ_FX_A_FAILURES ", _failures)
	print("SQ_FX_A_DATA ", JSON.stringify(_data))
	# engine-cli check run reads result.json for its status (without it the run is "no_result").
	var f := FileAccess.open(ProjectSettings.globalize_path(_out).path_join("result.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		f.close()
	quit(1 if not _failures.is_empty() else 0)
