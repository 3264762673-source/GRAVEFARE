extends SceneTree
## D54-FEEL weapon feel and settings check (docs/execution/D54-FEEL.md items 3, 5, 6). Real V2
## mission, real intent (fire / weapon slot / move). Measures and asserts:
##   FOV setting: [video] fov read/clamped/defaulted, unknown keys kept, live camera update, view
##   model keeps its on-screen size at any FOV, pause-menu slider drives the setting;
##   recoil split: automatic camera impulse back to zero within 0.15 s of the last shot, gun body
##   kick present; heavy single shots kick the gun further and return slower;
##   camera feedback strength 0: no camera kick, gun recoil and enemy hit reaction still read;
##   landing: one short camera dip without rebound;
##   wall retract: weapon pulls in at a wall, the shot ray still stops at the wall.
##   engine-cli check run --project <wt> --script <wt>/tests/d54/feel_weapon_check.gd \
##     --resolution 1280x720 --label D54-FEEL-WPN
## Prints D54_FEEL_WEAPON_RESULT checks=N failures=M.

const Util = preload("res://tests/doom/check_util.gd")
const XENO := "res://game/v2/enemies/Xeno.tscn"
const OPEN := Vector3(30.0, 0.05, 37.5)

var u: Util
var game: Node
var player: CharacterBody3D
var intent: Object
var camera: Camera3D
var view_model: Node3D
var weapons: Node
var settings: Node
var feedback: Node
var enemies: Node3D
var fired: Array = []
var traced: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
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
	settings = game.get_node("GameSettings")
	feedback = game.get_node("FeedbackDirector")
	enemies = level.get_node("Enemies") as Node3D
	# Isolated settings file: never touch the creator's user://brainrot_settings.cfg.
	settings.set("path", u.out_dir.path_join("settings_fixture.cfg"))
	var mission: Node = level.get_node_or_null("Mission")
	if mission != null:
		mission.set_process(false)
		mission.set_physics_process(false)
	for node: Node in enemies.get_children():
		node.queue_free()
	player.call(&"set_input_owner", &"script")
	player.set(&"invulnerable", true)
	var bus: Node = root.get_node("/root/CombatEvents")
	bus.connect(&"weapon_fired", func(id: StringName, _m: Transform3D) -> void: fired.append([Engine.get_physics_frames(), String(id)]))
	weapons.connect(&"shot_traced", func(_id: StringName, _from: Vector3, to: Vector3) -> void: traced.append(to))
	await u.frames(140)

	await _fov_settings_check()
	await _recoil_check()
	await _strength_zero_check()
	await _landing_check()
	await _wall_check()
	u.finish("D54_FEEL_WEAPON_RESULT")


func _place(at: Vector3, yaw: float = 0.0) -> void:
	intent.call(&"clear")
	player.global_position = at
	player.rotation.y = yaw
	player.set(&"pitch", 0.0)
	(player.get("head") as Node3D).rotation.x = 0.0
	player.velocity = Vector3.ZERO


func _write_cfg(path: String, values: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", 1)
	for key: String in values:
		var parts := key.split("/")
		cfg.set_value(parts[0], parts[1], values[key])
	cfg.save(path)


# ---------- FOV setting ----------

func _fov_settings_check() -> void:
	var path: String = settings.get("path")
	_write_cfg(path, {})
	settings.call(&"load_settings")
	await u.frames(2)
	u.check(is_equal_approx(float(settings.get("fov")), 63.0), "missing [video] fov reads the default 63")
	u.check(is_equal_approx(float(camera.get("base_fov")), 63.0), "camera base FOV follows the default")
	_write_cfg(path, {"video/fov": 72.0, "video/future_key": "keep me"})
	settings.call(&"load_settings")
	await u.frames(2)
	u.data["fov_loaded"] = settings.get("fov")
	u.check(is_equal_approx(float(settings.get("fov")), 72.0), "stored fov 72 is read")
	u.check(is_equal_approx(float(camera.get("base_fov")), 72.0), "camera applies the stored fov live")
	settings.call(&"save_settings")
	var cfg := ConfigFile.new()
	cfg.load(path)
	u.check(String(cfg.get_value("video", "future_key", "")) == "keep me", "unknown [video] key kept on save")
	u.check(int(cfg.get_value("meta", "version", 0)) == 1, "settings version unchanged (1)")
	_write_cfg(path, {"video/fov": 140.0})
	settings.call(&"load_settings")
	u.check(is_equal_approx(float(settings.get("fov")), 80.0), "out-of-range fov clamps to 80")
	_write_cfg(path, {"video/fov": "wide"})
	settings.call(&"load_settings")
	u.check(is_equal_approx(float(settings.get("fov")), 63.0), "non-number fov reads the default")
	# View model keeps its on-screen size: project the muzzle at 63 and 80.
	_place(OPEN)
	intent.set(&"weapon_slot", 2)
	await u.frames(40)
	settings.call(&"set_value", &"fov", 63.0)
	await u.frames(3)
	var at63: Vector2 = camera.unproject_position(view_model.call(&"muzzle_transform").origin)
	var fov63: float = camera.fov
	settings.call(&"set_value", &"fov", 80.0)
	await u.frames(3)
	var at80: Vector2 = camera.unproject_position(view_model.call(&"muzzle_transform").origin)
	var fov80: float = camera.fov
	u.data["fov_muzzle_px"] = {"at63": [snappedf(at63.x, 0.1), snappedf(at63.y, 0.1)], "at80": [snappedf(at80.x, 0.1), snappedf(at80.y, 0.1)],
		"camera_fov": [fov63, fov80], "vm_scale": snappedf(view_model.scale.x, 0.001)}
	u.check(fov80 > fov63 + 15.0, "world FOV widens with the setting (%.1f -> %.1f)" % [fov63, fov80])
	u.check(at63.distance_to(at80) <= 3.0, "view model stays put on screen when the world FOV changes (%.1f px)" % at63.distance_to(at80))
	# Aim zoom keeps its ratio to the base FOV.
	intent.set(&"aim", true)
	await u.frames(30)
	var aim80: float = camera.fov
	intent.set(&"aim", false)
	await u.frames(30)
	settings.call(&"set_value", &"fov", 63.0)
	intent.set(&"aim", true)
	await u.frames(30)
	var aim63: float = camera.fov
	intent.set(&"aim", false)
	await u.frames(30)
	u.data["aim_fov"] = {"at63": snappedf(aim63, 0.01), "at80": snappedf(aim80, 0.01)}
	u.check(absf(aim63 / 63.0 - aim80 / 80.0) < 0.02, "aim FOV keeps the same zoom ratio at 63 and 80")
	# Pause-menu slider.
	var pause_menu: Node = game.get("pause_menu")
	var controls: Dictionary = pause_menu.get("_controls")
	var slider := controls.get(&"fov") as HSlider
	u.check(slider != null, "settings page has an FOV slider")
	if slider != null:
		u.check(is_equal_approx(slider.min_value, 55.0) and is_equal_approx(slider.max_value, 80.0), "FOV slider range 55-80")
		slider.value = 70.0
		await u.frames(2)
		u.check(is_equal_approx(float(settings.get("fov")), 70.0), "moving the slider sets the fov")
		var label := pause_menu.get("_fov_label") as Label
		u.data["fov_label_70"] = label.text if label != null else ""
		u.check(label != null and label.text.contains("70") and label.text.contains("102"), "slider label shows vertical and 16:9 horizontal")
		slider.value = 63.0
		await u.frames(2)
		u.data["fov_label_63"] = label.text if label != null else ""


# ---------- recoil rhythm ----------

func _burst(frames_held: int, watch: int) -> Dictionary:
	fired.clear()
	var cam_peak := 0.0
	var gun_peak := 0.0
	var samples: Array = []
	intent.set(&"fire", true)
	for n in frames_held + watch:
		if n == frames_held:
			intent.set(&"fire", false)
		await u.frames(1)
		var kick: Vector2 = camera.get("kick_offset")
		var gun: Vector3 = view_model.get("_kick_pos")
		cam_peak = maxf(cam_peak, rad_to_deg(kick.length()))
		gun_peak = maxf(gun_peak, gun.z)
		samples.append([Engine.get_physics_frames(), rad_to_deg(kick.length()), gun.z])
	var last_shot: int = int(fired[-1][0]) if not fired.is_empty() else -1
	var cam_zero := -1
	var gun_settle := -1
	for s: Array in samples:
		if int(s[0]) <= last_shot:
			continue
		if cam_zero < 0 and float(s[1]) < 0.05:
			cam_zero = int(s[0]) - last_shot
		if gun_settle < 0 and absf(float(s[2])) < gun_peak * 0.1:
			gun_settle = int(s[0]) - last_shot
	return {"shots": fired.size(), "cam_peak_deg": snappedf(cam_peak, 0.001), "gun_peak_m": snappedf(gun_peak, 0.0001),
		"cam_zero_s": snappedf(float(cam_zero) / 60.0, 0.001), "gun_settle_s": snappedf(float(gun_settle) / 60.0, 0.001)}


func _recoil_check() -> void:
	_place(OPEN)
	weapons.call(&"select_weapon_id", &"bolter")
	await u.frames(30)
	var auto := await _burst(40, 40)
	u.data["recoil_bolter"] = auto
	u.check(int(auto.shots) >= 3, "bolter fired a burst (%d shots)" % int(auto.shots))
	u.check(float(auto.cam_zero_s) > 0.0 and float(auto.cam_zero_s) <= 0.15, "auto camera impulse back to zero within 0.15 s (%.3f)" % float(auto.cam_zero_s))
	u.check(float(auto.cam_peak_deg) <= 0.6, "auto camera impulse stays small (%.3f deg)" % float(auto.cam_peak_deg))
	u.check(float(auto.gun_peak_m) >= 0.01, "gun body kicks back on auto fire (%.4f m)" % float(auto.gun_peak_m))
	weapons.call(&"give_weapon", &"dbs", false)
	weapons.call(&"select_weapon_id", &"dbs")
	await u.frames(40)
	var heavy := await _burst(2, 70)
	u.data["recoil_dbs"] = heavy
	u.check(int(heavy.shots) == 1, "double barrel fires one heavy shot")
	u.check(float(heavy.gun_peak_m) >= float(auto.gun_peak_m) * 2.0, "heavy shot pushes the gun clearly further (%.4f vs %.4f)" % [float(heavy.gun_peak_m), float(auto.gun_peak_m)])
	u.check(float(heavy.gun_settle_s) > float(auto.gun_settle_s), "heavy shot returns slower (%.3f vs %.3f s)" % [float(heavy.gun_settle_s), float(auto.gun_settle_s)])
	weapons.call(&"select_weapon_id", &"bolter")
	await u.frames(40)


func _strength_zero_check() -> void:
	feedback.set(&"camera_strength", 0.0)
	_place(OPEN)
	await u.frames(10)
	var e: Node3D = (load(XENO) as PackedScene).instantiate()
	enemies.add_child(e)
	e.global_position = OPEN + Vector3(0.0, 0.0, -6.0)
	e.process_mode = Node.PROCESS_MODE_INHERIT
	await u.frames(4)
	var states: Array = []
	var bus: Node = root.get_node("/root/CombatEvents")
	var cb := func(enemy: Node3D, state: StringName) -> void:
		if enemy == e:
			states.append(String(state))
	bus.connect(&"enemy_state_changed", cb)
	(player.get("head") as Node3D).rotation.x = deg_to_rad(-4.0)
	player.set(&"pitch", deg_to_rad(-4.0))
	var r := await _burst(12, 20)
	bus.disconnect(&"enemy_state_changed", cb)
	u.data["strength0"] = {"burst": r, "enemy_states": states}
	u.check(float(r.cam_peak_deg) < 0.001, "camera strength 0: no camera recoil (%.4f deg)" % float(r.cam_peak_deg))
	u.check(float(r.gun_peak_m) >= 0.01, "camera strength 0: gun body still kicks (%.4f m)" % float(r.gun_peak_m))
	u.check(states.has("stagger") or not bool(e.call(&"is_alive")), "camera strength 0: the hit enemy still reacts (%s)" % str(states))
	feedback.set(&"camera_strength", 1.0)
	if is_instance_valid(e):
		e.queue_free()
	await u.frames(10)


# ---------- landing ----------

func _landing_check() -> void:
	_place(OPEN + Vector3(0.0, 2.5, 0.0))
	var peak := 0.0
	var after_peak_min := 0.0
	var landed := false
	for n in 90:
		await u.frames(1)
		var dip: float = float(camera.get("_land_dip"))
		if dip > peak:
			peak = dip
		elif peak > 0.0:
			after_peak_min = minf(after_peak_min, dip)
		landed = landed or player.is_on_floor()
	u.data["landing"] = {"peak_dip_m": snappedf(peak, 0.0001), "rebound_m": snappedf(after_peak_min, 0.0001)}
	u.check(landed and peak >= 0.02, "landing gives a short camera dip (%.4f m)" % peak)
	u.check(after_peak_min >= -0.002, "landing dip does not rebound upward (%.4f m)" % after_peak_min)


# ---------- wall retract ----------

func _wall_check() -> void:
	var space := player.get_world_3d().direct_space_state
	# The east nave pillar face (nothing stands at its foot), as in feel_3c_check's pillar slide.
	var z := 28.5
	var f := Vector3(30.0, 1.0, z)
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(f, f + Vector3(12, 0, 0), 1, [player.get_rid()]))
	if hit.is_empty():
		u.check(false, "pillar east of the nave found")
		return
	var wall_x: float = (hit.position as Vector3).x
	_place(Vector3(wall_x - 1.6, OPEN.y, z), -PI * 0.5)
	await u.frames(30)
	var open_retract: float = float(view_model.get("wall_retract"))
	await u.screenshot("wall_far")
	intent.set(&"move", Vector2(0.0, 1.0))
	await u.frames(40)
	intent.set(&"move", Vector2.ZERO)
	await u.frames(20)
	var near_retract: float = float(view_model.get("wall_retract"))
	var gap: float = wall_x - camera.global_position.x
	var probe := space.intersect_ray(PhysicsRayQueryParameters3D.create(camera.global_position,
		camera.global_position - camera.global_basis.z * 2.0, 1, [player.get_rid()]))
	u.data["wall_probe"] = [str(probe.get("collider")), snappedf(camera.global_position.distance_to(probe.position), 0.01) if not probe.is_empty() else -1.0]
	await u.screenshot("wall_retracted")
	traced.clear()
	intent.set(&"fire", true)
	await u.frames(3)
	intent.set(&"fire", false)
	await u.frames(10)
	var end_x: float = (traced[0] as Vector3).x if not traced.is_empty() else 999.0
	u.data["wall"] = {"wall_x": snappedf(wall_x, 0.01), "camera_gap_m": snappedf(gap, 0.01), "retract_far": snappedf(open_retract, 0.01),
		"retract_near": snappedf(near_retract, 0.01), "shot_end_x": snappedf(end_x, 0.01)}
	u.check(open_retract < 0.05, "no retract away from walls (%.2f)" % open_retract)
	u.check(near_retract >= 0.6, "weapon retracts at the wall (%.2f)" % near_retract)
	u.check(end_x <= wall_x + 0.05, "shot ray still stops at the wall (%.2f vs %.2f)" % [end_x, wall_x])
	_place(OPEN)
	await u.frames(40)
	u.check(float(view_model.get("wall_retract")) < 0.05, "retract releases after leaving the wall")
