extends RefCounted

## Passive browser-frame observations shared by session and entry diagnostics.
## The browser owns its bounded buffers; only reports, snapshots and retirement
## cross the bridge. Browser performance time is never a Godot clock value.
const EVENT_LIMIT := 16

class Gap extends RefCounted:
	var start_perf_ms: float
	var end_perf_ms: float
	var duration_ms: float
	var hidden_ms: float
	var terminal: bool

	func to_wire() -> Dictionary:
		return {"start_perf_ms": start_perf_ms, "end_perf_ms": end_perf_ms,
			"duration_ms": duration_ms, "hidden_ms": hidden_ms, "terminal": terminal}

class Visibility extends RefCounted:
	var perf_ms: float
	var visibility: String

	func to_wire() -> Dictionary:
		return {"perf_ms": perf_ms, "visibility": visibility}

class Batch extends RefCounted:
	var availability := "browser_bridge_unavailable"
	var browser_time_origin_ms: float
	var interval_start_perf_ms: float
	var interval_end_perf_ms: float
	var godot_sample_before_us: int
	var godot_sample_after_us: int
	var start_visibility: String
	var end_visibility: String
	var frame_samples: int
	var gap_count: int
	var max_gap_ms: float
	var max_gap_start_perf_ms: float
	var max_gap_end_perf_ms: float
	var max_gap_hidden_ms: float
	var hidden_ms: float
	var visibility_changes: int
	var gaps: Array[Gap] = []
	var visibility_events: Array[Visibility] = []
	var dropped_gaps: int
	var dropped_visibility: int
	var _omitted_gaps := 0
	var _omitted_visibility := 0

	func to_wire() -> Dictionary:
		if availability != "available": return {"availability": availability}
		var gap_values: Array[Dictionary] = []
		var visibility_values: Array[Dictionary] = []
		for gap in gaps: gap_values.append(gap.to_wire())
		for event in visibility_events: visibility_values.append(event.to_wire())
		return {"availability": availability, "browser_time_origin_ms": browser_time_origin_ms,
			"interval_start_perf_ms": interval_start_perf_ms, "interval_end_perf_ms": interval_end_perf_ms,
			"godot_sample_before_us": godot_sample_before_us, "godot_sample_after_us": godot_sample_after_us,
			"start_visibility": start_visibility, "end_visibility": end_visibility,
			"frame_samples": frame_samples, "gap_count": gap_count, "max_gap_ms": max_gap_ms,
			"max_gap_start_perf_ms": max_gap_start_perf_ms, "max_gap_end_perf_ms": max_gap_end_perf_ms,
			"max_gap_hidden_ms": max_gap_hidden_ms, "hidden_ms": hidden_ms,
			"visibility_changes": visibility_changes, "gaps": gap_values,
			"visibility_events": visibility_values, "dropped_gaps": dropped_gaps,
			"dropped_visibility": dropped_visibility}

	func consumed() -> Batch:
		var result := Batch.new()
		result.availability = availability
		result.browser_time_origin_ms = browser_time_origin_ms
		result.interval_start_perf_ms = interval_end_perf_ms
		result.interval_end_perf_ms = interval_end_perf_ms
		result.godot_sample_before_us = godot_sample_before_us
		result.godot_sample_after_us = godot_sample_after_us
		result.start_visibility = end_visibility
		result.end_visibility = end_visibility
		result.max_gap_start_perf_ms = interval_end_perf_ms
		result.max_gap_end_perf_ms = interval_end_perf_ms
		return result

	func summary() -> Dictionary:
		if availability != "available": return {"availability": availability}
		return {"availability": availability, "interval_start_perf_ms": interval_start_perf_ms,
			"interval_end_perf_ms": interval_end_perf_ms, "frame_samples": frame_samples,
			"gap_count": gap_count, "max_gap_ms": max_gap_ms, "hidden_ms": hidden_ms,
			"visibility_changes": visibility_changes, "dropped_gaps": dropped_gaps, "dropped_visibility": dropped_visibility,
			"_omitted_gaps": gaps.size() + _omitted_gaps, "_omitted_visibility": visibility_events.size() + _omitted_visibility}

var _browser: JavaScriptObject
var _final_batch: Batch = Batch.new()
var _started := false

func start(_threshold_ms: float) -> void:
	if _started: return
	_started = true
	_final_batch = Batch.new()
	if not OS.has_feature("web"):
		_final_batch.availability = "native_runtime"
		return
	# Keep the default unavailable batch until a fixed platform probe exists.

## Stop the observer before final reporting. Retain typed data, not the JS
## callbacks or browser handle, so repeated snapshots remain detached and stable.
func stop() -> void:
	_started = true
	if _browser == null: return
	var before := Time.get_ticks_usec()
	var raw: Variant = _browser.stop()
	var after := Time.get_ticks_usec()
	_browser = null
	_final_batch = _decode(raw, before, after)

func snapshot() -> Dictionary:
	return _sample(false).to_wire()

func take_snapshot() -> Dictionary:
	return _sample(true).to_wire()

func _take_summary() -> Dictionary:
	return _sample(true, false).summary()

func _sample(consume: bool, include_records := true) -> Batch:
	if _browser == null:
		var result := _final_batch
		if consume: _final_batch = result.consumed()
		return result
	var before := Time.get_ticks_usec()
	var raw: Variant = _browser.take_snapshot() if consume else _browser.snapshot()
	var after := Time.get_ticks_usec()
	return _decode(raw, before, after, include_records)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _browser != null:
		_browser.stop()
		_browser = null

static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and float(value) >= 0.0

static func _count(value: Variant) -> bool:
	return _number(value) and float(value) == floorf(float(value)) and float(value) <= 9007199254740991.0

static func _visibility(value: Variant) -> bool:
	return value is String and value in ["visible", "hidden"]

static func _decode(raw: Variant, before: int, after: int, include_records := true) -> Batch:
	var unavailable := Batch.new()
	if not raw is String: return unavailable
	var parser := JSON.new()
	if parser.parse(raw) != OK: return unavailable
	var value: Variant = parser.data
	if not value is Dictionary or value.get("availability") != "available": return unavailable
	for key in ["browser_time_origin_ms", "interval_start_perf_ms", "interval_end_perf_ms",
		"max_gap_ms", "max_gap_start_perf_ms", "max_gap_end_perf_ms", "max_gap_hidden_ms", "hidden_ms"]:
		if not _number(value.get(key)): return unavailable
	for key in ["frame_samples", "gap_count", "visibility_changes", "dropped_gaps", "dropped_visibility"]:
		if not _count(value.get(key)): return unavailable
	if not _visibility(value.get("start_visibility")) or not _visibility(value.get("end_visibility")): return unavailable
	if value.interval_end_perf_ms < value.interval_start_perf_ms or value.max_gap_hidden_ms > value.max_gap_ms: return unavailable
	if value.hidden_ms > value.interval_end_perf_ms - value.interval_start_perf_ms + 0.001: return unavailable
	if value.max_gap_end_perf_ms > value.interval_end_perf_ms or value.max_gap_end_perf_ms < value.max_gap_start_perf_ms: return unavailable
	if absf(value.max_gap_ms - (value.max_gap_end_perf_ms - value.max_gap_start_perf_ms)) > 0.001: return unavailable
	if not value.get("gaps") is Array or not value.get("visibility_events") is Array: return unavailable
	if value.gaps.size() > EVENT_LIMIT or value.visibility_events.size() > EVENT_LIMIT: return unavailable
	if value.gap_count != value.gaps.size() + value.dropped_gaps: return unavailable
	if value.visibility_changes != value.visibility_events.size() + value.dropped_visibility: return unavailable
	if value.gaps.size() != mini(int(value.gap_count), EVENT_LIMIT): return unavailable
	if value.visibility_events.size() != mini(int(value.visibility_changes), EVENT_LIMIT): return unavailable
	var result := Batch.new()
	var previous_gap_end := value.interval_start_perf_ms as float
	for entry in value.gaps:
		if not entry is Dictionary: return unavailable
		for key in ["start_perf_ms", "end_perf_ms", "duration_ms", "hidden_ms"]:
			if not _number(entry.get(key)): return unavailable
		if not entry.get("terminal") is bool: return unavailable
		if entry.end_perf_ms < entry.start_perf_ms or entry.hidden_ms > entry.duration_ms: return unavailable
		if entry.end_perf_ms < previous_gap_end or entry.end_perf_ms > value.interval_end_perf_ms: return unavailable
		if absf(entry.duration_ms - (entry.end_perf_ms - entry.start_perf_ms)) > 0.001 or entry.duration_ms > value.max_gap_ms: return unavailable
		previous_gap_end = entry.end_perf_ms
		if include_records:
			var gap := Gap.new()
			gap.start_perf_ms = entry.start_perf_ms
			gap.end_perf_ms = entry.end_perf_ms
			gap.duration_ms = entry.duration_ms
			gap.hidden_ms = entry.hidden_ms
			gap.terminal = entry.terminal
			result.gaps.append(gap)
	var previous_event_at := value.interval_start_perf_ms as float
	for entry in value.visibility_events:
		if not entry is Dictionary or not _number(entry.get("perf_ms")) or not _visibility(entry.get("visibility")): return unavailable
		if entry.perf_ms < previous_event_at or entry.perf_ms > value.interval_end_perf_ms: return unavailable
		previous_event_at = entry.perf_ms
		if include_records:
			var event := Visibility.new()
			event.perf_ms = entry.perf_ms
			event.visibility = entry.visibility
			result.visibility_events.append(event)
	if not include_records:
		result._omitted_gaps = value.gaps.size()
		result._omitted_visibility = value.visibility_events.size()
	result.availability = "available"
	result.browser_time_origin_ms = value.browser_time_origin_ms
	result.interval_start_perf_ms = value.interval_start_perf_ms
	result.interval_end_perf_ms = value.interval_end_perf_ms
	result.godot_sample_before_us = before
	result.godot_sample_after_us = after
	result.start_visibility = value.start_visibility
	result.end_visibility = value.end_visibility
	result.frame_samples = int(value.frame_samples)
	result.gap_count = int(value.gap_count)
	result.max_gap_ms = value.max_gap_ms
	result.max_gap_start_perf_ms = value.max_gap_start_perf_ms
	result.max_gap_end_perf_ms = value.max_gap_end_perf_ms
	result.max_gap_hidden_ms = value.max_gap_hidden_ms
	result.hidden_ms = value.hidden_ms
	result.visibility_changes = int(value.visibility_changes)
	result.dropped_gaps = int(value.dropped_gaps)
	result.dropped_visibility = int(value.dropped_visibility)
	return result
