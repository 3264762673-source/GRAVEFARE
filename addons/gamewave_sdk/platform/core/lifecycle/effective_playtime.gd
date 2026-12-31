extends RefCounted

# A single contiguous span, owned by ClientPlaytime. Monotonic deltas are
# independent of clock adjustments. Pin all endpoints to one launch clock.
const EMPTY := {}
const NO_SEGMENTS: Array[Dictionary] = []
const MAX_INPUT_CHANGES := 32
const INITIAL_WINDOW_MS := 30000
const INITIAL_PERIOD_MS := 5000
const PERIOD_MS := 30000
const MAX_GAP_MS := 5000

var sequence := 0
var _observed_ms := 0
var _cumulative_ms := 0
var gap_resets := 0
var _last_stop := ""
var input_sequence := 0
var _input_since := -1
var _pending_input := EMPTY
var _origin := -1
var _server_clock := false
var _start := -1
var _last := -1
var _last_emitted_end_ms := 0
var _stopped_emitted := false
var _interactive := false
var _instance := ""
var _team := 0

func needs_clock() -> bool:
	return _origin < 0

func anchor(now: int, wall_ms: int, server_clock: bool) -> void:
	_origin = wall_ms - now
	_server_clock = server_clock

# A closed interval belongs to the launch. Only the cursor and replay
# baseline belong to the input source. discard() retires both on opt-out.
func reset_input_history() -> void:
	input_sequence = 0
	_input_since = -1

# A late batch can predate the last poll. Only split the unpublished interval,
# using its instance and team. Never rewind the sample clock or cross a local gate.
func replay_input(now: int, changes: Variant, local_input: bool) -> Array[Dictionary]:
	var since := _input_since
	if not local_input: _input_since = -1
	elif since < 0: _input_since = now
	if not changes is Array or changes.size() > MAX_INPUT_CHANGES:
		_start = -1
		return NO_SEGMENTS
	if changes.is_empty(): return NO_SEGMENTS
	var cursor := input_sequence
	var previous_age := -1
	var broken := false
	for edge: Variant in changes:
		if not edge is Dictionary or not edge.get("sequence") is int or edge.sequence < 1:
			broken = true
			continue
		if edge.sequence <= input_sequence: continue
		if edge.sequence != input_sequence + 1: broken = true
		input_sequence = edge.sequence
		if not edge.get("enabled") is bool or not edge.get("age_ms") is int or edge.age_ms < 0 \
				or (previous_age >= 0 and edge.age_ms > previous_age):
			broken = true
			continue
		previous_age = edge.age_ms
	if since < 0 or _start < 0 or now < _last or now - _last > MAX_GAP_MS:
		return NO_SEGMENTS
	if broken:
		# Resume at the current snapshot. The next batch can split that new tail.
		_start = -1
		return NO_SEGMENTS
	var parts: Array[Dictionary] = []
	for edge: Dictionary in changes:
		if edge.sequence <= cursor: continue
		cursor = edge.sequence
		if edge.enabled == _interactive: continue
		var at := maxi(maxi(_start, since), now - int(edge.age_ms))
		if at > _start: parts.append(_close(at, "input"))
		_start = at
		_interactive = edge.enabled
	return parts

func _period_ms() -> int:
	return INITIAL_PERIOD_MS if _observed_ms < INITIAL_WINDOW_MS else PERIOD_MS

func _close(end: int, boundary: String) -> Dictionary:
	if end <= _start: return EMPTY
	sequence += 1
	var duration := end - _start
	_observed_ms += duration
	var segment := {"sequence": sequence, "duration_ms": duration,
		"start_time": _origin + _start, "end_time": _origin + end,
		"interactive": _interactive, "reason": boundary,
		"clock_basis": "server" if _server_clock else "device"}
	if not _instance.is_empty(): segment["instance_id"] = _instance
	if _team > 0: segment["team"] = _team
	return segment

# Pre-playable loading heartbeat: reports zero effective duration without
# opening an active span or advancing cumulative playable time.
func loading_heartbeat(now: int) -> Dictionary:
	if _origin < 0: return EMPTY
	var at := maxi(_last_emitted_end_ms, _origin + now)
	if at <= 0: return EMPTY
	sequence += 1
	_last_emitted_end_ms = at
	return {"sequence": sequence, "duration_ms": 0,
		"start_time": at, "end_time": at,
		"interactive": false, "reason": "loading",
		"clock_basis": "server" if _server_clock else "device"}

# Zero-duration terminal marker emitted on normal exit after the first playable
# frame when no positive stopped span closed this exit.
func stopped_marker(now: int) -> Dictionary:
	if _origin < 0 or _stopped_emitted: return EMPTY
	var at := maxi(_last_emitted_end_ms, _origin + now)
	if at <= 0: return EMPTY
	sequence += 1
	_last_emitted_end_ms = at
	_stopped_emitted = true
	return {"sequence": sequence, "duration_ms": 0,
		"start_time": at, "end_time": at,
		"interactive": false, "reason": "stopped",
		"clock_basis": "server" if _server_clock else "device"}

# A noninteractive span still has an open clock. Return only SDK-defined reasons.
func clock_state() -> String:
	if _start >= 0: return "interactive" if _interactive else "noninteractive"
	if _last_stop in ["background", "paused", "waiting", "network", "transfer", "stopped"]: return _last_stop
	return "waiting_for_sample"

func observe(now: int, stop: String, interactive: bool, instance: String, team: int) -> Dictionary:
	_last_stop = stop
	var segment := EMPTY
	if _start >= 0:
		var boundary := stop
		var end := now
		if now < _last or now - _last > MAX_GAP_MS:
			# Never bridge an unobserved sleep, even if both samples are eligible.
			gap_resets += 1
			end = _last
			boundary = "gap"
		elif stop.is_empty():
			if _instance != instance or _team != team: boundary = "instance"
			elif _interactive != interactive: boundary = "input"
			elif now - _start >= _period_ms(): boundary = "interval"
		if not boundary.is_empty():
			segment = _close(end, boundary)
			_start = -1
	if _start < 0 and stop.is_empty():
		_start = now
		_interactive = interactive
		_instance = instance
		_team = team
		_stopped_emitted = false
	_last = now
	return segment

# An input change at the observation time closes a positive span but opens
# an empty one. Keep that one boundary until time advances or play stops,
# so even another callback at the same tick can settle it exactly once.
func settle_reports(now: int, stop: String, parts: Array[Dictionary], boundary: Dictionary) -> Array[Dictionary]:
	if not _pending_input.is_empty():
		if stop.is_empty() and _pending_input.end_time == _origin + now: return NO_SEGMENTS
		if parts.is_empty(): parts = []
		parts.push_front(_pending_input)
		_pending_input = EMPTY
	if not boundary.is_empty():
		if parts.is_empty(): parts = []
		parts.append(boundary)
	if not parts.is_empty() and parts.back().reason == "input" and parts.back().end_time == _origin + now:
		if stop.is_empty(): _pending_input = parts.pop_back()
		elif stop == "stopped": parts.back().reason = "stopped"
	return parts

# The host can confirm a hide and return after the last poll but before
# submission. Bound only this observation, including any replayed edges.
func clip_visibility(parts: Array[Dictionary], confirmed: int, now: int, stop: String) -> void:
	_input_since = -1
	if not _pending_input.is_empty():
		_observed_ms = maxi(0, _observed_ms - int(_pending_input.duration_ms))
	_pending_input = EMPTY
	if _start >= 0: _start = now
	var end := _origin + confirmed
	while not parts.is_empty() and parts.back().start_time >= end:
		var dropped: Dictionary = parts.pop_back()
		_observed_ms = maxi(0, _observed_ms - int(dropped.duration_ms))
	if parts.is_empty(): return
	var last: Dictionary = parts.back()
	var clipped := mini(int(last.end_time), end)
	_observed_ms = maxi(0, _observed_ms - (int(last.end_time) - clipped))
	last.end_time = clipped
	last.duration_ms = last.end_time - last.start_time
	last.reason = "stopped" if stop == "stopped" else "gap"

# Track monotonic endpoints and terminal stop settlement after visibility clipping.
func record_emitted(parts: Array[Dictionary]) -> void:
	for part: Dictionary in parts:
		_last_emitted_end_ms = maxi(_last_emitted_end_ms, int(part.get("end_time", 0)))
		if part.get("reason") == "stopped":
			_stopped_emitted = true

# Called once for the settled batch, after visibility clipping. A retry
# reuses the stamped payload even if newer spans have already settled.
func stamp_cumulative(parts: Array[Dictionary]) -> void:
	for part: Dictionary in parts:
		_cumulative_ms += int(part.duration_ms)
		part["cumulative_effective_ms"] = _cumulative_ms

func discard() -> void:
	_last_stop = ""
	if not _pending_input.is_empty():
		_observed_ms = maxi(0, _observed_ms - int(_pending_input.duration_ms))
	_pending_input = EMPTY
	_start = -1
	_input_since = -1
