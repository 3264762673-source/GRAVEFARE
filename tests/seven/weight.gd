extends SceneTree
## Inspect the field rig at the first pose after each contact. The isolated
## player, hands, camera and feedback profiles are the ones used by both
## chapters. Synthetic hits only test presentation and never deal damage.

const Util = preload("res://tests/doom/check_util.gd")

var _u: RefCounted
var _player: CharacterBody3D
var _feedback: Node
var _events: Node
var _view: Node3D
var _camera: Camera3D
var _rig: Skeleton3D
var _motion: SkeletonModifier3D
var _system: Node
var _settings: Node
var _dt: float
var _mixed: bool
var _offset: float
var _count: int
var _hand: Transform3D
var _left_hand: Transform3D
var _edge: Vector3
var _tip: Vector3
var _grip: Quaternion
var _sweeps: Array[Dictionary] = []
var _reports: Array[Dictionary] = []


func _initialize() -> void:
	_run.call_deferred()


func _enter_weight_rig() -> Node3D:
	_u = Util.new(self)
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
		if OS.get_cmdline_user_args().has("tablet"):
			root.size = Vector2i(520, 390)
		elif OS.get_cmdline_user_args().has("panoramic"):
			root.size = Vector2i(900, 390)
	_u.data["canvas"] = str(root.size)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/weight/default")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	var hz: int = OS.get_environment("MOTION_FPS").to_int()
	_dt = 1.0 / float(hz if hz > 0 else 60)
	_offset = 0.7 if OS.get_cmdline_user_args().has("offset") else 0.0
	_mixed = _offset > 0.0 or OS.get_cmdline_user_args().has("mixed")
	_u.data["swing_tick_seconds"] = _swing_step()
	_u.data["tick_offset"] = _offset
	var stage: Node3D = load("res://tests/seven/weight_rig.tscn").instantiate()
	_settings = stage.get_node("GameSettings")
	_settings.path = "user://seven_isolated_motion.cfg"
	root.add_child(stage)
	_settings.impact_detail = true
	_settings.camera_strength = 0.0
	_events = root.get_node("CombatEvents")
	_player = stage.get_node("TestPlayer")
	_player.set_input_owner(&"script")
	_player.set_physics_process(false)
	_player.field_mode = true
	_player.defence_enabled = true
	_view = _player.view_model
	_camera = _player.camera
	_view.set_process(false)
	_camera.set_process(false)
	if OS.get_cmdline_user_args().has("wide"):
		_camera.set_base_fov(80.0)
	elif OS.get_cmdline_user_args().has("narrow"):
		_camera.set_base_fov(55.0)
	_u.data["fov"] = _camera.base_fov
	_feedback = stage.get_node("FeedbackDirector")
	_feedback.camera = _camera
	_feedback.set_process(false)
	_system = _player.weapons
	_system.set_physics_process(false)
	_view.set_hands(load("res://assets/models/FieldGauntlet/V2-ARMS-Field.tscn"))
	_system.loadout.clear()
	for path: String in [
		"v2/weapons/chainsword",
		"v2/weapons/bolter",
		"induction/star_rail",
		"v2/weapons/heavy_minigun",
	]:
		_system.loadout.append(load("res://game/%s.tres" % path))
	_system.start_slot = 2
	_system.reset_loadout()
	_view.reset_pose()
	_rig = _view.hands.get_node("Model/Skeleton3D")
	_motion = _rig.get_node("Performance")
	_view.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_rig.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_motion.modification_processed.connect(_observe)
	await physics_frame
	await physics_frame
	_player.velocity = Vector3.DOWN
	_player.move_and_slide()
	_player.velocity = Vector3.ZERO
	_u.check(_player.is_on_floor() and _motion.rig_valid(), "grounded field rig")
	await _rest()
	return stage


func _run() -> void:
	var stage: Node3D = await _enter_weight_rig()
	await _relay()
	await _movement()
	await _ranged()
	await _draw(&"rail")
	await _scope()
	await _draw(&"chainsword")
	await _sweep(false, false)
	await _sweep(true, false)
	await _sweep(false, true)
	await _sweep(true, true)
	_settings.impact_detail = false
	await _sweep(false, true)
	_settings.impact_detail = true
	await _draw(&"bolter")
	for id: StringName in [&"bolter", &"rail", &"heavy_minigun"]:
		await _drive(id, false)
		await _drive(id, true)
	_u.check(_motion.action == &"ready", "control released")
	_u.check(_feedback.time_effects_applied == 0, "no extra pauses on ordinary contacts")
	_u.check(is_equal_approx(Engine.time_scale, 1.0), "simulation clock unchanged")
	_u.data["samples"] = _count
	_u.data["step_seconds"] = _dt
	_u.data["sweeps"] = _sweeps
	_u.data["reports"] = _reports
	_motion.modification_processed.disconnect(_observe)
	stage.queue_free()
	await process_frame
	await process_frame
	_u.finish("SPANWATCH_WEIGHT_RESULT")


func _drive(id: StringName, detail: bool) -> void:
	_settings.impact_detail = detail
	if _system.current.id != id:
		await _draw(id)
	_view.reset_pose()
	await _advance(0.61)
	var before: int = _system.rounds()
	var origin: Vector3 = _hand.origin
	_system._cooldown = 0.0
	_system.burst_shots = 0
	_system._rng.seed = 19
	_camera.field_pulse.clear()
	_system._try_fire()
	_u.check(before == _system.rounds() + 1, "one accepted shot")
	var peak: float = -INF
	var at: float = 0.0
	var gap: float = INF
	var rebound: float = 0.0
	var last: float = INF
	var label: String = String(id) + ("_detailed" if detail else "_base")
	for i in ceili(0.46 / _dt):
		var time: float = (i + 1) * _dt
		var beat: float = 0.033 if id == &"bolter" else 0.066
		await _tick(label if time >= beat and time - _dt < beat else "")
		var depth: float = (_hand.origin.z - origin.z) * _view.scale.z
		if depth > peak:
			peak = depth
			at = time
		if time >= 0.145:
			rebound = maxf(rebound, depth - last)
		last = depth
		var motion: Vector2 = _camera.field_pulse.step(_dt, 0.0)
		_u.check(motion == Vector2.ZERO, "camera off retains the pose without optical deflection")
		for bone: Vector3 in [_hand.origin, _left_hand.origin]:
			gap = minf(gap, _project(bone).length())
	_u.check(gap > 0.09, "wrist centres stay out of the 18 percent diameter")
	if detail:
		var heavy: bool = id != &"bolter"
		var target: float = 0.065 if heavy else 0.035
		_u.check(peak >= (0.04 if heavy else 0.01), "legible compression")
		_u.check(peak <= (0.06 if heavy else 0.02), "bounded compression")
		_u.check(absf(at - target) <= maxf(0.015, 0.6 * _dt), "peak on sampled beat")
		_u.check(rebound < 0.002, "no second throw on release")
	_u.check(_motion.action == &"ready", "report settles")
	_reports.append({ "sample": label, "depth": peak, "at": at, "gap": gap, "rebound": rebound })


func _relay() -> void:
	var initial: Vector3 = _left_hand.origin
	var main: Vector3 = _hand.origin
	var rounds: int = _system.rounds()
	for amount: float in [0.25, 0.5, 1.0, 0.5, 0.25, 0.0]:
		_motion.set_relay_lift(amount)
		await _tick("relay" if amount == 1.0 else "")
		var drop: float = initial.y - _left_hand.origin.y
		if amount >= 0.5:
			_u.check(drop > 0.9, "support hand clears the relay")
		elif amount > 0.0:
			_u.check(drop > 0.4 and drop < 0.5, "smooth relay handoff")
		else:
			_u.check(absf(drop) < 0.005, "support hand returns")
		_u.check(main.distance_to(_hand.origin) < 0.005, "relay leaves main hand alone")
	_u.check(_system.rounds() == rounds and _motion.action == &"ready", "visual relay only")


func _movement() -> void:
	_player.velocity = Vector3(0, 0, -8.9)
	_player.intent.sprint = true
	_player.intent.move = Vector2(0, 1)
	await _tick()
	_u.check(_motion.gait == &"launch" and _motion._kick.length() > 0.0002, "first launch pose")
	_u.data["launch_deg"] = rad_to_deg(_motion._kick.length())
	await _advance(0.25)
	_u.check(_motion.gait == &"sprint", "launch transfers to sprint")
	_events.player_footstep.emit(&"metal")
	await _tick("sprint")
	var first: float = _motion._support.x
	await _advance(0.20)
	_events.player_footstep.emit(&"metal")
	await _tick()
	_u.check(first * _motion._support.x < 0.0, "alternate heel loading")
	_player.intent.clear()
	_player.velocity = Vector3.ZERO
	await _tick()
	_u.check(_motion.gait == &"brake" and _motion._support.z < 0.0, "brake follows release")
	await _rest()
	_events.player_landed.emit(1.0)
	await _tick()
	_u.check(_motion._support.y < -0.01 and is_zero_approx(_motion._support.x), "two-foot landing")
	await _rest()
	for side: int in [-1, 1]:
		_player.velocity = Vector3(9.0 * side, 0, 0)
		_player._dodge_left = 0.28
		await _tick("dash_%d" % side)
		_u.check(_motion.gait == &"dash" and side * _motion._shoulder.z > 0, "lateral load")
		_player.defence_event.emit(&"perfect_dodge", null)
		await _advance(0.19)
		_u.check(_motion.gait == &"evade" and side * _motion._shoulder.z < 0, "counter lean")
		_player._dodge_left = 0.0
		_player.velocity = Vector3.ZERO
		await _tick("plant_%d" % side)
		_u.check(_motion.gait == &"plant" and _motion._support.z < 0, "instant plant")
		await _rest()
		_u.check(_motion.gait == &"idle" and _motion._kick.length() < 0.001, "quiet stop")


func _draw(id: StringName) -> void:
	_u.check(_system.select_weapon_id(id), "equipment accepted")
	await _tick()
	_u.check(_motion.action == &"draw" and _motion._kick.length() > 0.00002, "first draw pose")
	_u.data[String(id) + "_draw_deg"] = rad_to_deg(_motion._kick.length())
	var phases: Dictionary = {}
	for i in ceili(_view._raise_len / _dt) + 1:
		await _tick()
		phases[_motion.action] = true
	_u.check(phases.has_all([&"brace", &"settle", &"ready"]), "catch and settle")
	await _rest()


func _hit(tier: int, valid: bool = true) -> void:
	var info: RefCounted = load("res://game/core/hit_info.gd").new()
	info.attacker = _player if valid else null
	info.damage = 10.0
	info.tier = tier
	info.killed = tier == 3
	info.is_weakpoint = tier == 2
	info.is_melee = _system.swinging
	info.weapon_id = _system.current.id
	info.direction = Vector3.FORWARD
	_events.hit_landed.emit(info)
	_u.check(info.tier == tier and info.damage == 10.0, "immutable contact")


func _ranged() -> void:
	var levels: Array[float] = []
	var bare: Quaternion
	var rounds: int = _system.rounds()
	for level: int in [0, 1, 2, 3, 3]:
		_events.weapon_fired.emit(&"bolter", Transform3D.IDENTITY)
		if level == 0:
			_hit(1, false)
		else:
			_hit(level)
		if levels.size() == 4:
			_hit(1)
			_hit(2)
		await _tick("grip_%d" % levels.size())
		_u.check(_motion.action == &"burst" and _motion._squeeze > 0.0, "immediate squeeze")
		levels.append(_motion.motion_state().confirmation)
		if level == 0:
			bare = _grip
		else:
			_u.check(_grip.angle_to(bare) > 0.035, "curled fingers on confirmed contact")
		_u.check(
				_camera.feedback_kick.is_zero_approx() and is_zero_approx(_camera.punch_fov),
				"zero camera setting"
		)
		_u.check(_camera.roll_degrees() == 0.0, "no roll override")
		await _advance(0.22)
		_u.check(_motion.motion_state().confirmation == 0.0, "no residual squeeze")
	_u.check(levels[0] == 0.0, "foreign hit ignored")
	_u.check(levels[1] > 0.0 and levels[2] > levels[1] and levels[3] > levels[2], "three responses")
	_u.check(levels[3] == levels[4] and levels[4] <= 1.0, "one squeeze per shot")
	_u.data["responses"] = levels
	_events.weapon_fired.emit(&"bolter", Transform3D.IDENTITY)
	_hit(3)
	_motion.confirmation_weight = 0.0
	await _tick()
	_u.check(_motion.motion_state().confirmation == 0.0, "optional response off")
	_motion.confirmation_weight = 1.0
	await _rest()
	_u.check(_system.rounds() == rounds, "presentation cannot consume rounds")


func _scope() -> void:
	_player.intent.aim = true
	_camera.aim_blend = 1.0
	_events.weapon_fired.emit(&"rail", Transform3D.IDENTITY)
	_hit(3)
	await _tick()
	_u.check(_motion.action == &"precision", "precision pose")
	_u.check(_motion.motion_state().confirmation == 0.0, "scope remains still")
	_u.check(_motion._left_offset.length() < 0.0003, "no support drift")
	_player.intent.clear()
	_camera.aim_blend = 0.0
	await _rest()


func _swing_step() -> float:
	return 1.0 / float(Engine.physics_ticks_per_second) if _mixed else _dt


func _sweep(back: bool, hit: bool) -> void:
	var direction: String = "backhand" if back else "cut"
	var label: String = direction + ("_hit" if hit else "_miss")
	if not _settings.impact_detail:
		label += "_base"
	_system._melee_cooldown = 0.0
	_system.start_swing(_system.current)
	var ticks: int = 0
	var repeated: int = 0
	var contact_time: float = -1.0
	var pressure_frames: int = 0
	var step: float = _swing_step()
	var previous: Vector3 = _hand.origin
	var peak: float = 0.0
	var max_step: float = 0.0
	var error: float = INF
	var before_x: float = 0.0
	var after_x: float = 0.0
	var return_gap: float = INF
	var tip_gap: float = INF
	var load_width: float = 0.0
	var aspect: float = float(root.size.x) / root.size.y
	for i in ceili(0.56 / _dt):
		var time: float = float(i + 1) * _dt
		# The first visible frame can span zero, one or several physics ticks.
		# Observe the real resolution transition, including fractional cadences.
		var resolved: bool = _system._swing_hit_done
		var next: int = floori(time / step + _offset + 0.000001)
		while ticks < next:
			if _system.swinging:
				_system._update_swing(step)
			ticks += 1
		var moment: bool = not resolved and _system._swing_hit_done
		var mark: String = ""
		if moment:
			mark = label + "_contact"
			contact_time = ticks * step
			if hit:
				_hit(2)
		elif time >= 0.064 and time - _dt < 0.064:
			mark = label + "_load"
		elif time >= 0.21 and time - _dt < 0.21:
			mark = label + "_release"
		elif time >= 0.315 and time - _dt < 0.315:
			mark = label + "_return"
		await _tick(mark)
		var travel: float = previous.distance_to(_hand.origin)
		if time > 0.09 and time < 0.27 and travel < 0.0001:
			repeated += 1
		max_step = maxf(max_step, travel)
		previous = _hand.origin
		peak = maxf(peak, _motion.motion_state().contact)
		if _motion.motion_state().resistance > 0.0:
			pressure_frames += 1
		var off_axis: float = Vector2(_edge.x, _edge.y).length() / maxf(0.001, -_edge.z)
		if moment:
			error = off_axis
			_u.check(_motion.action == StringName(direction), "stroke phase at contact")
		if mark.ends_with("_load"):
			before_x = _edge.x
			load_width = _project(_tip).x / aspect
		if mark.ends_with("_release"):
			after_x = _edge.x
		if time >= 0.27:
			return_gap = minf(return_gap, off_axis)
			var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(
					Vector2.ZERO,
					_project(_edge),
					_project(_tip)
			)
			tip_gap = minf(tip_gap, nearest.length())
		_u.check(_hand.origin.z < -0.11 and _hand.origin.y < -0.10, "wrist below centre")
	_u.check((before_x > 0.0) != back and before_x * after_x < 0.0, "opposing diagonals")
	_u.check(error < 0.11 and return_gap > 0.12, "one crossing on time")
	_u.check(tip_gap > 0.09, "the returning tip stays outside the central 18 percent")
	_u.check(peak > 0.5 if hit else peak == 0.0, "only a real contact checks the swing")
	var expected: int = ceili(0.035 / _dt) if hit and _settings.impact_detail else 0
	_u.check(pressure_frames == expected, "one sampled resistance window")
	_u.check(_camera.roll_degrees() == 0.0 and _camera.punch_fov == 0.0, "quiet camera on sweep")
	_u.check(repeated == 0, "no repeated ticks through the strike")
	_u.check(max_step < minf(0.255, 8.5 * _dt), "continuous hand trajectory")
	_u.check(_motion.action == &"ready" and _motion.motion_state().contact == 0.0, "free after arc")
	_sweeps.append(
			{
				"sample": label,
				"repeats": repeated,
				"contact_time": contact_time,
				"pressure_frames": pressure_frames,
				"distance_per_depth": error,
				"recovery_gap": return_gap,
				"tip_return_clear": tip_gap,
				"tip_load_width": load_width,
				"max_step_m": max_step,
				"load_x": before_x,
				"through_x": after_x,
				"peak": peak,
			}
	)


func _rest() -> void:
	await _advance(0.49)


func _advance(seconds: float) -> void:
	for i in ceili(seconds / _dt):
		await _tick()


func _tick(mark: String = "") -> void:
	var before: int = _count
	_view._process(_dt)
	_feedback._process(_dt)
	_view.anim.advance(_dt)
	_rig.advance(_dt)
	if not mark.is_empty():
		await _u.screenshot(mark)
	await process_frame
	_u.check(_count == before + 1, "one modification per step")


func _project(local: Vector3) -> Vector2:
	var point: Vector3 = local * _view.scale
	var span: float = -2.0 * point.z * tan(deg_to_rad(_camera.fov * 0.5))
	return Vector2(point.x, point.y) / maxf(0.001, span)


func _observe() -> void:
	_count += 1
	var to_view: Transform3D = _camera.global_transform.affine_inverse() * _rig.global_transform
	to_view = Transform3D(Basis.from_scale(_view.scale.inverse()), Vector3.ZERO) * to_view
	_hand = to_view * _rig.get_bone_global_pose(_motion._right_wrist)
	_left_hand = to_view * _rig.get_bone_global_pose(_motion._wrist)
	_grip = _rig.get_bone_pose_rotation(_motion._grip)
	if _system.current.id == &"chainsword":
		var marker: Node3D = _view.weapon_model.get_node("BladeEdge")
		var socket: Node3D = _rig.get_node("HandR/GripR")
		var blade: Transform3D = _hand * socket.transform * _view.weapon_model.transform
		_edge = blade * marker.position
		_tip = blade * _view.weapon_model.get_node("Muzzle").position
	_u.check(_hand.is_finite() and _grip.is_normalized(), "finite rig")
