## Buffer of authoritative snapshots ordered by tick that interpolates continuous state (position, rotation, quaternion, basis, transform and similar fields) at a delayed render tick. Client side presentation helper; see the snapshot interpolation README.
##
## Construct it with the server's authoritative simulation rate (ticks per second);
## there is no default, and it is neither the render FPS nor the snapshot send rate.
## The server snapshot tick, the client [code]network_tick[/code] and [code]tick_fraction[/code]
## must come from the same simulation clock; the buffer does not negotiate the rate.
## Check [method is_configured] right after construction: an invalid rate pushes an
## error ("tick_rate must be finite and positive; snapshot buffer is disabled") and
## disables the buffer. Create the buffer again when switching rooms or maps or
## changing the tick rate; [method clear] empties the history but keeps the configuration.
## Each snapshot holds the entities of that frame; a missing key means the entity
## does not exist in that frame. Restore a delta snapshot to full state before [method push].
## It rejects duplicate, stale and out-of-order ticks and deep-copies written state.
## Pass [code]{}[/code] as [code]fallback[/code] to hide a destroyed or out-of-view entity, or the displayed state
## to keep the picture; the buffer does not decide entity lifetime.
##
## Default render delay is [code]clamp(rtt_ms * tick_rate / 1000.0 + 6, 6, 24)[/code]
## ticks (a negative RTT counts as 0); at 100 ms RTT that is 8, 9 and 12 ticks at 20, 30
## and 60 Hz. The limits are ticks, not milliseconds (6 ticks is 200 ms at 30 Hz and
## 100 ms at 60 Hz); use [code]seconds * tick_rate[/code] to keep a delay in milliseconds
## across rates. Constructor: [code]new(tick_rate, max_history_frames = 24,
## minimum_delay_ticks = 6.0, maximum_delay_ticks = 24.0)[/code].
##
## Outside the history range sampling clamps to the earliest or latest state and never
## extrapolates. When the two frames differ in [code]generation[/code] or [code]period[/code]
## (respawn, leaving and re-entering view) the following state is returned
## without interpolating. [code]position[/code], [code]global_position[/code],
## [code]velocity[/code] and [code]scale[/code] use [code]lerp()[/code] by type;
## [code]rotation[/code], [code]global_rotation[/code], [code]heading[/code],
## [code]pitch[/code] and [code]bank[/code] interpolate angles on the shortest path (float
## for Node2D, Vector3 Euler for Node3D); [code]quaternion[/code] uses [code]slerp()[/code];
## [code]basis[/code] and [code]transform[/code] (and global variants) use
## [code]interpolate_with()[/code]. A non-finite previous value, a type change, or a
## Basis/Transform that cannot be decomposed safely (zero-length axis, negative
## determinant, shear) is not interpolated and can produce one snap. A NaN/Inf value in
## the following frame is removed from the result; other metadata takes the following value.
##
## Follow-up smoothing is [GameWaveExponentialSmoother] with weight
## [code]1 - exp(-delta_seconds * response_rate)[/code]; a higher [code]response_rate[/code]
## approaches the sampled state faster (the README example uses 12).
class_name GameWaveSnapshotInterpolationBuffer
extends RefCounted

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## Default number of snapshots kept.
const DEFAULT_HISTORY_LIMIT := 24
## Default minimum render delay in ticks.
const DEFAULT_MIN_DELAY_TICKS := 6.0
## Default maximum render delay in ticks.
const DEFAULT_MAX_DELAY_TICKS := 24.0
const DECOMPOSITION_EPSILON := 0.000001
const ORTHOGONAL_EPSILON := 0.0001
const LINEAR_VECTOR_FIELDS: Array[StringName] = [
	&"position", &"global_position", &"velocity", &"scale",
]
const ANGLE_FIELDS: Array[StringName] = [
	&"rotation", &"global_rotation", &"heading", &"pitch", &"bank",
]
const QUATERNION_FIELDS: Array[StringName] = [&"quaternion"]
const BASIS_FIELDS: Array[StringName] = [&"basis", &"global_basis"]
const TRANSFORM_FIELDS: Array[StringName] = [&"transform", &"global_transform"]
const INTERPOLATED_FIELDS: Array[StringName] = (
	LINEAR_VECTOR_FIELDS + ANGLE_FIELDS + QUATERNION_FIELDS + BASIS_FIELDS + TRANSFORM_FIELDS
)

## Read-only authoritative ticks per second; 0.0 means configuration was rejected.
var tick_rate: float:
	get:
		return _tick_rate
	set(_value):
		SdkLog.error("sync", "tick_rate is read-only; create a new buffer to change the snapshot clock")
## Maximum number of snapshots kept; the oldest are dropped first.
var history_limit: int
## Lower bound of the render delay in ticks.
var min_delay_ticks: float
## Upper bound of the render delay in ticks.
var max_delay_ticks: float

var _tick_rate := 0.0
var _frames: Array[Dictionary] = []


## Creates a buffer for a server simulation rate of [param configured_tick_rate] ticks per second (finite and positive; otherwise an error is pushed and the buffer is disabled, see [method is_configured]). [param max_history_frames] is at least 1, delays are in ticks.
func _init(
	configured_tick_rate: float,
	max_history_frames: int = DEFAULT_HISTORY_LIMIT,
	minimum_delay_ticks: float = DEFAULT_MIN_DELAY_TICKS,
	maximum_delay_ticks: float = DEFAULT_MAX_DELAY_TICKS,
) -> void:
	history_limit = maxi(1, max_history_frames)
	min_delay_ticks = maxf(0.0, minimum_delay_ticks)
	max_delay_ticks = maxf(min_delay_ticks, maximum_delay_ticks)
	# assert() is omitted in release builds; reject invalid clocks in every build.
	if not is_finite(configured_tick_rate) or configured_tick_rate <= 0.0:
		SdkLog.error("sync", "tick_rate must be finite and positive; snapshot buffer is disabled")
		return
	_tick_rate = configured_tick_rate


## False after invalid construction. Recovery requires a new, correctly configured buffer.
func is_configured() -> bool:
	return is_finite(_tick_rate) and _tick_rate > 0.0


## Removes all snapshots.
func clear() -> void:
	_frames.clear()


## Returns the number of stored snapshots.
func size() -> int:
	return _frames.size()


## Returns true when no snapshot is stored.
func is_empty() -> bool:
	return _frames.is_empty()


## Returns the tick of the newest snapshot, or -1 when empty.
func latest_tick() -> int:
	return -1 if _frames.is_empty() else int(_frames.back()["tick"])


## Stores a deep copy of [param states] (entity key to state Dictionary) for [param tick]. Returns false if the buffer is not configured or [param tick] is not newer than the latest stored tick.
func push(tick: int, states: Dictionary) -> bool:
	if not is_configured():
		return false
	if not _frames.is_empty() and tick <= int(_frames.back()["tick"]):
		return false

	_frames.append({"tick": tick, "states": states.duplicate(true)})
	while _frames.size() > history_limit:
		_frames.pop_front()
	return true


## Returns the render delay in ticks for [param rtt_ms]: [code]rtt_ms * tick_rate / 1000 + min_delay_ticks[/code] clamped to the min/max delay.
func interpolation_delay_ticks(rtt_ms: float) -> float:
	if not is_configured():
		return NAN
	return clampf(
		maxf(0.0, rtt_ms) * tick_rate / 1000.0 + min_delay_ticks,
		min_delay_ticks,
		max_delay_ticks,
	)


## Returns the tick to render at: [code]network_tick + tick_fraction - delay[/code]. Returns NAN when the buffer is not configured; prefer [method sample_for_clock] for rendering.
func target_tick(network_tick: float, tick_fraction: float, rtt_ms: float) -> float:
	if not is_configured():
		return NAN
	return network_tick + tick_fraction - interpolation_delay_ticks(rtt_ms)


## Samples entity [param key] at [method target_tick] for the given clock and [param rtt_ms]. Returns [param fallback] when the buffer is not configured; otherwise see [method sample].
func sample_for_clock(
	key: Variant,
	network_tick: float,
	tick_fraction: float,
	rtt_ms: float,
	fallback: Dictionary,
) -> Dictionary:
	if not is_configured():
		return fallback
	return sample(key, target_tick(network_tick, tick_fraction, rtt_ms), fallback)


## Return the newest exact authoritative frame at or before `tick` for `key`.
## Unlike sample(), this never interpolates: prediction reconciliation must start
## from a state the server actually sent. Non-finite movement fields are still
## dropped, as in sample(). Returns {} when no such frame exists.
func frame_at_or_before(key: Variant, tick: int) -> Dictionary:
	if not is_configured() or tick < 0 or _frames.is_empty():
		return {}
	var low := 0
	var high := _frames.size()
	while low < high:
		var middle := (low + high) >> 1
		if int(_frames[middle]["tick"]) <= tick: low = middle + 1
		else: high = middle
	for index: int in range(low - 1, -1, -1):
		var frame: Dictionary = _frames[index]
		var states: Dictionary = frame["states"]
		if states.has(key) and states[key] is Dictionary:
			return {"tick": int(frame["tick"]), "state": _sanitized_state(states[key] as Dictionary)}
	return {}


## Returns the interpolated state of entity [param key] at [param tick] without extrapolating beyond the stored range.
## Returns [param fallback] when the buffer is unconfigured, [param tick] is not finite, the history is empty, or either neighbouring snapshot lacks the entity.
## If the two neighbouring snapshots differ in [code]generation[/code] or [code]period[/code], the later state is returned without interpolation.
func sample(key: Variant, tick: float, fallback: Dictionary) -> Dictionary:
	if not is_configured() or not is_finite(tick) or _frames.is_empty():
		return fallback

	var upper := _lower_bound(tick)
	var after: Dictionary = _frames[mini(upper, _frames.size() - 1)]
	var lower := upper if upper < _frames.size() and float(after["tick"]) == tick else upper - 1
	var before: Dictionary = _frames[clampi(lower, 0, _frames.size() - 1)]

	var before_states: Dictionary = before["states"]
	var after_states: Dictionary = after["states"]
	# Absence is a lifecycle boundary, not a pose to interpolate from or towards.
	if not before_states.has(key) or not after_states.has(key):
		return fallback
	var previous_value: Variant = before_states[key]
	var following_value: Variant = after_states[key]
	if not previous_value is Dictionary or not following_value is Dictionary:
		return fallback

	var previous: Dictionary = previous_value
	var following: Dictionary = following_value
	var result := _sanitized_state(following)
	# A new generation or a new view period is a lifecycle boundary too: never
	# interpolate across it (move_sync/README.md, "Area of interest").
	if before["tick"] == after["tick"] or previous.get("generation", 0) != following.get("generation", 0) \
			or previous.get("period", 0) != following.get("period", 0):
		return result

	var fraction := clampf(
		(tick - float(before["tick"])) / float(int(after["tick"]) - int(before["tick"])),
		0.0,
		1.0,
	)
	_interpolate_into(previous, following, result, fraction, INTERPOLATED_FIELDS)
	return result


## Typed history contains validated, flat native values. Keep discrete fields
## at their committed frame while applying only the declared motion projection.
func _sample_typed(key: String, tick: float, motion_fields: Array[StringName]) -> Dictionary:
	if not is_configured() or not is_finite(tick) or _frames.is_empty(): return {}
	return _sample_typed_at(key, tick, motion_fields, _lower_bound(tick))


# The caller computes this boundary from the same buffer without callbacks.
func _sample_typed_at(key: String, tick: float, motion_fields: Array[StringName], upper: int) -> Dictionary:
	var exact := upper < _frames.size() and float(_frames[upper]["tick"]) == tick
	# push() admits strictly increasing ticks, so an exact frame is unique.
	var committed := upper if exact else upper - 1
	# Distinct int64 ticks can share one floating-point boundary outside 2^53.
	if exact and absf(tick) >= 9007199254740992.0: committed = _lower_bound(tick, true) - 1
	if committed < 0: return {}
	var states: Dictionary = _frames[committed]["states"]
	if not states.has(key) or not states[key] is Dictionary: return {}
	# Only the typed decoder/adapter produces these flat native histories;
	# their fields were validated before insertion and contain no mutable values.
	var result: Dictionary = states[key].duplicate()
	if motion_fields.is_empty(): return result
	var lower := upper if exact else clampi(upper - 1, 0, _frames.size() - 1)
	var before: Dictionary = _frames[lower]
	var after: Dictionary = _frames[mini(upper, _frames.size() - 1)]
	if not before["states"].has(key) or not after["states"].has(key): return result
	var previous: Variant = before["states"][key]
	var following: Variant = after["states"][key]
	if not previous is Dictionary or not following is Dictionary: return result
	if result.get("generation", 0) != following.get("generation", 0) \
		or result.get("period", 0) != following.get("period", 0): return result
	if before["tick"] == after["tick"] or previous.get("generation", 0) != following.get("generation", 0) \
		or previous.get("period", 0) != following.get("period", 0):
		# Keep the following pose at exact/lifecycle boundaries; discrete data
		# still belongs to the committed frame.
		for field: StringName in motion_fields: result[field] = following[field]
		return result
	var fraction := clampf((tick - float(before["tick"])) / float(int(after["tick"]) - int(before["tick"])), 0.0, 1.0)
	for field: StringName in motion_fields:
		var candidate: Variant = _interpolate_field(field, previous[field], following[field], fraction)
		# Finite endpoints can still overflow during native interpolation.
		result[field] = candidate if _field_value_is_writable(field, candidate) else following[field]
	return result


static func _interpolate_into(previous: Dictionary, following: Dictionary, result: Dictionary,
		fraction: float, fields: Array[StringName]) -> void:
	for field: StringName in fields:
		# Invalid following values were removed by _sanitized_state(). Leaving
		# them in the dictionary would let apply_state_sample() write NaN/Inf
		# into rendering and physics properties.
		if not result.has(field) or not previous.has(field) or not following.has(field):
			continue
		var previous_field: Variant = previous[field]
		var following_field: Variant = following[field]
		# A bad previous endpoint cannot poison a valid authoritative following
		# value. Snapping is preferable to fabricating an invalid midpoint.
		if not _field_value_is_writable(field, previous_field):
			continue
		if typeof(previous_field) != typeof(following_field):
			continue
		# Basis/Transform interpolation decomposes rotation and scale. Godot's
		# interpolate_with() cannot safely decompose singular, reflected, or
		# sheared bases, although those finite values can still be assigned to a
		# node. Keep the following authoritative value in those cases.
		if not _field_pair_is_interpolable(field, previous_field, following_field):
			continue
		var candidate: Variant = _interpolate_field(
			field, previous_field, following_field, fraction)
		# Treat finite output as a postcondition, not merely an assumption about
		# the engine interpolation primitive.
		if _field_value_is_writable(field, candidate):
			result[field] = candidate

## Discrete typed state becomes visible only when its committed tick is reached.
## This opt-in sampler preserves sample() and all legacy interpolation behavior.
func sample_committed(key: Variant, tick: float, fallback: Dictionary) -> Dictionary:
	if not is_configured() or not is_finite(tick):
		return fallback
	if _frames.is_empty(): return fallback
	var index := _lower_bound(tick, true) - 1
	if index < 0: return fallback
	var selected: Dictionary = _frames[index]
	var states: Dictionary = selected["states"]
	if not states.has(key) or not states[key] is Dictionary:
		return fallback
	return _sanitized_state(states[key])


## First frame at/after the cursor, or strictly after it for committed samples.
## Float-converted ticks may coincide at large magnitudes; retain both policies.
func _lower_bound(tick: float, after_equal: bool = false) -> int:
	var low := 0
	var high := _frames.size()
	while low < high:
		var middle := (low + high) >> 1
		var frame_tick := float(_frames[middle]["tick"])
		if frame_tick < tick or (after_equal and frame_tick == tick): low = middle + 1
		else: high = middle
	return low


## Copy authoritative metadata and only movement fields that are safe to write
## into a Godot node. In particular, returning the following state unchanged is
## not a valid fallback when that state itself contains NaN or infinity.
static func _sanitized_state(state: Dictionary) -> Dictionary:
	var result := state.duplicate(true)
	for field in INTERPOLATED_FIELDS:
		if result.has(field) and not _field_value_is_writable(field, result[field]):
			result.erase(field)
	return result


static func _field_value_is_writable(field: StringName, value: Variant) -> bool:
	if field in LINEAR_VECTOR_FIELDS:
		return (value is Vector2 and (value as Vector2).is_finite()) \
			or (value is Vector3 and (value as Vector3).is_finite())
	if field in ANGLE_FIELDS:
		return (value is float and is_finite(float(value))) \
			or (value is Vector3 and (value as Vector3).is_finite())
	if field in QUATERNION_FIELDS:
		return value is Quaternion and _quaternion_is_usable(value as Quaternion)
	if field in BASIS_FIELDS:
		return value is Basis and _basis_is_finite(value as Basis)
	if field in TRANSFORM_FIELDS:
		if value is Transform2D:
			return _transform2d_is_finite(value as Transform2D)
		if value is Transform3D:
			var transform3d: Transform3D = value
			return transform3d.origin.is_finite() and _basis_is_finite(transform3d.basis)
	return false


static func _field_pair_is_interpolable(
	field: StringName,
	previous: Variant,
	following: Variant,
) -> bool:
	if field in BASIS_FIELDS:
		return _basis_is_decomposable(previous as Basis) \
			and _basis_is_decomposable(following as Basis)
	if field in TRANSFORM_FIELDS:
		if previous is Transform2D:
			return _transform2d_is_decomposable(previous as Transform2D) \
				and _transform2d_is_decomposable(following as Transform2D)
		if previous is Transform3D:
			return _basis_is_decomposable((previous as Transform3D).basis) \
				and _basis_is_decomposable((following as Transform3D).basis)
		return false
	return true


## Interpolate only known continuous movement fields. sample() calls this only
## after validating both endpoints and any required transform decomposition;
## the local guards remain as defense in depth for direct future callers.
static func _interpolate_field(
	field: StringName,
	previous: Variant,
	following: Variant,
	fraction: float,
) -> Variant:
	if typeof(previous) != typeof(following):
		return following

	if field in LINEAR_VECTOR_FIELDS:
		if previous is Vector2:
			var previous_vector2: Vector2 = previous
			var following_vector2: Vector2 = following
			return previous_vector2.lerp(following_vector2, fraction)
		if previous is Vector3:
			var previous_vector3: Vector3 = previous
			var following_vector3: Vector3 = following
			return previous_vector3.lerp(following_vector3, fraction)
		return following

	if field in ANGLE_FIELDS:
		if previous is float:
			return lerp_angle(float(previous), float(following), fraction)
		if previous is Vector3:
			var previous_euler: Vector3 = previous
			var following_euler: Vector3 = following
			return Vector3(
				lerp_angle(previous_euler.x, following_euler.x, fraction),
				lerp_angle(previous_euler.y, following_euler.y, fraction),
				lerp_angle(previous_euler.z, following_euler.z, fraction),
			)
		return following

	if field in QUATERNION_FIELDS:
		if not previous is Quaternion:
			return following
		var previous_quaternion: Quaternion = previous
		var following_quaternion: Quaternion = following
		if not _quaternion_is_usable(previous_quaternion) \
				or not _quaternion_is_usable(following_quaternion):
			return following
		return previous_quaternion.normalized().slerp(
			following_quaternion.normalized(), fraction).normalized()

	if field in BASIS_FIELDS:
		if not previous is Basis:
			return following
		var previous_basis: Basis = previous
		var following_basis: Basis = following
		# Transform3D.interpolate_with handles rotation and scale together. Direct
		# Basis.slerp is invalid for bases that contain scale.
		return Transform3D(previous_basis, Vector3.ZERO).interpolate_with(
			Transform3D(following_basis, Vector3.ZERO), fraction).basis

	if field in TRANSFORM_FIELDS:
		if previous is Transform2D:
			var previous_transform2d: Transform2D = previous
			var following_transform2d: Transform2D = following
			return previous_transform2d.interpolate_with(following_transform2d, fraction)
		if previous is Transform3D:
			var previous_transform3d: Transform3D = previous
			var following_transform3d: Transform3D = following
			return previous_transform3d.interpolate_with(following_transform3d, fraction)

	return following


static func _quaternion_is_usable(value: Quaternion) -> bool:
	if not is_finite(value.x) or not is_finite(value.y) \
			or not is_finite(value.z) or not is_finite(value.w):
		return false
	var length_squared := value.length_squared()
	return is_finite(length_squared) and not is_zero_approx(length_squared)


static func _basis_is_finite(value: Basis) -> bool:
	return value.x.is_finite() and value.y.is_finite() and value.z.is_finite()


static func _basis_is_decomposable(value: Basis) -> bool:
	if not _basis_is_finite(value):
		return false
	var x_length := value.x.length()
	var y_length := value.y.length()
	var z_length := value.z.length()
	if not is_finite(x_length) or not is_finite(y_length) or not is_finite(z_length) \
			or x_length <= DECOMPOSITION_EPSILON \
			or y_length <= DECOMPOSITION_EPSILON \
			or z_length <= DECOMPOSITION_EPSILON:
		return false
	# A negative determinant contains a reflection. Its rotation/scale split is
	# ambiguous, so interpolate_with() may collapse or flip the basis.
	var determinant := value.determinant()
	if not is_finite(determinant) or determinant <= DECOMPOSITION_EPSILON:
		return false
	var normalized_x := value.x / x_length
	var normalized_y := value.y / y_length
	var normalized_z := value.z / z_length
	var xy := normalized_x.dot(normalized_y)
	var xz := normalized_x.dot(normalized_z)
	var yz := normalized_y.dot(normalized_z)
	return is_finite(xy) and is_finite(xz) and is_finite(yz) \
		and absf(xy) <= ORTHOGONAL_EPSILON \
		and absf(xz) <= ORTHOGONAL_EPSILON \
		and absf(yz) <= ORTHOGONAL_EPSILON


static func _transform2d_is_finite(value: Transform2D) -> bool:
	return value.x.is_finite() and value.y.is_finite() and value.origin.is_finite()


static func _transform2d_is_decomposable(value: Transform2D) -> bool:
	if not _transform2d_is_finite(value):
		return false
	var x_length := value.x.length()
	var y_length := value.y.length()
	if not is_finite(x_length) or not is_finite(y_length) \
			or x_length <= DECOMPOSITION_EPSILON or y_length <= DECOMPOSITION_EPSILON:
		return false
	var determinant := value.determinant()
	if not is_finite(determinant) or determinant <= DECOMPOSITION_EPSILON:
		return false
	var dot := (value.x / x_length).dot(value.y / y_length)
	return is_finite(dot) and absf(dot) <= ORTHOGONAL_EPSILON
