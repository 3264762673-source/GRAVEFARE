extends SceneTree
## Inspect every timed shot on its own map, without skipping the stager.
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
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2]:
		game.start_induction(chapter)
		var film: Node = game.level.get_node("Orders")
		u.check(
				game.campaign_index == -1 and game.player.field_mode,
				"standalone field presentation"
		)
		u.check(film.index == (0 if chapter == 1 else 20), "chapter opening")
		await u.frames(23)
		u.check(film.active and not film.preparing and paused, "stage ready while gameplay held")
		film.set_process(false)
		for idx: int in film._story.sequences:
			if (idx >= 20) != (chapter == 2):
				continue
			await _sample(film, idx)
		film._finish()
		u.check(not film.get_node("Dialogue").playing, "no line left after the cut")
		for audio: AudioStreamPlayer in film.get_node("Rail").get_children():
			u.check(not audio.playing, "rail player stopped")
		game.open_main_menu()
		await u.frames(6)
	u.check(unique.size() == 32, "all performances sampled")
	u.check(bad_frames.is_empty(), "visor framed " + str(bad_frames))
	u.data["lines"] = lines
	u.data["hero_frames"] = hero_frames
	u.finish("FIELD_RAIL_STORY_RESULT")


func _sample(film: Node, idx: int) -> void:
	film.play_order(idx, game.player)
	var total: float = 0.0
	var dialogue: AudioStreamPlayer = film.get_node("Dialogue")
	var lens: Camera3D = film.get_node("Camera")
	var helm: Node3D = film.get_node("Stage/Marine/Model/Armature/Skeleton3D/Helm")
	var label: Label = film.get_node("HudLayer/Film/Caption/Line")
	var speaker: Label = film.get_node("HudLayer/Film/Caption/Index")
	var bar: Control = film.get_node("HudLayer/Film/Time")
	u.check(dialogue.bus == &"Voice" and not dialogue.playing, "dedicated clean speech bus")
	for part: RefCounted in film._story.sequences[idx]:
		var key: String = part.id
		var duration: float = part.duration
		var line: AudioStreamWAV = part.stream as AudioStreamWAV
		u.check(not unique.has(key), "unique line " + key)
		unique.append(key)
		u.check(line != null and not line.stereo and line.mix_rate == 24000, "decoded mono " + key)
		u.check(
				line.get_length() > 0.7 and line.get_length() + 0.24 < duration,
				"no truncated syllables " + key
		)
		u.check(line.loop_mode == AudioStreamWAV.LOOP_DISABLED, "one shot " + key)
		film._sample_timeline(total + 0.025)
		film._sample_timeline(total + 0.22 if key not in ["listen", "escape"] else total + 0.89)
		u.check(
				film._beat == part and dialogue.stream == line and dialogue.playing,
				"voice enters on cue " + key
		)
		film._pause_cues(true)
		u.check(dialogue.stream_paused, "pause on rotation")
		film._pause_cues(false)
		u.check(not dialogue.stream_paused, "resume dialogue")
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
			if helm.is_visible_in_tree() and rendered:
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
			if rendered and (fraction == 48 or OS.get_cmdline_user_args().has("all_frames")):
				await u.screenshot("%02d_%s_%02d" % [idx, key, fraction])
		lines.append(
				{
					"id": key,
					"order": idx,
					"start": total,
					"duration": duration,
					"voice": line.get_length(),
					"speaker": speaker.text,
					"subtitle": label.text,
					"framing": str(screen),
				}
		)
		total += duration
	u.check(is_equal_approx(film._duration, total), "duration equals sum of edits")
