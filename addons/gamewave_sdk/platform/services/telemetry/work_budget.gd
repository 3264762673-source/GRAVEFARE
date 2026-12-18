# Internal cooperative CPU admission. This cannot preempt an engine primitive,
# so traversal, strings and individual envelopes also retain hard size bounds.
extends RefCounted

const FRAME_USEC := 2000
const SESSION_RESERVE_USEC := 2000
const FRAME_EVENTS := 16
const SESSION_EVENTS := 4
var frame_usec := FRAME_USEC:
	set(value):
		frame_usec = value
		_refresh_exhaustion()
var frame_events := FRAME_EVENTS:
	set(value):
		frame_events = value
		_refresh_exhaustion()
var payload_bytes := 65536
var _frame := -1
var _spent := 0:
	set(value):
		_spent = value
		_refresh_exhaustion()
var _events := 0:
	set(value):
		_events = value
		_refresh_exhaustion()
var _session_events := 0
var _session_spent := 0
var maximum_usec := 0
# Completed ordinary admission cost is a refusal-only forecast, not an allowance.
var _admission_estimate_usec := 0
var _ordinary_observed_frame := -2
# Derived by this owner whenever an allowance or its consumption changes.
# Readers compare the authoritative engine frame; no query resets the budget.
var _ordinary_exhausted_frame := -1

func _refresh_exhaustion() -> void:
	_ordinary_exhausted_frame = _frame if _events >= frame_events or _spent >= frame_usec or (_ordinary_observed_frame == _frame and _spent + _admission_estimate_usec > frame_usec) else -1

# A read-only guard for ordinary single-record calls. A different frame must
# enter remaining(), which alone resets this owner's allowance and counters.
func ordinary_exhausted(frame: int) -> bool:
	return frame >= 0 and frame == _ordinary_exhausted_frame

func observe_admission(elapsed_usec: int) -> void:
	# Keep one measured cost as uncertainty/call-return headroom. Saturate
	# before addition so even a direct internal extreme value cannot overflow.
	var measured := clampi(elapsed_usec, 0, maxi(0, frame_usec))
	if measured >= maxi(1, frame_usec / 8):
		_admission_estimate_usec = maxi(0, frame_usec)
	else:
		_admission_estimate_usec = measured + mini(measured, maxi(0, frame_usec - measured))
	_ordinary_observed_frame = _frame
	_refresh_exhaustion()

func remaining(session := false) -> int:
	var available := time_remaining(session)
	# This owner refreshes its ordinary marker whenever a source changes.
	# Read it after the frame reset rather than recomputing the same predicate.
	if not session: return 0 if _ordinary_exhausted_frame == _frame else available
	if (_events >= frame_events or _spent >= frame_usec) and _session_events >= SESSION_EVENTS: return 0
	return available

# Health snapshots share the real ordinary time/event pool, not its
# refusal-only forecast and not the independent session reserve.
func health_remaining() -> int:
	var available := time_remaining()
	return 0 if _events >= frame_events else available

func time_remaining(session := false) -> int:
	var frame := Engine.get_process_frames()
	if frame != _frame:
		_frame = frame
		_spent = 0
		_events = 0
		_session_events = 0
		_session_spent = 0
	return maxi(0, frame_usec - _spent) + (maxi(0, SESSION_RESERVE_USEC - _session_spent) if session else 0)

# Leave half of the frame for completion and repeated ordinary refusals.
# This narrows preparation only; actual consumption still uses the same budget.
func preparation_limit(available_usec: int) -> int:
	return mini(available_usec, maxi(1, frame_usec / 2))


func finish(started: int, session := false) -> void:
	charge(Time.get_ticks_usec() - started, session)
	if session and (_events >= frame_events or _spent > frame_usec): _session_events += 1
	else: _events += 1

func charge(elapsed_usec: int, session := false) -> void:
	var base_remaining := maxi(0, frame_usec - _spent)
	_spent += maxi(0, elapsed_usec)
	if session: _session_spent += maxi(0, elapsed_usec - base_remaining)
	maximum_usec = maxi(maximum_usec, _spent)

func used_usec() -> int:
	return _spent

func charge_scope(started: int, spent_before: int) -> void:
	charge(maxi(0, Time.get_ticks_usec() - started - (_spent - spent_before)))
