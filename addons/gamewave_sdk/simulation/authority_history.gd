extends RefCounted
## Optional retention inside the existing MoveSync owner. No clock or game loop.
class Record extends RefCounted:
	var reference: EntityRef
	var kind: SimulationKind
	var state: SimState
	var segment := 0
	var enabled := true
	var profile := 0
	var has_collider := false

class Frame extends RefCounted:
	var tick: int
	var records: Dictionary[String, Record] = {}

class QueryProjection extends RefCounted:
	var states: Dictionary[String, SimState] = {}
	var enabled: Dictionary[String, bool] = {}
	var profiles: Dictionary[String, int] = {}
	var samples: Dictionary[String, HistorySamples] = {}
	var source: SimulationEntity
	var membership: Dictionary[String, SimulationEntity] = {}

var _frames: Array[Frame] = []
var _seconds: float
var _delta: float
var _max_ticks: float
var _frame_limit: int
var _runtime: Node
var _collision: RefCounted
var _owner_current: Callable
var _restore: Callable
var _pending_discontinuity: Callable
var _error := ""
var _stopped := false
var _querying := false

func setup(runtime: Node, collision: RefCounted, policy: LagCompensationPolicy,
		tick_rate: float, owner_current: Callable, restore: Callable, discontinuity: Callable) -> Error:
	if policy == null or not policy.is_valid(tick_rate): return ERR_INVALID_PARAMETER
	_runtime = runtime
	_collision = collision
	_seconds = policy.max_rewind_seconds
	_delta = 1.0 / tick_rate
	_max_ticks = _seconds * tick_rate
	_frame_limit = ceili(_max_ticks) + 2
	_owner_current = owner_current
	_restore = restore
	_pending_discontinuity = discontinuity
	return OK

func stop() -> void:
	_stopped = true
	_frames.clear()
	_owner_current = Callable()
	_restore = Callable()
	_pending_discontinuity = Callable()
	_runtime = null
	_collision = null

func retire_scope(scope: String) -> void:
	for frame: Frame in _frames:
		for key: String in frame.records.keys():
			if frame.records[key].reference._map_scope == scope: frame.records.erase(key)

func record(tick: int) -> void:
	if not _current() or (not _error.is_empty() and _error != "SYNC_HISTORY_CAPACITY"): return
	if not _frames.is_empty() and tick <= _frames.back().tick: return
	if _runtime._typed_entities.size() > LagCompensationPolicy.MAX_ENTITIES:
		_error = "SYNC_HISTORY_CAPACITY"
		_frames.clear()
		return
	# A transient overload resumes with fresh complete frames, never old gaps.
	_error = ""
	var frame := Frame.new()
	frame.tick = tick
	for entity: SimulationEntity in _runtime._typed_entities.values():
		var key := entity.reference._key()
		var value := Record.new()
		value.reference = entity.reference.copy()
		value.kind = entity.model_kind
		value.state = SimulationCodec.copy_record(entity.binding._state, value.kind.state_schema, false) as SimState
		if value.state == null:
			_error = "SYNC_HISTORY_STATE_INVALID"
			_frames.clear()
			return
		var previous: Record = _frames.back().records.get(key) if not _frames.is_empty() else null
		value.segment = (previous.segment if previous != null else 0) + (1 if entity.discontinuity else 0)
		var proxy: RefCounted = _collision._proxies.get(key)
		if proxy != null:
			value.enabled = proxy.active
			value.profile = proxy.profile
			value.has_collider = proxy.body.is_valid()
		frame.records[key] = value
	_frames.append(frame)
	while _frames.size() > _frame_limit: _frames.pop_front()
	while _frames.size() > 2 and _frames[1].tick < tick - _max_ticks: _frames.pop_front()

func context(action: SimulationEntity.Action, entity: SimulationEntity,
		tick: int, failed: Callable) -> SimulationHistory:
	var result := SimulationHistory.new()
	result._failed = failed
	result._factory = _view.bind(action, entity, tick, failed)
	return result

func _current() -> bool:
	return not _stopped and is_instance_valid(_runtime) and _owner_current.is_valid() and _owner_current.call()

func _source_current(entity: SimulationEntity, controller: int = -1) -> bool:
	if not (_current() and _runtime._typed_entities.get(entity.reference._key()) == entity \
		and is_instance_valid(entity.binding) and entity.binding.is_inside_tree() \
		and not entity.binding.is_queued_for_deletion() and is_instance_valid(entity.node) \
		and entity.node.is_inside_tree() and not entity.node.is_queued_for_deletion() \
		and entity.binding._kind == entity.model_kind): return false
	if controller >= 0 and entity.controller != controller: return false
	if entity.controller > 0 and not _runtime.can_simulate(entity.controller): return false
	var cursor := entity.node
	while cursor != null:
		if cursor.is_queued_for_deletion(): return false
		cursor = cursor.get_parent()
	return true

func _view(offset: float, action: SimulationEntity.Action, source: SimulationEntity,
		tick: int, failed: Callable) -> HistoricalQuery:
	var view := HistoricalQuery.new()
	view._failed = failed
	view._current = _source_current.bind(source, source.controller)
	view._execution_tick = tick
	view._delta = _delta
	if not _source_current(source): view._refuse("SYNC_HISTORY_RETIRED"); return view
	if action == null: view._refuse("SYNC_HISTORY_ACTION_REQUIRED"); return view
	view._requested_tick = action.proposed_tick
	view._received_tick = action.received_tick
	if not _error.is_empty(): view._refuse(_error); return view
	if action.received_tick < 0 or action.proposed_tick < 0 or action.received_tick > tick \
			or action.proposed_tick > action.received_tick + SimulationEntity.MAX_INPUT_FUTURE_TICKS:
		view._refuse("SYNC_HISTORY_TIME_INVALID"); return view
	if not is_finite(offset) or absf(offset) > _seconds:
		view._refuse("SYNC_HISTORY_TIME_INVALID"); return view
	var oldest := maxf(0.0, maxf(tick - _max_ticks, action.received_tick - _max_ticks))
	if action.proposed_tick < oldest:
		view._refuse("SYNC_HISTORY_EXPIRED"); return view
	view._accepted_tick = minf(action.proposed_tick, action.received_tick)
	if view._accepted_tick != action.proposed_tick: view._clamp_reason = &"future_to_receipt"
	var requested := view._accepted_tick + offset / _delta
	view._sample_tick = clampf(requested, oldest, action.received_tick)
	if view._sample_tick != requested: view._clamp_reason = &"weapon_offset_bounded"
	if _frames.is_empty() or view._sample_tick < _frames.front().tick or view._sample_tick > _frames.back().tick:
		view._refuse("SYNC_HISTORY_UNAVAILABLE"); return view
	var projection := _projection(view, source)
	if projection == null: return view
	view._current = _projection_current.bind(projection, source.controller)
	view._samples = _sample.bind(weakref(view), projection)
	view._query = _query.bind(weakref(view), projection)
	return view

func _projection(view: HistoricalQuery, source: SimulationEntity) -> QueryProjection:
	var before: Frame = _frames.front()
	var after: Frame = _frames.back()
	for frame: Frame in _frames:
		if frame.tick <= view.sample_tick: before = frame
		if frame.tick >= view.sample_tick:
			after = frame
			break
	# A retired historical blocker cannot silently disappear from a shot.
	for key: String in before.records:
		var record := before.records[key]
		if _collision._same_scope(record.reference, source.reference) and record.enabled and record.has_collider \
				and not _runtime._typed_entities.has(key):
			view._refuse("SYNC_HISTORY_ENTITY_RETIRED"); return null
	var result := QueryProjection.new()
	result.source = source
	var keys: Array = _runtime._typed_entities.keys()
	keys.sort()
	for key: String in keys:
		var entity: SimulationEntity = _runtime._typed_entities[key]
		if not _collision._same_scope(entity.reference, source.reference): continue
		result.membership[key] = entity
		var a: Record = before.records.get(key)
		var b: Record = after.records.get(key)
		if a == null or b == null:
			# Known absence before spawn is not a missing retained sample.
			if entity != source and view.sample_tick < entity.spawn_tick: continue
			view._refuse("SYNC_HISTORY_UNAVAILABLE"); return null
		var latest: Record = _frames.back().records.get(key)
		if latest == null or a.kind != entity.model_kind or b.kind != entity.model_kind \
				or a.segment != b.segment or a.segment != latest.segment \
				or (_pending_discontinuity.is_valid() and _pending_discontinuity.call(key)):
			view._refuse("SYNC_HISTORY_DISCONTINUITY"); return null
		var pair := HistorySamples.new()
		pair._entity = entity.reference.copy()
		pair._schema = entity.model_kind.state_schema
		pair._before = a.state
		pair._after = b.state
		pair._before_tick = before.tick
		pair._after_tick = after.tick
		pair._sample_tick = view.sample_tick
		pair._delta = _delta
		result.samples[key] = pair
		# Projection only reads private canonical values; clone only an
		# interpolated working pose. Public sample getters always detach.
		var state := a.state
		if state is MotionState3D and pair.weight > 0.0 and entity.model_kind.policy.mode != SyncPolicy.Mode.SERVER_STATE:
			state = SimulationCodec.copy_record(a.state, pair._schema, false) as MotionState3D
			var following := b.state as MotionState3D
			state.position = state.position.lerp(following.position, pair.weight)
			state.velocity = state.velocity.lerp(following.velocity, pair.weight)
			state.orientation = state.orientation.slerp(following.orientation, pair.weight).normalized()
		elif state is MotionState2D and pair.weight > 0.0 and entity.model_kind.policy.mode != SyncPolicy.Mode.SERVER_STATE:
			state = SimulationCodec.copy_record(a.state, pair._schema, false) as MotionState2D
			var following := b.state as MotionState2D
			state.position = state.position.lerp(following.position, pair.weight)
			state.velocity = state.velocity.lerp(following.velocity, pair.weight)
			state.rotation = lerp_angle(state.rotation, following.rotation, pair.weight)
		result.states[key] = state
		result.enabled[key] = a.enabled
		result.profiles[key] = a.profile
		view._entities.append(entity.reference.copy())
	return result

func _projection_current(projection: QueryProjection, controller: int) -> bool:
	if not _source_current(projection.source, controller): return false
	var count := 0
	for key: String in _runtime._typed_entities:
		var entity: SimulationEntity = _runtime._typed_entities[key]
		if not _collision._same_scope(entity.reference, projection.source.reference): continue
		count += 1
		if projection.membership.get(key) != entity or not _source_current(entity) \
				or (_pending_discontinuity.is_valid() and _pending_discontinuity.call(key)): return false
	return count == projection.membership.size()

func _sample(reference: EntityRef, view_ref: WeakRef, projection: QueryProjection) -> HistorySamples:
	var view := view_ref.get_ref() as HistoricalQuery
	if view == null: return null
	var pair: HistorySamples = projection.samples.get(reference._key())
	if pair == null:
		view._refuse("SYNC_HISTORY_ENTITY_UNAVAILABLE")
		return null
	# The pair's getters detach State; detach the record too so its metadata
	# cannot be borrowed back into the next observation.
	var result := HistorySamples.new()
	result._entity = pair._entity.copy()
	result._schema = pair._schema
	result._before = pair._before
	result._after = pair._after
	result._before_tick = pair._before_tick
	result._after_tick = pair._after_tick
	result._sample_tick = pair._sample_tick
	result._delta = pair._delta
	return result

func _query(method: StringName, arguments: Array, view_ref: WeakRef, projection: QueryProjection) -> Variant:
	var view := view_ref.get_ref() as HistoricalQuery
	if view == null: return null
	if _querying:
		view._refuse("SYNC_HISTORY_REENTRANT"); return null
	if not _source_current(projection.source):
		view._refuse("SYNC_HISTORY_RETIRED"); return null
	_querying = true
	_collision.project(projection.states, projection.enabled, projection.profiles)
	var query: SimulationPhysics = _collision.context(projection.source,
		projection.states[projection.source.reference._key()], view._refuse, floori(view.sample_tick), _delta)
	var result: Variant = query.callv(method, arguments)
	query._close()
	# Restore Q0/Q1 even after a backend refuses or retires its owner.
	if _restore.is_valid(): _restore.call()
	_querying = false
	if not view.available: return null
	return result
