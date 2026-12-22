extends "res://tests/d54/m1_check.gd"
## Run the two independent viewmodel tracks through a sequence of real actions.
## The only injected enemy contacts exercise the player's normal damage resolver.

var motion: SkeletonModifier3D
var rig: Skeleton3D
var dash: CanvasLayer
var states: Dictionary = {}
var gait_states: Dictionary = {}
var _cuff_error: float = 0.0
var _bad_basis: int = 0
var _sampled_bones: int = 0
var _execution_rebound: bool


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/motion")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 800:
			if not game.boot_loading():
				break
			await process_frame
	game.touch.force_visible = true
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.get("intent")
	var orders: Node = level.get_node("Orders")
	await u.frames(22)
	orders.skip()
	player.call(&"set_input_owner", &"script")
	var view: Node3D = player.view_model
	rig = view.hands.get_node("Model/Skeleton3D")
	motion = rig.get_node("Performance")
	dash = level.get_node("FieldDash")
	u.check(motion.rig_valid(), "valid first-person bones")
	u.check(view.hands.is_ancestor_of(view.weapon_model), "held object follows replacement rig")
	process_frame.connect(_observe)
	rig.skeleton_updated.connect(_observe_rig)
	await u.frames(29)
	await u.screenshot("ready")
	u.check(motion.gait == &"idle" and motion.action == &"ready", "at rest")
	for direction: float in [-1.0, 1.0]:
		for frame in 10:
			intent.look = Vector2(0.054 * direction, 0.0)
			await u.frames(1)
	await u.frames(14)
	intent.move = Vector2(0.0, 0.76)
	await u.frames(22)
	intent.move = Vector2(0.0, -0.76)
	await u.frames(24)
	intent.clear()
	await u.frames(12)
	intent.move = Vector2(0.0, 1.0)
	intent.sprint = true
	await u.frames(22)
	await u.screenshot("sprint")
	intent.clear()
	await u.frames(18)
	intent.move = Vector2(1.0, 0.0)
	await u.frames(16)
	intent.dodge = true
	await u.frames(4)
	u.check(player.is_dodging() and dash.phase == &"dash" and dash.visible, "initial dash")
	await u.screenshot("dash")
	var result: StringName = player.resolve_enemy_attack(null, 1.0, &"normal", &"fixture")
	await u.frames(4)
	u.check(result == &"perfect_dodge" and dash.phase == &"perfect" and dash.visible, "perfect accent")
	await u.screenshot("perfect")
	intent.clear()
	await u.frames(50)
	u.check(not dash.visible and not player.is_dodging(), "dash cleaned up")
	player.resolve_enemy_attack(null, 7.0, &"normal", &"fixture")
	await u.frames(5)
	await u.screenshot("flinch")
	await u.frames(25)
	intent.fire_pressed = true
	intent.fire = true
	await u.frames(3)
	await u.screenshot("burst")
	await u.frames(12)
	intent.fire = false
	intent.reload = true
	await u.frames(37)
	await u.screenshot("reload")
	await u.frames(100)
	u.check(not states.has(&"latch"), "no empty finish for a partial reload")
	player.weapons.magazine[&"bolter"] = 1
	intent.fire_pressed = true
	await u.frames(26)
	u.check(player.weapons.reloading and player.weapons.reload_empty, "automatic reload in progress")
	await u.frames(80)
	await u.screenshot("latch")
	await u.frames(40)
	u.check(player.weapons.rounds() > 0 and not player.weapons.reloading, "automatic reload completes")
	# Sprinting can collect Night Pass on the way to the practice lane.
	u.check(player.weapons.select_weapon_id(&"rail"), "draw the scoped rifle")
	await u.frames(10)
	await u.screenshot("draw")
	await u.frames(20)
	await u.screenshot("sniper")
	var practice: Node3D = mission._spawn_enemy(player.global_position + Vector3.FORWARD * 6.5, &"xeno", &"test", false)
	practice.set_physics_process(false)
	var glass: Node = orders.get_node("HudLayer/FieldOptic")
	_face(practice.aim_point())
	intent.aim = true
	await u.frames(20)
	await u.screenshot("scoped")
	u.check(glass.visible and glass._contact == 0.0, "scope clean before contact")
	intent.clear()
	await u.frames(7)
	await u.screenshot("lower")
	await u.frames(18)
	intent.aim = true
	await u.frames(20)
	_face(practice.aim_point())
	intent.fire_pressed = true
	# Check successive presented frames. A hit can slow physics independently.
	var arc: Array[float] = []
	if DisplayServer.get_name() != "headless":
		for i in 8:
			await RenderingServer.frame_post_draw
			arc.append(float(glass._contact))
			if glass._contact > 0.0:
				break
		u.check(is_equal_approx(arc.back(), 1.0), "first drawn contact presents the full pulse")
		await u.screenshot("precision")
		arc.append(float(glass._contact))
		await RenderingServer.frame_post_draw
		arc.append(float(glass._contact))
		u.check(arc[-1] < arc[-2] and arc[-2] < 1.0, "outer ring fades across real frames")
		u.data["scope_contact"] = arc
	else:
		await u.frames(2)
	u.check(glass._contact > 0.0 and glass._contact <= 1.0, "first confirmed contact lights outer dial")
	intent.clear()
	await u.frames(80)
	u.check(not glass.visible and glass._contact == 0.0, "unscoping clears light")
	u.check(player.weapons.select_weapon_id(&"chainsword"), "draw the cutter")
	await u.frames(28)
	await u.screenshot("melee")
	intent.fire = true
	intent.fire_pressed = true
	await u.frames(8)
	intent.fire = false
	await u.screenshot("windup")
	await u.frames(9)
	await u.screenshot("cut")
	await u.frames(43)
	intent.fire_pressed = true
	await u.frames(15)
	await u.screenshot("backhand")
	await u.frames(46)
	var victim: Node3D = mission._spawn_enemy(player.global_position + Vector3.FORWARD * 1.8, &"xeno", &"test", false)
	_face(victim.aim_point())
	victim.stagger_for(5.0)
	await u.frames(6)
	u.check(player.weapons.fire_execution_target() == victim, "finisher opportunity")
	intent.melee = true
	await u.frames(5)
	await u.screenshot("seize")
	await u.frames(10)
	await u.screenshot("execute")
	await u.frames(70)
	var vessel: Node = level.get_node("Supplies/HealthGallery")
	u.check(vessel.try_collect(player), "healing contact")
	await u.frames(10)
	await u.screenshot("gather")
	await u.frames(25)
	process_frame.disconnect(_observe)
	rig.skeleton_updated.disconnect(_observe_rig)
	for name: StringName in [&"ready", &"burst", &"release", &"seat", &"regrip", &"draw", &"brace", &"settle",
			&"focus", &"precision", &"windup", &"cut", &"recover", &"seize", &"execute", &"clamp", &"withdraw", &"flinch",
			&"latch", &"backhand", &"raise", &"lower", &"gather"]:
		u.check(states.has(name), "visible action %s" % name)
	u.check(_execution_rebound, "visible rebound during execution contact")
	for name: StringName in [&"idle", &"launch", &"sprint", &"brake", &"strafe", &"dash", &"plant",
			&"turn", &"walk", &"backpedal", &"pivot", &"evade"]:
		u.check(gait_states.has(name), "visible gait %s" % name)
	u.check(_bad_basis == 0, "no invalid camera or hand bones")
	u.check(_sampled_bones > 90 and _cuff_error < 0.002, "elbow socket stays on rig")
	u.data["gait"] = gait_states
	u.data["actions"] = states
	u.data["cuff_error"] = _cuff_error
	print("FIELD_POSES ", states.keys(), " ", gait_states.keys(), " socket=", _cuff_error)
	game.start_campaign_mission(0)
	await u.frames(10)
	u.check(not is_instance_valid(motion), "field animation controller released")
	u.check(view.hands.is_ancestor_of(view.weapon_model), "campaign hands own their model")
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_MOTION_RESULT")


func _observe() -> void:
	var pose: Dictionary = motion.motion_state()
	var action: StringName = pose.action
	if player.locked and motion._rebound and pose.contact > 0.0:
		_execution_rebound = true
	var gait: StringName = pose.gait
	states[action] = int(states.get(action, 0)) + 1
	gait_states[gait] = int(gait_states.get(gait, 0)) + 1


func _observe_rig() -> void:
	# Godot restores the base pose after each modifier pass. Attachment
	# transforms and bones are comparable only at the end of that pass.
	_sampled_bones += 1
	var sleeve: BoneAttachment3D = rig.get_node("Cuff")
	var expected: Vector3 = rig.get_bone_global_pose(sleeve.bone_idx).origin
	_cuff_error = maxf(_cuff_error, sleeve.position.distance_to(expected))
	if not player.camera.global_transform.is_finite() or not sleeve.transform.is_finite() or not player.view_model.transform.is_finite():
		_bad_basis += 1
