extends SceneTree
## V2-BASE 3C fixed route (docs/design_v2.md §3/§8, V2-AC-02). Self-contained so the same file runs
## on main (V2 hall) and on the frozen v0.1.1 copy (C1M1). Real InputEvents drive the player:
##   ① strafe right while turning onto a landmark, release, measure view drift and stop time;
##   ② hold fire, press melee mid-burst, turn during the swing, measure press->swing frames and the
##      gun/shot direction against the current crosshair after the gun returns;
##   ③ whiff a swing while turning, measure per-frame yaw response and swing-end -> next shot.
## Enemies are parked (disabled, moved 200 m down) so swings miss and nothing interferes.
##   engine-cli check run --project <game> --script <game>/tests/v2/v2_base_3c.gd --label V2-BASE-3C --resolution 1280x720
##   engine-cli check run --project <game>/tmp/v011_base --script <game>/tests/v2/v2_base_3c.gd --label V2-BASE-3C-V011 --resolution 1280x720

const Util = preload("res://tests/doom/check_util.gd")
const LANDMARK_DISTANCE: float = 8.0
## Landmark ahead-left while strafing right: the classic "strafe and turn onto a target" move.
const LANDMARK_YAW_DEG: float = 40.0
## Release D once the crosshair is within this angle of the landmark.
const AIM_TOLERANCE_RAD: float = 0.006

var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var weapons: Node
var camera: Camera3D
var is_v2: bool = false
var _swung: Array = []
var _fired: Array = []
var _traced: Array = []
var _changed: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	is_v2 = ResourceLoader.exists("res://game/v2/level/V2Hall.tscn")
	u.data["version"] = "main_v2" if is_v2 else "v0.1.1"
	await u.enter_main(false)
	game = u.game_root()
	var menus: Node = game.get_node("MenuLayer/Menus")
	if is_v2:
		# Fixture: skip the first-entry intro shot so the route starts in control.
		if game.get("v2_intro_enabled") != null:
			game.set("v2_intro_enabled", false)
		menus.call(&"start_mission")
	else:
		menus.call(&"choose_and_start", &"root", "c1_m1")
	await _pf(10)
	var tutorial: Node = game.get_node_or_null("TutorialLayer/Tutorial")
	if tutorial != null and tutorial.has_method(&"stop"):
		tutorial.call(&"stop")
	player = game.get("player")
	level = game.get("level")
	weapons = player.get("weapons")
	camera = player.get("camera")
	u.check(player != null and level != null, "level and player loaded")
	u.data["level_id"] = String(level.get("level_id"))
	for node in get_nodes_in_group(&"enemy"):
		var e := node as Node3D
		e.process_mode = Node.PROCESS_MODE_DISABLED
		e.global_position += Vector3(0, -200, 0)
	player.set(&"invulnerable", true)
	player.call(&"set_input_owner", &"desktop")
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"melee_swung", func(id: StringName) -> void: _swung.append([Engine.get_physics_frames(), String(id)]))
	bus.connect(&"weapon_fired", func(id: StringName, muzzle: Transform3D) -> void:
		_fired.append([Engine.get_physics_frames(), String(id), -muzzle.basis.z.normalized(), _cam_fwd()]))
	# The ray starts at the camera; the trace starts at the muzzle. Measure from the camera.
	weapons.connect(&"shot_traced", func(_id: StringName, _from: Vector3, to: Vector3) -> void:
		_traced.append([Engine.get_physics_frames(), (to - camera.global_position).normalized(), _cam_fwd()]))
	weapons.connect(&"weapon_changed", func(data: Resource) -> void:
		_changed.append([Engine.get_physics_frames(), String(data.get("id")), int(data.get("kind"))]))
	# Hold a firearm (v0.1.1 ROOT starts with the axe + Glock; V2 starts on the bolter).
	var current: Resource = weapons.get("current")
	if current == null or int(current.get("kind")) != 0:
		await _tap(KEY_2)
		await _pf(20)
	_snapshot_params()
	# Fixed start spot with >= 8 m of free floor to the right (V2: hall centre; C1: colossus room).
	var spot: Vector3 = Vector3(28.5, 0.05, 37.5) if is_v2 else Vector3(43.5, 0.05, 40.5)
	player.global_position = level.to_global(spot)
	player.rotation.y = 0.0
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.velocity = Vector3.ZERO
	await _pf(20)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await _pf(2)
	u.data["mouse_captured"] = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	u.check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "pointer captured (mouse look and fire enabled)")
	var eye: Vector3 = camera.global_position
	var yaw := deg_to_rad(LANDMARK_YAW_DEG)
	var landmark := eye + Vector3(-sin(yaw), 0.0, -cos(yaw)) * LANDMARK_DISTANCE
	_add_marker(landmark)
	await _segment_strafe_turn(landmark)
	await _segment_fire_melee(landmark)
	await _segment_whiff_refire()
	u.data["fired_total"] = _fired.size()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	current_scene.queue_free()
	await process_frame
	await process_frame
	u.finish("V2_BASE_3C_RESULT")


# ---------- ① strafe + turn onto a landmark, release ----------

func _segment_strafe_turn(landmark: Vector3) -> void:
	var start: Vector3 = player.global_position
	_key(KEY_D, true)
	await _pf(12)
	var strafe_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var turn_frames := 0
	while turn_frames < 90:
		var err := _aim_error(landmark)
		if absf(err.x) < AIM_TOLERANCE_RAD and absf(err.y) < AIM_TOLERANCE_RAD:
			break
		_aim_step(err, 22.0, 12.0)
		# Mouse look applies at once: if this step landed on the landmark, let go of D now,
		# before the next tick moves the body (what a player does on reaching the mark).
		err = _aim_error(landmark)
		if absf(err.x) < AIM_TOLERANCE_RAD and absf(err.y) < AIM_TOLERANCE_RAD:
			turn_frames += 1
			break
		await physics_frame
		turn_frames += 1
	_key(KEY_D, false)
	var release_fwd := _cam_fwd()
	var release_speed := Vector2(player.velocity.x, player.velocity.z).length()
	var release_err := rad_to_deg(release_fwd.angle_to((landmark - camera.global_position).normalized()))
	var drift := 0.0
	var stop_frame := -1
	var drift_curve: Array = []
	for i in 30:
		await physics_frame
		var d := rad_to_deg(release_fwd.angle_to(_cam_fwd()))
		drift = maxf(drift, d)
		drift_curve.append(snappedf(d, 0.0001))
		if stop_frame < 0 and Vector2(player.velocity.x, player.velocity.z).length() < 0.01:
			stop_frame = i + 1
	var end_err := rad_to_deg(_cam_fwd().angle_to((landmark - camera.global_position).normalized()))
	var r := {
		"strafe_speed_mps": snappedf(strafe_speed, 0.001),
		"turn_frames": turn_frames,
		"strafe_distance_m": snappedf(player.global_position.distance_to(start), 0.01),
		"speed_at_release_mps": snappedf(release_speed, 0.001),
		"aim_error_at_release_deg": snappedf(release_err, 0.001),
		"view_drift_0_5s_max_deg": snappedf(drift, 0.0001),
		"drift_curve_deg": drift_curve,
		"stop_frames": stop_frame,
		"stop_ms": snappedf(float(stop_frame) * 1000.0 / float(Engine.physics_ticks_per_second), 0.1),
		"landmark_error_after_0_5s_deg": snappedf(end_err, 0.001),
	}
	u.data["c1_strafe_turn"] = r
	u.check(turn_frames < 90, "① turned onto the landmark while strafing")
	u.check(strafe_speed > 5.0, "① strafe reached speed (real D key)")
	u.check(release_speed > 5.0, "① still at strafe speed on release (stop measured from momentum, not a wall)")
	u.check(drift < 0.5, "① view does not drift after release (< 0.5 deg)")
	u.check(stop_frame > 0 and stop_frame <= 12, "① stops within 0.2 s of release")
	u.data["shot_1"] = await u.screenshot("3c_1_stop_%s" % ("v2" if is_v2 else "v011"))


# ---------- ② melee while firing, turn during the swing ----------

func _segment_fire_melee(landmark: Vector3) -> void:
	_mouse_button(MOUSE_BUTTON_LEFT, true)
	await _pf(24)
	var shots_before := _fired.size()
	var vm: Node3D = player.get("view_model")
	var base_muzzle := rad_to_deg(_muzzle_fwd(vm).angle_to(_cam_fwd()))
	var old_fwd := _cam_fwd()
	var swings_before := _swung.size()
	var changes_before := _changed.size()
	var traced_before := _traced.size()
	var press_frame := Engine.get_physics_frames()
	_key(KEY_F, true)
	var waited := 0
	while _swung.size() == swings_before and waited < 15:
		await physics_frame
		waited += 1
	var melee_frames: int = int(_swung[swings_before][0]) - press_frame if _swung.size() > swings_before else -1
	var melee_id: String = String(_swung[swings_before][1]) if _swung.size() > swings_before else ""
	await _pf(2)
	_key(KEY_F, false)
	# Turn 30 deg right during the swing (2.5 deg per frame for 12 frames).
	var sens: float = float(player.get_node("DesktopInput").get("mouse_sensitivity"))
	for i in 12:
		_mouse_look(Vector2(deg_to_rad(2.5) / sens, 0.0))
		await physics_frame
	var back_frame := -1
	waited = 0
	while back_frame < 0 and waited < 90:
		for k in range(changes_before, _changed.size()):
			if int(_changed[k][2]) == 0:
				back_frame = int(_changed[k][0])
		if back_frame < 0:
			await physics_frame
			waited += 1
	var at_return := {"muzzle_vs_crosshair_deg": snappedf(rad_to_deg(_muzzle_fwd(vm).angle_to(_cam_fwd())), 0.01),
		"muzzle_vs_old_dir_deg": snappedf(rad_to_deg(_muzzle_fwd(vm).angle_to(old_fwd)), 0.01)}
	var settle: Array = []
	for i in 20:
		await physics_frame
		if i in [2, 5, 9, 19]:
			settle.append({"frame": i + 1, "muzzle_vs_crosshair_deg": snappedf(rad_to_deg(_muzzle_fwd(vm).angle_to(_cam_fwd())), 0.01)})
	var first_shot := {}
	for k in range(traced_before, _traced.size()):
		if int(_traced[k][0]) >= back_frame:
			first_shot = {"frames_after_return": int(_traced[k][0]) - back_frame,
				"shot_vs_crosshair_deg": snappedf(rad_to_deg((_traced[k][1] as Vector3).angle_to(_traced[k][2])), 0.01),
				"shot_vs_old_dir_deg": snappedf(rad_to_deg((_traced[k][1] as Vector3).angle_to(old_fwd)), 0.01)}
			break
	_mouse_button(MOUSE_BUTTON_LEFT, false)
	var current: Resource = weapons.get("current")
	var spread: float = float(current.get("spread_degrees")) if current != null else 0.0
	var r := {
		"shots_before_melee": shots_before,
		"melee_weapon": melee_id,
		"press_to_swing_frames": melee_frames,
		"swing_to_return_frames": back_frame - int(_swung[swings_before][0]) if melee_frames >= 0 and back_frame >= 0 else -1,
		"muzzle_vs_crosshair_before_melee_deg": snappedf(base_muzzle, 0.01),
		"at_return": at_return,
		"settle": settle,
		"first_shot_after_return": first_shot,
		"gun_spread_deg": spread,
		"returned_to": String(current.get("id")) if current != null else "",
	}
	u.data["c2_fire_melee"] = r
	u.check(shots_before >= 1, "② fired before melee (held LMB)")
	u.check(melee_frames >= 0 and melee_frames <= 1, "② melee swings within one physics frame of F")
	u.check(back_frame >= 0, "② gun returned after the quick melee")
	u.check(not first_shot.is_empty() and float(first_shot["shot_vs_crosshair_deg"]) <= spread + 0.05, "② first shot after return follows the current crosshair (within spread)")
	u.check(not first_shot.is_empty() and float(first_shot["shot_vs_old_dir_deg"]) > 20.0, "② shot does not snap back to the pre-swing direction")
	u.data["shot_2"] = await u.screenshot("3c_2_return_%s" % ("v2" if is_v2 else "v011"))


# ---------- ③ whiff + turn + refire ----------

func _segment_whiff_refire() -> void:
	await _pf(30)
	var sens: float = float(player.get_node("DesktopInput").get("mouse_sensitivity"))
	var results: Array = []
	for variant in ["tap_near_end", "held_through_end", "tap_after_end"]:
		var swings_before := _swung.size()
		var changes_before := _changed.size()
		var fired_before := _fired.size()
		await _tap(KEY_F)
		var waited := 0
		while _swung.size() == swings_before and waited < 10:
			await physics_frame
			waited += 1
		var turn_ok := 0
		var turn_total := 0
		var tapped := false
		var held := false
		var guard := 0
		while bool(weapons.get("swinging")) and guard < 90:
			guard += 1
			var before_yaw: float = player.rotation.y
			_mouse_look(Vector2(-deg_to_rad(1.5) / sens, 0.0))
			var after_yaw: float = player.rotation.y
			turn_total += 1
			if absf(wrapf(after_yaw - before_yaw - deg_to_rad(1.5), -PI, PI)) < 0.0005:
				turn_ok += 1
			var left: float = float(weapons.get("swing_left"))
			if variant == "tap_near_end" and not tapped and left <= 4.0 / 60.0:
				tapped = true
				_mouse_button(MOUSE_BUTTON_LEFT, true)
				await physics_frame
				_mouse_button(MOUSE_BUTTON_LEFT, false)
				continue
			if variant == "held_through_end" and not held and left <= 6.0 / 60.0:
				held = true
				_mouse_button(MOUSE_BUTTON_LEFT, true)
			await physics_frame
		if variant == "tap_after_end":
			# First physics tick after the swing ended: a fresh click.
			_mouse_button(MOUSE_BUTTON_LEFT, true)
			await physics_frame
			_mouse_button(MOUSE_BUTTON_LEFT, false)
		var end_frame := -1
		for k in range(changes_before, _changed.size()):
			if int(_changed[k][2]) == 0:
				end_frame = int(_changed[k][0])
		await _pf(12)
		var refire := -1
		for k in range(fired_before, _fired.size()):
			if end_frame >= 0 and int(_fired[k][0]) >= end_frame:
				refire = int(_fired[k][0]) - end_frame
				break
		var tap_shot_in_swing := false
		for k in range(fired_before, _fired.size()):
			if end_frame < 0 or int(_fired[k][0]) < end_frame:
				tap_shot_in_swing = true
		if held:
			_mouse_button(MOUSE_BUTTON_LEFT, false)
		results.append({"variant": variant, "swing_frames": guard, "yaw_immediate_frames": turn_ok,
			"yaw_turn_frames": turn_total, "end_to_shot_frames": refire, "shot_before_end": tap_shot_in_swing})
		await _pf(30)
		if variant == "held_through_end":
			u.data["shot_3"] = await u.screenshot("3c_3_refire_%s" % ("v2" if is_v2 else "v011"))
	u.data["c3_whiff_refire"] = results
	u.check(int(results[0]["yaw_immediate_frames"]) == int(results[0]["yaw_turn_frames"]) and int(results[0]["yaw_turn_frames"]) > 10, "③ mouse turn applies on every swing frame (no view lock)")
	u.check(int(results[1]["end_to_shot_frames"]) >= 0 and int(results[1]["end_to_shot_frames"]) <= 1, "③ held trigger fires within one frame of the swing end")
	u.check(int(results[2]["end_to_shot_frames"]) >= 0 and int(results[2]["end_to_shot_frames"]) <= 2, "③ a fresh click right after the swing fires at once")


# ---------- helpers ----------

func _snapshot_params() -> void:
	var bal: Resource = player.get("balance")
	var melee: Resource = weapons.call(&"weapon_in_slot", 1)
	var gun: Resource = weapons.get("current")
	var p := {
		"base_fov": float(camera.get("base_fov")),
		"sprint_fov_boost": float(camera.get("sprint_fov_boost")),
		"mouse_sensitivity_rad_per_px": float(player.get_node("DesktopInput").get("mouse_sensitivity")),
		"max_pitch_deg": float(player.get("max_pitch_degrees")),
		"physics_ticks": Engine.physics_ticks_per_second,
	}
	for key in ["walk_speed", "sprint_speed", "jump_height", "gravity", "ground_accel", "ground_decel",
			"air_accel", "air_drag", "aim_move_multiplier", "input_buffer_time", "jump_buffer_time", "coyote_time"]:
		p[key] = float(bal.get(key))
	if melee != null:
		p["melee"] = {"id": String(melee.get("id")), "swing_time": float(melee.get("swing_time")),
			"hit_time": float(melee.get("hit_time")), "melee_range": float(melee.get("melee_range")),
			"melee_arc_degrees": float(melee.get("melee_arc_degrees")), "damage": float(melee.get("damage")),
			"cam_kick_yaw": float(melee.get("cam_kick_yaw_degrees")), "cam_kick_pitch": float(melee.get("cam_kick_pitch_degrees"))}
	if gun != null:
		p["gun"] = {"id": String(gun.get("id")), "rpm": float(gun.get("rpm")), "automatic": bool(gun.get("automatic")),
			"spread_degrees": float(gun.get("spread_degrees")), "aim_fov_degrees": float(gun.get("aim_fov_degrees")),
			"damage": float(gun.get("damage"))}
	u.data["params"] = p


func _add_marker(at: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.35, 0.35, 0.35)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.1)
	box.material = mat
	mesh.mesh = box
	mesh.name = "V2BaseLandmark"
	level.add_child(mesh)
	mesh.global_position = at


func _cam_fwd() -> Vector3:
	return -camera.global_basis.z.normalized()


func _muzzle_fwd(vm: Node3D) -> Vector3:
	return -(vm.call(&"muzzle_transform") as Transform3D).basis.z.normalized()


func _aim_error(point: Vector3, lead: Vector3 = Vector3.ZERO) -> Vector2:
	var fwd := _cam_fwd()
	var desired := (point - camera.global_position - lead).normalized()
	var yaw_delta := wrapf(atan2(-desired.x, -desired.z) - atan2(-fwd.x, -fwd.z), -PI, PI)
	var pitch_delta := asin(clampf(desired.y, -1.0, 1.0)) - asin(clampf(fwd.y, -1.0, 1.0))
	return Vector2(yaw_delta, pitch_delta)


func _aim_step(err: Vector2, max_x: float, max_y: float) -> void:
	var sens: float = float(player.get_node("DesktopInput").get("mouse_sensitivity"))
	_mouse_look(Vector2(clampf(-err.x / sens, -max_x, max_x), clampf(-err.y / sens, -max_y, max_y)))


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
