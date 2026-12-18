extends SceneTree
## AUD-04 mix check: delivered file hygiene, cue table, real CombatEvents routing,
## variant/concurrency/pump/pause behaviour, per-cue 3D attenuation and a sample-sum
## clipping estimate for the loudest plausible event stacks.
##
##   engine-cli check run --project <game> --script <game>/tests/audio/aud04_mix_check.gd --label AUD-04 --headless
##
## Prints AUD04_MIX_RESULT checks=N failures=M. It uses Godot's Dummy audio driver;
## this proves routing, levels and timing, not audibility.

const REQUIRED_CUES: Array[StringName] = [
	&"glock_shot", &"glock_mech", &"glock_mech_low", &"glock_tail",
	&"ak_shot", &"ak_tail", &"ak_tail_burst", &"ak_mech_low",
	&"mp133_shot", &"mp133_tail", &"mp133_pump",
	&"axe_swing", &"axe_hit", &"laseraxe_swing", &"laseraxe_hit",
	&"kick_swing", &"kick_hit", &"hit_flesh_light", &"hit_flesh_heavy",
	&"hit_weakpoint", &"kill_confirm", &"kill_glitch", &"gib_burst",
	&"dismember", &"explosion",
]

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}
var _library: SfxLibrary
var _cues: Dictionary = {}
var _wav: Dictionary = {}
var _files_cfg: Dictionary = {}
var _cue_cfg: Dictionary = {}
var _heard: Array[StringName] = []


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _run() -> void:
	_data["display"] = DisplayServer.get_name()
	_data["audio_driver"] = AudioServer.get_driver_name()
	_library = load("res://audio/sfx/SfxLibrary.tres") as SfxLibrary
	_expect(_library != null, "SfxLibrary loads")
	if _library == null:
		_finish()
		return
	_cues = _library.build_index()

	_check_buses()
	_check_cue_table()
	_check_files()
	_check_mix_estimate()
	await _check_events()
	await _check_attenuation()
	await _check_runtime_behaviour()
	_finish()


func _check_buses() -> void:
	var expected := {&"Impacts": -4.0, &"UI": -1.0, &"Voice": 0.5, &"Weapons": 0.0, &"SFX": 0.0}
	for bus: StringName in expected:
		var index: int = AudioServer.get_bus_index(bus)
		_expect(index >= 0, "bus %s exists" % bus)
		if index >= 0:
			_expect(is_equal_approx(AudioServer.get_bus_volume_db(index), float(expected[bus])),
				"%s bus volume %.1f dB (got %.1f)" % [bus, float(expected[bus]), AudioServer.get_bus_volume_db(index)])


func _check_cue_table() -> void:
	for id: StringName in REQUIRED_CUES:
		_expect(_cues.has(id), "cue %s exists" % id)
	var cases: Dictionary = {
		&"glock_shot": {"volume_db": -5.0, "max_voices": 4, "bus": &"Weapons", "streams": 4, "positional": false},
		&"ak_shot": {"volume_db": -5.0, "max_voices": 4, "bus": &"Weapons", "streams": 5, "positional": false},
		&"mp133_shot": {"volume_db": -6.0, "max_voices": 2, "bus": &"Weapons", "streams": 3, "positional": false},
		&"glock_tail": {"volume_db": -17.5, "max_voices": 2, "bus": &"Weapons"},
		&"ak_tail": {"volume_db": -20.0, "max_voices": 2, "bus": &"Weapons"},
		&"mp133_pump": {"volume_db": -6.0, "max_voices": 1, "bus": &"Weapons"},
		&"explosion": {"volume_db": -7.0, "max_voices": 2, "bus": &"Impacts", "streams": 2, "positional": true},
		&"hit_flesh_light": {"volume_db": -9.0, "max_voices": 4, "bus": &"Impacts", "streams": 4, "positional": true},
		&"hit_flesh_heavy": {"volume_db": -5.5, "max_voices": 4, "bus": &"Impacts", "streams": 4, "positional": true},
		&"hit_weakpoint": {"volume_db": -7.0, "max_voices": 3, "bus": &"Impacts", "streams": 3},
		&"kill_confirm": {"volume_db": -7.5, "max_voices": 3, "bus": &"Impacts", "streams": 4},
		&"gib_burst": {"volume_db": -7.5, "max_voices": 2, "bus": &"Impacts", "streams": 3},
		&"axe_hit": {"volume_db": -4.5, "max_voices": 3, "bus": &"Impacts", "positional": true},
		&"laseraxe_hit": {"volume_db": -4.5, "max_voices": 3, "bus": &"Impacts", "positional": true},
	}
	for id: StringName in cases:
		var cue: SfxCue = _cues.get(id) as SfxCue
		if cue == null:
			continue
		var want: Dictionary = cases[id]
		for key: String in want:
			match key:
				"volume_db":
					_expect(is_equal_approx(cue.volume_db, float(want[key])),
						"cue %s volume %.1f (got %.1f)" % [id, float(want[key]), cue.volume_db])
				"max_voices":
					_expect(cue.max_voices == int(want[key]), "cue %s max_voices %d (got %d)" % [id, int(want[key]), cue.max_voices])
				"bus":
					_expect(cue.bus == want[key], "cue %s bus %s (got %s)" % [id, want[key], cue.bus])
				"streams":
					_expect(cue.streams.size() == int(want[key]), "cue %s streams %d (got %d)" % [id, int(want[key]), cue.streams.size()])
				"positional":
					_expect(cue.positional == bool(want[key]), "cue %s positional %s" % [id, want[key]])


func _check_files() -> void:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://audio/sfx/sfx_manifest.json"))
	_expect(manifest.get("task", "").contains("AUD-04"), "manifest records the AUD-04 pass")
	var files: Dictionary = manifest.get("files", {})
	_files_cfg = files
	_cue_cfg = manifest.get("cues", {})
	var changed: int = 0
	for rel: String in files:
		var rec: Dictionary = files[rel]
		if str(rec.get("changed_by", "")) != "AUD-04":
			continue
		changed += 1
		var info: Dictionary = _load_wav(rel)
		_expect(str(info["error"]).is_empty(), "%s parses as RIFF/WAVE (%s)" % [rel, info["error"]])
		var stream: AudioStreamWAV = load("res://audio/sfx/" + rel) as AudioStreamWAV
		_expect(stream != null, "%s loads as WAV" % rel)
		if stream == null:
			continue
		_expect(int(info["channels"]) == 1, "%s mono (got %d)" % [rel, int(info["channels"])])
		_expect(int(info["rate"]) == 44100, "%s 44.1 kHz (got %d)" % [rel, int(info["rate"])])
		_expect(int(info["bits"]) == 16, "%s PCM16 (got %d)" % [rel, int(info["bits"])])
		_expect(stream.loop_mode == AudioStreamWAV.LOOP_DISABLED, "%s one-shot" % rel)
		var seconds: float = float(info["samples"].size()) / float(info["rate"])
		_expect(seconds > 0.05 and seconds < 2.0, "%s length %.3f" % [rel, seconds])
		var samples: PackedFloat32Array = info["samples"]
		var stat: Dictionary = _stats(samples)
		_expect(float(stat["peak"]) <= 0.95, "%s peak %.3f <= -0.45 dBFS" % [rel, float(stat["peak"])])
		_expect(absf(float(stat["dc"])) <= 0.002, "%s DC %.5f" % [rel, float(stat["dc"])])
		_expect(float(stat["first"]) <= 0.01 and float(stat["last"]) <= 0.01, "%s zero edges" % rel)
	_expect(changed >= 70, "AUD-04 changed file count %d >= 70" % changed)
	_data["changed_files"] = changed


func _check_mix_estimate() -> void:
	var gun_db: float = _cue_peak_db(&"glock_shot")
	var heavy_db: float = _cue_peak_db(&"hit_flesh_heavy")
	var kill_db: float = _cue_peak_db(&"kill_confirm")
	_expect(gun_db > heavy_db + 3.0, "glock is >3 dB above heavy hit (%.1f vs %.1f)" % [gun_db, heavy_db])
	_expect(gun_db > kill_db + 4.0, "glock is >4 dB above kill confirm (%.1f vs %.1f)" % [gun_db, kill_db])
	var glock_stack: float = _stack_peak_db([&"glock_shot", &"glock_mech", &"hit_flesh_heavy",
		&"kill_confirm", &"kill_glitch", &"gib_burst"])
	var shotgun_stack: float = _stack_peak_db([&"mp133_shot", &"mp133_tail", &"hit_flesh_heavy",
		&"kill_confirm", &"kill_glitch", &"gib_burst"])
	_expect(glock_stack <= -0.5, "glock kill stack %.2f dBFS <= -0.5" % glock_stack)
	_expect(shotgun_stack <= -0.5, "shotgun kill stack %.2f dBFS <= -0.5" % shotgun_stack)
	_data["mix"] = {"glock_db": gun_db, "heavy_db": heavy_db, "kill_db": kill_db,
		"glock_stack_db": glock_stack, "shotgun_stack_db": shotgun_stack}


func _check_events() -> void:
	var director: AudioDirector = (load("res://audio/AudioDirector.tscn") as PackedScene).instantiate() as AudioDirector
	director.allow_dummy_driver = true
	root.add_child(director)
	await process_frame
	director.cue_played.connect(func(id: StringName, _p: Vector3, _s: bool) -> void: _heard.append(id))
	var bus: Node = root.get_node(^"CombatEvents")
	_expect(bus != null, "CombatEvents present")
	if bus == null:
		director.queue_free()
		return
	var cases: Array = [
		["glock shot", func() -> void: bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY),
			[&"glock_shot", &"glock_mech", &"glock_tail"]],
		["ak shot", func() -> void: bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY),
			[&"ak_shot", &"ak_tail"]],
		["mp133 shot", func() -> void: bus.emit_signal(&"weapon_fired", &"mp133", Transform3D.IDENTITY),
			[&"mp133_shot", &"mp133_tail"]],
		["axe swing", func() -> void: bus.emit_signal(&"melee_swung", &"axe"), [&"axe_swing"]],
		["laser swing", func() -> void: bus.emit_signal(&"melee_swung", &"laser_axe"), [&"laseraxe_swing"]],
		["kick miss", func() -> void: bus.emit_signal(&"kicked", false), [&"kick_swing"]],
		["kick hit", func() -> void: bus.emit_signal(&"kicked", true), [&"kick_swing", &"kick_hit"]],
		["axe hit", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"axe", 2, true, false)), [&"axe_hit"]],
		["laser hit", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"laser_axe", 2, true, false)), [&"laseraxe_hit"]],
		["light hit", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"glock17", 1, false, false)), [&"hit_flesh_light"]],
		["heavy hit", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"glock17", 2, false, false)), [&"hit_flesh_heavy"]],
		["weakpoint", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"glock17", 2, false, true)),
			[&"hit_flesh_heavy", &"hit_weakpoint"]],
		["kill", func() -> void: bus.emit_signal(&"enemy_killed", null, _hit(&"glock17", 3, false, false)),
			[&"kill_confirm", &"kill_glitch"]],
		["overkill", func() -> void: bus.emit_signal(&"enemy_killed", null, _hit(&"glock17", 4, false, false)),
			[&"kill_confirm", &"kill_glitch", &"gib_burst"]],
		["limb kill", func() -> void: bus.emit_signal(&"enemy_killed", null, _hit(&"axe", 3, true, false, &"arm_r")),
			[&"kill_confirm", &"kill_glitch", &"dismember"]],
		["explosion", func() -> void: bus.emit_signal(&"explosion", Vector3(0, 1, -5), 4.0), [&"explosion"]],
	]
	for case: Array in cases:
		_heard.clear()
		director._last_start.clear()
		var fire: Callable = case[1]
		fire.call()
		var expected: Array = case[2]
		for id: StringName in expected:
			_expect(_heard.has(id), "%s -> %s (heard %s)" % [case[0], id, _heard])
		# Respect each cue's min_interval_ms when firing cases back-to-back.
		await create_timer(0.04).timeout
	# A melee swing must not play a hit.
	_heard.clear()
	bus.emit_signal(&"melee_swung", &"axe")
	_expect(not _heard.has(&"axe_hit"), "swing alone has no hit cue")
	# 3D voices actually receive the explosion profile.
	var voices: Array = director._active.get(&"explosion", [])
	_expect(not voices.is_empty(), "explosion voice started")
	if not voices.is_empty():
		var p3: AudioStreamPlayer3D = (voices[0] as Array)[0] as AudioStreamPlayer3D
		_expect(p3 != null and is_equal_approx(p3.unit_size, 14.0), "explosion unit_size 14")
		_expect(p3 != null and is_equal_approx(p3.max_distance, 90.0), "explosion max_distance 90")
	director.stop_all()
	director.queue_free()
	await process_frame


func _check_attenuation() -> void:
	var director: AudioDirector = (load("res://audio/AudioDirector.tscn") as PackedScene).instantiate() as AudioDirector
	director.allow_dummy_driver = true
	root.add_child(director)
	await process_frame
	var explosion: Dictionary = director.cue_attenuation(&"explosion")
	var heavy: Dictionary = director.cue_attenuation(&"hit_flesh_heavy")
	var footstep: Dictionary = director.cue_attenuation(&"footstep_metal")
	_expect(is_equal_approx(float(explosion["unit_size"]), 14.0), "explosion attenuation unit 14")
	_expect(is_equal_approx(float(explosion["max_distance"]), 90.0), "explosion attenuation distance 90")
	_expect(is_equal_approx(float(heavy["unit_size"]), 7.0), "impact attenuation unit 7")
	_expect(is_equal_approx(float(heavy["max_distance"]), 55.0), "impact attenuation distance 55")
	_expect(is_equal_approx(float(footstep["unit_size"]), 8.0), "world attenuation unit 8")
	_expect(is_equal_approx(float(footstep["max_distance"]), 60.0), "world attenuation distance 60")
	director.queue_free()
	await process_frame


func _check_runtime_behaviour() -> void:
	var director: AudioDirector = (load("res://audio/AudioDirector.tscn") as PackedScene).instantiate() as AudioDirector
	director.allow_dummy_driver = true
	root.add_child(director)
	await process_frame
	director.cue_played.connect(func(id: StringName, _p: Vector3, _s: bool) -> void: _heard.append(id))
	var bus: Node = root.get_node(^"CombatEvents")
	# Low magazine: 12 shots still normal, 13th raises the mechanical layer.
	director.reset_state()
	bus.emit_signal(&"reload_started", &"glock17", false)
	bus.emit_signal(&"reload_finished", &"glock17")
	_heard.clear()
	for i: int in 12:
		bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY)
	_expect(not _heard.has(&"glock_mech_low"), "12 glock shots keep normal mechanical layer")
	_heard.clear()
	bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY)
	_expect(_heard.has(&"glock_mech_low"), "13th glock shot raises low-mag layer")
	# AK: 21 shots normal, 22nd low; burst tail after a 3-shot burst.
	director.reset_state()
	bus.emit_signal(&"reload_started", &"ak74n", false)
	bus.emit_signal(&"reload_finished", &"ak74n")
	_heard.clear()
	var ak_levels: Array[float] = []
	for i: int in 3:
		bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY)
		var voices: Array = director._active.get(&"ak_shot", [])
		if not voices.is_empty():
			ak_levels.append((voices[voices.size() - 1][0] as AudioStreamPlayer).volume_db)
	_expect(ak_levels.size() == 3 and ak_levels[1] > ak_levels[0] + 0.2 and ak_levels[2] > ak_levels[1] + 0.2,
		"AK burst rises per shot (%s)" % [str(ak_levels)])
	for i: int in 18:
		bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY)
	_expect(not _heard.has(&"ak_mech_low"), "21 AK shots keep normal mechanical layer")
	_heard.clear()
	bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY)
	_expect(_heard.has(&"ak_mech_low"), "22nd AK shot raises low-mag layer")
	_heard.clear()
	bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY)
	bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY)
	await create_timer(0.2).timeout
	_expect(_heard.has(&"ak_tail_burst"), "AK burst-end tail after >=3 shots")
	# MP-133 auto pump and gameplay pump suppression.
	director.reset_state()
	_heard.clear()
	bus.emit_signal(&"weapon_fired", &"mp133", Transform3D.IDENTITY)
	await create_timer(0.36).timeout
	_expect(_heard.has(&"mp133_pump"), "MP-133 auto pump after 0.32 s")
	# Let the auto-pump duplicate guard (600 ms) expire before the gameplay-step case.
	await create_timer(0.7).timeout
	director.reset_state()
	_heard.clear()
	director._auto_pump_ms = -100000
	bus.emit_signal(&"weapon_fired", &"mp133", Transform3D.IDENTITY)
	bus.emit_signal(&"reload_step", &"mp133", &"pump")
	await create_timer(0.4).timeout
	_expect(_heard.count(&"mp133_pump") == 1, "gameplay pump suppresses the automatic one (heard %s)" % [str(_heard)])
	# Overclock (infinite ammo) never raises the low-mag layer.
	director.reset_state()
	bus.emit_signal(&"overclock_started")
	_heard.clear()
	for i: int in 30:
		bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY)
	_expect(not _heard.has(&"glock_mech_low"), "overclock does not raise low-mag layer")
	bus.emit_signal(&"overclock_ended")
	# Pause: world voices stop processing, UI keeps processing.
	bus.emit_signal(&"player_damaged", 10.0, Vector3.FORWARD, &"spammer")
	director.play_ui(&"confirm")
	await process_frame
	paused = true
	await process_frame
	await process_frame
	var hurt: Array = director._active.get(&"player_hurt", [])
	var ui: Array = director._active.get(&"ui_confirm", [])
	_expect(not hurt.is_empty() and (hurt[0] as Array)[0].can_process() == false, "world voice pauses with tree")
	_expect(not ui.is_empty() and (ui[0] as Array)[0].can_process(), "UI voice keeps processing while paused")
	paused = false
	director.stop_all()
	director.queue_free()
	await process_frame


func _hit(weapon: StringName, tier: int, melee: bool, weak: bool, region: StringName = &"torso") -> HitInfo:
	var info := HitInfo.new()
	info.weapon_id = weapon
	info.tier = tier
	info.is_melee = melee
	info.is_weakpoint = weak
	info.region = region
	info.position = Vector3(0, 1.4, -3)
	info.killed = tier >= HitInfo.TIER_KILL
	return info


func _load_wav(rel: String) -> Dictionary:
	if _wav.has(rel):
		return _wav[rel]
	var info: Dictionary = {"error": "", "channels": 0, "rate": 0, "bits": 0, "samples": PackedFloat32Array()}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes("res://audio/sfx/" + rel)
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		info["error"] = "not RIFF/WAVE"
		_wav[rel] = info
		return info
	var pos: int = 12
	var data_off: int = -1
	var data_len: int = 0
	while pos + 8 <= bytes.size():
		var chunk: String = bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size: int = int(bytes.decode_u32(pos + 4))
		var body: int = pos + 8
		if chunk == "fmt " and size >= 16:
			info["channels"] = bytes.decode_u16(body + 2)
			info["rate"] = bytes.decode_u32(body + 4)
			info["bits"] = bytes.decode_u16(body + 14)
		elif chunk == "data":
			data_off = body
			data_len = size
		pos = body + size + (size & 1)
	if data_off < 0 or data_len <= 0:
		info["error"] = "no data chunk"
		_wav[rel] = info
		return info
	var pairs: int = data_len / 2
	var samples := PackedFloat32Array()
	samples.resize(pairs)
	for i: int in pairs:
		samples[i] = float(bytes.decode_s16(data_off + i * 2)) / 32768.0
	info["samples"] = samples
	_wav[rel] = info
	return info


func _pcm_samples(rel: String) -> PackedFloat32Array:
	return _load_wav(rel)["samples"] as PackedFloat32Array


func _stats(samples: PackedFloat32Array) -> Dictionary:
	var peak: float = 0.0
	var total: float = 0.0
	for v: float in samples:
		peak = maxf(peak, absf(v))
		total += v
	return {"peak": peak, "dc": total / maxf(1.0, float(samples.size())),
		"first": absf(samples[0]) if samples.size() > 0 else 0.0,
		"last": absf(samples[samples.size() - 1]) if samples.size() > 0 else 0.0}


func _bus_gain_db(bus_name: StringName) -> float:
	var index: int = AudioServer.get_bus_index(bus_name)
	return AudioServer.get_bus_volume_db(index) if index >= 0 else 0.0


func _cue_peak_db(id: StringName) -> float:
	var cue: SfxCue = _cues.get(id) as SfxCue
	var peak: float = 0.0
	var rels: Array = _cue_cfg[String(id)]["files"]
	for rel: String in rels:
		peak = maxf(peak, float(_stats(_pcm_samples(rel))["peak"]))
	var gain: float = cue.volume_db + _bus_gain_db(cue.bus)
	return linear_to_db(peak) + gain


func _stack_peak_db(ids: Array[StringName]) -> float:
	var streams: Array[PackedFloat32Array] = []
	var gains: Array[float] = []
	var length: int = 0
	for id: StringName in ids:
		var cue: SfxCue = _cues.get(id) as SfxCue
		var best: PackedFloat32Array
		var best_peak: float = -1.0
		var rels: Array = _cue_cfg[String(id)]["files"]
		for rel: String in rels:
			var samples: PackedFloat32Array = _pcm_samples(rel)
			var p: float = float(_stats(samples)["peak"])
			if p > best_peak:
				best_peak = p
				best = samples
		streams.append(best)
		gains.append(db_to_linear(cue.volume_db + _bus_gain_db(cue.bus)))
		length = maxi(length, best.size())
	var buffer := PackedFloat32Array()
	buffer.resize(length)
	for i: int in length:
		buffer[i] = 0.0
	for k: int in streams.size():
		var samples: PackedFloat32Array = streams[k]
		var gain: float = gains[k]
		for i: int in samples.size():
			buffer[i] += samples[i] * gain
	return linear_to_db(float(_stats(buffer)["peak"]))


func _finish() -> void:
	_data["failures"] = _failures
	print("AUD04_MIX_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f: String in _failures:
		print("  FAIL ", f)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	quit()
