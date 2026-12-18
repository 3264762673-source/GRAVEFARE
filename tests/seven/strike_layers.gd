extends "res://tests/seven/shift_receipt.gd"
## Real rendered stereo capture at the chapter limiter. The fixed-position
## series calls the actual audio listeners only. The burst, quick cuts, crowd
## and offered finisher use the live touch surface and real player state.

var _live: bool
var _layer_marks: Array[Dictionary] = []
var _layer_names: Array[String] = []
var _layer_origin: int
var _layer_hurts: int
var _layer_swings: int
var _layer_shots: int
var _layer_releases: int


func _run() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	if (
		DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() != "Dummy"
		or _arg("film_audio", "off") != "on" or not out.is_absolute_path()
		or OS.get_environment("HOME") != out.path_join("home")
		or FileAccess.file_exists(out.path_join("result.json"))
		or "--fixed-fps" in OS.get_cmdline_args() or Engine.max_fps <= 0
	):
		push_error("Use real-time rendered Dummy, film_audio=on, fresh CHECK_OUT and HOME within.")
		quit(2)
		return
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	player.invulnerable = true
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	game.settings.can_save = false
	for key: StringName in [&"Master", &"SFX"]:
		game.settings.set_volume(key, 1.0)
	game.settings.set_value(&"impact_detail", true)
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"flash_strength", 0.0)
	game.settings.set_value(&"camera_strength", 0.0)
	for bus: StringName in [&"Music", &"Ambience", &"Enemies", &"Voice"]:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), true)
	await u.frames(4)
	_cast = game.get_node("RelayCast")
	_sound = _cast.get_node("ImpactSound")
	_events = root.get_node("CombatEvents")
	_director = game.get_node("AudioDirector")
	_hall = level.get_node("FieldSound")
	_work = _hall.get_node("Handwork")
	_dry = _hall.get_node("Contact")
	_wet = _hall.get_node("Air")
	_front = -player.global_basis.z
	_left = -player.global_basis.x
	var slots: Array[Node] = _hall.get_children()
	_director.cue_played.connect(_layer_cue)
	_hall.accent.connect(_layer_field)
	_work.accent.connect(_layer_hand)
	_events.weapon_fired.connect(_layer_trigger)
	_events.melee_swung.connect(_layer_swing)
	_events.hit_landed.connect(_layer_hit)
	_events.execution_started.connect(_layer_execution.bind("lock"))
	_events.execution_finished.connect(_layer_execution.bind("finish"))
	var insert: int = AudioServer.get_bus_effect_count(0)
	_probe = AudioEffectCapture.new()
	_probe.buffer_length = 5.0
	AudioServer.add_bus_effect(0, _probe)
	u.check(not _director._inert and _hall._can_play(), "field sound enabled")
	u.data["tier"] = game.graphics.tier
	u.data["rate"] = AudioServer.get_mix_rate()
	await create_timer(1.4).timeout
	await _distance_series()
	await _repeats()
	await _cuts()
	AudioServer.remove_bus_effect(0, insert)
	_check_repetition()
	u.data["takes"] = _tapes
	u.check(slots == _hall.get_children(), "original field voice pool")
	game.open_main_menu()
	await u.frames(4)
	u.finish("STRIKE_LAYERS_RESULT")


func _check_repetition() -> void:
	# Exercise the picker without starting thousands of real voices.
	for key: StringName in [&"dbs_shot", &"chaingun_shot"]:
		var old: AudioStream
		var block: Array[AudioStream] = []
		var adjacent: int = 0
		var repeated: int = 0
		_director._last_variant.clear()
		for i in 3072:
			var take: AudioStream = _director._pick_variant(key, _director._cues[key])
			adjacent += int(take == old)
			repeated += int(block.has(take))
			block.append(take)
			old = take
			if block.size() == 3:
				block.clear()
		u.check(adjacent == 0, "no repeat across groups " + key)
		u.check(repeated == 0, "all three attacks in each group " + key)


func _layer_note(kind: String, clip: String = "", pitch: float = 1.0) -> void:
	if _live:
		_layer_marks.append({
			"kind": kind, "clip": clip, "pitch": pitch,
			"frame": _probe.get_frames_available(),
			"tick": Engine.get_physics_frames() - _layer_origin,
		})


func _layer_trigger(_id: StringName, _at: Transform3D) -> void:
	if not _live:
		return
	_layer_shots += 1
	var voices: Array = _director._active.get(&"dbs_shot", [])
	if not voices.is_empty():
		var source: AudioStreamPlayer = voices.back()[0]
		_layer_names.append(source.stream.resource_path.get_file())
		_layer_note("round", _layer_names.back(), source.pitch_scale)


func _layer_cue(key: StringName, _at: Vector3, _panned: bool) -> void:
	_layer_note("cue/" + key)


func _layer_field(key: StringName, pitch: float, _at: Vector3) -> void:
	if _live and key == &"release":
		_layer_releases += 1
	_layer_note("field/" + key, "", pitch)


func _layer_hand(key: StringName, _at: Vector3) -> void:
	var mechanical: Node = _wet if key in [&"stone", &"metal"] else _hall.get_node("Ratchet")
	_layer_note("hand/" + key, mechanical.stream.resource_path.get_file(), mechanical.pitch_scale)


func _layer_hit(info: RefCounted) -> void:
	if _live and info.attacker == player and info.damage > 0.0:
		_layer_hurts += 1
		_layer_note("hit/" + HIT_SURFACE.for_hit(info))


func _layer_swing(_id: StringName) -> void:
	if _live:
		_layer_swings += 1
		_layer_note("swing")


func _layer_execution(_foe: Node, state: String) -> void:
	_layer_note(state)


func _capture_start() -> void:
	_live = false
	_clear_trial()
	_layer_names.clear()
	_layer_marks.clear()
	_layer_hurts = 0
	_layer_swings = 0
	_layer_shots = 0
	_layer_releases = 0
	await create_timer(0.21).timeout
	_probe.clear_buffer()
	await create_timer(0.15).timeout
	_live = true
	_layer_origin = Engine.get_physics_frames()
	_layer_note("start")


func _capture_end(label: String, tail: float = 0.62) -> void:
	await create_timer(tail).timeout
	_live = false
	var n: int = _probe.get_frames_available()
	var data: PackedVector2Array = _probe.get_buffer(n)
	u.check(n > AudioServer.get_mix_rate() * 0.45 and _probe.get_discarded_frames() == 0, label)
	var save: FileAccess = FileAccess.open(u.out_dir.path_join(label + ".f32"), FileAccess.WRITE)
	save.store_buffer(data.to_byte_array())
	save.close()
	_tapes[label] = {
		"frames": n, "events": _layer_marks.duplicate(true), "rounds": _layer_names.duplicate(),
		"shots": _layer_shots, "swings": _layer_swings, "hits": _layer_hurts,
		"releases": _layer_releases,
	}
	print("STRIKE_SAMPLE ", label, " hits=", _layer_hurts, " shots=", _layer_shots,
			" grips=", _layer_swings, " clips=", _layer_names)


func _distance_series() -> void:
	var origin: Vector3 = player.global_position
	_elite = mission._spawn_enemy(origin + _front * 3.5, &"elite", &"test", false)
	_elite.set_physics_process(false)
	_elite.look_at(origin)
	_face(player.eye_position() + _front * 4.0)
	await u.frames(16)
	for label: String in [
		"air", "metal35", "metal65", "metal85", "metal99", "metal120",
		"soft35", "soft85", "soft120", "wall85", "muted85", "lite85",
		"blast35", "blast120", "blast_pair",
	]:
		game.settings.set_value(&"impact_detail", label != "lite85")
		game.settings.set_volume(&"SFX", 0.0 if label == "muted85" else 1.0)
		await _capture_start()
		_work._take = -1
		if label.begins_with("blast"):
			var distance: float = 12.0 if label == "blast120" else 3.5
			_director._on_explosion(player.eye_position() + _front * distance, 5.5)
			if label == "blast_pair":
				await u.frames(8)
				_director._on_explosion(player.eye_position() + _front * 6.4, 5.5)
			await _capture_end(label, 1.63)
		else:
			_shot_audio()
			if label != "air":
				_place_contact(label)
			await _capture_end(label)
	_elite.queue_free()
	await u.frames(5)


func _place_contact(label: String) -> void:
	var d: float = float(label.right(3) if label.ends_with("120") else label.right(2)) / 10.0
	var at: Vector3 = player.eye_position() + _front * d
	if label == "wall85":
		_work._surface(at, Vector3.UP, &"bolter", null)
		return
	var info: RefCounted = load("res://game/core/hit_info.gd").new()
	info.attacker = player
	info.target = _elite
	info.damage = 1.0
	info.tier = 1
	info.weapon_id = &"bolter"
	info.region = &"head" if label.begins_with("soft") else &"torso"
	info.distance = d
	info.direction = _front
	info.normal = -_front
	info.position = at
	u.check(d >= 3.5 and d <= 12.0, "distance " + label)
	_director._on_hit_landed(info)
	_work._hit(info)
	_hall._on_hit(info)
	if _dry.playing:
		_layer_note("dry", _dry.stream.resource_path.get_file(), _dry.pitch_scale)


func _repeats() -> void:
	_face(player.eye_position() + _front * 2.0 + Vector3.UP)
	await u.frames(8)
	await _capture_start()
	var fire: Vector2 = _point(&"fire")
	_tap(2, fire, true)
	await u.frames(105)
	_tap(2, fire, false)
	await _capture_end("burst", 0.85)
	u.check(_layer_shots >= 9 and _layer_names.size() == _layer_shots, "held trigger")
	u.check(_layer_hurts == 0, "no enemy present")


func _cuts() -> void:
	for label: String in ["miss", "plate", "soft", "crowd", "execute"]:
		var many: int = 6 if label == "crowd" else int(label != "miss")
		var targets: Array[Node3D] = []
		for i in many:
			var angle: float = deg_to_rad(-44.0 + 17.6 * i) if many == 6 else 0.0
			var offset: Vector3 = _front.rotated(Vector3.UP, angle) * (1.9 + i * 0.09)
			var target: Node3D = mission._spawn_enemy(
				player.global_position + offset, &"elite" if label == "plate" else &"xeno",
				&"test", false
			)
			target.set_physics_process(false)
			target.look_at(player.global_position)
			if label == "execute":
				target.stagger_for(6.0)
			targets.append(target)
		_face(player.global_position + _front * 1.9 + Vector3.UP)
		await u.frames(16)
		await _capture_start()
		if label == "execute":
			u.check(pad._execute, "real finisher offered")
			_press_with(2, &"fire")
			await _capture_end(label, 2.25)
			u.check(_layer_releases == 1 and _layer_shots == 0, "one resolved finisher")
		else:
			_press_with(2, &"melee")
			await _capture_end(label, 1.09)
			u.check(_layer_swings == 1 and _layer_shots == 0, "one sweep " + label)
			u.check(_layer_hurts == many, "sweep contacts " + label)
		for target: Node3D in targets:
			if is_instance_valid(target):
				target.queue_free()
		await u.frames(5)
