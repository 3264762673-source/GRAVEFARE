extends SceneTree
## AUD-06 impact-layering check: the melee contact transient, the dedicated melee
## calibration cues, their bus/level hierarchy against gunshots, and voice caps during
## automatic fire. Director state only; the Dummy driver proves routing and counts, not
## audibility.
##
##   engine-cli check run --project <game> --script <game>/tests/audio/aud06_impact_check.gd --label AUD-06
##
## Prints AUD06_IMPACT_RESULT checks=N failures=M.

const CALIBRATION_CUES: Array[StringName] = [
	&"calibrate_axe_start", &"calibrate_axe_step", &"calibrate_axe_done",
	&"calibrate_laser_start", &"calibrate_laser_step", &"calibrate_laser_done",
]

var _checks: int = 0
var _failures: PackedStringArray = []
var _data: Dictionary = {}
var _cues: Dictionary = {}
var _heard: Array[StringName] = []
var _director: AudioDirector


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)


func _run() -> void:
	var library: SfxLibrary = load("res://audio/sfx/SfxLibrary.tres") as SfxLibrary
	_expect(library != null, "SfxLibrary loads")
	if library == null:
		_finish()
		return
	_cues = library.build_index()
	_check_cues()
	await _check_events()
	await _check_concurrency()
	_finish()


# ------------------------------------------------------------------ cue table

func _expect_cue(id: StringName, bus: StringName, volume_db: float, voices: int,
		positional: bool) -> void:
	var cue: SfxCue = _cues.get(id) as SfxCue
	_expect(cue != null, "cue %s exists" % id)
	if cue == null:
		return
	_expect(cue.bus == bus, "%s bus %s (got %s)" % [id, bus, cue.bus])
	_expect(is_equal_approx(cue.volume_db, volume_db),
		"%s volume %.1f (got %.1f)" % [id, volume_db, cue.volume_db])
	_expect(cue.max_voices == voices, "%s max_voices %d (got %d)" % [id, voices, cue.max_voices])
	_expect(cue.positional == positional, "%s positional %s" % [id, positional])
	_expect(not cue.streams.is_empty(), "%s has streams" % id)
	for stream: AudioStream in cue.streams:
		_expect(stream != null, "%s stream resource resolves" % id)


func _check_cues() -> void:
	_expect_cue(&"calibrate_axe_start", &"Weapons", -9.0, 1, false)
	_expect_cue(&"calibrate_axe_step", &"Weapons", -8.0, 1, false)
	_expect_cue(&"calibrate_axe_done", &"Weapons", -7.0, 1, false)
	_expect_cue(&"calibrate_laser_start", &"Weapons", -7.0, 1, false)
	_expect_cue(&"calibrate_laser_step", &"Weapons", -11.0, 1, false)
	_expect_cue(&"calibrate_laser_done", &"Weapons", -10.0, 1, false)
	_expect_cue(&"melee_crack", &"Impacts", -11.0, 3, true)

	for id: StringName in [&"glock_shot", &"ak_shot", &"mp133_shot", &"axe_hit",
			&"laseraxe_hit", &"kick_hit", &"hit_flesh_light", &"hit_flesh_heavy",
			&"hit_weakpoint", &"kill_confirm"]:
		_expect(_cues.has(id), "existing cue %s kept" % id)

	# Effective level = cue level + bus trim. The gunshot must stay the loudest
	# single event; the melee crack sits clearly under the melee body.
	var gun: float = _effective_db(&"glock_shot")
	var melee_body: float = _effective_db(&"axe_hit")
	var crack: float = _effective_db(&"melee_crack")
	var crack_gap: float = melee_body - crack
	_expect(gun > melee_body, "gunshot %.1f dB leads melee body %.1f dB" % [gun, melee_body])
	_expect(crack_gap >= 4.0 and crack_gap <= 8.0,
		"melee crack %.1f dB sits 4-8 dB under the body (gap %.1f)" % [crack, crack_gap])
	_expect(crack > -18.0, "melee crack stays audible (%.1f dB effective)" % crack)
	var light: float = _effective_db(&"hit_flesh_light")
	var weak: float = _effective_db(&"hit_weakpoint")
	_expect(weak > light + 1.0, "weakpoint %.1f dB reads over light flesh %.1f dB" % [weak, light])
	_expect(_effective_db(&"kill_confirm") > crack, "kill confirm stays audible over crack")
	_data["effective_db"] = {
		"gunshot": gun, "melee_body": melee_body, "crack": crack,
		"flesh_light": light, "weakpoint": weak,
	}


func _effective_db(id: StringName) -> float:
	var cue: SfxCue = _cues.get(id) as SfxCue
	if cue == null:
		return -999.0
	var bus: int = AudioServer.get_bus_index(cue.bus)
	var trim: float = AudioServer.get_bus_volume_db(bus) if bus >= 0 else 0.0
	return cue.volume_db + trim


# ------------------------------------------------------------------ events

func _check_events() -> void:
	var director: AudioDirector = (load("res://audio/AudioDirector.tscn") as PackedScene).instantiate() as AudioDirector
	director.allow_dummy_driver = true
	_director = director
	root.add_child(director)
	await process_frame
	director.cue_played.connect(func(id: StringName, _p: Vector3, _s: bool) -> void: _heard.append(id))
	var bus: Node = root.get_node_or_null(^"CombatEvents")
	_expect(bus != null, "CombatEvents present")
	if bus == null:
		director.queue_free()
		return

	# Melee calibration: each step plays exactly one dedicated cue, never a gun cue.
	await _case(bus, "axe calibration", [
		[&"reload_started", [&"axe", false]],
		[&"reload_step", [&"axe", &"calibrate"]],
		[&"reload_finished", [&"axe"]],
	], [&"calibrate_axe_start", &"calibrate_axe_step", &"calibrate_axe_done"])
	_expect(not _heard.has(&"glock_mag_out") and not _heard.has(&"glock_mech"),
		"axe calibration does not borrow gun reload cues")

	await _case(bus, "laser calibration", [
		[&"reload_started", [&"laser_axe", false]],
		[&"reload_step", [&"laser_axe", &"calibrate"]],
		[&"reload_finished", [&"laser_axe"]],
	], [&"calibrate_laser_start", &"calibrate_laser_step", &"calibrate_laser_done"])

	# The calibration step is a single-voice cue: repeated emits reuse one voice.
	_heard.clear()
	for i: int in 3:
		bus.emit_signal(&"reload_step", &"axe", &"calibrate")
	_expect(_heard.count(&"calibrate_axe_step") == 3, "three calibration steps are requested")
	_expect(director._active.get(&"calibrate_axe_step", []).size() <= 1,
		"calibration step keeps one voice")

	# Gun reload sequence is unchanged.
	await _case(bus, "glock reload", [
		[&"reload_started", [&"glock17", true]],
		[&"reload_step", [&"glock17", &"mag_out"]],
		[&"reload_step", [&"glock17", &"mag_in"]],
		[&"reload_finished", [&"glock17"]],
	], [&"glock_mag_out", &"glock_mag_in"])

	# Melee contact adds the crack layer; ranged hits never do.
	await _case(bus, "axe hit", [
		[&"hit_landed", [_hit(&"axe", 2, true, false)]],
	], [&"axe_hit", &"melee_crack"])
	var crack_voice: Array = director._active.get(&"melee_crack", [])
	_expect(not crack_voice.is_empty(), "melee crack started a voice")
	if not crack_voice.is_empty():
		_expect((crack_voice[0] as Array)[0] is AudioStreamPlayer3D, "melee crack is positional")
	await _case(bus, "laser hit", [
		[&"hit_landed", [_hit(&"laser_axe", 2, true, false)]],
	], [&"laseraxe_hit", &"melee_crack"])
	await _case(bus, "kick hit", [
		[&"hit_landed", [_hit(&"kick", 2, true, false)]],
	], [&"kick_hit", &"melee_crack"])
	await _case(bus, "generic melee", [
		[&"hit_landed", [_hit(&"fist", 2, true, false)]],
	], [&"axe_hit", &"melee_crack"])
	await _case(bus, "ranged hit", [
		[&"hit_landed", [_hit(&"glock17", 2, false, false)]],
	], [&"hit_flesh_heavy"])
	_expect(not _heard.has(&"melee_crack"), "ranged hit plays no melee crack")

	director.stop_all()
	var playing: int = _playing(director._flat) + _playing(director._spatial)
	_expect(playing == 0, "stop_all leaves no playing voices (got %d)" % playing)
	director.queue_free()
	await process_frame


func _case(bus: Node, label: String, events: Array, expected: Array) -> void:
	_heard.clear()
	# Back-to-back cases share one frame budget: clear the per-cue rate limit so each case
	# measures its own event instead of the previous case's min_interval_ms.
	_director._last_start.clear()
	for step: Array in events:
		var args: Array = [step[0]]
		args.append_array(step[1])
		bus.callv(&"emit_signal", args)
	await process_frame
	for id: StringName in expected:
		_expect(_heard.has(id), "%s -> %s (heard %s)" % [label, id, _heard])


# ------------------------------------------------------------------ concurrency

func _check_concurrency() -> void:
	var director: AudioDirector = (load("res://audio/AudioDirector.tscn") as PackedScene).instantiate() as AudioDirector
	director.allow_dummy_driver = true
	root.add_child(director)
	await process_frame
	var bus: Node = root.get_node_or_null(^"CombatEvents")
	if bus == null:
		director.queue_free()
		return
	for i: int in 40:
		bus.emit_signal(&"weapon_fired", &"ak74n", Transform3D.IDENTITY)
		await create_timer(0.03).timeout
	_expect(director._active.get(&"ak_shot", []).size() <= 4, "AK shot voices capped at 4")
	_expect(director._active.get(&"ak_tail", []).size() <= 2, "AK tails capped at 2")
	_expect(director._active.get(&"ak_mech_low", []).size() <= 2, "AK mech voices capped at 2")
	var flat_playing: int = _playing(director._flat)
	_expect(flat_playing <= director.flat_voices,
		"flat pool within %d voices (playing %d)" % [director.flat_voices, flat_playing])

	# Level start resets presentation estimates so the next fight starts clean.
	bus.emit_signal(&"level_started", &"c1_lobby", 1)
	await process_frame
	_expect(int(director._rounds_since_reload.get(&"ak74n", 0)) == 0, "level_started resets round estimate")
	director.stop_all()
	director.queue_free()
	await process_frame


func _playing(pool: Array) -> int:
	var count: int = 0
	for player: Node in pool:
		if is_instance_valid(player) and bool(player.get(&"playing")):
			count += 1
	return count


func _hit(weapon: StringName, tier: int, melee: bool, weak: bool,
		region: StringName = &"torso") -> HitInfo:
	var info: HitInfo = HitInfo.new()
	info.weapon_id = weapon
	info.tier = tier
	info.is_melee = melee
	info.is_weakpoint = weak
	info.region = region
	info.position = Vector3(0, 1.4, -3)
	info.killed = tier >= HitInfo.TIER_KILL
	return info


func _finish() -> void:
	_data["failures"] = _failures
	print("AUD06_IMPACT_RESULT checks=%d failures=%d" % [_checks, _failures.size()])
	for f: String in _failures:
		print("  FAIL ", f)
	var out_dir: String = OS.get_environment("CHECK_OUT")
	if not out_dir.is_empty():
		var file: FileAccess = FileAccess.open(out_dir.path_join("result.json"), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"ok": _failures.is_empty(), "data": _data}))
			file.close()
	quit()
