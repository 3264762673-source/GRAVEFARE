extends SceneTree
## AUD-01 headless check: bus layout, cue library integrity, event -> cue mapping.
##   engine-cli check run --project <game> --script <game>/tests/audio/aud01_director_check.gd --label AUD-01 --headless
## Writes $CHECK_OUT/result.json and prints AUD01_DIRECTOR_RESULT checks=N failures=M.

const SUSTAINED: Array[StringName] = [&"saw_idle_loop", &"saw_cut_loop", &"chaingun_spin_loop"]
const REQUIRED_BUSES: Dictionary = {
	&"Music": &"Master", &"SFX": &"Master", &"Weapons": &"SFX", &"Impacts": &"SFX",
	&"Enemies": &"SFX", &"UI": &"SFX", &"Ambience": &"Master", &"Voice": &"Master",
}

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _run() -> void:
	# 1. Bus layout (project default_bus_layout.tres is loaded at startup).
	for bus_name: StringName in REQUIRED_BUSES:
		var index: int = AudioServer.get_bus_index(bus_name)
		_expect(index >= 0, "bus %s exists" % bus_name)
		if index >= 0:
			_expect(AudioServer.get_bus_send(index) == REQUIRED_BUSES[bus_name],
				"bus %s sends to %s (got %s)" % [bus_name, REQUIRED_BUSES[bus_name], AudioServer.get_bus_send(index)])
	_data["bus_count"] = AudioServer.bus_count

	# 2. Library integrity.
	var library: SfxLibrary = load("res://audio/sfx/SfxLibrary.tres") as SfxLibrary
	_expect(library != null, "SfxLibrary loads")
	if library == null:
		_finish()
		return
	var stream_count: int = 0
	var ids: Dictionary = {}
	for cue: SfxCue in library.cues:
		_expect(cue != null and cue.id != &"", "cue has id")
		if cue == null:
			continue
		_expect(not ids.has(cue.id), "cue id unique: %s" % cue.id)
		ids[cue.id] = true
		_expect(not cue.streams.is_empty(), "cue %s has streams" % cue.id)
		_expect(AudioServer.get_bus_index(cue.bus) >= 0, "cue %s bus %s exists" % [cue.id, cue.bus])
		for stream: AudioStream in cue.streams:
			stream_count += 1
			var wav := stream as AudioStreamWAV
			_expect(wav != null, "cue %s stream is WAV" % cue.id)
			if wav != null:
				_expect(not wav.stereo, "cue %s stream mono" % cue.id)
				if cue.id in SUSTAINED:
					_expect(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD, "cue %s sustained" % cue.id)
					_expect(wav.loop_begin < wav.loop_end, "cue %s loop range" % cue.id)
				else:
					_expect(wav.loop_mode == AudioStreamWAV.LOOP_DISABLED, "cue %s one-shot" % cue.id)
				_expect(wav.get_length() > 0.02 and wav.get_length() < 6.0, "cue %s length %.2f" % [cue.id, wav.get_length()])
	for id: StringName in SUSTAINED:
		_expect(ids.has(id), "sustained cue %s exists" % id)
	_data["cues"] = ids.size()
	_data["streams"] = stream_count

	# 3. Event mapping through the real director scene and the CombatEvents autoload.
	var packed: PackedScene = load("res://audio/AudioDirector.tscn") as PackedScene
	var director: Node = packed.instantiate()
	root.add_child(director)
	await process_frame
	_expect(director.get_node_or_null(^"MusicSlot") != null, "MusicSlot exists")
	_expect(director.get_node_or_null(^"AmbienceSlot") != null, "AmbienceSlot exists")
	_expect(director.get_node_or_null(^"VoiceSlot") != null, "VoiceSlot exists")
	_expect(get_first_node_in_group(&"audio_director") == director, "director in group")
	var bus: Node = root.get_node_or_null(^"CombatEvents")
	_expect(bus != null, "CombatEvents autoload present")
	if bus == null:
		_finish()
		return
	var heard: Array[StringName] = []
	director.cue_played.connect(func(id: StringName, _p: Vector3, _s: bool) -> void: heard.append(id))
	var cases: Array = [
		["glock shot", func() -> void: bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY), [&"glock_shot", &"glock_mech", &"glock_tail"]],
		["axe swing", func() -> void: bus.emit_signal(&"melee_swung", &"axe"), [&"axe_swing"]],
		["axe hit", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"axe", 2, true, false)), [&"axe_hit"]],
		["glock T1 hit", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"glock17", 1, false, false)), [&"hit_flesh_light"]],
		["weakpoint hit", func() -> void: bus.emit_signal(&"hit_landed", _hit(&"glock17", 2, false, true)), [&"hit_flesh_heavy", &"hit_weakpoint"]],
		["kill", func() -> void: bus.emit_signal(&"enemy_killed", null, _hit(&"glock17", 3, false, false)), [&"kill_confirm", &"kill_glitch"]],
		["player hurt", func() -> void: bus.emit_signal(&"player_damaged", 12.0, Vector3.FORWARD, &"spammer"), [&"player_hurt"]],
		["dry fire", func() -> void: bus.emit_signal(&"dry_fire", &"glock17"), [&"dry_fire"]],
		["reload mag_out", func() -> void: bus.emit_signal(&"reload_step", &"glock17", &"mag_out"), [&"glock_mag_out"]],
		["explosion", func() -> void: bus.emit_signal(&"explosion", Vector3(0, 0, -5), 4.0), [&"explosion"]],
		["overclock start", func() -> void: bus.emit_signal(&"overclock_started"), [&"overclock_start", &"laseraxe_deploy"]],
		["pickup token", func() -> void: bus.emit_signal(&"pickup_collected", &"token_red", 1), [&"pickup_token"]],
	]
	var mapping: Dictionary = {}
	for case: Array in cases:
		heard.clear()
		var fire: Callable = case[1]
		fire.call()
		var expected: Array = case[2]
		for id: StringName in expected:
			_expect(heard.has(id), "%s -> %s (heard %s)" % [case[0], id, heard])
		mapping[case[0]] = heard.duplicate()
	# Negative case: a melee swing must not produce a hit sound.
	heard.clear()
	bus.emit_signal(&"melee_swung", &"axe")
	_expect(not heard.has(&"axe_hit"), "swing alone plays no hit")
	# Overclock (infinite ammo) must not count shots; end it before the magazine test.
	heard.clear()
	bus.emit_signal(&"overclock_ended")
	_expect(heard.has(&"overclock_end"), "overclock end cue (heard %s)" % [heard])
	# Low-magazine layer: after a tactical reload (17+1), the 13th shot leaves 5 rounds.
	bus.emit_signal(&"reload_started", &"glock17", false)
	bus.emit_signal(&"reload_finished", &"glock17")
	for i: int in 12:
		bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY)
	_expect(not heard.has(&"glock_mech_low"), "no low-magazine layer while the magazine is full enough")
	heard.clear()
	bus.emit_signal(&"weapon_fired", &"glock17", Transform3D.IDENTITY)
	_expect(heard.has(&"glock_mech_low"), "13th shot plays low-magazine mechanical layer (heard %s)" % [heard])
	director.play_ui(&"confirm")
	_data["mapping"] = mapping
	director.queue_free()
	await process_frame
	_finish()


func _hit(weapon: StringName, tier: int, melee: bool, weak: bool) -> RefCounted:
	var contract: Script = load("res://game/core/hit_info.gd")
	var info: RefCounted = contract.new()
	info.weapon_id = weapon
	info.tier = tier
	info.is_melee = melee
	info.is_weakpoint = weak
	info.position = Vector3(0, 1.4, -3)
	info.killed = tier >= contract.TIER_KILL
	return info


func _finish() -> void:
	_data["failures"] = _failures
	print("AUD01_DIRECTOR_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f: String in _failures:
		print("  FAIL ", f)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file := FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
		file.close()
	quit(0 if _failures.is_empty() else 1)
