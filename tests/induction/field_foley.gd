extends "res://tests/d54/m1_check.gd"
## Check the decoded one-shots and the time crossing logic through Orders.
## This test never changes volume or the global bus layout.


func _run() -> void:
	u = Util.new(self)
	u.out_dir = ProjectSettings.globalize_path("res://tmp/dusk/foley").path_join(DisplayServer.get_name())
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	game.touch.force_visible = true
	var sfx: int = AudioServer.get_bus_index("SFX")
	var before: float = AudioServer.get_bus_volume_db(sfx)
	game.start_induction()
	level = game.level
	player = game.player
	var shot: Node = level.get_node("Orders")
	var voice: AudioStreamPlayer = shot.get_node("CutFoley")
	await u.frames(19)
	shot.set_process(false)
	u.check(voice.max_polyphony == 1 and voice.bus == &"SFX", "one dedicated effects voice")
	u.check(voice.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "stream passes through the mix")
	u.check(voice.takes.size() == 6, "six one shots")
	var meters: Array[Dictionary] = []
	for stream: AudioStreamWAV in voice.takes:
		var label: String = stream.resource_path.get_file()
		u.check(not stream.stereo and stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "mono, no loop " + label)
		u.check(stream.get_length() > 0.25 and stream.get_length() < 0.75, "short duration " + label)
		var meter: Dictionary = _measure(stream)
		meters.append(meter)
		u.check(meter.peak_db < -3.0 and meter.peak_db > -9.0, "decoded sound with headroom " + label)
		u.check(meter.lead_ms < 10.0, "immediate attack " + label)
	var heard: Array[int] = []
	for order in 13:
		shot.play_order(order, player)
		var cues: Array = voice.BEATS[order]
		var unexpected: Array[int] = []
		for k in 101:
			var t: float = float(k) * 0.01
			# Sample Foley independently at all times, full skeleton at contact.
			var hit: bool = false
			for beat: Vector3 in cues:
				if t + 0.00001 >= beat.x and t - 0.00999 < beat.x:
					t = maxf(t, beat.x)
					hit = true
					shot._sample(t)
					u.check(voice.playing and voice.stream == voice.takes[int(beat.y)], "clip %d on time" % order)
					u.check(is_equal_approx(voice.pitch_scale, beat.z), "pitch %d" % order)
					heard.append(int(beat.y))
					voice.stop()
					shot._sample(t)
					u.check(not voice.playing, "same pose never retriggers")
					break
			if not hit:
				voice.sample(t)
				if voice.playing:
					unexpected.append(k)
		u.check(unexpected.is_empty(), "unexpected cue %d at %s" % [order, str(unexpected)])
		if order == 9:
			u.check(not shot.get_node("Sweep").playing and not shot.get_node("Confirm").playing, "unmasked toll")
	u.check(heard == [5, 0, 1, 1, 2, 0, 1, 5, 1, 3, 0, 1, 4, 1, 1, 2, 0, 5, 5],
			"nineteen authored gestures in order")
	shot.play_order(5, player)
	shot._sample(0.82)
	u.check(not voice.playing, "seek does not stack skipped beats")
	shot.play_order(1, player)
	shot._sample(0.12)
	shot._sample(0.23)
	shot._pause_cues(true)
	u.check(voice.stream_paused, "orientation pauses the cue")
	shot._pause_cues(false)
	u.check(not voice.stream_paused and voice.playing, "orientation resumes the cue")
	shot._skip_age = 1.0
	shot.skip()
	u.check(not voice.playing and not shot.active, "skip silences Foley immediately")
	u.check(is_equal_approx(before, AudioServer.get_bus_volume_db(sfx)), "preferences retained")
	u.data["meter"] = meters
	u.data["beats"] = heard
	game.open_main_menu()
	await u.frames(4)
	u.finish("FIELD_FOLEY_RESULT")


func _measure(stream: AudioStreamWAV) -> Dictionary:
	var voice: AudioStreamPlayback = stream.instantiate_playback()
	var rate: float = AudioServer.get_mix_rate()
	var frames: int = 0
	var first: int = -1
	var peak: float = 0.0
	voice.start(0)
	while frames < ceili(stream.get_length() * rate):
		var samples: PackedVector2Array = voice.mix_audio(1.0, 512)
		for sample: Vector2 in samples:
			peak = maxf(peak, absf(sample.x))
			if first < 0 and peak > 0.002:
				first = frames
			frames += 1
		if samples.size() < 512:
			break
	voice.stop()
	return {"name": stream.resource_path.get_file(), "peak_db": linear_to_db(peak),
			"lead_ms": first * 1000.0 / rate if first >= 0 else INF}
