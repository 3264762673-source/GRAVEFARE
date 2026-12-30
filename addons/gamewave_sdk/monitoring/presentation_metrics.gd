## Client-frame and input-feedback measurements. These live at session scope:
## a render hitch affects all connections and must not be duplicated per peer.
class_name GameWavePresentationMetrics
extends RefCounted

const MetricWindow := preload("res://addons/gamewave_sdk/monitoring/metric_window.gd")

## Default hitch threshold in milliseconds.
const DEFAULT_HITCH_THRESHOLD_MS := 50.0
## Maximum number of unfinished input-feedback measurements.
const MAX_PENDING_INPUTS := 256
const FRAME_GAP_LIMIT := 16

class FrameGap extends RefCounted:
	var start_us: int
	var end_us: int

	func to_wire() -> Dictionary:
		return {"start_ms": start_us / 1000.0, "end_ms": end_us / 1000.0,
			"duration_ms": (end_us - start_us) / 1000.0}

## Frame time samples in milliseconds.
var frame_time_ms: MetricWindow
## Durations of frames at or above the hitch threshold.
var hitch_duration_ms: MetricWindow
## Samples of input-to-visible-feedback latency in milliseconds.
var input_to_feedback_ms: MetricWindow

var _pending_inputs: Dictionary = {}
var _frames := 0
var _hitches := 0
var _interval_started_ms := 0
var _last_frame_us := -1
var _frame_gaps: Array[FrameGap] = []
var _frame_gap_next := 0
var _frame_gaps_dropped := 0
var _max_frame_gap_ms := 0.0


## Creates the metrics with [param window_size] samples per window.
func _init(window_size: int = MetricWindow.DEFAULT_WINDOW_SIZE) -> void:
	frame_time_ms = MetricWindow.new(window_size)
	hitch_duration_ms = MetricWindow.new(window_size)
	input_to_feedback_ms = MetricWindow.new(window_size)
	_interval_started_ms = Time.get_ticks_msec()


## Call once per rendered frame. At 60 FPS the default 50 ms threshold means
## the player missed at least two expected frames; configure it for 30 FPS.
func record_frame(delta_seconds: float, hitch_threshold_ms: float = DEFAULT_HITCH_THRESHOLD_MS) -> bool:
	if not is_finite(delta_seconds) or delta_seconds < 0.0:
		return false
	var milliseconds := delta_seconds * 1000.0
	_frames += 1
	frame_time_ms.add(milliseconds)
	if milliseconds >= maxf(0.1, hitch_threshold_ms):
		_hitches += 1
		hitch_duration_ms.add(milliseconds)
	return true


# The first callback establishes a baseline. A report never breaks the frame
# interval; a gap spanning a report belongs to the interval where it ends.
func _record_frame_at(now_us: int, threshold_ms: float) -> void:
	if _last_frame_us < 0:
		_last_frame_us = now_us
		return
	if now_us < _last_frame_us:
		return
	var start_us := _last_frame_us
	_last_frame_us = now_us
	var duration_ms := (now_us - start_us) / 1000.0
	record_frame(duration_ms / 1000.0, threshold_ms)
	_max_frame_gap_ms = maxf(_max_frame_gap_ms, duration_ms)
	if duration_ms < threshold_ms:
		return
	var gap := FrameGap.new()
	gap.start_us = start_us
	gap.end_us = now_us
	if _frame_gaps.size() < FRAME_GAP_LIMIT:
		_frame_gaps.append(gap)
	else:
		_frame_gaps[_frame_gap_next] = gap
		_frame_gap_next = (_frame_gap_next + 1) % FRAME_GAP_LIMIT
		_frame_gaps_dropped += 1


## Measures local input-to-visible-feedback latency, which can include input
## queueing, simulation, network, authority, and rendering delay.
func begin_input_feedback(input_id: Variant, input_at_ms: int = -1) -> bool:
	if input_id == null or _pending_inputs.has(input_id):
		return false
	if _pending_inputs.size() >= MAX_PENDING_INPUTS:
		return false
	_pending_inputs[input_id] = Time.get_ticks_msec() if input_at_ms < 0 else input_at_ms
	return true


## Finishes an input-feedback measurement and returns the latency in ms, or -1.0 if unknown or out of range.
func finish_input_feedback(input_id: Variant, feedback_at_ms: int = -1) -> float:
	if not _pending_inputs.has(input_id):
		return -1.0
	var input_at_ms := int(_pending_inputs[input_id])
	_pending_inputs.erase(input_id)
	var now_ms := Time.get_ticks_msec() if feedback_at_ms < 0 else feedback_at_ms
	var measured := float(now_ms - input_at_ms)
	if measured < 0.0 or measured > 60000.0:
		return -1.0
	input_to_feedback_ms.add(measured)
	return measured


## Returns the metrics dictionary for the current interval (frames, hitches and rate, frame time and feedback summaries).
func snapshot() -> Dictionary:
	return _full_snapshot(null)


func _full_snapshot(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	var gaps: Array[Dictionary] = []
	for i in _frame_gaps.size():
		gaps.append(_frame_gaps[(i + _frame_gap_next) % _frame_gaps.size()].to_wire())
	return {
		"clock": "godot_monotonic",
		"interval_start_ms": _interval_started_ms,
		"interval_end_ms": Time.get_ticks_msec(),
		"interval_seconds": maxf(0.001, float(Time.get_ticks_msec() - _interval_started_ms) / 1000.0),
		"frames": _frames,
		"frame_time_ms": frame_time_ms._full_summary(pending),
		"hitches": _hitches,
		"hitch_rate": 0.0 if _frames == 0 else float(_hitches) / float(_frames),
		"hitch_duration_ms": hitch_duration_ms._full_summary(pending),
		"input_to_feedback_ms": input_to_feedback_ms._full_summary(pending),
		"pending_input_feedback": _pending_inputs.size(),
		"max_frame_gap_ms": _max_frame_gap_ms,
		"frame_gaps": gaps,
		"frame_gaps_dropped": _frame_gaps_dropped,
	}


## Returns [method snapshot] and starts a new interval: frame and hitch counters reset, sample windows are kept.
func take_snapshot() -> Dictionary:
	var result := snapshot()
	_reset_interval()
	return result


func _take_full(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	if pending == null: return take_snapshot()
	var result := _full_snapshot(pending)
	_reset_interval()
	return result


func _take_summary(pending: GameWaveMetricWindow.PendingSummaries = null) -> Dictionary:
	var ended_ms := Time.get_ticks_msec()
	var result := {"clock": "godot_monotonic", "interval_start_ms": _interval_started_ms,
		"interval_end_ms": ended_ms, "interval_seconds": maxf(0.001, float(ended_ms - _interval_started_ms) / 1000.0),
		"frames": _frames, "hitches": _hitches,
		"frame_time_ms": frame_time_ms._report_summary(pending, true), "input_to_feedback_ms": input_to_feedback_ms._report_summary(pending),
		"max_frame_gap_ms": _max_frame_gap_ms, "frame_gaps_dropped": _frame_gaps_dropped,
		"_omitted_frame_gaps": _frame_gaps.size()}
	_reset_interval()
	return result


## Clears all samples, pending inputs and counters.
func reset() -> void:
	frame_time_ms.clear()
	hitch_duration_ms.clear()
	input_to_feedback_ms.clear()
	_pending_inputs.clear()
	_last_frame_us = -1
	_reset_interval()


func _reset_interval() -> void:
	_interval_started_ms = Time.get_ticks_msec()
	_frames = 0
	_hitches = 0
	_max_frame_gap_ms = 0.0
	_frame_gaps.clear()
	_frame_gap_next = 0
	_frame_gaps_dropped = 0
