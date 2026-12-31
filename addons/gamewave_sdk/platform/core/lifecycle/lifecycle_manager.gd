extends Node

const RecoveryPolicy := preload("res://addons/gamewave_sdk/platform/core/lifecycle/control_recovery_policy.gd")
const RetryAfter := preload("res://addons/gamewave_sdk/platform/contracts/common/retry_after.gd")

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const AgentContract := preload("res://addons/gamewave_sdk/platform/contracts/common/agent_contract.gd")
const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const Pending := preload("res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd")
const ResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const TakeoverProtocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/client_takeover_client.gd")
const RunState := preload("res://addons/gamewave_sdk/platform/diagnostics/crash/run_state.gd")
const Application := preload("res://addons/gamewave_sdk/platform/adapters/godot/application.gd")
const EventBus := preload("res://addons/gamewave_sdk/platform/core/event/event_bus.gd")
const SDKConfig := preload("res://addons/gamewave_sdk/platform/core/config/sdk_config.gd")
const Event := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_event.gd")
const HttpDiagnostics := preload("res://addons/gamewave_sdk/platform/diagnostics/http_diagnostics.gd")
const EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")
const RegionSelector := preload("res://addons/gamewave_sdk/platform/core/lifecycle/network_region_selector.gd")
const WebVisibility := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_visibility.gd")
# A watchdog-observed long frame gap permits one initial-authentication retry
# only after the request has exhausted its own timeout.
const INITIAL_AUTH_PROCESSING_GAP_MSEC := 10000
# A one-second local gap can consume the remaining regional read budget even
# though it is below the authentication recovery threshold.
const INITIAL_REGION_PROCESSING_GAP_MSEC := 1000
const INITIAL_REGION_MAX_ATTEMPTS := 4

## These operation records are shared by suspended continuations. Completing
## cleanup cannot rewrite the terminal shutdown decision committed elsewhere.
class ShutdownCompletion extends RefCounted:
	var done: bool = false
	var game_done := false
	var telemetry_idle_deadline := -1
	var recovered_only := false
	var flushed := false
	var flush_status := 0
	var reason: String
	func _init(value: String) -> void: reason = value

## Internal first-socket generation accepted by the initial World read.
class WorldProfileScope extends RefCounted:
	var socket_generation := -1

class LobbyCleanupOperation extends "res://addons/gamewave_sdk/platform/contracts/common/pending_request.gd":
	var generation: int
	var transport_done: bool = false
	var transport_result: SdkDataResult
	var solo_room: Dictionary = {}
	var match_play_id: String
	var return_requested := true
	func _init(value: int) -> void: generation = value

signal app_started(context: Dictionary)
signal app_focus_changed(focused: bool)
signal app_exit_requested(reason: String)
signal app_crash_imminent(context: Dictionary)
signal previous_run_detected(context: Dictionary)
signal initialization_finished(result: SdkDataResult)
signal lifecycle_state_changed(value: String)
signal connection_ready(result: SdkDataResult)
signal transport_ready(result: SdkDataResult)
signal net_session_changed(session: Variant)
signal lifecycle_failed(result: SdkDataResult)
signal returned_to_lobby(result: SdkDataResult)
signal managed_connection_ready(result: SdkDataResult)
signal lobby_control_ready(result: SdkDataResult)

@export var base_url := "http://127.0.0.1:9900"

var events := EventBus.new()
var _run_diagnostics := RunState.new()
var sdk_config: Resource = SDKConfig.new()
var application: Node
var _login_connection_warmup: RefCounted
var _lobby_connection_warmup: RefCounted
var lifecycle: Node:
	get: return self
var stage := ""
var is_background := false
var chat: RefCounted
var client: PlatformClient
var launch: PlatformLaunchService
var asset: PlatformAssetService
var party: RefCounted
var matchmaking: PlatformMatchmakingService
var session: PlatformSession
var world: PlatformWorldService
var game_config: PlatformGameConfig
var auth: RefCounted
var connection: RefCounted
var telemetry: PlatformTelemetry
var _playtime: Node
var _client_metrics: Node
var _preview: Node
var benchmark: PlatformBenchmarkService
var online: Variant
var lobby: Variant
var net_session: Variant:
	set(value):
		if net_session == value:
			return
		if is_instance_valid(net_session):
			_invalidate_generation()
			net_session.disconnect_session("net_session_replaced")
			if net_session.transport_ready.is_connected(_on_transport_ready):
				net_session.transport_ready.disconnect(_on_transport_ready)
			if net_session.transport_failed.is_connected(_on_transport_failed):
				net_session.transport_failed.disconnect(_on_transport_failed)
		net_session = value
		if is_instance_valid(value):
			value.transport_ready.connect(_on_transport_ready)
			value.transport_failed.connect(_on_transport_failed)
		net_session_changed.emit(value)
var game: Variant
var runtime_server: Node
var runtime_client: RefCounted
var launch_context: Dictionary = {}
var _inferred_local_environment := false
var previous_run: Dictionary = {}
var current_run: Dictionary = {}

var _lifecycle_initialized := false
var _returned_to_lobby := false
var _lobby_return_revision := 0
var _exit_requested := false
var _window_departure_result: SdkResult
var _crash_seen := false
var lifecycle_state := "idle"
var _identity_token := ""
var _identity_provider: Callable
var _game_options: Dictionary = {}
var _initialization_requested := false
var _initializing := false
var _init_attempt_seq := 0
var _initialization_operation: RefCounted
var _initialization_config: Dictionary = {}
var _identity_operation: RefCounted
var _initialized: SdkDataResult
var _unsupported_host_error: SdkDataResult
var _generation := 0
var lifecycle_generation: int:
	get: return _generation
var identity_generation := 0
var _managed_connection_result: SdkDataResult
var managed_connection_result: SdkDataResult:
	get: return _managed_connection_result.copy() if _managed_connection_result != null else null
	set(value): _managed_connection_result = value.copy() if value != null else null
var _local_dev_data_game_id := ""
var _local_dev_data_session: Dictionary = {}
var _authenticated := false
var _client_replaced := false
var _client_takeover_scope := ""
var _client_takeover_owner := ""
var _client_takeover_id := ""
var _client_takeover_busy := false
var _client_takeover_release := false
var _client_ownership_busy := false
# Each read keeps its own retry budget; additive game denial must not suppress
# a supported legacy scope. No credentials are copied into these observations.
class OwnershipPoll extends RefCounted:
	var scope: String
	var source_auth: RefCounted
	var auth_generation: int
	var credential_revision: int
	var source_client: PlatformClient
	var lifecycle_generation: int
	var elapsed := 0.0
	var delay := 2.0
	var stopped := false

var _client_ownership_primary: OwnershipPoll
var _client_ownership_game: OwnershipPoll
var _client_conflict := false
var _shutdown_started := false
var _shutdown_complete := false
var _shutdown_result: SdkDataResult
var _cleanup_state: ShutdownCompletion
var _lobby_cleanup: LobbyCleanupOperation
var _changing_identity := false
var _auto_connect_transport := false
var auto_connect_transport: bool:
	get: return _auto_connect_transport
var _transport_retry := false
## Set while a lobby disconnect is being held back because a match is running.
var _lobby_loss_deferred := false
var _transport_connect_timeout := 10.0
var _transport_script: Script
var _transport_scripts: Dictionary = {}
var _transport_options: Dictionary = {}
var _supported_transports: Array = []
var _lobby_recovery_owner := -1
var _lobby_recovery_queued := -1
var _lobby_recovery_region_deadline_msec := 0
# Internal identity for one World recovery owner; late work cannot release a
# replacement owner or discard its queued disconnect.
class WorldControlRecoveryOwner extends RefCounted:
	signal superseded
	signal cleanup_finished
	var cleaning_up := false
	var lifecycle_generation: int
	var world_generation: int
	var provider_generation: int
	# Only terminal cleanup can carry the original membership across cancelled reads.
	var cancelled_world_generation := -1
	var failed_auth_generation := -1
	var failed_snapshot_id := 0
	# The same provider can start a new handshake during a synchronous callback.
	var socket_id := 0
	var socket_generation := -1
	var source_socket_id := 0
	var source_socket_generation := -1
	var source_socket_connected := false
	var socket_closed := false
	var requires_pause := false
	var validated := false
	var deadline_msec := 0
	var deadline_timer: SceneTreeTimer
	var deadline_callback: Callable
	var attempts := 0
	var stage := "connect"
	var deferred := false
	var background := false
	var gameplay_connected := false
	var gameplay_scope := ""
	var stable_msec := 0
	var carried_attempts := 0
	var pending_probe_msec := 0
	var observing_route := false
	var defer_reason := ""
	func _init(lifecycle: int, world_context: int, provider: int) -> void:
		lifecycle_generation = lifecycle
		world_generation = world_context
		provider_generation = provider
	func clear_deadline_timer() -> void:
		if deadline_timer != null and deadline_callback.is_valid() and deadline_timer.timeout.is_connected(deadline_callback):
			deadline_timer.timeout.disconnect(deadline_callback)
		deadline_timer = null
		deadline_callback = Callable()
	func same_scope(other: WorldControlRecoveryOwner) -> bool:
		return lifecycle_generation == other.lifecycle_generation and world_generation == other.world_generation and provider_generation == other.provider_generation

var _world_recovery_in_progress := false
# The pause starts before the deferred worker and can outlive a degraded round.
var _world_control_pause: WorldControlRecoveryOwner
var _world_control_owner: WorldControlRecoveryOwner
var _world_control_queued: WorldControlRecoveryOwner
var _world_control_failed_scope: WorldControlRecoveryOwner
var _suppress_initialization_failure := false
var lobby_reconnect_delays: Array[float] = RecoveryPolicy.DEFAULT_LOBBY_DELAYS.duplicate()
const CONTROL_RECOVERY_WINDOW_MSEC := 10000
var _world_control_policy := RecoveryPolicy.new()
var _world_control_policy_scope: WorldControlRecoveryOwner
var _control_recovery_active := false
var _control_recovery_started_msec := 0
var _control_recovery_deadline_msec := 0
var _control_recovery_deadline_missed := false
var _control_recovery_auth_generation := 0
var _control_recovery_terminal: SdkDataResult
var _control_reauth_required := false
var _control_cancelling := false
var _control_recovery_game_id := ""
var _control_recovery_release_id := ""

## Compatibility alias for games that used Platform.server before the runtime
## client/server split was introduced.
var server: Node:
	get: return runtime_server

func _record_unsupported_host(result: SdkDataResult) -> void:
	if result == null: return
	if _unsupported_host_error != null and _unsupported_host_error.error != null \
			and result.error != null and _unsupported_host_error.error.code == result.error.code:
		return
	_unsupported_host_error = result.copy()
	_fail_lifecycle(result)

func _check_unsupported_host() -> SdkDataResult:
	const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
	if Launch.is_unsupported_host():
		var code := Launch.unsupported_host_code()
		return ResultScript.failure(code, Launch.unsupported_host_message(), 400)
	if _unsupported_host_error != null:
		return _unsupported_host_error.copy()
	return null

func _authenticate(heimdall_access_token: String, options: Dictionary = {}) -> SdkDataResult:
	var unsupported := _check_unsupported_host()
	if unsupported != null: return unsupported
	if auth.has_method("has_controlled_host") and auth.has_controlled_host(): return await auth.establish_controlled_identity()
	options = options.duplicate(true)
	var owner := _generation
	var source_auth := auth
	var source_client := client
	var identity_token := heimdall_access_token
	if _identity_provider.is_valid():
		var auth_owner: int = auth.generation
		var resolved: Variant = await _identity_provider.call()
		if owner != _generation or _shutdown_started or auth != source_auth or client != source_client or auth.generation != auth_owner:
			return ResultScript.failure("AUTH_CANCELLED", "Identity provider owner changed", 409)
		if not resolved is SdkDataResult:
			return ResultScript.failure("AUTH_PROVIDER_INVALID", "Identity provider must return SdkDataResult", 502)
		if not resolved.ok:
			return resolved.copy()
		var data: Dictionary = resolved.data
		identity_token = str(data.get("access_token", ""))
		if identity_token.is_empty():
			return ResultScript.failure("AUTH_TOKEN_REQUIRED", "Identity provider did not return an access token", 401)
		_identity_token = identity_token
		_publish_identity_credential(identity_token)
	if _login_connection_warmup != null: _login_connection_warmup.stop()
	var result: SdkDataResult = await source_auth.exchange_heimdall_access_token(identity_token, options)
	if owner != _generation or _shutdown_started or auth != source_auth or client != source_client:
		return ResultScript.failure("AUTH_CANCELLED", "Initialization authentication owner changed", 409)
	if result.ok or result.error == null or result.error.code != "RECOVERY_DEADLINE_MISSED":
		return result
	var processing_gap := int(result.error.details.get("local_processing_gap_msec", 0))
	var stopped_default_request := processing_gap >= INITIAL_AUTH_PROCESSING_GAP_MSEC \
		and not options.has("deadline_msec") and not options.has("timeout_seconds")
	var proven_unsent := bool(result.error.details.get("web_request_not_dispatched", false))
	if not proven_unsent and not stopped_default_request:
		return result
	var auth_owner: int = auth.generation
	# The old request is cancelled before this continuation resumes. Start on the
	# next frame before spending a fresh request budget.
	await get_tree().process_frame
	if _shutdown_started or owner != _generation or auth != source_auth or client != source_client or auth_owner != auth.generation:
		return ResultScript.failure("AUTH_CANCELLED", "Initialization authentication was cancelled", 409)
	var cancelled: Callable = options.get("cancelled", Callable())
	if cancelled.is_valid() and cancelled.call():
		return ResultScript.failure("REQUEST_CANCELLED", "Initialization authentication was cancelled", 409)
	var diagnostics := HttpDiagnostics.is_enabled()
	if diagnostics or stopped_default_request:
		SdkLog.event(SdkLog.Level.WARN, "http", {"phase": "initial_auth_retry", "attempt": 2,
			"reason": "web_request_not_dispatched" if proven_unsent else "local_processing_gap",
			"processing_gap_ms": processing_gap}, "[GameWave HTTP] ", diagnostics)
	# Reissue initial credentials only after retiring the old request. Session
	# issuance does not enter a World or submit a gameplay/storage command. The
	# old response cannot install credentials after its generation was retired.
	return await source_auth.exchange_heimdall_access_token(identity_token, options)

func set_identity_provider(provider: Callable) -> void:
	_identity_provider = provider

## Trusted Web adapter entry. Account identities and game-scoped credentials
## are separate contracts; a host session must never enter identity exchange.
func provide_realtime_session(context: Dictionary) -> SdkDataResult:
	if _shutdown_started or _lobby_cleanup != null:
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Host session delivery was cancelled", 409)
	var unsupported := _check_unsupported_host()
	if unsupported != null:
		return _fail_lifecycle(unsupported)
	var binding: SdkDataResult = sdk_config.validate_binding(context, _game_options)
	if not binding.ok:
		return binding
	if context.get("host_protocol", "") != "gw.host/v2" or str(context.get("release_id", "")).is_empty():
		return ResultScript.failure("WEB_HOST_SESSION_INVALID", "Host session requires a bound release", 400)
	var token := str(context.get("access_token", ""))
	var session_id := str(context.get("realtime_session_id", ""))
	var instance_id := str(context.get("client_instance_id", ""))
	var principal: Variant = context.get("principal")
	if (token.is_empty() and context.get("capability_abi") != "gw.capabilities/1") or session_id.is_empty() or instance_id.is_empty() or not principal is Dictionary or str(principal.get("user_id", "")).is_empty() or principal.get("client_instance_id", "") != instance_id or str(context.get("access_token_expires_at", "")).is_empty():
		return ResultScript.failure("WEB_HOST_SESSION_INVALID", "Host session identity is incomplete", 400)
	if not auth.realtime_session_id.is_empty() and (auth.realtime_session_id != session_id or auth.client_instance_id != instance_id or auth.principal.get("user_id", "") != principal.user_id or launch_context.get("release_id", "") != context.release_id):
		return ResultScript.failure("WEB_HOST_SESSION_REBOUND", "Restart the Module to change host identity", 409)
	var renewal: bool = auth.is_game_scoped_session() and not auth.realtime_session_id.is_empty()
	var configured: SdkDataResult = auth.configure_realtime_session(token, context)
	if not configured.ok:
		return configured
	var host_language: Variant = context.get("language", null)
	if host_language is String and not host_language.is_empty():
		i18n._receive_language(host_language)
	_identity_token = ""
	_identity_provider = Callable()
	_local_dev_data_game_id = ""
	_local_dev_data_session = {}
	_authenticated = true
	if not auth.is_expiring_within(0.0):
		_control_reauth_required = false
		if _control_recovery_terminal != null and _control_recovery_terminal.status_code == 401:
			_control_recovery_terminal = null
	var safe := _public_context(context)
	safe["player_id"] = str(principal.user_id)
	telemetry._receive_entry_context(context.merged({"player_id": str(principal.user_id)}, true))
	if renewal:
		for key in ["room_id", "game_session_id", "world_shard_id", "expected_runtime_epoch", "wake_if_dormant", "map_routing", "world_rejoin", "shard_policy"]:
			safe.erase(key)
	_merge_launch_context(safe)
	lobby.release_id = str(context.release_id)
	# Credential delivery is not a gameplay recovery owner. A failed entry may
	# have cleared its cached result while the host is renewing the same session.
	if renewal or not _initialization_requested or _initializing or _initialized != null:
		return ResultScript.success({"status": "host_session_ready"})
	return await initialize_game()

func provide_identity(heimdall_access_token: String, context: Dictionary = {}) -> SdkDataResult:
	var unsupported := _check_unsupported_host()
	if unsupported != null:
		return _fail_lifecycle(unsupported)
	if preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd").is_configured():
		return ResultScript.failure("AUTH_HOST_OWNED", "The runtime retains this launch credential", 403)
	if context.has("player_identity") or context.has("player_identity_protocol") or (auth.player_identity != null and auth.player_identity.mode == "opaque"):
		return ResultScript.failure("AUTH_HOST_OWNED", "Game identity requires a scoped host session", 403)
	if auth != null and auth.has_method("has_controlled_host") and auth.has_controlled_host():
		return ResultScript.failure("AUTH_HOST_OWNED", "Controlled host owns authentication", 403)
	if _shutdown_started or _lobby_cleanup != null:
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Identity delivery was cancelled", 409)
	if heimdall_access_token.strip_edges() == "":
		return _fail_lifecycle(ResultScript.failure("AUTH_TOKEN_REQUIRED", "Host must provide a valid identity", 401))
	var binding: SdkDataResult = sdk_config.validate_binding(context, _game_options)
	if not binding.ok:
		return _fail_lifecycle(binding)
	var instance_id := str(context.get("client_instance_id", "")).strip_edges()
	if not instance_id.is_empty() and instance_id != auth.client_instance_id:
		# Auth owns the instance; a live or pending session must keep that identity.
		if _authenticated or _initializing or _changing_identity or client.has_realtime_auth():
			return ResultScript.failure("AUTH_CLIENT_INSTANCE_LOCKED", "Restart the SDK to change an authenticated client instance", 409)
		auth.client_instance_id = instance_id
	# The host's selected instance survives the first identity delivery: it was
	# read from the launch context before any account was bound. Only a later
	# identity change must drop it, because it belonged to the previous player.
	var first_identity := _identity_token.is_empty() and not _authenticated
	var host_selection := {}
	if first_identity:
		for key in ["world_shard_id", "expected_runtime_epoch", "wake_if_dormant", "map_routing", "world_rejoin", "shard_policy"]:
			if launch_context.has(key): host_selection[key] = launch_context[key]
	if _identity_token != heimdall_access_token or _control_reauth_required:
		_control_reauth_required = false
		_control_recovery_terminal = null
		_identity_token = heimdall_access_token
		if not first_identity and _preview != null: _preview._retire()
		identity_generation += 1
		var identity_operation := identity_generation
		_invalidate_generation()
		_cancel_initialization()
		_changing_identity = true
		_authenticated = false
		_local_dev_data_session = {}
		client.network_region = null
		RegionSelector.clear_probe_cache(client)
		launch_context.erase("player_id")
		# Clear the old public owner before preparing a replacement source or
		# publishing credentials that a separate telemetry host can use.
		_write_telemetry_context({"player_id": ""}, true)
		auth.close()
		telemetry._replace_entry_context_identity(context, not first_identity, identity_generation)
		_publish_identity_credential(heimdall_access_token)
		for key in ["room_id", "game_session_id", "world_shard_id", "expected_runtime_epoch", "wake_if_dormant", "map_routing", "world_rejoin", "shard_policy"]:
			launch_context.erase(key)
		_returned_to_lobby = not first_identity and not (str(context.get("entry_source", "")) in ["party", "invite"])
		_lobby_return_revision += 1
		if first_identity and not host_selection.is_empty():
			launch_context.merge(host_selection, true)
		lobby.reset_session()
		party.reset()
		chat.reset()
		if is_instance_valid(online.provider) and online.provider.has_method("close_socket"):
			await online.provider.close_socket(1000, "identity_changed")
		if identity_operation != identity_generation or _shutdown_started:
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Identity delivery was superseded", 409)
		_changing_identity = false
	_identity_token = heimdall_access_token
	_publish_identity_credential(heimdall_access_token)
	var safe_context := _public_context(context)
	safe_context.erase("player_id")
	if context.get("local_development", false) == true and str(safe_context.get("release_id", "")) == "local":
		safe_context.erase("release_id")
	telemetry._receive_entry_context(context, identity_generation)
	_merge_launch_context(safe_context)
	lobby.release_id = str(launch_context.get("release_id", ""))
	if is_instance_valid(online.provider) and online.provider.has_method("resume_control") and not _control_recovery_active:
		online.provider.resume_control()
	if not _initialization_requested:
		if context.get("local_development", false) == true:
			var local_game_id := str(context.get("game_id", sdk_config.game_id)).strip_edges()
			if str(context.get("runtime_kind", "")) == "client_only":
				_local_dev_data_game_id = ""
				_local_dev_data_session = {}
				var local_opts := {
					"game_id": local_game_id,
					"release_id": "local",
					"local_development": true,
					"requested_scopes": ["telemetry:write", "player_storage:self"],
				}
				var exchanged: SdkDataResult = await auth.exchange_heimdall_access_token(heimdall_access_token, local_opts)
				if not exchanged.ok:
					return _fail_lifecycle(exchanged)
				_authenticated = true
				return exchanged
			# Match / World local development: keep Platform.auth and _authenticated
			# untouched so gameplay admission (multiplayer-profile / GameSession)
			# uses the real release session, while client Storage/Leaderboards
			# lazily exchange an isolated testing data token via _ensure_local_dev_data_token.
			_local_dev_data_game_id = local_game_id
			_local_dev_data_session = {}
			return ResultScript.success({"status": "identity_ready"})
		_local_dev_data_game_id = ""
		_local_dev_data_session = {}
		return ResultScript.success({"status": "identity_ready"})
	if context.get("local_development", false) == true and str(context.get("runtime_kind", "")) != "client_only":
		_local_dev_data_game_id = str(context.get("game_id", sdk_config.game_id)).strip_edges()
		_local_dev_data_session = {}
	else:
		_local_dev_data_game_id = ""
		_local_dev_data_session = {}
	return await initialize_game()

## Initializes the configured entry. Returns `LIFECYCLE_CANCELLED` if a
## concurrent lobby return prevents initialization.
## `LOBBY_CONTROL_RECOVERING` can also mean a previously cancelled Match
## must settle before a fresh automatic entry can start.
func initialize_game(options: Dictionary = {}) -> SdkDataResult:
	if _preview != null and _preview.blocks_entry():
		return ResultScript.failure("PREVIEW_NOT_RELEASED", "Wait for the host to reveal this instance", 409)
	var diagnostic: RefCounted = client.pre_entry_diagnostics if client != null else null
	var context := launch_context.duplicate()
	context.merge(options)
	var attempt: RefCounted = diagnostic.begin_attempt(context) if diagnostic != null and not _initializing else null
	var result: SdkDataResult = await _initialize_game_observed(options)
	if diagnostic != null: diagnostic.finish_attempt(attempt, "ok" if result.ok else EntryProbe.result_failure_reason(result))
	return result

func _initialize_game_observed(options: Dictionary = {}) -> SdkDataResult:
	if _client_replaced:
		return ResultScript.failure("CLIENT_REPLACED", "This game continued in another client", 409)
	if _shutdown_started:
		return ResultScript.failure("LIFECYCLE_CLOSED", "Platform is shutting down", 409)
	var unsupported := _check_unsupported_host()
	if unsupported != null:
		return _fail_lifecycle(unsupported)
	if _lobby_cleanup != null:
		if options.get("entry_mode") != "room_auto" or _lobby_cleanup.result == null:
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Lobby cleanup is still running", 409)
		var cleanup := _retry_solo_cleanup(false)
		if cleanup.result == null: await cleanup.finished
		var cleanup_result := cleanup.result
		if not cleanup_result.ok:
			return cleanup_result
		if not _cleanup_is_current(cleanup) or cleanup.return_requested:
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Automatic Match entry was cancelled during lobby cleanup", 409)
	if _control_recovery_active:
		return ResultScript.failure("LOBBY_CONTROL_RECOVERING", "Control recovery is already running", 409)
	var pre_entry_current: Callable = options.get("_world_profile_current", Callable())
	var reset_control_terminal := false
	if _control_recovery_terminal != null:
		if pre_entry_current.is_valid() and not pre_entry_current.call():
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
		if not _can_reset_world_control_terminal(options):
			return _control_recovery_terminal.copy()
		reset_control_terminal = true
	if options.get("entry_mode") == "room_auto" and online.provider is MultiplayerOnlineProvider \
			and online.provider._protocol.realtime._retired_match_play_in_flight():
		return ResultScript.failure("LOBBY_CONTROL_RECOVERING", "Waiting for the cancelled Match receipt", 409)
	# Validate every input even when initialization is cached; binding checks still apply.
	var requested_options := options if not options.is_empty() else _game_options
	if (launch_context.has("world_shard_id") or launch_context.has("expected_runtime_epoch") or launch_context.has("wake_if_dormant")) and str(requested_options.get("entry_mode", "")) != "session":
		return _fail_lifecycle(ResultScript.failure("WORLD_SELECTION_ENTRY_REQUIRED", "Host selection requires managed session entry", 409))
	var binding: SdkDataResult = sdk_config.validate_binding(launch_context, requested_options)
	if not binding.ok:
		return _fail_lifecycle(binding)
	var profile := str(requested_options.get("connection_profile", "advanced_materials_only"))
	if profile not in ["sdk_managed_transport", "sdk_managed_multiplayer", "advanced_materials_only"]:
		return _fail_lifecycle(ResultScript.failure("TRANSPORT_UNSUPPORTED", "Unsupported connection profile", 422))
	if reset_control_terminal:
		var preview_options := requested_options.duplicate(true)
		preview_options.erase("_from_control_recovery_wait")
		var preview_config: Dictionary = sdk_config.resolve(_public_context(launch_context), preview_options)
		if str(preview_config.get("game_id", "")) == "":
			return _fail_lifecycle(ResultScript.failure("INVALID_ARGUMENT", "Configure game_id"))
		var is_world_reset := str(options.get("entry_mode", "")) == "session" and bool(options.get("_world_entry", false))
		if not is_world_reset and _is_game_room_bootstrap_options(options) \
				and (_non_empty_session_value(preview_config.get("game_session_id", "")) \
					or _non_empty_session_value(preview_config.get("session_id", ""))):
			return _control_recovery_terminal.copy()
		var reset_refusal := _reset_world_control_terminal(options)
		if reset_refusal != null:
			return reset_refusal
	_initialization_requested = true
	if _initializing:
		if str(options.get("entry_mode", "")) == "session":
			# A pending initialization still owns its options and transport profile.
			# Retry this one-shot entry after it finishes; do not silently take over.
			return ResultScript.failure("INITIALIZATION_IN_PROGRESS", "Retry session entry after the current Platform initialization finishes", 409)
		var pending_operation := _initialization_operation
		await pending_operation.finished
		return pending_operation.result
	if _initialized != null and _initialized.ok and options.get("entry_mode") == "room_auto" \
			and (game.entry_mode != "room_auto" or int(_game_options.get("entry_owner", 0)) != int(options.get("entry_owner", 0))):
		var prior_owner := instance_from_id(int(_game_options.get("entry_owner", 0))) as Node
		if game.entry_mode == "room_auto" and is_instance_valid(prior_owner) and prior_owner.is_inside_tree() and not game._draining:
			return ResultScript.failure("MATCH_ENTRY_IN_PROGRESS", "Another automatic Match entry is still active", 409)
		# Retain authentication; the new owner still needs a fresh room/countdown.
		_initialized = null
	if str(options.get("entry_mode", "")) != "session" and _auto_connect_transport and (_transport_retry or lifecycle_state == "transport_connecting") and net_session.connection_context != null:
		return await _connect_runtime_transport()
	if _initialized != null and _initialized.ok:
		# A continuous entry owns its target after initialization. Retain that
		# explicit flow for later control recovery instead of replaying old rooms.
		if str(options.get("entry_mode", "")) == "session":
			_game_options = options.duplicate(true)
			_game_options.erase("_from_control_recovery_wait")
		# Reentry may switch from compatibility to managed startup without replaying room commands.
		if options.has("connection_profile"):
			_game_options["connection_profile"] = profile
			_auto_connect_transport = profile == "sdk_managed_transport"
			if _auto_connect_transport and net_session.connection_context != null:
				if net_session.state == "transport_connected":
					_on_transport_ready(net_session.transport_result)
				else:
					_connect_runtime_transport.call_deferred()
		return _initialized.copy()
	if not options.is_empty():
		_game_options = options.duplicate(true)
		_game_options.erase("_from_control_recovery_wait")
	var config: Dictionary = sdk_config.resolve(_public_context(launch_context), _game_options)
	lobby.release_id = str(config.get("release_id", ""))
	_auto_connect_transport = profile == "sdk_managed_transport" or (not _game_options.has("connection_profile") and bool(config.auto_connect_transport))
	_transport_connect_timeout = float(config.transport_connect_timeout)
	_transport_script = config.get("transport_script") as Script
	var configured_transport_scripts: Variant = config.get("transport_scripts", {})
	_transport_scripts = configured_transport_scripts.duplicate(true) if configured_transport_scripts is Dictionary else {}
	var configured_transport_options: Variant = config.get("transport_options", {})
	_transport_options = configured_transport_options.duplicate(true) if configured_transport_options is Dictionary else {}
	var configured_supported_transports: Variant = config.get("supported_transports", [])
	_supported_transports = configured_supported_transports.duplicate() if configured_supported_transports is Array else []
	if str(config.get("game_id", "")) == "":
		return _fail_lifecycle(ResultScript.failure("INVALID_ARGUMENT", "Configure game_id"))
	if _identity_token == "" and not client.has_realtime_auth() and not (auth.has_method("has_controlled_host") and auth.has_controlled_host()):
		_set_lifecycle_state("waiting_identity")
		return ResultScript.success({"status": "waiting_identity"})
	_init_attempt_seq += 1
	_initializing = true
	_initialization_config = config
	var operation := Pending.new()
	_initialization_operation = operation
	_run_initialization(config, _generation, operation)
	if (operation.result == null):
		await operation.finished
	return operation.result

func _run_initialization(config: Dictionary, generation: int, operation: RefCounted) -> void:
	var web_request := _web_request_id()
	var entry_current: Callable = _game_options.get("_world_profile_current", Callable())
	var result: SdkDataResult = await _initialize_game_flow(config, generation)
	if generation != _generation or _shutdown_started:
		result = ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
	if _initialization_operation != operation:
		return
	_initialization_operation = null
	_initializing = false
	_initialization_config = {}
	if entry_current.is_valid() and not entry_current.call():
		_retire_session_options(entry_current)
	if result.ok:
		_initialized = result.copy()
		if lifecycle_state not in ["connection_ready", "transport_connecting", "transport_ready", "error", "waiting_start", "waiting_runtime"]:
			_set_lifecycle_state("lobby_ready")
	elif not _shutdown_started and not _suppress_initialization_failure:
		_fail_lifecycle(result)
	if web_request != "" and web_request == _web_request_id():
		var result_status := str(result.data.get("status", "")) if result.data is Dictionary else ""
		if result_status != "waiting_identity":
			application.complete_web_initialization(result)
	initialization_finished.emit(result.copy())
	operation.complete(result)

func _cancel_initialization() -> void:
	if client != null and client.pre_entry_diagnostics != null: client.pre_entry_diagnostics.cancel_current()
	if _initialization_operation == null:
		return
	var operation := _initialization_operation
	_initialization_operation = null
	_initializing = false
	_initialization_config = {}
	var result := ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
	operation.complete(result)
	initialization_finished.emit(result.copy())

## Authenticate platform APIs without selecting a release, lobby or game server.
## Concurrent callers share the same identity operation and normal Auth renewal.
func ensure_identity(options: Dictionary = {}) -> SdkDataResult:
	if _shutdown_started or _changing_identity or not is_instance_valid(auth) or not is_instance_valid(client):
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Identity owner is unavailable", 409)
	var unsupported := _check_unsupported_host()
	if unsupported != null:
		return unsupported
	if _identity_operation != null:
		var pending := _identity_operation
		if pending.result == null: await pending.finished
		return pending.result
	if auth.has_method("has_controlled_host") and auth.has_controlled_host() and _authenticated and not auth.has_controlled_session():
		return ResultScript.failure("HOST_CLOSED", "Controlled identity was revoked", 409)
	if _authenticated or client.has_realtime_auth():
		var user_id := str(auth.principal.get("user_id", ""))
		if user_id.is_empty(): return ResultScript.failure("AUTH_PRINCIPAL_MISSING", "Authentication requires player identity", 502)
		launch_context["player_id"] = user_id
		return ResultScript.success({"principal": auth.principal.duplicate(true)})
	if _identity_token.is_empty() and not _identity_provider.is_valid() and not (auth.has_method("has_controlled_host") and auth.has_controlled_host()):
		return ResultScript.failure("AUTH_TOKEN_REQUIRED", "Host must provide a valid identity", 401)
	var operation := Pending.new()
	_identity_operation = operation
	_run_identity(options, _generation, operation)
	if operation.result == null: await operation.finished
	return operation.result

## Internal Runtime lookup; the protocol owns the remote path and profile decode.
func _read_own_profile() -> UserProfileResult:
	return await preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd").new(client).own_profile()

func _run_identity(options: Dictionary, generation: int, operation: RefCounted) -> void:
	_set_lifecycle_state("authenticating")
	if generation != _generation or _shutdown_started or _identity_operation != operation: return
	var result := await _authenticate(_identity_token, options)
	if _identity_operation != operation: return
	if generation != _generation or _shutdown_started:
		result = ResultScript.failure("LIFECYCLE_CANCELLED", "Identity initialization was cancelled", 409)
	if result.ok:
		var principal: Variant = result.data.get("principal", {})
		if not principal is Dictionary or str(principal.get("user_id", "")).is_empty():
			client.clear_realtime_access_token()
			result = ResultScript.failure("AUTH_PRINCIPAL_MISSING", "Authentication response is missing player identity", 502)
		else:
			_authenticated = true
			launch_context["player_id"] = str(principal.user_id)
			_publish_domain_event("identity_established", {"player_id": launch_context.player_id})
	if _identity_operation != operation: return
	_identity_operation = null
	operation.complete(result)

func _initialize_game_flow(config: Dictionary, generation: int) -> SdkDataResult:
	if _login_connection_warmup != null: _login_connection_warmup.stop()
	var initial_lobby_profile: Variant
	# Re-initialization (identity switch, resume, retry after a failed transport)
	# must not attribute the new round to the previous match: `identity_established`
	# and the other early events read `game.session_id/release_id` through
	# _telemetry_context(), so the stale connection has to go first.
	_reset_stale_connection_context()
	_update_telemetry_context({
		"game_id": str(config.get("game_id", "")),
		"player_id": str(config.get("player_id", "")),
		"session_id": "",
		"release_id": _client_only_release(),
	})
	var auth_options := {"include_socket_ticket": online.provider is MultiplayerOnlineProvider}
	var initial_profile_request := _initial_create_profile_request(config)
	if not initial_profile_request.is_empty(): auth_options["_initial_lobby_profile"] = initial_profile_request
	var initial_region_request := _initial_world_region_request(config)
	if not initial_region_request.is_empty(): auth_options["_initial_world_region_profile"] = initial_region_request
	var authenticated := await ensure_identity(auth_options)
	if generation != _generation or _shutdown_started:
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
	if not authenticated.ok: return authenticated
	if not initial_profile_request.is_empty(): initial_lobby_profile = authenticated.data.get("initial_lobby_profile")
	config["player_id"] = str(launch_context.get("player_id", ""))
	if config["player_id"] == "":
		return ResultScript.failure("AUTH_PRINCIPAL_MISSING", "Automatic entry requires the player identity returned by authentication", 401)
	if online.provider is MultiplayerOnlineProvider and str(config.get("game_session_id", "")).is_empty():
		client.network_region = null
		var regional_release := str(config.get("release_id", ""))
		if regional_release.is_empty():
			var resolved = await online.provider._protocol._select_published_release(str(config.game_id), "")
			if not resolved.ok: return ResultScript.new({}, resolved.status_code, resolved.error)
			regional_release = resolved.id
		var selected := await _select_initial_world_region(str(config.game_id), regional_release, generation, authenticated.data.get("initial_world_region_profile"))
		if not selected.ok: return ResultScript.new({}, selected.status_code, selected.error)
		if generation != _generation or _shutdown_started: return ResultScript.failure("LIFECYCLE_CANCELLED", "Regional selection was cancelled", 409)
		client.network_region = selected.selection
		# Retain selection for a later World entry without changing legacy room defaults.
		config["_resolved_client_release_id"] = regional_release
		if selected.selection != null:
			config["release_id"] = regional_release
			lobby.release_id = regional_release
			initial_lobby_profile = null
	_set_lifecycle_state("connecting_lobby")
	if is_instance_valid(online.provider) and online.provider.has_method("set_command_identity"):
		online.provider.set_command_identity(str(auth.principal.get("user_id", "")), auth.client_instance_id, auth.realtime_session_id)
	var connected: SdkDataResult = await _connect_initial_world_lobby(config, generation, initial_lobby_profile)
	if generation != _generation or _shutdown_started:
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
	if not connected.ok:
		if connected.error != null and connected.error.code in ["AUTH_CANCELLED", "LIFECYCLE_CANCELLED"]:
			return connected
		if online.provider is MultiplayerOnlineProvider and online.provider._protocol.realtime._initial_world_requires_replay():
			return ResultScript.failure("COMMAND_OUTCOME_UNKNOWN", "World entry recovery needs the original session and request", 503)
		if connected.error == null or not connected.error._requires_client_relaunch():
			_invalidate_realtime_auth()
		return connected
	if online.provider is MultiplayerOnlineProvider:
		var settled: SdkDataResult = await online.provider._protocol.realtime._settle_cancelled_initials()
		if generation != _generation or _shutdown_started:
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
		if not settled.ok: return settled
	game.configure(config)
	return await game.step("bootstrap")

func _initial_web_visibility() -> WebVisibility.Snapshot:
	if not OS.has_feature("web"): return WebVisibility.Snapshot.new()
	return application.web_visibility() if is_instance_valid(application) else WebVisibility.Snapshot.new()

func _select_initial_world_region(game_id: String, release_id: String, generation: int, initial_profile: Variant = null) -> RegionSelector.Outcome:
	var client_owner := client
	var auth_owner := auth
	var identity := int(auth.generation)
	var session_id := str(auth.realtime_session_id)
	var selected_url := client.base_url
	var host_release := str(launch_context.get("release_id", ""))
	var entry_current: Callable = _game_options.get("_world_profile_current", Callable())
	var cancelled := func() -> bool:
		return generation != _generation or _shutdown_started or _client_replaced or _client_conflict \
			or client != client_owner or auth != auth_owner or not is_instance_valid(client_owner) \
			or client.base_url != selected_url or int(auth.generation) != identity or str(auth.realtime_session_id) != session_id \
			or str(launch_context.get("release_id", "")) != host_release \
			or (entry_current.is_valid() and not entry_current.call())
	var recovery_deadline_msec := _lobby_recovery_region_deadline_msec if _lobby_recovery_owner == generation and _lobby_recovery_region_deadline_msec > 0 else 0
	for attempt in INITIAL_REGION_MAX_ATTEMPTS:
		while not cancelled.call() and _initial_web_visibility().hidden:
			if recovery_deadline_msec > 0 and Time.get_ticks_msec() >= recovery_deadline_msec:
				return RegionSelector._deadline_failure(recovery_deadline_msec)
			await get_tree().process_frame
		if cancelled.call(): return RegionSelector._failure("NETWORK_REGION_CANCELLED")
		if recovery_deadline_msec > 0 and Time.get_ticks_msec() >= recovery_deadline_msec:
			return RegionSelector._deadline_failure(recovery_deadline_msec)
		var before := _initial_web_visibility()
		var interrupted := func() -> bool: return cancelled.call() or before.interrupted_by(_initial_web_visibility())
		var selected := await RegionSelector.new().select(client_owner, game_id, release_id, launch_context, interrupted, initial_profile, session_id, recovery_deadline_msec)
		if cancelled.call(): return RegionSelector._failure("NETWORK_REGION_CANCELLED")
		var interrupted_read := selected.error != null and selected.error.code == "NETWORK_REGION_CANCELLED" and before.interrupted_by(_initial_web_visibility())
		var stopped_read := selected.error != null and selected.error.code == "RECOVERY_DEADLINE_MISSED" \
			and int(selected.error.details.get("local_processing_gap_msec", 0)) >= INITIAL_REGION_PROCESSING_GAP_MSEC
		if attempt + 1 == INITIAL_REGION_MAX_ATTEMPTS or selected.ok or not (interrupted_read or stopped_read) \
				or (recovery_deadline_msec > 0 and Time.get_ticks_msec() >= recovery_deadline_msec):
			return selected
		# Only initial reads are repeated. Retire the old HTTP cancellation before
		# starting one fresh selection budget; never replay a World entry command.
		initial_profile = null
		await get_tree().process_frame
	return RegionSelector._failure("NETWORK_REGION_CANCELLED")

func _connect_initial_world_lobby(config: Dictionary, generation: int, initial_profile: Variant) -> SdkDataResult:
	var provider: Variant = online.provider
	var assigned := str(config.get("game_session_id", ""))
	if assigned.is_empty(): assigned = str(launch_context.get("game_session_id", ""))
	if str(config.get("entry_mode", "")) != "session" or not assigned.is_empty() \
			or str(config.get("release_id", "")).strip_edges().is_empty() or not provider is MultiplayerOnlineProvider \
			or provider._connected or world == null or auth == null or client == null \
			or (auth.has_method("has_controlled_host") and auth.has_controlled_host()):
		return await _connect_initial_lobby(generation, _initial_profile_options(config), initial_profile)
	var stage_world_entry: Callable = _game_options.get("_stage_initial_world_entry", Callable())
	if stage_world_entry.is_valid() and stage_world_entry.call(provider, config):
		return await _connect_initial_lobby(generation, _initial_profile_options(config), initial_profile)
	var scope := WorldProfileScope.new()
	var client_owner := client
	var auth_owner := auth
	var lobby_owner: Variant = lobby
	var online_owner := online
	var selected_release := str(config.get("release_id", ""))
	var selected_url := client.base_url if client != null else ""
	var identity := int(auth.generation) if auth != null else -1
	var selected_user := str(auth.principal.get("user_id", "")) if auth != null and auth.get("principal") is Dictionary else ""
	var selected_session := str(auth.get("realtime_session_id")) if auth != null and auth.get("realtime_session_id") is String else ""
	var selected_client_id := str(auth.get("client_instance_id")) if auth != null and auth.get("client_instance_id") is String else ""
	var selected_region: NetworkRegionSelection = client.network_region
	var region_id := selected_region.id if selected_region != null else ""
	var region_version := selected_region.version if selected_region != null else ""
	var region_game_id := selected_region.game_id if selected_region != null else ""
	var region_release_id := selected_region.release_id if selected_region != null else ""
	var entry_current: Callable = _game_options.get("_world_profile_current", Callable())
	var current := func() -> bool:
		var current_user := str(auth.principal.get("user_id", "")) if auth != null and auth.get("principal") is Dictionary else ""
		var current_session := str(auth.get("realtime_session_id")) if auth != null and auth.get("realtime_session_id") is String else ""
		var current_client_id := str(auth.get("client_instance_id")) if auth != null and auth.get("client_instance_id") is String else ""
		return generation == _generation and not _shutdown_started and is_instance_valid(client_owner) \
			and client == client_owner and provider._profile_client == client_owner and client.base_url == selected_url and lobby == lobby_owner and str(lobby.release_id) == selected_release \
			and auth == auth_owner and auth != null and int(auth.generation) == identity \
			and current_user == selected_user and current_session == selected_session and current_client_id == selected_client_id \
			and client.network_region == selected_region \
			and (selected_region == null or (selected_region.id == region_id and selected_region.version == region_version and selected_region.game_id == region_game_id and selected_region.release_id == region_release_id)) \
			and is_instance_valid(online_owner) and online == online_owner and online.provider == provider \
			and (not entry_current.is_valid() or entry_current.call()) \
			and (scope.socket_generation < 0 or (provider is MultiplayerOnlineProvider and provider._protocol.realtime.generation == scope.socket_generation))
	var world_prefetch := world._prepare_entry_prefetch(str(config.get("game_id", "")), str(config.get("release_id", "")), current)
	var result := await _connect_initial_lobby(generation, _initial_profile_options(config), initial_profile, world_prefetch)
	if world_prefetch != null:
		scope.socket_generation = provider._protocol.realtime.generation
		world._finish_entry_prefetch(world_prefetch, result.ok and current.call())
	return result

## Only a fixed release can be safely paired with the login response. Unknown
## releases and controlled-host identity retain the normal demand read.
func _initial_world_region_request(config: Dictionary) -> Dictionary:
	if not online.provider is MultiplayerOnlineProvider or not str(config.get("game_session_id", "")).is_empty(): return {}
	var game_id := str(config.get("game_id", ""))
	var release_id := str(config.get("release_id", ""))
	if game_id.is_empty() or release_id.is_empty(): return {}
	return {"game_id": game_id, "release_id": release_id}

func _initial_create_profile_request(config: Dictionary) -> Dictionary:
	if client.network_region != null: return {}
	if not lobby is LobbyService or not online.provider is MultiplayerOnlineProvider or not online.provider._protocol.realtime._owns_transport or not lobby.current_room.is_empty() or online.provider._connected or not online.provider._protocol.realtime._recovery_commands.is_empty():
		return {}
	if not str(config.get("room_id", "")).is_empty() or not str(launch_context.get("room_id", "")).is_empty(): return {}
	var options := _initial_profile_options(config)
	if options.is_empty() or lobby.release_id.is_empty(): return {}
	for key in options:
		if key not in ["game_id", "release_id"]: return {}
	if options.has("release_id") and options.release_id != lobby.release_id: return {}
	return {"game_id": str(options.game_id), "release_id": lobby.release_id}

func _initial_profile_options(config: Dictionary) -> Dictionary:
	var assigned_session := str(config.get("game_session_id", ""))
	if assigned_session.is_empty():
		assigned_session = str(launch_context.get("game_session_id", ""))
	if str(config.get("entry_mode", "")) != "room_auto" or not assigned_session.is_empty():
		return {}
	var options: Dictionary = config.get("lobby_options", {}).duplicate(true)
	if str(options.get("game_id", "")) == "":
		options["game_id"] = str(config.get("game_id", ""))
		if options.game_id.is_empty():
			options["game_id"] = str(launch_context.get("game_id", ""))
	return options

## The recovery worker already owns its retry budget. Only first entry adds
## retries here; every protocol connection obtains a fresh one-shot ticket.
func _connect_initial_lobby(generation: int, profile_options: Dictionary = {}, initial_profile: Variant = null, world_prefetch: PlatformWorldService.EntryPrefetch = null) -> SdkDataResult:
	var profile_owner: LobbyService = lobby if lobby is LobbyService else null
	var prefetch: LobbyService.ProfilePrefetch
	if profile_owner != null:
		prefetch = profile_owner._prepare_profile_prefetch(profile_options, initial_profile)
	var result := await _connect_initial_lobby_attempts(generation, profile_owner, prefetch, world_prefetch)
	if profile_owner != null:
		profile_owner._finish_profile_prefetch(prefetch, result.ok and generation == _generation and not _shutdown_started and lobby == profile_owner)
	return result

func _connect_initial_lobby_attempts(generation: int, profile_owner: LobbyService, prefetch: LobbyService.ProfilePrefetch, world_prefetch: PlatformWorldService.EntryPrefetch = null) -> SdkDataResult:
	var attempts := 1 if _lobby_recovery_owner != -1 else lobby_reconnect_delays.size() + 1
	var entry_current: Callable = _game_options.get("_world_profile_current", Callable())
	var cancelled := func() -> bool:
		return generation != _generation or _shutdown_started or (entry_current.is_valid() and not entry_current.call())
	var result := ResultScript.failure("WEBSOCKET_CONNECT_FAILED", "Lobby connection failed")
	for attempt in range(attempts):
		if cancelled.call():
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
		if attempt > 0:
			var delay := float(lobby_reconnect_delays[attempt - 1])
			if delay > 0.0:
				await get_tree().create_timer(delay).timeout
			if cancelled.call():
				return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
		_publish_domain_event("lobby_connect_started", {"attempt": attempt + 1, "max_attempts": attempts})
		if cancelled.call():
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
		if world_prefetch != null and world != null:
			world._start_entry_prefetch(world_prefetch)
		if profile_owner != null:
			profile_owner._start_profile_prefetch(prefetch)
		if cancelled.call():
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
		var connect_auth_generation: int = auth.generation if auth != null else 0
		var connect_provider: Variant = online.get("provider") if online != null else null
		var connect_region: Variant = client.get("network_region") if client != null else null
		var connect_region_id: String = str(connect_region.id) if connect_region != null else ""
		var connect_world_generation: int = world.context_generation() if world != null else -1
		var staged_world: RefCounted = connect_provider._protocol.realtime._initial_world_entry \
			if connect_provider is MultiplayerOnlineProvider else null
		result = await online.connect_socket()
		if cancelled.call():
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
		if auth != null and auth.generation != connect_auth_generation:
			if staged_world != null and connect_provider is MultiplayerOnlineProvider:
				connect_provider._protocol.realtime._clear_initial_world_entry(staged_world)
			return ResultScript.failure("AUTH_CANCELLED", "Identity changed during lobby connection", 409)
		var current_region: Variant = client.get("network_region") if client != null else null
		var current_region_id: String = str(current_region.id) if current_region != null else ""
		if online == null or online.get("provider") != connect_provider \
				or current_region_id != connect_region_id \
				or (staged_world != null and world != null and world.context_generation() != connect_world_generation):
			if staged_world != null and connect_provider is MultiplayerOnlineProvider:
				connect_provider._protocol.realtime._clear_initial_world_entry(staged_world)
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Connection ownership changed during lobby connection", 409)
		if result.ok:
			return result
		if staged_world != null and staged_world.terminal_close_error != null:
			return staged_world.terminal_close_error.copy()
		# A stopped initial socket-ticket request has issued no World command.
		# The protocol retired it before returning. Obtain one fresh ticket;
		# control recovery and ordinary network deadlines retain their budgets.
		if attempt == 0 and _lobby_recovery_owner == -1 and result.error != null \
				and result.error.code == "RECOVERY_DEADLINE_MISSED" \
				and int(result.error.details.get("local_processing_gap_msec", 0)) >= INITIAL_AUTH_PROCESSING_GAP_MSEC:
			continue
		if result.error.code not in ["WEBSOCKET_CONNECT_TIMEOUT", "WEBSOCKET_CONNECT_FAILED", "WEBSOCKET_CLOSED"]:
			return result
	return result

func _on_connection_ready(result: SdkDataResult) -> void:
	if _client_replaced: return
	if _shutdown_started or _lobby_cleanup != null:
		return
	var key := AgentContract.connection_key(result.data)
	if key == "" or key != game.current_connection_key():
		return
	managed_connection_result = null
	var data: Dictionary = result.data if result.data is Dictionary else {}
	_update_telemetry_context({
		"session_id": str(data.get("session_id", "")),
		"release_id": str(data.get("release_id", "")),
	})
	_set_lifecycle_state("connection_ready")
	connection_ready.emit(result.copy())
	if _auto_connect_transport:
		_connect_runtime_transport.call_deferred()

func _connect_runtime_transport() -> SdkDataResult:
	if _shutdown_started or _lobby_cleanup != null or net_session.connection_context == null:
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Connection was cancelled", 409)
	if net_session.state == "transport_connected":
		return net_session.transport_result.copy()
	if _transport_retry:
		game.renew_transport_generation()
		_transport_retry = false
	_set_lifecycle_state("transport_connecting")
	var options := {"connect_timeout": _transport_connect_timeout, "transport_options": _transport_options}
	if _transport_script != null:
		options["transport_script"] = _transport_script
	if not _transport_scripts.is_empty():
		options["transport_scripts"] = _transport_scripts
	if not _supported_transports.is_empty():
		options["supported_transports"] = _supported_transports
	return await net_session.connect_transport(self, options)

func _on_transport_ready(result: SdkDataResult) -> void:
	if _client_replaced: return
	if _shutdown_started or _lobby_cleanup != null or net_session.state != "transport_connected":
		return
	if str(_game_options.get("connection_profile", "advanced_materials_only")) == "sdk_managed_transport" and not is_managed_connection_current(result):
		return
	_transport_retry = false
	if (_initialized == null):
		_initialized = result.copy()
	if not _control_recovery_active and _control_recovery_terminal == null:
		_set_lifecycle_state("transport_ready")
	transport_ready.emit(result.copy())
	if is_managed_connection_current(result):
		# The gate checks identity, the complete connection key and transport before delivering current material.
		managed_connection_result = game.connection_result.copy()
		managed_connection_ready.emit(managed_connection_result)

func _on_transport_failed(result: SdkDataResult) -> void:
	if _client_replaced: return
	if _shutdown_started or _lobby_cleanup != null:
		return
	managed_connection_result = null
	_transport_retry = true
	_fail_lifecycle(result)

func _on_game_state_changed(value: String) -> void:
	if _client_replaced: return
	if _control_recovery_active or _control_recovery_terminal != null:
		return
	if value in ["lobby_ready", "waiting_start", "waiting_runtime", "failed"]:
		_clear_telemetry_connection_context()
	if not _shutdown_started and _lobby_cleanup == null and value in ["lobby_ready", "waiting_start", "waiting_runtime"]:
		_set_lifecycle_state(value)

func _on_world_left(world_shard_id: String) -> void:
	if world.current_snapshot != null: return
	var source: Variant = online.provider
	var lifecycle_generation := _generation
	var provider_generation: int = online._provider_generation
	var auth_generation: int = auth.generation
	var current_game: RefCounted = game
	var game_generation: int = current_game.lifecycle_generation
	var recovering := _world_control_owner != null or lifecycle_state in ["reconnecting_world_control", "world_control_degraded", "world_control_unavailable"]
	# A transfer can own a paused healthy connection without a World recovery
	# owner/state. Its explicit departure still invalidates cached initialization.
	if not world_shard_id.is_empty() and is_instance_valid(source) and source.has_method("_world_transfer_realtime"):
		recovering = recovering or source._world_transfer_realtime().mutations_paused
	var world_generation := world.context_generation()
	var current := func() -> bool:
		return _generation == lifecycle_generation and online.provider == source and online._provider_generation == provider_generation \
			and auth.generation == auth_generation and world.context_generation() == world_generation and world.current_snapshot == null
	if recovering:
		# Departure retires the control connection even while gameplay was healthy.
		_initialized = null
		_world_control_pause = null
		_world_control_queued = null
		if _world_control_owner != null: _finish_world_control(_world_control_owner)
		# Acknowledgement closes the departure socket. A disconnected
		# listener can immediately own a new handshake on the same provider.
		var closing := WorldControlRecoveryOwner.new(lifecycle_generation, world_generation, provider_generation)
		_capture_control_binding(closing)
		var cancelling := _control_cancelling
		_control_cancelling = true
		if is_instance_valid(source) and source.has_method("cancel_control_attempt"):
			if closing.socket_id != 0: closing.socket_generation += 1
			source.cancel_control_attempt()
		_control_cancelling = cancelling
		if not current.call(): return
		if _control_socket_current(closing) and is_instance_valid(source) and source.has_method("resume_control"):
			source.resume_control()
	if not current.call() or game != current_game or current_game.lifecycle_generation != game_generation: return
	current_game._end_world_visit(world_shard_id, current)
	if recovering and not _shutdown_started and current.call():
		_set_lifecycle_state("world_left")

func _on_control_diagnostic(properties: Dictionary) -> void:
	var data := properties.duplicate(true)
	data["lifecycle_generation"] = _generation
	data["lifecycle_state"] = lifecycle_state
	data["client_instance_id"] = auth.client_instance_id
	data["realtime_session_id"] = auth.realtime_session_id
	data["game_id"] = sdk_config.game_id
	data["release_id"] = str(game._config.get("release_id", ""))
	data["game_state"] = game.state
	data["net_session_id"] = net_session.session_id
	data["net_session_state"] = net_session.state
	var snapshot := world.current_snapshot
	data["has_world_snapshot"] = snapshot != null
	if snapshot != null:
		data["world_shard_id"] = snapshot.world_shard_id
		data["runtime_epoch"] = snapshot.runtime_epoch
	# Defer publication so diagnostic subscribers cannot reenter protocol work.
	_publish_domain_event.call_deferred("lobby_control_diagnostic", data)

static func _non_empty_session_value(value: Variant) -> bool:
	return value != null and not str(value).strip_edges().is_empty()

static func _is_game_room_bootstrap_options(options: Dictionary) -> bool:
	return str(options.get("entry_mode", "")) == "session" \
		and bool(options.get("_game_room_bootstrap", false)) \
		and str(options.get("connection_profile", "")) == "advanced_materials_only" \
		and not _non_empty_session_value(options.get("session_id", "")) \
		and not _non_empty_session_value(options.get("game_session_id", ""))

func _has_inherited_match_session_target() -> bool:
	if _non_empty_session_value(launch_context.get("game_session_id", "")) \
			or _non_empty_session_value(launch_context.get("session_id", "")):
		return true
	if sdk_config != null and _non_empty_session_value(sdk_config.get("game_session_id")):
		return true
	return false

func _managed_world_entry() -> bool:
	return _game_options.get("entry_mode") == "session" and bool(_game_options.get("_world_entry", false))

func _game_room_bootstrap_entry() -> bool:
	return _is_game_room_bootstrap_options(_game_options)

# A retired World can share its socket with longer-lived Lobby services.
# Only the built-in provider can confirm that no command awaits a receipt.
func _world_owns_control_alone(source: Variant) -> bool:
	return _managed_world_entry() and lobby.current_room.is_empty() \
		and party.current_party.is_empty() and chat.current_channel.is_empty() \
		and source is MultiplayerOnlineProvider and source._protocol.realtime.command_outcomes().is_empty()

func _session_control_owns_alone(source: Variant) -> bool:
	return (_managed_world_entry() or _game_room_bootstrap_entry()) and lobby.current_room.is_empty() \
		and party.current_party.is_empty() and chat.current_channel.is_empty() \
		and source is MultiplayerOnlineProvider and source._protocol.realtime.command_outcomes().is_empty()

func _on_lobby_disconnected() -> void:
	if _client_replaced: return
	var source: Variant = online.provider
	if is_instance_valid(source) and source.has_method("_world_transfer_realtime"):
		var transfer_owner: WeakRef = source._world_transfer_realtime().world_transfer_control_owner
		var entry: Node = transfer_owner.get_ref() if transfer_owner != null else null
		if is_instance_valid(entry) and not entry.is_queued_for_deletion() and entry._transfer_current(entry._transfer_id):
			source.pause_control()
			return
	if _shutdown_started or _changing_identity or _control_cancelling or _lobby_cleanup != null:
		return
	var snapshot := world.current_snapshot
	var world_id := snapshot.world_shard_id if snapshot != null else ""
	# Explicit departure can lose control both before and after sending leave.
	# Gameplay may already be gone, and World.leave invalidates pending reads.
	# Neither disconnect should start lobby recovery for the retired session.
	if not world_id.is_empty() and not _initializing and _initialized == null and _terminal_world_control() != null:
		return
	if not world_id.is_empty() and net_session.session_id == "world:" + world_id:
		if not _world_recovery_current(_generation, world.context_generation(), online._provider_generation): return
		var scope := WorldControlRecoveryOwner.new(_generation, world.context_generation(), online._provider_generation)
		scope.requires_pause = true
		_world_control_pause = scope
		if is_instance_valid(online.provider) and online.provider.has_method("pause_control"):
			online.provider.pause_control()
		_set_lifecycle_state("reconnecting_world_control")
		_start_queued_world_control.call_deferred(scope)
		return
	# Peer teardown can precede the socket close. A pending first entry still
	# owns its control barrier, even after world_enter returned a snapshot.
	if net_session.session_id.is_empty() and not _initializing and _world_owns_control_alone(source):
		var current: Callable = _game_options.get("_world_profile_current", Callable())
		if not current.is_valid() or not current.call() or not game.current_connection_key().is_empty():
			if world_id.is_empty():
				_initialized = null
				# A draining node can reject an idle heartbeat after confirmed
				# leave. The rejection pauses writes before the heartbeat closes
				# the socket. Only the close can retire that unowned pause.
				var wire: RefCounted = source._protocol.realtime
				if wire._closed and wire.mutations_paused and wire.terminal_control_error == null \
						and wire.world_transfer_control_owner == null and _world_control_pause == null and _world_control_owner == null \
						and not _control_recovery_active and _control_recovery_terminal == null:
					source.resume_control()
			else:
				_retire_disconnected_world_control(WorldControlRecoveryOwner.new(_generation, world.context_generation(), online._provider_generation))
			return
	if is_instance_valid(online.provider) and online.provider.has_method("restore_control") and _initialization_requested and client.has_realtime_auth():
		if _control_recovery_active or _control_recovery_terminal != null:
			return
		# Control loss has its own work on the existing generation. Invalidating
		# the application generation here would cancel the healthy gameplay peer.
		_control_recovery_active = true
		_control_recovery_started_msec = Time.get_ticks_msec()
		_control_recovery_deadline_msec = _control_recovery_started_msec + CONTROL_RECOVERY_WINDOW_MSEC
		_control_recovery_deadline_missed = false
		_control_recovery_auth_generation = auth.generation
		# The first socket can close before game.configure commits initialization.
		var recovery_config: Dictionary = _initialization_config if _initializing else game._config
		_control_recovery_game_id = str(recovery_config.get("game_id", game.game_id))
		_control_recovery_release_id = str(recovery_config.get("release_id", lobby.release_id))
		if _initializing:
			_control_recovery_release_id = str(recovery_config.get("_resolved_client_release_id", _control_recovery_release_id))
		var recovery_generation := _generation
		_cancel_initialization()
		if recovery_generation != _generation or _shutdown_started:
			return
		lobby.suspend_control()
		online.provider.pause_control()
		_set_lifecycle_state("recovering_lobby_control")
		_publish_domain_event("lobby_control_recovery_started", {"detect_msec": _control_recovery_started_msec, "deadline_msec": _control_recovery_deadline_msec})
		_lobby_recovery_queued = _generation
		_recover_lobby_connection.call_deferred(_generation)
		return
	# The gameplay transport (Direct WebRTC / ENet) does not depend on the lobby
	# socket once it is connected. Tearing it down here would drop every player at
	# once whenever the lobby service restarts or rolls out. Keep the match
	# running and run the usual lobby recovery once the match transport ends.
	# This is intended even for a long match: the lobby stays stale until the
	# player leaves or the match ends, and either ends the transport.
	if net_session.state == "transport_connected":
		if not _lobby_loss_deferred:
			_lobby_loss_deferred = true
			net_session.state_changed.connect(_on_session_state_after_lobby_loss)
			SdkLog.warn("platform", "Lobby connection lost during a match; keeping the match transport")
			_publish_domain_event("lobby_loss_deferred", {"session_state": net_session.state})
		return
	_invalidate_generation()
	_transport_retry = false
	_invalidate_realtime_auth()
	net_session.close_transport("lobby_disconnected")
	_cancel_initialization()
	var room_id := str(lobby.current_room.get("room_id", ""))
	if room_id != "":
		_game_options["entry_mode"] = "room_join"
		_game_options["room_id"] = room_id
	game.cancel_connection()
	_clear_telemetry_connection_context()
	lobby.reset_session()
	party.reset()
	chat.reset()
	_initialized = null
	_set_lifecycle_state("connecting_lobby")
	_lobby_recovery_queued = _generation
	_recover_lobby_connection.call_deferred(_generation)

## Transfer observations validate the next binding, not the retired source Visit.
## Retire the old reader before it can close or unpause the transfer's socket.
func _handoff_world_control_to_transfer() -> void:
	_world_control_pause = null
	_world_control_queued = null
	if _world_control_owner != null: _finish_world_control(_world_control_owner)
	world.cancel_pending()
	var source: Variant = online.provider
	var cancelling := _control_cancelling
	_control_cancelling = true
	# Pending I/O can synchronously publish identity/provider replacement. Fence
	# the captured connection first; never pause a replacement after callbacks.
	if is_instance_valid(source) and source.has_method("pause_control"):
		source.pause_control()
	if is_instance_valid(source) and source.has_method("cancel_control_attempt"):
		source.cancel_control_attempt(false)
	_control_cancelling = cancelling

func _recover_world_control(recovery_generation: int, background := false) -> void:
	var world_generation := world.context_generation()
	var provider_generation: int = online._provider_generation
	var owner := WorldControlRecoveryOwner.new(recovery_generation, world_generation, provider_generation)
	if not _world_recovery_current(recovery_generation, world_generation, provider_generation): return
	if _world_control_owner != null:
		if not _world_control_owner.same_scope(owner) or _world_control_owner.validated:
			# Retain the actual pause token so teardown can revoke a deferred start.
			_world_control_queued = _world_control_pause if _world_control_pause != null and _world_control_pause.same_scope(owner) else owner
		return
	owner.background = background
	owner.gameplay_connected = _world_gameplay_connected()
	if owner.gameplay_connected: owner.gameplay_scope = _world_gameplay_scope()
	_world_control_owner = owner
	_world_recovery_in_progress = true
	# Replacements have their own budget. Only validated World refresh can
	# reset attempts within an admitted scope. Rate spacing survives refresh.
	if _world_control_policy_scope == null or not _world_control_policy_scope.same_scope(owner):
		_world_control_policy = RecoveryPolicy.new()
		_world_control_policy_scope = owner
	var started := _world_control_now_msec()
	if not background:
		owner.stable_msec = _world_control_policy.disconnected(started)
	owner.carried_attempts = _world_control_policy.fast_attempts
	owner.deadline_msec = started + RecoveryPolicy.FAST_WINDOW_MSEC
	_arm_world_control_deadline(owner)
	var attempt := 0
	var server_delay := 0
	var last_result: SdkResult
	var stop_reason := "retry_disabled"
	while attempt == 0 or not lobby_reconnect_delays.is_empty():
		if not _world_recovery_current(recovery_generation, world_generation, provider_generation):
			_finish_world_control(owner)
			return
		if background and attempt > 0:
			stop_reason = "background_probe"
			break
		if not background and not lobby_reconnect_delays.is_empty():
			var delay := _world_control_retry_delay(owner, server_delay)
			# The policy now owns this reply's absolute floor, even if a
			# later renewal fails before there is another socket reply.
			server_delay = 0
			if delay < 0:
				stop_reason = "retry_budget"
				break
			if not await _wait_for_control_probe(owner, delay):
				_finish_world_control(owner)
				return
		if _world_control_deadline_expired(owner): return
		var now := _world_control_now_msec()
		if not background and owner.gameplay_connected and now + RecoveryPolicy.ATTEMPT_WINDOW_MSEC > owner.deadline_msec:
			# The slot is due but the transport cannot get a complete attempt.
			# Only a live gameplay owner can carry it to a background probe.
			owner.pending_probe_msec = now
			await _handoff_due_probe(owner)
			return
		owner.pending_probe_msec = 0
		_world_control_policy.dispatched(now)
		attempt += 1
		owner.attempts = attempt
		owner.stage = "connect"
		var attempt_deadline := mini(owner.deadline_msec, now + RecoveryPolicy.ATTEMPT_WINDOW_MSEC)
		var current_attempt := func() -> bool:
			return _world_control_owner == owner and not owner.deferred \
				and _world_recovery_current(recovery_generation, world_generation, provider_generation) \
				and _world_control_now_msec() < attempt_deadline
		if _session_is_host_owned() and auth.is_expiring_within(0.0) and not _world_control_policy.renewal_attempted:
			owner.stage = "renew"
			var pre_renewed: SdkDataResult = await _recover_realtime_auth(auth.access_token, {
				"deadline_msec": attempt_deadline, "cancelled": func() -> bool: return not current_attempt.call(),
			})
			last_result = pre_renewed
			if _world_control_deadline_expired(owner, pre_renewed): return
			if not _world_recovery_current(recovery_generation, world_generation, provider_generation):
				_finish_world_control(owner)
				return
			_world_control_policy.renewal_attempted = pre_renewed.ok
			_authenticated = bool(pre_renewed.ok)
			if not pre_renewed.ok:
				if _world_control_terminal(pre_renewed):
					stop_reason = "refused"
					break
				server_delay = maxi(server_delay, RetryAfter.from_result(pre_renewed))
				continue
			owner.stage = "connect"
		var attempted_token: String = str(auth.access_token)
		var connected: SdkDataResult = await online._connect_world_control(attempt_deadline)
		last_result = connected
		if _world_control_deadline_expired(owner, connected): return
		if not _world_recovery_current(recovery_generation, world_generation, provider_generation):
			_finish_world_control(owner)
			return
		server_delay = RetryAfter.from_result(connected)
		if not current_attempt.call(): continue
		if not connected.ok:
			if connected.status_code == 401 and (not _identity_token.is_empty() or _session_is_host_owned()):
				if _world_control_policy.renewal_attempted:
					stop_reason = "refused"
					break
				owner.stage = "renew"
				var authenticated: SdkDataResult = await _recover_realtime_auth(attempted_token, {
					"deadline_msec": attempt_deadline, "cancelled": func() -> bool: return not current_attempt.call(),
				})
				last_result = authenticated
				if _world_control_deadline_expired(owner, authenticated): return
				if not _world_recovery_current(recovery_generation, world_generation, provider_generation):
					_finish_world_control(owner)
					return
				_world_control_policy.renewal_attempted = authenticated.ok
				_authenticated = bool(authenticated.ok)
				if not authenticated.ok:
					if _world_control_terminal(authenticated):
						stop_reason = "refused"
						break
					server_delay = maxi(server_delay, RetryAfter.from_result(authenticated))
			elif _world_control_terminal(connected, true):
				stop_reason = "refused"
				break
			continue
		owner.stage = "snapshot"
		var refreshed: SdkWorldResult = await world._restore_control_snapshot(
			current_attempt, str(auth.principal.get("user_id", "")), auth.client_instance_id, attempt_deadline)
		if _world_control_deadline_expired(owner, refreshed): return
		if not _world_recovery_current(recovery_generation, world_generation, provider_generation):
			_finish_world_control(owner)
			return
		if refreshed.ok:
			owner.validated = true
			_world_control_pause = null
			if is_instance_valid(online.provider) and online.provider.has_method("resume_control"):
				online.provider.resume_control()
			_world_control_policy.confirmed(_world_control_now_msec())
			_set_lifecycle_state("world_control_ready")
			if _world_recovery_current(recovery_generation, world_generation, provider_generation):
				_publish_domain_event("world_control_recovered", {"attempt": attempt})
			_finish_world_control(owner)
			return
		last_result = refreshed
		if current_attempt.call() and _world_control_terminal(refreshed, true):
			stop_reason = "refused"
			break
		server_delay = RetryAfter.from_result(refreshed)
	if stop_reason == "refused": _fail_world_control(owner, last_result, stop_reason)
	else: _defer_world_control(owner, last_result, stop_reason, server_delay)

func _world_control_retry_delay(owner: WorldControlRecoveryOwner, server_delay: int) -> int:
	var now := _world_control_now_msec()
	_world_control_policy.respect_floor(now, server_delay)
	var delay := _world_control_policy.next_delay_msec(now, lobby_reconnect_delays, server_delay)
	var slow := delay < 0
	if slow:
		# A stale snapshot cannot authorize degraded play. An installed peer
		# can still recover in this round at the existing slow probe rate.
		if now >= owner.deadline_msec or not owner.gameplay_connected or not _world_gameplay_connected():
			return -1
		if _world_gameplay_can_degrade(): return -1
		delay = _world_control_policy.route_delay_msec(now)
		if now + delay >= owner.deadline_msec:
			# Wait only for the cutoff. Keep the slot in case gameplay recovers.
			owner.pending_probe_msec = now + delay
			return owner.deadline_msec - now
	_publish_domain_event("world_control_retry_scheduled", {
		"delay_msec": delay, "attempt": owner.attempts + 1, "slow": slow,
		"carried_attempts": owner.carried_attempts, "stable_ms": owner.stable_msec,
	})
	return delay

func _handoff_due_probe(owner: WorldControlRecoveryOwner) -> void:
	# Until the original cutoff, observe the same peer without starting I/O.
	# An expired or replaced owner cannot consume the pending slot.
	owner.observing_route = true
	while not _world_control_deadline_expired(owner):
		if _world_gameplay_can_degrade():
			_defer_world_control(owner, null, "retry_budget")
			return
		var remaining := owner.deadline_msec - _world_control_now_msec()
		if not await _wait_for_control_probe(owner, mini(100, remaining)):
			_finish_world_control(owner)
			return

func _defer_world_control(owner: WorldControlRecoveryOwner, result: SdkResult = null, reason := "deadline", server_delay := 0) -> void:
	if _world_control_owner != owner or owner.deferred: return
	if not _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation):
		_finish_world_control(owner)
		return
	if not owner.gameplay_scope.is_empty() and owner.gameplay_scope != _world_gameplay_scope():
		_finish_world_control(owner)
		return
	var wait_for_route := not _world_gameplay_can_degrade()
	if wait_for_route and (reason not in ["deadline", "background_probe"] or owner.gameplay_scope.is_empty() \
			or owner.gameplay_scope != _world_gameplay_scope(true)):
		owner.defer_reason = reason
		_fail_world_control(owner, result, "gameplay_unavailable")
		return
	# Fence this round before cancelling pending control I/O. Gameplay, confirmed
	# membership and the World generation remain owned by the running session.
	owner.clear_deadline_timer()
	owner.deferred = true
	_world_control_policy.respect_floor(_world_control_now_msec(), server_delay)
	if is_instance_valid(online.provider) and online.provider.has_method("cancel_control_attempt"):
		_control_cancelling = true
		online.provider.cancel_control_attempt(false)
		_control_cancelling = false
	if _world_control_owner != owner: return
	if wait_for_route:
		# Control I/O is already fenced. Observe only the independent gameplay
		# owner. Early degradation can precede the first stalled snapshot.
		# A later isolated probe has no remaining fast window of its own.
		owner.observing_route = true
		var cutoff := owner.deadline_msec
		if owner.background:
			cutoff = maxi(_world_control_policy.fast_deadline_msec(), _world_control_now_msec())
		var until := cutoff + RecoveryPolicy.ATTEMPT_WINDOW_MSEC
		while true:
			if _world_control_owner != owner: return
			if not _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation) \
					or owner.gameplay_scope != _world_gameplay_scope():
				_finish_world_control(owner)
				return
			if _world_gameplay_can_degrade(): break
			var remaining := until - _world_control_now_msec()
			if remaining <= 0:
				owner.defer_reason = reason
				_fail_world_control(owner, result, "gameplay_unavailable")
				return
			await _world_control_wait(mini(100, remaining), owner.lifecycle_generation, owner.world_generation, owner.provider_generation)
	# The deadline can also hand off a peer that just became eligible.
	owner.observing_route = false
	_set_lifecycle_state("world_control_degraded")
	if not _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation):
		_finish_world_control(owner)
		return
	if not owner.background:
		_publish_domain_event("world_control_recovery_deferred", {"stage": owner.stage, "stop_reason": reason, "attempts": owner.attempts, "status_code": result.status_code if result != null else 0})
	if lobby_reconnect_delays.is_empty():
		_finish_world_control(owner)
		return
	# A slow slot beyond the cutoff may include a long Retry-After. Carry
	# the scheduled instant across degradation without charging a second slot.
	var now := _world_control_now_msec()
	var delay := owner.pending_probe_msec - now if owner.pending_probe_msec > 0 else _world_control_policy.background_delay_msec()
	_world_control_background_wait(owner, maxi(delay, _world_control_policy.remaining_floor_msec(now)))

# Only the managed entry that observed fresh authority may advance a slot.
# There is still exactly one waiter, and it owns the only dispatch path.
func _on_world_snapshot_recovered(scope: String) -> void:
	var owner := _world_control_owner
	if owner == null or scope.is_empty() or scope != owner.gameplay_scope or owner.validated: return
	if not _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation): return
	if scope == _world_gameplay_scope() and _world_gameplay_can_degrade():
		_world_control_policy.gameplay_resumed()

func _wait_for_control_probe(owner: WorldControlRecoveryOwner, delay: int) -> bool:
	var current := await _world_control_wait(delay, owner.lifecycle_generation, owner.world_generation, owner.provider_generation)
	return current and _world_control_owner == owner and (owner.gameplay_scope.is_empty() or owner.gameplay_scope == _world_gameplay_scope())

func _world_control_background_wait(owner: WorldControlRecoveryOwner, delay: int) -> void:
	if not await _wait_for_control_probe(owner, delay):
		_finish_world_control(owner)
		return
	if _world_control_owner != owner: return
	if not _world_gameplay_connected():
		_retire_disconnected_world_control(owner)
		return
	_finish_world_control(owner)
	_recover_world_control(owner.lifecycle_generation, true)

func _fail_world_control(owner: WorldControlRecoveryOwner, result: SdkResult = null, stop_reason: String = "deadline") -> void:
	if _world_control_owner != owner: return
	if not _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation):
		_finish_world_control(owner)
		return
	# Retire pending reads before notifying clients. This preserves the last
	# confirmed snapshot while preventing late success from installing a new one.
	world.cancel_pending()
	_close_world_control(owner, result, stop_reason)

# Disconnecting the peer itself can publish a synchronous state change.
# Stop the old worker before that callback, without touching the socket yet.
func _take_interrupted_world_control() -> WorldControlRecoveryOwner:
	var scope := _world_control_pause
	if scope == null or not _world_recovery_current(scope.lifecycle_generation, scope.world_generation, scope.provider_generation):
		return null
	_capture_control_binding(scope)
	_world_control_pause = null
	if _world_control_owner != null and scope.same_scope(_world_control_owner):
		_finish_world_control(_world_control_owner)
	return scope

func _interrupted_control_current(scope: WorldControlRecoveryOwner) -> bool:
	return _world_control_pause == null and scope.failed_auth_generation == auth.generation \
		and scope.failed_snapshot_id != 0 and scope.failed_snapshot_id == world._current_snapshot_id() \
		and _control_socket_current(scope)

# Only the entry's own read cancellation may have advanced the World generation.
func _retire_interrupted_world_control(scope: WorldControlRecoveryOwner) -> WorldControlRecoveryOwner:
	if world.context_generation() != scope.world_generation + 1 or not _interrupted_control_current(scope): return null
	if not _world_recovery_current(scope.lifecycle_generation, world.context_generation(), scope.provider_generation): return null
	return _close_world_control(scope)

func _retire_disconnected_world_control(owner: WorldControlRecoveryOwner) -> void:
	if not _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation):
		_finish_world_control(owner)
		return
	_close_world_control(owner)

# The original peer failure already reaches the game. Only terminal control
# failure needs to publish a re-entry notice.
func _close_world_control(owner: WorldControlRecoveryOwner, result: SdkResult = null, stop_reason: String = "") -> WorldControlRecoveryOwner:
	var failed := WorldControlRecoveryOwner.new(owner.lifecycle_generation, world.context_generation(), owner.provider_generation)
	failed.cancelled_world_generation = owner.world_generation
	_capture_control_binding(failed)
	_world_control_failed_scope = failed
	# A later explicit entry must reconnect before issuing another World command.
	_initialized = null
	_world_control_pause = null
	if _world_control_owner != null and owner.same_scope(_world_control_owner):
		_finish_world_control(_world_control_owner)
	# An explicit leave from any synchronous callback must wait until all
	# ownership checks have run, including the failure event. Always wake it.
	failed.cleaning_up = true
	var current := _retire_world_control_socket(owner, failed, result, stop_reason)
	failed.cleaning_up = false
	failed.cleanup_finished.emit()
	return failed if current else null

func _retire_world_control_socket(owner: WorldControlRecoveryOwner, failed: WorldControlRecoveryOwner, result: SdkResult, stop_reason: String) -> bool:
	var provider: Variant = online.provider
	_set_lifecycle_state("world_control_unavailable")
	if not _world_failure_current(failed): return false
	if is_instance_valid(provider) and provider.has_method("close_socket"):
		# Retirement must not interpret its own disconnect as a fresh lobby loss
		# when gameplay has already cleared the World session identity.
		var cancelling := _control_cancelling
		_control_cancelling = true
		# close_socket advances once before delivering disconnection callbacks.
		if failed.socket_id != 0:
			failed.socket_generation += 1
			failed.socket_closed = true
		provider.close_socket()
		_control_cancelling = cancelling
	if not _world_failure_current(failed): return false
	# The failed socket is retired. Release only this scope's pause before an
	# explicit new entry bootstraps; closing alone retains the protocol gate.
	if is_instance_valid(provider) and provider.has_method("resume_control"):
		provider.resume_control()
	if not _world_failure_current(failed): return false
	if stop_reason.is_empty(): return true
	var code := result.error.code if result != null and result.error != null else ""
	var allowed := [
		"WEBSOCKET_CLOSED", "WEBSOCKET_CONNECT_FAILED", "WEBSOCKET_CONNECT_TIMEOUT", "WEBSOCKET_SEND_FAILED",
		"MULTIPLAYER_REQUEST_TIMEOUT", "AUTH_INVALID", "SCOPE_DENIED",
		"WORLD_RESPONSE_INVALID", "WORLD_CLIENT_RELEASE_MISMATCH", "WORLD_REQUEST_CANCELLED",
		"WORLD_CONTROL_SCOPE_MISMATCH", "RESULT_INVALID",
		"HTTP_REQUEST_TIMEOUT", "HTTP_REQUEST_FAILED", "SOCKET_TICKET_UNAVAILABLE",
		"DEPENDENCY_UNAVAILABLE", "RATE_LIMITED", "JOIN_ATTEMPT_IN_PROGRESS",
		"WORLD_GENERATION_CHANGED", "RECOVERY_DEADLINE_MISSED", "NODE_DRAINING", "CLIENT_RELAUNCH_REQUIRED",
	]
	_publish_domain_event("world_control_recovery_failed", {
		"stage": owner.stage, "stop_reason": stop_reason, "defer_reason": owner.defer_reason,
		"attempts": owner.attempts, "carried_attempts": owner.carried_attempts, "stable_ms": owner.stable_msec,
		"elapsed_ms": maxi(0, _world_control_now_msec() - (owner.deadline_msec - RecoveryPolicy.FAST_WINDOW_MSEC)),
		"status_code": result.status_code if result != null else 0, "error_code": code if code in allowed else "other",
	})
	if not _world_failure_current(failed): return false
	# Connect, token renewal and World snapshots can carry arbitrary messages.
	if result != null and result.error != null and result.error._requires_client_relaunch():
		lifecycle_failed.emit(ResultScript.new({}, result.status_code, result.error))
		return true
	lifecycle_failed.emit(ResultScript.failure("WORLD_CONTROL_REENTER_REQUIRED", "Game connection was interrupted. Please re-enter the game.", 409))
	return true

func _capture_control_binding(scope: WorldControlRecoveryOwner) -> void:
	scope.failed_auth_generation = auth.generation
	scope.failed_snapshot_id = world._current_snapshot_id()
	var provider: Variant = online.provider
	if is_instance_valid(provider) and provider.has_method("_world_transfer_realtime"):
		var socket: RefCounted = provider._world_transfer_realtime()
		scope.socket_id = socket.get_instance_id()
		scope.socket_generation = socket.generation
		scope.source_socket_id = scope.socket_id
		scope.source_socket_generation = scope.socket_generation
		scope.source_socket_connected = socket.has_method("is_connected_to_service") and bool(socket.is_connected_to_service())

func _control_socket_current(scope: WorldControlRecoveryOwner) -> bool:
	if scope.socket_id == 0: return true
	var socket: RefCounted = online.provider._world_transfer_realtime()
	return socket.get_instance_id() == scope.socket_id and socket.generation == scope.socket_generation

# Recheck after every callback boundary, including the failure domain event.
func _world_failure_current(failed: WorldControlRecoveryOwner) -> bool:
	if _shutdown_started or failed.lifecycle_generation != _generation or failed.world_generation != world.context_generation() \
			or failed.provider_generation != online._provider_generation: return false
	if _terminal_world_control() == failed:
		if _control_socket_current(failed): return true
		# The new handshake still belongs to the same account and World.
		# Only the stale terminal marker prevents it from recovering.
		_world_control_failed_scope = null
	# Cancel only the outgoing entry. A global failure would reach the new one.
	failed.superseded.emit()
	return false

func _terminal_world_control() -> WorldControlRecoveryOwner:
	var failed := _world_control_failed_scope
	if failed == null or lifecycle_state != "world_control_unavailable" \
			or failed.lifecycle_generation != _generation or failed.failed_auth_generation != auth.generation \
			or failed.provider_generation != online._provider_generation or failed.failed_snapshot_id == 0 \
			or failed.failed_snapshot_id != world._current_snapshot_id():
		return null
	return failed

func _retire_entry_world_reads(expected_world_generation: int) -> void:
	if world.context_generation() != expected_world_generation: return
	var failed := _terminal_world_control()
	world.cancel_pending()
	# A second read cancellation during entry teardown is not a new membership.
	if failed != null and failed.world_generation == expected_world_generation:
		failed.world_generation = world.context_generation()

func _world_gameplay_connected() -> bool:
	return net_session.state == "transport_connected" and net_session.session_id == "world:" + world._current_shard_id()

func _world_gameplay_scope(_recovering_only := false) -> String:
	return ""

func _world_gameplay_can_degrade() -> bool:
	return _world_gameplay_connected()

func _arm_world_control_deadline(owner: WorldControlRecoveryOwner) -> void:
	owner.clear_deadline_timer()
	if _world_control_owner != owner or owner.validated or owner.deferred:
		return
	var remaining := owner.deadline_msec - _world_control_now_msec()
	if remaining <= 0:
		_defer_world_control(owner, null, "deadline")
		return
	var tree := get_tree()
	if tree == null:
		return
	var callback := _on_world_control_deadline_timer.bind(owner)
	var timer := tree.create_timer(maxf(float(remaining) / 1000.0, 0.001), true, false, true)
	owner.deadline_timer = timer
	owner.deadline_callback = callback
	timer.timeout.connect(callback, CONNECT_ONE_SHOT)

func _on_world_control_deadline_timer(owner: WorldControlRecoveryOwner) -> void:
	owner.clear_deadline_timer()
	if _world_control_owner != owner or owner.validated or owner.deferred:
		return
	if not _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation):
		_finish_world_control(owner)
		return
	# SceneTreeTimer can debit unscaled process_step from a preceding OS pause.
	# Re-arm against the same monotonic deadline instead of expiring early.
	if _world_control_now_msec() < owner.deadline_msec:
		_arm_world_control_deadline(owner)
		return
	_defer_world_control(owner, null, "deadline")

func _world_control_deadline_expired(owner: WorldControlRecoveryOwner, reply: SdkResult = null) -> bool:
	if _world_control_owner != owner or owner.deferred: return true
	if owner.gameplay_connected and not _world_gameplay_connected():
		_retire_disconnected_world_control(owner)
		return true
	if _world_control_now_msec() < owner.deadline_msec: return false
	# A current reply may observe expiry before the timer runs. Keep only
	# its rate limit. An expired result can never validate the connection.
	_defer_world_control(owner, null, "deadline", RetryAfter.from_result(reply))
	return true

func _finish_world_control(owner: WorldControlRecoveryOwner) -> void:
	if _world_control_owner != owner: return
	owner.clear_deadline_timer()
	_world_control_owner = null
	_world_recovery_in_progress = false
	var queued := _world_control_queued
	_world_control_queued = null
	if queued != null: _start_queued_world_control.call_deferred(queued)

func _start_queued_world_control(owner: WorldControlRecoveryOwner) -> void:
	if owner.requires_pause and owner != _world_control_pause: return
	if _world_recovery_current(owner.lifecycle_generation, owner.world_generation, owner.provider_generation):
		_recover_world_control(owner.lifecycle_generation)

func _world_control_terminal(result: SdkResult, transport_stage := false) -> bool:
	# A close during connect or the read-only refresh is a transport failure.
	# Credential renewal and actual World refusals keep their terminal checks.
	if transport_stage and result.status_code == 409 and result.error != null and result.error.code == "WEBSOCKET_CLOSED":
		return false
	# An established World is frozen. A mismatching epoch or revoked authority
	# cannot be repaired by creating a World or silently replaying admission.
	return result.status_code in [400, 401, 403, 404, 409, 422, 501] or (result.error != null and (result.error._requires_client_relaunch() or result.error.code in ["WORLD_RESPONSE_INVALID", "WORLD_CLIENT_RELEASE_MISMATCH", "WORLD_REQUEST_CANCELLED", "WORLD_CONTROL_SCOPE_MISMATCH", "RESULT_INVALID"]))

func _world_control_wait(delay_msec: int, generation: int, world_generation: int, provider_generation: int) -> bool:
	var deadline := _world_control_now_msec() + delay_msec
	while _world_control_now_msec() < deadline:
		if not _world_recovery_current(generation, world_generation, provider_generation): return false
		if _world_control_owner != null and not _world_control_owner.observing_route \
				and _world_control_policy.can_expedite(_world_control_now_msec()):
			break
		await get_tree().create_timer(minf(0.1, float(deadline - _world_control_now_msec()) / 1000.0), true, false, true).timeout
	return _world_recovery_current(generation, world_generation, provider_generation)

func _world_control_now_msec() -> int:
	return Time.get_ticks_msec()

func _world_recovery_current(recovery_generation: int, world_generation: int, provider_generation: int) -> bool:
	var source: Variant = online.provider
	if is_instance_valid(source) and source.has_method("_world_transfer_realtime"):
		var transfer_owner: WeakRef = source._world_transfer_realtime().world_transfer_control_owner
		var entry: Node = transfer_owner.get_ref() if transfer_owner != null else null
		if is_instance_valid(entry) and not entry.is_queued_for_deletion() and entry._transfer_current(entry._transfer_id): return false
	# A refresh can install a new snapshot of the same shard without changing
	# the request generation. Only the original membership is terminal.
	var failed := _terminal_world_control()
	if failed != null and failed.world_generation == world_generation: return false
	return not _shutdown_started and recovery_generation == _generation and world_generation == world.context_generation() and not world._current_shard_id().is_empty() and online._provider_generation == provider_generation

func _on_session_state_after_lobby_loss(value: String) -> void:
	if value == "transport_connected":
		return
	if net_session.state_changed.is_connected(_on_session_state_after_lobby_loss):
		net_session.state_changed.disconnect(_on_session_state_after_lobby_loss)
	_lobby_loss_deferred = false
	_publish_domain_event("transport_finished_after_lobby_loss", {"session_state": value})
	_on_lobby_disconnected()

func _recover_lobby_connection(recovery_generation: int) -> void:
	if _shutdown_started or recovery_generation != _generation or _lobby_recovery_queued != recovery_generation:
		return
	# A newer disconnect must retain its work while the old owner unwinds.
	# Repeated deferred calls for the active generation need no second worker.
	if _lobby_recovery_owner == recovery_generation:
		return
	if _lobby_recovery_owner != -1:
		return
	_lobby_recovery_owner = recovery_generation
	_lobby_recovery_queued = -1
	_run_lobby_recovery(recovery_generation)

func _finish_lobby_recovery(recovery_generation: int) -> void:
	if _lobby_recovery_owner != recovery_generation:
		return
	_lobby_recovery_owner = -1
	_lobby_recovery_region_deadline_msec = 0
	_suppress_initialization_failure = false
	var queued_generation := _lobby_recovery_queued
	if not _shutdown_started and queued_generation == _generation:
		_recover_lobby_connection.call_deferred(queued_generation)
	else:
		_lobby_recovery_queued = -1

static func _is_terminal_region_selection_failure(result: SdkResult) -> bool:
	if result == null or result.ok or result.error == null:
		return false
	if result.error._requires_client_relaunch():
		return true
	if result.error.code in ["NETWORK_REGION_PROTOCOL_UNSUPPORTED", "NETWORK_REGION_CANCELLED"]:
		return true
	if result.error.code == "NETWORK_REGION_DIRECTORY_FAILED" or result.error._failure_stage in ["network_region_directory", "network_region_profile"]:
		var status := result.error._origin_http_status if result.error._origin_http_status > 0 else result.status_code
		return status in [401, 403]
	return false

func _wait_lobby_recovery_delay(delay_msec: int, recovery_generation: int, deadline_msec: int) -> bool:
	if delay_msec <= 0:
		return not _shutdown_started and recovery_generation == _generation and (deadline_msec <= 0 or Time.get_ticks_msec() < deadline_msec)
	var wait_until := Time.get_ticks_msec() + delay_msec
	if deadline_msec > 0 and wait_until >= deadline_msec:
		return false
	while Time.get_ticks_msec() < wait_until:
		if _shutdown_started or recovery_generation != _generation:
			return false
		if deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec:
			return false
		await get_tree().process_frame
	return not _shutdown_started and recovery_generation == _generation and (deadline_msec <= 0 or Time.get_ticks_msec() < deadline_msec)

func _run_lobby_recovery(recovery_generation: int) -> void:
	if _control_recovery_active:
		await _run_control_recovery(recovery_generation)
		return
	var result := ResultScript.failure("LOBBY_DISCONNECTED", "Lobby connection was lost", 409)
	var server_delay_msec := 0
	var retry_deadline_msec := 0
	for attempt in range(lobby_reconnect_delays.size() + 1):
		if _shutdown_started or recovery_generation != _generation:
			_finish_lobby_recovery(recovery_generation)
			return
		if attempt > 0:
			var delay_msec := maxi(int(round(float(lobby_reconnect_delays[attempt - 1]) * 1000.0)), server_delay_msec)
			if retry_deadline_msec > 0:
				var remaining_msec := retry_deadline_msec - Time.get_ticks_msec()
				if remaining_msec <= 0 or delay_msec >= remaining_msec:
					break
			if not await _wait_lobby_recovery_delay(delay_msec, recovery_generation, retry_deadline_msec):
				if _shutdown_started or recovery_generation != _generation:
					_finish_lobby_recovery(recovery_generation)
					return
				break
		_lobby_recovery_region_deadline_msec = retry_deadline_msec
		_set_lifecycle_state("connecting_lobby")
		_suppress_initialization_failure = true
		_publish_domain_event("lobby_reconnect_started", {"attempt": attempt + 1})
		result = await initialize_game()
		# Initialization can finish after another disconnect or shutdown. It must
		# not publish success/failure or consume that newer generation's work.
		if _shutdown_started or recovery_generation != _generation:
			_finish_lobby_recovery(recovery_generation)
			return
		_suppress_initialization_failure = false
		if result.ok:
			_finish_lobby_recovery(recovery_generation)
			_publish_domain_event("lobby_reconnect_finished", {"ok": true, "attempt": attempt + 1})
			return
		if _is_terminal_region_selection_failure(result):
			break
		var is_region_failure := result.error != null and (
			result.error.code == "NETWORK_REGION_DIRECTORY_FAILED"
			or result.error._failure_stage in ["network_region_directory", "network_region_profile"]
		)
		server_delay_msec = RetryAfter.from_result(result) if is_region_failure else 0
		if is_region_failure and result.error._deadline_msec > 0:
			var stage_deadline := result.error._deadline_msec
			retry_deadline_msec = mini(retry_deadline_msec, stage_deadline) if retry_deadline_msec > 0 else stage_deadline
	_finish_lobby_recovery(recovery_generation)
	_publish_domain_event("lobby_reconnect_finished", {"ok": false, "error": result.error.to_wire()})
	if result.error != null and result.error._requires_client_relaunch():
		_fail_lifecycle(result.copy())
		return
	_invalidate_realtime_auth()
	_fail_lifecycle(ResultScript.failure("LOBBY_DISCONNECTED", "Lobby connection was lost. Please retry.", 409, {"last_error": result.error.to_wire()}))

func _control_current(generation: int, provider: Variant) -> bool:
	return generation == _generation and not _shutdown_started and _control_recovery_active and provider == online.provider

func _record_control_deadline() -> void:
	if Time.get_ticks_msec() >= _control_recovery_deadline_msec and not _control_recovery_deadline_missed:
		_control_recovery_deadline_missed = true
		_publish_domain_event("lobby_control_deadline_missed", {"window_msec": CONTROL_RECOVERY_WINDOW_MSEC, "detect_msec": _control_recovery_started_msec, "deadline_msec": _control_recovery_deadline_msec, "elapsed_msec": Time.get_ticks_msec() - _control_recovery_started_msec})

func _run_control_recovery(recovery_generation: int) -> void:
	var provider: Variant = online.provider
	var attempt := 0
	var round_deadline := _control_recovery_deadline_msec
	var renewal_attempted := false
	while _control_current(recovery_generation, provider):
		_record_control_deadline()
		if Time.get_ticks_msec() >= round_deadline:
			round_deadline = Time.get_ticks_msec() + CONTROL_RECOVERY_WINDOW_MSEC
			renewal_attempted = false
		if auth.generation != _control_recovery_auth_generation or not client.has_realtime_auth() or not provider.control_identity_matches(str(auth.principal.get("user_id", "")), auth.client_instance_id, auth.realtime_session_id):
			_finish_control_failure(recovery_generation, ResultScript.failure("LOBBY_REAUTH_REQUIRED", "Platform identity must be explicitly renewed; frozen roster requires its original session or an authorized rebind", 401))
			return
		if _session_refresh_in_flight or auth.is_expiring_within(0.0):
			if renewal_attempted:
				await get_tree().process_frame
				continue
			renewal_attempted = true
			var renewed := await _recover_realtime_auth(auth.access_token, {"deadline_msec": round_deadline, "source": "lobby_recovery",
				"cancelled": func() -> bool: return not _control_current(recovery_generation, provider) or auth.generation != _control_recovery_auth_generation})
			if not _control_current(recovery_generation, provider):
				_finish_lobby_recovery(recovery_generation)
				return
			if not renewed.ok:
				if renewed.status_code in [401, 403, 501]:
					_finish_control_failure(recovery_generation, renewed)
					return
				await get_tree().process_frame
				continue
		attempt += 1
		_publish_domain_event("lobby_reconnect_started", {"attempt": attempt, "control_only": true})
		var attempted_token: String = str(auth.access_token)
		var options := {"game_id": _control_recovery_game_id, "release_id": _control_recovery_release_id, "deadline_msec": round_deadline,
			"retry_realtime_auth": false, "cancelled": func() -> bool: return not _control_current(recovery_generation, provider) or auth.generation != _control_recovery_auth_generation}
		var operation := Pending.new()
		_control_attempt(provider, options, operation)
		while operation.result == null and _control_current(recovery_generation, provider) and Time.get_ticks_msec() < round_deadline:
			await get_tree().process_frame
		if not _control_current(recovery_generation, provider):
			_finish_lobby_recovery(recovery_generation)
			return
		var result: SdkDataResult = operation.result
		if auth.generation != _control_recovery_auth_generation:
			_finish_control_failure(recovery_generation, ResultScript.failure("LOBBY_REAUTH_REQUIRED", "Authentication session changed during control recovery", 401))
			return
		if result == null:
			provider.cancel_control_attempt(false)
			result = ResultScript.failure("RECOVERY_DEADLINE_MISSED", "Recovery window expired", 504)
		_record_control_deadline()
		if result.ok:
			var restored_attempt := _control_recovery_started_msec
			var restored_auth: int = auth.generation
			session.apply_control_snapshot(result.data.get("session_snapshot"))
			provider.resume_control()
			lobby.restore_control_ready(result.data.get("rooms", lobby.rooms))
			if not _control_current(recovery_generation, provider):
				_finish_lobby_recovery(recovery_generation)
				return
			_control_recovery_active = false
			_finish_lobby_recovery(recovery_generation)
			_set_lifecycle_state("lobby_control_ready")
			if recovery_generation != _generation or _shutdown_started:
				return
			var ready := ResultScript.success({"status": "control_ready", "attempt": attempt, "deadline_missed": _control_recovery_deadline_missed, "detect_msec": _control_recovery_started_msec, "deadline_msec": _control_recovery_deadline_msec, "ready_msec": Time.get_ticks_msec(), "elapsed_msec": Time.get_ticks_msec() - _control_recovery_started_msec})
			lobby_control_ready.emit(ready.copy())
			if recovery_generation != _generation or _shutdown_started:
				return
			_publish_domain_event("lobby_control_ready", ready.data)
			_publish_domain_event("lobby_reconnect_finished", {"ok": true, "control_only": true, "deadline_missed": _control_recovery_deadline_missed})
			if not result.data.has("rooms") and not result.data.get("world_only", false):
				_refresh_recovered_room_list.call_deferred(recovery_generation, options.game_id, options.release_id)
			if result.data.has("deferred_history_channel_id"):
				var history_current := func() -> bool:
					return recovery_generation == _generation and restored_attempt == _control_recovery_started_msec \
						and restored_auth == auth.generation and not _shutdown_started and lobby.control_ready and online.provider == provider
				chat._restore_control_history.call_deferred(result.data.deferred_history_channel_id, result.data.history_anchor, history_current)
			# Reconcile room orchestration once after the control barrier. Existing
			# connection keys deduplicate preparation for an already healthy match.
			if net_session.state != "transport_connected":
				game._resume_solo_match_play(str(result.data.get("match_play_id", "")))
				game._on_lobby_room_changed(lobby.current_room)
			return
		if result.status_code == 401 and result.error != null and result.error.code == "AUTH_INVALID" and not renewal_attempted:
			renewal_attempted = true
			var renewed := await _recover_realtime_auth(attempted_token, {"deadline_msec": round_deadline, "source": "lobby_recovery",
				"cancelled": func() -> bool: return not _control_current(recovery_generation, provider) or auth.generation != _control_recovery_auth_generation})
			if not _control_current(recovery_generation, provider):
				_finish_lobby_recovery(recovery_generation)
				return
			if renewed.ok:
				continue
			if renewed.status_code not in [401, 403, 501]:
				continue
			result = renewed
		if _control_terminal_error(result):
			_finish_control_failure(recovery_generation, result)
			return
		# A disabled node can replay a committed receipt. If it rejects the
		# replay, retry the original command on a fresh connection.
		provider.cancel_control_attempt(result.error.code in ["MATCH_PLAY_RECOVERY_UNAVAILABLE", "MATCH_PLAY_DISABLED"])
		var base_delay := minf(2.0, 0.5 * pow(2.0, mini(attempt - 1, 2)))
		var delay := minf(2.0, randf_range(0.8, 1.2) * base_delay)
		var until := mini(Time.get_ticks_msec() + int(delay * 1000.0), round_deadline)
		while _control_current(recovery_generation, provider) and Time.get_ticks_msec() < until:
			await get_tree().process_frame
	_finish_lobby_recovery(recovery_generation)

func _refresh_recovered_room_list(generation: int, game_id: String, release_id: String) -> void:
	if generation == _generation and not _shutdown_started and lobby.control_ready:
		await lobby.list_rooms({"game_id": game_id, "release_id": release_id, "retry_realtime_auth": false})

func _control_attempt(provider: Variant, options: Dictionary, operation: RefCounted) -> void:
	var history_anchor: Dictionary = chat._history_anchor()
	var request := options.merged({"_world_entry": _managed_world_entry(), "_owns_match_play": game._owns_solo_match_play,
		"_confirm_match_play_room": lobby._confirm_match_play_room})
	var result: SdkDataResult = await provider.restore_control(lobby.current_room.duplicate(true), party.current_party.duplicate(true), chat.current_channel.duplicate(true), request)
	if result.ok and result.data.has("deferred_history_channel_id"):
		result.data["history_anchor"] = history_anchor
	operation.complete(result)

func _can_reset_world_control_terminal(options: Dictionary) -> bool:
	if _control_recovery_terminal == null or _control_reauth_required or _client_replaced or _client_conflict or _initializing:
		return false
	var is_world_entry := str(options.get("entry_mode", "")) == "session" and bool(options.get("_world_entry", false))
	if not is_world_entry and (not _is_game_room_bootstrap_options(options) or _has_inherited_match_session_target()):
		return false
	if bool(options.get("_from_control_recovery_wait", false)):
		return false
	var entry_current: Callable = options.get("_world_profile_current", Callable())
	if entry_current.is_valid() and not entry_current.call():
		return false
	var prior_current: Callable = _game_options.get("_world_profile_current", Callable())
	if prior_current.is_valid() and prior_current != entry_current and prior_current.call():
		return false
	if _identity_token == "" and not client.has_realtime_auth() \
			and not (auth != null and auth.has_method("has_controlled_host") and auth.has_controlled_host()):
		return false
	if not _session_control_owns_alone(online.provider) or world.current_snapshot != null or not net_session.session_id.is_empty():
		return false
	if _world_control_pause != null or _world_control_owner != null:
		return false
	if lobby is LobbyService and not lobby._pending_requests.is_empty():
		return false
	var wire: RefCounted = online.provider._protocol.realtime
	if not wire._closed or wire._connecting != null or wire.terminal_control_error != null or wire.world_transfer_control_owner != null:
		return false
	if CapabilityLaunch.is_unsupported_host() or wire.last_launch_retired:
		return false
	var err := _control_recovery_terminal.error
	if _control_recovery_terminal.status_code != 400 or err == null or err._requires_client_relaunch():
		return false
	return str(err.code) == "WEBSOCKET_CLOSED"

func _reset_world_control_terminal(options: Dictionary) -> SdkDataResult:
	var saved_terminal := _control_recovery_terminal
	var saved_initialized := _initialized
	var saved_generation := _generation
	var saved_init_seq := _init_attempt_seq
	var saved_auth_generation: int = auth.generation if auth != null else 0
	var saved_provider: Variant = online.provider
	var saved_wire: RefCounted = saved_provider._protocol.realtime
	var saved_lobby: Variant = lobby
	var saved_world_generation: int = world.context_generation() if world != null else -1
	var saved_world_provider: Variant = world._provider if world != null else null
	var unpaused_wire: bool = saved_wire.mutations_paused
	var resumed_lobby: bool = saved_lobby is LobbyService and not saved_lobby.control_ready
	_control_recovery_terminal = null
	_initialized = null
	if unpaused_wire:
		saved_provider.resume_control()
	if resumed_lobby:
		saved_lobby._resume_control()
	var entry_current: Callable = options.get("_world_profile_current", Callable())
	var post_prior_current: Callable = _game_options.get("_world_profile_current", Callable())
	var owner_taken_over: bool = _generation != saved_generation \
		or _init_attempt_seq != saved_init_seq \
		or _initialized != null \
		or _client_conflict or _control_reauth_required \
		or (auth != null and auth.generation != saved_auth_generation) \
		or online.provider != saved_provider \
		or lobby != saved_lobby \
		or (world != null and (world.context_generation() != saved_world_generation or world._provider != saved_world_provider)) \
		or _initializing or _control_recovery_active or _control_recovery_terminal != null \
		or _lobby_cleanup != null \
		or not _session_control_owns_alone(saved_provider) \
		or (post_prior_current.is_valid() and post_prior_current != entry_current and post_prior_current.call()) \
		or world.current_snapshot != null or not net_session.session_id.is_empty() \
		or _world_control_pause != null or _world_control_owner != null \
		or not saved_wire._closed or saved_wire._connecting != null \
		or saved_wire.terminal_control_error != null or saved_wire.world_transfer_control_owner != null \
		or saved_wire.last_launch_retired \
		or saved_wire.mutations_paused \
		or (saved_lobby is LobbyService and not saved_lobby.control_ready) \
		or (saved_lobby is LobbyService and not saved_lobby._pending_requests.is_empty())
	var is_world_entry := str(options.get("entry_mode", "")) == "session" and bool(options.get("_world_entry", false))
	var post_match_target: bool = not is_world_entry and _has_inherited_match_session_target()
	var entry_retired: bool = entry_current.is_valid() and not entry_current.call()
	var post_unsupported := _check_unsupported_host()
	if not _client_replaced and not _shutdown_started and post_unsupported == null \
			and not owner_taken_over and not entry_retired and not post_match_target:
		return null
	# Roll back only this caller's mutations when no new owner took over.
	if not owner_taken_over and not _client_replaced and not _shutdown_started:
		_control_recovery_terminal = saved_terminal
		_initialized = saved_initialized
		if unpaused_wire:
			saved_provider.pause_control()
		if resumed_lobby and saved_lobby is LobbyService and saved_lobby.control_ready:
			saved_lobby.suspend_control()
		if post_unsupported != null:
			return _fail_lifecycle(post_unsupported)
		if post_match_target and not entry_retired:
			return saved_terminal.copy()
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)
	if _client_replaced:
		return ResultScript.failure("CLIENT_REPLACED", "This game continued in another client", 409)
	if _shutdown_started:
		return ResultScript.failure("LIFECYCLE_CLOSED", "Platform is shutting down", 409)
	if post_unsupported != null:
		return _fail_lifecycle(post_unsupported)
	if _lobby_cleanup != null:
		return ResultScript.failure("LIFECYCLE_CANCELLED", "Lobby cleanup is still running", 409)
	if _control_recovery_active:
		return ResultScript.failure("LOBBY_CONTROL_RECOVERING", "Control recovery is already running", 409)
	if _control_recovery_terminal != null:
		return _control_recovery_terminal.copy()
	if _initializing:
		return ResultScript.failure("INITIALIZATION_IN_PROGRESS", "Retry session entry after the current Platform initialization finishes", 409)
	return ResultScript.failure("LIFECYCLE_CANCELLED", "Initialization was cancelled", 409)

func _control_terminal_error(result: SdkDataResult) -> bool:
	return result.status_code in [400, 401, 403, 404, 413, 422, 501] \
		or (result.error != null and (result.error._requires_client_relaunch() \
			or str(result.error.code) in ["COMMAND_ID_REUSED", "COMMAND_RETENTION_EXPIRED", "COMMAND_SCOPE_CHANGED", "RELEASE_BINDING_CHANGED", "RESYNC_RESPONSE_INVALID"]))

func _finish_control_failure(generation: int, result: SdkDataResult) -> void:
	_control_recovery_active = false
	_control_recovery_terminal = result.copy()
	_control_reauth_required = result.status_code == 401 or (result.error != null and result.error.code == "SESSION_BINDING_MISMATCH")
	if is_instance_valid(online.provider):
		online.provider.cancel_control_attempt()
	if _control_reauth_required:
		_invalidate_realtime_auth()
	_set_lifecycle_state("waiting_identity" if _control_reauth_required else "lobby_control_unavailable")
	_finish_lobby_recovery(generation)
	lifecycle_failed.emit(result.copy())
	_publish_domain_event("lobby_reconnect_finished", {"ok": false, "control_only": true, "error": result.error.to_wire(), "deadline_missed": _control_recovery_deadline_missed})

func _invalidate_realtime_auth() -> void:
	_authenticated = false
	if is_instance_valid(auth) and auth.has_method("invalidate_realtime_session"):
		auth.invalidate_realtime_session()
	elif is_instance_valid(client):
		client.clear_realtime_access_token()

func _set_lifecycle_state(value: String) -> void:
	if lifecycle_state != value:
		lifecycle_state = value
		lifecycle_state_changed.emit(value)
		_publish_domain_event("sdk_state_changed", {"state": value})

func _fail_lifecycle(result: SdkDataResult) -> SdkDataResult:
	if _client_replaced:
		return ResultScript.failure("CLIENT_REPLACED", "This game continued in another client", 409)
	if _shutdown_started or _lobby_cleanup != null:
		return result
	if result.error != null and result.error.code == "CLIENT_REPLACED":
		_mark_client_replaced()
		return result
	_offer_client_takeover(result)
	var error := AgentContract.error(result)
	if error.code in ["GAME_ID_NOT_BOUND", "GAME_ID_MISMATCH"] and game.connection_result != null:
		_invalidate_generation()
	if error.code in ["AUTH_REQUIRED", "AUTH_EXPIRED"] and (_authenticated or _identity_token != "" or client.has_realtime_auth()):
		_invalidate_generation()
		auth.close()
		_authenticated = false
		_local_dev_data_session = {}
		_identity_token = ""
		launch_context.erase("player_id")
	_initialized = null
	_set_lifecycle_state("error")
	lifecycle_failed.emit(result.copy())
	return result

func is_managed_connection_current(result: SdkDataResult) -> bool:
	if _shutdown_started or _lobby_cleanup != null or str(_game_options.get("connection_profile", "advanced_materials_only")) != "sdk_managed_transport":
		return false
	if not is_instance_valid(game) or not game.has_method("current_connection_key") or net_session.state != "transport_connected":
		return false
	var data: Dictionary = result.data
	var key := AgentContract.connection_key(data)
	return key != "" and key == game.current_connection_key() and key == (net_session.connection_context.connection_key() if net_session.connection_context != null else "") and key == AgentContract.connection_key(net_session.transport_result.data) and game.player_id == str(launch_context.get("player_id", ""))

func _on_web_launch_context(context: Dictionary) -> void:
	var token := str(context.get("access_token", context.get("launch_token", "")))
	var request_id := str(context.get("request_id", ""))
	var result: SdkDataResult = await provide_identity(token, context)
	if not result.ok and request_id != "" and request_id == _web_request_id():
		application.complete_web_initialization(result)

func _web_request_id() -> String:
	if is_instance_valid(application) and is_instance_valid(application.web_bridge):
		return application.web_bridge.current_request_id()
	return ""

func _on_web_bridge_error(result: SdkDataResult) -> void:
	if _initialization_requested:
		_fail_lifecycle(result)

func _public_context(context: Dictionary) -> Dictionary:
	var safe := RunState.public_context(context)
	if not context.get("environment") is String or context.environment.strip_edges().is_empty():
		safe.erase("environment")
		if context.get("local_development") == true: safe["environment"] = "local"
	else:
		safe["environment"] = context.environment.strip_edges().left(64)
	return safe

func _initialize_lifecycle() -> void:
	if _lifecycle_initialized:
		return
	_lifecycle_initialized = true
	var initial_context := _read_launch_context()
	launch_context = _public_context(initial_context)
	if is_instance_valid(telemetry):
		telemetry._receive_entry_context(initial_context)
	_sync_launch_telemetry()
	previous_run = _read_run_state()
	if not previous_run.is_empty() and not previous_run.get("clean_exit", false):
		previous_run_detected.emit(previous_run)

	current_run = {
		"run_id": "%d-%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()],
		"started_at": int(Time.get_unix_time_from_system()),
		"clean_exit": false,
		"launch_context": _public_context(launch_context),
	}
	_write_run_state(current_run)
	_run_diagnostics.watch(events, current_run, _write_run_state)
	app_started.emit(current_run)
	call_deferred("_report_app_started")

func enter_stage(value: String, properties: Dictionary = {}) -> SdkDataResult:
	if _shutdown_started:
		return ResultScript.failure("LIFECYCLE_CLOSED", "Platform is shutting down", 409)
	if value.strip_edges() == "":
		return ResultScript.failure("INVALID_ARGUMENT", "Game stage cannot be empty")
	if stage != value:
		var data := properties.duplicate(true)
		data["previous_stage"] = stage
		stage = value
		data["stage"] = stage
		_publish_domain_event("game_stage_changed", data)
	return ResultScript.success({"stage": stage})

func _on_application_event(type: String, properties: Dictionary) -> void:
	if _shutdown_started:
		return
	if _preview != null and type == "app_background": _preview._retire()
	match type:
		"app_exit_requested":
			request_exit("window_close")
			return
		"app_focus_in", "app_focus_out":
			app_focus_changed.emit(type == "app_focus_in")
		"app_background":
			if is_background:
				return
			is_background = true
			if is_instance_valid(telemetry):
				telemetry._set_app_background(true)
		"app_foreground":
			if not is_background:
				return
			is_background = false
			if is_instance_valid(telemetry):
				telemetry._set_app_background(false)
		"app_crash_imminent":
			_crash_seen = true
			current_run["crash_imminent"] = true
			current_run["crash_at"] = int(Time.get_unix_time_from_system())
			_write_run_state(current_run)
			app_crash_imminent.emit(current_run)
	_publish_domain_event(type, properties)
	if is_instance_valid(_playtime) and type in ["app_background", "app_foreground"]:
		_playtime.sample()
	if type == "app_background":
		_flush_telemetry.call_deferred()
	elif type == "app_foreground":
		_resume.call_deferred()

func _retire_session_options(entry_current: Callable) -> void:
	if _initializing or not entry_current.is_valid() or _game_options.get("_world_profile_current", Callable()) != entry_current:
		return
	_game_options.erase("_world_profile_current")
	_game_options.erase("_stage_initial_world_entry")

func _resume_current(generation: int, entry_current: Callable) -> bool:
	if generation != _generation or _client_replaced or _client_conflict or _shutdown_started or not _initialization_requested or _initializing:
		return false
	if _game_options.get("_world_profile_current", Callable()) != entry_current:
		return false
	if str(_game_options.get("entry_mode", "")) == "session":
		return entry_current.is_valid() and entry_current.call()
	return true

func _resume() -> void:
	var generation := _generation
	var entry_current: Callable = _game_options.get("_world_profile_current", Callable())
	if not _resume_current(generation, entry_current):
		return
	await refresh_session_if_needed("foreground")
	if not _resume_current(generation, entry_current):
		return
	# Initialization is deduplicated; only disconnected sessions resume here, room creation commands are not replayed.
	if _initialized != null and _initialized.ok:
		return
	if lifecycle_state == "error" and str(_game_options.get("entry_mode", "")) == "room_create":
		return
	var result: SdkDataResult = await initialize_game()
	if _resume_current(generation, entry_current):
		_publish_domain_event("app_resume_finished", {"ok": result.ok, "error": result.error.to_wire() if result.error != null else null})

func _flush_telemetry() -> void:
	if is_instance_valid(telemetry):
		await telemetry.flush()

## Session credentials (realtime + telemetry ingest) live for 10 minutes, so a
## longer match has to renew them before they expire; otherwise grant requests and
## telemetry uploads start failing mid-round.
const SESSION_REFRESH_SKEW_SECONDS := 60.0
const SESSION_REFRESH_CHECK_INTERVAL_SECONDS := 15.0

var _session_refresh_elapsed := 0.0
var _session_refresh_in_flight := false
var _session_refresh_operation: RefCounted


var _console_owner: Node
var _console_allowed_fn: Callable

func _register_console(console: Node, allowed_fn: Callable) -> void:
	_console_owner = console
	_console_allowed_fn = allowed_fn

func _unregister_console(console: Node) -> void:
	if _console_owner == console:
		_console_owner = null
		_console_allowed_fn = Callable()

func _has_active_console() -> bool:
	return is_instance_valid(_console_owner) and not _console_owner.is_queued_for_deletion() \
		and _console_allowed_fn.is_valid() and _console_allowed_fn.call() == true

func _console_access_allowed() -> bool:
	return not _shutdown_started and is_inside_tree() and is_instance_valid(auth) and is_instance_valid(client) \
		and client.has_realtime_auth() and is_instance_valid(game) and game_config != null \
		and game_config._console_access_allowed(str(game.game_id))

func _on_console_access_changed(_state: GameConfigEditorState) -> void:
	if is_instance_valid(_console_owner) and _console_owner.has_method("_refresh_access"):
		_console_owner.call("_refresh_access")

func _process(delta: float) -> void:
	_poll_client_ownership(delta)
	if game_config != null and is_instance_valid(auth):
		var game_id := str(game.game_id) if is_instance_valid(game) else ""
		var release_id := ""
		var runtime_id := ""
		var runtime_epoch := 0
		if is_instance_valid(game) and game.connection_result != null:
			var context: Dictionary = game.connection_result.data
			release_id = str(context.get("release_id", ""))
			runtime_id = str(context.get("runtime_id", ""))
			runtime_epoch = int(context.get("runtime_epoch", 0))
		game_config.runtime_id = runtime_id
		game_config.runtime_epoch = runtime_epoch
		var console_only: bool = auth.is_game_scoped_session()
		var can_read: bool = not _shutdown_started and client.has_realtime_auth() \
			and (not console_only or _has_active_console())
		# Scoped clients may read only the current game's console decision. MPS
		# never returns editor authority or configuration data for this contract.
		game_config.update_scope(game_id, release_id, auth.generation, can_read, console_only)
		game_config.poll(delta)
	if _shutdown_started or _session_refresh_in_flight:
		return
	_session_refresh_elapsed += delta
	if _session_refresh_elapsed < SESSION_REFRESH_CHECK_INTERVAL_SECONDS:
		return
	_session_refresh_elapsed = 0.0
	refresh_session_if_needed()


## Renews the session credentials when they are about to expire. Failures are
## non-fatal: gameplay keeps its established transport and telemetry keeps its
## queue until a later attempt succeeds.
func refresh_session_if_needed(source: String = "timer") -> void:
	if not is_instance_valid(auth):
		return
	if auth.access_token.strip_edges() == "":
		return
	if _session_is_host_owned():
		# The host minted this session and owns its lifetime: renewing it here would
		# rotate credentials the host is still using.
		return
	if not auth.is_expiring_within(SESSION_REFRESH_SKEW_SECONDS):
		return
	var result: SdkDataResult = await _renew_session_credentials({"source": source})
	if not result.ok:
		SdkLog.warn("platform", "Platform session renewal failed: %s" % str(result.error.code))


## Telemetry asks for a credential when its queue is stuck on 401, which is also
## the signal that the session token already expired.
##
## Independently supplied telemetry credentials remain host-owned. An SDK
## session renewal cannot repair or replace them.
func _on_telemetry_auth_required() -> void:
	# Telemetry is observational. Its endpoint failing authentication must not
	# initiate platform/session renewal or compete with gameplay recovery.
	# Ordinary expiry refresh and host identity delivery own credential renewal;
	# the telemetry service retains its independent bounded retry/backoff.
	pass


## True when the current session was injected by the host
## (configure_realtime_session()). Host-owned sessions are never renewed by the
## SDK; the host refreshes its own token and calls configure_realtime_session()
## again with the new one.
func _session_is_host_owned() -> bool:
	return is_instance_valid(auth) and auth.has_method("is_host_supplied_session") and auth.is_host_supplied_session()


## All renewal sources share one operation. A caller's shorter recovery window
## bounds its wait, never the identity episode or UNKNOWN command retention.
func _renew_session_credentials(options: Dictionary = {}) -> SdkDataResult:
	if _shutdown_started or not is_instance_valid(auth) or _session_is_host_owned():
		return ResultScript.failure("AUTH_HOST_RENEWAL_REQUIRED", "An active SDK-owned session is required", 401)
	if _control_recovery_active and _session_refresh_operation == null and str(options.get("source", "http_auth")) != "lobby_recovery":
		return ResultScript.failure("AUTH_RENEWAL_DEFERRED", "Control recovery owns this round's renewal budget", 503)
	var owner: int = auth.generation
	var revision: int = auth.credential_revision
	var operation := _session_refresh_operation
	if operation == null:
		operation = Pending.new()
		_session_refresh_operation = operation
		_session_refresh_in_flight = true
		var request_options := options.duplicate(true)
		request_options.deadline_msec = mini(int(options.get("deadline_msec", Time.get_ticks_msec() + 8000)), Time.get_ticks_msec() + 8000)
		request_options.cancelled = func() -> bool: return _shutdown_started or auth.generation != owner or auth.credential_revision != revision or operation.result != null
		_perform_session_renewal(operation, owner, revision, request_options)
		_expire_session_renewal(operation, int(request_options.deadline_msec))
	var wait_deadline := int(options.get("deadline_msec", Time.get_ticks_msec() + 8000))
	var cancelled: Callable = options.get("cancelled", Callable())
	while operation.result == null and not _shutdown_started and auth.generation == owner and Time.get_ticks_msec() < wait_deadline and not (cancelled.is_valid() and cancelled.call()):
		await get_tree().process_frame
	if _shutdown_started or auth.generation != owner:
		return ResultScript.failure("AUTH_CANCELLED", "Renewal identity changed", 409)
	return operation.result.copy() if operation.result != null else ResultScript.failure("RECOVERY_DEADLINE_MISSED", "Renewal wait exceeded its budget", 504)

func _expire_session_renewal(operation: RefCounted, deadline: int) -> void:
	while operation.result == null and not _shutdown_started and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if operation.result == null:
		operation.complete(ResultScript.failure("AUTH_CANCELLED" if _shutdown_started else "RECOVERY_DEADLINE_MISSED", "Renewal did not finish within its budget", 504))
	_finish_session_renewal(operation)

func _finish_session_renewal(operation: RefCounted) -> void:
	if _session_refresh_operation == operation:
		_session_refresh_operation = null
		_session_refresh_in_flight = false

func _perform_session_renewal(operation: RefCounted, owner: int, revision: int, options: Dictionary) -> void:
	var token := _identity_token.strip_edges()
	if _identity_provider.is_valid():
		var resolved: Variant = await _identity_provider.call()
		if not resolved is SdkDataResult:
			operation.complete(ResultScript.failure("AUTH_PROVIDER_INVALID", "Identity provider must return SdkDataResult", 502))
		elif not resolved.ok:
			operation.complete(resolved.copy())
		else:
			var value: Variant = resolved.data.get("access_token")
			token = value.strip_edges() if value is String else ""
	if operation.result == null and (options.cancelled.call() or Time.get_ticks_msec() >= int(options.deadline_msec)):
		operation.complete(ResultScript.failure("AUTH_CANCELLED", "Renewal owner or budget expired", 409))
	if operation.result == null and token.is_empty():
		operation.complete(ResultScript.failure("AUTH_TOKEN_REQUIRED", "No valid upstream identity supplied", 401))
	if operation.result == null:
		var renewed: SdkDataResult = await auth.renew_heimdall_access_token(token, options)
		if operation.result == null and owner == auth.generation and revision + (1 if renewed.ok else 0) == auth.credential_revision:
			if renewed.ok:
				_identity_token = token
				_publish_identity_credential(token)
			operation.complete(renewed)
		elif operation.result == null:
			operation.complete(ResultScript.failure("AUTH_CANCELLED", "Renewal owner changed", 409))
	if operation.result != null and owner == auth.generation:
		var finished: SdkDataResult = operation.result
		var source := str(options.get("source", "http_auth"))
		if source not in ["timer", "foreground", "telemetry", "lobby_recovery", "http_auth"]: source = "http_auth"
		_publish_domain_event("session_credentials_renewed", {"source": source, "ok": finished.ok, "binding_unchanged": finished.ok, "credential_revision": auth.credential_revision})
		if not finished.ok and (finished.status_code == 401 or (finished.error != null and finished.error.code == "SESSION_BINDING_MISMATCH")):
			_renewal_identity_failed.call_deferred(finished.copy(), owner, revision)
	_finish_session_renewal(operation)

func _renewal_identity_failed(result: SdkDataResult, owner: int, revision: int) -> void:
	if _shutdown_started or auth.generation != owner or auth.credential_revision != revision:
		return
	if _control_recovery_active:
		_finish_control_failure(_generation, result)
	else:
		_invalidate_realtime_auth()
		_control_reauth_required = true
		_set_lifecycle_state("waiting_identity")
		lifecycle_failed.emit(result.copy())

var _host_refresh_revision := -1
var _host_refresh_owner: RefCounted
var _host_refresh_requested_at := 0

func has_local_dev_data_identity() -> bool:
	return not _shutdown_started and not _local_dev_data_game_id.is_empty() and not _identity_token.is_empty() and not auth.has_controlled_host()

func _ensure_local_dev_data_token(deadline: int, force_refresh := false) -> SdkDataResult:
	if not has_local_dev_data_identity():
		return ResultScript.failure("SCOPE_DENIED", "Local development data session is unavailable", 403)
	var owner_identity := identity_generation
	if not force_refresh and int(_local_dev_data_session.get("identity_generation", -1)) == owner_identity:
		var cached_token := str(_local_dev_data_session.get("access_token", ""))
		var cached_exp := float(_local_dev_data_session.get("expires_unix", 0.0))
		if not cached_token.is_empty() and cached_exp > Time.get_unix_time_from_system() + 5.0:
			return ResultScript.success({"access_token": cached_token})
	if deadline > 0 and Time.get_ticks_msec() >= deadline:
		return ResultScript.failure("RECOVERY_DEADLINE_MISSED", "HTTP request budget expired", 504)
	var local_opts := {
		"game_id": _local_dev_data_game_id,
		"release_id": "local",
		"local_development": true,
		"requested_scopes": ["telemetry:write", "player_storage:self", "lobby"],
		"cancelled": func() -> bool: return owner_identity != identity_generation or _shutdown_started,
	}
	if deadline > 0:
		local_opts["deadline_msec"] = deadline
	var res: SdkDataResult = await auth._protocol.exchange_identity(_identity_token, auth.client_instance_id, local_opts)
	if owner_identity != identity_generation or _shutdown_started:
		return ResultScript.failure("AUTH_CANCELLED", "Identity changed during local data session exchange", 409)
	if not res.ok:
		return res
	var token := str(res.data.get("access_token", ""))
	var exp_stamp := str(res.data.get("access_token_expires_at", ""))
	if token.is_empty() or exp_stamp.is_empty():
		return ResultScript.failure("AUTH_RESPONSE_INVALID", "Local data session packet is incomplete", 502)
	var exp_unix: float = auth._parse_iso8601(exp_stamp)
	if exp_unix <= Time.get_unix_time_from_system():
		return ResultScript.failure("AUTH_RESPONSE_INVALID", "Local data session token is already expired", 502)
	_local_dev_data_session = {
		"identity_generation": owner_identity,
		"access_token": token,
		"expires_unix": exp_unix,
	}
	return ResultScript.success({"access_token": token})

# Shared preflight for requests carrying a scoped host session. Multiple callers
# wait for the same host rotation and retain their original identity and deadline.
func _ensure_game_scope(scope: String, deadline: int) -> SdkDataResult:
	var unsupported := _check_unsupported_host()
	if unsupported != null: return unsupported
	if scope == "player_storage:self" and auth.has_controlled_host() and is_instance_valid(application.controlled_host) and application.controlled_host.has_player_data():
		return ResultScript.success()
	if not auth.has_game_scope(scope):
		return ResultScript.failure("SCOPE_DENIED", "The current game session does not grant this capability", 403)
	if auth.is_expiring_within(0.0):
		return await _recover_realtime_auth(auth.access_token, {"deadline_msec": deadline})
	return ResultScript.success()

func _recover_realtime_auth(rejected_token: String, options: Dictionary) -> SdkDataResult:
	if not auth.access_token.is_empty() and auth.access_token != rejected_token and not auth.is_expiring_within(0.0):
		return ResultScript.success()
	if _session_is_host_owned():
		var adapter: Node = application.web_host_session if is_instance_valid(application) else null
		if not auth.is_game_scoped_session() or not is_instance_valid(adapter):
			return ResultScript.failure("AUTH_HOST_RENEWAL_REQUIRED", "Host must renew its session", 401)
		var current: RefCounted = auth
		var owner: int = auth.generation
		var revision: int = auth.credential_revision
		var now := Time.get_ticks_msec()
		if _host_refresh_owner != auth or _host_refresh_revision != revision or now - _host_refresh_requested_at >= 8000:
			if not adapter.request_refresh():
				return ResultScript.failure("AUTH_HOST_RENEWAL_REQUIRED", "Host renewal is unavailable", 401)
			_host_refresh_owner = auth
			_host_refresh_revision = revision
			_host_refresh_requested_at = now
		var deadline := mini(int(options.get("deadline_msec", now + 8000)), now + 8000)
		var cancelled: Callable = options.get("cancelled", Callable())
		while is_inside_tree() and not _shutdown_started and auth == current and auth.generation == owner:
			if not is_instance_valid(adapter) or adapter != application.web_host_session or (cancelled.is_valid() and cancelled.call()):
				break
			if auth.credential_revision != revision and not auth.is_expiring_within(0.0):
				return ResultScript.success()
			if Time.get_ticks_msec() >= deadline:
				return ResultScript.failure("AUTH_HOST_RENEWAL_TIMEOUT", "Host renewal timed out", 504)
			await get_tree().process_frame
		return ResultScript.failure("AUTH_CANCELLED", "Host session changed during renewal", 409)
	return await _renew_session_credentials(options)

func _update_telemetry_context(values: Dictionary) -> void:
	if not is_instance_valid(telemetry):
		return
	var context := {
		"game_id": str(values.get("game_id", launch_context.get("game_id", ""))),
		"player_id": str(values.get("player_id", launch_context.get("player_id", ""))),
	}
	var existing: Dictionary = telemetry.context(false)
	for key in ["game_id", "player_id"]:
		if context[key] == "" and existing.has(key):
			context[key] = existing[key]
	for key in ["session_id", "release_id"]:
		if values.has(key):
			context[key] = str(values[key])
		elif existing.has(key):
			context[key] = existing[key]
	_write_telemetry_context(context)

func _clear_telemetry_connection_context() -> void:
	# Only the connection-scoped keys are cleared; static caller context (tags,
	# player/environment metadata, ...) has to survive a match ending.
	_write_telemetry_context({"session_id": "", "release_id": _client_only_release()}, true)

## Drops the previous match's connection state before a re-initialization: the
## game service keeps `session_id/release_id` until its connection is cancelled,
## and the early lifecycle events would otherwise attribute themselves to the run
## that just ended.
func _reset_stale_connection_context() -> void:
	if is_instance_valid(game) and game.has_method("cancel_connection"):
		game.cancel_connection()
	_clear_telemetry_connection_context()


## The identity credential is also the credential a separate telemetry host
## authenticates with (see PlaywaveTelemetryClient.resolve_token). The lifecycle
## owns it; the client only carries a mirror, and a lifecycle without a client
## (fixtures, teardown) must not fail here.
func _publish_identity_credential(token: String) -> void:
	if is_instance_valid(client):
		client.set_identity_access_token(token)

func _publish_domain_event(type: String, properties: Dictionary = {}) -> void:
	events.context = Event.public_context(launch_context)
	_write_telemetry_context(_telemetry_context())
	events.publish(type, properties)


## Connection-scoped keys. An empty value is meaningful here (no active session /
## nothing left to attribute to), so it is always written through: a stale value
## from the previous match must never survive a re-initialization.
const CONNECTION_CONTEXT_KEYS := ["session_id", "release_id"]


## Lifecycle writes telemetry context incrementally: keep whatever the game stored
## (custom `tags`, player/environment metadata, ...) and only update the keys this
## update owns. Empty values are skipped so an incremental update cannot blank a
## caller-provided field, except for the connection-scoped keys above; only the
## explicit clear path passes `allow_empty`.
func _write_telemetry_context(values: Dictionary, allow_empty: bool = false) -> void:
	if not is_instance_valid(telemetry):
		return
	# Baseline is the stored context only: provider values are dynamic and are
	# re-evaluated per event, so a lifecycle write must not bake them in.
	var merged: Dictionary = telemetry.context(false)
	for key in values:
		var value: Variant = values[key]
		if not allow_empty and not CONNECTION_CONTEXT_KEYS.has(key) and value is String and value.strip_edges().is_empty():
			continue
		merged[key] = value
	# Single-player cleanup can clear a session while retaining its launch
	# release. The service still rejects a changed release or any other label.
	if values.get("session_id") == "" and values.has("release_id") and (values.release_id == "" or allow_empty or _shutdown_started):
		telemetry._set_context(merged, _shutdown_started, true)
	else:
		telemetry.set_context(merged)


# Only an actual loopback authority identifies local development. A controlled
# host may leave the SDK's placeholder URL untouched while routing remotely.
func _local_telemetry_endpoint() -> bool:
	if OS.has_feature("web") or Engine.has_singleton("GameWaveHost") or launch_context.get("source") in ["sdk_host", "web_parent", "native"]:
		return false
	var url := base_url.to_lower()
	if not url.begins_with("http://") and not url.begins_with("https://"): return false
	var authority := url.split("://", true, 1)[1].get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)
	if authority.contains("@"): return false
	var host := authority.get_slice(":", 0)
	return host in ["localhost", "127.0.0.1"] or authority == "[::1]" or authority.begins_with("[::1]:")


func _deployment_label() -> String:
	var label := str(launch_context.get("environment", "")).strip_edges()
	if label.is_empty(): label = str(sdk_config.environment).strip_edges()
	return label.left(64)


func _merge_launch_context(context: Dictionary) -> void:
	var was_client_only := _is_client_only_launch()
	launch_context.merge(context, true)
	if was_client_only and not _is_client_only_launch():
		_finish_client_monitoring()
		_write_telemetry_context({"release_id": _telemetry_release()})
	_sync_launch_telemetry()


func _is_client_only_launch() -> bool:
	if is_instance_valid(runtime_server): return false
	var bound_game := str(launch_context.get("game_id", ""))
	if not bound_game.is_empty() and bound_game != sdk_config.game_id: return false
	var kind: String = launch_context.get("runtime_kind", "")
	if not kind.is_empty(): return kind in ["client_only", "local"]
	return launch_context.get("mode", "") in ["single", "local"]


# Only a single-player release belongs to the launch across connection
# clears. A disconnected multiplayer client must lose both connection IDs.
func _client_only_release() -> String:
	if not _is_client_only_launch(): return ""
	var release := str(launch_context.get("release_id", "")).strip_edges()
	if not release.is_empty(): return release
	if is_instance_valid(application):
		var metadata: Dictionary = application._playtime_context()
		if metadata.get("game_id") == sdk_config.game_id and metadata.get("runtime_kind") in ["client_only", "local"] \
				and metadata.get("channel") == launch_context.get("channel", "public") and metadata.get("release_id") is String:
			release = metadata.release_id.strip_edges()
	if not release.is_empty(): return release
	return str(ProjectSettings.get_setting("platform_sdk/release_id", "")).strip_edges()


func _start_client_monitoring() -> void:
	if not _is_client_only_launch() or not is_instance_valid(_playtime) or _shutdown_started \
			or is_instance_valid(_client_metrics) or (_preview != null and _preview.blocks_observation()): return
	_client_metrics = GameWave._start_client_monitoring(self)


func _finish_client_monitoring() -> void:
	var metrics := _client_metrics
	_client_metrics = null
	if is_instance_valid(metrics): metrics.finish()


# Early errors freeze their tags at capture time. Resolve launch attribution
# before app_started or any observer can submit its first event.
func _sync_launch_telemetry() -> void:
	if not is_instance_valid(telemetry): return
	if _is_client_only_launch():
		_write_telemetry_context({"release_id": _telemetry_release()})
	var label := _deployment_label()
	var inferred := label.is_empty() and _local_telemetry_endpoint()
	if inferred: label = "local"
	if not label.is_empty():
		_write_telemetry_context({"environment": label})
	elif _inferred_local_environment:
		# A late hosted launch can supersede a direct loopback placeholder.
		var stored: Dictionary = telemetry.context(false)
		if stored.get("environment") == "local":
			stored.erase("environment")
			telemetry.set_context(stored)
	_inferred_local_environment = inferred
	_start_client_monitoring()


func _telemetry_release() -> String:
	if is_instance_valid(game):
		return game.release_id if not game.release_id.is_empty() else _client_only_release()
	return _client_only_release() if _is_client_only_launch() else str(launch_context.get("release_id", ""))


func _telemetry_context() -> Dictionary:
	var context := launch_context.duplicate(true)
	context["game_id"] = str(context.get("game_id", sdk_config.game_id))
	context["session_id"] = str(game.session_id if is_instance_valid(game) else context.get("session_id", ""))
	context["release_id"] = _telemetry_release()
	var environment := _deployment_label()
	if environment.is_empty() and _local_telemetry_endpoint(): environment = "local"
	if environment.is_empty(): context.erase("environment")
	else: context["environment"] = environment
	context["source_role"] = "client"
	return context

func _request_host_exit(deadline: int, adapter: Node) -> bool:
	if _exit_requested or _shutdown_started: return false
	_request_exit("host_exit", mini(deadline, Time.get_ticks_msec() + 12000), weakref(adapter))
	return true

func request_exit(reason: String = "game_exit") -> void:
	_request_exit(reason, Time.get_ticks_msec() + (12000 if reason in ["host_exit", "window_close"] else 2000))

func _prepare_exit_snapshot() -> void:
	if is_instance_valid(telemetry): telemetry._prepare_exit_snapshot()


func _request_exit(reason: String, deadline: int, host: WeakRef = null) -> void:
	if _exit_requested:
		return
	_exit_requested = true
	if _preview != null: _preview._retire()
	var owner_generation := _generation
	var entry_owner: WeakRef
	var departure: Application.WindowDeparture
	if (host != null or reason == "window_close") and is_instance_valid(application):
		# Reuse the gameplay registration snapshot; negotiated exit never
		# invokes the window departure callback.
		departure = application._capture_window_departure(deadline)
	if host != null:
		entry_owner = PlatformSessionEntry._capture_host_exit_entry(self)
		# The effective tail can be produced by app_exit_requested itself.
		var require_stop: bool = not is_instance_valid(_playtime) or _playtime._requires_exit_stop()
		telemetry._exit_delivery = PlatformTelemetry.ExitDelivery.new(deadline, require_stop)
		# Hold ordinary wakes until finish queues the tails, even without an effective frame.
		telemetry._hold_exit_uploads(true)
	# Start before user callbacks can tear down gameplay. Do not publish
	# until the same request commits and game.shutdown has completed.
	if Time.get_ticks_msec() < deadline: _prepare_exit_snapshot()
	app_exit_requested.emit(reason)
	if host != null and not _host_exit_current(host, entry_owner, departure, deadline): return
	_publish_domain_event("app_exit_requested", {"reason": reason})
	call_deferred("_handle_exit_request", reason, owner_generation, deadline, departure, host, entry_owner)

# A listener can replace the launch synchronously or before deferred cleanup.
# Match the host adapter itself: unrelated session changes can advance _generation.
func _host_exit_gameplay_current(entry_owner: WeakRef, captured: Application.WindowDeparture) -> bool:
	# GameSession.start registers gameplay before its default entry is
	# created on the next frame. Closing the old entry is not proof that
	# no successor exists. The registration generation survives local close.
	return captured != null and is_instance_valid(application) \
		and application._window_departure_current(captured) \
		and PlatformSessionEntry._host_exit_entry_current(self, entry_owner)

func _host_exit_current(host: WeakRef, entry_owner: WeakRef, captured: Application.WindowDeparture, deadline: int) -> bool:
	var adapter: Node = host.get_ref()
	var host_current: bool = is_instance_valid(adapter) and adapter._owns_host_exit()
	if host_current and _host_exit_gameplay_current(entry_owner, captured): return true
	if not _shutdown_started:
		_exit_requested = false
		if is_instance_valid(telemetry) and telemetry._exit_delivery != null:
			telemetry._cancel_exit_snapshot()
			telemetry._exit_delivery = null
			telemetry._hold_exit_uploads(false)
		# A replacement entry in the same host must not be shut down by the old request.
		if host_current: adapter._decline_exit("timed_out" if Time.get_ticks_msec() >= deadline else "failed")
	return false

func _cancel_window_exit() -> void:
	_exit_requested = false
	_window_departure_result = null
	if is_instance_valid(telemetry):
		telemetry._cancel_exit_snapshot()
		telemetry._hold_exit_uploads(false)

func _handle_exit_request(reason: String, owner_generation: int, deadline: int, captured: Application.WindowDeparture,
		host: WeakRef, entry_owner: WeakRef = null) -> void:
	if host != null and not _host_exit_current(host, entry_owner, captured, deadline): return
	if reason == "window_close" and not _shutdown_started:
		var application_changed: bool = is_instance_valid(application) if captured == null else (not is_instance_valid(application) or captured.source.get_ref() != application)
		if owner_generation != _generation or application_changed:
			_cancel_window_exit()
			return
	if reason == "window_close" and not _shutdown_started and is_instance_valid(application):
		# The same notification also reaches the game's async leave handler.
		# Join that operation before invalidating its authority or quitting.
		_window_departure_result = SdkResult.new(409, SdkError.new("OUTCOME_UNKNOWN", "Window departure is pending"))
		var departure: Application.WindowDeparture = await application._prepare_window_departure(deadline, captured)
		if not is_inside_tree(): return
		if not _shutdown_started and (owner_generation != _generation or not departure.current):
			_cancel_window_exit()
			return
		_window_departure_result = departure.result.copy()
		if not _window_departure_result.ok:
			SdkLog.warn("platform", "Gameplay departure was not confirmed before window exit (%s)" % _window_departure_result.error.code)
	# Legacy host exit retains its original pre-shutdown rendering boundary.
	# Negotiated exit must wait until ownership is committed.
	if reason == "host_exit" and host == null: _pause_host_exit_rendering()
	# Preparation, game cleanup and final uploads share the request deadline.
	if host != null:
		# A native notify may be queued until the host pumps its channel.
		# The negotiated host owns final teardown, including deadline expiry.
		var result := await _shutdown_until(reason, deadline, host, entry_owner, captured)
		# A pre-commit refusal already settled the old request. A synchronous
		# host receiver may have submitted a fresh request on the same adapter.
		if not result.ok and result.error != null and result.error.code == "LIFECYCLE_CANCELLED": return
		var adapter: Node = host.get_ref()
		if is_inside_tree() and is_instance_valid(adapter):
			adapter._complete_exit(_exit_status(deadline))
		return
	var budget := maxf(0.0, float(deadline - Time.get_ticks_msec()) / 1000.0) if reason in ["window_close", "host_exit"] else 2.0
	await shutdown(reason, budget)
	if not is_inside_tree(): return
	get_tree().quit()

func _host_exit_is_web() -> bool:
	return OS.has_feature("web")

func _pause_host_exit_rendering() -> void:
	# Keep processing frames for saves while the Web host drains the graphics
	# queue. A closing callback can remove this runtime before it calls quit.
	if _host_exit_is_web() and is_inside_tree() and RenderingServer.render_loop_enabled:
		tree_exited.connect(RenderingServer.set_render_loop_enabled.bind(true), CONNECT_ONE_SHOT)
		RenderingServer.render_loop_enabled = false

func _exit_status(deadline: int) -> String:
	if Time.get_ticks_msec() >= deadline: return "timed_out"
	if _cleanup_state == null or not _cleanup_state.done or not _cleanup_state.flushed \
			or telemetry._exit_delivery == null or not telemetry._exit_delivery.drained():
		var delivery := telemetry._exit_delivery
		SdkLog.warn("platform", "Host exit incomplete done=%s flushed=%s stopped=%s pending=%d stop_required=%s flush_status=%d" % [
			_cleanup_state != null and _cleanup_state.done, _cleanup_state != null and _cleanup_state.flushed,
			delivery != null and delivery.stopped, delivery.pending.size() if delivery != null else -1,
			delivery == null or delivery.stop_required, _cleanup_state.flush_status if _cleanup_state != null else 0])
		return "failed"
	return "drained"

func shutdown(reason: String = "game_exit", timeout_seconds: float = 2.0) -> SdkDataResult:
	return await _shutdown_until(reason, Time.get_ticks_msec() + int(maxf(timeout_seconds, 0.0) * 1000.0))

func _shutdown_until(reason: String, deadline: int, host: WeakRef = null, entry_owner: WeakRef = null,
		captured: Application.WindowDeparture = null) -> SdkDataResult:
	if _login_connection_warmup != null: _login_connection_warmup.close()
	if _lobby_connection_warmup != null: _lobby_connection_warmup.close()
	if _shutdown_complete:
		return _shutdown_result.copy()
	if not _shutdown_started:
		if not _exit_requested and Time.get_ticks_msec() < deadline: _prepare_exit_snapshot()
		if is_instance_valid(_playtime):
			var finish_current := Callable()
			if host != null:
				finish_current = func() -> bool:
					var adapter: Node = host.get_ref()
					return is_instance_valid(adapter) and adapter._owns_host_exit() \
						and _host_exit_gameplay_current(entry_owner, captured)
			_playtime.finish(finish_current, reason)
		# Final sampling calls the provider synchronously. It can replace the
		# launch before configure() becomes fenced by _shutdown_started.
		if host != null and not _host_exit_current(host, entry_owner, captured, deadline):
			return ResultScript.failure("LIFECYCLE_CANCELLED", "Host launch changed during final sampling", 409)
		_shutdown_started = true
		_cleanup_state = ShutdownCompletion.new(reason)
		if is_instance_valid(telemetry): telemetry._confirm_exit_snapshot()
		_finish_client_monitoring()
		# Direct shutdown can also precede reveal. Stop only this gate's
		# pending reads at commit without sending another preview receipt.
		if _preview != null: _preview._stop_preview_load()
		# A refused request (including replacement during final sampling)
		# must not leave the successor's Web renderer disabled.
		if host != null and reason == "host_exit": _pause_host_exit_rendering()
		# Only the committed, negotiated host shutdown retires its current
		# gameplay entry before the shared connection is invalidated.
		if host != null and entry_owner != null:
			var entry: PlatformSessionEntry = entry_owner.get_ref()
			if is_instance_valid(entry): entry._commit_host_exit()
		_invalidate_generation()
		_cancel_initialization()
		if _shutdown_complete:
			return _shutdown_result.copy()
		_set_lifecycle_state("closing")
		if _shutdown_complete:
			return _shutdown_result.copy()
		if is_instance_valid(net_session):
			net_session.close_transport(reason)
		for service in [lobby, party, chat]:
			if is_instance_valid(service):
				service.cancel_pending()
		if _shutdown_complete:
			return _shutdown_result.copy()
		_finish_cleanup(reason, _cleanup_state, deadline)
	var completion := _cleanup_state
	while not completion.done and not _shutdown_complete and Time.get_ticks_msec() < deadline:
		# Spend existing game-cleanup frames first. Multiple shutdown callers
		# share the observer's once-per-frame admission guard.
		if not completion.game_done and is_instance_valid(_playtime) and _playtime._has_direct_exit_tail():
			# Never hold other routes across a host shutdown or an
			# unusable upload turn. Recheck once cleanup finishes.
			if completion.reason == "host_exit" or _playtime._direct_exit_needs_capacity() or not telemetry._direct_exit_turn_available(deadline, true):
				telemetry._hold_exit_uploads(false)
			else:
				_playtime._retry_ordinary_exit()
				if _shutdown_complete: break
				if not _playtime._has_direct_exit_tail(): telemetry._hold_exit_uploads(false)
		if completion.game_done and completion.telemetry_idle_deadline >= 0:
			var now := Time.get_ticks_msec()
			# Queued work includes first attempts waiting for credit as well
			# as retries in backoff. Critical session and host-handoff work keep
			# the original host deadline; best-effort direct background work is
			# bounded by telemetry's direct-background exit cap.
			if completion.reason == "host_exit" and not completion.recovered_only and is_instance_valid(telemetry) and telemetry._has_pending_uploads():
				completion.telemetry_idle_deadline = mini(deadline, mini(now + 250, telemetry._host_exit_idle_cap_ms(deadline)))
			elif now >= completion.telemetry_idle_deadline: break
		await get_tree().process_frame
	# Another caller may have committed the close while this caller was waiting.
	# Keep the first result and persisted decision, even if cleanup finishes later.
	if _shutdown_complete:
		return _shutdown_result.copy()
	var cleanup_done := completion.done or completion.game_done
	var exit_reason := str(completion.reason)
	# Persist the explicit close decision and its final diagnostic state
	# together. The lifecycle signal still follows service teardown.
	current_run["lifecycle_state"] = "closed"
	_commit_shutdown(exit_reason, cleanup_done)
	# The caller's deadline can expire while game cleanup is still pending.
	if is_instance_valid(_playtime): _playtime._end_admission_retry()
	_detach_services()
	if is_instance_valid(game) and game.has_method("close"):
		game.close()
	if is_instance_valid(online):
		online.close_provider(exit_reason)
	if is_instance_valid(auth):
		auth.close()
	if is_instance_valid(client):
		client.close()
	_set_lifecycle_state("closed")
	telemetry.close()
	_run_diagnostics.close()
	events.close()
	return _shutdown_result.copy()

func _commit_shutdown(reason: String, cleanup_done: bool) -> void:
	if _shutdown_complete:
		return
	# Publish terminal ownership before callbacks can resume or remove the node.
	var close_data := {"status": "closed", "timed_out": not cleanup_done}
	# A pending/retired window request does not own an independent explicit
	# shutdown. Implicit tree removal still preserves its unconfirmed outcome.
	var window_exit := reason == "window_close" or not _shutdown_started
	var departure_confirmed := not window_exit or _window_departure_result == null or _window_departure_result.ok
	_shutdown_result = ResultScript.success(close_data) if departure_confirmed else ResultScript.new(close_data, _window_departure_result.status_code, _window_departure_result.error)
	_shutdown_complete = true
	current_run["exit_reason"] = reason
	current_run["clean_exit"] = cleanup_done and departure_confirmed
	_write_run_state(current_run)

## Await the owned cleanup result; legacy return_to_lobby retains its kickoff reply.
func return_to_lobby_completed() -> SdkDataResult:
	var kicked := return_to_lobby()
	if not kicked.ok: return kicked
	var operation := _lobby_cleanup
	if operation.result == null: await operation.finished
	return operation.result

func return_to_lobby() -> SdkDataResult:
	if _shutdown_started:
		return ResultScript.failure("INTERNAL_UNAVAILABLE", "Platform is shutting down", 409)
	if _lobby_cleanup != null:
		if _lobby_cleanup.result != null:
			_retry_solo_cleanup(true)
		else:
			_lobby_cleanup.return_requested = true
		return ResultScript.success({"status": "cleanup_started"})
	var completion := LobbyCleanupOperation.new(_generation + 1)
	completion.match_play_id = game._match_play_id
	if not completion.match_play_id.is_empty():
		completion.solo_room = lobby._unadmitted_solo_match_room()
	_lobby_cleanup = completion
	# Retain the disconnect result before cancellation can hide an async failure.
	_disconnect_for_lobby(completion)
	_invalidate_generation()
	_cancel_initialization()
	for service in [lobby, party, chat]:
		service.cancel_pending()
	_set_lifecycle_state("returning_to_lobby")
	_finish_return_to_lobby.call_deferred(completion)
	return ResultScript.success({"status": "cleanup_started"})

func _retry_solo_cleanup(return_requested: bool) -> LobbyCleanupOperation:
	var previous := _lobby_cleanup
	var completion := LobbyCleanupOperation.new(previous.generation)
	completion.solo_room = previous.solo_room
	completion.match_play_id = previous.match_play_id
	completion.transport_done = previous.transport_done
	completion.transport_result = previous.transport_result
	completion.return_requested = return_requested
	_lobby_cleanup = completion
	_set_lifecycle_state("returning_to_lobby")
	_finish_return_to_lobby.call_deferred(completion)
	return completion

func _disconnect_for_lobby(completion: LobbyCleanupOperation) -> void:
	completion.transport_result = await net_session.disconnect_session("return_to_lobby")
	completion.transport_done = true

func _finish_return_to_lobby(completion: LobbyCleanupOperation) -> void:
	var results: Array[SdkDataResult] = []
	# A sent solo command can outlive the local room owner. Leave an empty
	# lobby locally and let control recovery settle the original command.
	if not completion.solo_room.is_empty():
		var current := func() -> bool: return _cleanup_is_current(completion)
		var stopped: SdkDataResult = await lobby._leave_solo_match(completion.solo_room, completion.match_play_id, current)
		if not stopped.ok:
			while not completion.transport_done and _cleanup_is_current(completion):
				await get_tree().process_frame
			if not _cleanup_is_current(completion):
				return
			# Keep this exact match owned until cancellation and room leave both succeed.
			var failure := SdkDataResult.new({}, stopped.status_code, AgentContract.error(stopped))
			_set_lifecycle_state("error")
			completion.complete(failure)
			if completion.return_requested:
				returned_to_lobby.emit(failure.copy())
			return
	elif not lobby.current_room.is_empty() or lobby.control_ready or not _has_unsettled_match_play():
		results.append(await lobby.leave_room())
	if not _cleanup_is_current(completion):
		return
	results.append(await party.leave_party())
	while not completion.transport_done and _cleanup_is_current(completion):
		await get_tree().process_frame
	if not _cleanup_is_current(completion):
		return
	results.append(completion.transport_result)
	lobby.reset_session()
	party.reset()
	chat.reset()
	for key in ["room_id", "game_session_id", "world_shard_id", "expected_runtime_epoch", "wake_if_dormant", "map_routing", "world_rejoin", "shard_policy"]:
		_game_options.erase(key)
		launch_context.erase(key)
	_returned_to_lobby = true
	_lobby_return_revision += 1
	_game_options["entry_mode"] = "lobby"
	var config: Dictionary = sdk_config.resolve(launch_context, _game_options)
	config["player_id"] = str(launch_context.get("player_id", ""))
	game.configure(config)
	results.append(await lobby.list_rooms({"game_id": str(sdk_config.game_id), "mode": config.mode, "region": config.region}))
	if not _cleanup_is_current(completion):
		return
	_lobby_cleanup = null
	var result := ResultScript.success({"status": "returned_to_lobby"})
	for item in results:
		if not item.ok:
			result = SdkDataResult.new({}, item.status_code, AgentContract.error(item))
			break
	if result.ok:
		if not completion.solo_room.is_empty() and online.provider is MultiplayerOnlineProvider \
				and online.provider._protocol.realtime.command_outcomes().is_empty():
			online.provider.resume_control()
		_initialized = ResultScript.success({"status": "lobby_ready"})
		_set_lifecycle_state("lobby_ready")
	else:
		# Failed cleanup must not leave a success cache that bypasses retry.
		_initialized = null
		_set_lifecycle_state("error")
	if _cleanup_is_current(completion) and _has_unsettled_match_play():
		_on_lobby_disconnected()
	completion.complete(result)
	if completion.return_requested:
		returned_to_lobby.emit(result.copy())

func _has_unsettled_match_play() -> bool:
	if not online.provider is MultiplayerOnlineProvider:
		return false
	return online.provider._protocol.realtime.command_outcomes().any(func(command: Dictionary) -> bool: return command.op == "match_play")

func _cleanup_is_current(completion: LobbyCleanupOperation) -> bool:
	return not _shutdown_started and int(completion.generation) == _generation

func _invalidate_generation() -> void:
	_world_control_pause = null
	var identity := _identity_operation
	_identity_operation = null
	if _lobby_cleanup != null and _lobby_cleanup.generation == _generation:
		var cancelled := _lobby_cleanup
		_lobby_cleanup = null
		cancelled.complete(ResultScript.failure("CONNECTION_CANCELLED", "Lobby cleanup was superseded", 409))
	_generation += 1
	_client_ownership_busy = false
	_client_ownership_primary = null
	_client_ownership_game = null
	_client_takeover_busy = false
	if _control_recovery_active:
		_control_recovery_active = false
		_control_cancelling = true
		if is_instance_valid(online) and is_instance_valid(online.provider) and online.provider.has_method("cancel_control_attempt"):
			online.provider.cancel_control_attempt()
		_control_cancelling = false
	_control_recovery_terminal = null
	if is_instance_valid(session):
		session.clear_control_snapshot()
	if is_instance_valid(world):
		world.cancel_pending()
	_initialized = null
	managed_connection_result = null
	_transport_retry = false
	if is_instance_valid(game) and game.has_method("suspend_connections"):
		game.suspend_connections()
	if identity != null:
		identity.complete(ResultScript.failure("LIFECYCLE_CANCELLED", "Identity initialization was superseded", 409))

func _finish_cleanup(reason: String, completion: ShutdownCompletion, deadline: int) -> void:
	if is_instance_valid(game):
		await game.shutdown(reason)
	completion.game_done = true
	if _shutdown_complete:
		completion.done = true
		return
	# Limit idle waiting independently of the game's cleanup deadline.
	var cutoff := mini(deadline, Time.get_ticks_msec() + 250)
	completion.telemetry_idle_deadline = cutoff
	if is_instance_valid(telemetry):
		if reason == "host_exit" and Time.get_ticks_msec() < deadline:
			telemetry._begin_host_exit(cutoff)
			telemetry._hold_exit_uploads(false)
			# A full CPU frame can leave the final observations just outside
			# the upload queue. Reuse the idle window, never the game's time.
			while is_inside_tree() and is_instance_valid(_playtime) and Time.get_ticks_msec() < completion.telemetry_idle_deadline \
					and _playtime._retry_host_prior_work():
				# Host exit stops automatic drains. A deferred report must not
				# hold the first upload waiting for its own queue slot.
				# A failure on the other route can still free a slot. Admission
				# rechecks capacity and ownership on the next frame.
				var waiting_bytes: int = _playtime._startup_capacity_bytes()
				if waiting_bytes == 0 and telemetry._exit_delivery != null:
					waiting_bytes = telemetry._exit_delivery.waiting_bytes
				if (waiting_bytes > 0 or _playtime._only_interval_pending()) and telemetry._has_pending_uploads():
					await telemetry._drain_exit_capacity(maxf(0.0, float(deadline - Time.get_ticks_msec()) / 1000.0), waiting_bytes)
					if _shutdown_complete: return
					if not is_inside_tree() or Time.get_ticks_msec() >= completion.telemetry_idle_deadline: break
				await get_tree().process_frame
				if _shutdown_complete: return
		# Old hosts can have a legacy snapshot, admitted prefix or another
		# route waiting. Drain those under their existing policy first.
		# Recovery can only use what remains of the original idle window.
		var prior_ok := true
		if reason == "host_exit" and is_instance_valid(_playtime) and _playtime._has_direct_exit_tail():
			if telemetry._host_exit_has_prior_work():
				await _flush_shutdown_telemetry(completion, deadline)
				if _shutdown_complete: return
				prior_ok = completion.flushed
			completion.recovered_only = true
			completion.telemetry_idle_deadline = cutoff
		if reason != "host_exit" and Time.get_ticks_msec() < cutoff:
			telemetry._begin_session_exit(cutoff)
		if reason != "host_exit" or completion.recovered_only:
			while is_inside_tree() and is_instance_valid(_playtime) and telemetry._direct_exit_turn_available(cutoff):
				# A full queue cannot admit the suffix while uploads are held.
				# Send the prefix under this same cutoff and keep the legacy
				# snapshot for the final flush. Never retry an admitted record.
				if _playtime._direct_exit_needs_capacity() and telemetry._has_pending_uploads():
					telemetry._begin_direct_exit_flush()
					var remaining := maxf(0.0, float(cutoff - Time.get_ticks_msec()) / 1000.0)
					var prefix: SdkDataResult = await telemetry._flush_batches(remaining, true)
					if _shutdown_complete: return
					prior_ok = prior_ok and prefix.ok
					if not prefix.ok or not is_instance_valid(_playtime) or not telemetry._direct_exit_turn_available(cutoff): break
				if completion.recovered_only:
					if not _playtime._has_direct_exit_tail() or not _playtime._retry_admission() or not _playtime._has_direct_exit_tail(): break
				elif not _playtime._retry_ordinary_exit(): break
				await get_tree().process_frame
				if _shutdown_complete: return
			if _shutdown_complete: return
			telemetry._begin_direct_exit_flush()
		if is_instance_valid(_playtime): _playtime._settle_on_shutdown(reason)
		var flush_deadline := deadline if reason == "host_exit" and not completion.recovered_only else cutoff
		await _flush_shutdown_telemetry(completion, flush_deadline)
		completion.flushed = prior_ok and completion.flushed
	completion.done = true

# Join an existing drain without replacing its deadline or replaying
# a completed legacy flush. Close still owns the terminal decision.
func _flush_shutdown_telemetry(completion: ShutdownCompletion, flush_deadline: int) -> void:
	var reason := completion.reason
	while not _shutdown_complete:
		var remaining := flush_deadline - Time.get_ticks_msec()
		if reason == "host_exit" and remaining <= 0: break
		var result: SdkDataResult = await telemetry.flush(maxf(0.0, float(remaining) / 1000.0))
		completion.flushed = result.ok
		if not result.ok: completion.flush_status = result.status_code
		# A background flush may have owned a shorter deadline. Join it
		# before using the remaining time for pending final records.
		if _shutdown_complete or not is_inside_tree() or Time.get_ticks_msec() >= flush_deadline: break
		if not result.ok and (result.error == null or result.error.code != "TELEMETRY_FLUSH_TIMEOUT"): break
		var pending: Dictionary = telemetry.stats()
		if int(pending.get("queued", 0)) == 0 and int(pending.get("in_flight", 0)) == 0 \
				and not telemetry._has_pending_final_snapshot() \
				and not (reason == "host_exit" and telemetry._legacy_flush_pending): break
		await get_tree().process_frame

func _exit_tree() -> void:
	if _world_control_owner != null: _world_control_owner.clear_deadline_timer()
	if is_instance_valid(_playtime): _playtime.finish()
	if _login_connection_warmup != null: _login_connection_warmup.close()
	if _lobby_connection_warmup != null: _lobby_connection_warmup.close()
	if game_config != null: game_config.update_scope("", "", -1, false)
	var shutdown_pending := _shutdown_started and not _shutdown_complete
	if not _shutdown_complete and not _crash_seen:
		var cleanup_done := not _shutdown_started or (_cleanup_state != null and (_cleanup_state.done or _cleanup_state.game_done))
		var exit_reason := _cleanup_state.reason if _cleanup_state != null else str(current_run.get("exit_reason", "process_exit"))
		_commit_shutdown(exit_reason, cleanup_done)
	elif shutdown_pending:
		# Keep the crash marker, but still fence a suspended shutdown continuation.
		_shutdown_result = ResultScript.success({"status": "closed", "timed_out": true})
		_shutdown_complete = true
	if is_instance_valid(telemetry):
		telemetry.close()
	_run_diagnostics.close()
	events.close()
	if is_instance_valid(game) and game.has_method("close"):
		game.close()
	_generation += 1
	_shutdown_started = true
	var identity := _identity_operation
	_identity_operation = null
	if identity != null: identity.complete(ResultScript.failure("LIFECYCLE_CANCELLED", "Platform was removed during identity initialization", 409))
	if _lobby_cleanup != null: _lobby_cleanup.complete(ResultScript.failure("CONNECTION_CANCELLED", "Platform was removed during cleanup", 409))
	if is_instance_valid(world):
		world.cancel_pending()
	_cancel_initialization()
	_detach_services()
	if is_instance_valid(online):
		online.close_provider("node_removed")
	if is_instance_valid(auth):
		auth.close()
	if is_instance_valid(client):
		client.close()
	if is_instance_valid(net_session):
		net_session.close_transport("node_removed")
	if shutdown_pending:
		_set_lifecycle_state("closed")

func _report_app_started() -> void:
	await _report_lifecycle_event("app_started", {
		"run_id": current_run.get("run_id", ""),
		"previous_run_unclean": not previous_run.is_empty() and not previous_run.get("clean_exit", false),
		"launch_context": _public_context(launch_context),
	})

func _report_lifecycle_event(event_name: String, properties: Dictionary) -> void:
	if not is_instance_valid(telemetry):
		return
	_publish_domain_event(event_name, properties)

func _read_launch_context() -> Dictionary:
	return Application.read_launch_context()

func _read_run_state() -> Dictionary:
	return RunState.read_state()

func _write_run_state(value: Dictionary) -> void:
	# Keep the watcher until the final snapshot is on disk. If the commit
	# failed, sdk_state_changed("closed") still makes its original attempt.
	if RunState.write_state(value) and _shutdown_complete and value.get("lifecycle_state") == "closed":
		_run_diagnostics.close()

func _detach_services() -> void:
	if is_instance_valid(lobby):
		lobby.detach_provider()
	if is_instance_valid(party):
		party.set_provider(null)
	if is_instance_valid(chat):
		chat.set_provider(null)

func _on_client_ownership_result(result: SdkDataResult) -> void:
	if _client_replaced or _shutdown_started or _changing_identity or result.ok or result.error == null: return
	if result.error.code == "CLIENT_REPLACED": _mark_client_replaced()
	else: _offer_client_takeover(result)

func _offer_client_takeover(result: SdkDataResult) -> void:
	if result.error == null or result.error.code not in ["MEMBERSHIP_OWNER_CONFLICT", "WORLD_MEMBERSHIP_OWNER_CONFLICT", "GAME_CLIENT_OWNER_CONFLICT", "USER_ACTIVE_GAME_CONFLICT"]: return
	_client_conflict = true
	var context: Variant = result.error.details.get("context", {})
	if not context is Dictionary or not context.get("takeover_scope") is String or not context.get("takeover_owner") is String: return
	if not is_instance_valid(application) or not is_instance_valid(application.web_bridge): return
	if _client_takeover_busy or (_client_takeover_scope == context.takeover_scope and _client_takeover_owner == context.takeover_owner and _client_takeover_release == (result.error.code == "USER_ACTIVE_GAME_CONFLICT")): return
	_client_takeover_scope = context.takeover_scope
	_client_takeover_owner = context.takeover_owner
	_client_takeover_release = result.error.code == "USER_ACTIVE_GAME_CONFLICT"
	_client_takeover_id = "takeover-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var bridge: Node = application.web_bridge
	if not bridge.client_takeover_requested.is_connected(_confirm_client_takeover): bridge.client_takeover_requested.connect(_confirm_client_takeover)
	var occupied := _client_takeover_scope.trim_prefix("game:") if _client_takeover_release and _client_takeover_scope.begins_with("game:") else ""
	bridge.offer_client_takeover(_client_takeover_scope.begins_with("game:"), _client_takeover_release, occupied)

func _confirm_client_takeover() -> void:
	if _client_replaced or _shutdown_started or _client_takeover_busy or _client_takeover_scope.is_empty() or _host_owns_client_ownership(): return
	_client_takeover_busy = true
	var generation := _generation
	var source_client := client
	var current := _client_owner_is_current.bind(generation, auth, auth.generation, source_client)
	var deadline := Time.get_ticks_msec() + 70000
	var bridge: Node = application.web_bridge
	while current.call() and Time.get_ticks_msec() < deadline:
		var result: TakeoverProtocol.TakeoverResult = await TakeoverProtocol.confirm(source_client, _client_takeover_id, _client_takeover_scope, _client_takeover_owner, _client_takeover_release)
		if not current.call(): break
		if result.ok:
			var status: String = result.status
			if status == "ready":
				_client_takeover_busy = false
				var resumed_room := _client_takeover_scope.trim_prefix("lobby:") if _client_takeover_scope.begins_with("lobby:") else ""
				bridge.report_client_takeover("ready", resumed_room)
				return
			if status != "pending": break
		elif result.status_code in [400, 401, 403, 404, 409, 422]:
			if result.error != null and result.error.code == "CLIENT_OWNER_CHANGED":
				_client_takeover_busy = false
				bridge.report_client_takeover("stale")
				return
			break
		await get_tree().create_timer(1.0).timeout
	if generation != _generation or _shutdown_started: return
	_client_takeover_busy = false
	if not current.call(): return
	bridge.report_client_takeover("failed")

func _host_owns_client_ownership(source_auth: RefCounted = auth) -> bool:
	return source_auth != null and (source_auth.is_game_scoped_session() or (source_auth.has_method("has_controlled_host") and source_auth.has_controlled_host()))

func _client_owner_is_current(generation: int, source_auth: RefCounted, auth_generation: int, source_client: PlatformClient) -> bool:
	return generation == _generation and not _shutdown_started and auth == source_auth \
			and source_auth.generation == auth_generation and client == source_client and not _host_owns_client_ownership(source_auth)

func _ownership_poll_current(poll: OwnershipPoll) -> bool:
	return poll != null and _client_owner_is_current(poll.lifecycle_generation, poll.source_auth, poll.auth_generation, poll.source_client) \
			and poll.credential_revision == auth.credential_revision

func _ownership_poll(scope: String, previous: OwnershipPoll) -> OwnershipPoll:
	if previous != null and previous.scope == scope and _ownership_poll_current(previous): return previous
	var poll := OwnershipPoll.new()
	poll.scope = scope
	poll.source_auth = auth
	poll.auth_generation = auth.generation
	poll.credential_revision = auth.credential_revision
	poll.source_client = client
	poll.lifecycle_generation = _generation
	return poll

func _prepare_ownership_polls(scope: String) -> void:
	var previous := _client_ownership_primary
	_client_ownership_primary = _ownership_poll(scope, previous)
	if previous != _client_ownership_primary:
		_client_ownership_busy = false
	var game_id := str(sdk_config.game_id)
	var game_scope := "game:" + game_id if not game_id.is_empty() and not scope.begins_with("game:") else ""
	if game_scope.is_empty():
		_client_ownership_game = null
	else:
		var old_game := _client_ownership_game
		_client_ownership_game = _ownership_poll(game_scope, old_game)
		if old_game != _client_ownership_game:
			_client_ownership_game.elapsed = _client_ownership_game.delay

func _ownership_scope() -> String:
	# Polling and late-response fences run every frame; do not copy World members.
	var shard_id := world._current_shard_id() if world != null else ""
	if not shard_id.is_empty(): return "world:" + shard_id
	if is_instance_valid(lobby) and not lobby.current_room.is_empty(): return "lobby:" + str(lobby.current_room.get("room_id", ""))
	return ""

func _poll_client_ownership(delta: float) -> void:
	if _client_replaced or _shutdown_started or not _authenticated or _client_conflict or _changing_identity: return
	if _host_owns_client_ownership(): return
	var scope := _ownership_scope()
	if scope.is_empty():
		_client_ownership_primary = null
		_client_ownership_game = null
		_client_ownership_busy = false
		return
	_prepare_ownership_polls(scope)
	if _client_ownership_busy or _client_ownership_primary.stopped: return
	_client_ownership_primary.elapsed += delta
	if _client_ownership_game != null: _client_ownership_game.elapsed += delta
	if _client_ownership_primary.elapsed < _client_ownership_primary.delay: return
	_check_client_ownership(scope)

func _finish_ownership_poll(poll: OwnershipPoll, result: TakeoverProtocol.OwnershipResult) -> void:
	poll.elapsed = 0.0
	if result.ok:
		poll.delay = 2.0
	elif result.status_code in [400, 401, 403, 404, 405, 410, 422, 501]:
		# A denied/retired/unsupported read cannot recover with this credential
		# and scope. Auth publication or a new scope creates a fresh observer.
		poll.stopped = true
	else:
		poll.delay = minf(30.0, poll.delay * 2.0)

func _check_client_ownership(scope: String) -> void:
	if _client_replaced or _shutdown_started or _changing_identity or _host_owns_client_ownership(): return
	_prepare_ownership_polls(scope)
	var poll := _client_ownership_primary
	if _client_ownership_busy or poll.stopped: return
	_client_ownership_busy = true
	poll.elapsed = 0.0
	var selected_scope := _ownership_scope()
	var result: TakeoverProtocol.OwnershipResult = await TakeoverProtocol.ownership(poll.source_client, scope)
	if _client_ownership_primary != poll: return
	if not _ownership_poll_current(poll) or _ownership_scope() != selected_scope:
		_client_ownership_busy = false
		return
	_finish_ownership_poll(poll, result)
	if result.ok and not result.replaced:
		var game_poll := _client_ownership_game
		if game_poll != null and not game_poll.stopped and game_poll.elapsed >= game_poll.delay:
			var global_result: TakeoverProtocol.OwnershipResult = await TakeoverProtocol.ownership(poll.source_client, game_poll.scope)
			if _client_ownership_primary != poll: return
			if not _ownership_poll_current(poll) or _ownership_scope() != selected_scope or _client_ownership_game != game_poll:
				_client_ownership_busy = false
				return
			_finish_ownership_poll(game_poll, global_result)
			if global_result.ok: result = global_result
	_client_ownership_busy = false
	if result.ok and result.replaced: _mark_client_replaced()

func _mark_client_replaced() -> void:
	if _client_replaced: return
	if is_instance_valid(_playtime): _playtime.observe_client_replaced()
	_client_replaced = true
	_client_conflict = false
	_transport_retry = false
	_invalidate_generation()
	_initialization_requested = false
	_initialized = null
	managed_connection_result = null
	net_session.close_transport("CLIENT_REPLACED")
	if is_instance_valid(online.provider): online.provider.close_socket()
	var result := ResultScript.failure("CLIENT_REPLACED", "This game continued in another client", 409)
	_set_lifecycle_state("client_replaced")
	lifecycle_failed.emit(result)
	if is_instance_valid(application) and is_instance_valid(application.web_bridge): application.web_bridge.report_client_replaced()
	if is_instance_valid(application) and is_instance_valid(application.native_bridge) and application.native_bridge.has_method("report_client_replaced"): application.native_bridge.report_client_replaced()
