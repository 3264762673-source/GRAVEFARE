extends "res://tests/induction/field_foundry_checkpoint.gd"
## Run with --realtime for the audio mixer. Use early=on to hold the machinery.
## The inherited recovery fixture moves to test stations and kills the player
## twice, including in the middle of the second valve.

var _rack: Node
var _machine: Node
var _ping: Array[StringName] = []
var _sources: Dictionary = {}
var _logs: Array[Dictionary] = []
var _interrupt: bool


func _result_marker() -> String:
	return "FIELD_ECHO_ROUTE_RESULT"


func _enter(timed: bool) -> void:
	await super._enter(timed)
	_interrupt = _arg("early", "off") == "on"
	_rack = level.get_node("FieldSound")
	_machine = _rack.get_node("Machines")
	_rack.accent.connect(_heard)
	_sources[&"high"] = mission.valves[&"high"].aim_point()
	_sources[&"low"] = mission.valves[&"low"].aim_point()
	_sources[&"vent"] = mission.steam_wall.global_position
	_sources[&"lift"] = mission.deck.global_position
	_sources[&"quench"] = mission.core_glow.global_position + Vector3.UP * 3.0


func _heard(id: StringName, pitch: float, position: Vector3) -> void:
	if id == &"door":
		_sources[id] = mission.core_door.global_position
	elif id == &"deck":
		_sources[id] = mission.deck.global_position
	if not _sources.has(id):
		return
	var point: Vector3 = _sources[id]
	u.check(point.distance_to(position) < 0.025, "on part " + String(id))
	if id in [&"high", &"low"]:
		u.check(not orders.active and not mission.valves[id].paused, "only a moving wheel")
		u.check((pitch > 1.0) == (id == &"high"), "register " + String(id))
	else:
		u.check(not orders.active and not paused, "live machine " + String(id))
	_ping.append(id)
	_logs.append(
			{
				"id": id,
				"pitch": pitch,
				"source": str(position),
				"time": snappedf(orders.elapsed, 0.001),
			}
	)


func _quiet(label: String) -> void:
	for voice: Node in _machine.get_children():
		u.check(
				not voice.playing and not voice.stream_paused,
				label + " stops " + String(voice.name)
		)
	# Radio is now a live channel. Only a death or the exit is a hard cut.
	if label.begins_with("checkpoint") or label == "results":
		u.check(not orders.get_node("Dialogue").playing, label + " ends speech")


func _turn(id: StringName, pause_test: bool) -> void:
	var n: int = _ping.count(id)
	await super._turn(id, pause_test)
	u.check(_ping.count(id) == n + 6, "two detents per revolution " + String(id))


func _settled(label: String) -> void:
	# A valve seal can still be ringing after a mover reaches its stop.
	# Wait for natural tails without stopping a player from this fixture.
	var timeout: int = Time.get_ticks_msec() + 4500
	while Time.get_ticks_msec() < timeout:
		var audible := false
		for child: Node in _machine.get_children():
			audible = audible or child.playing or child.stream_paused
		if not audible:
			break
		await process_frame
	_quiet(label)


func _portrait_hold() -> void:
	var turn: Control = orders.get_node("HudLayer/Turn")
	var water: AudioStreamPlayer3D = _machine.get_node("Water")
	u.check(water.playing, "pressure begins on the live call")
	var count: int = _ping.size()
	turn.show()
	await u.frames(2)
	u.check(water.stream_paused, "orientation pauses stream")
	turn.hide()
	await u.frames(2)
	u.check(water.playing and not water.stream_paused, "orientation resumes stream")
	u.check(_ping.size() == count, "orientation never restarts an accent")


func _check_first_call(branch: int) -> void:
	await u.frames(3)
	await _portrait_hold()
	await super._check_first_call(branch)
	await _settled("first call")


func _coolant_hold() -> void:
	await u.frames(3)
	await _portrait_hold()


func _check_cooling() -> void:
	if _interrupt:
		_coolant_hold()
	await super._check_cooling()
	await _settled("coolant release")


func _die_at_station(id: StringName) -> void:
	var count: int = _ping.size()
	await super._die_at_station(id)
	_quiet("checkpoint " + String(id))
	u.check(_ping.size() == count, "no replay on restore " + String(id))


func _journey() -> void:
	await super._journey()
	_quiet("results")
	var low: bool = order[0] == &"low"
	u.check(_ping.count(&"vent") == int(not low), "no false vent")
	u.check(_ping.count(&"lift") == int(low), "no false lift")
	u.check(_ping.count(&"deck") == int(low), "seat follows physical lift only")
	u.check(_ping.count(&"quench") == 1, "one quench")
	u.check(_ping.count(&"door") == 1, "seat follows physical door only")
	u.check(not _machine.is_physics_processing(), "no idle machine polling")
	u.data["machinery"] = _logs


func _skip_cut(index: int) -> void:
	if not OS.get_cmdline_user_args().has("film_audio=on"):
		await super._skip_cut(index)
		return
	# Sample the bus itself. A stopped player alone cannot rule out audible
	# tails from another owner such as a previous radio or a shared actor.
	var voice: int = AudioServer.get_bus_index(&"Voice")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 8.0
	AudioServer.add_bus_effect(voice, capture)
	await super._skip_cut(index)
	# Field orders are no longer skippable films. Test that real speech
	# goes silent on an actual pause and that play resumes without a cut.
	# The first two lines of order 20 are still text-only. Wait for Seven's
	# actual clip, then capture its onset instead of testing a silent line.
	var voice_player: AudioStreamPlayer = orders.get_node("Dialogue")
	var timeout: int = Time.get_ticks_msec() + 18000
	while not voice_player.playing and Time.get_ticks_msec() < timeout:
		await process_frame
	u.check(voice_player.playing, "first bound arrival clip starts")
	capture.clear_buffer()
	await create_timer(0.85, true, false, true).timeout
	u.check(orders.transmission.visible and not orders.active, "live arrival radio")
	var before: int = capture.get_frames_available()
	game.pause()
	u.check(game.is_paused() and paused, "player pause holds the radio")
	await create_timer(0.46, true, false, true).timeout
	var count: int = capture.get_frames_available()
	game.resume()
	u.check(not game.is_paused() and not paused, "live radio resumes")
	var samples: PackedVector2Array = capture.get_buffer(count)
	for slot: int in AudioServer.get_bus_effect_count(voice):
		if AudioServer.get_bus_effect(voice, slot) == capture:
			AudioServer.remove_bus_effect(voice, slot)
			break
	var rate: float = AudioServer.get_mix_rate()
	var live: float = 0.0
	var tail: float = 0.0
	for i: int in before:
		live = maxf(live, maxf(absf(samples[i].x), absf(samples[i].y)))
	for i: int in range(before + ceili(rate * 0.12), count):
		tail = maxf(tail, maxf(absf(samples[i].x), absf(samples[i].y)))
	u.check(count - before > 0.32 * rate, "post-roll captured %d" % index)
	u.check(live > 0.005, "radio active before pause %d" % index)
	u.check(tail < 0.001, "no residual voice on pause %d" % index)
	u.data["pause_%d" % index] = { "live_peak": live, "tail_peak": tail }
