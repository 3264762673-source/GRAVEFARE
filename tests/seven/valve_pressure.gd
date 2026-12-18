extends "res://tests/induction/field_foundry_checkpoint.gd"
## Pause the turn well beyond three reinforcement intervals. The first guard
## stays live. Rejoining the wheel resumes both accumulated clocks.


func _result_marker() -> String:
	return "VALVE_PRESSURE_RESULT"


func _engage(id: StringName) -> void:
	await super._engage(id)
	if u.data.has("away_s"):
		return
	var wheel: Node3D = mission.valves[id]
	await u.frames(24)
	var away := Vector3(34, 5, 13.5) if id == &"high" else Vector3(5, 0, 9)
	await _teleport(away, wheel.aim_point())
	var held: float = wheel.progress
	var remaining: float = mission._trickle
	var left: float = mission._clock
	await u.frames(580)
	var count: int = _reinforcements(id)
	u.data["away_s"] = mission._clock - left
	u.data["away_reinforcements"] = count
	u.check(wheel.paused and is_equal_approx(held, wheel.progress), "wheel progress retained")
	u.check(count == 0 and is_equal_approx(remaining, mission._trickle), "no reserve pileup")
	u.check(mission.alive_count() > 0, "guards stay in play")
	await _at_valve(id)
	u.check(wheel.progress > held and mission._trickle < remaining, "timers resume together")
	await u.frames(168)
	u.data["resumed_reinforcements"] = _reinforcements(id)
	u.check(_reinforcements(id) == 1, "one reinforcement after three active seconds")


func _reinforcements(id: StringName) -> int:
	var count: int = 0
	var segment := StringName("trickle_%s" % id)
	for actor: Node in mission.encounters.get_children():
		if actor.get_meta(&"segment", &"") == segment:
			count += 1
	for item: Dictionary in mission._queue:
		if item["segment"] == segment:
			count += 1
	return count
