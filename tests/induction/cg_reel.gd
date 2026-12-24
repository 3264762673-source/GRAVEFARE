extends "res://tests/d54/m1_check.gd"
## Capture the authored film with the game clock stopped between exact samples.
## Script only. No changes to game, progression, admission, or streaming assets.
## engine-cli check run ... --fps 30 -- view=clean width=2560

const P15_IN: int = 1533
const P15_OUT: int = 1680
const FPS: float = 30.0
const MARKERS: Array[int] = [53680, 54690, 54740]
const VIEWS: Array[String] = ["clean", "clay", "side", "front", "plain", "track", "baseline"]
const MARKER: String = "CG_REEL_RESULT"

var film: Node
var study: Node3D
var gate: SubViewport
var copy: Camera3D
var lens: Camera3D
var event_id: int
var samples: Array[int] = []
var views: PackedStringArray
var stage_fixture: Node3D
var width: int
var review_width: int
var source: Dictionary = {}


func _run() -> void:
	u = Util.new(self)
	seed(122315)
	if not _configure():
		u.finish(MARKER)
		return
	if event_id == 0:
		await _enter_prologue()
	else:
		_open_coach_set()
	if u.failures.is_empty():
		lens = film.get_node("Camera")
		var budget: int = roundi(film._duration * FPS)
		u.check(budget == (1914 if event_id == 0 else 501), "Authored duration")
		_plan_frames(budget)
	_record_sources()
	if u.failures.is_empty():
		_open_gate()
		for view: String in views:
			await _capture(view)
			if not u.failures.is_empty():
				break
		if study != null and study.has_method(&"review_mode"):
			study.call(&"review_mode", false, true)
		if event_id == 0 and _arg("verify", "0") != "0" and u.failures.is_empty():
			await _check_controls()
		gate.queue_free()
	if stage_fixture != null:
		stage_fixture.queue_free()
	elif game != null:
		game.open_main_menu()
	await u.frames(5)
	u.finish(MARKER)


func _configure() -> bool:
	var selected: String = _arg("event", "0")
	u.check(selected in ["0", "53"], "Expected continuous event 0 or 53")
	event_id = selected.to_int()
	u.check(DisplayServer.get_name() != "headless", "Render with a real GPU")
	u.check(not u.out_dir.is_empty(), "Isolated engine-cli check output required")
	views = _arg("view", "clean" if event_id == 0 else "track").split(",")
	width = _arg("width", "2560").to_int()
	review_width = _arg("review_width", str(mini(width, 1920))).to_int()
	for pixels: int in [width, review_width]:
		u.check(pixels >= 320 and pixels % 32 == 0, "16:9 even raster, width divisible by 32")
	for view: String in views:
		u.check(view in VIEWS and views.count(view) == 1, "Unique supported view " + view)
		u.check(event_id == 0 or view == "track", "Coach stage uses view=track")
	u.check(_arg("verify", "0") in ["0", "1", "return"], "Expected verify=0, 1, or return")
	if _arg("verify", "0") != "0":
		u.check(event_id == 0, "Only the free prologue has a gameplay entry in this check")
	return u.failures.is_empty()


func _enter_prologue() -> void:
	await u.enter_main(false)
	game = u.game_root()
	game.settings.can_save = false
	for i: int in 1200:
		if not game.boot_loading():
			break
		await process_frame
	if game.boot_loading():
		u.check(false, "Timed out before prologue")
		return
	await game.start_induction(1)
	player = game.player
	film = game.level.get_node("Orders")
	for i: int in 240:
		if film.active and not film.preparing and film.elapsed > film.skip_guard:
			break
		await process_frame
	u.check(
			film.active and film.index == 0 and not film.preparing and paused,
			"Opening film is live"
	)
	film.set_process(false)
	study = film.get_node_or_null("RailDrama/Defence/KnockStudy") as Node3D
	for view: String in views:
		if view == "baseline":
			u.check(study == null, "Old POV reference is restricted to a pre-study checkout")
		elif view != "track":
			u.check(
					study != null
					and study.has_method(&"review_mode")
					and study.has_method(&"contact_snapshot"),
					"Missing KnockStudy review or contact interface"
			)
			if study != null and view in ["side", "front"]:
				u.check(
						study.get_node_or_null(view.capitalize()) is Camera3D,
						"Missing inspection camera " + view
				)


func _open_coach_set() -> void:
	# Edit-only isolated set. No game, mission, ticket, entitlement, or level load.
	stage_fixture = Node3D.new()
	root.add_child(stage_fixture)
	var coach: Node3D = load("res://game/greyline/coach/LastSeat.tscn").instantiate()
	coach.name = "RailSet"
	coach.position = Vector3(-230.0, -90.0, 210.0)
	stage_fixture.add_child(coach)
	film = load("res://game/greyline/through/ThroughOrders.tscn").instantiate()
	# Field-only wayfinding binds ../../Mission on tree entry. Retain its
	# hidden mesh for the original HUD references but do not run that script
	# on this mission-free set. Both authored Stage lights remain intact.
	var lane: MultiMeshInstance3D = film.get_node("RouteLights")
	lane.set_script(null)
	u.check(not lane.visible and lane.multimesh.instance_count == 0, "Inactive field navigation")
	stage_fixture.add_child(film)
	film.set_process(false)
	film.index = 53
	film._duration = film._story.length_of(53)
	film.get_node("Stage").begin()


func _plan_frames(budget: int) -> void:
	var is_track: bool = views.has("track")
	var pick: String = _arg("frames", "")
	var start: String = _arg("start", "0" if is_track else str(P15_IN - 8))
	var end: String = _arg("end", str(budget) if is_track else str(P15_OUT + 8))
	if not pick.is_empty():
		u.check(
				_arg("start", "").is_empty() and _arg("end", "").is_empty(),
				"Pick a range or a list"
		)
		for token: String in pick.split(","):
			u.check(token.is_valid_int(), "Numeric frame " + token)
			samples.append(token.to_int() + (0 if is_track else P15_IN))
	elif (
			start.is_valid_int()
			and end.is_valid_int()
			and start.to_int() >= 0
			and end.to_int() <= budget
	):
		samples.assign(range(start.to_int(), end.to_int()))
	u.check(not samples.is_empty(), "Nonempty range [start, end)")
	var previous: int = -1
	for frame: int in samples:
		u.check(frame > previous and frame < budget, "Increasing frames within film budget")
		previous = frame
	u.data["event"] = event_id
	u.data["frames_per_view"] = samples.size()
	u.data["views"] = Array(views)
	u.data["capture"] = u.out_dir


func _record_sources() -> void:
	var paths: Array[String] = ["game/induction/orders.gd", "tests/induction/cg_reel.gd"]
	if event_id == 0:
		paths.append_array(
				[
					"game/induction/front_line.gd",
					"game/induction/FrontLine.tscn",
					"game/induction/visor_telemetry.gd",
					"game/induction/last_train_story.gd",
				]
		)
		if study != null:
			paths.append_array(
					["game/induction/cg/KnockStudy.tscn", "game/induction/cg/knock_study.gd"]
			)
	else:
		paths.append_array(
				[
					"game/greyline/through/ThroughOrders.tscn",
					"game/greyline/coach/LastSeat.tscn",
					"game/greyline/through/mail_run.gd",
					"game/greyline/coach/seat_actor.gd",
				]
		)
	for path: String in paths:
		source[path] = FileAccess.get_sha256("res://" + path)


func _open_gate() -> void:
	# An offscreen camera in the *same* World3D preserves all scene geometry
	# without rendering any CanvasLayer, regardless of host window dimensions.
	gate = SubViewport.new()
	gate.world_3d = root.world_3d
	gate.msaa_3d = root.msaa_3d
	gate.scaling_3d_scale = 1.0
	gate.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(gate)
	copy = Camera3D.new()
	gate.add_child(copy)
	copy.make_current()


func _sync_camera(camera: Camera3D) -> void:
	copy.global_transform = camera.global_transform
	copy.cull_mask = camera.cull_mask
	copy.environment = camera.environment
	copy.attributes = camera.attributes
	copy.keep_aspect = camera.keep_aspect
	copy.h_offset = camera.h_offset
	copy.v_offset = camera.v_offset
	match camera.projection:
		Camera3D.PROJECTION_ORTHOGONAL:
			copy.set_orthogonal(camera.size, camera.near, camera.far)
		Camera3D.PROJECTION_FRUSTUM:
			copy.set_frustum(camera.size, camera.frustum_offset, camera.near, camera.far)
		_:
			copy.set_perspective(camera.fov, camera.near, camera.far)


func _sample(clock: float) -> void:
	film.elapsed = clock
	if event_id == 0:
		film._sample_timeline(clock, false)
	else:
		film._direct_scene(clock, clock / film._duration, false)


func _capture(view: String) -> void:
	var pixels: int = review_width if view in ["side", "front", "clay"] else width
	gate.size = Vector2i(pixels, pixels * 9 / 16)
	var camera: Camera3D = lens
	if view in ["side", "front"]:
		camera = study.get_node(view.capitalize())
	if study != null and view != "track":
		study.call(&"review_mode", view in ["clay", "side", "front"], view == "clean")
	var path: String = u.out_dir.path_join(view)
	u.check(DirAccess.make_dir_recursive_absolute(path) == OK, "Capture folder")
	var rows: Array[Dictionary] = []
	var fixed: Transform3D = camera.global_transform
	for frame: int in samples:
		var clock: float = (frame + 0.5) / FPS
		await process_frame
		_sample(clock)
		_sync_camera(camera)
		if view == "clay":
			# Use the rig's inspection backdrop without changing the live eye.
			var inspection: Camera3D = study.get_node("Side")
			copy.cull_mask = inspection.cull_mask
			copy.environment = inspection.environment
		gate.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var picture: Image = gate.get_texture().get_image()
		if picture == null or picture.get_size() != gate.size or gate.scaling_3d_scale != 1.0:
			u.check(false, "Incorrect native viewport at frame %d" % frame)
			return
		if camera != lens and not fixed.is_equal_approx(camera.global_transform):
			u.check(false, "Inspection camera moved")
			return
		var name: String = "%06d.png" % frame
		if picture.save_png(path.path_join(name)) != OK:
			u.check(false, "Cannot write " + name)
			return
		var row: Dictionary = _lens_data(camera)
		row.merge({ "frame": frame, "clock_s": clock, "file": name })
		if event_id == 0:
			row["local"] = frame - P15_IN
		if study != null and view != "track" and frame >= P15_IN and frame < P15_OUT:
			row["contact"] = _measure(clock)
		rows.append(row)
		if not u.failures.is_empty():
			return
	var instants: Array[Dictionary] = []
	if study != null and view != "track":
		for marker_ms: int in MARKERS:
			var seconds: float = float(marker_ms) / 1000.0
			await process_frame
			_sample(seconds)
			_sync_camera(camera)
			await RenderingServer.frame_post_draw
			instants.append({ "event_ms": marker_ms, "contact": _measure(seconds) })
	var data: Dictionary = {
		"view": view,
		"event": event_id,
		"fps": 30,
		"width": gate.size.x,
		"height": gate.size.y,
		"scale_3d": gate.scaling_3d_scale,
		"engine": Engine.get_version_info().string,
		"renderer": RenderingServer.get_current_rendering_method(),
		"source_sha256": source,
		"seed": 122315,
		"samples": rows,
		"instants": instants,
	}
	_save_json(path.path_join("capture.json"), data)
	u.check(rows.size() == samples.size(), "Complete " + view)


func _measure(clock: float) -> Dictionary:
	var data: Dictionary = study.call(&"contact_snapshot")
	var result: Dictionary = {}
	for key: String in ["clock_s", "gap_mm", "brace_mm"]:
		if not (data.get(key) is float or data.get(key) is int) or not is_finite(float(data[key])):
			u.check(false, "Missing numeric field " + key)
			return {}
	if absf(float(data.clock_s) - clock) > 0.00005 or str(data.get("phase", "")).is_empty():
		u.check(false, "Stale or unlabelled contact at %.6f" % clock)
	for key: Variant in data:
		var value: Variant = data[key]
		if value is Vector3:
			var position: Vector3 = value
			result[key] = _xyz(position)
			if str(key).ends_with("_world") and not copy.is_position_behind(position):
				var point: Vector2 = copy.unproject_position(position)
				result[str(key).trim_suffix("_world") + "_px"] = [point.x, point.y]
				if str(key) == "contact_world":
					var edge: Vector3 = position + copy.global_basis.x.normalized() * 0.01
					result["ruler_10mm_px"] = point.distance_to(copy.unproject_position(edge))
		elif (
				value is float
				or value is int
				or value is bool
				or value is String
				or value is StringName
		):
			result[key] = value
	return result


func _lens_data(camera: Camera3D) -> Dictionary:
	var rotation: Quaternion = camera.global_basis.orthonormalized().get_rotation_quaternion()
	return {
		"eye_m": _xyz(camera.global_position),
		"rotation_xyzw": [rotation.x, rotation.y, rotation.z, rotation.w],
		"fov": camera.fov,
		"projection": camera.projection,
		"size_m": camera.size,
		"near_m": camera.near,
		"far_m": camera.far,
		"mask": camera.cull_mask,
	}


func _xyz(p: Vector3) -> Array[float]:
	return [p.x, p.y, p.z]


func _save_json(path: String, data: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		u.check(false, "Cannot write " + path)
		return
	file.store_string(JSON.stringify(data, "\t", true, true))
	file.close()


func _tap(button: Button) -> void:
	for down: bool in [true, false]:
		var touch: InputEventScreenTouch = InputEventScreenTouch.new()
		touch.position = button.get_global_rect().get_center()
		touch.pressed = down
		touch.index = 0
		root.push_input(touch, true)


func _check_controls() -> void:
	# Evidence of the original silent visor reply. Never feed this image to the encoder.
	await process_frame
	_sample(54.95)
	await RenderingServer.frame_post_draw
	var visor: Control = film.get_node("HudLayer/Film/Visor")
	u.check(
			visor.is_visible_in_tree() and visor._key == "knockback" and visor._time > 54.74,
			"Reply on real visor"
	)
	u.check(
			root.get_texture().get_image().save_png(u.out_dir.path_join("visor_54950.png")) == OK,
			"Visor frame"
	)
	var natural: bool = _arg("verify", "0") == "return"
	var controls: Dictionary = { "exit": "return" if natural else "skip" }
	var camera: Camera3D = player.camera
	if natural:
		var folder: String = u.out_dir.path_join("handoff")
		u.check(DirAccess.make_dir_recursive_absolute(folder) == OK, "Handoff folder")
		# Seek once. Orders owns all subsequent 30 Hz samples and the exit.
		_sample(1903.5 / FPS)
		film.set_process(true)
		var before: Array[Dictionary] = []
		for frame: int in range(1904, 1914):
			await RenderingServer.frame_post_draw
			var expected: float = (frame + 0.5) / FPS
			u.check(
					film.active and absf(film.elapsed - expected) < 0.0001,
					"Live 30 Hz return path"
			)
			_store_handoff(before, lens, frame - 1914)
		controls["last_ten_film"] = before
		var distance: float = lens.global_position.distance_to(camera.global_position)
		var a: Quaternion = lens.global_basis.get_rotation_quaternion()
		var b: Quaternion = camera.global_basis.get_rotation_quaternion()
		var angle: float = rad_to_deg(a.angle_to(b))
		u.check(distance <= 0.02 and angle <= 1.0, "Match to gameplay eye before return")
		controls["eye_error_m"] = distance
		controls["angle_error_deg"] = angle
		await RenderingServer.frame_post_draw
	else:
		await _pause_and_skip(controls)
	u.check(not film.active and not paused and root.get_camera_3d() == camera, "Camera returned")
	u.check(not game.desktop_input.blocked and not player.locked, "Input restored")
	u.check(
			not film.get_node("Dialogue").playing and not film.get_node("Rail/Knock").playing,
			"Dialogue and reply stopped"
	)
	if u.failures.is_empty():
		await _test_motion(controls, camera, natural)
	_save_json(u.out_dir.path_join("handoff.json"), controls)
	controls.erase("last_ten_film")
	controls.erase("first_ten_play")
	u.data["controls"] = controls


func _store_handoff(rows: Array[Dictionary], camera: Camera3D, frame: int) -> void:
	var name: String = ("before_%02d" % -frame if frame < 0 else "after_%02d" % frame) + ".png"
	var path: String = u.out_dir.path_join("handoff").path_join(name)
	u.check(root.get_texture().get_image().save_png(path) == OK, "Handoff " + name)
	var row: Dictionary = _lens_data(camera)
	row.merge({ "file": name, "offset": frame, "elapsed_s": film.elapsed })
	rows.append(row)


func _pause_and_skip(controls: Dictionary) -> void:
	await process_frame
	_sample(52.0)
	film.set_process(true)
	var strip: Control = film.get_node("HudLayer/Film/Radio")
	var pause_button: Button = strip.get_node("Top/Auto")
	if strip.get_node("Top").modulate.a < 0.5:
		_tap(pause_button)
		await u.frames(4)
	_tap(pause_button)
	var held: float = film.elapsed
	var held_pose: Transform3D = lens.global_transform
	await u.frames(8)
	u.check(
			film.dialogue_held()
			and is_equal_approx(held, film.elapsed)
			and held_pose.is_equal_approx(lens.global_transform),
			"Touch pause holds clock and camera"
	)
	_tap(pause_button)
	await u.frames(6)
	u.check(not film.dialogue_held() and film.elapsed > held, "Touch resume advances clock")
	controls.merge({ "held_s": held, "resumed_s": film.elapsed })
	for down: bool in [true, false]:
		var skip: InputEventAction = InputEventAction.new()
		skip.action = &"tutorial_skip"
		skip.pressed = down
		root.push_input(skip, true)
	await RenderingServer.frame_post_draw


func _test_motion(controls: Dictionary, camera: Camera3D, natural: bool) -> void:
	var after: Array[Dictionary] = []
	var origin: Vector3 = player.global_position
	var displacement: float = 0.0
	var first_motion: int = -1
	var button: InputEventKey
	for binding: InputEvent in InputMap.action_get_events(&"move_forward"):
		if binding is InputEventKey:
			button = binding.duplicate()
			break
	if button == null:
		u.check(false, "No bound forward key")
		return
	for frame: int in 10:
		if natural:
			_store_handoff(after, camera, frame)
		if frame == 0 or frame == 6:
			var event: InputEventKey = button.duplicate()
			event.pressed = frame == 0
			Input.parse_input_event(event)
		await RenderingServer.frame_post_draw
		var delta: Vector3 = player.global_position - origin
		displacement = Vector2(delta.x, delta.z).length()
		if first_motion < 0 and displacement > 0.001:
			first_motion = frame + 1
	controls.merge(
			{
				"first_ten_play": after,
				"first_motion_frame": first_motion,
				"motion_m": displacement,
			}
	)
	u.check(first_motion > 0 and displacement > 0.01, "Forward input moves the player")
	u.check(not Input.is_action_pressed(&"move_forward"), "Forward key released")
