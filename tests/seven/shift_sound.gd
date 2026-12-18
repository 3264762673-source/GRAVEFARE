extends "res://tests/seven/day_audio.gd"
## Exercise both signal orders at the armour boundary. Use a pure armour
## break so the breath timer cannot keep an unfinished recovery alive.

var _base_rail: float
var _base_floor: float
var _base_beacon: float


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	game.settings.can_save = false
	game.settings.set_value(&"impact_detail", true)
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"camera_strength", 0.0)
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"SFX", 1.0)
	player.invulnerable = false
	_cast = game.get_node("RelayCast")
	_sound = _cast.get_node("ImpactSound")
	_base_rail = _sound.rail.max_db
	_base_floor = _sound.slab.max_db
	_base_beacon = _sound.answer.max_db
	await u.frames(3)
	_left = -player.global_basis.x
	_front = -player.global_basis.z
	var listen: String = _arg("listen", "off")
	if listen in ["on", "master"]:
		if listen == "master":
			await _capture_master()
		else:
			await _capture_pairs()
		game.open_main_menu()
		await u.frames(4)
		u.finish("SHIFT_MASTER_RESULT" if listen == "master" else "SHIFT_MIX_RESULT")
		return
	var prior: float = Engine.time_scale
	for first: bool in [false, true]:
		Engine.time_scale = 0.25 if first else 1.0
		await _overlap(first)
	Engine.time_scale = prior
	_interruptions()
	if _arg("film_audio", "off") == "on":
		await _order_cut()
	game.open_main_menu()
	await u.frames(3)
	u.finish("SHIFT_SOUND_RESULT")


func _relay_cues(at: Vector3) -> void:
	_cast.released.emit(at)
	_cast.reflected.emit(at, &"metal", 1.0)
	_cast.reflected.emit(at + _left, &"stone", 0.5)


func _gains(trim: float) -> void:
	u.check(is_equal_approx(_sound.rail.max_db, _base_rail + trim), "near steel ceiling")
	u.check(is_equal_approx(_sound.slab.max_db, _base_floor + trim), "near stone ceiling")
	u.check(is_equal_approx(_sound.launch.volume_db, -5.0 + trim), "release gain")
	u.check(is_equal_approx(_sound.rail.volume_db, -3.0 + trim), "full steel bounce")
	var half: float = linear_to_db(0.5) - 3.0 + trim
	u.check(is_equal_approx(_sound.slab.volume_db, half), "half-strength stone bounce")


func _check_beacon(trim: float) -> void:
	_check_scan(-8.0 + trim)
	u.check(is_equal_approx(_sound.answer.max_db, _base_beacon + trim), "near scan ceiling")


func _overlap(break_first: bool) -> void:
	_fresh()
	var at: Vector3 = player.eye_position() + _front * 1.5
	if break_first:
		_hurt(_left, 24.0)
	_relay_cues(at)
	_cast._pulse(at)
	if not break_first:
		_check_beacon(0.0)
		_gains(0.0)
		_hurt(_left, 24.0)
	_check_voice("Fracture", _left, -1.0)
	_check_beacon(-9.0)
	_gains(-6.0)
	u.check(_sound.launch.playing and _sound.rail.playing and _sound.slab.playing, "cues kept")
	u.check(_sound.rail.global_position.is_equal_approx(at), "steel bearing retained")
	u.check(_sound.slab.global_position.is_equal_approx(at + _left), "stone bearing retained")
	u.check(is_equal_approx(_sound.slab.pitch_scale, 1.035), "bounce weight retains pitch")
	await u.frames(8)
	_gains(-6.0)
	await u.frames(4)
	var gain: float = _sound.rail.volume_db
	u.check(gain > -9.0 and gain < -3.0, "ring returns gradually after the crack")
	_cast.reflected.emit(at, &"metal", 1.0)
	u.check(is_equal_approx(_sound.rail.volume_db, gain), "new bounce joins the recovery")
	await u.frames(5)
	_gains(0.0)
	u.check(not _sound.is_physics_processing(), "recovery sleeps after a pure break")
	# The existing tail must not jump louder when the next scan becomes eligible.
	u.check(is_equal_approx(_sound.answer.max_db, _base_beacon - 9.0), "no tail swell")
	_cast._pulse(at)
	_check_beacon(0.0)


func _interruptions() -> void:
	_fresh()
	_relay_cues(player.eye_position() + _front)
	_cast._pulse(player.eye_position() + _front)
	for i: int in 2:
		player.set_armor_capacity(24.0)
		_hurt(_left, 24.0)
		_gains(-6.0)
		_check_beacon(-9.0)
	game.settings.set_value(&"impact_detail", false)
	u.check(not _sound.answer.playing and _sound.answer.max_db == _base_beacon, "restore disabled scan")
	u.check(_sound.rail.playing and not _sound.crack.playing, "detail off preserves relay")
	_gains(0.0)
	game.settings.set_value(&"impact_detail", true)
	player.set_armor_capacity(24.0)
	_hurt(_left, 24.0)
	_cast._pulse(player.eye_position() + _front)
	_check_beacon(-9.0)
	game.settings.set_volume(&"SFX", 0.0)
	u.check(_sound.answer.max_db == _base_beacon, "muting restores the scan ceiling")
	u.check(_silent(), "mute clears all active cues")
	game.settings.set_volume(&"SFX", 1.0)
	_relay_cues(player.eye_position() + _front)
	_gains(0.0)


## film_audio=on enables the real director pools on the Dummy driver.
func _order_cut() -> void:
	_fresh()
	var director: Node = game.get_node("AudioDirector")
	var tail: Node = director.play_cue(&"ak_tail")
	_cast._pulse(player.eye_position() + _front)
	await u.frames(3)
	var previous: Array[Node] = [_sound.answer, tail]
	for id: StringName in [&"explosion", &"blast_big"]:
		var voices: Array = director._active.get(id, [])
		u.check(not voices.is_empty(), "relay starts %s" % id)
		if not voices.is_empty():
			previous.append(voices.back()[0])
	game.pause()
	await u.frames(2)
	for voice: Node in previous:
		u.check(voice.stream_paused, "menu holds %s" % voice.name)
	game.resume()
	await u.frames(2)
	for voice: Node in previous:
		u.check(voice.playing, "menu returns %s" % voice.name)
	var belfry: bool = u.data["chapter"] == 1
	var line: AudioStreamPlayer = film.get_node("Dialogue")
	var gain: float = line.volume_db
	var ui: Node = director.play_cue(&"ui_rank")
	mission._begin(mission.Step.RELAY if belfry else mission.Step.COOLING)
	u.check(ui != null and ui.playing, "UI keeps its own pool")
	await u.frames(24)
	var clip: String = "arrival" if belfry else "cool"
	u.check(paused and film.active and line.playing and not line.stream_paused, "order speaks")
	u.check(line.stream.resource_path == "res://audio/rail_english/%s.wav" % clip, "chapter line")
	u.check(line.bus == &"Voice" and line.volume_db == gain, "dialogue mix retained")
	film.skip()
	await u.frames(3)
	u.check(not paused and not line.playing and pad.visible, "skip returns control")
	for voice: Node in previous:
		u.check(not voice.playing and not voice.stream_paused, "no old %s after order" % voice.name)


## Capture the Impacts bus before the SFX limiter. Keep the two versions on
## the same clock and gain. These samples can exceed 1.0 on the float bus.
## The capture insert follows the field limiter and precedes the user fader.
## Keep the fader at unity and preserve the ordinary mix on every bus.
func _capture_master() -> void:
	var bus: int = AudioServer.get_bus_index(&"Master")
	var index: int = AudioServer.get_bus_effect_count(bus)
	var limiter: AudioEffectHardLimiter = level.get_node("FieldSound").ceiling
	var ready: bool = (
			AudioServer.get_driver_name() == "Dummy" and "--fixed-fps" not in OS.get_cmdline_args()
			and _arg("film_audio", "off") == "on" and limiter != null and index > 0
			and AudioServer.get_bus_effect(bus, index - 1) == limiter
			and AudioServer.is_bus_effect_enabled(bus, index - 1)
			and not AudioServer.is_bus_bypassing_effects(bus) and not AudioServer.is_bus_mute(bus)
			and is_zero_approx(AudioServer.get_bus_volume_db(bus))
	)
	u.check(ready, "rendered real-time mix with the field limiter at the end of Master")
	if not ready:
		return
	var capture: AudioEffectCapture = AudioEffectCapture.new()
	capture.buffer_length = 3.0
	AudioServer.add_bus_effect(bus, capture)
	await create_timer(0.7).timeout
	var position: Vector3 = player.eye_position() + _front * 1.5
	var trim: float = _sound.relay_duck_db
	u.check(is_equal_approx(trim, 6.0), "six decibels of relay attenuation")
	var peaks: Array[float] = []
	for clip: int in 3:
		var peak: float = await _take(capture, position, clip, trim, "master_")
		peaks.append(peak)
		u.check(is_finite(peak) and peak > -60.0, "audible Master samples %d" % clip)
		u.check(peak <= limiter.ceiling_db + 0.01 and peak < 0.0, "limited Master peak %d" % clip)
	AudioServer.remove_bus_effect(bus, index)
	u.check(AudioServer.get_bus_effect_count(bus) == index, "removed only the meter")
	u.data["rate"] = AudioServer.get_mix_rate()
	u.data["relay_duck_db"] = trim
	u.data["ceiling_db"] = limiter.ceiling_db
	u.data["master_peaks_dbfs"] = peaks


func _capture_pairs() -> void:
	if AudioServer.get_driver_name() != "Dummy" or "--fixed-fps" in OS.get_cmdline_args():
		u.check(false, "use the real-time Dummy mix clock")
		return
	var bus: int = AudioServer.get_bus_index(&"Impacts")
	var capture: AudioEffectCapture = AudioEffectCapture.new()
	capture.buffer_length = 3.0
	var index: int = AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus, capture)
	var baseline: float = _sound.relay_duck_db
	u.data["rate"] = AudioServer.get_mix_rate()
	await create_timer(0.7).timeout
	var position: Vector3 = player.eye_position() + _front * 1.5
	for clip: int in 3:
		var before: float = await _take(capture, position, clip, 0.0)
		var after: float = await _take(capture, position, clip, baseline)
		print("SHIFT_MIX clip=", clip, " before_db=", before, " after_db=", after)
		u.check(is_finite(before) and is_finite(after), "non-silent samples")
		u.check(before - after > 0.5, "near contact leaves more room for the fracture")
	for distance: float in [0.45, 1.0, 3.0]:
		await _capture_beacon(capture, distance)
	AudioServer.remove_bus_effect(bus, index)


func _capture_beacon(capture: AudioEffectCapture, distance: float) -> void:
	# The normal overlap test exercises the full pulse. For this measurement
	# isolate its scanned signal from the independent explosion layer. Stop
	# the fracture immediately after applying real damage in either order.
	var peaks: Array[float] = []
	var targets: Array[Node3D] = []
	for order: int in 3:
		_fresh()
		await create_timer(0.12).timeout
		capture.clear_buffer()
		var at: Vector3 = player.camera.global_position - player.camera.global_basis.z * distance
		if order == 1:
			_hurt(_left, 24.0)
		_cast.scanned.emit(at, targets)
		if order == 2:
			_hurt(_left, 24.0)
		_sound.crack.stop()
		_check_beacon(0.0 if order == 0 else -9.0)
		await create_timer(0.62).timeout
		var frames: int = capture.get_frames_available()
		u.check(frames > AudioServer.get_mix_rate() * 0.46, "scan duration")
		u.check(capture.get_discarded_frames() == 0, "scan buffer intact")
		var peak: float = 0.0
		for frame: Vector2 in capture.get_buffer(frames):
			peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
		u.check(peak > 0.01, "retained scan")
		peaks.append(linear_to_db(peak))
	for priority: int in [1, 2]:
		u.check(peaks[0] - peaks[priority] > 6.0, "audible trim at %.2f m" % distance)
	u.check(absf(peaks[1] - peaks[2]) < 0.5, "similar level in either order")
	u.data["scan_%.2f" % distance] = peaks
	print("SHIFT_BEACON distance=", distance, " peaks_db=", peaks)


func _take(
		capture: AudioEffectCapture, at: Vector3, clip: int, trim: float, prefix: String = ""
) -> float:
	_fresh()
	_sound.relay_duck_db = trim
	await create_timer(0.15).timeout
	capture.clear_buffer()
	# Launch plays immediately, but the spatial fracture starts at a physics
	# step. Leave that step a full mix interval so both enter the same block.
	var deadline: int = Time.get_ticks_msec() + 1000
	while capture.get_frames_available() == 0 and Time.get_ticks_msec() < deadline:
		await process_frame
	u.check(capture.get_frames_available() > 0, "received lead mixer block")
	_hurt(_left, 24.0)
	match clip:
		0: _cast.reflected.emit(at, &"metal", 1.0)
		1: _cast.released.emit(at)
		2: _relay_cues(at)
	await create_timer(1.12).timeout
	var n: int = capture.get_frames_available()
	u.check(n > AudioServer.get_mix_rate() and capture.get_discarded_frames() == 0, "complete mix")
	var samples: PackedVector2Array = capture.get_buffer(n)
	var name: String = prefix + "%d_%s.f32" % [clip, "before" if trim == 0.0 else "after"]
	var file: FileAccess = FileAccess.open(u.out_dir.path_join(name), FileAccess.WRITE)
	if file == null:
		u.check(false, "writable CHECK_OUT for " + name)
		return -INF
	file.store_buffer(samples.to_byte_array())
	file.close()
	var peak: float = 0.0
	for frame: Vector2 in samples:
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	return linear_to_db(peak)
