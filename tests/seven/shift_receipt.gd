extends "res://tests/seven/day_audio.gd"
## One real viewport tap against a stationary elite. Remaining cases exercise the
## three actual audio listeners directly so no synthetic kill or HUD action leaks
## onto the gameplay bus. Capture takes are staged, except for the labelled tap.
## Use fresh CHECK_OUT, HOME=$CHECK_OUT/home and Dummy, then film_audio=on
## chapter=1 or 2, with optional listen=on for a separate real-time capture.

const HIT_SURFACE = preload("res://game/induction/impact_surface.gd")

var _hall: Node
var _work: Node
var _director: Node
var _events: Node
var _dry: AudioStreamPlayer
var _wet: AudioStreamPlayer3D
var _dash: AudioStreamPlayer3D
var _elite: Node3D
var _dummy_prop: Node3D
var _tap_reports: Array[Dictionary] = []
var _contact_notes: int
var _director_notes: Array[StringName] = []
var _tapes: Dictionary = {}
var _probe: AudioEffectCapture


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	var listen: bool = _arg("listen", "off") == "on"
	if (
		AudioServer.get_driver_name() != "Dummy"
		or _arg("film_audio", "off") != "on"
		or not out.is_absolute_path()
		or home != out.path_join("home")
		or not OS.get_user_data_dir().begins_with(home + "/")
		or FileAccess.file_exists(out.path_join("result.json"))
		or (listen and ("--fixed-fps" in OS.get_cmdline_args() or Engine.max_fps <= 0))
	):
		push_error("Use fresh CHECK_OUT, HOME under it, Dummy, film_audio=on and live FPS to listen.")
		quit(2)
		return
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	game.settings.can_save = false
	for key: StringName in [&"Master", &"SFX"]:
		game.settings.set_volume(key, 1.0)
	game.settings.set_value(&"impact_detail", true)
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"flash_strength", 0.0)
	game.settings.set_value(&"camera_strength", 0.0)
	game.get_node("EffectsDirector").set_quality(&"low")
	player.invulnerable = false
	_cast = game.get_node("RelayCast")
	_sound = _cast.get_node("ImpactSound")
	_voice = AudioServer.get_bus_index(&"Voice")
	_voice_db = AudioServer.get_bus_volume_db(_voice)
	_events = root.get_node("CombatEvents")
	_director = game.get_node("AudioDirector")
	_hall = level.get_node("FieldSound")
	_work = _hall.get_node("Handwork")
	_dry = _hall.get_node("Contact")
	_wet = _work.get_node("Surface")
	_dash = _hall.get_node("Air")
	_hall.accent.connect(_note_contact)
	_director.cue_played.connect(_note_director)
	var slots: Array[Node] = _hall.get_children()
	var hands: Array[Node] = _work.get_children()
	u.check(not _director._inert and _hall._can_play(), "live field and detector")
	u.check(_dry.max_polyphony == 1 and _dry.bus == &"Impacts", "one dry effects voice")
	u.check(_wet.bus == &"Impacts" and _wet != _dash, "surface independent of dash")
	u.check(_dry.volume_db == -10.0 and _wet.max_distance == 10.0, "original gain and range")
	u.check("receipt" in _hall and _hall.get("receipt") != null, "baked brass assigned")
	if "receipt" in _hall and _hall.get("receipt") != null:
		var wave: AudioStreamWAV = _hall.get("receipt") as AudioStreamWAV
		u.check(wave != null and not wave.stereo and wave.mix_rate == 32000, "mono import")
		if wave != null:
			u.check(absf(wave.get_length() - 0.128) < 0.0001, "untrimmed silence")
	await u.frames(4)
	_left = -player.global_basis.x
	_front = -player.global_basis.z
	var at: Vector3 = player.global_position + _front * 3.5
	_elite = mission._spawn_enemy(at, &"elite", &"test", false)
	_elite.set_physics_process(false)
	_elite.look_at(player.global_position)
	_face(_elite.global_position.lerp(_elite.aim_point(), 0.72))
	_dummy_prop = Node3D.new()
	_dummy_prop.set_meta(&"surface", "metal")
	_elite.add_child(_dummy_prop)
	_dummy_prop.add_to_group(&"damageable")
	await u.frames(16)
	u.check(_hall._belongs(_elite) and _elite.is_in_group(&"enemy"), "enrolled field target")
	u.check(player.weapons.current.id == &"bolter", "fresh loadout")
	var insert: int = AudioServer.get_bus_effect_count(0)
	if listen:
		for channel: StringName in [&"Music", &"Ambience", &"Voice", &"Enemies"]:
			AudioServer.set_bus_mute(AudioServer.get_bus_index(channel), true)
		_probe = AudioEffectCapture.new()
		_probe.buffer_length = 4.0
		AudioServer.add_bus_effect(0, _probe)
		await create_timer(1.5).timeout
	if _arg("tap", "on") == "on":
		await _actual_tap()
	var rounds: int = player.weapons.rounds()
	if listen:
		await _audition()
		AudioServer.remove_bus_effect(0, insert)
	else:
		_controls()
		await _orders_and_bursts()
	u.check(player.weapons.magazine[&"bolter"] == rounds, "staged cases never consume ammunition")
	u.check(slots == _hall.get_children() and hands == _work.get_children(), "original voices")
	u.check(_dry.volume_db == -10.0 and _wet.max_distance == 10.0, "controls retained")
	u.check(AudioServer.get_bus_volume_db(_voice) == _voice_db, "dialogue gain preserved")
	u.data["tap"] = _tap_reports
	u.data["chapter"] = int(_arg("chapter", "1"))
	u.data["rendered"] = DisplayServer.get_name() != "headless"
	u.data["takes"] = _tapes
	u.data["rate"] = AudioServer.get_mix_rate()
	game.open_main_menu()
	await u.frames(3)
	u.finish("PLATE_RECEIPT_RESULT")


func _brass() -> bool:
	return _dry.playing and "receipt" in _hall and _dry.stream == _hall.get("receipt")


func _note_contact(kind: StringName, _pitch: float, _at: Vector3) -> void:
	if kind == &"contact":
		_contact_notes += 1


func _note_director(kind: StringName, _position: Vector3, _spatial: bool) -> void:
	_director_notes.append(kind)


func _tap_heard(info: RefCounted) -> void:
	if info.target != _elite or info.attacker != player:
		return
	_tap_reports.append({
		"material": HIT_SURFACE.for_hit(info), "tier": info.tier, "region": info.region,
		"damage": info.damage, "brass": _brass(), "plate": _wet.playing and _wet.stream == _work.ring,
		"dash_retained": _dash.playing and _dash.stream == _hall.currents[0],
		"kind": info.weapon_id, "tick": Engine.get_physics_frames(),
	})


func _actual_tap() -> void:
	_clear_trial()
	var initial: int = player.weapons.rounds()
	_events.hit_landed.connect(_tap_heard)
	if _probe != null:
		_probe.clear_buffer()
		await create_timer(0.13).timeout
	_occupy()
	_press_with(1, &"fire")
	await u.frames(4)
	_events.hit_landed.disconnect(_tap_heard)
	u.check(initial - player.weapons.rounds() == 1 and _tap_reports.size() == 1, "one live hit")
	if _tap_reports.size() == 1:
		var row: Dictionary = _tap_reports[0]
		u.check(row.material == &"metal" and row.damage > 0.0 and row.tier == 1, "nonlethal plate")
		u.check(row.dash_retained and row.plate and not row.brass, "touch while dash slot occupied")
		u.check(_contact_notes == 1, "one contact, no duplicate grip or field accent")
	print("PLATE_RECEIPT_TAP ", JSON.stringify(_tap_reports))
	if _probe != null:
		await _save_take(&"tap")
	await u.frames(18)


func _clear_trial() -> void:
	_hall._stage(true)
	_dry.stream_paused = false
	_director.stop_all()
	_director._last_variant.clear()
	_director._last_start.clear()
	_director._rng.seed = 8183
	_fresh()
	_contact_notes = 0
	_director_notes.clear()


func _occupy() -> void:
	_dash.global_position = player.eye_position() + _left
	_dash.stream = _hall.currents[0]
	_dash.play()


func _shot_audio(id: StringName = &"bolter") -> void:
	_director._on_weapon_fired(id, Transform3D.IDENTITY)
	_work._shot(id, Transform3D.IDENTITY)


func _land(key: StringName, id: StringName = &"bolter") -> void:
	var info: RefCounted = load("res://game/core/hit_info.gd").new()
	info.attacker = _elite if key == &"foreign" else player
	info.target = _dummy_prop if key == &"prop" else _elite
	info.damage = 0.0 if key == &"zero" else 1.0
	info.is_weakpoint = key == &"weak"
	info.killed = key == &"kill"
	info.is_melee = key == &"melee"
	info.tier = 3 if info.killed else (2 if info.is_weakpoint or info.is_melee else 1)
	info.weapon_id = &"explosion" if key == &"secondary" else id
	info.region = &"head" if key == &"soft" else &"torso"
	info.distance = 3.5 if key in [&"near", &"occupied", &"busy_surface", &"cluster"] else 12.0
	info.direction = _front
	info.normal = -_front
	info.position = player.eye_position() + info.direction * info.distance
	_director._on_hit_landed(info)
	_work._hit(info)
	_hall._on_hit(info)


func _pattern(key: StringName) -> void:
	var at: Vector3 = player.eye_position() + _front * 3.5
	if key == &"occupied":
		_occupy()
	elif key == &"busy_surface":
		# A borrowed surface voice is distinct from the gap after a real strike.
		_wet.global_position = at
		_wet.stream = _work.stone[0]
		_wet.play()
	elif key == &"cluster":
		_work._surface(at, Vector3.UP, &"bolter", null)
		u.check(_work._quiet > 0.0 and _wet.playing, "stone already occupies surface gap")
	elif key == &"break_first":
		_hurt(_left, 24.0)
	_shot_audio()
	match key:
		&"void":
			pass
		&"wall", &"far_wall", &"then_wall":
			if key == &"far_wall":
				at = player.eye_position() + _front * 12.0
			_work._surface(at, Vector3.UP, &"bolter", _dummy_prop)
			if key == &"then_wall":
				_land(&"far")
		&"soft_first", &"near_first", &"zero_first":
			_land(StringName(String(key).trim_suffix("_first")))
			_land(&"far")
		_:
			_land(key)
	if key == &"break_last":
		_hurt(_left, 24.0)
	var expected: bool = key in [&"far", &"busy_surface", &"cluster"]
	u.check(_brass() == expected, "receipt eligibility " + key)
	if expected:
		u.check(_contact_notes == 0 and _dry.pitch_scale == 1.0, "audio only " + key)
		u.check(not _director_notes.has(&"hit_flesh_light"), "no false flesh " + key)
	if key == &"occupied":
		u.check(_dash.playing and _dash.stream == _hall.currents[0], "dash kept")
	if key == &"busy_surface":
		u.check(_wet.playing and _wet.stream == _work.stone[0], "borrowed surface kept")
		_wet.stop()
		_wet.stream = null
	if key == &"cluster":
		u.check(_wet.playing and _work.stone.has(_wet.stream), "stone retained")
	if key in [&"near", &"occupied"]:
		u.check(_contact_notes == 1 and _wet.playing and _wet.stream == _work.ring, "one local metal accent")
	if key == &"weak":
		u.check(_director_notes.has(&"hit_weakpoint"), "weak result retained")
	if key == &"soft":
		u.check(_director_notes.has(&"hit_flesh_light"), "soft result retained")
	if key in [&"break_first", &"break_last"]:
		u.check(_sound.crack.playing and _sound.breaks == 1, "shell break keeps priority")
	print("PLATE_RECEIPT_CASE ", key, " dry=", _brass(), " accents=", _contact_notes)


func _controls() -> void:
	for key: StringName in [
		&"void", &"wall", &"far_wall", &"then_wall", &"near", &"far", &"occupied", &"busy_surface", &"cluster",
		&"prop", &"zero", &"weak", &"kill", &"secondary", &"soft", &"melee", &"foreign",
		&"near_first", &"soft_first", &"zero_first", &"break_first", &"break_last",
	]:
		_clear_trial()
		_pattern(key)
	_clear_trial()
	_land(&"far")
	u.check(not _brass(), "no shot, no dry reply")
	for interrupted: StringName in [&"weak", &"kill", &"near"]:
		_clear_trial()
		_pattern(&"far")
		_land(interrupted)
		u.check(not _brass(), "higher cue takes precedence " + interrupted)
	for hold: bool in [false, true]:
		_clear_trial()
		_dry.stream = _hall.release
		_dry.play()
		_dry.stream_paused = hold
		_shot_audio()
		_land(&"far")
		u.check(_dry.stream == _hall.release and (_dry.playing or _dry.stream_paused), "occupied dry")
	for channel: StringName in [&"Master", &"SFX", &"Impacts", &"detail"]:
		_clear_trial()
		_pattern(&"far")
		if channel == &"detail":
			game.settings.set_value(&"impact_detail", false)
		elif channel == &"Impacts":
			AudioServer.set_bus_mute(AudioServer.get_bus_index(channel), true)
			_hall._process(0.0)
		else:
			game.settings.set_volume(channel, 0.0)
		u.check(not _brass(), "existing request stopped " + channel)
		_clear_trial()
		_pattern(&"disabled")
		if channel == &"detail":
			game.settings.set_value(&"impact_detail", true)
		elif channel == &"Impacts":
			AudioServer.set_bus_mute(AudioServer.get_bus_index(channel), false)
		else:
			game.settings.set_volume(channel, 1.0)
		u.check(not _brass(), "nothing waiting on restore " + channel)


func _orders_and_bursts() -> void:
	_clear_trial()
	_shot_audio()
	await u.frames(2)
	_land(&"far")
	u.check(not _brass(), "expired primary token")
	_clear_trial()
	_pattern(&"far")
	_hall._stage(true)
	u.check(not _brass(), "cut stops the pending reply")
	_clear_trial()
	_pattern(&"far")
	_dry.stop()
	_shot_audio()
	_land(&"far")
	u.check(not _brass(), "no second onset after a stopped voice in the same burst")
	await u.frames(14)
	_pattern(&"far")
	_press_with(3, &"swap")
	await u.frames(20)
	u.check(player.weapons.current.id == &"rail", "real touch swap to the scoped slot")
	u.check(not _brass(), "swap closes pending reply")
	for key: StringName in [&"wall", &"prop", &"soft", &"first"]:
		_clear_trial()
		_shot_audio(&"rail")
		# The end wall is announced before resolved actors. A damageable prop
		# or a soft first actor consumes the first response on its own.
		var at: Vector3 = player.eye_position() + _front * 14.0
		_work._surface(at, Vector3.UP, &"rail", _dummy_prop if key == &"prop" else null)
		if key == &"soft":
			_land(&"soft", &"rail")
		if key != &"wall":
			_land(&"far", &"rail")
		u.check(_brass() == (key == &"first"), "piercing order " + key)
	_press_with(3, &"swap")
	await u.frames(20)


func _audition() -> void:
	for key: StringName in [
		&"void", &"far_wall", &"near", &"far", &"occupied", &"cluster",
		&"soft", &"weak", &"break_first", &"break_last", &"disabled", &"muted",
	]:
		_clear_trial()
		game.settings.set_value(&"impact_detail", key != &"disabled")
		game.settings.set_volume(&"SFX", 0.0 if key == &"muted" else 1.0)
		await create_timer(0.20).timeout
		_probe.clear_buffer()
		await create_timer(0.13).timeout
		_pattern(key)
		await _save_take(key)
	game.settings.set_volume(&"SFX", 1.0)


func _save_take(key: StringName) -> void:
	await create_timer(0.48).timeout
	var n: int = _probe.get_frames_available()
	u.check(n > 0.5 * AudioServer.get_mix_rate(), "enough frames " + key)
	u.check(_probe.get_discarded_frames() == 0, "capture intact " + key)
	var frames: PackedVector2Array = _probe.get_buffer(n)
	var file: FileAccess = FileAccess.open(u.out_dir.path_join(String(key) + ".f32"), FileAccess.WRITE)
	u.check(file != null, "write " + key)
	if file != null:
		file.store_buffer(frames.to_byte_array())
		file.close()
	_tapes[key] = {"frames": n, "dry_stream": _dry.stream.resource_path, "notes": _director_notes.duplicate()}
