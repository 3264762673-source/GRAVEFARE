extends SceneTree
## Render with --audio-driver Dummy --disable-vsync. The regular score,
## victory tag and portrait voice all run on their actual mixer clocks.

const Util = preload("res://tests/doom/check_util.gd")
const LAYERS: NodePath = ^"AudioDirector/MusicSlot/MusicPlayer"

var u: RefCounted
var game: Node
var layers: Node
var morning: AudioStreamPlayer
var bus: int
var messages: Dictionary


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/morning/report")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "rendered check required")
		u.finish("SEVEN_MORNING_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	for i: int in 480:
		if not game.boot_loading():
			break
		await process_frame
	game.settings.can_save = false
	messages = JSON.parse_string(FileAccess.get_file_as_string("res://localization/messages.json")).messages
	u.data["language"] = GameText.language()
	if OS.get_cmdline_user_args().has("--language=ja"):
		u.check(GameText.language() == "ja", "Japanese launch")
	layers = game.get_node(LAYERS)
	layers.set_active_for_tests()
	bus = AudioServer.get_bus_index(&"Music")
	var level: float = AudioServer.get_bus_volume_db(bus)
	var settings: Dictionary = game.settings.volume.duplicate()
	game.start_induction(1)
	await _win(&"field_belfry")
	if morning == null:
		u.finish("SEVEN_MORNING_RESULT")
		return
	# Leave the report before the victory sound has had time to finish.
	_press(&"retry")
	await u.frames(3)
	u.check(not morning.playing and not morning.is_processing(), "retry cancels the waiting cue")
	await _win(&"field_belfry")
	await _listen("night_walk")
	_press(&"next")
	await u.frames(3)
	u.check(not morning.playing and not morning.is_processing(), "next stops the first loop")
	await _win(&"field_foundry")
	await _listen("night_walk", "foundry")
	# The fifth report is the only terminus. Use the same test policy as dawn_route.
	await load("res://tests/seven/night_ticket.gd").open(game)
	await game.start_induction(5)
	await u.frames(3)
	u.check(not morning.playing and not morning.is_processing(), "change stops the Foundry loop")
	u.check(game.field_chapter() == 5, "entered the last chapter")
	if game.field_chapter() != 5:
		u.finish("SEVEN_MORNING_RESULT")
		return
	await _win(&"field_dawn")
	await _listen("window_seat")
	_press(&"menu")
	await u.frames(5)
	u.check(not morning.playing and not morning.is_processing(), "menu stops the final loop")
	u.check(game.menus.main_menu_visible() and layers.is_playing_voice(&"menu"), "menu score")
	u.check(game.settings.volume == settings, "preferences preserved")
	u.check(is_equal_approx(level, AudioServer.get_bus_volume_db(bus)), "bus gain preserved")
	for sample: String in ["night_walk", "foundry", "window_seat"]:
		u.check(u.data.has(sample + "_verified"), "complete report checks for " + sample)
	u.data["driver"] = AudioServer.get_driver_name()
	u.data["rate"] = AudioServer.get_mix_rate()
	layers.stop_music()
	u.finish("SEVEN_MORNING_RESULT")


func _press(action: StringName) -> void:
	game.menus.v2_end_button(action).pressed.emit()


func _win(id: StringName) -> void:
	var orders: Node = game.level.get_node("Orders")
	var mission: Node = game.level.get_node("Mission")
	u.check(mission.stats.mission_id == id and game.player.alive, "entered " + id)
	if id == &"field_foundry":
		# Live calls have no film clock. Match the mission's radio cleanup at the exit.
		u.check(not orders.active and orders.index == 20, "Foundry starts with live radio")
		orders.finish_field(24)
	else:
		if id == &"field_dawn":
			# Run the actual last film and let its finished signal complete the mission.
			mission._finish()
		for i: int in 600:
			if not orders.preparing and orders.elapsed >= orders.skip_guard + 0.06:
				break
			await process_frame
		var score := game.level.get_node_or_null("FieldScore") as AudioStreamPlayer
		u.check(orders.active and orders.index == (53 if id == &"field_dawn" else 0), "film active")
		u.check(score != null and score.playing, "film score active before skip")
		orders.skip()
	await u.frames(5)
	u.check(not orders.active and not orders.get_node("Dialogue").playing, "radio closed")
	if id == &"field_dawn":
		u.check(mission.finished_run, "last film completed the mission")
	else:
		mission.completed.emit(mission.stats)
	await u.frames(2)
	var report: Control = game.menus.v2_end_panel()
	morning = report.get_node_or_null("Morning")
	u.check(morning != null and paused and report.is_visible_in_tree(), "paused portrait")
	if morning != null:
		u.check(not morning.playing and layers.is_playing_voice(&"stinger"), "victory first")
		u.check(morning.can_process() and morning.bus == &"Music", "Music bus during pause")
		u.check(morning.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "Web stream")
		u.check(morning.max_polyphony == 1 and morning.volume_db <= -8.0, "one quiet voice")


func _listen(cue: String, sample: String = "") -> void:
	if sample.is_empty():
		sample = cue
	var music: AudioStreamOggVorbis = morning.stream as AudioStreamOggVorbis
	u.check(music.resource_path.get_file() == cue + ".ogg", "variation " + cue)
	u.check(music.loop and is_zero_approx(music.loop_offset), "loop enabled")
	u.check(music.bpm == 72.0 and music.beat_count == 48 and music.bar_beats == 3, "meter")
	u.check(is_equal_approx(music.get_length(), 40.0), "loop length")
	var deadline: int = Time.get_ticks_msec() + 18000
	var overlap: bool = false
	var peak: float = -200.0
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not morning.playing:
			continue
		var levels: Dictionary = layers.voice_levels()
		overlap = overlap or layers.is_playing_voice(&"stinger")
		for voice: StringName in [&"explore", &"combat", &"overclock", &"menu"]:
			if layers.is_playing_voice(voice):
				overlap = overlap or levels[voice] > -79.0
				u.data[sample + "_silent_" + voice] = levels[voice]
		if morning.get_playback_position() > 0.16:
			peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(bus, 0))
		if morning.get_playback_position() > 1.2:
			break
	u.check(not overlap, "no competing score")
	u.check(morning.playing and not morning.is_processing(), "mixer owns the loop")
	var score := game.level.get_node_or_null("FieldScore") as AudioStreamPlayer
	if game.field_chapter() == 2:
		u.check(not game.level.has_node("FieldScore"), "Foundry is radio only")
	else:
		u.check(score != null and not score.playing, "film score out")
	u.check(not game.level.get_node("Orders/Dialogue").playing, "radio out")
	u.check(peak > -48.0 and peak < -6.0, "audible mix with headroom")
	u.data[sample + "_peak_db"] = peak
	if not morning.playing:
		return
	var playback: AudioStreamPlayback = morning.get_stream_playback()
	var original: String = GameText.language()
	var original_preview: String = GameText.language()
	var alternate: String = "en" if original == "ja" else "ja"
	_check_report(original)
	for code: String in [alternate, original]:
		var position: float = morning.get_playback_position()
		i18n.set_language(original_preview if code == original else code)
		await u.frames(2)
		_check_report(code)
		u.check(morning.playing and morning.get_stream_playback() == playback, "language refresh keeps current playback")
		u.check(morning.get_playback_position() + 0.05 >= position, "language refresh preserves playhead")
	await u.screenshot(sample)
	_verify_loop(music)
	await _mute_and_resume(playback)
	u.data[sample + "_verified"] = [original, alternate, original]


func _check_report(code: String) -> void:
	var panel: Control = game.menus.v2_end_panel()
	var chapter: int = game.field_chapter()
	var forward: Button = panel.get_node("%Next")
	u.check(GameText.language() == code and panel.is_visible_in_tree(), "report visible in " + code)
	u.check(panel.get_node("%Title").text == messages["through.win.%d" % chapter].translations[code], "localized title " + code)
	u.check(panel.get_node("%Mission").text == messages["through.badge.%d" % chapter].translations[code], "localized badge " + code)
	u.check(forward.visible == (chapter != 5), "Next is hidden only at the terminus")
	if chapter != 5:
		var label: String = messages["through.next"].translations[code]
		u.check(forward.text == label.format({"n": chapter + 1}), "localized next chapter " + code)


func _mute_and_resume(playback: AudioStreamPlayback) -> void:
	# Exercise the real slider API without writing a preference file.
	var old_volume: float = game.settings.volume[&"Music"]
	var allow_save: bool = game.settings.can_save
	game.settings.can_save = false
	game.settings.set_volume(&"Music", 0.0)
	await u.frames(4)
	u.check(AudioServer.is_bus_mute(bus), "settings mute the score")
	game.settings.set_volume(&"Music", old_volume)
	game.settings.can_save = allow_save
	await u.frames(3)
	u.check(not AudioServer.is_bus_mute(bus), "restore the audible setting")
	u.check(morning.get_stream_playback() == playback, "muting preserves the playhead")


func _verify_loop(music: AudioStreamOggVorbis) -> void:
	var decoder: AudioStreamPlayback = music.instantiate_playback()
	decoder.start()
	var rate: float = AudioServer.get_mix_rate()
	var n: int = roundi(music.get_length() * rate)
	var first: PackedVector2Array = decoder.mix_audio(1.0, 4096)
	var end: Vector2
	var left: int = n - first.size()
	while left > 0:
		var block: PackedVector2Array = decoder.mix_audio(1.0, mini(left, 4096))
		if block.is_empty():
			break
		end = block[-1]
		left -= block.size()
	var loop: PackedVector2Array = decoder.mix_audio(1.0, 4096)
	u.check(left == 0 and decoder.get_loop_count() == 1, "wrap after 48 beats")
	decoder.stop()
	u.check(end.distance_to(loop[0]) < 0.015, "no wrap spike")
	# 44.1 kHz exposes the actual encoded frames. Other device rates pass
	# through the engine resampler and may have fractional sample offsets.
	if rate == 44100.0:
		u.check(first.slice(512) == loop.slice(512), "sample-exact period")
