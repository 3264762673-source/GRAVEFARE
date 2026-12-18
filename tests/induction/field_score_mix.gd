extends SceneTree
## Radio suite in the game mix. Play every exchange on its own map
## (including the two mutually exclusive valve cues) without gameplay between
## them. Read only the project's buses, using the Dummy driver.
## Analyse with tools/field/grey_score_mix.py <CHECK_OUT>.

const Util = preload("res://tests/doom/check_util.gd")
const FilmAudio = preload("res://tests/induction/film_audio.gd")
const CHANNELS: Array[StringName] = [&"Master", &"Voice", &"Music", &"SFX"]

var game: Node
var u: RefCounted
var taps: Dictionary[StringName, AudioEffectCapture] = {}
var files: Dictionary[StringName, FileAccess] = {}
var frames: Dictionary[StringName, int] = {}
var sections: Array[Dictionary] = []
var rate: int
var layers: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/theme/record")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if AudioServer.get_driver_name() != "Dummy":
		u.check(false, "requires --audio-driver Dummy")
		u.finish("FIELD_SCORE_MIX_RESULT")
		return
	await FilmAudio.enter(self, u)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	layers = game.get_node("AudioDirector/MusicSlot/MusicPlayer")
	layers.set_active_for_tests()
	rate = int(AudioServer.get_mix_rate())
	for bus: StringName in CHANNELS:
		files[bus] = FileAccess.open(u.out_dir.path_join(String(bus) + ".f32"), FileAccess.WRITE)
		frames[bus] = 0
	for chapter: int in [1, 2]:
		game.start_induction(chapter)
		# Tap after the chapter's own limiter. Keep its mix settings intact.
		for bus: StringName in CHANNELS:
			var tap := AudioEffectCapture.new()
			tap.buffer_length = 4.0
			AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), tap)
			taps[bus] = tap
		var film: Node = game.level.get_node("Orders")
		var score: AudioStreamPlayer = game.level.get_node("FieldScore") as AudioStreamPlayer
		for id: int in film._story.sequences:
			if (id >= 20) != (chapter == 2):
				continue
			if id == 9:
				game.level.get_node("Belfry/Bell").toll()
			if film.index != id:
				film.play_order(id, game.player)
			await _record(film, score, id)
		film.skip()
		game.open_main_menu()
		for i in 8:
			await process_frame
			_drain()
		for bus: StringName in CHANNELS:
			var i: int = AudioServer.get_bus_index(bus)
			u.check(taps[bus].get_discarded_frames() == 0, "no dropped samples " + String(bus))
			for j in AudioServer.get_bus_effect_count(i):
				if AudioServer.get_bus_effect(i, j) == taps[bus]:
					AudioServer.remove_bus_effect(i, j)
					break
	u.data["rate"] = rate
	u.data["gain"] = {}
	u.data["frames"] = frames
	u.data["sections"] = sections
	for bus: StringName in CHANNELS:
		var i: int = AudioServer.get_bus_index(bus)
		u.data["gain"][bus] = AudioServer.get_bus_volume_db(i)
		files[bus].close()
	layers.stop_music()
	u.check(sections.size() == 10, "ten complete exchanges")
	u.finish("FIELD_SCORE_MIX_RESULT")


func _record(film: Node, score: AudioStreamPlayer, id: int) -> void:
	var end: int = Time.get_ticks_msec() + 120000
	var markers: Dictionary = {}
	var voices: Array[String] = []
	var max_delta: float = 0.0
	var jumps: int = 0
	var previous_audio: float = 0.0
	var previous_film: float = 0.0
	var cue: AudioStream = score.call("cue_for", id) as AudioStream
	var voice: AudioStreamPlayer = film.get_node("Dialogue") as AudioStreamPlayer
	# Leave the closing 0.08s of silence for the change of shot.
	while film.active and film.elapsed < film._duration - 0.08 and Time.get_ticks_msec() < end:
		await process_frame
		_drain()
		if film.preparing:
			continue
		if markers.is_empty():
			markers = frames.duplicate()
		if voice.playing and voice.stream != null and voice.stream.resource_path not in voices:
			voices.append(voice.stream.resource_path)
		if score.playing and not score.stream_paused and score.stream == cue:
			var at: float = score.get_playback_position()
			max_delta = maxf(max_delta, absf(at - film.elapsed))
			if absf((at - previous_audio) - (film.elapsed - previous_film)) > 0.14:
				jumps += 1
			previous_audio = at
			previous_film = film.elapsed
	u.check(Time.get_ticks_msec() < end, "suite timeout %d" % id)
	u.check(not markers.is_empty() and score.stream == cue, "cue started %d" % id)
	u.check(voices.size() == film._story.sequences[id].size(), "all radio takes %d" % id)
	var span: float = film.elapsed
	u.check(span >= film._duration - 0.12, "full exchange %d" % id)
	var row: Dictionary = {
		"order": id,
		"clock": span,
		"offset": markers,
		"end": frames.duplicate(),
		"voices": voices,
		"max_delta": max_delta,
		"jumps": jumps,
	}
	sections.append(row)
	print(
			"SCORE_SECTION ",
			id,
			" clock=",
			span,
			" frames=",
			frames[&"Master"],
			" drift=",
			max_delta
	)


func _drain() -> void:
	for bus: StringName in CHANNELS:
		var samples: int = taps[bus].get_frames_available()
		if samples > 0:
			files[bus].store_buffer(taps[bus].get_buffer(samples).to_byte_array())
			frames[bus] += samples
