class_name LagCompensationPolicy
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Optional server-only authority history. Configure before SessionServer starts.
const MAX_SECONDS := 1.0
const MAX_TICKS := 120
const MAX_ENTITIES := 4096

var max_rewind_seconds: float:
	get: return _seconds
var _seconds := 0.2

static func bounded(seconds: float) -> LagCompensationPolicy:
	var policy := LagCompensationPolicy.new()
	policy._seconds = seconds
	return policy

func is_valid(tick_rate: float = 30.0) -> bool:
	return is_finite(_seconds) and _seconds > 0.0 and _seconds <= MAX_SECONDS \
		and is_finite(tick_rate) and tick_rate > 0.0 \
		and ceil(_seconds * tick_rate) <= MAX_TICKS
