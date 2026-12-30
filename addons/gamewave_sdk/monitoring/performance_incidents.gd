extends RefCounted

# Internal passive incident owner. Reuse two slots and two bounded scratch maps;
# normal frames/ticks allocate no record, sort no labels and encode no JSON.
const STAGE_LIMIT := 8
const REPORT_STAGE_LIMIT := 3
const REPORT_BYTES := 768
const REPORT_INTERVAL_US := 30000000

# Internal worst completed scope, ranked by absolute time above its budget.
class Incident extends RefCounted:
	var valid := false
	var kind := ""
	var tick := -1
	var end_us := 0
	var duration_us := 0
	var budget_us := 0
	var stages: Dictionary[String, int] = {}
	var untracked_stages := 0

	func retain(kind_value: String, tick_value: int, ended: int, elapsed: int, budget: int,
			costs: Dictionary[String, int], untracked: int) -> void:
		if valid and elapsed - budget <= duration_us - budget_us: return
		valid = true; kind = kind_value; tick = tick_value; end_us = ended
		duration_us = elapsed; budget_us = budget; untracked_stages = untracked
		stages.clear()
		for label: String in costs: stages[label] = costs[label]

	func to_wire(stage_limit: int) -> Dictionary:
		var labels := stages.keys()
		labels.sort_custom(func(a: String, b: String) -> bool: return stages[a] > stages[b] if stages[a] != stages[b] else a < b)
		var selected := {}
		for label: String in labels.slice(0, stage_limit): selected[label] = stages[label]
		var result := {"kind": kind, "end_us": end_us, "duration_us": duration_us,
			"budget_us": budget_us, "stage_us": selected,
			"omitted_stage_labels": maxi(0, stages.size() - selected.size()),
			"untracked_stage_observations": untracked_stages}
		if tick >= 0: result["tick"] = tick
		return result

# Internal report handoff. Keep the original two slots out of reach of
# observer callbacks until the sink has made its local admission decision.
class Offer extends RefCounted:
	var frame: Incident
	var tick: Incident
	var hitches: int
	var slow: int
	var start: int
	var last: int

var _frame := Incident.new()
var _tick := Incident.new()
var _frame_costs: Dictionary[String, int] = {}
var _tick_costs: Dictionary[String, int] = {}
var _frame_untracked := 0
var _tick_untracked := 0
var _frame_start := -1
var _tick_start := -1
var _tick_id := -1
var _window_start := Time.get_ticks_usec()
var _frame_hitches := 0
var _slow_ticks := 0
var _last_report := -1


func _duration(label: String, elapsed_us: int) -> void:
	# The performance owner already validated the stable, redaction-safe label.
	if _frame_start >= 0:
		var value: int = _frame_costs.get(label, -1)
		if value >= 0 or _frame_costs.size() < STAGE_LIMIT: _frame_costs[label] = maxi(0, value) + elapsed_us
		else: _frame_untracked += 1
	if _tick_start >= 0:
		var value: int = _tick_costs.get(label, -1)
		if value >= 0 or _tick_costs.size() < STAGE_LIMIT: _tick_costs[label] = maxi(0, value) + elapsed_us
		else: _tick_untracked += 1


func _begin_tick(id: int, now: int) -> void:
	_tick_id = id; _tick_start = now; _tick_untracked = 0
	_tick_costs.clear()


func _end_tick(id: int, now: int, budget: float) -> void:
	if _tick_start >= 0 and id == _tick_id and now >= _tick_start and is_finite(budget) and budget > 0:
		var elapsed := now - _tick_start
		var budget_us := ceili(budget)
		if elapsed > budget_us:
			_slow_ticks += 1
			_tick.retain("tick", id, now, elapsed, budget_us, _tick_costs, _tick_untracked)
	_abort_tick()


func _abort_tick() -> void:
	_tick_start = -1; _tick_id = -1
	_tick_costs.clear()


func _observe_frame(now: int, threshold_ms: float) -> void:
	if _frame_start >= 0 and now >= _frame_start:
		var elapsed := now - _frame_start
		var budget := ceili(maxf(0.1, threshold_ms) * 1000.0)
		if elapsed >= budget:
			_frame_hitches += 1
			_frame.retain("frame", -1, now, elapsed, budget, _frame_costs, _frame_untracked)
	_frame_start = now; _frame_untracked = 0
	_frame_costs.clear()


func _snapshot(now: int, stage_limit := STAGE_LIMIT) -> Dictionary:
	return _project(now, stage_limit, _frame, _tick, _window_start, _frame_hitches, _slow_ticks)


static func _project(now: int, stage_limit: int, frame: Incident, tick: Incident, started: int,
		hitches: int, slow: int) -> Dictionary:
	var records: Array[Dictionary] = []
	if frame.valid: records.append(frame.to_wire(stage_limit))
	if tick.valid: records.append(tick.to_wire(stage_limit))
	if records.is_empty(): return {}
	records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.duration_us - a.budget_us > b.duration_us - b.budget_us)
	return {"schema_version": 1, "window_start_us": started, "window_end_us": now,
		"frame_hitches": hitches, "slow_ticks": slow,
		"omitted_records": hitches + slow - records.size(),
		"measurement": "elapsed_wall", "stage_scope": "completed_spans_overlap", "records": records}


func _report_due(now: int) -> bool:
	return (_frame.valid or _tick.valid) and (_last_report < 0 or now - _last_report >= REPORT_INTERVAL_US)


func _take_for_report(now: int, budget: int, size_of: Callable, offer: Offer = null) -> Dictionary:
	if budget <= 0 or not _report_due(now): return {}
	var result := _fit(_snapshot(now, REPORT_STAGE_LIMIT), budget, size_of)
	if not result.is_empty(): _rotate(now, offer)
	return result


static func _project_offer(offer: Offer, now: int, budget: int, size_of: Callable) -> Dictionary:
	if budget <= 0: return {}
	return _fit(_project(now, REPORT_STAGE_LIMIT, offer.frame, offer.tick, offer.start,
		offer.hitches, offer.slow), budget, size_of)


static func _fit(result: Dictionary, budget: int, size_of: Callable) -> Dictionary:
	var limit := mini(budget, REPORT_BYTES) - 32 # Include the field name and object punctuation.
	# Only this admitted, rate-limited projection sorts/serializes. At most six
	# stage removals and two record removals; preserve both kinds before detail.
	while int(size_of.call(result)) > limit:
		var trimmed := false
		for index in range(result.records.size() - 1, -1, -1):
			var row: Dictionary = result.records[index]
			if row.stage_us.is_empty(): continue
			row.stage_us.erase(row.stage_us.keys().back())
			row.omitted_stage_labels += 1
			trimmed = true
			break
		if trimmed: continue
		if result.records.is_empty(): return {}
		result.records.pop_back()
		result.omitted_records += 1
	# A header alone is not a delivered incident; keep candidates for later.
	return {} if result.records.is_empty() else result


func _rotate(now: int, offer: Offer) -> void:
	if offer != null:
		offer.frame = _frame; offer.tick = _tick
		offer.hitches = _frame_hitches; offer.slow = _slow_ticks
		offer.start = _window_start; offer.last = _last_report
		_frame = Incident.new(); _tick = Incident.new()
	else:
		_frame.valid = false; _tick.valid = false
	_frame_hitches = 0; _slow_ticks = 0; _window_start = now; _last_report = now

# Only an explicit local refusal rolls back. Merge samples from reentrant
# observers without recording a second report or scheduling any retry here.
func _restore_offer(offer: Offer) -> void:
	_frame_hitches += offer.hitches; _slow_ticks += offer.slow
	_window_start = offer.start; _last_report = offer.last
	# A cancelled worker can still be reading the original pair. Preserve
	# the earlier candidate on a tie without ever writing into the offer.
	_frame = _merge_offer(offer.frame, _frame)
	_tick = _merge_offer(offer.tick, _tick)


static func _merge_offer(previous: Incident, current: Incident) -> Incident:
	if not previous.valid or (current.valid and current.duration_us - current.budget_us > previous.duration_us - previous.budget_us):
		return current
	var merged := Incident.new()
	merged.retain(previous.kind, previous.tick, previous.end_us, previous.duration_us, previous.budget_us,
		previous.stages, previous.untracked_stages)
	return merged
