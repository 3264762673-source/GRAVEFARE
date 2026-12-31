extends RefCounted
## Typed binding collaborator of MoveSyncRuntime. The runtime remains the sole
## owner of entities, admission, maps and lifetime. Existing snapshot and
## rollback drivers call this collaborator; it never creates a second loop.
const MobileRate := preload("mobile_observer_rate.gd")
const Config := preload("move_sync_config.gd")
const Relation := preload("move_sync_aoi_relation.gd")
const Channel := preload("move_sync_typed_channel.gd")
const Transaction := preload("move_sync_transaction.gd")
const RemoteGrid := preload("../simulation/schema/simulation_remote_grid.gd")
const CallbackGuard := preload("../simulation/simulation_callback_guard.gd")
const Collision := preload("../simulation/simulation_collision.gd")
const Buffer := preload("../interpolation/snapshot_interpolation/snapshot_buffer.gd")
const Clock := preload("../interpolation/snapshot_interpolation/presentation_clock.gd")
const OwnerGuard := preload("owner_prediction_guard.gd")
const MAX_CURSOR := 9007199254740991
const CHARACTER_REPAIR_INTERVAL_MS := 500
const REMOTE_CHARACTER_BIRTH_REPLAY_MS := 1000
const REMOTE_CHARACTER_BIRTH_FALLBACK_MS := 1500
const CollisionHistory := preload("../simulation/simulation_collision_history.gd")
const AuthorityHistory := preload("../simulation/authority_history.gd")
const _NO_MOTION_FIELDS: Array[StringName] = []

class CallbackResult extends RefCounted:
	var valid := false
	var error: Error = ERR_INVALID_DATA

## Internal presentation state; only legacy delivery needs an entity nonce.
class View extends RefCounted:
	var nonce: String = ""
	var period: int = -1
	var sequence: int = 0
	var tick: int = -1
	# Exact discrete endpoint last displayed, independent of expired replay.
	var presented_tick: int = -1
	var state: SimState
	var control_ack: int = 0
	var action_ack: int = 0
	var baseline: bool = false
	var owner_history_expired := false
	var announced: bool = false
	var reset_prediction: bool = false
	var guard: OwnerGuard
	var progress_ms := 0
	# Entry/reset is fenced at its first baseline, not every later position.
	var prediction_fence_tick: int = -1
	var buffer: RefCounted
	func _init(legacy: bool = true) -> void:
		if legacy: nonce = Crypto.new().generate_random_bytes(16).hex_encode()

	# An announced owner still has its installed State while replay is frozen.
	# Only the same visibility period can use it for the lifecycle frontier.
	func lifecycle_installed(expected_period: int) -> bool:
		if baseline: return period >= expected_period
		return owner_history_expired and announced and tick >= 0 and period == expected_period

## Internal per-observer recovery and publication cursors.
class Recovery extends RefCounted:
	var period: int
	var minimum_tick: int
	var last_sent_tick := -1000
	var birth_requested_ms := -1
	# One native replay per pending visibility period. State/installation repair
	# retains ownership after that attempt, including across duplicate requests.
	var birth_replay_ms := -1
	var birth_replaying := false
	var character_repair_ms := -1

## Internal coalesced application result; the channel owns transport ACK/retry.
class StateInstallation extends RefCounted:
	var period: int
	var tick: int

# Internal bounded decoded State retained only across a permission assembly.
class DeferredState extends RefCounted:
	var packet: Dictionary
	var bytes: int
	var expires_ms: int

# Internal input feedback captured with its original observer and entity identity.
class InputTiming extends RefCounted:
	var entity: SimulationEntity
	var observer: StateObserver
	var sequence: int
	var proposed: int
	var authority: int
	var outcome: int

class StateObserver extends RefCounted:
	var mobile_rate: MobileRate.Lease
	var nonce: String
	var recipient: String
	var map_epoch: int
	var visit: int
	var known_periods: Dictionary[String, int] = {}
	var pending: Dictionary[String, Recovery] = {}
	var recovery_cursor := 0

class PublishedLifecycle extends RefCounted:
	var periods: Dictionary[String, int] = {}
	var visible_keys: Array[String] = []
	var revision: int = 0
	var relation_token: RefCounted
	var map_name: String
	var map_epoch: int
	var visit: int
	var recipient: String
	var collision_ready: bool
	# Frozen native-reliable metadata, replayed only within this publication scope.
	var wire_parts: Array[Dictionary] = []
	var replay_part: int = -1
	var restart_from_revision: int = -1
	var restart_view: String
	var replay_after_ms: int = 0
	# A current snapshot cannot replace unobserved permission retirements.
	var replay_floor_revision: int = 0
	# Ordered subset of this exact recipient's advertised inventory. No new
	# births, visibility changes or repeated despawns can grow it past periods.
	var pending_destructions: Dictionary[String, bool] = {}

class Lifecycle extends RefCounted:
	var kinds: Dictionary[String, String] = {}
	# First inventory still owed a baseline for each missing entity. A
	# coalesced intermediate fence needs no other retained metadata.
	var missing_from: Dictionary[String, int] = {}
	var state_tick := -1
	var revision: int = 0
	var tick: int
	var map_epoch: int
	var visit: int
	var visible: Dictionary[String, int] = {}
	var retired: Array[String] = []
	var collision_ready: bool
	var parts: int
	var next_part: int = 0

class PendingEvent extends RefCounted:
	var value: SimEvent
	var schema: SimulationSchema
	var map_epoch: int
	var expires: int
	var recipient: String
	var ordinal: int
	var visit: int

class EventDelivery extends RefCounted:
	var wire: Dictionary
	var anchor: Vector2
	var received := false
	var retired := false
	var retirement_queued := false
	var retirement_received := false

var catalog: SimulationCatalog
var player_kind: SimulationKind
var channel: Channel
var collision := Collision.new()
var transaction := Transaction.new()
var _runtime: Node
var _stopped := false
var _authority := false
var _mobile_mode := Config.MobileUpdateMode.FULL
var _mobile_sampler: MobileRate
var _authority_tick := -1
var _last_observed_state_tick := -1
var _control_sequence := 0
var _action_sequence := 0
var _local_controls: SimInput
var _local_actions: Array[SimulationEntity.Action] = []
var _action_observations: Dictionary[int, SimulationEntity.Action] = {}
var _views: Dictionary[String, View] = {}
var _state_observers: Dictionary[int, StateObserver] = {}
const DEFERRED_STATE_RECORDS := 64
const DEFERRED_STATE_BYTES := 262144
const DEFERRED_STATE_TTL_MS := 1500
const DEFERRED_STATE_DRAIN := 32
var _deferred_states: Dictionary[String, DeferredState] = {}
var _deferred_state_bytes := 0
var _draining_states := false
var _state_nonce := ""
var _state_installations: Dictionary[String, StateInstallation] = {}
var _state_installation_order: Array[String] = []
var _state_request_pending := false
var _state_recovering: Dictionary[String, Recovery] = {}
var _state_set_manifest: Lifecycle
var _sent_views: Dictionary[int, Dictionary] = {}
var _view_nonces: Dictionary[int, Dictionary] = {}
var _buffer: RefCounted
var _clock := Clock.new()
var _last_process_usec := 0
var _pending_events: Array[PendingEvent] = []
var _received_events: Dictionary[String, int] = {}
var _retired_events: Dictionary[String, int] = {}
var _last_action_resend_tick := -1
var _action_results: Dictionary[String, Dictionary] = {}
var _event_outbox: Dictionary[int, Array] = {}
var _prediction: RefCounted
var _guard_distance := 0.0
var _guard_seconds := 0.0
var _dual_stall_seconds := 0.0
var _correction_distances := Vector3.ZERO
var _turn_stop_smoothing := false
var _lifecycle_pending: Array[Lifecycle] = []
var _lifecycle_assembly: Lifecycle
var _lifecycle_applied: Lifecycle
var _lifecycle_tick := -1
var _lifecycle_revision := 0
var _lifecycle_recovery_started_ms := -1
var _lifecycle_recovery_polled_ms := 0
var _lifecycle_recovery_elapsed_ms := 0
var _lifecycle_recovery_target_revision := 0
var _lifecycle_transport_paused := false
var _lifecycle_transport_pause_ms := 0
var _lifecycle_resume_credits: Dictionary[int, int] = {}
var _lifecycle_timeout_emitted := false
var _state_reject_counts: Dictionary[String, int] = {}
# Ordered service millisecond -> highest new target first seen then. At most
# one entry per millisecond of the finite recovery window, even under churn.
var _lifecycle_deadlines: Dictionary[int, int] = {}
var _lifecycle_request_sent_ms := -1000
var _published_lifecycles: Dictionary[int, PublishedLifecycle] = {}
var _collision_ready := false
var _retired_entities: Dictionary[String, int] = {}
var _prepared_nodes: Dictionary[String, Node] = {}
var _committing := false
var _notifications: Array[Callable] = []
var _staging_spawns := false
var _prediction_guard: CallbackGuard
var _clock_recovery := preload("move_sync_clock_recovery.gd").new()
var _historical_projection := false
var _input_progress_ms := 0
var _input_first_send_ms := 0
var _input_last_sent_sequence := 0
var _input_last_send_error: Error = OK
var _input_reject_warning_ms: Dictionary[String, int] = {}
## Server: newest input arrival per controlled entity, reported to its controller every
## INPUT_TIMING_TICKS: [sequence, proposed tick, server tick, outcome]. The report rides
## in the recipient header of the first regular State set of that tick; only a sample
## without such a carrier (no regular batch, publication not current, or a tick that
## ends before publication) is sent as a standalone unreliable `input_timing`.
var _input_timing: Dictionary[String, InputTiming] = {}
var _input_timing_due := false
var _input_timing_carried := 0
var _input_timing_fallbacks := 0
const INPUT_TIMING_TICKS := 3
## Header room for one carried sample beyond the entity key: five integers, field
## names and Variant dictionary/string headers.
const INPUT_TIMING_HEADER_BYTES := 192
enum InputOutcome { ACCEPTED, CLOCK_AHEAD, CLOCK_BEHIND, QUEUE_FULL }
var _retiring_maps: Dictionary[String, bool] = {}
var _authority_history: AuthorityHistory
var _prediction_query_status: Error = OK
var _prediction_query_state: SimState
var _prediction_needs_full_mask := false
var _prediction_projected_peers := false
var _prediction_prepared_exclusions := 0
var _prediction_projection_prepared := false
var _prediction_waiting_collision := false
var _prediction_collision_used := false
var _prediction_missing_collision_key := ""
var _prediction_contact_invalid := false
const _PREDICTION_CONTACT_LOG_INTERVAL_MSEC := 5000
const _PREDICTION_CONTACT_LOG_BURST := 5
static var _prediction_contact_log_times: Dictionary[String, int] = {}
static var _prediction_contact_suppressed: Dictionary[String, int] = {}
static var _prediction_contact_log_total := 0


static func declared(scene: PackedScene) -> bool:
	return scene != null and (not SimulationCatalogBuilder._binding_nodes(scene.get_state()).is_empty()
		or SimulationCatalogBuilder._has_inherited_binding(scene.get_state()))


func configure(runtime: Node, scene: PackedScene) -> Error:
	_runtime = runtime
	if not ResourceLoader.exists(SimulationCatalog.PATH):
		push_error("[move_sync] Typed simulation catalog missing. Open the project with the SDK editor plugin or run simulation/editor/generate_catalog.gd.")
		return ERR_FILE_NOT_FOUND
	catalog = SimulationCatalog.load_packaged()
	if catalog == null or not catalog.valid or catalog.protocol_version != SimulationCatalog.PROTOCOL_VERSION:
		return ERR_INVALID_DATA
	player_kind = catalog.for_scene(scene)
	if player_kind == null or not player_kind.valid or player_kind.policy.mode != SyncPolicy.Mode.PLAYER_MOTION:
		return ERR_INVALID_DATA
	return OK


func start() -> Error:
	_authority = _runtime.multiplayer.is_server()
	if not _authority:
		var distance: Variant = _runtime.session_options.get("prediction_guard_distance", 0.0)
		if not (distance is int or distance is float) or not is_finite(float(distance)) or float(distance) < 0.0:
			return ERR_INVALID_PARAMETER
		_guard_distance = float(distance)
		var seconds: Variant = _runtime.session_options.get("prediction_guard_seconds", 0.0)
		var dual_seconds: Variant = _runtime.session_options.get("prediction_dual_stall_seconds", 0.0)
		var bands: Variant = _runtime.session_options.get("prediction_correction_distances", Vector3.ZERO)
		var durations := preload("owner_prediction_history.gd")
		if not durations.valid(seconds) or not durations.valid(dual_seconds) or not OwnerGuard.valid_bands(bands):
			return ERR_INVALID_PARAMETER
		var smooth: Variant = _runtime.session_options.get("prediction_turn_stop_smoothing", false)
		if not OwnerGuard.valid_turn_stop_smoothing(smooth, bands):
			return ERR_INVALID_PARAMETER
		_turn_stop_smoothing = smooth
		_guard_seconds = float(seconds)
		_dual_stall_seconds = float(dual_seconds)
		_correction_distances = bands
		var history: Variant = _runtime.session_options.get("prediction_history_seconds", 0.0)
		if not preload("owner_prediction_history.gd").valid(history): return ERR_INVALID_PARAMETER
		_clock_recovery._owner_history.configure(float(history))
	var clock_error: Error = _clock_recovery.start(_runtime.get_tree())
	if clock_error != OK: return clock_error
	# Typed clients steer by the server's input arrival feedback, not by state age.
	_clock_recovery.input_feedback = true
	_clock_recovery.adaptive_input_lead = not _authority and ProjectSettings.get_setting(
		Config.ADAPTIVE_INPUT_LEAD_SETTING, false) == true
	var policy: Variant = _runtime.session_options.get("lag_compensation")
	if policy != null:
		if not policy is LagCompensationPolicy or not policy.is_valid(float(NetworkTime.tickrate)) \
				or not _runtime.multiplayer.is_server(): return ERR_INVALID_PARAMETER
	channel = Channel.new()
	channel.name = "TypedChannel"
	_runtime.add_child(channel)
	var error: int = channel.setup(_runtime, catalog)
	if error != OK: return error
	collision.catalog = catalog
	transaction.setup(_runtime, catalog, collision)
	if policy != null:
		_authority_history = AuthorityHistory.new()
		error = _authority_history.setup(_runtime, collision, policy, float(NetworkTime.tickrate),
			_owner_current, transaction._project_without_callbacks, transaction._has_pending_discontinuity)
		if error != OK: return error
		transaction.history = _authority_history
	if _runtime.persistence != null:
		_runtime.persistence.checkpoint_codec = preload("../simulation/schema/simulation_checkpoint_codec.gd").new(player_kind)
	_buffer = _runtime._snapshot._buffer
	_clock = _runtime._snapshot._presentation_clock
	_mobile_mode = Config.mobile_update_mode(NetworkTime.tickrate)
	_configure_mobile_sampler(MobileRate.mobile())
	_last_process_usec = Time.get_ticks_usec()
	return OK


func _configure_mobile_sampler(mobile: bool) -> void:
	_mobile_sampler = null
	if mobile and not _authority and _mobile_mode != Config.MobileUpdateMode.FULL \
			and _buffer.min_delay_ticks >= MobileRate.LOW:
		_mobile_sampler = MobileRate.new(_mobile_mode != Config.MobileUpdateMode.AUTO)


func stop(retain_replication := false) -> void:
	if _stopped: return
	_stopped = true
	_clock_recovery.stop()
	_prediction_query_state = null
	_prediction_waiting_collision = false
	if _authority_history != null: _authority_history.stop()
	_authority_history = null
	transaction.history = null
	transaction.stop()
	if _prediction_guard != null:
		OS.remove_logger(_prediction_guard)
		_prediction_guard = null
	if _prediction != null:
		_prediction.clear()
		_prediction = null
	for node: Node in _prepared_nodes.values():
		if is_instance_valid(node): node.free()
	_prepared_nodes.clear()
	if is_instance_valid(channel):
		channel.stop()
		if not retain_replication: channel.queue_free()
	collision.clear()
	_local_actions.clear()
	_action_observations.clear()
	_local_controls = null
	_notifications.clear()
	_pending_events.clear()
	_received_events.clear()
	_retired_events.clear()
	_views.clear()
	_state_observers.clear()
	_deferred_states.clear()
	_deferred_state_bytes = 0
	_input_timing.clear()
	_state_nonce = ""
	_state_request_pending = false
	_state_recovering.clear()
	_state_installations.clear()
	_state_installation_order.clear()
	_state_set_manifest = null
	_sent_views.clear()
	_published_lifecycles.clear()
	_view_nonces.clear()
	_lifecycle_pending.clear()
	_lifecycle_assembly = null
	_lifecycle_applied = null
	_collision_ready = false
	_lifecycle_tick = -1
	_lifecycle_revision = 0
	_lifecycle_recovery_started_ms = -1
	_lifecycle_recovery_polled_ms = 0
	_lifecycle_recovery_elapsed_ms = 0
	_lifecycle_transport_paused = false
	_lifecycle_transport_pause_ms = 0
	_lifecycle_resume_credits.clear()
	_lifecycle_timeout_emitted = false
	_state_reject_counts.clear()
	_lifecycle_deadlines.clear()
	_lifecycle_recovery_target_revision = 0
	_lifecycle_request_sent_ms = -1000
	_retired_entities.clear()
	_action_results.clear()
	_input_reject_warning_ms.clear()
	_event_outbox.clear()
	if _buffer != null: _buffer.clear()
	var retired: Array = _runtime._typed_entities.values()
	var final_states: Array[SimState] = []
	for entity: SimulationEntity in retired:
		final_states.append(entity.detached_state() if _authority else null)
	_runtime._typed_entities.clear()
	for entity: SimulationEntity in retired:
		_detach_visibility(entity)
		if is_instance_valid(entity.binding): entity.binding._retire()
		# Native spawn records must survive until the old peer is retired. The
		# owning MapHost frees these inert replicas during final runtime cleanup.
		if not retain_replication and entity.controller == 0 and is_instance_valid(entity.node): entity.node.queue_free()
	# Revoke the entire batch before a listener can close or replace its owner.
	for index in retired.size():
		var entity: SimulationEntity = retired[index]
		if is_instance_valid(entity.binding):
			if _authority:
				entity.binding.state_retired.emit(entity.reference.copy(), final_states[index], EntitySync.RemovalReason.RETIRED)
		if is_instance_valid(entity.binding):
			entity.binding.removed.emit(entity.reference.copy(), EntitySync.RemovalReason.RETIRED)


func authority_tick() -> int:
	return _authority_tick


func reserve(map_name: String) -> EntityRef:
	var epoch: int = _runtime.map_epoch(map_name)
	if _stopped or epoch <= 0 or channel == null: return null
	var identity: int = _runtime._reserve_entity_number()
	return EntityRef._create(channel.scope(), channel.scope(), "%s:%d" % [map_name, epoch], identity, identity)


func make(payload: Dictionary) -> Node:
	if payload.get("v") != 3 or not payload.get("kind") is String or not payload.get("map") is String \
			or not payload.get("ref") is Dictionary or not payload.get("state") is Dictionary \
			or not payload.get("controller") is int or not payload.get("tick") is int:
		return null
	var reference := EntityRef._from_wire(payload.ref)
	var kind := catalog.for_id(payload.kind)
	if reference == null or kind == null or payload.get("catalog") != catalog.fingerprint \
			or not reference._to_wire().runtime == channel.scope(): return null
	if _prepared_nodes.has(reference._key()):
		var prepared := _prepared_nodes[reference._key()]
		_prepared_nodes.erase(reference._key())
		return prepared
	var state := SimulationCodec.decode(payload.state, kind.state_schema, false) as SimState
	if state == null: return null
	var node := kind.scene.instantiate()
	var binding := EntitySync.find_on(node)
	if binding == null or binding._bind_kind(kind) != OK or binding._restore_state(state) != OK:
		node.free()
		return null
	binding._bind(reference, kind.state_schema)
	node.name = "e_%d_%d" % [reference.id, reference.generation]
	node.set_meta(&"_gamewave_typed_payload", payload.duplicate(true))
	node.set_meta(_runtime.ENTITY_PEER_META, payload.controller)
	node.set_meta(_runtime.ENTITY_GENERATION_META, reference.generation)
	node.set_meta(_runtime.ENTITY_SPAWN_TICK_META, payload.tick)
	node.set_meta(_runtime.ENTITY_MAP_META, payload.map)
	node.set_meta(&"_gamewave_move_sync_map_epoch", payload.get("map_epoch", 0))
	var visibility := MultiplayerSynchronizer.new()
	visibility.name = _runtime.VISIBILITY_NODE
	visibility.root_path = ^".."
	visibility.public_visibility = false
	# The canonical relation already emits every changed pair, including own
	# period-zero entries. Avoid a second per-frame all-peer filter traversal.
	visibility.visibility_update_mode = MultiplayerSynchronizer.VISIBILITY_PROCESS_NONE
	visibility.replication_config = SceneReplicationConfig.new()
	node.add_child(visibility)
	return node


func install(node: Node) -> void:
	var entity := _make_record(node)
	if entity == null: return
	if collision.attach(entity) != OK:
		node.queue_free()
		_runtime._typed_fail("SYNC_MODEL_INVALID", "Entity collision configuration differs from its registered contract")
		return
	if _register_record(entity): _present_installed(entity)


func _make_record(node: Node) -> SimulationEntity:
	var payload: Dictionary = node.get_meta(&"_gamewave_typed_payload", {})
	var binding := EntitySync.find_on(node)
	if binding == null or binding.reference == null: return null
	var key := binding.reference._key()
	if _runtime._typed_entities.has(key): return null
	var entity: SimulationEntity = _runtime._new_entity_record()
	entity.reference = binding.reference
	entity.model_kind = catalog.for_id(payload.kind)
	entity.map_name = payload.map
	entity.controller = payload.controller
	entity.node = node
	entity.binding = binding
	entity.spawn_tick = payload.tick
	if entity.model_kind.controls_schema != null:
		entity.controls = entity.model_kind.controls_schema.record_script.new()
	return entity


# Registration fixes the result. Presentation can invoke game code and must
# wait until all operation receipts in the batch are immutable.
func _register_record(entity: SimulationEntity, visible_with: EntityRef = null) -> bool:
	var key := entity.reference._key()
	if _runtime.multiplayer.is_server():
		var position := entity.position_3d()
		var relation: RefCounted = _runtime.map_relation(entity.map_name)
		if relation == null or not relation.add_subject(entity.reference, Vector2(position.x, position.z),
				entity.controller, visible_with):
			collision.detach(entity)
			entity.binding._retire()
			entity.node.queue_free()
			return false
	_runtime._typed_entities[key] = entity
	_retired_entities.erase(key)
	if entity.controller > 0:
		entity.peer_id = entity.controller
		entity.generation = entity.reference.generation
		_runtime._entities[entity.controller] = entity
		if entity.controller == _runtime.multiplayer.get_unique_id():
			_runtime.mine = entity.node
			_clock_recovery.controlled_entity_changed(key)
			entity.period = 0
			_local_controls = null
			_local_actions.clear()
			_action_observations.clear()
			_control_sequence = 0
			_input_progress_ms = 0
			_input_first_send_ms = 0
			_input_last_sent_sequence = 0
			_input_last_send_error = OK
			_action_sequence = 0
	return true


func _present_installed(entity: SimulationEntity) -> void:
	var node := entity.node
	if _runtime.multiplayer.is_server():
		entity.binding._present(entity.state)
		if not _entity_current(entity): return
		if entity.controller > 0: _runtime._announce(entity)
		if not _entity_current(entity): return
		_notify_or_defer(func() -> void: _runtime.typed_entity_added.emit(entity.reference.copy(), node))
	else:
		var key := entity.reference._key()
		_runtime._set_shown(node, false)
		if not _entity_current(entity): return
		var view := View.new(not channel._uses_state_sets(1))
		view.state = entity.state
		view.buffer = Buffer.new(float(NetworkTime.tickrate), 120)
		_views[key] = view
		_request_baseline(key)


func spawn(map_name: String, scene: PackedScene, state: SimState, reference: EntityRef,
		controller: int = 0, tick: int = -1) -> Node:
	var host: RefCounted = _runtime.map_host(map_name)
	var kind := catalog.for_scene(scene)
	var arrival: bool = controller > 1 and _runtime._transfer != null and _runtime._transfer.owns_arrival(controller,map_name)
	if host == null or (host.closing and not arrival) or kind == null or reference == null: return null
	var wire := SimulationCodec.encode(state, kind.state_schema, false)
	if wire.is_empty(): return null
	var payload := {"v": 3, "catalog": catalog.fingerprint, "kind": kind.kind_id,
		"map": map_name, "map_epoch": host.epoch, "controller": controller,
		"ref": reference._to_wire(), "state": wire, "tick": maxi(0, tick)}
	var node: Node = host.spawner.spawn(payload)
	if node == null: return null
	if _staging_spawns:
		_runtime._set_shown(node, false)
		return node
	_publish_spawn(node, map_name, reference)
	if _stopped or not _runtime._typed_entities.has(reference._key()): return null
	return node


func _publish_spawn(node: Node, map_name: String, reference: EntityRef, installed := false) -> void:
	if not installed: install(node)
	var entity: SimulationEntity = _runtime._typed_entities.get(reference._key())
	if not _entity_current(entity): return
	if installed:
		_present_installed(entity)
		if not _entity_current(entity): return
	var visibility: MultiplayerSynchronizer = node.get_node(_runtime.VISIBILITY_NODE)
	var filter := may_see.bind(map_name, reference.copy())
	visibility.add_visibility_filter(filter)
	entity.visibility_filter = filter
	visibility.public_visibility = true
	_runtime._set_shown(node, true)


func may_see(observer: int, map_name: String, reference: EntityRef) -> bool:
	if _stopped or not channel.is_ready(observer) or _runtime.member_map(observer) != map_name: return false
	var state_observer: StateObserver = _state_observers.get(observer)
	if state_observer != null:
		var repair: Recovery = state_observer.pending.get(reference._key())
		if repair != null and repair.birth_replaying: return false
	var relation: RefCounted = _runtime.map_relation(map_name)
	return relation != null and relation.sees_subject(observer, reference)


func set_controls(value: SimInput, reference: EntityRef = null) -> Error:
	if _stopped: return ERR_UNAVAILABLE
	var entity := _local_entity() if reference == null else _runtime._typed_entities.get(reference._key()) as SimulationEntity
	if entity == null or entity.model_kind.controls_schema == null: return ERR_UNAVAILABLE
	if _runtime.multiplayer.is_server() and entity.controller > 1: return ERR_UNAUTHORIZED
	var copied: SimInput
	var schema := entity.model_kind.controls_schema
	var held := entity.controls if _runtime.multiplayer.is_server() else _local_controls
	if held != null and not entity.model_kind.model.has_method("validate_controls") \
		and SimulationCodec.validate(value, schema, false) == OK \
		and (schema._accessors.same(value, held) if schema._accessors != null else \
			SimulationCodec._same_value_records(value, held, schema) if schema._value_only_fields else \
			SimulationCodec._matches_values(value, SimulationCodec._field_values(held, schema), schema)):
		copied = held
	else:
		copied = _validated_controls(entity, value)
	if not _entity_current(entity): return ERR_UNAVAILABLE
	if copied == null: return ERR_INVALID_DATA
	if _runtime.multiplayer.is_server():
		if entity.control_sequence >= MAX_CURSOR: return ERR_OUT_OF_MEMORY
		entity.controls = copied
		entity.control_sequence += 1
		entity.control_lease_tick = NetworkTime.tick
	else:
		_local_controls = copied
		var observer := SessionMetrics.instance()
		if observer != null:
			var changed: bool = held == null or (copied != held and not (
				schema._accessors.same(copied, held) if schema._accessors != null else
				SimulationCodec._same_value_records(copied, held, schema) if schema._value_only_fields else
				SimulationCodec._matches_values(copied, SimulationCodec._field_values(held, schema), schema)))
			observer.monitoring()._owner_motion.accepted(_control_sequence + 1, changed)
	return OK


func _validated_controls(entity: SimulationEntity, value: SimInput, owned: bool = false) -> SimInput:
	var schema := entity.model_kind.controls_schema
	var copied := value if owned else SimulationCodec.copy_record(value, schema, false) as SimInput
	if copied == null: return null
	# Without a game callback, this checked copy was never borrowed. It already
	# provides isolation from the caller and needs no second copy or validation.
	if not entity.model_kind.model.has_method("validate_controls"): return copied
	# Native layouts contain only immutable value fields. Snapshot those values
	# directly instead of building the persistence envelope twice. Reference and
	# composite schemas retain their existing encoded comparison boundary.
	var native := schema._native_layout_bounded
	var fields := SimulationCodec._field_values(copied, schema) if native else []
	var original := [] if native else SimulationCodec._encode_network(copied, schema)
	var checked := _call_model_error(entity.model_kind.model, &"validate_controls", [copied])
	if not _entity_current(entity) or not checked.valid or checked.error != OK: return null
	if copied.get_script() != schema.record_script or not (SimulationCodec._matches_values(copied, fields, schema) if native else \
		(SimulationCodec.validate(copied, schema, false) == OK and SimulationCodec._encode_network(copied, schema) == original)):
		return null
	# The model may retain its borrowed argument. It never owns held controls.
	return SimulationCodec.copy_record(copied, schema, false) as SimInput


func _owner_current() -> bool:
	return not _stopped and is_instance_valid(_runtime) and _runtime._typed == self


func _entity_current(entity: SimulationEntity) -> bool:
	return _owner_current() and entity != null and is_instance_valid(entity.binding) \
		and _runtime._typed_entities.get(entity.reference._key()) == entity \
		and entity.binding._kind == entity.model_kind


func _call_model_error(model: Script, method: StringName, arguments: Array) -> CallbackResult:
	var guard := CallbackGuard.new()
	OS.add_logger(guard)
	guard.active = true
	var value: Variant = model.callv(method, arguments)
	guard.active = false
	var callback_failed := guard.failed
	OS.remove_logger(guard)
	var result := CallbackResult.new()
	result.valid = not callback_failed and value is int
	if result.valid: result.error = value as Error
	return result


func queue_action(value: SimAction) -> Error:
	var entity := _local_entity()
	if _stopped or entity == null: return ERR_UNAVAILABLE
	var schema := entity.model_kind.command_schema(value)
	var payload := SimulationCodec.copy_record(value, schema, false) as SimAction
	if payload == null: return ERR_INVALID_DATA
	if _local_actions.size() >= 64 or _action_observations.size() >= 64: return ERR_OUT_OF_MEMORY
	if _action_sequence >= MAX_CURSOR: return ERR_OUT_OF_MEMORY
	var wire := SimulationCodec._encode_network(payload, schema)
	if not _entity_current(entity): return ERR_UNAVAILABLE
	if not SimulationCodec._network_record_fits(wire, schema): return ERR_INVALID_DATA
	wire.make_read_only()
	_action_sequence += 1
	var action := SimulationEntity.Action.new()
	action.sequence = _action_sequence
	action.control_sequence = _control_sequence
	action.proposed_tick = NetworkTime.tick
	action.admitted_tick = NetworkTime.tick
	action.value = payload
	action.outbound_value = wire
	_local_actions.append(action)
	if _prediction != null: _prediction.invalidate_from(action.proposed_tick)
	_action_observations[action.sequence] = action
	_send_action(entity, action)
	return OK


func _local_entity() -> SimulationEntity:
	if _runtime == null or not is_instance_valid(_runtime.mine): return null
	var binding := EntitySync.find_on(_runtime.mine)
	# This lookup consumes only immutable identity; public reference reads still
	# detach, but internal repeated readiness checks need no observer objects.
	return _runtime._typed_entities.get(binding._reference._key()) if binding != null and binding._reference != null else null


func _send_action(entity: SimulationEntity, action: SimulationEntity.Action) -> void:
	var schema := entity.model_kind.command_schema(action.value)
	var payload := {"entity": entity.reference._key(), "sequence": action.sequence,
		"controls": action.control_sequence, "tick": action.proposed_tick,
		"type": schema.type_id, "value": action.outbound_value}
	if _runtime.multiplayer.is_server(): receive(1, "action", payload)
	else: channel.send(1, "action", payload)


func initial_state(values: Dictionary) -> SimState:
	if player_kind == null or player_kind.state_schema == null: return null
	var state: SimState = player_kind.state_schema.record_script.new()
	for key: Variant in values:
		var found := false
		for field: SimulationField in player_kind.state_schema.fields:
			if key == field.field_name:
				if not SimulationCodec._valid_field(values[key], field): return null
				state.set(key, values[key])
				found = true
				break
		if not found: return null
	return SimulationCodec.copy_record(state, player_kind.state_schema, false) as SimState


func native_values(state: SimState, schema: SimulationSchema = null) -> Dictionary:
	if schema == null: schema = player_kind.state_schema
	var detached := SimulationCodec.copy_record(state, schema, false)
	if detached == null: return {}
	var values := {}
	for field: SimulationField in schema.fields: values[field.field_name] = detached.get(field.field_name)
	return values


func spawn_operation(map_name: String, scene: PackedScene, state: SimState, visible_with: EntityRef = null) -> EntityOperation:
	var operation := EntityOperation.create("spawn")
	var kind := catalog.for_scene(scene)
	var host: RefCounted = _runtime.map_host(map_name)
	if _stopped or host == null or host.closing:
		operation._reject("SYNC_MAP_UNAVAILABLE", "Map is not open")
		return operation
	if kind == null or kind.policy.mode == SyncPolicy.Mode.PLAYER_MOTION:
		operation._reject("SYNC_ENTITY_KIND_INVALID", "Use a registered server-owned scene")
		return operation
	var copied := SimulationCodec.copy_record(state, kind.state_schema, false)
	if copied == null:
		operation._reject("SYNC_STATE_INVALID", "Initial state does not match the scene model")
		return operation
	var work := Transaction.Work.new()
	work.kind = &"spawn"
	if visible_with != null:
		if not visible_with._valid():
			operation._reject("SYNC_ENTITY_STALE", "Invalid visibility anchor")
			return operation
		work.visible_with = visible_with.copy()
	work.target = reserve(map_name)
	if work.target == null:
		operation._reject("SYNC_IDENTITY_EXHAUSTED", "Entity identity allocation exhausted")
		return operation
	work.map_name = map_name
	work.scene = scene
	work.value = copied
	work.operation = operation
	if transaction.enqueue(work) != OK: operation._reject("SYNC_QUEUE_FULL", "Entity operation queue is full", work.target)
	return operation


func command_operation(reference: EntityRef, value: SimCommand) -> EntityOperation:
	var operation := EntityOperation.create("command")
	var entity: SimulationEntity = _runtime._typed_entities.get(reference._key()) if reference != null else null
	if entity == null:
		operation._reject("SYNC_ENTITY_STALE", "Target is not a current entity")
		return operation
	var schema := catalog.command_schema(value)
	var copied := SimulationCodec.copy_record(value, schema, false)
	if copied == null:
		operation._reject("SYNC_COMMAND_INVALID", "Command is not a registered valid record", reference)
		return operation
	var work := Transaction.Work.new()
	work.kind = &"command"
	work.target = reference.copy()
	work.map_name = entity.map_name
	work.value = copied
	work.operation = operation
	if transaction.enqueue(work) != OK: operation._reject("SYNC_QUEUE_FULL", "Entity operation queue is full", work.target)
	return operation


func despawn_operation(reference: EntityRef) -> EntityOperation:
	var operation := EntityOperation.create("despawn")
	var entity: SimulationEntity = _runtime._typed_entities.get(reference._key()) if reference != null else null
	if entity == null:
		operation._reject("SYNC_ENTITY_STALE", "Target is not a current entity")
		return operation
	var work := Transaction.Work.new()
	work.kind = &"despawn"
	work.target = reference.copy()
	work.map_name = entity.map_name
	work.operation = operation
	if transaction.enqueue(work) != OK: operation._reject("SYNC_QUEUE_FULL", "Entity operation queue is full", work.target)
	return operation


func receive(peer: int, kind: String, value: Dictionary) -> void:
	if _stopped: return
	if _runtime.multiplayer.is_server():
		if kind in ["controls", "action"]: _receive_input(peer, kind, value)
		elif kind == "observer_rate" and _mobile_mode != Config.MobileUpdateMode.FULL: _receive_observer_rate(peer, value)
		elif kind == "state_set_request": _state_set_requested(peer, value)
		elif kind == "state_installed": _state_installed(peer, value)
		elif kind == "lifecycle_request": _lifecycle_requested(peer, value)
		elif kind == "lifecycle_restart_request": _lifecycle_requested(peer, value, true)
		elif kind == "baseline_request" and not channel._uses_state_sets(peer): _baseline_requested(peer, value)
		elif kind == "event_receipt":
			if value.size() == 2 and value.get("id") is String and value.get("retired") is bool and _event_outbox.has(peer):
				for delivery: EventDelivery in _event_outbox[peer]:
					if delivery.wire.id == value.id:
						delivery.received = true
						if delivery.retired and value.retired: delivery.retirement_received = true
	else:
		if peer != 1: return
		match kind:
			"state_set": _receive_state_set(value)
			"baseline", "state":
				if not channel._uses_state_sets(1): _receive_state(kind == "baseline", value)
			"state_batch", "baseline_batch":
				if channel._uses_state_sets(1): return
				if value.size() != 1 or not value.get("entries") is Array or value.entries.size() > 32: return
				for entry: Variant in value.entries:
					if not entry is Array or entry.size() != 9: return
					_receive_state(kind == "baseline_batch", {"entity": entry[0], "view": entry[1],
						"period": entry[2], "tick": entry[3], "state": entry[4], "controls": entry[5],
						"actions": entry[6], "discontinuity": entry[7], "map_epoch": entry[8]}, true)
					if not _owner_current(): return
				_advance_lifecycle()
			"input_timing": pass # Unscoped legacy feedback cannot steer the current Visit.
			"action_result": _receive_action_result(value)
			"lifecycle": _receive_lifecycle(value)
			"lc_replay": _receive_lifecycle(value, true)
			"lifecycle_progress": _receive_lifecycle_progress(value)
			"event": _receive_event(value)
			"event_retired": _receive_event_retirement(value)
			"progress":
				if _uint(value.get("tick")) and _uint(value.get("map_epoch")) \
						and int(value.map_epoch) == _runtime.current_map_epoch():
					_authority_tick = maxi(_authority_tick, int(value.tick))


func _control_is_retired_or_pending(entity: SimulationEntity, sequence: int) -> bool:
	if sequence <= entity.control_sequence: return true
	for pending: SimulationEntity.ControlFrame in entity.control_frames:
		if pending.sequence == sequence: return true
	return false


func _receive_input(peer: int, kind: String, value: Dictionary) -> void:
	if not value.get("entity") is String or not _uint(value.get("sequence")) \
			or not _uint(value.get("tick")) or not value.get("value") is Array:
		channel._trace(peer, "reject_input", "invalid_fields")
		return
	var entity: SimulationEntity = _runtime._typed_entities.get(value.entity)
	if entity == null:
		channel._trace(peer, "reject_input", "unknown_entity")
		return
	if entity.controller != peer:
		channel._trace(peer, "reject_input", "controller_mismatch")
		return
	var binding := entity.binding
	var model_kind := entity.model_kind
	var permitted: bool = _runtime.can_simulate(peer)
	if kind == "controls" and (not _entity_current(entity) or entity.binding != binding \
			or entity.model_kind != model_kind or entity.controller != peer or entity.reference._key() != value.entity): return
	if not permitted:
		_warn_input_rejected(entity, kind, int(value.sequence), int(value.tick), "simulation_gated")
		return
	var sequence := int(value.sequence)
	var proposed := int(value.tick)
	if sequence <= 0: return
	if proposed > NetworkTime.tick + SimulationEntity.MAX_INPUT_FUTURE_TICKS:
		if kind == "controls": _note_input_timing(entity, sequence, proposed, InputOutcome.CLOCK_AHEAD)
		_warn_input_rejected(entity, kind, sequence, proposed, "clock_ahead")
		return
	if kind == "controls":
		if value.size() != 4:
			channel._trace(peer, "reject_input", "controls_field_count")
			return
		if _control_is_retired_or_pending(entity, sequence): return
		if proposed < NetworkTime.tick - 120:
			_note_input_timing(entity, sequence, proposed, InputOutcome.CLOCK_BEHIND)
			_warn_input_rejected(entity, kind, sequence, proposed, "clock_behind")
			return
		if entity.control_frames.size() >= 120:
			_note_input_timing(entity, sequence, proposed, InputOutcome.QUEUE_FULL)
			_warn_input_rejected(entity, kind, sequence, proposed, "queue_full")
			return
		var controls := SimulationCodec._decode_network(value.value, entity.model_kind.controls_schema) as SimInput
		if controls == null:
			_warn_input_rejected(entity, kind, sequence, proposed, "invalid_controls")
			return
		controls = _validated_controls(entity, controls, true)
		if not _entity_current(entity) or entity.binding != binding or entity.model_kind != model_kind \
				or entity.controller != peer or entity.reference._key() != value.entity: return
		if controls == null:
			_warn_input_rejected(entity, kind, sequence, proposed, "invalid_controls")
			return
		# Validation and permission hooks may reenter admission or commit a tick.
		permitted = _runtime.can_simulate(peer)
		if not _entity_current(entity) or entity.binding != binding or entity.model_kind != model_kind \
				or entity.controller != peer or entity.reference._key() != value.entity: return
		if not permitted:
			_warn_input_rejected(entity, kind, sequence, proposed, "simulation_gated")
			return
		if _control_is_retired_or_pending(entity, sequence): return
		if proposed > NetworkTime.tick + SimulationEntity.MAX_INPUT_FUTURE_TICKS:
			_note_input_timing(entity, sequence, proposed, InputOutcome.CLOCK_AHEAD)
			_warn_input_rejected(entity, kind, sequence, proposed, "clock_ahead")
			return
		if proposed < NetworkTime.tick - 120:
			_note_input_timing(entity, sequence, proposed, InputOutcome.CLOCK_BEHIND)
			_warn_input_rejected(entity, kind, sequence, proposed, "clock_behind")
			return
		if entity.control_frames.size() >= 120:
			_note_input_timing(entity, sequence, proposed, InputOutcome.QUEUE_FULL)
			_warn_input_rejected(entity, kind, sequence, proposed, "queue_full")
			return
		var frame := SimulationEntity.ControlFrame.new()
		frame.sequence = sequence
		frame.tick = proposed
		frame.value = controls
		entity.control_frames.append(frame)
		entity.received_control_sequence = maxi(entity.received_control_sequence, sequence)
		var metrics := SessionMetrics.instance()
		if metrics != null: metrics.monitoring()._lag.input("sdk_player:%d" % peer,
			proposed, NetworkTime.tick, _diagnostic_peer_epoch(peer), true)
		_note_input_timing(entity, sequence, proposed, InputOutcome.ACCEPTED)
	else:
		if value.size() != 6 or not value.get("type") is String or not _uint(value.get("controls")): return
		if sequence <= entity.action_cursor:
			# A receipt acknowledges retirement of the logical ID; rejected
			# dispositions are retained separately for reliable retransmission.
			_resend_action_result(peer, entity, sequence)
			return
		for pending: SimulationEntity.Action in entity.actions:
			if pending.sequence == sequence: return
		if entity.actions.size() >= 64 or sequence <= entity.last_action_received: return
		var schema: SimulationSchema = entity.model_kind.command_schemas.get(value.type)
		var action_value := SimulationCodec._decode_network(value.value, schema) as SimAction
		if action_value == null or not _entity_current(entity) or entity.binding != binding \
				or entity.model_kind != model_kind or entity.controller != peer: return
		var action := SimulationEntity.Action.new()
		action.sequence = sequence
		action.control_sequence = int(value.controls)
		action.proposed_tick = proposed
		# Old first deliveries still retire in transaction sequence order. They
		# must not execute, and silently dropping them would strand the sender.
		action.admitted_tick = NetworkTime.tick - 30 if proposed < NetworkTime.tick - 120 else NetworkTime.tick
		action.received_tick = NetworkTime.tick
		action.value = action_value
		entity.actions.append(action)
		entity.last_action_received = sequence


func _resend_actions(entity: SimulationEntity, tick: int) -> void:
	if not _retry_due(tick, _last_action_resend_tick, 6): return
	_last_action_resend_tick = tick
	for action: SimulationEntity.Action in _action_observations.values(): _send_action(entity, action)


func _schedule_state_recovery_retry() -> void:
	if _state_request_pending or _state_recovering.is_empty(): return
	for recovery: Recovery in _state_recovering.values():
		if _retry_due(NetworkTime.tick, recovery.last_sent_tick, 6):
			_state_request_pending = true
			_send_state_set_request.call_deferred()
			return


## Client retry pacing in network ticks. A clock reanchor (lead repair or signed
## panic) may move the local tick behind the last attempt; that makes the retry
## due instead of suppressing it until the clock catches up again.
static func _retry_due(now: int, last: int, interval: int) -> bool:
	return now < last or now - last >= interval


## Arrival of a controls packet relative to the tick that would execute it, measured
## where admission decides. Gated or malformed input carries no clock evidence.
func _note_input_timing(entity: SimulationEntity, sequence: int, proposed: int, outcome: int) -> void:
	var key := entity.reference._key()
	var observer: StateObserver = _state_observers.get(entity.controller)
	var manifest: PublishedLifecycle = _published_lifecycles.get(entity.controller)
	if not _state_publication_current(entity.controller, observer, manifest): return
	var previous: InputTiming = _input_timing.get(key)
	if previous != null and previous.observer == observer and previous.sequence >= sequence: return
	var timing := InputTiming.new()
	timing.entity = entity; timing.observer = observer
	timing.sequence = sequence; timing.proposed = proposed
	timing.authority = NetworkTime.tick; timing.outcome = outcome
	_input_timing[key] = timing


# Standalone feedback uses the existing scoped State-set envelope with no records.
# Never re-label an old queued sample with the current Visit or subscription.
func _flush_input_timing() -> void:
	_input_timing_due = false
	var pending := _input_timing
	_input_timing = {}
	for key: String in pending:
		var timing := pending[key]
		var entity := timing.entity
		if not _entity_current(entity) or not channel._uses_state_sets(entity.controller): continue
		var manifest: PublishedLifecycle = _published_lifecycles.get(entity.controller)
		if not _state_publication_current(entity.controller, timing.observer, manifest): continue
		var payload := {"view": timing.observer.nonce, "map_epoch": manifest.map_epoch,
			"visit": manifest.visit, "revision": manifest.revision, "tick": timing.authority,
			"baseline": false, "entries": [], "input_timing": _input_timing_report(key, timing)}
		if channel.send(entity.controller, "state_set", payload, false) == OK:
			_input_timing_fallbacks += 1
		if not _owner_current(): return


func _input_timing_report(key: String, timing: InputTiming) -> Dictionary:
	return {"entity": key, "sequence": timing.sequence, "tick": timing.proposed,
		"authority": timing.authority, "outcome": timing.outcome}


# Only a scope-validated State-set header can call this entry. Legacy standalone
# five-field feedback has no Visit identity and is intentionally not consumed.
func _receive_input_timing(value: Dictionary) -> void:
	if value.size() != 5 or not value.get("entity") is String or not _uint(value.get("sequence")) \
			or not _uint(value.get("tick")) or not _uint(value.get("authority")) or not _uint(value.get("outcome")) \
			or int(value.outcome) > InputOutcome.QUEUE_FULL: return
	var entity := _local_entity()
	if entity == null or entity.reference._key() != value.entity: return
	_clock_recovery.observe_input_timing(value.entity, int(value.sequence),
		int(value.tick) - int(value.authority), _input_last_sent_sequence, int(value.authority))


static func _uint(value: Variant) -> bool:
	return (value is int and value >= 0 and value <= 9007199254740991) or \
		(value is float and is_finite(value) and value >= 0.0 and value <= 9007199254740991.0 and floor(value) == value)


# Reuse the existing clock-warning budget and entity retirement cleanup.
# Pending duplicates and retired references reaching deduplication stay silent;
# unique reordered Controls still pass the normal timing/capacity/validation guards.
func _diagnostic_peer_epoch(peer: int) -> int:
	var manifest: PublishedLifecycle = _published_lifecycles.get(peer)
	return manifest.map_epoch if manifest != null else -1


func _warn_input_rejected(entity: SimulationEntity, kind: String, sequence: int, proposed: int, reason: String) -> void:
	if not _entity_current(entity): return
	var metrics := SessionMetrics.instance()
	if metrics != null: metrics.monitoring()._lag.input("sdk_player:%d" % entity.controller,
		proposed, NetworkTime.tick, _diagnostic_peer_epoch(entity.controller), false)
	var now := Time.get_ticks_msec()
	var key := entity.reference._key()
	if now < _input_reject_warning_ms.get(key, 0): return
	_input_reject_warning_ms[key] = now + 5000
	var provider: Callable = _runtime.transfer_diagnostic_context
	var context: MapTransferDiagnosticContext = provider.call() if provider.is_valid() else null
	if not _entity_current(entity): return
	var record := context.to_wire() if context != null else {}
	record.merge({"event_name": "gamewave.input_rejected", "source_role": "server",
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000), "monotonic_ms": now,
		"peer_id": entity.controller, "map_name": entity.map_name.left(160),
		"entity_id": entity.reference.id, "entity_generation": entity.reference.generation,
		"kind": kind, "reason": reason, "sequence": sequence, "input_tick": proposed,
		"authority_tick": NetworkTime.tick, "received_sequence": entity.received_control_sequence,
		"queued_controls": entity.control_frames.size()})
	# Separates a client clock error (reference ~ authority_tick) from an authority
	# tick backlog (reference ~ input_tick) without changing admission.
	record.merge(_clock_recovery.clock_diagnostics())
	preload("../monitoring/sdk_log.gd").event(GameWaveLog.Level.WARN, "sync", record)


func on_tick(delta: float, tick: int) -> void:
	if _stopped: return
	if not _runtime.multiplayer.is_server():
		if channel == null or channel._publication_paused(1): return
		var entity := _local_entity()
		if entity == null or not _views.has(entity.reference._key()):
			return
		if not _client_can_play(): return
		if _control_sequence >= MAX_CURSOR or tick >= MAX_CURSOR:
			_runtime._typed_fail("SYNC_IDENTITY_EXHAUSTED", "Control cursor requires a new simulation scope")
			return
		var controls := _local_controls
		if controls == null and entity.model_kind.controls_schema != null:
			controls = entity.model_kind.controls_schema.record_script.new()
		_control_sequence += 1
		var wire := SimulationCodec._encode_network(controls, entity.model_kind.controls_schema) if controls != null else []
		if controls != null:
			var sent := channel.send(1, "controls", {"entity": entity.reference._key(),
				"sequence": _control_sequence, "tick": tick, "value": wire}, false)
			_input_last_send_error = sent
			if sent == OK:
				_input_last_sent_sequence = _control_sequence
				if _clock_recovery.adaptive_input_lead:
					_clock_recovery.record_input_sent(entity.reference._key(), _control_sequence, tick,
						_clock_recovery.presentation_tick())
			if sent == OK and _input_first_send_ms == 0: _input_first_send_ms = Time.get_ticks_msec()
		if _views[entity.reference._key()].baseline: _record_prediction_input(entity, tick, controls)
		else: _resume_prediction()
		_resend_actions(entity, tick)
		return
	# A due report that the previous tick could not publish is sent on its own now.
	if _input_timing_due: _flush_input_timing()
	if _stopped: return
	_input_timing_due = tick % INPUT_TIMING_TICKS == 0 and not _input_timing.is_empty()
	# This is the existing snapshot driver's forward-only server frontier.
	# Reserve the committed tick and complete event retention in exact JSON integers.
	if tick >= MAX_CURSOR - 120:
		_runtime._typed_fail("SYNC_IDENTITY_EXHAUSTED", "Authority cursor requires a new simulation scope")
		return
	if tick < _authority_tick: return
	if _authority_history != null and _authority_history._frames.is_empty(): _authority_history.record(tick)
	var diagnostic_tick_started := Time.get_ticks_usec()
	# Only debt carried from an earlier frame enables recovery. Netfox's
	# backlog inside on_tick includes the step being executed.
	var recovery_ticks := NetworkTime.diagnostic_backlog_ticks() if _clock_recovery._catching_up else 0
	var commit := transaction.execute(_runtime._typed_entities, delta, tick, recovery_ticks)
	var metrics := SessionMetrics.instance()
	if metrics != null: metrics.monitoring().record_stage("typed_simulate_ms", float(Time.get_ticks_usec() - diagnostic_tick_started) / 1000.0)
	if not commit.ok:
		for resolution: Transaction.Resolution in commit.resolutions:
			if resolution.work.operation != null: resolution.work.operation._commit(resolution.result)
		for resolution: Transaction.Resolution in commit.resolutions:
			if resolution.work.operation != null: resolution.work.operation._notify()
		_runtime._typed_fail(commit.error, "Typed simulation tick failed before publication")
		return
	_committing = true
	var spawned: Dictionary[String, Node] = {}
	if not commit.spawns.is_empty():
		_staging_spawns = true
		var publication_guard := CallbackGuard.new()
		OS.add_logger(publication_guard)
		publication_guard.active = true
		for work: Transaction.Work in commit.spawns:
			var node := spawn(work.map_name, work.scene, work.value as SimState, work.target, 0, commit.tick)
			if node != null: spawned[work.target._key()] = node
			if node == null or not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_inside_tree() or _stopped or publication_guard.failed:
				publication_guard.active = false
				OS.remove_logger(publication_guard)
				_staging_spawns = false
				_abort_staged_spawns(commit, spawned, "SYNC_SPAWN_FAILED")
				return
		publication_guard.active = false
		OS.remove_logger(publication_guard)
		_staging_spawns = false
		if not _install_followers(commit, spawned):
			_abort_staged_spawns(commit, spawned, "SYNC_MODEL_INVALID")
			return
	_authority_tick = commit.tick
	_clock_recovery._pace_committed_tick(commit.remote_intent)
	for key: String in commit.states:
		var entity: SimulationEntity = _runtime._typed_entities.get(key)
		if entity != null: entity.binding._state = commit.states[key]
	# Keep repeats queued for duplicate rejection until the release commits.
	for frame: SimulationEntity.ControlFrame in commit.repeated_controls:
		frame.coalesced_hold = true
	for key: String in commit.controls:
		var entity: SimulationEntity = _runtime._typed_entities.get(key)
		if entity == null: continue
		var latest := commit.controls[key]
		entity.controls = latest.value
		entity.control_sequence = latest.sequence
		entity.control_lease_tick = tick
		entity.control_frames = entity.control_frames.filter(func(frame: SimulationEntity.ControlFrame) -> bool:
			return frame.sequence > latest.sequence)
	for resolution: Transaction.Resolution in commit.resolutions:
		var work := resolution.work
		if work.action != null:
			var entity: SimulationEntity = _runtime._typed_entities.get(work.target._key())
			if entity != null:
				entity.action_cursor = maxi(entity.action_cursor, work.action.sequence)
				entity.actions.erase(work.action)
		if work.operation != null: work.operation._commit(resolution.result)
	for work: Transaction.Work in commit.spawns:
		var key := work.target._key()
		if not spawned.has(key): continue
		_publish_spawn(spawned[key], work.map_name, work.target, work.visible_with != null)
		if not _owner_current():
			_notify_commit(commit)
			return
	for reference: EntityRef in commit.despawns:
		var entity: SimulationEntity = _runtime._typed_entities.get(reference._key())
		if entity == null: continue
		if entity.controller > 0: _runtime._remove_entity(entity.controller, reference.generation)
		else:
			remove(entity, EntitySync.RemovalReason.DESTROYED)
			if is_instance_valid(entity.node): entity.node.queue_free()
		if not _owner_current():
			_notify_commit(commit)
			return
	for entity: SimulationEntity in _runtime._typed_entities.values():
		entity.discontinuity = commit.discontinuities.has(entity.reference._key())
		entity.binding._present(entity.binding._state, true)
		if not _owner_current():
			_notify_commit(commit)
			return
	var committed_states: Dictionary[String, SimState] = {}
	for key: String in _runtime._typed_entities: committed_states[key] = _runtime._typed_entities[key].binding._state
	collision.project(committed_states, commit.collision_enabled, commit.collision_profiles)
	if _authority_history != null: _authority_history.record(commit.tick)
	_runtime._aoi_boundary()
	if not _owner_current():
		_notify_commit(commit)
		return
	_expire_events(commit.tick)
	_prune_retired_entities(commit.tick)
	_publish_lifecycle(commit)
	if not _owner_current():
		_notify_commit(commit)
		return
	var diagnostic_started := Time.get_ticks_usec()
	var publish_started := GameWaveServerPerformance.begin()
	_publish_states(commit.tick)
	GameWaveServerPerformance.elapsed(&"typed_state_publish_ms", publish_started)
	if _input_timing_due and _owner_current(): _flush_input_timing()
	var diagnostic_metrics := SessionMetrics.instance()
	if diagnostic_metrics != null:
		diagnostic_metrics.monitoring().record_stage("typed_state_publish_ms", float(Time.get_ticks_usec() - diagnostic_started) / 1000.0)
	if not _owner_current():
		_notify_commit(commit)
		return
	_publish_events(commit.events)
	if not _owner_current():
		_notify_commit(commit)
		return
	# Receipts and audiences are frozen before notifying observers.
	for resolution: Transaction.Resolution in commit.resolutions:
		if resolution.work.operation != null: resolution.work.operation._commit(resolution.result)
		if resolution.work.action != null: _resolve_action(resolution)
	_notify_commit(commit)


func _install_followers(commit: Transaction.Commit, spawned: Dictionary[String, Node]) -> bool:
	# Even a later sibling's scene-entry callback can retire an earlier anchor.
	# Complete all fallible collision setup before registering any follower.
	var staged: Dictionary[Transaction.Resolution, SimulationEntity] = {}
	for resolution: Transaction.Resolution in commit.resolutions:
		var work := resolution.work
		if work.visible_with == null or not resolution.result.ok: continue
		var node := spawned[work.target._key()]
		var entity := _make_record(node) if is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion() else null
		if entity == null or collision.attach(entity) != OK:
			for prior: SimulationEntity in staged.values(): collision.detach(prior)
			return false
		staged[resolution] = entity
	for resolution: Transaction.Resolution in staged:
		var work := resolution.work
		if _register_record(staged[resolution], work.visible_with): continue
		spawned.erase(work.target._key())
		resolution.result = EntityResult.failed("SYNC_ENTITY_STALE", "Visibility anchor retired during staging", work.target)
	return true


func _abort_staged_spawns(commit: Transaction.Commit, spawned: Dictionary[String, Node], code: String) -> void:
	_committing = false
	_notifications.clear()
	for staged: Node in spawned.values():
		if is_instance_valid(staged): staged.queue_free()
	discard_prepared()
	for resolution: Transaction.Resolution in commit.resolutions:
		resolution.result = EntityResult.failed(code, "Entity publication failed", resolution.work.target)
		if resolution.work.operation != null: resolution.work.operation._commit(resolution.result)
	for resolution: Transaction.Resolution in commit.resolutions:
		if resolution.work.operation != null: resolution.work.operation._notify()
	if _owner_current(): _runtime._typed_fail(code, "Could not install a validated entity scene")


func _notify_commit(commit: Transaction.Commit) -> void:
	_committing = false
	var notifications := _notifications
	_notifications = []
	for resolution: Transaction.Resolution in commit.resolutions:
		if resolution.work.operation != null: resolution.work.operation._notify()
	for callback: Callable in notifications:
		if _stopped: break
		callback.call()
	for event: Transaction.Event in commit.events:
		if _stopped: break
		_runtime.event_committed.emit(SimulationCodec.copy_record(event.value, event.schema, false) as SimEvent)


func _client_can_play() -> bool:
	if not _owner_current(): return false
	if _runtime.typed_client_ready.is_valid():
		var ready: bool = _runtime.typed_client_ready.call()
		return _owner_current() and ready
	return not _runtime.is_transferring() and _local_entity() != null


func update_views() -> void:
	if _stopped or not _runtime.multiplayer.is_server(): return
	var hosts: Array = _runtime._maps.hosts()
	for host: RefCounted in hosts:
		var relation: RefCounted = host.relation
		# Preserve host and callback order. Single-map worlds can iterate in place.
		var entities: Dictionary[String, SimulationEntity] = _runtime._typed_entities
		var keys: Variant = entities if hosts.size() == 1 else relation._registered_subject_keys()
		for key: String in keys:
			var entity: SimulationEntity = entities.get(key)
			if entity == null or entity.map_name != host.name: continue
			var position := entity.position_3d()
			relation.move_subject_key(key, Vector2(position.x, position.z))
		for change: Relation.SubjectChange in relation.update_subjects():
			if change.observer not in _runtime.multiplayer.get_peers(): continue
			var entity: SimulationEntity = _runtime._typed_entities.get(change.reference._key())
			if entity != null and is_instance_valid(entity.node):
				_runtime._visibility(entity.node).update_visibility(change.observer)
			if not change.entered and _sent_views.has(change.observer):
				_sent_views[change.observer].erase(change.reference._key())
			if not change.entered and _view_nonces.has(change.observer):
				_view_nonces[change.observer].erase(change.reference._key())



# Only capture is shared. Stop collecting once the entire world is covered.
# Recipients still use their own ordered keys, periods and recovery state,
# revalidated after capture and between sends.
func _state_capture_keys(active_peers: PackedInt32Array) -> Array[String]:
	var entities: Dictionary[String, SimulationEntity] = _runtime._typed_entities
	var needed: Dictionary[String, int] = {}
	for peer: int in active_peers:
		var observer: StateObserver = _state_observers.get(peer)
		var manifest: PublishedLifecycle = _published_lifecycles.get(peer)
		if not _state_publication_current(peer, observer, manifest): continue
		needed.merge(manifest.periods)
		if needed.size() >= entities.size():
			var keys := entities.keys()
			if needed.has_all(keys): return keys
	return needed.keys()


# State records are immutable for one publication, including across recipients.
# Scope, recovery identity and visible-set revision belong to the batch header.
func _publish_state_sets(tick: int) -> void:
	var peers := _runtime.multiplayer.get_peers()
	for peer: int in _state_observers.keys():
		if peer not in peers: _state_observers.erase(peer)
	if _state_observers.is_empty(): return
	var active_peers := PackedInt32Array()
	var header_bytes := 768
	for peer: int in peers:
		if not channel._uses_state_sets(peer) or channel._publication_paused(peer): continue
		active_peers.append(peer)
		# A later catch-up tick can replace a queued carrier before the next report is due.
		var pending_bytes := channel._pending_timing_bytes(peer)
		if pending_bytes > 0: header_bytes = maxi(header_bytes, 768 + INPUT_TIMING_HEADER_BYTES + pending_bytes)
	if active_peers.is_empty(): return
	var records: Dictionary[String, Array] = {}
	var bounds: Dictionary[String, int] = {}
	var remote_records: Dictionary[String, Array] = {}
	var controllers: Dictionary[String, int] = {}
	# Due input timing per controller; the batch header reserve covers one sample.
	var timing_keys: Dictionary[int, String] = {}
	if _input_timing_due:
		for key: String in _input_timing.keys():
			var controlled: SimulationEntity = _runtime._typed_entities.get(key)
			if controlled == null or timing_keys.has(controlled.controller): continue
			timing_keys[controlled.controller] = key
			header_bytes = maxi(header_bytes, 768 + INPUT_TIMING_HEADER_BYTES + key.to_utf8_buffer().size())
	for key: String in _state_capture_keys(active_peers):
		var entity: SimulationEntity = _runtime._typed_entities.get(key)
		if entity == null: continue
		var schema := entity.model_kind.state_schema
		var fields := SimulationCodec._encode_network(entity.binding._state, schema)
		if not _owner_current(): return
		if not _entity_current(entity): continue
		records[key] = [key, fields, entity.control_sequence, entity.action_cursor, entity.discontinuity]
		var size: int = 8 + 48 * schema.fields.size() if schema._native_layout_bounded else var_to_bytes(fields).size()
		bounds[key] = _state_entry_byte_bound(key, size) + 48
		if not schema._remote_grid.is_empty() and collision.can_project_remote_state(entity):
			var projected := RemoteGrid.pack(fields, schema)
			if projected.is_empty(): continue
			# A native upper bound is not the exact wire size.
			var exact_size := var_to_bytes(fields).size() if schema._native_layout_bounded else size
			if var_to_bytes(projected).size() < exact_size:
				remote_records[key] = projected
				controllers[key] = entity.controller
	# Batch sharing includes visibility periods and recovery selection, not just keys.
	var groups: Dictionary = {}
	for peer: int in active_peers:
		var observer: StateObserver = _state_observers.get(peer)
		var manifest: PublishedLifecycle = _published_lifecycles.get(peer)
		if not _state_publication_current(peer, observer, manifest): continue
		if channel._uses_latest_recovery(peer):
			channel._recovery_ledger.prune(peer, manifest.periods)
			channel._prune_delivery(peer, manifest, observer)
		for key: String in observer.known_periods.keys():
			if observer.known_periods[key] != manifest.periods.get(key, -1):
				observer.known_periods.erase(key)
				if observer.mobile_rate != null: observer.mobile_rate.forget(key)
		for key: String in observer.pending.keys():
			if observer.pending[key].period != manifest.periods.get(key, -1): observer.pending.erase(key)
		var baseline_keys: Array[String] = []
		var regular_keys: Array[String] = []
		var birth_replays := 0
		var repair_key := ""
		var repair: Recovery
		var now := Time.get_ticks_msec()
		var divisor := MobileRate.FULL
		var owner: SimulationEntity
		if observer.mobile_rate != null:
			divisor = observer.mobile_rate.current(Time.get_ticks_msec())
			if divisor > MobileRate.FULL:
				owner = _runtime._entities.get(peer)
				if not _entity_current(owner) or owner.controller != peer or owner.map_name != manifest.map_name \
						or collision.has_backend(owner):
					divisor = MobileRate.FULL
		for key: String in manifest.visible_keys:
			if not records.has(key): continue
			var recovery: Recovery = observer.pending.get(key)
			if recovery != null and channel._uses_latest_recovery(peer) \
					and observer.known_periods.get(key, -1) != recovery.period:
				var entity: SimulationEntity = _runtime._typed_entities.get(key)
				var remote_birth_ok := channel._uses_remote_birth_repair(peer)
				var native_due := _native_birth_due_for(entity, peer, recovery, now, remote_birth_ok) \
					and is_instance_valid(entity.node) and entity.node.get_node_or_null(NodePath(_runtime.VISIBILITY_NODE)) != null
				if native_due:
					if birth_replays < 2:
						birth_replays += 1
						_replay_native_birth(peer, entity, observer, manifest, recovery)
						if not _state_publication_current(peer, observer, manifest): break
				elif _baseline_repair_eligible(entity, recovery) \
						and tick >= recovery.minimum_tick and _character_repair_due(recovery, now) \
						and (repair == null or recovery.character_repair_ms < repair.character_repair_ms):
					# One overdue unconfirmed entity per observer and tick, least recently tried first.
					repair_key = key
					repair = recovery
			# Select before batching, never thinning initial publication or repair.
			if divisor > MobileRate.FULL and recovery == null and observer.known_periods.get(key, -1) == manifest.periods[key]:
				var tier := MobileRate.tier_for(divisor, owner, _runtime._typed_entities.get(key), collision)
				if not observer.mobile_rate.due(key, tick, tier): continue
			if channel._uses_latest_recovery(peer): regular_keys.append(key)
			if recovery != null:
				if tick >= recovery.minimum_tick: baseline_keys.append(key)
			elif observer.known_periods.get(key, -1) != manifest.periods[key]: baseline_keys.append(key)
			elif not channel._uses_latest_recovery(peer): regular_keys.append(key)
		if not _state_publication_current(peer, observer, manifest): continue
		var recovery_window := channel._recovery_batch_window(peer) if channel._uses_latest_recovery(peer) else 0
		var rotated_baseline := recovery_window > 0 and baseline_keys.size() > recovery_window
		var ordered_baselines: Array[String] = baseline_keys
		if rotated_baseline:
			var offset := observer.recovery_cursor % baseline_keys.size()
			ordered_baselines = baseline_keys.slice(offset)
			ordered_baselines.append_array(baseline_keys.slice(0, offset))
		var recovery_staged := 0
		for baseline: bool in [true, false]:
			var keys := ordered_baselines if baseline else regular_keys
			if not keys.is_empty(): channel._observe_state(peer, "generated", tick, manifest.map_epoch)
			var periods: Array[int] = []
			for key: String in keys: periods.append(manifest.periods[key])
			var group: Array = [keys, periods]
			if not remote_records.is_empty():
				var projected_keys: Array[String] = []
				for key: String in keys:
					if remote_records.has(key) and controllers[key] != peer: projected_keys.append(key)
				group.append(projected_keys)
			if not groups.has(group):
				var batches: Array = []
				var batch: Array = []
				var size := header_bytes
				for key: String in keys:
					if batch.size() >= 32 or size + bounds[key] > channel.MAX_PACKET_BYTES:
						if not batch.is_empty(): batches.append(batch)
						batch = []; size = header_bytes
					var record: Array = records[key]
					var fields: Array = record[1]
					if remote_records.has(key) and controllers[key] != peer: fields = remote_records[key]
					batch.append([key, manifest.periods[key], fields, record[2], record[3], record[4]])
					size += bounds[key]
				if not batch.is_empty(): batches.append(batch)
				groups[group] = batches
			for batch: Array in groups[group]:
				if not _state_publication_current(peer, observer, manifest): break
				var captured: Dictionary[String, Recovery] = {}
				if baseline:
					for entry: Array in batch: captured[entry[0]] = observer.pending.get(entry[0])
				var entries := batch
				if not remote_records.is_empty():
					for index: int in batch.size():
						var entry: Array = batch[index]
						if not RemoteGrid.is_packed(entry[2]): continue
						var current: SimulationEntity = _runtime._typed_entities.get(entry[0])
						# A previous send can synchronously change the controller or collision owner.
						if current != null and current.controller != peer and collision.can_project_remote_state(current):
							continue
						if is_same(entries, batch): entries = batch.duplicate()
						var detached := entry.duplicate()
						detached[2] = records[entry[0]][1]
						entries[index] = detached
				var payload := {"tick": tick,
					"map_epoch": manifest.map_epoch, "visit": manifest.visit,
					"revision": manifest.revision, "view": observer.nonce, "baseline": baseline, "entries": entries}
				# Unreliable regular batches only: a reliable baseline would retransmit a
				# stale sample and delay it behind the stream.
				var timing_key: String = timing_keys.get(peer, "") if not baseline else ""
				var carried: InputTiming = _input_timing.get(timing_key)
				if carried != null and (carried.observer != observer or not _entity_current(carried.entity)): carried = null
				if carried != null: payload["input_timing"] = _input_timing_report(timing_key, carried)
				var status := channel.send(peer, "state_set", payload, baseline)
				if not _owner_current(): return
				if baseline and rotated_baseline and status == OK:
					recovery_staged += channel._take_recovery_staged()
				# A newer ordinary batch would evict the reserved, unsubmitted
				# Character baseline. Leave timing unconsumed and publish next tick.
				if status == ERR_SKIP and not baseline: continue
				if status == OK and carried != null:
					_input_timing_carried += 1
					timing_keys.erase(peer)
					if _input_timing.get(timing_key) == carried: _input_timing.erase(timing_key)
				if status != OK:
					_runtime.remove_player(peer, "SYNC_STATE_FAILED", "Could not publish the committed State set")
					if not _owner_current(): return
					break
				if baseline and not channel._uses_latest_recovery(peer) and _state_publication_current(peer, observer, manifest):
					for entry: Array in batch:
						var key: String = entry[0]
						observer.known_periods[key] = entry[1]
						if observer.pending.get(key) == captured.get(key): observer.pending.erase(key)
		if rotated_baseline and recovery_staged > 0 and not baseline_keys.is_empty():
			observer.recovery_cursor = (observer.recovery_cursor + recovery_staged) % baseline_keys.size()
		if repair != null and _state_publication_current(peer, observer, manifest) \
				and observer.pending.get(repair_key) == repair and channel._uses_latest_recovery(peer) \
				and channel._can_offer_character_repair(peer) \
				and observer.known_periods.get(repair_key, -1) != repair.period:
			var current: SimulationEntity = _runtime._typed_entities.get(repair_key)
			if not _entity_current(current) or not _baseline_repair_eligible(current, repair): continue
			# Coalesce the captured record, not a staged batch. A late pump can
			# select the latest valid tick even after many ordinary publications.
			channel._queue_character_offer(peer, _submit_character_repair.bind(peer, observer, manifest,
				current, current.controller, repair, tick, records[repair_key], remote_records.get(repair_key, [])))


func _submit_character_repair(peer: int, observer: StateObserver, manifest: PublishedLifecycle,
		entity: SimulationEntity, controller: int, recovery: Recovery, tick: int, record: Array, projected: Array) -> void:
	# A request, Visit, ownership or visibility change can race the next poll.
	if not _state_publication_current(peer, observer, manifest) or not _entity_current(entity) \
			or entity.controller != controller or not _baseline_repair_eligible(entity, recovery) \
			or not channel._uses_latest_recovery(peer) or channel._publication_paused(peer): return
	var key: String = record[0]
	if observer.pending.get(key) != recovery or manifest.periods.get(key, -1) != recovery.period \
			or observer.known_periods.get(key, -1) == recovery.period or tick < recovery.minimum_tick: return
	var fields: Array = projected if not projected.is_empty() and entity.controller != peer and collision.can_project_remote_state(entity) else record[1]
	var attempt := Time.get_ticks_msec()
	if not _character_repair_due(recovery, attempt): return
	recovery.character_repair_ms = attempt
	# Even a refused optional copy consumes its interval, never the primary flight.
	channel.send(peer, "state_set", {"tick": tick, "map_epoch": manifest.map_epoch,
		"visit": manifest.visit, "revision": manifest.revision, "view": observer.nonce,
		"baseline": true, "entries": [[key, recovery.period, fields, record[2], record[3], record[4]]]}, false)


func _state_publication_current(peer: int, observer: StateObserver, manifest: PublishedLifecycle) -> bool:
	if observer == null or manifest == null or not _owner_current(): return false
	if _state_observers.get(peer) != observer or _published_lifecycles.get(peer) != manifest: return false
	if not _observer_has_world(peer, manifest.map_name): return false
	var host: RefCounted = _runtime.map_host(manifest.map_name)
	return host != null and host.epoch == manifest.map_epoch \
		and host.relation.subject_revision(peer) == manifest.relation_token \
		and channel.recipient_scope(peer) == observer.recipient \
		and observer.recipient == manifest.recipient and observer.map_epoch == manifest.map_epoch \
		and observer.visit == manifest.visit and _runtime._transfer.epoch_of(peer) == manifest.visit


# An optional, lossy hint. The channel already verified the connection nonce.
# Unknown messages are ignored by preceding builds; no admission/profile change.
func _receive_observer_rate(peer: int, value: Dictionary) -> void:
	if value.size() != 5 or not value.get("view") is String or not value.get("map_epoch") is int \
			or not value.get("visit") is int or not channel._uses_state_sets(peer): return
	var observer: StateObserver = _state_observers.get(peer)
	var manifest: PublishedLifecycle = _published_lifecycles.get(peer)
	if observer == null or value.view != observer.nonce or value.map_epoch != observer.map_epoch \
			or value.visit != observer.visit or not _state_publication_current(peer, observer, manifest): return
	if observer.mobile_rate == null: observer.mobile_rate = MobileRate.Lease.new(_mobile_mode)
	observer.mobile_rate.accept(value, Time.get_ticks_msec())


func _sample_mobile_rate() -> void:
	var active: bool = not _state_nonce.is_empty() and _state_set_manifest != null \
		and channel._uses_state_sets(1) and not _runtime.is_transferring() and _mobile_sampler.foreground()
	var divisor := _mobile_sampler.sample(Time.get_ticks_msec(), active, _prediction_needs_full_mask)
	if divisor == 0: return
	channel.send(1, "observer_rate", {"view": _state_nonce, "map_epoch": _runtime.current_map_epoch(),
		"visit": _runtime._transfer._epoch, "sequence": _mobile_sampler.sequence, "divisor": divisor}, false)


func _state_set_requested(peer: int, value: Dictionary) -> void:
	if not channel._uses_state_sets(peer) or value.size() != 4 \
			or not value.get("view") is String or not Channel.Packets.valid_nonce(value.view) \
			or not _uint(value.get("map_epoch")) or not _uint(value.get("visit")) \
			or not value.get("recoveries") is Array or value.recoveries.size() > 32: return
	for entry: Variant in value.recoveries:
		if not entry is Array or entry.size() != 3 or not entry[0] is String or entry[0].length() > 2300 \
				or not _uint(entry[1]) or not _uint(entry[2]): return
	var map_name: String = _runtime.member_map(peer)
	if map_name.is_empty() or not _runtime.is_peer_admitted(peer) \
			or int(value.map_epoch) != _runtime.map_epoch(map_name) \
			or int(value.visit) != _runtime._transfer.epoch_of(peer): return
	var recipient := channel.recipient_scope(peer)
	var observer: StateObserver = _state_observers.get(peer)
	if observer == null or observer.recipient != recipient or observer.map_epoch != value.map_epoch or observer.visit != value.visit:
		observer = StateObserver.new()
		observer.nonce = value.view; observer.recipient = recipient
		observer.map_epoch = int(value.map_epoch); observer.visit = int(value.visit)
		_state_observers[peer] = observer
	elif observer.nonce != value.view:
		# A delayed request cannot replace the subscription within one Visit.
		return
	var relation: RefCounted = _runtime.map_relation(map_name)
	if relation == null: return
	for entry: Array in value.recoveries:
		var key: String = entry[0]
		var entity: SimulationEntity = _runtime._typed_entities.get(key)
		if entity == null or not relation.sees_subject(peer, entity.reference) or relation.subject_key_period(peer, key) != entry[1]: continue
		var previous: Recovery = observer.pending.get(key)
		if previous != null and previous.period == entry[1]:
			if previous.minimum_tick < entry[2]:
				previous.minimum_tick = entry[2]
				channel._cancel_entity_recovery(peer, key, previous.period)
			continue
		var recovery := Recovery.new()
		recovery.period = entry[1]; recovery.minimum_tick = entry[2]
		recovery.birth_requested_ms = Time.get_ticks_msec()
		observer.pending[key] = recovery
		if entry[2] > 0:
			channel._cancel_entity_recovery(peer, key, entry[1])


static func _baseline_repair_eligible(entity: SimulationEntity, recovery: Recovery) -> bool:
	if entity == null or entity.controller < 0 or recovery.birth_replaying: return false
	# Server entities attempt their one-shot native birth repair first, then share
	# the paced State-channel baseline fallback if primary recovery stays stalled.
	# Remote Characters and unconfirmed controlled owners share this fallback;
	# already-confirmed periods are excluded by observer.known_periods.
	if entity.controller == 0:
		return recovery.birth_replay_ms >= 0
	return true


static func _character_repair_due(recovery: Recovery, now: int) -> bool:
	var since := maxi(recovery.birth_requested_ms, maxi(recovery.birth_replay_ms, recovery.character_repair_ms))
	return recovery.birth_requested_ms >= 0 and now - since >= CHARACTER_REPAIR_INTERVAL_MS


static func _native_birth_eligible(entity: SimulationEntity, peer: int, remote_character_allowed: bool = true) -> bool:
	if entity == null or entity.controller < 0 or entity.controller == peer: return false
	return entity.controller == 0 or remote_character_allowed


static func _native_birth_due(recovery: Recovery, now: int) -> bool:
	return recovery.birth_requested_ms >= 0 and recovery.birth_replay_ms < 0 \
		and not recovery.birth_replaying and now - recovery.birth_requested_ms >= 500


static func _native_birth_due_for(entity: SimulationEntity, peer: int, recovery: Recovery, now: int,
		remote_character_allowed: bool = true) -> bool:
	if not _native_birth_eligible(entity, peer, remote_character_allowed): return false
	if entity.controller == 0: return _native_birth_due(recovery, now)
	if recovery.birth_requested_ms < 0 or recovery.birth_replay_ms >= 0 or recovery.birth_replaying: return false
	if now - recovery.birth_requested_ms < REMOTE_CHARACTER_BIRTH_REPLAY_MS: return false
	# Remote Characters try State-channel baseline repair first (avoiding flicker when
	# the native node already exists). If still unconfirmed one pacing interval later,
	# perform one-shot native birth replay to recover a missing/lost native spawn.
	if recovery.character_repair_ms >= 0:
		return now - recovery.character_repair_ms >= CHARACTER_REPAIR_INTERVAL_MS
	return now - recovery.birth_requested_ms >= REMOTE_CHARACTER_BIRTH_FALLBACK_MS


func _replay_native_birth(peer: int, entity: SimulationEntity, observer: StateObserver,
		manifest: PublishedLifecycle, recovery: Recovery) -> void:
	var key := entity.reference._key()
	if not _state_publication_current(peer, observer, manifest) or not _entity_current(entity) \
			or not _native_birth_eligible(entity, peer, channel._uses_remote_birth_repair(peer)) \
			or observer.pending.get(key) != recovery or manifest.periods.get(key, -1) != recovery.period \
			or recovery.birth_replaying or recovery.birth_replay_ms >= 0 or not is_instance_valid(entity.node): return
	var visibility: MultiplayerSynchronizer = entity.node.get_node_or_null(NodePath(_runtime.VISIBILITY_NODE))
	if visibility == null: return
	# Replay through Godot's own spawner, preserving its node/network identity.
	# Do not reconstruct game scenes from untrusted State or replay gameplay.
	recovery.birth_replaying = true
	# A missing installation receipt does not establish a missing native Node.
	# Repeating this reset would erase usable baselines and move the ACK floor
	# ahead of delayed receipts forever. Keep one stable floor until installation.
	recovery.minimum_tick = maxi(recovery.minimum_tick, _authority_tick + 1)
	channel._cancel_entity_recovery(peer, key, recovery.period)
	var tree := _runtime.get_tree()
	visibility.update_visibility(peer)
	if not _owner_current():
		recovery.birth_replaying = false
		return
	await tree.process_frame
	recovery.birth_replaying = false
	# A newer inventory in the same observer scope is allowed. Recompute
	# canonical visibility rather than restoring the captured permission.
	if not _owner_current() or not _native_birth_scope_current(peer, entity, observer) \
			or not is_instance_valid(visibility): return
	recovery.birth_replay_ms = Time.get_ticks_msec()
	visibility.update_visibility(peer)


func _native_birth_scope_current(peer: int, entity: SimulationEntity, observer: StateObserver) -> bool:
	return _entity_current(entity) and _state_observers.get(peer) == observer \
		and _observer_has_world(peer, entity.map_name) and channel.recipient_scope(peer) == observer.recipient \
		and _runtime.map_epoch(entity.map_name) == observer.map_epoch \
		and _runtime._transfer.epoch_of(peer) == observer.visit


func _send_state_set_request() -> void:
	_state_request_pending = false
	if not _owner_current() or _state_nonce.is_empty() or not channel._uses_state_sets(1): return
	var entries: Array = []
	var size := 512
	for key: String in _state_recovering.keys():
		var recovery := _state_recovering[key]
		if recovery.last_sent_tick >= 0 and not _retry_due(NetworkTime.tick, recovery.last_sent_tick, 6): continue
		var bound := key.to_utf8_buffer().size() * 2 + 96
		if entries.size() >= 32 or size + bound > channel.MAX_PACKET_BYTES:
			_send_recovery_request(entries)
			entries = []; size = 512
		entries.append([key, recovery.period, recovery.minimum_tick])
		recovery.last_sent_tick = NetworkTime.tick
		size += bound
	if not entries.is_empty() or _state_recovering.is_empty(): _send_recovery_request(entries)


func _send_recovery_request(entries: Array) -> void:
	if not _owner_current(): return
	channel.send(1, "state_set_request", {"view": _state_nonce,
		"map_epoch": _runtime.current_map_epoch(), "visit": _runtime._transfer._epoch, "recoveries": entries}, not channel._uses_latest_recovery(1))


func _state_scope_current(value: Dictionary) -> bool:
	return _owner_current() and value.get("view") == _state_nonce and not _state_nonce.is_empty() \
		and value.get("map_epoch") == _runtime.current_map_epoch() \
		and value.get("visit") == _runtime._transfer._epoch


func _state_set_current(value: Dictionary, manifest: Lifecycle) -> bool:
	return _state_scope_current(value) and manifest != null and manifest == _state_set_manifest \
		and int(value.map_epoch) == manifest.map_epoch and int(value.visit) == manifest.visit \
		and _lifecycle_assembly == null


func _forget_deferred_state(key: String) -> void:
	var previous: DeferredState = _deferred_states.get(key)
	if previous == null: return
	_deferred_state_bytes -= previous.bytes
	_deferred_states.erase(key)


func _retain_state_set(value: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	# Keep expired records until metadata completes: they carry a bounded recovery
	# obligation even when no more unreliable State arrives. TTL limits admission,
	# while the existing record/byte caps and lifecycle timeout bound retention.
	for entry: Array in value.entries:
		var key: String = entry[0]
		var previous: DeferredState = _deferred_states.get(key)
		if previous != null:
			var old: Array = previous.packet.entries[0]
			if entry[1] < old[1]: continue
			var view: View = _views.get(key)
			var needs_baseline: bool = view == null or view.tick < 0 or view.period != entry[1]
			# Ordinary updates cannot replace the baseline needed to admit this period.
			if entry[1] == old[1]:
				if needs_baseline and previous.packet.baseline != value.baseline:
					if previous.packet.baseline: continue
				elif value.tick <= previous.packet.tick: continue
		var packet := value.duplicate()
		packet.erase("input_timing") # Feedback has already been consumed once.
		packet.entries = [entry.duplicate(true)]
		var size := var_to_bytes(packet).size()
		var own := _local_entity()
		if own != null and key == own.reference._key():
			# Remote churn must not consume the controlled player's recovery slot.
			for other: String in _deferred_states.keys():
				if _deferred_states.size() < DEFERRED_STATE_RECORDS and _deferred_state_bytes - (previous.bytes if previous != null else 0) + size <= DEFERRED_STATE_BYTES: break
				if other != key: _forget_deferred_state(other)
		if (previous == null and _deferred_states.size() >= DEFERRED_STATE_RECORDS) \
			or _deferred_state_bytes - (previous.bytes if previous != null else 0) + size > DEFERRED_STATE_BYTES:
			_observe_state_rejection(value.tick, value.map_epoch, "deferred_capacity")
			continue
		_forget_deferred_state(key)
		var retained := DeferredState.new()
		retained.packet = packet; retained.bytes = size; retained.expires_ms = now + DEFERRED_STATE_TTL_MS
		_deferred_states[key] = retained; _deferred_state_bytes += size
		channel._observe_state(1, "deferred", value.tick, value.map_epoch, "lifecycle_assembly")


func _drain_deferred_states() -> void:
	if _deferred_states.is_empty(): return
	if _draining_states or not _owner_current() or _lifecycle_assembly != null: return
	_draining_states = true
	var keys := _deferred_states.keys()
	var own := _local_entity()
	if own != null and own.reference._key() in keys:
		keys.erase(own.reference._key()); keys.push_front(own.reference._key())
	var now := Time.get_ticks_msec()
	for key: String in keys.slice(0, DEFERRED_STATE_DRAIN):
		if not _owner_current() or _lifecycle_assembly != null: break
		var retained: DeferredState = _deferred_states.get(key)
		if retained == null: continue
		_forget_deferred_state(key) # Remove before callbacks; a newer record is independent.
		if retained.expires_ms <= now:
			var manifest := _state_set_manifest
			var view: View = _views.get(key)
			if _state_set_current(retained.packet, manifest) and manifest.visible.has(key) \
					and manifest.visible[key] == retained.packet.entries[0][1] \
					and (view == null or view.tick < retained.packet.tick):
				_request_baseline(key)
			_observe_state_rejection(retained.packet.tick, retained.packet.map_epoch, "deferred_expired")
			continue
		_receive_state_set(retained.packet) # Revalidate scope, period, schema and freshness.
	_draining_states = false


func _observe_state_rejection(tick: int, map_epoch: int, reason: String) -> void:
	if _state_reject_counts.has(reason) or _state_reject_counts.size() < 16:
		_state_reject_counts[reason] = _state_reject_counts.get(reason, 0) + 1
	if channel != null: channel._observe_state(1, "rejected", tick, map_epoch, reason)


func _receive_state_set(value: Dictionary) -> void:
	var carries := value.has("input_timing")
	var timing: Variant = value.get("input_timing")
	if not channel._uses_state_sets(1) or value.size() != (8 if carries else 7) \
		or (carries and not timing is Dictionary) \
		or not value.get("view") is String or not _uint(value.get("tick")) \
		or not _uint(value.get("map_epoch")) or not _uint(value.get("visit")) \
		or not _uint(value.get("revision")) or not value.get("baseline") is bool or not value.get("entries") is Array \
		or value.entries.size() > 32:
		_observe_state_rejection(-1, -1, "invalid_state_set_header")
		return
	if not _state_scope_current(value):
		_observe_state_rejection(value.tick, value.map_epoch, "state_scope")
		return
	# The complete local manifest authorizes each period. A newer unrelated
	# revision must not stall unchanged entities; new periods still fail below.
	# Validate complete structure first; obsolete authorization is per entry.
	for entry: Variant in value.entries:
		if not entry is Array or entry.size() != 6 or not entry[0] is String or not _uint(entry[1]) \
				or not entry[2] is Array or not _uint(entry[3]) or not _uint(entry[4]) or not entry[5] is bool:
			_observe_state_rejection(value.tick, value.map_epoch, "invalid_state_entry")
			return
	# Scope and complete entry structure precede every feedback side effect.
	# State can survive on its independent channel while native-reliable metadata
	# and compact progress are both blocked. It observes a gap, never permission.
	if _state_set_manifest == null or value.revision > _state_set_manifest.revision:
		_note_lifecycle_gap(int(value.revision))
	if carries: _receive_input_timing(timing)
	if not _state_scope_current(value): return
	if _lifecycle_assembly != null:
		_retain_state_set(value)
		return
	var manifest := _state_set_manifest
	if not _state_set_current(value, manifest):
		_observe_state_rejection(value.tick, value.map_epoch, "manifest_scope")
		return
	for entry: Array in value.entries:
		if not _state_set_current(value, manifest): return
		var key: String = entry[0]
		if manifest.visible.get(key, -1) != entry[1] or _retired_entities.has(key):
			_observe_state_rejection(value.tick, value.map_epoch, "visibility_or_period")
			continue
		var entity: SimulationEntity = _runtime._typed_entities.get(key)
		var view: View = _views.get(key)
		if entity == null or view == null:
			_observe_state_rejection(value.tick, value.map_epoch, "entity_not_spawned")
			continue
		if manifest.kinds.get(key, "") != entity.model_kind.kind_id:
			_observe_state_rejection(value.tick, value.map_epoch, "kind_mismatch")
			continue
		var period: int = entry[1]
		var recovery: Recovery = _state_recovering.get(key)
		if recovery != null and (period != recovery.period or int(value.tick) < recovery.minimum_tick):
			_observe_state_rejection(value.tick, value.map_epoch, "recovery_floor")
			continue
		# A full State may refresh an already installed generation/period after
		# history loss, even while a reliable recovery reply is delayed. Initial
		# or changed periods still require their first explicit baseline. Scope,
		# current authorization and the pending freshness floor were checked above.
		var installed := view.tick >= 0 and period == view.period
		if period < view.period or (not value.baseline and not installed):
			_observe_state_rejection(value.tick, value.map_epoch, "initial_baseline_required")
			continue
		var fields: Array = entry[2]
		if RemoteGrid.is_packed(fields):
			if entity.controller != _runtime.multiplayer.get_unique_id() and collision.can_project_remote_state(entity):
				fields = RemoteGrid.unpack(fields, entity.model_kind.state_schema)
			else:
				fields = []
		_apply_state(entity, view, period, int(value.tick), fields, entry[3], entry[4], entry[5], int(value.map_epoch), true)
		if not _state_set_current(value, manifest): return
		if _views.get(key) == view and view.baseline and view.tick >= int(value.tick) \
				and _state_recovering.get(key) == recovery:
			_state_recovering.erase(key)
			if value.baseline and channel._uses_latest_recovery(1): _queue_state_installation(key, period, int(value.tick))
	_advance_lifecycle()


func _publish_states(tick: int) -> void:
	_publish_state_sets(tick)
	if _owner_current(): _publish_legacy_states(tick)


func _publish_legacy_states(tick: int) -> void:
	# Share immutable native fields for this publication only. Each recipient
	# retains its own identity, nonce, visibility period, ACKs and delivery mode.
	var encoded_states: Dictionary[String, Array] = {}
	var entry_sizes: Dictionary[String, int] = {}
	for peer: int in _runtime.multiplayer.get_peers():
		if channel._uses_state_sets(peer) or channel._publication_paused(peer): continue
		var map_name: String = _runtime.member_map(peer)
		var ready := _observer_has_world(peer, map_name)
		if not _owner_current(): return
		if not ready: continue
		var host: RefCounted = _runtime.map_host(map_name)
		if host == null: continue
		var relation: RefCounted = host.relation
		var keys: Array[String] = relation.visible_subject_keys(peer)
		# With no state recipients, retain an authority-health heartbeat. A
		# permission watermark may be blocked while reliable retirement retries.
		if keys.is_empty(): channel.send(peer, "progress", {"tick": tick, "map_epoch": _runtime.map_epoch(map_name)}, false)
		var batches: Array = [[], []]
		var sizes: Array[int] = [512, 512]
		for key: String in keys:
			var entity: SimulationEntity = _runtime._typed_entities.get(key)
			if entity == null: continue
			var schema := entity.model_kind.state_schema
			# Verified native fields have no getters, constructors or references
			# during encoding. Only this synchronous segment may reuse its host.
			var native := schema._native_layout_bounded and entity.map_name == map_name
			if not native: host = null
			if host == null: host = _runtime.map_host(entity.map_name)
			var entry := _state_entry(peer, key, entity, tick, encoded_states, host)
			if not native or entry.is_empty():
				host = null
				if not _owner_current(): return
			if entry.is_empty(): continue
			if not _sent_views.has(peer): _sent_views[peer] = {}
			var first: bool = _sent_views[peer].get(key, -1) != entry[2]
			_sent_views[peer][key] = entry[2]
			var index := 1 if first else 0
			if not entry_sizes.has(key):
				var record_bytes: int = 8 + 48 * schema.fields.size() if schema._native_layout_bounded \
					else var_to_bytes(encoded_states[key]).size()
				entry_sizes[key] = _state_entry_byte_bound(key, record_bytes)
			var size: int = entry_sizes[key]
			if sizes[index] + size > channel.MAX_PACKET_BYTES or batches[index].size() >= 32:
				_send_state_batch(peer, batches[index], first)
				host = null
				batches[index] = []
				sizes[index] = 512
				if not _owner_current(): return
			batches[index].append(entry)
			sizes[index] += size
		for index: int in 2:
			_send_state_batch(peer, batches[index], index == 1)
			if not _owner_current(): return


static func _state_entry_byte_bound(key: String, record_bytes: int) -> int:
	# The view nonce accepts 32 Unicode characters (up to 128 UTF-8 bytes),
	# plus five int64 cursors, a bool and Variant string/array headers/padding.
	# Keep the record bound separate so recipients reuse one canonical size.
	return record_bytes + 320 + key.to_utf8_buffer().size()


func _send_state_batch(peer: int, entries: Array, baseline: bool) -> void:
	if entries.is_empty(): return
	var status: int = channel.send(peer, "baseline_batch" if baseline else "state_batch", {"entries": entries}, baseline)
	if status != OK and _owner_current():
		_runtime.remove_player(peer, "SYNC_STATE_FAILED", "Could not publish the committed State batch")


func _state_entry(peer: int, key: String, entity: SimulationEntity,
		tick: int, encoded_states: Dictionary[String, Array], host: RefCounted = null) -> Array:
	# The publisher may supply a host only within its no-callback segment.
	# Baseline replies and uncached callers always resolve the current host.
	if host == null: host = _runtime.map_host(entity.map_name)
	if host == null: return []
	var period: int = host.relation.subject_key_period(peer, key)
	if period < 0: return []
	if period > MAX_CURSOR:
		_runtime.remove_player(peer, "SYNC_IDENTITY_EXHAUSTED", "Visibility cursor requires a new simulation scope")
		return []
	if not _view_nonces.has(peer) or not _view_nonces[peer].has(key): return []
	if not encoded_states.has(key):
		var schema := entity.model_kind.state_schema
		encoded_states[key] = SimulationCodec._encode_network(entity.binding._state, schema)
		# A reference encoder may stop the owner or retire this nonce table.
		# Check before reading it, not only after returning to the publisher.
		if not schema._native_layout_bounded and (not _owner_current() \
			or not _view_nonces.has(peer) or not _view_nonces[peer].has(key)): return []
	return [key, _view_nonces[peer][key], period, tick,
		encoded_states[key], entity.control_sequence, entity.action_cursor,
		entity.discontinuity, host.epoch]


func _baseline_requested(peer: int, value: Dictionary) -> void:
	if value.size() != 2 or not value.get("entity") is String or not value.get("view") is String \
			or value.view.length() != 32: return
	var entity: SimulationEntity = _runtime._typed_entities.get(value.entity)
	if entity != null and may_see(peer, entity.map_name, entity.reference):
		if not _view_nonces.has(peer): _view_nonces[peer] = {}
		_view_nonces[peer][value.entity] = value.view
		var entry := _state_entry(peer, value.entity, entity, maxi(0, _authority_tick), {})
		if not entry.is_empty():
			if not _sent_views.has(peer): _sent_views[peer] = {}
			_sent_views[peer][value.entity] = entry[2]
			_send_state_batch(peer, [entry], true)


func _request_baseline(key: String) -> void:
	if channel._uses_state_sets(1):
		if _state_nonce.is_empty(): _state_nonce = Crypto.new().generate_random_bytes(16).hex_encode()
		if _state_set_manifest != null and _state_set_manifest.visible.has(key):
			var period: int = _state_set_manifest.visible[key]
			var pending: Recovery = _state_recovering.get(key)
			if pending == null or pending.period != period:
				var recovery := Recovery.new()
				recovery.period = period
				var view: View = _views.get(key)
				recovery.minimum_tick = maxi(0, view.tick + 1) if view != null else 0
				_state_recovering[key] = recovery
		if not _state_request_pending:
			_state_request_pending = true
			_send_state_set_request.call_deferred()
		return
	var view: View = _views.get(key)
	if view != null: channel.send(1, "baseline_request", {"entity": key, "view": view.nonce})


func _observer_ready(peer: int, map_name: String) -> bool:
	return _observer_has_world(peer, map_name) and _runtime.can_simulate(peer)


func _observer_has_world(peer: int, map_name: String) -> bool:
	# A reconnect needs its baseline/lifecycle before GameSession can activate
	# RoomClient and complete the run's arrival barrier. Gameplay is still gated
	# independently at input admission and event audience selection.
	return not map_name.is_empty() and channel.is_ready(peer) and _runtime.is_peer_admitted(peer) \
		and _runtime.member_map(peer) == map_name and _runtime._transfer.phase_of(peer) == 0


func _receive_state(baseline: bool, value: Dictionary, deferred_lifecycle: bool = false) -> void:
	if value.size() != 9 or not value.get("entity") is String or not value.get("view") is String or not _uint(value.get("period")) \
			or not _uint(value.get("tick")) or not _uint(value.get("controls")) or not _uint(value.get("actions")) \
			or not _uint(value.get("map_epoch")) or not value.get("discontinuity") is bool \
			or int(value.map_epoch) != _runtime.current_map_epoch(): return
	var entity: SimulationEntity = _runtime._typed_entities.get(value.entity)
	var view: View = _views.get(value.entity)
	if entity == null or view == null:
		# The engine spawn and raw byte channel may be polled in either order.
		# Request the same current full baseline after the spawn becomes usable.
		return
	if value.view != view.nonce: return
	var period := int(value.period)
	if period < view.period or (not baseline and (not view.baseline or period != view.period)):
		if period > view.period: _request_baseline(value.entity)
		return
	_apply_state(entity, view, period, int(value.tick), value.state, int(value.controls),
		int(value.actions), value.discontinuity, int(value.map_epoch), deferred_lifecycle)


func _apply_state(entity: SimulationEntity, view: View, period: int, tick: int,
		fields: Variant, controls: int, actions: int, discontinuity: bool,
		map_epoch: int, deferred_lifecycle: bool) -> void:
	var key := entity.reference._key()
	if tick <= view.tick:
		_observe_state_rejection(tick, map_epoch, "nonadvancing_tick")
		return
	var state := SimulationCodec._decode_network(fields, entity.model_kind.state_schema) as SimState
	if state == null:
		_observe_state_rejection(tick, map_epoch, "state_schema")
		_runtime._typed_fail("SYNC_SCHEMA_MISMATCH", "Authoritative State does not match the registered schema")
		return
	var first := not view.baseline or view.period != period
	# An advancing packet can still be older than the entire replay window.
	# Do not repeatedly install expired baselines into prediction. Rendering
	# separately admits strictly newer confirmed authority without granting replay.
	var expired_owner := entity.controller == _runtime.multiplayer.get_unique_id() \
		and view.announced and view.period == period \
		and NetworkTime.tick - tick >= _clock_recovery.prediction_history_limit()
	if first or discontinuity:
		view.buffer.clear()
		# A replacement permission period/reset owns a new display frontier.
		if view.period != period or discontinuity:
			view.presented_tick = -1
			view.guard = null
	if (_guard_seconds > 0.0 or _dual_stall_seconds > 0.0) and (view.period != period or tick > view.tick):
		view.progress_ms = Time.get_ticks_msec()
	view.period = period
	view.tick = tick
	view.state = state
	if entity.controller == _runtime.multiplayer.get_unique_id() and controls > view.control_ack:
		_input_progress_ms = Time.get_ticks_msec()
	view.control_ack = controls
	view.action_ack = actions
	view.baseline = not expired_owner
	view.owner_history_expired = expired_owner
	if view.baseline and _state_set_manifest != null:
		_state_set_manifest.missing_from.erase(key)
	if channel != null and entity.controller == _runtime.multiplayer.get_unique_id():
		channel._observe_state(1, "applied", tick, map_epoch, "history_window" if expired_owner else "usable_state")
	if entity.controller == _runtime.multiplayer.get_unique_id() and (first or discontinuity):
		view.reset_prediction = true
		view.prediction_fence_tick = tick
	if entity.controller == _runtime.multiplayer.get_unique_id(): _prediction_waiting_collision = false
	_authority_tick = maxi(_authority_tick, tick)
	var sample := entity.binding._state_values(state)
	sample["generation"] = entity.reference.generation
	sample["period"] = period
	for property: String in entity.binding._motion_properties:
		sample[entity.binding._presentation_property(property)] = sample[property]
	view.buffer.push(tick, {key: sample})
	if entity.controller == _runtime.multiplayer.get_unique_id():
		# Self-contained movement can consume its own complete checkpoint.
		# External collision dependencies are checked only on actual query use.
		if _prediction_owner_ready(): _install_prediction_checkpoint(entity, view, view.reset_prediction)
		else:
			if channel != null: channel._observe_state(1, "prediction_wait", tick, map_epoch, "history_window" if expired_owner else "owner_or_lifecycle")
			entity.binding._restore_state(state)
	else:
		# Observer records are never simulated locally. Both SDK views may share
		# this private immutable decoded State until the next replacement.
		entity.binding._state = state
	if transaction.project_entity_current(entity) != OK:
		if _owner_current(): _runtime._typed_fail("SYNC_MODEL_INVALID", "Collision projection callback violated the model contract")
		return
	if not expired_owner and (first or (discontinuity and entity.controller == _runtime.multiplayer.get_unique_id())):
		view.presented_tick = tick
		# On a same-period baseline refresh the regular render pass owns
		# recovery. Do not flash bare authority before its first sample.
		if view.guard == null or not view.guard.active():
			entity.binding._present(state, true)
		if not _entity_current(entity): return
		if entity.controller != _runtime.multiplayer.get_unique_id(): _announce_view(entity, view)
	if _stopped or not _runtime._typed_entities.has(entity.reference._key()): return
	if expired_owner and not _state_recovering.has(key): _request_baseline(key)
	if not deferred_lifecycle: _advance_lifecycle()
	if _stopped or map_epoch != _runtime.current_map_epoch(): return
	# A tick may contain many entity records; arrival cadence is one sample per
	# newly received simulation tick, not one zero-length interval per avatar.
	if tick > _last_observed_state_tick:
		_last_observed_state_tick = tick
		_runtime._snapshot._observe_snapshot(map_epoch, tick, Time.get_ticks_msec())


func _announce_view(entity: SimulationEntity, view: View) -> void:
	if not _entity_current(entity) or _views.get(entity.reference._key()) != view or view.announced: return
	view.announced = true
	_runtime._set_shown(entity.node, true)
	if not _entity_current(entity) or _views.get(entity.reference._key()) != view: return
	if entity.controller > 0:
		entity.period = view.period
		_runtime._announce(entity)
	if _entity_current(entity) and _views.get(entity.reference._key()) == view:
		_runtime.typed_entity_added.emit(entity.reference.copy(), entity.node)


func _project_current_collision(entity: SimulationEntity = null) -> Error:
	var error := transaction.project_current(_runtime._typed_entities) if entity == null else transaction.project_entity_current(entity)
	if not _owner_current(): return ERR_UNAVAILABLE
	if error == OK:
		_historical_projection = false
		_prediction_projected_peers = false
	if error != OK:
		_runtime._typed_fail("SYNC_MODEL_INVALID", "Canonical collision projection failed")
	return error


func remove(entity: SimulationEntity, reason: EntitySync.RemovalReason) -> void:
	var key := entity.reference._key()
	_forget_deferred_state(key)
	_input_timing.erase(key)
	if not _runtime._typed_entities.erase(key): return
	if key == _clock_recovery._lead_entity:
		_clock_recovery.controlled_entity_changed("")
	var final_state := entity.detached_state() if _authority else null
	_input_reject_warning_ms.erase(key)
	_state_recovering.erase(key)
	_detach_visibility(entity)
	if not is_instance_valid(entity.binding) or collision.has_body(entity):
		_collision_ready = false
	collision.detach(entity)
	var has_mp := _runtime.is_inside_tree() and _runtime.multiplayer != null and _runtime.multiplayer.has_multiplayer_peer()
	var local_peer := _runtime.multiplayer.get_unique_id() if has_mp else 0
	if _prediction != null and local_peer > 0 and entity.controller == local_peer:
		_prediction.clear()
		_prediction = null
		_local_actions.clear()
		_action_observations.clear()
		_local_controls = null
	if _views.has(key):
		_views[key].buffer.clear()
		_views.erase(key)
	if has_mp and _runtime.multiplayer.is_server():
		var relation: RefCounted = _runtime.map_relation(entity.map_name)
		if relation != null:
			for change: Relation.SubjectChange in relation.remove_subject(entity.reference):
				if _sent_views.has(change.observer): _sent_views[change.observer].erase(key)
	for entries: Dictionary in _sent_views.values(): entries.erase(key)
	for entries: Dictionary in _view_nonces.values(): entries.erase(key)
	var remote_replica := entity.controller == 0 or (local_peer > 0 and entity.controller > 0 and entity.controller != local_peer)
	if not _authority and remote_replica and channel._uses_latest_recovery(1) and reason == EntitySync.RemovalReason.RETIRED \
			and _state_set_manifest != null and _state_set_manifest.visible.has(key):
		# Native visibility repair is not authoritative entity retirement. Keep
		# the original finite fence until the replacement birth has usable State.
		_retired_entities.erase(key)
		if _lifecycle_pending.is_empty(): _lifecycle_pending.append(_state_set_manifest)
		_note_lifecycle_gap(_state_set_manifest.revision)
		_request_baseline(key)
	else:
		_retired_entities[key] = maxi(0, _authority_tick)
	if is_instance_valid(entity.binding): entity.binding._retire()
	_notify_or_defer(func() -> void:
		if final_state != null and is_instance_valid(entity.binding):
			entity.binding.state_retired.emit(entity.reference.copy(), final_state, reason)
		if is_instance_valid(entity.binding): entity.binding.removed.emit(entity.reference.copy(), reason)
		if is_instance_valid(_runtime): _runtime.typed_entity_removed.emit(entity.reference.copy(), reason))


func despawned(node: Node) -> void:
	var binding := EntitySync.find_on(node)
	if binding == null or binding.reference == null: return
	var entity: SimulationEntity = _runtime._typed_entities.get(binding.reference._key())
	if entity == null: return
	# Native despawn and the reliable lifecycle manifest can arrive in either
	# order. Without a known cause, report replica retirement rather than death.
	var reason: EntitySync.RemovalReason = node.get_meta(&"_typed_removal_reason", EntitySync.RemovalReason.RETIRED)
	remove(entity, reason)


## MapHost remains alive until every canonical capability has been revoked.
## Reentrant closes wait for the current transaction/publication boundary.
func retire_map(map_name: String, epoch: int) -> bool:
	var scope := "%s:%d" % [map_name, epoch]
	if not _owner_current() or transaction._active or _committing or _retiring_maps.has(scope): return false
	_retiring_maps[scope] = true
	var retired := transaction.retire_scope(scope)
	_committing = true
	var batch: Array[SimulationEntity] = []
	for entity: SimulationEntity in _runtime._typed_entities.values():
		if entity.reference._map_scope == scope: batch.append(entity)
	for entity: SimulationEntity in batch:
		_action_results.erase(entity.reference._key())
		if entity.controller > 0: _runtime._remove_entity(entity.controller, entity.generation)
		else:
			remove(entity, EntitySync.RemovalReason.MAP_CHANGED)
			if is_instance_valid(entity.node): entity.node.queue_free()
	if _authority_history != null: _authority_history.retire_scope(scope)
	for peer: int in _published_lifecycles.keys():
		var published := _published_lifecycles[peer]
		if published.map_name == map_name and published.map_epoch == epoch: _published_lifecycles.erase(peer)
	for peer: int in _event_outbox.keys():
		_event_outbox[peer] = _event_outbox[peer].filter(func(delivery: EventDelivery) -> bool:
			var source := _reference_from_json(delivery.wire.source)
			return source != null and source._map_scope != scope)
	for work: Transaction.Work in retired:
		if work.operation != null:
			work.operation._commit(EntityResult.failed("SYNC_MAP_UNAVAILABLE", "Map retired before operation commit", work.target))
	_committing = false
	var notifications := _notifications
	_notifications = []
	for work: Transaction.Work in retired:
		if work.operation != null: work.operation._notify()
	for callback: Callable in notifications:
		if not _owner_current(): break
		callback.call()
	_retiring_maps.erase(scope)
	return _owner_current()


func leave_map(_map_name: String = "") -> void:
	if _mobile_sampler != null: _configure_mobile_sampler(true)
	_deferred_states.clear()
	_deferred_state_bytes = 0
	_input_timing.clear()
	_state_nonce = ""
	_state_recovering.clear()
	_state_installations.clear()
	_state_installation_order.clear()
	_state_set_manifest = null
	_action_observations.clear()
	for entity: SimulationEntity in _runtime._typed_entities.values():
		remove(entity, EntitySync.RemovalReason.MAP_CHANGED)
	_local_actions.clear()
	_pending_events.clear()
	_received_events.clear()
	_retired_events.clear()
	_lifecycle_pending.clear()
	_lifecycle_assembly = null
	_lifecycle_applied = null
	_collision_ready = false
	_retired_entities.clear()
	_lifecycle_tick = -1
	_lifecycle_revision = 0
	_lifecycle_recovery_started_ms = -1
	_lifecycle_recovery_polled_ms = 0
	_lifecycle_recovery_elapsed_ms = 0
	_lifecycle_transport_paused = false
	_lifecycle_transport_pause_ms = 0
	_lifecycle_resume_credits.clear()
	_lifecycle_timeout_emitted = false
	_state_reject_counts.clear()
	_lifecycle_deadlines.clear()
	_lifecycle_recovery_target_revision = 0
	_lifecycle_request_sent_ms = -1000
	_authority_tick = -1
	_last_observed_state_tick = -1
	_clock_recovery.leave_map()
	_clock.reset()
	_buffer.clear()


func _install_prediction_checkpoint(entity: SimulationEntity, view: View, reset: bool) -> void:
	_clock_recovery.observe_authority(view.tick)
	if reset and _prediction != null:
		_prediction.clear()
		_prediction = null
	if _prediction == null:
		_prediction_needs_full_mask = false
		_prediction = preload("move_sync_prediction.gd").new()
		var state_fields: Array[String] = []
		var input_fields: Array[String] = []
		var motion_fields: Dictionary[String, String] = {}
		for key: String in entity.binding._state_values(): state_fields.append(key)
		for key: String in entity.binding._move_input(): input_fields.append(key)
		for field: String in entity.binding._move_state():
			motion_fields[field] = entity.binding._presentation_property(field)
		var status: int = _prediction.configure(entity.binding, entity.binding,
			state_fields, input_fields, _predict_tick.bind(entity), entity.binding._move_input(),
			_restore_prediction_collision, motion_fields, _prediction_dependencies_clear(entity),
			_prediction_dependencies_clear.bind(entity))
		if status != OK:
			_runtime._typed_fail("SYNC_PREDICTION_INVALID", "Could not bind the existing prediction history")
			return
		_prediction._owner_history = _clock_recovery._owner_history
		if (_guard_distance > 0.0 or _guard_seconds > 0.0 or _dual_stall_seconds > 0.0 or _correction_distances != Vector3.ZERO) \
				and (view.state is MotionState2D or view.state is MotionState3D):
			if view.guard == null:
				view.guard = OwnerGuard.new(_guard_distance, _guard_seconds, _correction_distances,
					_dual_stall_seconds, _turn_stop_smoothing)
			_prediction.bind_presentation_guard(view.guard)
		var observer := SessionMetrics.instance()
		if observer != null: _prediction.metrics = observer.monitoring()._owner_motion
	# 完整 S(tick) 覆盖过去动作的结果；只使未来动作执行计划变化的区间失效。
	for action: SimulationEntity.Action in _local_actions:
		var previous_tick: int = maxi(action.proposed_tick, _prediction.authority_tick())
		if action.sequence <= view.action_ack:
			if previous_tick >= view.tick: _prediction.invalidate_from(previous_tick)
		elif previous_tick != maxi(action.proposed_tick, view.tick):
			_prediction.invalidate_from(view.tick)
	var status: int = _prediction.install_checkpoint(view.tick,
		entity.binding._state_values(view.state), view.control_ack, view.action_ack, true)
	if status != OK:
		_runtime._typed_fail("SYNC_PREDICTION_INVALID", "Checkpoint history rejected the authoritative state")
		return
	if channel != null: channel._observe_state(1, "prediction_installed", view.tick, _runtime.current_map_epoch())
	view.reset_prediction = false
	_prediction.set_paused(false)
	_local_actions = _local_actions.filter(func(action: SimulationEntity.Action) -> bool:
		return action.sequence > view.action_ack)
	# Installing this checkpoint changes only the owner. Remote States already
	# publish their proxies at admission, even when the owner queries them.
	# A historical query view still requires the complete current-world restore.
	_project_current_collision(entity if not _historical_projection else null)


func _prediction_dependencies_clear(entity: SimulationEntity) -> bool:
	if not _entity_current(entity): return false
	var excluded := 0 if _prediction_needs_full_mask else entity.binding.client_prediction_excluded_layers
	return not collision.requires_entity_dependencies(entity, excluded)


func _record_prediction_input(entity: SimulationEntity, tick: int, controls: SimInput) -> void:
	_resume_prediction()
	if _prediction == null: return
	var status: int = _prediction.sample_input(tick, entity.binding._controls_values(controls), _control_sequence)
	if _prediction.metrics != null: _prediction.metrics.sampled(_control_sequence, status)
	if status == ERR_TIMEOUT:
		# A stale history freezes at authority and requests a new complete
		# baseline. Existing session health owns the stalled-world indication.
		var key := entity.reference._key()
		var view := _views[key]
		view.baseline = false
		view.owner_history_expired = true
		_request_baseline(key)


func _predict_tick(delta: float, tick: int, entity: SimulationEntity) -> Error:
	if not _entity_current(entity): return ERR_UNAVAILABLE
	if not _prediction_owner_ready(): return ERR_BUSY
	var initial := entity.binding._capture_state()
	var before_simulate := initial
	_prediction_query_state = initial
	_prediction_query_status = OK
	_prediction_projection_prepared = false
	_prediction_collision_used = false
	_prediction_contact_invalid = false
	var state: SimState = entity.binding._state
	# Replaying an unacknowledged logical action changes only this prediction.
	# World outputs remain authority-only, so replay cannot duplicate damage.
	for action: SimulationEntity.Action in _local_actions:
		# Unlike held Controls, each logical Action remains pending independently.
		# Coalescing Controls must not erase an earlier unacknowledged Action.
		if maxi(action.proposed_tick, _prediction.authority_tick()) != tick: continue
		var schema := entity.model_kind.command_schema(action.value)
		var payload := SimulationCodec.copy_record(action.value, schema, false) as SimCommand
		var staged := SimulationCodec.copy_record(state, entity.model_kind.state_schema, false) as SimState
		if payload == null or staged == null or not entity.model_kind.model.has_method("apply_command"):
			return _prediction_model_failed(entity, initial, "SYNC_MODEL_INVALID")
		var original := SimulationCodec._field_values(payload, schema)
		var step := _prediction_step(entity, staged, delta, tick)
		_prediction_contact_invalid = false
		var checked := _call_model_error(entity.model_kind.model, &"apply_command", [staged, payload, step])
		step._close()
		if not _entity_current(entity): return ERR_UNAVAILABLE
		if _prediction_query_status == ERR_BUSY: return _prediction_dependency_wait(entity, initial)
		if _prediction_query_status != OK: return _prediction_model_failed(entity, initial, "SYNC_MODEL_INVALID")
		if payload.get_script() != schema.record_script or not SimulationCodec._matches_values(payload, original, schema):
			return _prediction_model_failed(entity, initial, "SYNC_COMMAND_MUTATED")
		if _prediction_contact_invalid:
			_prediction_contact_invalid = false
			_log_prediction_contact_invalid("prediction_apply_command", entity.reference._key(), tick, not checked.valid)
			continue
		if not checked.valid:
			return _prediction_model_failed(entity, initial, "SYNC_MODEL_INVALID")
		if checked.error != OK: continue
		if SimulationCodec.validate(staged, entity.model_kind.state_schema, false) != OK:
			return _prediction_model_failed(entity, initial, "SYNC_STATE_INVALID")
		entity.binding._restore_state(staged)
		before_simulate = staged
		state = entity.binding._state
	var step := _prediction_step(entity, state, delta, tick)
	var controls := {}
	for key: String in entity.binding._control_fields: controls[key] = entity.binding.get(key)
	if _prediction_guard == null:
		_prediction_guard = CallbackGuard.new()
		OS.add_logger(_prediction_guard)
	var guard := _prediction_guard
	guard.failed = false
	guard.active = true
	_prediction_contact_invalid = false
	var status: int = _runtime._dispatch_move_tick(entity.binding, delta, controls, tick, step)
	guard.active = false
	var callback_failed := guard.failed
	step._close()
	if not _entity_current(entity): return ERR_UNAVAILABLE
	if _prediction_query_status == ERR_BUSY: return _prediction_dependency_wait(entity, initial)
	if _prediction_query_status != OK: return _prediction_model_failed(entity, initial, "SYNC_MODEL_INVALID")
	if _prediction_contact_invalid and (status == OK or callback_failed):
		_prediction_contact_invalid = false
		entity.binding._restore_state(before_simulate)
		_log_prediction_contact_invalid("prediction_simulate", entity.reference._key(), tick, callback_failed)
		_prediction_waiting_collision = false
		return OK
	if callback_failed or status != OK:
		return _prediction_model_failed(entity, initial, "SYNC_MODEL_INVALID")
	_prediction_waiting_collision = false
	return OK


func _prediction_dependency_wait(entity: SimulationEntity, initial: SimState) -> Error:
	if not _entity_current(entity): return ERR_UNAVAILABLE
	entity.binding._restore_state(initial)
	_prediction_waiting_collision = true
	var view: View = _views.get(entity.reference._key())
	if view != null and view.guard != null: view.guard.reset()
	if _prediction != null: _prediction.set_paused(true)
	return ERR_BUSY


func _prediction_model_failed(entity: SimulationEntity, initial: SimState, code: String) -> Error:
	if not _entity_current(entity): return ERR_UNAVAILABLE
	entity.binding._restore_state(initial)
	_runtime._typed_fail(code, "Prediction callback violated the model contract")
	return ERR_INVALID_DATA


func _project_prediction_collision(owner: SimulationEntity, tick: int, delta: float, owner_state: SimState = null, excluded_layers: int = 0) -> Error:
	if not collision.requires_entity_dependencies(owner, excluded_layers):
		return _project_prediction_owner(owner, owner_state)
	return _project_prediction_world(owner, tick, delta, owner_state, excluded_layers)


func _project_prediction_owner(owner: SimulationEntity, owner_state: SimState) -> Error:
	_prediction_missing_collision_key = ""
	var status := transaction.project_entity_current(owner, owner_state)
	if not _owner_current(): return ERR_UNAVAILABLE
	if status != OK:
		_runtime._typed_fail("SYNC_MODEL_INVALID", "Historical collision projection failed")
		return status
	_historical_projection = true
	return OK


func _project_prediction_world(owner: SimulationEntity, tick: int, delta: float, owner_state: SimState, excluded_layers: int) -> Error:
	_prediction_missing_collision_key = ""
	var historical := owner.model_kind.historical_collision or collision.has_backend(owner)
	var states: Dictionary[String, SimState] = {}
	var angular: Dictionary[String, Vector3] = {}
	for key: String in _runtime._typed_entities:
		var entity: SimulationEntity = _runtime._typed_entities[key]
		if entity == owner or not historical or not collision.queried_by(owner, entity, excluded_layers):
			states[key] = owner_state if entity == owner and owner_state != null else entity.binding._state
			continue
		var view: View = _views.get(key)
		if view == null or not view.baseline:
			_prediction_missing_collision_key = key
			return ERR_BUSY
		var sample := CollisionHistory.sample(entity, view.buffer, view.period, tick, delta)
		if sample == null:
			_prediction_missing_collision_key = key
			return ERR_BUSY
		states[key] = sample.state
		angular[key] = sample.angular_velocity
	# Publish only a complete projection; an unavailable collider must not leave
	# half the world rewound. All queries in this callback share this one view.
	var error := transaction.project_states(_runtime._typed_entities, states)
	if not _owner_current(): return ERR_UNAVAILABLE
	if error != OK:
		_runtime._typed_fail("SYNC_MODEL_INVALID", "Historical collision projection failed")
		return error
	for key: String in angular: collision.set_angular_velocity(key, angular[key])
	_historical_projection = true
	_prediction_projected_peers = true
	return OK


func _restore_prediction_collision() -> void:
	if _historical_projection and _owner_current():
		var entity := _local_entity()
		_project_current_collision(entity if _entity_current(entity) and not _prediction_projected_peers else null)


func _prediction_step(entity: SimulationEntity, state: SimState, delta: float, tick: int) -> SimulationStep:
	var step := SimulationStep.new()
	step._tick = tick
	step._delta = delta
	step._authority = false
	# The canonical identity is SDK-private and immutable; the public getter
	# detaches it. Capturing it does not lend a game argument to the runtime.
	step._entity = entity.reference
	step._physics_factory = _prediction_physics.bind(
		collision.deferred_context(entity, state, _prediction_failed, tick, delta), entity, tick, delta)
	return step


func _prediction_physics(factory: Callable, entity: SimulationEntity, tick: int, delta: float) -> SimulationPhysics:
	var excluded := entity.binding.client_prediction_excluded_layers
	if not _prepare_prediction_query(excluded, entity, tick, delta):
		var unavailable := SimulationPhysics.new()
		unavailable._close()
		return unavailable
	var query: SimulationPhysics = factory.call()
	if excluded != 0:
		query._prediction_excluded_layers = excluded
		# A trace or overlap later in this callback may need the unfiltered projection.
		query._prepare_prediction = _prepare_prediction_query.bind(entity, tick, delta)
	return query


func _prepare_prediction_query(excluded_layers: int, entity: SimulationEntity, tick: int, delta: float) -> bool:
	_prediction_collision_used = true
	if excluded_layers == 0 and entity.binding.client_prediction_excluded_layers != 0:
		_prediction_needs_full_mask = true
	if _prediction_query_status != OK: return false
	if _prediction_projection_prepared and (_prediction_prepared_exclusions & ~excluded_layers) == 0: return true
	_prediction_prepared_exclusions = excluded_layers
	# Only reuse the dependency decision within this query. A broader mask
	# later in the callback must check readiness and project again.
	var local := _local_entity()
	var scope := _prediction_collision_scope(local, excluded_layers)
	if scope == PredictionScope.BLOCKED:
		_prediction_query_status = ERR_BUSY
		return false
	if local != entity:
		_prediction_query_status = _project_prediction_collision(entity, tick, delta, _prediction_query_state, excluded_layers)
	elif scope == PredictionScope.OWNER:
		_prediction_query_status = _project_prediction_owner(entity, _prediction_query_state)
	else:
		_prediction_query_status = _project_prediction_world(entity, tick, delta, _prediction_query_state, excluded_layers)
	_prediction_projection_prepared = _prediction_query_status == OK
	if _prediction_query_status == ERR_BUSY and not _prediction_missing_collision_key.is_empty():
		var missing: View = _views.get(_prediction_missing_collision_key)
		if missing != null and missing.baseline:
			missing.baseline = false
			_request_baseline(_prediction_missing_collision_key)
	return _prediction_projection_prepared


func _prediction_failed(code: String) -> void:
	if code == "SYNC_PHYSICS_CONTACT_INVALID":
		_prediction_contact_invalid = true
		return
	if _owner_current(): _runtime._typed_fail(code, "Prediction collision query failed")


func _log_prediction_contact_invalid(phase: String, key: String, tick: int, callback_failed: bool) -> void:
	var now := Time.get_ticks_msec()
	var last: int = int(_prediction_contact_log_times.get(phase, -1))
	if _prediction_contact_log_total >= _PREDICTION_CONTACT_LOG_BURST and last >= 0 \
			and now - last < _PREDICTION_CONTACT_LOG_INTERVAL_MSEC:
		_prediction_contact_suppressed[phase] = int(_prediction_contact_suppressed.get(phase, 0)) + 1
		return
	var suppressed: int = int(_prediction_contact_suppressed.get(phase, 0))
	_prediction_contact_suppressed[phase] = 0
	_prediction_contact_log_times[phase] = now
	_prediction_contact_log_total += 1
	GameWaveLog.event(GameWaveLog.Level.WARN, "move_sync", {
		"event": "sync_physics_contact_invalid_contained",
		"role": "client",
		"phase": phase,
		"entity": key,
		"tick": tick,
		"callback_failed": callback_failed,
		"suppressed": suppressed,
	})


func process_frame(_delta: float = 0.0) -> void:
	if _stopped: return
	_drain_deferred_states()
	if not _owner_current(): return
	_recover_lifecycle()
	if not _owner_current(): return
	_flush_state_installations()
	var lead_owner := _local_entity() if _clock_recovery.adaptive_input_lead and not _runtime.multiplayer.is_server() else null
	var lead_frontier := int(NetworkTime.tick) + 1
	var lead_excluded := 0 if lead_owner == null or _prediction_needs_full_mask else lead_owner.binding.client_prediction_excluded_layers
	if _prediction != null: lead_frontier = maxi(lead_frontier, _prediction._requested_tick)
	if lead_owner != null:
		var own: View = _views.get(lead_owner.reference._key())
		_clock_recovery._lead_budget.history_span = float(lead_frontier - own.tick) if own != null and own.baseline and own.tick >= 0 else -INF
		_clock_recovery._lead_budget.collision_span = -INF
		_clock_recovery._lead_budget.available = _prediction_collision_ready(lead_excluded) and not collision.has_backend(lead_owner)
	for entity: SimulationEntity in _runtime._typed_entities.values():
		if not is_instance_valid(entity.node) or entity.node.is_queued_for_deletion():
			remove(entity, EntitySync.RemovalReason.DESTROYED)
			if _stopped: return
		if lead_owner != null and entity != lead_owner \
				and (lead_owner.model_kind.historical_collision or collision.has_backend(lead_owner)) \
				and collision.queried_by(lead_owner, entity, lead_excluded):
			var dependency: View = _views.get(entity.reference._key())
			if dependency == null or not dependency.baseline:
				_clock_recovery._lead_budget.available = false
				continue
			var query_tick := lead_frontier - 1
			var latest: int = dependency.buffer.latest_tick()
			var before: Dictionary = dependency.buffer.frame_at_or_before(entity.reference._key(), mini(query_tick, latest))
			if before.is_empty() or before.state.get("generation") != entity.reference.generation \
					or before.state.get("period") != dependency.period \
					or latest < 0 or query_tick < latest - CollisionHistory.HISTORY_TICKS:
				_clock_recovery._lead_budget.available = false
				continue
			_clock_recovery._lead_budget.collision_span = maxf(_clock_recovery._lead_budget.collision_span, float(query_tick - latest))
	_clock_recovery.regulate_input_lead(_delta)
	_prune_retired_entities(_authority_tick)
	if _runtime.multiplayer.is_server() or _authority_tick < 0: return
	if _mobile_sampler != null:
		var scope := _state_nonce
		_sample_mobile_rate()
		if not _owner_current() or _state_nonce != scope: return
	_schedule_state_recovery_retry()
	if _prediction != null and _prediction.last_error == ERR_BUSY:
		_resume_prediction()
	if _prediction != null and _prediction.last_error not in [OK, ERR_TIMEOUT, ERR_BUSY]:
		_runtime._typed_fail("SYNC_MODEL_INVALID", "Owner prediction callback failed")
		return
	var now := Time.get_ticks_usec()
	var elapsed := float(maxi(0, now - _last_process_usec)) / 1000000.0
	_last_process_usec = now
	var snapshot: Node = _runtime._snapshot
	var rtt: float = snapshot.rtt_ms()
	var target: float = _buffer.target_tick(float(NetworkTime.tick), NetworkTime.tick_factor, rtt)
	if _clock_recovery.adaptive_input_lead and _clock_recovery._timeline != null:
		target = _clock_recovery.presentation_tick() - _buffer.interpolation_delay_ticks(rtt)
	if not is_finite(_clock.tick):
		target = float(_authority_tick) - _buffer.interpolation_delay_ticks(rtt)
	# Use the snapshot driver's existing authority-backed resume policy. A local
	# clock correction alone cannot authorize a jump; lifecycle still gates events.
	var recovered: bool = _clock.recover_forward(
		float(_authority_tick) - _buffer.interpolation_delay_ticks(rtt),
		snapshot.PRESENTATION_RECOVERY_LAG_SECONDS * _buffer.tick_rate)
	var cursor: float = _clock.tick if recovered else _clock.advance(target, elapsed * NetworkTime.tickrate)
	snapshot.render_target_observed.emit(float(_authority_tick), cursor)
	if _stopped: return
	for key: String in _views:
		var entity: SimulationEntity = _runtime._typed_entities.get(key)
		var view := _views[key]
		if entity == null: continue
		if entity.controller == _runtime.multiplayer.get_unique_id():
			var values: Dictionary
			var presented_tick: int = view.tick
			if not view.baseline or (_prediction != null and not _prediction.has_baseline()):
				# The native loop may expire history after reception set view.baseline.
				# History expiry prevents replay, not display of a newer complete
				# confirmed State. Never rewind a completed prediction, authorize a
				# new period, or expose an unannounced/incomplete Character.
				if _local_entity() != entity or not view.announced or view.state == null or not _prediction_entry_ready(view):
					continue
				if view.tick <= view.presented_tick:
					# Only a detached, already displayed pose may finish settling
					# while the simulation waits for a complete new baseline.
					if view.guard != null:
						var held: Variant = view.guard.settle_waiting(view.state.position, elapsed)
						if held != null:
							var pose := entity.binding.presented_state()
							if pose != null:
								values = entity.binding._state_values(pose)
								values[OwnerGuard.POSITION] = held
								entity.binding._present_values(values, true)
								if not _owner_current(): return
					continue
				values = entity.binding._state_values(view.state)
			else:
				values = entity.binding._state_values()
				if _prediction != null:
					if not _prediction.interpolate_presentation(values, elapsed): continue
					if not _prediction._paused:
						presented_tick = _prediction._presentation_frontier if _prediction._presentation_pending else _prediction.predicted_tick()
			if view.guard != null:
				_guard_owner(view, values, elapsed, rtt, now)
			view.presented_tick = presented_tick
			entity.binding._present_values(values, true)
			if not _owner_current(): return
			if _prediction != null: _prediction.observe_presentation(values)
			continue
		if not view.baseline: continue
		var motion_fields := _NO_MOTION_FIELDS if entity.model_kind.policy.mode == SyncPolicy.Mode.SERVER_STATE \
			else entity.binding._presentation_fields
		var sample: Dictionary = view.buffer._sample_typed(key, cursor, motion_fields)
		if sample.is_empty(): continue
		if not motion_fields.is_empty():
			var properties := entity.binding._motion_properties
			for index: int in properties.size(): sample[properties[index]] = sample[motion_fields[index]]
		# _apply_state adds only scope metadata and motion aliases to the State
		# fields. Sampling already detached this dictionary from retained history;
		# transfer that fresh result instead of copying every State field again.
		sample.erase("generation")
		sample.erase("period")
		for field: StringName in entity.binding._presentation_fields: sample.erase(field)
		entity.binding._present_values(sample, true)
		if not _owner_current(): return
	_advance_lifecycle()
	if _stopped: return
	_dispatch_events(cursor)
	if _stopped: return
	_expire_events(_authority_tick)


# Only the detached owner motion sample is adjustable. Keep collision waits,
# confirmed-only fallback and all input, action and simulation paths exact.
func _guard_owner(view: View, values: Dictionary, elapsed: float, rtt: float, now_usec: int) -> void:
	if not view.baseline or _prediction == null or not _prediction.has_baseline() or _prediction._paused or view.reset_prediction:
		view.guard.reset()
		return
	var age := maxi(0, NetworkTime.tick - view.tick)
	var now := int(now_usec / 1000)
	view.guard.apply(values, view.state.position, age, NetworkTime.tickrate,
		_clock_recovery.prediction_history_limit(), input_progress_age(now), rtt, elapsed,
		_prediction.presentation_ready(), maxi(0, now - view.progress_ms)
			if _guard_seconds > 0.0 or _dual_stall_seconds > 0.0 else 0,
		view.tick, _prediction._completed_authority_tick)


func _resolve_action(resolution: Transaction.Resolution) -> void:
	var work := resolution.work
	var key := work.target._key()
	if not _action_results.has(key): _action_results[key] = {}
	var result := {"entity": key, "sequence": work.action.sequence,
		"ok": resolution.result.ok, "code": resolution.result.code, "known": true,
		"tick": maxi(_authority_tick, resolution.result.applied_tick), "expires": _authority_tick + 120}
	_action_results[key][work.action.sequence] = result
	if work.controller == 1: _receive_action_result(result)
	elif channel.is_ready(work.controller): channel.send(work.controller, "action_result", result)


func _resend_action_result(peer: int, entity: SimulationEntity, sequence: int) -> void:
	var result: Dictionary = _action_results.get(entity.reference._key(), {}).get(sequence, {})
	if result.is_empty():
		# The cursor proves retirement, but an expired receipt cannot prove
		# whether gameplay accepted or rejected it. Never invent a refusal.
		result = {"entity": entity.reference._key(), "sequence": sequence,
			"known": false, "ok": false, "code": "", "tick": _authority_tick}
	if peer == 1: _receive_action_result(result)
	else: channel.send(peer, "action_result", result)


func _receive_action_result(value: Dictionary) -> void:
	var entity := _local_entity()
	if entity == null or value.get("entity") != entity.reference._key() \
			or not _uint(value.get("sequence")) or not value.get("ok") is bool \
			or not value.get("code") is String or not value.get("known") is bool: return
	if not value.known and (value.ok or not value.code.is_empty()): return
	var sequence := int(value.sequence)
	var action: SimulationEntity.Action = _action_observations.get(sequence)
	if action == null: return
	_action_observations.erase(sequence)
	# Authority has no owner-prediction history to retain until a checkpoint.
	if _runtime.multiplayer.is_server() or not value.ok or not value.known:
		var pending: bool = _local_actions.has(action)
		_local_actions.erase(action)
		if pending and _prediction != null: _prediction.invalidate_from(action.proposed_tick)
	if value.known and not value.ok:
		var payload := SimulationCodec.copy_record(action.value, entity.model_kind.command_schema(action.value), false) as SimAction
		var failure := SessionResult.failure(value.code)
		var owner := weakref(_runtime)
		_notify_or_defer(func() -> void:
			var runtime: Node = owner.get_ref()
			if is_instance_valid(runtime): runtime.action_rejected.emit(payload, failure))


func _publish_events(events: Array[Transaction.Event]) -> void:
	for event: Transaction.Event in events:
		var relation: RefCounted = _runtime.map_relation(event.map_name)
		if relation == null: continue
		var audience: PackedInt32Array = relation.audience_for_anchor(
			Vector2(event.anchor.x, event.anchor.z), func(peer: int) -> bool:
				return _observer_ready(peer, event.map_name))
		# Capture all recipient scopes before publishing any user callback.
		for peer: int in audience:
			if peer == 1 or channel._publication_paused(peer): continue
			var visit: int = _runtime._transfer.epoch_of(peer)
			if visit <= 0: continue
			var wire := {"id": event.value.event_id, "tick": event.value.tick,
				"source": _reference_for_json(event.value.source), "kind": event.source_kind,
				"type": event.schema.type_id, "value": SimulationCodec.encode(event.value, event.schema, false),
				"map_epoch": _runtime.map_epoch(event.map_name), "recipient": channel.recipient_scope(peer),
				"visit": visit,
				"anchor": [event.anchor.x, event.anchor.y, event.anchor.z],
				"retired": not _runtime._typed_entities.has(event.value.source._key()),
				"expires": event.value.tick + 120,
				"order": int(event.value.event_id.get_slice(":", event.value.event_id.get_slice_count(":") - 1))}
			if not _event_outbox.has(peer): _event_outbox[peer] = []
			if _event_outbox[peer].size() >= 256:
				var oldest: EventDelivery = _event_outbox[peer].pop_front()
				_retire_delivery(peer, oldest)
				if not oldest.retirement_queued:
					_event_outbox.erase(peer)
					_runtime.remove_player(peer, "SYNC_EVENT_DELIVERY_FAILED", "Could not retire an overflowing event queue")
					if _stopped: return
					continue
				push_warning("[move_sync] Typed event transport budget dropped the oldest event")
			var delivery := EventDelivery.new()
			delivery.wire = wire
			delivery.anchor = Vector2(event.anchor.x, event.anchor.z)
			_event_outbox[peer].append(delivery)
			channel.send(peer, "event", wire)


func _receive_event(wire: Dictionary) -> void:
	if wire.size() != 13 or not wire.get("id") is String or not _uint(wire.get("tick")) \
			or not wire.get("kind") is String or not wire.get("type") is String \
			or not _uint(wire.get("map_epoch")) or int(wire.map_epoch) != _runtime.current_map_epoch() \
			or wire.get("recipient") != channel.recipient_scope(1) or not wire.get("retired") is bool \
			or not _uint(wire.get("visit")) or int(wire.visit) <= 0 or int(wire.visit) != _runtime._transfer._epoch \
			or not _uint(wire.get("expires")) or int(wire.expires) != int(wire.tick) + 120 \
			or not _uint(wire.get("order")) or int(wire.order) <= 0 or int(wire.order) > Transaction.MAX_OUTPUTS \
			or not wire.get("anchor") is Array or wire.anchor.size() != 3: return
	for coordinate: Variant in wire.anchor:
		if not (coordinate is float or coordinate is int) or not is_finite(float(coordinate)): return
	if int(wire.expires) < _authority_tick: return
	if _received_events.has(wire.id) or _retired_events.has(wire.id):
		channel.send(1, "event_receipt", {"id": wire.id, "retired": _retired_events.has(wire.id)})
		return
	var kind := catalog.for_id(wire.kind)
	if kind == null: return
	var schema: SimulationSchema = kind.event_schemas.get(wire.type)
	var value := SimulationCodec.decode(wire.get("value"), schema, false) as SimEvent
	var reference := _reference_from_json(wire.get("source"))
	if value == null or reference == null or reference._to_wire().runtime != channel.scope(): return
	var tick := int(wire.tick)
	if tick < _authority_tick - 120: return
	value._stamp(wire.id, tick, reference)
	_received_events[wire.id] = tick + 120
	channel.send(1, "event_receipt", {"id": wire.id, "retired": false})
	if _pending_events.size() >= 256:
		var oldest: PendingEvent = _pending_events.pop_front()
		_retired_events[oldest.value.event_id] = oldest.expires
		push_warning("[move_sync] Typed event presentation budget dropped the oldest event")
	var pending := PendingEvent.new()
	pending.value = value
	pending.schema = schema
	pending.map_epoch = int(wire.map_epoch)
	pending.expires = tick + 120
	pending.recipient = wire.recipient
	pending.ordinal = int(wire.order)
	pending.visit = int(wire.visit)
	_pending_events.append(pending)


func _receive_event_retirement(wire: Dictionary) -> void:
	if wire.size() != 5 or not wire.get("id") is String or not _uint(wire.get("expires")) \
			or not _uint(wire.get("map_epoch")) or int(wire.map_epoch) != _runtime.current_map_epoch() \
			or not _uint(wire.get("visit")) or int(wire.visit) <= 0 or int(wire.visit) != _runtime._transfer._epoch \
			or wire.get("recipient") != channel.recipient_scope(1): return
	var expires := int(wire.expires)
	if expires < _authority_tick: return
	# Record terminal permission loss before notifying/acknowledging anything.
	_retired_events[wire.id] = expires
	_received_events[wire.id] = expires
	_pending_events = _pending_events.filter(func(event: PendingEvent) -> bool:
		return event.value.event_id != wire.id)
	channel.send(1, "event_receipt", {"id": wire.id, "retired": true})


func _retire_delivery(peer: int, delivery: EventDelivery) -> void:
	delivery.retired = true
	var status: int = channel.send(peer, "event_retired", {"id": delivery.wire.id, "expires": delivery.wire.expires,
		"map_epoch": delivery.wire.map_epoch, "recipient": delivery.wire.recipient, "visit": delivery.wire.visit})
	if status == OK: delivery.retirement_queued = true


func _event_watermark_ready(peer: int) -> bool:
	# A refused reliable enqueue cannot be overtaken by a later watermark.
	# Retry or expiry must settle this before presentation can advance.
	for delivery: EventDelivery in _event_outbox.get(peer, []):
		if delivery.retired and not delivery.retirement_queued: return false
	return true


static func _reference_for_json(reference: EntityRef) -> Dictionary:
	var wire := reference._to_wire()
	wire.id = str(reference.id)
	wire.generation = str(reference.generation)
	return wire


static func _reference_from_json(raw: Variant) -> EntityRef:
	if not raw is Dictionary or not SimulationCodec._integer_string(raw.get("id")) \
			or not SimulationCodec._integer_string(raw.get("generation")): return null
	var wire: Dictionary = raw.duplicate(true)
	wire.id = wire.id.to_int()
	wire.generation = wire.generation.to_int()
	return EntityRef._from_wire(wire)


func _dispatch_events(cursor: float) -> void:
	if not _client_can_play() or _pending_events.is_empty(): return
	var due: Array[PendingEvent] = []
	var waiting: Array[PendingEvent] = []
	for event: PendingEvent in _pending_events:
		if not _event_owner_current(event): continue
		# The reliable watermark follows anchor-permission revocations at this
		# observer boundary, even when the source Node no longer exists.
		if event.value.tick <= cursor and floori(cursor) <= _lifecycle_tick: due.append(event)
		else: waiting.append(event)
	_pending_events = waiting
	due.sort_custom(func(a: PendingEvent, b: PendingEvent) -> bool:
		return a.value.tick < b.value.tick or (a.value.tick == b.value.tick and a.ordinal < b.ordinal))
	for event: PendingEvent in due:
		if _stopped or not _client_can_play(): break
		if not _event_owner_current(event): continue
		_runtime.event_received.emit(SimulationCodec.copy_record(event.value, event.schema, false) as SimEvent)


func _event_owner_current(event: PendingEvent) -> bool:
	return event.map_epoch == _runtime.current_map_epoch() and event.expires >= _authority_tick \
		and event.recipient == channel.recipient_scope(1) and event.visit == _runtime._transfer._epoch \
		and not _retired_events.has(event.value.event_id)


func _expire_events(tick: int) -> void:
	if _received_events.is_empty() and _retired_events.is_empty() and _pending_events.is_empty() \
			and _action_results.is_empty() and _event_outbox.is_empty(): return
	for id: String in _received_events.keys():
		if _received_events[id] < tick: _received_events.erase(id)
	for id: String in _retired_events.keys():
		if _retired_events[id] < tick: _retired_events.erase(id)
	var pending: Array[PendingEvent] = []
	for event: PendingEvent in _pending_events:
		if event.expires < tick:
			push_warning("[move_sync] Typed event expired before its presentation boundary")
		elif _event_owner_current(event): pending.append(event)
	_pending_events = pending
	for key: String in _action_results.keys():
		var entries: Dictionary = _action_results[key]
		for sequence: int in entries.keys():
			if entries[sequence].expires < tick: entries.erase(sequence)
		if entries.is_empty(): _action_results.erase(key)
	for peer: int in _event_outbox.keys():
		if channel._publication_paused(peer): continue
		if not channel.is_ready(peer):
			_event_outbox.erase(peer)
			continue
		var retained: Array[EventDelivery] = []
		var map_name: String = _runtime.member_map(peer)
		var relation: RefCounted = _runtime.map_relation(map_name)
		for delivery: EventDelivery in _event_outbox[peer]:
			var wire := delivery.wire
			if wire.expires < tick or wire.recipient != channel.recipient_scope(peer) \
					or wire.map_epoch != _runtime.map_epoch(map_name) \
					or wire.visit != _runtime._transfer.epoch_of(peer) or delivery.retirement_received: continue
			var eligible: bool = relation != null and peer in relation.audience_for_anchor(delivery.anchor,
				func(observer: int) -> bool: return _observer_ready(observer, map_name))
			if not eligible and not delivery.retired:
				_retire_delivery(peer, delivery)
			elif tick % 6 == 0:
				if delivery.retired: _retire_delivery(peer, delivery)
				elif not delivery.received: channel.send(peer, "event", wire)
			retained.append(delivery)
		_event_outbox[peer] = retained


# A bounded reliable manifest supplies the dependency barrier independently of
# unreliable motion. Each part stays below the negotiated transport packet cap.
const LIFECYCLE_PART_ENTRIES := 32
const LIFECYCLE_MAX_PARTS := 128
const LIFECYCLE_MAX_PENDING := 16
const LIFECYCLE_RECOVERY_RETRY_MS := 500
const LIFECYCLE_RECOVERY_TIMEOUT_MS := 5000
const LIFECYCLE_POST_RESUME_GRACE_MS := 2500
const LIFECYCLE_TRANSPORT_PAUSE_CAP_MS := 30000
const LIFECYCLE_RECOVERY_FRAME_MS := 250
const LIFECYCLE_REPLAY_PARTS_PER_TICK := 2
const LIFECYCLE_TIMEOUT_DIAGNOSTIC_LIMIT := 8


# Read the collision owner's live body index for each observer. Sending to a
# previous observer may attach/detach bodies or change AOI. Disabled bodies still
# participate, matching the original has_body-based permission contract.
func _collision_visible(peer: int, map_name: String, relation: RefCounted) -> bool:
	for reference: EntityRef in collision._references.values():
		var entity: SimulationEntity = _runtime._typed_entities.get(reference._key())
		if entity == null or entity.map_name != map_name: continue
		if collision.has_body(entity) and not relation.sees_subject(peer, entity.reference): return false
	return true


func _publish_lifecycle(commit: Transaction.Commit) -> void:
	for peer: int in _published_lifecycles.keys():
		if peer not in _runtime.multiplayer.get_peers(): _published_lifecycles.erase(peer)
	for peer: int in _runtime.multiplayer.get_peers():
		var paused := channel._publication_paused(peer)
		if paused and commit.despawns.is_empty(): continue
		var map_name: String = _runtime.member_map(peer)
		if not _observer_has_world(peer, map_name): continue
		var epoch: int = _runtime.map_epoch(map_name)
		var visit: int = _runtime._transfer.epoch_of(peer)
		var recipient: String = channel.recipient_scope(peer)
		var previous: PublishedLifecycle = _published_lifecycles.get(peer)
		var same_scope := previous != null and previous.map_name == map_name and previous.map_epoch == epoch \
			and previous.visit == visit and previous.recipient == recipient
		if paused or not _event_watermark_ready(peer):
			# The latest AOI cannot distinguish a withdrawal from destruction.
			# Entity keys include the map scope and generation.
			if same_scope:
				for reference: EntityRef in commit.despawns:
					var key := reference._key()
					if previous.periods.has(key): previous.pending_destructions[key] = true
			continue
		var relation: RefCounted = _runtime.map_relation(map_name)
		var retired: Array[String] = []
		if same_scope and not previous.pending_destructions.is_empty():
			# The reliable receiver applies these before installing the current
			# inventory. Only a complete successful send replaces the owner.
			retired.assign(previous.pending_destructions.keys())
		var map_scope := "%s:%d" % [map_name, epoch]
		for reference: EntityRef in commit.despawns:
			if reference._map_scope == map_scope:
				var key := reference._key()
				if not same_scope or not previous.pending_destructions.has(key): retired.append(key)
		var collision_ready := _collision_visible(peer, map_name, relation)
		var token: RefCounted = relation.subject_revision(peer)
		if same_scope and previous.relation_token == token and previous.collision_ready == collision_ready and retired.is_empty():
			if not _replay_lifecycle(peer, previous):
				if not _owner_current(): return
				continue
			# Reliable ordering is essential: unreliable State can establish
			# health, never permission retirement or the gameplay event frontier.
			if channel.send(peer, "lifecycle_progress", {"tick": commit.tick, "map_epoch": epoch,
				"visit": visit, "revision": previous.revision}) != OK:
				_runtime.remove_player(peer, "SYNC_LIFECYCLE_FAILED", "Could not publish the committed lifecycle frontier")
				if not _owner_current(): return
			continue
		var visible: Array = []
		var visible_keys: Array[String] = relation.visible_subject_keys(peer)
		for key: String in visible_keys:
			var period: int = relation.subject_key_period(peer, key)
			var entity: SimulationEntity = _runtime._typed_entities.get(key)
			if entity == null: continue
			visible.append([key, period, entity.model_kind.kind_id] if channel._uses_state_sets(peer) else [key, period])
		var parts := maxi(1, ceili(float(maxi(visible.size(), retired.size())) / LIFECYCLE_PART_ENTRIES))
		var revision := 1 if previous == null else previous.revision + 1
		var replay_floor := 0
		if same_scope:
			replay_floor = previous.replay_floor_revision
			for key: String in previous.periods:
				if relation.subject_key_period(peer, key) != previous.periods[key]:
					replay_floor = revision
					break
		if not retired.is_empty(): replay_floor = revision
		if parts > LIFECYCLE_MAX_PARTS or revision > MAX_CURSOR:
			_runtime.remove_player(peer, "SYNC_LIFECYCLE_OVERFLOW", "Map exceeds the negotiated lifecycle capacity")
			if not _owner_current(): return
			continue
		# A changed publication can supersede a scheduled replay before its
		# first send. Recheck the new floor and the original observer.
		var observer: StateObserver = _state_observers.get(peer)
		var restart := same_scope and previous.replay_part == 0 and previous.restart_from_revision >= replay_floor \
			and observer != null and observer.nonce == previous.restart_view
		var sent := true
		var wire_parts: Array[Dictionary] = []
		for part: int in parts:
			var start := part * LIFECYCLE_PART_ENTRIES
			var packet := {"tick": commit.tick,
				"map_epoch": epoch, "part": part, "parts": parts, "revision": revision,
				"visit": visit, "visible": visible.slice(start, start + LIFECYCLE_PART_ENTRIES),
				"retired": retired.slice(start, start + LIFECYCLE_PART_ENTRIES), "collision_ready": collision_ready}
			wire_parts.append(packet.duplicate(true))
			var status: int = channel.send(peer, "lc_replay" if restart and part == 0 else "lifecycle", packet)
			if status != OK:
				sent = false
				_runtime.remove_player(peer, "SYNC_LIFECYCLE_FAILED", "Could not publish the committed lifecycle barrier")
				if not _owner_current(): return
				break
		if sent:
			var published := PublishedLifecycle.new()
			published.visible_keys = visible_keys
			for item: Array in visible: published.periods[item[0]] = item[1]
			# String keys and integer periods form an immutable delivery scope.
			published.periods.make_read_only()
			published.revision = revision
			published.relation_token = token
			published.map_name = map_name
			published.map_epoch = epoch
			published.visit = visit
			published.recipient = recipient
			published.collision_ready = collision_ready
			published.wire_parts = wire_parts
			published.replay_floor_revision = replay_floor
			published.replay_after_ms = previous.replay_after_ms if previous != null else 0
			_published_lifecycles[peer] = published


func _lifecycle_requested(peer: int, value: Dictionary, restart := false) -> void:
	if not channel._uses_state_sets(peer) or value.size() != 4 \
			or not value.get("view") is String or not Channel.Packets.valid_nonce(value.view) \
			or not _uint(value.get("map_epoch")) or not _uint(value.get("visit")) \
			or not _uint(value.get("revision")): return
	var manifest: PublishedLifecycle = _published_lifecycles.get(peer)
	var observer: StateObserver = _state_observers.get(peer)
	if manifest == null or observer == null or observer.nonce != value.view \
			or value.map_epoch != manifest.map_epoch or value.visit != manifest.visit \
			or value.revision > manifest.revision \
			or value.revision < manifest.replay_floor_revision \
			or not _state_publication_current(peer, observer, manifest): return
	var now := Time.get_ticks_msec()
	if manifest.replay_part >= 0 or now < manifest.replay_after_ms: return
	manifest.replay_after_ms = now + LIFECYCLE_RECOVERY_RETRY_MS
	manifest.restart_from_revision = int(value.revision) if restart else -1
	manifest.restart_view = value.view if restart else ""
	manifest.replay_part = 0


func _replay_lifecycle(peer: int, manifest: PublishedLifecycle) -> bool:
	if manifest.replay_part < 0: return true
	for _part: int in LIFECYCLE_REPLAY_PARTS_PER_TICK:
		var observer: StateObserver = _state_observers.get(peer)
		if observer == null or not _state_publication_current(peer, observer, manifest): return false
		if manifest.replay_part >= manifest.wire_parts.size():
			manifest.replay_part = -1
			break
		var packet: Dictionary = manifest.wire_parts[manifest.replay_part].duplicate(true)
		var restart := manifest.replay_part == 0 and manifest.restart_from_revision >= manifest.replay_floor_revision \
			and observer.nonce == manifest.restart_view
		manifest.replay_part += 1
		var status: int = channel.send(peer, "lc_replay" if restart else "lifecycle", packet)
		if status != OK:
			if _state_publication_current(peer, observer, manifest):
				if status == ERR_BUSY:
					manifest.replay_part -= 1
				else:
					_runtime.remove_player(peer, "SYNC_LIFECYCLE_FAILED", "Could not replay the committed lifecycle barrier")
			return false
	# The last send can replace the peer too. Do not let the caller relabel the
	# old publication's following progress with that replacement's recipient.
	var observer: StateObserver = _state_observers.get(peer)
	return observer != null and _state_publication_current(peer, observer, manifest)


func _lifecycle_now_ms() -> int:
	return Time.get_ticks_msec()


# Observations between polls sample the same bounded interval. Only the
# recovery poll commits it, even when several inventories arrive together.
func _lifecycle_service_ms(now: int) -> int:
	if channel != null and (channel._publication_paused(1) or (channel._transport_recovering(1) and _lifecycle_transport_pause_ms < LIFECYCLE_TRANSPORT_PAUSE_CAP_MS)):
		return _lifecycle_recovery_elapsed_ms
	var anchor := _lifecycle_recovery_polled_ms
	if _lifecycle_transport_paused and channel != null:
		var bound_ms: int = channel._transport_route_bound_ms(1)
		anchor = clampi(bound_ms, anchor, now) if bound_ms >= 0 else now
	return _lifecycle_recovery_elapsed_ms + clampi(now - anchor, 0, LIFECYCLE_RECOVERY_FRAME_MS)


func _note_lifecycle_gap(revision: int) -> void:
	if _authority or (not _lifecycle_deadlines.is_empty() and revision <= _lifecycle_recovery_target_revision): return
	var now := _lifecycle_now_ms()
	if _lifecycle_recovery_started_ms < 0:
		_lifecycle_recovery_started_ms = now
		_lifecycle_recovery_polled_ms = now
		_lifecycle_recovery_elapsed_ms = 0
		_lifecycle_transport_pause_ms = 0
	var stamp := _lifecycle_service_ms(now)
	if not _lifecycle_deadlines.is_empty():
		stamp = maxi(stamp, int(_lifecycle_deadlines.keys().back()))
	_lifecycle_deadlines[stamp] = revision
	_lifecycle_recovery_target_revision = revision


func _oldest_lifecycle_gap_ms() -> int:
	for stamp: int in _lifecycle_deadlines: return stamp
	return 0


func _lifecycle_stamp_credit(stamp: int) -> int:
	return _lifecycle_resume_credits.get(stamp, 0)


func _recover_lifecycle() -> void:
	if _authority or not _owner_current(): return
	if _lifecycle_assembly != null: _note_lifecycle_gap(_lifecycle_assembly.revision)
	if _lifecycle_recovery_started_ms < 0 or channel == null: return
	var now := _lifecycle_now_ms()
	if channel._publication_paused(1):
		_lifecycle_recovery_polled_ms = now
		return
	var transport_recovering := channel._transport_recovering(1)
	if transport_recovering and _lifecycle_transport_pause_ms < LIFECYCLE_TRANSPORT_PAUSE_CAP_MS:
		if _lifecycle_transport_paused:
			_lifecycle_transport_pause_ms = mini(LIFECYCLE_TRANSPORT_PAUSE_CAP_MS,
				_lifecycle_transport_pause_ms + clampi(now - _lifecycle_recovery_polled_ms, 0, LIFECYCLE_RECOVERY_FRAME_MS))
		_lifecycle_transport_paused = true
		_lifecycle_recovery_polled_ms = now
		if _lifecycle_transport_pause_ms < LIFECYCLE_TRANSPORT_PAUSE_CAP_MS:
			return
	_retire_coalesced_waits()
	var route_rebound := false
	if _lifecycle_transport_paused:
		_lifecycle_transport_paused = false
		var bound_ms: int = channel._transport_route_bound_ms(1)
		if not transport_recovering and bound_ms >= 0:
			route_rebound = true
			_lifecycle_transport_pause_ms = 0
			_lifecycle_recovery_polled_ms = clampi(bound_ms, _lifecycle_recovery_polled_ms, now)
			for stamp: int in _lifecycle_deadlines:
				if _lifecycle_resume_credits.has(stamp): continue
				var prior_age := maxi(0, _lifecycle_recovery_elapsed_ms - stamp)
				var remaining := maxi(0, LIFECYCLE_RECOVERY_TIMEOUT_MS - prior_age)
				if remaining < LIFECYCLE_POST_RESUME_GRACE_MS:
					# One bounded post-resume service floor per gap so silence preceding
					# UDP handoff cannot immediately expire before resumed replies arrive.
					_lifecycle_resume_credits[stamp] = mini(prior_age, LIFECYCLE_POST_RESUME_GRACE_MS - remaining)
		else:
			_lifecycle_recovery_polled_ms = now
	_lifecycle_recovery_elapsed_ms = _lifecycle_service_ms(now)
	_lifecycle_recovery_polled_ms = now
	if _lifecycle_deadlines.is_empty(): return
	var oldest := _oldest_lifecycle_gap_ms()
	var raw_age := maxi(0, _lifecycle_recovery_elapsed_ms - oldest)
	var credit := _lifecycle_stamp_credit(oldest)
	var age := maxi(0, raw_age - credit)
	if age >= LIFECYCLE_RECOVERY_TIMEOUT_MS:
		_emit_lifecycle_timeout_diagnostics(age, now)
		if _owner_current():
			_runtime._typed_fail("SYNC_LIFECYCLE_TIMEOUT", "Entity inventory or initial State could not be restored; re-enter the game")
		return
	if not channel._uses_state_sets(1): return
	var manifest_missing := _lifecycle_assembly != null or _state_set_manifest == null \
		or _state_set_manifest.revision < _lifecycle_recovery_target_revision
	var sent_state_recovery := false
	if route_rebound and not _state_recovering.is_empty():
		for key: String in _state_recovering.keys():
			var view: View = _views.get(key)
			var rec: Recovery = _state_recovering[key]
			if _retired_entities.has(key) or (view != null and view.baseline
					and (view.period > rec.period or (view.period == rec.period and view.tick >= rec.minimum_tick))):
				_state_recovering.erase(key)
		if not _state_recovering.is_empty():
			if _state_nonce.is_empty(): _state_nonce = Crypto.new().generate_random_bytes(16).hex_encode()
			for recovery: Recovery in _state_recovering.values():
				recovery.last_sent_tick = -1
			_send_state_set_request()
			sent_state_recovery = true
			if not _owner_current(): return
	if not manifest_missing: return
	if not route_rebound and (raw_age < LIFECYCLE_RECOVERY_RETRY_MS or now - _lifecycle_request_sent_ms < LIFECYCLE_RECOVERY_RETRY_MS): return
	if _state_nonce.is_empty(): _state_nonce = Crypto.new().generate_random_bytes(16).hex_encode()
	_lifecycle_request_sent_ms = now
	var nonce := _state_nonce
	var epoch: int = _runtime.current_map_epoch()
	var visit: int = _runtime._transfer._epoch
	# The original subscription can be lost with the first metadata. Register
	# the same observer idempotently before asking it to replay that inventory.
	if not sent_state_recovery:
		_send_recovery_request([])
		if not _owner_current() or _state_nonce != nonce or _runtime.current_map_epoch() != epoch \
				or _runtime._transfer._epoch != visit: return
	# Backpressure can refuse a request. Retry within the original deadline,
	# without treating local submission as a received or applied manifest.
	# Opt in only for superseded prefixes. Older servers can still repair
	# exact revisions. Only the authority knows about missed retirements.
	var restart := _lifecycle_assembly != null and _lifecycle_recovery_target_revision > _lifecycle_assembly.revision
	channel.send(1, "lifecycle_restart_request" if restart else "lifecycle_request", {"view": nonce, "map_epoch": epoch,
		"visit": visit, "revision": _lifecycle_revision})


func _receive_lifecycle_progress(value: Dictionary) -> void:
	if value.size() != 4 or not _uint(value.get("tick")) or not _uint(value.get("map_epoch")) \
		or int(value.map_epoch) != _runtime.current_map_epoch() or not _uint(value.get("visit")) \
		or int(value.visit) != _runtime._transfer._epoch or not _uint(value.get("revision")) \
		or value.revision < 1 or value.tick <= _lifecycle_tick: return
	# An unknown or incomplete revision cannot grant prediction/event readiness.
	# Keep at most the existing bounded pending manifests; progress is coalesced.
	if _lifecycle_assembly != null:
		if value.revision >= _lifecycle_assembly.revision: _note_lifecycle_gap(int(value.revision))
		return
	if not _lifecycle_pending.is_empty():
		var pending := _lifecycle_pending.back()
		if pending.revision != int(value.revision) or value.tick < pending.tick:
			if value.revision > pending.revision: _note_lifecycle_gap(int(value.revision))
			return
		pending.tick = int(value.tick)
		_authority_tick = maxi(_authority_tick, int(value.tick))
		_advance_lifecycle()
	elif int(value.revision) == _lifecycle_revision and _lifecycle_applied != null:
		_authority_tick = maxi(_authority_tick, int(value.tick))
		# A native replica can reenter/recover within the same relation period.
		# The applied manifest still requires its current baselines; a compact
		# watermark cannot substitute for one lost in the meantime.
		_lifecycle_applied.tick = int(value.tick)
		_lifecycle_pending.append(_lifecycle_applied)
		_advance_lifecycle()
	elif value.revision > _lifecycle_revision:
		_note_lifecycle_gap(int(value.revision))


func _receive_lifecycle(value: Dictionary, restart := false) -> void:
	if restart and (value.get("part") != 0 or not channel._uses_state_sets(1)): return
	if value.size() != 9 or not _uint(value.get("revision")) or value.revision < 1 \
			or value.revision <= _lifecycle_revision or not _uint(value.get("tick")) or not _uint(value.get("map_epoch")) \
			or int(value.map_epoch) != _runtime.current_map_epoch() \
			or not _uint(value.get("visit")) or int(value.visit) != _runtime._transfer._epoch \
			or not _uint(value.get("part")) or not _uint(value.get("parts")) \
			or value.parts < 1 or value.parts > LIFECYCLE_MAX_PARTS or value.part >= value.parts \
			or not value.get("collision_ready") is bool \
			or not value.get("visible") is Array or not value.get("retired") is Array \
			or value.visible.size() > LIFECYCLE_PART_ENTRIES or value.retired.size() > LIFECYCLE_PART_ENTRIES:
		return
	if int(value.tick) <= _lifecycle_tick: return
	for item: Variant in value.visible:
		if not item is Array or item.size() != (3 if channel._uses_state_sets(1) else 2) \
				or not item[0] is String or item[0].length() > 2300 or not _uint(item[1]): return
		if channel._uses_state_sets(1) and (not item[2] is String or catalog == null or catalog.for_id(item[2]) == null): return
	for key: Variant in value.retired:
		if not key is String or key.length() > 2300: return
	var frame := _lifecycle_assembly
	if value.part == 0:
		if not _lifecycle_pending.is_empty() and (value.tick <= _lifecycle_pending.back().tick \
				or value.revision <= _lifecycle_pending.back().revision): return
		if frame != null:
			if value.tick <= frame.tick or value.revision <= frame.revision \
					or value.map_epoch != frame.map_epoch or value.visit != frame.visit: return
			if not restart:
				_note_lifecycle_gap(int(value.revision))
				return
		# Validate a replacement in isolation. No partial inventory can grant
		# readiness, retire a replica or discharge an outstanding deadline.
		frame = Lifecycle.new()
		frame.revision = int(value.revision)
		frame.tick = int(value.tick)
		frame.state_tick = int(value.tick)
		frame.map_epoch = int(value.map_epoch)
		frame.visit = int(value.visit)
		frame.parts = int(value.parts)
		frame.collision_ready = value.collision_ready
	if frame == null or frame.tick != int(value.tick) or frame.revision != int(value.revision) \
			or frame.map_epoch != int(value.map_epoch) or frame.visit != int(value.visit) or frame.next_part != int(value.part) \
			or frame.parts != int(value.parts) or frame.collision_ready != value.collision_ready: return
	for item: Array in value.visible:
		if frame.visible.has(item[0]): return
		frame.visible[item[0]] = int(item[1])
		if channel._uses_state_sets(1): frame.kinds[item[0]] = item[2]
	for key: String in value.retired:
		if key in frame.retired: return
		frame.retired.append(key)
	frame.next_part += 1
	if value.part == 0:
		_lifecycle_assembly = frame
		_note_lifecycle_gap(frame.revision)
	if frame.next_part < frame.parts: return
	_lifecycle_assembly = null
	_authority_tick = maxi(_authority_tick, frame.tick)
	for key: String in frame.retired:
		_retired_entities[key] = frame.tick
		var entity: SimulationEntity = _runtime._typed_entities.get(key)
		if entity == null: continue
		if is_instance_valid(entity.node):
			entity.node.set_meta(&"_typed_removal_reason", EntitySync.RemovalReason.DESTROYED)
			_runtime._set_shown(entity.node, false)
			if not _entity_current(entity): return
		remove(entity, EntitySync.RemovalReason.DESTROYED)
		if _stopped or frame.map_epoch != _runtime.current_map_epoch() or frame.visit != _runtime._transfer._epoch: return
	if _lifecycle_pending.size() >= LIFECYCLE_MAX_PENDING:
		_runtime._typed_fail("SYNC_LIFECYCLE_OVERFLOW", "Entity lifecycle did not catch up to authority")
		return
	if channel != null and channel._uses_state_sets(1):
		# Complete metadata replaces admission membership independently of the frontier.
		# Reliable event retirements precede it on this same ordered stream.
		var previous := _state_set_manifest
		_state_set_manifest = frame
		# Keep the oldest finite permission fence and coalesce only newer ones.
		# Continuous new replicas must not replace an unfinished oldest fence.
		if _lifecycle_pending.size() > 1: _lifecycle_pending.resize(1)
		for key: String in _state_recovering.keys():
			if not frame.visible.has(key): _state_recovering.erase(key)
		# A reliable baseline may have arrived before the multipart manifest.
		# Request the current set again rather than trusting an ordinary State.
		for key: String in frame.visible:
			var view: View = _views.get(key)
			if view == null or not view.baseline or view.period != frame.visible[key]:
				# A replacement may cover an unknown prefix. Until this key is
				# installed, retain the earliest possible missing revision.
				if view == null or not view.lifecycle_installed(frame.visible[key]):
					frame.missing_from[key] = previous.missing_from.get(key, previous.revision + 1) if previous != null else 1
				_request_baseline(key)
	_lifecycle_pending.append(frame)
	_advance_lifecycle()
	_drain_deferred_states()


func _retire_lifecycle_waits(through: int) -> void:
	while not _lifecycle_deadlines.is_empty():
		var stamp := _oldest_lifecycle_gap_ms()
		if _lifecycle_deadlines[stamp] > through: break
		_lifecycle_deadlines.erase(stamp)
		_lifecycle_resume_credits.erase(stamp)


func _retire_coalesced_waits() -> void:
	var current := _state_set_manifest
	if current == null or _lifecycle_pending.is_empty() or _lifecycle_deadlines.is_empty(): return
	# Only retire timers below the oldest real permission fence. Never move
	# the installed tick, collision barrier or gameplay readiness here.
	var through := _lifecycle_pending[0].revision - 1
	if _lifecycle_deadlines[_oldest_lifecycle_gap_ms()] > through: return
	for key: String in current.missing_from:
		if _retired_entities.has(key): continue
		var view: View = _views.get(key)
		if view == null or not view.lifecycle_installed(current.visible[key]):
			through = mini(through, current.missing_from[key] - 1)
			if through <= _lifecycle_revision: return
	_retire_lifecycle_waits(through)


func _advance_lifecycle() -> void:
	while not _lifecycle_pending.is_empty():
		var pending := _lifecycle_pending[0]
		var current := _state_set_manifest
		var newer_inventory := current != null and current.revision > pending.revision \
			and current.map_epoch == pending.map_epoch and current.visit == pending.visit
		var complete := true
		for key: String in pending.visible:
			if _retired_entities.has(key): continue
			# A complete inventory can withdraw visibility without destroying
			# the entity. A still-visible replica owes its baseline as before.
			if newer_inventory and not current.visible.has(key): continue
			var view: View = _views.get(key)
			if view == null or not view.lifecycle_installed(pending.visible[key]):
				complete = false
				break
		if not complete:
			_note_lifecycle_gap(pending.revision)
			break
		_lifecycle_tick = maxi(_lifecycle_tick, pending.tick)
		_lifecycle_revision = pending.revision
		_lifecycle_applied = pending
		_collision_ready = pending.collision_ready
		_lifecycle_pending.pop_front()
		_retire_lifecycle_waits(_lifecycle_revision)
	if _lifecycle_assembly == null and _lifecycle_pending.is_empty() \
			and _lifecycle_revision >= _lifecycle_recovery_target_revision:
		_lifecycle_recovery_started_ms = -1
		_lifecycle_recovery_polled_ms = 0
		_lifecycle_recovery_elapsed_ms = 0
		_lifecycle_transport_paused = false
		_lifecycle_transport_pause_ms = 0
		_lifecycle_resume_credits.clear()
		_lifecycle_deadlines.clear()
		_lifecycle_recovery_target_revision = 0
	_resume_prediction()


# Read-only bounded diagnostic snapshot emitted immediately before terminal
# SYNC_LIFECYCLE_TIMEOUT. Never mutates simulation, transport or recovery state.
func _lifecycle_timeout_diagnostics(age: int, now: int) -> Dictionary:
	var local_peer := _runtime.multiplayer.get_unique_id() if _runtime.is_inside_tree() and _runtime.multiplayer != null and _runtime.multiplayer.has_multiplayer_peer() else 0
	var clock: Node = _runtime.get_node_or_null("/root/NetworkTime") if _runtime.is_inside_tree() else null
	var missing_entities: Array[Dictionary] = []
	var missing_count := 0
	var has_unspawned := false
	var has_missing_baseline := false
	var has_period_mismatch := false
	if not _lifecycle_pending.is_empty():
		var pending := _lifecycle_pending[0]
		var current := _state_set_manifest
		var newer_inventory := current != null and current.revision > pending.revision \
			and current.map_epoch == pending.map_epoch and current.visit == pending.visit
		for key: String in pending.visible:
			if _retired_entities.has(key): continue
			if newer_inventory and not current.visible.has(key): continue
			var expected_period: int = pending.visible[key]
			var entity: SimulationEntity = _runtime._typed_entities.get(key)
			var view: View = _views.get(key)
			if view != null and view.lifecycle_installed(expected_period): continue
			missing_count += 1
			if entity == null or view == null: has_unspawned = true
			elif not view.baseline: has_missing_baseline = true
			else: has_period_mismatch = true
			if missing_entities.size() >= LIFECYCLE_TIMEOUT_DIAGNOSTIC_LIMIT: continue
			var role := "unspawned"
			if entity != null:
				role = "server_entity" if entity.controller == 0 else ("local" if local_peer > 0 and entity.controller == local_peer else "remote_character")
			var kind_id := str(pending.kinds.get(key, entity.model_kind.kind_id if entity != null and entity.model_kind != null else ""))
			missing_entities.append({
				"kind": kind_id.left(64),
				"role": role,
				"spawned": entity != null,
				"has_view": view != null,
				"view_baseline": view != null and view.baseline,
				"view_period": view.period if view != null else -1,
				"expected_period": expected_period,
				"view_tick": view.tick if view != null else -1,
				"recovering": _state_recovering.has(key),
			})
	var cause := "unknown"
	if missing_count > 0:
		if has_unspawned: cause = "entity_not_spawned"
		elif has_missing_baseline: cause = "baseline_missing"
		elif has_period_mismatch: cause = "period_mismatch"
	elif _lifecycle_assembly != null: cause = "assembly_incomplete"
	elif _state_set_manifest == null or _state_set_manifest.revision < _lifecycle_recovery_target_revision: cause = "manifest_missing"
	var channel_valid := is_instance_valid(channel)
	var delivery: SessionTransport = channel._delivery if channel_valid and is_instance_valid(channel._delivery) else null
	var delivery_streams := {}
	if delivery != null:
		var reliable_obs := delivery._reliable.observation(1, now)
		var window_obs := delivery._window.observation(1, now)
		if reliable_obs.has("sdk.reliable") or delivery._reliable.policies.has("sdk.reliable"):
			var rrow: Dictionary = reliable_obs.get("sdk.reliable", {})
			delivery_streams["sdk.reliable"] = {
				"active": not rrow.is_empty(),
				"data_sent": int(rrow.get("data_sent", 0)),
				"data_received": int(rrow.get("data_received", 0)),
				"messages_received": int(rrow.get("messages_received", 0)),
				"batches_submitted": int(rrow.get("batches_submitted", 0)),
				"confirmed_sequence": int(rrow.get("confirmed_sequence", 0)),
				"pending_batches": int(rrow.get("pending_batches", 0)),
				"recovery_pending": bool(rrow.get("recovery_pending", false)),
				"no_update_ms": rrow.get("no_update_ms"),
			}
		for stream: String in ["sdk.recovery", "sdk.state", "sdk.controls", "sdk.installation"]:
			var configured := delivery._window._policies.has(stream)
			if not window_obs.has(stream) and not configured: continue
			var row: Dictionary = window_obs.get(stream, {})
			var mode: int = int(delivery._window._policies[stream].mode) if configured else int(row.get("mode", -1))
			var window_ack := mode == DeliveryPolicy.Mode.WINDOW_ACK
			delivery_streams[stream] = {
				"active": not row.is_empty(),
				"data_sent": int(row.get("data_sent", 0)),
				"data_received": int(row.get("data_received", 0)),
				"messages_received": int(row.get("messages_received", 0)),
				"batches_submitted": int(row.get("batches_submitted", 0)),
				"batches_acked": int(row.get("batches_acked", 0)) if window_ack else null,
				"expired_unconfirmed": int(row.get("expired_unconfirmed", 0)) if window_ack else null,
				"pending_batches": int(row.get("pending_batches", 0)),
				"duplicate_fragments": int(row.get("duplicate_fragments", 0)),
				"stale_fragments": int(row.get("stale_fragments", 0)),
				"no_update_ms": row.get("no_update_ms"),
			}
	var provider: Variant = _runtime.get("transfer_diagnostic_context")
	var context: MapTransferDiagnosticContext = provider.call() if provider is Callable and provider.is_valid() else null
	var record := context.to_wire() if context != null else {}
	var applied_credit := _lifecycle_stamp_credit(_oldest_lifecycle_gap_ms()) if not _lifecycle_deadlines.is_empty() else 0
	record.merge({
		"event": "gamewave.sync_health",
		"event_type": "sync_lifecycle_timeout",
		"level": "WARN",
		"log_level": "WARN",
		"component": "sync",
		"schema_version": 1,
		"source_role": "client",
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"monotonic_ms": now,
		"cause": cause,
		"age_ms": age,
		"elapsed_ms": _lifecycle_recovery_elapsed_ms,
		"resume_credit_ms": applied_credit,
		"resume_grace_used": applied_credit > 0,
		"lifecycle_revision": _lifecycle_revision,
		"target_revision": _lifecycle_recovery_target_revision,
		"manifest_revision": _state_set_manifest.revision if _state_set_manifest != null else 0,
		"pending_count": _lifecycle_pending.size(),
		"assembly_revision": _lifecycle_assembly.revision if _lifecycle_assembly != null else 0,
		"assembly_next_part": _lifecycle_assembly.next_part if _lifecycle_assembly != null else 0,
		"assembly_parts": _lifecycle_assembly.parts if _lifecycle_assembly != null else 0,
		"authority_tick": _authority_tick,
		"lifecycle_tick": _lifecycle_tick,
		"last_observed_state_tick": _last_observed_state_tick,
		"local_tick": int(clock.tick) if clock != null else -1,
		"map_name": str(_runtime.call("current_map")).left(160) if _runtime.has_method("current_map") else "",
		"map_epoch": _runtime.current_map_epoch(),
		"visit": _runtime._transfer._epoch if _runtime._transfer != null else -1,
		"typed_ready": channel_valid and channel.is_ready(1),
		"delivery_ready": delivery != null and delivery.is_ready(1),
		"reliable_recovering": delivery != null and delivery._reliable_recovering(1),
		"udp_recovering": channel_valid and channel._transport_recovering(1),
		"state_recovering_count": _state_recovering.size(),
		"deferred_count": _deferred_states.size(),
		"retired_count": _retired_entities.size(),
		"missing_count": missing_count,
		"omitted_missing_count": maxi(0, missing_count - missing_entities.size()),
		"missing_entities": missing_entities,
		"state_reject_counts": _state_reject_counts.duplicate(),
		"delivery_streams": delivery_streams,
	})
	return record


func _emit_lifecycle_timeout_diagnostics(age: int, now: int) -> void:
	if _lifecycle_timeout_emitted: return
	_lifecycle_timeout_emitted = true
	var record := _lifecycle_timeout_diagnostics(age, now)
	preload("../monitoring/sdk_log.gd").event(GameWaveLog.Level.WARN, "sync", record)
	var metrics := SessionMetrics.instance()
	if metrics != null and metrics._submit_lifetime("gamewave.sync_health", record, true):
		return
	var platform: Node = _runtime.get_node_or_null("/root/Platform") if is_instance_valid(_runtime) and _runtime.is_inside_tree() else null
	var sink: Variant = platform.get("telemetry") if platform != null else null
	if sink is Object and (metrics == null or metrics._finished or metrics._sink != sink):
		if sink.has_method("register_default_separate_host_event_names"):
			sink.call("register_default_separate_host_event_names", ["gamewave.sync_health"])
		if sink.has_method("record_event"):
			sink.call("record_event", "gamewave.sync_health", record)


## The existing session watchdog combines downstream progress with this age.
## Only an advancing authority ACK resets the outstanding-input window.
func input_progress_age(now: int) -> int:
	var entity := _local_entity()
	var own: View = _views.get(entity.reference._key()) if entity != null else null
	if own == null or _local_controls == null or _input_first_send_ms == 0 or _control_sequence <= own.control_ack: return -1
	return maxi(0, now - maxi(_input_first_send_ms, _input_progress_ms))

func owner_dual_stall_held() -> bool:
	var entity := _local_entity()
	var own: View = _views.get(entity.reference._key()) if entity != null else null
	return own != null and own.guard != null and own.guard.dual_stall_held()


# Only sampled on a health transition, never serialized per input or frame.
func _input_diagnostics() -> Dictionary:
	var entity := _local_entity()
	var own: View = _views.get(entity.reference._key()) if entity != null else null
	var record := {"local_tick": NetworkTime.tick, "input_sequence": _control_sequence,
		"sent_sequence": _input_last_sent_sequence, "last_send_error": _input_last_send_error,
		"ack_sequence": own.control_ack if own != null else -1,
		"owner_state_tick": own.tick if own != null else -1,
		"lifecycle_tick": _lifecycle_tick,
		"owner_state_age_ticks": NetworkTime.tick - own.tick if own != null and own.tick >= 0 else -1,
		"history_limit_ticks": _clock_recovery.prediction_history_limit(),
		"channel_ready": channel != null and channel.is_ready(1),
		"has_baseline": own != null and own.baseline, "has_controls": _local_controls != null}
	# The session record already carries authority_tick; add the local clock view.
	record.merge(_clock_recovery.clock_diagnostics())
	if entity != null:
		record.merge({"peer_id": entity.controller, "map_name": entity.map_name.left(160),
			"entity_id": entity.reference.id, "entity_generation": entity.reference.generation})
	return record


func reset_input_health(now: int) -> void:
	_input_progress_ms = now


func prediction_exhausted() -> bool:
	if _stopped or _authority: return false
	var entity := _local_entity()
	if not _entity_current(entity): return false
	var own: View = _views.get(entity.reference._key())
	if own == null or not own.announced: return false
	# Packet/ACK progress does not make an expired owner checkpoint usable.
	return NetworkTime.tick - own.tick >= _clock_recovery.prediction_history_limit() \
		or (_prediction != null and _prediction_owner_ready() and _prediction.is_exhausted())


func _prediction_owner_ready() -> bool:
	var entity := _local_entity()
	if not _entity_current(entity): return false
	var own: View = _views.get(entity.reference._key())
	if own == null or not own.baseline: return false
	if not own.announced or own.reset_prediction:
		return _prediction_entry_ready(own)
	return true


func _prediction_entry_ready(own: View) -> bool:
	var entity := _local_entity()
	if channel != null and channel._uses_state_sets(1):
		return entity != null and own.prediction_fence_tick >= 0 and _lifecycle_assembly == null \
			and _state_set_manifest != null and _state_set_manifest.visible.get(entity.reference._key(), -1) == own.period
	return entity != null and own.prediction_fence_tick >= 0 \
		and _lifecycle_tick >= own.prediction_fence_tick and _lifecycle_pending.is_empty() \
		and _lifecycle_assembly == null and _lifecycle_applied != null \
		and _lifecycle_applied.visible.get(entity.reference._key(), -1) == own.period


enum PredictionScope { BLOCKED, OWNER, WORLD }


func _prediction_collision_ready(excluded_layers: int = 0) -> bool:
	return _prediction_collision_scope(_local_entity(), excluded_layers) != PredictionScope.BLOCKED


func _prediction_collision_scope(entity: SimulationEntity, excluded_layers: int) -> PredictionScope:
	if not _entity_current(entity): return PredictionScope.BLOCKED
	if not collision.requires_entity_dependencies(entity, excluded_layers):
		return PredictionScope.OWNER if _prediction_owner_ready() else PredictionScope.BLOCKED
	return PredictionScope.WORLD if _prediction_peers_ready(entity, excluded_layers) else PredictionScope.BLOCKED


func _prediction_peers_ready(entity: SimulationEntity, excluded_layers: int) -> bool:
	if channel != null and channel._uses_state_sets(1):
		if not _entity_current(entity) or not _prediction_owner_ready() or _lifecycle_assembly != null: return false
		var manifest := _state_set_manifest
		if manifest == null or not manifest.collision_ready: return false
		for key: String in manifest.visible:
			if key == entity.reference._key() or _retired_entities.has(key): continue
			var kind := catalog.for_id(manifest.kinds.get(key, "")) if catalog != null else null
			if not collision.kind_queried_by(entity, kind, excluded_layers): continue
			var view: View = _views.get(key)
			var candidate: SimulationEntity = _runtime._typed_entities.get(key)
			if view == null or candidate == null or not view.baseline or view.period != manifest.visible[key]: return false
		return true
	if not _entity_current(entity) or not _collision_ready or not _lifecycle_pending.is_empty() or _lifecycle_assembly != null: return false
	var own: View = _views.get(entity.reference._key())
	if own == null or not own.baseline or _lifecycle_tick < own.tick: return false
	for key: String in _views:
		var view: View = _views[key]
		if view.baseline: continue
		var candidate: SimulationEntity = _runtime._typed_entities.get(key)
		if excluded_layers != 0 and candidate != null and not collision.has_backend(entity) \
				and collision.queried_by(entity, candidate) and not collision.queried_by(entity, candidate, excluded_layers):
			continue
		return false
	return true


func _resume_prediction() -> void:
	if not _owner_current() or _runtime.multiplayer.is_server(): return
	var entity := _local_entity()
	# Entry readiness follows the negotiated policy; collision queries retain
	# their own dependency barrier even when visual baselines are still pending.
	if entity != null and _views.has(entity.reference._key()) and _lifecycle_assembly == null:
		var view := _views[entity.reference._key()]
		if view.baseline and not view.announced and _prediction_entry_ready(view):
			_announce_view(entity, view)
			if _stopped: return
	if not _prediction_owner_ready() or (_prediction_waiting_collision and not _prediction_collision_ready(_prediction_prepared_exclusions)):
		if _prediction != null and _prediction.set_paused(true):
			if entity != null and _views.has(entity.reference._key()):
				entity.binding._restore_state(_views[entity.reference._key()].state)
		return
	var own := _views[entity.reference._key()]
	if _prediction == null or own.reset_prediction or own.tick > _prediction.authority_tick():
		_install_prediction_checkpoint(entity, own, _prediction == null or own.reset_prediction)
	elif _prediction != null:
		_prediction.set_paused(false)



func _defer_notification(callback: Callable) -> bool:
	if not _committing: return false
	_notifications.append(callback)
	return true


func _notify_or_defer(callback: Callable) -> void:
	if not _defer_notification(callback): callback.call()


func prepare_spawns(works: Array[Transaction.Work], tick: int) -> bool:
	for work: Transaction.Work in works:
		var host: RefCounted = _runtime.map_host(work.map_name)
		var kind := catalog.for_scene(work.scene)
		if host == null or host.closing or kind == null or not is_instance_valid(host.spawner):
			return false
		var payload := {"v": 3, "catalog": catalog.fingerprint, "kind": kind.kind_id,
			"map": work.map_name, "map_epoch": host.epoch, "controller": 0,
			"ref": work.target._to_wire(), "state": SimulationCodec.encode(work.value, kind.state_schema, false), "tick": tick}
		var node := make(payload)
		if node == null: return false
		_prepared_nodes[work.target._key()] = node
	return true


func discard_prepared() -> void:
	for node: Node in _prepared_nodes.values():
		if is_instance_valid(node): node.free()
	_prepared_nodes.clear()


func _detach_visibility(entity: SimulationEntity) -> void:
	if not is_instance_valid(entity.node): return
	var visibility: MultiplayerSynchronizer = entity.node.get_node_or_null(NodePath(_runtime.VISIBILITY_NODE))
	if visibility == null: return
	if entity.visibility_filter.is_valid():
		visibility.remove_visibility_filter(entity.visibility_filter)
		entity.visibility_filter = Callable()
	visibility.public_visibility = false


func _prune_retired_entities(tick: int) -> void:
	# These markers unblock presentation manifests; they do not authorize IDs.
	# Live ownership plus the native reliable spawner stream still gates entities.
	if _retired_entities.is_empty(): return
	for key: String in _retired_entities.keys():
		if _retired_entities[key] + 120 >= tick: continue
		var needed := false
		for pending: Lifecycle in _lifecycle_pending:
			if key in pending.visible:
				needed = true
				break
		if not needed: _retired_entities.erase(key)


func is_announced(reference: EntityRef) -> bool:
	var view: View = _views.get(reference._key())
	return view != null and view.announced


# Internal interaction projection of the canonical typed AOI view.
func live_view(reference: EntityRef, period: int) -> bool:
	var view: View = _views.get(reference._key())
	return view != null and view.announced and view.period == period


func _monitoring_sync_clock(clock: RefCounted) -> void:
	clock.prediction_enabled = NetworkRollback.enabled
	if _prediction != null: clock.prediction_health = _prediction._monitoring_health()
	var entity := _local_entity()
	if not _entity_current(entity) or not is_instance_valid(entity.node) or entity.node.is_queued_for_deletion():
		clock.authority_tick = _authority_tick
		clock.prediction_status = "no_owner"
		return
	var own: View = _views.get(entity.reference._key())
	clock.prediction_status = "no_authority"
	if own == null or not own.baseline: return
	clock.authority_tick = own.tick
	clock.prediction_status = "not_ready"
	if clock.prediction_enabled and _prediction != null and _prediction.has_baseline() and not _prediction._paused \
			and _prediction_owner_ready() and _prediction.authority_tick() == own.tick:
		clock.predicted_tick = _prediction.predicted_tick()


func _queue_state_installation(key: String, period: int, tick: int) -> void:
	var receipt: StateInstallation = _state_installations.get(key)
	if receipt == null or receipt.period != period:
		receipt = StateInstallation.new(); receipt.period = period; receipt.tick = tick
		if not _state_installations.has(key): _state_installation_order.append(key)
		_state_installations[key] = receipt
	else: receipt.tick = maxi(receipt.tick, tick)


func _flush_state_installations() -> void:
	if _state_installations.is_empty() or not _owner_current() or _runtime.multiplayer.is_server() or not channel._uses_latest_recovery(1): return
	var entries: Array = []
	var selected: Array[StateInstallation] = []
	var payload := {"view": _state_nonce, "map_epoch": _runtime.current_map_epoch(), "visit": _runtime._transfer._epoch, "entries": entries}
	for _index: int in _state_installation_order.size():
		var key: String = _state_installation_order.pop_front()
		var receipt: StateInstallation = _state_installations.get(key)
		if receipt == null: continue
		var view: View = _views.get(key)
		if view == null or view.period != receipt.period or _retired_entities.has(key):
			_state_installations.erase(key); continue
		_state_installation_order.append(key)
		entries.append([key, receipt.period, receipt.tick])
		if entries.size() > 1 and not channel._fits_small_message(1, "state_installed", payload):
			entries.pop_back(); _state_installation_order.erase(key); _state_installation_order.push_front(key); break
		selected.append(receipt)
		if entries.size() >= 32: break
	if entries.is_empty(): return
	var owner := _runtime
	var nonce := _state_nonce
	var status := channel.send(1, "state_installed", payload, false)
	if not _owner_current() or _runtime != owner or _state_nonce != nonce: return
	if status == OK:
		# The generic channel now owns ACK/retry. Keep only a reentrant newer result.
		for index: int in entries.size():
			var entry: Array = entries[index]
			if _state_installations.get(entry[0]) == selected[index] and selected[index].tick == entry[2]:
				_state_installations.erase(entry[0]); _state_installation_order.erase(entry[0])


func _state_installed(peer: int, value: Dictionary) -> void:
	if not channel._uses_latest_recovery(peer) or value.size() != 4 or not value.get("view") is String or not _uint(value.get("map_epoch")) or not _uint(value.get("visit")) or not value.get("entries") is Array or value.entries.size() > 32: return
	var observer: StateObserver = _state_observers.get(peer)
	var manifest: PublishedLifecycle = _published_lifecycles.get(peer)
	if not _state_publication_current(peer, observer, manifest): return
	if value.view != observer.nonce or value.map_epoch != manifest.map_epoch or value.visit != manifest.visit: return
	for entry: Variant in value.entries:
		if not entry is Array or entry.size() != 3 or not entry[0] is String or entry[0].length() > 2300 or not _uint(entry[1]) or not _uint(entry[2]): return
	for entry: Array in value.entries:
		var key: String = entry[0]
		var period: int = entry[1]
		var tick: int = entry[2]
		if manifest.periods.get(key, -1) != period: continue
		var pending: Recovery = observer.pending.get(key)
		if pending != null and (pending.period != period or tick < pending.minimum_tick): continue
		if not channel._recovery_ledger.was_sent(peer, key, period, tick, observer.nonce, manifest.map_epoch, manifest.visit): continue
		observer.known_periods[key] = period
		observer.pending.erase(key)
		channel._recovery_ledger.installed(peer, key)
