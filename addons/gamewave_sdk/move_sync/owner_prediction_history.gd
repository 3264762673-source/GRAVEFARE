extends RefCounted
## A session-local owner history policy shared by the predictor and its clock.
## Leave Netfox's global history, other synchronizers and server rewind alone.

const MAX_TICKS := preload("../simulation/simulation_collision_history.gd").HISTORY_TICKS
var _seconds := 0.0


static func valid(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= 0.0


func configure(seconds: float) -> void:
	# An existing explicit tick count wins even if it equals the default.
	_seconds = 0.0 if ProjectSettings.has_setting("netfox/rollback/history_limit") else seconds


## Read the effective rate after negotiation. Never shorten an existing window.
func limit(native: int, rate: int) -> int:
	return resolve(native, rate, _seconds)


static func resolve(native: int, rate: int, seconds: float) -> int:
	if seconds <= 0.0 or rate <= 0: return native
	# Clamp before converting to int, including for very large finite inputs.
	return maxi(native, ceili(minf(float(MAX_TICKS), seconds * rate)))
