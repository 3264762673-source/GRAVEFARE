extends "res://tests/induction/field_phone.gd"
## Repeatable single-camera rehearsal in the production hall. The fixture owns
## staging, the left rear hit and touch packets. Game systems still resolve
## contacts, ammo, the throw and the actual animation on every display frame.

var _caster: Node
var _rig: Skeleton3D
var _bone: int
var _pending: Dictionary = {}
var _previous: Transform3D
var _epoch: int
var _tick: int
var _times: Array[Dictionary] = []
var _stage_marks: Array[Dictionary] = []
var _draw_samples: Array[float] = []
var _last_us: int
var _recording: bool
var _take_no: int
var _log: FileAccess
var _first: int
var _last: int
var _shots_taken: int
var _contacts: int
var _sweeps: int
var _pings: int
var _breaks: int
var _peak: float
var _wrist_contacts: int
var _armored_hits: int
var _prior: bool
var _no_camera: bool
var _active: bool
var _weak: Node3D
var _armored: Node3D
var _crowd: Array[Node3D] = []
var _place: String
var _rate: int
var _legacy_tier: StringName
var _flank_axis: Vector3
var _fracture_at: int = 345
var _turn_at: int = 324
var _bearing_samples: Array[float] = []
var _yaw_on_hit: float
var _yaw_on_release: float
var _turn_deg: float
var _drift_deg: float


func _run() -> void:
	await _enter_phone()
	_prior = _arg("before", "off") == "on"
	_no_camera = _arg("camera", "on") == "off"
	_place = _arg("place", "carpet")
	# Move one fixture cue at a time without changing the charge clock,
	# number of drag packets, thumb travel or loading new test scenes.
	_fracture_at = 345 + clampi(int(_arg("fracture_offset", "0")), -20, 20)
	_turn_at = 324 + clampi(int(_arg("turn_offset", "0")), -8, 7)
	_caster = game.get_node_or_null("RelayCast")
	u.check((_caster == null) == _prior, "test runs against the requested revision")
	mission.set_physics_process(false)
	mission.set_process(false)
	pad.force_visible = true
	pad.safe_insets_override = Vector4.ZERO
	pad.refresh_layout()
	_legacy_tier = game.settings.quality
	game.graphics.apply(StringName(_arg("tier", "high")))
	var strength: float = game.settings.camera_strength
	game.settings.camera_strength = 0.0 if _no_camera else 1.0
	game.settings.changed.emit(&"camera_strength")
	u.check(
			is_equal_approx(game.feedback.camera_strength, game.settings.camera_strength),
			"camera option applied"
	)
	if _caster != null:
		game.settings.flash_strength = float(_arg("flash", "1"))
		game.settings.vibration = false
		game.settings.impact_detail = _arg("detail", "on") == "on"
		_caster.scanned.connect(_scan)
		if _arg("trace", "off") == "on":
			pad._grip.trace = true
	var bus: Node = root.get_node("CombatEvents")
	bus.weapon_fired.connect(_fired)
	bus.hit_landed.connect(_hit)
	bus.melee_swung.connect(_swung)
	bus.player_damaged.connect(_loss)
	_rig = player.view_model.hands.get_node("Model/Skeleton3D")
	_bone = _rig.find_bone(&"hand_r")
	u.check(_bone >= 0, "original field hand")
	_rig.skeleton_updated.connect(_pose_written)
	RenderingServer.frame_post_draw.connect(_present)
	_log = FileAccess.open(u.out_dir.path_join("rounds.jsonl"), FileAccess.WRITE)
	_epoch = Time.get_ticks_usec()
	var seconds: int = clampi(int(_arg("seconds", "0")), 0, 2400)
	var rounds: int = clampi(int(_arg("rounds", "1")), 1, 240)
	_rate = Engine.max_fps
	while _take_no < rounds or Time.get_ticks_usec() - _epoch < seconds * 1000000:
		_take_no += 1
		await _setup_take()
		await _take()
		_finish_take()
		if not u.failures.is_empty() or FileAccess.file_exists(u.out_dir.path_join("stop")):
			break
	u.data["seconds"] = (Time.get_ticks_usec() - _epoch) * 0.000001
	u.data["loops"] = _take_no
	u.data["device"] = RenderingServer.get_video_adapter_name()
	u.data["limit"] = _rate
	u.data["camera"] = not _no_camera
	u.data["before"] = _prior
	u.data["tier"] = _arg("tier", "high")
	u.data["zone"] = _place
	u.data["start"] = _first
	u.data["last"] = _last
	u.data["timing"] = _times
	u.data["zones"] = _stage_marks
	if _caster != null:
		u.data["contacts"] = _caster.ledger.snapshot()
	_log.close()
	RenderingServer.frame_post_draw.disconnect(_present)
	_rig.skeleton_updated.disconnect(_pose_written)
	game.settings.camera_strength = strength
	game.settings.changed.emit(&"camera_strength")
	game.graphics.apply(_legacy_tier)
	game.open_main_menu()
	await u.frames(4)
	u.finish("SPANWATCH_RIDE_RESULT")


func _setup_take() -> void:
	_active = false
	for actor: Node in get_nodes_in_group(&"enemy"):
		if is_instance_valid(actor):
			actor.queue_free()
	_crowd.clear()
	await u.frames(4)
	var start := Vector3(30.0, 0.05, 40.0)
	if _place == "relay":
		start = Vector3(30.0, 0.05, 19.4)
	elif _place == "glass":
		start = Vector3(24.0, 0.05, 39.0)
	player.respawn(Transform3D(Basis.IDENTITY, start))
	player.set_input_owner(&"touch")
	game.feedback.reset()
	var center: Vector3 = start + Vector3(0.22, 0.0, -7.8)
	_armored = mission._spawn_enemy(center, &"elite", &"test", false)
	_armored.set_physics_process(false)
	_weak = mission._spawn_enemy(start + Vector3(-4.1, 0.0, 0.25), &"xeno", &"test", false)
	_weak.set_physics_process(false)
	await u.frames(40)
	_face(_armored.aim_point())
	await u.frames(4)
	_shots_taken = 0
	_contacts = 0
	_wrist_contacts = 0
	_armored_hits = 0
	_sweeps = 0
	_pings = 0
	_breaks = 0
	_peak = 0.0
	_flank_axis = Vector3.ZERO
	_bearing_samples.clear()
	_times.clear()
	_stage_marks.clear()
	_draw_samples.clear()
	_pending.clear()
	_last_us = 0
	_active = true


func _take() -> void:
	_tick = 0
	_first = Engine.get_frames_drawn()
	_recording = true
	_mark("in")
	var stick: Vector2 = pad._resting_stick_center()
	var gun: Vector2 = _point(&"fire")
	var blade: Vector2 = _point(&"melee")
	var relay: Vector2 = _point(&"throw") if not _prior else Vector2.ZERO
	var free: Vector2 = pad.size * Vector2(0.525, 0.346)
	var down := Vector2(0, 0)
	var origin: Vector3 = player.global_position
	var press: int = 0
	for step: int in 598:
		_tick = step
		if step == _fracture_at:
			_mark("flank")
			var source: Vector3 = (
					_weak.global_position if is_instance_valid(_weak)
					else origin - Vector3.RIGHT
			)
			_yaw_on_hit = player.rotation.y
			_flank_axis = (source - player.global_position) * Vector3(1.0, 0.0, 1.0)
			_flank_axis = _flank_axis.normalized()
			player.take_damage(player.armor + 7.0, source, &"fixture_left")
		match step:
			6:
				_tap(0, stick, true)
				_drag(0, stick - Vector2(15, 62), Vector2(-15, -62))
			16:
				_mark("burst")
				_clock_press(&"bolter")
				_tap(1, gun, true)
			33:
				_drag(0, stick + Vector2(38, 0), Vector2(53, 62))
			41:
				_tap(1, gun + Vector2(23, 0), false)
			49:
				_tap(0, stick + Vector2(38, 0), false)
				u.check(player.global_position.distance_to(origin) > 0.15, "left thumb moved")
			65, 81, 97:
				if step == 65:
					_mark("retap")
				_clock_press(&"bolter")
				_tap(1, gun, true)
			68, 84, 100:
				_tap(1, gun, false)
			110:
				_mark("approach")
				_wave()
			144:
				_mark("sweep")
				_clock_press(&"melee")
				_tap(2, blade, true)
			152:
				_tap(2, blade - Vector2(16, 0), false)
			183:
				_tap(1, gun, true)
			212:
				_tap(1, gun, false)
			224:
				_mark("preview")
				if not _prior:
					_tap(3, relay, true)
				else:
					_tap(3, free, true)
			270:
				_mark("release")
				_tap(3, (free if _prior else relay) + down, false)
			279:
				_mark("dial")
				_press(&"swap")
			314:
				_mark("follow")
				_tap(4, free, true)
			383:
				_tap(4, free + Vector2(-260, -25), false)
				_yaw_on_release = player.rotation.y
				_turn_deg = rad_to_deg(angle_difference(_yaw_on_hit, _yaw_on_release))
			396:
				_drift_deg = rad_to_deg(angle_difference(_yaw_on_release, player.rotation.y))
				_mark("return")
				_clock_press(&"rail")
				_tap(5, gun, true)
			402:
				_tap(5, gun, false)
			440:
				_mark("heavy")
				_press(&"swap")
			468:
				_tap(6, free, true)
			496:
				_tap(6, free + Vector2(246, 0), false)
			505:
				_mark("last")
				_clock_press(&"melee")
				_tap(7, blade, true)
			514:
				_tap(7, blade, false)
			554:
				_press(&"swap")
		if step >= 17 and step < 40:
			_drag(1, gun + Vector2(step - 16, 0), Vector2(1, 0))
		if step >= 145 and step < 152:
			_drag(2, blade - Vector2((step - 144) * 2.0, 0), Vector2(-2, 0))
		if step >= 226 and step < 253:
			var aim := Vector2(0.4, 1.85)
			down += aim
			_drag(3, (free if _prior else relay) + down, aim)
		if step == _turn_at:
			_mark("pan")
		if step >= _turn_at and step < _turn_at + 52:
			press += 1
			_drag(4, free + Vector2(-5.0, -0.48) * press, Vector2(-5, -0.48))
		if step >= 469 and step < 496:
			_drag(6, free + Vector2(9.1, 0) * (step - 468), Vector2(9.1, 0))
		await physics_frame
	_last = Engine.get_frames_drawn()
	_mark("out")
	_recording = false
	_active = false


func _wave() -> void:
	for i: int in 6:
		var a: float = deg_to_rad(-41.0 + 16.4 * i)
		var v := Vector3(sin(a), 0, -cos(a))
		var where: Vector3 = player.global_position + player.global_basis * v * (3.5 + 0.11 * i)
		var foe: Node3D = mission._spawn_enemy(where, &"xeno", &"test", true)
		_crowd.append(foe)


func _finish_take() -> void:
	u.check(player.alive, "survived")
	u.check(_shots_taken >= 4 and _sweeps > 0 and _contacts > 0, "live fire and sweep")
	if not _prior:
		u.check(_breaks == 1 and _pings == 1, "one scan and one plate fracture")
		u.check(_peak <= (0.0001 if _no_camera else 0.60001), "lens envelope")
	var row: Dictionary = {
		"index": _take_no,
		"elapsed": (Time.get_ticks_usec() - _epoch) * 0.000001,
		"peak": _peak,
		"turn": _turn_deg,
		"drift": _drift_deg,
		"bearing": _bearing_samples,
		"shots": _shots_taken,
		"contacts": _contacts,
		"blade_hits": _wrist_contacts,
		"armor_hits": _armored_hits,
		"sweeps": _sweeps,
		"lamps": _pings,
		"broken": _breaks,
		"timing": _times,
		"markers": _stage_marks,
		"gaps": _draw_samples,
		"memory": OS.get_static_memory_usage(),
		"nodes": get_node_count(),
		"orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
	}
	_log.store_line(JSON.stringify(row))
	_log.flush()
	print(
			"SPANWATCH_ROUND ",
			_take_no,
			" ",
			_shots_taken,
			" ",
			_contacts,
			" ",
			_sweeps,
			" ",
			_pings,
			" ",
			_breaks,
			" ",
			_draw_samples.size()
	)


func _mark(name_id: String) -> void:
	_stage_marks.append(
			{
				"what": name_id,
				"tick": _tick,
				"frame": Engine.get_frames_drawn(),
				"sample": _draw_samples.size(),
			}
	)


func _fired(id: StringName, _muzzle: Transform3D) -> void:
	if not _active:
		return
	_shots_taken += 1
	_logic(id)


func _swung(_id: StringName) -> void:
	if _active:
		_sweeps += 1
		_logic(&"melee")


func _hit(info: RefCounted) -> void:
	if _active and info.attacker == player:
		_contacts += 1
		if info.target == _armored:
			_armored_hits += 1
		if info.is_melee:
			_wrist_contacts += 1
			_mark("contact")


func _scan(_at: Vector3, _actors: Array[Node3D]) -> void:
	if _active:
		_pings += 1
		_mark("pulse")


func _loss(_amount: float, _from: Vector3, _id: StringName) -> void:
	if _active and not _prior and player.shell_broken:
		_breaks += 1
		_mark("fracture")


func _clock_press(id: StringName) -> void:
	if not _pending.is_empty():
		_times.append(_pending)
	_pending = { "kind": id, "input": Time.get_ticks_usec(), "tick": _tick }


func _logic(id: StringName) -> void:
	if _pending.is_empty() or _pending.kind != id or _pending.has("logic"):
		return
	_pending["logic"] = Time.get_ticks_usec()
	_previous = _rig.get_bone_global_pose(_bone)


func _pose_written() -> void:
	if not _pending.has("logic") or _pending.has("pose"):
		return
	if not _previous.is_equal_approx(_rig.get_bone_global_pose(_bone)):
		_pending["pose"] = Time.get_ticks_usec()


func _present() -> void:
	if not _recording:
		return
	var now: int = Time.get_ticks_usec()
	if _last_us > 0:
		_draw_samples.append(snappedf((now - _last_us) * 0.001, 0.001))
	_last_us = now
	var view: Vector3 = player.camera.rotation
	_peak = maxf(_peak, rad_to_deg(Vector2(view.x, view.y).length()))
	if not _prior and _tick >= _fracture_at and _tick < _turn_at + 52:
		for cue: Dictionary in game.hud._arcs:
			if _flank_axis.dot(cue.dir) > 0.999:
				var backward: Vector3 = player.camera.global_basis.z
				var heading: Vector2 = Vector2(backward.x, backward.z).normalized()
				var source := Vector2(_flank_axis.x, _flank_axis.z)
				_bearing_samples.append(
						rad_to_deg(atan2(heading.dot(source), source.cross(heading)))
				)
				break
	if _pending.has("pose"):
		_pending["post_draw"] = now
		_times.append(_pending)
		_pending = {}
