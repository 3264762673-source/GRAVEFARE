extends "res://tests/induction/field_phone.gd"
## Through the live Execute button, verify that field comfort settings scale
## only the eye excursion and preserve the performance, target and recovery.

var _finished_count: int = 0
var _killed_count: int = 0
var _reference_ticks: int
var _reference_yaw: float
var _reference_tilt: float


func _run() -> void:
	await _enter_phone()
	game.settings.can_save = false
	mission.set_physics_process(false)
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	events.execution_started.connect(func(_victim: Node3D) -> void: _executions += 1)
	events.execution_finished.connect(func(_victim: Node3D) -> void: _finished_count += 1)
	events.enemy_killed.connect(func(_victim: Node3D, _info: RefCounted) -> void: _killed_count += 1)
	var original: float = game.settings.camera_strength
	u.check(is_equal_approx(original, 1.0), "clean game default camera strength")
	u.check(player.field_mode and player.camera.current and not film.active, "Belfry eye")
	await _measure_eye("default", original)
	await _measure_eye("quiet", 0.0)
	await _measure_eye("half", 0.5)
	await _measure_eye("full", 1.0)
	await _measure_eye("mute_during_hold", 1.0, true)
	game.settings.set_value(&"camera_strength", original)
	u.check(_executions == 5 and _finished_count == 5 and _killed_count == 5, "five single results")
	u.check(_shots == 0 and is_equal_approx(Engine.time_scale, 1.0), "no shot or residual slowdown")
	print("STEADY_EYE ", JSON.stringify(u.data))
	game.open_main_menu()
	await u.frames(5)
	u.finish("STEADY_EYE_RESULT")


func _measure_eye(label: String, strength: float, mute: bool = false) -> void:
	if label != "default":
		game.settings.set_value(&"camera_strength", strength)
	u.check(is_equal_approx(player._camera_strength(), strength), label + " live slider")
	var victim: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 1.85, &"xeno", &"gallery", false
	)
	victim.stagger_for(6.0)
	_face(victim.aim_point())
	# Give both axes some error. Only horizontal target tracking should
	# remain with the slider at zero.
	player.rotation.y += deg_to_rad(6.0)
	player.pitch += deg_to_rad(5.0)
	player.head.rotation.x = player.pitch
	await u.frames(8)
	u.check(pad._execute and player.weapons.fire_execution_target() == victim, label + " offered")
	var yaw: float = player.rotation.y
	var pitch: float = player.pitch
	var rounds: int = player.weapons.rounds()
	var before: int = _finished_count
	var ticks: int = 0
	var depth: float = 0.0
	var tilt: float = 0.0
	var residual: float = 0.0
	var muted: bool = false
	var clamped: bool = false
	var motion: Node = player.view_model.hands.get_node("Model/Skeleton3D/Performance")
	_press(&"fire")
	for frame in 96:
		await physics_frame
		if not player.locked:
			if ticks > 0:
				break
			continue
		ticks += 1
		clamped = clamped or motion.action == &"clamp"
		var shift: float = -player.head.position.z
		var angle: float = absf(angle_difference(pitch, player.head.rotation.x))
		depth = maxf(depth, shift)
		tilt = maxf(tilt, angle)
		if muted:
			residual = maxf(residual, maxf(absf(shift), angle))
		if mute and not muted and shift > 0.599:
			game.settings.set_value(&"camera_strength", 0.0)
			muted = true
	var turn: float = absf(angle_difference(yaw, player.rotation.y))
	u.check(ticks > 0 and not player.locked and clamped, label + " complete hand sequence")
	u.check(_finished_count == before + 1 and player.weapons.rounds() == rounds, label + " single finish")
	u.check(is_equal_approx(player._execution_total, 0.8), label + " original duration")
	u.check(absf(depth - 0.6 * strength) < 0.0001, label + " peak eye excursion")
	u.check(turn > deg_to_rad(4.0), label + " still tracks")
	u.check(
			is_zero_approx(player.head.position.z) and is_zero_approx(player._execution_head_offset)
			and is_equal_approx(player.head.rotation.x, pitch) and is_equal_approx(player.pitch, pitch),
			label + " clean return"
	)
	if label == "default":
		_reference_ticks = ticks
		_reference_tilt = tilt
		_reference_yaw = turn
		u.check(tilt > 0.01, "default tilt exercised")
	else:
		u.check(ticks == _reference_ticks, label + " same unlock tick")
		u.check(absf(_reference_yaw - turn) < 0.001, label + " same heading")
	if mute:
		u.check(muted and residual < 0.0001, "mute removes approach on the very next tick")
	elif strength == 0.0:
		u.check(tilt < 0.0001, "quiet pitch")
	elif strength == 0.5:
		u.check(tilt > 0.001 and tilt < _reference_tilt, "intermediate pitch")
	u.data[label] = {
		"ticks": ticks,
		"peak_m": depth,
		"tilt_deg": rad_to_deg(tilt),
		"turn_deg": rad_to_deg(turn),
		"residual": residual,
	}
	await u.frames(30)
