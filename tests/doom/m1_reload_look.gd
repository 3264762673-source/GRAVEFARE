extends SceneTree
## RELOAD-01 rendered check: first-person tactical-axe calibration and the overclock laser-axe
## calibration, with the reload ring and the real view-model pose. Capture immediately after the
## step, not after waiting through the whole calibration.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_reload_look.gd --label RELOAD-01 --resolution 1280x720 --timeout 240

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var player: Node3D
var level: Node3D
var weapons: Node
var intent: Object
var view_model: Node3D
var ring: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player") as Node3D
	level = game.get("level") as Node3D
	weapons = player.get_node("Weapons")
	view_model = player.get_node("Head/Camera/ViewModel") as Node3D
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	var hud: Node = game.get("hud") as Node
	ring = hud.get("reload_ring") as Control
	var tutorial: Node = game.get("tutorial") as Node
	if tutorial != null and bool(tutorial.get("active")):
		tutorial.call(&"stop")
	var spawn: Transform3D = level.call(&"spawn_transform")
	player.global_position = spawn.origin
	player.rotation.y = PI
	player.set(&"pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	for enemy in level.call(&"members", &"enemy"):
		(enemy as Node3D).global_position = Vector3(80, 0, 80)
		(enemy as Node).set("target", null)
	await u.frames(6)

	# --- Tactical axe hold and calibration.
	weapons.call(&"select_slot", 1)
	await u.frames(30)
	var idle_pos: Vector3 = view_model.position
	var idle_rot: Vector3 = view_model.rotation
	await u.screenshot("reload_axe_hold")
	intent.set(&"reload", true)
	await u.frames(8)
	var axe_early := _pose_data("axe_early", idle_pos, idle_rot)
	await u.screenshot("reload_axe_early")
	await u.frames(10)
	var axe_step := _pose_data("axe_step", idle_pos, idle_rot)
	await u.screenshot("reload_axe_step")
	u.check(bool(ring.call(&"is_active")) and float(ring.call(&"progress")) > 0.1, "the reload ring shows axe calibration progress")
	u.check((axe_step["rot"] as Vector3).length() > (idle_rot as Vector3).length() or absf(float(axe_step["y"]) - idle_pos.y) > 0.004, "the axe visibly lifts and rolls during calibration")
	var axe_frames := await _wait_calibration(150)
	await u.frames(2)
	await u.screenshot("reload_axe_done")
	u.data["axe"] = {"early": axe_early, "step": axe_step, "frames": axe_frames, "finished": not bool(weapons.get("reloading"))}
	u.check(not bool(weapons.get("reloading")) and not bool(ring.call(&"is_active")), "the axe calibration ends and the ring clears")

	# --- Laser axe during overclock.
	player.set(&"overclock", float((player.get("balance") as Object).get("overclock_max")))
	player.call(&"start_overclock")
	await u.frames(24)
	await u.screenshot("reload_laser_hold")
	var laser_idle_pos: Vector3 = view_model.position
	var laser_idle_rot: Vector3 = view_model.rotation
	intent.set(&"reload", true)
	await u.frames(11)
	var laser_mid := _pose_data("laser_mid", laser_idle_pos, laser_idle_rot)
	await u.screenshot("reload_laser_mid")
	u.check(bool(weapons.get("calibrating")) and bool(view_model.get("_calibrate_laser")), "the laser calibration pose plays during overclock")
	u.check(bool(ring.call(&"is_active")) and float(ring.call(&"progress")) > 0.1, "the reload ring shows laser calibration progress")
	u.check((laser_mid["rot"] as Vector3).length() > (laser_idle_rot as Vector3).length() or absf(float(laser_mid["y"]) - laser_idle_pos.y) > 0.004, "the laser axe visibly lifts and rolls during calibration")
	var laser_frames := await _wait_calibration(180)
	await u.frames(2)
	await u.screenshot("reload_laser_done")
	u.data["laser"] = {"mid": laser_mid, "frames": laser_frames, "overclock": bool(player.call(&"overclock_active"))}
	u.check(not bool(weapons.get("calibrating")) and bool(player.call(&"overclock_active")), "the laser calibration ends while overclock continues")
	player.set(&"overclock_remaining", 0.02)
	await u.frames(5)
	u.finish("M1_RELOAD_LOOK_RESULT")


func _pose_data(name: String, idle_pos: Vector3, idle_rot: Vector3) -> Dictionary:
	return {
		"name": name,
		"pos": view_model.position,
		"rot": view_model.rotation,
		"y": view_model.position.y,
		"lift": view_model.position.y - idle_pos.y,
		"progress": float(ring.call(&"progress")),
		"idle_rot": idle_rot,
	}


func _wait_calibration(max_frames: int) -> int:
	var frames := 0
	while bool(weapons.get("reloading")) and frames < max_frames:
		await u.frames(1)
		frames += 1
	return frames
