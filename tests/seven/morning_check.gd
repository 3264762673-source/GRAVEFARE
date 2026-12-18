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
	await _listen("window_seat")
	_press(&"menu")
	await u.frames(5)
	u.check(not morning.playing and not morning.is_processing(), "menu stops the final loop")
	u.check(game.menus.main_menu_visible() and layers.is_playing_voice(&"menu"), "menu score")
	u.check(game.settings.volume == settings, "preferences preserved")
	u.check(is_equal_approx(level, AudioServer.get_bus_volume_db(bus)), "bus gain preserved")
	u.data["driver"] = AudioServer.get_driver_name()
	u.data["rate"] = AudioServer.get_mix_rate()
	layers.stop_music()
	u.finish("SEVEN_MORNING_RESULT")


func _press(action: StringName) -> void:
	game.menus.v2_end_button(action).pressed.emit()


func _win(id: StringName) -> void:
	var orders: Node = game.level.get_node("Orders")
	for i: int in 600:
		if not orders.preparing and orders.elapsed >= orders.skip_guard + 0.06:
			break
		await process_frame
	orders.skip()
	await u.frames(5)
	var mission: Node = game.level.get_node("Mission")
	u.check(not orders.active and not orders.get_node("Dialogue").playing, "skip closes the radio")
	u.check(mission.stats.mission_id == id and game.player.alive, "entered " + id)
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


func _listen(cue: String) -> void:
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
				u.data[cue + "_silent_" + voice] = levels[voice]
		if morning.get_playback_position() > 0.16:
			peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(bus, 0))
		if morning.get_playback_position() > 1.2:
			break
	u.check(not overlap, "no competing score")
	u.check(morning.playing and not morning.is_processing(), "mixer owns the loop")
	u.check(not game.level.get_node("FieldScore").playing, "film score out")
	u.check(not game.level.get_node("Orders/Dialogue").playing, "radio out")
	u.check(peak > -48.0 and peak < -6.0, "audible mix with headroom")
	u.data[cue + "_peak_db"] = peak
	if not morning.playing:
		return
	var playback: AudioStreamPlayback = morning.get_stream_playback()
	var catalog: Script = load("res://addons/gamewave_sdk/platform/ui/localization/i18n.gd")
	catalog.language_changed.emit()
	await u.frames(2)
	u.check(morning.get_stream_playback() == playback, "language refresh keeps current playback")
	await u.screenshot(cue)
	_verify_loop(music)
	await _mute_and_resume(playback)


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
