extends "res://tests/seven/weight.gd"
## Replay both halves of a cut against the same quiet-camera pose.
## The real swing clock runs at the project tick. Synthetic resolved
## contacts exercise the pose only and never write a gameplay result.

var _floor: Node3D
var _arm: Transform3D
var _capture: bool
var _reference: Dictionary = {}


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/day_motion/review")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	_capture = "record" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless"
	# A single process delta can reflect the startup accumulator on a
	# fractional cadence. Match the explicit fixed rate in the launch command.
	var rate: int = OS.get_environment("MOTION_FPS").to_int()
	if rate == 0:
		rate = 60
	if rate < 24 or rate > 144:
		push_error("Set MOTION_FPS between 24 and 144 to match --fixed-fps")
		quit(2)
		return
	_dt = 1.0 / rate
	_u.data["step_s"] = _dt
	var host: Node = load("res://tests/seven/day_motion.tscn").instantiate()
	var stage: Node3D = host.get_node("GameRoot")
	_settings = stage.get_node("GameSettings")
	_settings.path = "user://seven_isolated_day_motion.cfg"
	root.add_child(host)
	current_scene = host
	_settings.camera_strength = 0.0
	_settings.flash_strength = 0.0
	_floor = stage.get_node("Floor")
	_floor.set_meta(&"surface", "metal")
	_events = root.get_node("CombatEvents")
	_player = stage.get_node("TestPlayer")
	_player.set_input_owner(&"script")
	_player.set_physics_process(false)
	_player.field_mode = true
	_system = _player.weapons
	_system.set_physics_process(false)
	_view = _player.view_model
	_view.set_process(false)
	_camera = _player.camera
	_camera.field_mode = true
	_camera.set_process(false)
	_feedback = stage.get_node("FeedbackDirector")
	_feedback.field_mode = true
	_feedback.camera = _camera
	_feedback.set_process(false)
	_view.set_hands(load("res://assets/models/FieldGauntlet/V2-ARMS-Field.tscn"))
	_system.loadout.clear()
	_system.loadout.append(load("res://game/v2/weapons/chainsword.tres"))
	_system.start_slot = 1
	_system.reset_loadout()
	_view.reset_pose()
	_rig = _view.hands.get_node("Model/Skeleton3D")
	_motion = _rig.get_node("Performance")
	_view.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_rig.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_motion.modification_processed.connect(_observe)
	await physics_frame
	await physics_frame
	await _rest()
	_u.check(_motion.rig_valid() and _system.current.id == &"chainsword", "actual field rig")
	for mode: String in [
		"air",
		"soft",
		"metal",
		"group",
		"soft_then_metal",
		"late_metal",
		"late",
		"reduced",
		"interrupt",
		"disable",
		"kick",
		"rate",
	]:
		_settings.impact_detail = mode != "reduced"
		for side: String in ["cut", "reverse"]:
			await _measure(mode, side)
	_u.check(_feedback.time_effects_applied == 0, "no simulation stops")
	_motion.modification_processed.disconnect(_observe)
	host.queue_free()
	await process_frame
	await process_frame
	_u.finish("DAY_MOTION_RESULT")


func _observe() -> void:
	super()
	var to_view := _camera.global_transform.affine_inverse() * _rig.global_transform
	_arm = to_view * _rig.get_bone_global_pose(_motion._right)


func _event(surface: String) -> void:
	var info: RefCounted = load("res://game/core/hit_info.gd").new()
	info.attacker = _player
	info.target = _floor if surface == "metal" else null
	info.region = &"torso"
	info.weapon_id = &"kick" if surface == "kick" else _system.current.id
	info.damage = 10.0
	info.tier = 2
	info.is_melee = true
	_events.hit_landed.emit(info)
	_u.check(info.damage == 10.0 and info.tier == 2, "read-only outcome")


func _measure(mode: String, side: String) -> void:
	var label: String = side + "_" + mode
	var samples: Array[Dictionary] = []
	var comparisons: Array[Dictionary] = []
	var tick_step: float = 1.0 / Engine.physics_ticks_per_second
	var tick: int = 0
	var hit_frame: int = -1
	var end_tick: int = -1
	var residual: float = 0.0
	var resisted: int = 0
	_system._melee_cooldown = 0.0
	_system.start_swing(_system.current)
	for frame in ceili(0.45 / _dt):
		var next := floori((frame + 1) * _dt / tick_step + 0.0001)
		while tick < next:
			tick += 1
			if not _system.swinging:
				continue
			_system._update_swing(tick_step)
			if hit_frame < 0 and _system._swing_hit_done:
				hit_frame = frame
				_u.check(tick == 9, "contact tick " + label)
				if mode in ["soft_then_metal", "late_metal"]:
					_event("soft")
					if mode == "soft_then_metal":
						_event("metal")
				elif mode != "air":
					_event(mode if mode in ["soft", "kick"] else "metal")
					if mode == "group":
						for index in 5:
							_event("soft")
			if not _system.swinging:
				end_tick = tick
		if hit_frame >= 0 and frame == hit_frame + 1:
			match mode:
				"interrupt":
					_system._cancel_swing()
				"disable":
					_settings.impact_detail = false
				"late":
					_event("soft")
				"late_metal":
					_event("metal")
		if mode == "disable" and hit_frame >= 0 and frame == hit_frame + 2:
			_settings.impact_detail = true
		var when: float = (frame - hit_frame) * _dt
		var mark: String = ""
		if _capture and hit_frame >= 0 and mode in ["air", "soft", "metal"]:
			for beat: float in [0.0, 0.032, 0.065, 0.099]:
				if when >= beat and when - _dt < beat:
					mark = "%s_%03d" % [label, roundi(when * 1000.0)]
		# On the first contact, the completed interval was normal. On
		# the next sample, feed that short interval back after restoration.
		var step: float = _dt
		if mode == "rate" and hit_frame >= 0:
			if frame == hit_frame:
				Engine.time_scale = 0.2
			elif frame == hit_frame + 1:
				Engine.time_scale = 1.0
				_dt *= 0.2
		_camera._process(_dt)
		await _tick(mark)
		_dt = step
		_u.check(_camera.rotation.is_zero_approx(), "quiet camera")
		var state: Dictionary = _motion.motion_state()
		resisted += int(state.resistance > 0.0)
		if hit_frame < 0 or mode in ["air", "kick"]:
			_u.check(state.contact == 0.0, "no unearned response " + label)
		if hit_frame < 0 or when > 0.17:
			continue
		if mode == "interrupt" and frame > hit_frame:
			residual = maxf(residual, _motion.motion_state().contact)
			continue
		var wrist: Vector3 = _hand.origin * _view.scale
		var bearing: Quaternion = _arm.basis.orthonormalized().get_rotation_quaternion()
		var visible: Vector2 = _project(_hand.origin) * root.size.y
		var tip: Vector2 = _project(_tip) * root.size.y
		samples.append({ "wrist": wrist, "bearing": bearing, "tip": tip, "palm": visible })
		if mode != "air":
			var original: Dictionary = _reference[side][samples.size() - 1]
			var distance: float = wrist.distance_to(original.wrist)
			var tilt: float = rad_to_deg(bearing.angle_to(original.bearing))
			var travel: float = tip.distance_to(original.tip)
			comparisons.append(
					{
						"ms": roundi(when * 1000.0),
						"wrist_mm": distance * 1000.0,
						"arm_deg": tilt,
						"tip_px": travel,
						"palm_px": visible.distance_to(original.palm),
						"palm_position": [visible.x, visible.y],
						"tip_position": [tip.x, tip.y],
					}
			)
	if mode == "air":
		_reference[side] = samples
	elif mode in ["soft", "metal"]:
		_reference[label] = samples
	_u.check(hit_frame >= 0, "crossing observed " + label)
	if mode != "interrupt":
		_u.check(end_tick == 26, "unchanged end tick " + label)
	_u.data[label] = { "against_air": comparisons, "remaining": residual, "check_frames": resisted }
	_u.check(residual == 0.0, "interrupt clears the first sample " + label)
	var expected: int = ceili(0.035 / _dt)
	if mode in ["air", "kick", "reduced"]:
		expected = 0
	elif mode in ["interrupt", "disable"]:
		expected = 1
	_u.check(resisted == expected, "single resistance interval " + label)
	if mode != "air":
		_review(mode, side, samples, comparisons)
	await _advance(0.20)


func _review(
		mode: String,
		side: String,
		samples: Array[Dictionary],
		rows: Array[Dictionary]
) -> void:
	var label: String = side + "_" + mode
	var beat := roundi(0.035 / _dt)
	_u.check(not rows.is_empty(), "sampled contact " + label)
	if rows.size() <= beat:
		_u.check(mode == "interrupt", "short sequence " + label)
		return
	if mode in ["kick", "reduced", "disable"]:
		_u.check(rows[beat].arm_deg < 0.15, "no added elbow pose " + label)
	elif mode == "soft":
		_u.check(rows[beat].arm_deg > 1.8 and rows[beat].arm_deg < 3.2, "soft contact " + label)
	elif mode == "metal":
		var degrees: float = rows[beat].arm_deg
		_u.check(degrees > 4.5 and degrees < 7.0, "bounded armour bend " + label)
		_u.check(degrees > rows[0].arm_deg + 1.0, "elbow follows the wrist " + label)
		var palm: Vector2 = samples[beat].palm
		var gap: float = palm.distance_to(_reference[side + "_soft"][beat].palm)
		_u.data[label]["material_px"] = gap
		_u.check(gap > 0.007 * root.size.y and gap < 0.025 * root.size.y, "distinct palm " + label)
		_u.check(rows[ceili(0.10 / _dt)].arm_deg < 0.2, "settled forearm " + label)
	elif mode in ["group", "late", "soft_then_metal", "late_metal"]:
		var reference: String = side + ("_soft" if mode == "late_metal" else "_metal")
		for i in samples.size():
			if rows[i].ms > 100:
				break
			var match_pose: Dictionary = _reference[reference][i]
			var wrist: Vector3 = samples[i].wrist
			var bearing: Quaternion = samples[i].bearing
			_u.check(wrist.distance_to(match_pose.wrist) < 0.0001, "no second check " + label)
			_u.check(bearing.angle_to(match_pose.bearing) < 0.002, "same forearm " + label)
