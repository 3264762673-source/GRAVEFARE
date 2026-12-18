extends SceneTree
## SQ-ENEMY check (docs/execution/SQ-ENEMY.md 验收): five normal enemies, the guardian 热搜巨兽 and
## the final boss 算法 against SquadHero stand-ins (tests/squad/TestHero.tscn) on
## tests/squad/SqEnemyTest.tscn. Covers: spawn event, perception (sight ray, wall, hearing, pack
## alert), telegraph event + duration per design.md §5, attack reaching take_damage, death through
## CombatRules; admin shield links (10 m) and router weak point (x2); colossus slam knockback and
## charge; flyer keeps ~15 m; taunt and stealth; boss phases at 50 % / 20 %, every judgment radius
## equals a telegraph radius; algorithm tiles warn 1.5 s before they drop; 40-enemy AI cost;
## a size line-up screenshot (rendered runs only).
##   engine-cli check run --project <wt> --script <wt>/tests/squad/sq_enemy_check.gd --label SQ-ENEMY --timeout 500
## Prints SQ_ENEMY_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const E := "res://game/squad/enemies/"
const FRAME := 1.0 / 60.0

var u: Variant
var actors: Node3D
var tiles: Array[Node] = []
var telegraphs: Array[Dictionary] = []
var damages: Array[Dictionary] = []
var spawned: Array[Node] = []
var kills: Array[Node] = []
var phases: Array[Dictionary] = []
var defeated: Array[Node] = []
var hit_info_script: Script
var rules: Script


func _initialize() -> void:
	_run.call_deferred()


func _now() -> float:
	return float(Engine.get_physics_frames()) * FRAME


func _run() -> void:
	u = Util.new(self)
	hit_info_script = load("res://game/core/hit_info.gd")
	rules = load("res://game/core/combat_rules.gd")
	var scene: Node = (load("res://tests/squad/SqEnemyTest.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	actors = scene.get_node("Actors")
	tiles = scene.get_node("ArenaTiles").get_children()
	var squad_events: Node = root.get_node("SquadEvents")
	squad_events.telegraph.connect(func(enemy: Node3D, kind: StringName, pos: Vector3, radius: float, duration: float) -> void:
		telegraphs.append({"enemy": enemy, "kind": kind, "pos": pos, "radius": radius, "duration": duration, "t": _now()}))
	squad_events.hero_damaged.connect(func(hero: Node3D, amount: float, from: Vector3) -> void:
		damages.append({"hero": hero, "amount": amount, "from": from, "t": _now()}))
	squad_events.enemy_spawned.connect(func(e: Node3D) -> void: spawned.append(e))
	squad_events.boss_phase.connect(func(b: Node3D, p: int) -> void: phases.append({"boss": b, "phase": p, "t": _now()}))
	squad_events.boss_defeated.connect(func(b: Node3D) -> void: defeated.append(b))
	root.get_node("CombatEvents").enemy_killed.connect(func(e: Node3D, _info: Object) -> void: kills.append(e))
	await u.frames(5)
	await _lineup()
	await _models()
	await _perception()
	await _imp()
	await _flyer()
	await _keyboard()
	await _admin()
	await _colossus()
	await _taunt_stealth()
	await _trending()
	await _algorithm()
	await _performance()
	u.finish("SQ_ENEMY_RESULT")


# --- helpers -----------------------------------------------------------------------------------

func _spawn(scene_name: String, pos: Vector3, props: Dictionary = {}) -> Variant:
	var node: Node3D = (load(E + scene_name + ".tscn") as PackedScene).instantiate()
	for key: String in props:
		node.set(key, props[key])
	actors.add_child(node)
	node.global_position = pos
	return node


func _hero(pos: Vector3) -> Variant:
	var hero: Node3D = (load("res://tests/squad/TestHero.tscn") as PackedScene).instantiate()
	actors.add_child(hero)
	hero.global_position = pos
	return hero


func _clear() -> void:
	for child: Node in actors.get_children():
		child.queue_free()
	await u.frames(3)
	telegraphs.clear()
	damages.clear()
	spawned.clear()
	kills.clear()
	phases.clear()


func _wait(cond: Callable, seconds: float) -> bool:
	var frames: int = int(seconds * 60.0)
	for i: int in frames:
		if cond.call():
			return true
		await physics_frame
	return bool(cond.call())


func _tele(enemy: Object, kind: StringName = &"") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: Dictionary in telegraphs:
		if t["enemy"] == enemy and (kind == &"" or t["kind"] == kind):
			out.append(t)
	return out


func _hits(hero: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d: Dictionary in damages:
		if d["hero"] == hero:
			out.append(d)
	return out


## One hero hit through CombatRules (the real damage path). Returns the HitInfo.
func _strike(enemy: Variant, attacker: Variant, damage: float, at: Vector3 = Vector3.ZERO) -> Variant:
	var info: Variant = hit_info_script.new()
	info.attacker = attacker
	info.target = enemy
	info.damage = damage
	info.position = at if at != Vector3.ZERO else enemy.call(&"aim_point")
	info.direction = Vector3.FORWARD
	info.weapon_id = &"test"
	rules.call(&"resolve", info)
	return info


func _kill(enemy: Variant, attacker: Variant, label: String) -> void:
	var info: Variant = _strike(enemy, attacker, 1.0e7)
	u.check(bool(info.killed) and not bool(enemy.call(&"is_alive")), label + ": killed through CombatRules")
	u.check(kills.has(enemy), label + ": CombatEvents.enemy_killed sent")
	var model: Node3D = enemy.get_node_or_null("Model")
	# SQ-VFX2: the body now dissolves (hidden when the dissolve ends) instead of vanishing at once.
	var body_fx: Node = enemy.get_node_or_null("SquadBodyFx")
	var dissolving: bool = body_fx != null and bool(body_fx.get(&"dissolving"))
	u.check(model == null or not model.visible or dissolving, label + ": body shattered (hidden or dissolving)")


## Telegraph found -> duration matches design -> the attack hits the hero no earlier than it.
func _attack_cycle(enemy: Variant, hero: Variant, kind: StringName, duration: float, label: String, within: float) -> void:
	var ok_tele: bool = await _wait(func() -> bool: return not _tele(enemy, kind).is_empty(), within)
	u.check(ok_tele, label + ": telegraph event " + String(kind))
	if not ok_tele:
		return
	var t: Dictionary = _tele(enemy, kind)[0]
	u.check(absf(float(t["duration"]) - duration) < 0.01, "%s: telegraph lasts %.2f s (got %.2f)" % [label, duration, float(t["duration"])])
	var ok_hit: bool = await _wait(func() -> bool:
		for d: Dictionary in _hits(hero):
			if float(d["t"]) >= float(t["t"]):
				return true
		return false, duration + 4.0)
	u.check(ok_hit, label + ": the attack hits the hero (take_damage)")
	if ok_hit:
		var first: float = INF
		for d: Dictionary in _hits(hero):
			if float(d["t"]) >= float(t["t"]):
				first = minf(first, float(d["t"]))
		u.data[label + "_telegraph_to_hit_s"] = snappedf(first - float(t["t"]), 0.001)
		u.check(first - float(t["t"]) >= duration - FRAME * 1.5, label + ": the hit lands after the full telegraph")


## Every logged judgment of `boss` uses the radius of a telegraph of the same kind.
func _judgments_match(boss: Variant, label: String) -> void:
	var log: Array = boss.get(&"judgment_log")
	var bad: Array[String] = []
	var kinds: Dictionary = {}
	for j: Dictionary in log:
		kinds[j["attack"]] = true
		var found: bool = false
		for t: Dictionary in _tele(boss, j["attack"]):
			if absf(float(t["radius"]) - float(j["radius"])) < 0.001:
				found = true
				break
		if not found:
			bad.append("%s r=%.2f" % [j["attack"], float(j["radius"])])
	u.data[label + "_judged_moves"] = kinds.keys().map(func(k: StringName) -> String: return String(k))
	u.check(bad.is_empty(), label + ": every judgment radius equals its telegraph radius " + str(bad))


# --- line-up ------------------------------------------------------------------------------------

func _lineup() -> void:
	var row: Array = [["hero", -15.5], ["Imp", -14.0], ["Flyer", -12.0], ["KeyboardWarrior", -9.5],
			["ShieldAdmin", -7.0], ["Colossus", -1.5], ["TrendingBeast", 7.5], ["Algorithm", 19.5]]
	var nodes: Array = []
	for entry: Array in row:
		var node: Variant
		if entry[0] == "hero":
			node = _hero(Vector3(entry[1], 0.0, 0.0))
			node.set(&"process_mode", Node.PROCESS_MODE_DISABLED)
		else:
			node = _spawn(entry[0], Vector3(entry[1], 0.0, 0.0), {"drop_height": 0.0} if entry[0] == "TrendingBeast" else {})
		nodes.append(node)
	await u.frames(4)
	for node: Variant in nodes:
		node.set(&"process_mode", Node.PROCESS_MODE_DISABLED)
		# Models face -Z; turn them to the camera (at +Z) with a slight three-quarter angle.
		(node as Node3D).rotation.y = PI - 0.35
		var tag := Label3D.new()
		tag.text = "%s %.1fm" % [String(node.get(&"def").get(&"id")) if node.has_method(&"aim_point") else "hero", float(node.get(&"def").get(&"height")) if node.has_method(&"aim_point") else 1.8]
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.pixel_size = 0.012
		tag.modulate = Color(0.05, 0.05, 0.08)
		tag.outline_size = 0
		var radius: float = float(node.get(&"def").get(&"radius")) if node.has_method(&"aim_point") else 0.4
		actors.add_child(tag)
		tag.global_position = Vector3((node as Node3D).global_position.x, 0.3, radius + 1.2)
	var heights: Dictionary = {}
	for node: Variant in nodes:
		if node.has_method(&"aim_point"):
			heights[String(node.get(&"def").get(&"id"))] = node.get(&"def").get(&"height")
	u.data["lineup_heights"] = heights
	u.check(spawned.size() >= 7, "every enemy announces SquadEvents.enemy_spawned")
	var classes: Dictionary = {}
	for node: Variant in nodes:
		if node.has_method(&"aim_point"):
			classes[String(node.get(&"size_class"))] = true
	u.check(classes.size() == 4, "size classes small/medium/large/boss all present " + str(classes.keys()))
	var cam: Camera3D = current_scene.get_node("Camera3D")
	cam.global_position = Vector3(3.0, 5.5, 31.0)
	cam.look_at(Vector3(3.0, 4.0, 0.0))
	await u.frames(2)
	var shot: String = await u.screenshot("size_lineup")
	u.data["lineup_screenshot"] = shot
	cam.global_position = Vector3(0.0, 40.0, 40.0)
	cam.look_at(Vector3.ZERO)
	await _clear()


# --- perception -----------------------------------------------------------------------------

# --- formal models (SQ-ENEMY-2) -----------------------------------------------------------------

const MODELS := {
	"Imp": {"asset": "ENM-SQ-IMP", "height": 0.8, "bottom": 0.0, "anchors": ["HeadAnchor"]},
	"Flyer": {"asset": "ENM-SQ-FLY", "height": 0.8, "bottom": 2.6, "anchors": ["HeadAnchor"]},
	"KeyboardWarrior": {"asset": "ENM-SQ-KEYBOARD", "height": 2.0, "bottom": 0.0, "anchors": ["HeadAnchor"]},
	"ShieldAdmin": {"asset": "ENM-SQ-ADMIN", "height": 2.0, "bottom": 0.0, "anchors": ["HeadAnchor", "RouterAnchor"]},
	"Colossus": {"asset": "ENM-SQ-COLOSSUS", "height": 5.0, "bottom": 0.0, "anchors": ["HeadAnchor", "FistAnchor_L", "FistAnchor_R"]},
	"TrendingBeast": {"asset": "ENM-SQ-TRENDING", "height": 10.0, "bottom": 0.0, "anchors": ["HeadAnchor", "FistAnchor_L", "FistAnchor_R"]},
	"Algorithm": {"asset": "ENM-SQ-ALGORITHM", "height": 10.0, "bottom": 4.0, "anchors": ["HeadAnchor", "EyeAnchor"]},
}
## Wind-ups whose clip impact frame must line up with the telegraph end: [scene, attack, clip,
## clip time at telegraph end, telegraph seconds, hero distance].
const SYNC := [
	["Imp", &"imp_bite", &"clips/windup", 0.5, 0.5, 1.0],
	["Flyer", &"flyer_orb", &"clips/windup", 0.6, 0.6, 15.0],
	["KeyboardWarrior", &"keyboard_laser", &"clips/attack_laser", 0.8, 0.8, 14.0],
	["KeyboardWarrior", &"keyboard_slam", &"clips/attack_slam", 1.77, 0.8, 1.6],
	["ShieldAdmin", &"admin_bolt", &"clips/attack_link", 0.8, 0.8, 16.0],
	["Colossus", &"colossus_slam", &"clips/attack_pound", 1.78, 1.2, 5.5],
]


## Lowest point and height of the visible meshes, skinned vertices included (posed).
func _mesh_bounds(node: Node) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for child: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree() or String(mi.name).begins_with("TelegraphGlow"):
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		if mi.skin != null:
			var skel: Skeleton3D = mi.get_node_or_null(mi.skeleton) as Skeleton3D
			if skel != null:
				var arrays: Array = mi.mesh.surface_get_arrays(0)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
				var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
				var per: int = bones.size() / maxi(1, verts.size())
				var mn: Vector3 = Vector3.INF
				var mx: Vector3 = -Vector3.INF
				for i: int in range(0, verts.size(), 7):
					var p: Vector3 = Vector3.ZERO
					for k: int in per:
						var w: float = weights[i * per + k]
						if w <= 0.0:
							continue
						var bind_i: int = bones[i * per + k]
						var bone: int = mi.skin.get_bind_bone(bind_i)
						if bone < 0:
							bone = skel.find_bone(mi.skin.get_bind_name(bind_i))
						p += w * (skel.global_transform * skel.get_bone_global_pose(bone) * mi.skin.get_bind_pose(bind_i) * verts[i])
					mn = mn.min(p)
					mx = mx.max(p)
				b = AABB(mn, mx - mn)
		box = b if first else box.merge(b)
		first = false
	return box


func _models() -> void:
	for scene_name: String in MODELS:
		var spec: Dictionary = MODELS[scene_name]
		var e: Variant = _spawn(scene_name, Vector3(0.0, 0.0, 0.0), {"drop_height": 0.0} if scene_name == "TrendingBeast" else {})
		await u.frames(3)
		var model: Node3D = e.get_node("Model")
		var wrapper: String = "res://assets/models/%s/%s.tscn" % [spec["asset"], spec["asset"]]
		u.check(model.scene_file_path == wrapper, "%s: Model is the %s wrapper instance" % [scene_name, spec["asset"]])
		u.check(model.scale.is_equal_approx(Vector3.ONE) and model.position.is_zero_approx(), "%s: wrapper delivery scale applied once (no extra transform)" % scene_name)
		var box: AABB = _mesh_bounds(model)
		u.data["model_" + scene_name] = {"height": snappedf(box.size.y, 0.01), "bottom": snappedf(box.position.y, 0.01)}
		u.check(absf(box.size.y - float(spec["height"])) <= float(spec["height"]) * 0.15, "%s: model height %.2f m vs %.1f m" % [scene_name, box.size.y, float(spec["height"])])
		u.check(absf(box.position.y - float(spec["bottom"])) <= maxf(0.08, float(spec["height"]) * 0.05), "%s: model bottom %.2f m vs %.1f m" % [scene_name, box.position.y, float(spec["bottom"])])
		for anchor: String in spec["anchors"]:
			var marker: Node3D = model.find_child(anchor, true, false) as Node3D
			u.check(marker != null, "%s: model anchor %s present" % [scene_name, anchor])
		var head: Node3D = e.get(&"head_anchor")
		u.check(head != null and model.is_ancestor_of(head), "%s: head_anchor is the model's own HeadAnchor" % scene_name)
		var animator: Node = e.get_node_or_null("Animator")
		u.check(animator != null and animator.get(&"player") != null, "%s: EnemyAnimator drives the wrapper AnimationPlayer" % scene_name)
		var glows: Array = e.get(&"telegraph_glows")
		u.check(not glows.is_empty() and glows.all(func(g: Node3D) -> bool: return not g.visible), "%s: telegraph glow exists and is hidden at rest" % scene_name)
		var ap: AnimationPlayer = animator.get(&"player") if animator != null else null
		if ap != null:
			# The algorithm keeps orbiting while idle, so it may already walk its move loop.
			var rest_ok: bool = String(ap.current_animation) == "clips/idle" or (scene_name == "Algorithm" and String(ap.current_animation) == "clips/move")
			u.check(rest_ok, "%s: locomotion clip at rest (%s)" % [scene_name, ap.current_animation])
			for c: Resource in animator.get(&"cues"):
				u.check(ap.has_animation(c.get(&"clip")), "%s: cue %s clip %s exists" % [scene_name, c.get(&"attack"), c.get(&"clip")])
		e.queue_free()
		await u.frames(2)
	await _router_alignment()
	await _locomotion_sync()
	await _hit_section()
	for entry: Array in SYNC:
		await _windup_sync(entry)
	await _clear()


## The weak-point hitbox stays on the RouterAnchor while the admin walks and casts.
func _router_alignment() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, 16.0))
	var admin: Variant = _spawn("ShieldAdmin", Vector3(0.0, 0.0, 0.0))
	var worst: float = 0.0
	for i: int in 90:
		await physics_frame
		var anchor: Node3D = admin.get_node("Model").find_child("RouterAnchor", true, false)
		var hitbox: Node3D = admin.get_node("RouterHitbox")
		worst = maxf(worst, anchor.global_position.distance_to(hitbox.global_position))
	u.data["admin_router_hitbox_offset_max_m"] = snappedf(worst, 0.001)
	u.check(worst < 0.05, "admin: router weak-point hitbox follows RouterAnchor (max %.3f m)" % worst)
	var back: Vector3 = (admin.get_node("RouterHitbox") as Node3D).global_position - (admin as Node3D).global_position
	var forward: Vector3 = -(admin as Node3D).global_basis.z
	u.check(back.dot(forward) < -0.15, "admin: router sits on the back (%.2f m behind)" % -back.dot(forward))
	await _clear()


## Walk playback is scaled so the planted foot matches the body speed.
func _locomotion_sync() -> void:
	var refs: Dictionary = {}
	for scene_name: String in ["Imp", "KeyboardWarrior", "ShieldAdmin", "Colossus", "TrendingBeast"]:
		var hero: Variant = _hero(Vector3(0.0, 0.0, -30.0))
		var e: Variant = _spawn(scene_name, Vector3(0.0, 0.0, 10.0), {"drop_height": 0.0} if scene_name == "TrendingBeast" else {})
		var moving: bool = await _wait(func() -> bool: return Vector2(e.get(&"velocity").x, e.get(&"velocity").z).length() > 1.0, 2.0)
		await u.frames(10)
		var animator: Node = e.get_node("Animator")
		var ap: AnimationPlayer = animator.get(&"player")
		var speed: float = Vector2(e.get(&"velocity").x, e.get(&"velocity").z).length()
		var expected: float = float(animator.call(&"move_scale_for", speed))
		refs[scene_name] = {"speed": snappedf(speed, 0.01), "clip": String(ap.current_animation), "scale": snappedf(ap.speed_scale, 0.01),
				"foot_speed": snappedf(ap.speed_scale * float(animator.get(&"move_reference_speed")), 0.01)}
		u.check(moving and String(ap.current_animation) == "clips/move", "%s: move clip while chasing" % scene_name)
		u.check(absf(ap.speed_scale - expected) < 0.01 and absf(ap.speed_scale * float(animator.get(&"move_reference_speed")) - speed) < 0.15 * speed,
				"%s: walk playback x%.2f matches %.1f m/s (no foot sliding)" % [scene_name, ap.speed_scale, speed])
		await _clear()
	u.data["locomotion"] = refs


## A light hit plays only the first part of the long humanoid hit clip, then walking resumes.
func _hit_section() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, -30.0))
	var kb: Variant = _spawn("KeyboardWarrior", Vector3(0.0, 0.0, 10.0))
	await _wait(func() -> bool: return kb.get(&"state") == &"chase", 2.0)
	await u.frames(20)
	_strike(kb, hero, 1.0)
	var ap: AnimationPlayer = kb.get_node("Animator").get(&"player")
	await physics_frame
	u.check(String(ap.current_animation) == "clips/hit", "keyboard: a light hit plays the hit clip (%s)" % ap.current_animation)
	var still_chasing: bool = kb.get(&"state") == &"chase"
	var back: bool = await _wait(func() -> bool: return String(ap.current_animation) == "clips/move", 0.6)
	u.check(still_chasing and back, "keyboard: hit flinch lasts about 0.4 s of the 1.63 s clip and does not stop the chase")
	await _clear()


## At the moment the telegraph ends the wind-up clip is at its impact frame.
func _windup_sync(entry: Array) -> void:
	var scene_name: String = entry[0]
	var hero: Variant = _hero(Vector3(0.0, 0.0, 0.0))
	var e: Variant = _spawn(scene_name, Vector3(0.0, 0.0, float(entry[5])))
	var animator: Node = e.get_node("Animator")
	animator.set(&"windup_report", {})
	var label: String = "%s/%s" % [scene_name, entry[1]]
	var started: bool = await _wait(func() -> bool:
		return e.get(&"state") == &"windup" and e.get(&"_attack") == entry[1], 6.0)
	u.check(started, label + ": wind-up starts")
	var ap: AnimationPlayer = animator.get(&"player")
	if started:
		u.check(String(ap.current_animation) == String(entry[2]), "%s: wind-up plays %s (%s)" % [label, entry[2], ap.current_animation])
		if scene_name == "Colossus" and entry[1] == &"colossus_slam":
			await _windup_shots(e, hero, ap)
	var reported: bool = await _wait(func() -> bool: return not (animator.get(&"windup_report") as Dictionary).is_empty(), float(entry[4]) + 1.0)
	var report: Dictionary = animator.get(&"windup_report")
	u.data["sync_" + label] = {"clip_t_at_telegraph_end": snappedf(float(report.get("position", -1.0)), 0.01), "expected": entry[3],
			"speed": snappedf(float(report.get("speed", 0.0)), 0.01)}
	u.check(reported and String(report.get("clip", "")) == String(entry[2]) and absf(float(report.get("position", -9.0)) - float(entry[3])) <= 0.1,
			"%s: clip at %.2f s when the %.1f s telegraph ends (impact frame %.2f s)" % [label, float(report.get("position", -1.0)), float(entry[4]), float(entry[3])])
	await _clear()


var _windup_frame: Dictionary = {}


## Highest hand bone above the ground (FistAnchor markers hang off the palm, so use the bones).
func _hand_top(enemy: Variant) -> float:
	var skel: Skeleton3D = enemy.get_node("Model").find_child("Skeleton3D", true, false) as Skeleton3D
	var top: float = -INF
	for bone: String in ["LeftHand", "RightHand"]:
		var idx: int = skel.find_bone(bone)
		top = maxf(top, (skel.global_transform * skel.get_bone_global_pose(idx).origin).y - (enemy as Node3D).global_position.y)
	return top


## Rendered evidence for the colossus slam: rest pose vs. fists raised at 0.75 s into the
## telegraph, both from the same side camera. The rest frame comes from a second colossus
## standing still behind the hero (no target in sight: idle).
func _windup_shots(col: Variant, hero: Variant, ap: AnimationPlayer) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cam: Camera3D = current_scene.get_node("Camera3D")
	var pos: Vector3 = (col as Node3D).global_position
	var twin: Variant = _spawn("Colossus", pos + Vector3(-9.0, 0.0, 0.0))
	twin.set(&"process_mode", Node.PROCESS_MODE_DISABLED)
	(twin as Node3D).rotation.y = (col as Node3D).rotation.y
	cam.global_position = pos + Vector3(-4.5, 3.2, 15.0)
	cam.look_at(pos + Vector3(-4.5, 2.4, 0.0))
	await u.frames(int(0.75 * 60.0) - 1)
	var clip_t: float = ap.current_animation_position
	var glow: bool = (col.get(&"telegraph_glows") as Array).all(func(g: Node3D) -> bool: return g.visible)
	var fist_y: float = _hand_top(col)
	var twin_fist_y: float = _hand_top(twin)
	var shot: String = await u.screenshot("windup_colossus_slam")
	_windup_frame = {"shot": shot, "clip_t": snappedf(clip_t, 0.01), "fist_y": snappedf(fist_y, 0.01), "rest_fist_y": snappedf(twin_fist_y, 0.01)}
	u.data["windup_frame"] = _windup_frame
	u.check(glow, "colossus: fist glows shown during the telegraph")
	u.check(fist_y > twin_fist_y + 1.5, "colossus: fists raised during the telegraph (%.2f m vs rest %.2f m)" % [fist_y, twin_fist_y])
	cam.global_position = Vector3(0.0, 40.0, 40.0)
	cam.look_at(Vector3.ZERO)
	twin.queue_free()


func _perception() -> void:
	# SightWall spans x 55..65, z -0.5..0.5. Hidden imp behind it, 30 m away (beyond hearing).
	var hero: Variant = _hero(Vector3(60.0, 0.0, -15.0))
	var hidden: Variant = _spawn("Imp", Vector3(60.0, 0.0, 15.0))
	await u.frames(60)
	u.check(hidden.get(&"target") == null, "perception: wall blocks sight beyond hearing range")
	var scout: Variant = _spawn("Imp", Vector3(72.0, 0.0, 12.0))
	var seen: bool = await _wait(func() -> bool: return scout.get(&"target") == hero, 1.0)
	u.check(seen, "perception: imp with a clear line sees the hero at 30 m")
	var alerted: bool = await _wait(func() -> bool: return hidden.get(&"target") == hero, 0.5)
	u.check(alerted, "perception: the pack alert reaches the hidden imp")
	await _clear()
	hero = _hero(Vector3(60.0, 0.0, -3.0))
	var near: Variant = _spawn("KeyboardWarrior", Vector3(60.0, 0.0, 7.0))
	var heard: bool = await _wait(func() -> bool: return near.get(&"target") == hero, 1.0)
	u.check(heard, "perception: hearing (10 m, behind the wall) finds the hero")
	var far_hero_pos: Vector3 = Vector3(0.0, 0.0, -50.0)
	await _clear()
	hero = _hero(far_hero_pos)
	var out_of_range: Variant = _spawn("Imp", far_hero_pos + Vector3(0.0, 0.0, 45.0))
	await u.frames(40)
	u.check(out_of_range.get(&"target") == null, "perception: 45 m is beyond the 40 m sight range")
	await _clear()


# --- normal enemies ---------------------------------------------------------------------------

func _imp() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, 0.0))
	var imp: Variant = _spawn("Imp", Vector3(0.0, 0.0, 18.0))
	await u.frames(2)
	u.check(spawned.has(imp), "imp: spawn event")
	var found: bool = await _wait(func() -> bool: return imp.get(&"target") == hero, 1.0)
	u.check(found, "imp: notices the hero")
	await _attack_cycle(imp, hero, &"imp_bite", 0.5, "imp", 6.0)
	var bite: Array[Dictionary] = _hits(hero)
	u.check(not bite.is_empty() and absf(float(bite[0]["amount"]) - 8.0) < 0.01, "imp: bite deals 8")
	_kill(imp, hero, "imp")
	# The death dissolve runs on real time (SquadBodyFx) while headless frames advance fixed game
	# time as fast as they can, so wait on the wall clock (corpse_time 1 s + dissolve 0.43 s).
	var freed_by: int = Time.get_ticks_msec() + 4000
	while is_instance_valid(imp) and Time.get_ticks_msec() < freed_by:
		await physics_frame
	u.check(not is_instance_valid(imp), "imp: shattered body leaves the tree")
	await _clear()


func _flyer() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, 0.0))
	var flyer: Variant = _spawn("Flyer", Vector3(0.0, 0.0, 30.0))
	await _attack_cycle(flyer, hero, &"flyer_orb", 0.6, "flyer", 6.0)
	var orb_hits: Array[Dictionary] = _hits(hero)
	u.check(not orb_hits.is_empty() and absf(float(orb_hits[0]["amount"]) - 10.0) < 0.01, "flyer: orb deals 10")
	var samples: Array[float] = []
	for i: int in 8:
		await u.frames(30)
		var d: Vector3 = (flyer as Node3D).global_position - (hero as Node3D).global_position
		samples.append(Vector2(d.x, d.z).length())
	var hover: float = (flyer.get_node("Body") as Node3D).global_position.y
	u.data["flyer_distance_samples"] = samples.map(func(v: float) -> float: return snappedf(v, 0.1))
	u.data["flyer_hover_y"] = snappedf(hover, 0.01)
	u.check(samples.all(func(v: float) -> bool: return v > 12.0 and v < 18.5), "flyer: keeps about 15 m from the hero")
	u.check(hover >= 2.8 and hover <= 3.6, "flyer: body hovers about 3 m up")
	# Walk the hero towards it: it backs off.
	(hero as Node3D).global_position = (flyer as Node3D).global_position + Vector3(0.0, 0.0, -6.0)
	await u.frames(120)
	var d2: Vector3 = (flyer as Node3D).global_position - (hero as Node3D).global_position
	u.check(Vector2(d2.x, d2.z).length() > 9.0, "flyer: backs away from a close hero (%.1f m)" % Vector2(d2.x, d2.z).length())
	_kill(flyer, hero, "flyer")
	await _clear()


func _keyboard() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, 0.0))
	var kb: Variant = _spawn("KeyboardWarrior", Vector3(0.0, 0.0, 16.0))
	await _attack_cycle(kb, hero, &"keyboard_laser", 0.8, "keyboard", 4.0)
	await u.frames(50)
	var lasers: Array[Dictionary] = _hits(hero)
	u.data["keyboard_laser_hits"] = lasers.size()
	u.check(lasers.size() >= 3 and absf(float(lasers[0]["amount"]) - 12.0) < 0.01, "keyboard: three-shot laser, 12 each")
	await _clear()
	hero = _hero(Vector3(0.0, 0.0, 0.0))
	kb = _spawn("KeyboardWarrior", Vector3(0.0, 0.0, 1.6))
	kb.set(&"record_judgments", true)
	await _attack_cycle(kb, hero, &"keyboard_slam", 0.8, "keyboard_slam", 3.0)
	var slam: Array[Dictionary] = _tele(kb, &"keyboard_slam")
	var log: Array = kb.get(&"judgment_log")
	u.check(not slam.is_empty() and not log.is_empty() and absf(float(slam[0]["radius"]) - float(log[0]["radius"])) < 0.001,
			"keyboard: slam red circle radius equals its hit radius")
	_kill(kb, hero, "keyboard")
	await _clear()


func _admin() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, -60.0))
	var admin: Variant = _spawn("ShieldAdmin", Vector3(0.0, 0.0, 0.0))
	var near_a: Variant = _spawn("Imp", Vector3(4.0, 0.0, 0.0))
	var near_b: Variant = _spawn("KeyboardWarrior", Vector3(-6.0, 0.0, 5.0))
	var far: Variant = _spawn("Imp", Vector3(16.0, 0.0, 0.0))
	var linked: bool = await _wait(func() -> bool: return float(near_a.get(&"shield")) > 0.0, 3.0)
	u.check(linked, "admin: links allies even before it sees a hero")
	var t: Array[Dictionary] = _tele(admin, &"admin_link")
	u.check(not t.is_empty() and absf(float(t[0]["radius"]) - 10.0) < 0.001, "admin: link telegraph covers 10 m")
	u.check(not t.is_empty() and absf(float(t[0]["duration"]) - 0.8) < 0.01, "admin: antenna flash before the link")
	u.check(absf(float(near_a.get(&"shield")) - 20.0) < 0.01 and absf(float(near_b.get(&"shield")) - 80.0) < 0.01,
			"admin: shield = 50 % of max health (imp 20, keyboard 80)")
	u.check(float(far.get(&"shield")) == 0.0, "admin: enemies beyond 10 m get no shield")
	var hp_before: float = float(near_a.get(&"health"))
	_strike(near_a, hero, 15.0)
	u.check(float(near_a.get(&"health")) == hp_before and absf(float(near_a.get(&"shield")) - 5.0) < 0.01, "admin: shield absorbs damage first")
	var router: Vector3 = admin.call(&"router_point")
	var h0: float = float(admin.get(&"health"))
	var weak: Variant = _strike(admin, hero, 10.0, router)
	var h1: float = float(admin.get(&"health"))
	_strike(admin, hero, 10.0, (admin.get_node("AimPoint") as Node3D).global_position + Vector3(0.0, 0.0, -0.3))
	var h2: float = float(admin.get(&"health"))
	u.data["admin_router_damage"] = h0 - h1
	u.data["admin_body_damage"] = h1 - h2
	u.check(absf((h0 - h1) - 20.0) < 0.01 and bool(weak.is_weakpoint), "admin: router weak point takes double damage")
	u.check(absf((h1 - h2) - 10.0) < 0.01, "admin: body takes normal damage")
	# Freeze the linked allies so only the admin's own bolt can reach the hero.
	for ally: Variant in [near_a, near_b, far]:
		ally.set(&"process_mode", Node.PROCESS_MODE_DISABLED)
	(hero as Node3D).global_position = Vector3(0.0, 0.0, -16.0)
	await _attack_cycle(admin, hero, &"admin_bolt", 0.8, "admin", 5.0)
	_kill(admin, hero, "admin")
	await u.frames(2)
	u.check(float(near_b.get(&"shield")) == 0.0, "admin: links break when the admin dies")
	await _clear()


func _colossus() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, 0.0))
	var col: Variant = _spawn("Colossus", Vector3(0.0, 0.0, 5.5))
	col.set(&"record_judgments", true)
	var start: Vector3 = (hero as Node3D).global_position
	await _attack_cycle(col, hero, &"colossus_slam", 1.2, "colossus", 3.0)
	var slam: Array[Dictionary] = _tele(col, &"colossus_slam")
	u.check(not slam.is_empty() and absf(float(slam[0]["radius"]) - 8.0) < 0.001, "colossus: slam red circle is 8 m")
	var hits: Array[Dictionary] = _hits(hero)
	u.data["colossus_hits"] = hits.map(func(d: Dictionary) -> Array: return [snappedf(float(d["amount"]), 0.01), snappedf(float(d["t"]), 0.01)])
	u.data["colossus_tele"] = _tele(col).map(func(d: Dictionary) -> Array: return [d["kind"], snappedf(float(d["t"]), 0.01)])
	u.check(not hits.is_empty() and absf(float(hits[0]["amount"]) - 35.0) < 0.01, "colossus: shock wave deals 35")
	await u.frames(30)
	var moved: Vector3 = (hero as Node3D).global_position - start
	moved.y = 0.0
	u.data["colossus_knockback_m"] = snappedf(moved.length(), 0.01)
	u.check(moved.length() > 0.8 and moved.z < 0.0, "colossus: shock wave knocks the hero away (%.2f m)" % moved.length())
	u.check(hero.has_method(&"apply_knockback"), "colossus: knockback goes through SquadHero.apply_knockback")
	await _clear()
	hero = _hero(Vector3(0.0, 0.0, 0.0))
	col = _spawn("Colossus", Vector3(0.0, 0.0, 17.0))
	col.set(&"record_judgments", true)
	await _attack_cycle(col, hero, &"colossus_charge", 1.2, "colossus_charge", 3.0)
	var charge: Array[Dictionary] = _tele(col, &"colossus_charge")
	var log: Array = col.get(&"judgment_log")
	u.check(not charge.is_empty() and not log.is_empty() and absf(float(charge[0]["radius"]) - float(log[0]["radius"])) < 0.001,
			"colossus: charge lane telegraph width equals its hit width")
	_kill(col, hero, "colossus")
	await _clear()


func _taunt_stealth() -> void:
	var near_hero: Variant = _hero(Vector3(0.0, 0.0, 6.0))
	var taunter: Variant = _hero(Vector3(4.0, 0.0, -6.0))
	var kb: Variant = _spawn("KeyboardWarrior", Vector3(0.0, 0.0, 12.0))
	var first: bool = await _wait(func() -> bool: return kb.get(&"target") == near_hero, 1.0)
	u.check(first, "targeting: nearest visible hero first")
	var wall := Node3D.new()
	wall.set_meta(&"taunt_radius", 20.0)
	(taunter as Node).add_child(wall)
	wall.add_to_group(&"taunt_source")
	var taunted: bool = await _wait(func() -> bool: return kb.get(&"target") == taunter, 1.0)
	u.check(taunted, "targeting: taunt_source (ROOT firewall) forces the target")
	wall.queue_free()
	var back: bool = await _wait(func() -> bool: return kb.get(&"target") == near_hero, 1.0)
	u.check(back, "targeting: nearest again after the taunt ends")
	near_hero.call(&"add_buff", &"stealth", 3.0)
	var skipped: bool = await _wait(func() -> bool: return kb.get(&"target") == taunter, 1.0)
	u.check(skipped, "targeting: stealthed hero is not selectable")
	taunter.call(&"add_buff", &"stealth", 3.0)
	var lost: bool = await _wait(func() -> bool: return kb.get(&"target") == null, 1.0)
	u.check(lost, "targeting: all heroes stealthed -> target lost")
	u.check(kb.get(&"state") != &"windup", "targeting: an aimed wind-up is dropped when the target vanishes")
	await u.frames(40)
	var before: int = _hits(near_hero).size() + _hits(taunter).size()
	await u.frames(60)
	u.check(_hits(near_hero).size() + _hits(taunter).size() == before, "targeting: no new attacks while everyone is stealthed")
	await _clear()


# --- bosses -------------------------------------------------------------------------------------

func _force(boss: Variant, move: StringName, within: float) -> bool:
	var count: int = _tele(boss, move).size()
	boss.call(&"perform", move)
	return await _wait(func() -> bool: return _tele(boss, move).size() > count, within)


func _to_ratio(boss: Variant, ratio: float, hero: Variant) -> void:
	var max_hp: float = float(boss.get(&"max_health"))
	var dmg: float = float(boss.get(&"health")) - max_hp * ratio
	_strike(boss, hero, dmg)


func _trending() -> void:
	var hero: Variant = _hero(Vector3(0.0, 0.0, 0.0))
	var boss: Variant = _spawn("TrendingBeast", Vector3(0.0, 0.0, 5.5))
	boss.set(&"record_judgments", true)
	await u.frames(2)
	var landing: Array[Dictionary] = _tele(boss, &"trending_landing")
	u.check(not landing.is_empty() and absf(float(landing[0]["radius"]) - 7.0) < 0.001, "trending: drops in with a 7 m red circle")
	var landed: bool = await _wait(func() -> bool: return boss.get(&"state") != &"landing", 3.0)
	u.check(landed, "trending: lands")
	u.check(absf(float(boss.get(&"max_health")) - 6000.0) < 0.1, "trending: 6000 health on map 1")
	u.check(int(boss.get(&"phase")) == 1, "trending: starts in phase 1")
	u.check(await _force(boss, &"trending_slam", 6.0), "trending p1: fist slam telegraph")
	await u.frames(100)
	u.check(await _force(boss, &"trending_missiles", 6.0), "trending p1: homing missiles telegraph")
	await u.frames(150)
	_to_ratio(boss, 0.49, hero)
	var p2: bool = await _wait(func() -> bool: return int(boss.get(&"phase")) == 2, 1.0)
	u.check(p2 and not phases.is_empty() and int(phases[-1]["phase"]) == 2, "trending: phase 2 below 50 % (boss_phase sent)")
	u.check(not _tele(boss, &"boss_phase").is_empty(), "trending: phase warning telegraph")
	var hp_shift: float = float(boss.get(&"health"))
	_strike(boss, hero, 100.0)
	u.check(float(boss.get(&"health")) == hp_shift, "trending: no damage during the phase shift")
	await u.frames(100)
	u.check(await _force(boss, &"trending_summon", 6.0), "trending p2: speaker summon telegraph")
	await u.frames(90)
	var minions: int = 0
	var too_far: int = 0
	for child: Node in actors.get_children():
		if child != boss and child.has_method(&"aim_point") and String(child.get(&"def").get(&"id")) == "imp":
			minions += 1
			var off: Vector3 = (child as Node3D).global_position - (boss as Node3D).global_position
			if Vector2(off.x, off.z).length() > 7.0 + 4.0:
				too_far += 1
	u.check(minions >= 4 and too_far == 0, "trending p2: summons imps inside the telegraphed circle (%d)" % minions)
	for child: Node in actors.get_children():
		if child != boss and child.has_method(&"aim_point"):
			child.queue_free()
	u.check(await _force(boss, &"trending_sweep", 6.0), "trending p2: sweeping laser telegraph")
	await u.frames(200)
	_to_ratio(boss, 0.19, hero)
	var p3: bool = await _wait(func() -> bool: return int(boss.get(&"phase")) == 3, 1.0)
	u.check(p3, "trending: phase 3 below 20 %")
	await u.frames(100)
	u.check(float(boss.call(&"_move_speed")) > float(boss.get(&"def").get(&"move_speed")) * 1.2, "trending p3: enraged speed-up")
	(hero as Node3D).global_position = (boss as Node3D).global_position + Vector3(0.0, 0.0, -9.0)
	u.check(await _force(boss, &"trending_rings", 6.0), "trending p3: shock rings telegraph")
	await u.frames(200)
	_judgments_match(boss, "trending")
	var judged: Array = u.data.get("trending_judged_moves", [])
	for move: String in ["trending_landing", "trending_slam", "trending_missiles", "trending_sweep", "trending_rings"]:
		u.check(judged.has(move), "trending: %s judged against the hero" % move)
	_kill(boss, hero, "trending")
	u.check(defeated.has(boss), "trending: boss_defeated sent")
	await _clear()


func _algorithm() -> void:
	var center: Vector3 = Vector3(-60.0, 0.02, -60.0)
	var hero: Variant = _hero(center + Vector3(0.0, 0.0, 10.0))
	var boss: Variant = _spawn("Algorithm", center)
	boss.set(&"record_judgments", true)
	await u.frames(20)
	u.check(absf(float(boss.get(&"max_health")) - 15000.0) < 0.1, "algorithm: 15000 health")
	var core_y: float = (boss.get_node("Body") as Node3D).global_position.y - center.y
	u.check(core_y > 6.0, "algorithm: core hovers (%.1f m)" % core_y)
	u.check(await _force(boss, &"algorithm_ring_laser", 6.0), "algorithm p1: ring laser telegraph")
	await u.frames(330)
	u.check(await _force(boss, &"algorithm_blocks", 6.0), "algorithm p1: falling blocks telegraph")
	await u.frames(100)
	_to_ratio(boss, 0.49, hero)
	var p2: bool = await _wait(func() -> bool: return int(boss.get(&"phase")) == 2, 1.0)
	u.check(p2, "algorithm: phase 2 below 50 %")
	await u.frames(100)
	u.check(await _force(boss, &"algorithm_tentacles", 6.0), "algorithm p2: tentacle telegraph")
	await u.frames(70)
	u.check(bool(hero.call(&"is_rooted")), "algorithm p2: tentacles root the hero (SquadHero.apply_root)")
	var rooted_at: Vector3 = (hero as Node3D).global_position
	hero.call(&"set_input_owner", &"script")
	(hero.get(&"intent") as Object).set(&"move", Vector2(0.0, 1.0))
	await u.frames(30)
	(hero.get(&"intent") as Object).set(&"move", Vector2.ZERO)
	var crawl: Vector3 = (hero as Node3D).global_position - rooted_at
	u.data["algorithm_rooted_move_m"] = snappedf(Vector2(crawl.x, crawl.z).length(), 0.01)
	u.check(Vector2(crawl.x, crawl.z).length() < 0.05, "algorithm p2: a rooted hero cannot walk")
	_to_ratio(boss, 0.19, hero)
	var p3: bool = await _wait(func() -> bool: return int(boss.get(&"phase")) == 3, 1.0)
	u.check(p3, "algorithm: phase 3 below 20 %")
	await u.frames(100)
	u.check(await _force(boss, &"algorithm_tiles", 6.0), "algorithm p3: tile drop telegraph")
	await u.frames(110)
	var warned: Array = tiles.filter(func(t: Node) -> bool: return float(t.get(&"warned_at")) >= 0.0)
	var dropped: Array = warned.filter(func(t: Node) -> bool: return float(t.get(&"dropped_at")) >= 0.0)
	u.check(not warned.is_empty() and dropped.size() == warned.size(), "algorithm p3: warned tiles drop (%d)" % warned.size())
	var gaps: Array = dropped.map(func(t: Node) -> float: return snappedf(float(t.get(&"dropped_at")) - float(t.get(&"warned_at")), 0.01))
	u.data["algorithm_tile_warn_to_drop_s"] = gaps
	u.check(not gaps.is_empty() and gaps.all(func(g: float) -> bool: return g >= 1.45 and g <= 1.6), "algorithm p3: tiles warn 1.5 s before they drop")
	u.check(dropped.all(func(t: Node) -> bool: return float(t.get(&"warn_seconds")) == 1.5), "algorithm p3: warn(1.5) called")
	u.check(await _force(boss, &"algorithm_summon", 6.0), "algorithm p3: summon telegraph")
	await u.frames(80)
	_judgments_match(boss, "algorithm")
	var judged: Array = u.data.get("algorithm_judged_moves", [])
	for move: String in ["algorithm_ring_laser", "algorithm_blocks", "algorithm_tentacles", "algorithm_tiles"]:
		u.check(judged.has(move), "algorithm: %s judged against the hero" % move)
	_kill(boss, hero, "algorithm")
	u.check(defeated.has(boss), "algorithm: boss_defeated sent")
	await u.frames(5)
	u.check(dropped.all(func(t: Node) -> bool: return not bool(t.call(&"is_dropped"))), "algorithm: tiles restored after its death")
	await _clear()


# --- 40 alive -----------------------------------------------------------------------------------

var baseline_wall_ms: float = 0.0


func _performance() -> void:
	var heroes: Array = [_hero(Vector3(0.0, 0.0, 0.0)), _hero(Vector3(3.0, 0.0, 2.0)), _hero(Vector3(-3.0, 0.0, 2.0))]
	await u.frames(30)
	var base_start: int = Time.get_ticks_usec()
	await u.frames(300)
	baseline_wall_ms = snappedf(float(Time.get_ticks_usec() - base_start) / 1000.0 / 300.0, 0.001)
	var mix: Array[String] = []
	for i: int in 20:
		mix.append("Imp")
	for i: int in 8:
		mix.append("Flyer")
	for i: int in 6:
		mix.append("KeyboardWarrior")
	for i: int in 4:
		mix.append("ShieldAdmin")
	for i: int in 2:
		mix.append("Colossus")
	var enemies: Array = []
	for i: int in mix.size():
		var angle: float = TAU * float(i) / float(mix.size())
		var dist: float = 25.0 + float(i % 5) * 4.5
		var e: Variant = _spawn(mix[i], Vector3(cos(angle) * dist, 0.0, sin(angle) * dist))
		e.set(&"profile", true)
		enemies.append(e)
	await u.frames(30)
	for e: Variant in enemies:
		e.set(&"profile_usec", 0)
		e.set(&"profile_think_usec", 0)
	var per_frame: Array[float] = []
	var think_total: int = 0
	var spikes: Array = []
	var wall_start: int = Time.get_ticks_usec()
	for f: int in 300:
		await physics_frame
		var total: int = 0
		for e: Variant in enemies:
			if is_instance_valid(e):
				total += int(e.get(&"profile_usec"))
				think_total += int(e.get(&"profile_think_usec"))
				e.set(&"profile_usec", 0)
				e.set(&"profile_think_usec", 0)
		per_frame.append(float(total) / 1000.0)
		if float(total) / 1000.0 > 4.0:
			spikes.append([f, snappedf(float(total) / 1000.0, 0.01)])
	var wall_ms: float = float(Time.get_ticks_usec() - wall_start) / 1000.0 / 300.0
	var avg: float = 0.0
	for v: float in per_frame:
		avg += v
	avg /= float(per_frame.size())
	var sorted: Array[float] = per_frame.duplicate()
	sorted.sort()
	var alive: int = enemies.filter(func(e: Variant) -> bool: return is_instance_valid(e) and bool(e.call(&"is_alive"))).size()
	u.data["perf_enemies_alive"] = alive
	u.data["perf_ai_ms_avg"] = snappedf(avg, 0.001)
	u.data["perf_ai_ms_p95"] = snappedf(sorted[int(sorted.size() * 0.95)], 0.001)
	u.data["perf_ai_ms_max"] = snappedf(sorted[-1], 0.001)
	u.data["perf_think_ms_per_frame_avg"] = snappedf(float(think_total) / 1000.0 / 300.0, 0.001)
	u.data["perf_spike_frames"] = spikes
	u.data["perf_wall_ms_per_frame_40"] = snappedf(wall_ms, 0.001)
	u.data["perf_wall_ms_per_frame_0"] = baseline_wall_ms
	var chasing: int = enemies.filter(func(e: Variant) -> bool: return is_instance_valid(e) and e.get(&"target") != null).size()
	u.data["perf_enemies_with_target"] = chasing
	u.check(alive == 40, "performance: 40 enemies alive at once")
	u.check(chasing >= 30, "performance: the crowd hunts the heroes (%d)" % chasing)
	u.check(avg < 4.0, "performance: 40-enemy AI averages under 4 ms per frame (%.3f)" % avg)
	await _clear()
