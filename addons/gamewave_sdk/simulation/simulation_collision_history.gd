extends RefCounted
## A view of the existing authoritative buffer, not a second State history.
const HISTORY_TICKS := 120
const MAX_EXTRAPOLATION_TICKS := 12

class Sample extends RefCounted:
	var state: SimState
	var angular_velocity: Vector3


static func sample(entity: SimulationEntity, buffer: RefCounted, period: int, tick: int, delta: float) -> Sample:
	if not buffer.is_configured() or tick < 0 or not is_finite(delta) or delta <= 0.0: return null
	var key := entity.reference._key()
	var latest: int = buffer.latest_tick()
	if latest < 0 or tick < latest - HISTORY_TICKS or tick > latest + MAX_EXTRAPOLATION_TICKS: return null
	var upper: int = buffer._lower_bound(float(tick))
	var committed := upper if upper < buffer._frames.size() and int(buffer._frames[upper]["tick"]) == tick else upper - 1
	var before_index: int
	if latest <= 9007199254740991:
		before_index = _typed_index_before(buffer, key, committed)
	else:
		before_index = _typed_index_at_or_before(buffer, key, mini(tick, latest))
	if before_index < 0: return null
	var before_frame: Dictionary = buffer._frames[before_index]
	var before_state: Dictionary = before_frame.states[key]
	if before_state.get("generation") != entity.reference.generation \
			or before_state.get("period") != period: return null
	var motion: Array[StringName] = []
	var continuous := entity.model_kind.policy.mode != SyncPolicy.Mode.SERVER_STATE
	if continuous and entity.binding._state is MotionState3D: motion.assign([&"position", &"velocity", &"quaternion"])
	if continuous and entity.binding._state is MotionState2D: motion.assign([&"position", &"velocity", &"rotation"])
	var sampled: Dictionary = buffer._sample_typed_at(key, float(tick), motion, upper)
	if sampled.is_empty() or sampled.get("generation") != before_state.generation \
			or sampled.get("period") != before_state.period: return null
	var flat: Dictionary = {}
	for property: String in entity.binding._state_fields:
		if not sampled.has(property): return null
		flat[property] = sampled[property]
	# Presentation aliases are the only fields interpolated by the existing
	# buffer. Copy them into the typed projection; discrete fields stay at S(t).
	for property: String in entity.binding._move_state():
		var alias := entity.binding._presentation_property(property)
		if sampled.has(alias): flat[property] = sampled[alias]
	var result := Sample.new()
	result.state = entity.binding._state_from_values(flat)
	if result.state == null: return null
	var angular_key := EntitySync.STATE_PREFIX + "angular_velocity"
	var explicit_angular := entity.binding._state_fields.has(angular_key) \
		and entity.binding._state_fields[angular_key].variant_type == (TYPE_FLOAT if result.state is MotionState2D else TYPE_VECTOR3)
	if explicit_angular:
		result.angular_velocity = Vector3(0.0, 0.0, result.state.get("angular_velocity")) if result.state is MotionState2D \
			else result.state.get("angular_velocity")
	if continuous and (result.state is MotionState3D or result.state is MotionState2D):
		var previous_index := -1
		if int(before_frame.tick) > 0:
			previous_index = _typed_index_before(buffer, key, before_index - 1)
		var following_index := before_index
		if tick < latest and int(before_frame.tick) < tick:
			# The angular derivative follows the same interval as the sampled pose.
			if not buffer._frames[upper].states.has(key): return null
			previous_index = before_index
			following_index = upper
		if not explicit_angular and previous_index >= 0:
			var previous_frame: Dictionary = buffer._frames[previous_index]
			var following_frame: Dictionary = buffer._frames[following_index]
			var previous_state: Dictionary = previous_frame.states[key]
			var following_state: Dictionary = following_frame.states[key]
			if previous_state.get("generation") == following_state.generation \
					and previous_state.get("period") == following_state.period:
				var elapsed := float(int(following_frame.tick) - int(previous_frame.tick)) * delta
				if result.state is MotionState2D:
					var a: float = previous_state[EntitySync.STATE_PREFIX + "rotation"]
					var b: float = following_state[EntitySync.STATE_PREFIX + "rotation"]
					result.angular_velocity.z = wrapf(b - a, -PI, PI) / elapsed
				else:
					var a: Quaternion = previous_state[EntitySync.STATE_PREFIX + "orientation"]
					var b: Quaternion = following_state[EntitySync.STATE_PREFIX + "orientation"]
					var rotation := (b * a.inverse()).normalized()
					if rotation.w < 0.0: rotation = -rotation
					var angle := rotation.get_angle()
					if not is_zero_approx(angle): result.angular_velocity = rotation.get_axis() * angle / elapsed
		if tick > latest:
			# Explicit bounded dead reckoning, not a latest-pose fallback. Rules,
			# enabled state and profile remain at their last confirmed values.
			var elapsed := float(tick - latest) * delta
			result.state.position += result.state.velocity * elapsed
			if result.state is MotionState2D:
				result.state.rotation = wrapf(result.state.rotation + result.angular_velocity.z * elapsed, -PI, PI)
			else:
				var speed := result.angular_velocity.length()
				if speed > 0.0: result.state.orientation = (Quaternion(result.angular_velocity / speed, speed * elapsed) * result.state.orientation).normalized()
		if not result.state.position.is_finite() or not result.angular_velocity.is_finite(): return null
	return result


# Compatibility adapters retain their existing Dictionary return contracts.
# The sampling hot path uses only indices and borrows existing frame contents.
static func _typed_frame_before(buffer: RefCounted, key: String, tick: int) -> Dictionary:
	var index := _typed_index_at_or_before(buffer, key, tick)
	return _frame_reference(buffer, key, index)


static func _typed_frame_before_index(buffer: RefCounted, key: String, start: int) -> Dictionary:
	var index := _typed_index_before(buffer, key, start)
	return _frame_reference(buffer, key, index)


static func _frame_reference(buffer: RefCounted, key: String, index: int) -> Dictionary:
	if index < 0: return {}
	var frame: Dictionary = buffer._frames[index]
	return {"tick": int(frame.tick), "state": frame.states[key], "index": index}


static func _typed_index_at_or_before(buffer: RefCounted, key: String, tick: int) -> int:
	if not buffer.is_configured() or tick < 0 or buffer._frames.is_empty(): return -1
	var low := 0
	var high: int = buffer._frames.size()
	while low < high:
		var middle := (low + high) >> 1
		if int(buffer._frames[middle]["tick"]) <= tick: low = middle + 1
		else: high = middle
	return _typed_index_before(buffer, key, low - 1)


static func _typed_index_before(buffer: RefCounted, key: String, start: int) -> int:
	for index: int in range(start, -1, -1):
		var states: Dictionary = buffer._frames[index]["states"]
		if states.has(key) and states[key] is Dictionary: return index
	return -1
