extends SceneTree
## Exercise the six hand performances on a paused game clock. This probe
## decodes the actual imported samples and never writes to the game buses.

const MOMENTS: Dictionary[StringName, Array] = {
	&"promise": [[0.359, "fan"], [0.807, "webbing"]],
	&"window": [[0.309, "curl"], [0.770, "touch"]],
	&"late": [[0.126, "touch"], [0.708, "webbing"]],
	&"here": [[0.595, "fan"]],
	&"ticket": [[0.225, "curl"], [0.633, "touch"]],
	&"home": [[0.212, "cushion"], [0.607, "rest"], [0.748, "escapement"]],
}

var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("SEVEN_FOLEY_FAILURE ", label)


func _run() -> void:
	var scene: PackedScene = load("res://audio/seven_foley/Signals.tscn")
	var rack: Node = scene.instantiate()
	root.add_child(rack)
	paused = true
	var voice: AudioStreamPlayer = rack.get_node("Foley")
	var sfx: int = AudioServer.get_bus_index("SFX")
	var before: float = AudioServer.get_bus_volume_db(sfx)
	_check(voice.can_process(), "cinematics run while gameplay is paused")
	_check(voice.bus == &"SFX" and sfx >= 0, "obeys the effects slider")
	_check(voice.playback_type == AudioServer.PLAYBACK_TYPE_STREAM, "Web stream mix")
	_check(voice.max_polyphony == 1 and rack.get_child_count() == 1, "one dedicated voice")
	_check(rack.takes.size() == 7, "seven takes")
	var bytes: int = 0
	for stream: AudioStreamWAV in rack.takes:
		bytes += stream.data.size()
		_measure(stream)
	_check(bytes <= 40000, "compact imported resource payload")
	var events: int = 0
	for id: StringName in MOMENTS:
		var found: Array = []
		for i: int in 1001:
			var t: float = i * 0.001
			rack.frame(id, t)
			if not voice.playing:
				continue
			found.append([t, voice.stream.resource_path.get_file().get_basename()])
			_check(voice.volume_db <= -9.0 and voice.volume_db >= -18.0, "quiet near field")
			voice.stop()
			rack.frame(id, t)
			_check(not voice.playing, "same pose cannot retrigger")
		var expected: Array = MOMENTS[id]
		_check(found.size() == expected.size(), "cue count " + id)
		for i: int in mini(found.size(), expected.size()):
			# The key is stored as a 32-bit Vector4 component.
			_check(absf(found[i][0] - expected[i][0]) <= 0.00101, "contact " + id)
			_check(found[i][1] == expected[i][1], "material " + id)
		events += found.size()
	_check(events == 12, "all contacts")
	rack.reset()
	rack.frame(&"home", 0.7)
	rack.frame(&"home", 0.76)
	_check(not voice.playing, "seek past shutters stays silent")
	rack.frame(&"home", 0.2)
	_check(not voice.playing, "backwards seek")
	rack.frame(&"home", 0.22)
	_check(voice.playing, "normal advance after seek")
	rack.set_frozen(true)
	_check(voice.stream_paused, "review or portrait holds the active voice")
	rack.set_frozen(false)
	_check(voice.playing and not voice.stream_paused, "resume without restart")
	rack.frame(&"home", 0.91)
	_check(not voice.playing, "jump drops earlier sound")
	rack.frame(&"late", 0.11)
	rack.set_frozen(true)
	rack.frame(&"late", 0.13)
	_check(not voice.playing, "no new sound while frozen")
	rack.set_frozen(false)
	rack.frame(&"late", 0.13)
	_check(voice.playing, "unfreeze first contact")
	rack.frame(&"order_4", 0.0)
	_check(not voice.playing, "other shots have their own sound")
	rack.frame(&"here", 0.585)
	rack.frame(&"here", 0.6)
	rack.frame(&"here", NAN)
	_check(not voice.playing, "invalid pose silences the voice")
	rack.frame(&"window", 0.76)
	rack.frame(&"window", 0.78)
	_check(voice.playing and voice.stream == rack.takes[rack.Take.TOUCH], "chest contact")
	rack.set_frozen(true)
	rack.reset()
	_check(not voice.playing and not voice.stream_paused, "skip during review")
	rack.frame(&"window", 0.30)
	rack.frame(&"window", 0.32)
	_check(voice.playing, "fresh replay")
	_check(is_equal_approx(before, AudioServer.get_bus_volume_db(sfx)), "SFX volume unchanged")
	rack.reset()
	paused = false
	rack.queue_free()
	await process_frame
	await process_frame
	var output: String = OS.get_environment("CHECK_OUT")
	if not output.is_empty():
		var file: FileAccess = FileAccess.open(output.path_join("result.json"), FileAccess.WRITE)
		var data: Dictionary = {
			"checks": _checks,
			"failures": _failures,
			"events": events,
			"bytes": bytes,
		}
		file.store_string(JSON.stringify({ "ok": _failures == 0, "data": data }))
		file.close()
	print(
			"SEVEN_FOLEY_RESULT checks=%d failures=%d events=%d bytes=%d"
			% [
				_checks,
				_failures,
				events,
				bytes,
			]
	)
	quit(0 if _failures == 0 else 1)


func _measure(stream: AudioStreamWAV) -> void:
	var label: String = stream.resource_path.get_file()
	_check(not stream.stereo and stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, label)
	_check(stream.get_length() > 0.15 and stream.get_length() <= 0.6, "short " + label)
	var player: AudioStreamPlayback = stream.instantiate_playback()
	var rate: float = AudioServer.get_mix_rate()
	var peak: float = 0.0
	var energy: float = 0.0
	var lead: float = INF
	var count: int = 0
	player.start()
	while count < ceili(stream.get_length() * rate):
		var block: PackedVector2Array = player.mix_audio(1.0, 512)
		for pair: Vector2 in block:
			peak = maxf(peak, absf(pair.x))
			if peak > 0.002 and is_inf(lead):
				lead = count / rate
			energy += pair.x * pair.x
			count += 1
		if block.size() < 512:
			break
	player.stop()
	var peak_db: float = linear_to_db(peak)
	var rms_db: float = linear_to_db(sqrt(energy / maxi(1, count)))
	_check(peak_db > -8.5 and peak_db < -2.0, "peak " + label)
	_check(rms_db > -29.0 and rms_db < -16.0, "body " + label)
	_check(lead < 0.01, "immediate attack " + label)
	print(
			"SEVEN_FOLEY_METER %s peak=%.2f RMS=%.2f lead_ms=%.2f"
			% [
				label,
				peak_db,
				rms_db,
				lead * 1000.0,
			]
	)
