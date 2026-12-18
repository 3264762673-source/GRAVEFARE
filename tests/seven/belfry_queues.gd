extends "res://tests/induction/field_phone.gd"
## Delay the last scheduled defender. Check the empty gap, the live guard
## and the first legal touch without changing the mission's unlock flags.

var _bridge_saves: int = 0
var _holds: int = 0


func _run() -> void:
	await _enter_phone()
	player.invulnerable = true
	game.settings.can_save = false
	mission.checkpoint_reached.connect(_record_save)
	mission.phase_changed.connect(_record_phase)
	mission.gallery_entered = true
	for segment: StringName in [&"gallery", &"gallery2", &"gallery3"]:
		mission._spawn_segment(segment)
	await _check_lever()
	if mission.checkpoint_id == &"bridge":
		await _check_relay()
	u.check(_bridge_saves == 1 and _holds == 1, "one bridge save and one relay hold")
	game.open_main_menu()
	await u.frames(4)
	u.finish("BELFRY_QUEUES_RESULT")


func _record_save(id: StringName) -> void:
	if id == &"bridge":
		_bridge_saves += 1


func _record_phase(id: StringName) -> void:
	if id == &"hold":
		_holds += 1


func _delay_last(segments: Array[StringName]) -> Dictionary:
	var last: Dictionary = {}
	for pending: Dictionary in mission._queue:
		if pending.segment == segments.back():
			last = pending
	u.check(not last.is_empty(), "scheduled defender in " + str(segments.back()))
	if last.is_empty():
		return last
	last.at = mission._clock + 90.0
	for tick: int in 360:
		await physics_frame
		if film.active:
			film.skip()
			continue
		var count: int = 0
		for segment: StringName in segments:
			_kill_segment(segment)
			count += mission._left(segment)
		if count == 1:
			return last
	u.check(false, "only the delayed defender remains")
	return {}


func _check_lever() -> void:
	var last: Dictionary = await _delay_last([&"gallery", &"gallery2", &"gallery3"])
	if last.is_empty():
		return
	var lever: Node3D = mission.lever
	await _teleport(LEVER_STAND, lever.aim_point())
	u.check(mission._queued_count(&"gallery3") == 1, "final gallery defender pending")
	u.check(mission.alive_count() == 3 and mission.alive_in(&"rim") == 3, "only entry pack alive")
	u.check(not lever.enabled and not lever.interact(player), "queued guard locks lever")
	last.at = mission._clock
	await u.frames(4)
	u.check(mission.alive_in(&"gallery3") == 1 and not lever.interact(player), "live guard locks lever")
	_kill_segment(&"gallery3")
	await _wait_for(&"approach")
	await u.frames(5)
	u.check(lever.enabled and pad.button(&"interact").is_visible_in_tree(), "lever prompt")
	_press(&"interact")
	for tick: int in 600:
		await physics_frame
		if mission.checkpoint_id == &"bridge":
			break
		if film.active:
			film.skip()
	u.check(lever.used and not lever.interact(player), "one pull")
	u.check(_bridge_saves == 1 and mission.bridge_link.enabled, "walkable at save")


func _check_relay() -> void:
	var last: Dictionary = await _delay_last([&"rim", &"gallery_wake", &"bridgehead"])
	if last.is_empty():
		return
	var relay: Node3D = mission.relay
	await _teleport(RELAY_STAND, relay.aim_point())
	u.check(mission._north_left() == 1 and mission._queued_count(&"bridgehead") == 1, "empty bank")
	# The console consumes the press. The mission decides whether a hold starts.
	u.check(relay.interact(player) and not relay.started and _holds == 0, "queued guard denies hold")
	last.at = mission._clock
	await u.frames(4)
	u.check(mission.alive_in(&"bridgehead") == 1, "last guard spawned")
	u.check(relay.interact(player) and not relay.started and _holds == 0, "live guard denies hold")
	_kill_segment(&"bridgehead")
	await _wait_for(&"relay")
	await u.frames(5)
	u.check(mission._north_clear() and pad.button(&"interact").is_visible_in_tree(), "relay prompt")
	_press(&"interact")
	await _wait_for(&"hold")
	u.check(mission.phase == &"hold" and relay.started and not relay.interact(player), "one start")
