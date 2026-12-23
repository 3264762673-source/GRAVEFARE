extends "res://tests/seven/archive_route.gd"
## Exercise the hoist against the original D54 mover, audio transport and
## cutscene clock. The route check separately boards through the live mission.

var _rig: Node3D
var _lift: Node3D
var _loop: AudioStreamPlayer3D
var _pawl: AudioStreamPlayer3D
var _seat: AudioStreamPlayer3D


func _run() -> void:
	u = Util.new(self)
	await _enter_registry()
	if u.failures.is_empty():
		_lift = mission.lift
		_rig = _lift.get_node(^"RegistryDrive")
		_loop = _rig.get_node(^"Drum")
		_pawl = _rig.get_node(^"Dog")
		_seat = _rig.get_node(^"Berth")
		_sources()
		player.invulnerable = true
		await _run_car(true, mission.lift_down_seconds, "express")
		await _run_car(false, mission.lift_up_seconds, "occupied")
		await _run_car(true, mission.isolated_seconds, "isolated")
		await _interruptions()
		_lift.move_to_open(4.6)
		await u.frames(41)
		u.check(_loop.playing, "winch running on departure")
		game.open_main_menu()
		await u.frames(6)
		u.check(paused and _loop.stream_paused, "menu pauses the retained world")
		await game.start_induction(1)
		await u.frames(6)
		u.check(not is_instance_valid(_loop), "unloading level removes winch")
	u.finish("REGISTRY_SOUND_RESULT")


func _sources() -> void:
	for node: AudioStreamPlayer3D in [mission.lift_sound, _loop, _pawl, _seat]:
		var sample: AudioStreamWAV = node.stream
		u.check(node.bus == &"SFX" and node.playback_type == 1, node.name + " uses SFX bus")
		u.check(node.max_db <= -10.0 and node.max_distance < 26.0, node.name + " local and bounded")
		u.check(not sample.stereo and sample.mix_rate == (32000 if node == _loop else 44100), node.name + " mono source")
		u.check(not node.playing, node.name + " quiet at entry")
		if node != _loop:
			u.check(sample.loop_mode == AudioStreamWAV.LOOP_DISABLED, node.name + " transient")
	var loop_wave: AudioStreamWAV = _loop.stream
	u.check(loop_wave.format == AudioStreamWAV.FORMAT_16_BITS, "no lossy frame at loop")
	u.check(loop_wave.loop_mode == AudioStreamWAV.LOOP_FORWARD, "imported forward loop")
	u.check(
			loop_wave.data.size() == 128000 and is_equal_approx(loop_wave.get_length(), 2.0),
			"two-second source"
	)
	u.check(
			loop_wave.loop_end >= 63999
			and loop_wave.loop_end <= 64000
			and loop_wave.loop_begin == 0,
			"join within one sample of end"
	)
	if loop_wave.loop_mode == AudioStreamWAV.LOOP_FORWARD:
		_decode(loop_wave)


func _decode(sample: AudioStreamWAV) -> void:
	var decoder: AudioStreamPlayback = sample.instantiate_playback()
	decoder.start()
	var segment: int = roundi(sample.get_length() * AudioServer.get_mix_rate())
	var last: float = 0.0
	var seam: float = 0.0
	var energy: float = 0.0
	var remaining: int = segment * 2 + 1200
	var offset: int = 0
	while remaining > 0:
		var block: PackedVector2Array = decoder.mix_audio(1.0, mini(1024, remaining))
		if block.is_empty():
			break
		for sample_pair: Vector2 in block:
			if absi(offset % segment - 6) < 10 and offset > 100:
				seam = maxf(seam, absf(sample_pair.x - last))
			energy += sample_pair.x * sample_pair.x
			last = sample_pair.x
			offset += 1
		remaining -= block.size()
	var rms: float = sqrt(energy / maxi(offset, 1))
	u.data["seam"] = seam
	u.data["rms"] = rms
	u.check(remaining == 0, "decoder crosses two complete revolutions")
	u.check(rms > 0.10 and rms < 0.22 and seam < 0.045, "quiet joins at output sample rate")
	decoder.stop()


func _run_car(down: bool, seconds: float, label: String) -> void:
	if down:
		_lift.move_to_open(seconds)
	else:
		_lift.move_to_closed(seconds)
	mission.lift_sound.play()
	var played: AudioStreamPlayback
	var teeth: int = 0
	var moving: int = 0
	var audible: int = 0
	var low: float = INF
	var high: float = 0
	var seat_count: int = 0
	var paused_once: bool = false
	for tick: int in ceili(seconds * Engine.physics_ticks_per_second) + 30:
		await physics_frame
		if not _lift.is_moving():
			break
		if label == "express" and tick == 120:
			paused = true
			var progress: float = _lift.progress()
			await u.frames(12)
			u.check(
					_loop.stream_paused and _lift.progress() == progress,
					"pause freezes drum and travel"
			)
			paused = false
			paused_once = true
		if _pawl.has_stream_playback():
			var handle: AudioStreamPlayback = _pawl.get_stream_playback()
			if handle != null and handle != played:
				played = handle
				teeth += 1
		if tick > 4:
			moving += 1
			audible += int(_loop.playing)
			low = minf(_loop.pitch_scale, low)
			high = maxf(_loop.pitch_scale, high)
		if _seat.playing and tick > 90:
			seat_count += 1
	u.data[label] = [teeth, moving, audible, low, high, seat_count]
	u.check(paused_once or label != "express", "pause sampled at speed")
	u.check(not _lift.is_moving() and _lift.is_open() == down, label + " correct landing")
	u.check(teeth == 10, label + " ten mechanical stops")
	u.check(moving > 200 and audible >= moving - 2, label + " rolling all the way")
	u.check(high > low + 0.08 and high < 1.19, label + " eases pitch with travel")
	u.check(seat_count == 0 and _seat.playing, label + " latch only at dock")
	await u.frames(13)
	u.check(not _loop.playing and _seat.playing, label + " winch fades behind the lock")
	await u.frames(80)


func _interruptions() -> void:
	_lift.move_to_closed(4.6)
	await u.frames(53)
	u.check(_loop.playing, "empty recall rolls")
	_lift.snap_open()
	await u.frames(6)
	u.check(not _loop.playing and not _seat.playing, "restoring a moving car does not dock")
	_lift.snap_closed()
	_lift.move_to_open(0.0)
	await u.frames(5)
	u.check(not _loop.playing and not _seat.playing, "zero-time completion is silent")
	_lift.move_to_closed(4.6)
	await u.frames(52)
	mission.staging.emit(true)
	await u.frames(9)
	u.check(
			not _loop.playing and not _pawl.playing and not _seat.playing,
			"film silences moving car"
	)
	_lift.snap_closed()
	mission.staging.emit(false)
	await u.frames(12)
	u.check(not _loop.playing and not _seat.playing, "no delayed landing after a skip")
