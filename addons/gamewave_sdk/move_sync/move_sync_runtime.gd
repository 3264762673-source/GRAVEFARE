extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const Codec := preload("move_sync_state_codec.gd")
const Typed := preload("move_sync_typed.gd")

## Session-owned world synchronization using the existing netfox drivers.
##
## The runtime node is /root/MoveSync on both ends and remains the RPC endpoint
## across map changes. Map hosts own nodes under /root/Maps/<name>. Platform
## identity and admission remain separate from gameplay replication and ticks.
##
## Legacy Characters use transform-only interpolation plus complete _move_data
## replay state. Opt-in EntitySync bindings add typed State, Controls, commands
## and server-owned entities through this same owner and driver infrastructure.
## Node names, authority, spawn paths, driver timing and input transport remain
## SDK responsibilities rather than game configuration steps.

## Only continuous transform fields enter legacy rendering interpolation.
## Discrete fields belong to movement data or a typed complete State.
const STATE_WHITELIST := [
	"position", "rotation", "quaternion", "basis", "transform", "scale", "velocity",
	"global_position", "global_rotation", "global_basis", "global_transform",
]
const STATE_TYPE_WHITELIST := {
	"position": [TYPE_VECTOR2, TYPE_VECTOR3],
	"global_position": [TYPE_VECTOR2, TYPE_VECTOR3],
	"velocity": [TYPE_VECTOR2, TYPE_VECTOR3],
	"scale": [TYPE_VECTOR2, TYPE_VECTOR3],
	"rotation": [TYPE_FLOAT, TYPE_VECTOR3],
	"global_rotation": [TYPE_FLOAT, TYPE_VECTOR3],
	"quaternion": [TYPE_QUATERNION],
	"basis": [TYPE_BASIS],
	"global_basis": [TYPE_BASIS],
	"transform": [TYPE_TRANSFORM2D, TYPE_TRANSFORM3D],
	"global_transform": [TYPE_TRANSFORM2D, TYPE_TRANSFORM3D],
}

## Entities spawn under /root/Maps/<map>/Characters, a path the SDK owns.
##
## Measured: when the two ends mount their roots under different names
## (/root/Server/... vs /root/Client/...), MultiplayerSpawner connects, the clock
## syncs and ticks advance, yet no entity ever spawns, and it takes sixteen
## thousand "Node not found" lines to find out why. Content does not choose it.
##
## Cost: characters have no parent transform; position is world position.
## Most fields `_move_data()` may declare. Snapshot mode sends every field to every observer each tick.
const MAX_DATA_FIELDS := 16

const ENTITY_GENERATION_FIELD := "generation"
const ENTITY_GENERATION_META := &"_gamewave_move_sync_generation"
const ENTITY_PEER_META := &"_gamewave_move_sync_peer"
const ENTITY_SPAWN_TICK_META := &"_gamewave_move_sync_spawn_tick"
const ENTITY_MAP_META := &"_gamewave_move_sync_map"
## Spawn payload version (design section 9). Both ends run the same SDK.
const SPAWN_PAYLOAD_VERSION := 1
## Spawn payload version of a game that uses a synchronized-object extension
## (Character movement data or server entity kinds): it adds the schema
## fingerprint and its entries. A game without extensions keeps version 1.
const SPAWN_PAYLOAD_EXTENDED_VERSION := 2
const VISIBILITY_NODE := "Visibility"

## Emitted when an entity of [param kind] becomes visible to this end. [param id] is the owner peer id for a Character and a negative reserved id for a server entity (see [method spawn_entity]).
signal entity_added(id: int, node: Node, kind: StringName)
## Emitted when an entity that had been announced with [signal entity_added] is removed. [param id] is its peer id (negative for a server entity).
signal entity_removed(id: int, kind: StringName)

## Emitted on both ends when a player's Character becomes visible to this end ([param node] is the Character, [param peer_id] its owner). Not emitted for entities that were never announced.
signal character_added(peer_id: int, node: Node)
## Emitted when a Character that had been announced with [signal character_added] is removed. [param peer_id] is its owner.
signal character_removed(peer_id: int)
## Client: the local player starts a map change, including its first entry.
signal transfer_started(transfer: MapTransfer)
## Client: the local player's entity exists in `map_name`.
signal transfer_completed(map_name: String)
## Server: a pair entered or left the AOI relation of `map_name` at a tick
## boundary (move_sync/README.md, "Area of interest"). Own pairs are not reported.
## [param observer] and [param entity] are peer ids.
signal entity_entered_view(map_name: String, observer: int, entity: int)
## Server: a pair left the AOI relation of [param map_name] at a tick boundary (move_sync/README.md, "Area of interest"). Own pairs are not reported.
signal entity_left_view(map_name: String, observer: int, entity: int)
## An entity event delivered to this end (move_sync/README.md, "Area of interest"). [param peer_id] is the entity's owner, [param event] the event name and [param payload] the plain values published with it.
signal entity_event(peer_id: int, event: StringName, payload: Dictionary)
## Internal local failure; deferred until the Spawner callback has returned.
signal schema_failed(error: SdkError)

## @experimental: Optional observation for the opt-in typed simulation API.
signal typed_entity_added(reference: EntityRef, node: Node)
## @experimental: Optional observation for the opt-in typed simulation API.
signal typed_entity_removed(reference: EntityRef, reason: EntitySync.RemovalReason)
## @experimental: Optional observation for the opt-in typed simulation API.
signal action_rejected(action: SimAction, result: SessionResult)
## @experimental: Optional observation for the opt-in typed simulation API.
signal event_received(event: SimEvent)
## @experimental: Optional observation for the opt-in typed simulation API.
signal event_committed(event: SimEvent)
## @experimental: Optional observation for the opt-in typed simulation API.
signal simulation_failed(result: SessionResult)

var _schema_failure: SdkError

## The local player's character; null when it has not spawned.
var mine: Node = null

## One live entity of one player. A player owns at most one entity, in exactly
## one map; a respawn or a map change replaces the record with a new generation.
class Entity extends SimulationEntity:
	var peer_id: int
	var kind: StringName = &"character"
	var generation: int
	## Server: the spawn visibility filter bound to this runtime (see _enter()).
	var visibility_filter: Callable
	## Client: the view period of this entity (move_sync/README.md, "Area of interest"): 0 for
	## the own entity, -1 for a remote entity until its view_begin arrives.
	var period := -1
	## Whether character_added was emitted. A client announces a remote entity
	## only at its view_begin: before that the node holds the replayed spawn
	## argument, not the entity's present, and is kept hidden.
	var announced := false

var _scene: PackedScene
var _typed: RefCounted
## Typed subjects share canonical records with the Character projection. The
## legacy path also indexes negative-ID server bodies in _entities.
var _typed_entities: Dictionary[String, SimulationEntity] = {}
var _state_types: Dictionary = {}    # state property -> Variant type
var _maps: Node = null
var _transfer: Node = null
## Server, set before start by SessionServer when map persistence is enabled:
## func(peer_id) -> Dictionary, awaited, returning {"map", "state", "epoch"} or
## {"refuse": reason}. Without it every entry goes to `main`.
var entry_resolver: Callable
## Server: map persistence passed to the transfer endpoint (see move_sync_transfer.gd).
var persistence: Object = null
## Server: seconds a client has to report readiness.
var transfer_timeout_seconds := 30.0
## Internal provider: () -> MapTransferDiagnosticContext, nullable before identity
## is available. The session owner supplies a detached view; it never affects admission.
var transfer_diagnostic_context: Callable
var _admission_serial := 0
var _entities: Dictionary[int, Entity] = {}
## Server only: the map each player is a member of. Membership decides who
## receives a map's spawns, state batches and relayed input (design section 4).
var _members: Dictionary[int, String] = {}
## Client only: the epoch of the map the local player is in, 0 when none.
var _current_map_epoch := 0
## Lifecycle changes requested inside a tick loop wait for its end, so a
## resimulation never sees an entity appear or disappear part-way (section 6).
var _in_tick_loop := false
var _boundary_queue: Array[Callable] = []
var _state_props: Array[String] = []
## Game-declared movement data (`_move_data()`): replicated and rolled back with
## the state, never interpolated (move_sync/README.md, "Synchronized objects").
var _data_props: Array[String] = []
var _data_types: Dictionary = {}     # data field -> Variant type
## The SDK Character's own movement state (`_SDK_MOTION_DATA` of SDK scripts), listed
## first in `_data_props`: replicated and replayed like movement data, but never a
## game field. Only `set_sdk_data()` writes it.
var _sdk_data_props: Array[String] = []
## Server entity declarations, normalized once and shared by the fingerprint.
var _entity_kinds: Dictionary = {}
var _entity_scenes: Dictionary[StringName, PackedScene] = {}
static var _next_server_entity := 0
var _pending_entity_spawns: Dictionary[int, String] = {}
## Normalized declarations both ends must share (design section 8.2), and the
## SHA-256 of their UTF-8 join. Computed once per start by _refresh_schema().
var _schema_entries := PackedStringArray()
var _schema_fingerprint := ""
## Debug builds only: diagnostics for the two mistakes the object model exists
## to prevent (design decisions 4 and 10), each reported once per key.
var _diagnose := OS.is_debug_build()
var _reported_diagnostics: Dictionary = {}
## Bool input fields that became true after a sample that saw them false, and
## the bool values of the last sample.
var _raised_since_gather: Dictionary = {}
var _sampled_bools: Dictionary = {}
## Movement data as the SDK last left it, per Character node instance ID.
var _data_seen: Dictionary = {}
## Server writes to movement data, per peer: the Character
## generation they are bound to, writes not applied yet with the tick of the
## call, and the log of applied writes with their tick, replayed whenever that
## tick is simulated again.
var _data_writes: Dictionary = {}
var _input_spec: Dictionary = {}     # Field name -> default value
var _input_constraints: Dictionary = {}
var _pending: Dictionary = {}
var _started := false
# Owned by the physical Runtime, independent of logical receiver restarts.
var _message_transport: SessionTransport
## Optional session-owned gameplay gate; it never grants admission.
var gameplay_gate: Callable
## @experimental: Opt-in typed simulation; disabled on the default MoveSync path.
var typed_client_ready: Callable
var _frozen_for_close := false
## Session telemetry options handed over by `MoveSync.start()` for this pending
## bootstrap. They travel on the runtime instead of a global stash because
## `start()` only queues `_facade_deferred_start`; the telemetry decision has to
## wait for that frame, and a cancelled start drops it together with the node.
var session_options: Dictionary = {}
var _session_metrics: SessionMetrics
var _skip_metrics_start := false
var _startup_observers: Array[Callable] = []
var _input_broadcast := true
var _mode := ConfigScript.MODE_ROLLBACK
var _snapshot: Node = null
var _rollback_rpc: Node = null
var _check: Node = null
var _aoi: Node = null
## True while an AOI boundary runs, so lifecycle changes it triggers are not
## re-entered.
var _in_aoi_boundary := false
var _admission_source: Node = null
var _admission_gated := false
var _admitted_peers: Dictionary = {}
## Disconnect the API that owns our subscriptions, even after tree detachment
## makes Node.multiplayer null or the tree installs a different API.
var _peer_signal_owner: MultiplayerAPI = null
## Process-wide rather than instance-local: MoveSync.stop() frees the runtime
## node, and a replacement at the same RPC path must not reuse an entity
## generation while packets from the previous instance may still be queued.
static var _next_entity_generation := 0
## Once per process: a restarted session keeps the same project setting.
static var _snapshot_prediction_warned := false
## Scripts under this path are the SDK's own Character implementations.
const SDK_SCRIPT_PREFIX := "res://addons/gamewave_sdk/"

const InputScript := preload("./move_sync_input.gd")
const DriverScript := preload("./move_sync_driver.gd")
const ConfigScript := preload("./move_sync_config.gd")
## Same addon, same package version: the hook and the module ship together, so a
## plain preload cannot meet a half-updated install.
const SessionMetricsScript := preload("res://addons/gamewave_sdk/monitoring/session_metrics.gd")
const SnapshotScript := preload("./move_sync_snapshot.gd")
const RollbackRPCScript := preload("./move_sync_rollback_rpc.gd")
const CheckScript := preload("./move_sync_check.gd")
const MapsScript := preload("./move_sync_maps.gd")
const TransferScript := preload("./move_sync_transfer.gd")
const AoiScript := preload("./move_sync_aoi.gd")
const RelationScript := preload("./move_sync_aoi_relation.gd")


## Start on either role after the game transport is connected.
func start(character: PackedScene) -> Error:
	return _start(character, null)


func _start(character: PackedScene, prepared: PreparedScenes) -> Error:
	var input_broadcast: Variant = ProjectSettings.get_setting(ConfigScript.INPUT_BROADCAST_SETTING, true)
	if not input_broadcast is bool:
		SdkLog.error("sync", "[move_sync] input_broadcast must be a boolean")
		_discard()
		return ERR_INVALID_PARAMETER
	_input_broadcast = input_broadcast
	# Deferred startup already mounted /root/MoveSync. A failed first start must
	# remove that shell; ERR_ALREADY_IN_USE must preserve the existing owner.
	if _started:
		SdkLog.error("sync", "[move_sync] already started; call stop() first")
		return ERR_ALREADY_IN_USE
	if character == null:
		SdkLog.error("sync", "[move_sync] start() requires a character scene")
		_discard()
		return ERR_INVALID_PARAMETER
	if not ConfigScript.is_enabled():
		# A deliberate opt-out is a valid state and belongs to INFO, not errors.
		SdkLog.info("sync", "[move_sync] disabled, not starting. Enable with project setting '%s' "
			% ConfigScript.SETTING + "or --move-sync=on")
		_discard()
		return ERR_SKIP
	if not MoveSync.has_live_peer(multiplayer):
		SdkLog.error("sync", "[move_sync] start() called before the transport is connected. "
			+ "Call it once the transport reports a live multiplayer peer.")
		_discard()
		return ERR_UNCONFIGURED

	var err := OK
	if prepared != null and prepared.matches_entities(session_options.get("entity_scenes", {})):
		_entity_scenes = prepared.scenes
		_entity_kinds = prepared.kinds
	elif session_options.has("entity_scenes"):
		err = _configure_entity_scenes(session_options["entity_scenes"], prepared)
	if err != OK:
		_discard()
		return err
	var typed_character := Typed.declared(character)
	if typed_character and not _entity_scenes.is_empty():
		# One session runs one synchronization model: a typed Player activates the
		# catalog, while entity_scenes registers legacy bodies for a _move_* Player.
		SdkLog.error("sync", "[move_sync] An EntitySync Player cannot be combined with legacy "
			+ "entity_scenes. Give each server entity an EntitySync binding, generate the "
			+ "simulation catalog and create it with SessionServer.spawn, migrating them with "
			+ "the Player. See addons/gamewave_sdk/docs/server-entities.md")
		_discard()
		return ERR_INVALID_PARAMETER
	# Typed configuration must still re-read and validate the packaged catalog.
	var character_prepared: PreparedScenes = prepared if (
		prepared != null and not typed_character and prepared.matches_character(character)) else null
	if character_prepared != null:
		_install_character(character_prepared)
	else:
		err = _probe(character)
	if err != OK:
		_discard()
		return err
	if session_options.get("lag_compensation") != null and _typed == null:
		SdkLog.error("sync", "lag_compensation requires typed EntitySync scenes")
		_discard()
		return ERR_INVALID_PARAMETER
	if multiplayer.is_server():
		if not _valid_main_view(character, session_options, character_prepared):
			_discard()
			return ERR_INVALID_PARAMETER
		err = _prepare_admission_gate()
		if err != OK:
			_discard()
			return err

	_scene = character
	_maps = MapsScript.ensure(self)
	if _maps == null:
		_discard()
		return ERR_CANT_CREATE
	# `spawned` fires only on remote ends, never on the authority, so the
	# authority configures a node itself after spawn() returns (see _enter()).
	# Remote characters are freed by the engine (server despawn, disconnect
	# cleanup); without `despawned` content would never see character_removed.
	_maps.bind(_make, _configure, _on_despawned)
	# Clients mount maps when the server transfers them there (Transfer).
	if multiplayer.is_server() and _maps.host(MapsScript.MAIN) == null:
		var radius: Variant = session_options.get("main_view_radius", INF)
		var margin: Variant = session_options.get("main_view_margin", 0.0)
		if _maps.open(MapsScript.MAIN, null, float(radius), float(margin)) == null:
			SdkLog.error("sync", "[move_sync] could not open the default map")
			_maps.unbind()
			_discard()
			return ERR_CANT_CREATE

	NetworkTime.before_tick_loop.connect(_open_tick_loop)
	NetworkTime.before_tick_loop.connect(_gather)
	NetworkTime.after_tick_loop.connect(_close_tick_loop)
	_mode = ConfigScript.mode()
	if _mode == ConfigScript.MODE_SNAPSHOT or _typed != null or not _entity_scenes.is_empty():
		_snapshot = SnapshotScript.new()
		_snapshot.name = "Snapshot"
		add_child(_snapshot)
		_snapshot.setup(self)
	if _mode == ConfigScript.MODE_ROLLBACK:
		_rollback_rpc = RollbackRPCScript.new()
		_rollback_rpc.name = "RollbackRPC"
		add_child(_rollback_rpc)
		_rollback_rpc.setup(self)
	_transfer = TransferScript.new()
	_transfer.name = "Transfer"
	add_child(_transfer)
	_transfer.setup(self)
	_transfer.timeout_seconds = transfer_timeout_seconds
	_transfer.persistence = persistence
	_aoi = AoiScript.new()
	_aoi.name = "Aoi"
	add_child(_aoi)
	_aoi.setup(self)
	if _typed != null:
		_message_transport = SessionTransport._ensure(self)
		err = _typed.start() if _message_transport != null else ERR_UNAVAILABLE
		if err != OK:
			_started = true
			stop()
			_discard()
			return err
	# Reuse the contract checker across restarts. Its RPC path must stay
	# /root/MoveSync/Check; duplicate Check2/Check3 children break that contract.
	if _check == null or not is_instance_valid(_check):
		_check = CheckScript.new()
		_check.name = "Check"
		add_child(_check)
	SdkLog.info("sync", "[move_sync] drive mode: %s" % _mode)
	var deprecation := snapshot_prediction_deprecation(_scene) if ConfigScript.snapshot_prediction_enabled() else {}
	if not deprecation.is_empty() and not _snapshot_prediction_warned:
		_snapshot_prediction_warned = true
		SdkLog.warn("sync", deprecation.message)
	_frozen_for_close = false
	_started = true

	# The options belong to this start, so they are handed over exactly once.
	var telemetry_options := session_options
	telemetry_options["_server_observer"] = multiplayer.is_server()
	telemetry_options["_transport_lifetime"] = _delivery_owner()
	session_options = {}
	# Both endpoints report bounded diagnostics. Servers use structured stdout;
	# clients retain the existing authenticated telemetry sink.
	var metrics := SessionMetricsScript.ensure(self, telemetry_options) if not _skip_metrics_start else null
	_skip_metrics_start = false
	_session_metrics = metrics
	if metrics != null and _snapshot != null:
		metrics.call("_attach_snapshot", _snapshot)
	if metrics != null and not deprecation.is_empty():
		metrics.monitoring().set_tags(deprecation.tags)

	if multiplayer.is_server():
		_peer_signal_owner = multiplayer
		_peer_signal_owner.peer_disconnected.connect(_despawn)
		if _admission_gated:
			_connect_admission_source()
			_backfill_admitted_players()
		else:
			_peer_signal_owner.peer_connected.connect(_begin_entry)
			# A standalone server without Platform also plays: peer 1 enters `main`.
			_begin_entry(1)
			for peer: int in multiplayer.get_peers():
				_begin_entry(peer)
	return OK


## Mounting and startup share one cancellable deferred bootstrap. A stop
## between separate deferred calls must not leave a later uncancelled start.
func _facade_deferred_start(root: Node, character: PackedScene, generation: int, prepared: PreparedScenes) -> void:
	if not MoveSync._is_pending_runtime(self, generation):
		return
	if root == null or not is_instance_valid(root) or not root.is_inside_tree():
		MoveSync._complete_pending_runtime(self, generation, ERR_UNCONFIGURED)
		return

	var occupant := root.get_node_or_null(^"MoveSync")
	if occupant != null and occupant != self:
		if occupant.is_queued_for_deletion():
			# Same-frame replacement waits for the old name to leave the tree, then
			# defers again to avoid mutating the tree inside tree_exited.
			var retry := Callable(self, "_facade_deferred_start").bind(
				root, character, generation, prepared)
			occupant.tree_exited.connect(retry, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
			return
		SdkLog.error("sync", "[move_sync] /root/MoveSync is occupied by another live node")
		MoveSync._complete_pending_runtime(self, generation, ERR_CANT_CREATE)
		return

	if not is_inside_tree():
		_observe_startup("runtime_mount_started")
		if not MoveSync._is_pending_runtime(self, generation): return
		root.add_child(self)
	# add_child synchronously invokes child_entered_tree. Recheck ownership
	# because an observer may stop this runtime before start is reached.
	if not MoveSync._is_pending_runtime(self, generation):
		return
	if not is_inside_tree() or get_parent() != root:
		MoveSync._complete_pending_runtime(self, generation, ERR_CANT_CREATE)
		return
	_observe_startup("runtime_mounted")
	_observe_startup("runtime_start_started")
	# Observers may synchronously cancel and start another generation.
	if not MoveSync._is_pending_runtime(self, generation): return
	var error := _start(character, prepared)
	MoveSync._complete_pending_runtime(self, generation, error, "runtime_start_failed")


func _facade_is_started() -> bool:
	return _started and not _frozen_for_close


func _new_entity_record() -> Entity:
	return Entity.new()


func _reserve_entity_number() -> int:
	if _next_entity_generation >= 9223372036854775807: return 0
	_next_entity_generation += 1
	return _next_entity_generation


func _reserve_entity_ref(map_name: String) -> EntityRef:
	return _typed.reserve(map_name) if _typed != null else null


func _typed_receive(peer: int, kind: String, value: Dictionary) -> void:
	if _typed != null and _started and not _frozen_for_close:
		_typed.receive(peer, kind, value)


func _typed_fail(code: String, message: String) -> void:
	if _typed == null or _frozen_for_close: return
	var failure := SessionResult.failure(code, message)
	_freeze_for_close()
	simulation_failed.emit(failure)


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func set_controls(value: SimInput, reference: EntityRef = null) -> Error:
	if _typed == null or not _started or _frozen_for_close: return ERR_UNAVAILABLE
	return _typed.set_controls(value, reference)


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func queue_action(value: SimAction) -> Error:
	if _typed == null or not _started or _frozen_for_close: return ERR_UNAVAILABLE
	return _typed.queue_action(value)


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func spawn(map_name: String, scene: PackedScene, state: SimState, visible_with: EntityRef = null) -> EntityOperation:
	if _typed != null and _started and not _frozen_for_close and multiplayer.is_server():
		return _typed.spawn_operation(map_name, scene, state, visible_with)
	var operation := EntityOperation.create("spawn")
	operation._reject("SYNC_UNAVAILABLE", "Typed simulation is not active")
	return operation


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func entity_command(reference: EntityRef, value: SimCommand) -> EntityOperation:
	if _typed != null and _started and not _frozen_for_close and multiplayer.is_server():
		return _typed.command_operation(reference, value)
	var operation := EntityOperation.create("command")
	operation._reject("SYNC_UNAVAILABLE", "Typed simulation is not active")
	return operation


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func despawn(reference: EntityRef) -> EntityOperation:
	if _typed != null and _started and not _frozen_for_close and multiplayer.is_server():
		return _typed.despawn_operation(reference)
	var operation := EntityOperation.create("despawn")
	operation._reject("SYNC_UNAVAILABLE", "Typed simulation is not active")
	return operation


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func entity_state(reference: EntityRef) -> SimState:
	if _typed == null or reference == null or not multiplayer.is_server(): return null
	var entity: SimulationEntity = _typed_entities.get(reference._key())
	return entity.detached_state() if entity != null else null


## Shared callback boundary for the legacy and typed model providers. The
## callback shape used by both existing drivers remains _move_tick(delta,input).
func _dispatch_move_tick(node: Node, delta: float, input: Dictionary, _tick: int,
		step: SimulationStep = null, typed_controls: SimInput = null) -> Error:
	if _typed == null:
		node.call("_move_tick", delta, input)
		return OK
	# Typed callers already hold the registered adapter. Keep discovery for the
	# existing Node provider contract, without scanning children per callback.
	var binding := node as EntitySync
	if binding == null: binding = EntitySync.find_on(node)
	if binding == null or step == null: return ERR_UNCONFIGURED
	binding._set_step(step, typed_controls)
	binding._move_tick(delta, input)
	return binding._last_error


## Discard only a failed first startup; a rejected later start cannot retire
## an already active runtime.
func _discard() -> void:
	if not _started and is_inside_tree():
		queue_free()


func _set_diagnostic_tags(values: Dictionary) -> void:
	if _skip_metrics_start: return
	if not _started:
		session_options["diagnostic_tags"] = values
		# A game may already have started collection before the deferred bootstrap.
		var current := SessionMetricsScript.instance()
		if current != null and not current._server_observer: _session_metrics = current
	if is_instance_valid(_session_metrics) and not _session_metrics._server_observer:
		_session_metrics._set_diagnostic_tags(values)


func _finish_session_metrics() -> void:
	# A rollback can beat the deferred bootstrap. Leave the RPC lifetime alone
	# but never create a collector for that retired visit.
	if not _started: _skip_metrics_start = true
	# A final listener can start the next collector before this RPC node retires.
	var metrics := _session_metrics
	_session_metrics = null
	if is_instance_valid(metrics): metrics.finish()


## Stops synchronization on this end. Does nothing if it is not started. The facade method [method MoveSync.stop] also frees the node.
func stop() -> void:
	if not _started:
		return
	# The session is over: emit its final metrics snapshot before tearing the sync
	# down, so the last report covers the whole match.
	_finish_session_metrics()
	_started = false
	_schema_failure = null
	if NetworkTime.before_tick_loop.is_connected(_gather):
		NetworkTime.before_tick_loop.disconnect(_gather)
	if NetworkTime.before_tick_loop.is_connected(_open_tick_loop):
		NetworkTime.before_tick_loop.disconnect(_open_tick_loop)
	if NetworkTime.after_tick_loop.is_connected(_close_tick_loop):
		NetworkTime.after_tick_loop.disconnect(_close_tick_loop)
	_in_tick_loop = false
	_boundary_queue.clear()
	_pending_entity_spawns.clear()
	# Transport shutdown may change the peer's role, and tree teardown removes
	# Node.multiplayer entirely. Disconnect only our subscriptions on their owner.
	var peer_signal_owner := _peer_signal_owner
	_peer_signal_owner = null
	if peer_signal_owner != null:
		if peer_signal_owner.peer_connected.is_connected(_begin_entry):
			peer_signal_owner.peer_connected.disconnect(_begin_entry)
		if peer_signal_owner.peer_disconnected.is_connected(_despawn):
			peer_signal_owner.peer_disconnected.disconnect(_despawn)
	_disconnect_admission_source()
	var retiring_typed := _typed != null
	if _typed != null:
		_typed.stop()
		_typed = null
	if is_instance_valid(_message_transport): _message_transport._release(get_instance_id())
	_message_transport = null
	if _snapshot != null and is_instance_valid(_snapshot):
		_snapshot.stop()
		_snapshot.queue_free()
	_snapshot = null
	if is_instance_valid(_rollback_rpc):
		_rollback_rpc.stop()
		_rollback_rpc.queue_free()
	_rollback_rpc = null
	if _check != null and is_instance_valid(_check):
		_check.queue_free()
	_check = null
	if _transfer != null and is_instance_valid(_transfer):
		_transfer.stop()
		_transfer.queue_free()
	_transfer = null
	if _aoi != null and is_instance_valid(_aoi):
		_aoi.stop()
		_aoi.queue_free()
	_aoi = null
	# Revoke all entity ownership before user callbacks can reenter stop() or
	# observe the runtime. Continue cleanup even when no API remains attached.
	var retired := _entities
	_entities = {}
	_data_writes.clear()
	_data_seen.clear()
	_members.clear()
	_current_map_epoch = 0
	_admitted_peers.clear()
	_admission_source = null
	_admission_gated = false
	mine = null
	# The map hosts end with the session: their spawners and characters belong
	# to this runtime, and a new start mounts fresh hosts.
	if _maps != null and is_instance_valid(_maps):
		_maps.reset()
	_maps = null
	for id: int in retired:
		var node = retired[id].node
		if is_instance_valid(node):
			# The filter calls back into this runtime, which may be freed before
			# the node is; detach it first (invisible to every peer meanwhile).
			var filter: Callable = retired[id].visibility_filter
			if filter.is_valid():
				var visibility: MultiplayerSynchronizer = node.get_node_or_null(NodePath(VISIBILITY_NODE))
				if visibility != null:
					visibility.public_visibility = false
					visibility.remove_visibility_filter(filter)
			if not node.is_queued_for_deletion():
				node.queue_free()
		if retired[id].announced:
			if not retiring_typed: entity_removed.emit(id, retired[id].kind)
			if retired[id].kind == &"character": character_removed.emit(id)

## Stop simulation and packet production while retaining RPC paths for packets
## already in flight. SessionServer releases the graph after peer retirement.
func _freeze_for_close() -> void:
	if not _started or _frozen_for_close: return
	_frozen_for_close = true
	if _typed != null: _typed.stop(true)
	# Intentional client peer replacement does not emit server_disconnected.
	# Stop the client clock before the old peer closes; the next connection owns
	# a fresh clock incarnation. A server's shared clock remains alive.
	if not multiplayer.is_server(): NetworkTime.stop()
	if NetworkTime.before_tick_loop.is_connected(_gather): NetworkTime.before_tick_loop.disconnect(_gather)
	var peer_owner := _peer_signal_owner
	if peer_owner != null:
		if peer_owner.peer_connected.is_connected(_begin_entry): peer_owner.peer_connected.disconnect(_begin_entry)
		if peer_owner.peer_disconnected.is_connected(_despawn): peer_owner.peer_disconnected.disconnect(_despawn)
	_disconnect_admission_source()
	if is_instance_valid(_snapshot): _snapshot.stop()
	if is_instance_valid(_rollback_rpc): _rollback_rpc.stop()
	if is_instance_valid(_transfer): _transfer.stop()
	_boundary_queue.clear()
	_pending_entity_spawns.clear()
	for entity: Entity in _entities.values():
		var character = entity.node
		if not is_instance_valid(character) or character.is_queued_for_deletion(): continue
		var sync: Node = character.get_node_or_null(^"RollbackSynchronizer")
		if sync != null: sync.queue_free()
		character.process_mode = Node.PROCESS_MODE_DISABLED


func _exit_tree() -> void:
	_complete_startup("cancelled")
	stop()


## Supply local input fields declared by the character's _move_input().
## The SDK gathers them before each network tick loop.
func set_input(values: Dictionary) -> void:
	# Frame-based callers may supply input before startup or during closing.
	if not _started or _frozen_for_close or (gameplay_gate.is_valid() and not gameplay_gate.call(multiplayer.get_unique_id())):
		return
	for k: Variant in values:
		var field := String(k)
		if not _input_spec.has(field):
			SdkLog.error("sync", "[move_sync] set_input() got undeclared field \"%s\". " % k
				+ "Declare it in the character's _move_input() using the same name.")
			continue
		var validation_error := InputScript.field_error(
			_input_spec, _input_constraints, field, values[k])
		if not validation_error.is_empty():
			SdkLog.error("sync", "[move_sync] set_input() rejected %s" % validation_error)
			continue
		_pending[field] = values[k]
		if _diagnose and values[k] is bool:
			_note_bool_input(field, values[k])


## Capture declared state for the existing snapshot publisher.
func read_state(node: Node) -> Dictionary:
	if _typed != null:
		var binding := EntitySync.find_on(node)
		return binding._state_values() if binding != null else {}
	# generation is SDK-owned protocol metadata, not content-owned movement state.
	# It lets the receiver distinguish two entities that reused the same peer ID.
	var out := {ENTITY_GENERATION_FIELD: entity_generation(node)}
	for prop: String in state_props(node):
		out[prop] = node.get_indexed(prop)
	for field: String in data_types_for(node):
		out[field] = node.get(field)
	return out


## Entity identity within one MoveSync runtime. Peer IDs are reusable and are
## therefore insufficient as snapshot identities on their own.
func entity_generation(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	return int(node.get_meta(ENTITY_GENERATION_META, 0))


## Declared fields used when applying a complete legacy snapshot.
func state_props(node: Node = null) -> Array[String]:
	var kind: StringName = node.get_meta(&"_gamewave_entity_kind", &"character") if node != null else &"character"
	if kind == &"character": return _state_props
	var fields: Array[String] = []
	fields.assign(_entity_kinds[kind]["state"].keys())
	return fields


## Movement-data field types (name to Variant type) declared for the entity kind of [param node].
func data_types_for(node: Node) -> Dictionary:
	var kind: StringName = node.get_meta(&"_gamewave_entity_kind", &"character")
	return _data_types if kind == &"character" else _entity_kinds[kind]["data"]


## Movement data fields declared by `_move_data()`, in declaration order.
func data_props() -> Array[String]:
	return _data_props


func data_types() -> Dictionary:
	return _data_types


## Whether this game uses a synchronized-object extension: Character movement
## data or server entity kinds.
## Every wire change depends on this one predicate.
func uses_extension() -> bool:
	return not _data_props.is_empty() or not _entity_kinds.is_empty()


## Types accepted in an initial state: the typed State, or legacy state and data.
func initial_state_types() -> Dictionary:
	if _typed != null:
		return state_types()
	var types := _state_types.duplicate()
	types.merge(_data_types)
	return types


## Typed checkpoints retain the complete State. Legacy checkpoints retain only
## state properties; legacy movement data remains transient (design decision 7).
func checkpoint_state(state: Dictionary) -> Dictionary:
	if _typed != null:
		if state.size() != _typed.player_kind.state_schema.fields.size():
			return {}
		var value: SimState = _typed.initial_state(state)
		return _typed.native_values(value) if value != null else {}
	var out := {}
	for key: Variant in state:
		if String(key) in _state_props:
			out[key] = state[key]
	return out


## "" when `value` may be written to the declared data field `field`.
func data_value_error(field: String, value: Variant) -> String:
	return Codec.validate({field: value}, _data_types)


## Write the valid movement data fields of `state` to `node`. Values come from
## the authority but are still checked, so a malformed packet cannot break a
## typed script variable.
func apply_data(node: Node, state: Dictionary) -> void:
	var types := data_types_for(node)
	for field: String in types:
		if state.has(field) and Codec.validate_value(field, state[field], int(types[field])).is_empty():
			node.set(field, state[field])
	remember_data_for(node)


## Debug baseline for one SDK-owned simulation or reconciliation write.
func remember_data_for(node: Node) -> void:
	if not is_instance_valid(node) or node.is_queued_for_deletion(): return
	if _diagnose and node.get_meta(&"_gamewave_entity_kind", &"character") == &"character" and not _data_props.is_empty():
		_data_seen[node.get_instance_id()] = _data_snapshot(node)


## Debug: a bool that becomes true and false again before the next sample is a
## press the simulation never sees (design section 1.1).
func _note_bool_input(field: String, value: bool) -> void:
	if value:
		# A key held across a sample was seen; only a press after a false sample
		# can be lost.
		if not bool(_sampled_bools.get(field, false)):
			_raised_since_gather[field] = true
	elif _raised_since_gather.has(field):
		_raised_since_gather.erase(field)
		_report_once("input:" + field, ("set_input(): \"%s\" became true and false again " % field)
			+ "before the network tick sampled it, so that press never reached the simulation. "
			+ "A one-shot action needs an increasing counter input and a cursor in _move_data(), "
			+ "consumed once per tick (MoveSync README, \"Movement data and one-shot inputs\").")


## Debug: record the movement data of every Character as the SDK leaves it.
func remember_data() -> void:
	if not _diagnose or _data_props.is_empty():
		return
	_data_seen.clear()
	for entity: Entity in _entities.values():
		if entity.kind == &"character" and is_instance_valid(entity.node):
			_data_seen[entity.node.get_instance_id()] = _data_snapshot(entity.node)


## Debug: a difference from the recorded data was written outside the
## simulation, and rollback or the next snapshot will overwrite it (decision 4).
func check_external_data_writes() -> void:
	if not _diagnose or _data_props.is_empty():
		return
	for entity: Entity in _entities.values():
		if entity.kind != &"character" or not is_instance_valid(entity.node):
			continue
		var seen: Variant = _data_seen.get(entity.node.get_instance_id())
		if seen == null:
			continue
		var script: Script = entity.node.get_script()
		var owner := script.resource_path if script != null and not script.resource_path.is_empty() \
			else str(entity.node.name)
		for field: String in _data_props:
			if entity.node.get(field) != (seen as Dictionary).get(field):
				var effect := "snapshot mode keeps it on the server, but rollback mode overwrites it" \
					if _mode == ConfigScript.MODE_SNAPSHOT and multiplayer.is_server() \
					else "the next rollback or snapshot overwrites it"
				_report_once("data:%s:%s" % [owner, field], ("%s wrote movement data \"%s\" " % [owner, field])
					+ "outside _move_tick(); %s. Change it inside _move_tick(), or on the " % effect
					+ "server with SessionServer.set_movement_data().")


func _data_snapshot(node: Node) -> Dictionary:
	var out := {}
	for field: String in _data_props:
		out[field] = node.get(field)
	return out


func _report_once(key: String, message: String) -> void:
	if _reported_diagnostics.has(key):
		return
	_reported_diagnostics[key] = true
	SdkLog.warn("sync", "[move_sync] " + message)


## Server: write declared movement data of `peer_id`'s live Character (see
## "When a server data write takes effect" in move_sync/README.md). Rollback
## applies it at the first tick the Character is simulated after this call (and
## recorded by netfox), then at every re-simulation of that tick until it
## leaves the history; snapshot applies it before the next `_move_tick`. Only the
## game's `_move_data()` fields are accepted.
func set_data(peer_id: int, values: Dictionary) -> Error:
	return _queue_data_write(peer_id, values, false)


## Server: write the SDK Character's own movement state (for example its death
## lock) with the same timing as [method set_data]; game fields are rejected.
func set_sdk_data(peer_id: int, values: Dictionary) -> Error:
	return _queue_data_write(peer_id, values, true)


func _queue_data_write(peer_id: int, values: Dictionary, sdk: bool) -> Error:
	if not _started or _frozen_for_close or not multiplayer.is_server():
		return ERR_UNAVAILABLE
	# A re-simulation would queue the same write again on every replay; like
	# MapAoi.publish(), writes come from logic that reads confirmed state.
	if NetworkRollback.is_rollback():
		SdkLog.error("sync", "[move_sync] set_movement_data() is not allowed inside a rollback loop; "
			+ "call it from logic outside the simulation, for example an after_tick_loop handler")
		return ERR_UNAVAILABLE
	var entity: Entity = _entities.get(peer_id)
	if entity == null or not is_instance_valid(entity.node):
		return ERR_UNAVAILABLE
	var normalized := {}
	for key: Variant in values:
		var field := String(key)
		if _sdk_data_props.has(field) != sdk:
			SdkLog.error("sync", "[move_sync] set_movement_data() rejected \"%s\": %s" % [field,
				"it is not the SDK Character's own movement state" if sdk else
				"it is the SDK Character's own movement state; write only the game's _move_data() fields"])
			return ERR_INVALID_PARAMETER
		var problem := data_value_error(field, values[key])
		if not problem.is_empty():
			SdkLog.error("sync", "[move_sync] set_movement_data() rejected %s" % problem)
			return ERR_INVALID_PARAMETER
		normalized[field] = values[key]
	if normalized.is_empty():
		return OK
	var record: Dictionary = _data_writes.get(peer_id, {})
	if int(record.get("generation", 0)) != entity.generation:
		record = {"generation": entity.generation, "pending": [], "log": []}
		_data_writes[peer_id] = record
	(record.pending as Array).append({"values": normalized, "requested": NetworkTime.tick})
	return OK


## Rollback: called by MoveDriver before `_move_tick` for `tick`. Stamps pending
## writes at their first simulated tick, replays logged writes of this tick and
## marks the node mutated so netfox records the result even for ticks it has
## already transmitted (its first recorded state is otherwise final).
##
## A write is stamped only at a tick whose state netfox has recorded
## (`recorded`). netfox restores a tick older than its earliest record from that
## earliest record, a later state; a write stamped there, typically in the first
## ticks after spawn, would be replayed on top of its own effect.
func apply_data_writes(peer_id: int, tick: int, node: Node) -> void:
	var record: Dictionary = _data_writes.get(peer_id, {})
	if record.is_empty():
		return
	if int(record.generation) != entity_generation(node):
		_data_writes.erase(peer_id)
		return
	var sync: Node = node.get_node_or_null(^"RollbackSynchronizer")
	# netfox exposes no public query for a recorded tick; the vendored version
	# keeps it in `_states`. Without it no write can be stamped safely.
	var states: Variant = sync.get("_states") if sync != null else null
	if states == null or not states.has_method(&"has"):
		SdkLog.error("sync", "[move_sync] the vendored netfox RollbackSynchronizer has no state history "
			+ "(_states); set_movement_data() cannot be applied")
		_data_writes.erase(peer_id)
		return
	var recorded: bool = states.has(tick)
	var predicted: bool = sync.is_predicting()
	var pending: Array = record.pending
	var still_pending: Array = []
	for write: Dictionary in pending:
		if tick >= int(write.requested) and recorded:
			(record.log as Array).append({"tick": tick, "values": write.values,
				"requested": write.requested, "predicted": predicted})
		else:
			still_pending.append(write)
	record.pending = still_pending
	var applied := false
	var kept: Array = []
	var oldest := NetworkRollback.history_start
	for write: Dictionary in record.log:
		if int(write.tick) < oldest:
			continue
		kept.append(write)
		if int(write.tick) == tick:
			for field: String in write.values:
				node.set(field, write.values[field])
			applied = true
	record.log = kept
	if applied:
		NetworkRollback.mutate(node, tick)


## Snapshot: called by the server before the Character's next `_move_tick`.
func apply_pending_data_writes(peer_id: int, node: Node) -> void:
	var record: Dictionary = _data_writes.get(peer_id, {})
	if record.is_empty():
		return
	_data_writes.erase(peer_id)
	if int(record.generation) != entity_generation(node):
		return
	for write: Dictionary in record.pending:
		for field: String in write.values:
			node.set(field, write.values[field])


## Test-only view of the server write log of `peer_id`.
func _data_write_log_for_test(peer_id: int) -> Array:
	return (_data_writes.get(peer_id, {}) as Dictionary).get("log", [])


## Test-only: register server entity kinds so the extension predicate and the
## schema fingerprint can be exercised before server entities ship.
func _set_entity_kinds_for_test(kinds: Dictionary) -> void:
	_entity_kinds = kinds.duplicate(true)
	_refresh_schema()


func schema_entries() -> PackedStringArray:
	return _schema_entries


func schema_fingerprint() -> String:
	return _schema_fingerprint


## Normalize every declaration both ends must share into one line each, in a
## fixed order: Character state, data and input in declaration order (netfox
## encodes them by position), input constraints sorted by field and key with
## numbers written as floats, then server entity kinds sorted by name. The
## fingerprint is the SHA-256 of the lines joined by newlines, so the same
## declaration yields the same bytes in every process.
func _refresh_schema() -> void:
	var entries := PackedStringArray()
	for prop: String in _state_props:
		entries.append("character.state %s %s" % [prop, type_string(int(_state_types[prop]))])
	for field: String in _data_props:
		var group := "character.sdk" if _sdk_data_props.has(field) else "character.data"
		entries.append("%s %s %s" % [group, field, type_string(int(_data_types[field]))])
	for field: String in _input_spec:
		entries.append("character.input %s %s" % [field, type_string(typeof(_input_spec[field]))])
	var constrained: Array[String] = []
	for field: Variant in _input_constraints:
		constrained.append(String(field))
	constrained.sort()
	for field: String in constrained:
		var rule: Dictionary = _input_constraints[field]
		var keys: Array[String] = []
		for key: Variant in rule:
			keys.append(String(key))
		keys.sort()
		for key: String in keys:
			var bound: Variant = rule[key] if rule.has(key) else rule[StringName(key)]
			entries.append("character.constraint %s.%s %s" % [field, key, _canonical_value(bound)])
	var kinds: Array[String] = []
	for kind: Variant in _entity_kinds:
		kinds.append(String(kind))
	kinds.sort()
	for kind: String in kinds:
		var schema: Dictionary = _entity_kinds.get(kind, _entity_kinds.get(StringName(kind), {}))
		entries.append("entity %s" % kind)
		for section: String in ["state", "data"]:
			var fields: Dictionary = schema.get(section, {})
			for field: Variant in fields:
				entries.append("entity %s.%s %s %s" % [kind, section, field, type_string(int(fields[field]))])
	_schema_entries = entries
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	if not entries.is_empty(): hashing.update("\n".join(entries).to_utf8_buffer())
	_schema_fingerprint = hashing.finish().hex_encode()


## Numbers are written as floats so that `0` and `0.0` normalize alike.
static func _canonical_value(value: Variant) -> String:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
		return var_to_str(float(value))
	return var_to_str(value)


## "" when spawn data of `version` matches this end's schema (design section
## 8.2); otherwise the error to report. Every mismatch fails closed.
func _spawn_schema_error(version: int, payload: Dictionary) -> String:
	if version == SPAWN_PAYLOAD_VERSION:
		if not uses_extension():
			return ""
		return ("received spawn data without a synchronized object schema, but this end "
			+ "declares one (fingerprint %s). The server does not use the same synchronized " % _validated_fingerprint(_schema_fingerprint)
			+ "object schema; client and server builds differ. Both ends must run the same "
			+ "game build and SDK version.")
	if version == SPAWN_PAYLOAD_EXTENDED_VERSION:
		var theirs := _validated_fingerprint(payload.get("schema"))
		if not theirs.is_empty() and uses_extension() and theirs == _schema_fingerprint:
			return ""
		var ours := _validated_fingerprint(_schema_fingerprint) if uses_extension() else "none"
		if theirs.is_empty(): theirs = "invalid"
		return ("synchronized object schema mismatch: received %s, this end has %s; first " % [theirs, ours]
			+ "difference: %s. Client and server builds differ; both ends must run the same " % _first_schema_difference(payload.get("schema_entries", []))
			+ "game build and SDK version.")
	return ("received spawn data of version %d; this end understands %d and %d. "
		% [version, SPAWN_PAYLOAD_VERSION, SPAWN_PAYLOAD_EXTENDED_VERSION]
		+ "Client and server must run the same SDK version.")


static func _validated_fingerprint(value: Variant) -> String:
	if value is String and value.length() == 64 and RegEx.create_from_string("^[a-f0-9]{64}\\z").search(value) != null:
		return value
	return ""


func _queue_schema_failure(version: int, payload: Dictionary) -> void:
	if _schema_failure != null or not _started or _frozen_for_close:
		return
	var details := {"payload_version": version}
	var local := _validated_fingerprint(_schema_fingerprint)
	if not local.is_empty(): details["local_fingerprint"] = local
	var remote := _validated_fingerprint(payload.get("schema"))
	if not remote.is_empty():
		details["remote_fingerprint"] = remote
	_schema_failure = SdkError.new("SYNC_SCHEMA_MISMATCH",
		"Client and server synchronization schemas differ; load a compatible game version", details)
	_schema_failure.retryable = false
	_publish_schema_failure.call_deferred(_schema_failure)


func _publish_schema_failure(issue: SdkError) -> void:
	# A retired runtime cannot fail its replacement, and stop must never run from
	# inside MultiplayerSpawner.spawn_function while Godot still owns its result.
	if _started and not _frozen_for_close and _schema_failure == issue:
		schema_failed.emit(issue.copy())


func _first_schema_difference(raw: Variant) -> String:
	# Wire entries are used only for comparison. Never echo remote values/keys,
	# even on the local error log: they may contain credentials or control text.
	if not raw is Array and not raw is PackedStringArray:
		return "schema entry metadata is invalid"
	var ours := _schema_entries if uses_extension() else PackedStringArray()
	for i: int in maxi(raw.size(), ours.size()):
		var remote: Variant = raw[i] if i < raw.size() else null
		var local := ours[i] if i < ours.size() else ""
		if remote != local:
			var fields := local.split(" ", false)
			if fields.size() >= 2 and fields[0] in ["character.state", "character.sdk", "character.data", "character.input", "character.constraint", "entity"] \
					and fields[1].length() <= 64 and RegEx.create_from_string("^[A-Za-z0-9_.-]+\\z").search(fields[1]) != null:
				return "entry %d differs (local %s %s)" % [i, fields[0], fields[1]]
			return "entry %d differs" % i
	return "the entries are equal but the fingerprints differ"


## Local pending input for the snapshot uplink.
func pending_input() -> Dictionary:
	return _pending


## The drive mode in use, `rollback` or `snapshot` (see `MoveSyncConfig.mode()`).
func mode() -> String:
	return _mode


## With Platform present, a peer becomes gameplay-visible only after runtime
## admission, including local debug mode. Standalone MoveSync without Platform
## keeps its historical peer-connected behavior.
func is_peer_admitted(peer_id: int) -> bool:
	if not _admission_gated:
		return true
	if not _admitted_peers.has(peer_id):
		return false
	if not is_instance_valid(_admission_source):
		return false
	var admitted: Variant = _admission_source.call("is_peer_admitted", peer_id)
	return admitted is bool and admitted

## A verified transfer preparation may build its scene/entity before arrival.
## Input, simulation and public gameplay still require is_peer_admitted().
func can_simulate(peer_id: int) -> bool:
	if not is_peer_admitted(peer_id):
		return false
	if not gameplay_gate.is_valid():
		return true
	var allowed: Variant = gameplay_gate.call(peer_id)
	return allowed is bool and allowed

func is_peer_present(peer_id: int) -> bool:
	if not _admission_gated: return true
	if not is_instance_valid(_admission_source): return false
	var present: Variant = _admission_source.call("is_peer_present", peer_id) if _admission_source.has_method("is_peer_present") else _admission_source.call("is_peer_admitted", peer_id)
	return present is bool and present


## Measured round-trip time in milliseconds in snapshot mode; 0.0 when there is no snapshot driver.
func rtt_ms() -> float:
	return _snapshot.rtt_ms() if _snapshot != null else 0.0


## Latest authoritative simulation tick known to this client, or -1 before the
## first authoritative state. Snapshot reads its buffer; rollback reads each live
## entity's netfox history transmitter. This is a low-frequency health query.
func authority_tick() -> int:
	if _typed != null: return _typed.authority_tick()
	if _mode == ConfigScript.MODE_SNAPSHOT:
		return _snapshot.authority_tick() if is_instance_valid(_snapshot) else -1
	var latest := -1
	for entity: Entity in _entities.values():
		if not is_instance_valid(entity.node):
			continue
		var synchronizer := entity.node.get_node_or_null(^"RollbackSynchronizer")
		if synchronizer != null and synchronizer.has_method("get_last_known_state"):
			var last_known: Variant = synchronizer.call("get_last_known_state")
			if last_known is int:
				latest = maxi(latest, int(last_known))
	return latest


## Accessors validate the instance themselves: a character can be freed by a
## path other than stop() (spawner cleanup on disconnect), leaving a dangling
## entry. Handing it out crashes the caller on its first .position; a disconnect
## once produced over two hundred thousand "Invalid access to property
## 'position' on a base object of type 'Nil'" lines.
func of(peer_id: int) -> Node:
	# Untyped local on purpose: assigning a freed instance to a typed variable
	# errors at the assignment, before is_instance_valid() can check it. The same
	# holds wherever this file reads an entity's node.
	#
	# Check, do not erase: an accessor that silently drops a character would
	# skip character_removed. _prune() owns that cleanup.
	var entity: Entity = _entities.get(peer_id)
	if entity == null or not entity.announced:
		return null
	var node = entity.node
	return node if is_instance_valid(node) else null


## All announced Characters that are still valid, as peer id to [Node].
func all() -> Dictionary:
	var out := {}
	for id: int in _entities.keys():
		var node = _entities[id].node
		if id > 0 and is_instance_valid(node) and _entities[id].announced:
			out[id] = node
	return out


## Live entities with a valid node, for the drivers.
func entities() -> Array[Entity]:
	var out: Array[Entity] = []
	for entity: Entity in _entities.values():
		if is_instance_valid(entity.node):
			out.append(entity)
	return out


## Public entity IDs select a current view, never authorize a typed operation.
## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func entity_node(id: int) -> Node:
	if _typed == null: return of(id)
	for entity: SimulationEntity in _typed_entities.values():
		if entity.reference.id != id or not is_instance_valid(entity.node): continue
		if multiplayer.is_server(): return entity.node
		return entity.node if _typed.is_announced(entity.reference) else null
	return null


func entity_of(peer_id: int) -> Entity:
	return _entities.get(peer_id)


func entity_spawn_tick(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	return int(node.get_meta(ENTITY_SPAWN_TICK_META, 0))


## Presentation clock shared by movement and reliable Character state.
func presentation_tick() -> float:
	return _snapshot.presentation_tick() if is_instance_valid(_snapshot) and not multiplayer.is_server() else float(NetworkTime.tick)


## Client: the epoch of the map the local player is in, 0 when none.
func current_map_epoch() -> int:
	return _current_map_epoch


## Server: the map `peer_id` is a member of, or "" when none.
func member_map(peer_id: int) -> String:
	if peer_id < 0:
		var entity: Entity = _entities.get(peer_id)
		return entity.map_name if entity != null else ""
	return _members.get(peer_id, "")


## Server: the epoch of an open map, 0 when it is not open.
func map_epoch(map_name: String) -> int:
	if _maps == null or not is_instance_valid(_maps):
		return 0
	var host: MapsScript.MapHost = _maps.host(map_name)
	return host.epoch if host != null else 0


## Server: the remote members of a map, i.e. every peer that must receive its
## spawns, state and relayed input. Peer 1 is the authority itself.
func map_audience(map_name: String) -> Array[int]:
	var out: Array[int] = []
	var connected := multiplayer.get_peers()
	for peer: int in _members:
		if peer != 1 and _members[peer] == map_name and peer in connected:
			out.append(peer)
	return out


## Server: the remote peers that must receive messages about an entity: its
## observers (move_sync/README.md, "Area of interest"), which are always members of its map.
## With AOI off (view_radius INF) these are exactly the map's members.
func entity_audience(peer_id: int) -> Array[int]:
	var out: Array[int] = []
	var entity: Entity = _entities.get(peer_id)
	if entity == null:
		return out
	var connected := multiplayer.get_peers()
	for observer: int in observers_of(peer_id):
		if observer != 1 and observer in connected and _members.get(observer, "") == entity.map_name:
			out.append(observer)
	return out


## Server: the AOI relation of an open map, null when it is not open.
func map_relation(map_name: String) -> RefCounted:
	var host := map_host(map_name)
	return host.relation if host != null else null


## Server: every peer that sees `peer_id`'s entity, its owner included, as fixed
## at the last tick boundary.
func observers_of(peer_id: int) -> PackedInt32Array:
	var entity: Entity = _entities.get(peer_id)
	var relation := map_relation(entity.map_name) if entity != null else null
	if relation == null: return PackedInt32Array()
	if entity.reference != null: return relation.subject_observers(entity.reference)
	return relation.observers_of(peer_id)


## Server: the entities `observer` sees in its map, its own included.
func visible_entities(observer: int) -> PackedInt32Array:
	var relation := map_relation(_members.get(observer, ""))
	return relation.visible_to(observer) if relation != null else PackedInt32Array()


## Server: the view period of a pair; 0 for the own entity, -1 when not visible.
func view_period(observer: int, entity_peer: int) -> int:
	var entity: Entity = _entities.get(entity_peer)
	if entity == null or _members.get(observer, "") != entity.map_name:
		return -1
	var relation := map_relation(entity.map_name)
	if relation == null: return -1
	# Typed movement and Character state must carry the same canonical view.
	# The legacy peer relation allocates a separate period counter.
	if entity.reference != null: return relation.subject_period(observer, entity.reference)
	return relation.period(observer, entity_peer)


## Client: the view period of an entity; 0 for the own one, -1 before view_begin.
func entity_period(peer_id: int) -> int:
	var entity: Entity = _entities.get(peer_id)
	return entity.period if entity != null else -1


## Client: whether `peer_id`'s live entity is in exactly this generation and view.
func live_view(peer_id: int, generation: int, period: int) -> bool:
	var entity: Entity = _entities.get(peer_id)
	return entity != null and entity.generation == generation and entity.period == period


## Client: a view of a remote entity begins (move_sync/README.md, "Area of interest"). The
## announced state replaces the replayed spawn argument, and the interpolator
## starts from it instead of sliding.
func begin_view(peer_id: int, generation: int, period: int, _tick: int, state: Dictionary) -> bool:
	if multiplayer.is_server() or peer_id == multiplayer.get_unique_id():
		return false
	var entity: Entity = _entities.get(peer_id)
	if entity == null or entity.generation != generation or not is_instance_valid(entity.node):
		return false
	if entity.period >= period:
		return entity.period == period
	# The router attaches the current period at dispatch. Retire any queued
	# baseline acknowledgement before it can acquire the new period.
	_forget_ack(entity.node, 1)
	entity.period = period
	for prop: String in state_props(entity.node):
		if state.has(prop):
			entity.node.set_indexed(prop, state[prop])
	apply_data(entity.node, state)
	var interpolator := entity.node.get_node_or_null(^"TickInterpolator")
	if interpolator != null and interpolator.has_method(&"teleport"):
		interpolator.teleport()
	_announce(entity)
	return true


# Internal implementation

# Only the deferred call for this generation owns these declarations. No probe
# Node or game-owned collection survives synchronous validation.
class PreparedScenes:
	const _MAX_DEPTH := 64
	const _CHAR_DECL_METHODS: Array[String] = ["_move_state", "_move_data", "_move_input", "_move_input_constraints", "_move_validate_mode"]
	const _ENTITY_DECL_METHODS: Array[String] = ["_move_state", "_move_data"]
	const _KW: Dictionary = {"d": {"call": 1, "callv": 1, "get": 1, "get_indexed": 1}, "p": {"get_node": 1, "get_node_or_null": 1}, "c": {"get_child": 1, "get_children": 1, "find_child": 1, "find_children": 1, "get_node_and_resource": 1}, "t": {"get_tree": 1, "get_main_loop": 1}, "e": {"return": 1, "if": 1, "elif": 1, "else": 1, "and": 1, "or": 1, "not": 1, "in": 1, "is": 1}, "na": {26: 1, 27: 1, 81: 1, 82: 1, 85: 1}, "nb": {26: 1, 77: 1, 81: 1, 82: 1}}
	const _GDC_TOK: Dictionary = {10: "and", 11: "or", 12: "not", 26: "/", 27: "%", 28: "=", 40: "if", 41: "elif", 42: "else", 48: "return", 55: "class", 57: "const", 59: "extends", 60: "func", 61: "in", 62: "is", 65: "self", 67: "static", 68: "super", 70: "var", 73: "[", 74: "]", 75: "{", 76: "}", 77: "(", 78: ")", 79: ",", 80: ";", 81: ".", 82: "..", 84: ":", 85: "$", 86: "->"}
	var scenes: Dictionary[StringName, PackedScene] = {}
	var kinds: Dictionary = {}
	var character: PackedScene
	var mode: String
	var spatial := false
	var state: Array[String] = []
	var state_types: Dictionary = {}
	var data: Array[String] = []
	var data_types: Dictionary = {}
	var sdk_data: Array[String] = []
	var inputs: Dictionary = {}
	var constraints: Dictionary = {}
	var snapshots: Dictionary[PackedScene, Dictionary] = {}
	var _scan_ctx: Dictionary = {}
	static var _script_cache: Dictionary = {}

	func _ctx() -> Dictionary:
		if not _scan_ctx.is_empty(): return _scan_ctx
		var gc := {}; var rn := {}; var lp := Engine.get_main_loop()
		for g: Dictionary in ProjectSettings.get_global_class_list():
			var gp := String(g.get("path", "")); if not gp.begins_with(SDK_SCRIPT_PREFIX): gc[String(g.get("class", ""))] = gp
		for c: Node in ((lp as SceneTree).root.get_children() if lp is SceneTree else []): rn[String(c.name)] = true
		_scan_ctx = {"gc": gc, "rn": rn}; return _scan_ctx

	static func _is_compound(t: int) -> bool: return t == TYPE_OBJECT or t == TYPE_ARRAY or t == TYPE_DICTIONARY or t == TYPE_CALLABLE or t == TYPE_SIGNAL
	static func _is_scan_prop(prop: Dictionary, compound_only := true, skip_owner := true) -> bool:
		var t := int(prop.get("type", TYPE_NIL)); var u := int(prop.get("usage", 0)); var nm := String(prop.get("name", ""))
		return nm != "script" and (not skip_owner or nm != "owner") and (not compound_only or _is_compound(t) or t == TYPE_NIL) and not (u & (PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP)) and (u & (PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE)) != 0
	static func _add_ref(refs: Dictionary, obj: Object) -> void: var k := "o:%d" % obj.get_instance_id(); if not refs.has(k): refs[k] = weakref(obj)
	static func _is_ident(c: int, digit := true) -> bool: return (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95 or (digit and c >= 48 and c <= 57)
	static func _delim_delta(s: String) -> int: return s.count("(") - s.count(")") + s.count("[") - s.count("]") + s.count("{") - s.count("}")
	static func _skip_ws(s: String, i: int, nl := true, step := 1) -> int:
		while i >= 0 and i < s.length() and (s.unicode_at(i) == 32 or s.unicode_at(i) == 9 or (nl and (s.unicode_at(i) == 10 or s.unicode_at(i) == 13))): i += step
		return i
	static func _scan_ident(s: String, i: int, step := 1) -> int:
		while i >= 0 and i < s.length() and _is_ident(s.unicode_at(i)): i += step
		return i
	static func _indexed_prop(raw: String) -> String: var t := raw.substr(1) if raw.begins_with(":") else raw; var c := t.find(":"); return t.substr(0, c) if c >= 0 else t
	static func _skip_balanced(s: String, open_p: int) -> int:
		var d := 0
		for k: int in range(open_p, s.length()):
			var c := s.unicode_at(k); d += 1 if (c == 40 or c == 91 or c == 123) else (-1 if (c == 41 or c == 93 or c == 125) else 0)
			if d == 0: return k + 1
		return s.length()
	static func _is_assign_at(s: String, p: int) -> bool:
		var n := s.length(); if p >= n: return false
		var c1 := s.unicode_at(p); var c2 := s.unicode_at(p + 1) if p + 1 < n else 0; var c3 := s.unicode_at(p + 2) if p + 2 < n else 0
		return (c1 == 61 and c2 != 61) or (c2 == 61 and (c1 == 43 or c1 == 45 or c1 == 42 or c1 == 47 or c1 == 37 or c1 == 38 or c1 == 124 or c1 == 94)) or (c3 == 61 and ((c1 == 42 and c2 == 42) or (c1 == 60 and c2 == 60) or (c1 == 62 and c2 == 62)))
	static func _base_props(bt: StringName) -> Dictionary:
		if _script_cache.has(bt): return _script_cache[bt]
		var out := {}
		for p: Dictionary in (ClassDB.class_get_property_list(bt) if (not String(bt).is_empty() and ClassDB.class_exists(bt)) else []): out[String(p["name"])] = true
		_script_cache[bt] = out; return out
	static func _strip_comments_and_strings(src: String, literals: Array[String]) -> String:
		var out := PackedStringArray(); var n := src.length(); var i := 0
		while i < n:
			var ch := src.unicode_at(i)
			if ch == 35:
				while i < n and src.unicode_at(i) != 10: i += 1
			elif ch == 34 or ch == 39:
				var q := src.substr(i, 1); var raw := i > 0 and src.unicode_at(i - 1) == 114 and (i == 1 or not _is_ident(src.unicode_at(i - 2)))
				var tri := i + 2 < n and src.substr(i, 3) == q + q + q; i += 3 if tri else 1; var val := PackedStringArray(); var nls := 0
				while i < n:
					var c := src.unicode_at(i)
					if not raw and c == 92 and i + 1 < n: val.append(src.substr(i + 1, 1)); i += 2; continue
					if tri and i + 2 < n and src.substr(i, 3) == q + q + q: i += 3; break
					i += 1
					if c == 10:
						nls += 1; if not tri: break
						val.append("\n")
					elif not tri and c == ch: break
					else: val.append(src.substr(i - 1, 1))
				out.append("\"%d\"" % literals.size()); literals.append("".join(val)); if nls > 0: out.append("\n".repeat(nls))
			else:
				var s0 := i; i += 1
				while i < n and src.unicode_at(i) != 35 and src.unicode_at(i) != 34 and src.unicode_at(i) != 39: i += 1
				out.append(src.substr(s0, i - s0))
		return "".join(out)
	static func _decode_gdc_stripped(scr: GDScript, literals: Array[String]) -> String:
		if scr.resource_path.is_empty(): return ""
		var p := scr.resource_path if scr.resource_path.ends_with(".gdc") else scr.resource_path.get_basename() + ".gdc"
		var bs := FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else PackedByteArray()
		if bs.size() < 12 or bs.slice(0, 4).get_string_from_ascii() != "GDSC" or bs.decode_u32(4) != 101 or bs.decode_u32(8) > 67108864: return ""
		var dsz := bs.decode_u32(8); var pay := bs.slice(12).decompress(dsz, FileAccess.COMPRESSION_ZSTD) if dsz > 0 else bs.slice(12); var plen := pay.size()
		if (dsz > 0 and plen != dsz) or plen < 16: return ""
		var id_c := pay.decode_u32(0); var co_c := pay.decode_u32(4); var tl_c := pay.decode_u32(8); var tk_c := pay.decode_u32(12); var pos := 16
		var ids: Array[String] = []; var consts: Array = []; var tcols := {}; var out := PackedStringArray(); var prev_k := -1
		for _i: int in id_c:
			var sl := pay.decode_u32(pos) if pos + 4 <= plen else -1; pos += 4; if sl < 0 or pos + sl * 4 > plen: return ""
			var cs := PackedStringArray()
			for _j: int in sl: cs.append(String.chr(pay.decode_u32(pos) ^ 0xb6b6b6b6)); pos += 4
			ids.append("".join(cs))
		for _i: int in co_c:
			var vsz := pay.decode_var_size(pos, false) if pos < plen else 0; if vsz <= 0 or pos + vsz > plen: return ""
			consts.append(pay.decode_var(pos, false)); pos += vsz
		if pos + tl_c * 16 > plen: return ""
		pos += tl_c * 8
		for _i: int in tl_c: tcols[pay.decode_u32(pos)] = pay.decode_u32(pos + 4); pos += 8
		for i: int in tk_c:
			if pos >= plen or ((pay[pos] & 0x80) != 0 and pos + 8 > plen): return ""
			var b0 := pay[pos]; var ext := (b0 & 0x80) != 0; var w := pay.decode_u32(pos) if ext else b0
			var k := (w & 0x7f) if ext else b0; var d := (w >> 8) if ext else 0; pos += 8 if ext else 1
			if tcols.has(i): out.append(("\n" if i > 0 else "") + ("\t" if int(tcols[i]) > 1 else "")); prev_k = -1
			var ts := "+=" if (k >= 29 and k <= 39) else String(_GDC_TOK.get(k, "~"))
			if (k == 1 or k == 2) and d >= ids.size(): return ""
			if k == 3 and d >= consts.size(): return ""
			if k == 1 or k == 2: ts = ids[d]
			elif k == 3:
				var cv: Variant = consts[d]
				if cv is String or cv is StringName or cv is NodePath: ts = "\"%d\"" % literals.size(); literals.append(String(cv))
				else: ts = str(int(cv)) if (typeof(cv) == TYPE_INT and int(cv) >= 0) else "0"
			if prev_k >= 0 and not (_KW["na"] as Dictionary).has(prev_k) and not (_KW["nb"] as Dictionary).has(k): out.append(" ")
			out.append(ts); prev_k = k
		return "".join(out) if pos == plen else ""
	static func _read_lit(s: String, i: int, literals: Array[String]) -> Dictionary:
		var p := _skip_ws(s, i); var n := s.length()
		if p < n and (s.unicode_at(p) == 38 or s.unicode_at(p) == 94 or (s.unicode_at(p) == 114 and p + 1 < n and s.unicode_at(p + 1) == 34)): p += 1
		if p >= n or s.unicode_at(p) != 34: return {}
		var de := p + 1
		while de < n and s.unicode_at(de) >= 48 and s.unicode_at(de) <= 57: de += 1
		var idx := int(s.substr(p + 1, de - p - 1)) if de > p + 1 and de < n and s.unicode_at(de) == 34 else -1
		return {"val": literals[idx], "end": de + 1} if idx >= 0 and idx < literals.size() else {}
	static func _read_arg(s: String, open_p: int, arg_idx: int, literals: Array[String]) -> Dictionary:
		var n := s.length(); var p := open_p + 1; var depth := 0; var commas := 0
		while arg_idx > 0 and p < n:
			var c := s.unicode_at(p); var dd := 1 if (c == 40 or c == 91 or c == 123) else (-1 if (c == 41 or c == 93 or c == 125) else 0)
			if dd < 0 and depth == 0: return {"kind": "missing", "end": p + 1}
			depth += dd
			if c == 44 and depth == 0:
				commas += 1; if commas == arg_idx: p += 1; break
			p += 1
		if commas < arg_idx: return {"kind": "missing", "end": n}
		p = _skip_ws(s, p); if p < n and s.unicode_at(p) == 41: return {"kind": "empty", "end": p + 1}
		var lit := _read_lit(s, p, literals); var after := _skip_ws(s, int(lit["end"])) if not lit.is_empty() else -1
		if after >= 0 and after < n and (s.unicode_at(after) == 41 or s.unicode_at(after) == 44): return {"kind": "lit", "val": lit["val"], "single": s.unicode_at(after) == 41, "end": after + 1}
		var end_p := _skip_balanced(s, open_p); var has_comma := false
		for k: int in range(p, end_p - 1):
			var c := s.unicode_at(k); depth += 1 if (c == 40 or c == 91 or c == 123) else (-1 if (c == 41 or c == 93 or c == 125) else 0)
			if c == 44 and depth == 0: has_comma = true; break
		return {"kind": "expr", "single": not has_comma, "end": end_p}
	static func _bind_path(flags: Dictionary, path: String, member := "", dyn := false) -> void:
		if path.begins_with("/"): flags["external_tree"] = true; return
		if dyn: flags["path_dyn"][path] = true
		elif member.is_empty(): flags["path_all_ids"][path] = true
		else:
			if not flags["path_members"].has(path): flags["path_members"][path] = {}
			flags["path_members"][path][member] = true
	static func _consume_path_chain(body: String, pos: int, path: String, literals: Array[String], flags: Dictionary) -> int:
		var n := body.length()
		while true:
			var p := _skip_ws(body, pos, false); var ch := body.unicode_at(p) if p < n else 0; var ce := -1; var ret := pos
			if ch == 91:
				var lit := _read_lit(body, p + 1, literals); var a := _skip_ws(body, int(lit["end"])) if not lit.is_empty() else -1
				if a >= 0 and a < n and body.unicode_at(a) == 93: _bind_path(flags, path, String(lit["val"])); ce = a + 1; ret = a + 1
				else: _bind_path(flags, path, "", true); return p + 1
			elif ch == 46:
				var ms := _skip_ws(body, p + 1, false); if ms >= n or not _is_ident(body.unicode_at(ms), false): _bind_path(flags, path); return pos
				var me := _scan_ident(body, ms + 1); var mn := body.substr(ms, me - ms); var lp := _skip_ws(body, me, false); var hc := lp < n and body.unicode_at(lp) == 40
				if hc and ((_KW["p"] as Dictionary).has(mn) or (_KW["d"] as Dictionary).has(mn)):
					var arg := _read_arg(body, lp, 0, literals)
					if (_KW["p"] as Dictionary).has(mn):
						if arg["kind"] == "lit" and bool(arg["single"]): var sub := String(arg["val"]); path = sub if sub.begins_with("/") else (path + "/" + sub); pos = int(arg["end"]); continue
						_bind_path(flags, path, "", true); flags["sub_walk"] = true; return lp + 1
					if arg["kind"] != "lit": _bind_path(flags, path, "", true); return lp + 1
					var tm := _indexed_prop(String(arg["val"])) if mn == "get_indexed" else String(arg["val"])
					if (_KW["t"] as Dictionary).has(tm): flags["external_tree"] = true
					if (_KW["p"] as Dictionary).has(tm) or (_KW["c"] as Dictionary).has(tm) or (_KW["d"] as Dictionary).has(tm) or tm == "get_parent" or tm == "get_property_list": _bind_path(flags, path, "", true); flags["sub_walk"] = true
					else: _bind_path(flags, path, tm)
					ce = _skip_balanced(body, lp); ret = int(arg["end"])
				elif (_KW["t"] as Dictionary).has(mn): flags["external_tree"] = true; return me
				elif (_KW["c"] as Dictionary).has(mn) or mn == "get_property_list" or mn == "get_parent":
					_bind_path(flags, path, "", true); if (_KW["c"] as Dictionary).has(mn): flags["sub_walk"] = true
					return me
				else: _bind_path(flags, path, mn); ce = _skip_balanced(body, lp) if hc else me; ret = me
			else: _bind_path(flags, path); return pos
			var nx := _skip_ws(body, ce, false); if nx < n and (body.unicode_at(nx) == 46 or body.unicode_at(nx) == 91): _bind_path(flags, path)
			return ret
		return pos
	static func _parse_top_member_name(s: String) -> Dictionary:
		while s.begins_with("@"):
			var i := _scan_ident(s, 1); if i < s.length() and s.unicode_at(i) == 40: i = _skip_balanced(s, i)
			s = s.substr(i).strip_edges()
		if s.begins_with("static "): s = s.substr(7).strip_edges()
		var is_func := s.begins_with("func "); if not is_func and not s.begins_with("var "): return {}
		s = s.substr(5 if is_func else 4).strip_edges(); var end := _scan_ident(s, 0)
		return {} if end == 0 or not _is_ident(s.unicode_at(0), false) or (is_func and (end >= s.length() or s.substr(end).strip_edges().find("(") != 0)) else {"name": s.substr(0, end), "is_func": is_func}
	static func _extract_members(stripped: String, var_out: Dictionary = {}) -> Dictionary:
		var members := {}; var cur := ""; var lines := PackedStringArray(); var in_sig := false; var d := 0
		for raw: String in stripped.split("\n"):
			var ind := raw.begins_with(" ") or raw.begins_with("\t"); var tr := raw.strip_edges()
			if not cur.is_empty():
				if in_sig or d > 0:
					lines.append(raw); d += _delim_delta(raw); if in_sig and d <= 0 and raw.find(":") >= 0: in_sig = false
					continue
				if tr.is_empty() or ind: lines.append(raw); continue
				members[cur] = String(members.get(cur, "")) + "\n" + "\n".join(lines); cur = ""; lines.clear()
			if not ind and not tr.is_empty():
				var p := _parse_top_member_name(tr)
				if not p.is_empty():
					cur = String(p["name"]); if not bool(p["is_func"]): var_out[cur] = true
					lines = PackedStringArray([raw]); d = _delim_delta(raw); in_sig = bool(p["is_func"]) and (d > 0 or raw.find(":") < 0)
		if not cur.is_empty(): members[cur] = String(members.get(cur, "")) + "\n" + "\n".join(lines)
		return members
	static func _scan_body(body: String, literals: Array[String], used_ids: Dictionary, flags: Dictionary, wout: Dictionary = {}, mname := "", members: Dictionary = {}) -> void:
		var wm := not wout.is_empty(); var n := body.length(); var i := 0
		while i < n:
			var code := body.unicode_at(i)
			if code == 36 or (code == 37 and i + 1 < n and (_is_ident(body.unicode_at(i + 1), false) or body.unicode_at(i + 1) == 34)):
				var is_u := code == 37; var pr := _skip_ws(body, i - 1, false, -1) if is_u else -1; var pc := body.unicode_at(pr) if pr >= 0 else 0
				if not is_u or pr < 0 or not (_is_ident(pc) or pc == 41 or pc == 93 or pc == 34) or (_is_ident(pc) and (_KW["e"] as Dictionary).has(body.substr(_scan_ident(body, pr, -1) + 1, pr - _scan_ident(body, pr, -1)))):
					var pfx := "%" if is_u else ""; var lit := _read_lit(body, i + 1, literals) if (i + 1 < n and body.unicode_at(i + 1) == 34) else {}
					var path := pfx + String(lit["val"]) if not lit.is_empty() else ""; var ep := int(lit["end"]) if not lit.is_empty() else -1
					if ep < 0:
						var j := i + 1
						while j < n:
							if not is_u and j + 1 < n and body.unicode_at(j) == 46 and (body.unicode_at(j + 1) == 46 or body.unicode_at(j + 1) == 47): j += 2; continue
							var ch := body.unicode_at(j)
							if _is_ident(ch) or (not is_u and (ch == 47 or ch == 37)): j += 1
							else: break
						if j > i + 1: path = pfx + body.substr(i + 1, j - i - 1); ep = j
					if ep >= 0:
						if wm: wout["paths"][path] = true
						i = ep if wm else _consume_path_chain(body, ep, path, literals, flags); continue
					if not is_u: (wout if wm else flags)["all_c" if wm else "all_children"] = true
				i += 1; continue
			if not _is_ident(code, false): i += 1; continue
			var start := i; i = _scan_ident(body, i + 1); var id := body.substr(start, i - start)
			var after := _skip_ws(body, i, false); var nc := body.unicode_at(after) if after < n else 0; var dot := _skip_ws(body, start - 1, false, -1); var recv := ""; var on_other := false
			if dot >= 0 and body.unicode_at(dot) == 46:
				var pe := _skip_ws(body, dot - 1, false, -1); var ps := _scan_ident(body, pe, -1) + 1 if pe >= 0 else 0; var pd := _skip_ws(body, ps - 1, false, -1)
				recv = body.substr(ps, pe - ps + 1) if pe >= ps and (pd < 0 or body.unicode_at(pd) != 46) else ""; on_other = recv != "self"
			if wm:
				if on_other: continue
				if id == "self" and nc == 91:
					var lit := _read_lit(body, after + 1, literals); var le := _skip_ws(body, int(lit["end"])) if not lit.is_empty() else -1
					if le >= 0 and le < n and body.unicode_at(le) == 93: wout["w"][String(lit["val"])] = true
					else: wout["any"] = true
				elif id == "self" and nc != 46:
					var ce := _skip_ws(body, dot - 1, false, -1) if (dot >= 0 and body.unicode_at(dot) == 40) else -1; var cs := _scan_ident(body, ce, -1) + 1 if ce >= 0 else 0
					var cn := body.substr(cs, ce - cs + 1) if ce >= cs else ""; if cn != "Callable" and cn != "Signal": wout["any"] = true
				elif id == "Callable" and nc == 40:
					var a1 := _skip_ws(body, after + 1); var a1e := _scan_ident(body, a1); var a1n := _skip_ws(body, a1e, false)
					if a1e > a1 and body.substr(a1, a1e - a1) == "self" and a1n < n and body.unicode_at(a1n) == 44:
						var a2 := _read_arg(body, after, 1, literals); var mn := String(a2.get("val", ""))
						if a2["kind"] == "lit" and bool(a2["single"]) and members.has(mn): wout["c"][mn] = true
						elif a2["kind"] != "missing": wout["any"] = true
				elif (id == "set" or id == "set_indexed" or id == "call" or id == "callv") and nc == 40:
					var cp := _skip_ws(body, _skip_balanced(body, after), false) if id == "set" else -1
					if cp >= 0 and cp < n and body.unicode_at(cp) == 58: continue
					var arg := _read_arg(body, after, 0, literals); var tm := String(arg.get("val", ""))
					if arg["kind"] != "lit": wout["any"] = true
					elif id == "set" or id == "set_indexed": wout["w"][_indexed_prop(tm) if id == "set_indexed" else tm] = true
					elif tm == "set_meta" or tm == "remove_meta": wout["meta"] = true
					elif members.has(tm): wout["c"][tm] = true
					else: wout["any"] = true
				elif (id == "set_meta" or id == "remove_meta") and nc == 40: wout["meta"] = true
				elif (_KW["p"] as Dictionary).has(id) and nc == 40:
					var arg := _read_arg(body, after, 0, literals)
					if arg["kind"] == "lit" and bool(arg["single"]): wout["paths"][String(arg["val"])] = true
					else: wout["all_c"] = true
				elif (_KW["c"] as Dictionary).has(id): wout["all_c"] = true
				elif id != mname and id != "self":
					if members.has(id): wout["c"][id] = true
					if not (_KW["e"] as Dictionary).has(id):
						wout["r"][id] = true
						if _is_assign_at(body, after) or nc == 91 or nc == 46: wout["w"][id] = true
						elif nc == 40 and id.begins_with("set_") and id.length() > 4: wout["w"][id.substr(4)] = true
				continue
			used_ids[id] = true
			if id == "Callable" and not on_other and nc == 40:
				var a2 := _read_arg(body, after, 1, literals)
				if a2["kind"] == "lit" and bool(a2["single"]): used_ids[String(a2["val"])] = true
				elif a2["kind"] != "missing": flags["dynamic"] = true; flags["child_dynamic"] = true
			if (_KW["p"] as Dictionary).has(id) and nc == 40:
				if not on_other:
					var arg := _read_arg(body, after, 0, literals)
					if arg["kind"] == "lit" and bool(arg["single"]): i = _consume_path_chain(body, int(arg["end"]), String(arg["val"]), literals, flags); continue
					flags["all_children"] = true
				else: flags["sub_walk"] = true
			elif (_KW["c"] as Dictionary).has(id): flags["all_children" if not on_other else "sub_walk"] = true
			elif id == "get_parent" and not on_other: flags["parent"] = true
			elif (_KW["t"] as Dictionary).has(id): flags["external_tree"] = true
			elif (_KW["d"] as Dictionary).has(id) and nc == 40:
				var arg := _read_arg(body, after, 0, literals)
				if arg["kind"] == "lit":
					var tm := _indexed_prop(String(arg["val"])) if id == "get_indexed" else String(arg["val"]); used_ids[tm] = true
					if (_KW["t"] as Dictionary).has(tm): flags["external_tree"] = true
					if (_KW["p"] as Dictionary).has(tm) or (_KW["c"] as Dictionary).has(tm): flags["all_children" if not on_other else "sub_walk"] = true
					elif (_KW["d"] as Dictionary).has(tm) or tm == "get_property_list": flags["dynamic" if not on_other else "child_dynamic"] = true
					elif tm == "get_parent" and not on_other: flags["parent"] = true
				elif arg["kind"] == "expr":
					if not on_other: flags["dynamic"] = true
					elif id == "get_indexed" or recv.is_empty(): flags["child_dynamic"] = true
					elif id == "call" or id == "callv": flags["dyn_call_recvs"][recv] = true
					elif id == "get" and bool(arg["single"]): flags["dyn_get_recvs"][recv] = true
			elif not on_other and id == "get_property_list": flags["dynamic"] = true
			if nc == 91 and id != "Array" and id != "Dictionary" and not (_KW["e"] as Dictionary).has(id):
				var lit := _read_lit(body, after + 1, literals); var le := _skip_ws(body, int(lit["end"])) if not lit.is_empty() else -1
				if le >= 0 and le < n and body.unicode_at(le) == 93: used_ids[String(lit["val"])] = true
				elif id == "self": flags["dynamic"] = true
				else:
					var di := _skip_ws(body, after + 1); var ds := di
					while di < n and body.unicode_at(di) >= 48 and body.unicode_at(di) <= 57: di += 1
					var de := _skip_ws(body, di)
					if not (di > ds and de < n and body.unicode_at(de) == 93): flags["dyn_get_recvs"][id] = true
	static func _ctor_hits(sw: Dictionary, wm: bool, all_ch: bool, rpaths: Dictionary, u: Dictionary, vis: Dictionary, we: Dictionary, cr: Dictionary, e: Dictionary, gc: Dictionary) -> bool:
		if bool(sw["any"]) or (bool(sw["meta"]) and wm) or (bool(sw["all_c"]) and (all_ch or not rpaths.is_empty())) or (all_ch and not (sw["paths"] as Dictionary).is_empty()): return true
		for wp: String in (sw["paths"] as Dictionary):
			for rp: String in rpaths:
				if wp == rp or wp.begins_with(rp + "/") or rp.begins_with(wp + "/") or wp.begins_with("%") or rp.begins_with("%") or wp.begins_with("..") or rp.begins_with(".."): return true
		for wn: String in (sw["w"] as Dictionary):
			if (u.has(wn) or vis.has(wn) or we.has(wn)) and ((e["vars"] as Dictionary).has(wn) or (e["bp"] as Dictionary).has(wn) or (e["consts"] as Dictionary).has(wn) or gc.has(wn)): return true
		for rn: String in cr:
			if (sw["r"] as Dictionary).has(rn): return true
		return false
	static func _close_ctor(entry: Dictionary, visited: Dictionary, used_ids: Dictionary, flags: Dictionary, watch_extra: Dictionary, comp_reads: Dictionary, ctx: Dictionary) -> bool:
		var ctor: Dictionary = entry["ctor"]; if ctor.is_empty(): return false
		var gc: Dictionary = ctx.get("gc", {}); var changed := false
		while true:
			var wm := used_ids.has("get_meta") or used_ids.has("get_meta_list") or used_ids.has("has_meta")
			var rpaths := (flags["path_members"] as Dictionary).duplicate(); rpaths.merge(flags["path_all_ids"]); rpaths.merge(flags["path_dyn"])
			var all_ch := bool(flags["all_children"]) or bool(flags["sub_walk"]); var pull := {}; var add: Array[String] = []; var grew := true
			for cm: String in ctor:
				if _ctor_hits(ctor[cm], wm, all_ch, rpaths, used_ids, visited, watch_extra, comp_reads, entry, gc): pull[cm] = true
			while grew and not pull.is_empty():
				grew = false
				for cm: String in ctor:
					if pull.has(cm): continue
					for cal: String in (ctor[cm]["c"] as Dictionary):
						if pull.has(cal): pull[cm] = true; grew = true; break
			for cm: String in pull:
				if not visited.has(cm): add.append(cm)
			if add.is_empty(): break
			changed = true; _expand_members(entry["members"], entry["literals"], add, visited, used_ids, flags)
		return changed
	static func _expand_members(members: Dictionary, literals: Array[String], seeds: Array[String], visited: Dictionary, used_ids: Dictionary, flags: Dictionary) -> void:
		var q: Array[String] = []
		for s: String in seeds:
			if members.has(s) and not visited.has(s): q.append(s)
		while not q.is_empty():
			var mn: String = q.pop_back(); if visited.has(mn): continue
			visited[mn] = true; var before := used_ids.size(); _scan_body(String(members[mn]), literals, used_ids, flags)
			if used_ids.size() > before:
				for ident: String in used_ids:
					if members.has(ident) and not visited.has(ident): q.append(ident)
	static func _analyze_script_deps(script: Script, entry_methods: Array[String], caller_ids: Dictionary = {}, ctx: Dictionary = {}) -> Dictionary:
		if script == null or (entry_methods.is_empty() and caller_ids.is_empty()): return {"analyzed": false}
		var sig: Array = []; var cur := script
		while cur != null and not cur.resource_path.begins_with(SDK_SCRIPT_PREFIX):
			sig.append([cur.get_instance_id(), cur.resource_path, cur.has_source_code(), cur.source_code if cur is GDScript else ""]); cur = cur.get_base_script()
		if sig.is_empty(): return {"analyzed": true, "touched": false}
		var sid := script.get_instance_id(); var entry: Dictionary = _script_cache.get(sid, {})
		if entry.is_empty() or entry.get("sig") != sig:
			var members := {}; var vars := {}; var consts := {}; var literals: Array[String] = []; var ok := true; cur = script
			while cur != null and not cur.resource_path.begins_with(SDK_SCRIPT_PREFIX):
				var gs := cur as GDScript; var stripped := "" if gs == null else (_strip_comments_and_strings(gs.source_code, literals) if (gs.has_source_code() and not gs.source_code.is_empty()) else (_decode_gdc_stripped(gs, literals) if not gs.has_source_code() else ""))
				if stripped.is_empty(): ok = false; break
				var ext := _extract_members(stripped, vars)
				for k: String in ext: members[k] = String(members.get(k, "")) + "\n" + String(ext[k])
				for ck0: Variant in cur.get_script_constant_map(): consts[String(ck0)] = true
				cur = cur.get_base_script()
			var ctor := {}; var ctor_r := {}; var cq: Array = ["_init", "_notification", "_set"] if ok else []
			for vn: String in (vars if ok else {}):
				var vb := String(members[vn]); if vb.find("(") >= 0 or vb.find("set") >= 0: cq.append(vn)
			while not cq.is_empty():
				var cm: String = cq.pop_back(); if ctor.has(cm) or not members.has(cm): continue
				var sw := {"w": {}, "r": {}, "c": {}, "paths": {}, "any": false, "meta": false, "all_c": false}
				_scan_body(String(members[cm]), literals, {}, {}, sw, cm, members); ctor[cm] = sw; ctor_r.merge(sw["r"])
				for cal: String in (sw["c"] as Dictionary):
					if not ctor.has(cal): cq.append(cal)
			if _script_cache.size() >= 128: _script_cache.clear()
			entry = {"sig": sig, "ok": ok, "members": members, "vars": vars, "consts": consts, "bp": _base_props(script.get_instance_base_type()), "literals": literals, "ctor": ctor, "ctor_r": ctor_r, "deps": {}}; _script_cache[sid] = entry
		if not bool(entry["ok"]): return {"analyzed": false}
		var ck: Array = caller_ids.keys(); ck.sort(); var dk := ",".join(entry_methods) + "|" + ",".join(ck); var dcache: Dictionary = entry["deps"]
		if dcache.has(dk): return dcache[dk]
		var members: Dictionary = entry["members"]; var literals: Array[String] = entry["literals"]; var seeds: Array[String] = entry_methods.duplicate()
		for k: String in members:
			if caller_ids.has(k) and not seeds.has(k): seeds.append(k)
		var res := {"analyzed": true, "touched": false}
		if not seeds.is_empty() or members.has("_get") or (not caller_ids.is_empty() and not (entry["ctor"] as Dictionary).is_empty()):
			var used_ids := {}; var visited := {}; var flags := {"dynamic": false, "all_children": false, "sub_walk": false, "child_dynamic": false, "external_tree": false, "parent": false, "path_members": {}, "path_all_ids": {}, "path_dyn": {}, "dyn_call_recvs": {}, "dyn_get_recvs": {}}
			if members.has("_get"): seeds.append("_get"); flags["dynamic"] = true
			_expand_members(members, literals, seeds, visited, used_ids, flags); _close_ctor(entry, visited, used_ids, flags, caller_ids, {}, ctx)
			if not visited.is_empty(): res = {"analyzed": true, "touched": true, "entry": entry, "members": members, "literals": literals, "visited": visited, "used_ids": used_ids, "flags": flags}
		if dcache.size() < 32: dcache[dk] = res
		return res
	static func _script_has_any_member(script: Script, names: Dictionary, props_too := true) -> bool:
		var cur := script
		while cur != null and not cur.resource_path.begins_with(SDK_SCRIPT_PREFIX):
			for m: Dictionary in cur.get_script_method_list():
				if String(m["name"]) == "_get" or String(m["name"]) == "_set" or names.has(String(m["name"])): return true
			for p: Dictionary in (cur.get_script_property_list() if props_too else []):
				if names.has(String(p["name"])): return true
			cur = cur.get_base_script()
		return false
	static func _collect_metas(obj: Object, root: Node, refs: Dictionary, ct: Array, rm: Dictionary, out_ids: Dictionary, out_refs: Dictionary = {}) -> bool:
		for mk: StringName in obj.get_meta_list():
			var mv: Variant = obj.get_meta(mk); if _is_compound(typeof(mv)) and not _collect_value_refs(mv, obj, root, refs, 0, [], ct, rm): return false
		out_ids.merge(rm); out_refs.merge(refs); return true
	static func _collect_value_refs(value: Variant, owner_obj: Object, root: Node, refs: Dictionary, depth: int, self_cbs: Array[String] = [], child_targets: Array = [], ref_methods: Dictionary = {}) -> bool:
		if depth > _MAX_DEPTH: return false
		var t := typeof(value)
		if t == TYPE_ARRAY:
			for it: Variant in (value as Array):
				if _is_compound(typeof(it)) and not _collect_value_refs(it, owner_obj, root, refs, depth + 1, self_cbs, child_targets, ref_methods): return false
		elif t == TYPE_DICTIONARY:
			for k: Variant in (value as Dictionary):
				if (_is_compound(typeof(k)) and not _collect_value_refs(k, owner_obj, root, refs, depth + 1, self_cbs, child_targets, ref_methods)) or (_is_compound(typeof((value as Dictionary)[k])) and not _collect_value_refs((value as Dictionary)[k], owner_obj, root, refs, depth + 1, self_cbs, child_targets, ref_methods)): return false
		elif t == TYPE_OBJECT and value != null and is_instance_valid(value):
			if value is RefCounted: _add_ref(refs, value as Object)
			elif not (owner_obj is Node and value is Node and (value == root or root.is_ancestor_of(value))): return false
			elif value != owner_obj: child_targets.append({"node": value, "methods": []})
		elif t == TYPE_CALLABLE or t == TYPE_SIGNAL:
			var cb := t == TYPE_CALLABLE; if (value as Callable).is_null() if cb else (value as Signal).is_null(): return true
			var tgt: Object = (value as Callable).get_object() if cb else (value as Signal).get_object(); var oid: int = (value as Callable).get_object_id() if cb else (value as Signal).get_object_id()
			if tgt != null and is_instance_valid(tgt):
				var rc := tgt is RefCounted
				if rc: _add_ref(refs, tgt)
				elif not (owner_obj is Node and tgt is Node and (tgt == root or root.is_ancestor_of(tgt))): return false
				if cb:
					if (value as Callable).is_custom(): return false
					var mn := String((value as Callable).get_method())
					if not mn.is_empty() or (tgt != owner_obj and not rc):
						if tgt == owner_obj: self_cbs.append(mn)
						elif rc: ref_methods[mn] = true
						else: child_targets.append({"node": tgt, "methods": [mn] if not mn.is_empty() else []})
			elif oid != 0: return false
			if cb and (value as Callable).get_bound_arguments_count() > 0: return _collect_value_refs((value as Callable).get_bound_arguments(), owner_obj, root, refs, depth + 1, self_cbs, child_targets, ref_methods)
		return true
	static func _is_unsafe_deps(u: Dictionary, f: Dictionary, pnames: Dictionary, ctx: Dictionary) -> bool:
		if bool(f.get("dynamic", false)) or bool(f.get("child_dynamic", false)) or bool(f.get("external_tree", false)) or (u.has("load") and not pnames.has("load")) or u.has("ResourceLoader") or (u.has("instantiate") and not pnames.has("instantiate")) or (u.has("preload") and u.has("new")): return true
		var rn: Dictionary = ctx.get("rn", {})
		for ident: String in u:
			if not pnames.has(ident) and rn.has(ident): return true
		return false
	static func _scan_obj_deps(obj: Object, root: Node, plist: Array, deps: Dictionary, out_refs: Dictionary, child_targets: Array, ref_methods: Dictionary, scr: Script = null, ctx: Dictionary = {}) -> Dictionary:
		var u: Dictionary = deps["used_ids"]; var visited: Dictionary = deps["visited"]; var f: Dictionary = deps["flags"]; var pnames := {}; var scanned := {}; var cloned := false
		var entry: Dictionary = deps.get("entry", {}); var ctor_r: Dictionary = entry.get("ctor_r", {}); var base_scr: Script = scr if scr != null else (obj.get_script() as Script if obj != null else null)
		while true:
			for p: Dictionary in plist:
				var pn: String = p["name"]; if u.has(pn): pnames[pn] = p
			if _is_unsafe_deps(u, f, pnames, ctx): return {"ok": false}
			var scbs: Array[String] = []; var cr := {}
			for pn: String in (pnames if obj != null else {}):
				if not ctor_r.is_empty() and _is_scan_prop(pnames[pn]) and ctor_r.has(pn): cr[pn] = true
				if scanned.has(pn) or not _is_scan_prop(pnames[pn]): continue
				scanned[pn] = true; var val: Variant = obj.get(pn)
				if _is_compound(typeof(val)) and not _collect_value_refs(val, obj, root, out_refs, 0, scbs, child_targets, ref_methods): return {"ok": false}
			var cur := base_scr
			while cur != null and not cur.resource_path.begins_with(SDK_SCRIPT_PREFIX):
				for sp: Dictionary in cur.get_property_list():
					var sn: String = sp["name"]; var sk := "s:%d:%s" % [cur.get_instance_id(), sn]
					if scanned.has(sk) or (int(sp.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE) == 0 or not (u.has(sn) or visited.has(sn)): continue
					scanned[sk] = true; var sv: Variant = cur.get(sn); out_refs[sk] = [weakref(cur), sn]
					if not ctor_r.is_empty() and _is_compound(typeof(sv)) and ctor_r.has(sn): cr[sn] = true
					if _is_compound(typeof(sv)) and not _collect_value_refs(sv, cur, root, out_refs, 0, scbs, child_targets, ref_methods): return {"ok": false}
				cur = cur.get_base_script()
			if scbs.is_empty() and cr.is_empty(): break
			if not cloned: u = u.duplicate(); visited = visited.duplicate(); f = f.duplicate(true); cloned = true
			var before := u.size() + visited.size()
			if not scbs.is_empty(): _expand_members(deps["members"], deps["literals"], scbs, visited, u, f)
			if not entry.is_empty(): _close_ctor(entry, visited, u, f, {}, cr, ctx)
			if u.size() + visited.size() == before: break
		for r: String in (f.get("dyn_call_recvs", {}) as Dictionary):
			if obj == null or not pnames.has(r) or typeof(obj.get(r)) != TYPE_CALLABLE: return {"ok": false}
		var rdyn := false
		for r: String in (f.get("dyn_get_recvs", {}) as Dictionary):
			var rt := typeof(obj.get(r)) if (obj != null and pnames.has(r)) else TYPE_NIL; if rt != TYPE_DICTIONARY and rt != TYPE_ARRAY: rdyn = true; break
		return {"ok": false} if rdyn and u.has("self") else {"ok": true, "dyn": rdyn, "u": u, "f": f}
	static func _check_ref_obj(o: Variant, ids: Dictionary, root: Node, refs: Dictionary, dyn: bool, seen: Dictionary, depth: int, track: bool, ctx: Dictionary) -> bool:
		if o == null or not is_instance_valid(o) or not o is RefCounted or o is PackedScene: return true
		if track: _add_ref(refs, o as Object)
		return _check_ext_script((o as Script) if o is Script else (o as Object).get_script() as Script, ids, null if o is Script else o as Object, root, refs, dyn, seen, depth + 1, ctx)
	static func _check_nested_ext(nrefs: Dictionary, scr: Script, ids: Dictionary, root: Node, refs: Dictionary, dyn: bool, seen: Dictionary, depth: int, ctx: Dictionary) -> bool:
		for k: Variant in nrefs:
			var v: Variant = nrefs[k]
			if v is Array: refs[k] = v
			elif not _check_ref_obj((v as WeakRef).get_ref(), ids, root, refs, dyn, seen, depth, true, ctx): return false
		var cur := scr
		while cur != null and not cur.resource_path.begins_with(SDK_SCRIPT_PREFIX):
			var cmap := cur.get_script_constant_map()
			for k: Variant in cmap:
				if ids.has(String(k)) and not _check_ref_obj(cmap[k], ids, root, refs, dyn, seen, depth, false, ctx): return false
			cur = cur.get_base_script()
		for cn: String in (ctx.get("gc", {}) as Dictionary):
			if ids.has(cn) and not _check_ref_obj(load(String(ctx["gc"][cn])), ids, root, refs, dyn, seen, depth, false, ctx): return false
		return true
	static func _check_ext_script(s: Script, ids: Dictionary, obj: Object, root: Node, refs: Dictionary, dyn: bool, seen: Dictionary, depth: int, ctx: Dictionary) -> bool:
		if depth > _MAX_DEPTH or dyn: return false
		if s == null or s.resource_path.begins_with(SDK_SCRIPT_PREFIX): return true
		var ik: Array = ids.keys(); ik.sort(); var skey := "%d:%d:%s" % [s.get_instance_id(), obj.get_instance_id() if obj != null else 0, ",".join(ik)]
		if seen.has(skey): return true
		seen[skey] = true; var d := _analyze_script_deps(s, [], ids, ctx); var plist: Array = obj.get_property_list() if obj != null else []; var nrefs := {}; var ref_methods := {}
		if not bool(d.get("analyzed", false)):
			if _script_has_any_member(s, ids, true): return false
			for prop: Dictionary in plist:
				var name: String = prop["name"]; if not ids.has(name) or not _is_scan_prop(prop, true, false): continue
				var val: Variant = obj.get(name); if _is_compound(typeof(val)) and not _collect_value_refs(val, obj, root, nrefs, 0): return false
			return _check_nested_ext(nrefs, s, ids, root, refs, false, seen, depth, ctx)
		if not bool(d.get("touched", false)): return true
		var res := _scan_obj_deps(obj, root, plist, d, nrefs, [], ref_methods, s, ctx); if not bool(res["ok"]): return false
		var next_ru := ids.duplicate(); next_ru.merge(res["u"]); next_ru.merge(ref_methods)
		if obj != null and (next_ru.has("get_meta") or next_ru.has("get_meta_list") or next_ru.has("has_meta")) and not _collect_metas(obj, root, nrefs, [], ref_methods, next_ru): return false
		return _check_nested_ext(nrefs, s, next_ru, root, refs, bool(res["dyn"]), seen, depth, ctx)
	static func _collect_probe_refs(node: Node, root: Node, refs: Dictionary, props: Array = [], entry_methods: Array[String] = [], caller_ids: Dictionary = {}, caller_dynamic := false, caller_walk_sub := false, visited_nodes: Dictionary = {}, ctx: Dictionary = {}) -> bool:
		var id_keys: Array = caller_ids.keys(); id_keys.sort(); var vkey := "%d:%s:%s:%d:%d" % [node.get_instance_id(), ",".join(entry_methods), ",".join(id_keys), 1 if caller_dynamic else 0, 1 if caller_walk_sub else 0]
		if visited_nodes.has(vkey): return true
		visited_nodes[vkey] = true; var scr: Variant = node.get_script(); if scr is Script: _add_ref(refs, scr as Object)
		var is_game_scr := scr is Script and not (scr as Script).resource_path.begins_with(SDK_SCRIPT_PREFIX)
		if (node == root and scr == null) or (caller_dynamic and is_game_scr): return false
		var prop_list: Array = props if not props.is_empty() else node.get_property_list()
		var deps := _analyze_script_deps(scr as Script, entry_methods, caller_ids, ctx) if (scr is Script and (not entry_methods.is_empty() or not caller_ids.is_empty())) else {"analyzed": false}
		if not bool(deps.get("analyzed", false)) and is_game_scr and (not entry_methods.is_empty() or _script_has_any_member(scr as Script, caller_ids)): return false
		var touched := bool(deps.get("analyzed", false)) and bool(deps.get("touched", false)); var flags: Dictionary = deps.get("flags", {}); var used_out: Dictionary = deps.get("used_ids", {})
		var child_targets: Array = []; var local_refs := {}; var ref_methods := {}; var child_dyn := caller_dynamic
		if touched:
			var res := _scan_obj_deps(node, root, prop_list, deps, local_refs, child_targets, ref_methods, scr as Script, ctx); if not bool(res["ok"]): return false
			child_dyn = child_dyn or bool(res["dyn"]); used_out = res["u"]; flags = res["f"]; refs.merge(local_refs)
		elif not caller_ids.is_empty():
			for prop: Dictionary in prop_list:
				var pn := String(prop["name"]); if not caller_ids.has(pn) or not _is_scan_prop(prop): continue
				var pv: Variant = node.get(pn); if _is_compound(typeof(pv)) and not _collect_value_refs(pv, node, root, local_refs, 0, [], child_targets, ref_methods): return false
			refs.merge(local_refs)
		var next_ids := caller_ids.duplicate(); next_ids.merge(used_out if touched else {}); next_ids.merge(ref_methods)
		if (caller_dynamic or next_ids.has("get_meta") or next_ids.has("get_meta_list") or next_ids.has("has_meta")) and not _collect_metas(node, root, local_refs, child_targets, ref_methods, next_ids, refs): return false
		if (touched or not local_refs.is_empty()) and not _check_nested_ext(local_refs, scr as Script if touched else null, next_ids, root, refs, child_dyn, {}, 0, ctx): return false
		var sub_walk := bool(flags.get("sub_walk", false)); var path_all_ids: Dictionary = flags.get("path_all_ids", {})
		for ct: Dictionary in child_targets:
			var ctm: Array[String] = []; ctm.assign(ct["methods"]); var hm := not ctm.is_empty()
			if not _collect_probe_refs(ct["node"] as Node, root, refs, [], ctm, {} if hm else next_ids, false if hm else child_dyn, false if hm else sub_walk, visited_nodes, ctx): return false
		if touched:
			var pm: Dictionary = flags.get("path_members", {}); var pd: Dictionary = flags.get("path_dyn", {}); var all_p := pm.duplicate(); all_p.merge(path_all_ids); all_p.merge(pd)
			for p: String in all_p:
				var target := node.get_node_or_null(NodePath(p)) if not p.begins_with("/") else null
				if p.begins_with("/") or (target == null and p.begins_with("..")): return false
				if target == null: continue
				var pa := path_all_ids.has(p); if (target != root and not root.is_ancestor_of(target)) or not _collect_probe_refs(target, root, refs, [], [], next_ids if pa else (pm.get(p, {}) as Dictionary), pd.has(p) or (pa and child_dyn), pa and sub_walk, visited_nodes, ctx): return false
			var par := node.get_parent() if (bool(flags.get("parent", false)) and node != root) else null
			if par != null and (par == root or root.is_ancestor_of(par)) and not _collect_probe_refs(par, root, refs, [], [], next_ids, child_dyn, sub_walk, visited_nodes, ctx): return false
		for child: Node in (node.get_children() if (bool(flags.get("all_children", false)) or (sub_walk and child_targets.is_empty() and path_all_ids.is_empty()) or caller_walk_sub) else []):
			if not _collect_probe_refs(child, root, refs, [], [], next_ids, child_dyn, true, visited_nodes, ctx): return false
		return true
	static func _hash_tag(ctx: HashingContext, tag: Variant, val: Variant, seen: Dictionary, depth: int) -> bool: ctx.update(var_to_bytes(tag)); return _hash_value(ctx, val, seen, depth)
	static func _hash_metas(ctx: HashingContext, obj: Object, seen: Dictionary, depth: int) -> bool:
		var metas := obj.get_meta_list(); metas.sort(); ctx.update(var_to_bytes(metas.size()))
		for m: StringName in metas:
			if not _hash_tag(ctx, String(m), obj.get_meta(m), seen, depth + 1): return false
		return true
	static func _hash_value(ctx: HashingContext, value: Variant, seen: Dictionary, depth: int) -> bool:
		if depth > _MAX_DEPTH: return false
		var t := typeof(value); ctx.update(var_to_bytes(t))
		if not _is_compound(t): ctx.update(var_to_bytes("NAN" if t == TYPE_FLOAT and is_nan(value) else value)); return true
		if t == TYPE_CALLABLE or t == TYPE_SIGNAL:
			var cb := t == TYPE_CALLABLE; if (value as Callable).is_null() if cb else (value as Signal).is_null(): ctx.update(var_to_bytes("NULL_CS")); return true
			var tgt: Object = (value as Callable).get_object() if cb else (value as Signal).get_object(); var oid: int = (value as Callable).get_object_id() if cb else (value as Signal).get_object_id()
			if (tgt == null and oid != 0) or (tgt != null and (not is_instance_valid(tgt) or not tgt is RefCounted)): return false
			ctx.update(var_to_bytes([(value as Callable).hash(), (value as Callable).get_method(), (value as Callable).is_custom(), (value as Callable).get_bound_arguments_count()] if cb else [(value as Signal).get_name(), oid]))
			return (tgt == null or _hash_value(ctx, tgt, seen, depth + 1)) and (not cb or (value as Callable).get_bound_arguments_count() == 0 or _hash_value(ctx, (value as Callable).get_bound_arguments(), seen, depth + 1))
		if t == TYPE_ARRAY:
			ctx.update(var_to_bytes(value))
			for i: int in (value as Array).size():
				if _is_compound(typeof((value as Array)[i])) and not _hash_tag(ctx, i, (value as Array)[i], seen, depth + 1): return false
			return true
		if t == TYPE_DICTIONARY:
			ctx.update(var_to_bytes(value)); var idx := 0
			for k: Variant in (value as Dictionary):
				idx += 1; if (_is_compound(typeof(k)) and not _hash_tag(ctx, ["K", idx], k, seen, depth + 1)) or (_is_compound(typeof((value as Dictionary)[k])) and not _hash_tag(ctx, ["V", idx], (value as Dictionary)[k], seen, depth + 1)): return false
			return true
		if value == null: ctx.update(var_to_bytes("NULLOBJ")); return true
		if not is_instance_valid(value) or not value is RefCounted: return false
		var obj: Object = value; var id := obj.get_instance_id(); if seen.has(id): ctx.update(var_to_bytes(["REF", seen[id]])); return true
		seen[id] = seen.size() + 1; ctx.update(var_to_bytes(["OBJ", seen[id], obj.get_class()]))
		if obj is PackedScene:
			var b: Dictionary = (obj as PackedScene).get("_bundled"); ctx.update(var_to_bytes([(obj as PackedScene).resource_path, b]))
			return (not b.get("variants") is Array or _hash_value(ctx, b["variants"], seen, depth + 1)) and _hash_metas(ctx, obj, seen, depth + 1)
		if obj is Script:
			var scr: Script = obj; if scr.resource_path.begins_with(SDK_SCRIPT_PREFIX): ctx.update(var_to_bytes(scr.resource_path)); return true
			ctx.update(var_to_bytes([scr.resource_path, scr.has_source_code(), scr.source_code if scr is GDScript else ""]))
			var cmap := scr.get_script_constant_map(); return (scr.get_base_script() == null or _hash_value(ctx, scr.get_base_script(), seen, depth + 1)) and (cmap.is_empty() or _hash_value(ctx, cmap, seen, depth + 1))
		if not _hash_value(ctx, obj.get_script(), seen, depth + 1): return false
		var props := obj.get_property_list(); ctx.update(var_to_bytes(props.size()))
		for prop: Dictionary in props:
			if _is_scan_prop(prop, false, false) and not _hash_tag(ctx, String(prop.get("name", "")), obj.get(String(prop.get("name", ""))), seen, depth + 1): return false
		return _hash_metas(ctx, obj, seen, depth + 1)
	static func _scene_digest(scene: PackedScene, refs: Array) -> PackedByteArray:
		var ctx := HashingContext.new(); ctx.start(HashingContext.HASH_SHA256); var seen := {}
		if not _hash_value(ctx, scene, seen, 0): return PackedByteArray()
		ctx.update(var_to_bytes(refs.size()))
		for item: Variant in refs:
			var obj: Variant = (item[0] as WeakRef).get_ref() if item is Array else (item as WeakRef).get_ref()
			if obj == null or not is_instance_valid(obj) or not _hash_value(ctx, (obj as Object).get(String(item[1])) if item is Array else obj, seen, 0): return PackedByteArray()
		return ctx.finish()
	func remember(scene: PackedScene, probe_refs: Dictionary, trackable: bool) -> void:
		if character == null: return
		var live_refs: Array = []; var keys: Array = probe_refs.keys() if trackable else []; keys.sort()
		for k: Variant in keys:
			var v: Variant = probe_refs[k]; var wr: WeakRef = v[0] if v is Array else v; if wr.get_ref() != null: live_refs.append(v)
		var digest := _scene_digest(scene, live_refs) if trackable else PackedByteArray()
		snapshots[scene] = {"valid": trackable and not digest.is_empty(), "refs": live_refs, "digest": digest}
	func matches_scene(scene: PackedScene) -> bool:
		if not snapshots.has(scene) or not bool(snapshots[scene].get("valid", false)): return false
		var digest := _scene_digest(scene, snapshots[scene]["refs"]); return not digest.is_empty() and digest == snapshots[scene]["digest"]
	func matches_entities(raw: Variant) -> bool:
		if not raw is Dictionary or raw != scenes: return false
		for kind: StringName in scenes:
			if not matches_scene(scenes[kind]): return false
		return true
	func matches_character(scene: PackedScene) -> bool: return not state.is_empty() and scene == character and mode == ConfigScript.mode() and matches_scene(scene)


static func _prepare_start(scene: PackedScene, raw: Variant) -> PreparedScenes:
	var prepared := PreparedScenes.new(); prepared.mode = ConfigScript.mode(); prepared.character = scene
	if _validate_entities(raw, prepared) != OK: SdkLog.error("sync", "[move_sync] invalid entity_scenes"); return null
	var ok := _validate_character(scene, prepared) == OK; prepared._scan_ctx.clear(); return prepared if ok else null


static func valid_main_view(scene: PackedScene, options: Dictionary) -> bool:
	return _valid_main_view(scene, options, null)


static func _valid_main_view(scene: PackedScene, options: Dictionary, prepared: PreparedScenes) -> bool:
	var radius: Variant = options.get("main_view_radius", INF)
	if not RelationScript.valid_view(radius, options.get("main_view_margin", 0.0)): return false
	return true if is_inf(float(radius)) else (prepared.spatial if (prepared != null and prepared.matches_character(scene)) else MapsScript.declares_position(scene))


## Validate without changing runtime state. The facade rejects an invalid
## Character scene synchronously before creating its runtime nodes.
static func validate_character(scene: PackedScene) -> Error:
	return _validate_character(scene, null)
static func _validate_character(scene: PackedScene, prepared: PreparedScenes) -> Error:
	if scene == null:
		SdkLog.error("sync", "[move_sync] start() requires a character scene")
		return ERR_INVALID_PARAMETER
	if Typed.declared(scene):
		if not ResourceLoader.exists(SimulationCatalog.PATH): return ERR_FILE_NOT_FOUND
		var catalog := SimulationCatalog.load_packaged()
		var kind := catalog.for_scene(scene) if catalog != null and catalog.valid else null
		return OK if kind != null and kind.valid and kind.policy.mode == SyncPolicy.Mode.PLAYER_MOTION else ERR_INVALID_DATA
	if not scene.can_instantiate(): return ERR_INVALID_PARAMETER
	var probe: Node = scene.instantiate()
	if probe == null: return ERR_INVALID_PARAMETER
	if probe.has_method("_move_validate_mode") and probe.call("_move_validate_mode",ConfigScript.mode()) != OK:
		SdkLog.error("sync", "[move_sync] This character does not support mode " + ConfigScript.mode())
		probe.free()
		return ERR_UNAVAILABLE
	var missing: Array[String] = []
	for m: String in ["_move_state", "_move_input", "_move_tick"]:
		if not probe.has_method(m):
			missing.append(m)
	if not missing.is_empty():
		SdkLog.error("sync", "[move_sync] character scene is missing %s. " % [missing]
			+ "A networked character needs three callbacks: _move_state() declares which "
			+ "transform properties to sync, _move_input() declares the input fields, and "
			+ "_move_tick(delta, input) holds the movement logic.")
		probe.free()
		return ERR_INVALID_PARAMETER
	var raw_state: Variant = probe.call("_move_state")
	if not raw_state is Array:
		SdkLog.error("sync", "[move_sync] %s returned a non-Array from _move_state()" % scene.resource_path); probe.free(); return ERR_INVALID_PARAMETER
	var declared: Array = raw_state
	for raw: Variant in declared:
		var prop := String(raw)
		if prop not in STATE_WHITELIST:
			SdkLog.error("sync", "[move_sync] %s declared \"%s\" in _move_state(), which is not a "
				% [scene.resource_path, prop]
				+ "transform property; _move_state() values are interpolated. Another value "
				+ "movement reads (stamina, a dash cooldown, a press cursor, a movement lock) "
				+ "belongs in _move_data(). Health, ammo and score are not read by movement "
				+ "and go over game messages. Allowed here: %s" % [STATE_WHITELIST])
			probe.free()
			return ERR_INVALID_PARAMETER
	var probe_props := probe.get_property_list()
	var property_types := {}
	for property: Dictionary in probe_props:
		property_types[String(property.get("name", ""))] = int(property.get("type", TYPE_NIL))
	for raw: Variant in declared:
		var prop := String(raw)
		var property_type := int(property_types.get(prop, TYPE_NIL))
		if not property_types.has(prop) or property_type not in STATE_TYPE_WHITELIST[prop]:
			var expected_type_names: Array[String] = []
			for expected_type: int in STATE_TYPE_WHITELIST[prop]:
				expected_type_names.append(type_string(expected_type))
			SdkLog.error("sync", "[move_sync] %s declared state property \"%s\" with unsupported type %s. "
				% [scene.resource_path, prop, type_string(property_type)]
				+ "MoveSync requires one of %s for this property."
				% [expected_type_names])
			probe.free()
			return ERR_INVALID_PARAMETER
	if declared.is_empty():
		SdkLog.error("sync", "[move_sync] %s returned nothing from _move_state(); there is no "
			% scene.resource_path + "state to synchronise")
		probe.free()
		return ERR_INVALID_PARAMETER
	if probe.has_method("_server_tick"):
		SdkLog.error("sync", "[move_sync] %s declares _server_tick(), which belongs to server "
			% scene.resource_path + "entities. A Character is moved by its player's input "
			+ "in _move_tick(delta, input); remove _server_tick() from the player scene.")
		probe.free()
		return ERR_INVALID_PARAMETER
	var data := {}
	var data_error := _data_declaration_error(probe, declared, data)
	if not data_error.is_empty():
		SdkLog.error("sync", "[move_sync] %s %s" % [scene.resource_path, data_error])
		probe.free()
		return ERR_INVALID_PARAMETER
	var raw_input: Variant = probe.call("_move_input")
	if not raw_input is Dictionary:
		SdkLog.error("sync", "[move_sync] %s returned a non-Dictionary from _move_input()"
			% scene.resource_path)
		probe.free()
		return ERR_INVALID_PARAMETER
	var input_spec := _normalize_input_spec(raw_input as Dictionary)
	if input_spec.size() != (raw_input as Dictionary).size():
		SdkLog.error("sync", "[move_sync] %s declares duplicate input field names after string normalization"
			% scene.resource_path)
		probe.free()
		return ERR_INVALID_PARAMETER
	var input_constraints := {}
	if probe.has_method("_move_input_constraints"):
		var raw_constraints: Variant = probe.call("_move_input_constraints")
		if not raw_constraints is Dictionary:
			SdkLog.error("sync", "[move_sync] %s returned a non-Dictionary from _move_input_constraints()"
				% scene.resource_path)
			probe.free()
			return ERR_INVALID_PARAMETER
		input_constraints = _normalize_input_constraints(raw_constraints as Dictionary)
		if input_constraints.size() != (raw_constraints as Dictionary).size():
			SdkLog.error("sync", "[move_sync] %s declares duplicate constraint field names after string normalization"
				% scene.resource_path)
			probe.free()
			return ERR_INVALID_PARAMETER
	var input_error := InputScript.declaration_error(input_spec, input_constraints)
	if not input_error.is_empty():
		SdkLog.error("sync", "[move_sync] %s has an invalid input declaration: %s"
			% [scene.resource_path, input_error])
		probe.free()
		return ERR_INVALID_PARAMETER
	var probe_refs := {}; var trackable := false
	if prepared != null:
		prepared.spatial = (probe is Node2D or probe is Node3D) and "position" in declared
		for field: Variant in declared: prepared.state.append(String(field)); prepared.state_types[String(field)] = typeof(probe.get_indexed(String(field)))
		prepared.sdk_data = _sdk_motion_fields(probe)
		for field: String in prepared.sdk_data: prepared.data.append(field); prepared.data_types[field] = typeof(probe.get(field))
		for field: String in data:
			if prepared.sdk_data.has(field):
				SdkLog.warn("sync", ("[move_sync] _move_data() declares \"%s\", the SDK Character's own " % field) + "movement state; the SDK already synchronizes it, so this declaration is ignored"); continue
			prepared.data.append(field); prepared.data_types[field] = data[field]
		prepared.inputs = input_spec; prepared.constraints = input_constraints
		if prepared.character != null:
			var rids := {}
			for field: String in prepared.state: rids[field] = true
			for field: String in prepared.data: rids[field] = true
			trackable = PreparedScenes._collect_probe_refs(probe, probe, probe_refs, probe_props, PreparedScenes._CHAR_DECL_METHODS, rids, false, false, {}, prepared._ctx())
	probe.free()
	if prepared != null and prepared.character != null: prepared.remember(scene, probe_refs, trackable)
	return OK


## Snapshot owner prediction is deprecated and will be removed. The warning says
## what the game loses so it can migrate before behavior changes: a player script
## that defines its own `_move_tick` stops running it on the client. `tags` mark the
## session's monitoring snapshots so remaining projects can be counted.
static func snapshot_prediction_deprecation(scene: PackedScene) -> Dictionary:
	var source := _player_move_tick_source(scene)
	var message := ("[move_sync] platform_sdk/move_sync/snapshot_prediction (or --move-sync-prediction=on) "
		+ "is deprecated and will be removed; the local Character will then move only from server "
		+ "snapshots. If the local player needs immediate response, use rollback mode "
		+ "(docs/character.md, \"Choose synchronization\"); migration steps are in "
		+ "docs/movement-sync-update.md.")
	match source.kind:
		"game":
			message += (" %s defines its own _move_tick; after the removal it no longer runs on the client."
				% (source.path if not source.path.is_empty() else "The player script"))
		"unknown":
			message += " The player script source is unavailable here, so a game-defined _move_tick was not checked."
	return {"message": message, "tags": {
		"deprecated_setting": "move_sync/snapshot_prediction", "player_move_tick": source.kind}}


## Which script provides the player scene's `_move_tick`: `game`, `sdk`, `unknown`
## when a game script has no source (an export) or `none`.
static func _player_move_tick_source(scene: PackedScene) -> Dictionary:
	var script := MoveSync._scene_root_script(scene)
	var declares := RegEx.create_from_string("(?m)^func\\s+_move_tick\\s*\\(")
	while script != null:
		var path := script.resource_path
		if path.begins_with(SDK_SCRIPT_PREFIX):
			return {"kind": "sdk", "path": path}
		var source := script.source_code if script is GDScript else ""
		if source.is_empty():
			return {"kind": "unknown", "path": path}
		if declares.search(source) != null:
			return {"kind": "game", "path": path}
		script = script.get_base_script()
	return {"kind": "none", "path": ""}


# Direct runtime starts and changed pending configurations validate afresh.
func _probe(scene: PackedScene) -> Error:
	if Typed.declared(scene):
		_typed = Typed.new()
		var status: int = _typed.configure(self, scene)
		if status != OK:
			_typed = null
			return status
		return OK
	var prepared := PreparedScenes.new(); var check := _validate_character(scene, prepared)
	if check != OK: return check
	_install_character(prepared); return OK

func _install_character(prepared: PreparedScenes) -> void:
	_state_props = prepared.state; _state_types = prepared.state_types; _sdk_data_props = prepared.sdk_data
	_data_props = prepared.data; _data_types = prepared.data_types; _input_spec = prepared.inputs; _input_constraints = prepared.constraints
	_pending = _input_spec.duplicate(true)
	_refresh_schema()


## The SDK Character's own movement state: `_SDK_MOTION_DATA` of the SDK scripts in
## the scene's script chain, in declaration order. Game scripts cannot add to it.
static func _sdk_motion_fields(probe: Node) -> Array[String]:
	var fields: Array[String] = []
	var script: Script = probe.get_script()
	while script != null:
		if script.resource_path.begins_with(SDK_SCRIPT_PREFIX):
			var declared: Variant = script.get_script_constant_map().get("_SDK_MOTION_DATA")
			if declared is Array:
				for field: Variant in declared:
					if not fields.has(String(field)): fields.append(String(field))
		script = script.get_base_script()
	return fields


## "" when the optional `_move_data()` of `probe` is valid: script variables of a
## supported type with finite defaults, none of them a transform or state
## property, no repeats, at most MAX_DATA_FIELDS.
static func _data_declaration_error(probe: Node, state_declared: Array, types: Dictionary) -> String:
	if not probe.has_method("_move_data"):
		return ""
	var raw: Variant = probe.call("_move_data")
	if not raw is Array:
		return "returned a non-Array from _move_data()"
	if (raw as Array).size() > MAX_DATA_FIELDS:
		return "declares %d fields in _move_data(); at most %d are allowed" % [
			(raw as Array).size(), MAX_DATA_FIELDS]
	var script_variables := {}
	for property: Dictionary in probe.get_property_list():
		if int(property.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			script_variables[String(property.get("name", ""))] = int(property.get("type", TYPE_NIL))
	var state_names: Array[String] = []
	for item: Variant in state_declared:
		state_names.append(String(item))
	var seen := {}
	for item: Variant in raw:
		if not (item is String or item is StringName) or String(item).is_empty():
			return "declares %s in _move_data(), which is not a variable name" % [item]
		var field := String(item)
		if seen.has(field):
			return "declares \"%s\" twice in _move_data()" % field
		seen[field] = true
		if field in [ENTITY_GENERATION_FIELD, SnapshotScript.PERIOD_FIELD]:
			return ("declares \"%s\" in _move_data(); that name is reserved for MoveSync " % field
				+ "metadata on the wire, choose another")
		if field in STATE_WHITELIST or field in state_names:
			return ("declares \"%s\" in _move_data(); transform properties are state " % field
				+ "and belong in _move_state() only")
		if not script_variables.has(field):
			return ("declares \"%s\" in _move_data(), but the character script has no " % field
				+ "variable of that name")
		var value: Variant = probe.get(field)
		# A variable without a static type can change type at run time; a sample
		# of the new type would then be dropped on clients without an error.
		if int(script_variables[field]) == TYPE_NIL:
			return ("declares \"%s\" in _move_data() without a static type; declare it " % field
				+ "typed, for example `var %s: float = 0.0` or `var %s := 0`" % [field, field])
		if not InputScript.is_supported_value(value):
			return ("declares \"%s\" in _move_data() with %s default %s; movement data " % [
				field, type_string(typeof(value)), value]
				+ "must be a finite bool, int, float, Vector2, Vector3 or Vector4")
		types[field] = typeof(value)
	return ""


static func _normalize_input_spec(raw: Dictionary) -> Dictionary:
	var normalized := {}
	for raw_field: Variant in raw:
		normalized[String(raw_field)] = raw[raw_field]
	return normalized


static func _normalize_input_constraints(raw: Dictionary) -> Dictionary:
	var normalized := {}
	for raw_field: Variant in raw:
		var field := String(raw_field)
		var raw_rule: Variant = raw[raw_field]
		if not raw_rule is Dictionary:
			normalized[field] = raw_rule
			continue
		var rule := {}
		for raw_key: Variant in raw_rule:
			rule[String(raw_key)] = raw_rule[raw_key]
		normalized[field] = rule
	return normalized


## Discover the Platform runtime dynamically so gamewave_sdk remains usable as
## a standalone addon. Presence of a Platform runtime changes the security
## boundary: an incomplete admission contract fails closed instead of falling
## back to peer_connected spawning.
func _prepare_admission_gate() -> Error:
	_admission_source = null
	_admission_gated = false
	_admitted_peers.clear()
	var platform := get_tree().root.get_node_or_null(^"Platform")
	if platform == null:
		return OK
	var source: Variant = null
	for property: Dictionary in platform.get_property_list():
		if StringName(property.get("name", "")) == &"runtime_server":
			source = platform.get("runtime_server")
			break
	if not source is Node or not is_instance_valid(source):
		SdkLog.error("sync", "[move_sync] Platform exists on the server but runtime_server is unavailable; refusing unsafe peer-connected fallback")
		return ERR_UNCONFIGURED
	var runtime := source as Node
	if not runtime.is_node_ready():
		SdkLog.error("sync", "[move_sync] Platform runtime_server is still initializing; start MoveSync after Platform is ready")
		return ERR_UNCONFIGURED
	# Local debug admission can reject identities too. Transport connection is
	# never spawn authorization when Platform owns the admitted roster.
	_admission_gated = true
	_admission_source = runtime
	for method: StringName in [&"joined_players", &"is_peer_admitted", &"remove_player"]:
		if not _admission_source.has_method(method):
			SdkLog.error("sync", "[move_sync] Platform runtime is missing %s(); refusing to spawn peers before admission" % method)
			return ERR_UNCONFIGURED
	for signal_name: StringName in [&"player_joined", &"player_left", &"player_rejected"]:
		if not _admission_source.has_signal(signal_name):
			SdkLog.error("sync", "[move_sync] Platform runtime is missing %s; refusing to spawn peers before admission" % signal_name)
			return ERR_UNCONFIGURED
	return OK


func _connect_admission_source() -> void:
	if not is_instance_valid(_admission_source):
		return
	var joined := Callable(self, "_on_admitted_player")
	var left := Callable(self, "_on_admitted_player_left")
	var rejected := Callable(self, "_on_admitted_player_rejected")
	if not _admission_source.is_connected(&"player_joined", joined):
		_admission_source.connect(&"player_joined", joined)
	if not _admission_source.is_connected(&"player_left", left):
		_admission_source.connect(&"player_left", left)
	if not _admission_source.is_connected(&"player_rejected", rejected):
		_admission_source.connect(&"player_rejected", rejected)
	if _admission_source.has_signal("player_preparing") and not _admission_source.is_connected("player_preparing", joined):
		_admission_source.connect("player_preparing", joined)


func _disconnect_admission_source() -> void:
	if not is_instance_valid(_admission_source):
		return
	var joined := Callable(self, "_on_admitted_player")
	var left := Callable(self, "_on_admitted_player_left")
	var rejected := Callable(self, "_on_admitted_player_rejected")
	if _admission_source.is_connected(&"player_joined", joined):
		_admission_source.disconnect(&"player_joined", joined)
	if _admission_source.is_connected(&"player_left", left):
		_admission_source.disconnect(&"player_left", left)
	if _admission_source.is_connected(&"player_rejected", rejected):
		_admission_source.disconnect(&"player_rejected", rejected)
	if _admission_source.has_signal("player_preparing") and _admission_source.is_connected("player_preparing", joined):
		_admission_source.disconnect("player_preparing", joined)


func _backfill_admitted_players() -> void:
	if not is_instance_valid(_admission_source):
		return
	var players: Variant = _admission_source.call("joined_players")
	if players is Array:
		for player in players:
			_on_admitted_player(player)
	if _admission_source.has_method("preparing_players"):
		for player: Variant in _admission_source.call("preparing_players"): _on_admitted_player(player)


func _on_admitted_player(player: Variant) -> void:
	var peer_id := _admission_peer_id(player)
	# Startup backfill can resume after character_added observers stop the runtime
	# or remove another admission. Revalidate ownership before writing the cache.
	if not _started or peer_id <= 0 or not is_peer_present(peer_id):
		return
	if _admitted_peers.has(peer_id): return
	_admission_serial += 1
	_admitted_peers[peer_id] = _admission_serial
	_begin_entry(peer_id)


func _on_admitted_player_left(player: Variant) -> void:
	var peer_id := _admission_peer_id(player)
	# Earlier departure observers may already have readmitted this peer ID.
	if not is_peer_present(peer_id):
		_despawn(peer_id)


func _on_admitted_player_rejected(rejection: Variant) -> void:
	var peer_id := _admission_peer_id(rejection)
	# An earlier rejection observer can admit a replacement with the same ID.
	# The current authoritative roster wins over the older rejection event.
	if not is_peer_present(peer_id):
		_despawn(peer_id)


func _admission_peer_id(value: Variant) -> int:
	if not (value is Object) or not is_instance_valid(value):
		return 0
	var raw_peer: Variant = (value as Object).get("peer_id")
	return int(raw_peer) if raw_peer is int else 0


## Spawn function of every map's MultiplayerSpawner; runs on both ends. The
## returned node is not in the tree yet, so authority is set in _configure().
func _make(data: Variant) -> Node:
	if _typed != null:
		return _typed.make(data) if data is Dictionary else null
	var payload: Dictionary = data if data is Dictionary else {}
	var raw_version: Variant = payload.get("v", 0)
	var version: int = int(raw_version) if raw_version is int else 0
	var raw_peer: Variant = payload.get("peer_id", 0) if data is Dictionary else data
	var peer_id: int = int(raw_peer) if raw_peer is int else 0
	var raw_generation: Variant = payload.get(ENTITY_GENERATION_FIELD, 0)
	var generation: int = int(raw_generation) if raw_generation is int else 0
	var state: Dictionary = payload.get("state", {}) if payload.get("state") is Dictionary else {}
	var mismatch := _spawn_schema_error(version, payload)
	if not mismatch.is_empty():
		# Fail closed: the node exists so the mismatch is visible, but with
		# generation 0 no state, input or relay is ever applied to it.
		SdkLog.error("sync", "[move_sync] " + mismatch)
		_queue_schema_failure(version, payload)
		generation = 0
		state = {}
	var raw_kind: Variant = payload.get("kind", "character")
	var kind: StringName = StringName(raw_kind) if (raw_kind is String or raw_kind is StringName) else &"character"
	if kind != &"character" and (not _entity_scenes.has(kind) or peer_id >= 0 or generation <= 0):
		SdkLog.error("sync", "[move_sync] rejected invalid server entity spawn")
		return null
	if kind != &"character":
		var types: Dictionary = _entity_kinds[kind]["state"].duplicate()
		types.merge(_entity_kinds[kind]["data"])
		if not Codec.validate(state, types).is_empty():
			SdkLog.error("sync", "[move_sync] rejected invalid server entity state")
			return null
	var node: Node = (_scene if kind == &"character" else _entity_scenes[kind]).instantiate()
	node.set_meta(&"_gamewave_entity_kind", kind)
	# Peer and generation together: a respawn of the same player can never take
	# the name of a node that is still queued for deletion.
	node.name = "%d_%d" % [peer_id, generation]
	node.set_meta(ENTITY_PEER_META, peer_id)
	node.set_meta(ENTITY_GENERATION_META, generation)
	var raw_spawn_tick: Variant = payload.get("spawn_tick", 0)
	var raw_map_epoch: Variant = payload.get("map_epoch", 0)
	node.set_meta(ENTITY_SPAWN_TICK_META, int(raw_spawn_tick) if raw_spawn_tick is int else 0)
	node.set_meta(&"_gamewave_move_sync_map_epoch", int(raw_map_epoch) if raw_map_epoch is int else 0)
	node.set_meta(&"_gamewave_move_sync_state", state)
	for prop: String in state_props(node):
		# global_* properties need the node in the tree; _configure() sets them.
		if state.has(prop) and not prop.begins_with("global_"):
			node.set_indexed(prop, state[prop])
	apply_data(node, state)
	# Spawn visibility (design section 4): the node reaches only the peers the
	# authority makes it visible to, the members of its map.
	var visibility := MultiplayerSynchronizer.new()
	visibility.name = VISIBILITY_NODE
	visibility.root_path = NodePath("..")
	visibility.public_visibility = false
	visibility.replication_config = SceneReplicationConfig.new()
	node.add_child(visibility)
	return node


## Server: `peer_id` enters the default map at once, without the entry
## handshake. Used for the standalone server's own player only.
func _spawn_for(peer_id: int) -> void:
	_apply(func() -> void: _enter(peer_id, MapsScript.MAIN, {}))


## Server: an admitted player enters through the transfer flow (section 5).
func _begin_entry(peer_id: int) -> void:
	if _typed != null and not _typed.channel.is_ready(peer_id):
		_typed.channel.wait_for_peer(peer_id)
		return
	if not _started or _frozen_for_close or _entities.has(peer_id) or not is_peer_present(peer_id):
		return
	if peer_id == 1 or not entry_resolver.is_valid():
		_transfer.begin_entry(peer_id)
		return
	if _transfer.epoch_of(peer_id) > 0:
		return
	# The record read and the game's hook are awaited; the admission they serve
	# is identified by its serial, so a departure and a readmission of the same
	# peer id in between cannot receive this result.
	var admission: Variant = _admitted_peers.get(peer_id)
	var entry: Dictionary = await entry_resolver.call(peer_id)
	if not _started or _frozen_for_close or _admitted_peers.get(peer_id) != admission or not is_peer_present(peer_id) \
			or _entities.has(peer_id) or _transfer.epoch_of(peer_id) > 0:
		return
	if entry.has("refuse"):
		remove_player(peer_id, "MAP_ENTRY_REFUSED", str(entry["refuse"]))
		return
	_transfer.begin_entry(peer_id, str(entry["map"]), entry["state"], int(entry["epoch"]), Callable(),
		str(entry.get("pending_transfer_id", "")), bool(entry.get("pending_prepared", false)),
		entry.get("transfer_diagnostic") as RefCounted)


# ── Map transfer support (move_sync_transfer.gd) ────────────────────────────

func map_host(map_name: String) -> MapsScript.MapHost:
	return _maps.host(map_name) if _maps != null and is_instance_valid(_maps) else null


func state_types() -> Dictionary:
	if _typed != null:
		var types := {}
		for field: SimulationField in _typed.player_kind.state_schema.fields:
			types[field.field_name] = field.variant_type
		return types
	return _state_types


## Server: detached canonical State of a player's Character, without SDK fields.
func movement_state(peer_id: int) -> Dictionary:
	var node := of(peer_id)
	if node == null:
		return {}
	if _typed != null:
		var binding := EntitySync.find_on(node)
		if binding == null or binding.reference == null:
			return {}
		var entity: SimulationEntity = _typed_entities.get(binding.reference._key())
		return _typed.native_values(entity.state, entity.model_kind.state_schema) if entity != null else {}
	var state := read_state(node)
	state.erase(ENTITY_GENERATION_FIELD)
	return state


func apply_lifecycle(operation: Callable) -> void:
	_apply(operation)


func enter_map(peer_id: int, map_name: String, state: Dictionary) -> Node:
	return _enter(peer_id, map_name, state)


## Server: the player's entity ends. For a transfer to another map it also
## stops being a member: every entity of the map is withdrawn from its view.
func leave_map(peer_id: int, keep_membership: bool) -> void:
	var map_name: String = _members.get(peer_id, "")
	if not keep_membership:
		_members.erase(peer_id)
		_leave_relation(map_name, peer_id)
		if peer_id != 1 and peer_id in multiplayer.get_peers():
			for entity: Entity in _entities.values():
				if entity.peer_id != peer_id and entity.map_name == map_name \
						and is_instance_valid(entity.node):
					_visibility(entity.node).update_visibility(peer_id)
	var entity: Entity = _entities.get(peer_id)
	if entity != null:
		_remove_entity(peer_id, entity.generation)


## Server: end a player's admission, e.g. after a ready timeout.
func remove_player(peer_id: int, code: String, reason: String) -> void:
	if _admission_gated and is_instance_valid(_admission_source) \
			and _admission_source.has_method(&"remove_player"):
		_admission_source.call(&"remove_player", peer_id, code, reason)
		return
	if multiplayer.has_multiplayer_peer() and peer_id in multiplayer.get_peers():
		multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)
	_despawn(peer_id)


## Server: open a game map. `main` is the SDK's default map.
func open_map(map_name: String, content: Node) -> Error:
	if map_name == MapsScript.MAIN or not MapsScript.valid_name(map_name):
		return ERR_INVALID_PARAMETER
	if _maps == null or not is_instance_valid(_maps) or _maps.open(map_name, content) == null:
		return ERR_ALREADY_EXISTS
	return OK


## Server: close a game map; it is freed once nothing holds a lease on it.
func close_map(map_name: String) -> Error:
	var host := map_host(map_name)
	if map_name == MapsScript.MAIN or host == null:
		return ERR_INVALID_PARAMETER
	host.closing = true
	for entity: Entity in entities():
		if entity.kind != &"character" and entity.map_name == map_name:
			despawn_entity(entity.peer_id)
	collect_maps()
	return OK


## Server: members plus transfers heading there (design section 10).
func map_leases(map_name: String) -> int:
	var count := 0
	for peer: int in _members:
		if _members[peer] == map_name:
			count += 1
	if _transfer != null and is_instance_valid(_transfer):
		count += _transfer.pending_arrivals(map_name)
	return count


## Internal health input. Typed sessions use their Controls ACKs; native rollback
## uses the router's input acknowledgements; snapshot mode has no input watch.
func _input_progress_age(now: int) -> int:
	if _typed != null: return _typed.input_progress_age(now)
	return _rollback_rpc.input_progress_age(now) if is_instance_valid(_rollback_rpc) else -1

func _input_diagnostics() -> Dictionary:
	if _typed != null: return _typed._input_diagnostics()
	return _rollback_rpc.input_diagnostics() if is_instance_valid(_rollback_rpc) else {}

func _owner_dual_stall_held() -> bool:
	return _typed != null and _typed.owner_dual_stall_held()


func _prediction_exhausted() -> bool:
	return _typed.prediction_exhausted() if _typed != null else false

func _reset_input_health(now: int) -> void:
	if _typed != null: _typed.reset_input_health(now)
	elif is_instance_valid(_rollback_rpc): _rollback_rpc.reset_input_health(now)


func collect_maps() -> void:
	if _maps == null or not is_instance_valid(_maps):
		return
	for host: MapsScript.MapHost in _maps.hosts():
		if host.closing and map_leases(host.name) == 0:
			if _typed != null and not _typed.retire_map(host.name, host.epoch): continue
			if is_instance_valid(_maps) and _maps.host(host.name) == host: _maps.remove(host.name)


## Server: request a transfer; "" when accepted, otherwise the rejection reason.
## `on_result` receives (code, reason) once.
func transfer(peer_id: int, map_name: String, state: Dictionary, on_result: Callable) -> String:
	if not _started or not multiplayer.is_server():
		return "not_admitted"
	return _transfer.request(peer_id, map_name, state, on_result)


## Client: the map the local player is in, "" while it is between maps.
func current_map() -> String:
	return _transfer.current_map() if _transfer != null and is_instance_valid(_transfer) else ""


## Client: whether the local player is in a transfer or has not entered a map.
func is_transferring() -> bool:
	return _transfer == null or not is_instance_valid(_transfer) or _transfer.is_transferring()


## Client: a same-map transfer keeps the map but starts a new own-entity visit.
func reset_authority_visit() -> void:
	if _typed != null: _typed._clock_recovery.leave_map()
	elif _snapshot != null and is_instance_valid(_snapshot): _snapshot._clock_recovery.leave_map()


## Client: the local player leaves `map_name` for another map.
func leave_client_map(map_name: String) -> void:
	if _typed != null: _typed.leave_map(map_name)
	_current_map_epoch = 0
	if _snapshot != null and is_instance_valid(_snapshot):
		_snapshot.clear_buffer()
	_pending = _input_spec.duplicate(true)
	if not map_name.is_empty() and _maps != null and is_instance_valid(_maps):
		_maps.remove(map_name)


func mount_client_map(map_name: String, content: Node) -> MapsScript.MapHost:
	if _maps == null or not is_instance_valid(_maps):
		return null
	var host: MapsScript.MapHost = _maps.host(map_name)
	if host != null:
		return host
	return _maps.mount(map_name, content)


func set_current_map_epoch(epoch: int) -> void:
	_current_map_epoch = epoch


## Server: make `peer_id` a member of `map_name` and spawn its entity there with
## a new generation. Applied at a tick boundary.
func _enter(peer_id: int, map_name: String, state: Dictionary) -> Node:
	if not _started or _frozen_for_close or _entities.has(peer_id) or not is_peer_present(peer_id):
		return null
	var host: MapsScript.MapHost = _maps.host(map_name)
	if host == null or (host.closing and (_transfer == null or not _transfer.owns_arrival(peer_id, map_name))):
		SdkLog.error("sync", "[move_sync] cannot enter map \"%s\": it is not open" % map_name)
		return null
	var newcomer: bool = _members.get(peer_id, "") != map_name
	if newcomer:
		if not host.relation.add_member(peer_id):
			SdkLog.error("sync", "[move_sync] cannot enter map \"%s\": it already holds %d members"
				% [map_name, RelationScript.SLOTS])
			return null
		_members[peer_id] = map_name
	if _typed != null:
		var value: SimState = _typed.initial_state(state)
		if value == null: return null
		var reference: EntityRef = _typed.reserve(map_name)
		var typed_node: Node = _typed.spawn(map_name, _scene, value, reference, peer_id, NetworkTime.tick)
		if typed_node == null and newcomer:
			_members.erase(peer_id)
			_leave_relation(map_name, peer_id)
		elif typed_node != null:
			host.relation.set_entity(peer_id, true)
		return typed_node
	# Newcomer replay: the AOI update at this boundary makes the entities in the
	# newcomer's view visible to it, and its entity visible to its observers
	# (move_sync/README.md, "Area of interest"). With AOI off that is every entity.
	_next_entity_generation += 1
	var payload := {
		"v": SPAWN_PAYLOAD_VERSION,
		"peer_id": peer_id,
		ENTITY_GENERATION_FIELD: _next_entity_generation,
		"spawn_tick": NetworkTime.tick,
		"map_epoch": host.epoch,
		"state": state,
	}
	# Without an extension the payload stays byte-identical to version 1.
	if uses_extension():
		payload["v"] = SPAWN_PAYLOAD_EXTENDED_VERSION
		payload["schema"] = _schema_fingerprint
		payload["schema_entries"] = _schema_entries
	var node := host.spawner.spawn(payload)
	if node == null:
		if newcomer:
			_members.erase(peer_id)
			_leave_relation(map_name, peer_id)
		return null
	# Visible to exactly the current members of its map. A filter, rather than
	# per-peer grants, because grants outlive a connection: a peer reconnecting
	# with a reused id would inherit them and receive spawns for a map it has not
	# mounted. Enabling public visibility re-evaluates every connected peer.
	#
	# AOI narrows the same filter (move_sync/README.md, "Area of interest"): a member sees
	# the entity only while the pair is in the map's relation. The owner sees its
	# own entity at once; everyone else at this boundary's AOI update.
	var visibility := _visibility(node)
	var filter := _may_see.bind(map_name, peer_id)
	visibility.add_visibility_filter(filter)
	visibility.public_visibility = true
	_configure(node)
	var entity: Entity = _entities.get(peer_id)
	if entity != null and entity.node == node:
		entity.visibility_filter = filter
		host.relation.set_entity(peer_id, true)
	return node


func _is_member_of(peer_id: int, map_name: String) -> bool:
	return _members.get(peer_id, "") == map_name


## Spawn visibility of `entity_peer`'s entity for `observer`: membership, then
## the AOI relation, which is only ever a subset of the members.
func _may_see(observer: int, map_name: String, entity_peer: int) -> bool:
	if _members.get(observer, "") != map_name:
		return false
	if observer == entity_peer:
		return true
	var relation := map_relation(map_name)
	return relation != null and relation.sees(observer, entity_peer)


## Server: `peer_id` departs. Admission and membership end now; the entity is
## removed at the next tick boundary.
func _despawn(peer_id: int) -> void:
	if _typed != null: _typed.channel.forget(peer_id)
	_admitted_peers.erase(peer_id)
	if _transfer != null and is_instance_valid(_transfer):
		_transfer.depart(peer_id)
	var map_name: String = _members.get(peer_id, "")
	_members.erase(peer_id)
	_leave_relation(map_name, peer_id)
	var entity: Entity = _entities.get(peer_id)
	if entity == null:
		_forget_routes(peer_id, 0)
		return
	var generation := entity.generation
	_apply(func() -> void: _remove_entity(peer_id, generation))


## Replace an actor under the same admitted membership with a fresh generation.
## Queued work cannot affect a departed/reused peer or a replacement actor.
func respawn_character(peer_id: int, generation: int, state: Dictionary, configured: Callable) -> Error:
	if not _started or _frozen_for_close or not multiplayer.is_server() or not is_peer_admitted(peer_id): return ERR_UNAVAILABLE
	var entity: Entity = _entities.get(peer_id)
	if entity == null or entity.generation != generation: return ERR_INVALID_PARAMETER
	if _typed != null:
		var complete: Dictionary = movement_state(peer_id)
		complete.merge(state, true)
		var value: SimState = _typed.initial_state(complete)
		if value == null: return ERR_INVALID_PARAMETER
		state = _typed.native_values(value)
	elif not Codec.validate(state, initial_state_types()).is_empty(): return ERR_INVALID_PARAMETER
	var map_name := entity.map_name
	_apply(func() -> void:
		var current: Entity = _entities.get(peer_id)
		if not _started or _frozen_for_close or current == null or current.generation != generation or _members.get(peer_id, "") != map_name or not is_peer_admitted(peer_id): return
		_remove_entity(peer_id, generation)
		# End old-generation visibility before making the replacement present.
		# Otherwise false -> true in one boundary preserves old view periods,
		# leaving remote replacements waiting forever for a new view_begin.
		var relation := map_relation(map_name)
		if relation != null: _apply_changes(map_name,relation.update())
		var replacement := _enter(peer_id, map_name, state)
		if replacement != null and configured.is_valid(): configured.call(replacement)
	)
	return OK

func _remove_entity(peer_id: int, generation: int) -> void:
	var entity: Entity = _entities.get(peer_id)
	if entity == null or entity.generation != generation:
		return
	var typed_owner: RefCounted = _typed
	_entities.erase(peer_id)
	if typed_owner != null and entity.reference != null:
		typed_owner.remove(entity, EntitySync.RemovalReason.DESTROYED)
	_data_writes.erase(peer_id)
	_forget_routes(peer_id, generation)
	if multiplayer.is_server():
		# The relations of this generation end at the next AOI update; the member
		# keeps observing if it stays in the map (same-map transfer).
		var relation := map_relation(entity.map_name)
		if relation != null:
			if peer_id < 0: _apply_changes(entity.map_name, relation.remove_server_entity(peer_id))
			else: relation.set_entity(peer_id, false)
	elif _aoi != null and is_instance_valid(_aoi):
		_aoi.entity_removed(peer_id, generation, entity.period)
	if mine == entity.node:
		mine = null
	if entity.announced:
		if typed_owner != null:
			var deferred: bool = typed_owner._defer_notification(func() -> void: character_removed.emit(peer_id))
			if not deferred: character_removed.emit(peer_id)
		else:
			entity_removed.emit(peer_id, entity.kind)
			if entity.kind == &"character": character_removed.emit(peer_id)
	var node = entity.node
	if multiplayer.is_server() and is_instance_valid(node):
		# Leaving the tree at the end of the frame despawns it on every peer it
		# was visible to. It is not detached now: this may run inside a signal
		# dispatch (peer_disconnected) that still reaches netfox nodes of this
		# entity, which need to be in the tree. Names are unique per generation,
		# so a respawn never collides with it; control RPCs that must follow the
		# despawn are sent on a later frame.
		node.queue_free()


func _forget_routes(peer_id: int, generation: int) -> void:
	if is_instance_valid(_rollback_rpc):
		_rollback_rpc.forget_entity(peer_id)
	if _snapshot != null and is_instance_valid(_snapshot):
		_snapshot.forget_entity(peer_id, generation)


func _visibility(node: Node) -> MultiplayerSynchronizer:
	return node.get_node(NodePath(VISIBILITY_NODE))


## All configuration after the node enters the tree; runs once on each end and
## content sees none of it.
func _configure(node: Node) -> void:
	if _typed != null:
		_typed.install(node)
		return
	var id := int(node.get_meta(ENTITY_PEER_META, 0))
	var generation := int(node.get_meta(ENTITY_GENERATION_META, 0))
	if generation <= 0:
		return
	var existing: Entity = _entities.get(id)
	if existing != null:
		if existing.node == node:
			return
		# Reliable ordering delivers a despawn before the next spawn of the same
		# player; this only guards against a misbehaving peer.
		_remove_entity(id, existing.generation)
	var me := multiplayer.get_unique_id()
	var state: Dictionary = node.get_meta(&"_gamewave_move_sync_state", {})
	for prop: String in state_props(node):
		if state.has(prop) and prop.begins_with("global_"):
			node.set_indexed(prop, state[prop])
	var entity := Entity.new()
	entity.peer_id = id
	entity.kind = node.get_meta(&"_gamewave_entity_kind", &"character")
	entity.generation = generation
	entity.spawn_tick = int(node.get_meta(ENTITY_SPAWN_TICK_META, 0))
	var host := node.get_parent().get_parent() if node.get_parent() != null else null
	entity.map_name = String(host.name) if host != null else ""
	entity.node = node

	if entity.kind != &"character":
		node.set_multiplayer_authority(1, true)
		_register(entity, me)
		return

	# Input node: fields declared by content, served through _get/_set.
	var input := InputScript.new()
	input.name = "Input"
	input.setup(_input_spec, _input_constraints)
	node.add_child(input)

	if _mode == ConfigScript.MODE_SNAPSHOT:
		# Snapshot mode: no RollbackSynchronizer, driver or interpolator. The
		# server runs _move_tick each tick and sends state; clients interpolate
		# (move_sync_snapshot.gd).
		node.set_multiplayer_authority(1, true)
		input.set_multiplayer_authority(id, true)
		_register(entity, me)
		return

	# Driver node: netfox treats a node as rollback-aware when it has
	# _rollback_tick, while content writes _move_tick; this is the bridge.
	#
	# The owner must be set: RollbackSynchronizer collects rollback nodes with
	# root.find_children("*"), whose `owned` argument defaults to true, so a
	# runtime child without an owner is filtered out and never moves, silently.
	var driver := DriverScript.new()
	driver.setup(self, id)
	driver.name = "MoveDriver"
	node.add_child(driver)
	driver.owner = node

	var sync := RollbackSynchronizer.new()
	sync._states = preload("move_sync_history_buffer.gd").new()
	sync._inputs = preload("move_sync_history_buffer.gd").new()
	if multiplayer.is_server() and not _input_spec.is_empty():
		sync._history_recorder = preload("move_sync_history_recorder.gd").new(sync._simset)
	var transmitter := preload("move_sync_history_transmitter.gd").new()
	transmitter._can_repair_input = can_simulate.bind(id)
	sync._history_transmitter = transmitter
	sync.add_child(sync._history_transmitter, true)
	sync._history_transmitter.set_multiplayer_authority(sync.get_multiplayer_authority())
	sync.name = "RollbackSynchronizer"
	node.add_child(sync)
	_rollback_rpc.register_entity(id, generation, sync._history_transmitter, entity.spawn_tick)
	sync._history_transmitter.rpc_dispatcher = _rollback_rpc.send.bind(id, generation)
	sync.root = node
	for prop: String in _state_props:
		sync.add_state(node, prop)
	# Data after every state property: netfox encodes full state by position and
	# diffs by index, so a game without data keeps exactly today's layout. Data
	# is not interpolated (_attach_interpolator lists state properties only).
	for field: String in _data_props:
		sync.add_state(node, field)
	for field: Variant in _input_spec:
		sync.add_input(input, String(field))

	# Authority must be set after the node enters the tree, followed by
	# process_settings(); otherwise netfox keeps a stale ownership cache and
	# silently neither sends the inputs it should nor accepts the state it should.
	node.set_multiplayer_authority(1, true)        # state belongs to the server
	input.set_multiplayer_authority(id, true)      # input belongs to the player

	# Remote characters predict too. "Predict locally, interpolate remotely" is
	# wrong under netfox: in a controlled comparison, disabling remote prediction
	# raised zero-displacement frames from 0.2% to 3.6-41.4%.
	sync.enable_prediction = true

	# Broadcast supports remote prediction by default. Games that render remote
	# characters from their own authoritative state can send input only to the
	# server with one project setting, without configuring netfox child nodes.
	sync.enable_input_broadcast = _input_broadcast

	# One frame later: content may configure more in its own _ready().
	sync.process_settings.call_deferred()
	_attach_interpolator.call_deferred(node, sync)

	_register(entity, me)


func _register(entity: Entity, me: int) -> void:
	_entities[entity.peer_id] = entity
	if entity.peer_id == me:
		mine = entity.node
		# A new generation starts from the declared default input (design
		# decision 11). Leaving a map already resets it, but a same-map re-entry
		# or respawn does not leave one, and input still held for the old
		# Character would drive the new one until the game's next set_input().
		_pending = _input_spec.duplicate(true)
		# The own entity has no view period: its generation isolates it.
		entity.period = 0
		if not multiplayer.is_server():
			_current_map_epoch = int(entity.node.get_meta(&"_gamewave_move_sync_map_epoch", 0))
	if entity.peer_id == me or multiplayer.is_server():
		_announce(entity)
		return
	# A remote entity on a client waits for its view_begin (section 6).
	_set_shown(entity.node, false)
	if _aoi != null and is_instance_valid(_aoi):
		_aoi.entity_registered(entity.peer_id, entity.generation)


func _announce(entity: Entity) -> void:
	if entity.announced:
		return
	entity.announced = true
	_set_shown(entity.node, true)
	if not _started or _entities.get(entity.peer_id) != entity or not is_instance_valid(entity.node): return
	if _typed != null:
		if _typed._defer_notification(func() -> void: character_added.emit(entity.peer_id, entity.node)): return
		character_added.emit(entity.peer_id, entity.node)
	else:
		entity_added.emit(entity.peer_id, entity.node, entity.kind)
		if entity.kind == &"character": character_added.emit(entity.peer_id, entity.node)


## Hide a node that is not announced yet, restoring the scene's own value later.
static func _set_shown(node: Node, shown: bool) -> void:
	if not (node is CanvasItem or node is Node3D):
		return
	if not shown:
		node.set_meta(&"_gamewave_move_sync_visible", node.get(&"visible"))
		node.set(&"visible", false)
	elif node.has_meta(&"_gamewave_move_sync_visible"):
		var visible_value: Variant = node.get_meta(&"_gamewave_move_sync_visible")
		node.set(&"visible", visible_value)
		if not is_instance_valid(node) or node.is_queued_for_deletion() or node.get(&"visible") != visible_value: return
		node.remove_meta(&"_gamewave_move_sync_visible")


## Interpolate continuous transforms between network ticks. The interpolator's
## before/after_tick_loop encloses the synchronizer's per-tick callbacks;
## deferred setup only waits for the synchronizer's configured property table.
func _attach_interpolator(node: Node, sync: RollbackSynchronizer) -> void:
	if not is_instance_valid(node) or not is_instance_valid(sync):
		return
	var ti := TickInterpolator.new()
	ti.name = "TickInterpolator"
	ti.root = node
	node.add_child(ti)
	for prop: String in _state_props:
		ti.add_property(node, prop)
	ti.process_settings.call_deferred()


## Remote end: the spawner removed a character.
func _on_despawned(node: Node) -> void:
	if _typed != null:
		_typed.despawned(node)
	for id: int in _entities.keys():
		if _entities[id].node == node:
			_remove_entity(id, _entities[id].generation)
			return


## Fallback owner for entries whose node is gone without passing through
## _remove_entity(); accessors only check, so this cleanup needs one owner.
func _prune() -> void:
	for id: int in _entities.keys():
		if not _entities.has(id): continue
		if not is_instance_valid(_entities[id].node):
			if _typed != null:
				_remove_entity(id, _entities[id].generation)
				continue
			var generation := _entities[id].generation
			var announced: bool = _entities[id].announced
			var kind: StringName = _entities[id].kind
			_entities.erase(id)
			_forget_routes(id, generation)
			if announced:
				entity_removed.emit(id, kind)
				if id > 0: character_removed.emit(id)


func _open_tick_loop() -> void:
	_in_tick_loop = true
	if _mode == ConfigScript.MODE_ROLLBACK:
		check_external_data_writes()


## After the tick loop and after NetworkRollback's resimulation, which connected
## to after_tick_loop before this runtime existed.
func _close_tick_loop() -> void:
	if _mode == ConfigScript.MODE_ROLLBACK and is_instance_valid(_snapshot):
		_snapshot.flush_server_ticks()
	_in_tick_loop = false
	if _mode == ConfigScript.MODE_ROLLBACK:
		remember_data()
	var pending := _boundary_queue
	_boundary_queue = []
	for operation: Callable in pending:
		operation.call()
	_aoi_boundary()


## Apply a lifecycle change now, or at the end of the running tick loop. Outside
## a tick loop "now" is a boundary too, so AOI follows at once.
func _apply(operation: Callable) -> void:
	if _in_tick_loop:
		_boundary_queue.append(operation)
	else:
		operation.call()
		_aoi_boundary()


## Steps 2 to 5 of a tick boundary (move_sync/README.md, "Area of interest"), after the
## lifecycle changes of step 1: sample positions, recompute every map's
## relation, project the changes, then send queued entity events.
func _aoi_boundary() -> void:
	if _in_aoi_boundary or not _started or _maps == null or not is_instance_valid(_maps) \
			or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_in_aoi_boundary = true
	var events: Array[Array] = _aoi.take() if _aoi != null and is_instance_valid(_aoi) else []
	for host: MapsScript.MapHost in _maps.hosts():
		var relation: RefCounted = host.relation
		if relation == null:
			continue
		if relation.has_aoi():
			for entity: Entity in _entities.values():
				if entity.map_name == host.name and is_instance_valid(entity.node):
					var axes := _axes(entity.node)
					if _typed != null:
						var position := entity.position_3d()
						axes = Vector2(position.x, position.z)
					relation.set_position(entity.peer_id, axes.x, axes.y)
		_apply_changes(host.name, relation.update())
	if _typed != null: _typed.update_views()
	if _aoi != null and is_instance_valid(_aoi):
		_aoi.flush(events)
	_in_aoi_boundary = false


## A member leaves a map: every relation it takes part in ends now.
func _leave_relation(map_name: String, peer_id: int) -> void:
	var relation := map_relation(map_name)
	if relation != null:
		_apply_changes(map_name, relation.remove_member(peer_id))


## Project relation changes (move_sync/README.md, "Area of interest"): spawn visibility,
## view_begin or the acknowledgement reset, and the server signals.
func _apply_changes(map_name: String, changes: Array) -> void:
	if changes.is_empty():
		return
	var connected := multiplayer.get_peers()
	for change: RefCounted in changes:
		var entity: Entity = _entities.get(change.entity)
		var node: Node = entity.node if entity != null and entity.map_name == map_name else null
		var remote: bool = change.observer != 1 and change.observer in connected
		if _typed == null and node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
			if remote:
				_visibility(node).update_visibility(change.observer)
			if change.entered:
				if remote and _aoi != null and is_instance_valid(_aoi):
					var state := read_state(node)
					state.erase(ENTITY_GENERATION_FIELD)
					_aoi.send_view_begin(change.observer, change.entity, entity.generation,
						change.period, NetworkTime.tick, state)
			else:
				_forget_ack(node, change.observer)
		if change.entered:
			if _typed == null or not _typed._defer_notification(func() -> void: entity_entered_view.emit(map_name, change.observer, change.entity)):
				entity_entered_view.emit(map_name, change.observer, change.entity)
		else:
			if _typed == null or not _typed._defer_notification(func() -> void: entity_left_view.emit(map_name, change.observer, change.entity)):
				entity_left_view.emit(map_name, change.observer, change.entity)


## The netfox transmitter forgets an observer's acknowledgement, so the next
## view period starts from a full state (move_sync/README.md, "Area of interest").
func _forget_ack(node: Node, observer: int) -> void:
	var sync := node.get_node_or_null(^"RollbackSynchronizer")
	if sync != null and is_instance_valid(sync._history_transmitter):
		sync._history_transmitter.forget_peer_ack(observer)


## The two horizontal axes of an entity's position (move_sync/README.md, "Area of interest").
static func _axes(node: Node) -> Vector2:
	if node is Node3D:
		var position_3d: Vector3 = (node as Node3D).position
		return Vector2(position_3d.x, position_3d.z)
	if node is Node2D:
		return (node as Node2D).position
	return Vector2.ZERO


## Retire with the live transport before freed replicas remain in the registry.
## OfflineMultiplayerPeer still satisfies has_multiplayer_peer(), so use the
## facade's live-peer predicate rather than treating the offline fallback as a
## new authoritative server.
func _process(_delta: float) -> void:
	if not _started or _frozen_for_close:
		return
	_prune()
	if _typed != null: _typed.process_frame(_delta)
	if multiplayer.is_server(): collect_maps()
	if not MoveSync.has_live_peer(multiplayer):
		SdkLog.info("sync", "[move_sync] transport is gone, stopping")
		stop()
		# NetworkEvents normally stops time on server_disconnected. Explicit
		# local transport teardown may not emit it, so retain this fallback.
		if NetworkTime.is_initial_sync_done():
			NetworkTime.stop()



## Gather local input before the tick loop to avoid a permanent one-tick lag.
func _gather() -> void:
	_raised_since_gather.clear()
	if _diagnose:
		for field: String in _pending:
			if _pending[field] is bool:
				_sampled_bools[field] = _pending[field]
	if mine == null or not is_instance_valid(mine):
		return
	# A valid retiring node may already be outside the tree; authority queries
	# require tree membership as well as a live object.
	var input := mine.get_node_or_null(^"Input")
	if input == null or not input.is_inside_tree() or not input.is_multiplayer_authority():
		return
	input.apply(_pending)


## Entity kinds are configured before the deferred start and fingerprinted with
## Character declarations. Validation never adds a node to the scene tree.
func configure_entity_scenes(raw: Variant) -> Error:
	return _configure_entity_scenes(raw, null)
func _configure_entity_scenes(raw: Variant, reuse: PreparedScenes) -> Error:
	var prepared := PreparedScenes.new(); var error := _validate_entities(raw, prepared, reuse)
	if error != OK: return error
	_entity_scenes = prepared.scenes; _entity_kinds = prepared.kinds; _refresh_schema(); return OK

static func _validate_entities(raw: Variant, prepared: PreparedScenes, reuse: PreparedScenes = null) -> Error:
	if not raw is Dictionary: return ERR_INVALID_PARAMETER
	for key: Variant in raw:
		if not (key is String or key is StringName): return ERR_INVALID_PARAMETER
		var kind := StringName(key)
		if kind == &"character" or String(kind).is_empty() or prepared.scenes.has(kind) or not raw[key] is PackedScene:
			return ERR_INVALID_PARAMETER
		var scene: PackedScene = raw[key]
		if reuse != null and reuse.scenes.get(kind) == scene and reuse.matches_scene(scene):
			prepared.scenes[kind] = scene; prepared.kinds[kind] = (reuse.kinds[kind] as Dictionary).duplicate(true); continue
		if not scene.can_instantiate(): return ERR_INVALID_PARAMETER
		var probe := scene.instantiate()
		if probe == null: return ERR_INVALID_PARAMETER
		var valid := probe.has_method("_move_state") and probe.has_method("_server_tick") and not probe.has_method("_move_tick") and not probe.has_method("_move_input")
		var declared: Variant = probe.call("_move_state") if valid else null
		var state := {}
		var data := {}
		var probe_props := probe.get_property_list()
		var property_types := {}
		for property: Dictionary in probe_props:
			property_types[String(property.name)] = int(property.type)
		if not declared is Array or declared.is_empty(): valid = false
		if valid:
			for field: Variant in declared:
				if not (field is String or field is StringName) or String(field) not in STATE_WHITELIST or state.has(String(field)):
					valid = false
					break
				var prop := String(field)
				var type: int = property_types.get(prop, TYPE_NIL)
				if type not in STATE_TYPE_WHITELIST[prop]:
					valid = false
					break
				if not Codec.validate({prop: probe.get_indexed(prop)}, {prop: type}).is_empty(): valid = false
				state[prop] = type
			if not _data_declaration_error(probe, declared, data).is_empty(): valid = false
		var probe_refs := {}; var trackable := false
		if valid and prepared.character != null:
			var rids := state.duplicate(); rids.merge(data)
			trackable = PreparedScenes._collect_probe_refs(probe, probe, probe_refs, probe_props, PreparedScenes._ENTITY_DECL_METHODS, rids, false, false, {}, prepared._ctx())
		probe.free()
		if not valid:
			SdkLog.error("sync", "[move_sync] entity %s requires transform _move_state and server-only _server_tick; player callbacks are forbidden" % kind)
			return ERR_INVALID_PARAMETER
		if prepared.character != null: prepared.remember(scene, probe_refs, trackable)
		prepared.scenes[kind] = scene
		prepared.kinds[kind] = {"state": state, "data": data}
	return OK


## A reserved negative ID is returned immediately; entity(id) becomes available
## when the current simulation boundary completes. IDs never survive a runtime.
func spawn_entity(map_name: String, kind: StringName, initial_state: Dictionary = {}) -> int:
	var host := map_host(map_name)
	if not _started or _frozen_for_close or not multiplayer.is_server() or host == null or host.closing or not _entity_scenes.has(kind): return 0
	var types: Dictionary = _entity_kinds[kind]["state"].duplicate()
	types.merge(_entity_kinds[kind]["data"])
	if not Codec.validate(initial_state, types).is_empty(): return 0
	# IDs travel through existing int32 entity lists. Exhaustion fails closed.
	if _next_server_entity <= -2147483647: return 0
	_next_server_entity -= 1
	var id := _next_server_entity
	var state := initial_state.duplicate(true)
	_pending_entity_spawns[id] = map_name
	_apply(func() -> void: _spawn_server_entity(id, map_name, kind, state))
	return id


func _spawn_server_entity(id: int, map_name: String, kind: StringName, state: Dictionary) -> void:
	if not _pending_entity_spawns.has(id): return
	_pending_entity_spawns.erase(id)
	var host := map_host(map_name)
	if not _started or _frozen_for_close or host == null or host.closing: return
	_next_entity_generation += 1
	var payload := {"v": SPAWN_PAYLOAD_EXTENDED_VERSION, "peer_id": id, "kind": kind,
		"generation": _next_entity_generation, "spawn_tick": NetworkTime.tick,
		"map_epoch": host.epoch, "state": state, "schema": _schema_fingerprint,
		"schema_entries": _schema_entries}
	var node := host.entity_spawner.spawn(payload)
	if node == null: return
	host.relation.add_server_entity(id)
	_configure(node)
	var entity: Entity = _entities.get(id)
	if entity == null: return
	var filter := _may_see.bind(map_name, id)
	entity.visibility_filter = filter
	var visibility := _visibility(node)
	visibility.add_visibility_filter(filter)
	visibility.public_visibility = true


## Server only. Removes the server entity [param id] (negative) at the current simulation boundary, or cancels it if its spawn is still pending. Returns [constant ERR_UNAVAILABLE] when not started, not the server or [param id] is not negative, and [constant ERR_DOES_NOT_EXIST] for an unknown id.
func despawn_entity(id: int) -> Error:
	if not _started or not multiplayer.is_server() or id >= 0: return ERR_UNAVAILABLE
	if _pending_entity_spawns.has(id):
		_pending_entity_spawns.erase(id)
		return OK
	var entity: Entity = _entities.get(id)
	if entity == null: return ERR_DOES_NOT_EXIST
	var generation := entity.generation
	_apply(func() -> void: _remove_entity(id, generation))
	return OK


# Pending callers share one bootstrap. Hold each listener only until that
# generation settles, and detach before callbacks can stop or replace it.
func _add_startup_observer(observer: Callable) -> void:
	if observer.is_valid() and not _startup_observers.has(observer):
		_startup_observers.append(observer)


func _observe_startup(stage: String) -> void:
	for observer: Callable in _startup_observers.duplicate():
		if _startup_observers.is_empty(): break
		if observer.is_valid(): observer.call(stage)


func _complete_startup(reason: String, error: Error = OK, failure_stage := "") -> void:
	var observers := _startup_observers
	_startup_observers = []
	for observer: Callable in observers:
		if not observer.is_valid(): continue
		if reason == "failed": observer.call(failure_stage, {"engine_error": error})
		observer.call("completed", {"reason": reason, "engine_error": error})


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE: _complete_startup("cancelled")


## Internal low-frequency telemetry. Read live driver state on the main thread;
## never reuse a previous owner's clocks across retirement or map changes.
func _monitoring_sync_clock() -> RefCounted:
	var clock := preload("../monitoring/sync_clock.gd").new()
	clock.mode = "typed" if _typed != null else _mode
	if not _started or _frozen_for_close or not MoveSync.has_live_peer(multiplayer):
		clock.tick_status = "stopped"; clock.prediction_status = "stopped"
		return clock
	if multiplayer.is_server():
		clock.tick_status = "server"; clock.prediction_status = "server"
		return clock
	clock.local_tick = NetworkTime.tick
	clock.tick_rate = NetworkTime.tickrate
	if current_map_epoch() <= 0:
		clock.tick_status = "no_authority"; clock.prediction_status = "no_authority"
		return clock
	if _typed != null:
		_typed._monitoring_sync_clock(clock)
	elif _mode == ConfigScript.MODE_SNAPSHOT and is_instance_valid(_snapshot):
		_snapshot._monitoring_sync_clock(clock)
	else:
		clock.prediction_enabled = true
		if not is_instance_valid(mine) or mine.is_queued_for_deletion():
			clock.prediction_status = "no_owner"
		else:
			var sync := mine.get_node_or_null(^"RollbackSynchronizer")
			var epoch := int(mine.get_meta(&"_gamewave_move_sync_map_epoch", 0))
			if sync != null and epoch == current_map_epoch():
				clock.prediction_enabled = sync.enable_prediction and NetworkRollback.enabled
				clock.prediction_status = "not_ready"
				# A synchronizer waits for initial clock sync before configuring its
				# receiver. Zero cursors before any retained state are not authority.
				if sync._history_transmitter != null and not sync._states.is_empty():
					clock.authority_tick = sync.get_last_known_state()
					if clock.prediction_enabled: clock.predicted_tick = sync._states.get_latest_tick()
			else: clock.prediction_status = "no_authority"
	clock.observed()
	return clock

# Standalone MoveSync can start without a session transport. Diagnostics must
# neither create one nor keep it alive after the session retires.
func _delivery_owner() -> SessionTransport:
	if not multiplayer.has_meta(SessionTransport.META): return null
	var reference: Variant = multiplayer.get_meta(SessionTransport.META)
	return reference.get_ref() as SessionTransport if reference is WeakRef else null

func _monitoring_delivery(include_details := true) -> Dictionary:
	if _typed != null: return _typed.channel._delivery_observation(include_details)
	var owner := _delivery_owner()
	return owner._observation(include_details) if is_instance_valid(owner) else {"available": false}
