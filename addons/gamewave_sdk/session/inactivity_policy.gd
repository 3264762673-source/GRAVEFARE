## Internal monotonic inactivity deadline. Network traffic never touches it.
extends RefCounted

const TIMEOUT_MS := 1200000
const WARNING_MS := 60000
var timeout_ms := TIMEOUT_MS
var warning_ms := WARNING_MS
var last_activity_ms := -1
var expired := false

func start(now: int) -> void:
	last_activity_ms = now
	expired = false

func due(now: int) -> bool:
	return last_activity_ms >= 0 and now - last_activity_ms >= timeout_ms

func touch(now: int) -> bool:
	if expired or due(now): return false
	last_activity_ms = now
	return true

func warning(now: int) -> int:
	if last_activity_ms < 0 or expired: return 0
	var remaining := timeout_ms - (now - last_activity_ms)
	return maxi(1, ceili(float(remaining) / 1000.0)) if remaining > 0 and remaining <= warning_ms else 0
