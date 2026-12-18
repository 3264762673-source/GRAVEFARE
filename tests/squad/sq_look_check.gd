extends SceneTree
## SQ-LOOK acceptance (D-35 board §2.2): lighting, shadows and the shared toon body shader.
## Rendered run (not --headless):
##   engine-cli check run --project <worktree> --script <worktree>/tests/squad/sq_look_check.gd --label sq-look --resolution 1280x720
##   add `-- perf` (with --realtime) for the map01 ~30-enemy frame-time comparison (new look vs the
##   previous look rebuilt in-process: linear tonemap, old ambient/sun/shadow distance, PBR models,
##   no accent lights).
## Checks: the five maps' effective Environment (Filmic, exposure 1, white 4, ambient 0.25–0.35,
## sky contribution 0, glow threshold ≥ 1.0) and Sun (energy 0.8–1.0, 2 splits, 60–80 m), accent
## lights (≤ 6, unshadowed, no specular), background meshes cast no shadow; root MSAA 2× and the
## graphics tiers (high 2×, medium 2×, low off); directional shadow atlas 2048; every mesh of the
## 4 heroes, 7 enemies and 7 hero weapons uses the toon shader (wrapper and game scenes); SUDO
## stealth keeps the toon material and fades/restores; hit_flash = 1 brightens an enemy on screen.
## Prints SQ_LOOK_RESULT checks=N failures=M and writes result.json.

const LookShots = preload("res://tests/squad/sq_look_shots.gd")

const MAPS: Array[Dictionary] = [
	{"scene": "res://game/squad/maps/map01_neon/Map01Neon.tscn", "label": "map01", "arena": false},
	{"scene": "res://game/squad/maps/map02_dataport/Map02Dataport.tscn", "label": "map02", "arena": false},
	{"scene": "res://game/squad/maps/map03_garden/Map03Garden.tscn", "label": "map03", "arena": false},
	{"scene": "res://game/squad/maps/map04_junkyard/Map04Junkyard.tscn", "label": "map04", "arena": false},
	{"scene": "res://game/squad/maps/arena_core/ArenaCore.tscn", "label": "arena", "arena": true},
]
const HEROES: Array[String] = ["HERO-ROOT", "HERO-SUDO", "HERO-DAEMON", "HERO-PATCH"]
const ENEMIES: Array[String] = ["ENM-SQ-IMP", "ENM-SQ-KEYBOARD", "ENM-SQ-ADMIN", "ENM-SQ-FLY",
	"ENM-SQ-TRENDING", "ENM-SQ-COLOSSUS", "ENM-SQ-ALGORITHM"]
const WEAPONS: Array[String] = ["WPN-SQ-CROSSBOW", "WPN-SQ-GREATSWORD", "WPN-SQ-KUNAI", "WPN-SQ-MACE",
	"WPN-SQ-MINIGUN", "WPN-SQ-SHIELD", "WPN-SQ-TOME"]
const HERO_SCENES: Array[String] = ["HeroRoot", "HeroSudo", "HeroDaemon", "HeroPatch"]
const ENEMY_SCENES: Array[String] = ["Imp", "KeyboardWarrior", "ShieldAdmin", "Flyer", "TrendingBeast",
	"Colossus", "Algorithm"]

var _out: String = OS.get_environment("CHECK_OUT")
var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []
var _perf: bool = OS.get_cmdline_user_args().has("perf")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		printerr("FAIL: " + label)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _rendered() -> bool:
	return DisplayServer.get_name() != "headless"


func _shot(shot_name: String) -> Image:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if not _out.is_empty():
		var path: String = _out.path_join(shot_name + ".png")
		img.save_png(path)
		_shots.append(path)
	return img


func _run() -> void:
	_check(_rendered(), "rendered run (not --headless)")
	if _perf:
		await _perf_compare()
	else:
		_check_project()
		await _check_tiers()
		for cfg: Dictionary in MAPS:
			await _check_map(cfg)
		await _check_models()
		await _check_lineup_and_flash()
		await _check_stealth()
	print("SQ_LOOK_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	if not _out.is_empty():
		var file := FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}, "  "))
		file.close()
	quit(0 if _failures.is_empty() else 1)


# ------------------------------------------------------------------ project and tiers

func _check_project() -> void:
	var atlas: int = int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 0))
	var atlas_mobile: int = int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size.mobile", 0))
	_check(atlas == 2048, "directional shadow atlas 2048 (%d)" % atlas)
	_check(atlas_mobile == 2048, "directional shadow atlas .mobile 2048 (%d)" % atlas_mobile)
	_check(root.get_viewport().msaa_3d == Viewport.MSAA_2X, "root viewport MSAA 2x (%d)" % root.get_viewport().msaa_3d)
	_data["shadow_atlas"] = atlas
	_data["msaa_root"] = root.get_viewport().msaa_3d


func _check_tiers() -> void:
	var quality: Node = (load("res://game/hud/graphics_quality.gd") as GDScript).new() as Node
	root.add_child(quality)
	await _frames(1)
	var tiers: Dictionary = {}
	for tier: StringName in [&"high", &"medium", &"low"]:
		quality.call(&"apply", tier)
		tiers[String(tier)] = root.get_viewport().msaa_3d
	_check(int(tiers["high"]) == Viewport.MSAA_2X, "high tier MSAA 2x")
	_check(int(tiers["medium"]) == Viewport.MSAA_2X, "medium tier MSAA 2x")
	_check(int(tiers["low"]) == Viewport.MSAA_DISABLED, "low tier MSAA off")
	quality.call(&"apply", &"high")
	_check(root.get_viewport().msaa_3d == Viewport.MSAA_2X, "back to high restores MSAA 2x")
	_data["tier_msaa"] = tiers
	quality.queue_free()
	await _frames(1)


# ------------------------------------------------------------------ maps

func _check_map(cfg: Dictionary) -> void:
	var label: String = String(cfg["label"])
	var map: Node3D = (load(String(cfg["scene"])) as PackedScene).instantiate() as Node3D
	root.add_child(map)
	await _frames(4)
	var info: Dictionary = {}
	var we: WorldEnvironment = map.get_node_or_null(^"WorldEnvironment") as WorldEnvironment
	var env: Environment = we.environment if we != null else null
	_check(env != null, label + ": WorldEnvironment has an Environment")
	if env != null:
		var effective: Environment = root.get_viewport().find_world_3d().environment
		_check(effective == env, label + ": map Environment is the effective one")
		_check(env.tonemap_mode == Environment.TONE_MAPPER_FILMIC, label + ": Filmic tonemap")
		_check(is_equal_approx(env.tonemap_exposure, 1.0), label + ": exposure 1.0")
		_check(absf(env.tonemap_white - 4.0) < 0.51, label + ": white ≈ 4.0")
		_check(env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR, label + ": colour ambient")
		_check(env.ambient_light_energy >= 0.25 and env.ambient_light_energy <= 0.35,
				label + ": ambient energy 0.25–0.35 (%.2f)" % env.ambient_light_energy)
		var amb: Color = env.ambient_light_color
		_check(amb.b >= amb.r, label + ": ambient is cool (b ≥ r)")
		_check(is_zero_approx(env.ambient_light_sky_contribution), label + ": sky contribution 0")
		_check(not env.glow_enabled or env.glow_hdr_threshold >= 1.0, label + ": glow threshold ≥ 1.0")
		info["env"] = {"tonemap": env.tonemap_mode, "exposure": env.tonemap_exposure, "white": env.tonemap_white,
			"ambient": amb.to_html(false), "ambient_energy": env.ambient_light_energy,
			"sky_contribution": env.ambient_light_sky_contribution, "glow": env.glow_enabled,
			"glow_threshold": env.glow_hdr_threshold, "glow_intensity": env.glow_intensity}
	var sun: DirectionalLight3D = map.get_node_or_null(^"Sun") as DirectionalLight3D
	_check(sun != null, label + ": Sun exists")
	if sun != null:
		_check(sun.light_energy >= 0.8 and sun.light_energy <= 1.0, label + ": sun energy 0.8–1.0 (%.2f)" % sun.light_energy)
		_check(sun.shadow_enabled, label + ": sun casts shadows")
		_check(sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, label + ": 2 shadow splits")
		_check(sun.directional_shadow_max_distance >= 60.0 and sun.directional_shadow_max_distance <= 80.0,
				label + ": shadow distance 60–80 m (%.0f)" % sun.directional_shadow_max_distance)
		var dir: Vector3 = -sun.global_transform.basis.z
		info["sun"] = {"energy": sun.light_energy, "color": sun.light_color.to_html(false),
			"elevation_deg": snappedf(rad_to_deg(asin(-dir.y)), 0.1), "distance": sun.directional_shadow_max_distance,
			"bias": sun.shadow_bias, "normal_bias": sun.shadow_normal_bias}
	var lights: Array[Node] = map.find_children("*", "Light3D", true, false)
	var accents: Array[OmniLight3D] = []
	for node: Node in lights:
		if node is OmniLight3D or node is SpotLight3D:
			var light: Light3D = node as Light3D
			_check(not light.shadow_enabled, label + ": local light %s unshadowed" % light.name)
			_check(is_zero_approx(light.light_specular), label + ": local light %s has no specular" % light.name)
			if node is OmniLight3D:
				accents.append(node as OmniLight3D)
	_check(accents.size() >= 3 and accents.size() <= 6, label + ": 3–6 accent lights (%d)" % accents.size())
	info["accent_lights"] = accents.size()
	var bg: Node = map.get_node_or_null(^"Background")
	var casting: int = 0
	if bg != null:
		for node: Node in bg.find_children("*", "GeometryInstance3D", true, false):
			if (node as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				casting += 1
	_check(casting == 0, label + ": background casts no shadows (%d casting)" % casting)
	info["background_casting"] = casting
	if _rendered():
		var cam := Camera3D.new()
		cam.fov = 60.0
		cam.far = 3000.0
		map.add_child(cam)
		cam.make_current()
		var poses: Array[PackedVector3Array] = LookShots.views(map, bool(cfg["arena"]))
		for i in poses.size():
			cam.global_position = poses[i][0]
			cam.look_at(poses[i][1], Vector3.UP)
			await _frames(8)
			await _shot("after_%s_%s" % [label, "play" if i == 0 else "node"])
	_data[label] = info
	map.queue_free()
	await _frames(3)


# ------------------------------------------------------------------ toon models

func _wrapper(id: String) -> Node3D:
	return (load("res://assets/models/%s/%s.tscn" % [id, id]) as PackedScene).instantiate() as Node3D


func _all_toon(node: Node, label: String) -> int:
	var toon_fx: GDScript = load("res://effects/squad/toon/squad_toon_fx.gd") as GDScript
	var meshes: Array[Node] = node.find_children("*", "MeshInstance3D", true, false)
	var toon: int = 0
	for m: Node in meshes:
		if bool(toon_fx.call(&"uses_toon", m as MeshInstance3D)):
			toon += 1
	_check(meshes.size() > 0 and toon == meshes.size(), "%s: all %d meshes toon (%d)" % [label, meshes.size(), toon])
	return toon


func _check_models() -> void:
	var counts: Dictionary = {}
	for id: String in WEAPONS + ENEMIES + HEROES:
		var node: Node3D = _wrapper(id)
		root.add_child(node)
		counts[id] = _all_toon(node, id)
		var mat: Resource = load("res://assets/models/%s/%s_toon.tres" % [id, id])
		_check(mat is ShaderMaterial, id + ": _toon.tres is a ShaderMaterial")
		node.queue_free()
	var toon_fx: GDScript = load("res://effects/squad/toon/squad_toon_fx.gd") as GDScript
	for i in HERO_SCENES.size():
		var hero: Node = (load("res://game/squad/heroes/%s.tscn" % HERO_SCENES[i]) as PackedScene).instantiate()
		var model: Node = hero.get_node_or_null(^"Model")
		var n: int = (toon_fx.call(&"toon_meshes", model) as Array).size() if model != null else 0
		_check(n == int(counts[HEROES[i]]), "%s game scene keeps %d toon meshes (%d)" % [HERO_SCENES[i], int(counts[HEROES[i]]), n])
		hero.free()
	for i in ENEMY_SCENES.size():
		var enemy: Node = (load("res://game/squad/enemies/%s.tscn" % ENEMY_SCENES[i]) as PackedScene).instantiate()
		var model: Node = enemy.get_node_or_null(^"Model")
		var n: int = (toon_fx.call(&"toon_meshes", model) as Array).size() if model != null else 0
		_check(n == int(counts[ENEMIES[i]]), "%s game scene keeps %d toon meshes (%d)" % [ENEMY_SCENES[i], int(counts[ENEMIES[i]]), n])
		enemy.free()
	_data["toon_meshes"] = counts
	await _frames(2)


## Character close-up on map01 at SquadStart_1: 4 heroes and 3 enemies in the real map light.
## Then hit_flash = 1 on the Imp must raise its on-screen brightness.
func _check_lineup_and_flash() -> void:
	var map: Node3D = (load(MAPS[0]["scene"]) as PackedScene).instantiate() as Node3D
	root.add_child(map)
	await _frames(4)
	var start: Node3D = (map.call(&"squad_starts") as Array)[0] as Node3D
	var base: Vector3 = start.global_position
	var line: Node3D = Node3D.new()
	map.add_child(line)
	line.global_position = base
	var ids: Array[String] = []
	ids.append_array(HEROES)
	ids.append_array(["ENM-SQ-IMP", "ENM-SQ-KEYBOARD", "ENM-SQ-ADMIN"])
	var imp: Node3D = null
	for i in ids.size():
		var node: Node3D = _wrapper(ids[i])
		line.add_child(node)
		node.position = Vector3(-4.2 + 1.4 * float(i), 0.0, 0.0)
		node.rotation.y = deg_to_rad(20.0)
		if ids[i] == "ENM-SQ-IMP":
			imp = node
	var cam := Camera3D.new()
	cam.fov = 50.0
	map.add_child(cam)
	cam.make_current()
	cam.global_position = base + Vector3(0.0, 1.6, 7.5)
	cam.look_at(base + Vector3(0.0, 0.9, 0.0), Vector3.UP)
	await _frames(10)
	if not _rendered():
		map.queue_free()
		return
	var before: Image = await _shot("lineup_toon")
	var imp_px: Vector2 = cam.unproject_position(imp.global_position + Vector3(0.0, 0.5, 0.0))
	var rect := Rect2i(Vector2i(imp_px) - Vector2i(28, 28), Vector2i(56, 56))
	var lum_before: float = _luma(before, rect)
	var toon_fx: GDScript = load("res://effects/squad/toon/squad_toon_fx.gd") as GDScript
	var took: int = int(toon_fx.call(&"set_param", imp, &"hit_flash", 1.0))
	await _frames(2)
	var after: Image = await _shot("lineup_hit_flash")
	var lum_after: float = _luma(after, rect)
	_check(took > 0, "hit_flash reaches the Imp toon meshes (%d)" % took)
	_check(lum_after > lum_before + 0.08, "hit_flash = 1 brightens the Imp (%.3f -> %.3f)" % [lum_before, lum_after])
	_data["hit_flash_luma"] = [snappedf(lum_before, 0.001), snappedf(lum_after, 0.001)]
	map.queue_free()
	await _frames(3)


func _luma(img: Image, rect: Rect2i) -> float:
	var sum: float = 0.0
	var n: int = 0
	var r: Rect2i = rect.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	for y in range(r.position.y, r.end.y, 2):
		for x in range(r.position.x, r.end.x, 2):
			sum += img.get_pixel(x, y).get_luminance()
			n += 1
	return sum / float(maxi(n, 1))


func _check_stealth() -> void:
	var hero: Node3D = (load("res://game/squad/heroes/HeroSudo.tscn") as PackedScene).instantiate() as Node3D
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 1.0, 40.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	root.add_child(floor_body)
	root.add_child(hero)
	await _frames(6)
	var toon_fx: GDScript = load("res://effects/squad/toon/squad_toon_fx.gd") as GDScript
	var model: Node = hero.get_node(^"Model")
	var meshes: Array = toon_fx.call(&"toon_meshes", model) as Array
	var total: int = model.find_children("*", "MeshInstance3D", true, false).size()
	_check(meshes.size() == total and total > 0, "sudo: toon before stealth (%d/%d)" % [meshes.size(), total])
	hero.call(&"add_buff", &"stealth", 3.0)
	await _frames(4)
	var faded: int = 0
	for m: MeshInstance3D in meshes:
		if m.transparency > 0.3 and m.transparency < 1.0 and bool(toon_fx.call(&"uses_toon", m)):
			faded += 1
	_check(faded == meshes.size(), "sudo: stealth fades every toon mesh and keeps the toon material (%d)" % faded)
	hero.call(&"clear_buff", &"stealth")
	await _frames(4)
	var restored: int = 0
	for m: MeshInstance3D in meshes:
		if is_zero_approx(m.transparency) and bool(toon_fx.call(&"uses_toon", m)) \
				and m.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			restored += 1
	_check(restored == meshes.size(), "sudo: stealth off restores opaque toon with shadows (%d)" % restored)
	hero.queue_free()
	floor_body.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ performance

func _perf_compare() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var map: Node3D = (load(MAPS[0]["scene"]) as PackedScene).instantiate() as Node3D
	root.add_child(map)
	await _frames(4)
	var start: Node3D = (map.call(&"squad_starts") as Array)[0] as Node3D
	var base: Vector3 = start.global_position
	var poses: Array[PackedVector3Array] = LookShots.views(map, false)
	var fwd: Vector3 = (poses[0][1] - poses[0][0])
	fwd.y = 0.0
	fwd = fwd.normalized()
	var side: Vector3 = fwd.cross(Vector3.UP)
	var crowd: Node3D = Node3D.new()
	map.add_child(crowd)
	var kinds: Array[String] = ["ENM-SQ-IMP", "ENM-SQ-IMP", "ENM-SQ-KEYBOARD", "ENM-SQ-FLY", "ENM-SQ-ADMIN"]
	for i in 30:
		var node: Node3D = _wrapper(kinds[i % kinds.size()])
		crowd.add_child(node)
		node.global_position = base + fwd * (6.0 + float(i / 6) * 3.0) + side * (-7.5 + float(i % 6) * 3.0) \
				+ (Vector3.UP * 2.0 if kinds[i % kinds.size()] == "ENM-SQ-FLY" else Vector3.ZERO)
	for id: String in HEROES:
		var hero: Node3D = _wrapper(id)
		crowd.add_child(hero)
		hero.global_position = base + side * (float(HEROES.find(id)) - 1.5) * 1.5
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 3000.0
	map.add_child(cam)
	cam.make_current()
	cam.global_position = poses[0][0]
	cam.look_at(poses[0][1], Vector3.UP)
	await _frames(30)
	await _shot("perf_new")
	var new_look: Dictionary = await _sample_frames(300)
	# Previous look, rebuilt in-process from the pre-SQ-LOOK values (map01 palette, commit 9ac055c).
	var env: Environment = (map.get_node(^"WorldEnvironment") as WorldEnvironment).environment
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.ambient_light_energy = 0.7
	env.ambient_light_color = Color("#b9aed0")
	env.ambient_light_sky_contribution = 1.0
	env.glow_enabled = false
	var sun: DirectionalLight3D = map.get_node(^"Sun") as DirectionalLight3D
	sun.light_energy = 1.2
	sun.directional_shadow_max_distance = 110.0
	(map.get_node(^"AccentLights") as Node3D).visible = false
	for m: Node in crowd.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).material_override = null
	await _frames(30)
	await _shot("perf_old")
	var old_look: Dictionary = await _sample_frames(300)
	_data["perf"] = {"enemies": 30, "heroes": 4, "new": new_look, "old": old_look,
		"note": "macOS M2 Compatibility, vsync off, 1 rendered window; desktop only, not a phone measurement"}
	_check(float(new_look["avg_ms"]) > 0.0 and float(old_look["avg_ms"]) > 0.0, "perf samples taken")
	print("SQ_LOOK_PERF new=%s old=%s" % [JSON.stringify(new_look), JSON.stringify(old_look)])
	map.queue_free()
	await _frames(2)


func _sample_frames(count: int) -> Dictionary:
	var vp: RID = root.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var times: Array[float] = []
	var gpu: float = 0.0
	var last: int = Time.get_ticks_usec()
	for i in count:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	times.sort()
	var sum: float = 0.0
	for t: float in times:
		sum += t
	return {"avg_ms": snappedf(sum / float(times.size()), 0.01),
		"p95_ms": snappedf(times[int(float(times.size()) * 0.95)], 0.01),
		"max_ms": snappedf(times[times.size() - 1], 0.01),
		"gpu_avg_ms": snappedf(gpu / float(count), 0.01),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)}
