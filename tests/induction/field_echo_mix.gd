extends "res://tests/induction/field_foundry_run.gd"
## Capture a normal foundry route using the game's own camera, actors and buses.
## Recording is enabled only by the test's explicit film_audio flag. Run with
## cuts=watch shots=off guide=on order=high_low or order=low_high and Dummy.

const STEMS: Array[StringName] = [&"SFX", &"Voice", &"Master"]
var _meters: Dictionary[StringName, AudioEffectCapture] = {}
var _outputs: Dictionary[StringName, FileAccess] = {}
var _counts: Dictionary[StringName, int] = {}
var _events_log: Array[Dictionary] = []
var _last_cut: int = -1
var _active: bool = false
var _voices: int = 0
var _audio_rate: int
var _emitters: Array[Node] = []
var _levels: Dictionary[StringName, float] = {}
var _cues: Array[StringName] = []


func _result_marker() -> String:
	return "FIELD_ECHO_MIX_RESULT"


func _enter(timed: bool) -> void:
	await super._enter(timed)
	_audio_rate = int(AudioServer.get_mix_rate())
	u.check(AudioServer.get_driver_name() == "Dummy", "isolated playback driver")
	u.check(OS.get_cmdline_user_args().has("film_audio=on"), "game mix enabled")
	u.check(not OS.get_cmdline_args().has("--fixed-fps"), "real time mixer")
	u.check(not u.out_dir.is_empty(), "record directory")
	if not u.failures.is_empty():
		u.finish(_result_marker())
		return
	for bus: StringName in STEMS:
		_outputs[bus] = FileAccess.open(u.out_dir.path_join(String(bus) + ".f32"), FileAccess.WRITE)
		_counts[bus] = 0
		_levels[bus] = AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))
		var tap := AudioEffectCapture.new()
		tap.buffer_length = 4.0
		AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), tap)
		_meters[bus] = tap
	_active = true
	var combat: Node = root.get_node("CombatEvents")
	combat.hit_landed.connect(_register_hit)
	combat.execution_started.connect(_stamp.bind("finisher").unbind(1))
	combat.execution_finished.connect(_stamp.bind("settled").unbind(1))
	mission.phase_changed.connect(_phase_step)
	var rack: Node = level.get_node("FieldSound")
	rack.accent.connect(_heard)
	for node: Node in rack.find_children("*", "Node", true, false):
		if node is AudioStreamPlayer or node is AudioStreamPlayer3D:
			_emitters.append(node)
	process_frame.connect(_drain)


func _register_hit(hit: RefCounted) -> void:
	if hit.attacker == player:
		_stamp("hit/%d/%s" % [hit.tier, hit.weapon_id])


func _phase_step(id: StringName) -> void:
	_stamp(String(id))


func _heard(id: StringName, tone: float, _place: Vector3) -> void:
	_cues.append(id)
	_stamp("sound/%s/%0.2f" % [String(id), tone])


func _stamp(label: String) -> void:
	if _active:
		_events_log.append(
				{
					"event": label,
					"at": _counts[&"Master"] + _meters[&"Master"].get_frames_available(),
					"world": snappedf(mission.stats.time, 0.001),
					"shot": snappedf(orders.elapsed, 0.001),
				}
		)


func _drain() -> void:
	var cut: int = orders.index if orders.active and not orders.preparing else -1
	if cut != _last_cut:
		_stamp("cut/%d" % cut)
		_last_cut = cut
	var polyphony: int = 0
	for voice: Node in _emitters:
		if voice.playing:
			polyphony += 1
	_voices = maxi(_voices, polyphony)
	for bus: StringName in STEMS:
		var n: int = _meters[bus].get_frames_available()
		if n > 0:
			_outputs[bus].store_buffer(_meters[bus].get_buffer(n).to_byte_array())
			_counts[bus] += n


func _journey() -> void:
	await super._journey()
	# Include the final tail so the meter can detect leaked dialogue.
	await create_timer(0.52, true, false, true).timeout
	process_frame.disconnect(_drain)
	_drain()
	_active = false
	for bus: StringName in STEMS:
		var idx: int = AudioServer.get_bus_index(bus)
		u.check(
				is_equal_approx(AudioServer.get_bus_volume_db(idx), _levels[bus]),
				"no gain changes " + String(bus)
		)
		u.check(_meters[bus].get_discarded_frames() == 0, "no dropped samples " + String(bus))
		for slot: int in AudioServer.get_bus_effect_count(idx):
			if AudioServer.get_bus_effect(idx, slot) == _meters[bus]:
				AudioServer.remove_bus_effect(idx, slot)
				break
		_outputs[bus].close()
	u.data["events"] = _events_log
	u.data["polyphony"] = _voices
	u.data["gain"] = _levels
	u.data["rate"] = _audio_rate
	u.data["frames"] = _counts
	u.check(_voices > 0 and _voices <= 4, "field accents stay below the voice cap")
	u.check(_counts[&"Master"] > 20 * _audio_rate, "captured a route")
	u.check(not orders.get_node("Dialogue").playing, "no radio after results")
	u.check(_emitters.size() == 8, "all field emitters counted")
	var low: bool = order[0] == &"low"
	u.check(_cues.count(&"vent") == int(not low), "one vent on high first")
	u.check(
			_cues.count(&"lift") == int(low) and _cues.count(&"deck") == int(low),
			"one lift on low first"
	)
	u.check(_cues.count(&"quench") == 1 and _cues.count(&"door") == 1, "coolant before door")
	for id: StringName in order:
		u.check(_cues.count(id) == 6, "six detents on " + String(id))
	var settlements: int = 0
	for event: Dictionary in _events_log:
		if event.event == "settled":
			settlements += 1
	u.check(_cues.count(&"release") == settlements, "one release per finished execution")
	u.check(_cues.count(&"contact") > 0, "combat impacts heard")
