extends "res://tests/induction/field_score_mix.gd"
## Rendered Dummy with film_audio=on. Default exercises the two codes and
## interruptions. Add mix=on to record all three maps' exchanges as f32 buses.

const RESULT = "MAIL_MIX_RESULT"
const COUNTS: Dictionary[int, int] = {
	30: 2, 31: 1, 32: 1, 33: 1,
	40: 1, 41: 1, 42: 6, 43: 1,
	50: 2, 51: 2, 52: 1, 53: 4,
}

var _film: Node
var _strip: Control
var _score: AudioStreamPlayer
var _dry: AudioStreamPlayer
var _takes: Array[Dictionary] = []
var _sources: Array[String] = []
var _recording: bool


func _run() -> void:
	u = Util.new(self)
	_recording = OS.get_cmdline_user_args().has("mix=on")
	if (
		not u.out_dir.is_absolute_path()
		or FileAccess.file_exists(u.out_dir.path_join("result.json"))
		or AudioServer.get_driver_name() != "Dummy"
		or not OS.get_cmdline_user_args().has("film_audio=on")
	):
		push_error("Use a fresh absolute CHECK_OUT, --audio-driver Dummy and film_audio=on.")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await FilmAudio.enter(self, u)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	await load("res://tests/seven/night_ticket.gd").open(game)
	game.touch.force_visible = true
	layers = game.get_node("AudioDirector/MusicSlot/MusicPlayer")
	layers.set_active_for_tests()
	rate = int(AudioServer.get_mix_rate())
	var settings: Dictionary = game.settings.volume.duplicate()
	if _recording:
		for bus: StringName in CHANNELS:
			var path: String = u.out_dir.path_join(String(bus) + ".f32")
			if FileAccess.file_exists(path):
				push_error("Capture already exists " + path)
				quit(2)
				return
			files[bus] = FileAccess.open(path, FileAccess.WRITE)
			frames[bus] = 0
	for chapter: int in [3, 4, 5]:
		await _chapter(chapter)
	u.check(_sources.size() == 12, "twelve different music cues")
	u.check(game.settings.volume == settings, "no user volume changes")
	u.data["rate"] = rate
	u.data["rendered"] = DisplayServer.get_name() != "headless"
	u.data["contacts"] = _takes
	u.data["sources"] = _sources
	if _recording:
		u.data["gain"] = {}
		u.data["frames"] = frames
		u.data["sections"] = sections
		for bus: StringName in CHANNELS:
			var i: int = AudioServer.get_bus_index(bus)
			u.data["gain"][bus] = AudioServer.get_bus_volume_db(i)
			files[bus].close()
		u.check(sections.size() == 12 and _takes.size() == 23, "all twelve cues and 23 contacts")
	layers.stop_music()
	u.finish(RESULT)


func _chapter(chapter: int) -> void:
	await game.start_induction(chapter)
	u.check(game.field_chapter() == chapter, "chapter %d" % chapter)
	_film = game.level.get_node("Orders")
	_strip = _film.get_node("HudLayer/Film/Radio")
	_score = game.level.get_node("FieldScore")
	_dry = _score.get_node("Foley")
	_score.contact_played.connect(_contact)
	u.check(_dry.bus == &"SFX" and _score.bus == &"Music", "separate volume controls")
	u.check(_dry.max_polyphony == 1 and _score.max_polyphony == 1, "two voices maximum")
	u.check(_dry.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "pausable dry voice")
	if _recording:
		for bus: StringName in CHANNELS:
			var tap: AudioEffectCapture = AudioEffectCapture.new()
			tap.buffer_length = 4.0
			AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), tap)
			taps[bus] = tap
	for id: int in range(10 * chapter, 10 * chapter + 4):
		if id != _film.index:
			_film.play_order(id, game.player)
		var start: int = _takes.size()
		if _recording:
			await _record(_film, _score, id)
			u.check(_takes.size() == start + COUNTS[id], "contact count %d" % id)
		else:
			await _until(0.24)
		var cue: AudioStreamOggVorbis = _score.stream as AudioStreamOggVorbis
		u.check(cue != null and (_recording or _score.playing), "Vorbis cue %d" % id)
		if cue == null:
			continue
		u.check(not cue.loop and absf(cue.get_length() - _film._duration) < 0.015, "length %d" % id)
		u.check(not _sources.has(cue.resource_path), "distinct music %d" % id)
		_sources.append(cue.resource_path)
		if not _recording and id in [42, 53]:
			await _interrupt(id, start)
	_film.skip()
	u.check(not _score.playing and not _dry.playing, "skip silences music and contacts")
	game.open_main_menu()
	for i in 8:
		await process_frame
		if _recording:
			_drain()
	if _recording:
		for bus: StringName in CHANNELS:
			var i: int = AudioServer.get_bus_index(bus)
			u.check(taps[bus].get_discarded_frames() == 0, "complete " + String(bus))
			for j in AudioServer.get_bus_effect_count(i):
				if AudioServer.get_bus_effect(i, j) == taps[bus]:
					AudioServer.remove_bus_effect(i, j)
					break


func _contact(key: StringName, second: float) -> void:
	var local: float = _film.elapsed - _film._line_end + _film._beat.duration
	u.check(_film._beat.id == key and _dry.playing, "on current line " + key)
	u.check(local >= second - 0.001 and local < second + 0.077, "on frame " + key)
	_takes.append({
		"order": _film.index, "key": key, "local": second, "clock": _film.elapsed,
		"clip": _dry.stream.resource_path.get_file(), "frame": frames.get(&"SFX", -1),
	})


func _until(at: float) -> void:
	for frame in 1800:
		if _film.active and not _film.preparing and _film.elapsed >= at:
			return
		await process_frame
	u.check(false, "timeout %.2f" % at)


func _tap(path: String) -> void:
	_strip.get_node(path).pressed.emit()


func _interrupt(id: int, start: int) -> void:
	var answer: bool = id == 53
	var key: StringName = &"answerme" if answer else &"code"
	var expected: PackedFloat32Array = PackedFloat32Array([2.62, 2.86, 3.16] if answer else [2.66, 2.90, 3.20])
	var taps_local: PackedFloat32Array = _score.contact_times(key)
	u.check(taps_local.slice(taps_local.size() - 3) == expected, "animation markers " + key)
	_tap("Top/Auto")
	if answer:
		_tap("Advance")
	var first: float = 7.22 if answer else 2.66
	var expected_count: int = 3 if answer else 5
	await _until(first + 0.021)
	u.check(_takes.size() == start + expected_count - 2, "first knock " + key)
	var phrase: AudioStreamPlayback = _dry.get_stream_playback()
	var sample: String = "glass_code.wav" if answer else "shell_code.wav"
	u.check(_dry.stream.resource_path.get_file() == sample, "single phrase " + key)
	var stamp: float = _film.elapsed
	_tap("Top/Record")
	_tap("Review/Sheet/Takes/First")
	for frame in 12:
		await process_frame
	u.check(_strip.reviewing() and _strip.get_node("Memory").playing, "voice replay " + key)
	u.check(_film.elapsed == stamp and _score.stream_paused and _dry.stream_paused, "log hold")
	u.check(_dry.get_stream_playback() == phrase, "history kept the original phrase " + key)
	_tap("Review/Sheet/Titlebar/Back")
	await _until(first + 0.30)
	u.check(_dry.playing and _dry.get_stream_playback() == phrase, "second tap " + key)
	await _until(first + 0.61)
	u.check(_dry.playing and _dry.get_stream_playback() == phrase, "third tap " + key)
	u.check(_takes.size() == start + expected_count, "one and only one full code " + key)
	for frame in 180:
		if _strip.waiting:
			break
		await process_frame
	u.check(_strip.waiting and _film.dialogue_held() and _score.stream_paused, "manual hold")
	_tap("Advance")
	await _until(8.97 if answer else 4.0)
	u.check(not _dry.playing and _takes.size() == start + expected_count, "no late knock")
	_tap("Top/Auto")
	# Replay over the same visible exchange. Cut away during the first rap.
	_film.play_order(id, game.player)
	await process_frame
	await _until(0.26)
	if answer:
		_tap("Advance")
	await _until(first + 0.02)
	var n: int = _takes.size()
	u.check(_dry.playing and n == start + 2 * expected_count - 2, "rearmed " + key)
	u.check(_dry.get_stream_playback() != phrase, "new phrase " + key)
	_tap("Advance")
	await process_frame
	u.check(not _dry.playing, "advance cancels the ringing phrase " + key)
	await _until(9.35 if answer else 4.42)
	u.check(not _dry.playing and _takes.size() == n, "rest of code dropped " + key)
