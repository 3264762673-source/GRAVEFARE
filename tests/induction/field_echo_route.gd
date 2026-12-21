extends "res://tests/induction/field_foundry_checkpoint.gd"
## Run both valve orders at real time. Use early=on to interrupt the live radio after its first check.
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
	if id == &"lift":
		_sources[id] = mission.deck.global_position
	elif id == &"door":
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
		u.check(not orders.active and not paused, "live machinery " + String(id))
	_ping.append(id)
	_logs.append(
			{
				"id": id,
				"pitch": pitch,
				"source": str(position),
				"time": snappedf(mission.stats.time, 0.001),
			}
	)


func _quiet(label: String) -> void:
	for voice: Node in _machine.get_children():
		u.check(
				not voice.playing and not voice.stream_paused,
				label + " stops " + String(voice.name)
		)
	u.check(not orders.get_node("Dialogue").playing, label + " ends speech")


func _turn(id: StringName, pause_test: bool) -> void:
	var n: int = _ping.count(id)
	await super._turn(id, pause_test)
	u.check(_ping.count(id) == n + 6, "two detents per revolution " + String(id))


func _check_first_call(branch: int) -> void:
	await u.frames(5)
	var turn: Control = orders.get_node("HudLayer/Turn")
	var water: AudioStreamPlayer3D = _machine.get_node("Water")
	u.check(water.playing, "pressure begins during the matching call")
	# Exercise the very same visible-state notification as a portrait hold,
	# without resizing the capture window on a developer's active display.
	turn.show()
	await u.frames(3)
	u.check(water.stream_paused, "orientation pauses stream")
	turn.hide()
	await u.frames(3)
	u.check(water.playing and not water.stream_paused, "orientation resumes stream")
	if _interrupt:
		# Hide only the spoken call. Machinery still belongs to the world.
		_interrupt_after_midpoint()
	await super._check_first_call(branch)


func _interrupt_after_midpoint() -> void:
	await create_timer(1.72, false, true).timeout
	orders.transmission.clear_call()
	u.check(not orders.transmission.visible, "radio stopped while deck still moving")


func _check_cooling() -> void:
	if _interrupt:
		orders.transmission.clear_call()
	await super._check_cooling()
	u.check(mission.core_door.is_open(), "gate opens independently of radio")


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
	if index != 0 or not OS.get_cmdline_user_args().has("film_audio=on"):
		await super._skip_cut(index)
		return
	# Sample the bus itself. A stopped player alone cannot rule out audible
	# tails from another owner such as a previous radio or a shared actor.
	var voice: int = AudioServer.get_bus_index(&"Voice")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 8.0
	AudioServer.add_bus_effect(voice, capture)
	await super._skip_cut(index)
	var before: int = capture.get_frames_available()
	await create_timer(0.46, true, false, true).timeout
	var count: int = capture.get_frames_available()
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
	u.check(live > 0.005, "radio active before skipping %d" % index)
	u.check(tail < 0.001, "no residual voice after skip %d" % index)
	u.data["skip_%d" % index] = { "live_peak": live, "tail_peak": tail }
