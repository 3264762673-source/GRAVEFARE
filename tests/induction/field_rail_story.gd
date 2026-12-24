extends SceneTree
## Inspect the two continuous performances and each playable chapter entry.
## Scrubbing is for camera/framing checks only. Live runs test the real clock.

const Util = preload("res://tests/doom/check_util.gd")

var u: RefCounted
var game: Node
var lines: Array[Dictionary] = []
var unique: Array[String] = []
var rendered: bool
var hero_frames: int
var bad_frames: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	rendered = DisplayServer.get_name() != "headless"
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/rail")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if rendered:
		while game.boot_loading():
			await process_frame
	else:
		game.open_main_menu()
	game.touch.force_visible = not OS.get_cmdline_user_args().has("desktop")
	if OS.get_cmdline_user_args().has("phone"):
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		root.size = Vector2i(844, 390)
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2, 3, 4, 5]:
		if chapter == 3:
			await load("res://tests/seven/night_ticket.gd").open(game)
		await game.start_induction(chapter)
		var film: Node = game.level.get_node("Orders")
		u.check(
				game.campaign_index == -1 and game.player.field_mode,
				"standalone field presentation"
		)
		u.check(film.index == (0 if chapter == 1 else chapter * 10), "chapter opening")
		await u.frames(23)
		if chapter == 1:
			u.check(film.active and not film.preparing and paused, "only the front line freezes entry")
			if not OS.get_cmdline_user_args().has("desktop"):
				await _touch_controls(film)
			film.set_process(false)
			await _sample(film, 0)
			film._sample_timeline(film._duration - 0.001, false)
			var end_lens: Camera3D = film.get_node("Camera")
			u.check(end_lens.global_transform.is_equal_approx(game.player.camera.global_transform)
					and is_equal_approx(end_lens.fov, game.player.camera.fov), "seamless return to player")
			film._finish()
			film.set_process(true)
		else:
			u.check(not film.active and not paused and not game.desktop_input.blocked, "play from spawn %d" % chapter)
			u.check(film.transmission.is_visible_in_tree() and not film.transmission.text.is_empty(), "first call %d" % chapter)
			if chapter < 5:
				for path in ["Stage", "Camera", "RailDrama", "HudLayer/Film/Radio", "../RailSet", "../FieldScore"]:
					u.check(not film.has_node(path), "no unused film set %d %s" % [chapter, path])
				film.skip()
				u.check(not paused and not film.active, "skip cannot consume a field call")
		await u.frames(17)
		u.check(not film.get_node("HudLayer/Film").visible and root.get_camera_3d() == game.player.camera,
				"player owns camera %d" % chapter)
		var trail: MultiMeshInstance3D = film.get_node("RouteLights")
		var count := trail.multimesh.visible_instance_count
		print("ROUTE_ENTRY ", chapter, " lights=", count, " target=", game.objective.target)
		u.check(count > 0 and count <= 12, "ground lane at entry %d" % chapter)
		if rendered:
			await u.screenshot("entry_%d_48" % chapter)
		await _inspect_chart(film, chapter)
		if chapter == 2:
			# Advance only the presentation clock with the hands locked.
			var remaining: float = film.transmission._remaining
			var previous: bool = game.player.locked
			game.player.locked = true
			film._process(0.04)
			game.player.locked = previous
			u.check(film.transmission.visible and film.transmission._remaining < remaining,
					"ongoing radio clock survives a finisher lock")
			u.check(not film.get_node("Dialogue").stream_paused and not film._guide.visible,
					"voice continues while the action hint is hidden")
		if chapter > 1:
			_check_field_audio(film, chapter)
		if chapter == 1:
			await _melee_lesson(film)
		if chapter == 5:
			game._field_staging(true)
			film.set_process(false)
			await _sample(film, 53)
			film._finish()
		if chapter in [1, 5]:
			u.check(not film.get_node("Dialogue").playing, "no line left after the cut")
			for audio: AudioStreamPlayer in film.get_node("Rail").get_children():
				u.check(not audio.playing, "rail player stopped")
		game.open_main_menu()
		await u.frames(6)
	u.check(unique.size() == 15, "all prologue and final subtitles sampled")
	u.check(bad_frames.is_empty(), "visor framed " + str(bad_frames))
	u.data["lines"] = lines
	u.data["hero_frames"] = hero_frames
	game.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	u.finish("FIELD_RAIL_STORY_RESULT")


# Separate from the unassisted campaign pilot. Keep a real, stationary
# enemy at known ranges so a fast kill cannot skip the contextual check.
func _melee_lesson(film: Node) -> void:
	var mission: Node = game.level.get_node("Mission")
	var guide: Control = film.get_node("HudLayer/Guidance")
	var hint: Label = guide.get_node("Bar/Hint")
	var player: Node3D = game.player
	var straight := -player.global_basis.z.normalized()
	var start := player.global_position
	var foe: Node3D = mission._spawn_enemy(start + straight * 4.0, &"xeno", &"guide_probe", false)
	foe.process_mode = Node.PROCESS_MODE_DISABLED
	mission._begin(mission.Step.BLADE)
	await u.frames(4)
	u.check(not guide.visible, "no remote melee card")
	foe.global_position = start + straight * 2.15
	foe.reset_physics_interpolation()
	await u.frames(5)
	# The desktop reticle owns its live [F] prompt. Do not duplicate it
	# with a second lesson at the bottom when both owners can see the foe.
	var reticle: Label = game.hud.prompt_label
	u.check(guide.action == &"melee", "near attacker selects melee")
	u.check(not paused and not film.active and root.get_camera_3d() == game.player.camera, "close threat keeps control")
	if game.touch.visible:
		u.check(hint.is_visible_in_tree() and (hint.text.contains("Melee") or hint.text.contains("近战")), "phone names melee")
	else:
		u.check(reticle.is_visible_in_tree() and reticle.text.contains("F") and not hint.is_visible_in_tree(), "one contextual F prompt")
		var saved := InputMap.action_get_events(&"melee")
		var binding := InputEventKey.new()
		binding.physical_keycode = KEY_V
		InputMap.action_erase_events(&"melee")
		InputMap.action_add_event(&"melee", binding)
		await u.frames(3)
		u.check(reticle.text.contains("[V]") and hint.text.begins_with("V ") and not hint.text.ends_with(" F"), "live melee rebind updates both hints")
		InputMap.action_erase_events(&"melee")
		for event in saved:
			InputMap.action_add_event(&"melee", event)
	if rendered and OS.get_cmdline_user_args().has("staging"):
		await u.screenshot("close_approach")
	foe.global_position = start + straight * 2.7
	await u.frames(3)
	u.check(guide.visible, "melee hint does not flicker at boundary")
	foe.global_position = start + straight.rotated(Vector3.UP, deg_to_rad(78.0)) * 2.1
	await u.frames(4)
	u.check(not guide.visible, "no melee lesson outside the sweep")
	foe.global_position = start + straight * 3.75
	await u.frames(3)
	u.check(not guide.visible, "melee hint retires out of range")


func _inspect_chart(film: Node, chapter: int) -> void:
	var time_left: float = film.transmission._remaining
	game.get_node("HudLayer/QuestTab").pressed.emit()
	await u.frames(6)
	var sheet: Control = game.pause_menu._pause.root.get_node("QuestLog/Sheet")
	var chart: Control = sheet.get_node("Page/Plan/Map/Chart")
	var expected := 2 if chapter in [2, 5] else 1
	u.check(paused and chart.is_visible_in_tree() and chart._marks.size() == expected, "current route choices %d" % chapter)
	u.check(not chart._floor.is_empty() and chart._trails.size() == expected, "real walkable floor %d" % chapter)
	for path: PackedVector2Array in chart._trails:
		u.check(path.size() >= 2, "connected entry lane %d" % chapter)
	if chapter in [2, 5]:
		u.check((chart._tones[0] == chart._tones[1]) == (chapter == 2), "equal valves vs optional brake")
	if chapter == 2:
		var stops: Node = sheet.get_node("Page/Line/Stops")
		u.check(stops.get_node("A")._icon == &"low" and stops.get_node("B")._icon == &"high", "valves match entrance")
		u.check(chart._marks[0].x < chart._marks[1].x and chart._height[0] < 0 and chart._height[1] > 0, "left goes down and right goes up")
	var bounds := sheet.get_global_rect()
	for line: Label in sheet.find_children("*", "Label", true, false):
		if not line.is_visible_in_tree():
			continue
		u.check(bounds.grow(1.0).encloses(line.get_global_rect()) and line.get_visible_line_count() == line.get_line_count(), "map label %d %s" % [chapter, line.name])
	u.check(not film.transmission.visible and is_equal_approx(time_left, film.transmission._remaining), "map suspends call")
	if rendered and (chapter >= 3 or OS.get_cmdline_user_args().has("staging")):
		await u.screenshot("map_%d" % chapter)
	await _read_calls(film, sheet, chapter)
	game.resume()
	await u.frames(5)
	u.check(not paused and not film.active and not sheet.visible, "return directly to play")
	if time_left > 0.0:
		u.check(film.transmission.visible and film.transmission._remaining < time_left, "same call resumes")


func _read_calls(film: Node, sheet: Control, chapter: int) -> void:
	var heard: PackedStringArray = film.transmission.received_lines()
	var signature: Control = sheet.get_node("Page/Signature")
	var button: Button = signature.get_node("Radio")
	var body: RichTextLabel = sheet.get_node("Page/Calls")
	var before: float = film.transmission._remaining
	u.check(heard.size() == (11 if chapter == 1 else 1), "no future or previous chapter calls %d" % chapter)
	u.check(button.is_visible_in_tree() and not body.visible, "map is still primary %d" % chapter)
	_tap(button.get_global_rect().get_center())
	await u.frames(5)
	u.check(paused and body.is_visible_in_tree() and not sheet.get_node("Page/Plan").visible, "tap to read calls %d" % chapter)
	if not body.is_visible_in_tree() or heard.is_empty():
		return
	var last := heard[-1].split("    ")[-1]
	u.check(body.get_parsed_text().contains(last), "latest received line %d" % chapter)
	u.check(body.get_content_height() <= body.size.y + 1.0, "uncropped conversation %d" % chapter)
	if rendered and chapter in [1, 2]:
		await u.screenshot("calls_%d" % chapter)
	if chapter == 1:
		var earlier: Button = signature.get_node("Earlier")
		var later: Button = signature.get_node("Later")
		for i in 3:
			u.check(not earlier.disabled, "can turn back")
			_tap(earlier.get_global_rect().get_center())
			await u.frames(4)
			u.check(body.get_content_height() <= body.size.y + 1.0 and sheet.get_global_rect().encloses(body.get_global_rect()), "past calls fit")
		u.check(earlier.disabled and body.get_parsed_text().contains(heard[0].split("    ")[-1]), "oldest received line")
		_tap(later.get_global_rect().get_center())
		await u.frames(4)
		u.check(not earlier.disabled and not later.disabled, "forward page")
	u.check(is_equal_approx(before, film.transmission._remaining), "review never consumes the live call")
	_tap(button.get_global_rect().get_center())
	await u.frames(4)
	u.check(not body.visible and sheet.get_node("Page/Plan/Map/Chart").is_visible_in_tree(), "back to route %d" % chapter)


func _tap(at: Vector2) -> void:
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = at
		event.pressed = down
		root.push_input(event, true)


func _touch_controls(film: Node) -> void:
	var strip: Control = film.get_node("HudLayer/Film/Radio")
	var pause_button: Button = strip.get_node("Top/Auto")
	u.check(strip.get_node("Top").modulate.a < 0.1, "unobstructed first frame")
	_tap(pause_button.get_global_rect().get_center())
	await u.frames(3)
	u.check(not film.dialogue_held() and strip.get_node("Top").modulate.a > 0.9, "first tap reveals controls")
	_tap(pause_button.get_global_rect().get_center())
	var at: float = film.elapsed
	var held_lens: Transform3D = film.get_node("Camera").global_transform
	await u.frames(5)
	u.check(film.dialogue_held() and is_equal_approx(at, film.elapsed), "pause freezes clock")
	_tap(strip.get_node("Top/Record").get_global_rect().get_center())
	await u.frames(3)
	u.check(strip.reviewing() and strip._history.size() == 1, "review contains only heard lines")
	_tap(strip.get_node("Review/Sheet/Titlebar/Back").get_global_rect().get_center())
	await u.frames(2)
	u.check(not strip.reviewing() and film.dialogue_held() and is_equal_approx(at, film.elapsed), "back preserves explicit pause")
	u.check(held_lens.is_equal_approx(film.get_node("Camera").global_transform), "review does not move camera")
	_tap(pause_button.get_global_rect().get_center())
	await u.frames(4)
	u.check(not film.dialogue_held() and film.elapsed > at and film.elapsed - at < 0.31, "resume same take")
	_tap(strip.get_node("Top/Eye").get_global_rect().get_center())
	await u.frames(2)
	u.check(strip.clean and not film.get_node("HudLayer/Film/Skip").visible, "clean film")
	_tap(film.get_node("HudLayer/Film/Skip").get_global_rect().get_center())
	await u.frames(2)
	u.check(not strip.clean and film.active, "restoring controls cannot skip the film")


func _sample(film: Node, idx: int) -> void:
	film.play_order(idx, game.player)
	var total: float = 0.0
	var dialogue: AudioStreamPlayer = film.get_node("Dialogue")
	var lens: Camera3D = film.get_node("Camera")
	var helm: Node3D = film.get_node_or_null("Stage/Marine/Model/Armature/Skeleton3D/Helm")
	u.check((helm != null) == (idx == 53) and (film._battle != null) == (idx == 0), "only this take's cast")
	var label: Label = film.get_node("HudLayer/Film/Caption/Line")
	var speaker: Label = film.get_node("HudLayer/Film/Caption/Index")
	var bar: Control = film.get_node("HudLayer/Film/Time")
	u.check(dialogue.bus == &"Voice" and not dialogue.playing, "dedicated clean speech bus")
	for part: RefCounted in film._story.sequences[idx]:
		var key: String = part.id
		var duration: float = part.duration
		if total > 0.0 and key != "vitals":
			film._sample_timeline(total - 0.001, false)
			var previous := lens.global_transform
			var fov := lens.fov
			film._sample_timeline(total + 0.001, false)
			u.check(previous.origin.distance_to(lens.global_position) < 0.025
					and previous.basis.z.dot(lens.global_basis.z) > 0.9999
					and absf(fov - lens.fov) < 0.1, "continuous across " + key)
		elif key == "vitals":
			film._sample_timeline(total, false)
			u.check(film.get_node("HudLayer/Film/Shutter").color.a > 0.99, "impact covers wake")
		var line: AudioStreamWAV = part.stream
		u.check(not unique.has(key), "unique line " + key)
		unique.append(key)
		if line != null:
			var sample_rate := 44100 if idx == 0 else 24000
			var delay: float = film._story.FINN_DELAY if key == "vitals" else 0.11
			u.check(not line.stereo and line.mix_rate == sample_rate, "decoded mono " + key)
			u.check(
					line.get_length() > 0.7 and line.get_length() + delay + 0.13 < duration,
					"no truncated syllables " + key
			)
			u.check(line.loop_mode == AudioStreamWAV.LOOP_DISABLED, "one shot " + key)
			film._sample_timeline(total + 0.025)
			if key == "vitals":
				film._sample_timeline(total + delay - 0.05)
				u.check(not dialogue.playing, "wait for Seven to regain consciousness")
			film._sample_timeline(total + delay + 0.11)
			u.check(
					film._beat == part and dialogue.stream == line and dialogue.playing,
					"voice enters on cue " + key
			)
			film._pause_cues(true)
			u.check(dialogue.stream_paused, "pause on rotation")
			film._pause_cues(false)
			u.check(not dialogue.stream_paused, "resume dialogue")
		else:
			film._sample_timeline(total + 0.22)
			u.check(film._beat == part and not dialogue.playing, "no mismatched voice " + key)
		var screen: Array[Vector2] = []
		for fraction: int in [15, 48, 81]:
			var local: float = duration * fraction * 0.01
			film._sample_timeline(total + local)
			await process_frame
			if rendered:
				await RenderingServer.frame_post_draw
			u.check(
					is_equal_approx(bar.anchor_right, (total + local) / film._duration),
					"unbroken timing " + key
			)
			u.check(
					not label.text.is_empty() and not speaker.text.is_empty(),
					"subtitles on screen " + key
			)
			u.check(
					label.get_global_rect().end.y
					< film.get_viewport().get_visible_rect().size.y - 42,
					"caption above matte " + key
			)
			if helm != null and helm.is_visible_in_tree() and rendered:
				var point: Vector2 = (
						lens.unproject_position(helm.global_position)
						/ lens.get_viewport().get_visible_rect().size
				)
				hero_frames += 1
				screen.append(point)
				if (
						lens.is_position_behind(helm.global_position)
						or point.x < 0.33
						or point.x > 0.92
						or point.y < 0.055
						or point.y > 0.72
				):
					bad_frames.append("%s%d %s" % [key, fraction, str(point)])
			if rendered and fraction == (81 if key == "vitals" else 48) and key in ["vitals", "hit", "contact", "call", "answerme", "spring", "fortyeight", "route", "knockback"]:
				await u.screenshot("%02d_%s_%02d" % [idx, key, fraction])
		lines.append(
				{
					"id": key,
					"order": idx,
					"start": total,
					"duration": duration,
					"voice": line.get_length() if line else 0.0,
					"speaker": speaker.text,
					"subtitle": label.text,
					"framing": str(screen),
				}
		)
		total += duration
	u.check(is_equal_approx(film._duration, total), "full take duration")
	if idx == 0:
		film._sample_timeline(film._battle.HIT, false)
		await u.frames(2)
		var blade: Node3D = film._battle.get_node("Brute/HandR/BladeR")
		u.check(blade.global_position.distance_to(lens.global_position) < 0.45, "blade reaches visor on impact")
		if rendered and OS.get_cmdline_user_args().has("staging"):
			await u.screenshot("fight_550")
	else:
		film._sample_timeline(7.4, false)
		await u.frames(2)
		var count_facing := helm.global_basis.z.normalized()
		film._sample_timeline(14.6, false)
		await u.frames(2)
		u.check(count_facing.dot(helm.global_basis.z.normalized()) < 0.965, "Seven turns from the roll call to the window")

# Run the actual radio presenter for both route variants and task prompts.
func _check_field_audio(film: Node, chapter: int) -> void:
	var channel: Node = film.transmission
	var voice: AudioStreamPlayer = film.get_node("Dialogue")
	var prompts := {
		2: [],
		3: ["field.switch_west", "field.cart_down"],
		4: ["field.freight", "field.grate"],
		5: ["field.drop_span", "field.aboard", "field.reached", "field.safe"],
	}
	var keys: Array[String] = []
	for order: int in film._story.sequences:
		if order < chapter * 10 or order >= (chapter + 1) * 10 or order == 53:
			continue
		for beat in film._story.sequences[order]:
			channel.transmit([beat], voice)
			_check_field_take(channel, voice, beat.id)
			keys.append(beat.id)
	u.check(keys.size() == {2: 10, 3: 6, 4: 6, 5: 7}[chapter], "radio count %d" % chapter)
	for key: String in prompts[chapter]:
		channel.message(key, 1.8)
		_check_field_take(channel, voice, key)


func _check_field_take(channel: Node, voice: AudioStreamPlayer, key: String) -> void:
	for i in 4:
		channel.tick(0.05, true, 0.0)
	u.check(not voice.playing, key + " key before speech")
	for i in 4:
		channel.tick(0.05, true, 0.0)
	u.check(voice.playing and voice.stream.resource_path.ends_with("/" + key + ".wav"), key + " assigned voice")
	u.check(channel._duration > channel._voice_at + voice.stream.get_length() + 0.22, key + " clear tail")
	channel.tick(0.05, false, 0.0)
	u.check(voice.stream_paused, key + " holds on map")
	channel.clear_call()
	u.check(not voice.playing and not voice.stream_paused, key + " clean release")
