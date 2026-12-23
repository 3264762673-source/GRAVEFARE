extends "res://tests/induction/field_phone.gd"
## Tap the real field mix after the limiter. Keep the music, ambient and
## dialogue buses out of this isolated comparison. A separate ride covers VO.

var _meter: AudioEffectCapture
var _count: int
var _booms: int
var _save: Array[String] = []


func _run() -> void:
	if AudioServer.get_driver_name() != "Dummy" or "--fixed-fps" in OS.get_cmdline_args() or "film_audio=on" not in OS.get_cmdline_user_args():
		push_error("Use real time, the Dummy driver and film_audio=on.")
		quit(2)
		return
	await _enter_phone()
	var director: Node = game.get_node("AudioDirector")
	u.check(not director._inert, "real voice pool enabled")
	var families := {
		&"dbs_shot": ["rifle2", "heavy"],
		&"chaingun_shot": ["rifle0", "rifle1"],
		&"bolter_shot": ["carbine", "rifle0", "rifle1"],
		&"heavy_minigun_shot": ["rifle1", "rifle0"],
		&"rail_shot": ["marksman"],
	}
	for id: StringName in families:
		var group: Array = director.field_takes.get(id, [])
		u.check(group.size() == families[id].size(), "variant count " + id)
		for i: int in group.size():
			var file: String = "res://audio/field_takes/%s.wav" % families[id][i]
			u.check(group[i] is AudioStreamWAV and group[i].resource_path == file, file)
	for id: StringName in [&"explosion", &"blast_big"]:
		u.check(not director.field_takes.has(id), "no synthetic blast " + id)
	director._rng.seed = 8183
	mission.set_physics_process(false)
	mission.set_process(false)
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	game.settings.can_save = false
	for bus: StringName in [&"Music", &"Ambience", &"Voice"]:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), true)
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"SFX", 1.0)
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"camera_strength", 0.0)
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(func(_id: StringName, _t: Transform3D) -> void: _count += 1)
	events.explosion.connect(func(_at: Vector3, _r: float) -> void: _booms += 1)
	var index: int = AudioServer.get_bus_effect_count(0)
	_meter = AudioEffectCapture.new()
	_meter.buffer_length = 5.0
	AudioServer.add_bus_effect(0, _meter)
	u.data["rate"] = AudioServer.get_mix_rate()
	await create_timer(1.2).timeout
	var at: Vector3 = player.eye_position() - player.global_basis.z * 4.0
	for clip: String in ["single", "burst", "blast", "relay", "overlap", "muted", "rail", "heavy"]:
		if clip == "muted":
			game.settings.set_volume(&"SFX", 0.0)
		elif clip == "rail":
			game.settings.set_volume(&"SFX", 1.0)
			player.weapons.select_weapon_id(&"rail")
			await u.frames(50)
		elif clip == "heavy":
			var heavy: Resource = load("res://game/v2/weapons/heavy_minigun.tres")
			if not player.weapons.catalog.has(heavy):
				player.weapons.catalog.append(heavy)
			player.weapons.give_weapon(&"heavy_minigun", true)
			await u.frames(50)
		_meter.clear_buffer()
		_count = 0
		_booms = 0
		await create_timer(0.14).timeout
		if clip in ["single", "burst", "overlap", "muted", "rail", "heavy"]:
			var fire: Vector2 = _point(&"fire")
			_tap(2, fire, true)
			await u.frames(59 if clip == "heavy" else (33 if clip == "burst" else 3))
			_tap(2, fire, false)
			u.check(_count >= 3 if clip in ["burst", "heavy"] else _count == 1, "accepted " + clip)
		if clip == "relay":
			game.get_node("RelayCast")._pulse(at)
		elif clip in ["blast", "overlap", "muted"]:
			events.explosion.emit(at, 5.5)
		u.check(_booms == int(clip in ["blast", "relay", "overlap", "muted"]), "explosion count " + clip)
		await create_timer(1.65).timeout
		_store(clip)
	AudioServer.remove_bus_effect(0, index)
	game.open_main_menu()
	await u.frames(4)
	u.data["clips"] = _save
	u.finish("MASS_MIX_RESULT")


func _store(clip: String) -> void:
	var n: int = _meter.get_frames_available()
	u.check(n > AudioServer.get_mix_rate() and _meter.get_discarded_frames() == 0, "capture " + clip)
	var frames: PackedVector2Array = _meter.get_buffer(n)
	var peak: float = 0.0
	for frame: Vector2 in frames:
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	print("MASS_TAKE ", clip, " count=", _count, " peak=", peak)
	u.check(peak < 0.001 if clip in ["muted", "blast"] else (peak > 0.03 and peak < 1.0), "level " + clip)
	var file: FileAccess = FileAccess.open(u.out_dir.path_join(clip + ".f32"), FileAccess.WRITE)
	file.store_buffer(frames.to_byte_array())
	file.close()
	_save.append(clip)
