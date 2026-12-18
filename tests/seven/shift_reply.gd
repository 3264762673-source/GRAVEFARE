extends "res://tests/seven/day_audio.gd"
## Isolated comparison of resolved scans in each live field. The actual scan
## finds targets. Only their placement and the repeated mix seed are staged.
## This is a diagnostic. A passing capture still needs the mono mix review.

var _survey_audio: Node
var _survey_actors: Array[Node3D] = []
var _survey_spots: Array[Vector3] = []
var _survey_meter: AudioEffectCapture
var _survey_found: int
var _survey_pulses: int
var _survey_vault: int
var _survey_fragments: int
var _survey_records: Dictionary = {}


func _run() -> void:
	var home: String = OS.get_environment("HOME")
	var out: String = OS.get_environment("CHECK_OUT")
	if (
			AudioServer.get_driver_name() != "Dummy"
			or "--fixed-fps" in OS.get_cmdline_args()
			or "--write-movie" in OS.get_cmdline_args()
			or Engine.max_fps <= 0
			or _arg("film_audio", "off") != "on"
			or not out.is_absolute_path()
			or home != out.path_join("home")
			or not OS.get_user_data_dir().begins_with(home + "/")
			or FileAccess.file_exists(out.path_join("result.json"))
	):
		push_error("Use a fresh isolated CHECK_OUT, Dummy, --max-fps 60 and film_audio=on.")
		quit(2)
		return
	await _enter_phone()
	mission.set_physics_process(false)
	mission.set_process(false)
	for old_actor: Node in get_nodes_in_group(&"enemy"):
		old_actor.queue_free()
	await u.frames(4)
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"camera_strength", 0.0)
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"SFX", 1.0)
	_voice = AudioServer.get_bus_index(&"Voice")
	_voice_db = AudioServer.get_bus_volume_db(_voice)
	for bus: StringName in [&"Music", &"Ambience", &"Voice", &"Enemies"]:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), true)
	game.get_node("EffectsDirector").set_quality(&"low")
	player.invulnerable = false
	_cast = game.get_node("RelayCast")
	_sound = _cast.get_node("ImpactSound")
	_survey_audio = game.get_node("AudioDirector")
	u.check(not _survey_audio._inert, "active field pools")
	_cast.scanned.connect(_survey_count)
	_survey_audio.cue_played.connect(_survey_cue)
	_left = -player.global_basis.x
	_front = -player.global_basis.z
	for offset: float in [-0.72, 0.72]:
		var spawn_spot: Vector3 = player.global_position + _front * 3.5 + _left * offset
		var foe: Node3D = mission._spawn_enemy(spawn_spot, &"xeno", &"test", false)
		foe.set_physics_process(false)
		_survey_actors.append(foe)
		_survey_spots.append(spawn_spot)
	var voices: Array[Node] = _sound.get_children()
	var slot: int = AudioServer.get_bus_effect_count(0)
	_survey_meter = AudioEffectCapture.new()
	_survey_meter.buffer_length = 4.0
	AudioServer.add_bus_effect(0, _survey_meter)
	u.data["rate"] = AudioServer.get_mix_rate()
	u.data["rendered"] = DisplayServer.get_name() != "headless"
	await create_timer(1.6).timeout
	var point: Vector3 = player.eye_position() + _front * 3.35
	await _survey_take(&"empty", point, 0, 0)
	await _survey_take(&"occluded", point, 0, 0)
	await _survey_take(&"one", point, 1, 0)
	await _survey_take(&"two", point, 2, 0)
	await _survey_take(&"empty_break", point, 0, 1)
	await _survey_take(&"one_break", point, 1, 1)
	await _survey_take(&"one_late", point, 1, 2)
	await _survey_take(&"again", point, 0, 0)
	await _survey_take(&"noflash", point, 1, 0)
	await _survey_take(&"nodetail", point, 1, 0)
	await _survey_take(&"muted", point, 1, 0)
	await _survey_take(&"master", point, 1, 0)
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"SFX", 1.0)
	_survey_meter.clear_buffer()
	await create_timer(0.30).timeout
	u.check(not _sound.answer.playing, "unmuting cannot recall the last response")
	var resumed: int = _survey_meter.get_frames_available()
	u.check(resumed > 0.15 * AudioServer.get_mix_rate(), "mixer clock resumed")
	var tail_peak: float = 0.0
	for frame: Vector2 in _survey_meter.get_buffer(resumed):
		tail_peak = maxf(tail_peak, maxf(absf(frame.x), absf(frame.y)))
	u.check(tail_peak < 0.001, "no lingering sound after unmute")
	u.check(not AudioServer.is_bus_mute(0), "master restored")
	u.check(not AudioServer.is_bus_mute(AudioServer.get_bus_index(&"SFX")), "SFX restored")
	AudioServer.remove_bus_effect(0, slot)
	u.check(voices == _sound.get_children(), "no per-target voices")
	u.check(AudioServer.get_bus_volume_db(_voice) == _voice_db, "unchanged Voice gain")
	u.data["takes"] = _survey_records
	game.open_main_menu()
	await u.frames(4)
	u.finish("SHIFT_REPLY_RESULT")


func _survey_count(_position: Vector3, targets: Array[Node3D]) -> void:
	_survey_found = targets.size()
	_survey_pulses += 1


func _survey_cue(id: StringName, _position: Vector3, _positional: bool) -> void:
	if id == &"explosion":
		_survey_vault += 1
	if id == &"blast_big":
		_survey_fragments += 1


func _survey_take(label: StringName, point: Vector3, count: int, damage_order: int) -> void:
	_fresh()
	game.settings.set_value(&"impact_detail", label != &"nodetail")
	game.settings.set_value(&"flash_strength", 0.0 if label == &"noflash" else 1.0)
	var silent: bool = label in [&"muted", &"master"]
	game.settings.set_volume(&"Master", 0.0 if label == &"master" else 1.0)
	game.settings.set_volume(&"SFX", 0.0 if label == &"muted" else 1.0)
	var master_muted: bool = AudioServer.is_bus_mute(0)
	var sfx_muted: bool = AudioServer.is_bus_mute(AudioServer.get_bus_index(&"SFX"))
	u.check(master_muted == (label == &"master"), "master mute state " + label)
	u.check(sfx_muted == (label == &"muted"), "SFX mute state " + label)
	for index: int in _survey_actors.size():
		var offset: Vector3 = Vector3.UP * 14.0 if index >= count else Vector3.ZERO
		if label == &"occluded" and index == 0:
			# Stage a short blocked ray through the deck, within scan radius.
			offset = Vector3.DOWN * 3.20
		_survey_actors[index].global_position = _survey_spots[index] + offset
	await create_timer(0.28).timeout
	if label == &"occluded":
		var hidden: Node3D = _survey_actors[0]
		var aim: Vector3 = hidden.aim_point()
		var world: PhysicsDirectSpaceState3D = hidden.get_world_3d().direct_space_state
		var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(point, aim, 1)
		u.check(hidden.is_hittable(), "covered actor is still eligible")
		u.check(point.distance_to(aim) < _cast.lamp.reveal_radius, "inside scan radius")
		u.check(not world.intersect_ray(ray).is_empty(), "real world geometry covers the actor")
	_survey_audio._last_variant.clear()
	_survey_audio._rng.seed = 8183
	_survey_found = -1
	_survey_pulses = 0
	_survey_vault = 0
	_survey_fragments = 0
	_survey_meter.clear_buffer()
	await create_timer(0.17).timeout
	var hp: float = player.health
	var initial_armour: float = player.armor
	if damage_order == 1:
		_hurt(_left, 24.0)
	_cast._pulse(point)
	if damage_order == 2:
		_hurt(_left, 24.0)
	u.check(_survey_pulses == 1 and _survey_found == count, "resolved targets " + label)
	u.check(_survey_vault == 1 and _survey_fragments == 1, "one layered pulse " + label)
	u.check(player.health == hp, "no health loss " + label)
	u.check(player.armor == (initial_armour if damage_order == 0 else 0.0), "armour " + label)
	var reply: AudioStreamPlayer3D = _sound.answer
	var expected: bool = not silent and label != &"nodetail"
	u.check(reply.playing == expected, "reply eligibility " + label)
	if expected:
		var sample: String = "answer" if count > 0 else "unanswered"
		var asset: String = "res://audio/seven_impact/" + sample + ".wav"
		u.check(
				reply.stream.resource_path == asset,
				"choose the cue from the actual count " + label
		)
		u.check(reply.global_position.is_equal_approx(point), "cue remains at the marker")
		_check_scan(-8.0 if damage_order == 0 else -17.0)
	var take: Dictionary = {
		"targets": _survey_found,
		"damage_order": damage_order,
		"response": reply.stream.resource_path if reply.playing else "",
		"pitch": reply.pitch_scale,
		"db": reply.volume_db,
		"max_db": reply.max_db,
		"master_muted": master_muted,
		"sfx_muted": sfx_muted,
	}
	await create_timer(1.68).timeout
	var n: int = _survey_meter.get_frames_available()
	u.check(n > 1.5 * AudioServer.get_mix_rate(), "complete buffer " + label)
	u.check(_survey_meter.get_discarded_frames() == 0, "no overflow " + label)
	var frames: PackedVector2Array = _survey_meter.get_buffer(n)
	var peak: float = 0.0
	for frame: Vector2 in frames:
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	# This capture is upstream of the Master fader. When Master is muted
	# only the ordinary pulse may remain here, exactly as in nodetail.
	u.check(peak == 0.0 if sfx_muted else (peak > 0.01 and peak < 1.0), "level " + label)
	take["frames"] = n
	take["peak"] = peak
	_survey_records[label] = take
	var path: String = u.out_dir.path_join(String(label) + ".f32")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	u.check(file != null, "output " + label)
	if file != null:
		file.store_buffer(frames.to_byte_array())
		file.close()
	print("SHIFT_REPLY_TAKE ", label, " ", JSON.stringify(take))
