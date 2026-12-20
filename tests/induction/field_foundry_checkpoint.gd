extends "res://tests/induction/field_foundry_run.gd"
## Isolated recovery fixture. This intentionally teleports the invulnerable player
## to the test stations, turns invulnerability off to inflict lethal damage, then
## clicks the real checkpoint menu. Normal input runs live in the parent script.
## Both order=high_low and order=low_high must pass.

var _saved_fired: Dictionary = {}
var _door_opened: int = 0
var _changes: Array[StringName] = []


func _result_marker() -> String:
	return "FIELD_FOUNDRY_CHECKPOINT_RESULT"


func _saved(id: StringName) -> void:
	super._saved(id)
	_saved_fired = mission.fired.duplicate()


func _journey() -> void:
	player.invulnerable = true
	mission.core_door.finished.connect(_opened)
	level.get_node("FieldSound/Machines").accent.connect(_machinery)
	await _skip_cut(20)
	await u.frames(80)
	await _below_valve()
	await _turn(order[0], true)
	var branch: int = 21 if order[0] == &"high" else 22
	await _check_first_call(branch)
	_check_first_change()
	if order[0] == &"low":
		# The alternate gallery entrance cannot bypass the required deck.
		await _at_valve(&"high")
		var high: Node = mission.valves[&"high"]
		u.check(
				high.interact_prompt().is_empty() and not high.interact(player),
				"deck cannot be skipped"
		)
	await _cross()
	await _engage(order[1])
	await u.frames(18)
	u.check(mission.active_valve == order[1], "second valve started before death")
	await _die_at_station(order[0])
	_check_first_change()
	u.check(not mission.second_route_reached(), "route restored before crossing")
	u.check(checkpoints.size() == 1 and orders.index == branch, "no duplicate checkpoint or cut")
	u.check(
			mission.active_valve == &"" and not mission.valves[order[1]].started,
			"unfinished valve reset"
	)
	u.check(is_zero_approx(mission.valves[order[1]].progress), "unfinished valve progress cleared")
	u.check(mission.fired == _saved_fired, "only post-checkpoint encounters rearmed")
	u.check(
			mission.alive_count() == 0 and mission.pending_spawns() == 0,
			"late and active enemies cleared"
	)
	await _cross()
	await _turn(order[1], false)
	await _check_cooling()
	await _die_at_station(order[1])
	u.check(
			mission.core_state == &"open" and mission.core_door.is_open(),
			"restored exit stays open"
	)
	u.check(orders.index == 23 and not orders.active, "cooling not replayed")
	u.check(mission.shut_order == order and checkpoints.size() == 2, "both checkpoint states kept")
	u.check(mission.fired.has(&"core_wave"), "final encounter restored")
	u.check(not mission.steam_on and mission.deck.is_open(), "both routes remain open")
	u.check(mission.core_door.position.y > 4.5, "physical doorway accessible")
	u.check(mission.exit_zone.is_open(), "exit trigger live")
	u.check(mission.current_step() == &"d54_m2_exit", "exit objective restored")
	await _teleport(Vector3(18.0, 0.0, 19.5), Vector3(18.0, 1.4, 12.0))
	await _walk_to(Vector3(18.0, 0.0, 16.1), 0.25)
	seen.append(orders.index)
	u.check(victories == 1 and paused and not orders.active and game.last_results.get("won", false),
			"the exit awards one result immediately")
	u.check(_door_opened == 1, "door finished once")
	var expected: Array = [&"vent", &"quench", &"door"] if order[0] == &"high" else [&"lift", &"deck", &"quench", &"door"]
	u.check(_changes == expected, "pressure and lock cues once each " + str(_changes))
	u.data["machine_cues"] = _changes
	u.check(mission.stats.valves_shut == 2, "no duplicate turns")
	u.check(orders.index == 24 and seen == [20, branch, 23, 24], "all mission states in order")
	u.data.merge(
			{
				"checkpoints": checkpoints,
				"deaths": deaths,
				"orders": seen,
				"stats": mission.stats.duplicate(),
			}
	)


func _machinery(cue: StringName, _pitch: float, _source: Vector3) -> void:
	if cue in [&"vent", &"lift", &"deck", &"quench", &"door"]:
		_changes.append(cue)
		u.check(not paused and not orders.active, "live machinery " + String(cue))


func _opened() -> void:
	_door_opened += 1


# Shared with older station fixtures. A skip is only legal at the front.
func _skip_cut(index: int) -> void:
	if index == 0:
		for tick in 120:
			await process_frame
			if orders.active and orders.elapsed >= 0.33:
				orders.skip()
				break
	await u.frames(4)
	u.check(not orders.active and not paused and orders.index == index, "playable at %d" % index)
	u.check(root.get_camera_3d() == player.camera, "unbroken first person %d" % index)
	seen.append(index)


func _below_valve() -> void:
	var v: Node3D = mission.valves[&"high"]
	await _teleport(Vector3(27, 0, 11), v.global_position)
	u.check(not v.interact(player) and v.interact_prompt().is_empty(), "no use through upper floor")
	u.check(player.interact_target() != v and not v.started, "no false action on phone")
	u.check(
			not mission.core_door.is_open() and not mission.exit_zone.is_open(),
			"gate locked at start"
	)


func _at_valve(id: StringName) -> void:
	var v: Node3D = mission.valves[id]
	await _teleport(STAND[id], v.aim_point())


func _engage(id: StringName) -> void:
	await _at_valve(id)
	var v: Node3D = mission.valves[id]
	u.check(
			not v.interact_prompt().is_empty() and player.interact_target() == v,
			"valid prompt %s" % id
	)
	intent.interact = true
	await u.frames(3)
	u.check(v.started and mission.active_valve == id, "reached %s" % id)


func _turn(id: StringName, pause_test: bool) -> void:
	await _engage(id)
	var v: Node3D = mission.valves[id]
	if pause_test:
		await u.frames(30)
		var away: Vector3 = Vector3(34, 5, 13.5) if id == &"high" else Vector3(5, 0, 9)
		await _teleport(away, v.aim_point())
		var stored: float = v.progress
		u.check(v.paused and stored > 0 and stored < 0.9, "progress paused away")
		await u.frames(32)
		u.check(is_equal_approx(stored, v.progress), "progress retained away")
		u.check(
				objective.target == v and is_equal_approx(objective.progress, stored),
				"return target and progress shown"
		)
		await _at_valve(id)
		u.check(not v.paused and v.progress > stored, "resume without re-engaging")
	for tick in 720:
		await physics_frame
		if v.opened and not mission.gate_held and not paused:
			break
	u.check(v.opened and is_equal_approx(v.progress, 1.0), "shut %s" % id)
	u.check(v.interact_prompt().is_empty() and not v.interact(player), "no repeat %s" % id)
	u.check(game.last_checkpoint == StringName("m2_valve_%s" % id), "saved at %s" % id)


func _check_first_call(branch: int) -> void:
	u.check(not orders.active and orders.index == branch and not paused, "first valve stays playable")
	seen.append(branch)
	var at: float = mission.stats.time
	for tick in 300:
		await physics_frame
		if mission.stats.time - at >= mission.deck_seconds * 0.5:
			break
	u.check(orders.transmission.visible and root.get_camera_3d() == player.camera, "hear the fitter without losing control")
	if branch == 22:
		var rise: float = mission.deck.position.y
		u.check(rise > 1.9 and rise < 3.0 and not mission.deck.is_open(), "lift half raised")
		u.check(not level.get_node("NavLinks/DeckLink").enabled, "no early navigation link")
		u.data["lift_mid_height"] = rise
	for tick in 300:
		await physics_frame
		if mission.stats.time - at >= mission.deck_seconds + 0.1:
			break
	u.check(not orders.active and mission.stats.time > at + 2.5, "time continues during the call")
	await u.frames(3)


func _check_first_change() -> void:
	var high: bool = order[0] == &"high"
	u.check(mission.shut_order == [order[0]] and mission.steam_on != high, "first valve and steam")
	u.check(mission.deck.is_open() != high, "first valve and deck")
	u.check(level.get_node("NavLinks/DeckLink").enabled != high, "deck matches navigation")
	for i in 3:
		u.check(
				level.get_node("NavLinks/SteamLink_%d" % i).enabled == high,
				"steam navigation %d" % i
		)
	u.check(
			mission.current_step() == &"d54_m2_second" and objective.has_target(),
			"next route presented"
	)
	u.check(
			not mission.core_door.is_open() and not mission.exit_zone.is_open(),
			"door locked until both valves"
	)
	u.check(level.get_node("Pipes/High/Flow").visible == high, "high coolant state")
	u.check(level.get_node("Pipes/Low/Flow").visible != high, "low coolant state")


func _cross() -> void:
	if order[0] == &"low":
		await _teleport(Vector3(21.9, 0, 22), Vector3(34, 5.0, 22))
		await _walk_to(Vector3(34, 5.0, 22), 0.6)
		u.check(
				mission.second_route_reached() and player.global_position.y > 4.5,
				"foot to gallery traversal"
		)
	else:
		await _teleport(Vector3(13, 0, 30.5), Vector3(13, 1.5, 24))
		await _walk_to(Vector3(13, 0, 24), 0.6)
		u.check(player.global_position.z < 25.0, "walk through cooled steam strip")


func _die_at_station(id: StringName) -> void:
	_game_t = mission.stats.time
	player.invulnerable = false
	player.take_damage(9999.0, player.global_position + Vector3.FORWARD, &"test")
	u.check(not player.alive, "actual player death %s" % id)
	u.check(await _on_death(), "clicked continue after %s" % id)
	u.check(player.alive and not paused and not orders.active, "gameplay restored %s" % id)
	u.check(deaths.back().get("resume") == "V2Checkpoint", "checkpoint button %s" % id)
	var spot: Node3D = level.get_node("Checkpoints/CP_%s" % id)
	u.check(
			player.global_position.distance_to(spot.global_position) < 1.0,
			"checkpoint location %s" % id
	)
	player.invulnerable = true


func _check_cooling() -> void:
	u.check(
			not paused and not orders.active and orders.index == 23 and mission.core_state == &"cooling",
			"cooling stage"
	)
	seen.append(23)
	var at: float = mission.stats.time
	var gate_started: float = -1.0
	var gate_opened: float = -1.0
	for tick in 640:
		await physics_frame
		if mission.core_door.is_moving() and gate_started < 0.0:
			gate_started = mission.stats.time - at
		if mission.core_door.is_open():
			gate_opened = mission.stats.time - at
			break
	u.check(absf(gate_started - mission.core_cool_seconds) < 0.1, "gate waited for coolant")
	u.check(absf(gate_opened - gate_started - mission.door_seconds) < 0.1, "gate opens on physics time")
	u.check(
			mission.exit_zone.is_open() and not paused and victories == 0,
			"open door alone does not finish"
	)
	u.check(
			level
			.get_node("Machines/CoreGlow/Slit_1_0")
			.material_override
			.resource_path
			.ends_with("m2_core_cold.tres"),
			"cold core surface"
	)
	u.data["gate_times"] = [gate_started, gate_opened]
	u.check(not orders.active and root.get_camera_3d() == player.camera, "door without a camera change")
	await u.frames(4)
