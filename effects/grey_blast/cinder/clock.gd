extends RefCounted
## One per slot. The incoming delta was accumulated under the PREVIOUS rate.
## Hit holds pass zero speed. SceneTree pause does not tick this clock.

var _prior_scale: float = 1.0
var _ceded_at: float = -1.0


func reset() -> void:
	# The slot can start in the very physics tick that enters a hold. Use a
	# conservative first step rather than divide a full frame by a new scale.
	_prior_scale = 1.0
	_ceded_at = -1.0


func resume(scale: float) -> void:
	# Pause may have restored normal speed while scene processing was blocked.
	_prior_scale = scale


func step(delta: float, scale: float, speed: float) -> float:
	var advance: float = delta / _prior_scale if _prior_scale >= 0.001 else 0.0
	_prior_scale = scale
	return advance * maxf(0.0, speed)


func yield_light(age: float) -> void:
	if _ceded_at < 0.0:
		_ceded_at = age


func density(age: float) -> float:
	# Leave a little directional debris in the sheet. Suppress the previous
	# cloud immediately, then clear its remaining fragments over 80 ms.
	if _ceded_at < 0.0:
		return 1.0
	return 0.58 * (1.0 - smoothstep(_ceded_at, _ceded_at + 0.08, age))
