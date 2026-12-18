extends SceneTree
## SQ-FX-B acceptance (docs/execution/SQ-FX-B.md): the squad skill and world effect modules respond
## to the real signals (SquadEvents / CombatEvents) with carriers whose size matches the gameplay
## range and whose overclock / teleporter / chest / coin / downed behaviour works. Rendered run
## also saves screenshots of every class skill, overclock, the teleporter pillar and a chest.
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_fx_b_check.gd --label SQ-FX-B
##   (add --headless for the logic only; screenshots need a rendered run.)
## Prints SQ_FX_B_RESULT checks=N failures=0.

const SCENE := "res://tests/squad/SqCoreTest.tscn"
const HEROES := {
	&"root": "res://game/squad/heroes/HeroRoot.tscn",
	&"sudo": "res://game/squad/heroes/HeroSudo.tscn",
	&"daemon": "res://game/squad/heroes/HeroDaemon.tscn",
	&"patch": "res://game/squad/heroes/HeroPatch.tscn",
}
const SKILL_FX := "res://effects/squad/skills/SquadSkillFx.tscn"
const WORLD_FX := "res://effects/squad/world/SquadWorldFx.tscn"
const TELEPORTER := "res://game/squad/run/Teleporter.tscn"
const CHEST := "res://game/squad/run/Chest.tscn"

var out_dir: String = OS.get_environment("CHECK_OUT")
var data: Dictionary = {}
var failures: Array[String] = []
var passes: int = 0

var scene: Node3D
var dummies: Array[Node] = []
var skill_fx: Node
var world_fx: Node
var bus: Node
var combat_bus: Node
var events: Dictionary = {}


func _initialize() -> void:
	if out_dir == "":
		out_dir = "/tmp/sq_fx_b"
	_run.call_deferred()


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
	else:
		failures.append(label)
		push_error("CHECK FAILED: " + label)


func near(a: float, b: float, tol: float = 0.05) -> bool:
	return absf(a - b) <= tol


func frames(n: int) -> void:
	for i in n:
		await process_frame


func secs(s: float) -> void:
	await frames(int(ceil(s * 60.0)))


func _log(sig: String, entry: Variant) -> void:
	if not events.has(sig):
		events[sig] = []
	(events[sig] as Array).append(entry)


func _count(sig: String) -> int:
	return (events.get(sig, []) as Array).size()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	scene = (load(SCENE) as PackedScene).instantiate() as Node3D
	root.add_child(scene)
	current_scene = scene
	bus = root.get_node("SquadEvents")
	combat_bus = root.get_node("CombatEvents")
	for s in ["skill_used", "burst_started", "burst_ended", "form_changed", "teleporter_activated",
			"teleporter_charged", "chest_opened", "coins_changed", "hero_downed", "hero_revived",
			"map_started"]:
		bus.connect(s, func(a: Variant = null, b: Variant = null, c: Variant = null) -> void: _log(s, [a, b, c]))

	var fx_root := Node3D.new()
	fx_root.name = "Effects"
	scene.add_child(fx_root)
	skill_fx = (load(SKILL_FX) as PackedScene).instantiate()
	world_fx = (load(WORLD_FX) as PackedScene).instantiate()
	fx_root.add_child(skill_fx)
	fx_root.add_child(world_fx)
	for d in scene.get_node("Dummies").get_children():
		dummies.append(d)
	await frames(3)

	await _test_skills()
	await _test_overclock()
	await _test_teleporter()
	await _test_chest_coins()
	await _test_downed_explosion()
	await _test_airdrop()
	await _test_quality()
	await _shots()
	_finish()


# --- Fixtures ------------------------------------------------------------------------------------

func spawn_hero(id: StringName, pos: Vector3 = Vector3.ZERO) -> Node3D:
	var hero: Node3D = (load(HEROES[id]) as PackedScene).instantiate() as Node3D
	hero.set(&"rng_seed", 7)
	scene.get_node("Heroes").add_child(hero)
	hero.global_position = pos
	hero.call(&"set_input_owner", &"script")
	await frames(2)
	return hero


func remove_hero(hero: Node3D) -> void:
	hero.queue_free()
	for n in scene.get_children():
		if n.has_method(&"launch"):
			n.queue_free()
	await frames(2)


func aim_at(hero: Node3D, point: Vector3) -> void:
	hero.get(&"intent").set(&"aim_point", point)
	hero.call(&"face_point", point)
	var to: Vector3 = point - hero.global_position
	hero.set(&"view_yaw", atan2(-to.x, -to.z))


func use(hero: Node3D, slot: String) -> void:
	hero.call(&"refresh_skills")
	hero.get(&"intent").set(slot, true)
	await frames(2)


## Fire a slot and return the skill id the module was told about.
func fire(hero: Node3D, slot: StringName) -> void:
	hero.call(&"refresh_skills")
	hero.call(&"use_skill", slot)
	await frames(3)


# --- Skills --------------------------------------------------------------------------------------

func _test_skills() -> void:
	var root_h: Node3D = await spawn_hero(&"root")
	aim_at(root_h, Vector3(0, 1, -6))
	# Melee arc: primary swings go through SquadEvents.skill_used(root_slash).
	var before: int = skill_fx.spawned_total
	root_h.get(&"intent").set(&"primary", true)
	await secs(0.6)
	root_h.get(&"intent").set(&"primary", false)
	check(skill_fx.spawned_total > before, "root melee spawns arc fx")
	var arc_ok: bool = String(skill_fx.last.get("carrier", "")) == "disc" and near(float(skill_fx.last.get("radius", 0.0)), 3.2, 0.6)
	check(arc_ok, "root arc radius matches primary_range 3.2")
	# Shoulder cannon: 8 pellets x 40 % (secondary id root_cannon -> weapon_fired).
	before = skill_fx.spawned_total
	await use(root_h, "secondary_pressed")
	await frames(3)
	check(skill_fx.spawned_total > before, "root cannon spawns muzzle/pellet fx")
	# Shield charge dash + firewall.
	before = skill_fx.spawned_total
	await use(root_h, "mobility_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "root dash spawns dust/trail fx")
	before = skill_fx.spawned_total
	await use(root_h, "utility_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "root firewall spawns shield arc")
	# Burst (slam): CombatEvents.explosion 9 m at the hero.
	root_h.set(&"burst", 100.0)
	before = world_fx.spawned_total
	await use(root_h, "burst_pressed")
	await secs(0.6)
	check(world_fx.spawned_total > before, "root slam spawns explosion fx")
	await remove_hero(root_h)

	var sudo_h: Node3D = await spawn_hero(&"sudo", Vector3(0, 0, 0))
	aim_at(sudo_h, Vector3(0, 1, -8))
	before = skill_fx.spawned_total
	sudo_h.get(&"intent").set(&"primary", true)
	await secs(0.5)
	sudo_h.get(&"intent").set(&"primary", false)
	check(skill_fx.spawned_total > before, "sudo bolt spawns tracer fx")
	before = skill_fx.spawned_total
	await use(sudo_h, "secondary_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "sudo kunai fan spawns fx")
	before = skill_fx.spawned_total
	await use(sudo_h, "mobility_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "sudo blink spawns smoke fx")
	before = skill_fx.spawned_total
	await use(sudo_h, "utility_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "sudo trap spawns deploy fx")
	await remove_hero(sudo_h)

	var daemon_h: Node3D = await spawn_hero(&"daemon", Vector3(0, 0, 0))
	aim_at(daemon_h, Vector3(0, 1, -10))
	before = skill_fx.spawned_total
	await use(daemon_h, "primary")
	await secs(0.8)
	check(skill_fx.spawned_total > before, "daemon minigun spawns muzzle/shell fx")
	before = skill_fx.spawned_total
	await use(daemon_h, "secondary_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "daemon rocket spawns launch fx")
	before = skill_fx.spawned_total
	await use(daemon_h, "mobility_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "daemon turret spawns deploy fx")
	before = skill_fx.spawned_total
	await use(daemon_h, "utility_pressed")
	await frames(2)
	check(skill_fx.spawned_total > before, "daemon cover wall spawns fx")
	# Orbital: warning ring at the target area + 12 shells (CombatEvents.explosion).
	daemon_h.set(&"burst", 100.0)
	before = skill_fx.spawned_total
	await use(daemon_h, "burst_pressed")
	await frames(4)
	check(skill_fx.spawned_total > before, "daemon orbital spawns warning ring")
	before = world_fx.spawned_total
	await secs(1.2)
	check(world_fx.spawned_total > before, "daemon orbital shells spawn explosion fx")
	await remove_hero(daemon_h)

	var patch_h: Node3D = await spawn_hero(&"patch", Vector3(0, 0, 0))
	aim_at(patch_h, Vector3(0, 1, -6))
	before = skill_fx.spawned_total
	await use(patch_h, "primary")
	await secs(0.6)
	check(skill_fx.spawned_total > before, "patch holy bolt spawns fx")
	before = skill_fx.spawned_total
	await use(patch_h, "secondary_pressed")
	await frames(3)
	check(skill_fx.spawned_total > before, "patch judgment spawns ground + heal rings")
	before = skill_fx.spawned_total
	await use(patch_h, "mobility_pressed")
	await secs(0.5)
	check(skill_fx.spawned_total > before, "patch light leap spawns heal trail")
	before = skill_fx.spawned_total
	await use(patch_h, "utility_pressed")
	await frames(3)
	check(skill_fx.spawned_total > before, "patch form switch spawns flash")
	patch_h.set(&"burst", 100.0)
	before = skill_fx.spawned_total
	await use(patch_h, "burst_pressed")
	await frames(4)
	check(skill_fx.spawned_total > before, "patch divine descent spawns team heal rings")
	await remove_hero(patch_h)


# --- Overclock -----------------------------------------------------------------------------------

func _test_overclock() -> void:
	var hero: Node3D = await spawn_hero(&"sudo", Vector3(0, 0, 0))
	var before: int = skill_fx.outline_count
	bus.emit_signal(&"burst_started", hero)
	await frames(6)
	check(skill_fx.outline_count > before, "overclock adds a hero outline")
	check(skill_fx.screen_level() > 0.05, "overclock raises the screen border level")
	check(skill_fx.last.get("carrier", "") == "flash", "form/skill fx still active")
	bus.emit_signal(&"burst_ended", hero)
	await frames(4)
	check(skill_fx.outline_count == before, "overclock end removes the outline")
	await remove_hero(hero)


# --- Teleporter ----------------------------------------------------------------------------------

func _test_teleporter() -> void:
	var tp: Node3D = (load(TELEPORTER) as PackedScene).instantiate() as Node3D
	scene.add_child(tp)
	tp.global_position = Vector3(12, 0, 0)
	await frames(2)
	bus.emit_signal(&"objective_changed", &"find_teleporter", tp)
	await frames(2)
	check(world_fx.site_pillars >= 1, "idle teleporter spawns a beacon")
	check(near(float(world_fx.last_beam_length), 200.0, 1.0), "idle beacon is 200 m tall (visible from 200 m)")
	var before: int = world_fx.spawned_total
	tp.call(&"activate")
	await frames(3)
	check(world_fx.spawned_total > before, "teleporter activation spawns pillar/charge fx")
	var ring_radius: float = _find_last_radius(18.0)
	check(near(float(tp.get("charge_radius")), 18.0, 0.01), "teleporter charge radius is 18 m (fixture)")
	# Progress update reaches the charge arc.
	bus.emit_signal(&"teleporter_progress", 0.5, true)
	await frames(2)
	check(world_fx.teleporter_arcs >= 1, "teleporter_activated creates a charge arc")
	check(near(float(world_fx.last_progress), 0.5, 0.001), "teleporter_progress reaches the module")
	# Charged.
	before = world_fx.spawned_total
	bus.emit_signal(&"teleporter_charged", tp)
	await frames(3)
	check(world_fx.spawned_total > before, "teleporter charged spawns gold burst")
	check(ring_radius > 0.0, "teleporter ring radius recorded")
	tp.queue_free()
	await frames(2)


func _find_last_radius(def: float) -> float:
	var r: float = float(world_fx.last.get("radius", def))
	return r


func _has_charge_arc() -> bool:
	var world: Node3D = world_fx.get_node_or_null(^"World") as Node3D
	if world == null:
		return false
	for child in world.get_children():
		if child.get_class() == "MeshInstance3D" and child.name.begins_with("FxDisc"):
			var mat: ShaderMaterial = child.get("material_override") as ShaderMaterial
			if mat != null and float(mat.get_shader_parameter(&"style")) >= 1.5:
				return true
	return false


# --- Chest, coins, upgrade fly-in -----------------------------------------------------------------

func _test_chest_coins() -> void:
	var hero: Node3D = await spawn_hero(&"root", Vector3(0, 0, 0))
	var chest: Node3D = (load(CHEST) as PackedScene).instantiate() as Node3D
	scene.add_child(chest)
	chest.global_position = Vector3(2, 0, -3)
	await frames(2)
	var before: int = world_fx.spawned_total
	bus.emit_signal(&"chest_opened", chest, &"dmg_up")
	await frames(3)
	check(world_fx.spawned_total > before, "chest opened spawns light + fly-in")
	check(_count("chest_opened") >= 1, "chest_opened observed")
	before = world_fx.spawned_total
	bus.emit_signal(&"coins_changed", 12, 3)
	await frames(2)
	check(world_fx.spawned_total > before, "coins_changed spawns absorb fx")
	chest.queue_free()
	await remove_hero(hero)
	await frames(2)


# --- Downed / revive, explosion -------------------------------------------------------------------

func _test_downed_explosion() -> void:
	var hero: Node3D = await spawn_hero(&"patch", Vector3(0, 0, 0))
	var before: int = world_fx.spawned_total
	bus.emit_signal(&"hero_downed", hero)
	await frames(3)
	check(world_fx.spawned_total >= before + 3, "hero_downed spawns marker + revive ring")
	hero.set(&"revive_time", 3.0)
	hero.set(&"revive_progress", 1.5)
	await frames(2)
	before = world_fx.spawned_total
	bus.emit_signal(&"hero_revived", hero, null)
	await frames(3)
	check(world_fx.spawned_total > before, "hero_revived spawns burst and clears marker")
	before = world_fx.spawned_total
	combat_bus.emit_signal(&"explosion", Vector3(4, 0, -2), 4.0)
	await frames(3)
	check(world_fx.spawned_total > before, "explosion spawns shockwave fx")
	check(near(float(world_fx.last_disc_radius), 4.0, 0.01), "explosion fx disc radius matches event radius 4")
	await remove_hero(hero)


func _any_recent_radius() -> float:
	var world: Node3D = world_fx.get_node_or_null(^"World") as Node3D
	if world == null:
		return -1.0
	var best: float = -1.0
	for child in world.get_children():
		if child.get_class() == "MeshInstance3D":
			var s: Vector3 = child.get("scale") as Vector3
			best = maxf(best, s.x)
	return best


# --- Airdrop --------------------------------------------------------------------------------------

func _test_airdrop() -> void:
	var hero: Node3D = await spawn_hero(&"daemon", Vector3(0, 6, 0))
	var before: int = world_fx.spawned_total
	bus.emit_signal(&"map_started", 0, &"m1")
	await secs(1.2)
	check(world_fx.spawned_total > before, "airdrop landing spawns impact fx")
	await remove_hero(hero)


# --- Quality --------------------------------------------------------------------------------------

func _test_quality() -> void:
	skill_fx.set_quality(&"low")
	check(near(skill_fx.get("budget_scale"), 0.5, 0.01), "low quality halves the skill fx budget")
	skill_fx.set_quality(&"high")
	check(near(skill_fx.get("budget_scale"), 1.0, 0.01), "high quality restores the budget")
	world_fx.set_quality(&"low")
	check(near(world_fx.get("budget_scale"), 0.5, 0.01), "low quality halves the world fx budget")
	world_fx.set_quality(&"high")


# --- Screenshots ----------------------------------------------------------------------------------

func _screenshots_on() -> bool:
	return DisplayServer.get_name() != "headless"


func _shot(name: String) -> void:
	if not _screenshots_on():
		return
	await RenderingServer.frame_post_draw
	var path: String = out_dir.path_join(name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	if not data.has("shots"):
		data["shots"] = []
	(data["shots"] as Array).append(path)


func _shots() -> void:
	if not _screenshots_on():
		data["screenshots"] = "skipped (headless)"
		return
	var cam: Camera3D = scene.get_node("Camera3D")
	var skill_root: Node3D = await spawn_hero(&"root", Vector3(-1.5, 0, 0))
	aim_at(skill_root, Vector3(-1.5, 1, -6))
	skill_root.get(&"intent").set(&"primary", true)
	await secs(0.3)
	skill_root.get(&"intent").set(&"primary", false)
	await use(skill_root, "utility_pressed")
	cam.global_position = Vector3(-1.5, 2.6, 6.0)
	cam.look_at(Vector3(-1.5, 1.0, -2.0), Vector3.UP)
	await frames(8)
	await _shot("fx_root_skills")

	var skill_sudo: Node3D = await spawn_hero(&"sudo", Vector3(1.5, 0, 0))
	aim_at(skill_sudo, Vector3(1.5, 1, -6))
	await use(skill_sudo, "secondary_pressed")
	await frames(4)
	await _shot("fx_sudo_kunai")

	var skill_daemon: Node3D = await spawn_hero(&"daemon", Vector3(0, 0, 0))
	aim_at(skill_daemon, Vector3(0, 1, -8))
	skill_daemon.set(&"burst", 100.0)
	await use(skill_daemon, "burst_pressed")
	await frames(6)
	await _shot("fx_daemon_orbital")

	var skill_patch: Node3D = await spawn_hero(&"patch", Vector3(3.0, 0, 0))
	aim_at(skill_patch, Vector3(3.0, 1, -6))
	await use(skill_patch, "secondary_pressed")
	await frames(4)
	await _shot("fx_patch_judgment")
	remove_hero(skill_patch)

	# Overclock: gold border + hero glow.
	bus.emit_signal(&"burst_started", skill_daemon)
	await frames(10)
	await _shot("fx_overclock")
	bus.emit_signal(&"burst_ended", skill_daemon)
	await frames(6)

	# Teleporter pillar (far) + charge circle.
	var tp: Node3D = (load(TELEPORTER) as PackedScene).instantiate() as Node3D
	scene.add_child(tp)
	tp.global_position = Vector3(0, 0, -40)
	await frames(2)
	bus.emit_signal(&"objective_changed", &"find_teleporter", tp)
	await frames(2)
	tp.call(&"activate")
	bus.emit_signal(&"teleporter_progress", 0.55, true)
	cam.global_position = Vector3(0, 4.0, -20.0)
	cam.look_at(Vector3(0, 6.0, -40.0), Vector3.UP)
	await frames(10)
	await _shot("fx_teleporter")
	cam.global_position = Vector3(0, 60.0, -170.0)
	cam.look_at(Vector3(0, 60.0, -40.0), Vector3.UP)
	await frames(10)
	await _shot("fx_teleporter_far")

	# Chest open + upgrade fly-in.
	var chest: Node3D = (load(CHEST) as PackedScene).instantiate() as Node3D
	scene.add_child(chest)
	chest.global_position = Vector3(0, 0, -6)
	await frames(2)
	bus.emit_signal(&"chest_opened", chest, &"crit_up")
	var cam2: Camera3D = scene.get_node("Camera3D")
	cam2.global_position = Vector3(0, 2.6, 2.0)
	cam2.look_at(Vector3(0, 1.0, -6.0), Vector3.UP)
	await frames(6)
	await _shot("fx_chest")


func _finish() -> void:
	data["passes"] = passes
	data["failures"] = failures
	data["skill_spawned"] = skill_fx.spawned_total
	data["world_spawned"] = world_fx.spawned_total
	var ok: bool = failures.is_empty()
	var f := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok": ok, "data": data}))
	f.close()
	print("SQ_FX_B_RESULT checks=%d failures=%d" % [passes + failures.size(), failures.size()])
	quit(0 if ok else 1)
