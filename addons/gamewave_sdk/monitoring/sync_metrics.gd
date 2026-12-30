## Synchronization quality metrics that work with snapshots, rollback, or a
## custom authoritative protocol. Tick values are intentionally caller-owned.
class_name GameWaveSyncMetrics
extends RefCounted

const MetricWindow := preload("res://addons/gamewave_sdk/monitoring/metric_window.gd")

## Samples of snapshot age in milliseconds.
var snapshot_age_ms: MetricWindow
## Samples of the time between snapshot arrivals in milliseconds.
var snapshot_interval_ms: MetricWindow
## Samples of local tick minus latest server tick.
var tick_lag: MetricWindow
## Samples of the interpolation cushion in ticks.
var interpolation_buffer_ticks: MetricWindow
## Samples of correction distances.
var correction_distance: MetricWindow
## Samples of rotation corrections in degrees.
var correction_rotation_degrees: MetricWindow
## Samples of ticks replayed per prediction replay.
var replayed_ticks: MetricWindow
var replay_cpu_ms: MetricWindow

var _latest_server_tick := -1
var _latest_local_tick := -1
var _last_progress_ms := -1
var _last_snapshot_received_ms := -1
var _snapshots_received := 0
var _stale_snapshots := 0
var _interpolation_underflows := 0
var _render_samples := 0
var _render_starvation_frames := 0
var _extrapolation_frames := 0
var _corrections := 0
var _visible_corrections := 0
var _authoritative_mismatches := 0
var _interval_started_ms := 0
var _max_snapshot_gap_start_ms := -1
var _max_snapshot_gap_end_ms := -1
var _max_replay_duration_ms := 0.0
var _max_replay_at_ms := -1


## Creates the metrics with [param window_size] samples per window.
func _init(window_size: int = MetricWindow.DEFAULT_WINDOW_SIZE) -> void:
	snapshot_age_ms = MetricWindow.new(window_size)
	snapshot_interval_ms = MetricWindow.new(window_size)
	tick_lag = MetricWindow.new(window_size)
	interpolation_buffer_ticks = MetricWindow.new(window_size)
	correction_distance = MetricWindow.new(window_size)
	correction_rotation_degrees = MetricWindow.new(window_size)
	replayed_ticks = MetricWindow.new(window_size)
	replay_cpu_ms = MetricWindow.new(window_size)
	_interval_started_ms = Time.get_ticks_msec()


## Records a snapshot arrival; see [method GameWaveMonitoring.record_snapshot]. Returns false for negative ticks or a stale tick.
func record_snapshot(
	server_tick: int,
	local_tick: int,
	age_ms: float = -1.0,
	received_at_ms: int = -1,
) -> bool:
	if server_tick < 0 or local_tick < 0:
		return false
	var received_ms := Time.get_ticks_msec() if received_at_ms < 0 else received_at_ms
	if _last_snapshot_received_ms >= 0 and received_ms >= _last_snapshot_received_ms:
		var interval_ms := float(received_ms - _last_snapshot_received_ms)
		snapshot_interval_ms.add(interval_ms)
		if _max_snapshot_gap_start_ms < 0 or interval_ms > _max_snapshot_gap_end_ms - _max_snapshot_gap_start_ms:
			_max_snapshot_gap_start_ms = _last_snapshot_received_ms
			_max_snapshot_gap_end_ms = received_ms
	_last_snapshot_received_ms = received_ms
	_snapshots_received += 1
	if server_tick <= _latest_server_tick:
		_stale_snapshots += 1
		return false
	_latest_server_tick = server_tick
	_latest_local_tick = local_tick
	_last_progress_ms = received_ms
	tick_lag.add(maxf(0.0, float(local_tick - server_tick)))
	if age_ms >= 0.0 and age_ms <= 60000.0:
		snapshot_age_ms.add(age_ms)
	return true


## Records the interpolation cushion; a negative cushion counts as starvation and is stored as 0.
func record_render_target(latest_server_tick: float, render_target_tick: float) -> void:
	_render_samples += 1
	var cushion := latest_server_tick - render_target_tick
	if cushion < 0.0:
		_interpolation_underflows += 1
		_render_starvation_frames += 1
		cushion = 0.0
	interpolation_buffer_ticks.add(cushion)


## Call only when the renderer actually extrapolates instead of clamping to
## the newest authoritative state. `record_render_target()` alone records data
## starvation, which is distinct from a chosen extrapolation strategy.
func record_extrapolation() -> void:
	_extrapolation_frames += 1


## `is_visible` should be true only when this correction caused a player-
## visible pop or snap according to the game's own camera-scale threshold.
func record_correction(
	position_error: float,
	rotation_error_degrees: float = -1.0,
	is_visible: bool = false,
) -> bool:
	if position_error < 0.0:
		return false
	_corrections += 1
	if is_visible:
		_visible_corrections += 1
	correction_distance.add(position_error)
	if rotation_error_degrees >= 0.0:
		correction_rotation_degrees.add(rotation_error_degrees)
	return true


## Records replayed ticks; returns false if negative.
func record_prediction_replay(ticks: int) -> bool:
	if ticks < 0:
		return false
	replayed_ticks.add(float(ticks))
	return true


# Wall duration of synchronous replay work, not total process CPU utilization.
func _record_replay_duration(milliseconds: float, at_ms: int) -> void:
	if not is_finite(milliseconds) or milliseconds < 0.0: return
	replay_cpu_ms.add(milliseconds)
	if milliseconds >= _max_replay_duration_ms:
		_max_replay_duration_ms = milliseconds
		_max_replay_at_ms = at_ms


## Adds to the authoritative-mismatch counter.
func record_authoritative_mismatch(count: int = 1) -> void:
	_authoritative_mismatches += maxi(0, count)


## Returns the metrics dictionary for the current interval.
func snapshot() -> Dictionary:
	return _full_snapshot(null)


func _full_snapshot(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	return {
		"interval_start_ms": _interval_started_ms,
		"interval_end_ms": Time.get_ticks_msec(),
		"last_snapshot_at_ms": _last_snapshot_received_ms,
		"max_snapshot_gap_start_ms": _max_snapshot_gap_start_ms,
		"max_snapshot_gap_end_ms": _max_snapshot_gap_end_ms,
		"max_replay_duration_ms": _max_replay_duration_ms,
		"max_replay_at_ms": _max_replay_at_ms,
		"replay_cpu_ms": replay_cpu_ms._full_summary(pending),
		"interval_seconds": maxf(0.001, float(Time.get_ticks_msec() - _interval_started_ms) / 1000.0),
		"latest_server_tick": _latest_server_tick,
		"latest_local_tick": _latest_local_tick,
		"progress_age_ms": -1 if _last_progress_ms < 0 else maxi(0, Time.get_ticks_msec() - _last_progress_ms),
		"snapshots_received": _snapshots_received,
		"stale_snapshots": _stale_snapshots,
		"stale_snapshot_rate": 0.0 if _snapshots_received == 0 else float(_stale_snapshots) / float(_snapshots_received),
		"snapshot_interval_ms": snapshot_interval_ms._full_summary(pending),
		"interpolation_underflows": _interpolation_underflows,
		"render_samples": _render_samples,
		"render_starvation_frames": _render_starvation_frames,
		"render_starvation_rate": 0.0 if _render_samples == 0 else float(_render_starvation_frames) / float(_render_samples),
		"extrapolation_frames": _extrapolation_frames,
		"extrapolation_rate": 0.0 if _render_samples == 0 else float(_extrapolation_frames) / float(_render_samples),
		"corrections": _corrections,
		"visible_corrections": _visible_corrections,
		"visible_correction_rate": 0.0 if _corrections == 0 else float(_visible_corrections) / float(_corrections),
		"authoritative_mismatches": _authoritative_mismatches,
		"snapshot_age_ms": snapshot_age_ms._full_summary(pending),
		"tick_lag": tick_lag._full_summary(pending),
		"interpolation_buffer_ticks": interpolation_buffer_ticks._full_summary(pending),
		"correction_distance": correction_distance._full_summary(pending),
		"correction_rotation_degrees": correction_rotation_degrees._full_summary(pending),
		"replayed_ticks": replayed_ticks._full_summary(pending),
	}


## Returns [method snapshot] and starts a new interval: counters reset, sample windows are kept.
func take_snapshot() -> Dictionary:
	var result := snapshot()
	_reset_interval()
	return result


func _take_full(pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	if pending == null: return take_snapshot()
	var result := _full_snapshot(pending)
	_reset_interval()
	return result


func _take_summary(include_health := false, pending: GameWaveMetricWindow.PendingSummaries = null) -> Dictionary:
	var result := {"interval_start_ms": _interval_started_ms, "interval_end_ms": Time.get_ticks_msec(),
		"snapshots_received": _snapshots_received, "progress_age_ms": -1 if _last_progress_ms < 0 else maxi(0, Time.get_ticks_msec() - _last_progress_ms),
		"tick_lag": tick_lag._report_summary(pending)}
	if include_health:
		result.merge({"stale_snapshots": _stale_snapshots, "corrections": _corrections,
			"visible_corrections": _visible_corrections, "authoritative_mismatches": _authoritative_mismatches})
	_reset_interval()
	return result


## Clears all samples and counters.
func reset() -> void:
	for window in [
		snapshot_age_ms,
		snapshot_interval_ms,
		tick_lag,
		interpolation_buffer_ticks,
		correction_distance,
		correction_rotation_degrees,
		replayed_ticks,
		replay_cpu_ms,
	]:
		window.clear()
	_latest_server_tick = -1
	_latest_local_tick = -1
	_last_progress_ms = -1
	_last_snapshot_received_ms = -1
	_reset_interval()


func _reset_interval() -> void:
	_interval_started_ms = Time.get_ticks_msec()
	_snapshots_received = 0
	_stale_snapshots = 0
	_interpolation_underflows = 0
	_render_samples = 0
	_render_starvation_frames = 0
	_extrapolation_frames = 0
	_corrections = 0
	_visible_corrections = 0
	_authoritative_mismatches = 0
	_max_snapshot_gap_start_ms = -1
	_max_snapshot_gap_end_ms = -1
	_max_replay_duration_ms = 0.0
	_max_replay_at_ms = -1
