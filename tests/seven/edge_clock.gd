extends "res://tests/seven/weight.gd"
## The actual field hands, in a controlled order where the skeleton updates
## before the effects node. The route test covers normal game scheduling.
## Run with --fixed-fps 15, 24, 30, 60, 90 or 120. No live save is needed.

const REPORT: String = "FIELD_EDGE_CLOCK_RESULT"

var _vfx: Node3D
var _ink: MeshInstance3D
var _light: OmniLight3D
var _discharges: int = 0


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/edge/clock")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	root.size = Vector2i(844, 390)
	# Allow the startup physics accumulator to settle at the requested cadence.
	for frame in 48:
		await process_frame
	_dt = root.get_process_delta_time()
	_u.data["step"] = _dt
	var stage: Node3D = load("res://tests/seven/weight_rig.tscn").instantiate()
	_settings = stage.get_node("GameSettings")
	_settings.path = "user://seven_isolated_edge.cfg"
	root.add_child(stage)
	_settings.impact_detail = true
	_settings.flash_strength = 1.0
	_events = root.get_node("CombatEvents")
	_player = stage.get_node("TestPlayer")
	_player.set_input_owner(&"script")
	_player.set_physics_process(false)
	_player.field_mode = true
	_player.defence_enabled = true
	_view = _player.view_model
	_camera = _player.camera
	_feedback = stage.get_node("FeedbackDirector")
	_feedback.camera = _camera
	_system = _player.weapons
	_system.set_physics_process(false)
	_view.set_process(false)
	_camera.set_process(false)
	_feedback.set_process(false)
	_view.set_hands(load("res://assets/models/FieldGauntlet/V2-ARMS-Field.tscn"))
	_system.loadout.clear()
	for path: String in ["chainsword", "bolter", "heavy_minigun"]:
		_system.loadout.append(load("res://game/v2/weapons/%s.tres" % path))
	_system.start_slot = 2
	_system.reset_loadout()
	_view.reset_pose()
	_rig = _view.hands.get_node("Model/Skeleton3D")
	_motion = _rig.get_node("Performance")
	_view.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_rig.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_motion.modification_processed.connect(_observe)
	var scene: PackedScene = load("res://effects/seven_edge/FieldEdge.tscn")
	_vfx = scene.instantiate()
	_vfx.player_path = ^"../TestPlayer"
	stage.add_child(_vfx)
	_ink = _vfx.get_node("Ribbon")
	_light = _vfx.get_node("Return")
	var other: Node3D = scene.instantiate()
	other.player_path = ^"../TestPlayer"
	stage.add_child(other)
	_u.check(_vfx._hot != other._hot and _ink._ink != other._ink._ink, "distinct materials")
	other.queue_free()
	_events.weapon_fired.connect(_released)
	await _rest()
	_u.check(_motion.rig_valid() and _vfx._live(), "live hands")
	_u.check(_ink.mesh.get_mesh_arrays()[0].size() == 32, "fixed strip vertex budget")
	_u.check(_light.light_cull_mask == 2 and not _light.shadow_enabled, "view light only")
	await _curve(false)
	await _draw(&"heavy_minigun")
	await _curve(true)
	await _flash_controls()
	await _draw(&"chainsword")
	await _stroke(false, false)
	await _stroke(true, false)
	await _stroke(false, true)
	await _interrupt()
	_u.finish(REPORT)


func _released(id: StringName, origin: Transform3D) -> void:
	_discharges += 1
	var marker: Node3D = _view.weapon_model.get_node("Muzzle")
	_u.check(marker.global_position.is_equal_approx(origin.origin), "actual emitting socket")
	_vfx.discharge(id, marker)


func _curve(heavy: bool) -> void:
	_view.set_spin(0.8)
	await _advance(0.13)
	_u.check(not _vfx._core.visible and _light.light_energy == 0.0, "no advance cue")
	_view.set_spin(0.0)
	var before: int = _system.rounds()
	var signal_count: int = _discharges
	_system._cooldown = 0.0
	_system._try_fire()
	var id: StringName = _system.current.id
	var serial: int = _vfx._serial
	var expected: float = _vfx.heavy_warmth if heavy else _vfx.warmth
	var tail: float = _vfx.heavy_return_seconds if heavy else _vfx.return_seconds
	var core: float = _vfx.heavy_core_seconds if heavy else _vfx.core_seconds
	_u.check(
			_system.rounds() == before - 1 and _discharges == signal_count + 1,
			"one accepted report"
	)
	_vfx.discharge(id, _view.weapon_model.get_node("Muzzle"))
	_u.check(_vfx._serial == serial, "same draw refresh cannot restart or amplify")
	var knots: Array[float] = []
	for frame in ceili(0.15 / _dt):
		await _tick()
		var t: float = frame * _dt
		var gain: float = maxf(0.0, 1.0 - t / tail)
		_u.check(absf(_light.light_energy - expected * gain * gain) < 0.0002, "time envelope")
		_u.check(_vfx._core.visible == (t < core), "core interval")
		knots.append(_light.light_energy)
		if _vfx._core.visible:
			var marker: Node3D = _view.weapon_model.get_node("Muzzle")
			_u.check(
					_vfx._core.global_position.distance_to(marker.global_position) < 0.0001,
					"socket follow"
			)
	_u.check(not _vfx.is_processing() and not _light.visible, "envelope retires")
	_u.data[String(id)] = knots


func _flash_controls() -> void:
	var anchor: Node3D = _view.weapon_model.get_node("Muzzle")
	var id: StringName = _system.current.id
	_vfx.discharge(id, anchor)
	_vfx.set_process(false)
	await _tick()
	# The next interval is normal, the measured interval was slowed.
	_vfx._prior_scale = 0.2
	_vfx._process(0.003)
	_u.check(is_equal_approx(_vfx._age, 0.015), "use preceding interval rate")
	await _tick()
	_vfx._process(0.121)
	_u.check(not _light.visible and not _vfx._core.visible, "hitch skips missed peak")
	_settings.flash_strength = 0.25
	_vfx.discharge(id, anchor)
	_u.check(is_equal_approx(_light.light_energy, _vfx.heavy_warmth * 0.25), "quarter peak")
	_settings.flash_strength = 0.125
	_settings.changed.emit(&"flash_strength")
	_u.check(is_equal_approx(_light.light_energy, _vfx.heavy_warmth * 0.125), "live reduction")
	_settings.flash_strength = 1.0
	_settings.changed.emit(&"flash_strength")
	_u.check(
			is_equal_approx(_light.light_energy, _vfx.heavy_warmth * 0.125)
			and is_equal_approx(_vfx._hot.get_shader_parameter(&"strength"), 0.125),
			"raising the limit cannot restore the current flash"
	)
	_settings.flash_strength = 0.0
	_settings.changed.emit(&"flash_strength")
	_u.check(not _light.visible and not _vfx._core.visible, "zero while active")
	_vfx.discharge(id, anchor)
	_u.check(not _light.visible and not _vfx._core.visible, "zero before release")
	_settings.flash_strength = 1.0
	_vfx.bounce_enabled = false
	_vfx.discharge(id, anchor)
	_u.check(not _light.visible and _vfx._core.visible, "distinct core without added light")
	paused = true
	_u.check(not _vfx._core.visible, "no stale core at pause")
	paused = false
	_vfx.bounce_enabled = true
	_vfx.discharge(id, anchor)
	_events.weapon_switched.emit(id)
	_u.check(not _vfx._core.visible and not _light.visible, "instant reset on equipment change")


func _stroke(confirmed: bool, interrupt: bool) -> void:
	_system._melee_cooldown = 0.0
	_system.start_swing(_system.current)
	var last: float = -1.0
	var end: float = -1.0
	var count: int = 0
	var peak: float = 0.0
	var error: float = 0.0
	var cancelled: bool = false
	var contact: bool = false
	for frame in ceili(0.48 / _dt):
		var t: float = (frame + 1) * _dt
		if _system.swinging:
			_system._update_swing(_dt)
		if not cancelled and not contact and confirmed and _system._swing_hit_done:
			_hit(2)
			contact = true
		await _tick()
		if _ink.count > 0:
			var limit: int = ceili(_ink.lifetime / _dt) + 1
			_u.check(_ink.count <= limit, "expired strip sectors collapse")
			var from: Vector4 = _ink.knots[_ink.newest * 2]
			var to: Vector4 = _ink.knots[_ink.newest * 2 + 1]
			if absf(_ink.elapsed - from.w) < 0.00001:
				_u.check(not cancelled, "no new pair after interruption")
				_u.check(t >= 0.06 and t <= 0.25, "no lift or recovery trail")
				var reach: Vector3 = _tip * _view.scale
				var hinge: Vector3 = _edge * _view.scale
				error = maxf(error, reach.distance_to(Vector3(to.x, to.y, to.z)))
				error = maxf(error, hinge.distance_to(Vector3(from.x, from.y, from.z)))
				if not contact:
					_u.check(is_equal_approx(to.w, _ink.drift_gain), "no early result")
				peak = maxf(peak, to.w)
				last = t
				count += 1
			if interrupt and _ink.visible and not cancelled:
				_system._cancel_swing()
				cancelled = true
		elif last > 0.0 and end < 0.0:
			end = t
	_u.check(error < 0.0001, "edge and tip agree with final wrist")
	_u.check(count >= 2 and last > 0.0 and end > 0.0, "visible stroke")
	_u.check(
			is_equal_approx(peak, _ink.contact_gain if confirmed else _ink.drift_gain),
			"earned gain"
	)
	_u.check(
			end - last >= _ink.lifetime - 0.0001 and end - last < _ink.lifetime + _dt + 0.0001,
			"tail in seconds"
	)
	_u.check(not _ink.visible and not _vfx.is_processing(), "stroke retires")
	_sweeps.append({ "pairs": count, "error": error, "tail": end - last, "peak": peak })
	_u.data["sweeps"] = _sweeps


func _interrupt() -> void:
	for mode: String in ["pause", "switch", "zero", "focus"]:
		_settings.flash_strength = 1.0
		_system._melee_cooldown = 0.0
		_system.start_swing(_system.current)
		for frame in ceili(0.16 / _dt):
			_system._update_swing(_dt)
			await _tick()
		_u.check(_ink.visible, "populated strip before " + mode)
		match mode:
			"pause":
				paused = true
				paused = false
			"switch":
				_events.weapon_switched.emit(&"bolter")
			"zero":
				_settings.flash_strength = 0.0
				_settings.changed.emit(&"flash_strength")
			"focus":
				_vfx.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		_u.check(not _ink.visible and _ink.count == 0, "hard cut on " + mode)
		_system._cancel_swing()
		await _rest()
	_settings.flash_strength = 1.0
