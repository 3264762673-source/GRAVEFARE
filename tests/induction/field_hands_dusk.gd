extends "res://tests/d54/m1_check.gd"
## Drive the actual game through a held-trigger return, a hit, and three
## first-person finishers. Sample the final skeleton before Godot restores it.
## A rendered run also writes the key poses for manual framing review.

var _rig: Skeleton3D
var _motion: SkeletonModifier3D
var _wrists: PackedInt32Array
var _label: String
var _states: Dictionary = {}
var _captured: Dictionary = {}
var _shots: int = 0
var _pending: int = 0
var _first_pose_matches: int = 0
var _contacts: int = 0
var _finishes: int = 0
var _peak: float = 0.0
var _curl: float = 0.0
var _samples: int = 0
var _nearest_z: float
var _reach_z: float
var _start_z: float
var _elbow_margin: float
var _previous: Vector3
var _max_step: float
var _bad_pose: int = 0
var _left_leads: bool
var _execution_rebound: bool


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/hands/review")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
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
	await u.frames(25)
	# The opening prepares one draw per display frame. At 24 or 30 Hz
	# the first 25 physics ticks still fall inside its protected lead-in.
	var orders: Node = level.get_node("Orders")
	var can_skip: bool = false
	for frame in 120:
		if orders.active and not orders.preparing and not orders._rotation_hold and orders._skip_age >= orders.skip_guard:
			can_skip = true
			break
		await process_frame
	u.check(can_skip, "opening accepts a skip within 120 displayed frames")
	if not can_skip:
		u.finish("FIELD_HANDS_DUSK_RESULT")
		return
	orders.skip()
	u.check(not orders.active, "opening returned control")
	player.set_input_owner(&"script")
	await u.frames(30)
	_rig = player.view_model.hands.get_node("Model/Skeleton3D")
	_motion = _rig.get_node("Performance")
	_wrists = PackedInt32Array([_rig.find_bone(&"hand_l"), _rig.find_bone(&"hand_r")])
	u.check(_motion.rig_valid(), "complete hand rig")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(_shot)
	events.hit_landed.connect(_hit)
	events.execution_finished.connect(func(_victim: Node3D) -> void: _finishes += 1)
	_rig.skeleton_updated.connect(_sample)
	for id: StringName in [&"rail", &"chainsword", &"bolter"]:
		_begin("draw_" + id)
		intent.weapon_cycle = 1
		await u.frames(40)
		u.check(player.weapons.current.id == id, _label + " equipped")
		u.check(_states.has_all([&"draw", &"brace", &"settle"]), _label + " phases")
		u.check(
				_curl > 0.045 and absf(_motion.motion_state().grip) < 0.005,
				_label + " closes, then relaxes"
		)
		u.check(
				_motion.action == &"ready" and _peak == 0.0,
				_label + " ready without false contact"
		)
	await _resume_fire()
	await _sweep()
	for id: StringName in [&"bolter", &"rail", &"chainsword"]:
		await _execute(id)
	_rig.skeleton_updated.disconnect(_sample)
	u.check(_bad_pose == 0, "finite, orthonormal wrists")
	u.data["shots"] = _shots
	u.data["matched_poses"] = _first_pose_matches
	print("FIELD_HANDS ", JSON.stringify(u.data))
	game.open_main_menu()
	await u.frames(6)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_HANDS_DUSK_RESULT")


func _begin(label: String) -> void:
	_label = label
	_states.clear()
	_execution_rebound = false
	_peak = 0.0
	_curl = 0.0
	_nearest_z = -INF
	_reach_z = 0.0
	_start_z = -INF
	_elbow_margin = INF
	_max_step = 0.0
	_samples = 0


func _resume_fire() -> void:
	player.weapons.select_weapon_id(&"chainsword")
	await u.frames(32)
	_begin("switch_fire")
	intent.weapon_cycle = 1
	intent.fire = true
	await u.frames(35)
	intent.clear()
	# Multiple physics ticks can precede a single skeleton update at 24 Hz.
	# Count matches only inside _sample, read the totals after the last pose.
	await u.frames(18)
	u.check(
			_shots > 0 and _first_pose_matches == _shots,
			"first shot during a draw owns the next pose"
	)
	_begin("quick_return")
	var before: int = _shots
	intent.melee = true
	await u.frames(12)
	intent.fire = true
	await u.frames(26)
	intent.clear()
	await u.frames(26)
	u.check(_states.has(&"windup") and _states.has(&"recover"), "quick melee played")
	u.check(
			_shots >= before + 2 and _first_pose_matches == _shots,
			"first two resumed shots immediately own the hands"
	)
	u.check(_contacts == 0 and _peak == 0.0, "miss leaves both wrists free")


func _sweep() -> void:
	player.weapons.select_weapon_id(&"chainsword")
	await u.frames(35)
	_begin("sweep")
	var targets: Array[Node3D] = []
	for x: float in [-0.5, 0.5]:
		var at: Vector3 = player.global_position + Vector3(x, 0.0, -1.9)
		var target: Node3D = mission._spawn_enemy(at, &"xeno", &"test", false)
		target.set_physics_process(false)
		targets.append(target)
	_face(player.global_position + Vector3(0, 1, -1.9))
	await u.frames(6)
	intent.fire_pressed = true
	await u.frames(60)
	u.check(_contacts == 2 and _finishes == 0, "two confirmed contacts on one sweep")
	u.check(_peak > 0.5 and _peak < 1.0, "sweep capped below the execution contact")
	u.check(_motion.motion_state().contact == 0.0, "sweep response has ended")
	u.data[_label] = { "hits": _contacts, "peak": _peak }
	for target: Node3D in targets:
		if is_instance_valid(target):
			target.queue_free()
	await u.frames(8)


func _execute(id: StringName) -> void:
	player.weapons.select_weapon_id(id)
	await u.frames(35)
	var victim: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 1.8,
			&"xeno",
			&"test",
			false
	)
	_face(victim.aim_point())
	victim.stagger_for(5.0)
	await u.frames(6)
	_begin("execute_" + id)
	_left_leads = id != &"chainsword"
	var rounds: int = player.weapons.rounds()
	var shots: int = _shots
	var finishes: int = _finishes
	u.check(player.weapons.fire_execution_target() == victim, _label + " offered")
	intent.melee = true
	await u.frames(90)
	u.check(
			_samples > 12
			and _states.has_all([&"seize", &"execute", &"clamp", &"withdraw"]),
			_label + " choreography"
	)
	u.check(_execution_rebound, _label + " visible recoil at hand contact")
	u.check(_nearest_z < -0.085, _label + " both wrists stay in front of the near plane")
	u.check(_start_z - _reach_z > 0.11, _label + " striking hand reaches forward")
	u.check(_elbow_margin > 0.05, _label + " elbow clears the frame at full extension")
	u.check(_max_step < 0.21, _label + " no one-frame teleport")
	u.check(
			is_equal_approx(_peak, 1.0) and _motion.motion_state().contact == 0.0,
			_label + " full contact then release"
	)
	u.check(
			_finishes == finishes + 1 and _shots == shots and player.weapons.rounds() == rounds,
			_label + " single finish, no shot"
	)
	u.check(
			not player.locked and _motion.action == &"ready" and player.weapons.current.id == id,
			_label + " control restored"
	)
	u.data[_label] = {
		"samples": _samples,
		"nearest_z": _nearest_z,
		"reach_z": _reach_z,
		"travel": _start_z - _reach_z,
		"margin": _elbow_margin,
		"max_step": _max_step,
	}


func _shot(_id: StringName, _at: Transform3D) -> void:
	_shots += 1
	_pending += 1


func _hit(hit: RefCounted) -> void:
	if hit.is_melee and hit.attacker == player and hit.damage > 0.0:
		_contacts += 1


func _sample() -> void:
	var pose: Dictionary = _motion.motion_state()
	var action: StringName = pose.action
	_states[action] = true
	_peak = maxf(_peak, pose.contact)
	_curl = maxf(_curl, pose.grip)
	if _pending > 0:
		if action == &"burst" and pose.grip > 0.0:
			_first_pose_matches += _pending
		_pending = 0
	if player.locked and player.execution_kind == &"glory":
		# Contact now lands during the locked arc, before the withdrawal.
		if _motion._rebound and pose.contact > 0.0:
			_execution_rebound = true
		var to_camera: Transform3D = (
				player.camera.global_transform.affine_inverse()
				* _rig.global_transform
		)
		for wrist in _wrists:
			var hand: Transform3D = _rig.get_bone_global_pose(wrist)
			if not hand.is_finite() or not hand.basis.is_equal_approx(hand.basis.orthonormalized()):
				_bad_pose += 1
			var point: Vector3 = to_camera * hand.origin
			_nearest_z = maxf(_nearest_z, point.z)
			if wrist == _wrists[0 if _left_leads else 1]:
				if action == &"seize":
					_start_z = maxf(_start_z, point.z)
				elif action in [&"execute", &"clamp"]:
					_reach_z = minf(_reach_z, point.z)
					var arm: Transform3D = _rig.get_bone_global_pose(_rig.get_bone_parent(wrist))
					var elbow: Vector3 = to_camera * arm.origin
					var slope: float = tan(deg_to_rad(player.camera.fov * 0.5))
					var drop: float = -elbow.y + elbow.z * slope
					var side: float = (
							absf(elbow.x)
							+ elbow.z * slope * root.get_visible_rect().size.aspect()
					)
					_elbow_margin = minf(_elbow_margin, maxf(drop, side))
				if _samples > 0:
					_max_step = maxf(_max_step, _previous.distance_to(point))
				_previous = point
		_samples += 1
	if DisplayServer.get_name() != "headless":
		_capture(action, pose)


func _capture(action: StringName, pose: Dictionary) -> void:
	if (
			action not in [&"brace", &"seize", &"execute", &"clamp", &"withdraw", &"rebound"]
			and pose.contact <= 0.0
	):
		return
	if action in [&"seize", &"withdraw"] and pose.action_s < 0.10:
		return
	var key: String = _label + "_" + action
	if not _captured.has(key):
		_captured[key] = true
		u.screenshot(key)
