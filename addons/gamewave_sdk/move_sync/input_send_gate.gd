extends RefCounted
## Opt-in Snapshot input cadence. Prediction retains per-tick inputs.
## Continuous input is a full latest-value packet; generation is never reused.
const IDLE_INTERVAL_US := 200000
const ACTIVE_INTERVAL_US := 50000
const EDGE_INTERVAL_US := 16000

var _generation := 0
var _last_values: Dictionary = {}
var _last_sent_us := -1
var _edge_repeats := 0
var sent := 0
var suppressed := 0

func reset() -> void:
	_generation = 0
	_last_values.clear()
	_last_sent_us = -1
	_edge_repeats = 0

func should_send(generation: int, values: Dictionary, now_us: int, prediction: bool) -> bool:
	if generation <= 0:
		reset()
		return false
	var changed := generation != _generation or values != _last_values
	if changed:
		_generation = generation
		_last_values = values.duplicate(true)
		_edge_repeats = 2
	var interval := ACTIVE_INTERVAL_US
	# Only the known, fully neutral Character schema takes the slow path.
	if values.size() == 3 and values.get("move") == Vector2.ZERO and values.get("run") == false and values.get("jump") == false:
		interval = IDLE_INTERVAL_US
	if _edge_repeats > 0 or values.get("jump") == true:
		interval = EDGE_INTERVAL_US
	if prediction or changed or _last_sent_us < 0 or now_us - _last_sent_us >= interval:
		if not changed and _edge_repeats > 0: _edge_repeats -= 1
		_last_sent_us = now_us
		sent += 1
		return true
	suppressed += 1
	return false
