extends SceneTree
## SQ-M3FIX check (rendered; do not pass --headless): hero / enemy asset repairs.
##
##   engine-cli check run --project <wt> --label sq-m3fix --timeout 600
##     --script <wt>/tests/squad/sq_m3fix_check.gd
## Prints SQ_M3FIX_RESULT checks=N failures=M and writes result.json + screenshots to $CHECK_OUT
## (default res://docs/execution/SQ-M3FIX/shots).
##
## A. Hero step matching: each hero scene driven at 3 / 5 / 7 m/s (capped by its move speed) plays
##    a forward gait whose playback multiplier is 0.8-1.25; the crawl at the design 1.5 m/s too.
## B. Telegraph sync: trending missiles / sweep and colossus charge wind-ups reach their clip
##    impact frame within 1 frame of the telegraph end; the clip pose reads as the move (hands
##    over the head at the missile launch, arms following the beam, colossus torso pitched forward).
## C. Short hit: humanoid `clips/hit` <= 0.5 s with a visible upper-body peak inside 0.3 s.
## D. Walk: keyboard / admin walk playback at design speed near 1 (foot speed = ground speed).
## E. Repaired models: bone count 24, hand_r / hand_l / back sockets, toon override on every
##    body mesh, DAEMON drum cylinder behind the back, PATCH halo above the head tilted back,
##    ROOT back-of-head darker than before; screenshots front + back of each hero.

const STEP := 1.0 / 60.0
const FRAME := 1.0 / 60.0
const HEROES: Array[Dictionary] = [
	{"id": "root", "scene": "res://game/squad/heroes/HeroRoot.tscn", "wrapper": "HERO-ROOT"},
	{"id": "sudo", "scene": "res://game/squad/heroes/HeroSudo.tscn", "wrapper": "HERO-SUDO"},
	{"id": "daemon", "scene": "res://game/squad/heroes/HeroDaemon.tscn", "wrapper": "HERO-DAEMON"},
	{"id": "patch", "scene": "res://game/squad/heroes/HeroPatch.tscn", "wrapper": "HERO-PATCH"},
]
const SPEEDS: Array[float] = [3.0, 5.0, 7.0]

var _checks: int = 0
var _failures: Array[String] = []
var _data: Dictionary = {}
var _shots: Array[String] = []
var _out: String = ""
var _world: Node3D
var _camera: Camera3D
var _telegraphs: Array[Dictionary] = []


func _initialize() -> void:
	_out = OS.get_environment("CHECK_OUT")
	if _out.is_empty():
		_out = "res://docs/execution/SQ-M3FIX/shots"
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


func _ticks(count: int) -> void:
	for i: int in count:
		await physics_frame


func _now() -> float:
	return float(Engine.get_physics_frames()) * FRAME


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path: String = _out.path_join(name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	_shots.append(path)


func _run() -> void:
	await _setup_world()
	root.get_node("SquadEvents").telegraph.connect(func(enemy: Node3D, kind: StringName, _pos: Vector3, _radius: float, duration: float) -> void:
		_telegraphs.append({"enemy": enemy, "kind": kind, "duration": duration, "t": _now()}))
	await _models()
	for entry: Dictionary in HEROES:
		await _hero_gait(entry)
	await _telegraph_sync("TrendingBeast", &"trending_missiles", &"clips/attack_missiles", 1.0, 9.0, "missile")
	await _telegraph_sync("TrendingBeast", &"trending_sweep", &"clips/attack_sweep", 1.2, 9.0, "sweep")
	await _telegraph_sync("Colossus", &"colossus_charge", &"clips/charge_windup", 1.2, 16.0, "charge")
	await _short_hits()
	await _walks()
	_finish()


func _setup_world() -> void:
	_world = Node3D.new()
	root.add_child(_world)
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(200.0, 2.0, 200.0)
	var body: StaticBody3D = StaticBody3D.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = box
	body.add_child(col)
	body.position = Vector3(0.0, -1.0, 0.0)
	_world.add_child(body)
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(200.0, 2.0, 200.0)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.29, 0.31, 0.35)
	mesh.surface_set_material(0, mat)
	var floor_mesh: MeshInstance3D = MeshInstance3D.new()
	floor_mesh.mesh = mesh
	floor_mesh.position = Vector3(0.0, -1.0, 0.0)
	_world.add_child(floor_mesh)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(150.0), 0.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	_world.add_child(sun)
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.40, 0.44, 0.50)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.8, 0.82, 0.88)
	env.ambient_light_energy = 0.8
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	_world.add_child(_camera)
	_camera.current = true
	await _frames(4)


func _look(from: Vector3, at: Vector3) -> void:
	_camera.global_position = from
	_camera.look_at(at, Vector3.UP)


# ------------------------------------------------------------------ E. models

func _skel_of(node: Node) -> Skeleton3D:
	return node.find_child("Skeleton3D", true, false) as Skeleton3D


func _bone_world(skel: Skeleton3D, bone: String) -> Vector3:
	return skel.global_transform * skel.get_bone_global_pose(skel.find_bone(bone)).origin


func _models() -> void:
	var toon_fx: GDScript = load("res://effects/squad/toon/squad_toon_fx.gd") as GDScript
	var look: Dictionary = {}
	for entry: Dictionary in HEROES:
		var id: String = entry["wrapper"]
		var w: Node3D = (load("res://assets/models/%s/%s.tscn" % [id, id]) as PackedScene).instantiate() as Node3D
		_world.add_child(w)
		w.global_position = Vector3.ZERO
		await _frames(3)
		var skel: Skeleton3D = _skel_of(w)
		_check(skel != null and skel.get_bone_count() == 24, "%s: 24-bone skeleton (%d)" % [id, skel.get_bone_count() if skel != null else -1])
		for s: String in ["HandRAttach/hand_r", "HandLAttach/hand_l", "BackAttach/back"]:
			_check(w.get_node_or_null("Model/Armature/Skeleton3D/" + s) != null, "%s: socket %s present" % [id, s])
		var body_mesh: MeshInstance3D = w.get_node_or_null("Model/Armature/Skeleton3D/char1") as MeshInstance3D
		_check(body_mesh != null and bool(toon_fx.call(&"uses_toon", body_mesh)), "%s: body keeps the toon material override" % id)
		var meshes: Array[Node] = w.find_children("*", "MeshInstance3D", true, false)
		var toon_n: int = (toon_fx.call(&"toon_meshes", w) as Array).size()
		_check(toon_n == meshes.size(), "%s: every mesh toon (%d / %d)" % [id, toon_n, meshes.size()])
		var info: Dictionary = {"meshes": meshes.size()}
		var head: Vector3 = _bone_world(skel, "Head")
		var hips: Vector3 = _bone_world(skel, "Hips")
		# The wrapper faces -Z: "behind" = +Z.
		if id == "HERO-DAEMON":
			var drum: MeshInstance3D = w.get_node_or_null("Model/Armature/Skeleton3D/BackAttach/DrumMag") as MeshInstance3D
			_check(drum != null, "DAEMON: drum magazine mesh on the back socket bone")
			if drum != null:
				var axis: Vector3 = drum.global_transform.basis.y.normalized()
				var c: Vector3 = drum.global_position
				info["drum_center"] = [snappedf(c.x, 0.01), snappedf(c.y, 0.01), snappedf(c.z, 0.01)]
				info["drum_axis_x"] = snappedf(absf(axis.x), 0.01)
				info["drum_radius_m"] = snappedf(13.5 * drum.global_transform.basis.x.length(), 0.01)
				var back_att: Node3D = w.get_node("Model/Armature/Skeleton3D/BackAttach") as Node3D
				var local: Vector3 = back_att.global_transform.affine_inverse() * c
				var marker: Vector3 = (w.get_node("Model/Armature/Skeleton3D/BackAttach/back") as Node3D).position
				info["drum_in_spine_cm"] = [snappedf(local.x, 0.1), snappedf(local.y, 0.1), snappedf(local.z, 0.1)]
				info["back_socket_in_spine_cm"] = [snappedf(marker.x, 0.1), snappedf(marker.y, 0.1), snappedf(marker.z, 0.1)]
				# Idle combat stance leans the torso forward, so the back rises to about head-joint
				# height; the drum must stay between the hips and the top of the head.
				_check(local.z < -18.0 and absf(local.x) < 4.0 and c.y > hips.y + 0.1 and c.y < head.y + 0.2,
						"DAEMON: drum sits behind the upper back (%.1f cm behind the chest bone, x %.1f cm, y %.2f m, hips %.2f, head %.2f)" % [-local.z, local.x, c.y, hips.y, head.y])
				_check(absf(axis.x) > 0.95, "DAEMON: drum axis runs left-right (%.2f), a round side profile" % absf(axis.x))
		if id == "HERO-PATCH":
			var halo: MeshInstance3D = w.get_node_or_null("Model/Armature/Skeleton3D/HeadAttach/Halo") as MeshInstance3D
			_check(halo != null, "PATCH: halo ring on the Head bone")
			if halo != null:
				var n: Vector3 = halo.global_transform.basis.y.normalized()
				var hc: Vector3 = halo.global_position
				var tilt: float = rad_to_deg(acos(clampf(n.dot(Vector3.UP), -1.0, 1.0)))
				info["halo_center"] = [snappedf(hc.x, 0.01), snappedf(hc.y, 0.01), snappedf(hc.z, 0.01)]
				info["halo_tilt_deg"] = snappedf(tilt, 0.1)
				# Apparent ring height from the front = 2 * outer radius * sin(tilt): > 8 cm reads as a ring.
				var r_m: float = 16.0 * halo.global_transform.basis.x.length()
				info["halo_front_ellipse_height_m"] = snappedf(2.0 * r_m * sin(deg_to_rad(tilt)), 0.01)
				_check(hc.y > head.y + 0.18, "PATCH: halo above the head (%.2f m over the head joint)" % (hc.y - head.y))
				_check(tilt > 20.0 and tilt < 40.0 and n.z > 0.0, "PATCH: halo tilted back %.1f deg (front view is an open ellipse)" % tilt)
				_check(float(info["halo_front_ellipse_height_m"]) > 0.08, "PATCH: halo ellipse %.2f m tall from the front" % float(info["halo_front_ellipse_height_m"]))
		if id == "HERO-ROOT":
			var mat: ShaderMaterial = body_mesh.material_override as ShaderMaterial if body_mesh != null else null
			var tex: Texture2D = mat.get_shader_parameter(&"albedo_texture") as Texture2D if mat != null else null
			_check(tex != null and tex.resource_path.ends_with("HERO-ROOT_albedo_m3.png"), "ROOT: toon override uses the repaired albedo")
			var fix: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://docs/execution/SQ-M3FIX/look_fix_report.json"))
			var probe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://docs/execution/SQ-M3FIX/look_probe_before.json"))
			var after: float = float(fix["HERO-ROOT"]["mean_luma_after"])
			var top_side: float = float(probe["HERO-ROOT"]["top_side_luma"])
			info["back_luma_before"] = float(fix["HERO-ROOT"]["mean_luma_before"])
			info["back_luma_after"] = after
			info["top_side_luma"] = top_side
			_check(after < top_side, "ROOT: back-of-head hair darker than top/side (%.3f < %.3f)" % [after, top_side])
		# Front and back screenshots (wrapper faces -Z).
		var mid: Vector3 = Vector3(0.0, 1.05, 0.0)
		_look(Vector3(0.0, 1.35, -3.1), mid)
		await _frames(2)
		await _shot("%s_front" % id)
		_look(Vector3(0.0, 1.45, 3.1), mid)
		await _frames(2)
		await _shot("%s_back" % id)
		look[id] = info
		w.queue_free()
		await _frames(2)
	_data["models"] = look


# ------------------------------------------------------------------ A. hero gait

func _drive(hero: CharacterBody3D, move: Vector2, seconds: float) -> void:
	var intent: Object = hero.get(&"intent")
	for i: int in maxi(1, int(round(seconds / STEP))):
		intent.set(&"move", move)
		intent.set(&"primary", false)
		intent.set(&"aim_point", Vector3.ZERO)
		await physics_frame


func _hero_gait(entry: Dictionary) -> void:
	var id: String = entry["id"]
	var hero: CharacterBody3D = (load(String(entry["scene"])) as PackedScene).instantiate() as CharacterBody3D
	_world.add_child(hero)
	hero.global_position = Vector3(0.0, 0.05, 0.0)
	await _frames(8)
	var anim: Node = hero.get_node(^"Animator")
	var player: AnimationPlayer = anim.get(&"player") as AnimationPlayer
	var rows: Array = []
	var move_speed: float = float(hero.call(&"move_speed"))
	for target: float in SPEEDS:
		var drive: float = minf(target, move_speed * 0.98)
		hero.global_position = Vector3(0.0, 0.05, 0.0)
		hero.velocity = Vector3.ZERO
		await _ticks(4)
		await _drive(hero, Vector2(0.0, drive / move_speed), 1.2)
		var v: float = Vector2(hero.velocity.x, hero.velocity.z).length()
		var clip: StringName = anim.call(&"loco_state")
		var mult: float = player.speed_scale
		var stride: float = float(anim.call(&"gait_stride", clip))
		rows.append({"target": target, "speed": snappedf(v, 0.01), "clip": String(clip), "stride": snappedf(stride, 0.01), "mult": snappedf(mult, 0.001)})
		_check(bool(anim.call(&"is_forward_gait")), "%s %.0f m/s: forward gait clip (%s)" % [id, target, clip])
		_check(mult >= 0.8 and mult <= 1.25, "%s %.0f m/s (v=%.2f): playback %.3f in 0.8-1.25 on %s" % [id, target, v, mult, clip])
		_check(absf(mult * stride - v) <= 0.15 * v, "%s %.0f m/s: foot speed %.2f matches ground %.2f" % [id, target, mult * stride, v])
		if target == 5.0:
			_look(hero.global_position + Vector3(3.0, 1.5, -2.2), hero.global_position + Vector3(0.0, 0.9, 0.0))
			await _frames(2)
			await _shot("%s_gait_5mps" % id)
	# Downed crawl at the design 1.5 m/s.
	hero.global_position = Vector3(0.0, 0.05, 0.0)
	hero.velocity = Vector3.ZERO
	(hero.get(&"intent") as Object).call(&"clear")
	await _ticks(10)
	hero.call(&"take_damage", float(hero.call(&"max_health")) * 10.0, hero.global_position + Vector3(0.0, 0.0, 3.0), &"sq_m3fix_check")
	await _ticks(6)
	await _drive(hero, Vector2(0.0, 1.0), 1.0)
	var cv: float = Vector2(hero.velocity.x, hero.velocity.z).length()
	var cm: float = player.speed_scale
	rows.append({"crawl_speed": snappedf(cv, 0.01), "crawl_clip": String(anim.call(&"loco_state")), "crawl_mult": snappedf(cm, 0.001)})
	_check(anim.call(&"loco_state") == &"downed_crawl" and cm >= 0.8 and cm <= 1.25,
			"%s crawl %.2f m/s: playback %.3f in 0.8-1.25 (%s)" % [id, cv, cm, anim.call(&"loco_state")])
	_data["gait_" + id] = rows
	hero.queue_free()
	await _frames(3)


# ------------------------------------------------------------------ B. telegraph sync

func _spawn(scene: String, pos: Vector3) -> Node3D:
	var n: Node3D = (load("res://game/squad/enemies/%s.tscn" % scene) as PackedScene).instantiate() as Node3D
	if scene == "TrendingBeast":
		n.set(&"drop_height", 0.0)
	_world.add_child(n)
	n.global_position = pos
	return n


func _test_hero(pos: Vector3) -> Node3D:
	var h: Node3D = (load("res://tests/squad/TestHero.tscn") as PackedScene).instantiate() as Node3D
	_world.add_child(h)
	h.global_position = pos
	return h


func _telegraph_sync(scene: String, move: StringName, clip: StringName, telegraph_s: float, dist: float, label: String) -> void:
	var hero: Node3D = _test_hero(Vector3.ZERO)
	var e: Node3D = _spawn(scene, Vector3(0.0, 0.0, dist))
	await _ticks(10)
	var animator: Node = e.get_node(^"Animator")
	var ap: AnimationPlayer = animator.get(&"player") as AnimationPlayer
	animator.set(&"windup_report", {})
	_telegraphs.clear()
	if e.has_method(&"perform"):
		e.call(&"perform", move)
	var started: bool = false
	for i: int in 600:
		if e.get(&"state") == &"windup" and e.get(&"_attack") == move:
			started = true
			break
		await physics_frame
	_check(started, "%s: wind-up starts" % label)
	if not started:
		hero.queue_free()
		e.queue_free()
		await _frames(3)
		return
	var t0: float = _now()
	_check(String(ap.current_animation) == String(clip), "%s: wind-up plays %s (%s)" % [label, clip, ap.current_animation])
	var cue: Resource = animator.call(&"cue_for", move)
	var impact: float = float(cue.get(&"impact_at"))
	var from: float = float(cue.get(&"windup_from"))
	var skel: Skeleton3D = _skel_of(e.get_node(^"Model"))
	# Mid-telegraph pose screenshot (the "what is coming" frame) and pose metrics at the end.
	var half: int = int(round(telegraph_s * 0.75 / FRAME))
	await _ticks(half)
	_look(e.global_position + _cam_off(scene), e.global_position + Vector3(0.0, _cam_h(scene), 0.0))
	await _frames(1)
	await _shot("%s_windup" % label)
	var info: Dictionary = {}
	var reported: bool = false
	for i: int in 240:
		if not (animator.get(&"windup_report") as Dictionary).is_empty():
			reported = true
			break
		_pose_metrics(label, e, skel, info)
		await physics_frame
	var report: Dictionary = animator.get(&"windup_report")
	var pos: float = float(report.get("position", -9.0))
	var speed: float = float(report.get("speed", 1.0))
	var err_frames: float = absf(pos - impact) / maxf(0.001, speed * FRAME)
	info["telegraph_s"] = telegraph_s
	info["clip_impact_at"] = impact
	info["clip_windup_from"] = from
	info["clip_t_at_telegraph_end"] = snappedf(pos, 0.001)
	info["playback"] = snappedf(speed, 0.001)
	info["error_frames"] = snappedf(err_frames, 0.01)
	info["windup_wall_s"] = snappedf(_now() - t0, 0.001)
	_check(reported and String(report.get("clip", "")) == String(clip), "%s: telegraph end reached on %s" % [label, clip])
	_check(err_frames <= 1.0, "%s: impact frame within 1 frame of the telegraph end (%.2f frames, clip %.3f vs %.3f)" % [label, err_frames, pos, impact])
	_check(absf(speed - (impact - from) / telegraph_s) < 0.02, "%s: playback %.3f stretches the %.2f s clip wind-up over the %.1f s telegraph" % [label, speed, impact - from, telegraph_s])
	match label:
		"missile":
			_check(float(info.get("hands_over_head_max_m", -9.0)) > 0.5, "missile: hands rise over the head at launch (%.2f m)" % float(info.get("hands_over_head_max_m", -9.0)))
			_check(float(info.get("hands_over_head_min_m", 9.0)) < -1.0, "missile: hands low in the gather (%.2f m)" % float(info.get("hands_over_head_min_m", 9.0)))
		"sweep":
			_check(float(info.get("arm_side_deg", 0.0)) > 35.0, "sweep: arms aimed to the beam start side %.0f deg off forward" % float(info.get("arm_side_deg", 0.0)))
		"charge":
			_check(float(info.get("torso_pitch_max_deg", 0.0)) > 25.0, "charge: torso pitched forward %.0f deg before the rush" % float(info.get("torso_pitch_max_deg", 0.0)))
	_data["sync_" + label] = info
	hero.queue_free()
	e.queue_free()
	await _frames(3)


func _cam_off(scene: String) -> Vector3:
	return Vector3(11.0, 6.0, 4.0) if scene == "TrendingBeast" else Vector3(6.5, 3.2, 2.0)


func _cam_h(scene: String) -> float:
	return 5.5 if scene == "TrendingBeast" else 2.6


func _pose_metrics(label: String, e: Node3D, skel: Skeleton3D, info: Dictionary) -> void:
	var head: Vector3 = _bone_world(skel, "Head")
	var lh: Vector3 = _bone_world(skel, "LeftHand")
	var rh: Vector3 = _bone_world(skel, "RightHand")
	var hips: Vector3 = _bone_world(skel, "Hips")
	match label:
		"missile":
			var over: float = minf(lh.y, rh.y) - head.y
			info["hands_over_head_max_m"] = snappedf(maxf(float(info.get("hands_over_head_max_m", -INF)), over), 0.01)
			info["hands_over_head_min_m"] = snappedf(minf(float(info.get("hands_over_head_min_m", INF)), over), 0.01)
		"sweep":
			var shoulder: Vector3 = (_bone_world(skel, "LeftArm") + _bone_world(skel, "RightArm")) * 0.5
			var aim: Vector3 = ((lh + rh) * 0.5 - shoulder)
			aim.y = 0.0
			var fwd: Vector3 = -e.global_basis.z
			fwd.y = 0.0
			var ang: float = rad_to_deg(aim.normalized().angle_to(fwd.normalized()))
			info["arm_side_deg"] = snappedf(ang, 0.1)
		"charge":
			var sp: Vector3 = head - hips
			var fwd2: Vector3 = -e.global_basis.z
			var pitch: float = rad_to_deg(atan2(sp.dot(fwd2.normalized()), sp.y))
			info["torso_pitch_max_deg"] = snappedf(maxf(float(info.get("torso_pitch_max_deg", -INF)), pitch), 0.1)


# ------------------------------------------------------------------ C. short hit

func _short_hits() -> void:
	var rows: Dictionary = {}
	for id: String in ["ENM-SQ-KEYBOARD", "ENM-SQ-ADMIN", "ENM-SQ-COLOSSUS", "ENM-SQ-TRENDING"]:
		var w: Node3D = (load("res://assets/models/%s/%s.tscn" % [id, id]) as PackedScene).instantiate() as Node3D
		_world.add_child(w)
		await _frames(2)
		var ap: AnimationPlayer = w.get_node(^"AnimationPlayer") as AnimationPlayer
		var skel: Skeleton3D = _skel_of(w)
		var hit: Animation = ap.get_animation(&"clips/hit")
		_check(hit != null and hit.length <= 0.5, "%s: hit clip %.2f s (<= 0.5 s)" % [id, hit.length if hit != null else -1.0])
		ap.play(&"clips/hit")
		ap.seek(0.0, true)
		var peak: float = 0.0
		var peak_t: float = 0.0
		var t: float = 0.0
		var r0: Array[Quaternion] = _upper_rots(skel)
		while t <= hit.length + 0.001:
			ap.seek(t, true)
			var a: float = _upper_angle(skel, r0)
			if a > peak:
				peak = a
				peak_t = t
			t += 0.025
		ap.seek(hit.length, true)
		var end_a: float = _upper_angle(skel, r0)
		rows[id] = {"length": snappedf(hit.length, 0.01), "spine_peak_deg": snappedf(peak, 0.1), "peak_t": snappedf(peak_t, 0.01), "end_deg": snappedf(end_a, 0.1)}
		_check(peak > 30.0 and peak_t <= 0.3, "%s: hit peak %.1f deg at %.2f s (visible inside 0.3 s)" % [id, peak, peak_t])
		_check(end_a < 6.0, "%s: hit returns to the rest pose (%.1f deg)" % [id, end_a])
		if id == "ENM-SQ-KEYBOARD":
			ap.seek(peak_t, true)
			_look(Vector3(2.4, 1.6, -3.2), Vector3(0.0, 1.1, 0.0))
			await _frames(2)
			await _shot("keyboard_hit_peak")
		w.queue_free()
		await _frames(2)
	_data["hit"] = rows


## Global rotations of Spine01, Spine02 and Head (upper-body reaction measure).
func _upper_rots(skel: Skeleton3D) -> Array[Quaternion]:
	var out: Array[Quaternion] = []
	for bone: String in ["Spine01", "Spine02", "Head"]:
		out.append(skel.get_bone_global_pose(skel.find_bone(bone)).basis.get_rotation_quaternion())
	return out


## Summed angle (deg) of the upper-body bones away from `r0`.
func _upper_angle(skel: Skeleton3D, r0: Array[Quaternion]) -> float:
	var now: Array[Quaternion] = _upper_rots(skel)
	var s: float = 0.0
	for i: int in now.size():
		s += rad_to_deg(r0[i].angle_to(now[i]))
	return s


# ------------------------------------------------------------------ D. walk

func _walks() -> void:
	var rows: Dictionary = {}
	for pair: Array in [["KeyboardWarrior", 3.6], ["ShieldAdmin", 3.2]]:
		var e: Node3D = _spawn(String(pair[0]), Vector3(0.0, 0.0, 0.0))
		await _frames(3)
		var animator: Node = e.get_node(^"Animator")
		var ref: float = float(animator.get(&"move_reference_speed"))
		var ap: AnimationPlayer = animator.get(&"player") as AnimationPlayer
		var stride: float = float(ap.get_animation(&"clips/move").get_meta(&"stride_mps", 0.0))
		var scale: float = float(animator.call(&"move_scale_for", float(pair[1])))
		rows[pair[0]] = {"design_speed": pair[1], "move_reference_speed": ref, "clip_stride_mps": snappedf(stride, 0.01), "playback_at_design": snappedf(scale, 0.01)}
		_check(absf(ref - stride) < 0.05, "%s: move_reference_speed %.2f equals the walk clip stride %.2f" % [pair[0], ref, stride])
		_check(scale >= 0.8 and scale <= 1.25, "%s: walk playback %.2f at the design %.1f m/s" % [pair[0], scale, float(pair[1])])
		e.queue_free()
		await _frames(2)
	_data["walk"] = rows


func _finish() -> void:
	_data["checks"] = _checks
	_data["failures"] = _failures
	_data["screenshots"] = _shots
	var f: FileAccess = FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}, "  "))
	f.close()
	print("SQ_M3FIX_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
