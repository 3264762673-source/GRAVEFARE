extends "res://tests/induction/field_foundry_run.gd"
## Run order=low_high and order=high_low with cuts=skip shots=off.
## The regular pilot owns movement, combat, valve turns and all route checks.

const Train = preload("res://game/induction/last_train_story.gd")

var _hint: Label
var _directions: Array[String] = []
var _choice: String
var _hold: String
var _fork: int = 0
var _legs: Array[int] = [0, 0]
var _stale: int = 0
var _valve_hints: Dictionary[StringName, int] = {}
var _closed: int = 0
var _early: int = 0


func _result_marker() -> String:
	return "FOUNDRY_SIGNS_RESULT"


func _journey() -> void:
	_hint = orders.get_node("%Hint")
	_choice = GameText.text("rail.fork", "Shut valves · Low left, high right", {})
	for id in range(20, 24):
		_directions.append(GameText.text("train.hint.%d" % id, Train.HINTS[id], {}))
	_hold = GameText.text("lesson.valve.hold", "Stay by the valve. No need to hold Use", {})
	process_frame.connect(_read_signs)
	await super._journey()
	process_frame.disconnect(_read_signs)
	u.check(_fork > 0, "choice offered at the unmarked fork")
	u.check(_legs.min() > 0 and _stale == 0, "both marked legs retire generic directions")
	u.check(
			_valve_hints.has(&"high") and _valve_hints.has(&"low"),
			"both valve turns retain the hold hint"
	)
	u.check(_closed > 0 and _early == 0, "no invitation to pass a closed core door")
	u.data["signs"] = {
		"fork": _fork,
		"legs": _legs,
		"stale": _stale,
		"hold": _valve_hints,
		"closed": _closed,
		"early": _early,
	}


## Read both captions from each completed display update, including the
## first one where a route marker replaces the choice at the fork.
func _read_signs() -> void:
	if paused or orders.active:
		return
	var text: String = _hint.text if _hint.is_visible_in_tree() else ""
	var leg: int = mission.shut_order.size()
	var guided: bool = objective.has_target()
	# The route at the top carries both directions. The lower strip is
	# reserved for valve input and no longer repeats the objective.
	if leg == 0 and not guided and objective.text == _choice:
		_fork += 1
	if leg < 2 and guided:
		_legs[leg] += 1
		if text in _directions or objective.text == _choice:
			_stale += 1
	var wheel: StringName = mission.active_valve
	if wheel != &"" and text == _hold:
		_valve_hints[wheel] = int(_valve_hints.get(wheel, 0)) + 1
	if leg == 2 and not mission.core_door.is_open():
		_closed += 1
		if text == _directions[3]:
			_early += 1
