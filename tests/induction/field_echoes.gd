extends "res://tests/induction/field_actions.gd"
## Exercise the real melee finisher and dash controls. Synthetic heavy and
## ordinary hit packets below isolate false positives and burst cooldowns.

var _entries: Array[StringName] = []
var _sounds: Node
var _readings: Array[Dictionary] = []
var _contacts_at_lock: int = -1


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/echoes/isolated")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	menus = game.menus
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	var outputs: Array = _buses()
	var effects_before: int = AudioServer.get_bus_effect_count(0)
	var sfx: int = AudioServer.get_bus_index(&"SFX")
	var pre_sfx: int = AudioServer.get_bus_effect_count(sfx)
	pad = game.touch
	pad.force_visible = true
	game.start_induction()
	level = game.level
	mission = level.get_node("Mission")
	player = game.player
	intent = player.intent
	film = level.get_node("Orders")
	_sounds = level.get_node("FieldSound")
	_sounds.accent.connect(_heard)
	if DisplayServer.get_name() != "headless":
		u.check(AudioServer.get_bus_effect_count(sfx) == pre_sfx + 1, "one short SFX catch")
		u.check(AudioServer.get_bus_effect(sfx, pre_sfx) == _sounds.sfx_ceiling, "local SFX insert")
	var events: Node = root.get_node("CombatEvents")
	events.execution_started.connect(func(_e: Node3D) -> void:
		_executions += 1
		_contacts_at_lock = _entries.count(&"contact"))
	events.weapon_fired.connect(func(_id: StringName, _at: Transform3D) -> void: _shots += 1)
	for tick in 300:
		await process_frame
		if film.elapsed > 0.35 and not film.preparing:
			break
	film.skip()
	await u.frames(5)
	u.check(not paused and not film.active, "normal input after film")
	u.check(_entries.is_empty(), "staging did not trigger contact")
	u.check(
			not _sounds.get_node("Machines").is_physics_processing(),
			"foundry silent in chapter one"
	)
	_audit()
	if AudioServer.get_driver_name() == "Dummy" and DisplayServer.get_name() != "headless":
		await _spatial(sfx)
	player.armor = 0.0
	await _execution_button()
	u.check(_entries.count(&"release") == 1, "one settlement upon actual execution")
	# The trigger demonstration preceding the melee press can kill
	# its own target. Only the finisher itself must skip generic contact.
	u.check(_entries.count(&"contact") == _contacts_at_lock, "no generic contact on execution")
	u.check(_entries.count(&"armour") == 1, "one audible armour repayment")
	await _touch_jet()
	_false_hits()
	await _burst_window()
	_sounds._on_phase(&"relay")
	u.check(not _entries.has(&"relay"), "no relay accent after checkpoint snap")
	_sounds._on_phase(&"hold")
	u.check(_entries.count(&"hold") == 1, "live hold contact")
	_sounds._on_phase(&"bell")
	u.check(
			not _entries.has(&"bell") and not _sounds.get_node("Copper").playing,
			"nothing on top of bell"
	)
	u.check(outputs == _buses(), "no user mix changes")
	game.open_main_menu()
	await u.frames(5)
	# The main menu keeps the previous map paused until the next load.
	for node: Node in _sounds.find_children("*", "Node", true, false):
		if node is AudioStreamPlayer or node is AudioStreamPlayer3D:
			u.check(not node.playing, "menu silence " + String(node.name))
	await _enter(false)
	await u.frames(4)
	u.check(not is_instance_valid(_sounds), "sound rack freed on campaign entry")
	u.check(AudioServer.get_bus_effect_count(0) == effects_before, "limiter removed")
	u.check(AudioServer.get_bus_effect_count(sfx) == pre_sfx, "SFX insert removed")
	u.check(
			not player.field_mode and not game.level.has_node("FieldSound"),
			"classic campaign isolated"
	)
	u.check(outputs == _buses(), "bus preferences maintained")
	u.data["cues"] = _entries
	u.data["decoded"] = _readings
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_ECHOES_RESULT")


func _heard(id: StringName, _pitch: float, _position: Vector3) -> void:
	_entries.append(id)


func _buses() -> Array:
	var values: Array = []
	for bus: int in AudioServer.bus_count:
		values.append(
				[
					AudioServer.get_bus_name(bus),
					AudioServer.get_bus_volume_db(bus),
					AudioServer.is_bus_mute(bus),
				]
		)
	return values


func _audit() -> void:
	var all: Dictionary = {}
	var hand: Node = _sounds.get_node("Handwork")
	var mechanism: AudioStreamPlayer = hand.get_node("Mechanism")
	var surface: AudioStreamPlayer3D = hand.get_node("Surface")
	u.check(mechanism.bus == &"Weapons" and surface.bus == &"Impacts", "weapon and surface buses")
	for node: Node in _sounds.find_children("*", "Node", true, false):
		if not (node is AudioStreamPlayer3D or node is AudioStreamPlayer):
			continue
		u.check(
				node.playback_type == AudioServer.PLAYBACK_TYPE_STREAM,
				"through limiter " + String(node.name)
		)
		if node == mechanism or node == surface:
			u.check(node.max_polyphony == 1 and node.stream == null and not node.playing,
					"single idle channel " + String(node.name))
			continue
		u.check(node.bus in [&"Impacts", &"UI", &"SFX"], "SFX family " + String(node.name))
		u.check(
				node.max_polyphony == 1 and node.stream != null,
				"one assigned player " + String(node.name)
		)
		all[node.stream] = true
	var machines: Node = _sounds.get_node("Machines")
	for stream: AudioStream in (
			_sounds.currents
			+ _sounds.impacts
			+ [
				_sounds.relief,
				_sounds.release,
				machines.return_water,
				machines.exhaust,
				machines.elevator,
			]
	):
		all[stream] = true
	u.check(all.size() == 15, "15 distinct one shots")
	var dynamic: Dictionary = {}
	for stream: AudioStream in [hand.wind, hand.detent, hand.seat, hand.snap, hand.ring, hand.blade] + hand.stone:
		u.check(stream is AudioStreamWAV, "handwork has a WAV for each action")
		if stream is AudioStreamWAV:
			dynamic[stream] = true
	u.check(dynamic.size() == 9, "nine distinct handwork takes")
	all.merge(dynamic)
	for take: AudioStreamWAV in all:
		var play: AudioStreamPlayback = take.instantiate_playback()
		play.start()
		var fs: float = AudioServer.get_mix_rate()
		var length: int = ceili(take.get_length() * fs)
		var first: int = -1
		var i: int = 0
		var peak: float = 0.0
		while i < length:
			var chunk: PackedVector2Array = play.mix_audio(1.0, 512)
			for stereo: Vector2 in chunk:
				peak = maxf(peak, absf(stereo.x))
				if first < 0 and absf(stereo.x) > 0.002:
					first = i
				i += 1
			if chunk.size() < 512:
				break
		play.stop()
		var label: String = take.resource_path.get_file()
		u.check(
				not take.stereo and take.loop_mode == AudioStreamWAV.LOOP_DISABLED,
				"mono non-looping " + label
		)
		if label == "armour.wav":
			# The existing reward answers the impact with a deliberate 36 ms delay.
			u.check(first / fs > 0.033 and first / fs < 0.040, "offset armour catch")
		else:
			u.check(first >= 0 and first / fs < 0.01, "immediate attack " + label)
		if dynamic.has(take):
			u.check(peak > 0.34 and peak < 1.0, "handwork signal and headroom " + label)
		else:
			u.check(peak > 0.34 and peak < 0.8, "decoded headroom " + label)
		_readings.append({ "cue": label, "lead_s": float(first) / fs, "peak": linear_to_db(peak) })


func _touch_jet() -> void:
	var enemy: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 4.0,
			&"xeno",
			&"watch",
			false
	)
	enemy.stagger_for(3.0)
	_press(&"dodge")
	await u.frames(3)
	u.check(player.is_dodging() and _entries.count(&"dash") == 1, "one jet per actual dash")
	var result: StringName = player.resolve_enemy_attack(enemy, 1.0, &"normal", &"test")
	u.check(result == &"perfect_dodge", "actual perfect result")
	player.resolve_enemy_attack(enemy, 1.0, &"normal", &"test")
	u.check(_entries.count(&"perfect") == 1, "no double cue on same dash")
	u.check(_sounds.get_node("Air").stream == _sounds.relief, "relief replaces gust")
	_press(&"dodge")
	await u.frames(4)
	u.check(_entries.count(&"dash") == 1, "pending cooldown silent")
	var air: AudioStreamPlayer3D = _sounds.get_node("Air")
	u.data["air_before_pause"] = _air_state(air)
	paused = true
	await physics_frame
	u.check(not air.playing and not air.stream_paused, "first paused physics tick retires the jet")
	await u.frames(2)
	u.data["air_during_pause"] = _air_state(air)
	u.check(not air.playing, "pause clears air")
	paused = false
	await u.frames(10)
	u.data["air_after_pause"] = _air_state(air)
	u.check(not air.playing and not air.stream_paused, "resume does not replay the interrupted jet")
	u.check(_entries.count(&"dash") == 1, "unpausing mid dodge makes no second puff")
	enemy.queue_free()
	await u.frames(5)


func _air_state(air: AudioStreamPlayer3D) -> Dictionary:
	return {"physics": Engine.get_physics_frames(), "render": Engine.get_process_frames(),
			"paused": paused, "rack_active": _sounds.is_processing(), "playing": air.playing,
			"stream_paused": air.stream_paused, "position": air.get_playback_position()}


func _strike(foe: Node3D) -> RefCounted:
	var packet: RefCounted = load("res://game/core/hit_info.gd").new()
	packet.target = foe
	packet.attacker = player
	packet.is_melee = true
	packet.tier = 2
	packet.damage = 4.0
	packet.weapon_id = &"chainsword"
	return packet


func _false_hits() -> void:
	var n: int = _entries.size()
	var foe: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 5.0,
			&"xeno",
			&"watch",
			false
	)
	foe.stagger_for(3.0)
	_sounds._on_hit(null)
	_sounds._on_hit(_strike(player))
	var pkt: RefCounted = _strike(foe)
	pkt.attacker = foe
	_sounds._on_hit(pkt)
	pkt.attacker = player
	pkt.damage = 0.0
	_sounds._on_hit(pkt)
	pkt.damage = 8.0
	pkt.tier = 1
	_sounds._on_hit(pkt)
	pkt.tier = 4
	pkt.killed = true
	_sounds._on_hit(pkt)
	_sounds._on_end(foe)
	pkt.tier = 2
	pkt.weapon_id = &"parry"
	_sounds._on_hit(pkt)
	u.check(_entries.size() == n, "no off-chapter, ordinary, empty, parry or overkill cue")
	foe.queue_free()


func _burst_window() -> void:
	var foe: Node3D = mission._spawn_enemy(
			player.global_position + Vector3.FORWARD * 5.0,
			&"xeno",
			&"watch",
			false
	)
	foe.stagger_for(5.0)
	# The field chainsword contains its own body impact. Keep the
	# contact signal without claiming the dry slot.
	var contacts: int = _entries.count(&"contact")
	await create_timer(0.225, true, false, true).timeout
	_sounds._on_hit(_strike(foe))
	u.check(_entries.count(&"contact") == contacts + 1 and not _sounds.get_node("Contact").playing,
			"blade accent without duplicate dry impact")
	var used: Array[AudioStream] = []
	for i: int in 3:
		await create_timer(0.225, true, false, true).timeout
		var pkt: RefCounted = _strike(foe)
		# Generic heavy impacts still rotate all three takes.
		pkt.weapon_id = &"kick"
		for j: int in 200:
			_sounds._on_hit(pkt)
		u.check(_entries.count(&"contact") == contacts + i + 2, "single accent per burst")
		var take: AudioStream = _sounds.get_node("Contact").stream
		u.check(not used.has(take), "no repeated take")
		used.append(take)
	_sounds._stage(true)
	u.check(not _sounds.get_node("Contact").playing, "cut takes over contact")
	foe.queue_free()


func _spatial(sfx: int) -> void:
	# In this fixture the shared director is off on Dummy. Move the original
	# emitters around the real game camera, while all other actors are idle.
	var meter := AudioEffectCapture.new()
	meter.buffer_length = 1.5
	AudioServer.add_bus_effect(sfx, meter)
	await create_timer(0.5, true, false, true).timeout
	var values: Dictionary = {}
	for node: String in ["Air", "Machines/Wheel"]:
		var voice: AudioStreamPlayer3D = _sounds.get_node(node)
		var origin: Vector3 = voice.global_position
		var left: Vector2 = await _listen_to(meter, voice, Vector3(-1.5, 0, -1.5))
		var right: Vector2 = await _listen_to(meter, voice, Vector3(1.5, 0, -1.5))
		var distant: Vector2 = await _listen_to(meter, voice, Vector3(6.0, 0, -6.0))
		var silent: Vector2 = await _listen_to(meter, voice, Vector3(10.0, 0, -10.0))
		voice.global_position = origin
		u.check(left.x - left.y > 3.0 and right.y - right.x > 3.0, "clear sidedness " + node)
		u.check(absf(left.x - right.y) < 2.0, "both sides equally audible " + node)
		u.check(right.y - distant.y > 8.0, "distance rolloff " + node)
		u.check(silent.x < -72.0 and silent.y < -72.0, "beyond audible radius " + node)
		values[node] = [str(left), str(right), str(distant), str(silent)]
	u.data["stereo_db"] = values
	u.check(meter.get_discarded_frames() == 0, "stereo capture kept all samples")
	for i: int in AudioServer.get_bus_effect_count(sfx):
		if AudioServer.get_bus_effect(sfx, i) == meter:
			AudioServer.remove_bus_effect(sfx, i)
			break


func _listen_to(meter: AudioEffectCapture, voice: AudioStreamPlayer3D, offset: Vector3) -> Vector2:
	voice.global_position = root.get_camera_3d().global_transform * offset
	await u.frames(3)
	meter.clear_buffer()
	voice.play()
	await create_timer(voice.stream.get_length() + 0.13, true, false, true).timeout
	voice.stop()
	var available: int = meter.get_frames_available()
	u.check(available > 3000, "mixed spatial samples")
	var energy := Vector2.ZERO
	if available > 0:
		for stereo: Vector2 in meter.get_buffer(available):
			energy += stereo * stereo
		energy /= float(available)
	return Vector2(
			linear_to_db(maxf(1.0e-7, sqrt(energy.x))),
			linear_to_db(maxf(1.0e-7, sqrt(energy.y)))
	)
