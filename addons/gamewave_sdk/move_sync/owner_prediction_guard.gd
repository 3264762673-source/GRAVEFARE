extends RefCounted
## Owner-only presentation for one permission period. Inputs, collision,
## canonical State and the completed replay snapshots are never modified.

const POSITION := EntitySync.STATE_PREFIX + "position"
const RELEASE_SECONDS := 0.18
const MIN_STALL_MS := 350.0
const SOFT_SECONDS := 0.24
const TURN_STOP_RATE := 0.25
const FAST_SECONDS := 0.10
const LEADING_SECONDS := 0.03
const TRAILING_SECONDS := 0.20

## True only for a completed interval with distinct position endpoints.
var moving_interval := false
# Velocity of the completed position interval, in world units per second.
var motion_velocity: Variant
# Latest completed motion, shared by forward catch-up and turn braking.
var catchup_velocity: Variant

var _distance: float
var _deadline_ms: float
var _dual_deadline_ms: float
var _dual_stalled := false
var _dual_release_speed := 0.0
var _bands: Vector3
var _limited := false
var _shown: Variant
var _before_pacing: Variant
var _hard_snap := false
var _offset: Variant
var _remaining := 0.0
var _from_motion := false
var _turn_stop_smoothing: bool
var _braking := false
var _recent_motion := 0.0
var _settle := 0.0
var _entry_excess := 0.0
var _held: Variant
var _release := false
var _last_stalled_tick := -1
var _handoff_pending := false


static func valid_bands(value: Variant) -> bool:
	return value is Vector3 and value.is_finite() and (value == Vector3.ZERO or (
		value.x > 0.0 and value.x < value.y and value.y < value.z))


static func valid_turn_stop_smoothing(value: Variant, bands: Vector3) -> bool:
	return value is bool and (not value or bands != Vector3.ZERO)


func _init(distance: float, seconds := 0.0, bands := Vector3.ZERO, dual_seconds := 0.0,
		turn_stop_smoothing := false) -> void:
	_distance = distance
	_deadline_ms = seconds * 1000.0
	_dual_deadline_ms = dual_seconds * 1000.0
	_bands = bands
	_turn_stop_smoothing = turn_stop_smoothing


func active() -> bool:
	return _limited or _remaining > 0.0


func dual_stall_held() -> bool:
	return _limited and _dual_stalled


func tiered() -> bool:
	return _bands != Vector3.ZERO


func paces_forward() -> bool:
	return tiered() and (_deadline_ms > 0.0 or _dual_deadline_ms > 0.0)


func retains_velocity() -> bool:
	return _turn_stop_smoothing or paces_forward()


func reset() -> void:
	_braking = false
	_handoff_pending = false
	moving_interval = false
	_recent_motion = 0.0
	_shown = null
	_before_pacing = null
	motion_velocity = null
	catchup_velocity = null
	_hard_snap = false
	_last_stalled_tick = -1
	_held = null
	_limited = false
	_dual_stalled = false
	_dual_release_speed = 0.0
	_remaining = 0.0
	_release = false


## Only the old and recomputed positions of a single completed tick are
## comparable. While held, the first release will measure the full visible
## gap. Once blending, each later same-tick correction changes that residual.
func reconcile(previous: Variant, corrected: Variant) -> void:
	if not tiered() or _shown == null or _limited: return
	if typeof(previous) != typeof(_shown) or typeof(corrected) != typeof(_shown): return
	var difference: Variant = previous - corrected
	if difference.is_zero_approx(): return
	if _remaining > 0.0: difference += _offset
	if _braking:
		# Reanchor at the visible pose once, even if another correction or
		# restart arrives before render. A hard correction still wins.
		if difference.length() <= _bands.z: difference += _shown - _before_pacing
		_before_pacing = _shown
	_schedule(difference)


# A newer authority anchor can pass the displayed interval, leaving no
# same-tick comparison. Reanchor only the detached view on its next render.
func handoff() -> void:
	_handoff_pending = tiered() and _shown != null and not _limited and not _release \
		and (motion_velocity == null or (typeof(motion_velocity) == typeof(_shown) and motion_velocity.is_finite()))

func cancel_handoff() -> void:
	_handoff_pending = false


func _schedule(offset: Variant) -> void:
	var length: float = offset.length()
	var seconds := RELEASE_SECONDS
	if tiered():
		if length > _bands.z:
			seconds = 0.0
			_hard_snap = true
		elif length > _bands.y:
			seconds = FAST_SECONDS
		else:
			seconds = lerpf(SOFT_SECONDS, FAST_SECONDS, clampf(inverse_lerp(_bands.x, _bands.y, length), 0.0, 1.0))
		if _remaining <= 0.0:
			_from_motion = moving_interval and not _release
		# A stop can expose residuals from several moving ticks. Give that
		# tail one soft finish, even if more corrections arrive at rest.
		if _from_motion and seconds > 0.0: seconds = SOFT_SECONDS
		# The first correction can arrive after the moving interval has ended.
		# Reuse its remaining tail. Later corrections cannot renew it.
		elif not _release and seconds > 0.0 and _recent_motion > 0.0:
			seconds = maxf(seconds, _recent_motion)
	elif _distance > 0.0 and length > 2.0 * _distance:
		seconds = 0.0
	# Multiple small corrections may neither hide a large residual nor renew
	# the same deadline indefinitely.
	_offset = offset
	_remaining = minf(seconds, _remaining) if _remaining > 0.0 else seconds
	if is_zero_approx(length): _remaining = 0.0
	if _remaining <= 0.0: _release = false


## Even without a new renderable sample, retire excess from late entry.
## Do not move the prediction frontier or republish a scratch State.
func settle_waiting(confirmed: Variant, delta: float) -> Variant:
	if not _limited or _shown == null or _distance <= 0.0 or _settle <= 0.0: return null
	_settle = maxf(0.0, _settle - maxf(delta, 0.0))
	var radius := _distance + _entry_excess * (_settle / RELEASE_SECONDS)
	_shown = confirmed + (_shown - confirmed).limit_length(radius)
	_before_pacing = _shown
	if _held != null: _held = _shown
	return _shown


func apply(values: Dictionary, confirmed: Variant, age_ticks: int, rate: int, history: int,
		input_ms: int, rtt_ms: float, delta: float, ready := true, state_ms := 0, authority_tick := -1, completed_tick := -1) -> void:
	var raw: Variant = values.get(POSITION)
	if rate <= 0 or history <= 0 or not (raw is Vector2 or raw is Vector3) \
			or typeof(raw) != typeof(confirmed) or not raw.is_finite() or not confirmed.is_finite() \
			or (_shown != null and typeof(raw) != typeof(_shown)):
		reset()
		return
	var brake_turn := _braking
	_braking = false
	var pace_forward := paces_forward()
	var handing := _handoff_pending
	_handoff_pending = false
	var handoff_motion: Variant
	var dt := maxf(delta, 0.0)
	var recovery_frame := _limited or _release
	if tiered(): _recent_motion = maxf(0.0, _recent_motion - dt)
	var threshold := minf(500.0 * history / rate, maxf(MIN_STALL_MS, 2.0 * rtt_ms if is_finite(rtt_ms) else 0.0))
	# A steady prediction lead is not a gap in State delivery. The explicit
	# timer tracks progress, independently of the distance-only age policy.
	var state_age := float(state_ms) if _deadline_ms > 0.0 else 1000.0 * age_ticks / rate
	var age := maxf(state_age, float(input_ms))
	if _dual_deadline_ms > 0.0:
		var state_stalled := float(state_ms) >= _dual_deadline_ms
		var input_stalled := float(input_ms) >= _dual_deadline_ms
		# A single delayed State or ACK cannot by itself release a held pose.
		_dual_stalled = (state_stalled or input_stalled) if _dual_stalled else (state_stalled and input_stalled)
	var timed_out := _dual_stalled or (_deadline_ms > 0.0 and age >= _deadline_ms)
	var stale := age >= threshold or (_limited and age >= threshold * 0.5)
	var constrain := _distance > 0.0 and (stale or timed_out or (_deadline_ms > 0.0 and input_ms >= 0))
	var limit_now: bool = timed_out or (constrain and (raw.distance_to(confirmed) > _distance or (_limited and stale)))
	if limit_now:
		_last_stalled_tick = authority_tick
	# A newer checkpoint can arrive between completion and render. A complete
	# post-stall interval is safe even if the next replay is already pending.
	if _limited and not ready and (limit_now or completed_tick <= _last_stalled_tick):
		settle_waiting(confirmed, dt)
		values[POSITION] = _shown
		return
	if limit_now:
		_remaining = 0.0
		_release = false
		if not _limited:
			# Held recovery owns its original release budget, independently of
			# ordinary stationary correction tails from earlier movement.
			catchup_velocity = null
			_dual_release_speed = 0.0
			if _dual_stalled and typeof(motion_velocity) == typeof(raw):
				var speed: float = motion_velocity.length()
				if is_finite(speed): _dual_release_speed = speed
			_entry_excess = maxf(0.0, _shown.distance_to(confirmed) - _distance) if _shown != null else 0.0
			_settle = RELEASE_SECONDS if _entry_excess > 0.0 else 0.0
			_limited = true
		else:
			_settle = maxf(0.0, _settle - dt)
		if timed_out and _held == null: _held = _shown if _shown != null else confirmed
		var target: Variant = _held if _held != null else raw
		if _distance > 0.0:
			var radius := _distance + _entry_excess * (_settle / RELEASE_SECONDS)
			if _settle > 0.0 and _shown != null:
				radius = minf(radius, maxf(_distance, _shown.distance_to(confirmed)))
			target = confirmed + (target - confirmed).limit_length(radius)
		values[POSITION] = target
	else:
		if _limited:
			_limited = false
			_held = null
			_release = true
			_schedule(_shown - raw)
		elif handing and not _release and not _hard_snap and _shown != null \
				and (motion_velocity == null or (typeof(motion_velocity) == typeof(raw) and motion_velocity.is_finite())):
			# Preserve one bounded frame of the completed interval's motion.
			# This is view continuity, not a difference between distinct ticks.
			var step: Variant = motion_velocity / rate if motion_velocity != null else raw * 0.0
			var advance: Variant = step * clampf(dt * rate, 0.0, 1.0)
			# Old forward debt is not new frame motion, even after projection.
			handoff_motion = advance
			var offset: Variant = _shown + advance - raw
			var forward: Variant = step
			if forward.is_zero_approx() and pace_forward and typeof(catchup_velocity) == typeof(forward) \
					and catchup_velocity.is_finite():
				# A checkpoint can finish on rest after crossing a moving pair.
				forward = catchup_velocity
			if offset.is_finite() and not forward.is_zero_approx():
				# Ordinary forward catch-up must not acquire following lag.
				var direction: Variant = forward.normalized()
				offset -= direction * minf(0.0, float(offset.dot(direction)))
			_schedule(offset)
			# This transition starts from the shown pose, including any paced lag.
			_before_pacing = _shown
		elif brake_turn and moving_interval and not _release and not _hard_snap and _shown != _before_pacing:
			# A restart must not pay the deferred reverse step all at once.
			var unpaid: Variant = _shown - _before_pacing
			_schedule(unpaid + _offset if _remaining > 0.0 else unpaid)
			_before_pacing = _shown
		if _remaining > 0.0:
			var fraction: float
			if moving_interval and not _release and _shown != null:
				# Reconstruct the frame's motion before correction. A repeated
				# phase has no budget. Keep the timed finish for rest and release.
				var step: Variant = handoff_motion if handoff_motion != null else raw + _offset - _before_pacing
				var advance: float = step.length()
				var length: float = _offset.length()
				fraction = minf(1.0, 0.5 * advance / maxf(length, 0.000001))
				if length > _bands.x and advance > 0.0:
					# Retire a visual lead faster and a lag more gently. Sideways motion keeps the base rate.
					var alignment := clampf(float(step.dot(_offset)) / maxf(advance * length, 1e-9), -1.0, 1.0)
					var target_seconds := LEADING_SECONDS if alignment > 0.0 else TRAILING_SECONDS
					var seconds := lerpf(FAST_SECONDS, target_seconds, absf(alignment))
					fraction = minf(fraction, 1.0 - exp(-dt / seconds))
				if dt == 0.0: fraction = 0.0
			else:
				var elapsed := dt
				if _turn_stop_smoothing:
					var window := _turn_window(rtt_ms)
					brake_turn = brake_turn or window > 0.0
					elapsed = _stop_elapsed(dt, window)
				fraction = minf(1.0, elapsed / _remaining)
				_remaining -= elapsed
			_offset *= 1.0 - fraction
			if fraction >= 1.0: _remaining = 0.0
			values[POSITION] = raw + _offset
			if _remaining <= 0.0: _release = false
	var target: Variant = values[POSITION]
	var brake_reverse := brake_turn and not recovery_frame and not moving_interval and _recent_motion > 0.0
	if not limit_now and not _hard_snap and (pace_forward or brake_reverse) and _shown != null:
		values[POSITION] = _pace_motion(target, dt, pace_forward, brake_reverse)
	if not _limited and not _release and values[POSITION].is_equal_approx(target):
		_dual_release_speed = 0.0
	if _hard_snap: catchup_velocity = null
	_before_pacing = target
	_hard_snap = false
	if tiered() and moving_interval and not recovery_frame and not _limited and not _release and _shown != null \
			and not (values[POSITION] - _shown).is_zero_approx():
		_recent_motion = SOFT_SECONDS
	_shown = values[POSITION]


# A turn can leave the view both ahead and off to the side. Give the next
# checkpoint time to catch up before pulling the stopped view backwards.
# Only the first quarter of the existing budget can run at quarter speed.
func _turn_window(rtt_ms: float) -> float:
	if _release or not _from_motion or not is_finite(rtt_ms) \
			or rtt_ms <= FAST_SECONDS * 1000.0 or typeof(catchup_velocity) != typeof(_offset):
		return 0.0
	var speed: float = catchup_velocity.length()
	if not is_finite(speed) or speed <= 0.0: return 0.0
	var direction: Variant = catchup_velocity / speed
	var lead: float = _offset.dot(direction)
	if lead <= _bands.y or (_offset - direction * lead).length_squared() <= _bands.y * _bands.y:
		return 0.0
	return SOFT_SECONDS * clampf(inverse_lerp(FAST_SECONDS, SOFT_SECONDS, rtt_ms * 0.001), 0.0, 1.0)


func _stop_elapsed(dt: float, window: float) -> float:
	var early := _remaining - (SOFT_SECONDS - window * TURN_STOP_RATE)
	if early <= 0.0: return dt
	# A long frame spends its remaining time at the normal rate.
	return dt - (1.0 - TURN_STOP_RATE) * minf(dt, early / TURN_STOP_RATE)


# NetworkTime may advance multiple intervals in one process frame while it
# resynchronizes. Spend wall time on displayed forward travel, even when the
# completed sample itself has no position correction. Only a leading turn at rest can
# pace reverse travel. Hard alignment still bypasses pacing.
func _pace_motion(target: Variant, dt: float, pace_forward: bool, brake_reverse: bool) -> Variant:
	var correction_budget := _bands.x * minf(0.5, dt / FAST_SECONDS)
	var travel: Variant = target - _shown
	if not travel.is_finite(): return target
	var velocity: Variant = motion_velocity
	var speed: float = velocity.length() if typeof(velocity) == typeof(target) else 0.0
	if not is_finite(speed) or speed <= 0.0:
		# A fresh checkpoint may still be braking on release. Use the
		# pre-hold speed for leftover distance through that stationary interval.
		if pace_forward and _dual_release_speed > 0.0:
			return _shown + travel.limit_length(_dual_release_speed * dt + correction_budget)
		velocity = catchup_velocity
		speed = velocity.length() if typeof(velocity) == typeof(target) else 0.0
	if is_finite(speed) and speed > 0.0:
		var direction: Variant = velocity / speed
		var budget := speed * dt + correction_budget
		var along: float = travel.dot(direction)
		if brake_reverse and along < 0.0:
			# Consecutive stops can leave only a fraction of a frame on the
			# timer. Bound the reverse step, finishing within the motion tail.
			var limit := maxf(budget, travel.length() * dt / (_recent_motion + dt))
			if travel.length_squared() > limit * limit:
				_braking = true
				return _shown + travel.limit_length(limit)
			return target
		if pace_forward: return target - direction * maxf(0.0, along - budget)
	elif pace_forward and _before_pacing != null and not _before_pacing.is_equal_approx(_shown):
		return _shown + travel.limit_length(correction_budget)
	return target
