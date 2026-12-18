extends "res://tests/induction/field_phone.gd"
## Fixed 15, 30 or 60 Hz. The touch spans the last three rounds and the
## first three after an automatic refill. Read the modified rig before
## Godot restores the authored skeleton at the end of the frame.

var _rig: Skeleton3D
var _arm: SkeletonModifier3D
var _kit: Node
var _foe: Node3D
var _indices: Array[int] = []
var _continuing: Array[bool] = []
var _sent: Array[int] = []
var _poses: Array[int] = []
var _confirmations: Array[float] = []
var _clamps: Array[float] = []
var _plate: ShaderMaterial
var _hits: int
var _fills: int
var _blocked_reports: int
var _before: float
var _after: float
var _age: float
var _second: float
var _slow: bool
var _watch: bool
var _rest: Quaternion
var _bend: float
var _peak: float


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	player.invulnerable = true
	await u.frames(8)
	_kit = player.weapons
	_rig = player.view_model.hands.get_node("Model/Skeleton3D")
	_arm = _rig.get_node("Performance")
	u.check(_kit.current.id == &"bolter" and _arm.rig_valid(), "Last Light and both hands")
	_plate = _rig.get_node("Cuff/Sleeve").material_override
	u.check(_arm.signal_plate == _plate and _plate.resource_local_to_scene, "local cuff receiver")
	var sound: Node = level.get_node("FieldSound")
	u.check(sound.get_node("Handwork").seat != sound.release, "no fare sound on ordinary recovery")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(_fired)
	events.hit_landed.connect(_landed)
	events.reload_finished.connect(func(_id: StringName) -> void: _fills += 1)
	_rig.skeleton_updated.connect(_pose)
	await _held("miss", false, false)
	await _held("hit", true, false)
	await _rate_change()
	await _still_catch()
	await _held("reduced", true, true)
	await _resume_detail()
	await _rested_refill()
	_rig.skeleton_updated.disconnect(_pose)
	game.open_main_menu()
	await u.frames(4)
	u.finish("SHIFT_CARRIAGE_RESULT")


func _prepare(hit: bool, quiet: bool) -> void:
	_watch = false
	if is_instance_valid(_foe):
		_foe.queue_free()
		await u.frames(4)
	game.settings.set_value(&"impact_detail", not quiet)
	game.settings.set_value(&"camera_strength", 0.0 if quiet else 1.0)
	game.settings.set_value(&"flash_strength", 0.0 if quiet else 1.0)
	var at: Vector3 = player.global_position + Vector3.FORWARD * 5.0
	if hit:
		# Keep a stationary plate in the sight through the refill. Its
		# damage, reaction timers and skeleton still run normally.
		_foe = mission._spawn_enemy(at, &"elite", &"test", false)
		_foe.target = player
		_foe._set_state(&"chase")
		_foe.strafe_speed_factor = 0.0
		_foe._circle_left = 7.0
	_face(at + Vector3.UP * 1.18)
	_kit.magazine[_kit.current.id] = 3
	_kit.reserve[_kit.current.caliber] = 48
	_kit._rng.seed = 54
	await u.frames(40)
	_indices.clear()
	_continuing.clear()
	_sent.clear()
	_poses.clear()
	_confirmations.clear()
	_clamps.clear()
	_hits = 0
	_fills = 0
	_blocked_reports = 0
	_before = 0.0
	_after = 0.0
	_age = -1.0
	_second = -1.0
	_bend = 0.0
	_peak = 0.0
	_watch = true


func _fired(_id: StringName, _where: Transform3D) -> void:
	if game.hud.reload_ring.visible:
		_blocked_reports += 1
	_indices.append(_kit.burst_shots)
	_continuing.append(_arm._continuing)
	_sent.append(Engine.get_process_frames())
	if _sent.size() == 4:
		_before = rad_to_deg(_arm._elbow)
	if _slow:
		player._start_slowmo(0.4, 0.25)


func _landed(info: RefCounted) -> void:
	if info.attacker == player:
		_hits += 1


func _pose() -> void:
	var wrist: Quaternion = _rig.get_bone_pose_rotation(_arm._right_wrist)
	if not _watch:
		_rest = wrist
		return
	_bend = maxf(_bend, rad_to_deg(_rest.angle_to(wrist)))
	_peak = maxf(_peak, _arm._confirmation)
	if _poses.size() < _sent.size():
		_poses.append(Engine.get_process_frames())
		_clamps.append(_plate.get_shader_parameter(&"clasp"))
		if _arm.action == &"burst" and _arm._squeeze > 0.0:
			_confirmations.append(_arm._confirmation)
		if _poses.size() == 1:
			_age = _arm._report_age
		if _poses.size() == 4:
			_after = rad_to_deg(_arm._elbow)
	elif _poses.size() == 1 and _second < 0.0 and Engine.get_process_frames() > _poses[0]:
		_second = _arm._confirmation


func _held(label: String, hit: bool, quiet: bool) -> void:
	await _prepare(hit, quiet)
	var fire: Vector2 = _point(&"fire")
	_tap(1, fire, true)
	for tick: int in 270:
		if _sent.size() == 6:
			break
		await physics_frame
	_tap(1, fire, false)
	await u.frames(54)
	u.check(_indices == [0, 1, 2, 0, 1, 2] and _fills == 1, label + " one refill")
	u.check(_blocked_reports == 0, label + " no completion halo during a fresh report")
	u.check(_continuing == [false, true, true, false, true, true], label + " fresh onset")
	u.check(_poses == _sent and _confirmations.size() == 6, label + " six immediate poses")
	u.check(_hits == (6 if hit else 0), label + " real contacts")
	if hit and not quiet:
		u.check(not _confirmations.is_empty() and _confirmations.min() > 0.2, "six squeezes")
		u.check(_clamps.size() == 6 and _clamps.min() > 0.45 and _clamps.max() <= 1.0, "six marks")
	else:
		u.check(_peak == 0.0, label + " no extra squeeze")
		u.check(_clamps.size() == 6 and _clamps.max() == 0.0, label + " still badge")
	u.check(_plate.get_shader_parameter(&"clasp") == 0.0, label + " released badge")
	var rest: float = _arm.elbow_drop_degrees
	u.check(
			_before >= 0.50 * rest
			and _after >= 0.70 * rest
			and absf(_after - _before) <= 0.40 * rest,
			label + " support arm returns before the fresh report"
	)
	u.check(
			_arm.action == &"ready"
			and _arm._fire == 0.0
			and _arm._confirmation == 0.0
			and player.view_model._kick_pos.length() < 0.0001,
			label + " settled after lift"
	)
	u.data[label] = {
		"elbow_degrees": [_before, _after],
		"first_age": _age,
		"second_confirmation": _second,
		"poses": _poses.duplicate(),
		"confirmations": _confirmations.duplicate(),
		"clamps": _clamps.duplicate(),
	}
	print("CARRIAGE ", label, " ", JSON.stringify(u.data[label]))


func _rate_change() -> void:
	# The frame already in flight belongs to the old rate, even if the
	# accepted input and a time effect share a physics tick.
	var age: float = _age
	var second: float = _second
	await _prepare(true, false)
	_slow = true
	_press(&"fire")
	await u.frames(44)
	_slow = false
	u.check(_sent.size() == 1 and _hits == 1 and age > 0.0 and second > 0.0, "rate comparison")
	u.check(is_equal_approx(_age, age) and is_equal_approx(_second, second), "same opening clock")
	u.data["slow"] = [_age, _second]


func _still_catch() -> void:
	for key: StringName in [&"flash_strength", &"camera_strength"]:
		await _prepare(true, false)
		game.settings.set_value(key, 0.0)
		_press(&"fire")
		await u.frames(32)
		u.check(_hits == 1 and _peak > 0.2 and _clamps == [0.0], "still badge with zero " + key)


func _resume_detail() -> void:
	await _prepare(true, true)
	_press(&"fire")
	await u.frames(5)
	game.pause()
	await u.frames(12)
	u.check(game.is_paused() and _arm._fire > 0.0, "paused inside a reduced shot")
	game.settings.set_value(&"impact_detail", true)
	game.resume()
	await u.frames(48)
	u.check(_sent.size() == 1 and _hits == 1, "one shot across pause")
	u.check(_bend < 0.12 and _peak == 0.0, "no late hinge or confirmation after changing detail")
	u.data["resumed"] = [_bend, _peak]


func _rested_refill() -> void:
	await _prepare(false, false)
	_press(&"reload")
	await u.frames(8)
	var ring: Control = game.hud.reload_ring
	u.check(_kit.reloading and ring.visible and ring.is_active(), "progress visible during refill")
	for i: int in 180:
		await physics_frame
		if _fills > 0:
			break
	u.check(_fills == 1 and ring.visible and not ring.is_active(), "idle completion still visible")
	_press(&"fire")
	await u.frames(4)
	u.check(_sent.size() == 1 and _blocked_reports == 0 and not ring.visible, "clear first shot")
