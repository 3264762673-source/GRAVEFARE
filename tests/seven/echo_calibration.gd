extends "res://tests/induction/field_phone.gd"
## Chapter 1 opening, with an isolated CHECK_OUT and user profile (lang persists).
## -- input=desktop lang=en or input=touch lang=zh. Desktop needs pointer capture.
## film=natural seeks to the end and waits for the actual timeline transition.
## extra=1 adds timeout, early switch and radio priority. Run voice=fixture in
## real time: the dummy mixer still plays the in-memory silent clips in real time.

var _mobile: bool
var _lesson: Control
var _voice: AudioStreamPlayer
var _clips: Array[AudioStreamWAV] = []


func _run() -> void:
	u = Util.new(self)
	_mobile = _arg("input", "touch") == "touch"
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/checks/echo_calibration")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await preload("res://tests/induction/film_audio.gd").enter(self, u)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		for frame in 3200:
			if not game.boot_loading():
				break
			await process_frame
		var ready: bool = not game.boot_loading()
		u.check(ready, "boot finished before entering chapter")
		if not ready:
			u.finish("ECHO_CALIBRATION_RESULT")
			return
	var language: String = _arg("lang", "zh")
	var copy: Script = load("res://localization/game_text.gd")
	i18n.set_language(language)
	u.check(copy.language() == language, "selected language " + language)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(
		_arg("width", "844" if _mobile else "1280").to_int(),
		_arg("height", "390" if _mobile else "720").to_int()
	)
	pad = game.touch
	pad.force_visible = _mobile
	if _mobile:
		pad.safe_insets_override = Vector4(68, 0, 68, 24)
	u.data["language"] = language
	u.data["input"] = "touch" if _mobile else "desktop"
	u.data["window"] = str(root.size)
	u.data["film"] = _arg("film", "skip")
	u.data["cues"] = []
	u.data["extra"] = _arg("extra", "0") == "1"
	u.data["silent_fixtures"] = []
	if _arg("voice", "") == "fixture":
		_fixture_voices()
	if await _chapter(u.data.film == "natural"):
		await _lesson_path()
		await _interruptions()
		if u.data.extra:
			await _timeout_without_moving()
			await _early_swap_and_story()
	u.check(u.data.cues == ["move", "aim", "swap", "vitals", "ready"],
			"all five cues observed in order")
	game.open_main_menu()
	await u.frames(3)
	if AudioServer.get_driver_name() == "Dummy":
		game.queue_free()
		await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("ECHO_CALIBRATION_RESULT")


func _voice_path(id: StringName) -> String:
	var local := "res://audio/echo/%s/%s.wav" % [u.data.language, id]
	return local if ResourceLoader.exists(local) else "res://audio/echo/en/%s.wav" % id


func _fixture_voices() -> void:
	for id: StringName in [&"move", &"aim", &"swap", &"vitals", &"ready"]:
		var path := "res://audio/echo/%s/%s.wav" % [u.data.language, id]
		if ResourceLoader.exists(path) or FileAccess.file_exists(path):
			continue
		var sample := AudioStreamWAV.new()
		sample.format = AudioStreamWAV.FORMAT_16_BITS
		sample.mix_rate = 16000
		var pcm := PackedByteArray()
		pcm.resize(sample.mix_rate * 2 * 2) # Two seconds, mono, signed 16-bit.
		pcm.fill(0)
		sample.data = pcm
		sample.take_over_path(path)
		_clips.append(sample)
		u.data.silent_fixtures.append(String(id))
		u.check(ResourceLoader.exists(path) and load(path) == sample, "in-memory clip " + id)


func _chapter(natural: bool = false) -> bool:
	game.start_induction(1)
	level = game.level
	player = game.player
	film = level.get_node("Orders")
	_lesson = film.get_node("HudLayer/Calibration")
	_voice = _lesson.get_node("Voice")
	for frame in 240:
		if not is_instance_valid(film) or (not film.preparing and film.elapsed > 0.25):
			break
		await process_frame
	if not is_instance_valid(film) or not film.is_inside_tree():
		u.check(false, "opening removed before handoff")
		return false
	u.check(film.active and paused and _idle(), "silent during opening")
	if natural:
		film.elapsed = film._duration - 0.01
	elif _mobile:
		var skip: Vector2 = film.get_node("HudLayer/Film/Skip").get_global_rect().get_center()
		_tap(1, skip, true)
		_tap(1, skip, false)
	else:
		_key(KEY_T, true)
		_key(KEY_T, false)
	# A cold render can batch eight physics steps before Orders gets a
	# single idle update. Observe the handoff on the HUD's own clock.
	await process_frame
	await process_frame
	await u.frames(8)
	if not is_instance_valid(film) or not film.is_inside_tree():
		u.check(false, "opening removed during handoff")
		return false
	var live: bool = not paused and not film.active and not game.desktop_input.blocked
	u.check(live and pad.visible == _mobile, "film releases controls")
	if not live:
		return false
	if not _mobile:
		var captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		u.check(captured and player.input_owner == &"desktop", "desktop pointer captured")
		if not captured:
			return false
	if not await _wait_cue(&"move"):
		return false
	if ResourceLoader.exists(_voice_path(&"move")):
		u.check(_voice.playing, "opening voice active before interaction")
	return true


func _idle() -> bool:
	return _lesson.cue == &"" and not _lesson.is_visible_in_tree() and not _voice.playing


func _wait_cue(expected: StringName) -> bool:
	for tick in 600:
		if _lesson.cue == expected:
			return true
		await physics_frame
	u.check(false, "expected '%s', still at '%s'" % [expected, _lesson.cue])
	return false


func _record(id: StringName) -> void:
	await u.frames(20)
	var panel: Control = _lesson.get_node("Panel")
	u.check(_lesson.cue == id and panel.is_visible_in_tree(), "visible " + id)
	u.check(not paused and not player.locked and game.gameplay_hud_visible(), "live " + id)
	u.data.cues.append(String(_lesson.cue))
	var path: String = _voice_path(id)
	u.check(_voice.playing and _voice.stream.resource_path == path and _voice.bus == &"Voice",
			"localized voice " + id)
	if id == &"move" and u.data.language == "zh" and path.ends_with("/en/move.wav"):
		var copy: Script = load("res://localization/game_text.gd")
		var before := _voice.get_stream_playback()
		var caption: String = _lesson._line
		i18n.set_language("en")
		await u.frames(2)
		u.check(_lesson._line != caption and _voice.get_stream_playback() == before,
				"switching to English keeps the fallback take in progress")
		i18n.set_language("zh")
		await u.frames(2)
		u.check(_lesson._line == caption and _voice.get_stream_playback() == before,
				"restoring Chinese captions does not replay the voice")
	await u.screenshot(String(id))
	if DisplayServer.get_name() != "headless":
		_check_plate(panel, id)


func _check_plate(panel: Control, id: StringName) -> void:
	var plate: Control = panel.get_node("Plate")
	var bounds: Rect2 = plate.get_global_rect()
	var screen: Rect2 = root.get_visible_rect()
	u.check(plate.is_visible_in_tree() and screen.encloses(bounds) and bounds.has_area(),
			"visible plate " + id)
	u.check(not bounds.grow(16.0).has_point(screen.get_center()), "reticle clear " + id)
	var copy: Control = plate.get_node("Copy")
	var subtitle: Label = copy.get_node("Subtitle")
	var instruction: Label = copy.get_node("Instruction")
	for item: Control in [_lesson, panel, plate, copy, subtitle, instruction]:
		u.check(item.mouse_filter == Control.MOUSE_FILTER_IGNORE, "%s passes input %s" % [item.name, id])
	for label: Label in [subtitle, instruction]:
		if label == instruction and (id == &"ready" or (_mobile and id == &"move")) and not label.visible:
			continue
		var rect: Rect2 = label.get_global_rect()
		u.check(label.is_visible_in_tree() and not label.text.strip_edges().is_empty()
				and rect.has_area() and bounds.encloses(rect)
				and label.get_visible_line_count() == label.get_line_count(),
				"%s fits %s: %s in %s" % [label.name, id, rect, bounds])
	if not pad.is_visible_in_tree():
		return
	var stick: Vector2 = pad._resting_stick_center()
	u.check(not bounds.grow(pad.stick_radius * 0.66).has_point(stick), "stick clear " + id)
	for slot: StringName in pad.SLOTS:
		var button: Button = pad.button(slot)
		if button != null and button.is_visible_in_tree():
			u.check(not bounds.intersects(button.get_global_rect()), "%s clear %s" % [slot, id])


func _lesson_path() -> void:
	await _record(&"move")
	await _pause_and_resume()
	await _advance()
	if not await _wait_cue(&"aim"):
		return
	await _record(&"aim")
	await _aim_correction()
	if not await _wait_cue(&"swap"):
		return
	await _record(&"swap")
	await _swap_gun()
	for cue: StringName in [&"vitals", &"ready"]:
		if not await _wait_cue(cue):
			return
		await _record(cue)
	if await _wait_cue(&""):
		u.check(_idle() and not paused and not game.desktop_input.blocked, "back in play")
		await _fire_once()


func _swap_gun() -> void:
	var weapons: Node = player.weapons
	var initial: Resource = weapons.cycle_target(0)
	var next: Resource = weapons.cycle_target()
	u.check(initial.id == &"bolter" and next.id == &"rail", "no automatic weapon change")
	if _mobile:
		_press(&"swap")
	else:
		_click(MOUSE_BUTTON_WHEEL_DOWN)
	await u.frames(24)
	u.check(weapons.current == next and weapons.cycle_target(0) == next, "equipped second gun")


func _pause_and_resume() -> void:
	var speaking: AudioStream = _voice.stream if _voice.playing else null
	if _mobile:
		var at: Vector2 = pad.pause_button().get_global_rect().get_center()
		_tap(3, at, true)
		_tap(3, at, false)
	else:
		_key(KEY_ESCAPE, true)
		_key(KEY_ESCAPE, false)
	await process_frame
	await process_frame
	u.check(paused and not _lesson.is_visible_in_tree(), "pause hides assistant")
	u.check(not _voice.playing or _voice.stream_paused, "pause silences assistant")
	if speaking != null:
		u.check(_voice.stream_paused and _voice.stream == speaking, "hold current line")
	game.resume()
	await process_frame
	await process_frame
	u.check(not paused and _lesson.cue == &"move" and _lesson.is_visible_in_tree(), "resume cue")
	if speaking != null:
		u.check(_voice.playing and not _voice.stream_paused and _voice.stream == speaking,
				"resume same line")


func _advance() -> void:
	var start: Vector2 = _flat(player.global_position)
	var origin: Vector2 = pad._resting_stick_center() if _mobile else Vector2.ZERO
	var stroke: Vector2 = Vector2.UP * pad.stick_radius
	if _mobile:
		_tap(0, origin, true)
		_drag(0, origin + stroke, stroke)
	else:
		_key(KEY_W, true)
	for tick in 60:
		if _flat(player.global_position).distance_to(start) >= 1.3:
			break
		await physics_frame
	if _mobile:
		_tap(0, origin + stroke, false)
	else:
		_key(KEY_W, false)
	await u.frames(4)
	var distance: float = _flat(player.global_position).distance_to(start)
	u.data["travel_m"] = distance
	u.check(distance >= 1.0 and player.intent.move.is_zero_approx(), "walk and release")


func _aim_correction(next_cue: StringName = &"swap") -> void:
	var center: Vector2 = root.get_visible_rect().get_center()
	var before: Vector2 = _lesson.target - center
	var yaw: float = player.rotation.y
	u.check(before.length() > 32.0, "target starts outside reticle")
	_look(-before.normalized() * 0.12)
	# Stay off target beyond the minimum subtitle and voice duration, so a
	# time-only transition cannot pass before the corrective input arrives.
	var hold: float = 2.0
	if _voice.playing:
		hold = maxf(hold, _voice.stream.get_length() + 0.5)
	await u.frames(ceili(hold * Engine.physics_ticks_per_second))
	var miss: float = _lesson.target.distance_to(center)
	u.data["miss"] = miss
	# The ring clamps to a safe lane at the edge. Verify direction on the
	# player, not by requiring a clamped marker to keep moving outward.
	u.check(angle_difference(yaw, player.rotation.y) * signf(before.x) > 0.04 and miss > 32.0, "turn away")
	u.check(_lesson.cue == &"aim", "miss does not complete aim")
	# Steer from the displayed ring. Each correction goes through the input layer.
	var camera: Camera3D = player.camera
	for attempt in 12:
		if _lesson.cue != &"aim" or _lesson.target.distance_to(center) < 8.0:
			break
		var ray: Vector3 = camera.global_basis.inverse() * camera.project_ray_normal(_lesson.target)
		_look(Vector2(atan2(ray.x, -ray.z), -asin(ray.y)) * 0.85)
		await u.frames(4)
	u.check(_lesson.cue == next_cue or _lesson.target.distance_to(center) <= 32.0,
			"player turns back into ring")


func _look(radians: Vector2) -> void:
	if _mobile:
		var point: Vector2 = pad.size * Vector2(0.55, 0.21)
		var delta: Vector2 = radians / pad.look_sensitivity
		_tap(2, point, true)
		_swipe_at(2, point, 4, delta)
		_tap(2, point + delta, false)
	else:
		var motion := InputEventMouseMotion.new()
		motion.position = root.get_visible_rect().get_center()
		motion.relative = radians / game.desktop_input.mouse_sensitivity
		motion.screen_relative = motion.relative
		root.push_input(motion, true)


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	# Desktop movement polls Input.get_vector(), so update global key state too.
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _click(button: MouseButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = root.get_visible_rect().get_center()
		event.button_index = button
		event.pressed = down
		root.push_input(event, true)


func _fire_once() -> void:
	var before: int = player.weapons.rounds()
	if _mobile:
		_press(&"fire")
	else:
		_click(MOUSE_BUTTON_LEFT)
	await u.frames(8)
	u.check(player.weapons.rounds() < before, "shot consumed ammunition")
	u.check(_idle(), "no assistant after shot")


func _interruptions() -> void:
	if await _chapter():
		await _fire_once()
	if await _chapter():
		# Exercise the Orders side of a checkpoint restore, even at the same index.
		film.restore(0)
		await u.frames(18)
		u.check(_idle(), "restore clears the lesson without replay")


func _timeout_without_moving() -> void:
	if not await _chapter():
		return
	var limit: float = _lesson.request_seconds
	var waited: int = 0
	while _lesson.cue == &"move" and waited < ceili((limit + 2.0) * Engine.physics_ticks_per_second):
		await physics_frame
		waited += 1
	var seconds: float = float(waited) / Engine.physics_ticks_per_second
	u.data["idle_wait_s"] = seconds
	u.check(seconds >= limit - 1.0 and _idle(), "idle timeout dismisses without confirmation")
	await u.frames(12)
	u.check(_idle() and not film.get_node("HudLayer/Guidance").is_visible_in_tree(),
			"timeout leaves no stale instructions")


func _early_swap_and_story() -> void:
	if not await _chapter():
		return
	await _swap_gun()
	u.check(_lesson.cue == &"move", "early switch cannot replace walking")
	await _advance()
	if not await _wait_cue(&"aim"):
		return
	await _aim_correction(&"vitals")
	for tick in 600:
		if _lesson.cue != &"aim":
			break
		await physics_frame
	u.check(_lesson.cue == &"vitals", "no duplicate swap prompt after early switch")
	if ResourceLoader.exists(_voice_path(&"vitals")):
		u.check(_voice.playing and _voice.stream.resource_path == _voice_path(&"vitals"),
				"assistant speaking before interruption")
	# Deliver the real first-contact conversation while the mission is still at
	# step zero. The radio alone must be enough to displace the assistant.
	film.call_in(1)
	await u.frames(24)
	u.check(film.index == 0 and film.transmission.current_key() == "howmany"
			and film.transmission.is_visible_in_tree(), "story call takes the HUD")
	u.check(_idle() and not paused, "story stops assistant during live play")
