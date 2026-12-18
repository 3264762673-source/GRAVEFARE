extends SceneTree
## FEEL-01: input buffering and anti-repeat, ADS/sprint FOV, recoil recovery, quick-melee return,
## kick buffering, execution lock hand-back, jump buffer/coyote/air momentum, landing dip, and
## death/restart camera + time-scale recovery.
##   engine-cli check run --project <game> --script <game>/tests/doom/m1_feel.gd --label FEEL-01 --headless
## Fixtures: probe bodies are teleported in front of the player; damage and shots use the real
## weapon/CombatRules paths. The map enemies are parked far away.

const Util = preload("res://tests/doom/check_util.gd")

var u: Object
var game: Node
var level: Node3D
var player: CharacterBody3D
var weapons: Node
var camera: Camera3D
var view_model: Node
var feedback: Node
var intent: Object
var bus: Node
var spawn: Vector3

var fired: Array = []
var hits: Array = []
var melees: Array = []
var pumps: Array = []
var reloads: Array = []
var kicks: Array = []
var executions_started: Array = []
var executions_finished: Array = []
var landings: Array = []


class Probe extends StaticBody3D:
	var health: float = 60.0
	var hits: Array = []
	var kicks: Array = []

	func _ready() -> void:
		collision_layer = 8
		collision_mask = 0
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.7, 1.3, 0.5)
		shape.shape = box
		shape.position = Vector3(0, 1.0, 0)
		add_child(shape)
		add_to_group(&"enemy")

	func aim_point() -> Vector3:
		return global_position + Vector3.UP * 1.2

	func is_hittable() -> bool:
		return health > 0.0

	func is_alive() -> bool:
		return health > 0.0

	func is_executable() -> bool:
		return false

	func receive_hit(info: Object) -> void:
		hits.append(info)
		health -= float(info.get("damage"))
		if health <= 0.0:
			info.set("killed", true)

	func on_kicked(direction: Vector3, kicker: Node3D) -> void:
		kicks.append({"direction": direction, "kicker": kicker})

	func apply_knockback(_impulse: Vector3) -> void:
		pass


class ExecProbe extends StaticBody3D:
	var begun: bool = false
	var hit: bool = false

	func _ready() -> void:
		collision_layer = 8
		collision_mask = 0
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.7, 1.3, 0.5)
		shape.shape = box
		shape.position = Vector3(0, 1.0, 0)
		add_child(shape)
		add_to_group(&"enemy")

	func aim_point() -> Vector3:
		return global_position + Vector3.UP * 1.2

	func is_hittable() -> bool:
		return true

	func is_alive() -> bool:
		return not hit

	func is_executable() -> bool:
		return true

	func begin_execution(_player: Node3D) -> void:
		begun = true

	func receive_hit(_info: Object) -> void:
		hit = true

	func hit_freeze(_seconds: float) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	bus = root.get_node("CombatEvents")
	bus.weapon_fired.connect(func(id: StringName, _m: Transform3D) -> void: fired.append([String(id), Engine.get_physics_frames()]))
	bus.hit_landed.connect(func(info: Object) -> void: hits.append([String(info.get("weapon_id")), Engine.get_physics_frames()]))
	bus.melee_swung.connect(func(id: StringName) -> void: melees.append([String(id), Engine.get_physics_frames()]))
	bus.reload_step.connect(func(id: StringName, step: StringName) -> void:
		if step == &"pump":
			pumps.append([String(id), Engine.get_physics_frames()]))
	bus.reload_started.connect(func(id: StringName, _empty: bool) -> void: reloads.append([String(id), Engine.get_physics_frames()]))
	bus.kicked.connect(func(hit: bool) -> void: kicks.append([hit, Engine.get_physics_frames()]))
	bus.execution_started.connect(func(_e: Node3D) -> void: executions_started.append(Engine.get_physics_frames()))
	bus.execution_finished.connect(func(_e: Node3D) -> void: executions_finished.append(Engine.get_physics_frames()))
	bus.player_landed.connect(func(impact: float) -> void: landings.append(impact))
	await u.enter_main(true, &"root")
	game = u.game_root()
	player = game.get("player") as CharacterBody3D
	level = game.get("level") as Node3D
	weapons = player.get_node("Weapons")
	camera = player.get_node("Head/Camera") as Camera3D
	view_model = player.get_node("Head/Camera/ViewModel")
	feedback = game.get_node("FeedbackDirector")
	intent = player.get("intent")
	player.call(&"set_input_owner", &"script")
	spawn = player.global_position
	weapons.call(&"set_seed", 7)
	weapons.call(&"give_weapon", &"ak74n")
	weapons.call(&"give_weapon", &"mp133")
	for enemy in level.call(&"members", &"enemy"):
		var e := enemy as Node3D
		e.global_position = Vector3(90, 0, 90)
		e.set("target", null)
	await u.frames(4)

	await _test_semi_auto_and_buffers()
	await _test_ads_and_sprint()
	await _test_recoil_recovery()
	await _test_swing_timing_and_return()
	await _test_burst_and_pump_timing()
	await _test_laser_timing()
	await _test_kick_buffer()
	await _test_execution_lock()
	await _test_jump_and_landing()
	await _test_death_and_restart()
	u.data["fired_total"] = fired.size()
	u.data["hits_total"] = hits.size()
	u.finish("M1_FEEL_RESULT")


func _reset_pose() -> void:
	intent.call(&"clear")
	var guard := 0
	while bool(weapons.get("swinging")) and guard < 60:
		await u.frames(1)
		guard += 1
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.rotation.y = PI
	player.set("pitch", 0.0)
	(player.get_node("Head") as Node3D).rotation.x = 0.0
	player.set("velocity", Vector3.ZERO)
	camera.call(&"reset_view")
	await u.frames(6)


func _select(id: StringName) -> void:
	for slot in 4:
		var data: Object = weapons.call(&"weapon_in_slot", slot + 1)
		if data != null and String(data.get("id")) == String(id):
			weapons.call(&"select_slot", slot + 1)
			break
	await u.frames(20)


func _test_semi_auto_and_buffers() -> void:
	await _reset_pose()
	await _select(&"glock17")
	# Held trigger: exactly one shot, never full auto.
	fired.clear()
	intent.set(&"fire", true)
	await u.frames(45)
	intent.set(&"fire", false)
	await u.frames(3)
	u.check(fired.size() == 1, "holding the Glock trigger fires exactly once")
	# Two deliberate taps.
	fired.clear()
	for i in 2:
		intent.set(&"fire_pressed", true)
		await u.frames(1)
		intent.set(&"fire_pressed", false)
		await u.frames(14)
	u.check(fired.size() == 2, "two Glock taps fire two shots")
	# A stale click must not carry into the gun drawn on the same frame.
	await _select(&"glock17")
	fired.clear()
	intent.set(&"fire_pressed", true)
	intent.set(&"weapon_slot", 4)
	await u.frames(4)
	u.check(String(weapons.get("current").get("id")) == "ak74n" and fired.is_empty(),
		"a click on the switch frame does not fire the newly drawn gun")
	# A press just before the Glock is ready is buffered, then fires once.
	await _select(&"glock17")
	fired.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(1)
	intent.set(&"fire_pressed", false)
	intent.set(&"fire_pressed", true)
	await u.frames(1)
	intent.set(&"fire_pressed", false)
	await u.frames(14)
	u.check(fired.size() == 2, "a fire press during the cooldown is buffered into one shot")
	await u.frames(20)
	u.check(fired.size() == 2, "the buffered shot does not repeat")
	# Reload requested inside a swing starts after the gun is back.
	await _select(&"glock17")
	intent.set(&"melee", true)
	await u.frames(2)
	u.check(bool(weapons.get("swinging")), "melee starts a swing")
	await u.frames(22)
	intent.set(&"reload", true)
	await u.frames(1)
	reloads.clear()
	var waited := 0
	while bool(weapons.get("swinging")) and waited < 40:
		await u.frames(1)
		waited += 1
	await u.frames(3)
	u.check(reloads.size() == 1, "a reload pressed late in a swing starts right after the return")
	await u.frames(110)
	u.check(not bool(weapons.get("reloading")), "the swing-buffered reload completes")
	# Weapon switch requested inside a swing selects after the gun is back.
	await _select(&"glock17")
	intent.set(&"melee", true)
	await u.frames(2)
	await u.frames(24)
	intent.set(&"weapon_slot", 4)
	await u.frames(1)
	u.check(bool(weapons.get("swinging")), "control: the switch request lands mid-swing")
	u.data["switch_debug"] = {
		"current": String(weapons.get("current").get("id")),
		"buffer": int(weapons.get("_slot_buffer")),
		"left": float(weapons.get("_slot_buffer_left")),
		"swing_left": float(weapons.get("swing_left")),
	}
	waited = 0
	while bool(weapons.get("swinging")) and waited < 40:
		await u.frames(1)
		waited += 1
	await u.frames(3)
	u.data["switch_after"] = {
		"current": String(weapons.get("current").get("id")),
		"buffer": int(weapons.get("_slot_buffer")),
		"left": float(weapons.get("_slot_buffer_left")),
		"swinging": bool(weapons.get("swinging")),
	}
	u.check(String(weapons.get("current").get("id")) == "ak74n", "a switch pressed mid-swing lands after the return")


func _test_ads_and_sprint() -> void:
	await _reset_pose()
	await _select(&"glock17")
	var base := camera.fov
	u.check(absf(base - 70.0) < 0.6, "hip-fire FOV is the 70-degree base")
	intent.set(&"aim", true)
	await u.frames(1)
	var early := camera.fov
	await u.frames(2)
	var mid := camera.fov
	u.check(early <= base + 0.01 and mid < base - 0.3 and mid > 58.0, "ADS FOV eases in over several frames")
	await u.frames(20)
	u.data["ads_hold"] = {
		"fov": camera.fov,
		"blend": float(camera.get("aim_blend")),
		"amount": float(camera.call(&"aim_amount")),
		"target": float(camera.get("_aim_fov")),
		"time": float(camera.get("_aim_time")),
	}
	u.check(absf(camera.fov - 58.0) < 0.45 and float(camera.call(&"aim_amount")) > 0.98,
		"the Glock reaches its 58-degree ADS FOV")
	# Hip vs ADS spread and kick.
	intent.set(&"aim", false)
	await u.frames(20)
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	var hip_spread: float = float(weapons.get("last_spread_degrees"))
	var hip_kick: float = float((weapons.get("last_kick") as Vector2).y)
	await u.frames(12)
	intent.set(&"fire_pressed", false)
	await u.frames(12)
	intent.set(&"aim", true)
	await u.frames(20)
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	var ads_spread: float = float(weapons.get("last_spread_degrees"))
	var ads_kick: float = float((weapons.get("last_kick") as Vector2).y)
	u.data["ads"] = {"hip_spread": hip_spread, "ads_spread": ads_spread, "hip_kick": hip_kick, "ads_kick": ads_kick}
	u.check(ads_spread < hip_spread * 0.45, "ADS uses the Glock's 0.35 spread multiplier")
	u.check(ads_kick < hip_kick * 0.7, "ADS lowers the Glock recoil kick")
	intent.set(&"fire_pressed", false)
	intent.set(&"aim", false)
	await u.frames(20)
	u.check(absf(camera.fov - base) < 0.45, "releasing ADS returns to the hip FOV")
	# Sprint FOV.
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.rotation.y = PI
	player.set("velocity", Vector3.ZERO)
	intent.set(&"move", Vector2(0, 1))
	intent.set(&"sprint", true)
	await u.frames(28)
	var sprint_fov := camera.fov
	u.data["sprint_fov"] = sprint_fov
	u.check(sprint_fov > base + 1.8 and float(camera.get("_sprint_mix")) > 0.85,
		"sprinting forward widens the FOV without touching gameplay speed")
	u.check(float(camera.get("_bob_amount")) > 0.005, "ground movement adds a subtle head bob")
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"sprint", false)
	await u.frames(25)
	u.check(absf(camera.fov - base) < 0.45, "the sprint FOV settles back to hip FOV")
	u.check(float(camera.get("_bob_amount")) < 0.001, "standing still settles the head bob")
	intent.set(&"aim", true)
	await u.frames(20)
	u.check(camera.fov < base - 8.0, "aiming while sprinting settles on the ADS FOV")
	intent.set(&"aim", false)
	await u.frames(20)


func _test_recoil_recovery() -> void:
	await _reset_pose()
	await _select(&"ak74n")
	intent.set(&"fire_pressed", true)
	await u.frames(1)
	intent.set(&"fire_pressed", false)
	await u.frames(1)
	u.check((camera.get("kick_offset") as Vector2).length() > 0.001, "a shot leaves a camera kick offset")
	u.check((view_model.get("_kick_pos") as Vector3).length() > 0.0001, "a shot kicks the gun model")
	await u.frames(80)
	u.check((camera.get("kick_offset") as Vector2).length() < 0.0006, "the recoil spring returns fully to rest")
	u.check((view_model.get("_kick_pos") as Vector3).length() < 0.0002, "the gun-model spring returns fully to rest")
	# Distinct weight: the shotgun kicks hardest, Glock is crisp, AK's first shot is controllable.
	var ak_kick := await _one_shot_kick(&"ak74n")
	var glock_kick := await _one_shot_kick(&"glock17")
	var mp_kick := await _one_shot_kick(&"mp133")
	var mp_stiffness := float(camera.get("_kick_stiffness"))
	u.data["kicks"] = {"ak": ak_kick, "glock": glock_kick, "mp": mp_kick, "mp_stiffness": mp_stiffness}
	u.check(mp_kick > glock_kick * 2.0 and glock_kick > ak_kick * 1.2,
		"MP-133 has the big single kick, Glock is crisper than the AK")
	u.check(mp_stiffness < 150.0, "the shotgun camera spring is deliberately heavier")
	await u.frames(40)
	camera.call(&"add_roll_kick", 3.0)
	await u.frames(60)
	u.check(absf(float(camera.call(&"roll_degrees"))) < 0.06, "the damage roll returns to level")
	# Tier-4 hit: slow motion and FOV punch end together.
	var info: Object = load("res://game/core/hit_info.gd").new()
	info.set("tier", 4)
	info.set("position", player.global_position + player.call(&"forward_dir") * 4.0)
	bus.hit_landed.emit(info)
	await u.frames(3)
	var slowed := Engine.time_scale < 0.9
	var punched: bool = float(camera.fov) < float(camera.base_fov) - 1.0
	await u.frames(100)
	u.data["tier4"] = {"slowed": slowed, "punched": punched, "scale": Engine.time_scale}
	u.check(slowed and punched, "a tier-4 hit slows time and punches the FOV")
	u.check(is_equal_approx(Engine.time_scale, 1.0) and absf(camera.fov - camera.base_fov) < 0.5,
		"time scale and FOV recover after the tier-4 hit")
	feedback.call(&"reset")
	await u.frames(2)


func _one_shot_kick(id: StringName) -> float:
	await _select(id)
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	intent.set(&"fire_pressed", false)
	var kick := float((weapons.get("last_kick") as Vector2).y)
	await u.frames(20)
	return kick


func _test_swing_timing_and_return() -> void:
	await _reset_pose()
	await _select(&"ak74n")
	var target := Probe.new() as Probe
	root.add_child(target)
	target.global_position = Vector3.ZERO
	var behind := Probe.new() as Probe
	root.add_child(behind)
	behind.global_position = Vector3.ZERO
	_place(player, target, 1.5)
	var back_dir := player.global_basis.z
	behind.global_position = player.global_position + back_dir * 1.5
	await u.frames(3)
	_aim_at(player, target.call(&"aim_point"))
	melees.clear()
	hits.clear()
	intent.set(&"melee", true)
	await u.frames(2)
	u.check(String(weapons.get("current").get("id")) == "axe", "quick melee draws the axe")
	u.check(String(view_model.get("anim").get("current_animation")) == "swing_axe", "the axe swing clip starts with the swing")
	var swing_frame := int(melees[0][1]) if not melees.is_empty() else -1
	var waited := 0
	while not _has_weapon_hit(&"axe") and waited < 25:
		await u.frames(1)
		waited += 1
	var hit_frame := _weapon_hit_frame(&"axe")
	u.data["swing"] = {"swing_frame": swing_frame, "hit_frame": hit_frame}
	u.check(not melees.is_empty() and melees.size() == 1, "one melee press starts one swing")
	u.check(hit_frame - swing_frame >= 11 and hit_frame - swing_frame <= 16,
		"the axe hit resolves at its 0.22 s hit frame, after the swing starts")
	waited = 0
	while bool(weapons.get("swinging")) and waited < 40:
		await u.frames(1)
		waited += 1
	await u.frames(3)
	u.check(String(weapons.get("current").get("id")) == "ak74n", "quick melee returns to the AK")
	u.check(String(view_model.get("anim").get("current_animation")) == "idle_rifle", "the hand animation returns to the gun idle")
	u.check(target.hits.size() == 1, "the swing resolves exactly one hit on the probe")
	u.check(behind.hits.is_empty(), "the melee fan does not hit a target behind the player")
	target.queue_free()
	behind.queue_free()
	await u.frames(2)


func _test_kick_buffer() -> void:
	await _reset_pose()
	await _select(&"glock17")
	var target := Probe.new() as Probe
	root.add_child(target)
	target.global_position = Vector3.ZERO
	_place(player, target, 1.4)
	await u.frames(3)
	_aim_at(player, target.call(&"aim_point"))
	kicks.clear()
	intent.set(&"kick", true)
	await u.frames(12)
	u.check(kicks.size() == 1 and bool(kicks[0][0]) and target.kicks.size() == 1, "kick lands on the probe")
	u.check(String(weapons.get("current").get("id")) == "glock17", "a kick keeps the held gun")
	var waited := 0
	while float(weapons.get("kick_cooldown_left")) > 0.18 and waited < 60:
		await u.frames(1)
		waited += 1
	var cooldown_before := float(weapons.get("kick_cooldown_left"))
	intent.set(&"kick", true)
	await u.frames(1)
	u.check(kicks.size() == 1 and float(weapons.get("kick_cooldown_left")) < cooldown_before + 0.001
		and float(weapons.get("kick_cooldown_left")) > 0.0,
		"the buffered kick waits for the cooldown")
	waited = 0
	while kicks.size() < 2 and waited < 30:
		await u.frames(1)
		waited += 1
	u.check(kicks.size() == 2 and float(weapons.get("kick_cooldown_left")) > 0.6,
		"a kick press near the end of the cooldown fires once and restarts it")
	target.queue_free()
	await u.frames(2)


func _test_burst_and_pump_timing() -> void:
	await _reset_pose()
	await _select(&"ak74n")
	var target := Probe.new() as Probe
	root.add_child(target)
	target.global_position = Vector3.ZERO
	_place(player, target, 6.0)
	await u.frames(3)
	_aim_at(player, target.call(&"aim_point"))
	# One AK shot: the hit resolves on the same tick as its muzzle event.
	fired.clear()
	hits.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(4)
	var shot_frame := -1
	var hit_frame := -1
	for entry in fired:
		if String(entry[0]) == "ak74n":
			shot_frame = int(entry[1])
	for entry in hits:
		if String(entry[0]) == "ak74n":
			hit_frame = int(entry[1])
	u.data["ak_sync"] = [shot_frame, hit_frame]
	u.check(shot_frame >= 0 and hit_frame >= 0 and hit_frame - shot_frame >= 0 and hit_frame - shot_frame <= 1,
		"AK hits resolve on the shot frame, never before the gun fires")
	await u.frames(20)
	# Burst cadence: 650 RPM is 5-6 physics frames between shots at 60 Hz.
	fired.clear()
	intent.set(&"fire", true)
	await u.frames(30)
	intent.set(&"fire", false)
	var gaps: Array[int] = []
	for i in range(1, fired.size()):
		gaps.append(int(fired[i][1]) - int(fired[i - 1][1]))
	u.data["ak_gaps"] = gaps
	u.check(fired.size() >= 4 and fired.size() <= 9, "AK still fires full auto (~650 RPM)")
	u.check(not gaps.is_empty() and gaps.all(func(g: int) -> bool: return g >= 4 and g <= 7),
		"AK shots stay 5-6 frames apart during the burst")
	target.queue_free()
	await u.frames(30)
	# MP-133: one shot, then the pump step at the pump time, then a settled model.
	await _select(&"mp133")
	fired.clear()
	pumps.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(1)
	var mp_shot := int(fired[-1][1]) if not fired.is_empty() else -1
	u.check(float(weapons.get("_pump_left")) > 0.0 and float(view_model.get("_pump_t")) >= 0.0,
		"the MP shot starts the pump on the gun model")
	var waited := 0
	while pumps.is_empty() and waited < 30:
		await u.frames(1)
		waited += 1
	var pump_frame := int(pumps[0][1]) if not pumps.is_empty() else -1
	u.data["mp_pump_frames"] = [mp_shot, pump_frame]
	u.check(pump_frame - mp_shot >= 17 and pump_frame - mp_shot <= 22,
		"the MP pump step lands about 0.32 s after the shot")
	await u.frames(6)
	u.check(float(view_model.get("_pump_t")) < 0.0 and float(weapons.get("_pump_left")) < 0.0,
		"the MP pump finishes without restarting")
	await u.frames(40)


func _test_laser_timing() -> void:
	await _reset_pose()
	await _select(&"ak74n")
	if DisplayServer.get_name() == "headless":
		var fx := root.find_child("LaserAxeFX", true, false) as Node
		if fx != null:
			fx.queue_free()
			await u.frames(2)
	var target := Probe.new() as Probe
	root.add_child(target)
	target.global_position = Vector3.ZERO
	_place(player, target, 2.4)
	await u.frames(3)
	_aim_at(player, target.call(&"aim_point"))
	weapons.call(&"on_overclock_started")
	await u.frames(2)
	u.check(String(weapons.get("current").get("id")) == "laser_axe", "overclock draws the laser axe")
	melees.clear()
	hits.clear()
	intent.set(&"fire_pressed", true)
	await u.frames(2)
	var swing_frame := int(melees[-1][1]) if not melees.is_empty() else -1
	var waited := 0
	while not _has_weapon_hit(&"laser_axe") and waited < 30:
		await u.frames(1)
		waited += 1
	var hit_frame := _weapon_hit_frame(&"laser_axe")
	u.data["laser_swing"] = [swing_frame, hit_frame]
	u.check(swing_frame >= 0 and hit_frame - swing_frame >= 15 and hit_frame - swing_frame <= 20,
		"the laser axe hit lands on its 0.28 s frame, after the swing starts")
	u.check(String(view_model.get("anim").get("current_animation")) == "swing_laseraxe",
		"the laser axe uses its swing clip")
	weapons.call(&"on_overclock_ended")
	feedback.call(&"reset")
	await u.frames(4)
	u.check(String(weapons.get("current").get("id")) == "ak74n", "overclock end restores the previous gun")
	target.queue_free()
	await u.frames(2)


func _test_execution_lock() -> void:
	await _reset_pose()
	await _select(&"ak74n")
	var target := ExecProbe.new() as ExecProbe
	root.add_child(target)
	target.global_position = Vector3.ZERO
	_place(player, target, 1.5)
	await u.frames(3)
	_aim_at(player, target.call(&"aim_point"))
	executions_started.clear()
	executions_finished.clear()
	var yaw_before := player.rotation.y
	intent.set(&"melee", true)
	await u.frames(2)
	u.check(bool(player.get("locked")) and bool(player.get("invulnerable")) and target.begun,
		"execution locks movement and tells the victim")
	u.check(String(weapons.get("current").get("id")) == "ak74n", "execution keeps the held gun")
	intent.set(&"look", Vector2(1.2, 0.4))
	var waited := 0
	while bool(player.get("locked")) and waited < 60:
		await u.frames(1)
		waited += 1
	u.check(not bool(player.get("locked")) and not bool(player.get("invulnerable")), "execution returns control")
	u.check(executions_started.size() == 1 and executions_finished.size() == 1, "execution announces start and finish once")
	u.check(absf(wrapf(player.rotation.y - yaw_before, -PI, PI)) < 0.05,
		"look input during execution is discarded")
	feedback.call(&"reset")
	await u.frames(2)
	var before := player.global_position
	intent.set(&"move", Vector2(0, 1))
	await u.frames(15)
	intent.set(&"move", Vector2.ZERO)
	var moved := player.global_position.distance_to(before)
	u.check(moved > 0.8, "the player can move again after the execution")
	target.queue_free()
	feedback.call(&"reset")
	await u.frames(3)


func _test_jump_and_landing() -> void:
	await _reset_pose()
	# Ground jump still uses the design jump height.
	intent.set(&"jump", true)
	await u.frames(1)
	var ground_jump := float(player.velocity.y)
	await u.frames(50)
	# Jump buffer: press just before touching down.
	player.global_position = spawn + Vector3(0, 2.0, 0)
	player.set("velocity", Vector3.ZERO)
	var guard := 0
	while player.global_position.y > spawn.y + 0.32 and guard < 60:
		await u.frames(1)
		guard += 1
	intent.set(&"jump", true)
	await u.frames(1)
	var buffered_vel := 0.0
	var peak := player.global_position.y
	for i in 12:
		await u.frames(1)
		buffered_vel = maxf(buffered_vel, float(player.velocity.y))
		peak = maxf(peak, player.global_position.y)
	u.data["jump"] = {"ground": ground_jump, "buffered": buffered_vel, "peak": peak}
	u.check(ground_jump > 6.0, "jumping from the floor uses the design jump impulse")
	u.check(buffered_vel > 5.0 and peak > spawn.y + 0.4, "a jump pressed just before landing still jumps")
	await u.frames(50)
	# A press far before landing expires instead of auto-jumping later.
	player.global_position = spawn + Vector3(0, 2.0, 0)
	player.set("velocity", Vector3.ZERO)
	intent.set(&"jump", true)
	await u.frames(1)
	await u.frames(60)
	u.check(player.is_on_floor() and float(player.velocity.y) <= 0.1 and float(player.get("jump_buffer_left")) == 0.0,
		"a jump pressed too early expires and does not auto-jump on landing")
	# Coyote grace after leaving a ledge.
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.set("velocity", Vector3.ZERO)
	await u.frames(5)
	player.global_position += Vector3(0, 0.6, 0)
	await u.frames(2)
	intent.set(&"jump", true)
	await u.frames(1)
	u.check(float(player.velocity.y) > 5.0, "a jump within the coyote window still leaves the ledge")
	await u.frames(50)
	# Air momentum: releasing input must not brake a sprint jump to a stop.
	player.global_position = spawn + Vector3(0, 0.05, 0)
	player.rotation.y = PI
	player.set("velocity", Vector3.ZERO)
	intent.set(&"move", Vector2(0, 1))
	intent.set(&"sprint", true)
	await u.frames(15)
	var takeoff := Vector2(player.velocity.x, player.velocity.z).length()
	intent.set(&"jump", true)
	await u.frames(1)
	intent.set(&"move", Vector2.ZERO)
	intent.set(&"sprint", false)
	await u.frames(10)
	var airborne := Vector2(player.velocity.x, player.velocity.z).length()
	u.data["air"] = {"takeoff": takeoff, "after": airborne}
	u.check(takeoff > 9.0 and airborne > 8.0, "releasing move in the air keeps most jump momentum")
	await u.frames(50)
	# Landing dip fires and pushes the camera down briefly.
	landings.clear()
	player.global_position = spawn + Vector3(0, 2.0, 0)
	player.set("velocity", Vector3.ZERO)
	var waited := 0
	while landings.is_empty() and waited < 60:
		await u.frames(1)
		waited += 1
	await u.frames(1)
	u.check(landings.size() == 1 and float(camera.get("_land_dip")) > 0.0005,
		"a hard landing adds a short camera dip")
	await u.frames(30)


func _test_death_and_restart() -> void:
	await _reset_pose()
	camera.call(&"add_spring_kick", Vector2(2.5, 2.5), 120.0, 12.0)
	camera.call(&"add_roll_kick", 4.0)
	camera.set(&"punch_fov", 5.0)
	Engine.time_scale = 0.3
	player.call(&"take_damage", 999.0, player.global_position + Vector3(0, 0, 3), &"probe")
	await u.frames(1)
	u.data["death"] = {
		"scale": Engine.time_scale,
		"kick": str(camera.get("kick_offset")),
		"roll": float(camera.call(&"roll_degrees")),
		"fov": camera.fov,
	}
	u.check(is_equal_approx(Engine.time_scale, 1.0), "death restores Engine.time_scale immediately")
	u.check((camera.get("kick_offset") as Vector2).length() < 0.001
		and absf(float(camera.call(&"roll_degrees"))) < 0.01
		and absf(camera.fov - camera.base_fov) < 0.5,
		"death clears the camera kick, roll and FOV punch")
	var menus: Node = game.get_node("MenuLayer/Menus")
	var waited := 0
	while not bool(menus.call(&"death_visible")) and waited < 140:
		await u.frames(1)
		waited += 1
	u.check(bool(menus.call(&"death_visible")), "the death screen appears")
	game.call(&"restart_level")
	await u.frames(6)
	player = game.get("player") as CharacterBody3D
	weapons = player.get_node("Weapons")
	camera = player.get_node("Head/Camera") as Camera3D
	view_model = player.get_node("Head/Camera/ViewModel")
	u.check(bool(player.get("alive")) and is_equal_approx(Engine.time_scale, 1.0), "restart revives with normal time")
	u.check((camera.get("kick_offset") as Vector2).length() < 0.001
		and absf(float(camera.call(&"roll_degrees"))) < 0.01
		and absf(camera.fov - camera.base_fov) < 0.5
		and camera.rotation.length() < 0.01,
		"restart clears every camera offset and restores the hip FOV")
	var shown: Dictionary = weapons.call(&"display_rounds")
	u.check(String(weapons.get("current").get("id")) == "glock17"
		and int(shown.get("magazine", 0)) == 17 and bool(shown.get("chambered", false)),
		"restart returns the Glock with a full 17+1")
	u.check(float(view_model.get("_pump_t")) < 0.0 and float(view_model.get("_reload_t")) < 0.0,
		"restart clears the view-model pump and reload offsets")


func _has_weapon_hit(id: StringName) -> bool:
	for entry in hits:
		if String(entry[0]) == String(id):
			return true
	return false


func _weapon_hit_frame(id: StringName) -> int:
	for entry in hits:
		if String(entry[0]) == String(id):
			return int(entry[1])
	return -1


func _place(p: Node3D, target: Node3D, dist: float) -> void:
	var forward := -p.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	target.global_position = p.global_position + forward * dist


func _aim_at(p: Node3D, point: Vector3) -> void:
	var eye: Vector3 = p.call(&"eye_position")
	var to := point - eye
	p.rotation.y = atan2(-to.x, -to.z)
	var pitch := atan2(to.y, Vector2(to.x, to.z).length())
	p.set("pitch", pitch)
	(p.get_node("Head") as Node3D).rotation.x = pitch
