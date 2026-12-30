## Bounded elapsed-time histograms, work counts and gauges for one reporting owner.
## Labels describe stable operations, never individual Players or Entities. Nested
## durations overlap; histogram percentiles are upper bounds, not exact quantiles.
class_name GameWavePerformanceWindow
extends RefCounted

## Maximum distinct labels in each metric family during one reporting interval.
const LIMIT := 64
## Inclusive duration bucket upper bounds in microseconds, plus one overflow bucket.
const BOUNDS_US: Array[int] = [50, 100, 250, 500, 1000, 2000, 4000, 8000, 16000, 33333, 66000, 125000, 250000, 500000, 1000000, 2000000, 5000000, 10000000]
## Maximum retained completed slow ticks; overwrites are counted explicitly.
const SLOW_TICK_LIMIT := 8

# Internal fixed-schema duration accumulator. No sample list grows with time.
class Duration extends RefCounted:
	var count := 0
	var total_us := 0
	var max_us := 0
	var items := 0
	var bins := PackedInt64Array()
	func _init() -> void:
		bins.resize(BOUNDS_US.size() + 1)

# Internal per-tick record. All collections contain bounded operation labels.
class TickRecord extends RefCounted:
	var tick := -1
	var start_us := 0
	var end_us := 0
	var elapsed_us := 0
	var budget_us := 0.0
	var duration_us: Dictionary[String, int] = {}
	var items: Dictionary[String, int] = {}
	var work: Dictionary[String, int] = {}
	var gauges: Dictionary[String, float] = {}
	var maxima: Dictionary[String, float] = {}
	func to_wire() -> Dictionary:
		return {"tick": tick, "start_us": start_us, "end_us": end_us,
			"elapsed_us": elapsed_us, "budget_us": budget_us,
			"over_budget_us": float(elapsed_us) - budget_us,
			"duration_us": duration_us.duplicate(), "items": items.duplicate(),
			"work": work.duplicate(), "gauges": gauges.duplicate(), "maxima": maxima.duplicate()}

var _incidents := preload("performance_incidents.gd").new()
var _durations: Dictionary[String, Duration] = {}
var _work: Dictionary[String, int] = {}
var _gauges: Dictionary[String, float] = {}
var _maxima: Dictionary[String, float] = {}
var _dropped_labels := 0
var _rejected_samples := 0
var _duration_observations := 0
var _slow_ticks: Array[TickRecord] = []
var _slow_ticks_dropped := 0
var _completed_ticks := 0
var _over_budget_ticks := 0
var _incomplete_ticks := 0
var _tick_capture := false
var _current: TickRecord
var _started_us := Time.get_ticks_usec()

## Records nonnegative elapsed wall time and its optional work-item denominator.
## Returns false for an invalid sample or an exhausted label budget.
func duration(name: String, elapsed_us: int, items: int = 0) -> bool:
	if elapsed_us < 0 or items < 0:
		_rejected_samples += 1
		return false
	if not _admit(_durations, name): return false
	if not _durations.has(name): _durations[name] = Duration.new()
	var row := _durations[name]
	row.count += 1; row.total_us += elapsed_us; row.max_us = maxi(row.max_us, elapsed_us); row.items += items
	row.bins[BOUNDS_US.bsearch(elapsed_us)] += 1
	_duration_observations += 1
	_incidents._duration(name, elapsed_us)
	if _current != null:
		_add_tick_value(_current.duration_us, name, elapsed_us)
		_add_tick_value(_current.items, name, items)
	return true

## Adds nonnegative work performed within this interval, not a lifetime total.
func add_work(name: String, amount: int = 1) -> bool:
	if amount < 0:
		_rejected_samples += 1
		return false
	if not _admit(_work, name): return false
	_work[name] = _work.get(name, 0) + amount
	if _current != null: _add_tick_value(_current.work, name, amount)
	return true

## Records the latest finite gauge value observed within this interval.
func gauge(name: String, value: float) -> bool:
	if not is_finite(value):
		_rejected_samples += 1
		return false
	if not _admit(_gauges, name): return false
	_gauges[name] = value
	if _current != null and _admit_tick(_current.gauges, name): _current.gauges[name] = value
	return true

## Records a finite maximum; use gauge() when the latest value is required.
func maximum(name: String, value: float) -> bool:
	if not is_finite(value):
		_rejected_samples += 1
		return false
	if not _admit(_maxima, name): return false
	_maxima[name] = maxf(_maxima.get(name, -INF), value)
	if _current != null and _admit_tick(_current.maxima, name):
		_current.maxima[name] = maxf(_current.maxima.get(name, -INF), value)
	return true

## Returns detached interval observations without consuming or emitting them.
## All observations enter histograms. Overflow quantiles use the observed maximum.
func snapshot() -> Dictionary:
	return _snapshot(true)

func _snapshot(include_ticks: bool, ended_us := -1) -> Dictionary:
	var began := Time.get_ticks_usec()
	var scopes := {}
	for name: String in _durations:
		var row := _durations[name]
		var quantiles := {}
		for percentile: int in [50, 95, 99]:
			var rank := ceili(float(row.count) * float(percentile) / 100.0)
			var total := 0
			for bucket in row.bins.size():
				total += row.bins[bucket]
				if total >= rank:
					quantiles[str(percentile)] = BOUNDS_US[bucket] if bucket < BOUNDS_US.size() else row.max_us
					break
		scopes[name] = {"count": row.count, "total_us": row.total_us, "max_us": row.max_us,
			"mean_us": float(row.total_us) / row.count, "items": row.items,
			"mean_us_per_item": float(row.total_us) / row.items if row.items > 0 else null,
			"histogram_counts": Array(row.bins), "percentile_upper_us": quantiles}
	var ticks: Array[Dictionary] = []
	if include_ticks:
		for record: TickRecord in _slow_ticks: ticks.append(record.to_wire())
	return {"schema_version": 1, "histogram_bounds_us": BOUNDS_US.duplicate(),
		"duration_scopes": scopes, "work": _work.duplicate(), "gauges": _gauges.duplicate(),
		"maxima": _maxima.duplicate(), "dropped_labels": _dropped_labels,
		"rejected_samples": _rejected_samples, "duration_observations": _duration_observations,
		"interval_start_us": _started_us, "interval_end_us": began if ended_us < 0 else ended_us,
		"snapshot_build_us": Time.get_ticks_usec() - began,
		"measurement": "elapsed_wall_not_os_cpu", "tick_capture_enabled": _tick_capture,
		"completed_ticks": _completed_ticks, "over_budget_ticks": _over_budget_ticks,
		"incomplete_ticks": _incomplete_ticks, "slow_ticks": ticks, "slow_ticks_dropped": _slow_ticks_dropped}

## Returns a detached snapshot, then resets interval aggregates and completed ticks.
## An in-progress tick survives a report and belongs to its completion interval.
func take() -> Dictionary:
	var result := snapshot()
	_reset_interval(int(result.interval_end_us))
	return result

# Internal automatic-report projection. Local snapshots/take() remain complete.
# A budget too small for the loss-accounted header defers consumption entirely.
func _take_for_report(budget_bytes: int, include_ticks := true) -> Dictionary:
	if budget_bytes <= 0: return {}
	var result := _project_report(budget_bytes, include_ticks)
	if not result.is_empty(): _reset_interval(int(result.interval_end_us))
	return result


# Transfer the completed interval in constant time. Active tick and frame
# scopes remain on the original window and finish into the next interval.
func _cut_report(ended_us: int) -> GameWavePerformanceWindow:
	var old := GameWavePerformanceWindow.new()
	old._durations = _durations; _durations = {}
	old._work = _work; _work = {}
	old._gauges = _gauges; _gauges = {}
	old._maxima = _maxima; _maxima = {}
	old._slow_ticks = _slow_ticks; _slow_ticks = []
	old._started_us = _started_us
	old._tick_capture = _tick_capture
	old._dropped_labels = _dropped_labels
	old._rejected_samples = _rejected_samples
	old._duration_observations = _duration_observations
	old._slow_ticks_dropped = _slow_ticks_dropped
	old._completed_ticks = _completed_ticks
	old._over_budget_ticks = _over_budget_ticks
	old._incomplete_ticks = _incomplete_ticks
	_reset_interval(ended_us)
	return old


# A missing performance header leaves the old interval eligible. Combine
# bounded families without mutating the worker's read-only input. Newer
# gauges win, maxima and additive observations span both intervals.
func _restore_report(old: GameWavePerformanceWindow) -> void:
	_started_us = old._started_us
	_dropped_labels += old._dropped_labels
	_rejected_samples += old._rejected_samples
	_duration_observations += old._duration_observations
	_completed_ticks += old._completed_ticks
	_over_budget_ticks += old._over_budget_ticks
	_incomplete_ticks += old._incomplete_ticks
	_slow_ticks_dropped += old._slow_ticks_dropped
	for i in range(old._slow_ticks.size() - 1, -1, -1):
		if _slow_ticks.size() < SLOW_TICK_LIMIT: _slow_ticks.push_front(old._slow_ticks[i])
		else: _slow_ticks_dropped += 1
	for name: String in old._work:
		if _admit(_work, name): _work[name] = _work.get(name, 0) + old._work[name]
	for name: String in old._gauges:
		if not _gauges.has(name) and _admit(_gauges, name): _gauges[name] = old._gauges[name]
	for name: String in old._maxima:
		if _admit(_maxima, name): _maxima[name] = maxf(old._maxima[name], _maxima.get(name, -INF))
	for name: String in old._durations:
		if not _admit(_durations, name): continue
		if not _durations.has(name): _durations[name] = Duration.new()
		var row := _durations[name]
		var previous := old._durations[name]
		row.count += previous.count
		row.total_us += previous.total_us
		row.items += previous.items
		row.max_us = maxi(row.max_us, previous.max_us)
		for i in row.bins.size(): row.bins[i] += previous.bins[i]


func _project_report(budget_bytes: int, include_ticks: bool, ended_us := -1) -> Dictionary:
	if budget_bytes <= 0: return {}
	var result := _snapshot(include_ticks, ended_us)
	var omitted := {"slow_ticks": 0 if include_ticks else _slow_ticks.size(), "maxima": 0, "gauges": 0, "work": 0,
		"duration_scopes": 0, "duration_observations": 0}
	if omitted.slow_ticks > 0: result["report_omitted"] = omitted
	var size := _json_size_upper(result)
	if size > budget_bytes:
		result["report_omitted"] = omitted
		size = _json_size_upper(result)
		# Preserve interval aggregates ahead of older per-tick detail.
		while size > budget_bytes and not result.slow_ticks.is_empty():
			var metadata_size := _json_size_upper(omitted)
			var count: int = result.slow_ticks.size()
			size -= _json_size_upper(result.slow_ticks.pop_front()) + (1 if count > 1 else 0)
			omitted.slow_ticks += 1
			size += _json_size_upper(omitted) - metadata_size
		for family: String in ["maxima", "gauges", "work", "duration_scopes"]:
			var labels: Array = result[family].keys()
			while size > budget_bytes and not labels.is_empty():
				var label: String = labels.pop_back()
				var metadata_size := _json_size_upper(omitted)
				size -= _json_size_upper(label) + 1 + _json_size_upper(result[family][label]) + (1 if result[family].size() > 1 else 0)
				if family == "duration_scopes": omitted.duration_observations += int(result[family][label].count)
				result[family].erase(label)
				omitted[family] += 1
				size += _json_size_upper(omitted) - metadata_size
		if _json_size_upper(result) > budget_bytes: return {}
	return result

# Internal upper bound for JSON after the ingest service decodes/re-encodes it.
# Go escapes HTML and U+2028/U+2029 and can spell floats differently from Godot.
static func _json_size_upper(value: Variant) -> int:
	if value is Dictionary:
		var size := 2
		for key: Variant in value:
			size += _json_size_upper(str(key)) + 1 + _json_size_upper(value[key])
		return size + maxi(0, value.size() - 1)
	if value is Array:
		var size := 2
		for item: Variant in value: size += _json_size_upper(item)
		return size + maxi(0, value.size() - 1)
	if value is float: return 32
	if value is int:
		return str(value).length() + (1 if value > 9007199254740991 or value < -9007199254740991 else 0)
	if value is PackedByteArray or value is PackedInt32Array or value is PackedInt64Array or value is PackedFloat32Array or value is PackedFloat64Array or value is PackedStringArray:
		return _json_size_upper(Array(value))
	var encoded := JSON.stringify(value)
	return encoded.to_utf8_buffer().size() + 5 * (encoded.count("<") + encoded.count(">") + encoded.count("&")) + 3 * (encoded.count("\u2028") + encoded.count("\u2029"))

func _reset_interval(ended_us: int) -> void:
	_durations.clear(); _work.clear(); _gauges.clear(); _maxima.clear()
	_dropped_labels = 0; _rejected_samples = 0; _duration_observations = 0
	_slow_ticks.clear(); _slow_ticks_dropped = 0; _completed_ticks = 0; _over_budget_ticks = 0; _incomplete_ticks = 0
	_started_us = ended_us

## Opens an optional standalone game-owned tick scope on the monotonic clock.
## Use only on a standalone window; automatic session windows own their clock.
## Replacing an unfinished scope increments incomplete_ticks.
func begin_tick(tick: int) -> bool:
	if tick < 0:
		_rejected_samples += 1
		return false
	_tick_capture = true
	_begin_tick(tick, Time.get_ticks_usec())
	return true

## Closes the matching standalone tick with a positive microsecond budget.
## Invalid or mismatched completions discard the partial scope and return false.
func end_tick(tick: int, budget_us: float) -> bool:
	if _current == null: return false
	if _current.tick != tick or not is_finite(budget_us) or budget_us <= 0:
		_abort_tick()
		return false
	_end_tick(tick, Time.get_ticks_usec(), budget_us)
	return true

func _admit(values: Dictionary, name: String) -> bool:
	if values.has(name): return true
	if not _valid_label(name):
		_rejected_samples += 1
		return false
	if values.size() >= LIMIT:
		_dropped_labels += 1
		return false
	return true

static func _valid_label(name: String) -> bool:
	if name.is_empty() or name.length() > 64: return false
	# Match the existing telemetry redaction boundary before accepting a label.
	for part: String in ["authorization", "cookie", "secret", "ticket", "token", "password", "credential", "key"]:
		if name.contains(part): return false
	for c in name.to_utf8_buffer():
		if not (c >= 97 and c <= 122 or c >= 48 and c <= 57 or c == 95 or c == 46): return false
	return true

func _admit_tick(values: Dictionary, name: String) -> bool:
	if values.has(name) or values.size() < LIMIT: return true
	_dropped_labels += 1
	return false

func _add_tick_value(values: Dictionary, name: String, value: int) -> void:
	if _admit_tick(values, name): values[name] = int(values.get(name, 0)) + value

func _set_tick_capture(enabled: bool) -> void:
	if not enabled: _abort_capture_tick()
	_tick_capture = enabled

func _begin_tick(tick: int, started_us: int) -> void:
	_incidents._begin_tick(tick, started_us)
	if not _tick_capture: return
	_abort_capture_tick()
	_current = TickRecord.new()
	_current.tick = tick; _current.start_us = started_us

func _end_tick(tick: int, ended_us: int, budget_us: float) -> void:
	_incidents._end_tick(tick, ended_us, budget_us)
	if _current == null: return
	if tick != _current.tick or ended_us < _current.start_us or not is_finite(budget_us) or budget_us <= 0:
		_abort_tick()
		return
	var record := _current
	_current = null
	record.end_us = ended_us; record.elapsed_us = ended_us - record.start_us; record.budget_us = budget_us
	_completed_ticks += 1
	if record.elapsed_us <= budget_us: return
	_over_budget_ticks += 1
	if _slow_ticks.size() >= SLOW_TICK_LIMIT:
		_slow_ticks.pop_front()
		_slow_ticks_dropped += 1
	_slow_ticks.append(record)

func _abort_tick() -> void:
	_incidents._abort_tick()
	_abort_capture_tick()

func _abort_capture_tick() -> void:
	if _current != null: _incomplete_ticks += 1
	_current = null
