extends SceneTree
## D54-FEEL 3C check (docs/execution/D54-FEEL.md, 委托 B §二/§三/§五). Real V2 mission, real
## player intent (no teleport during a measured move). Measures and asserts:
##   strafe start (time to 63 % of top speed), stop distance, diagonal normalisation,
##   pillar slide (tangential speed, time to clear the corner), retreat-and-turn against two xenos,
##   camera inside an enemy / near a wall, FOV, view-model pixels near the crosshair (rendered),
##   the dodge test (strafe 0.15 s after a windup starts) and the 4-xeno escape (strafe out < 2 s).
##   engine-cli check run --project <wt> --script <wt>/tests/d54/feel_3c_check.gd \
##     --resolution 1280x720 --label D54-FEEL-3C
## Prints D54_FEEL_3C_RESULT checks=N failures=M. `-- baseline` records numbers without asserting
## the new targets (used once on the pre-change build).

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
## Nave centre beside the last pillar pair (V2 hall row 11, col 10), facing north.
const NAVE := Vector3(30.0, 0.05, 33.0)
## Open nave row south of the pillars (row 12): strafe, ring and dodge tests run here.
const OPEN := Vector3(30.0, 0.05, 37.5)
## Crosshair window that should stay free of the melee weapon at rest (1280x720 pixels).
const CLEAR_W: int = 220
const CLEAR_H: int = 260

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var camera: Camera3D
var enemies: Node3D
var view_model: Node3D
var weapons: Node
var baseline: bool = false
var events: Array = []
var vm_boxes: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	baseline = "baseline" in OS.get_cmdline_user_args()
	u.data["mode"] = "baseline" if baseline else "target"
	await u.enter_main(false)
	game = u.game_root()
	if game.get("v2_intro_enabled") != null:
		game.set("v2_intro_enabled", false)
	game.get_node("MenuLayer/Menus").call(&"start_mission")
	await u.frames(40)
	var level: Node3D = game.get("level") as Node3D
	var intro: Node = level.get_node_or_null("IntroShot")
	if intro != null and intro.has_method(&"skip"):
		intro.call(&"skip")
	await u.frames(4)
	player = game.get("player") as CharacterBody3D
	intent = player.get("intent")
	camera = player.get("camera") as Camera3D
	view_model = player.get("view_model") as Node3D
	weapons = player.get("weapons")
	enemies = level.get_node("Enemies") as Node3D
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	for node: Node in enemies.get_children():
		node.queue_free()
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	player.connect(&"defence_event", func(result: StringName, attacker: Node3D) -> void:
		var geo := Vector2.ZERO
		if attacker != null and is_instance_valid(attacker):
			var local := attacker.global_basis.inverse() * (player.global_position - attacker.global_position)
			geo = Vector2(rad_to_deg(atan2(local.x, -local.z)), Vector2(local.x, local.z).length())
		events.append([result, attacker, Engine.get_physics_frames(), geo]))
	await u.frames(140)

	if "shots" in OS.get_cmdline_user_args():
		await _scene_shots()
		u.finish("D54_FEEL_3C_RESULT")
		return
	if "vm_only" in OS.get_cmdline_user_args():
		await _view_model_check()
		u.finish("D54_FEEL_3C_RESULT")
		return
	_fov_check()
	await _strafe_check()
	await _pillar_check()
	await _view_model_check()
	await _retreat_turn_check()
	await _dodge_check()
	await _escape_check()
	u.finish("D54_FEEL_3C_RESULT")


# ---------- helpers ----------

func _target(ok: bool, label: String) -> void:
	if baseline:
		u.data["baseline_" + label.substr(0, 40)] = ok
		return
	u.check(ok, label)


func _place(at: Vector3, yaw: float = 0.0) -> void:
	intent.call(&"clear")
	player.global_position = at
	player.rotation.y = yaw
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.velocity = Vector3.ZERO


func _planar_speed() -> float:
	return Vector2(player.velocity.x, player.velocity.z).length()


func _clear_enemies() -> void:
	for node: Node in enemies.get_children():
		enemies.remove_child(node)
		node.queue_free()


func _spawn_xeno(at: Vector3, node_name: String) -> Node3D:
	var e: Node3D = (load(XENO) as PackedScene).instantiate()
	e.name = node_name
	enemies.add_child(e)
	e.global_position = at
	var to := player.global_position - at
	e.rotation.y = atan2(-to.x, -to.z)
	if e.has_method(&"set_charger"):
		e.call(&"set_charger", false)
	return e


func _hits_from(e: Node3D, since_frame: int) -> int:
	var n := 0
	for ev: Array in events:
		if ev[1] == e and int(ev[2]) >= since_frame and (ev[0] == &"immune" or ev[0] == &"hit"):
			n += 1
	return n


func _await_state(e: Node3D, wanted: StringName, limit: int = 120) -> bool:
	var n := 0
	while is_instance_valid(e) and e.get("state") != wanted and n < limit:
		await u.frames(1)
		n += 1
	return is_instance_valid(e) and e.get("state") == wanted


## Camera inside an xeno's model bounds (black-screen source) and the closest capsule gap.
func _camera_enemy_sample(stats: Dictionary) -> void:
	var cam := camera.global_position
	for node: Node in enemies.get_children():
		var e := node as Node3D
		if e == null or not e.has_method(&"is_alive") or not bool(e.call(&"is_alive")):
			continue
		var flat := Vector2(cam.x - e.global_position.x, cam.z - e.global_position.z).length()
		stats["min_cam_capsule_gap"] = minf(float(stats.get("min_cam_capsule_gap", 99.0)), flat - 0.38)
		for mi: Node in e.find_children("*", "MeshInstance3D", true, false):
			var vis := mi as MeshInstance3D
			if vis == null or not vis.is_visible_in_tree():
				continue
			var box: AABB = (vis.global_transform * vis.get_aabb()).abs()
			if box.size.x > 0.2 and box.size.y > 0.2 and box.grow(-0.05).has_point(cam):
				stats["cam_inside_enemy_frames"] = int(stats.get("cam_inside_enemy_frames", 0)) + 1
				break


func _cam_wall_gap() -> float:
	var space := player.get_world_3d().direct_space_state
	var from := camera.global_position
	var best := 99.0
	for i in 8:
		var a := TAU * float(i) / 8.0
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(cos(a), 0.0, sin(a)) * 1.0, 1, [player.get_rid()])
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			best = minf(best, from.distance_to(hit.position))
	return best


# ---------- FOV ----------

func _fov_check() -> void:
	var rect: Vector2 = root.get_visible_rect().size
	var aspect: float = rect.x / maxf(rect.y, 1.0)
	var vfov: float = camera.fov
	var hfov: float = rad_to_deg(2.0 * atan(tan(deg_to_rad(vfov) * 0.5) * aspect))
	u.data["fov_vertical"] = snappedf(vfov, 0.01)
	u.data["fov_horizontal"] = snappedf(hfov, 0.01)
	u.data["camera_near"] = camera.near
	_target(absf(vfov - 63.0) <= 0.6, "world camera vertical FOV ~63 (%.2f)" % vfov)
	_target(absf(hfov - 95.0) <= 1.5, "16:9 horizontal FOV ~95 (%.2f)" % hfov)


# ---------- strafe start / stop / diagonal ----------

func _strafe_check() -> void:
	var walk: float = float(player.get("balance").get("walk_speed"))
	u.data["walk_speed"] = walk
	var results: Array = []
	for side: float in [1.0, -1.0]:
		_place(OPEN + Vector3(-side * 2.5, 0.0, 0.0))
		await u.frames(6)
		var start_frame := Engine.get_physics_frames()
		intent.set(&"move", Vector2(side, 0.0))
		var reach_frame := -1
		var n := 0
		while n < 36:
			await u.frames(1)
			n += 1
			if reach_frame < 0 and _planar_speed() >= walk * 0.63:
				reach_frame = Engine.get_physics_frames() - start_frame
		var top := _planar_speed()
		var lateral_axis := player.global_basis.x
		var lateral_ok := absf(Vector3(player.velocity.x, 0.0, player.velocity.z).normalized().dot(lateral_axis)) > 0.99
		var stop_from := player.global_position
		intent.set(&"move", Vector2.ZERO)
		var stop_frames := 0
		while _planar_speed() > 0.05 and stop_frames < 60:
			await u.frames(1)
			stop_frames += 1
		var stop_dist := Vector2(player.global_position.x - stop_from.x, player.global_position.z - stop_from.z).length()
		results.append({"side": side, "start_s": snappedf(float(reach_frame) / 60.0, 0.001), "top": snappedf(top, 0.01),
			"stop_m": snappedf(stop_dist, 0.001), "stop_s": snappedf(float(stop_frames) / 60.0, 0.001), "pure_lateral": lateral_ok})
	u.data["strafe"] = results
	for r: Dictionary in results:
		u.check(bool(r.pure_lateral), "strafe moves along the view's right axis (side %s)" % r.side)
		u.check(float(r.top) >= walk * 0.98, "strafe reaches walk speed (%.2f)" % float(r.top))
		_target(float(r.start_s) >= 0.08 - 0.001 and float(r.start_s) <= 0.12 + 0.001,
			"strafe start to 63%% in 0.08-0.12 s (%.3f)" % float(r.start_s))
		_target(float(r.stop_m) <= 0.35, "stop distance <= 0.35 m (%.3f)" % float(r.stop_m))
	# Diagonal input never exceeds the straight-line top speed.
	_place(OPEN + Vector3(-2.5, 0.0, 1.0))
	await u.frames(4)
	intent.set(&"move", Vector2(1.0, 1.0))
	await u.frames(40)
	var diag := _planar_speed()
	intent.set(&"move", Vector2.ZERO)
	await u.frames(30)
	u.data["diagonal_speed"] = snappedf(diag, 0.01)
	u.check(diag <= walk * 1.01, "diagonal input is normalised (%.2f <= %.2f)" % [diag, walk])
	# Aim (crosshair) follows the mouse while strafing: one look step turns the view at once.
	_place(OPEN + Vector3(-2.5, 0.0, 0.0))
	await u.frames(4)
	intent.set(&"move", Vector2(1.0, 0.0))
	await u.frames(3)
	var yaw0: float = player.rotation.y
	intent.set(&"look", Vector2(0.05, 0.0))
	await u.frames(1)
	u.data["look_step_yaw"] = snappedf(yaw0 - player.rotation.y, 0.0001)
	u.check(absf((yaw0 - player.rotation.y) - 0.05) < 0.002, "look applies in the same tick while strafing")
	intent.set(&"move", Vector2.ZERO)
	await u.frames(30)


# ---------- pillar slide ----------

func _pillar_check() -> void:
	# Find the east nave pillar face by a ray from the nave centre.
	var space := player.get_world_3d().direct_space_state
	var probe_z := NAVE.z - 4.5
	var from := Vector3(NAVE.x, 1.0, probe_z)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3(12, 0, 0), 1, [player.get_rid()]))
	if hit.is_empty():
		u.data["pillar"] = "no pillar found east of the nave"
		return
	var face_x: float = (hit.position as Vector3).x
	# Pillar extent along z (probe rays every 0.1 m toward north).
	var corner_z := probe_z
	for i in 60:
		var z := probe_z - 0.1 * float(i)
		var f := Vector3(face_x - 0.5, 1.0, z)
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(f, f + Vector3(1.0, 0, 0), 1, [player.get_rid()])).is_empty():
			corner_z = z
			break
	_place(Vector3(face_x - 0.45, NAVE.y, probe_z), 0.0)
	await u.frames(6)
	var start := player.global_position
	var start_frame := Engine.get_physics_frames()
	intent.set(&"move", Vector2(1.0, 1.0).normalized())
	var clear_frame := -1
	var tangential: Array[float] = []
	var stats := {}
	var min_wall := 99.0
	for n in 90:
		var before := player.global_position
		await u.frames(1)
		min_wall = minf(min_wall, _cam_wall_gap())
		if player.global_position.x < face_x - 0.2 and n > 6 and n < 40:
			tangential.append(absf(player.global_position.z - before.z) * 60.0)
		if clear_frame < 0 and player.global_position.x > face_x + 0.1:
			clear_frame = Engine.get_physics_frames() - start_frame
	intent.set(&"move", Vector2.ZERO)
	await u.frames(30)
	var walk: float = float(player.get("balance").get("walk_speed"))
	var tan_avg := 0.0
	for v in tangential:
		tan_avg += v
	tan_avg = tan_avg / float(maxi(tangential.size(), 1))
	var expected := walk * sqrt(0.5)
	u.data["pillar"] = {"face_x": snappedf(face_x, 0.01), "corner_z": snappedf(corner_z, 0.01),
		"tangential_mps": snappedf(tan_avg, 0.01), "expected_mps": snappedf(expected, 0.01),
		"clear_s": snappedf(float(clear_frame) / 60.0, 0.01), "travel": snappedf(start.distance_to(player.global_position), 0.01),
		"min_cam_wall_m": snappedf(min_wall, 0.001), "camera_near": camera.near}
	u.check(tan_avg >= expected * 0.9, "pillar contact slides along the face (%.2f of %.2f m/s)" % [tan_avg, expected])
	u.check(clear_frame > 0, "diagonal input slides out past the pillar corner")
	u.check(min_wall > camera.near * 4.0, "camera stays clear of the pillar (%.3f m)" % min_wall)


# ---------- view model near the crosshair (rendered) ----------

## Weapon pixels inside the crosshair window: frame with the view model minus frame without it.
func _vm_pixels(shot: String) -> float:
	if DisplayServer.get_name() == "headless":
		return -1.0
	await RenderingServer.frame_post_draw
	var with_vm := root.get_viewport().get_texture().get_image()
	view_model.visible = false
	await process_frame
	await RenderingServer.frame_post_draw
	var without_vm := root.get_viewport().get_texture().get_image()
	view_model.visible = true
	with_vm.save_png(u.out_dir.path_join("%s.png" % shot))
	var w := with_vm.get_width()
	var h := with_vm.get_height()
	var x0 := w / 2 - CLEAR_W / 2
	var y0 := h / 2 - CLEAR_H / 2
	var count := 0
	for y in range(y0, y0 + CLEAR_H, 2):
		for x in range(x0, x0 + CLEAR_W, 2):
			var a := with_vm.get_pixel(x, y)
			var b := without_vm.get_pixel(x, y)
			if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.12:
				count += 1
	# Whole-frame weapon box (how far left/up the weapon reaches), for tuning the rest pose.
	# 6x4 grid of weapon coverage (percent per cell, rows top to bottom).
	var grid: Array = []
	for gy in 4:
		var row: Array = []
		for gx in 6:
			var hit := 0
			var total := 0
			for y in range(gy * h / 4, (gy + 1) * h / 4, 6):
				for x in range(gx * w / 6, (gx + 1) * w / 6, 6):
					total += 1
					var a := with_vm.get_pixel(x, y)
					var b := without_vm.get_pixel(x, y)
					if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.12:
						hit += 1
			row.append(roundi(100.0 * float(hit) / float(maxi(total, 1))))
		grid.append(row)
	vm_boxes[shot] = grid
	return float(count) / float((CLEAR_W / 2) * (CLEAR_H / 2))


func _view_model_check() -> void:
	_place(NAVE + Vector3(0.0, 0.0, 6.0))
	intent.set(&"weapon_slot", 1)
	await u.frames(40)
	var held: Resource = weapons.get("current")
	u.data["vm_melee_id"] = String(held.get("id")) if held != null else ""
	var idle := await _vm_pixels("vm_chainsword_idle")
	intent.set(&"melee", true)
	await u.frames(int(0.42 * 60.0 * 0.45))
	var swing := await _vm_pixels("vm_chainsword_swing")
	await u.frames(40)
	intent.set(&"weapon_slot", 2)
	await u.frames(6)
	var switch_px := await _vm_pixels("vm_switch_raise")
	await u.frames(40)
	var gun_idle := await _vm_pixels("vm_bolter_idle")
	intent.set(&"weapon_slot", 1)
	await u.frames(40)
	var recover := await _vm_pixels("vm_chainsword_return")
	u.data["vm_crosshair_pixels"] = {"chainsword_idle": snappedf(idle, 0.001), "chainsword_swing": snappedf(swing, 0.001),
		"switch_raise": snappedf(switch_px, 0.001), "bolter_idle": snappedf(gun_idle, 0.001), "chainsword_return": snappedf(recover, 0.001),
		"coverage_grid_6x4": vm_boxes}
	if idle >= 0.0:
		_target(idle <= 0.02, "chainsword idle leaves the crosshair window clear (%.3f)" % idle)
		_target(recover <= 0.02, "chainsword after a swap leaves the window clear (%.3f)" % recover)
		u.check(swing > idle, "the swing passes through the centre (%.3f > %.3f)" % [swing, idle])


# ---------- retreat and turn against two xenos ----------

func _retreat_turn_check() -> void:
	_clear_enemies()
	_place(NAVE, 0.0)
	await u.frames(4)
	var since := Engine.get_physics_frames()
	var a := _spawn_xeno(NAVE + Vector3(-0.8, 0.0, -2.6), "RetreatA")
	var b := _spawn_xeno(NAVE + Vector3(0.8, 0.0, -2.6), "RetreatB")
	a.call(&"setup_swarm", player, false, Vector3.INF)
	b.call(&"setup_swarm", player, false, Vector3.INF)
	var stats := {}
	intent.set(&"move", Vector2(0.0, -1.0))
	for n in 120:
		if n < 60:
			intent.set(&"look", Vector2(PI * 0.5 / 60.0, 0.0))
		await u.frames(1)
		_camera_enemy_sample(stats)
	intent.set(&"move", Vector2.ZERO)
	stats["hits"] = _hits_from(a, since) + _hits_from(b, since)
	stats["retreat_m"] = snappedf(player.global_position.distance_to(NAVE), 0.01)
	u.data["retreat_turn"] = stats
	u.check(int(stats.get("cam_inside_enemy_frames", 0)) == 0, "camera never inside a xeno while retreating")
	_clear_enemies()
	await u.frames(20)


# ---------- dodge: strafe 0.15 s after the windup starts ----------

var dodge_log: Array = []


func _dodge_trial(strafe_side: float) -> int:
	_clear_enemies()
	_place(OPEN, 0.0)
	await u.frames(6)
	var x := _spawn_xeno(OPEN + Vector3(0.0, 0.0, -1.45), "Dodge")
	var since := Engine.get_physics_frames()
	x.call(&"setup_swarm", player, false, Vector3.INF)
	if not await _await_state(x, &"windup", 60):
		return -1
	await u.frames(9)
	if strafe_side != 0.0:
		intent.set(&"move", Vector2(strafe_side, 0.0))
	var n := 0
	while is_instance_valid(x) and n < 90 and (x.get("state") == &"windup" or x.get("state") == &"attack"):
		await u.frames(1)
		n += 1
	await u.frames(2)
	intent.set(&"move", Vector2.ZERO)
	var hits := _hits_from(x, since)
	var info := {"side": strafe_side, "hits": hits}
	for ev: Array in events:
		if ev[1] == x and int(ev[2]) >= since:
			info["at_frame"] = int(ev[2]) - since
			info["angle_deg"] = snappedf((ev[3] as Vector2).x, 0.1)
			info["dist_m"] = snappedf((ev[3] as Vector2).y, 0.01)
	dodge_log.append(info)
	_clear_enemies()
	await u.frames(20)
	return hits


func _dodge_check() -> void:
	var still_hits := 0
	var still_trials := 4
	for i in still_trials:
		var h := await _dodge_trial(0.0)
		still_hits += 1 if h > 0 else 0
	var strafe_hits := 0
	var strafe_trials := 8
	for i in strafe_trials:
		var h := await _dodge_trial(1.0 if i % 2 == 0 else -1.0)
		strafe_hits += 1 if h > 0 else 0
	var still_rate := float(still_hits) / float(still_trials)
	var strafe_rate := float(strafe_hits) / float(strafe_trials)
	u.data["dodge"] = {"still_hit_rate": still_rate, "strafe_hit_rate": strafe_rate, "trials": dodge_log,
		"still_trials": still_trials, "strafe_trials": strafe_trials}
	u.check(still_rate >= 0.75, "a standing marine is still bitten (%.2f)" % still_rate)
	_target(strafe_rate <= 0.25, "strafing 0.15 s after the windup starts dodges the bite (%.2f)" % strafe_rate)


# ---------- 4-xeno escape ----------

func _escape_trial(side: float, against_wall: bool = false) -> Dictionary:
	_clear_enemies()
	var centre := OPEN
	var yaw := 0.0
	if against_wall:
		# Back to the first obstacle east of the open nave row, facing west (strafe = north/south).
		var space := player.get_world_3d().direct_space_state
		var f := OPEN + Vector3(0.0, 1.0, 0.0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(f, f + Vector3(14, 0, 0), 1, [player.get_rid()]))
		if not hit.is_empty():
			centre = Vector3((hit.position as Vector3).x - 0.55, OPEN.y, OPEN.z)
		yaw = PI * 0.5
	_place(centre, yaw)
	await u.frames(6)
	centre = player.global_position
	var ring: Array[Node3D] = []
	var fwd := -player.global_basis.z
	var right := player.global_basis.x
	var offsets: Array[Vector3] = []
	if against_wall:
		offsets = [right * 1.0, -right * 1.0, fwd * 1.0 + right * 0.7, fwd * 1.0 - right * 0.7]
	else:
		for i in 4:
			var a := deg_to_rad(45.0 + 90.0 * float(i))
			offsets.append(Vector3(sin(a), 0.0, -cos(a)) * 1.3)
	for i in 4:
		ring.append(_spawn_xeno(centre + offsets[i], "Ring%d" % i))
	await u.frames(1)
	for e in ring:
		e.call(&"setup_swarm", player, false, Vector3.INF)
	# Let the pack settle around the marine for 0.5 s before the escape starts.
	var stats := {}
	var min_pair := 99.0
	for n in 30:
		await u.frames(1)
		_camera_enemy_sample(stats)
		if n >= 15:
			min_pair = minf(min_pair, _ring_spacing(ring))
	var settled := player.global_position
	var start_frame := Engine.get_physics_frames()
	intent.set(&"move", Vector2(side, 0.0))
	var out_frame := -1
	for n in 240:
		await u.frames(1)
		_camera_enemy_sample(stats)
		var d := Vector2(player.global_position.x - settled.x, player.global_position.z - settled.z).length()
		if out_frame < 0 and d >= 2.6:
			out_frame = Engine.get_physics_frames() - start_frame
			break
	intent.set(&"move", Vector2.ZERO)
	stats["escape_s"] = snappedf(float(out_frame) / 60.0, 0.01) if out_frame >= 0 else -1.0
	stats["pack_min_spacing_m"] = snappedf(min_pair, 0.01)
	stats["player_end"] = [snappedf(player.global_position.x, 0.01), snappedf(player.global_position.z, 0.01)]
	stats["moved_m"] = snappedf(Vector2(player.global_position.x - settled.x, player.global_position.z - settled.z).length(), 0.01)
	_clear_enemies()
	await u.frames(20)
	return stats


func _ring_spacing(ring: Array[Node3D]) -> float:
	var best := 99.0
	for i in ring.size():
		for j in range(i + 1, ring.size()):
			if is_instance_valid(ring[i]) and is_instance_valid(ring[j]):
				best = minf(best, Vector2(ring[i].global_position.x - ring[j].global_position.x,
					ring[i].global_position.z - ring[j].global_position.z).length())
	return best


func _escape_check() -> void:
	var right := await _escape_trial(1.0)
	var left := await _escape_trial(-1.0)
	var wall_right := await _escape_trial(1.0, true)
	var wall_left := await _escape_trial(-1.0, true)
	u.data["escape"] = {"right": right, "left": left, "wall_right": wall_right, "wall_left": wall_left}
	for r: Dictionary in [right, left, wall_right, wall_left]:
		_target(float(r.escape_s) > 0.0 and float(r.escape_s) <= 2.0, "strafe out of a 4-xeno ring within 2 s (%.2f)" % float(r.escape_s))
		_target(float(r.pack_min_spacing_m) >= 0.85, "xenos keep shoulder width (%.2f m)" % float(r.pack_min_spacing_m))
		u.check(int(r.get("cam_inside_enemy_frames", 0)) == 0, "camera never inside a xeno in the ring")


# ---------- 01:24 situation and strike pose screenshots ----------

## Pack close in front of the marine with the chainsword at rest (01:24), then one xeno's windup,
## strike and recover frames from the side. Runs on the pre-change build too (`shots` mode).
func _scene_shots() -> void:
	_clear_enemies()
	_place(OPEN, 0.0)
	intent.set(&"weapon_slot", 1)
	await u.frames(30)
	var fwd := -player.global_basis.z
	var right := player.global_basis.x
	var pack: Array[Node3D] = []
	var spots: Array[Vector3] = [fwd * 1.6, fwd * 1.8 + right * 1.0, fwd * 1.8 - right * 1.0, fwd * 3.0 + right * 0.4, fwd * 3.2 - right * 0.8]
	for i in spots.size():
		var e := _spawn_xeno(OPEN + spots[i], "Pack%d" % i)
		e.process_mode = Node.PROCESS_MODE_DISABLED
		pack.append(e)
	await u.frames(20)
	u.data["shot_0124"] = await u.screenshot("d54_0124_pack_chainsword_idle")
	var crosshair_px := await _vm_pixels("d54_0124_vm_probe")
	u.data["shot_0124_crosshair_vm"] = snappedf(crosshair_px, 0.001)
	_clear_enemies()
	await u.frames(10)
	# Strike pose: one xeno 1.4 m ahead, the camera 3 m to its side looking at it.
	_place(OPEN, 0.0)
	await u.frames(4)
	var x := _spawn_xeno(OPEN + fwd * 1.4, "PoseXeno")
	x.call(&"setup_swarm", player, false, Vector3.INF)
	var side_cam := Camera3D.new()
	root.add_child(side_cam)
	side_cam.global_position = x.global_position + right * 3.2 + Vector3(0, 1.3, -0.6)
	side_cam.look_at(x.global_position + Vector3(0, 1.0, 0) + fwd * -0.3)
	side_cam.make_current()
	if await _await_state(x, &"windup", 60):
		await u.frames(int(0.30 * 60.0))
		u.data["pose_windup"] = _pose_probe(x)
		u.data["shot_windup"] = await u.screenshot("d54_xeno_windup")
		await _await_state(x, &"attack", 30)
		await u.frames(4)
		u.data["pose_strike"] = _pose_probe(x)
		var mod := x.find_child("StrikePose", true, false) as SkeletonModifier3D
		if mod != null:
			mod.active = false
			await process_frame
			await process_frame
			u.data["pose_strike_clip_only"] = _pose_probe(x)
			mod.active = true
		u.data["shot_strike"] = await u.screenshot("d54_xeno_strike")
		await u.frames(16)
		u.data["shot_recover"] = await u.screenshot("d54_xeno_recover")
	side_cam.queue_free()
	camera.make_current()
	_clear_enemies()
	await u.frames(4)


## Right hand / chest positions in the xeno body frame (x right, z forward) with the procedural
## strike layer on and the raw clip pose (pose modifier influence 0) for comparison.
func _pose_probe(x: Node3D) -> Dictionary:
	var skel := x.find_child("Skeleton3D", true, false) as Skeleton3D
	var mod := x.find_child("StrikePose", true, false) as SkeletonModifier3D
	if skel == null:
		return {}
	var out := {}
	var hand := skel.find_bone("RightHand")
	var chest := skel.find_bone("Spine02")
	var to_body := x.global_transform.affine_inverse() * skel.global_transform
	var hand_on: Vector3 = to_body * skel.get_bone_global_pose(hand).origin
	var chest_on: Vector3 = to_body * skel.get_bone_global_pose(chest).origin
	out["hand_on"] = [snappedf(hand_on.x, 0.01), snappedf(hand_on.y, 0.01), snappedf(-hand_on.z, 0.01)]
	out["hand_from_chest_side_m"] = snappedf(absf(hand_on.x - chest_on.x), 0.01)
	out["has_modifier"] = mod != null
	if mod != null:
		out["pose_vec"] = str(mod.call(&"pose_now"))
		var h: Vector3 = mod.get(&"hand_in_body")
		out["hand_after_layer"] = [snappedf(h.x, 0.01), snappedf(h.y, 0.01), snappedf(-h.z, 0.01)]
		out["hand_layer_shift_m"] = snappedf(h.distance_to(hand_on), 0.01)
	return out
