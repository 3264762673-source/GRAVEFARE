extends SceneTree
## Run in an isolated rendered check profile with --realtime.
## Use --missing only in a disposable copy with the approved OGV omitted.

const Util = preload("res://tests/doom/check_util.gd")
const Mix = preload("res://tests/induction/film_audio.gd")
const SCENE := "res://game/induction/epilogue/AfterTwoTaps.tscn"
const MOVIE := "res://assets/client/greyline/cinema/after_two_taps.ogv"
const MARKER := "TRANSIT_REPLAY_RESULT"

var u: RefCounted
var game: Node
var menus: Control
var report: Control
var score: AudioStreamPlayer
var ticket: RefCounted
var messages: Dictionary
var language: String
var signals_seen: Array[String] = []
var payload: Dictionary
var original_mix: Dictionary
var playback: AudioStreamPlayback
var admissions: Array[String]
var phone: bool


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty() or DisplayServer.get_name() == "headless":
		push_error("Run a rendered check with an isolated CHECK_OUT.")
		quit(1)
		return
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var missing: bool = args.has("--missing")
	phone = args.has("--phone")
	language = "zh" if args.has("--language=zh") else "en"
	Input.emulate_mouse_from_touch = true
	await u.enter_main(false)
	game = u.game_root()
	for frame: int in 900:
		if game != null and not game.boot_loading():
			break
		await process_frame
		game = u.game_root()
	game.settings.can_save = false
	_host_language(language)
	(
			messages
	) = JSON.parse_string(
			FileAccess.get_file_as_string("res://localization/messages.json")
	).messages
	menus = game.menus
	score = game.get_node("CampaignScore")
	u.data["language"] = i18n.language()
	u.data["audio"] = AudioServer.get_driver_name()
	u.check(i18n.language() == language, "report language")
	u.check(not ResourceLoader.has_cached(MOVIE), "no film on boot")
	u.check(ResourceLoader.exists(MOVIE) != missing, "media fixture")
	var delivery: Node
	if args.has("--reels") and not missing:
		delivery = load("res://game/greyline/quality/field_delivery.gd").new()
		game.add_child(delivery)
		delivery.add_to_group(&"field_delivery")
	if phone:
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.size = Vector2i(844, 390)
		game.touch.force_visible = true
		game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
		await _settle()
	u.data["resolution"] = str(root.size)
	if args.has("--fixture") or missing:
		paused = true
		score.enter(5)
		score.result(true)
		menus.show_v2_result({ "kind": &"won", "stats": { "mission_id": &"field_dawn" } })
	else:
		await _last_stop()
	await create_timer(0.7).timeout
	report = menus.v2_end_panel()
	if not is_instance_valid(menus._field_end) or report != menus._field_end:
		u.check(false, "terminal report exists")
		await _done()
		return
	for action: String in [
		"next_requested",
		"restart_requested",
		"menu_requested",
		"ending_requested",
	]:
		menus.connect(action, _observed.bind(action))
	payload = menus.v2_end_data()
	original_mix = game.settings.volume.duplicate()
	u.check(paused and report.is_visible_in_tree(), "paused victory report")
	if delivery != null:
		u.check(not report.replay.visible and report.menu.visible, "win available before reel")
		var target := "user://field_after_two_taps.ogv"
		var sink := FileAccess.open(target, FileAccess.WRITE)
		u.check(sink.store_buffer(FileAccess.get_file_as_bytes(MOVIE)), "reel fixture")
		sink.close()
		await delivery.projection(5)
		await _settle()
		u.check(delivery.movie(MOVIE) == target, "delayed reel available")
	u.check(report.retry.has_focus() and report.menu.visible, "retry is still the default")
	u.check(not report.forward.visible and report.replay.visible != missing, "terminus actions")
	u.check(report._screen == null and not ResourceLoader.has_cached(MOVIE), "opt in only")
	u.check(report.replay.text == _text("after.replay"), "translated action")
	u.check(
			report.get_node("Passenger/Turn/Band/Plate/Caption").get_line_count() <= 2,
			"portrait hint fits"
	)
	u.check(score.playing and not score.stream_paused, "report score playing")
	if score.playing:
		playback = score.get_stream_playback()
	u.data["report"] = report.report_text()
	await u.screenshot("terminal")
	if not missing:
		await _controls()
	if u.failures.is_empty() and not missing and not args.has("--quick"):
		await _complete()
	if u.failures.is_empty() and not missing:
		await _localized_actions()
	if u.failures.is_empty():
		await _other_results(missing)
		await _standalone(missing)
	await _done()


func _last_stop() -> void:
	# The existing test admission policy never calls a live service. Skip only
	# the original final Orders scene, leaving the actual win handler in charge.
	ticket = load("res://tests/seven/night_ticket.gd").open(game)
	await game.start_induction(5)
	await _settle()
	u.check(game.field_chapter() == 5, "last mission loaded")
	var orders: Node = game.level.get_node("Orders")
	var mission: Node = game.level.get_node("Mission")
	mission._finish()
	for frame: int in 900:
		await process_frame
		if (
				orders.active
				and not orders.preparing
				and orders.index == 53
				and orders.elapsed > orders.skip_guard + 0.1
		):
			break
	u.check(orders.active and orders.index == 53, "original end scene activated")
	orders.skip()
	await _settle()
	u.check(mission.finished_run and not orders.active, "original completion path")
	admissions = ticket.calls.duplicate()
	u.data["admissions"] = admissions


func _settle() -> void:
	for frame: int in 5:
		await process_frame


func _observed(action: String) -> void:
	signals_seen.append(action)


func _host_language(code: String) -> void:
	# Simulate the Host overlay in this isolated editor fixture only. The
	# compatibility GameText.select() no longer changes the cinema's language.
	if i18n.language() != code:
		u.check(i18n.set_language(code) and i18n.language() == code, "host accepts " + code)


func _text(key: String) -> String:
	return messages[key].translations[language]


func _key(key: Key, echo: bool = false) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = down
		event.echo = echo and down
		Input.parse_input_event(event)


func _point(target: Button, touch: bool) -> void:
	var pos: Vector2 = root.get_final_transform() * target.get_global_rect().get_center()
	for down: bool in [true, false]:
		if touch:
			var tap := InputEventScreenTouch.new()
			tap.position = pos
			tap.index = 0
			tap.pressed = down
			Input.parse_input_event(tap)
		else:
			var click := InputEventMouseButton.new()
			click.position = pos
			click.global_position = pos
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = down
			Input.parse_input_event(click)


func _opened() -> Control:
	for i: int in 8:
		await process_frame
		if is_instance_valid(report._screen):
			break
	var screen: Control = report._screen
	u.check(screen != null, "button opened player")
	if screen == null:
		return null
	var deadline: int = Time.get_ticks_msec() + 6000
	while (
			is_instance_valid(screen)
			and screen._last_time < 0.42
			and Time.get_ticks_msec() < deadline
	):
		await process_frame
	if not is_instance_valid(screen):
		u.check(false, "player survived activation")
		return null
	var video: VideoStreamPlayer = screen._video
	if "--reels" in OS.get_cmdline_user_args():
		u.check(video.stream.file == "user://field_after_two_taps.ogv", "play streamed replay")
	u.check(video.get_video_texture().get_size() == Vector2(512, 288), "approved replay frame")
	u.check(
			screen._ready_to_show and video.is_playing() and video.can_process(),
			"playing while paused"
	)
	u.check(score.stream_paused and video.bus == &"Voice", "original voice, report score held")
	u.check(screen._caption.text == _text("after.line.01"), "opening caption")
	u.check(absf(video.size.aspect() - 16.0 / 9.0) < 0.005, "preserve film aspect")
	u.check(screen.get_global_rect().encloses(video.get_global_rect()), "film inside screen")
	return screen


func _restored(previous: WeakRef) -> void:
	await _settle()
	u.check(previous.get_ref() == null and report._screen == null, "player released")
	u.check(
			paused and menus.v2_end_panel() == report and report.is_visible_in_tree(),
			"same paused report"
	)
	u.check(
			report.replay.has_focus() and report.get_node("Passenger").is_processing(),
			"focus and portrait restored"
	)
	u.check(
			menus.v2_end_data() == payload and report.report_text() == u.data.report,
			"payload unchanged"
	)
	u.check(not ResourceLoader.has_cached(MOVIE), "no cached stream")
	u.check(
			score.playing and not score.stream_paused and score.get_stream_playback() == playback,
			"same score resumed"
	)
	u.check(game.settings.volume == original_mix, "volume preserved")
	u.check(signals_seen.is_empty(), "no next, menu, ending or retry")
	if ticket != null:
		u.check(
				ticket.calls == admissions and game.field_chapter() == 5,
				"no re-admission or travel"
		)


func _controls() -> void:
	var insets: Vector4 = game.touch.safe_insets()
	var safe: Rect2 = root.get_visible_rect().grow_individual(
			-insets.x,
			-insets.y,
			-insets.z,
			-insets.w
	)
	for button: Button in [report.replay, report.retry, report.menu]:
		u.check(safe.encloses(button.get_global_rect()), "safe action " + button.name)
		u.check(button.get_minimum_size().x <= button.size.x, "label fits " + button.name)
	_key(KEY_LEFT)
	await _settle()
	u.check(report.replay.has_focus(), "keyboard navigation from retry")
	_key(KEY_ENTER)
	var screen: Control = await _opened()
	if screen == null:
		return
	var ref: WeakRef = weakref(screen)
	report.replay.pressed.emit()
	_key(KEY_ENTER, true)
	await _settle()
	u.check(ref.get_ref() == report._screen, "duplicate and echo suppressed")
	await u.screenshot("opening")
	var old: String = language
	language = "en" if old == "zh" else "zh"
	_host_language(language)
	await _settle()
	u.check(
			ref.get_ref() == report._screen and screen._caption.text == _text("after.line.01"),
			"live language change"
	)
	language = old
	_host_language(old)
	await _settle()
	u.check(
			screen._caption.text == _text("after.line.01") and score.stream_paused,
			"restore language during playback"
	)
	_key(KEY_ESCAPE)
	await _restored(ref)
	for touch: bool in [false, true]:
		_point(report.replay, touch)
		screen = await _opened()
		if screen == null:
			return
		ref = weakref(screen)
		_point(report.menu if touch else report.retry, touch)
		await _restored(ref)


func _complete() -> void:
	# Count the isolated Dummy mixer's own samples. Its clock can lag the
	# rendered stream clock. Keep no audio and remove the meter after the shot.
	var voice: int = AudioServer.get_bus_index(&"Voice")
	var meter := AudioEffectCapture.new()
	meter.buffer_length = 1.0
	var slot: int = AudioServer.get_bus_effect_count(voice)
	AudioServer.add_bus_effect(voice, meter)
	var started: int = Time.get_ticks_msec()
	_point(report.replay, phone)
	await process_frame
	await process_frame
	var screen: Control = report._screen
	u.check(screen != null, "repeat screening")
	if screen == null:
		AudioServer.remove_bus_effect(voice, slot)
		return
	var ref: WeakRef = weakref(screen)
	var media: WeakRef = weakref(screen._video.stream)
	var peak: float = -200.0
	var clock_samples: Dictionary = {}
	var marks: Array[float] = [6.38, 7.39, 18.60, 26.48, 27.49, 28.30, 29.40]
	var bins: Dictionary = {}
	var counted: int = 0
	var rate: float = AudioServer.get_mix_rate()
	u.data["mix_rate"] = AudioServer.get_mix_rate()
	var last_cue: int = -2
	var shots: Dictionary = {}
	var times: Dictionary = {}
	var changes: Array[String] = []
	var cues: Array[int] = []
	var gaps: int = 0
	var last: float = 0.0
	var timing: bool = true
	var held: bool = true
	while is_instance_valid(screen) and Time.get_ticks_msec() < started + 50000:
		await RenderingServer.frame_post_draw
		if not is_instance_valid(screen) or not screen._running:
			break
		(
				held
		) = (
				held
				and paused
				and score.stream_paused
				and not report.get_node("Passenger").is_processing()
		)
		if not screen._ready_to_show:
			u.check(
					is_zero_approx(screen.get_node("Film").modulate.a),
					"do not reveal a blank player"
			)
			continue
		last = screen._last_time
		var available: int = meter.get_frames_available()
		if available > 0:
			var samples: PackedVector2Array = meter.get_buffer(available)
			var first: float = float(counted) / rate
			if (first > 5.8 and first < 8.0) or first > 25.8:
				var max_left: float = 0.0
				for sample: Vector2 in samples:
					max_left = maxf(max_left, absf(sample.x))
				var sample_bin: int = floori(first * 20.0)
				bins[sample_bin] = maxf(max_left, float(bins.get(sample_bin, 0)))
			counted += available
		if not marks.is_empty() and last >= marks[0]:
			clock_samples[str(marks.pop_front())] = float(counted) / rate
		var level: float = AudioServer.get_bus_peak_volume_left_db(voice, 0)
		peak = maxf(peak, level)
		var cue: int = screen._cue
		if cue != last_cue:
			var ms: int = floori(last * 1000.0)
			var expected: int = screen.CUES[cue].x if cue >= 0 else screen.CUES[last_cue].y
			changes.append("%d@%d" % [cue + 1, ms])
			timing = timing and ms >= expected and ms - expected < 150
			if cue >= 0:
				cues.append(cue + 1)
				u.check(
						screen._caption.text == _text("after.line.%02d" % (cue + 1)),
						"cue %d" % (cue + 1)
				)
			else:
				gaps += 1
				u.check(screen._caption.text.is_empty(), "clear caption %d" % gaps)
			last_cue = cue
		var name: String = ""
		if not shots.has("first"):
			name = "first"
		elif last >= 18.6 and not shots.has("hold"):
			name = "hold"
		elif last >= 20.1 and not shots.has("glance"):
			name = "glance"
		elif last >= 28.25 and not shots.has("last"):
			name = "last"
		if not name.is_empty():
			times[name] = last
			shots[name] = root.get_texture().get_image()
	AudioServer.remove_bus_effect(voice, slot)
	u.data["meter_seconds"] = float(counted) / rate
	u.data["meter_discarded"] = meter.get_discarded_frames()
	u.data["meter_clock"] = clock_samples
	var taps: Array[float] = []
	for contact: float in [6.38, 7.39, 26.48, 27.49]:
		var pulse: float = 0.0
		for bin: int in bins:
			if absf(float(bin) / 20.0 - contact) < 0.16:
				pulse = maxf(pulse, bins[bin])
		taps.append(pulse)
		u.check(pulse > 0.15, "audible reply at %.2f in mixer time" % contact)
	u.check(meter.get_discarded_frames() == 0, "unbroken meter")
	u.data["tap_peaks_on_mix_clock"] = taps
	u.data["changes"] = changes
	u.data["capture_times"] = times
	u.data["elapsed_ms"] = Time.get_ticks_msec() - started
	u.data["voice_peak_db"] = peak
	u.data["last_time"] = last
	u.check(
			cues == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11] and gaps >= 9 and timing,
			"ordered timed captions"
	)
	u.check(held and peak > -60.0, "uninterrupted film mix and paused report")
	u.check(times.get("first", 1.0) < 0.15 and times.has("last"), "first and final pictures")
	u.check(
			times.get("hold", 0.0) >= 553.0 / 30.0 and times.get("hold", 0.0) < 567.0 / 30.0,
			"hold sampled"
	)
	u.check(not is_instance_valid(screen) or not screen._running, "natural end")
	await _restored(ref)
	u.check(media.get_ref() == null, "stream released on completion")
	for id: String in shots:
		var frame: Image = shots[id]
		var err: Error = frame.save_png(u.out_dir.path_join(id + ".png"))
		u.check(err == OK, "saved " + id)
	await u.screenshot("restored")


func _localized_actions() -> void:
	var insets: Vector4 = game.touch.safe_insets()
	var safe: Rect2 = root.get_visible_rect().grow_individual(
			-insets.x,
			-insets.y,
			-insets.z,
			-insets.w
	)
	var translations: Dictionary = messages["after.replay"].translations
	var widest: float = 0.0
	var longest: String = ""
	for code: String in translations:
		_host_language(code)
		await _settle()
		var fits: bool = report.replay.text == translations[code]
		for button: Button in [report.replay, report.retry, report.menu]:
			fits = fits and safe.encloses(button.get_global_rect())
			fits = fits and button.get_minimum_size().x <= button.size.x
		u.check(fits, "localized row " + code)
		if report.replay.get_minimum_size().x > widest:
			widest = report.replay.get_minimum_size().x
			longest = code
	u.data["widest_replay"] = longest
	_host_language(longest)
	await _settle()
	await u.screenshot("widest")
	_host_language(language)
	await _settle()


func _other_results(missing: bool) -> void:
	# Replace a live screening without sending an exit event.
	var ref: WeakRef
	if not missing:
		_point(report.replay, false)
		var screen: Control = await _opened()
		if screen == null:
			return
		ref = weakref(screen._video.stream)
	else:
		report.replay.pressed.emit()
		u.check(report._screen == null and report.retry.has_focus(), "missing media cannot open")
	var chapters: Array[StringName] = load("res://game/greyline/through/grey_line.gd").IDS
	for chapter: StringName in chapters.slice(0, 4):
		menus.show_v2_result({ "kind": &"won", "stats": { "mission_id": chapter } })
		await _settle()
		u.check(
				report.forward.is_visible_in_tree() and report.forward.has_focus(),
				"next default " + chapter
		)
		u.check(not report.replay.visible and report._screen == null, "no film " + chapter)
		u.check(
				report.retry.get_node(report.retry.focus_neighbor_left) == report.forward,
				"retry navigation " + chapter
		)
	if ref != null:
		u.check(
				ref.get_ref() == null and not score.stream_paused,
				"replacement frees media and releases score"
		)
	for kind: StringName in [&"dead", &"failed", &"campaign", &"won"]:
		menus.show_v2_result(
				{
					"kind": kind,
					"campaign_index": 0 if kind == &"won" else -1,
					"stats": { "mission_id": &"field_dawn" },
				}
		)
		await _settle()
		u.check(
				not report.replay.is_visible_in_tree() and menus.v2_end_panel() != report,
				"no film " + kind
		)
	menus.show_v2_result({ "kind": &"won", "stats": { "mission_id": &"unrelated" } })
	await _settle()
	u.check(
			not report.is_visible_in_tree() and signals_seen.is_empty(),
			"unrelated win and no action leakage"
	)
	if not missing:
		await _aborted()
	menus.hide_all()
	await _settle()


func _aborted() -> void:
	# A decoder that stops without finishing must leave two usable actions.
	menus.show_v2_result(payload)
	await _settle()
	score.stream_paused = true
	_point(report.replay, false)
	var screen: Control = await _opened()
	if screen == null:
		return
	var ref: WeakRef = weakref(screen._video.stream)
	screen._video.stop()
	await _settle()
	u.check(report.retry.has_focus() and report.menu.visible, "decoder failure fallback")
	u.check(not report.replay.visible and report._screen == null, "hide failed film")
	u.check(ref.get_ref() == null and score.stream_paused, "release media and respect prior pause")
	score.stream_paused = false


func _standalone(missing: bool) -> void:
	score.stop()
	var scene: PackedScene = load(SCENE)
	var player: Control = scene.instantiate()
	root.add_child(player)
	await _settle()
	_glyphs(player)
	u.check(player._play.is_visible_in_tree() and player._video.stream == null, "standalone poster")
	await u.screenshot("poster")
	_point(player._play, phone)
	await create_timer(0.5).timeout
	if missing:
		u.check(
				player._play.disabled and player._play.text == _text("after.unavailable"),
				"missing standalone film"
		)
	else:
		u.check(player._ready_to_show and player._video.is_playing(), "standalone launch")
		_key(KEY_ESCAPE)
		await _settle()
		u.check(player._play.has_focus() and player._video.stream == null, "back to poster")
		_point(player._play, false)
		await create_timer(0.4).timeout
		var ref: WeakRef = weakref(player._video.stream)
		player.queue_free()
		await _settle()
		u.check(ref.get_ref() == null, "remove a playing scene")
		return
	player.queue_free()
	await _settle()


func _glyphs(player: Control) -> void:
	var missing: Dictionary = {}
	var count: int = 0
	for key: String in messages:
		if not key.begins_with("after."):
			continue
		var control: Control = player._play
		if key.begins_with("after.line."):
			control = player._caption
		elif key == "after.return":
			control = player._hint
		elif key == "after.replay":
			control = report.replay
		var font: Font = control.get_theme_font(&"font")
		preload("res://client/ui_fonts.gd").disable_system_fallback(font)
		var rows: Dictionary = messages[key].translations
		for row: String in rows.values():
			count += 1
			for index: int in row.length():
				var code: int = row.unicode_at(index)
				if code > 32 and not font.has_char(code):
					missing["U+%04X" % code] = true
	u.data["localized_strings"] = count
	u.check(count >= 225 and missing.is_empty(), "local type coverage " + str(missing.keys()))


func _done() -> void:
	if is_instance_valid(game):
		game.queue_free()
	await Mix.release_mix(self)
	u.finish(MARKER)
