## One render cursor per snapshot driver. RTT and synchronized-clock corrections steer its rate (0.9 to 1.1 of real time) instead of moving an already presented world backwards.
extends RefCounted
## Slowest cursor rate, as a fraction of real elapsed ticks.
const MIN_RATE := 0.9
## Fastest cursor rate, as a fraction of real elapsed ticks.
const MAX_RATE := 1.1

## Current cursor in ticks; NAN until the first [method advance].
var tick := NAN


## Resets the cursor to NAN.
func reset() -> void:
	tick = NAN


## Moves the cursor toward [param target] after [param elapsed_ticks] have passed, limited to 0.9 to 1.1 times [param elapsed_ticks]; the first call jumps to [param target]. Returns the cursor, unchanged if an argument is not finite or [param elapsed_ticks] is negative.
func advance(target: float, elapsed_ticks: float) -> float:
	if not is_finite(target) or not is_finite(elapsed_ticks) or elapsed_ticks < 0.0:
		return tick
	if not is_finite(tick):
		tick = target
	else:
		tick += clampf(target - tick, elapsed_ticks * MIN_RATE, elapsed_ticks * MAX_RATE)
	return tick


## Jumps the cursor forward to [param authority_target] and returns true when it lags more than
## [param max_lag_ticks] behind it; otherwise leaves it unchanged and returns false (also for a
## NAN cursor, a non-finite argument or [param max_lag_ticks] not above zero). Call it only when accepted authority snapshots
## prove the gap: local clock corrections alone must never cause a jump or rewind.
func recover_forward(authority_target: float, max_lag_ticks: float) -> bool:
	if not is_finite(tick) or not is_finite(authority_target) \
			or not is_finite(max_lag_ticks) or max_lag_ticks <= 0.0:
		return false
	if authority_target - tick <= max_lag_ticks:
		return false
	tick = authority_target
	return true
