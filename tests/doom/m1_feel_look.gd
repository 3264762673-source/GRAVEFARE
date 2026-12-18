extends SceneTree
## Rendered FEEL-01 evidence: AK burst and recovery, MP-133 fire + pump, axe hit frame, a hard
## landing, and the hip -> mid -> ADS FOV transition. Each set is a short run of adjacent drawn
## frames under the real weapon/camera paths.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_feel_look.gd --label FEEL-01 --resolution 1280x720 --timeout 240

const Util = preload("res://tests/doom/check_util.gd")

var axe_hit: bool = false
var axe_hit_frame: int = -1
var landings: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u := Util.new(self)
	var bus: Node = root.get_node("CombatEvents")
	bus.hit_landed.connect(func(info: Object) -> void:
		if String(info.get("weapon_id")) == "axe":
			axe_hit = true
			axe_hit_frame = Engine.get_frames_drawn())
	bus.player_landed.connect(func(impact: float) -> void: landings.append(impact))
	await u.enter_main(true, &"root")
	var game: Node = u.game_root()
	var player: Node3D = game.get("player")
	var level: Node3D = game.get("level")
	var weapons: Node = player.get_node("Weapons")
	var camera: Camera3D = player.get_node("Head/Camera")
	var view_model: Node = player.get_node("Head/Camera/ViewModel")
	var intent: Object = player.get("intent")
	player.call(&"set_input_owner", &"script")
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"give_weapon", &"mp133")
	var spawn: Transform3D = level.call(&"spawn_transform")
	var enemies: Array = level.call(&"members", &"enemy")
	for e in enemies:
		(e as Node3D).global_position = Vector3(80, 0, 80)
		(e as Node).set("target", null)
	await u.frames(5)

	# --- AK burst and recovery.
	weapons.call(&"select_slot", 4)
	await u.frames(25)
	intent.set(&"fire", true)
	await u.frames(20)
	var ak_shots: Array = []
	for i in 3:
		ak_shots.append(await u.screenshot("ak_burst_f%02d" % i))
		await u.frames(2)
	intent.set(&"fire", false)
	await u.frames(80)
	var ak_recover := await u.screenshot("ak_recover")
	u.data["ak"] = {
		"shots": ak_shots,
		"recover": ak_recover,
		"kick": str(camera.get("kick_offset")),
	}
	u.check(not ak_shots.has("") and not ak_recover.is_empty(), "AK burst and recovery screenshots exist")
	u.check((camera.get("kick_offset") as Vector2).length() < 0.001, "the AK camera is settled after the burst")

	# --- MP-133 shot and pump stroke.
	weapons.call(&"select_slot", 3)
	await u.frames(30)
	intent.set(&"fire_pressed", true)
	await u.frames(1)
	var mp_frames: Array = []
	for i in 3:
		mp_frames.append(await u.screenshot("mp_pump_f%02d" % i))
		await u.frames(6)
	u.data["mp"] = {"shots": mp_frames, "pump": float(view_model.get("_pump_t"))}
	u.check(not mp_frames.has(""), "MP fire and pump screenshots exist")
	await u.frames(30)

	# --- Axe hit frame on a real Scroller.
	weapons.call(&"select_slot", 4)
	await u.frames(25)
	var victim: Node3D = enemies[0]
	victim.global_position = player.global_position + player.global_basis.z * -1.7
	victim.set("target", null)
	_aim_at(player, victim.global_position + Vector3(0, 1.2, 0))
	await u.frames(4)
	var windup := await u.screenshot("melee_windup")
	axe_hit = false
	axe_hit_frame = -1
	intent.set(&"melee", true)
	var waited := 0
	while not axe_hit and waited < 40:
		await u.frames(1)
		waited += 1
	var hit_a := await u.screenshot("melee_hit_f00")
	var hit_b := await u.screenshot("melee_hit_f01")
	u.data["melee"] = {
		"windup": windup,
		"hit_frame": axe_hit_frame,
		"frames": [hit_a, hit_b],
		"drawn": Engine.get_frames_drawn(),
	}
	u.check(axe_hit and not hit_a.is_empty() and not hit_b.is_empty(), "axe hit screenshots exist")
	waited = 0
	while String(weapons.get("current").get("id")) != "ak74n" and waited < 60:
		await u.frames(1)
		waited += 1
	player.rotation.y += 0.9
	await u.frames(4)
	var returned := await u.screenshot("melee_return")
	u.check(not returned.is_empty(), "quick-melee return screenshot exists")

	# --- Hard landing: adjacent frames around the floor contact.
	player.rotation.y = PI
	player.set("pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	camera.call(&"reset_view")
	player.global_position = spawn.origin + Vector3(0, 2.0, 0)
	player.set("velocity", Vector3.ZERO)
	landings.clear()
	waited = 0
	while player.global_position.y > spawn.origin.y + 0.55 and waited < 70:
		await u.frames(1)
		waited += 1
	var land_before := await u.screenshot("land_before")
	waited = 0
	while landings.is_empty() and waited < 70:
		await u.frames(1)
		waited += 1
	var land_a := await u.screenshot("land_f00")
	var land_b := await u.screenshot("land_f01")
	u.data["landing"] = {"frames": [land_before, land_a, land_b], "impact": landings, "dip": float(camera.get("_land_dip"))}
	u.check(not land_before.is_empty() and not land_a.is_empty() and not land_b.is_empty() and not landings.is_empty(),
		"landing screenshots exist")

	# --- ADS transition: hip, mid, settled, back to hip.
	weapons.call(&"select_slot", 2)
	await u.frames(30)
	var hip := await u.screenshot("ads_hip")
	var hip_fov := camera.fov
	intent.set(&"aim", true)
	await u.frames(2)
	var mid := await u.screenshot("ads_mid")
	var mid_fov := camera.fov
	await u.frames(20)
	var settled := await u.screenshot("ads_settled")
	var ads_fov := camera.fov
	intent.set(&"aim", false)
	await u.frames(25)
	var back := await u.screenshot("ads_back")
	u.data["ads"] = {"fovs": [hip_fov, mid_fov, ads_fov, camera.fov], "shots": [hip, mid, settled, back]}
	u.check(hip_fov > mid_fov and mid_fov > ads_fov and absf(ads_fov - 58.0) < 0.5,
		"the rendered ADS sequence shows a smooth FOV transition")
	u.check(not hip.is_empty() and not mid.is_empty() and not settled.is_empty() and not back.is_empty(),
		"ADS screenshots exist")
	u.finish("M1_FEEL_LOOK_RESULT")


func _aim_at(p: Node3D, point: Vector3) -> void:
	var eye: Vector3 = p.call(&"eye_position")
	var to := point - eye
	p.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	p.set("pitch", pitch)
	(p.get_node("Head") as Node3D).rotation.x = pitch
