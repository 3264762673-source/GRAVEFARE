extends "res://tests/induction/field_phone.gd"
## Use actual loss, settings and Relay paths. The optional real-time test
## only reads the existing Impacts meters and never inserts an audio effect.

var _sound: Node
var _cast: Node
var _left: Vector3
var _front: Vector3
var _voice: int
var _voice_db: float


func _run() -> void:
	await _enter_phone()
	mission.set_physics_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	game.settings.can_save = false
	game.settings.set_value(&"impact_detail", true)
	game.settings.set_value(&"vibration", false)
	game.settings.set_value(&"camera_strength", 0.0)
	game.settings.set_volume(&"Master", 1.0)
	game.settings.set_volume(&"SFX", 1.0)
	player.invulnerable = false
	_cast = game.get_node("RelayCast")
	_sound = _cast.get_node("ImpactSound")
	_voice = AudioServer.get_bus_index(&"Voice")
	_voice_db = AudioServer.get_bus_volume_db(_voice)
	await u.frames(3)
	_left = -player.global_basis.x
	_front = -player.global_basis.z
	var voices: Array[Node] = _sound.get_children()
	for voice: Node in voices:
		u.check(voice.bus == &"Impacts", "%s follows the existing effects control" % voice.name)
	if _arg("meter", "off") == "on":
		await _meter()
	else:
		_burst(false)
		_burst(true)
		for scale: float in [1.0, 0.25]:
			var prior: float = Engine.time_scale
			Engine.time_scale = scale
			await _next_beat()
			Engine.time_scale = prior
		_fallback()
	u.check(voices == _sound.get_children(), "the original voice pool was reused")
	u.check(AudioServer.get_bus_volume_db(_voice) == _voice_db, "voice gain retained")
	game.open_main_menu()
	await u.frames(3)
	u.finish("DAY_AUDIO_RESULT")


func _fresh() -> void:
	player.set_armor_capacity(24.0)
	player.heal(player.balance.max_health, &"fixture")
	_sound._reset(&"fixture", 1)


func _hurt(side: Vector3, amount: float = 1.0) -> void:
	player.take_damage(amount, player.global_position + side, &"crowd")


func _check_voice(id: String, side: Vector3, gain: float) -> void:
	var source: AudioStreamPlayer3D = _sound.get_node(id)
	var offset: Vector3 = source.global_position - player.camera.global_position
	u.check(source.playing, "%s is queued immediately" % id)
	u.check(offset.distance_to(side * 0.94) < 0.001, "%s holds the incoming bearing" % id)
	u.check(is_equal_approx(source.volume_db, gain), "%s gain %.1f" % [id, gain])


func _burst(scan_first: bool) -> void:
	_fresh()
	var life: float = player.health
	var start: int = _cast.ledger.snapshot().size()
	var side: Vector3 = _left if scan_first else -_left
	for d: Vector3 in [side, -side, _front, _front, _front, _front]:
		_hurt(d)
	_check_voice("PlateA", side, -4.0)
	_check_voice("PlateB", -side, -10.0)
	u.check(player.armor == 18.0 and _sound.shells_heard == 6, "six absorbed hits settled")
	var at: Vector3 = player.eye_position() + _front * 1.5
	if scan_first:
		_cast._pulse(at)
		_check_scan(-8.0)
	_hurt(side, 19.0)
	if not scan_first:
		_cast._pulse(at)
	_check_scan(-17.0)
	for d: Vector3 in [-side, _front, _front, _front, _front]:
		_hurt(d)
	_check_voice("PlateA", side, -13.0)
	_check_voice("PlateB", -side, -19.0)
	_check_voice("Fracture", side, -1.0)
	_check_voice("BodyA", side, -9.0)
	_check_voice("BodyB", -side, -15.0)
	u.check(_sound.breaks == 1 and _sound.breaths == 1, "one break and one breath")
	u.check(player.health == life - 6.0 and _sound.bodies_heard == 6, "six body losses settled")
	var count: int = 0
	for row: Dictionary in _cast.ledger.snapshot().slice(start):
		if row.phase == &"hurt":
			count += 1
	u.check(count == 13, "six plate hits plus a break and six life losses recorded")


func _check_scan(gain: float) -> void:
	u.check(_sound.answer.playing and _sound.answer.volume_db == gain, "scan gain %.1f" % gain)


func _next_beat() -> void:
	_fresh()
	_hurt(_left)
	var lead: AudioStreamPlayer3D = _sound.get_node("PlateA")
	var origin: Vector3 = lead.global_position
	for d: Vector3 in [_left, Vector3.ZERO, (_left + _front).normalized()]:
		await u.frames(1)
		_hurt(d)
	u.check(not _sound.get_node("PlateB").playing, "unknown and nearby hits leave a slot open")
	_hurt(-_left)
	_check_voice("PlateB", -_left, -10.0)
	await u.frames(1)
	_hurt(_front)
	u.check(
			lead.global_position == origin and lead.volume_db == -4.0,
			"lead holds through tick four"
	)
	await u.frames(1)
	_hurt(_front)
	_check_voice("PlateA", _front, -4.0)
	_hurt(_left, player.armor + 1.0)
	await u.frames(11)
	_hurt(-_left)
	_check_voice("BodyB", -_left, -3.0)
	u.check(_sound.breaths == 1, "breath remains gated past crack priority")
	_cast._pulse(player.eye_position() + _front * 2.0)
	_check_scan(-8.0)
	await u.frames(22)
	_hurt(_left)
	u.check(_sound.breaths == 2, "a fresh breath can accompany a new hit")


func _silent() -> bool:
	for voice: Node in _sound.get_children():
		if voice.playing:
			return false
	return true


func _fallback() -> void:
	_fresh()
	_hurt(_left, 25.0)
	_cast._pulse(player.eye_position() + _front)
	game.settings.set_value(&"impact_detail", false)
	u.check(_silent(), "disabling extra detail retires voices already in flight")
	_hurt(_left)
	u.check(_silent() and _sound.bodies_heard == 1, "no detail onset while disabled")
	game.settings.set_value(&"impact_detail", true)
	_hurt(-_left)
	_check_voice("BodyA", -_left, -3.0)
	for channel: StringName in [&"SFX", &"Master"]:
		_fresh()
		_hurt(_left)
		game.settings.set_volume(channel, 0.0)
		u.check(_silent(), "muting %s retires an active hit" % channel)
		_hurt(_front, player.armor + player.health - 12.0)
		_cast._pulse(player.eye_position() + _front)
		u.check(player.health == 12.0 and _silent(), "muted attack settles without extra voices")
		game.settings.set_volume(channel, 1.0)
		_hurt(-_left)
		_check_voice("BodyA", -_left, -3.0)
		u.check(_sound.warnings == 0 and _sound.breaks == 0, "no delayed low or fracture tone")
		player.heal(60.0, &"fixture")
		_hurt(_left, player.health - 12.0)
		u.check(_sound.warnings == 1, "healing permits a fresh low warning")
		_sound._reset(&"fixture", 1)
		_hurt(_front)
		u.check(_sound.warnings == 0, "low checkpoint resumes quietly")


func _meter() -> void:
	# Use real time. Fixed FPS can finish before the first mixer buffer.
	await create_timer(0.6).timeout
	var bus: int = AudioServer.get_bus_index(&"Impacts")
	var peaks: Array[Vector2] = []
	for pattern: Array in [
		[_left],
		[_left, _left, _left, _left, _left, _left],
		[_left, -_left, _front, _front, _front, _front],
		[-_left, _left, _front, _front, _front, _front],
	]:
		_fresh()
		for d: Vector3 in pattern:
			_hurt(d)
		var peak := Vector2(-300.0, -300.0)
		for i: int in 30:
			await physics_frame
			peak.x = maxf(peak.x, AudioServer.get_bus_peak_volume_left_db(bus, 0))
			peak.y = maxf(peak.y, AudioServer.get_bus_peak_volume_right_db(bus, 0))
		print("DAY_METER pattern=", peaks.size(), " peak_db=", peak)
		peaks.append(peak)
		u.check(peak.x > -36 and peak.y > -36, "active stereo meter")
		u.check(maxf(peak.x, peak.y) < -3.0, "isolated impacts retain headroom")
	u.check(peaks[1].distance_to(peaks[0]) < 0.5, "same-side cluster retains single-hit peak")
	u.check(peaks[2].x - peaks[2].y > 2.0, "left lead survives later frontal contacts")
	u.check(peaks[3].y - peaks[3].x > 2.0, "right lead survives later frontal contacts")
	u.data["impacts_db"] = peaks
