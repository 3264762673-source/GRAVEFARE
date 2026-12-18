extends RefCounted
## One short-lived optical displacement. This never changes the player's aim.
const MERGE_SECONDS: float = 0.080
const LIMIT_DEGREES: float = 0.60

var bursts: int = 0
var merged: int = 0
var amplitude: float = 0.0
var _direction: Vector2 = Vector2.ZERO
var _age: float = 1.0
var _duration: float = 0.0
var _envelope_age: float = 0.0


func clear() -> void:
	_direction = Vector2.ZERO
	_age = 1.0
	_duration = 0.0
	_envelope_age = 0.0
	amplitude = 0.0
	bursts = 0
	merged = 0


func request(direction: Vector2, degrees: float, seconds: float) -> void:
	if degrees <= 0.0 or direction.is_zero_approx():
		return
	var weight: float = minf(degrees, LIMIT_DEGREES)
	if _age + 0.00001 < MERGE_SECONDS:
		merged += 1
		if weight <= amplitude:
			return
	else:
		_age = 0.0
		bursts += 1
	# Keep the group anchored to its first contact. Only the winner owns the falloff.
	_envelope_age = 0.0
	amplitude = weight
	_direction = direction.normalized()
	_duration = maxf(MERGE_SECONDS, seconds)


func step(dt: float, strength: float) -> Vector2:
	if strength <= 0.0:
		_age = 1.0
		_duration = 0.0
		amplitude = 0.0
		return Vector2.ZERO
	if _envelope_age >= _duration:
		return Vector2.ZERO
	var t: float = _envelope_age / _duration
	var elapsed: float = maxf(0.0, dt)
	_age += elapsed
	_envelope_age += elapsed
	# Push on the first rendered frame, brake, then settle with a small counterstroke.
	var envelope: float = (
			(1.0 - smoothstep(0.0, 0.79, t))
			- 0.062 * sin(PI * smoothstep(0.58, 1.0, t))
	)
	return _direction * deg_to_rad(amplitude * clampf(strength, 0.0, 1.0) * envelope)
