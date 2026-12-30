class_name PlatformSessionEntry
extends Node

const _RoomGateway := preload("res://addons/gamewave_sdk/platform/core/lifecycle/game_room_gateway.gd")
var _game_room_entry: _RoomGateway.EntryIntent
var _invalid_game_room_entry := false

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## One-shot managed entry for a default World or an explicitly assigned target. Platform
## services retain identity, membership and grant state; this node coordinates
## entry and owns its managed peer session. close/cancel are local retirement;
## leave_session additionally requests World departure when applicable.
signal multiplayer_peer_installed(peer: MultiplayerPeer)
signal game_started(context: Dictionary)
signal failed(result: SdkDataResult)
signal transport_state_changed(state: String)
signal world_transfer_changed(state: String, reason: String)
signal startup_retrying(attempt: int, max_attempts: int, reason: String)
signal gameplay_ready(context: Dictionary)

signal _world_control_recovery_changed(active: bool)
signal _world_rejoin_waiting
signal _initialization_observed(result: SdkDataResult)
signal _start_finished(result: SdkDataResult)
signal _leave_finished(result: SdkDataResult)
signal _retirement_finished
signal _host_exit_committed

const MultiplayerProtocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd")
const ConnectionCodec := preload("res://addons/gamewave_sdk/platform/protocol/codec/connection_codec.gd")
const PeerSession := preload("res://addons/gamewave_sdk/platform/services/connection/multiplayer_peer_session.gd")
const WireFields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")
const AgentContract := preload("res://addons/gamewave_sdk/platform/contracts/common/agent_contract.gd")
const Lifecycle := preload("res://addons/gamewave_sdk/platform/core/lifecycle/lifecycle_manager.gd")
const ROOM_RECOVERY_WINDOW_MSEC := 900000
const WORLD_CONTROL_RECOVERY_MSEC := 30000
const MAX_WORLD_CONTROL_RECOVERIES := 3
const ENTRY_PROCESS_GAP_MSEC := 10000
## A World release switch can fence the old runtime for longer than the
## lobby reconnect window. Keep entry alive while the replacement starts.
const WORLD_ENTRY_RETRY_WINDOW_MSEC := 90000
const REJOIN_CONFLICT_WINDOW_MSEC := 30000
# Leave time for the last request and its response, plus timer/frame jitter.
const REJOIN_CONFLICT_REQUEST_RESERVE_MSEC := 250
const REJOIN_CONFLICT_MIN_DISPATCH_MSEC := 100
const REENTER_LEAVE_TIMEOUT_MSEC := 5000
const WORLD_ENTRY_RETRY_DELAYS := [0.5, 1.0, 2.0, 3.0, 5.0]

## Entries serialize ownership per borrowed Platform instance. This registry
## contains no membership or connection state, and does not retain live nodes.
static var _owners: Dictionary[int, WeakRef] = {}
static var _rejoin_history: Dictionary[int, Dictionary] = {}

## Internal passive host observation. An active entry owns its MultiplayerPeer
## independently of NetSession's raw-packet transport. Empty means no entry owner.
static func current_transport_state(platform: Node) -> String:
	var owner: WeakRef = _owners.get(platform.get_instance_id())
	var entry: PlatformSessionEntry = owner.get_ref() if owner != null else null
	if not is_instance_valid(entry): return ""
	if entry._closed or not entry._owns_scope or entry._connection_key.is_empty() \
			or entry._connection_key != platform.game.current_connection_key() \
			or entry._bound_net_session != platform.net_session or not is_instance_valid(entry._peer_session):
		return "disconnected"
	return entry._peer_session.current_transport_state()

static func _world_gameplay_scope(platform: Node, recovering_only: bool) -> String:
	var owner: WeakRef = _owners.get(platform.get_instance_id())
	var entry: PlatformSessionEntry = owner.get_ref() if owner != null else null
	if not is_instance_valid(entry) or not entry._route_recovering.is_valid(): return ""
	if recovering_only and not entry._route_recovering.call(): return ""
	return entry._entry_observation_scope(platform, platform.net_session.connection_context)

static func _world_gameplay_snapshots_fresh(platform: Node, fallback: bool = false) -> bool:
	var owner: WeakRef = _owners.get(platform.get_instance_id())
	var entry: PlatformSessionEntry = owner.get_ref() if owner != null else null
	if not is_instance_valid(entry) or not entry._gameplay_snapshots_fresh.is_valid():
		return fallback
	return not entry._entry_observation_scope(platform, platform.net_session.connection_context).is_empty() \
		and entry._gameplay_snapshots_fresh.call()

# Snapshot the entry owner before user callbacks can install a successor.
static func _capture_host_exit_entry(platform: Node) -> WeakRef:
	return _owners.get(platform.get_instance_id())

static func _host_exit_entry_current(platform: Node, captured: WeakRef) -> bool:
	var current: WeakRef = _capture_host_exit_entry(platform)
	# Explicit local close during the exit listener is fine; a successor is not.
	return current == null or current.get_ref() == null \
		or (captured != null and captured.get_ref() == current.get_ref())

func _commit_host_exit() -> void:
	if not is_instance_valid(_platform) or not _platform is Lifecycle or not _platform._shutdown_started:
		return
	var owner := _capture_host_exit_entry(_platform)
	if _closed or _leave_started or not _owns_scope or owner == null or owner.get_ref() != self \
			or not _connection_owned or _connection_key.is_empty() \
			or _connection_key != _platform.game.current_connection_key() or _bound_net_session != _platform.net_session:
		return
	# Mark the local retirement before invoking the gameplay wrapper. Its
	# close() may reenter cancel(); the platform owns shared cleanup now.
	_host_exit_retiring = true
	_host_exit_committed.emit()
	_retire(_cancelled())

var _platform: Node
var _platform_id := 0
var _options: Dictionary
var _gameplay_snapshots_fresh: Callable
var _route_recovering: Callable
var _initialization_current: Callable
var _peer_session: Node
var _departing_peer: Node
var _session_id := ""
var _world_shard_id := ""
var _connection_key := ""
var _started := false
var _closed := false
var _owns_scope := false
var _connection_owned := false
var _world_owned := false
var _world_enter_pending := false
var _world_generation := -1
var _world_control_revision := 0
var _world_control_world_gen_delta := 0
var _world_control_pending := false
var _world_control_deadline := 0
var _last_entry_frame_msec := 0
var _world_entry_auth_generation := -1
var _initial_world_request: RefCounted
var _initial_world_provider: RefCounted
var _initial_peer_resume_count := 0
var _initial_peer_resume_pending := false
var _initial_peer_resume_deadline := 0
var _result: SdkDataResult
var _initialization_result: SdkDataResult
var _retiring := false
var _host_exit_retiring := false
var _leave_started := false
var _leave_result: SdkDataResult
var _entry_delay_wait: _BoundedLeaveWait
var _reenter_leave_timeout_msec := REENTER_LEAVE_TIMEOUT_MSEC
var _departure_socket := Callable()
var _caller_explicit_target := false
var _transfer_rejoin_key := ""
var _transfer_epoch_refused := false
var _transfer_history: Dictionary = {}
var _rejoin_checked := false
var _is_rejoin_attempt := false
var _pending_reentry_cancel := Callable()
var _rejoin_implicit_prior_shard := false
## Internal captured retirement authority. Expected generations advance only for
## this entry's own cleanup, never from a synchronous replacement callback.
class RetirementScope extends RefCounted:
	var lifecycle_generation: int
	var auth: RefCounted
	var auth_generation: int
	var online: RefCounted
	var provider: Object
	var provider_generation: int
	var world: PlatformWorldService
	var world_generation: int
	var snapshot_id := 0
	var socket_id := 0
	var socket_generation := -1
	var socket_connected := false
	var game: RefCounted
	var game_generation: int
	var net_session: RefCounted
	var terminal_control: Lifecycle.WorldControlRecoveryOwner
	var valid := true

var _retirement_scope: RetirementScope
var _started_key := ""
var _bound_net_session: RefCounted
var _last_arrival_transfer_id := ""
var _room_recovery_pending := false
var _room_recovery_until := 0
var _transfer_channel: WorldTransferChannel
var _transfer_id := ""
var _transfer_control: RefCounted
var _transfer_control_owner: WeakRef
var _transfer_provider: RefCounted
var _transfer_provider_generation := -1
var _transfer_lifecycle_generation := -1
var _transfer_auth_generation := -1
var _transfer_realtime_session := ""
var _transfer_release_id := ""
var _transfer_deadline := 0
var _transfer_phase_deadline := 0
var _transfer_snapshot: WorldTransferSnapshot
var _transfer_replacing := false
var _transfer_role := ""
var _transfer_visit_id := ""
var _transfer_scene_ready := false
var _transfer_server_confirmed := false
var _transfer_arrival_confirmed := true
var _transfer_cancel_pending := false

func _notify_world_snapshot_recovered() -> void:
	if not is_instance_valid(_platform) or not _platform.has_method("_on_world_snapshot_recovered"): return
	var scope := _entry_observation_scope(_platform, _platform.net_session.connection_context)
	if not scope.is_empty(): _platform._on_world_snapshot_recovered(scope)

# Internal passive scope for the actual entry and peer generation. This does
# not prepare a connection, change readiness, or retain credentials in telemetry.
func _entry_observation_scope(platform: Node, connection: ConnectionContext) -> String:
	var owner: WeakRef = _owners.get(_platform_id)
	if _closed or not _owns_scope or not is_inside_tree() or is_queued_for_deletion() \
			or _platform != platform or owner == null or owner.get_ref() != self \
			or _bound_net_session == null or _bound_net_session != platform.net_session \
			or connection == null or _bound_net_session.connection_context != connection \
			or _connection_key.is_empty() or _connection_key != connection.connection_key() \
			or _connection_key != platform.game.current_connection_key() \
			or not is_instance_valid(_peer_session) or not _peer_session.is_inside_tree() \
			or _peer_session.is_queued_for_deletion() or _peer_session.current_transport_state() != "connected":
		return ""
	return JSON.stringify([get_instance_id(), _peer_session.get_instance_id(), _peer_session._generation,
		_connection_key, connection.player_id, connection.runtime_id, connection.runtime_epoch])

func _init(platform: Node = null, options: Dictionary = {}) -> void:
	_platform = platform
	_platform_id = platform.get_instance_id() if is_instance_valid(platform) else 0
	_options = options.duplicate(true)
	var room_entry: Variant = _options.get("_game_room_entry")
	_options.erase("_game_room_entry")
	if room_entry is _RoomGateway.EntryIntent:
		_game_room_entry = room_entry
	elif room_entry != null:
		_invalid_game_room_entry = true
	_gameplay_snapshots_fresh = _options.get("_world_gameplay_snapshots_fresh", Callable())
	_options.erase("_world_gameplay_snapshots_fresh")
	_route_recovering = _options.get("_world_route_recovering", Callable())
	_options.erase("_world_route_recovering")
	_options.erase("_game_room_bootstrap")
	_caller_explicit_target = not str(_options.get("world_shard_id", "")).strip_edges().is_empty() \
		or not str(_options.get("session_id", "")).strip_edges().is_empty() \
		or _options.has("expected_runtime_epoch") or _options.has("wake_if_dormant") \
		or _options.has("shard_policy") or _game_room_entry != null

## Repeated callers share the same entry operation and receive detached results.
## Success is a connection setup milestone, not gameplay readiness. GameSession
## waits for its current authoritative local entity before publishing READY.
func start_session() -> SdkDataResult:
	if _started:
		if _result == null:
			await _start_finished
		return _result.copy()
	_started = true
	if _closed:
		return _finish(_cancelled())
	if not is_instance_valid(_platform) or not is_inside_tree():
		return _finish(SdkDataResult.failure("PLATFORM_UNAVAILABLE", "A live Platform and SceneTree are required", 503))
	if _platform is Lifecycle and _platform._shutdown_started:
		return _finish(_cancelled())
	_world_shard_id = str(_options.get("world_shard_id", "")).strip_edges()
	_session_id = str(_options.get("session_id", "")).strip_edges()
	# An explicit WorldShard overrides launch defaults; two explicit targets fail.
	if _world_shard_id.is_empty() and _session_id.is_empty():
		_session_id = str(_platform.launch_context.get("game_session_id", "")).strip_edges()
	if not _world_shard_id.is_empty() and not _session_id.is_empty():
		return _finish(SdkDataResult.failure("SESSION_ENTRY_AMBIGUOUS", "Choose WorldShard entry or an application-assigned session ID", 400))
	var owner: WeakRef = _owners.get(_platform_id)
	if owner != null and owner.get_ref() != null:
		return _finish(SdkDataResult.failure("SESSION_ENTRY_ACTIVE", "This Platform already has an active session entry", 409))
	_owners[_platform_id] = weakref(self)
	_owns_scope = true
	_bind_platform()
	if bool(_options.get("world_transfer", false)):
		_transfer_channel = WorldTransferChannel.ensure(self)
		if _transfer_channel == null: return _on_failed(SdkDataResult.failure("WORLD_TRANSFER_RPC_PATH_OCCUPIED", "The SDK transfer RPC path is occupied", 409))
		_transfer_channel.offered.connect(_on_transfer_offered)
		_transfer_channel.entry_preparing.connect(_on_transfer_entry_preparing)
		_transfer_channel.arrival_confirmed.connect(_on_transfer_server_confirmed)
	_platform.initialization_finished.connect(_initialized)
	_create_peer_session()
	var initialization_options := _options.duplicate(true)
	initialization_options["entry_mode"] = "session"
	# Preserve the resolved target after peer teardown clears net_session.session_id.
	initialization_options["_world_entry"] = _session_id.is_empty() or _session_id.begins_with("world:")
	initialization_options["connection_profile"] = "sdk_managed_multiplayer"
	var entry_owner := weakref(self)
	_initialization_current = func() -> bool:
		var entry: Node = entry_owner.get_ref()
		return is_instance_valid(entry) and not entry._closed
	initialization_options["_world_profile_current"] = _initialization_current
	initialization_options["_stage_initial_world_entry"] = func(provider: RefCounted, config: Dictionary) -> bool:
		var entry: Node = entry_owner.get_ref()
		return is_instance_valid(entry) and entry._stage_initial_world_entry(provider, config)
	var result: SdkDataResult = await _initialize_platform(initialization_options)
	if _closed: return _retired_result()
	if result.ok and result.data.get("status") == "waiting_identity":
		result = _initialization_result if _initialization_result != null else await _initialization_observed
		if _closed: return _retired_result()
	_unbind_initialization()
	if not result.ok:
		return _on_failed(result)
	# initialize_game may reuse authenticated initialization from a room/UI flow.
	# Establish this entry's public lifecycle configuration without replaying auth.
	var configuration: Dictionary = _platform.sdk_config.resolve(_platform.launch_context, initialization_options)
	# Initialization already selected the loaded client release; preserve it
	# across entry retries and control recovery, independently of the server release.
	if str(configuration.get("release_id", "")).is_empty():
		configuration["release_id"] = str(_platform.game._config.get("_resolved_client_release_id", _platform.game._config.get("release_id", "")))
	var selection_error := _adopt_host_world_selection(str(configuration.get("release_id", "")))
	if selection_error != null:
		return _on_failed(selection_error)
	configuration["player_id"] = _platform.game.player_id
	_platform.game.configure(configuration)
	if _closed: return _retired_result()
	if bool(_options.get("world_transfer", false)) and _session_id.begins_with("world:"):
		_world_shard_id = _session_id.trim_prefix("world:")
		_session_id = ""
	if _session_id.is_empty():
		_world_owned = true
		result = await _prepare_world_connection(configuration)
	else:
		_connection_owned = true
		result = await _platform.game.prepare_connection(_session_id, _options)
	if _closed: return _retired_result()
	if not result.ok:
		return _on_failed(result)
	_connection_key = AgentContract.connection_key(result.data)
	if _connection_key.is_empty() or _connection_key != _platform.game.current_connection_key():
		return _on_failed(SdkDataResult.failure("CONNECTION_CANCELLED", "Session connection is no longer current", 409))
	_bound_net_session = _platform.net_session
	_bound_net_session.state_changed.connect(_on_connection_state_changed)
	var peer_options := _options.duplicate(true)
	peer_options["require_peer_installed"] = true
	result = _peer_session.connect_grant(_platform, result, peer_options)
	if _closed:
		return _result.copy() if _result != null else _cancelled()
	if not result.ok:
		if not _initial_peer_resume_pending:
			return _on_failed(result)
		result = SdkDataResult.success({"status":"connecting", "session_id":_session_id, "transport_kind":"webrtc"})
	transport_state_changed.emit("connecting")
	if not _transfer_id.is_empty(): _start_world_transfer.call_deferred(_transfer_id, true)
	if _closed: return _retired_result()
	return _finish(result)

## A retired session may leave shared authentication in flight. Wait for a
## compatible managed initialization or active lobby control recovery; legacy
## room/raw transport keeps its owner.
func _initialize_platform(options: Dictionary) -> SdkDataResult:
	var waited_control_recovery := false
	while not _closed:
		var request_options := options
		if waited_control_recovery:
			request_options = options.duplicate()
			request_options["_from_control_recovery_wait"] = true
		var result: SdkDataResult = await _platform.initialize_game(request_options)
		if _closed: return _retired_result()
		if not result.ok and result.error.code == "LOBBY_CONTROL_RECOVERING" and _platform is Lifecycle and _platform._control_recovery_active:
			# Recovery owns the existing identity and socket. A new entry waits for
			# that owner instead of treating its temporary refusal as a terminal
			# gameplay failure or starting a competing control flow.
			waited_control_recovery = true
			var generation: int = _platform._generation
			while not _closed and generation == _platform._generation and _platform._control_recovery_active:
				await get_tree().process_frame
			if _closed: return _retired_result()
			if generation != _platform._generation:
				return SdkDataResult.failure("LIFECYCLE_CANCELLED", "Control recovery ownership changed while waiting", 409)
			continue
		if result.ok or result.error.code != "INITIALIZATION_IN_PROGRESS" or not _platform is Lifecycle:
			return result
		if str(_platform._game_options.get("entry_mode", "")) != "session" \
				or str(_platform._game_options.get("connection_profile", "")) != "sdk_managed_multiplayer":
			return result
		var pending: RefCounted = _platform._initialization_operation
		var generation: int = _platform._generation
		if pending == null: return result
		if pending.result == null: await pending.finished
		if _closed: return _retired_result()
		if generation != _platform._generation:
			return SdkDataResult.failure("LIFECYCLE_CANCELLED", "Initialization ownership changed while waiting", 409)
		if not pending.result.ok: return pending.result.copy()
		# Retry configuration only while this entry still owns its scope.
	return _retired_result()

func _ensure_rejoin_state() -> Dictionary:
	if not is_instance_valid(_platform) or _platform.get("auth") == null:
		return {}
	var auth_gen := int(_platform.auth.generation)
	var raw_lobby_rev: Variant = _platform.get("_lobby_return_revision")
	var lobby_rev := int(raw_lobby_rev) if raw_lobby_rev is int else 0
	var history: Dictionary = _rejoin_history.get(_platform_id, {})
	if history.is_empty() or int(history.get("auth_generation", -1)) != auth_gen or int(history.get("lobby_revision", 0)) != lobby_rev \
			or history.get("transfer_selection", "") != _transfer_rejoin_key:
		history = {
			"transfer_selection": _transfer_rejoin_key,
			"auth_generation": auth_gen,
			"lobby_revision": lobby_rev,
			"attempts": 0,
			"world_shard_id": "",
			"epoch_failed": false,
			"shard_unavailable": false,
		}
		_rejoin_history[_platform_id] = history
	if not _rejoin_checked:
		_rejoin_checked = true
		_is_rejoin_attempt = int(history.get("attempts", 0)) > 0 or _host_requests_rejoin()
		history["attempts"] = int(history.get("attempts", 0)) + 1
	return history

func _host_requests_rejoin() -> bool:
	var intent: Variant = _platform.launch_context.get("world_rejoin", false)
	return intent is bool and intent

func _is_pinned_entry_source() -> bool:
	var returned: Variant = _platform.get("_returned_to_lobby")
	if returned is bool and returned:
		return false
	var source := str(_platform.launch_context.get("entry_source", ""))
	if source.is_empty():
		var app: Variant = _platform.get("application")
		if is_instance_valid(app) and app.has_method("_playtime_context"):
			source = str(app._playtime_context().get("entry_source", ""))
	return source in ["party", "invite"]

func _allows_rejoin_epoch_relax(world_options: Dictionary = {}) -> bool:
	return not bool(_options.get("map_routing", false)) and not bool(world_options.get("map_routing", false))

func _allows_rejoin_shard_fallback(world_options: Dictionary = {}) -> bool:
	return not bool(_options.get("world_transfer", false)) and _allows_rejoin_epoch_relax(world_options) and not _is_pinned_entry_source()

func _selection_key(selected: WorldEntryTarget) -> String:
	var context: Dictionary = _platform.launch_context
	# The issued client and realtime session identify a Web frame even when
	# the host keeps attribution and Party identifiers out of game context.
	return JSON.stringify([selected.to_wire(), _platform.auth.generation, _platform.get("_lobby_return_revision"),
		_platform.auth.client_instance_id, _platform.auth.realtime_session_id, context.get("channel", ""),
		context.get("network_region_id", ""), context.get("entry_source", ""), context.get("party_departure_id", ""),
		context.get("start_session_id", ""), context.get("play_attempt_id", "")])

func _transfer_selection_current() -> bool:
	if _closed or not is_instance_valid(_platform) or _transfer_rejoin_key.is_empty() \
			or not is_same(_rejoin_history.get(_platform_id), _transfer_history):
		return false
	var selected := WorldEntryTarget.from_selection(_platform.launch_context)
	return selected != null and _selection_key(selected) == _transfer_rejoin_key

func _allows_managed_rejoin() -> bool:
	return not _caller_explicit_target and (not bool(_options.get("world_transfer", false)) or _transfer_selection_current())

func _is_rejoin_epoch_refusal(code: String) -> bool:
	# Availability and fencing alone do not establish a new host-selected generation.
	if bool(_options.get("world_transfer", false)):
		return code == "WORLD_GENERATION_CHANGED"
	return code in ["WORLD_GENERATION_CHANGED", "WORLD_NOT_JOINABLE", "RUNTIME_FENCED"]

func _web_retry_required() -> bool:
	return OS.has_feature("web")

func _confirm_web_retry(shard: String, epoch: int) -> bool:
	var bridge := await GameWave.host_bridge()
	if not is_instance_valid(bridge) or not _transfer_selection_current(): return false
	return await bridge._confirm_world_retry(shard, epoch)

func _may_drop_transfer_epoch() -> bool:
	if _transfer_rejoin_key.is_empty(): return true
	if not _transfer_selection_current(): return false
	if not _web_retry_required(): return true
	var allowed := await _confirm_web_retry(_world_shard_id, int(_options.get("expected_runtime_epoch", 0)))
	return allowed and _transfer_selection_current()

func _record_rejoin_success(shard_id: String) -> void:
	if not _allows_managed_rejoin() or shard_id.is_empty():
		return
	var history := _ensure_rejoin_state()
	if history.is_empty():
		return
	history["world_shard_id"] = shard_id
	history["epoch_failed"] = false
	history["shard_unavailable"] = false

func _record_rejoin_failure(error_code: String, had_epoch: bool) -> void:
	if not _allows_managed_rejoin() or error_code.is_empty():
		return
	var history := _ensure_rejoin_state()
	if history.is_empty():
		return
	if had_epoch and _is_rejoin_epoch_refusal(error_code):
		history["epoch_failed"] = true
		if not _world_shard_id.is_empty():
			history["world_shard_id"] = _world_shard_id
	elif error_code in ["WORLD_FULL", "WORLD_NOT_JOINABLE", "WORLD_UPDATE_IN_PROGRESS", "WORLD_UPDATE_FAILED", "NOT_FOUND"] \
			or (error_code == "SCOPE_DENIED" and _rejoin_implicit_prior_shard):
		history["shard_unavailable"] = true

func _supports_idle_placement() -> bool:
	return _platform.launch_context.has("shard_policy") \
		or (is_instance_valid(_platform.get("world")) and _platform.world._provider != null \
			and _platform.world._provider.has_method("send_world_command") \
			and _platform.world._provider_supports_response_key(_platform.world._provider))

func _apply_same_region_fallback(world_options: Dictionary = {}) -> void:
	_world_shard_id = ""
	_rejoin_implicit_prior_shard = false
	_options.erase("expected_runtime_epoch")
	_options.erase("wake_if_dormant")
	world_options.erase("expected_runtime_epoch")
	world_options.erase("wake_if_dormant")
	world_options["world_shard_id"] = ""
	if _supports_idle_placement():
		_options["shard_policy"] = "idle"
		world_options["shard_policy"] = "idle"
	else:
		_options.erase("shard_policy")
		world_options.erase("shard_policy")

func _adopt_host_world_selection(release_id: String) -> SdkDataResult:
	# Host context may arrive while initialize_game waits for identity. Consume
	# it only now, after authentication, before any default entry can dispatch.
	# Placement is independent of a named shard: a host may ask for idle
	# placement without selecting an instance at all.
	if _invalid_game_room_entry or (_game_room_entry != null and not _game_room_entry.current(_platform, release_id, _options)):
		return SdkDataResult.failure("GAME_ROOM_CANCELLED", "Room selection lost its control owner or target binding", 409)
	_transfer_rejoin_key = ""
	_transfer_epoch_refused = false
	_rejoin_implicit_prior_shard = false
	if _game_room_entry != null:
		_options.erase("shard_policy")
	elif _platform.launch_context.has("shard_policy"):
		_options["shard_policy"] = str(_platform.launch_context.shard_policy)
	if _platform.launch_context.has("map_routing"):
		var raw_map_routing: Variant = _platform.launch_context.get("map_routing")
		if not raw_map_routing is bool:
			return SdkDataResult.failure("WORLD_SELECTION_INVALID", "Host map_routing must be a boolean", 409)
		if _game_room_entry == null and raw_map_routing:
			_options["map_routing"] = true
	var has_host_selection: bool = _platform.launch_context.has("world_shard_id") \
		or _platform.launch_context.has("expected_runtime_epoch") \
		or _platform.launch_context.has("wake_if_dormant")
	if has_host_selection:
		var selected := WorldEntryTarget.from_selection(_platform.launch_context)
		if selected == null or selected.game_id != _platform.sdk_config.game_id or selected.release_id != release_id:
			return SdkDataResult.failure("WORLD_SELECTION_INVALID", "Host selection does not match this game/release", 409)
		# Explicit room UI actions use a fresh server target under the same live
		# identity/release/region. Plain GameSession callers retain strict matching.
		if _game_room_entry != null:
			return null
		# Registering room scenes enables transfers without choosing a destination.
		# A refusal applies only to a later start with the same host selection.
		if bool(_options.get("world_transfer", false)) and not _caller_explicit_target \
				and _session_id.is_empty() and not selected.map_routing and _allows_rejoin_epoch_relax():
			_transfer_rejoin_key = _selection_key(selected)
		var history := _ensure_rejoin_state()
		_transfer_history = history
		if _allows_managed_rejoin() and _is_rejoin_attempt and not selected.map_routing:
			_options["map_routing"] = false
			if bool(history.get("shard_unavailable", false)) and _allows_rejoin_shard_fallback():
				_apply_same_region_fallback()
				return null
			if not _transfer_rejoin_key.is_empty():
				_transfer_epoch_refused = bool(history.get("epoch_failed", false))
			elif bool(history.get("epoch_failed", false)) or not str(history.get("world_shard_id", "")).is_empty():
				_world_shard_id = selected.world_shard_id
				_options.erase("shard_policy")
				_options.erase("expected_runtime_epoch")
				_options.erase("wake_if_dormant")
				return null
		if not _session_id.is_empty() or (not _world_shard_id.is_empty() and _world_shard_id != selected.world_shard_id) or (_options.has("expected_runtime_epoch") and (selected.expected_runtime_epoch <= 0 or _options.expected_runtime_epoch != selected.expected_runtime_epoch)) or (_options.has("wake_if_dormant") and _options.wake_if_dormant != selected.wake_if_dormant):
			return SdkDataResult.failure("WORLD_SELECTION_CONFLICT", "Entry options conflict with the host selection", 409)
		_world_shard_id = selected.world_shard_id
		_options.erase("shard_policy")
		if selected.expected_runtime_epoch > 0:
			_options["expected_runtime_epoch"] = selected.expected_runtime_epoch
		else:
			_options.erase("expected_runtime_epoch")
		_options["wake_if_dormant"] = selected.wake_if_dormant
		_options["map_routing"] = selected.map_routing
	else:
		var history := _ensure_rejoin_state()
		if _allows_managed_rejoin() and _is_rejoin_attempt:
			var prior_shard := str(history.get("world_shard_id", "")).strip_edges()
			if not prior_shard.is_empty() and not bool(history.get("shard_unavailable", false)) and not bool(_options.get("map_routing", false)):
				_world_shard_id = prior_shard
				_rejoin_implicit_prior_shard = true
				_options.erase("shard_policy")
	return null

# Room scenes enable future transfers even when the Host is simply reopening
# the original World. A split join would rebind its disconnected controller
# before MPS can check the old admission and queue the new one behind its save.
func _room_control_rejoin(options: Dictionary) -> bool:
	return _options.has("room_scenes") and _transfer_id.is_empty() and not _web_retry_required() \
		and "udp" in _options.get("supported_transports", []) and _host_requests_rejoin() \
		and not _transfer_epoch_refused and options.has("expected_runtime_epoch") \
		and _transfer_selection_current()

func _control_entry_options(options: Dictionary, negotiated: bool = false) -> bool:
	if str(options.get("release_id", "")).is_empty() \
			or bool(options.get("map_routing", false)) \
			or _options.has("grant_timeout_seconds") or _options.has("idempotency_key"):
		return false
	if bool(_options.get("world_transfer", false)) and (not negotiated or not _room_control_rejoin(options)):
		return false
	if options.has("shard_policy"):
		return options.shard_policy == "idle" and _world_shard_id.is_empty() \
				and not options.has("expected_runtime_epoch") and not options.has("wake_if_dormant")
	if _world_shard_id.is_empty():
		return not options.has("expected_runtime_epoch") and not options.has("wake_if_dormant") \
			and _platform.client.network_region == null
	return (not options.has("expected_runtime_epoch") or WireFields.unsigned(options.expected_runtime_epoch, 1)) \
		and (not options.has("wake_if_dormant") or options.wake_if_dormant is bool) \
		and (not options.get("wake_if_dormant", false) or options.has("expected_runtime_epoch"))

func _stage_initial_world_entry(provider: RefCounted, config: Dictionary) -> bool:
	if _closed or not _session_id.is_empty():
		return false
	if _initial_world_request != null:
		return _initial_world_provider == provider
	var release_id := str(config.get("release_id", ""))
	if _adopt_host_world_selection(release_id) != null or _transfer_epoch_refused:
		return false
	var world_options := _options.duplicate(true)
	world_options["release_id"] = release_id
	if not _control_entry_options(world_options):
		return false
	var grant_options: Dictionary = config.get("lobby_options", {}).duplicate(true)
	if not grant_options.has("supported_transports") and not config.get("supported_transports", []).is_empty():
		grant_options["supported_transports"] = config.supported_transports
	grant_options.merge(world_options, true)
	grant_options["world_shard_id"] = _world_shard_id
	var auth_generation: int = _platform.auth.generation
	var entry_world_generation: int = _platform.world.context_generation()
	var owner := weakref(self)
	var current := func() -> bool:
		var entry: Node = owner.get_ref()
		return is_instance_valid(entry) and not entry._closed and is_instance_valid(entry._platform) \
			and entry._platform.auth.generation == auth_generation and entry._initial_world_provider == entry._platform.online.provider \
			and (entry._initial_world_request.outcome != "NOT_SENT" \
				or entry._platform.world.context_generation() == entry_world_generation)
	var key := "world-entry-%d-%d-%d" % [get_instance_id(), Time.get_ticks_msec(), randi()]
	_initial_world_request = provider._stage_initial_world_control(str(config.game_id), str(config.release_id), key,
		grant_options, Time.get_ticks_msec() + WORLD_ENTRY_RETRY_WINDOW_MSEC, current)
	if _initial_world_request == null:
		return false
	_initial_world_provider = provider
	_world_owned = true
	_world_generation = entry_world_generation
	return true

func _clear_initial_world_entry() -> void:
	if _initial_world_provider != null:
		_initial_world_provider._protocol.realtime._clear_initial_world_entry(_initial_world_request)
	_initial_world_request = null
	_initial_world_provider = null

func _relinquish_world_ownership(result: SdkDataResult) -> SdkDataResult:
	_pending_reentry_cancel = Callable()
	_world_enter_pending = false
	_world_generation = -1
	_retirement_scope = _capture_retirement_scope()
	if _retirement_scope != null:
		_retirement_scope.valid = false
	_clear_initial_world_entry()
	return result

# Only a confirmed conflict can arm this one-shot operation. Keep the
# refused command's ID even if a selected target prepares a new retry.
func _abandon_reentry(failure: SdkDataResult = null) -> SdkDataResult:
	var cancel_pending := _pending_reentry_cancel
	_pending_reentry_cancel = Callable()
	if cancel_pending.is_valid() and not _world_control_pending:
		cancel_pending.call()
	return failure

## After control recovery, replay the combined request or re-enter the frozen
## legacy target. The control-loss boundary retires local preparation.
func _prepare_world_connection(configuration: Dictionary) -> SdkDataResult:
	var auth_generation: int = _platform.auth.generation
	_world_entry_auth_generation = auth_generation
	if _transfer_epoch_refused:
		# Never dispatch even a staged request before the current Host has
		# checked its own departure. Older Web hosts retain the strict pin.
		if not await _may_drop_transfer_epoch():
			if not _transfer_selection_current(): return _cancelled()
			return SdkDataResult.failure("WORLD_GENERATION_CHANGED", "Reopen the selected World from the host", 409)
		_options.erase("expected_runtime_epoch")
		_options.erase("wake_if_dormant")
	var world_options := {"release_id": configuration.get("release_id", ""), "world_shard_id": _world_shard_id}
	if _options.has("expected_runtime_epoch"):
		world_options["expected_runtime_epoch"] = _options.expected_runtime_epoch
	if _options.has("wake_if_dormant"):
		world_options["wake_if_dormant"] = _options.wake_if_dormant
	if _options.has("map_routing"): world_options["map_routing"] = _options.map_routing
	if _options.has("shard_policy"): world_options["shard_policy"] = _options.shard_policy
	var entry_deadline := Time.get_ticks_msec() + WORLD_ENTRY_RETRY_WINDOW_MSEC
	var entry_attempt := 0
	var lobby: Variant = _platform.get("lobby")
	var control_provider: Variant = lobby.get("provider") if is_instance_valid(lobby) else null
	var staged := _initial_world_request
	var staged_terminal: SdkDataResult = staged.terminal_close_error if staged != null else null
	var staged_dispatched: bool = staged != null and (staged.outcome != "NOT_SENT" or staged_terminal != null)
	if not staged_dispatched:
		_clear_initial_world_entry()
		staged = null
	var staged_region: String = str(staged.payload.get("network_region_id", "")) if staged != null else ""
	var platform_client: Variant = _platform.get("client")
	var platform_region: Variant = platform_client.get("network_region") if platform_client != null else null
	var current_region: String = str(platform_region.id) if platform_region != null else ""
	if staged_dispatched and (control_provider != _initial_world_provider \
			or staged.session_id != _platform.auth.realtime_session_id or staged.client_id != _platform.auth.client_instance_id \
			or staged.user_id != _platform.auth.principal.get("user_id") or staged.payload.release_id != world_options.release_id \
			or staged.payload.get("world_shard_id", "") != _world_shard_id \
			or staged.payload.get("shard_policy", "") != world_options.get("shard_policy", "") \
			or staged.payload.get("expected_runtime_epoch", 0) != world_options.get("expected_runtime_epoch", 0) \
			or staged.payload.get("wake_if_dormant", false) != world_options.get("wake_if_dormant", false) \
			or staged_region != current_region \
			or not _control_entry_options(world_options) or _world_generation != _platform.world.context_generation()):
		return _relinquish_world_ownership(SdkDataResult.failure("CONNECTION_CANCELLED", "Initial World entry lost ownership", 409))
	if staged_terminal != null:
		_clear_initial_world_entry()
		return staged_terminal.copy()
	var use_control_entry: bool = control_provider is MultiplayerOnlineProvider \
		and _control_entry_options(world_options, true) \
		and (staged_dispatched or (not world_options.has("shard_policy") \
			and control_provider._supports_world_control_entry(not _world_shard_id.is_empty())))
	var room_rejoin := use_control_entry and not _transfer_rejoin_key.is_empty()
	var control_entry_id := str(staged.command_id) if staged_dispatched else "world-entry-%d-%d-%d" % [get_instance_id(), Time.get_ticks_msec(), randi()]
	var control_attempts := 0
	var conflict_deadline := 0
	var conflict_failure: SdkDataResult
	# A legacy epoch retry can switch to control entry after dropping the pin.
	var online := control_provider is MultiplayerOnlineProvider
	var control_session := str(_platform.auth.realtime_session_id) if online else ""
	var control_region: String = _platform.client.network_region.id if online and _platform.client.network_region != null else ""
	var current_control := func() -> bool:
		return not _closed and is_instance_valid(_platform) and _platform.auth.generation == auth_generation \
			and control_provider == _platform.lobby.provider and _platform.auth.realtime_session_id == control_session \
			and (not room_rejoin or (_host_requests_rejoin() and _transfer_selection_current() \
				and control_provider.control_identity_matches(_platform.auth.principal.get("user_id", ""), _platform.auth.client_instance_id, control_session))) \
			and control_region == (_platform.client.network_region.id if _platform.client.network_region != null else "")
	while not _closed:
		while _world_control_pending and not _closed:
			if _platform.auth.generation != auth_generation:
				return _relinquish_world_ownership(SdkDataResult.failure("AUTH_CANCELLED", "Identity changed during World entry", 409))
			if conflict_failure != null and Time.get_ticks_msec() >= conflict_deadline:
				return _abandon_reentry(conflict_failure)
			if _world_control_revision > MAX_WORLD_CONTROL_RECOVERIES or Time.get_ticks_msec() >= _world_control_deadline:
				return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "World entry control recovery budget expired", 504)
			await get_tree().process_frame
		if _closed: return _retired_result()
		if _platform.auth.generation != auth_generation:
			return _relinquish_world_ownership(SdkDataResult.failure("AUTH_CANCELLED", "Identity changed during World entry", 409))
		if _world_control_revision > MAX_WORLD_CONTROL_RECOVERIES or (_world_control_revision > 0 and Time.get_ticks_msec() >= _world_control_deadline):
			return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "World entry control recovery budget expired", 504)
		if staged_dispatched:
			entry_deadline = int(staged.deadline_msec)
		if conflict_failure != null:
			entry_deadline = mini(entry_deadline, conflict_deadline)
			if _world_control_revision > 0: entry_deadline = mini(entry_deadline, _world_control_deadline)
			if entry_deadline - Time.get_ticks_msec() <= REJOIN_CONFLICT_MIN_DISPATCH_MSEC:
				return _abandon_reentry(conflict_failure)
			if not current_control.call() or _world_generation != _platform.world.context_generation():
				return _relinquish_world_ownership(SdkDataResult.failure("CONNECTION_CANCELLED", "World re-entry lost ownership", 409))
		var revision := _world_control_revision
		var before_recovery_world_gen_delta := _world_control_world_gen_delta
		_world_enter_pending = true
		var entered: SdkWorldResult
		var control_result: SdkDataResult
		var control_world_generation: int = _platform.world.context_generation()
		var legacy_world_provider: RefCounted = _platform.world._provider
		var legacy_world_snapshot_id: int = _platform.world._current_snapshot_id()
		if use_control_entry:
			if not current_control.call():
				return _relinquish_world_ownership(SdkDataResult.failure("CONNECTION_CANCELLED", "World control entry lost ownership", 409))
			var grant_options: Dictionary = _platform.game._lobby_request_options()
			grant_options.merge(_options, true)
			grant_options.merge(world_options, true)
			var deadline := entry_deadline if revision == 0 else mini(entry_deadline, _world_control_deadline)
			var retrying_conflict := conflict_failure != null
			var can_send := func() -> bool:
				if not current_control.call() or revision != _world_control_revision \
						or control_world_generation != _platform.world.context_generation():
					return false
				return not retrying_conflict or control_provider.control_identity_matches(
					_platform.auth.principal.get("user_id", ""), _platform.auth.client_instance_id, control_session)
			control_attempts += 1
			control_result = await control_provider._enter_world_control(
				_platform.sdk_config.game_id, str(world_options.release_id), control_entry_id, _platform.auth.access_token,
				grant_options, deadline, staged, can_send)
			# Transport close completes pending commands before publishing the
			# lifecycle's recovery state. Give that same owner a frame to catch up,
			# except for terminal policy/protocol closes (e.g. 1008) which must fail
			# immediately without retrying or replaying staged upgrade entry.
			if not control_result.ok and control_result.error != null and control_result.error.code == "WEBSOCKET_CLOSED" \
					and not _is_terminal_transport_close(control_result):
				await get_tree().process_frame
		else:
			entered = await _platform.world.enter_game(_platform.sdk_config.game_id, world_options)
		if _closed: return _retired_result()
		_world_enter_pending = false
		if not _transfer_rejoin_key.is_empty() and not _transfer_selection_current():
			return _relinquish_world_ownership(_cancelled())
		var observed_world_generation: int = _platform.world.context_generation()
		var recovery_world_gen_delta := _world_control_world_gen_delta - before_recovery_world_gen_delta
		if _platform.auth.generation != auth_generation:
			return _relinquish_world_ownership(SdkDataResult.failure("AUTH_CANCELLED", "Identity changed during World entry", 409))
		if control_result != null:
			if _is_terminal_transport_close(control_result):
				if observed_world_generation != control_world_generation + recovery_world_gen_delta or not current_control.call():
					return _relinquish_world_ownership(SdkDataResult.failure("CONNECTION_CANCELLED", "World control entry lost ownership", 409))
				_world_generation = observed_world_generation
				_clear_initial_world_entry()
				return SdkDataResult.new({}, control_result.status_code, control_result.error)
		elif _is_terminal_transport_close(entered):
			var legacy_enter_gen: Variant = _platform.world.get("_last_enter_generation")
			var legacy_gen_lost: bool = legacy_enter_gen is int and int(legacy_enter_gen) >= 0 \
				and observed_world_generation != int(legacy_enter_gen) + recovery_world_gen_delta
			if (online and not current_control.call()) or _platform.world._provider != legacy_world_provider \
					or _platform.world._current_snapshot_id() != legacy_world_snapshot_id or legacy_gen_lost:
				return _relinquish_world_ownership(SdkDataResult.failure("CONNECTION_CANCELLED", "World entry lost ownership", 409))
			_world_generation = observed_world_generation
			_clear_initial_world_entry()
			return SdkDataResult.new({}, entered.status_code, entered.error)
		if revision != _world_control_revision:
			if control_result != null:
				if observed_world_generation == control_world_generation + recovery_world_gen_delta:
					_world_generation = observed_world_generation
			elif (not online or current_control.call()) and _platform.world._provider == legacy_world_provider:
				var legacy_enter_gen: Variant = _platform.world.get("_last_enter_generation")
				var expected_legacy_gen: int = int(legacy_enter_gen) if legacy_enter_gen is int and int(legacy_enter_gen) >= 0 \
					else (control_world_generation + (2 if entered.ok or _platform.world._current_snapshot_id() != legacy_world_snapshot_id else 1))
				if observed_world_generation == expected_legacy_gen + recovery_world_gen_delta:
					_world_generation = observed_world_generation
			continue
		if control_result == null:
			_world_generation = observed_world_generation
		else:
			if control_world_generation != observed_world_generation or not current_control.call():
				return _relinquish_world_ownership(SdkDataResult.failure("CONNECTION_CANCELLED", "World control entry lost ownership", 409))
			_world_generation = observed_world_generation
			if not control_result.ok:
				# A pre-dispatch timeout did not supersede the confirmed refusal.
				# Never substitute it for an unknown outcome after dispatch.
				if conflict_failure != null and control_result.error != null \
						and control_result.error.code == "MULTIPLAYER_REQUEST_TIMEOUT" \
						and control_result.error.details.get("outcome") == "NOT_SENT":
					return _abandon_reentry(conflict_failure)
				var original_refused: bool = not staged_dispatched or not staged.upgrade_uncertain
				if control_attempts == 1 and original_refused and control_result.error != null \
						and control_result.error.code == "WORLD_ENTRY_UNSUPPORTED":
					use_control_entry = false
					_clear_initial_world_entry()
					staged_dispatched = false
					continue
				# Only the first explicit pre-mutation refusal may choose the
				# legacy flow. Unknown outcomes always retain the original ID.
				entered = SdkWorldResult.new(null, control_result.status_code, control_result.error)
			else:
				# A synchronous command observer can consume the last of the wait budget.
				# A committed reply supersedes any earlier cancellation permission.
				_pending_reentry_cancel = Callable()
				if conflict_failure != null:
					if staged_dispatched: entry_deadline = mini(entry_deadline, int(staged.deadline_msec))
					if revision > 0: entry_deadline = mini(entry_deadline, _world_control_deadline)
					if Time.get_ticks_msec() >= entry_deadline:
						return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "World re-entry budget expired", 504)
				entered = _accept_control_entry(control_result, str(world_options.release_id))
				_world_generation = _platform.world.context_generation()
		_pending_reentry_cancel = Callable()
		if not entered.ok:
			if staged_dispatched:
				entry_deadline = int(staged.deadline_msec)
			# A new process has no attempt history. A confirmed default-entry
			# conflict still owns the original request and its server-side target.
			if not world_options.has("shard_policy") \
					and (_world_shard_id.is_empty() or _is_rejoin_attempt) \
					and _previous_visit_conflict(control_result, control_entry_id):
				if control_result.error.details.context.get("world_entry_cancel_version") == "1":
					var refused_id := control_entry_id
					var realtime = control_provider._protocol.realtime
					var socket_generation: int = realtime.generation
					_pending_reentry_cancel = func() -> void:
						if current_control.call() and revision == _world_control_revision \
								and control_world_generation == _platform.world.context_generation() \
								and control_provider.control_identity_matches(_platform.auth.principal.get("user_id", ""), _platform.auth.client_instance_id, control_session):
							realtime._cancel_world_reentry(refused_id, socket_generation)
				var now := Time.get_ticks_msec()
				if conflict_failure == null:
					conflict_deadline = mini(entry_deadline, now + REJOIN_CONFLICT_WINDOW_MSEC)
					_world_rejoin_waiting.emit()
					if _closed: return _retired_result()
				conflict_deadline = mini(conflict_deadline, entry_deadline)
				var repeat_closing := conflict_failure != null and conflict_failure.error.code == "WORLD_VISIT_CLOSING" \
					and control_result.error.code == "WORLD_VISIT_CLOSING"
				conflict_failure = control_result
				if revision > 0: conflict_deadline = mini(conflict_deadline, _world_control_deadline)
				# The accepted conflict fixes the latest completion time, including
				# any later STARTING frames or replay on a replacement socket.
				if staged_dispatched:
					staged.deadline_msec = conflict_deadline
					staged.world_deadline_known = true
				var remaining := conflict_deadline - Time.get_ticks_msec()
				var delay := float(WORLD_ENTRY_RETRY_DELAYS[mini(entry_attempt, WORLD_ENTRY_RETRY_DELAYS.size() - 1)])
				# Normal backoff is unchanged whenever it fits with room for the
				# request. Shorten the tail, not the absolute conflict deadline.
				if remaining <= REJOIN_CONFLICT_REQUEST_RESERVE_MSEC:
					return _abandon_reentry(conflict_failure)
				delay = minf(delay, float(remaining - REJOIN_CONFLICT_REQUEST_RESERVE_MSEC) / 1000.0)
				# Replaying an ACTIVE membership receipt cannot set Reenter once the
				# Visit starts closing. Only a definitive refusal on a fixed target
				# permits a fresh reservation. Keep the staged payload and deadline.
				if not _world_shard_id.is_empty() and not repeat_closing:
					_clear_initial_world_entry()
					control_entry_id = "world-entry-%d-%d-%d" % [get_instance_id(), now, randi()]
				entry_attempt += 1
				await _wait_entry_delay(delay, conflict_deadline)
				continue
			if conflict_failure != null: entry_deadline = mini(entry_deadline, conflict_deadline)
			if _world_entry_retryable(entered) and Time.get_ticks_msec() < entry_deadline:
				var delay := _world_entry_retry_delay(entered, entry_attempt, entry_deadline - Time.get_ticks_msec())
				entry_attempt += 1
				# The retry budget uses monotonic real time; a paused game must not
				# suspend the backoff or prevent the next budget check.
				await _wait_entry_delay(delay, entry_deadline)
				continue
			var err_code := str(entered.error.code) if entered.error != null else ""
			if entered.error != null and entered.error._requires_client_relaunch():
				return SdkDataResult.new({}, entered.status_code, entered.error)
			if _allows_managed_rejoin() and _is_rejoin_attempt and Time.get_ticks_msec() < entry_deadline:
				if _allows_rejoin_epoch_relax(world_options) and world_options.has("expected_runtime_epoch") and not _world_shard_id.is_empty() \
						and _is_rejoin_epoch_refusal(err_code):
					_record_rejoin_failure(err_code, true)
					if not await _may_drop_transfer_epoch() or Time.get_ticks_msec() >= entry_deadline:
						return SdkDataResult.new({}, entered.status_code, entered.error)
					_transfer_epoch_refused = not _transfer_rejoin_key.is_empty()
					_options.erase("expected_runtime_epoch")
					_options.erase("wake_if_dormant")
					world_options.erase("expected_runtime_epoch")
					world_options.erase("wake_if_dormant")
					_clear_initial_world_entry()
					staged = null
					staged_dispatched = false
					use_control_entry = control_provider is MultiplayerOnlineProvider \
						and _control_entry_options(world_options) \
						and control_provider._supports_world_control_entry(true)
					control_entry_id = "world-entry-%d-%d-%d" % [get_instance_id(), Time.get_ticks_msec(), randi()]
					control_attempts = 0
					continue
				if _allows_rejoin_shard_fallback(world_options) and not _world_shard_id.is_empty() \
						and (err_code in ["WORLD_FULL", "WORLD_NOT_JOINABLE", "WORLD_UPDATE_IN_PROGRESS", "WORLD_UPDATE_FAILED", "NOT_FOUND"] \
							or (err_code == "SCOPE_DENIED" and _rejoin_implicit_prior_shard)):
					_record_rejoin_failure(err_code, false)
					_apply_same_region_fallback(world_options)
					_clear_initial_world_entry()
					staged = null
					staged_dispatched = false
					use_control_entry = false
					control_attempts = 0
					continue
			_record_rejoin_failure(err_code, world_options.has("expected_runtime_epoch"))
			return SdkDataResult.new({}, entered.status_code, entered.error)
		# Retries retain the client distribution release and resolved World.
		# The snapshot/grant separately own the actual server release.
		if _transfer_epoch_refused and entered.data.resume_transfer == null:
			var selected := WorldEntryTarget.from_selection(_platform.launch_context)
			var actual: String = entered.data.world_instance_id if not entered.data.world_instance_id.is_empty() else entered.data.world_shard_id
			if selected == null or actual != selected.world_shard_id or entered.data.runtime_epoch < selected.expected_runtime_epoch:
				return SdkDataResult.failure("WORLD_GENERATION_CHANGED", "World retry did not match its selected instance", 409)
		var resumed_transfer: WorldTransferSnapshot = entered.data.resume_transfer
		var resumed_role := ""
		if resumed_transfer != null:
			resumed_role = "target" if resumed_transfer.state == "CONNECTING_TARGET" else "source"
			_transfer_id = resumed_transfer.transfer_id
			_transfer_snapshot = resumed_transfer
			_transfer_role = resumed_role
			_transfer_auth_generation = _platform.auth.generation
			_transfer_realtime_session = _platform.auth.realtime_session_id
			_transfer_release_id = entered.data.release_id
			var observed_now := Time.get_ticks_msec()
			_transfer_deadline = observed_now + maxi(0, resumed_transfer.deadline - resumed_transfer.server_time)
			_transfer_phase_deadline = observed_now + maxi(0, resumed_transfer.phase_deadline - resumed_transfer.server_time)
			_transfer_scene_ready = false
			_transfer_server_confirmed = false
			_transfer_arrival_confirmed = false
		world_options.world_shard_id = entered.data.world_instance_id if not entered.data.world_instance_id.is_empty() else entered.data.world_shard_id
		if not _world_shard_id.is_empty() and _world_shard_id != world_options.world_shard_id:
			_options.erase("expected_runtime_epoch")
			_options.erase("wake_if_dormant")
			world_options.erase("expected_runtime_epoch")
			world_options.erase("wake_if_dormant")
		_world_shard_id = world_options.world_shard_id
		_record_rejoin_success(_world_shard_id)
		_session_id = "world:" + entered.data.world_shard_id
		_connection_owned = true
		var connection_options := _options.duplicate(true)
		if resumed_transfer != null and (resumed_role == "target" or resumed_transfer.source_checkpoint_protocol == 0):
			connection_options["transfer_id"] = resumed_transfer.transfer_id
			connection_options["transfer_role"] = resumed_role
			connection_options["idempotency_key"] = "transfer-" + resumed_transfer.transfer_id + "-" + resumed_role
		# Keep the default readiness wait inside the existing World entry budget,
		# including backend-owned startup replacement. Never renew that deadline.
		if not _options.has("expected_runtime_epoch") and not _options.has("grant_timeout_seconds"):
			var deadline := entry_deadline
			if _world_control_revision > 0: deadline = _world_control_deadline
			var remaining := deadline - Time.get_ticks_msec()
			if remaining <= 0:
				return SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "World entry budget expired", 504)
			connection_options.grant_timeout_seconds = float(remaining) / 1000.0
		if _options.has("expected_runtime_epoch"):
			# A deliberate dormant wake may have advanced one epoch in enter_game.
			connection_options.expected_runtime_epoch = entered.data.runtime_epoch
		connection_options["_startup_progress"] = _on_startup_progress.bind(revision, auth_generation)
		if control_result != null and control_result.ok:
			connection_options["_world_control_grant"] = SdkDataResult.success(control_result.data.grant)
		var prepared: SdkDataResult = await _platform.game.prepare_connection(_session_id, connection_options)
		if _closed: return _retired_result()
		if revision != _world_control_revision: continue
		if _platform.auth.generation != auth_generation:
			return _relinquish_world_ownership(SdkDataResult.failure("AUTH_CANCELLED", "Identity changed during World entry", 409))
		# A reconnect can reserve its original line while the previous Visit's
		# save is still closing. That explicit rejection dispatched no grant.
		# Wait within the same real-time budget; never bypass the old writer.
		if not prepared.ok and prepared.error != null and (prepared.status_code == 409 or prepared.error.http_status == 409) \
				and (prepared.error.code == "WORLD_VISIT_CLOSING" or prepared.error.reason == "WORLD_VISIT_CLOSING") \
				and Time.get_ticks_msec() < entry_deadline:
			var delay := float(WORLD_ENTRY_RETRY_DELAYS[mini(entry_attempt, WORLD_ENTRY_RETRY_DELAYS.size() - 1)])
			entry_attempt += 1
			await _wait_entry_delay(delay, entry_deadline)
			continue
		_clear_initial_world_entry()
		return prepared
	return _retired_result()

func _accept_control_entry(result: SdkDataResult, release_id: String) -> SdkWorldResult:
	var world := WorldSnapshot.from_wire(result.data.world_snapshot)
	var grant: Dictionary = result.data.grant
	if world == null or grant.get("game_session_id") != "world:" + world.world_shard_id \
			or grant.get("game_id") != world.game_id or grant.get("release_id") != world.release_id \
			or grant.get("runtime_id") != world.runtime_id or grant.get("runtime_epoch") != world.runtime_epoch \
			or grant.get("user_id") != _platform.auth.principal.get("user_id") \
			or grant.get("client_instance_id") != _platform.auth.client_instance_id:
		return SdkWorldResult.failure("WORLD_RESPONSE_INVALID", "World and connection grant do not share the current owner", 502)
	if not _world_shard_id.is_empty() and world.world_shard_id != _world_shard_id:
		return SdkWorldResult.failure("WORLD_RESPONSE_INVALID", "World entry selected another instance", 502)
	var expected: int = int(_options.get("expected_runtime_epoch", 0))
	if expected > 0 and world.runtime_epoch != expected \
			and not (_options.get("wake_if_dormant", false) and world.runtime_epoch == expected + 1):
		return SdkWorldResult.failure("WORLD_GENERATION_CHANGED", "The selected server instance changed", 409)
	return _platform.world._accept_world_control_entry(result, _platform.sdk_config.game_id, release_id)

func _arm_entry_delay_timer(wait: _BoundedLeaveWait, target_msec: int) -> void:
	wait.clear_timer()
	if wait.settled or _closed or wait != _entry_delay_wait or not is_inside_tree():
		wait.settle()
		return
	var remaining := target_msec - Time.get_ticks_msec()
	if remaining <= 0:
		wait.settle()
		return
	var tree := get_tree()
	if tree == null:
		wait.settle()
		return
	var callback := _on_entry_delay_timer.bind(wait, target_msec)
	var timer := tree.create_timer(maxf(float(remaining) / 1000.0, 0.001), true, false, true)
	wait.timer = timer
	wait.on_timeout = callback
	timer.timeout.connect(callback, CONNECT_ONE_SHOT)

func _on_entry_delay_timer(wait: _BoundedLeaveWait, target_msec: int) -> void:
	wait.clear_timer()
	if wait.settled or _closed or wait != _entry_delay_wait or not is_inside_tree():
		wait.settle()
		return
	# SceneTreeTimer can debit unscaled process_step from a preceding OS pause.
	# Re-arm against the same monotonic target instead of waking early.
	if Time.get_ticks_msec() < target_msec:
		_arm_entry_delay_timer(wait, target_msec)
		return
	wait.settle()

func _settle_entry_delay_wait() -> void:
	if _entry_delay_wait == null:
		return
	var wait := _entry_delay_wait
	_entry_delay_wait = null
	wait.settle()

func _wait_entry_delay(delay_seconds: float, deadline_msec: int) -> void:
	var target := mini(deadline_msec, Time.get_ticks_msec() + maxi(1, int(round(delay_seconds * 1000.0))))
	if _closed or not is_inside_tree() or get_tree() == null or Time.get_ticks_msec() >= target:
		return
	_settle_entry_delay_wait()
	var wait := _BoundedLeaveWait.new()
	_entry_delay_wait = wait
	_arm_entry_delay_timer(wait, target)
	if not wait.settled:
		await wait.finished
	wait.clear_timer()
	if _entry_delay_wait == wait:
		_entry_delay_wait = null

func _world_entry_retry_delay(result: SdkWorldResult, attempt: int, remaining_ms: int) -> float:
	var delay := float(WORLD_ENTRY_RETRY_DELAYS[mini(attempt, WORLD_ENTRY_RETRY_DELAYS.size() - 1)])
	# Only an authoritative, already-starting saved successor opts into faster
	# polling. Network failures, occupied Worlds and unknown saves keep backoff.
	if result.error != null and result.error.code == "RUNTIME_NOT_READY" and result.status_code == 409:
		var context: Variant = result.error.details.get("context", {})
		if context is Dictionary and context.get("action") == "refresh_after_world_update" and context.get("update_state") == "STARTING":
			var hint := str(context.get("retry_after_ms", ""))
			if hint.is_valid_int(): delay = clampf(float(hint.to_int()) / 1000.0, 0.25, 1.0)
	return minf(delay, float(maxi(0, remaining_ms)) / 1000.0)

func _previous_visit_conflict(result: SdkDataResult, key: String) -> bool:
	if result == null or result.status_code != 409 or result.error == null: return false
	var details := result.error.details
	var context: Variant = details.get("context")
	return result.error.code in ["WORLD_VISIT_CLOSING", "JOIN_ATTEMPT_IN_PROGRESS"] \
		and context is Dictionary and context.get("reason") == result.error.code \
		and details.get("outcome") == "REJECTED" and details.get("command_id") == key

static func _is_terminal_transport_close(result: Variant) -> bool:
	return result != null and not result.ok and result.status_code == 400 \
		and result.error != null and result.error.code == "WEBSOCKET_CLOSED"

func _world_entry_retryable(result: SdkWorldResult) -> bool:
	if result == null or result.error == null:
		return false
	var code := str(result.error.code)
	var reason := str(result.error.reason)
	# An explicitly selected epoch is a user choice. Once fenced, silently
	# switching to another runtime would violate that selection contract.
	if _options.has("expected_runtime_epoch") and code == "RUNTIME_FENCED":
		return false
	return (code in ["RUNTIME_FENCED", "RUNTIME_NOT_READY", "NODE_DRAINING", "INTERNAL_UNAVAILABLE", "MULTIPLAYER_REQUEST_TIMEOUT", "WORLD_ENTRY_BUSY"]
		or reason in ["RUNTIME_FENCED", "RUNTIME_NOT_READY", "NODE_DRAINING"]
		or (result.status_code in [502, 503, 504] and code in ["INTERNAL_UNAVAILABLE", "MULTIPLAYER_REQUEST_TIMEOUT"]))

func _on_startup_progress(attempt: int, max_attempts: int, reason: String, revision: int, auth_generation: int) -> void:
	if _closed or revision != _world_control_revision or _platform.auth.generation != auth_generation: return
	startup_retrying.emit(attempt, max_attempts, reason)

## Retirement never claims that an in-flight World enter was undone remotely.
## An assigned session has no World membership to leave; disconnect retires its
## server admission through the existing authoritative runtime.
func leave_session() -> SdkDataResult:
	if _leave_started:
		if _leave_result == null:
			await _leave_finished
		return _leave_result.copy()
	_leave_started = true
	# A peer failure may be retiring this same entry. Its callback can request
	# leave before the original membership and terminal socket are recorded.
	if _retiring:
		await _retirement_finished
		if _leave_result != null: return _leave_result.copy()
	if _world_owned and not is_instance_valid(_platform):
		_retire(_cancelled())
		return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "Platform was removed before World departure could be confirmed", 409))
	if _world_owned and is_instance_valid(_platform):
		var owner: WeakRef = _owners.get(_platform_id)
		var replaced: bool = owner != null and owner.get_ref() != null and owner.get_ref() != self
		if replaced or (_closed and (_world_generation != _platform.world.context_generation() or not _retirement_current(_retirement_scope)
				or (_retirement_scope.terminal_control != null and _platform._terminal_world_control() != _retirement_scope.terminal_control))):
			return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "Another lifecycle owns the World scope; this departure cannot be confirmed", 409))
		# Keep ownership until the asynchronous departure completes, including a
		# departure requested after local cancellation but before another entry.
		_owners[_platform_id] = weakref(self)
		_owns_scope = true
		# An earlier listener can request leave before our own state listener.
		if not _closed and _platform is Lifecycle and _platform.lifecycle_state == "world_control_unavailable":
			_capture_terminal_control()
	# Retire entry callbacks and freeze its World/connection scope before any
	# wait. Only this detached peer remains alive for normal transport closure.
	var departing_peer := _peer_session
	_departing_peer = departing_peer
	_peer_session = null
	_abandon_reentry()
	_retire(_cancelled())
	if _leave_result != null: return _leave_result.copy()
	var result := SdkDataResult.success({"status": "left"})
	if is_instance_valid(departing_peer):
		result = await departing_peer.leave(func() -> bool: return _retirement_current(_retirement_scope))
		if _departing_peer == departing_peer: _departing_peer = null
		if is_instance_valid(departing_peer):
			if departing_peer.get_parent() == self: remove_child(departing_peer)
			departing_peer.queue_free()
	if _leave_result != null: return _leave_result.copy()
	if _world_owned and is_instance_valid(_platform):
		if not _retirement_current(_retirement_scope):
			return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "World ownership changed during cancellation; no departure was sent", 409))
		var world_result: SdkDataResult
		var terminal := _retirement_scope.terminal_control
		if terminal == null:
			var post_retire := _adoptable_post_retire_control(_retirement_scope)
			if post_retire != null:
				_retirement_scope.terminal_control = post_retire
				terminal = post_retire
		if terminal != null:
			if terminal.cleaning_up:
				await terminal.cleanup_finished
				if _leave_result != null: return _leave_result.copy()
			# A retained provider can start a new handshake even after cleanup
			# has returned. Check the original socket before acquiring our own.
			var provider := _retirement_scope.provider
			if not _retirement_current(_retirement_scope) or not _terminal_leave_current() \
					or not is_instance_valid(provider) or not provider.has_method("connect_socket") \
					or not _platform._control_socket_current(terminal):
				return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "World control is unavailable for departure", 409))
			if provider.has_method("_departure_socket_guard"):
				_departure_socket = provider._departure_socket_guard()
			var connect_step := _AsyncStep.new()
			_run_connect_socket(connect_step, provider)
			var connected: SdkDataResult = await _await_leave_step(connect_step)
			if _leave_result != null: return _leave_result.copy()
			if not _retirement_current(_retirement_scope) or not _terminal_leave_owned():
				return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "World ownership changed while reconnecting for departure", 409))
			if not connected.ok: return _finish_leave(connected)
			if not _terminal_leave_current():
				return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "Departure connection was replaced", 409))
			var terminal_leave_step := _AsyncStep.new()
			_run_world_leave(terminal_leave_step, _retirement_scope.world, _terminal_leave_current)
			world_result = await _await_leave_step(terminal_leave_step)
		else:
			if _retirement_scope.world._current_snapshot_id() != _retirement_scope.snapshot_id:
				return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "World snapshot changed; no departure was sent", 409))
			if _retirement_scope.snapshot_id == 0:
				var socket_changed: bool = not _retirement_socket_current(_retirement_scope) \
					or (_platform is Lifecycle and _platform.lifecycle_state == "world_control_unavailable")
				if socket_changed:
					# Avoid emitting global world.left() onto a provider whose
					# control socket was retired or taken over; finish locally.
					world_result = SdkDataResult.success({"status": "skipped", "reason": "not_entered"})
				else:
					var zero_leave_step := _AsyncStep.new()
					var zero_current := func() -> bool:
						return _leave_result == null and _owns_scope and _retirement_owner_current(_retirement_scope) \
							and _retirement_scope.world._current_snapshot_id() == 0
					_run_world_leave(zero_leave_step, _retirement_scope.world, zero_current)
					world_result = await _await_leave_step(zero_leave_step)
			else:
				if _platform is Lifecycle and _platform.lifecycle_state == "world_control_unavailable":
					return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "World control is unavailable for departure", 409))
				if not _retirement_socket_current(_retirement_scope):
					return _finish_leave(SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "World control connection changed; no departure was sent", 409))
				var snapshot_id: int = _retirement_scope.snapshot_id
				var leave_current := func() -> bool:
					return _leave_result == null and _owns_scope and _retirement_owner_current(_retirement_scope) \
						and _retirement_scope.world._current_snapshot_id() == snapshot_id \
						and _retirement_socket_current(_retirement_scope) \
						and not (_platform is Lifecycle and _platform.lifecycle_state == "world_control_unavailable")
				var live_leave_step := _AsyncStep.new()
				_run_world_leave(live_leave_step, _retirement_scope.world, leave_current)
				world_result = await _await_leave_step(live_leave_step)
		if _leave_result != null: return _leave_result.copy()
		# A skipped local World scope is not an authoritative acknowledgement
		# and cannot turn an unconfirmed transport departure into success.
		var skipped: bool = world_result.ok and world_result.data.get("status") == "skipped"
		if not skipped or result.ok: result = world_result
		if world_result.ok and _world_enter_pending:
			result = SdkDataResult.failure("WORLD_LEAVE_UNCONFIRMED", "Local entry stopped; pending backend enter has no confirmed departure", 409)
	return _finish_leave(result)

class _AsyncStep extends RefCounted:
	signal finished
	var done := false
	var result: SdkDataResult
	func complete(value: SdkDataResult = null) -> void:
		if done:
			return
		done = true
		result = value
		finished.emit()

static func _run_connect_socket(step: _AsyncStep, provider: Object) -> void:
	var connected: SdkDataResult = await provider.connect_socket()
	step.complete(connected)

static func _run_world_leave(step: _AsyncStep, world: PlatformWorldService, leave_current: Callable) -> void:
	var res: SdkDataResult
	if world.has_method("_leave_guarded"):
		res = await world._leave_guarded(leave_current)
	else:
		res = await world.leave()
	step.complete(res)

func _await_leave_step(step: _AsyncStep) -> SdkDataResult:
	if not step.done and _leave_result == null:
		_leave_finished.connect(step.complete, CONNECT_ONE_SHOT)
		await step.finished
		if _leave_finished.is_connected(step.complete):
			_leave_finished.disconnect(step.complete)
	return step.result

class _BoundedLeaveWait extends RefCounted:
	signal finished
	var settled := false
	var timer: SceneTreeTimer
	var on_timeout: Callable
	func clear_timer() -> void:
		if timer != null and on_timeout.is_valid() and timer.timeout.is_connected(on_timeout):
			timer.timeout.disconnect(on_timeout)
		timer = null
		on_timeout = Callable()
	func settle(_result: Variant = null) -> void:
		if settled:
			return
		settled = true
		clear_timer()
		finished.emit()

func _retirement_socket_current(scope: RetirementScope) -> bool:
	if scope == null or scope.socket_id == 0:
		return true
	if not is_instance_valid(scope.provider) or not scope.provider.has_method("_world_transfer_realtime"):
		return false
	var socket: RefCounted = scope.provider._world_transfer_realtime()
	return socket != null and socket.get_instance_id() == scope.socket_id and socket.generation == scope.socket_generation

func _adoptable_post_retire_control(scope: RetirementScope) -> Lifecycle.WorldControlRecoveryOwner:
	if scope == null or scope.terminal_control != null or scope.snapshot_id == 0 or not (_platform is Lifecycle):
		return null
	var post_retire: Lifecycle.WorldControlRecoveryOwner = _platform._terminal_world_control()
	if post_retire == null or post_retire.world_generation != scope.world_generation \
			or post_retire.failed_auth_generation != scope.auth_generation \
			or post_retire.provider_generation != scope.provider_generation \
			or post_retire.lifecycle_generation != scope.lifecycle_generation \
			or post_retire.failed_snapshot_id != scope.snapshot_id \
			or not _platform._control_socket_current(post_retire):
		return null
	if scope.socket_id == 0:
		return post_retire if post_retire.source_socket_id == 0 and post_retire.socket_id == 0 else null
	if not scope.socket_connected or post_retire.source_socket_id != scope.socket_id \
			or post_retire.socket_id != scope.socket_id:
		return null
	var expected_source_gen: int = scope.socket_generation if post_retire.source_socket_connected else scope.socket_generation + 1
	var expected_socket_gen: int = post_retire.source_socket_generation + int(post_retire.socket_closed)
	if post_retire.source_socket_generation != expected_source_gen \
			or post_retire.socket_generation != expected_socket_gen:
		return null
	return post_retire

func _needs_reenter_leave() -> bool:
	if _leave_started:
		return _leave_result == null
	if not _world_owned or not _connection_owned or not is_instance_valid(_platform):
		return false
	var world_service: Variant = _platform.get("world")
	if world_service == null or world_service.current_snapshot == null:
		return false
	if _session_id != "world:" + world_service._current_shard_id():
		return false
	var owner: WeakRef = _owners.get(_platform_id)
	if owner != null and owner.get_ref() != null and owner.get_ref() != self:
		return false
	if _closed:
		if _retirement_scope == null or _world_generation != world_service.context_generation() \
				or not _retirement_current(_retirement_scope):
			return false
		if _retirement_scope.snapshot_id == 0 or _retirement_scope.snapshot_id != world_service._current_snapshot_id():
			return false
		if _retirement_scope.terminal_control != null:
			if not (_platform is Lifecycle) or _platform._terminal_world_control() != _retirement_scope.terminal_control \
					or not _platform._control_socket_current(_retirement_scope.terminal_control):
				return false
		elif _adoptable_post_retire_control(_retirement_scope) == null:
			if (_platform is Lifecycle and _platform.lifecycle_state == "world_control_unavailable") \
					or not _retirement_socket_current(_retirement_scope):
				return false
	return true

func _arm_bounded_leave_timer(wait: _BoundedLeaveWait, deadline_msec: int) -> void:
	wait.clear_timer()
	if wait.settled or _leave_result != null:
		return
	var remaining := deadline_msec - Time.get_ticks_msec()
	if remaining <= 0:
		wait.settle()
		return
	var tree := get_tree()
	if tree == null:
		wait.settle()
		return
	var callback := _on_bounded_leave_timer.bind(wait, deadline_msec)
	var timer := tree.create_timer(maxf(float(remaining) / 1000.0, 0.001), true, false, true)
	wait.timer = timer
	wait.on_timeout = callback
	timer.timeout.connect(callback, CONNECT_ONE_SHOT)

func _on_bounded_leave_timer(wait: _BoundedLeaveWait, deadline_msec: int) -> void:
	wait.clear_timer()
	if wait.settled or _leave_result != null:
		return
	if Time.get_ticks_msec() < deadline_msec:
		_arm_bounded_leave_timer(wait, deadline_msec)
		return
	wait.settle()

func _start_reenter_leave() -> void:
	if not _leave_started:
		await leave_session()

## Best-effort bounded World departure before an explicit ConnectionNotice
## scene reload. Reuses leave_session() scope/socket guards and cancels only if
## the caller still owns re-entry when the monotonic budget expires.
func _leave_before_reenter(should_cancel: Callable = Callable(), timeout_msec: int = -1) -> SdkDataResult:
	if _leave_started:
		if _leave_result != null:
			return _leave_result.copy()
	elif not _needs_reenter_leave():
		return SdkDataResult.success({"status": "skipped"})
	if not is_inside_tree() or get_tree() == null:
		return _leave_result.copy() if _leave_result != null else _cancelled()
	var budget := timeout_msec if timeout_msec > 0 else _reenter_leave_timeout_msec
	var wait := _BoundedLeaveWait.new()
	_leave_finished.connect(wait.settle, CONNECT_ONE_SHOT)
	tree_exited.connect(wait.settle, CONNECT_ONE_SHOT)
	_arm_bounded_leave_timer(wait, Time.get_ticks_msec() + maxi(budget, 1))
	_start_reenter_leave()
	if not wait.settled and _leave_result == null:
		await wait.finished
	wait.clear_timer()
	if _leave_finished.is_connected(wait.settle):
		_leave_finished.disconnect(wait.settle)
	if tree_exited.is_connected(wait.settle):
		tree_exited.disconnect(wait.settle)
	if _leave_result != null:
		return _leave_result.copy()
	if should_cancel.is_null() or (should_cancel.is_valid() and should_cancel.call()):
		cancel()
	return _leave_result.copy() if _leave_result != null else _cancelled()

# The live control socket can still deliver a leave after the game link stalls.
# Never reconnect or replay this shard-scoped request across a new admission.
func _leave_after_simulation_failure() -> void:
	if _closed or _leave_started: return
	var owner: WeakRef = _owners.get(_platform_id)
	if not _world_owned or not _connection_owned or not _owns_scope or not is_instance_valid(_platform) \
			or _world_enter_pending or not _transfer_id.is_empty() or not _transfer_arrival_confirmed or _room_recovery_pending:
		cancel()
		return
	if owner == null or owner.get_ref() != self or _bound_net_session != _platform.net_session \
			or _started_key.is_empty() or _started_key != _connection_key or _started_key != _platform.game.current_connection_key() \
			or _world_entry_auth_generation != _platform.auth.generation \
			or _world_generation != _platform.world.context_generation() \
			or _session_id != "world:" + _platform.world._current_shard_id():
		# Never adopt the replacement game or World as our cancellation scope.
		_retirement_scope = _capture_retirement_scope()
		_retirement_scope.valid = false
		cancel()
		return
	if not _simulation_control_ready():
		cancel()
		return
	# Share the receipt with an explicit leave from on_failed. Retire locally
	# first, then recheck ownership after synchronous peer teardown callbacks.
	_leave_started = true
	var snapshot: int = _platform.world._current_snapshot_id()
	_departure_socket = _platform.online.provider._departure_socket_guard()
	_retire(_cancelled())
	if _leave_result != null: return
	var current := _simulation_leave_current.bind(snapshot)
	if not _retirement_current(_retirement_scope) or not current.call():
		_finish_leave(_cancelled())
		return
	var sim_step := _AsyncStep.new()
	_run_world_leave(sim_step, _retirement_scope.world, current)
	var result: SdkDataResult = await _await_leave_step(sim_step)
	if _leave_result != null: return
	_finish_leave(result)

func _simulation_leave_current(snapshot: int) -> bool:
	return _leave_result == null and _owns_scope and _retirement_owner_current(_retirement_scope) \
		and _retirement_scope.world._current_snapshot_id() == snapshot \
		and _departure_socket.is_valid() and _departure_socket.call(false) \
		and _simulation_control_ready()

func _simulation_control_ready() -> bool:
	if not _platform is Lifecycle or _platform._client_replaced or _platform._shutdown_started: return false
	var provider := _platform.online.provider as MultiplayerOnlineProvider
	if provider == null or not provider._connected: return false
	var control := provider._world_transfer_realtime()
	var auth = _platform.auth
	return not control.mutations_paused and control.terminal_control_error == null \
		and provider.control_identity_matches(auth.principal.get("user_id", ""), auth.client_instance_id, auth.realtime_session_id)

## Stop local callbacks and owned resources. Membership departure is explicit.
func cancel() -> void:
	if not _host_exit_retiring: _abandon_reentry()
	_retire(_cancelled())
	if _leave_started and _leave_result == null:
		var departing_peer := _departing_peer
		_departing_peer = null
		# Fix the cancellation receipt before closing can resume a leave waiter.
		_finish_leave(_cancelled())
		if is_instance_valid(departing_peer):
			departing_peer.close("session_entry_closed", func() -> bool: return _retirement_current(_retirement_scope))
			departing_peer.queue_free()

func _capture_retirement_scope() -> RetirementScope:
	if not is_instance_valid(_platform): return null
	var scope := RetirementScope.new()
	scope.lifecycle_generation = _platform._generation
	scope.auth = _platform.auth
	scope.auth_generation = scope.auth.generation
	scope.online = _platform.online
	scope.provider = scope.online.provider
	scope.provider_generation = scope.online._provider_generation
	scope.world = _platform.world
	scope.world_generation = scope.world.context_generation()
	scope.snapshot_id = scope.world._current_snapshot_id()
	if is_instance_valid(scope.provider) and scope.provider.has_method("_world_transfer_realtime"):
		var socket: RefCounted = scope.provider._world_transfer_realtime()
		if socket != null:
			scope.socket_id = socket.get_instance_id()
			scope.socket_generation = socket.generation
			scope.socket_connected = socket.has_method("is_connected_to_service") and bool(socket.is_connected_to_service())
	scope.game = _platform.game
	scope.game_generation = scope.game.lifecycle_generation
	scope.net_session = _platform.net_session
	if _world_owned and not _world_enter_pending and _world_generation >= 0 and _world_generation != scope.world_generation:
		scope.valid = false
	return scope

func _terminal_leave_current() -> bool:
	return _leave_result == null and _terminal_leave_owned() \
		and (_departure_socket.is_null() or (_departure_socket.is_valid() and _departure_socket.call(false)))

func _terminal_leave_owned() -> bool:
	var owner: WeakRef = _owners.get(_platform_id)
	return _owns_scope and owner != null and owner.get_ref() == self and _retirement_owner_current(_retirement_scope) \
		and not _platform._initializing and _platform._initialized == null \
		and _retirement_scope.terminal_control != null and _platform._terminal_world_control() == _retirement_scope.terminal_control

func _retirement_current(scope: RetirementScope, own_connection_cancellations := 0) -> bool:
	if not _retirement_owner_current(scope, own_connection_cancellations): return false
	if scope.world.context_generation() != scope.world_generation: scope.valid = false
	return scope.valid

func _retirement_owner_current(scope: RetirementScope, own_connection_cancellations := 0) -> bool:
	if scope == null or not scope.valid: return false
	var owner: WeakRef = _owners.get(_platform_id)
	var current: bool = is_instance_valid(_platform) and (owner == null or owner.get_ref() == null or owner.get_ref() == self) \
		and _platform._generation == scope.lifecycle_generation and _platform.auth == scope.auth \
		and scope.auth.generation == scope.auth_generation and _platform.online == scope.online \
		and scope.online.provider == scope.provider and scope.online._provider_generation == scope.provider_generation \
		and _platform.world == scope.world \
		and _platform.game == scope.game and scope.game.lifecycle_generation == scope.game_generation + own_connection_cancellations \
		and _platform.net_session == scope.net_session
	if not current: scope.valid = false
	return current

func _retire(result: SdkDataResult) -> void:
	if _closed:
		return
	_pending_reentry_cancel = Callable()
	if _retirement_scope == null:
		_retirement_scope = _capture_retirement_scope()
	# Capture the original pause and membership before peer teardown unbinds
	# lifecycle notifications. Explicit leave already owns its own result.
	var interrupted: Lifecycle.WorldControlRecoveryOwner
	if not _host_exit_retiring and _world_owned and _owns_scope and not _leave_started and _retirement_current(_retirement_scope) and _platform is Lifecycle:
		interrupted = _platform._take_interrupted_world_control()
	_closed = true
	_retiring = true
	if is_instance_valid(_platform) and _platform is Lifecycle:
		_platform._retire_session_options(_initialization_current)
	_initialization_current = Callable()
	_release_transfer_control(false, not _host_exit_retiring and _retirement_current(_retirement_scope))
	_clear_initial_world_entry()
	_room_recovery_pending = false
	_room_recovery_until = 0
	_last_arrival_transfer_id = ""
	_unbind_initialization()
	_unbind_platform()
	if is_instance_valid(_peer_session):
		_peer_session.close("session_entry_closed", func() -> bool: return _retirement_current(_retirement_scope))
		remove_child(_peer_session)
		_peer_session.queue_free()
	_peer_session = null
	if not _host_exit_retiring and _owns_scope and _retirement_current(_retirement_scope):
		if _connection_owned:
			if _retirement_scope.game is PlatformGameAdapter:
				_retirement_scope.game._cancel_connection_guarded(func() -> bool: return _retirement_current(_retirement_scope, 1))
			else:
				_retirement_scope.game.cancel_connection()
			if _retirement_current(_retirement_scope, 1): _retirement_scope.game_generation += 1
		if interrupted != null and _retirement_current(_retirement_scope) and not _platform._interrupted_control_current(interrupted):
			_retirement_scope.valid = false
		if _world_owned and _retirement_current(_retirement_scope):
			if _retirement_scope.terminal_control != null:
				_platform._retire_entry_world_reads(_retirement_scope.world_generation)
			else:
				_retirement_scope.world.cancel_pending()
			_retirement_scope.world_generation = _retirement_scope.world.context_generation()
			_world_generation = _retirement_scope.world_generation
			if interrupted != null and _retirement_current(_retirement_scope):
				# This entry is already unbound. Keep the confirmed terminal scope
				# directly so a later explicit leave can use only that membership.
				_retirement_scope.terminal_control = _platform._retire_interrupted_world_control(interrupted)
				if _retirement_scope.terminal_control == null: _retirement_scope.valid = false
	if not _retirement_current(_retirement_scope): _world_generation = -1
	if not _leave_started:
		_release_scope()
	if _entry_delay_wait != null:
		_entry_delay_wait.clear_timer()
	if _result == null:
		_finish(result)
	_initialization_observed.emit(result.copy())
	_retiring = false
	_retirement_finished.emit()
	_settle_entry_delay_wait()

func close() -> void:
	cancel()

func _initialized(result: SdkDataResult) -> void:
	if not _closed and _initialization_result == null:
		_initialization_result = result.copy()
		_initialization_observed.emit(result.copy())

func _unbind_initialization() -> void:
	if is_instance_valid(_platform) and _platform.initialization_finished.is_connected(_initialized):
		_platform.initialization_finished.disconnect(_initialized)

func _bind_platform() -> void:
	_last_entry_frame_msec = Time.get_ticks_msec()
	# Register before initialization can create HTTP deadline watchers. On the
	# first frame after a suspended WebView resumes, stale preparation must be
	# retired before those watchers can publish a terminal readiness timeout.
	get_tree().process_frame.connect(_observe_entry_frame)
	for signal_name: String in ["lifecycle_failed", "lifecycle_state_changed", "net_session_changed", "tree_exiting"]:
		if _platform.has_signal(signal_name):
			_platform.connect(signal_name, _platform_callback(signal_name))

func _unbind_platform() -> void:
	if is_inside_tree() and get_tree().process_frame.is_connected(_observe_entry_frame):
		get_tree().process_frame.disconnect(_observe_entry_frame)
	if is_instance_valid(_transfer_channel):
		for pair: Array in [["offered", _on_transfer_offered], ["entry_preparing", _on_transfer_entry_preparing], ["arrival_confirmed", _on_transfer_server_confirmed]]:
			if _transfer_channel.is_connected(pair[0], pair[1]): _transfer_channel.disconnect(pair[0], pair[1])
	if is_instance_valid(_platform):
		for signal_name: String in ["lifecycle_failed", "lifecycle_state_changed", "net_session_changed", "tree_exiting"]:
			var callback := _platform_callback(signal_name)
			if _platform.has_signal(signal_name) and _platform.is_connected(signal_name, callback):
				_platform.disconnect(signal_name, callback)
	if _bound_net_session != null and _bound_net_session.state_changed.is_connected(_on_connection_state_changed):
		_bound_net_session.state_changed.disconnect(_on_connection_state_changed)
	_bound_net_session = null

func _observe_entry_frame() -> void:
	var now := Time.get_ticks_msec()
	var gap := now - _last_entry_frame_msec
	_last_entry_frame_msec = now
	if not _connection_key.is_empty():
		_begin_initial_peer_resume(gap, now)
		return
	if gap < ENTRY_PROCESS_GAP_MSEC or _closed or not _world_owned or _world_enter_pending \
			or _world_control_pending or not _connection_key.is_empty() or not _transfer_id.is_empty() \
			or _world_control_revision >= MAX_WORLD_CONTROL_RECOVERIES \
			or _options.has("grant_timeout_seconds") or not is_instance_valid(_platform):
		return
	if _platform.auth.generation != _world_entry_auth_generation \
			or _platform.game.state != "waiting_runtime" or _platform.world.current_snapshot == null \
			or not _platform.has_method("_on_lobby_disconnected"):
		return
	# A frame gap establishes local suspension, not server failure. The existing
	# control owner revalidates identity and membership; the entry then re-enters
	# its frozen target through the same bounded recovery path as socket loss.
	_platform._on_control_diagnostic({"reason": "world_entry_process_resumed", "process_gap_ms": gap})
	if _closed or not is_instance_valid(_platform): return
	var online_owner: Variant = _platform.online
	var provider: Variant = online_owner.provider
	var lifecycle_generation: int = _platform._generation
	_platform._on_lobby_disconnected()
	# The control-loss fence above retires old preparation synchronously. Close
	# the suspended socket before its heartbeat can race the deferred recovery
	# worker and tear down a newly accepted control round.
	if not _closed and _world_control_pending and is_instance_valid(_platform) \
			and _platform._generation == lifecycle_generation and _platform.online == online_owner \
			and online_owner.provider == provider and is_instance_valid(provider) and provider.has_method("cancel_control_attempt"):
		provider.cancel_control_attempt()

## A suspended initial peer must discard stale negotiation messages before polling.
## Only an unadmitted World connection may renew its signaling capability once;
## the original grant, ticket, target, auth owner and startup deadline remain fixed.
func _begin_initial_peer_resume(gap: int, now: int, retired_peer: Node = null) -> void:
	if gap < ENTRY_PROCESS_GAP_MSEC or _closed or not _world_owned or _initial_peer_resume_pending \
			or _initial_peer_resume_count >= 1 or _connection_key.is_empty() or not _started_key.is_empty() \
			or not _transfer_id.is_empty() or _options.has("grant_timeout_seconds") or not is_instance_valid(_platform): return
	if _platform.auth.generation != _world_entry_auth_generation or _bound_net_session != _platform.net_session \
			or _connection_key != _platform.game.current_connection_key() or not is_instance_valid(_peer_session) \
			or _peer_session._admission_started \
			or (_peer_session.current_transport_state() != "connecting" and retired_peer != _peer_session): return
	var grant: SdkDataResult = _platform.game.connection_result
	if grant == null or not grant.ok or not _platform.connection._grant_uses_webrtc(grant): return
	_initial_peer_resume_pending = true
	_initial_peer_resume_count += 1
	_initial_peer_resume_deadline = now + WORLD_CONTROL_RECOVERY_MSEC
	var peer: Node = _peer_session
	var key := _connection_key
	var generation: int = _platform._generation
	var auth_generation: int = _platform.auth.generation
	transport_state_changed.emit("restarting_initial_transport")
	if not _initial_peer_resume_current(peer, key, generation, auth_generation): return
	peer.close("processing_resumed")
	if not _initial_peer_resume_current(peer, key, generation, auth_generation): return
	_platform._on_control_diagnostic({"reason":"initial_peer_process_resumed", "process_gap_ms":gap})
	_renew_initial_peer.call_deferred(peer, key, generation, auth_generation, grant.copy())

func _initial_peer_resume_current(peer: Node, key: String, generation: int, auth_generation: int) -> bool:
	return not _closed and _initial_peer_resume_pending and is_instance_valid(_platform) \
		and _platform._generation == generation and _platform.auth.generation == auth_generation \
		and _peer_session == peer and is_instance_valid(peer) and _bound_net_session == _platform.net_session \
		and _connection_key == key and key == _platform.game.current_connection_key()

func _renew_initial_peer(peer: Node, key: String, generation: int, auth_generation: int, grant: SdkDataResult) -> void:
	if not _initial_peer_resume_current(peer, key, generation, auth_generation): return
	var capability: SdkDataResult = await _platform.connection.create_signaling_capability(_session_id,
		str(grant.data.get("connection_attempt_id", "")), str(grant.data.get("connection_grant_id", "")))
	if not _initial_peer_resume_current(peer, key, generation, auth_generation): return
	if Time.get_ticks_msec() >= _initial_peer_resume_deadline:
		_initial_peer_resume_pending = false
		_on_failed(SdkDataResult.failure("RECOVERY_DEADLINE_MISSED", "Initial peer recovery budget expired", 504))
		return
	var prepared: SdkDataResult = _platform.connection._merge_signaling_capability(grant, capability.data) if capability.ok else capability
	if not prepared.ok:
		_initial_peer_resume_pending = false
		_on_failed(prepared)
		return
	var options := _options.duplicate(true)
	options["require_peer_installed"] = true
	var connected: SdkDataResult = peer.connect_grant(_platform, prepared, options)
	if not _initial_peer_resume_current(peer, key, generation, auth_generation): return
	_initial_peer_resume_pending = false
	if not connected.ok: _on_failed(connected)
	else: transport_state_changed.emit("connecting")

func _platform_callback(signal_name: String) -> Callable:
	if signal_name == "lifecycle_failed": return _on_failed
	if signal_name == "net_session_changed": return _on_net_session_changed
	if signal_name == "tree_exiting": return _on_platform_exiting
	return _on_connection_state_changed

func _on_platform_exiting() -> void:
	_rejoin_history.erase(_platform_id)
	_on_failed(SdkDataResult.failure("PLATFORM_UNAVAILABLE", "Platform was removed during the session lifecycle", 503))

func _capture_terminal_control() -> void:
	if _retirement_scope != null: return
	var failed: Lifecycle.WorldControlRecoveryOwner = _platform._world_control_failed_scope
	var owner: WeakRef = _owners.get(_platform_id)
	if failed != null and owner != null and owner.get_ref() == self \
			and failed.cancelled_world_generation == _world_generation \
			and failed.world_generation == _platform.world.context_generation():
		# Capture before closing the socket can synchronously replace the
		# account, provider or World. Never adopt those replacements on retire.
		_world_generation = failed.world_generation
		_retirement_scope = _capture_retirement_scope()
		_retirement_scope.terminal_control = failed
		failed.superseded.connect(_on_world_control_superseded, CONNECT_ONE_SHOT)

func _on_connection_state_changed(state: String) -> void:
	if not _transfer_id.is_empty() or _transfer_replacing: return
	if not _closed and _owns_scope and _world_owned and state in ["reconnecting_world_control", "world_control_ready", "world_control_degraded"]:
		_world_control_recovery_changed.emit(state == "reconnecting_world_control")
	if state == "world_control_unavailable" and not _closed and _owns_scope and _world_owned and _platform is Lifecycle:
		_capture_terminal_control()
	if not _closed and _world_owned and _connection_key.is_empty():
		if state == "recovering_lobby_control":
			_world_control_revision += 1
			_world_control_pending = true
			_world_control_deadline = Time.get_ticks_msec() + WORLD_CONTROL_RECOVERY_MSEC
			var world_gen_before: int = _platform.world.context_generation()
			_platform.world.cancel_pending()
			var world_gen_after: int = _platform.world.context_generation()
			_world_control_world_gen_delta += world_gen_after - world_gen_before
			if _world_generation == world_gen_before:
				_world_generation = world_gen_after
			if _connection_owned: _platform.game._retire_world_entry_connection(_session_id)
		elif state == "lobby_control_ready":
			_world_control_pending = false
	if not _closed and not _connection_key.is_empty() and _connection_key != _platform.game.current_connection_key():
		_on_failed(SdkDataResult.failure("CONNECTION_CANCELLED", "The platform retired this session connection", 409))

func _on_world_control_superseded() -> void:
	if _closed: return
	_retirement_scope.valid = false
	_on_failed(_cancelled())

func _on_net_session_changed(_session: RefCounted) -> void:
	if not _transfer_id.is_empty() or _transfer_replacing: return
	if not _closed and not _connection_key.is_empty():
		_on_failed(SdkDataResult.failure("CONNECTION_CANCELLED", "The platform connection owner was replaced", 409))

## Initial entry and transfer replacement share the same lifecycle wiring.
func _create_peer_session() -> void:
	_peer_session = PeerSession.new()
	_peer_session.peer_installed.connect(_on_peer_installed)
	_peer_session.connected.connect(_on_connected)
	_peer_session.failed.connect(_on_peer_failed.bind(_peer_session))
	_peer_session.connection_diagnostic.connect(_platform._on_control_diagnostic)
	add_child(_peer_session)

func _on_peer_failed(result: SdkDataResult, source_peer: Node) -> void:
	if _closed or source_peer != _peer_session:
		return
	# Suspension can begin after this frame's observer has already run. A local
	# negotiation timeout may therefore arrive before the next process_frame.
	# The captured peer has already retired itself; catch up the same bounded
	# recovery before publishing that stale failure to the gameplay session.
	if result.error != null and result.error.code in ["MULTIPLAYER_REQUEST_TIMEOUT", "RTC_ATTACH_TIMEOUT", "WEBRTC_CONNECT_TIMEOUT", "PEER_NEGOTIATION_TIMEOUT", "NEGOTIATION_STALE"]:
		var now := Time.get_ticks_msec()
		var previous_count := _initial_peer_resume_count
		_begin_initial_peer_resume(now - _last_entry_frame_msec, now, source_peer)
		if _initial_peer_resume_count > previous_count:
			return
	_on_failed(result)

func _on_peer_installed(peer: MultiplayerPeer) -> void:
	if not _closed and _connection_key == _platform.game.current_connection_key():
		multiplayer_peer_installed.emit(peer)

func _on_connected(_result: SdkDataResult) -> void:
	if _closed or _connection_key.is_empty() or _connection_key == _started_key or _connection_key != _platform.game.current_connection_key():
		return
	_started_key = _connection_key
	transport_state_changed.emit("connected")
	if _closed: return
	game_started.emit(AgentContract.context(_platform.game.connection_result.data,
		str(_platform.sdk_config.game_id), str(_platform.game.player_id), ""))

func _on_failed(result: SdkDataResult) -> SdkDataResult:
	if _closed:
		return _cancelled()
	# Ownership terminals must preempt transfer/recovery failure deduplication.
	# Client takeover can retire lifecycle ownership without changing auth.
	if result.error != null and (result.error.code in ["CLIENT_REPLACED", "AUTH_REQUIRED", "SESSION_BINDING_MISMATCH"] or result.error._requires_client_relaunch()):
		var terminal := result.copy()
		_retire(terminal)
		failed.emit(terminal.copy())
		return terminal
	if not _transfer_id.is_empty() and is_instance_valid(_platform) and _platform.auth.generation == _transfer_auth_generation:
		_request_transfer_cancel.call_deferred()
		return result.copy()
	if _room_recovery_pending: return result.copy()
	if not _last_arrival_transfer_id.is_empty() and _room_recovery_identity_current():
		_room_recovery_pending = true
		if _room_recovery_until == 0: _room_recovery_until = Time.get_ticks_msec() + ROOM_RECOVERY_WINDOW_MSEC
		_run_room_recovery.call_deferred(result.copy())
		return result.copy()
	var failure := result.copy()
	# Keep the result absent during cleanup: even new repeated callers from a
	# teardown callback must await retirement before they observe the failure.
	_retire(failure)
	# An explicit leave from teardown now owns completion. A stale peer
	# failure would cancel the operation while its receipt is pending.
	if not _leave_started: failed.emit(failure.copy())
	return failure

func _finish(result: SdkDataResult) -> SdkDataResult:
	if _result == null:
		_result = result.copy()
		_start_finished.emit(result.copy())
	return _result.copy()

func _finish_leave(result: SdkDataResult) -> SdkDataResult:
	if _leave_result != null: return _leave_result.copy()
	_leave_result = result.copy()
	# Closing can synchronously wake the pending command. Fix the receipt first.
	if not result.ok and _departure_socket.is_valid() and _terminal_leave_owned():
		_departure_socket.call(true)
	_departure_socket = Callable()
	_release_scope()
	_leave_finished.emit(result.copy())
	return result.copy()

func _release_scope() -> void:
	if _owns_scope:
		var owner: WeakRef = _owners.get(_platform_id)
		if owner != null and owner.get_ref() == self:
			_owners.erase(_platform_id)
	_owns_scope = false

func _cancelled() -> SdkDataResult:
	return SdkDataResult.failure("SESSION_ENTRY_CANCELLED", "Session entry was cancelled", 409)

func world_arrival_confirmed() -> bool:
	return _transfer_arrival_confirmed

## GameSession calls this only after the current local scene/entity exists.
func confirm_world_scene_ready() -> void:
	if _closed or _transfer_arrival_confirmed or _transfer_id.is_empty(): return
	_transfer_scene_ready = true
	_send_transfer_scene_ready()
	_try_confirm_transfer_arrival()

func _send_transfer_scene_ready() -> void:
	if _transfer_scene_ready and not _transfer_visit_id.is_empty() and is_instance_valid(_transfer_channel) and is_instance_valid(_peer_session) and _connection_key == _platform.game.current_connection_key():
		_transfer_channel.confirm_scene(_transfer_id, _transfer_visit_id)

func _on_transfer_entry_preparing(transfer_id: String, visit_id: String) -> void:
	if _closed or transfer_id != _transfer_id or _transfer_role.is_empty() or _connection_key != _platform.game.current_connection_key(): return
	if not _transfer_visit_id.is_empty() and _transfer_visit_id != visit_id: return
	_transfer_visit_id = visit_id
	_send_transfer_scene_ready()

func _on_transfer_server_confirmed(transfer_id: String, visit_id: String) -> void:
	if _closed or transfer_id != _transfer_id or visit_id != _transfer_visit_id or _connection_key != _platform.game.current_connection_key(): return
	_transfer_server_confirmed = true
	_try_confirm_transfer_arrival()

func _try_confirm_transfer_arrival() -> void:
	if _closed or _transfer_arrival_confirmed or _transfer_snapshot == null or _transfer_snapshot.receipt == null or not _transfer_scene_ready: return
	if not _transfer_current(_transfer_id) or _world_generation != _platform.world.context_generation() \
			or _connection_key.is_empty() or _connection_key != _platform.game.current_connection_key(): return
	if _transfer_snapshot.state not in ["COMPLETED", "ROLLED_BACK"]: return
	var ordinary_return := _transfer_role == "source" and _transfer_snapshot.state == "ROLLED_BACK"
	if not ordinary_return and (not _transfer_server_confirmed or _transfer_snapshot.receipt.visit_id != _transfer_visit_id): return
	_transfer_arrival_confirmed = true
	_last_arrival_transfer_id = _transfer_id if _transfer_snapshot.state == "COMPLETED" and _transfer_snapshot.room_recovery != null else ""
	_room_recovery_until = 0
	var state := _transfer_snapshot.state
	var reason := _transfer_snapshot.reason
	_release_transfer_control(true)
	_transfer_id = ""
	world_transfer_changed.emit(state, reason)
	if not _closed: gameplay_ready.emit(AgentContract.context(_platform.game.connection_result.data, str(_platform.sdk_config.game_id), str(_platform.game.player_id), ""))

func _room_recovery_identity_current() -> bool:
	return not _closed and _world_owned and is_instance_valid(_platform) and _platform.auth.generation == _transfer_auth_generation and _platform.auth.realtime_session_id == _transfer_realtime_session

func _run_room_recovery(failure: SdkDataResult) -> void:
	if not _room_recovery_pending or not _room_recovery_identity_current(): return
	var original := _last_arrival_transfer_id
	world_transfer_changed.emit("RECOVERING_ROOM_RUN", "last_committed_recovery")
	while _room_recovery_identity_current() and original == _last_arrival_transfer_id and Time.get_ticks_msec() < _room_recovery_until:
		var started := Time.get_ticks_msec()
		var result: SdkDataResult = await _platform.connection.world_transfer_status(original, {"timeout_seconds": minf(5.0, float(_room_recovery_until - started) / 1000.0)})
		if not _room_recovery_identity_current() or original != _last_arrival_transfer_id or Time.get_ticks_msec() >= _room_recovery_until: break
		var delay := 1000
		if result.ok:
			var snapshot := WorldTransferSnapshot.from_wire(result.data)
			if snapshot == null or snapshot.transfer_id != original or snapshot.target.binding == null or snapshot.target.binding.release_id != _transfer_release_id: break
			var recovery := snapshot.room_recovery
			if recovery == null or "world:" + recovery.world_shard_id != _session_id or recovery.status in ["EXHAUSTED", "TERMINAL"]: break
			_room_recovery_until = mini(_room_recovery_until, started + maxi(0, recovery.deadline - snapshot.server_time))
			if Time.get_ticks_msec() >= _room_recovery_until: break
			if recovery.status == "ADMISSION_READY":
				_room_recovery_pending = false
				_on_transfer_offered(recovery.transfer_id)
				return
			delay = clampi(recovery.retry_after_ms, 1000, 30000)
		elif result.status_code in [401, 403, 404] or result.error.http_status in [401, 403, 404]: break
		if Time.get_ticks_msec() >= _room_recovery_until: break
		await get_tree().create_timer(minf(float(delay) / 1000.0, float(_room_recovery_until - Time.get_ticks_msec()) / 1000.0)).timeout
	_room_recovery_pending = false
	if _closed: return
	# Terminal publication bypasses recovery re-entry, including identity changes.
	_retire(failure)
	failed.emit(failure.copy())

func _on_transfer_offered(transfer_id: String) -> void:
	if _closed or not _world_owned or not is_instance_valid(_platform) or not _transfer_id.is_empty() or transfer_id.is_empty(): return
	_transfer_id = transfer_id
	_transfer_auth_generation = _platform.auth.generation
	_transfer_realtime_session = _platform.auth.realtime_session_id
	_transfer_release_id = _platform.world.current_snapshot.release_id if _platform.world.current_snapshot != null else _platform.game.release_id
	_transfer_deadline = Time.get_ticks_msec() + 180000
	_transfer_phase_deadline = _transfer_deadline
	_transfer_snapshot = null
	_transfer_role = ""
	_transfer_visit_id = ""
	_transfer_scene_ready = false
	_transfer_server_confirmed = false
	_start_world_transfer.call_deferred(transfer_id)

func _transfer_current(transfer_id: String) -> bool:
	return not _closed and not transfer_id.is_empty() and transfer_id == _transfer_id and _transfer_scope_current()

func _transfer_scope_current() -> bool:
	return is_instance_valid(_platform) and _platform.auth.generation == _transfer_auth_generation and _platform.auth.realtime_session_id == _transfer_realtime_session \
		and (_transfer_control == null or (_platform.lobby.provider == _transfer_provider \
			and _platform.online._provider_generation == _transfer_provider_generation and _platform._generation == _transfer_lifecycle_generation \
			and _transfer_control.world_transfer_control_owner == _transfer_control_owner))

func _release_transfer_control(arrived := false, cancel_io := true) -> void:
	if _transfer_control == null: return
	var control := _transfer_control
	var provider := _transfer_provider
	var owner := _transfer_control_owner
	var transfer_id := _transfer_id
	var owned: bool = control.world_transfer_control_owner == _transfer_control_owner
	var current := _transfer_current(_transfer_id)
	if owned:
		var same_scope := _transfer_scope_current()
		# Cancellation completes pending requests synchronously. Release only this
		# token before callbacks can install a successor on the shared connection.
		control.world_transfer_control_owner = null
		if not arrived and same_scope and cancel_io:
			var cancelling: bool = _platform._control_cancelling
			_platform._control_cancelling = true
			provider.cancel_control_attempt(false)
			_platform._control_cancelling = cancelling
		# Socket hello alone cannot release the fence. Arrival has already checked
		# the current transfer, connection key, scene and authoritative receipt.
		if arrived and current and control.is_connected_to_service() and control.terminal_control_error == null:
			provider.resume_control()
	if _transfer_control != control or _transfer_control_owner != owner: return
	if not current and _transfer_id == transfer_id: _transfer_id = ""
	_transfer_control = null
	_transfer_control_owner = null
	_transfer_provider = null
	if arrived and current and owned and (control.mutations_paused or not control.is_connected_to_service()):
		_platform._on_lobby_disconnected.call_deferred()

func _start_world_transfer(transfer_id: String, existing_grant := false) -> void:
	if not _transfer_current(transfer_id) or _transfer_control != null: return
	var provider: Variant = _platform.lobby.provider if "lobby" in _platform else null
	var control: RefCounted = provider._world_transfer_realtime() if provider != null and provider.has_method("_world_transfer_realtime") else null
	var owner: WeakRef
	if control != null:
		_transfer_control = control
		_transfer_provider = provider
		_transfer_provider_generation = _platform.online._provider_generation
		_transfer_lifecycle_generation = _platform._generation
		owner = weakref(self)
		_transfer_control_owner = owner
		control.world_transfer_control_owner = _transfer_control_owner
		_platform._handoff_world_control_to_transfer()
		if _transfer_current(transfer_id): _world_generation = _platform.world.context_generation()
	# An explicit resumed entry already owns a grant; do not issue a second
	# combined authorization command while observing that admitted transfer.
	var fallback: bool = existing_grant or control == null or control.world_transfer_connect_version != 1 or not control.is_connected_to_service()
	if not fallback:
		fallback = await _run_world_transfer_control(transfer_id, control)
	if fallback and _transfer_current(transfer_id):
		await _run_world_transfer(transfer_id)
	# Arrival can offer the next transfer before this sleeping observer unwinds.
	# Never finalize mutable fields now owned by another invocation, even when
	# the same transfer ID was offered again.
	if _transfer_control_owner != owner or (not _transfer_id.is_empty() and _transfer_id != transfer_id): return
	var obsolete := not _closed and transfer_id == _transfer_id and not _transfer_current(transfer_id)
	_release_transfer_control()
	if obsolete:
		# Ownership loss is terminal, not a gameplay failure eligible for private
		# RoomRun recovery. Do not retire shared state owned by the replacement.
		var terminal := _cancelled()
		_release_scope()
		_world_generation = -1
		_retire(terminal)
		failed.emit(terminal.copy())
		return
	if not _closed and control != null and _transfer_control_owner == null and _transfer_scope_current() \
			and provider == _platform.lobby.provider and _platform.online._provider_generation == _transfer_provider_generation \
			and _platform._generation == _transfer_lifecycle_generation \
			and (control.mutations_paused or not control.is_connected_to_service()):
		_platform._on_lobby_disconnected.call_deferred()

func _run_world_transfer_control(transfer_id: String, control: RefCounted) -> bool:
	var command_id := "transfer-" + transfer_id
	var options: Dictionary = _platform.game._lobby_request_options()
	options.merge(_options, true)
	var payload := MultiplayerProtocol._transfer_grant_options(options)
	payload["transfer_id"] = transfer_id
	var queue: Array[Dictionary] = []
	var collect := func(frame: Dictionary) -> void:
		if queue.size() < 8:
			queue.append(frame)
	var stream_gap := [false]
	var gap := func() -> void: stream_gap[0] = true
	control.world_transfer_connect_frame.connect(collect)
	control.recovery_required.connect(gap)
	var fallback := await _consume_world_transfer_control(transfer_id, command_id, payload, control, queue, stream_gap)
	control.world_transfer_connect_frame.disconnect(collect)
	control.recovery_required.disconnect(gap)
	return fallback

func _consume_world_transfer_control(transfer_id: String, command_id: String, payload: Dictionary, control: RefCounted, queue: Array[Dictionary], stream_gap: Array) -> bool:
	var sent_generation := -1
	var sends := 0
	var acknowledged := false
	var sent_at := 0
	var next_retry := 0
	var retries := 0
	var last_scene_ready := 0
	var terminal_observed := false
	while _transfer_current(transfer_id) and Time.get_ticks_msec() < _transfer_deadline + 30000:
		var now := Time.get_ticks_msec()
		if (not control.is_connected_to_service() or control.generation != sent_generation) and not queue.is_empty():
			queue.clear()
		if not terminal_observed and (stream_gap[0] or (sent_generation == control.generation and not acknowledged and now - sent_at >= 5000)):
			stream_gap[0] = false
			queue.clear()
			control.close_socket(1000, "transport_failed")
		if not terminal_observed and now >= next_retry and control.generation != sent_generation:
			if not control.is_connected_to_service():
				retries += 1
				var connected: SdkDataResult = await _transfer_provider._connect_world_control(mini(now + 5000, _transfer_deadline + 30000))
				if not _transfer_current(transfer_id): return false
				if not connected.ok:
					if connected.status_code in [401, 403] or (connected.error != null and connected.error._requires_client_relaunch()):
						_fail_transfer(connected)
						return false
					next_retry = Time.get_ticks_msec() + _transfer_reconnect_delay(retries)
					await get_tree().create_timer(0.1, true, false, true).timeout
					continue
			if control.world_transfer_connect_version != 1:
				# An earlier send may have committed. Reconnect with the same
				# command on a capable node instead of requesting a legacy grant.
				control.close_socket(1000, "transport_failed")
				next_retry = Time.get_ticks_msec() + _transfer_reconnect_delay(retries)
			elif control._start_world_transfer_connect(command_id, payload):
				sends += 1
				sent_generation = control.generation
				sent_at = Time.get_ticks_msec()
				acknowledged = false
			else:
				control.close_socket(1000, "transport_failed")
				next_retry = Time.get_ticks_msec() + _transfer_reconnect_delay(retries)
		while not queue.is_empty() and _transfer_current(transfer_id):
			var frame: Dictionary = queue.pop_front()
			if frame.get("error") is Dictionary:
				var err: Dictionary = frame.error
				var reason := str(err.get("context", {}).get("reason", err.get("message", "")))
				if reason == "WORLD_TRANSFER_CONNECT_UNSUPPORTED" and sends == 1 and not acknowledged:
					return true
				var code := int(err.get("code", 502))
				if code in [400, 401, 403, 404, 410, 422] or reason in ["CLIENT_REPLACED", "WORLD_TRANSFER_IDEMPOTENCY_CONFLICT"]:
					_fail_transfer(SdkDataResult.failure(reason, "Transfer control was rejected", code))
					return false
				control.close_socket(1000, "transport_failed")
				next_retry = Time.get_ticks_msec() + _transfer_reconnect_delay(retries)
				break
			var reply: Variant = frame.get("world_transfer_connect_result")
			if not reply is Dictionary or reply.get("command_id") != command_id or reply.get("transfer_id") != transfer_id:
				continue
			var snapshot := WorldTransferSnapshot.from_wire(reply.get("transfer_snapshot"))
			if not _observe_transfer_snapshot(transfer_id, snapshot, Time.get_ticks_msec() - sent_at if not acknowledged else 0):
				continue
			acknowledged = true
			var status := str(reply.get("status"))
			if status == "READY" and _transfer_role != "target" and not _transfer_replacing:
				if not _transfer_ready_matches(snapshot, reply):
					_fail_transfer(SdkDataResult.failure("WORLD_TRANSFER_RESPONSE_INVALID", "World and transfer grant do not share a binding", 502))
					return false
				_replace_transfer_connection.call_deferred(snapshot, "target", reply)
			elif status == "FINAL":
				terminal_observed = true
			_try_confirm_transfer_arrival()
		if not _transfer_current(transfer_id): return false
		if _transfer_snapshot != null and _transfer_snapshot.state == "RETURNING_SOURCE" and _transfer_role != "source" \
				and not _transfer_replacing and now < _transfer_phase_deadline:
			_replace_transfer_connection.call_deferred(_transfer_snapshot, "source")
		if now - last_scene_ready >= 500:
			_send_transfer_scene_ready()
			last_scene_ready = now
		await get_tree().create_timer(0.05, true, false, true).timeout
	if _transfer_current(transfer_id):
		_fail_transfer(SdkDataResult.failure("WORLD_TRANSFER_OUTCOME_UNKNOWN", "Transfer control did not restore a current arrival within its budget", 504))
	return false

func _transfer_reconnect_delay(retries: int) -> int:
	var base := 250 * (1 << clampi(retries, 0, 3))
	return base + randi_range(0, base >> 2)

func _transfer_ready_matches(snapshot: WorldTransferSnapshot, reply: Dictionary) -> bool:
	var binding := snapshot.target.binding
	var source: WorldSnapshot = _platform.world.current_snapshot
	var world := WorldSnapshot.from_wire(reply.get("world_snapshot"))
	var grant: Variant = reply.get("grant")
	return snapshot.state == "CONNECTING_TARGET" and binding != null and source != null and world != null and grant is Dictionary \
		and world.runtime_ready and world.world_shard_id == snapshot.target.world_shard_id and world.game_id == source.game_id \
		and world.runtime_id == binding.runtime_id and world.release_id == binding.release_id and world.runtime_epoch == binding.runtime_epoch \
		and grant.get("game_session_id") == "world:" + world.world_shard_id and grant.get("runtime_id") == world.runtime_id \
		and grant.get("game_id") == world.game_id and grant.get("release_id") == world.release_id and grant.get("runtime_epoch") == world.runtime_epoch \
		and grant.get("user_id") == _platform.auth.principal.get("user_id") and grant.get("client_instance_id") == _platform.auth.client_instance_id

func _observe_transfer_snapshot(transfer_id: String, snapshot: WorldTransferSnapshot, elapsed: int) -> bool:
	if snapshot == null or snapshot.transfer_id != transfer_id or snapshot.source.binding == null or snapshot.source.binding.release_id != _transfer_release_id:
		_fail_transfer(SdkDataResult.failure("WORLD_TRANSFER_RESPONSE_INVALID", "Transfer status does not match the frozen game release", 502))
		return false
	if _transfer_snapshot == null and "world:" + snapshot.source.world_shard_id != _session_id:
		_fail_transfer(SdkDataResult.failure("WORLD_TRANSFER_SOURCE_INVALID", "Offer does not belong to the current World", 409))
		return false
	if _transfer_snapshot != null and snapshot.revision < _transfer_snapshot.revision:
		return false
	var changed := _transfer_snapshot == null or _transfer_snapshot.state != snapshot.state
	var now := Time.get_ticks_msec()
	_transfer_deadline = mini(_transfer_deadline, now + maxi(0, snapshot.deadline - snapshot.server_time - elapsed))
	var phase := mini(_transfer_deadline, now + maxi(0, snapshot.phase_deadline - snapshot.server_time - elapsed))
	_transfer_phase_deadline = phase if changed else mini(_transfer_phase_deadline, phase)
	_transfer_snapshot = snapshot
	if changed:
		if snapshot.state != "PREPARING_TARGET": _transfer_arrival_confirmed = false
		if snapshot.state not in ["COMPLETED", "ROLLED_BACK"]: world_transfer_changed.emit(snapshot.state, snapshot.reason)
	if not _transfer_current(transfer_id): return false
	if snapshot.state == "CANCELLED" or (snapshot.state == "FAILED" and not snapshot.source.retirement_required and _transfer_role.is_empty()):
		_transfer_arrival_confirmed = true
		_transfer_id = ""
		return false
	if snapshot.state == "FAILED":
		_fail_transfer(SdkDataResult.failure("WORLD_TRANSFER_NEEDS_REENTRY", snapshot.reason, 409, {"cleanup_pending": snapshot.cleanup_pending, "reentry_allowed": snapshot.reentry_allowed}))
		return false
	return true

func _run_world_transfer(transfer_id: String) -> void:
	while _transfer_current(transfer_id) and Time.get_ticks_msec() < _transfer_deadline + 30000:
		if _transfer_control != null and not _transfer_control.is_connected_to_service():
			var connected: SdkDataResult = await _transfer_provider._connect_world_control(mini(Time.get_ticks_msec() + 5000, _transfer_deadline + 30000))
			if not _transfer_current(transfer_id): return
			if not connected.ok and (connected.status_code in [401, 403] or (connected.error != null and connected.error._requires_client_relaunch())):
				_fail_transfer(connected)
				return
		var started := Time.get_ticks_msec()
		var result: SdkDataResult = await _platform.connection.world_transfer_status(transfer_id, {"timeout_seconds": minf(5.0, float(_transfer_deadline + 30000 - started) / 1000.0)})
		if not _transfer_current(transfer_id): return
		if result.ok:
			var snapshot := WorldTransferSnapshot.from_wire(result.data)
			if _observe_transfer_snapshot(transfer_id, snapshot, Time.get_ticks_msec() - started):
				if snapshot.state in ["CONNECTING_TARGET", "RETURNING_SOURCE"]:
					var role := "source" if snapshot.state == "RETURNING_SOURCE" else "target"
					if role != _transfer_role and not _transfer_replacing and Time.get_ticks_msec() < _transfer_phase_deadline:
						await _replace_transfer_connection(snapshot, role)
				_try_confirm_transfer_arrival()
		elif result.status_code in [401, 403] or result.error.http_status in [401, 403]:
			_fail_transfer(result)
			return
		if _transfer_current(transfer_id):
			_send_transfer_scene_ready()
			await get_tree().create_timer(0.25).timeout
	if _transfer_current(transfer_id):
		_fail_transfer(SdkDataResult.failure("WORLD_TRANSFER_OUTCOME_UNKNOWN", "Transfer did not restore a current arrival within its fixed budget", 504))

func _replace_transfer_connection(snapshot: WorldTransferSnapshot, role: String, combined: Dictionary = {}) -> void:
	if not _transfer_current(snapshot.transfer_id) or _transfer_replacing: return
	if not combined.is_empty() and (_transfer_snapshot.state != "CONNECTING_TARGET" or Time.get_ticks_msec() >= _transfer_phase_deadline): return
	var material := snapshot.return_role if role == "source" and snapshot.return_role != null else (snapshot.source if role == "source" else snapshot.target)
	if material.binding == null: return
	_transfer_replacing = true
	_transfer_role = role
	_transfer_visit_id = ""
	_transfer_scene_ready = false
	_transfer_server_confirmed = false
	_transfer_arrival_confirmed = false
	_connection_key = ""
	_started_key = ""
	if is_instance_valid(_peer_session):
		_peer_session.close("world_transfer")
		_peer_session.queue_free()
	_peer_session = null
	_platform.game.cancel_connection()
	var started := Time.get_ticks_msec()
	var adopted: SdkWorldResult
	if combined.is_empty():
		if _transfer_control != null:
			adopted = await _platform.world.observe_transfer_target(material.world_shard_id, material.binding.release_id, material.binding.runtime_epoch,
				material.binding.runtime_id, func() -> bool: return _transfer_current(snapshot.transfer_id), _transfer_phase_deadline)
		else:
			adopted = await _platform.world.observe_transfer_target(material.world_shard_id, material.binding.release_id, material.binding.runtime_epoch)
	else:
		adopted = _platform.world._adopt_transfer_world(combined.world_snapshot, material.world_shard_id, _transfer_release_id, material.binding.runtime_epoch)
	if not _transfer_current(snapshot.transfer_id): return
	_transfer_step_diagnostic(snapshot, role, "observe_target", started, adopted)
	if not _transfer_current(snapshot.transfer_id): return
	if not adopted.ok:
		if adopted.status_code in [401, 403]:
			_fail_transfer(SdkDataResult.failure(adopted.error.code, adopted.error.message, adopted.status_code))
			return
		_transfer_replacing = false
		_transfer_role = ""
		return
	# Successful RoomRun recovery can supersede a pending terminal departure.
	_retirement_scope = null
	_world_generation = _platform.world.context_generation()
	_session_id = "world:" + material.world_shard_id
	var options := _options.duplicate(true)
	if role == "target" or snapshot.source_checkpoint_protocol == 0:
		options["transfer_id"] = snapshot.transfer_id
		options["transfer_role"] = role
		options["idempotency_key"] = "transfer-" + snapshot.transfer_id + "-" + role
	options["timeout_seconds"] = minf(5.0, maxf(0.001, float(_transfer_phase_deadline - Time.get_ticks_msec()) / 1000.0))
	if not combined.is_empty():
		options["_world_control_grant"] = SdkDataResult.success(ConnectionCodec.normalize(combined.grant))
	started = Time.get_ticks_msec()
	var prepared: SdkDataResult = await _platform.game.prepare_connection(_session_id, options)
	if not _transfer_current(snapshot.transfer_id): return
	_transfer_step_diagnostic(snapshot, role, "prepare_grant", started, prepared)
	if not _transfer_current(snapshot.transfer_id): return
	if not prepared.ok:
		_transfer_replacing = false
		_transfer_role = ""
		return
	_connection_key = AgentContract.connection_key(prepared.data)
	if _connection_key.is_empty() or _connection_key != _platform.game.current_connection_key():
		_transfer_replacing = false
		return
	_create_peer_session()
	options["require_peer_installed"] = true
	var connected: SdkDataResult = await _peer_session.connect_grant(_platform, prepared, options)
	if not _transfer_current(snapshot.transfer_id): return
	_transfer_replacing = false
	if not connected.ok: _request_transfer_cancel.call_deferred()

func _transfer_step_diagnostic(snapshot: WorldTransferSnapshot, role: String, stage: String, started: int, result: SdkResult) -> void:
	_platform._on_control_diagnostic({"reason": "world_transfer_step", "transfer_id": snapshot.transfer_id,
		"transfer_role": role, "stage": stage, "elapsed_ms": Time.get_ticks_msec() - started,
		"ok": result.ok, "status_code": result.status_code, "error_code": result.error.code if result.error != null else ""})

func cancel_world_transfer() -> SdkDataResult:
	if _transfer_id.is_empty() or _transfer_snapshot == null: return SdkDataResult.failure("WORLD_TRANSFER_NOT_ACTIVE", "No observed transfer is active", 409)
	return await _request_transfer_cancel()

func _request_transfer_cancel() -> SdkDataResult:
	if _transfer_id.is_empty() or _transfer_snapshot == null or _transfer_cancel_pending: return SdkDataResult.failure("WORLD_TRANSFER_CANCEL_PENDING", "Cancellation is awaiting authoritative status", 409)
	_transfer_cancel_pending = true
	var transfer_id := _transfer_id
	var result: SdkDataResult = await _platform.connection.cancel_world_transfer(transfer_id, _transfer_snapshot.revision, {"timeout_seconds": 5.0})
	if transfer_id == _transfer_id: _transfer_cancel_pending = false
	return result

func _fail_transfer(result: SdkDataResult) -> void:
	_transfer_id = ""
	_transfer_replacing = false
	_transfer_arrival_confirmed = false
	_on_failed(result)

func _retired_result() -> SdkDataResult:
	return _result.copy() if _result != null else _cancelled()

func _exit_tree() -> void:
	cancel()
	if _entry_delay_wait != null:
		_entry_delay_wait.clear_timer()
	_release_scope()
	if not _retiring:
		_settle_entry_delay_wait()
