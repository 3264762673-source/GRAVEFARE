extends SceneTree
## D54-AC (docs/execution/D54-AC.md): before/after comparison scenes for the D-54 hall/feel/VFX
## delivery (brief docs/brief/D54_hall_feel_brief.md "交付验收"). The same file runs on the frozen
## baseline (main fb26ef32) and on the D-54 tree; it only uses API both have (GameRoot
## start_v2_mission, FpsPlayer.intent / set_input_owner / defence_event, Xeno.tscn, setup_swarm,
## set_charger, Enemy.state). Natural spawning is off (Mission processing disabled, level enemies
## freed); xenos are spawned by hand at fixed points with fixed names (deterministic charger roll).
## Arguments (after `--`): scene=1|2|3  fov=<vertical degrees, default 70>  tag=<before|after>
##   reps=<N, scene 3 only: repeat the encounter for a longer frame-time sample>
## Scene 1: entrance spawn -> walk the carpet to the relay (fixed waypoint steering), looking left
##          and right once each into the side lanes; screenshots start/left/right/arrive.
## Scene 2: 01:06 wall melee: player backed against the first obstacle east of the nave row
##          (ray from (30,1,37.5) +x), one xeno 1.4 m in front and two behind it; three chainsword
##          hits on the front xeno, screenshots 2 rendered frames and 0.3 s (game time) after each;
##          then strafe right 1 s while a human-rate tracker (<= 150 deg/s, 0.15 s reaction) keeps
##          turning to the same xeno: share of frames with the target within 15 deg of centre.
## Scene 3: 01:24 pack contact: chainsword at rest, 4 xenos on a 1.3 m ring; at the first windup
##          the player reacts after 0.2 s and strafes away from that xeno; time from windup start
##          to 2.6 m out of the ring, hits taken, frame times of the encounter.
## Fixtures, not human evidence: script intent input, scene 1/2 player invulnerable.
## Movie: CHECK_OUT=<dir> $GODOT_BIN --path <game> --write-movie <out>.avi --fixed-fps 30 \
##          --resolution 1280x720 --script res://tests/d54/ac_compare.gd -- scene=2 tag=after
## Check: engine-cli check run --project <game> --script res://tests/d54/ac_compare.gd \
##          --resolution 1280x720 --realtime --label D54-AC-G3 -- scene=3 reps=6 tag=after
## Prints D54_AC_G<N> lines and D54_AC_COMPARE_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const OPEN := Vector3(30.0, 0.05, 37.5)
const PHYS_DT := 1.0 / 60.0
const RED_MIN := 0.22
const RED_RATIO := 2.0

var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var intent: Object
var enemies: Node
var tag: String = "after"
var scene_id: int = 1
var fov: float = 70.0
var reps: int = 1
var front_only: bool = false
var hit_frames: Array[int] = []
var defence: Array = []
var _sampling: bool = false
var _last_us: int = 0
var _frames: PackedFloat32Array = PackedFloat32Array()
var _front: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _process(_delta: float) -> bool:
	var now := Time.get_ticks_usec()
	if _sampling and _last_us > 0:
		_frames.append(float(now - _last_us) / 1000.0)
	_last_us = now
	return false


func _arg(key: String, fallback: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return fallback


func _run() -> void:
	u = Util.new(self)
	scene_id = int(_arg("scene", "1"))
	fov = float(_arg("fov", "70"))
	tag = _arg("tag", "after")
	reps = maxi(1, int(_arg("reps", "1")))
	front_only = _arg("front", "0") == "1"
	u.data["front_only"] = front_only
	u.data["scene"] = scene_id
	u.data["fov"] = fov
	u.data["tag"] = tag
	await u.enter_main(false)
	game = u.game_root()
	game.set(&"v2_intro_enabled", false)
	game.call(&"start_v2_mission")
	var loaded := false
	for i in 600:
		var current: Variant = game.get(&"level")
		if current != null and String((current as Node).get(&"level_id")) == "v2_hall":
			loaded = true
			break
		await process_frame
	u.check(loaded, "M1 v2_hall loaded")
	if not loaded:
		u.finish("D54_AC_COMPARE_RESULT")
		return
	await u.frames(30)
	level = game.get(&"level") as Node3D
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null and intro.has_method(&"skip"):
		intro.call(&"skip")
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	enemies = level.get_node("Enemies")
	_clear_enemies()
	player = game.get("player") as CharacterBody3D
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	player.connect(&"defence_event", func(result: StringName, attacker: Node3D) -> void:
		defence.append([result, attacker, Engine.get_physics_frames()]))
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"hit_landed", func(info: Object) -> void:
		if _front != null and info.get("target") == _front and info.get("weapon_id") == &"chainsword":
			hit_frames.append(Engine.get_physics_frames()))
	_set_fov(fov)
	await u.frames(20)
	var cam: Camera3D = player.get("camera") as Camera3D
	u.data["camera_fov"] = snappedf(cam.fov, 0.1)
	u.check(absf(cam.fov - fov) < 0.6, "camera renders at the requested vertical FOV %.1f (%.1f)" % [fov, cam.fov])
	match scene_id:
		1:
			await _scene_walk()
		2:
			await _scene_wall()
		3:
			await _scene_pack()
	u.finish("D54_AC_COMPARE_RESULT")


# ---------- helpers ----------

func _set_fov(value: float) -> void:
	var cam: Camera3D = player.get("camera") as Camera3D
	if cam.has_method(&"set_base_fov"):
		cam.call(&"set_base_fov", value)
	else:
		cam.set(&"base_fov", value)
		if cam.has_method(&"_fit"):
			cam.call(&"_fit")


func _clear_enemies() -> void:
	for node: Node in enemies.get_children():
		enemies.remove_child(node)
		node.queue_free()


func _place(at: Vector3, yaw: float) -> void:
	intent.call(&"clear")
	player.global_position = at
	player.rotation.y = yaw
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.velocity = Vector3.ZERO


func _spawn_xeno(at: Vector3, node_name: String, health: float) -> Node3D:
	var e: Node3D = (load(XENO) as PackedScene).instantiate()
	e.name = node_name
	enemies.add_child(e)
	e.global_position = at
	var to := player.global_position - at
	e.rotation.y = atan2(-to.x, -to.z)
	if e.has_method(&"set_charger"):
		e.call(&"set_charger", false)
	if health > 0.0:
		e.set(&"health", health)
	return e


func _planar(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Move intent (strafe x, forward y) toward a world point for the player's current yaw.
func _steer(to: Vector3) -> void:
	var d := Vector3(to.x - player.global_position.x, 0.0, to.z - player.global_position.z)
	if d.length() < 0.05:
		intent.set(&"move", Vector2.ZERO)
		return
	d = d.normalized()
	var fwd := -player.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := player.global_basis.x
	right.y = 0.0
	right = right.normalized()
	intent.set(&"move", Vector2(d.dot(right), d.dot(fwd)).limit_length(1.0))


## Yaw change (rad, player rotation.y convention: positive turns left) that faces `p`.
func _yaw_to(p: Vector3) -> float:
	var cam: Camera3D = player.get("camera") as Camera3D
	var f := -cam.global_basis.z
	var d := p - cam.global_position
	var a := atan2(f.x, f.z)
	var b := atan2(d.x, d.z)
	return wrapf(b - a, -PI, PI)


func _angle_from_centre(p: Vector3) -> float:
	var cam: Camera3D = player.get("camera") as Camera3D
	var f := -cam.global_basis.z
	return rad_to_deg(f.angle_to((p - cam.global_position).normalized()))


## Turn toward `yaw_target` (absolute player yaw) at most `rate` rad/s through intent.look.
func _look_toward_yaw(yaw_target: float, rate: float) -> void:
	var diff := wrapf(player.rotation.y - yaw_target, -PI, PI)
	var step := clampf(diff, -rate * PHYS_DT, rate * PHYS_DT)
	intent.set(&"look", Vector2(step, 0.0))


func _shot(name_: String) -> Dictionary:
	# Screenshot frames are not gameplay frames: keep them out of the frame-time sample.
	var was_sampling := _sampling
	_sampling = false
	var path: String = await u.screenshot("%s_g%d_%s" % [tag, scene_id, name_])
	_last_us = 0
	_sampling = was_sampling
	var out := {"name": name_, "path": path}
	if path != "":
		var img := Image.load_from_file(path)
		if img != null:
			var w := img.get_width()
			var h := img.get_height()
			out["center_red"] = snappedf(_red_share(img, Rect2i(w / 2 - 100, h / 2 - 100, 200, 200)), 0.0001)
	if _front != null and is_instance_valid(_front):
		var cam: Camera3D = player.get("camera") as Camera3D
		var p := _front.global_position + Vector3(0, 1.25, 0)
		out["target_deg"] = snappedf(_angle_from_centre(p), 0.1)
		out["target_in_frustum"] = cam.is_position_in_frustum(p)
	return out


func _red_share(img: Image, rect: Rect2i) -> float:
	var r := rect.intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
	if r.size.x <= 0 or r.size.y <= 0:
		return 0.0
	var red := 0
	var n := 0
	for y in range(r.position.y, r.end.y, 2):
		for x in range(r.position.x, r.end.x, 2):
			var c := img.get_pixel(x, y)
			n += 1
			if c.r >= RED_MIN and c.r >= c.g * RED_RATIO and c.r >= c.b * RED_RATIO:
				red += 1
	return float(red) / float(maxi(n, 1))


func _frame_stats(source: PackedFloat32Array) -> Dictionary:
	var n := source.size()
	if n == 0:
		return {}
	var sorted := source.duplicate()
	sorted.sort()
	var over50 := 0
	var total := 0.0
	for v: float in sorted:
		total += v
		if v > 50.0:
			over50 += 1
	return {
		"frames": n,
		"avg": snappedf(total / float(n), 0.01),
		"p50": snappedf(sorted[int(n * 0.5)], 0.01),
		"p95": snappedf(sorted[mini(n - 1, int(n * 0.95))], 0.01),
		"p99": snappedf(sorted[mini(n - 1, int(n * 0.99))], 0.01),
		"max": snappedf(sorted[n - 1], 0.01),
		"over_50ms": over50,
	}


# ---------- scene 1: entrance -> carpet -> relay ----------

func _scene_walk() -> void:
	player.set(&"invulnerable", true)
	var spawn_node: Node3D = level.find_child("PlayerSpawn", true, false) as Node3D
	var start := spawn_node.global_position if spawn_node != null else Vector3(28.5, 0.0, 43.5)
	var relay: Node3D = level.find_child("Relay", true, false) as Node3D
	var relay_pos := relay.global_position if relay != null else Vector3(30.0, 0.06, 10.0)
	_place(start + Vector3(0, 0.05, 0), 0.0)
	await u.frames(20)
	var shots: Array = [await _shot("start")]
	var waypoints: Array[Vector3] = [Vector3(30.0, 0.0, 40.5), Vector3(30.0, 0.0, relay_pos.z + 3.3)]
	var wi := 0
	var t := 0.0
	# Look plan: [trigger z, yaw offset (rad, + = left)]: left at z 35, right at z 25. Walk at
	# 0.6 stick (a reading pace) so both looks finish before the relay.
	var looks: Array = [[35.0, deg_to_rad(75.0), "left"], [25.0, deg_to_rad(-75.0), "right"]]
	var look_i := 0
	var look_t := -1.0
	var stuck_t := 0.0
	var last := player.global_position
	while t < 30.0:
		await physics_frame
		t += PHYS_DT
		if wi < waypoints.size() and _planar(player.global_position, waypoints[wi]) < 0.6:
			wi += 1
		if wi >= waypoints.size() and look_t < 0.0:
			break
		if wi < waypoints.size():
			_steer(waypoints[wi])
			intent.set(&"move", (intent.get(&"move") as Vector2) * 0.6)
		else:
			intent.set(&"move", Vector2.ZERO)
		# Side-lane looks while walking: turn 0.4 s, hold 0.5 s, turn back 0.4 s.
		if look_t < 0.0 and look_i < looks.size() and player.global_position.z <= float(looks[look_i][0]):
			look_t = 0.0
		if look_t >= 0.0:
			look_t += PHYS_DT
			var off: float = float(looks[look_i][1])
			var target_yaw := off if look_t < 0.9 else 0.0
			_look_toward_yaw(target_yaw, absf(off) / 0.4)
			if look_t >= 0.65 and look_t < 0.65 + PHYS_DT * 1.5:
				shots.append(await _shot(String(looks[look_i][2])))
			if look_t >= 1.4:
				look_t = -1.0
				look_i += 1
		if _planar(player.global_position, last) < 0.002:
			stuck_t += PHYS_DT
		last = player.global_position
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"look", Vector2.ZERO)
	var arrive_t := t
	await u.frames(10)
	shots.append(await _shot("arrive"))
	var dist := _planar(player.global_position, relay_pos)
	u.data["walk_s"] = snappedf(arrive_t, 0.01)
	u.data["walk_stuck_s"] = snappedf(stuck_t, 0.01)
	u.data["relay_dist_m"] = snappedf(dist, 0.01)
	u.data["shots"] = shots
	print("D54_AC_G1 tag=%s fov=%.0f walk_s=%.2f stuck_s=%.2f relay_dist=%.2f looks=%d" % [tag, fov, arrive_t, stuck_t, dist, look_i])
	u.check(wi >= waypoints.size(), "reached the relay along the carpet (%.2f m, %.1f s)" % [dist, arrive_t])
	u.check(look_i == 2, "looked into both side lanes (%d)" % look_i)


# ---------- scene 2: 01:06 wall melee ----------

func _scene_wall() -> void:
	player.set(&"invulnerable", true)
	intent.set(&"weapon_slot", 1)
	_place(OPEN, 0.0)
	await u.frames(10)
	var space := player.get_world_3d().direct_space_state
	var f := OPEN + Vector3(0.0, 1.0, 0.0)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(f, f + Vector3(14, 0, 0), 1, [player.get_rid()]))
	u.check(not hit.is_empty(), "found the obstacle east of the nave row")
	var wall_x := (hit.position as Vector3).x if not hit.is_empty() else 36.0
	var stand := Vector3(wall_x - 0.55, OPEN.y, OPEN.z)
	u.data["wall"] = {"hit_x": snappedf(wall_x, 0.01), "collider": str(hit.get("collider", "")), "stand": stand}
	# Back to the wall, facing west (yaw +90 deg looks along -x).
	_place(stand, PI * 0.5)
	await u.frames(30)
	var fwd := Vector3(-1, 0, 0)
	var lat := Vector3(0, 0, 1)
	_front = _spawn_xeno(stand + fwd * 1.4, "WallFront", 100000.0)
	var back_a := _spawn_xeno(stand + fwd * 2.8 + lat * 0.8, "WallBackA", 100000.0)
	var back_b := _spawn_xeno(stand + fwd * 2.8 - lat * 0.8, "WallBackB", 100000.0)
	await u.frames(1)
	for e: Node3D in [_front, back_a, back_b]:
		e.call(&"setup_swarm", player, false, Vector3.INF)
	await u.frames(12)
	var shots: Array = [await _shot("pre")]
	for swing in 3:
		var before := hit_frames.size()
		# Keep the crosshair on the front xeno between swings (a player would).
		for k in 6:
			_look_toward_yaw(player.rotation.y + _yaw_to(_front.global_position), deg_to_rad(150.0))
			await physics_frame
		intent.set(&"look", Vector2.ZERO)
		intent.set(&"melee", true)
		var waited := 0
		while hit_frames.size() == before and waited < 90:
			await process_frame
			waited += 1
		intent.set(&"melee", false)
		if hit_frames.size() == before:
			u.check(false, "swing %d lands on the front xeno" % (swing + 1))
			continue
		await process_frame
		await process_frame
		shots.append(await _shot("hit%d_f2" % (swing + 1)))
		await u.frames(16)
		shots.append(await _shot("hit%d_t300" % (swing + 1)))
		await u.frames(18)
	u.check(hit_frames.size() >= 3, "three chainsword hits on the same xeno (%d)" % hit_frames.size())
	# Strafe right 1 s, tracking the same xeno at human rate after a 0.15 s reaction.
	var within := 0
	var within_yaw := 0
	var in_view := 0
	var max_deg := 0.0
	var n := 0
	for k in 60:
		intent.set(&"move", Vector2(1.0, 0.0))
		if k >= 9:
			_look_toward_yaw(player.rotation.y + _yaw_to(_front.global_position), deg_to_rad(150.0))
		else:
			intent.set(&"look", Vector2.ZERO)
		await physics_frame
		var p := _front.global_position + Vector3(0, 1.25, 0)
		var deg := _angle_from_centre(p)
		var cam: Camera3D = player.get("camera") as Camera3D
		n += 1
		max_deg = maxf(max_deg, deg)
		if deg <= 15.0:
			within += 1
		# The tracker turns yaw only; at 1.4 m the chest sits ~16 deg below a level view, so the
		# horizontal angle is the fair "still tracking" measure.
		if absf(rad_to_deg(_yaw_to(p))) <= 15.0:
			within_yaw += 1
		if cam.is_position_in_frustum(p):
			in_view += 1
		if k == 29:
			shots.append(await _shot("strafe_05"))
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"look", Vector2.ZERO)
	shots.append(await _shot("strafe_10"))
	var moved := _planar(player.global_position, stand)
	u.data["shots"] = shots
	u.data["track"] = {"within15_share": snappedf(float(within) / float(maxi(n, 1)), 0.01),
		"within15_yaw_share": snappedf(float(within_yaw) / float(maxi(n, 1)), 0.01),
		"in_view_share": snappedf(float(in_view) / float(maxi(n, 1)), 0.01),
		"max_deg": snappedf(max_deg, 0.1), "moved_m": snappedf(moved, 0.01)}
	var reds: Array = []
	for s: Dictionary in shots:
		reds.append("%s=%.3f" % [s["name"], float(s.get("center_red", -1.0))])
	print("D54_AC_G2 tag=%s fov=%.0f hits=%d within15=%d/%d within15_yaw=%d/%d in_view=%d/%d max_deg=%.1f moved=%.2f" % [
		tag, fov, hit_frames.size(), within, n, within_yaw, n, in_view, n, max_deg, moved])
	print("D54_AC_G2 center_red %s" % " ".join(reds))


# ---------- scene 3: 01:24 pack contact ----------

func _scene_pack() -> void:
	var results: Array = []
	_frames.clear()
	for r in reps:
		var side_pref := 0.0
		results.append(await _pack_trial(r, side_pref))
	var fs := _frame_stats(_frames)
	u.data["trials"] = results
	u.data["frames"] = fs
	var hit_trials := 0
	var escapes: Array = []
	for res: Dictionary in results:
		if int(res["hits_after_windup"]) > 0:
			hit_trials += 1
		escapes.append("%.2f" % float(res["escape_s"]))
	print("D54_AC_G3 tag=%s fov=%.0f trials=%d escape_s=[%s] hit_trials=%d" % [tag, fov, results.size(), ",".join(escapes), hit_trials])
	print("D54_AC_G3_FRAMES tag=%s avg=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f over50=%d frames=%d" % [
		tag, float(fs.get("avg", 0.0)), float(fs.get("p50", 0.0)), float(fs.get("p95", 0.0)),
		float(fs.get("p99", 0.0)), float(fs.get("max", 0.0)), int(fs.get("over_50ms", 0)), int(fs.get("frames", 0))])


func _pack_trial(index: int, _side_pref: float) -> Dictionary:
	_clear_enemies()
	_front = null
	player.set(&"invulnerable", false)
	player.call(&"heal", 1000.0, &"ac_fixture", false)
	_place(OPEN, 0.0)
	intent.set(&"weapon_slot", 1)
	await u.frames(40)
	var centre := player.global_position
	var ring: Array[Node3D] = []
	for i in 4:
		var a := deg_to_rad(45.0 + 90.0 * float(i))
		ring.append(_spawn_xeno(centre + Vector3(sin(a), 0.0, -cos(a)) * 1.3, "Ring%d_%d" % [index, i], 0.0))
	await u.frames(1)
	for e in ring:
		e.call(&"setup_swarm", player, false, Vector3.INF)
	# The pack settles around the marine (invulnerable) for 0.5 s; then the marine is vulnerable
	# and waits with the chainsword at rest for the NEXT xeno that starts a windup.
	player.set(&"invulnerable", true)
	_sampling = true
	var prev: Dictionary = {}
	for k in 30:
		await physics_frame
	for e in ring:
		prev[e] = StringName(e.get(&"state"))
	player.set(&"invulnerable", false)
	var start_frame := Engine.get_physics_frames()
	var winder: Node3D = null
	var cam3: Camera3D = player.get("camera") as Camera3D
	for k in 300:
		await physics_frame
		for e in ring:
			if not is_instance_valid(e):
				continue
			var s := StringName(e.get(&"state"))
			# front=1: only a windup the marine can see (aim point inside the view frustum).
			var seen := not front_only or cam3.is_position_in_frustum(e.global_position + Vector3(0, 1.25, 0))
			if s == &"windup" and prev.get(e, &"") != &"windup" and seen and winder == null:
				winder = e
			prev[e] = s
		if winder != null:
			break
	var out := {"trial": index}
	if winder == null:
		u.check(false, "trial %d: a ring xeno winds up within 5 s" % index)
		_sampling = false
		return {"trial": index, "escape_s": -1.0, "hits_after_windup": 0}
	_front = winder
	var windup_frame := Engine.get_physics_frames()
	var hits_before := _hits_since(start_frame)
	var local_x := winder.global_position - player.global_position
	var lx := local_x.dot(player.global_basis.x)
	var side := -1.0 if lx > 0.0 else 1.0
	out["windup_after_s"] = snappedf(float(windup_frame - start_frame) * PHYS_DT, 0.01)
	out["winder"] = String(winder.name)
	out["winder_deg"] = snappedf(_angle_from_centre(winder.global_position + Vector3(0, 1.25, 0)), 0.1)
	out["winder_in_frustum"] = (player.get("camera") as Camera3D).is_position_in_frustum(winder.global_position + Vector3(0, 1.25, 0))
	if index == 0:
		out["shot_windup"] = await _shot("windup")
	# Reaction 0.2 s, then strafe away from the winding xeno.
	var settled := player.global_position
	var react := 12 - (2 if index == 0 else 0)
	for k in react:
		await physics_frame
	if index == 0:
		out["shot_react"] = await _shot("react")
	intent.set(&"move", Vector2(side, 0.0))
	var out_frame := -1
	for k in 240:
		await physics_frame
		if _planar(player.global_position, settled) >= 2.6:
			out_frame = Engine.get_physics_frames()
			break
	intent.set(&"move", Vector2.ZERO)
	for k in 30:
		await physics_frame
	_sampling = false
	if index == 0:
		out["shot_out"] = await _shot("out")
	out["side"] = side
	out["escape_s"] = snappedf(float(out_frame - windup_frame) * PHYS_DT, 0.01) if out_frame >= 0 else -1.0
	out["hits_before_windup"] = hits_before
	out["hits_after_windup"] = _hits_since(windup_frame)
	out["hits_by_winder"] = _hits_since(windup_frame, winder)
	out["hit_times_s"] = _hit_times(windup_frame)
	out["evaded"] = _results_since(windup_frame)
	out["health"] = snappedf(float(player.get(&"health")), 0.1)
	u.check(out_frame >= 0, "trial %d: strafed 2.6 m out of the ring" % index)
	print("D54_AC_G3 trial=%d windup_after=%.2f winder_deg=%.1f escape_s=%.2f hits_after=%d by_winder=%d hit_t=%s" % [
		index, float(out["windup_after_s"]), float(out["winder_deg"]), float(out["escape_s"]),
		int(out["hits_after_windup"]), int(out["hits_by_winder"]), str(out["hit_times_s"])])
	_clear_enemies()
	_front = null
	return out


func _hits_since(frame: int, by: Node3D = null) -> int:
	var n := 0
	for ev: Array in defence:
		if int(ev[2]) >= frame and ev[0] == &"hit" and (by == null or ev[1] == by):
			n += 1
	return n


func _hit_times(frame: int) -> Array:
	var out: Array = []
	for ev: Array in defence:
		if int(ev[2]) >= frame and ev[0] == &"hit":
			out.append(snappedf(float(int(ev[2]) - frame) * PHYS_DT, 0.01))
	return out


func _results_since(frame: int) -> Array:
	var out: Array = []
	for ev: Array in defence:
		if int(ev[2]) >= frame:
			out.append(String(ev[0]))
	return out
