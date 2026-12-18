extends "res://tests/induction/field_budget_ride.gd"
## The same real-time two-chapter pilot, with two meters after the field inserts.
## Capture in the isolated fixture only. Keep these timings out of clean comparisons.

const OUTPUTS: Array[StringName] = [&"Voice", &"Master"]

var _meters: Dictionary[StringName, AudioEffectCapture] = {}
var _files: Dictionary[StringName, FileAccess] = {}
var _frames_written: Dictionary[StringName, int] = {}
var _marks: Array[Dictionary] = []
var _maps: Array[Dictionary] = []


func _play() -> void:
	if not _film or AudioServer.get_driver_name() != "Dummy":
		u.check(false, "capture needs full scenes and the Dummy driver")
		return
	for bus: StringName in OUTPUTS:
		if AudioServer.get_bus_index(bus) < 0:
			u.check(false, "missing " + String(bus))
			return
		var dst: String = u.out_dir.path_join(String(bus) + ".f32")
		if FileAccess.file_exists(dst):
			u.check(false, "use an unused destination")
			return
		var output: FileAccess = FileAccess.open(dst, FileAccess.WRITE)
		if output == null:
			u.check(false, "cannot record " + String(bus))
			return
		_files[bus] = output
		_frames_written[bus] = 0
	await super._play()
	if not _meters.is_empty():
		_release()
		u.check(false, "missing report before meter release")
	for bus: StringName in OUTPUTS:
		var output: FileAccess = _files[bus]
		u.check(output.get_position() == _frames_written[bus] * 8, "PCM size " + String(bus))
		output.close()
	u.check(_maps.size() == 2 and _marks.size() == 30, "complete spoken route")
	u.data["dialogue"] = {
		"rate": int(AudioServer.get_mix_rate()),
		"frames": _frames_written,
		"maps": _maps,
		"lines": _marks,
	}


func _wait_level(path: String) -> bool:
	if not await super._wait_level(path):
		return false
	if not _meters.is_empty():
		u.check(false, "previous chapter still recording")
		return false
	var sound: Node = game.level.get_node("FieldSound")
	var inserts: int = AudioServer.get_bus_effect_count(0)
	u.check(
			inserts > 0 and AudioServer.get_bus_effect(0, inserts - 1) == sound.ceiling,
			"chapter limiter before Master tap"
	)
	for bus: StringName in OUTPUTS:
		var idx: int = AudioServer.get_bus_index(bus)
		var meter: AudioEffectCapture = AudioEffectCapture.new()
		meter.buffer_length = 5.0
		AudioServer.add_bus_effect(idx, meter)
		_meters[bus] = meter
	var map_name: String = "field_belfry" if path == game.induction_path else "field_foundry"
	_maps.append({ "level": map_name, "start": _frames_written.duplicate() })
	process_frame.connect(_flush_audio)
	return true


func _mark(event: String) -> void:
	super._mark(event)
	if not event.begins_with("voice "):
		return
	var key: String = event.trim_prefix("voice ")
	var voice: AudioStreamPlayer = orders.get_node("Dialogue")
	u.check(
			voice.playing
			and not voice.stream_paused
			and voice.bus == &"Voice"
			and voice.stream.resource_path == "res://audio/rail_english/" + key + ".wav",
			"live English stream " + key
	)
	var at: Dictionary[StringName, int] = {}
	for bus: StringName in OUTPUTS:
		at[bus] = _frames_written[bus] + _meters[bus].get_frames_available()
	_marks.append({ "key": key, "cut": orders.index, "at": at })


func _report(chapter: int) -> void:
	await super._report(chapter)
	_release()


func _flush_audio() -> void:
	for bus: StringName in _meters:
		var meter: AudioEffectCapture = _meters[bus]
		var n: int = meter.get_frames_available()
		if n > 0:
			var samples: PackedVector2Array = meter.get_buffer(n)
			_files[bus].store_buffer(samples.to_byte_array())
			_frames_written[bus] += samples.size()


func _release() -> void:
	process_frame.disconnect(_flush_audio)
	_flush_audio()
	for bus: StringName in _meters:
		var idx: int = AudioServer.get_bus_index(bus)
		var meter: AudioEffectCapture = _meters[bus]
		var slot: int = AudioServer.get_bus_effect_count(idx) - 1
		u.check(meter.get_discarded_frames() == 0, "unbroken recording " + String(bus))
		u.check(
				slot >= 0 and AudioServer.get_bus_effect(idx, slot) == meter,
				"last effect on " + String(bus)
		)
		for i: int in AudioServer.get_bus_effect_count(idx):
			if AudioServer.get_bus_effect(idx, i) == meter:
				AudioServer.remove_bus_effect(idx, i)
				break
	_maps.back()["end"] = _frames_written.duplicate()
	_meters.clear()
