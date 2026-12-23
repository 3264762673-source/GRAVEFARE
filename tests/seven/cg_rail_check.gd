extends "res://tests/seven/dawn_route.gd"
## Isolated editor fixture following the existing Dawn traversal. Exercise
## actual checkpoint and boarding logic. End before the chapter reward.

var _reports: int = 0
var _last_key: String = ""
var _motion: Node3D
var _cart: Node3D


func _run() -> void:
	if not OS.has_feature("editor") or not OS.is_debug_build():
		push_error("CG rail check is a local editor fixture only")
		quit(2)
		return
	await super._run()


func _leave() -> void:
	_cart = level.get_node("Track/Cart")
	_motion = _cart.get_node("SeatRail/RailReply")
	u.data["fixture"] = "editor-only Dawn test, no entitlement or completion"
	u.check(not game.settings.can_save, "file writes disabled")
	u.check(_motion.find_children("*", "Camera3D", true, false).is_empty(), "no rail camera")
	u.check(_motion.find_children("*", "Skeleton3D", true, false).is_empty(), "no duplicate arm")
	u.check(is_equal_approx(mission.board_hold, 2.35), "original boarding hold")
	await _walk(10, -8.5)
	await _walk(9.3, -3.5)
	await _walk(0, -3.7)
	await _walk(0, -7.02)
	if not u.failures.is_empty():
		return
	await u.frames(24)
	u.check(mission.board_time > 0.0 and _motion.clock_s < 0.0, "no early reply")
	await _walk(0, -5.88)
	u.check(not mission.departed and mission.board_time == 0.0, "cancel boarding")
	u.check(
			_motion.clock_s < 0.0 and _motion.water.visible_instance_count == 0,
			"dry rail on cancel"
	)
	await _board()
	if not u.failures.is_empty():
		return
	await _respawn()
	u.check(not mission.departed and _motion.clock_s < 0.0, "checkpoint restores the rail")
	u.check(
			_motion.warmth == 0.0 and _motion.water.visible_instance_count == 0,
			"reset presentation"
	)
	u.check(saves == [&"core", &"bridge"], "no new save point")
	_last_key = ""
	await _walk(10, -8.5)
	await _walk(9.3, -3.5)
	await _walk(0, -3.7)
	await _board()
	u.check(_reports == 2 and completions == 0, "one reply per departure including replay")


func _board() -> void:
	await _walk(0, -7.02)
	if not u.failures.is_empty():
		return
	var before: int = _reports
	var knock: AudioStreamPlayer = film.get_node("Rail/Knock")
	var initial: float = _cart.progress_m
	for tick: int in 190:
		if mission.departed:
			break
		u.check(_motion.clock_s < 0.0 and not knock.playing, "silent hold %d" % tick)
		await physics_frame
	u.check(mission.departed and mission.board_time >= 2.35, "boarded via live hold")
	if not mission.departed:
		return
	u.check(
			knock.playing and knock.stream.resource_path == "res://audio/field_takes/reply.wav",
			"original reply"
	)
	var local: Vector3 = _cart.to_local(_motion.global_position)
	var warm: float = 0.0
	var bursts: int = 0
	var wet: bool = false
	var yaw: float = player.rotation.y
	for tick: int in 145:
		var key: String = film.transmission.current_key()
		if key == "field.taps" and key != _last_key:
			_reports += 1
		_last_key = key
		if tick == 9:
			var at: float = _motion.clock_s
			paused = true
			for step: int in 3:
				await process_frame
			u.check(_motion.clock_s == at, "no effect advance on pause")
			paused = false
		if tick == 15:
			intent.look = Vector2(0.03, 0)
		u.check(
				not film.active and not player.locked and root.get_camera_3d() == player.camera,
				"control %d" % tick
		)
		u.check(_motion.warmth >= warm and _motion.warmth <= 1.0, "no lamp flashes %d" % tick)
		warm = _motion.warmth
		var spray: bool = _motion.water.visible_instance_count > 0
		if spray and not wet:
			bursts += 1
		wet = spray
		u.check(
				_cart.to_local(_motion.global_position).distance_to(local) < 0.0001,
				"fixed rail %d" % tick
		)
		await physics_frame
	u.check(absf(player.rotation.y - yaw) > 0.0001, "continued aim input")
	u.check(_motion.clock_s == 1.9 and not _motion.is_processing(), "retire at original endpoint")
	u.check(bursts == 2 and not wet, "exactly two brief sprays")
	u.check(_cart.progress_m > initial + 4.0 and mission.is_aboard(), "rider and platform move")
	u.check(_reports == before + 1, "one live field.taps")
	u.data["ride_%d" % _reports] = [_cart.progress_m - initial, bursts, warm]


func _end() -> void:
	u.data["reports"] = _reports
	u.data["checkpoints"] = saves
	game.open_main_menu()
	for i: int in 6:
		await process_frame
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("CG_RAIL_RESULT")
