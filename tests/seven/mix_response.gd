extends SceneTree
## Measure the loaded layout, including the actual shelf response. Never send
## the calibration pulse to speakers. This test requires the Dummy driver.

const TARGETS := {
	"SFX": [1.0, 0.0, -1.6, -2.1, -3.2, -3.6],
	"Music": [0.0, 0.0, -0.6, -0.85, -0.85, -0.85],
	"Ambience": [0.0, 0.0, -1.2, -1.75, -1.8, -1.8],
	"Voice": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
}
const FREQUENCIES := [80, 500, 2000, 4000, 8000, 16000]
const TRIM := {"Music": 3.0, "SFX": -3.0, "Ambience": 0.0, "Voice": 0.0}
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, what: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(what)


func _run() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		quit(2)
		return
	AudioServer.set_bus_mute(0, true)
	for child: String in ["Weapons", "Impacts", "Enemies", "UI"]:
		_check(AudioServer.get_bus_send(AudioServer.get_bus_index(child)) == &"SFX", child)
	var sample := AudioStreamWAV.new()
	var data := PackedByteArray()
	data.resize(32000)
	data.encode_s16(2048, 8192)
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	sample.mix_rate = int(AudioServer.get_mix_rate())
	sample.data = data
	var taps: Dictionary[String, AudioEffectCapture] = {}
	for bus: String in TARGETS:
		var meter := AudioEffectCapture.new()
		meter.buffer_length = 1.0
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), meter)
		taps[bus] = meter
		var player := AudioStreamPlayer.new()
		root.add_child(player)
		player.bus = bus
		player.stream = sample
		player.finished.connect(player.queue_free)
		player.play()
	for frame in 150:
		if taps["Voice"].get_frames_available() >= 12288:
			break
		await create_timer(0.01).timeout
	for bus: String in taps:
		var tap := taps[bus]
		var pcm := tap.get_buffer(tap.get_frames_available())
		var index := AudioServer.get_bus_index(bus)
		AudioServer.remove_bus_effect(index, AudioServer.get_bus_effect_count(index) - 1)
		_check(pcm.size() >= 8192 and tap.get_discarded_frames() == 0, "PCM " + bus)
		for i in FREQUENCIES.size():
			var step: float = TAU * FREQUENCIES[i] / sample.mix_rate
			var real := 0.0
			var imaginary := 0.0
			for j in pcm.size():
				real += pcm[j].x * cos(step * j)
				imaginary += pcm[j].x * sin(step * j)
			var db: float = linear_to_db(sqrt(real * real + imaginary * imaginary) / 0.25) - TRIM[bus]
			_check(absf(db - TARGETS[bus][i]) < 0.18, str(bus, " ", FREQUENCIES[i], " Hz ", db))
	await create_timer(0.3).timeout
	print("MIX_RESPONSE_RESULT checks=", checks, " failures=", failures)
	quit(int(failures > 0))
