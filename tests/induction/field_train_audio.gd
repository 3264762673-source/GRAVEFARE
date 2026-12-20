extends SceneTree
## Check the imported mono tracks and transport while the game is paused.

const LENGTHS: Dictionary[StringName, float] = {
	&"radio": 0.22,
	&"reply": 0.32,
	&"flood": 1.75,
	&"knock": 4.50,
	&"fare": 4.10,
	&"gate": 1.12,
	&"train": 2.80,
	&"distant": 1.45,
}

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FIELD_TRAIN_AUDIO_FAILURE ", label)


func _run() -> void:
	var scene: PackedScene = load("res://audio/last_train/TrainRadio.tscn")
	var rack: Node = scene.instantiate()
	root.add_child(rack)
	paused = true
	_check(rack.can_process(), "cinematic audio survives paused gameplay")
	_check(rack.get_child_count() == LENGTHS.size(), "fixed voice count")
	_check_story_cues()
	var bus: int = AudioServer.get_bus_index("SFX")
	_check(bus >= 0, "effects bus available")
	var before: float = AudioServer.get_bus_volume_db(bus)
	for key: StringName in LENGTHS:
		var voice: AudioStreamPlayer = rack.get_node(String(key).capitalize())
		var wav: AudioStreamWAV = voice.stream
		_check(voice.bus == &"SFX" and voice.max_polyphony == 1, "%s channel" % key)
		_check(voice.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "%s bus mix" % key)
		_check(not wav.stereo and wav.loop_mode == AudioStreamWAV.LOOP_DISABLED, "%s one shot" % key)
		_check(absf(wav.get_length() - LENGTHS[key]) < 0.012, "%s timing" % key)
		var peak: float = _decoded_peak(wav)
		_check(peak > -13.0 and peak < -3.0, "%s decoded peak %.1f dB" % [key, peak])
		_check(peak + voice.volume_db < -12, "%s headroom" % key)
		if key == &"knock":
			_check_contacts(wav, 2.58, 3.59, true)
			_check(voice.volume_db == rack.get_node("Flood").volume_db, "same water gain")
		elif key == &"fare":
			_check_contacts(wav, 1.34, 2.79, false)
			_check(peak + voice.volume_db < -17.0, "punch stays below the child's voice")
		rack.hold(true)
		rack.cue(key)
		_check(not voice.playing, "%s no new signal during rotation" % key)
		rack.hold(false)
		rack.cue(key)
		_check(voice.playing and not voice.stream_paused, "%s starts" % key)
		rack.hold(true)
		_check(voice.stream_paused, "%s suspended" % key)
		rack.hold(false)
		_check(voice.playing and not voice.stream_paused, "%s resumes" % key)
		rack.silence()
		_check(not voice.playing, "%s skip" % key)
	var knock: AudioStreamPlayer = rack.get_node("Knock")
	var fare: AudioStreamPlayer = rack.get_node("Fare")
	rack.cue(&"knock")
	var heard: AudioStreamPlayback = knock.get_stream_playback()
	rack.hold(true)
	rack.cue(&"reply")
	_check(knock.stream_paused, "review pauses the knock")
	rack.hold(false)
	_check(knock.playing and knock.get_stream_playback() == heard, "resume the original knock")
	rack.cue(&"reply")
	_check(not knock.playing, "the knocks stop when the window shot ends")
	rack.cue(&"fare")
	rack.cue(&"")
	_check(not fare.playing, "a silent cut leaves the ticket behind")
	rack.silence()
	var train: AudioStreamPlayer = rack.get_node("Train")
	var reply: AudioStreamPlayer = rack.get_node("Reply")
	rack.cue(&"train")
	rack.cue(&"reply")
	_check(train.playing and reply.playing, "radio can cross the track noise")
	rack.hold(true)
	rack.silence()
	_check(not train.playing and not reply.playing, "skip releases both voices")
	rack.cue(&"train")
	_check(train.playing and not train.stream_paused, "new cut after interruption")
	rack.silence()
	_check(is_equal_approx(before, AudioServer.get_bus_volume_db(bus)), "user volume preserved")
	paused = false
	rack.queue_free()
	await preload("res://tests/induction/film_audio.gd").release_mix(self)
	print("FIELD_TRAIN_AUDIO_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_story_cues() -> void:
	var story: RefCounted = load("res://game/induction/last_train_story.gd").new()
	var count: int = 0
	var fares: int = 0
	for order: int in story.sequences:
		for part: RefCounted in story.sequences[order]:
			if part.cue == &"knock":
				count += 1
				_check(order == 0 and part.id == "knockback", "Ellie waits for a reply")
				_check(part.duration >= LENGTHS[&"knock"], "allow both taps")
				_check(part.stream != null and part.stream.resource_path.ends_with("rail_english/prologue/knockback.wav"),
						"Ellie's new request for two taps")
			elif part.id in ["rising", "vent", "cool"]:
				_check(part.cue == &"flood", "%s keeps the water cue" % part.id)
			if part.cue == &"fare":
				fares += 1
				_check(order == 24 and part.id == "here", "fare belongs to the closing coach")
				_check(is_equal_approx(part.duration, LENGTHS[&"fare"]), "fare shot duration")
				_check(part.stream.resource_path.ends_with("rail_english/here.wav"), "child retained")
	_check(count == 1, "only one encounter at the window")
	_check(fares == 1, "only one brass punch")


func _check_contacts(wav: AudioStreamWAV, first: float, second: float, louder: bool) -> void:
	var playback: AudioStreamPlayback = wav.instantiate_playback()
	var rate: float = AudioServer.get_mix_rate()
	var previous: float = 0.0
	for at: float in [first, second]:
		playback.start(at - 0.05)
		var frames: PackedVector2Array = playback.mix_audio(1.0, ceili(0.15 * rate))
		playback.stop()
		var onset: int = -1
		var peak: float = 0.0
		for i: int in frames.size():
			var level: float = absf(frames[i].x)
			if onset < 0 and level > 0.04:
				onset = i
			peak = maxf(peak, level)
		_check(absf(onset / rate - 0.05) < 0.012, "contact at %.2f s" % at)
		var distinct: bool = peak > 1.4 * previous if louder else previous > 1.4 * peak
		_check(peak > 0.12 and (at == first or distinct), "distinct force at %.2f s" % at)
		previous = peak
	if not louder:
		playback.start(1.55)
		var gap: PackedVector2Array = playback.mix_audio(1.0, ceili(1.20 * rate))
		playback.stop()
		var floor_peak: float = 0.0
		for frame: Vector2 in gap:
			floor_peak = maxf(floor_peak, absf(frame.x))
		_check(gap.size() >= 1.19 * rate and floor_peak < 0.002, "words and glove have space")


func _decoded_peak(wav: AudioStreamWAV) -> float:
	var playback: AudioStreamPlayback = wav.instantiate_playback()
	var remaining: int = ceili(wav.get_length() * AudioServer.get_mix_rate())
	var peak: float = 0.0
	playback.start()
	while remaining > 0:
		var frames: PackedVector2Array = playback.mix_audio(1.0, 512)
		for frame: Vector2 in frames:
			peak = maxf(peak, absf(frame.x))
		if frames.size() != 512:
			break
		remaining -= frames.size()
	playback.stop()
	return linear_to_db(peak)
