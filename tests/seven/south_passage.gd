extends "res://tests/seven/echo_calibration.gd"
## Chapter 1 entrance. Only the film camera is sampled. No player positioning,
## encounter overrides or scripted movement. Use -- input=touch or input=desktop.

const RESULT := "SOUTH_PASSAGE_RESULT"
const SPAWN := Vector3(30, 0, 60)
var _previous_pos: Vector3
var _max_step := 0.0
var _height_error := 0.0
var _wall_ticks := 0
var _air_ticks := 0
var _crossed := false


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/checks/south_passage")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 3200:
			if not game.boot_loading():
				break
			await process_frame
		if game.boot_loading():
			u.check(false, "boot timed out")
			u.finish(RESULT)
			return
	_mobile = _arg("input", "touch") == "touch"
	pad = game.touch
	pad.force_visible = _mobile
	if _mobile:
		pad.safe_insets_override = Vector4(68, 0, 68, 24)
	var copy: Script = load("res://localization/game_text.gd")
	i18n.set_language(_arg("lang", "zh"))
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(
		_arg("width", "844" if _mobile else "1280").to_int(),
		_arg("height", "390" if _mobile else "720").to_int()
	)
	u.data["input"] = "touch" if _mobile else "desktop"
	u.data["stations"] = {}
	if await _opening():
		await _traverse()
	u.check(_crossed and u.data.stations.size() >= 4, "completed passage traversal")
	game.open_main_menu()
	await u.frames(5)
	u.finish(RESULT)


func _opening() -> bool:
	game.start_induction(1)
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	film = level.get_node("Orders")
	_lesson = film.get_node("HudLayer/Calibration")
	for frame in 360:
		if not is_instance_valid(film) or (not film.preparing and film.elapsed > 0.25):
			break
		await process_frame
	if not is_instance_valid(film) or not film.active or film.preparing:
		u.check(false, "opening unavailable")
		return false
	u.check(paused and _lesson.cue == &"", "opening holds controls before lesson")
	var lens: Camera3D = film.get_node("Camera")
	var eye: Camera3D = player.camera
	film._sample_timeline(59.72, false)
	var rear := lens.global_position
	var query := PhysicsRayQueryParameters3D.create(
			eye.global_position, rear + Vector3.BACK * 0.6, 1, [player.get_rid()])
	u.check(rear.z > SPAWN.z + 1.8 and rear.z < 62.5
			and player.get_world_3d().direct_space_state.intersect_ray(query).is_empty(),
			"rear stride and camera clearance")
	film._sample_timeline(film._duration - 0.001, false)
	u.check(lens.global_transform.is_equal_approx(eye.global_transform)
			and is_equal_approx(lens.fov, eye.fov), "last frame matches live camera")
	if _mobile:
		var skip: Vector2 = film.get_node("HudLayer/Film/Skip").get_global_rect().get_center()
		_tap(1, skip, true)
		_tap(1, skip, false)
	else:
		_key(KEY_T, true)
		_key(KEY_T, false)
	await u.frames(24)
	var live: bool = not paused and not film.active and root.get_camera_3d() == eye
	u.check(live and not game.desktop_input.blocked and pad.visible == _mobile, "skip hands back input")
	u.check(player.global_position.distance_to(SPAWN) < 0.12 and absf(player.rotation.y) < 0.01,
			"spawn facing down the passage")
	u.check(_lesson.cue == &"move" and _lesson.is_visible_in_tree(), "ECHO at the rear")
	return live


func _station(label: String) -> void:
	var track: MultiMeshInstance3D = film.get_node("RouteLights")
	var radar: Control = film.get_node("HudLayer/Minimap")
	var path: PackedVector3Array = track.trails[0]
	var foot: Vector3 = player.global_position
	var count: int = track.multimesh.visible_instance_count
	u.data.stations[label] = {"position": str(foot), "lights": count, "cue": String(_lesson.cue)}
	u.check(track.is_visible_in_tree() and count > 0 and path.size() > 1
			and path[0].distance_to(foot) < 1.8, "active walking trail " + label)
	u.check(radar.is_visible_in_tree() and radar._floor._origin.distance_to(foot) < 1.5,
			"minimap follows player " + label)
	if label == "rear":
		var deck_found := false
		var unit_box := AABB(-Vector3.ONE * 0.5, Vector3.ONE)
		for deck: Transform3D in radar._floor._decks:
			if unit_box.has_point(deck.affine_inverse() * Vector3(30, -0.01, 57)):
				deck_found = true
				break
		u.check(deck_found, "passage floor included in minimap")
		var mouth: Vector3 = mission.waypoints.get_node("GalleryMouth").global_position
		u.check(path.size() > 1 and _flat(path[-1]).distance_to(_flat(mouth)) < 1.0,
				"continuous navigation from rear to gallery")
	if DisplayServer.get_name() != "headless":
		var shot: String = await u.screenshot(label)
		u.check(FileAccess.file_exists(shot) and radar._pins[0].is_finite(), "rendered route " + label)


func _monitor_walk() -> void:
	var here: Vector3 = player.global_position
	_max_step = maxf(_max_step, _previous_pos.distance_to(here))
	_previous_pos = here
	_height_error = maxf(_height_error, absf(here.y))
	if player.is_on_wall():
		_wall_ticks += 1
	if not player.is_on_floor():
		_air_ticks += 1


func _hold(direction: Vector2, down: bool) -> void:
	if _mobile:
		var stick: Vector2 = pad._resting_stick_center()
		var stroke: Vector2 = direction * pad.stick_radius * 0.85
		if down:
			_tap(0, stick, true)
			_drag(0, stick + stroke, stroke)
		else:
			_tap(0, stick + stroke, false)
	else:
		_key(KEY_W if direction == Vector2.UP else KEY_A, down)


func _traverse() -> void:
	var health: float = player.health + player.armor
	await _station("rear")
	_previous_pos = player.global_position
	physics_frame.connect(_monitor_walk)
	_hold(Vector2.UP, true)
	for tick in 390:
		await physics_frame
		var z := player.global_position.z
		if z <= 55.0 and not u.data.stations.has("passage"):
			await _station("passage")
		elif z <= 49.0 and not u.data.stations.has("vestibule"):
			await _station("vestibule")
		elif z < 43.9:
			_crossed = true
			break
	_hold(Vector2.UP, false)
	await u.frames(14)
	physics_frame.disconnect(_monitor_walk)
	u.data["max_step_m"] = _max_step
	u.data["height_error_m"] = _height_error
	u.data["air_ticks"] = _air_ticks
	u.data["wall_ticks"] = _wall_ticks
	u.check(_crossed and _max_step < 0.35 and absf(player.global_position.x - SPAWN.x) < 0.25,
			"straight walk into the nave")
	u.check(_wall_ticks == 0 and _air_ticks == 0 and _height_error < 0.06,
			"continuous level floor and unobstructed passage")
	u.check(is_equal_approx(health, player.health + player.armor) and not mission.gallery_entered
			and film.index == 0 and _lesson.cue == &"aim", "quiet approach advances ECHO")
	await _station("hall")
	if not _crossed:
		return
	# Line up with the existing west opening, then strafe through the trigger.
	_hold(Vector2.UP, true)
	for tick in 90:
		if player.global_position.z < 41.0:
			break
		await physics_frame
	_hold(Vector2.UP, false)
	await u.frames(12)
	_hold(Vector2.LEFT, true)
	for tick in 300:
		if mission.gallery_entered:
			break
		await physics_frame
	_hold(Vector2.LEFT, false)
	await u.frames(12)
	u.data["gallery"] = str(player.global_position)
	u.check(mission.gallery_entered and mission.spawned_segments.has(&"gallery")
			and film.index == mission.Step.FIRE, "first encounter still starts at the gallery")
	u.check(_lesson.cue == &"" and root.get_camera_3d() == player.camera and not paused,
			"mission takes over from ECHO without locking play")
