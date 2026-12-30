extends RefCounted

## Internal session-local elapsed spans. These are not OS CPU accounting.
const MetricWindow := preload("res://addons/gamewave_sdk/monitoring/metric_window.gd")
var tick := MetricWindow.new()
var loop := MetricWindow.new()
var performance: GameWavePerformanceWindow
var _clock: Node
var _tick_started := -1
var _loop_started := -1
var _closed := false
var _started_us := Time.get_ticks_usec()
var _simulation_seconds := 0.0
var _ticks := 0
var _over_budget := 0
var _latest_tick := -1
var _loop_ticks := 0
var _max_loop_ticks := 0
var _max_backlog := 0
var _last_delta := 0.0
var _clock_observed := false
var _backlog_observed := false
var _ended_us := -1
var _last_backlog := -1
var _loop_over_budget := 0
var _stages: Dictionary[String, MetricWindow] = {}

func attach(clock: Node) -> void:
	if _closed or not is_instance_valid(clock) or is_instance_valid(_clock): return
	for event: StringName in [&"before_tick", &"after_tick", &"before_tick_loop", &"after_tick_loop"]:
		if not clock.has_signal(event): return
	_clock = clock
	_clock_observed = true
	_backlog_observed = clock.has_method("diagnostic_backlog_ticks")
	_clock.connect("before_tick", _before_tick)
	_clock.connect("after_tick", _after_tick)
	_clock.connect("before_tick_loop", _before_loop)
	_clock.connect("after_tick_loop", _after_loop)

func _before_tick(_delta: float, _tick: int) -> void:
	if not _closed:
		_tick_started = Time.get_ticks_usec()
		if performance != null: performance._begin_tick(_tick, _tick_started)

func _after_tick(_delta: float, _tick: int) -> void:
	if not _closed and _tick_started >= 0:
		var ended_us := Time.get_ticks_usec()
		var elapsed := float(ended_us - _tick_started) / 1000.0
		if performance != null: performance._end_tick(_tick, ended_us, _delta * 1000000.0)
		tick.add(elapsed)
		_ticks += 1; _loop_ticks += 1; _latest_tick = _tick
		_simulation_seconds += maxf(0.0, _delta)
		_last_delta = _delta
		if elapsed > _delta * 1000.0: _over_budget += 1
	_tick_started = -1

func _before_loop() -> void:
	if not _closed:
		_loop_started = Time.get_ticks_usec(); _loop_ticks = 0

func _after_loop() -> void:
	if not _closed and _loop_started >= 0:
		var elapsed := float(Time.get_ticks_usec() - _loop_started) / 1000.0
		loop.add(elapsed)
		if _last_delta > 0 and elapsed > _last_delta * maxi(1, _loop_ticks) * 1000.0: _loop_over_budget += 1
		if is_instance_valid(_clock) and _clock.has_method("diagnostic_backlog_ticks"):
			_last_backlog = int(_clock.call("diagnostic_backlog_ticks"))
			_max_backlog = maxi(_max_backlog, _last_backlog)
		_max_loop_ticks = maxi(_max_loop_ticks, _loop_ticks)
	_loop_started = -1

func stage(name: String, elapsed_ms: float) -> void:
	if _closed or name.is_empty() or name.length() > 64 or not is_finite(elapsed_ms) or elapsed_ms < 0.0: return
	if not _stages.has(name):
		if _stages.size() >= 16: return
		_stages[name] = MetricWindow.new()
	_stages[name].add(elapsed_ms)
	if performance != null: performance.duration(name, roundi(elapsed_ms * 1000.0))

func snapshot(reset := false) -> Dictionary:
	return _full_snapshot(reset, null)

func _full_snapshot(reset: bool, pending: GameWaveMetricWindow.PendingSummaries) -> Dictionary:
	var now := _ended_us if _closed and _ended_us >= 0 else Time.get_ticks_usec()
	var wall := maxf(0.000001, float(now - _started_us) / 1000000.0)
	var stages := {}
	for name: String in _stages: stages[name] = _stages[name]._full_summary(pending)
	var result := {"network_tick_elapsed_ms": tick._full_summary(pending), "tick_loop_elapsed_ms": loop._full_summary(pending),
		"latest_local_tick": _latest_tick, "completed_ticks": _ticks, "sim_wall_ratio": _simulation_seconds / wall if _clock_observed else null,
		"frame_budget_ms": frame_budget_ms(),
		"frame_budget_source": "fps_cap" if Engine.max_fps > 0 else "vsync_refresh" if frame_budget_ms() != null else "unknown",
		"interval_wall_seconds": wall, "simulation_seconds": _simulation_seconds,
		"tick_over_budget": _over_budget, "loop_over_budget": _loop_over_budget, "max_backlog_ticks": _max_backlog if _backlog_observed else null, "tick_interval_ms": _last_delta * 1000.0, "max_ticks_per_loop": _max_loop_ticks,
		"stages": stages, "measurement": "elapsed_wall_spans_not_process_cpu",
		"backlog_ticks": int(_clock.call("diagnostic_backlog_ticks")) if is_instance_valid(_clock) and _clock.has_method("diagnostic_backlog_ticks") else _last_backlog if _closed else -1,
		"backlog_coverage": "clock_due_ticks_excluding_recalibration" if is_instance_valid(_clock) and _clock.has_method("diagnostic_backlog_ticks") else "unavailable"}
	if reset:
		_reset_interval(now)
	return result

func _take_summary(include_game_stages := false, pending: GameWaveMetricWindow.PendingSummaries = null) -> Dictionary:
	var now := _ended_us if _closed and _ended_us >= 0 else Time.get_ticks_usec()
	var wall := maxf(0.000001, float(now - _started_us) / 1000000.0)
	var stages := {}
	var names: Array = _stages.keys() if include_game_stages else ["engine_process_ms", "engine_physics_ms"]
	for name: String in names:
		if _stages.has(name): stages[name] = _stages[name]._report_summary(pending)
	var result := {"network_tick_elapsed_ms": tick._report_summary(pending), "tick_loop_elapsed_ms": loop._report_summary(pending),
		"completed_ticks": _ticks, "tick_over_budget": _over_budget, "loop_over_budget": _loop_over_budget,
		"latest_local_tick": _latest_tick, "simulation_seconds": _simulation_seconds,
		"max_ticks_per_loop": _max_loop_ticks, "tick_interval_ms": _last_delta * 1000.0,
		"interval_wall_seconds": wall, "sim_wall_ratio": _simulation_seconds / wall if _clock_observed else null,
		"max_backlog_ticks": _max_backlog if _backlog_observed else null, "frame_budget_ms": frame_budget_ms(), "stages": stages,
		"backlog_ticks": int(_clock.call("diagnostic_backlog_ticks")) if is_instance_valid(_clock) and _clock.has_method("diagnostic_backlog_ticks") else _last_backlog if _closed and _backlog_observed else null,
		"measurement": "elapsed_wall_spans_not_process_cpu"}
	_reset_interval(now)
	return result

func _reset_interval(now: int) -> void:
	_started_us = now; _simulation_seconds = 0.0; _ticks = 0; _over_budget = 0; _max_loop_ticks = 0; _max_backlog = 0; _loop_over_budget = 0
	tick.clear(); loop.clear()
	for window: MetricWindow in _stages.values(): window.clear()

func close() -> void:
	if _closed: return
	_closed = true
	_ended_us = Time.get_ticks_usec()
	if is_instance_valid(_clock) and _backlog_observed:
		_last_backlog = int(_clock.call("diagnostic_backlog_ticks"))
		_max_backlog = maxi(_max_backlog, _last_backlog)
	if performance != null: performance._abort_tick()
	if is_instance_valid(_clock):
		for pair: Array in [["before_tick", _before_tick], ["after_tick", _after_tick], ["before_tick_loop", _before_loop], ["after_tick_loop", _after_loop]]:
			if _clock.is_connected(pair[0], pair[1]): _clock.disconnect(pair[0], pair[1])
	_clock = null
	_tick_started = -1
	_loop_started = -1

# Never derive the target budget from degraded actual frame time/FPS.
static func frame_budget_ms() -> Variant:
	if Engine.max_fps > 0: return 1000.0 / Engine.max_fps
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web") and DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_ENABLED:
		var refresh := DisplayServer.screen_get_refresh_rate()
		if is_finite(refresh) and refresh > 0: return 1000.0 / refresh
	return null
