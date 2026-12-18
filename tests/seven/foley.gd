extends SceneTree
## The first-person mechanism and the existing game audio director share
## actual event signals. Music, dialogue and ambience are isolated here.

const Util = preload("res://tests/doom/check_util.gd")
const Surface = preload("res://game/induction/impact_surface.gd")

var _u: RefCounted
var _stage: Node3D
var _actor: CharacterBody3D
var _kit: Node
var _audio: Node
var _hands: Node
var _events: Node
var _settings: Node
var _allowed: bool = true
var _layers: Array[StringName] = []
var _body: Array[StringName] = []
var _strike: Vector3
var _plate: Node3D
var _arch: Node3D
var _soft: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _source() -> Node:
	return _actor if _allowed else null


func _layer(kind: StringName, at: Vector3) -> void:
	_layers.append(kind)
	_strike = at


func _core(id: StringName, _position: Vector3, _spatial: bool) -> void:
	_body.append(id)


func _run() -> void:
	_u = Util.new(self)
	if _u.out_dir.is_empty():
		_u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/weight/audio")
	DirAccess.make_dir_recursive_absolute(_u.out_dir)
	_stage = load("res://tests/seven/foley_rig.tscn").instantiate()
	_audio = _stage.get_node("AudioDirector")
	_settings = _stage.get_node("GameSettings")
	var compare: bool = OS.get_cmdline_user_args().has("stock")
	var capture: bool = compare or OS.get_cmdline_user_args().has("mix")
	_audio.allow_dummy_driver = capture
	_settings.path = "user://seven_isolated_audio.cfg"
	root.add_child(_stage)
	_actor = _stage.get_node("Player")
	_actor.field_mode = true
	_actor.set_input_owner(&"script")
	_actor.set_physics_process(false)
	_actor.camera.make_current()
	_kit = _actor.weapons
	_kit.set_physics_process(false)
	_kit.loadout.clear()
	for id: String in [
		"v2/weapons/bolter",
		"induction/star_rail",
		"v2/weapons/chainsword",
		"v2/weapons/heavy_minigun",
	]:
		_kit.loadout.append(load("res://game/%s.tres" % id))
	_kit.start_slot = 2
	_kit.reset_loadout()
	_events = root.get_node("CombatEvents")
	_hands = _stage.get_node("Handwork")
	_hands.actor = _source
	_hands.accent.connect(_layer)
	_audio.cue_played.connect(_core)
	_plate = _stage.get_node("Plate/Hitbox")
	_arch = _stage.get_node("Arch")
	_soft = _stage.get_node("Target")
	await process_frame
	_settings.impact_detail = not compare
	_u.check(_stage.get_node("Ratchet").bus == &"SFX", "dry voice follows the effects slider")
	_u.check(_stage.get_node("Air").bus == &"SFX", "spatial voice follows effects settings")
	_u.check(_hands.get_child_count() == 0, "no extra voices")
	if capture:
		await _capture()
	else:
		_automatic()
		_heavy()
		_travel()
		_materials()
		_priority()
		_fallback()
	_u.data["layers"] = _layers
	_u.data["director"] = _body
	_hands.reset()
	_audio.stop_all()
	_stage.queue_free()
	await process_frame
	await process_frame
	_u.finish("SEVEN_FOLEY_RESULT")


func _capture() -> void:
	# Run on the real-time Dummy mixer without fixed FPS. Capturing the
	# isolated field layers here also measures the signal before limiting.
	_audio._rng.seed = 54
	var meter: AudioEffectCapture = AudioEffectCapture.new()
	meter.buffer_length = 12.0
	var slot: int = AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0, meter)
	await create_timer(0.30).timeout
	meter.clear_buffer()
	await create_timer(0.12).timeout
	_switch(&"bolter")
	_actor.intent.fire = true
	for i in 14:
		_shot()
		await create_timer(0.143).timeout
	_actor.intent.clear()
	await create_timer(0.28).timeout
	for i in 3:
		_kit.burst_shots = 0
		_shot()
		await create_timer(0.32).timeout
	_switch(&"rail")
	await create_timer(0.22).timeout
	_shot()
	await create_timer(0.84).timeout
	_switch(&"heavy_minigun")
	await create_timer(0.21).timeout
	_actor.intent.fire = true
	for i in 12:
		_shot()
		await create_timer(0.04).timeout
	_actor.intent.clear()
	await create_timer(0.45).timeout
	_switch(&"chainsword")
	await create_timer(0.31).timeout
	for target: Node3D in [null, _soft, _plate]:
		_kit.swinging = true
		_kit.swing_left = _kit.current.swing_time
		_events.melee_swung.emit(&"chainsword")
		for step in 7:
			await create_timer(0.02).timeout
			_kit.swing_left -= 0.02
		if target != null:
			_hit(target)
		_kit.swinging = false
		await create_timer(0.41).timeout
	_events.surface_hit.emit(_arch.global_position, Vector3.UP, &"bolter", _arch)
	await create_timer(0.64).timeout
	var count: int = meter.get_frames_available()
	_u.check(count > AudioServer.get_mix_rate() * 6.0, "real-time sample captured")
	_u.check(meter.get_discarded_frames() == 0, "capture stayed inside the buffer")
	var samples: PackedVector2Array = meter.get_buffer(count)
	AudioServer.remove_bus_effect(0, slot)
	if samples.is_empty():
		return
	var peak: float = 0.0
	var bytes: PackedByteArray
	bytes.resize(samples.size() * 4)
	for i in samples.size():
		var frame: Vector2 = samples[i]
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
		bytes.encode_s16(i * 4, roundi(clampf(frame.x, -1.0, 1.0) * 32767.0))
		bytes.encode_s16(i * 4 + 2, roundi(clampf(frame.y, -1.0, 1.0) * 32767.0))
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = true
	stream.mix_rate = roundi(AudioServer.get_mix_rate())
	stream.data = bytes
	var path: String = _u.out_dir.path_join("field.wav")
	_u.check(stream.save_to_wav(path) == OK, "sample written")
	_u.check(peak > 0.01 and peak < 1.0, "audible mix below clipping")
	_u.data["peak_dbfs"] = linear_to_db(peak)
	_u.data["sample_rate"] = stream.mix_rate
	_u.data["seconds"] = float(count) / float(stream.mix_rate)
	_u.data["impact_detail"] = _settings.impact_detail


func _switch(id: StringName) -> void:
	if _kit.current.id != id:
		_u.check(_kit.select_weapon_id(id), "equipment changes")
	_actor.intent.clear()
	_kit.burst_shots = 0


func _shot() -> void:
	_events.weapon_fired.emit(_kit.current.id, Transform3D.IDENTITY)
	_kit.burst_shots += 1


func _advance(seconds: float) -> void:
	for i in ceili(seconds * 60.0):
		_hands._process(1.0 / 60.0)


func _automatic() -> void:
	_switch(&"bolter")
	var rounds: int = _kit.rounds()
	_actor.intent.fire = true
	for i in 14:
		_shot()
		_advance(0.14)
	_u.check(_body.count(&"dbs_shot") == 14, "each accepted report has a core")
	_u.check(_body.count(&"ak_tail") == 1, "only the leading report carries the long tail")
	_u.check(_layers == [&"first"], "no mechanical restart under sustained fire")
	_actor.intent.clear()
	_advance(0.32)
	_u.check(_layers == [&"first", &"snap"], "one short return after release")
	for i in 3:
		_kit.burst_shots = 0
		_shot()
		_advance(0.20)
	_u.check(_layers.count(&"first") == 4 and _layers.count(&"snap") == 4, "three distinct taps")
	_u.check(
			_body.count(&"ak_tail") == 4 and rounds == _kit.rounds(),
			"display leaves resources alone"
	)
	_kit.burst_shots = 0
	_shot()
	_allowed = false
	_advance(0.16)
	_allowed = true
	_advance(0.16)
	_u.check(_layers.count(&"snap") == 4, "pause discards pending return")


func _heavy() -> void:
	_switch(&"rail")
	_shot()
	_advance(0.10)
	_u.check(_layers.back() == &"load", "heavy report carries longer")
	_advance(0.18)
	_u.check(_layers.count(&"seat") == 1, "heavy settle once")
	_switch(&"heavy_minigun")
	_actor.intent.fire = true
	for i in 8:
		_shot()
		_advance(0.04)
	_u.check(_body.count(&"chaingun_shot") == 8, "rotary body per accepted report")
	_u.check(_layers.count(&"load") == 2, "continuous heavy has one leading load")
	_switch(&"chainsword")
	_advance(0.3)
	_u.check(_layers.count(&"seat") == 1, "interrupted settle is never replayed")


func _travel() -> void:
	_kit.swinging = true
	_kit.swing_left = _kit.current.swing_time
	_events.melee_swung.emit(&"chainsword")
	_u.check(_body.has(&"axe_swing") and not _body.has(&"saw_bite"), "miss has air without contact")
	var drive: AudioStreamPlayer = _stage.get_node("Ratchet")
	var pitch: float = drive.pitch_scale
	_kit.swing_left -= 0.10
	_advance(0.02)
	_u.check(drive.pitch_scale > pitch, "wind rises on the simulation clock")
	_kit.swinging = false
	_advance(0.02)
	_u.check(not drive.playing, "cancel stops the rise")
	_hit(_soft)
	_u.check(_body.count(&"saw_bite") == 1, "bite requires actual contact")


func _hit(target: Node3D) -> void:
	var hit: RefCounted = load("res://game/core/hit_info.gd").new()
	hit.target = target
	hit.attacker = _actor
	hit.damage = 1.0
	hit.tier = 2
	hit.is_melee = true
	hit.position = target.global_position
	hit.weapon_id = &"chainsword"
	_events.hit_landed.emit(hit)


func _materials() -> void:
	_u.check(Surface.read(_plate) == &"metal", "hitbox inherits metal")
	_u.check(Surface.read(_arch) == &"stone", "marked arch")
	_u.check(Surface.read(null) == &"stone", "missing world surface")
	_u.check(Surface.for_hit(null) == &"flesh", "ordinary actor fallback")
	var bodies: int = _body.count(&"hit_flesh_heavy")
	_hit(_plate)
	_u.check(_body.count(&"hit_flesh_heavy") == bodies, "hard contact has no soft duplicate")
	_u.check(
			_layers.back() == &"metal" and _strike == _plate.global_position,
			"plate at the contact"
	)
	var size: int = _hands.get_child_count()
	for i in 240:
		_events.surface_hit.emit(_arch.global_position, Vector3.UP, &"bolter", _arch)
	_u.check(_layers.count(&"stone") == 0, "a cluster keeps its first material")
	_advance(0.1)
	_events.surface_hit.emit(_arch.global_position, Vector3.UP, &"bolter", _arch)
	_u.check(_layers.count(&"stone") == 1 and _strike == _arch.global_position, "stone is spatial")
	_advance(0.1)
	_events.surface_hit.emit(Vector3(0, 0, -80), Vector3.UP, &"bolter", _plate)
	_u.check(_layers.count(&"metal") == 1, "distant contact culled")
	_u.check(size == _hands.get_child_count(), "voice count stays fixed")


func _priority() -> void:
	_hands.reset()
	var dry: AudioStreamPlayer = _stage.get_node("Ratchet")
	var wet: AudioStreamPlayer3D = _stage.get_node("Air")
	var before: int = _layers.size()
	_switch(&"bolter")
	dry.play()
	wet.play()
	_shot()
	_events.surface_hit.emit(_arch.global_position, Vector3.UP, &"bolter", _arch)
	_u.check(_layers.size() == before, "mechanism and dodge outrank the new voices")
	_hands.reset()
	_u.check(dry.playing and wet.playing, "reset releases only borrowed voices")
	dry.stop()
	wet.stop()
	var initial: AudioStream = dry.stream
	var air: AudioStream = wet.stream
	var dry_gain: float = dry.volume_db
	var wet_gain: float = wet.volume_db
	_kit.burst_shots = 0
	_shot()
	_events.surface_hit.emit(_arch.global_position, Vector3.UP, &"bolter", _arch)
	_u.check(dry.stream != initial and wet.stream != air, "free voices are reused")
	_hands.cancel_hand()
	_hands.return_air()
	_u.check(dry.stream == initial and wet.stream == air, "bridge and dodge restore their samples")
	_u.check(dry.volume_db == dry_gain and wet.volume_db == wet_gain, "original gains returned")


func _fallback() -> void:
	var old: int = _layers.size()
	_settings.impact_detail = false
	_switch(&"bolter")
	var tails: int = _body.count(&"ak_tail")
	_shot()
	_shot()
	_advance(0.4)
	_u.check(
			_layers.size() == old and _body.count(&"ak_tail") == tails + 2,
			"original reports with detail off"
	)
	_events.player_damaged.emit(8.0, Vector3.LEFT, &"test")
	_u.check(_body.has(&"player_hurt"), "detail off restores the original injury cue")
	_settings.impact_detail = true
	var old_injuries: int = _body.count(&"player_hurt")
	_actor.health = 27.0
	_events.player_damaged.emit(18.0, Vector3.LEFT, &"test")
	_u.check(
			_audio._health_estimate == 27.0 and _body.count(&"player_hurt") == old_injuries,
			"field health follows the player"
	)
	_audio._process(0.1)
	_u.check(_body.has(&"player_breath_low"), "low-health loop survives the injury mix")
	_actor.field_mode = false
	var reports: int = _body.count(&"ak_tail")
	_shot()
	_shot()
	_u.check(_body.count(&"ak_tail") == reports + 2, "classic mode remains independent")
