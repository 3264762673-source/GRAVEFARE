extends SceneTree
## D-41 3C feel check (rendered, real input, real chainsword swing). M1 V2 only.
## Measures the D-41 procedural first-person arm work and the heavy 3C tuning:
##   1. chainsword swing moves `hands` (position + rotation) above threshold and returns exactly
##      to rest; the three swing screenshots are captured at wind-up / strike / recover;
##   2. held melee swings once, mashing during a swing adds at most one buffered swing (no combo),
##      and the swing still resolves through `weapon_system` at its 0.14 s hit time with one hit;
##   3. the presentation-only path (calling play_swing directly) never starts a weapon swing;
##   4. mouse look stays live on every swing frame (no view lock) and the first shot after the
##      swing follows the current crosshair;
##   5. sprint: speed reaches 10.5 m/s, FOV rises > 2 deg and returns, camera leans forward and
##      the weapon/arms visibly drop, then everything returns;
##   6. landing: camera dips and returns; 3C baseline numbers (7.5/10.5, 0.0024, 0.42/0.14) kept.
##   engine-cli check run --project <game> --script <game>/tests/v2/d41_3c_check.gd --resolution 1280x720 --label D41-3C

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"

var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var weapons: Node
var camera: Camera3D
var vm: Node3D
var hands: Node3D
var bus: Node

var _swings: Array = []
var _hits: Array = []
var _fired: Array = []
var _traced: Array = []
var _landings: Array = []
var _shot_paths: Array = []
var _swing_len: float = 0.42


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(false)
	game = u.game_root()
	var v2 := ResourceLoader.exists("res://game/v2/level/V2Hall.tscn")
	if v2:
		if game.get("v2_intro_enabled") != null:
			game.set("v2_intro_enabled", false)
		(game.get_node("MenuLayer/Menus") as Node).call(&"start_mission")
	else:
		(game.get_node("MenuLayer/Menus") as Node).call(&"choose_and_start", &"root", &"c1_m1")
	await _pf(10)
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	player = game.get("player") as CharacterBody3D
	level = game.get("level") as Node3D
	weapons = player.get("weapons") as Node
	camera = player.get("camera") as Camera3D
	vm = player.get("view_model") as Node3D
	hands = vm.get(&"hands") as Node3D
	bus = root.get_node("/root/CombatEvents")
	u.check(v2, "V2 M1 level loaded (procedural arm path is V2 only)")
	u.check(player != null and level != null and weapons != null and camera != null and vm != null, "level, player, weapons, camera, view model loaded")
	u.check(hands != null and hands.scene_file_path.contains("V2-ARMS"), "V2-ARMS heavy hands are the first-person rig")
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		e.process_mode = Node.PROCESS_MODE_DISABLED
		e.global_position += Vector3(0, -200, 0)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"desktop")
	bus.connect(&"melee_swung", func(id: StringName) -> void: _swings.append([Engine.get_physics_frames(), String(id)]))
	bus.connect(&"weapon_fired", func(id: StringName, muzzle: Transform3D) -> void: _fired.append([Engine.get_physics_frames(), String(id)]))
	bus.connect(&"hit_landed", func(info: Variant) -> void: _hits.append([Engine.get_physics_frames(), String(info.get(&"weapon_id")), float(info.get(&"damage")), float(vm.get(&"_swing_t"))]))
	bus.connect(&"player_landed", func(impact: float) -> void: _landings.append([Engine.get_physics_frames(), impact]))
	weapons.connect(&"shot_traced", func(_id: StringName, _from: Vector3, to: Vector3) -> void: _traced.append([Engine.get_physics_frames(), (to - camera.global_position).normalized(), _cam_fwd()]))
	var current: Resource = weapons.get("current")
	if current == null or int(current.get("kind")) != 0:
		await _tap(KEY_2)
		await _pf(20)
	_place_player(Vector3(28.5, 0.05, 37.5), 0.0)
	await _pf(20)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _pf(2)
	u.check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "pointer captured (real mouse look / fire)")

	await _segment_swing_visual()
	await _segment_swing_gameplay()
	await _segment_hold_and_mash()
	await _segment_sprint()
	await _segment_landing()
	_check_baseline_numbers()

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("D41_3C_RESULT")


# ---------- 1. swing arc amplitude, return, screenshots ----------

func _segment_swing_visual() -> void:
	var melee: Resource = weapons.call(&"weapon_in_slot", 1)
	_swing_len = float(melee.get("swing_time")) if melee != null else 0.42
	var rest_pos: Vector3 = vm.get(&"_hands_rest_pos")
	var rest_rot: Vector3 = vm.get(&"_hands_rest_rot")
	# Rest of the held bolter, measured before the quick melee switches the weapon.
	var rest_muzzle := _muzzle_local()
	var swings_before := _swings.size()
	_key(KEY_F, true)
	await physics_frame
	_key(KEY_F, false)
	var waited := 0
	while _swings.size() == swings_before and waited < 10:
		await physics_frame
		waited += 1
	var max_pos := 0.0
	var max_rot := 0.0
	var shots: Array[String] = []
	var phase_sampled: Array = []
	var frames := 0
	var next_shot := 0
	var thresholds: Array[float] = [0.09, 0.21, 0.33]
	var names: Array[String] = ["d41_3c_swing_windup", "d41_3c_swing_strike", "d41_3c_swing_recover"]
	while frames < 60:
		await process_frame
		frames += 1
		var t: float = float(vm.get(&"_swing_t"))
		var p := hands.position - rest_pos
		var r := hands.rotation - rest_rot
		max_pos = maxf(max_pos, p.length())
		max_rot = maxf(max_rot, r.length())
		if frames in [4, 9, 14, 20]:
			phase_sampled.append({"frame": frames, "t": snappedf(t, 0.001), "k": snappedf(t / _swing_len, 0.001),
				"pos": snappedf(p.length(), 0.001), "rot": snappedf(r.length(), 0.001)})
		if next_shot < 3 and t >= thresholds[next_shot]:
			var path: String = await u.screenshot(names[next_shot])
			shots.append(path)
			next_shot += 1
		if not bool(weapons.get("swinging")) and frames > 3:
			break
	# Settle: the hands must be back on the rest pose, not just "close".
	await process_frame
	await process_frame
	var back_pos := (hands.position - rest_pos).length()
	var back_rot := (hands.rotation - rest_rot).length()
	var back_muzzle := _muzzle_local()
	u.data["swing_visual"] = {
		"swing_frames": frames,
		"max_hands_pos_m": snappedf(max_pos, 0.001),
		"max_hands_rot_rad": snappedf(max_rot, 0.001),
		"return_pos_m": snappedf(back_pos, 0.001),
		"return_rot_rad": snappedf(back_rot, 0.001),
		"rest_muzzle_local": _vec3(rest_muzzle.origin),
		"return_muzzle_local": _vec3(back_muzzle.origin),
		"phases": phase_sampled,
		"screenshots": shots,
	}
	u.check(max_pos > 0.08, "swing moves the hands > 0.08 m in the first person (visible arc)")
	u.check(max_rot > 0.25, "swing rotates the hands > 0.25 rad (blade crosses the view)")
	u.check(back_pos < 0.01 and back_rot < 0.02, "hands return exactly to rest after the swing")
	u.check(frames >= 20 and frames <= 32, "swing lasts ~0.42 s of rendered frames")
	u.check(shots.size() == 3, "wind-up / strike / recover screenshots captured")
	u.data["shot_swing_windup"] = shots[0] if shots.size() > 0 else ""
	u.data["shot_swing_strike"] = shots[1] if shots.size() > 1 else ""
	u.data["shot_swing_recover"] = shots[2] if shots.size() > 2 else ""


# ---------- 2. gameplay timing, damage, presentation-only, live look ----------

func _segment_swing_gameplay() -> void:
	var melee: Resource = weapons.call(&"weapon_in_slot", 1)
	var dummy := _spawn_target()
	await _pf(4)
	_face(_aim_point_of(dummy))
	await _pf(4)
	var swings_before := _swings.size()
	var hits_before := _hits.size()
	var press_frame := Engine.get_physics_frames()
	_key(KEY_F, true)
	await physics_frame
	_key(KEY_F, false)
	var waited := 0
	while _swings.size() == swings_before and waited < 10:
		await physics_frame
		waited += 1
	var swing_frame: int = int(_swings[swings_before][0]) if _swings.size() > swings_before else -1
	# Mouse look on every swing frame: 1.5 deg per physics tick, exactly what the real player gets.
	var sens: float = float((player.get_node("DesktopInput") as Node).get("mouse_sensitivity"))
	var turn_ok := 0
	var turn_total := 0
	var yaw_curve: Array = []
	for i in 12:
		var before_yaw: float = player.rotation.y
		_mouse_look(Vector2(-deg_to_rad(1.5) / sens, 0.0))
		await physics_frame
		turn_total += 1
		var delta := wrapf(player.rotation.y - before_yaw, -PI, PI)
		if absf(delta - deg_to_rad(1.5)) < 0.0005:
			turn_ok += 1
		yaw_curve.append(snappedf(rad_to_deg(delta), 0.001))
	# Let the swing finish and the quick melee return to the bolter.
	var guard := 0
	while bool(weapons.get("swinging")) and guard < 90:
		await physics_frame
		guard += 1
	var hit_frame := -1
	var hit_damage := 0.0
	for k in range(hits_before, _hits.size()):
		if String(_hits[k][1]) == "chainsword":
			hit_frame = int(_hits[k][0])
			hit_damage = float(_hits[k][2])
			break
	var hit_frames := hit_frame - swing_frame if hit_frame >= 0 and swing_frame >= 0 else -1
	var hit_swing_t := 0.0
	for k in range(hits_before, _hits.size()):
		if String(_hits[k][1]) == "chainsword":
			hit_swing_t = float(_hits[k][3])
			break
	u.data["swing_gameplay"] = {
		"weapon": String(melee.get("id")) if melee != null else "",
		"swing_time": float(melee.get("swing_time")) if melee != null else -1.0,
		"hit_time": float(melee.get("hit_time")) if melee != null else -1.0,
		"press_to_swing_frames": swing_frame - press_frame if swing_frame >= 0 else -1,
		"swing_to_hit_frames": hit_frames,
		"hit_damage": hit_damage,
		"hands_swing_t_at_hit": snappedf(hit_swing_t, 0.001),
		"look_frames": turn_total,
		"look_immediate_frames": turn_ok,
	}
	u.check(hit_frame >= 0, "chainsword swing lands on the dummy through weapon_system")
	u.check(hit_frames >= 8 and hit_frames <= 10, "hit resolves at 0.14 s (+/- one 60 Hz tick), driven by weapon_system")
	u.check(hit_damage > 0.0, "the hit carries the weapon_system damage value")
	u.check(hit_swing_t > 0.0 and hit_swing_t < _swing_len, "the hit happens while the procedural arc is playing")
	u.check(turn_ok == turn_total and turn_total == 12, "mouse look is live on every swing frame (no view lock)")

	# The first trigger pull after the quick melee must follow the current crosshair, not the old dir.
	var traced_before := _traced.size()
	_mouse_button(MOUSE_BUTTON_LEFT, true)
	await _pf(4)
	_mouse_button(MOUSE_BUTTON_LEFT, false)
	var spread: float = float((weapons.get("current") as Resource).get("spread_degrees"))
	var shot_err := 999.0
	for k in range(traced_before, _traced.size()):
		shot_err = minf(shot_err, rad_to_deg((_traced[k][1] as Vector3).angle_to(_traced[k][2] as Vector3)))
	u.data["shot_after_swing"] = {"shots": _traced.size() - traced_before, "gun_spread_deg": spread,
		"shot_vs_crosshair_deg": snappedf(shot_err, 0.01)}
	u.check(_traced.size() > traced_before, "trigger fires after the swing returns to the bolter")
	u.check(shot_err <= spread + 0.05, "first shot after the swing follows the current crosshair (within spread)")

	# Presentation-only: a direct play_swing call moves hands but never starts a weapon swing.
	await _pf(10)
	var swings0 := _swings.size()
	var hits0 := _hits.size()
	vm.call(&"play_swing", StringName(melee.get("action_clip")), _swing_len, melee)
	await _pf(6)
	var hands_during := (hands.position - (vm.get(&"_hands_rest_pos") as Vector3)).length()
	await _pf(30)
	var swings1 := _swings.size()
	var hits1 := _hits.size()
	u.data["presentation_only"] = {"hands_moved_m": snappedf(hands_during, 0.001),
		"swings_added": swings1 - swings0, "hits_added": hits1 - hits0, "weapon_swinging": bool(weapons.get("swinging"))}
	u.check(hands_during > 0.01, "direct play_swing animates the hands")
	u.check(swings1 == swings0 and hits1 == hits0 and not bool(weapons.get("swinging")),
		"procedural arm animation writes no gameplay state (no swing, no hit)")
	vm.call(&"reset_pose")
	if is_instance_valid(dummy):
		dummy.queue_free()
	await _pf(4)


# ---------- 3. held melee once, mashing adds at most one buffered swing ----------

func _segment_hold_and_mash() -> void:
	await _pf(30)
	var before := _swings.size()
	_key(KEY_F, true)
	await _pf(60)  # 1.0 s held through the 0.42 s swing
	_key(KEY_F, false)
	await _pf(30)
	var held_swings := _swings.size() - before
	# Cooldown clears 0.05 s after the swing, so a 0.3 s wait is enough.
	await _pf(24)
	var mash_before := _swings.size()
	_key(KEY_F, true)
	await physics_frame
	_key(KEY_F, false)
	for i in 6:
		await _pf(2)
		_key(KEY_F, true)
		await physics_frame
		_key(KEY_F, false)
	await _pf(80)
	var mash_swings := _swings.size() - mash_before
	u.data["melee_hold_mash"] = {"held_press_swings": held_swings, "mash_swings": mash_swings}
	u.check(held_swings == 1, "holding melee swings exactly once")
	u.check(mash_swings >= 1 and mash_swings <= 2, "mashing during a swing adds at most one buffered swing (no combo)")
	await _pf(20)


# ---------- 4. sprint: speed, FOV, lean, weapon drop ----------

func _segment_sprint() -> void:
	_place_player(Vector3(28.5, 0.05, 37.5), 0.0)
	await _pf(30)
	await _pf(30)
	var base_fov: float = camera.fov
	var rest_hands: Vector3 = vm.get(&"_hands_rest_pos")
	var rest_muzzle := _muzzle_local()
	var rest_cam_x: float = camera.rotation.x
	var start_frame := Engine.get_physics_frames()
	_key(KEY_W, true)
	_key(KEY_SHIFT, true)
	var frames_to_10 := -1
	var peak_speed := 0.0
	var peak_fov := base_fov
	var peak_hand_drop := 0.0
	var peak_muzzle_drop := 0.0
	var peak_pitch_down := 0.0
	var lean := 0.0
	var sprint_mix := 0.0
	var shot := ""
	for i in 60:
		await process_frame
		var speed := Vector2(player.velocity.x, player.velocity.z).length()
		peak_speed = maxf(peak_speed, speed)
		if frames_to_10 < 0 and speed >= 10.0:
			frames_to_10 = Engine.get_physics_frames() - start_frame
		peak_fov = maxf(peak_fov, camera.fov)
		sprint_mix = maxf(sprint_mix, float(vm.get(&"_sprint_blend")))
		var drop := rest_hands.y - hands.position.y
		peak_hand_drop = maxf(peak_hand_drop, drop)
		var muzzle := _muzzle_local()
		peak_muzzle_drop = maxf(peak_muzzle_drop, rest_muzzle.origin.y - muzzle.origin.y)
		var rest_pitch := rad_to_deg(asin(clampf(-rest_muzzle.basis.z.normalized().y, -1.0, 1.0)))
		var pitch := rad_to_deg(asin(clampf(-muzzle.basis.z.normalized().y, -1.0, 1.0)))
		peak_pitch_down = maxf(peak_pitch_down, rest_pitch - pitch)
		lean = rest_cam_x - camera.rotation.x
		if i == 42 and shot == "":
			shot = await u.screenshot("d41_3c_sprint")
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	var stop_frame := Engine.get_physics_frames()
	var return_frame := -1
	var settled_fov := camera.fov
	var sprint_visual := {"fov": snappedf(peak_fov, 0.01), "hand_drop": snappedf(peak_hand_drop, 0.001),
		"muzzle_drop": snappedf(peak_muzzle_drop, 0.001), "pitch_down_deg": snappedf(peak_pitch_down, 0.01),
		"lean_deg": snappedf(rad_to_deg(lean), 0.01), "sprint_blend": snappedf(sprint_mix, 0.001)}
	for i in 50:
		await process_frame
		if return_frame < 0 and camera.fov <= base_fov + 0.2:
			return_frame = Engine.get_physics_frames() - stop_frame
		settled_fov = camera.fov
	var back := {
		"fov": snappedf(settled_fov, 0.01),
		"fov_return_frames": return_frame,
		"fov_return_ms": snappedf(float(return_frame) * 1000.0 / 60.0, 1.0) if return_frame >= 0 else -1.0,
		"hands_return_m": snappedf((hands.position - rest_hands).length(), 0.001),
		"cam_lean_return_deg": snappedf(rad_to_deg(rest_cam_x - camera.rotation.x), 0.01),
	}
	u.data["sprint"] = {"base_fov": snappedf(base_fov, 0.01), "peak_speed_mps": snappedf(peak_speed, 0.01),
		"frames_to_10_mps": frames_to_10, "visual": sprint_visual, "return": back,
		"screen_hint": "%d frames to 10 m/s at 60 Hz = %.0f ms" % [frames_to_10, float(frames_to_10) * 16.7],
		"shot_sprint": shot}
	u.check(frames_to_10 >= 0 and frames_to_10 <= 12, "sprint still reaches 10 m/s in ~0.15 s (baseline acceleration)")
	u.check(peak_speed >= 10.35 and peak_speed <= 10.65, "sprint top speed stays 10.5 m/s")
	u.check(peak_fov >= base_fov + 2.0, "sprint FOV rises > 2 deg")
	u.check(peak_hand_drop > 0.02 or peak_muzzle_drop > 0.02, "sprint lowers the weapon in the first person")
	u.check(peak_pitch_down > 1.0, "sprint angles the weapon muzzle down")
	u.check(rad_to_deg(lean) > 0.3, "sprint leans the camera forward")
	u.check(return_frame >= 0 and return_frame <= 36, "sprint FOV settles back within 0.6 s")
	u.check(back["hands_return_m"] < 0.01 and back["cam_lean_return_deg"] < 0.2, "sprint pose and lean return to rest")
	u.data["shot_sprint"] = shot


# ---------- 5. landing dip ----------

func _segment_landing() -> void:
	_place_player(Vector3(28.5, 0.05, 37.5), 0.0)
	await _pf(30)
	var land_before := _landings.size()
	var bal: Resource = player.get("balance")
	# V2 maps Space to dodge, not jump, so the fixture launches the real jump velocity and lets
	# normal gravity + move_and_slide produce the landing event.
	player.velocity = Vector3(0.0, sqrt(2.0 * float(bal.get("gravity")) * float(bal.get("jump_height"))), 0.0)
	await physics_frame
	var min_y := 0.0
	var was_air := false
	var landed_frame := -1
	var landed_sample := -1
	var y_after_035 := 0.0
	var y_after_050 := 0.0
	var shot := ""
	var tail: Array = []
	for i in 150:
		await process_frame
		var y: float = camera.position.y
		min_y = minf(min_y, y)
		if not player.is_on_floor():
			was_air = true
		elif was_air and landed_frame < 0:
			landed_frame = Engine.get_physics_frames()
			landed_sample = i
		if y < -0.02 and shot == "":
			shot = await u.screenshot("d41_3c_landing")
		if landed_sample >= 0 and i - landed_sample in [6, 12, 21, 30]:
			tail.append({"ms_after_landing": snappedf(float(i - landed_sample) * 16.7, 0.1),
				"camera_y": snappedf(y, 0.004), "on_floor": player.is_on_floor()})
		if i == landed_sample + 21:
			y_after_035 = y
		if i == landed_sample + 30:
			y_after_050 = y
		if landed_sample >= 0 and i >= landed_sample + 36:
			break
	var impact := 0.0
	var land_frame := -1
	if _landings.size() > land_before:
		impact = float(_landings[land_before][1])
		land_frame = int(_landings[land_before][0])
	var back_y: float = camera.position.y
	u.data["landing"] = {"impact": snappedf(impact, 0.01), "min_camera_y_m": snappedf(min_y, 0.004),
		"landed": landed_frame >= 0, "tail": tail, "camera_y_0_35s": snappedf(y_after_035, 0.004),
		"camera_y_0_50s": snappedf(y_after_050, 0.004), "settled_camera_y": snappedf(back_y, 0.004),
		"shot_landing": shot}
	u.check(land_frame >= 0 and impact > 0.0, "real jump produced a landing event")
	u.check(min_y <= -0.02, "landing dips the camera downward")
	u.check(min_y >= -0.12, "landing dip is readable, not a camera slam")
	u.check(y_after_035 > -0.01 and back_y > -0.01, "camera returns to rest within 0.35 s after the landing dip")
	u.data["shot_landing"] = shot


# ---------- 6. 3C baseline numbers ----------

func _check_baseline_numbers() -> void:
	var bal: Resource = player.get("balance")
	var sens: float = float((player.get_node("DesktopInput") as Node).get("mouse_sensitivity"))
	var melee: Resource = weapons.call(&"weapon_in_slot", 1)
	u.data["baseline"] = {"walk_speed": float(bal.get("walk_speed")), "sprint_speed": float(bal.get("sprint_speed")),
		"mouse_sensitivity": sens, "swing_time": float(melee.get("swing_time")), "hit_time": float(melee.get("hit_time")),
		"sprint_fov_boost": float(camera.get("sprint_fov_boost")), "bob_height": float(camera.get("bob_height")),
		"landing_dip_cap": 0.095}
	u.check(is_equal_approx(float(bal.get("walk_speed")), 7.5), "3C baseline: walk 7.5 m/s unchanged")
	u.check(is_equal_approx(float(bal.get("sprint_speed")), 10.5), "3C baseline: sprint 10.5 m/s unchanged")
	u.check(is_equal_approx(sens, 0.0024), "3C baseline: mouse sensitivity 0.0024 unchanged")
	u.check(is_equal_approx(float(melee.get("swing_time")), 0.42) and is_equal_approx(float(melee.get("hit_time")), 0.14),
		"3C baseline: chainsword 0.42 s / 0.14 s unchanged")
	u.check(float(camera.get("sprint_fov_boost")) > 2.0, "3C: sprint FOV boost kept above the 2 deg contract")


# ---------- helpers ----------

func _place_player(spot: Vector3, yaw: float) -> void:
	player.global_position = level.to_global(spot)
	player.rotation.y = yaw
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.velocity = Vector3.ZERO


func _face(point: Vector3) -> void:
	var dir := (point - camera.global_position).normalized()
	player.rotation.y = atan2(-dir.x, -dir.z)
	var pitch := clampf(asin(clampf(dir.y, -1.0, 1.0)), -1.4, 1.4)
	player.set(&"pitch", pitch)
	(player.get("head") as Node3D).rotation.x = pitch


func _spawn_target() -> Node3D:
	var xeno := (load(XENO) as PackedScene).instantiate() as Node3D
	var holder: Node = level.get_node_or_null("Enemies")
	if holder == null:
		holder = level
	holder.add_child(xeno)
	xeno.global_position = player.global_position + _flat_forward() * 1.8 - Vector3(0, 0.05, 0)
	xeno.set_physics_process(false)
	xeno.set_process(false)
	return xeno


func _aim_point_of(target: Node3D) -> Vector3:
	return target.call(&"aim_point") as Vector3


func _muzzle_local() -> Transform3D:
	return camera.global_transform.affine_inverse() * (vm.call(&"muzzle_transform") as Transform3D)


func _flat_forward() -> Vector3:
	var f := _cam_fwd()
	return Vector3(f.x, 0.0, f.z).normalized()


func _cam_fwd() -> Vector3:
	return -camera.global_basis.z.normalized()


func _vec3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _pf(count: int) -> void:
	for i in count:
		await physics_frame


func _tap(keycode: Key) -> void:
	_key(keycode, true)
	await physics_frame
	_key(keycode, false)
	await physics_frame


func _key(keycode: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = keycode
	event.keycode = keycode
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _mouse_look(pixels: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.screen_relative = pixels
	event.relative = pixels
	event.position = root.get_mouse_position()
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _mouse_button(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = root.get_mouse_position()
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()
