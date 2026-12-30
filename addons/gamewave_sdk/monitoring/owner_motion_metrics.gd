extends RefCounted
## Internal typed-owner observations. No Controls, State payloads or identities
## are retained. Windows and the diagnostic trace have fixed memory bounds.
const MetricWindow := preload("metric_window.gd")
const TRACE_LIMIT := 16
const EPSILON := 0.0001

class Trace extends RefCounted:
	var at_ms: int
	var boundary: String
	var reason: String
	var local_tick: int
	var authority_tick: int
	var predicted_tick: int
	var sequence: int
	var value: float

	func to_wire() -> Dictionary:
		return {"at_ms": at_ms, "boundary": boundary, "reason": reason,
			"local_tick": local_tick, "authority_tick": authority_tick,
			"predicted_tick": predicted_tick, "sequence": sequence, "value": value}

var input_to_sample_ms := MetricWindow.new()
var input_to_prediction_ms := MetricWindow.new()
var input_to_motion_ms := MetricWindow.new()
var replay_ticks := MetricWindow.new()
var replay_cpu_ms := MetricWindow.new()
var correction_distance := MetricWindow.new()
var frame_distance := MetricWindow.new()
var displayed_speed := MetricWindow.new()
var stall_duration_ms := MetricWindow.new()
var reverse_distance := MetricWindow.new()
var input_ack_ms := MetricWindow.new()
var _sent_at: Dictionary[int, int] = {}
var _ack := 0
var _trace: Array[Trace] = []
var _accepted := 0
var _changes := 0
var _sampled := 0
var _refused := 0
var _superseded := 0
var _frames := 0
var _moving_frames := 0
var _held_frames := 0
var _stalls := 0
var _reverse_frames := 0
var _reason_counts: Dictionary[String, int] = {}
var _reason := "no_baseline"
var _local_tick := -1
var _authority_tick := -1
var _predicted_tick := -1
var _requested_tick := -1
var _sequence := 0
var _pending_sequence := -1
var _input_at := -1
var _sample_at := -1
var _predicted_at := -1
var _last_at := -1
var _last_position := Vector3.ZERO
var _last_speed := 0.0
var _stall_at := -1
var _stall_counted := false
var _tick_rate := 0.0
var _last_ack_at_ms := -1
var _max_ack_start_ms := -1
var _max_ack_end_ms := -1
var _max_replay_duration_ms := 0.0
var _max_replay_at_ms := -1

func accepted(sequence: int, changed: bool, at_ms: int = -1) -> void:
	_accepted += 1
	if not changed: return
	_changes += 1
	if _pending_sequence >= 0: _superseded += 1
	_pending_sequence = sequence
	_input_at = _now(at_ms)
	_sample_at = -1
	_predicted_at = -1

func sampled(sequence: int, status: Error, at_ms: int = -1) -> void:
	if status != OK:
		_refused += 1
		return
	_sampled += 1
	_sequence = sequence
	_sent_at[sequence] = _now(at_ms)
	if _sent_at.size() > 120: _sent_at.erase(_sent_at.keys()[0])
	if _pending_sequence < 0 or sequence < _pending_sequence or _sample_at >= 0: return
	_sample_at = _now(at_ms)
	input_to_sample_ms.add(float(_sample_at - _input_at))

func replay(local_tick: int, authority: int, predicted: int, requested: int, consumed: int, work: int,
		cpu_ms: float, reason: String, tick_rate: float, at_ms: int = -1) -> void:
	_local_tick = local_tick
	_authority_tick = authority
	_predicted_tick = predicted
	_requested_tick = requested
	_tick_rate = tick_rate
	_reason_counts[reason] = _reason_counts.get(reason, 0) + 1
	if reason != _reason: _event("prediction", reason, float(work), _now(at_ms))
	_reason = reason
	replay_ticks.add(float(work))
	replay_cpu_ms.add(cpu_ms)
	if cpu_ms >= _max_replay_duration_ms:
		_max_replay_duration_ms = cpu_ms
		_max_replay_at_ms = _now(at_ms)
	if work > 0 and consumed >= _pending_sequence and reason in ["advancing", "history_budget"] \
			and _sample_at >= 0 and _predicted_at < 0:
		_predicted_at = _now(at_ms)
		input_to_prediction_ms.add(float(_predicted_at - _input_at))

func acknowledged(sequence: int, at_ms: int = -1) -> void:
	if sequence <= _ack: return
	_ack = sequence
	_last_ack_at_ms = _now(at_ms)
	if _sent_at.has(sequence):
		var sent_ms := _sent_at[sequence]
		input_ack_ms.add(float(_last_ack_at_ms - sent_ms))
		if _max_ack_start_ms < 0 or _last_ack_at_ms - sent_ms > _max_ack_end_ms - _max_ack_start_ms:
			_max_ack_start_ms = sent_ms
			_max_ack_end_ms = _last_ack_at_ms
	for sent: int in _sent_at.keys():
		if sent <= sequence: _sent_at.erase(sent)

## Error is measured against retained S(authority_tick), never another tick.
func corrected(distance: float, at_ms: int = -1) -> void:
	if not is_finite(distance) or distance < 0.0: return
	correction_distance.add(distance)
	if distance > EPSILON: _event("checkpoint", "same_tick_correction", distance, _now(at_ms))

## A nonzero model velocity at both ends qualifies a stationary display sample.
## This is an SDK motion-stall candidate, not proof of a camera/GPU defect.
func presented(position: Vector3, speed: float, eligible: bool, at_ms: int = -1,
		velocity: Vector3 = Vector3.ZERO) -> void:
	var now := _now(at_ms)
	_frames += 1
	if not position.is_finite() or not is_finite(speed): return
	if not eligible or _last_at < 0 or now <= _last_at or now - _last_at > 250:
		_finish_stall(now)
		_last_at = now if eligible else -1
		_last_position = position
		_last_speed = speed
		return
	var distance := position.distance_to(_last_position)
	frame_distance.add(distance)
	displayed_speed.add(distance * 1000.0 / float(now - _last_at))
	if _predicted_at >= 0 and distance > EPSILON:
		input_to_motion_ms.add(float(now - _input_at))
		_pending_sequence = -1
		_input_at = -1
		_sample_at = -1
		_predicted_at = -1
	if speed > EPSILON and _last_speed > EPSILON:
		_moving_frames += 1
		# A negative projection against the displayed model velocity is a
		# diagnostic candidate, not a claim about game intent or collisions.
		if velocity.is_finite() and velocity.length() > EPSILON:
			var reverse := -((position - _last_position).dot(velocity.normalized()))
			if reverse > EPSILON:
				_reverse_frames += 1
				reverse_distance.add(reverse)
				_event("presentation", "reverse_displacement", reverse, now)
		if distance <= EPSILON:
			_held_frames += 1
			if _stall_at < 0: _stall_at = _last_at
			if not _stall_counted and now - _stall_at >= 50:
				_stall_counted = true
				_stalls += 1
				_event("presentation", _reason, float(now - _stall_at), now)
		else: _finish_stall(now)
	else: _finish_stall(now)
	_last_at = now
	_last_position = position
	_last_speed = speed
	# A non-motion Controls change need not move the Character at all.
	if _input_at >= 0 and now - _input_at > 1000:
		_pending_sequence = -1
		_input_at = -1
		_sample_at = -1
		_predicted_at = -1

## Incarnation/reset/pause/focus boundaries discard comparisons, not totals.
func reset_owner() -> void:
	_finish_stall(_now(-1))
	_last_at = -1
	_pending_sequence = -1
	_input_at = -1
	_sample_at = -1
	_predicted_at = -1
	_reason = "no_baseline"
	_sent_at.clear()
	_ack = 0
	_local_tick = -1
	_authority_tick = -1
	_predicted_tick = -1
	_requested_tick = -1
	_sequence = 0
	_tick_rate = 0.0

func snapshot() -> Dictionary:
	return _full_snapshot(null)


func _full_snapshot(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	var events: Array[Dictionary] = []
	for entry: Trace in _trace: events.append(entry.to_wire())
	return {"mode": "typed", "available": _local_tick >= 0, "tick_rate": _tick_rate,
		"accepted_inputs": _accepted, "changed_inputs": _changes,
		"sampled_inputs": _sampled, "refused_samples": _refused, "superseded_feedback": _superseded,
		"local_tick": _local_tick, "authority_tick": _authority_tick,
		"predicted_tick": _predicted_tick, "requested_tick": _requested_tick,
		"input_sequence": _sequence, "controls_ack": _ack, "input_ack_ms": input_ack_ms._full_summary(pending),
		"last_ack_at_ms": _last_ack_at_ms,
		"max_ack_start_ms": _max_ack_start_ms, "max_ack_end_ms": _max_ack_end_ms,
		"max_replay_duration_ms": _max_replay_duration_ms, "max_replay_at_ms": _max_replay_at_ms,
		"hold_reason": _reason, "prediction_reasons": _reason_counts.duplicate(),
		"frames": _frames, "moving_frames": _moving_frames, "held_frames": _held_frames,
		"stall_candidates": _stalls, "stall_duration_ms": stall_duration_ms._full_summary(pending),
		"reverse_frames": _reverse_frames, "reverse_distance": reverse_distance._full_summary(pending),
		"input_to_sample_ms": input_to_sample_ms._full_summary(pending),
		"input_to_prediction_ms": input_to_prediction_ms._full_summary(pending),
		"input_to_motion_ms": input_to_motion_ms._full_summary(pending),
		"replayed_ticks": replay_ticks._full_summary(pending), "replay_cpu_ms": replay_cpu_ms._full_summary(pending),
		"same_tick_correction_distance": correction_distance._full_summary(pending),
		"frame_distance": frame_distance._full_summary(pending), "displayed_speed": displayed_speed._full_summary(pending),
		"trace": events}

func take_snapshot() -> Dictionary:
	var result := snapshot()
	_discard_interval()
	return result


func _take_full(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	if pending == null: return take_snapshot()
	var result := _full_snapshot(pending)
	_discard_interval()
	return result

func _take_summary(pending: GameWaveMetricWindow.PendingSummaries = null) -> Dictionary:
	var result := {"available": _local_tick >= 0, "hold_reason": _reason,
		"accepted_inputs": _accepted, "refused_samples": _refused, "stall_candidates": _stalls,
		"stall_duration_ms": stall_duration_ms._report_summary(pending), "prediction_reasons": _reason_counts.duplicate(),
		"replayed_ticks": replay_ticks._report_summary(pending), "replay_cpu_ms": replay_cpu_ms._report_summary(pending),
		"same_tick_correction_distance": correction_distance._report_summary(pending), "_omitted_events": _trace.size()}
	_discard_interval()
	return result

func _discard_interval() -> int:
	var omitted := _trace.size()
	_accepted = 0
	_changes = 0
	_sampled = 0
	_refused = 0
	_superseded = 0
	_frames = 0
	_moving_frames = 0
	_held_frames = 0
	_stalls = 0
	_reverse_frames = 0
	_reason_counts.clear()
	_trace.clear()
	_max_ack_start_ms = -1
	_max_ack_end_ms = -1
	_max_replay_duration_ms = 0.0
	_max_replay_at_ms = -1
	return omitted

func _finish_stall(now: int) -> void:
	if _stall_at >= 0 and _stall_counted:
		stall_duration_ms.add(float(maxi(0, now - _stall_at)))
	_stall_at = -1
	_stall_counted = false

func _event(boundary: String, reason: String, value: float, now: int) -> void:
	var entry := Trace.new()
	entry.at_ms = now
	entry.boundary = boundary
	entry.reason = reason
	entry.local_tick = _local_tick
	entry.authority_tick = _authority_tick
	entry.predicted_tick = _predicted_tick
	entry.sequence = _sequence
	entry.value = value
	_trace.append(entry)
	if _trace.size() > TRACE_LIMIT: _trace.pop_front()

func _now(value: int) -> int:
	return Time.get_ticks_msec() if value < 0 else value
