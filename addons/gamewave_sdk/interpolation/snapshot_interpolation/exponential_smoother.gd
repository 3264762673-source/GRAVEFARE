## Frame-rate-independent exponential smoothing helpers for following a sampled target with a visual node.
class_name GameWaveExponentialSmoother
extends RefCounted


## Returns the follow weight [code]1 - exp(-delta_seconds * response_rate)[/code] in [0, 1]; 0 if either argument is not positive.
static func weight(delta_seconds: float, response_rate: float) -> float:
	if delta_seconds <= 0.0 or response_rate <= 0.0:
		return 0.0
	return clampf(1.0 - exp(-delta_seconds * response_rate), 0.0, 1.0)


## Moves [param current] toward [param target] by [method weight].
static func smooth_float(
	current: float,
	target: float,
	delta_seconds: float,
	response_rate: float,
) -> float:
	return lerpf(current, target, weight(delta_seconds, response_rate))


## Like [method smooth_float] but along the shortest angular path.
static func smooth_angle(
	current: float,
	target: float,
	delta_seconds: float,
	response_rate: float,
) -> float:
	return lerp_angle(current, target, weight(delta_seconds, response_rate))


## Moves a Vector3 toward [param target] by [method weight].
static func smooth_vector3(
	current: Vector3,
	target: Vector3,
	delta_seconds: float,
	response_rate: float,
) -> Vector3:
	return current.lerp(target, weight(delta_seconds, response_rate))


## Slerps toward [param target] by [method weight].
static func smooth_quaternion(
	current: Quaternion,
	target: Quaternion,
	delta_seconds: float,
	response_rate: float,
) -> Quaternion:
	return current.slerp(target, weight(delta_seconds, response_rate))
