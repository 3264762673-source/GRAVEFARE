extends RefCounted
## Typed transaction helper for the existing snapshot driver. It owns staged
## work, never a clock, entity registry, map, transport or session lifetime.
const Guard := preload("../simulation/simulation_callback_guard.gd")
const MAX_PENDING := 256
const MAX_EXTERNAL := 64
const MAX_OUTPUTS := 1024
const MAX_WAVES := 4
const _CONTACT_INVALID_LOG_INTERVAL_MSEC := 5000
const _CONTACT_INVALID_LOG_BURST := 5
static var _contact_invalid_log_times: Dictionary[String, int] = {}
static var _contact_invalid_suppressed: Dictionary[String, int] = {}
static var _contact_invalid_log_total := 0

class Work extends RefCounted:
	var kind: StringName
	var target: EntityRef
	var source: EntityRef
	var map_name: String
	var scene: PackedScene
	var visible_with: EntityRef
	var value: RefCounted
	var operation: EntityOperation
	var action: SimulationEntity.Action
	var controller: int

class Resolution extends RefCounted:
	var work: Work
	var result: EntityResult

class Event extends RefCounted:
	var value: SimEvent
	var schema: SimulationSchema
	var source_kind: String
	var map_name: String
	var anchor: Vector3

class Commit extends RefCounted:
	var ok: bool = false
	var remote_intent := false
	var error: String = ""
	var tick: int = -1
	var resolutions: Array[Resolution] = []
	var spawns: Array[Work] = []
	var despawns: Array[EntityRef] = []
	var events: Array[Event] = []
	var discontinuities: Dictionary[String, bool] = {}
	var states: Dictionary[String, SimState] = {}
	var controls: Dictionary[String, SimulationEntity.ControlFrame] = {}
	var repeated_controls: Array[SimulationEntity.ControlFrame] = []
	var collision_enabled: Dictionary[String, bool] = {}
	var collision_profiles: Dictionary[String, int] = {}

var _runtime: Node
var _catalog: SimulationCatalog
var _collision: RefCounted
var _pending: Array[Work] = []
var _states: Dictionary[String, SimState] = {}
var _entities: Dictionary[String, SimulationEntity] = {}
var _outputs: Array[Work] = []
var _events: Array[Event] = []
var _discontinuities: Dictionary[String, bool] = {}
var _removed: Dictionary[String, bool] = {}
var _error := ""
var _tick := -1
var _delta := 0.0
var _total_outputs := 0
var _guard: Guard
var _active := false
var _stopped := false
var history: RefCounted
var _history_error := ""
var _contact_invalid := false


func setup(runtime: Node, catalog: SimulationCatalog, collision: RefCounted) -> void:
	_runtime = runtime
	_catalog = catalog
	_collision = collision
	_guard = Guard.new()
	OS.add_logger(_guard)


func stop() -> void:
	if _stopped: return
	_stopped = true
	var retired := _pending
	_pending = []
	if _guard != null:
		OS.remove_logger(_guard)
		_guard = null
	for work: Work in retired:
		if work.operation != null:
			work.operation._commit(EntityResult.failed("SYNC_RETIRED", "Simulation owner retired", work.target))
	for work: Work in retired:
		if work.operation != null: work.operation._notify()


func enqueue(work: Work) -> Error:
	if _stopped: return ERR_UNAVAILABLE
	if _pending.size() >= MAX_PENDING: return ERR_OUT_OF_MEMORY
	_pending.append(work)
	if work.operation != null: work.operation._accept()
	return OK


## Called only outside execution; the owner publishes refusal after retirement.
func retire_scope(scope: String) -> Array[Work]:
	var retired: Array[Work] = []
	var keep: Array[Work] = []
	for work: Work in _pending:
		if (work.target != null and work.target._map_scope == scope) \
				or (work.source != null and work.source._map_scope == scope): retired.append(work)
		else: keep.append(work)
	_pending = keep
	for key: String in _entities.keys():
		if _entities[key].reference._map_scope != scope: continue
		_entities.erase(key)
		for table: Dictionary in [_states, _originals, _enabled, _profiles, _original_enabled, _original_profiles, _removed, _discontinuities]: table.erase(key)
	return retired


func _select_controls(entity: SimulationEntity, tick: int, through: int, commit: Commit) -> SimulationEntity.ControlFrame:
	var latest: SimulationEntity.ControlFrame
	var ordered := true
	var previous := -1
	for frame: SimulationEntity.ControlFrame in entity.control_frames:
		if frame.sequence < previous: ordered = false
		previous = frame.sequence
		if frame.tick <= through and (latest == null or frame.sequence > latest.sequence):
			latest = frame
	if latest == null or latest.tick <= tick or entity.control_frames.size() < 2: return latest
	var schema := entity.model_kind.controls_schema
	var defaults := entity.binding._default_control_values
	if not SimulationCodec._matches_values(latest.value, defaults, schema): return latest
	# Visit newest sequences first. Sort a private view only on reordering
	# and only for an early release (at most 120 admitted samples).
	var frames := entity.control_frames
	if not ordered:
		frames = frames.duplicate()
		frames.sort_custom(func(a: SimulationEntity.ControlFrame, b: SimulationEntity.ControlFrame) -> bool:
			return a.sequence < b.sequence)
	var held := defaults
	if entity.controls != null and tick - entity.control_lease_tick < 8:
		held = SimulationCodec._field_values(entity.controls, schema)
	# A frame could win its own tick only if it precedes every higher
	# sequence's target. Even a release or repeated hold narrows this bound.
	var before := latest.tick
	for index: int in range(frames.size() - 1, -1, -1):
		var frame := frames[index]
		if frame.tick >= before: continue
		if frame.tick < tick: break
		before = frame.tick
		if frame.coalesced_hold or SimulationCodec._matches_values(frame.value, defaults, schema): continue
		if SimulationCodec._matches_values(frame.value, held, schema):
			commit.repeated_controls.append(frame)
			continue
		return frame
	return latest


func execute(entities: Dictionary[String, SimulationEntity], delta: float, tick: int, recovery_ticks := 0) -> Commit:
	var commit := Commit.new()
	commit.tick = tick + 1
	if _stopped or _active:
		commit.error = "SYNC_RETIRED"
		return commit
	var owner: RefCounted = _runtime._typed
	_active = true
	_tick = tick
	_delta = delta
	_error = ""
	_total_outputs = 0
	_states = {}
	_originals = {}
	_entities = entities.duplicate()
	_outputs = []
	_events = []
	_discontinuities = {}
	_removed = {}
	_enabled = {}
	_original_enabled = {}
	_profiles = {}
	_original_profiles = {}
	# Remote Controls describe held intent. During recovery, a different
	# Player can pace the world behind the last tick already due. Coalesce
	# through that tick, keeping genuinely future samples and Actions queued.
	var remote_through := tick + maxi(0, recovery_ticks - 1)
	var ordered := _entities.keys()
	ordered.sort()
	var reuse_q0 := true
	for key: String in ordered:
		# Canonical records stay private. Borrow them read-only until a model
		# callback needs its own working copy; never expose these originals.
		if not is_instance_valid(_entities[key].binding):
			_active = false
			commit.error = "SYNC_RETIRED"
			return commit
		_originals[key] = _entities[key].binding._state
		_states[key] = _originals[key]
		reuse_q0 = reuse_q0 and not _entities[key].model_kind.model.has_method("collision_enabled") \
			and _entities[key].model_kind.collision_profile_count == 0
	_project()
	_original_enabled = _enabled.duplicate()
	_original_profiles = _profiles.duplicate()
	var work_count := mini(MAX_EXTERNAL, _pending.size())
	var admitted: Array[Work] = []
	for index: int in work_count: admitted.append(_pending.pop_front())
	for key: String in ordered:
		var entity := _entities[key]
		var count := mini(8, entity.actions.size())
		for index: int in count:
			var action := entity.actions[index]
			if action.proposed_tick > tick: break
			var work := Work.new()
			work.kind = &"command"
			work.target = entity.reference.copy()
			work.source = entity.reference.copy()
			work.map_name = entity.map_name
			work.action = action
			work.value = action.value
			work.controller = entity.controller
			admitted.append(work)
	for work: Work in admitted:
		if not _error.is_empty() or _stopped: break
		var resolution := Resolution.new()
		resolution.work = work
		resolution.result = _apply(work, commit)
		commit.resolutions.append(resolution)
		if not _error.is_empty(): break
	# External commands see Q0. Every continuous callback sees the same Q1.
	# Empty ingress leaves Q1 identical to Q0. Keep every projection when a
	# model rule can run: its error/retirement checks remain at each boundary.
	if _error.is_empty() and (not admitted.is_empty() or not reuse_q0): _project()
	for key: String in ordered:
		if not _error.is_empty(): break
		var entity := _entities[key]
		if _removed.has(key) or entity.model_kind.policy.mode == SyncPolicy.Mode.SERVER_STATE:
			continue
		if entity.controller > 0 and not _runtime.can_simulate(entity.controller): continue
		var controls := entity.controls
		var through := remote_through if entity.controller > 1 else tick
		var latest := _select_controls(entity, tick, through, commit)
		if latest != null:
			controls = latest.value
			commit.controls[key] = latest
		var lease_tick := tick if latest != null else entity.control_lease_tick
		if entity.model_kind.controls_schema != null and (controls == null or tick - lease_tick >= 8):
			controls = entity.model_kind.controls_schema.record_script.new()
		elif recovery_ticks > 0 and entity.controller > 1 and controls != null and not commit.remote_intent:
			# Compare the selected record before handing a copy to game code.
			# One shared world step costs one interval even for several Players.
			commit.remote_intent = not SimulationCodec._matches_values(
				controls, entity.binding._default_control_values, entity.model_kind.controls_schema)
		var output_count := _outputs.size()
		var event_count := _events.size()
		var total_outputs := _total_outputs
		var previous_discontinuity: bool = _discontinuities.get(key, false)
		var staged := _states[key]
		entity.binding._restore_state(staged)
		var step := _step(entity, staged)
		_contact_invalid = false
		if not _begin_callback(): break
		var status: int = _runtime._dispatch_move_tick(entity.binding, delta,
			{}, tick, step, controls)
		var callback_failed := _guard != null and _guard.failed
		_end_callback()
		step._close()
		if _contact_invalid and not _stopped and ((_error.is_empty() and status == OK) \
				or (callback_failed and _error == "SYNC_MODEL_CALLBACK_FAILED")):
			_contact_invalid = false
			_error = ""
			_outputs.resize(output_count)
			_events.resize(event_count)
			_total_outputs = total_outputs
			if not previous_discontinuity: _discontinuities.erase(key)
			entity.binding._restore_state(staged)
			_states[key] = staged
			_log_contact_invalid_contained("simulate", key, tick, callback_failed)
			continue
		if status != OK: _fail("SYNC_MODEL_INVALID")
		var next: SimState = entity.binding._state
		if next == null: _fail("SYNC_STATE_INVALID")
		else: _states[key] = next
	var wave := 0
	while not _outputs.is_empty() and _error.is_empty():
		wave += 1
		if wave > MAX_WAVES:
			_fail("SYNC_OUTPUT_LIMIT")
			break
		var outputs := _outputs
		_outputs = []
		for work: Work in outputs:
			_apply(work, commit)
			if not _error.is_empty(): break
	# Map membership is still live until publication. A later operation or
	# derived despawn can have retired this exact Character in the meantime.
	if _error.is_empty() and not _removed.is_empty() and not commit.spawns.is_empty():
		for resolution: Resolution in commit.resolutions:
			var work := resolution.work
			if resolution.result.ok and work.visible_with != null and _removed.has(work.visible_with._key()):
				commit.spawns.erase(work)
				resolution.result = EntityResult.failed("SYNC_ENTITY_STALE", "Character retired in this tick", work.target)
	# Derived commands and continuous callbacks can change collision rules too.
	# Validate the final projection before fixing any outcome or publication.
	if _error.is_empty():
		_project()
		commit.collision_enabled = _enabled.duplicate()
		commit.collision_profiles = _profiles.duplicate()
		for work: Work in commit.spawns:
			if not _error.is_empty() or _stopped: break
			var kind := _catalog.for_scene(work.scene)
			commit.collision_enabled[work.target._key()] = _collision_enabled(kind, work.value as SimState)
			if kind.collision_profile_count > 0:
				commit.collision_profiles[work.target._key()] = _collision_profile(kind, work.value as SimState)
	if _error.is_empty() and not commit.spawns.is_empty():
		var prepared := false
		if _begin_callback():
			prepared = owner.prepare_spawns(commit.spawns, commit.tick)
			_end_callback()
		if not prepared: _fail("SYNC_SPAWN_FAILED")
	if not _error.is_empty():
		owner.discard_prepared()
		# Callback staging may have been installed into adapters. Restore the
		# complete saved S(t), then restore canonical collision before returning.
		for key: String in ordered:
			if not _stopped and _runtime._typed_entities.get(key) == _entities[key] \
				and is_instance_valid(_entities[key].binding) and _entities[key].binding._kind == _entities[key].model_kind \
				and _originals.has(key):
				_entities[key].binding._state = _originals[key]
		_states = _originals.duplicate()
		_enabled = _original_enabled.duplicate()
		_profiles = _original_profiles.duplicate()
		_project_without_callbacks()
		commit.error = _error
		commit.spawns.clear()
		commit.despawns.clear()
		for resolution: Resolution in commit.resolutions:
			resolution.result = EntityResult.failed(_error, "Staged tick aborted", resolution.work.target)
		# Work beyond the first error must also settle, rather than disappear.
		for index: int in range(commit.resolutions.size(), admitted.size()):
			var resolution := Resolution.new()
			resolution.work = admitted[index]
			resolution.result = EntityResult.failed(_error, "Staged tick aborted", admitted[index].target)
			commit.resolutions.append(resolution)
	else:
		for key: String in ordered:
			if not _removed.has(key): commit.states[key] = _states[key]
			_entities[key].binding._state = _originals[key]
		_collision.project(_originals, _original_enabled, _original_profiles)
		commit.events = _events
		commit.discontinuities = _discontinuities
		commit.ok = true
	_active = false
	return commit


var _originals: Dictionary[String, SimState] = {}
var _enabled: Dictionary[String, bool] = {}
var _original_enabled: Dictionary[String, bool] = {}
var _profiles: Dictionary[String, int] = {}
var _original_profiles: Dictionary[String, int] = {}


func _project() -> void:
	_enabled = {}
	_profiles = {}
	for key: String in _states:
		if _stopped: break
		var entity := _entities[key]
		_enabled[key] = _collision_enabled(entity.model_kind, _states[key]) and not _removed.has(key)
		if entity.model_kind.collision_profile_count > 0:
			_profiles[key] = _collision_profile(entity.model_kind, _states[key])
	if _error.is_empty(): _collision.project(_states, _enabled, _profiles)


func _collision_enabled(kind: SimulationKind, state: SimState) -> bool:
	if not kind.model.has_method("collision_enabled"): return true
	var isolated := SimulationCodec.copy_record(state, kind.state_schema, false) as SimState
	if isolated == null:
		_fail("SYNC_MODEL_INVALID")
		return true
	# Compare detached native values, as collision_profile does. This callback
	# runs for every collider in every prediction projection; no wire payload
	# is sent here. The checked copy already establishes schema/size validity.
	# Native fields are immutable values, and this SDK-owned input is never
	# lent to the selector. Keep its reference as the read-only comparison;
	# the selector still receives its own fully validated detached State.
	var native := kind.state_schema._native_layout_bounded and kind.state_schema._accessors != null
	var before: Array = [] if native else SimulationCodec._field_values(isolated, kind.state_schema)
	if not _begin_callback(): return true
	var result: Variant = kind.model.call("collision_enabled", isolated)
	_end_callback()
	if not result is bool or not (kind.state_schema._accessors.same(isolated, state) if native \
		else SimulationCodec._matches_values(isolated, before, kind.state_schema)):
		_fail("SYNC_MODEL_INVALID")
	# A failed projection never silently disables the existing blocker.
	return result if result is bool and _error.is_empty() else true


func _collision_profile(kind: SimulationKind, state: SimState) -> int:
	if kind.collision_profile_count == 0: return 0
	var isolated := SimulationCodec.copy_record(state, kind.state_schema, false) as SimState
	if isolated == null:
		_fail("SYNC_MODEL_INVALID")
		return 0
	# Native fields are immutable values, and this SDK-owned input is never
	# lent to the selector. Keep its reference as the read-only comparison;
	# the selector still receives its own fully validated detached State.
	var native := kind.state_schema._native_layout_bounded and kind.state_schema._accessors != null
	var before: Array = [] if native else SimulationCodec._field_values(isolated, kind.state_schema)
	if not _begin_callback(): return 0
	var result: Variant = kind.model.call("collision_profile", isolated)
	_end_callback()
	if not result is int or result < 0 or result >= kind.collision_profile_count \
			or not (kind.state_schema._accessors.same(isolated, state) if native \
		else SimulationCodec._matches_values(isolated, before, kind.state_schema)):
		_fail("SYNC_MODEL_INVALID")
	return result if result is int and _error.is_empty() else 0


func project_current(entities: Dictionary[String, SimulationEntity]) -> Error:
	var states: Dictionary[String, SimState] = {}
	for key: String in entities: states[key] = entities[key].binding._state
	return project_states(entities, states)


func project_states(entities: Dictionary[String, SimulationEntity], states: Dictionary[String, SimState]) -> Error:
	if _stopped or _active: return ERR_UNAVAILABLE
	_error = ""
	var enabled: Dictionary[String, bool] = {}
	var profiles: Dictionary[String, int] = {}
	for key: String in states:
		var kind := entities[key].model_kind
		enabled[key] = _collision_enabled(kind, states[key])
		if kind.collision_profile_count > 0: profiles[key] = _collision_profile(kind, states[key])
		if _stopped or not _error.is_empty(): return ERR_UNAVAILABLE if _stopped else ERR_INVALID_DATA
	_collision.project(states, enabled, profiles)
	return OK


func project_entity_current(entity: SimulationEntity, state: SimState = null) -> Error:
	if _stopped or _active: return ERR_UNAVAILABLE
	_error = ""
	if state == null: state = entity.binding._state
	var enabled := _collision_enabled(entity.model_kind, state)
	var profile := _collision_profile(entity.model_kind, state)
	if _stopped or not _error.is_empty(): return ERR_UNAVAILABLE if _stopped else ERR_INVALID_DATA
	_collision.project_one(entity.reference._key(), state, enabled, profile)
	return OK


func _project_without_callbacks() -> void:
	if _stopped: return
	_collision.project(_states, _enabled, _profiles)


func _apply(work: Work, commit: Commit) -> EntityResult:
	if work.kind == &"spawn":
		var host: RefCounted = _runtime.map_host(work.map_name)
		if host == null or host.closing:
			return EntityResult.failed("SYNC_MAP_UNAVAILABLE", "Target map retired before commit", work.target)
		if work.visible_with != null:
			var anchor_key := work.visible_with._key()
			var anchor := _entities.get(anchor_key) as SimulationEntity
			if anchor == null or anchor.map_name != work.map_name or _removed.has(anchor_key) \
					or not host.relation.has_character(work.visible_with, anchor.controller):
				return EntityResult.failed("SYNC_ENTITY_STALE", "Expected a live same-map Character", work.target)
		commit.spawns.append(work)
		return EntityResult.applied(work.target, _tick + 1)
	var key := work.target._key() if work.target != null else ""
	var entity: SimulationEntity = _entities.get(key)
	if entity == null or _removed.has(key):
		return EntityResult.failed("SYNC_ENTITY_STALE", "Target no longer exists", work.target)
	if work.source != null:
		var origin: SimulationEntity = _entities.get(work.source._key())
		if origin == null or origin.map_name != entity.map_name:
			return EntityResult.failed("SYNC_COMMAND_DENIED", "Target is outside the source scope", work.target)
	if work.action != null and (entity.controller != work.controller or not _runtime.can_simulate(work.controller)):
		return EntityResult.failed("SYNC_ACTION_REJECTED", "Controller is no longer eligible", work.target)
	if work.kind == &"despawn":
		_removed[key] = true
		commit.despawns.append(work.target.copy())
		return EntityResult.applied(work.target, _tick + 1)
	if work.action != null and _tick - work.action.admitted_tick >= 30:
		return EntityResult.failed("SYNC_ACTION_EXPIRED", "Action expired", work.target)
	var schema := entity.model_kind.command_schema(work.value as SimCommand)
	if schema == null or not entity.model_kind.model.has_method("apply_command"):
		return EntityResult.failed("SYNC_COMMAND_UNSUPPORTED", "Target does not accept this command", work.target)
	var staged := SimulationCodec.copy_record(_states[key], entity.model_kind.state_schema, false) as SimState
	var payload := SimulationCodec.copy_record(work.value, schema, false) as SimCommand
	if staged == null or payload == null:
		_fail("SYNC_MODEL_INVALID")
		return EntityResult.failed(_error, "Invalid model output", work.target)
	var original_payload := SimulationCodec._field_values(payload, schema)
	var output_count := _outputs.size()
	var event_count := _events.size()
	var total_outputs := _total_outputs
	var previous_discontinuity: bool = _discontinuities.get(key, false)
	var step := _step(entity, staged)
	_history_error = ""
	_contact_invalid = false
	step._history_factory = _history_context.bind(work.action, entity)
	if not _begin_callback(): return EntityResult.failed(_error, "Simulation owner retired", work.target)
	var status: Variant = entity.model_kind.model.call("apply_command", staged, payload, step)
	var callback_failed := _guard != null and _guard.failed
	_end_callback()
	step._close()
	var payload_mutated: bool = payload.get_script() != schema.record_script \
		or not SimulationCodec._matches_values(payload, original_payload, schema)
	if payload_mutated:
		if _error.is_empty() or _error == "SYNC_MODEL_CALLBACK_FAILED":
			_error = "SYNC_COMMAND_MUTATED"
	if _contact_invalid and not payload_mutated and not _stopped and (_error.is_empty() \
			or (callback_failed and _error == "SYNC_MODEL_CALLBACK_FAILED")):
		_contact_invalid = false
		_error = ""
		_outputs.resize(output_count)
		_events.resize(event_count)
		_total_outputs = total_outputs
		if not previous_discontinuity: _discontinuities.erase(key)
		_log_contact_invalid_contained("apply_command", key, _tick, callback_failed)
		return EntityResult.failed("SYNC_PHYSICS_CONTACT_INVALID", "Physics contact could not be verified", work.target)
	if not _error.is_empty(): return EntityResult.failed(_error, "Model callback failed", work.target)
	if not status is int:
		_fail("SYNC_MODEL_INVALID")
		status = ERR_INVALID_DATA
	if status != OK or not _history_error.is_empty():
		_outputs.resize(output_count)
		_events.resize(event_count)
		if not previous_discontinuity: _discontinuities.erase(key)
		return EntityResult.failed(_history_error if not _history_error.is_empty() else "SYNC_COMMAND_REJECTED",
			"Historical query refused" if not _history_error.is_empty() else "Command rejected by target", work.target)
	if SimulationCodec.validate(staged, entity.model_kind.state_schema, false) != OK:
		_fail("SYNC_STATE_INVALID")
		return EntityResult.failed(_error, "Command produced invalid state", work.target)
	_states[key] = SimulationCodec.copy_record(staged, entity.model_kind.state_schema, false) as SimState
	return EntityResult.applied(work.target, _tick + 1)


func _step(entity: SimulationEntity, staged: SimState) -> SimulationStep:
	var step := SimulationStep.new()
	step._tick = _tick
	step._delta = _delta
	step._authority = true
	step._entity = entity.reference
	step._physics_factory = _collision.deferred_context(entity, staged, _physics_failed, _tick, _delta)
	step._output = _stage_output.bind(entity, staged)
	return step


func _history_context(action: SimulationEntity.Action, entity: SimulationEntity) -> SimulationHistory:
	if history != null: return history.context(action, entity, _tick, _history_refused)
	var result := SimulationHistory.new()
	result._unavailable_code = "SYNC_HISTORY_DISABLED" if action != null else "SYNC_HISTORY_ACTION_REQUIRED"
	result._failed = _history_refused
	return result


func _history_refused(reason: String) -> void:
	if _history_error.is_empty(): _history_error = reason


func _has_pending_discontinuity(key: String) -> bool:
	return _discontinuities.has(key)


func _stage_output(kind: StringName, target: Variant, value: RefCounted,
		source: SimulationEntity, staged: SimState) -> Error:
	if not _active or _stopped: return ERR_UNAVAILABLE
	_total_outputs += 1
	if _total_outputs > MAX_OUTPUTS:
		_fail("SYNC_OUTPUT_LIMIT")
		return ERR_OUT_OF_MEMORY
	if kind == &"discontinuity":
		_discontinuities[source.reference._key()] = true
		return OK
	if kind == &"event":
		var schema := source.model_kind.event_schema(value as SimEvent)
		var payload := SimulationCodec.copy_record(value, schema, false) as SimEvent
		if payload == null:
			_fail("SYNC_EVENT_INVALID")
			return ERR_INVALID_DATA
		var event := Event.new()
		event.value = payload
		event.schema = schema
		event.source_kind = source.model_kind.kind_id
		event.map_name = source.map_name
		event.anchor = source.position_3d(staged)
		payload._stamp("%s:%d:%d" % [source.reference._key(), _tick + 1, _total_outputs], _tick + 1, source.reference)
		_events.append(event)
		return OK
	var work := Work.new()
	work.kind = kind
	work.source = source.reference.copy()
	work.map_name = source.map_name
	if kind == &"spawn":
		var descriptor := _catalog.for_scene(target as PackedScene)
		if descriptor == null or descriptor.policy.mode == SyncPolicy.Mode.PLAYER_MOTION:
			_fail("SYNC_ENTITY_KIND_INVALID")
			return ERR_INVALID_DATA
		work.scene = target
		work.value = SimulationCodec.copy_record(value, descriptor.state_schema, false)
		work.target = _runtime._reserve_entity_ref(source.map_name)
		if work.value == null or work.target == null:
			_fail("SYNC_STATE_INVALID")
			return ERR_INVALID_DATA
	else:
		if not target is EntityRef or not target._valid():
			_fail("SYNC_ENTITY_INVALID")
			return ERR_INVALID_PARAMETER
		work.target = target.copy()
		if kind == &"command":
			var schema := _catalog.command_schema(value as SimCommand)
			work.value = SimulationCodec.copy_record(value, schema, false)
			if work.value == null:
				_fail("SYNC_COMMAND_INVALID")
				return ERR_INVALID_DATA
	_outputs.append(work)
	return OK


func _begin_callback() -> bool:
	if _stopped or _guard == null or not _error.is_empty():
		_fail("SYNC_RETIRED")
		return false
	_guard.failed = false
	_guard.detail = ""
	_guard.active = true
	return true


func _end_callback() -> void:
	if _guard == null or _stopped:
		_fail("SYNC_RETIRED")
		return
	_guard.active = false
	if _guard.failed: _fail("SYNC_MODEL_CALLBACK_FAILED")


func _physics_failed(reason: String) -> void:
	if reason == "SYNC_PHYSICS_CONTACT_INVALID":
		_contact_invalid = true
		return
	_fail(reason)


func _log_contact_invalid_contained(phase: String, key: String, tick: int, callback_failed: bool) -> void:
	var now := Time.get_ticks_msec()
	var last: int = int(_contact_invalid_log_times.get(phase, -1))
	if _contact_invalid_log_total >= _CONTACT_INVALID_LOG_BURST and last >= 0 \
			and now - last < _CONTACT_INVALID_LOG_INTERVAL_MSEC:
		_contact_invalid_suppressed[phase] = int(_contact_invalid_suppressed.get(phase, 0)) + 1
		return
	var suppressed: int = int(_contact_invalid_suppressed.get(phase, 0))
	_contact_invalid_suppressed[phase] = 0
	_contact_invalid_log_times[phase] = now
	_contact_invalid_log_total += 1
	GameWaveLog.event(GameWaveLog.Level.WARN, "move_sync", {
		"event": "sync_physics_contact_invalid_contained",
		"role": "server",
		"phase": phase,
		"entity": key,
		"tick": tick,
		"callback_failed": callback_failed,
		"suppressed": suppressed,
	})


func _fail(reason: String) -> void:
	if _error.is_empty(): _error = reason
