## Bounded numeric samples with a stable latency-oriented summary.
class_name GameWaveMetricWindow
extends RefCounted

## Default number of samples kept.
const DEFAULT_WINDOW_SIZE := 120

## Maximum number of samples kept; the oldest are dropped first.
var window_size: int
var _samples: Array[float] = []
var _observations := 0
var _observed_max := -INF


## Creates a window of [param size] samples (at least 1).
func _init(size: int = DEFAULT_WINDOW_SIZE) -> void:
	window_size = maxi(1, size)


## Adds a sample.
func add(value: float) -> void:
	_observations += 1
	_observed_max = maxf(_observed_max, value)
	_samples.append(value)
	while _samples.size() > window_size:
		_samples.pop_front()


## Removes all samples.
func clear() -> void:
	_samples.clear()
	_observations = 0; _observed_max = -INF


## Returns the number of stored samples.
func count() -> int:
	return _samples.size()


## Returns an empty dictionary without samples, otherwise count, last, min, max, mean, p50, p95 (nearest-rank), jitter (mean absolute difference of adjacent samples) and window_size.
func summary() -> Dictionary:
	return _summary(true)


func _summary_basic() -> Dictionary:
	return _summary(false)


# Internal presentation-only compatibility projection. Sum at report time so
# ordinary frame recording does not gain another per-frame accumulator.
func _summary_basic_with_mean() -> Dictionary:
	var result := _summary_basic()
	if result.is_empty(): return result
	var total := 0.0
	for value in _samples: total += value
	result["mean"] = total / float(_samples.size())
	return result


func _summary(detailed: bool) -> Dictionary:
	if _samples.is_empty():
		return {}

	var sorted := _samples.duplicate()
	sorted.sort()
	var result := {"count": _samples.size(), "last": _samples.back(),
		"max": sorted.back(), "p95": _percentile(sorted, 95.0)}
	if not detailed: return result
	var total := 0.0
	for value in _samples:
		total += value
	var variation := 0.0
	if _samples.size() > 1:
		for index in range(1, _samples.size()):
			variation += absf(_samples[index] - _samples[index - 1])
		variation /= float(_samples.size() - 1)

	result.merge({
		"observations": _observations, "observed_max": _observed_max,
		"min": sorted.front(),
		"mean": total / float(_samples.size()),
		"p50": _percentile(sorted, 50.0),
		"p99": _percentile(sorted, 99.0),
		"jitter": variation,
		"window_size": window_size,
	})
	return result


func _percentile(sorted_values: Array[float], percentile: float) -> float:
	var rank := clampi(int(ceil(percentile / 100.0 * float(sorted_values.size()))), 1, sorted_values.size())
	return sorted_values[rank - 1]
