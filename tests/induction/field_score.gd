extends SceneTree
## Run the real field scenes. Verify all score handoffs including immediate
## replacement without a hide/show, rotation, skip, menu and teardown.

const Util = preload("res://tests/doom/check_util.gd")
const LAYERS: NodePath = ^"AudioDirector/MusicSlot/MusicPlayer"

var game: Node
var layers: Node
var u: RefCounted
var orders: Node
var score: AudioStreamPlayer
var heard: Array[String] = []
var rows: Array[Dictionary] = []
var bus: int
var setting: float
var scene_trim: float


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/theme/check")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	game.touch.force_visible = true
	layers = game.get_node(LAYERS)
	layers.set_active_for_tests()
	bus = AudioServer.get_bus_index(&"Music")
	setting = AudioServer.get_bus_volume_db(bus)
	var settings: Dictionary = game.settings.volume.duplicate()
	u.check(is_zero_approx(layers.film_gain_db()), "default game mix")
	await _chapter(1)
	await _chapter(2)
	u.check(heard.size() == 10, "distinct music for each of the ten radio exchanges")
	await _interruptions()
	u.check(game.settings.volume == settings, "user settings untouched")
	u.check(is_equal_approx(AudioServer.get_bus_volume_db(bus), setting), "bus trim held")
	u.data["cues"] = rows
	u.data["driver"] = AudioServer.get_driver_name()
	u.data["rendered"] = DisplayServer.get_name() != "headless"
	layers.stop_music()
	u.finish("FIELD_SCORE_RESULT")


func _enter(chapter: int) -> void:
	game.start_induction(chapter)
	score = game.level.get_node("FieldScore") as AudioStreamPlayer
	orders = game.level.get_node("Orders")
	scene_trim = score.volume_db
	u.check(score.stream_paused == orders.preparing, "opaque title delays score")
	u.check(score.bus == &"Music" and score.max_polyphony == 1, "one score on Music")
	u.check(score.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "Web stream")
	for i in 180:
		await process_frame
		if not orders.preparing and orders.elapsed > 0.37:
			break
	u.check(orders.active and score.playing and not score.stream_paused, "opening live")
	u.check(layers.is_playing_voice(&"explore"), "underlying loop held in sync")
	_check_trim()


func _check_trim() -> void:
	u.check(is_equal_approx(layers.film_gain_db(), score.get("gameplay_trim_db")), "trim settled")
	u.check(is_equal_approx(AudioServer.get_bus_volume_db(bus), setting), "no bus writes")
	for key: StringName in [&"explore", &"combat", &"overclock"]:
		var gain: float = layers.voice_levels()[key]
		u.check(gain <= -30.0, "running layers leave room for dialogue " + String(key))


func _chapter(chapter: int) -> void:
	await _enter(chapter)
	var landscape: Vector2i = root.size
	root.size = Vector2i(390, 844)
	await u.frames(6)
	var pos: float = score.get_playback_position()
	var held: float = orders.elapsed
	await u.frames(6)
	u.check(orders.elapsed == held and score.stream_paused, "portrait pauses both clocks")
	u.check(is_equal_approx(score.volume_db, scene_trim), "portrait restores transient gain")
	u.check(absf(score.get_playback_position() - pos) < 0.06, "score paused at note")
	_check_trim()
	root.size = landscape
	await u.frames(7)
	u.check(not score.stream_paused and orders.elapsed > held, "resumed in landscape")
	# Simulate a stalled or run-ahead audio cursor, without altering the film.
	var stamp: float = orders.elapsed
	var target: float = 0.0 if chapter == 1 else stamp + 1.2
	score.seek(target)
	for i in 70:
		await process_frame
		if (
				orders.elapsed > stamp + 0.15
				and absf(score.get_playback_position() - orders.elapsed) < 0.20
		):
			break
	u.check(orders.elapsed > stamp and orders.elapsed - stamp < 0.77, "film clock continued")
	u.check(
			absf(score.get_playback_position() - orders.elapsed) < 0.20,
			"lost device cursor recovered"
	)
	u.check(is_equal_approx(score.pitch_scale, 1.0), "preserved score pitch")
	for idx: int in orders._story.sequences:
		if (idx >= 20) != (chapter == 2):
			continue
		if orders.index != idx:
			orders.play_order(idx, game.player)
		await process_frame
		await process_frame
		var music: AudioStreamOggVorbis = score.stream as AudioStreamOggVorbis
		u.check(music != null and score.playing, "Vorbis playing at order %d" % idx)
		if music == null:
			continue
		u.check(not music.loop, "no repeat %d" % idx)
		u.check(not heard.has(music.resource_path), "unique variation %d" % idx)
		heard.append(music.resource_path)
		var seconds: float = orders._story.length_of(idx)
		u.check(absf(music.get_length() - seconds) < 0.015, "score duration %d" % idx)
		# Decode the actual imported tail, including the full homeward cadence.
		var playback: AudioStreamPlayback = music.instantiate_playback()
		playback.start(seconds - 1.0)
		var samples: PackedVector2Array = playback.mix_audio(
				1.0,
				int(AudioServer.get_mix_rate() * 0.94)
		)
		playback.stop()
		var peak: float = 0.0
		for frame: Vector2 in samples:
			peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
		u.check(peak > 0.008 and peak < 0.92, "last bar has signal and headroom %d" % idx)
		rows.append(
				{ "index": idx, "file": music.resource_path, "seconds": seconds, "tail_peak": peak }
		)
		_check_trim()
	if chapter == 1:
		orders.play_order(8, game.player)
		await u.frames(3)
		u.check(score.playing and score.stream == score.get("relay"), "short relay preserved")
		orders.play_order(1, game.player)
		await u.frames(26)
		u.check(
				not score.playing and is_zero_approx(layers.film_gain_db()),
				"tutorial gestures keep gameplay music"
		)
		orders.play_order(12, game.player)
	await u.frames(18)
	orders.skip()
	u.check(not score.playing and not score.stream_paused and not orders.active, "skip ends score")
	u.check(is_equal_approx(score.volume_db, scene_trim), "skip leaves voice gain intact")
	await u.frames(26)
	u.check(is_zero_approx(layers.film_gain_db()), "skip restores mix")
	u.check(layers.is_playing_voice(&"explore"), "explore loop survives")
	game.pause()
	await u.frames(4)
	u.check(not score.playing and is_zero_approx(layers.film_gain_db()), "normal pause")
	game.resume()
	await u.frames(3)
	u.check(not score.playing, "pause release does not replay score")
	game.open_main_menu()
	await u.frames(5)


func _interruptions() -> void:
	await _enter(1)
	layers.request_layer(&"combat", true)
	await u.frames(6)
	_check_trim()
	u.check(layers.current_layer() == &"combat", "music grid still switches")
	layers.play_stinger(&"death")
	u.check(not score.playing, "death stinger preempts film")
	u.check(is_equal_approx(score.volume_db, scene_trim), "stinger leaves voice gain intact")
	await u.frames(60)
	u.check(is_zero_approx(layers.film_gain_db()), "failure releases trim")
	await _enter(2)
	game.open_main_menu()
	await u.frames(65)
	u.check(not score.playing and is_zero_approx(layers.film_gain_db()), "menu replaces score")
	u.check(layers.current_layer() == &"menu", "menu music reached")
	await _enter(1)
	var old: WeakRef = weakref(score)
	game.start_induction(2)
	await u.frames(30)
	u.check(old.get_ref() == null, "old score freed")
	u.check(layers.film_gain_db() < -25.0, "incoming chapter owns trim")
	game.start_level(load(game.v2_level_path) as PackedScene, false)
	await u.frames(4)
	u.check(is_zero_approx(layers.film_gain_db()), "old campaign has no residual trim")
	u.check(not game.level.has_node("FieldScore"), "old campaign has no added stream")
