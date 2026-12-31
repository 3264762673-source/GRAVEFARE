## Client-side entry point of a gameplay session. Coordinates platform admission
## and MoveSync through one gameplay state machine. Start/close are idempotent;
## input is accepted only in READY. Platform owns connection credentials and
## recovery, while MoveSync retains its netfox backend. The authoritative
## counterpart is [SessionServer].
##
##     var session := GameSession.start(self, {"player_scene": preload("res://player.tscn")})
##     session.on_ready.connect(_on_ready)
##     session.set_input({"move": direction})
##
## Session telemetry is on by default; pass `{"monitoring": false}` to
## [method start] to opt this session out (see SessionMetrics).
class_name GameSession
extends Node

const ConnectionNotice := preload("./connection_notice.gd")
var _connection_notice: ConnectionNotice
var _notice_retry := false
var _waiting_for_previous_visit := false
var _retry_policy: ConnectionNotice.Policy

const InactivityChannel := preload("./inactivity_channel.gd")
var _inactivity: Node
var _inactivity_leaving := false
var _inactivity_waiter: SessionOperation
const _RESUME_WINDOW_MS := 10000
# A retry belongs to this session. Zero waits for foreground, a positive
# deadline covers a late disconnect, and -1 means no attempt is available.
var _resume_until := -1

## Seconds until inactivity departure; zero clears the warning. SDK also displays a localized notice.
signal inactivity_warning(seconds_left: int)

const PreferencesChannel := preload("../preferences/preferences_channel.gd")
const PreferencesClient := preload("../preferences/preferences_client.gd")

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const _DiagnosticCodes := preload("res://addons/gamewave_sdk/platform/contracts/connection/connection_diagnostic_codes.gd")
const _EntryProbe := preload("res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd")

# Public client session API; see the class description above.

## Emitted once per admission when the transport is available; [param payload] retains extensible connection diagnostics, with the connected peer under [code]"peer"[/code].
## It reports transport setup only and does not authorize input: send input after
## [signal on_ready].
signal on_connected(payload: Dictionary)
## Emitted once per admission when the server has accepted this client (state
## AUTH_OK), before [signal on_ready]. [param context] describes the session.
signal on_authenticated(context: GameSessionContext)
## Emitted once when the session becomes READY: admitted and the local player's
## authoritative entity exists. Input is accepted from now on ([method set_input]).
## A first-entry map transfer ([signal transfer_started]) precedes it. It needs current
## authoritative evidence of the local entity and does not promise that the whole world
## has replayed.
signal on_ready(context: GameSessionContext)
## Emitted once when the session fails (state FAILED), for example on timeout or
## a connection error. [param error] carries the code, message and retryability;
## the same result is available from [method error]. A startup deadline or any entry
## failure emits it; the session then retires local callbacks and peer resources, and late
## work cannot revive it. Inactivity reports [code]INACTIVITY_TIMEOUT[/code] after
## ordinary leave cleanup; details include [code]departure_confirmed[/code] and
## [code]departure_code[/code]. Clear the game session reference and wait for explicit
## player reentry. Always connect it: startup never waits forever.
signal on_failed(error: SessionResult)
## Emitted after READY for each player entity that appears, including this
## client's own. [param player_id] is the player's peer ID; [param character] is
## its Character node. Entities that spawned before READY are announced when
## READY is reached. With area of interest, it fires when a player comes into range.
## The local Character is the one whose [param player_id] equals
## [code]multiplayer.get_unique_id()[/code] (or [method MoveSync.mine]); MoveSync's
## [code]character_added(peer_id, node)[/code] passes the same peer ID. Despite the parameter name
## it is not the game-scoped identity of [member GameSessionContext.player_id].
signal player_added(player_id: int, character: Node)
## Emitted when a previously announced player entity is removed (for example the
## player disconnected or left this client's view, or the session tore down its
## synchronization). [param player_id] is the peer ID.
signal player_removed(player_id: int)
## Admitted players in this authoritative session, including this client. Follows every
## accepted roster revision, even when the count is unchanged, so refresh nameplates here.
signal online_count_changed(count: int)
## Authoritative admitted membership, independent of entity replay or local teardown.
## Emitted in READY when another member joins the session. The first roster snapshot is a
## silent baseline. A reused peer ID with a changed join timestamp emits [signal member_left]
## followed by this signal.
signal member_joined(member: SessionMember)
## Emitted in READY when a member leaves the session. Local teardown does not
## announce every remote member as left.
signal member_left(member: SessionMember)
## The local player starts a map change, including its first entry, which comes
## before on_ready. When `transfer.scene_required`, load the map and answer with
## transfer.ready(scene) or transfer.fail(reason) (session/README.md, "Client").
## Connect it before the session becomes ready: a transfer that needs a scene
## fails with `map_loader_missing` when nothing is connected.
signal transfer_started(transfer: MapTransfer)
## The local player's entity exists in `map_name`.
signal transfer_completed(map_name: String)
## Synchronized bodies become available with their current view state.
signal entity_added(id: int, node: Node, kind: StringName)
## Emitted when a synchronized body announced by [signal entity_added] is removed; [param kind] is its entity kind.
signal entity_removed(id: int, kind: StringName)
## A transient event about a currently visible Character or server body.
signal entity_event(player_id: int, event: StringName, payload: Dictionary)
## Player-facing progress only; the integration retains Visit/Grant authority.
## While `state` is CLOSING_SOURCE, CONNECTING_TARGET or RETURNING_SOURCE the
## session is suspended and gameplay input is frozen; `on_ready` fires again
## only after the scene, the server activation and the arrival are confirmed.
## The realtime identity, lobby and party are not recreated. Needs
## `"world_transfer": true` in the start options.
signal world_transfer_changed(state: String, reason: String)
## Before admission only. The backend replaces a failed runtime while retaining
## the logical World; observing progress never resets this session's deadline.
signal startup_retrying(attempt: int, max_attempts: int, reason: String)
## The synchronization stream changed health. This never changes session state;
## games decide whether to warn, pause input or recover.
signal sync_health_changed(previous: String, current: String, details: SessionSyncHealth)
## Optional gameplay observations. Simulation and cleanup do not need listeners.
## @experimental: Optional observation for the opt-in typed simulation API.
signal action_rejected(action: SimAction, result: SessionResult)
## @experimental: Optional observation for the opt-in typed simulation API.
signal event_received(event: SimEvent)

## SDK-owned configurable byte delivery. Configure streams before sending.
var delivery: SessionDelivery:
	get: return transport as SessionDelivery
## Shared transport message service. Register logical channels before sending.
var transport: SessionTransport

const STATE_IDLE := "IDLE"
const STATE_JOIN_REQUEST := "JOIN_REQUEST"
const STATE_CONNECTING := "CONNECTING"
const STATE_AUTH_PENDING := "AUTH_PENDING"
const STATE_AUTH_OK := "AUTH_OK"
const STATE_WORLD_SNAPSHOT := "WORLD_SNAPSHOT"
const STATE_READY := "READY"
const STATE_SUSPENDED := "SUSPENDED"
const STATE_FAILED := "FAILED"
const STATE_LEAVING := "LEAVING"
const STATE_CLOSED := "CLOSED"

## Platform signals feed the session by their documented names. The gameplay addon
## has no platform package type dependency. Connection facts arrive through
## ConnectPlan or integration signals; state() is the gameplay readiness authority.
## connection_status() and connection_plan() are detached diagnostic projections.
const INTEGRATION_SIGNALS := {
	"multiplayer_peer_installed": "_on_platform_peer_installed",
	"game_started": "_on_platform_game_started",
	"gameplay_ready": "_on_platform_gameplay_ready",
	"failed": "_on_platform_result_failed",
	"platform_failed": "_on_platform_failed",
	"returned_to_lobby": "_on_platform_returned_to_lobby",
	"transport_state_changed": "_on_platform_transport_state",
	"_world_rejoin_waiting": "_on_world_rejoin_waiting",
	"_host_exit_committed": "_on_host_exit_committed",
	"world_transfer_changed": "_on_platform_world_transfer_changed",
	"startup_retrying": "_on_platform_startup_retrying",
}

## ConnectPlan.status drives the session. Local leave/close never rewrites the plan.
const CONNECT_STATUS_STATES := {
	"prepared": STATE_JOIN_REQUEST,
	"connectable": STATE_JOIN_REQUEST,
	"transport_connecting": STATE_CONNECTING,
	"transport_ready": STATE_CONNECTING,
	"admission_pending": STATE_AUTH_PENDING,
	"admitted": STATE_AUTH_OK,
	"reconnecting": STATE_SUSPENDED,
	"replan_required": STATE_JOIN_REQUEST,
	"expired": STATE_FAILED,
	"invalidated": STATE_FAILED,
	"failed": STATE_FAILED,
	"closed": STATE_CLOSED,
}

## Recovery window after a READY session loses its transport; retries do not extend it.
const DEFAULT_GRACE_SECONDS := 30.0
## Maximum wait for gameplay readiness; expiration is a terminal TIMEOUT.
const DEFAULT_START_TIMEOUT := 30.0
## Managed Worlds may need a cold GameServer allocation before connecting.
const DEFAULT_WORLD_START_TIMEOUT := 150.0
## Sync health is observational and independent from session readiness.
const DEFAULT_SYNC_HEALTH_INTERVAL_SECONDS := 0.25
const DEFAULT_SYNC_STALL_SECONDS := 3.0
const MIN_SYNC_HEALTH_INTERVAL_SECONDS := 0.02
const MIN_SYNC_STALL_SECONDS := 0.05
const SYNC_HEALTH_UNKNOWN := "UNKNOWN"
const SYNC_HEALTH_HEALTHY := "HEALTHY"
const SYNC_HEALTH_STALLED := "STALLED"
const SYNC_HEALTH_PAUSED := "PAUSED"
const SYNC_HEALTH_RECOVERING := "RECOVERING"

static var _current: GameSession = null
static var _last_start_error := ""

var _state := STATE_IDLE
var _host: Node
var _integration: Node
var _owns_integration := false
var _presence: Node
## Number of admitted players in this session, including self; 0 outside READY.
## Changes are announced by [signal online_count_changed]. Server peer ID 1 and other shards
## are excluded; MoveSync visibility and entity count do not define population.
var online_count: int:
	get: return _presence.online_count if not _closed and _state == STATE_READY and is_instance_valid(_presence) else 0
var _entity_scenes: Dictionary = {}
var _player_scene: PackedScene
var _playable_frame_input_allowed: Callable
var _sync: Node
# A character callback can reach READY inside runtime.start(). Preserve the
# actual bootstrap result whichever milestone arrives first.
class _SyncStartupProbe extends _EntryProbe:
	var _initialized := false
	var _frame_unavailable := false

	func observe_runtime(stage: String, values: Dictionary = {}) -> void:
		if stage != "completed":
			mark(stage, values)
		elif values.get("reason") in ["failed", "cancelled"]:
			finish(values.reason, values)
		else:
			mark("runtime_started", values)
			_initialized = true
			if _frame_unavailable: finish("frame_unavailable")

	func frame_unavailable() -> void:
		_frame_unavailable = true
		if _initialized: finish("frame_unavailable")

var _sync_startup_probe: _SyncStartupProbe
var _typed_pending: Dictionary[String, EntitySync] = {}
class TypedAnnouncement extends RefCounted:
	var reference: EntityRef
	var kind: StringName

var _typed_announced: Dictionary[String, TypedAnnouncement] = {}
## This session's telemetry decision, handed to MoveSync when the sync starts. It
## travels with the pending runtime instead of a global stash, so a failed or
## cancelled start cannot decide the next session's collection. `null` keeps the
## option unspecified, which is what lets a project-level
## `gamewave_sdk/monitoring=false` still opt the session out.
var _monitoring_requested: Variant = null
var _context: Dictionary = {}
var _error: Dictionary = {}
var _failed_emitted := false
var _closed := false
var _grace_seconds := DEFAULT_GRACE_SECONDS
var _suspended_at_ms := 0
## Idempotence compares every connection/synchronization option, including the scene and grace window.
var _config: Dictionary = {}
## Install MoveSync before entity replay, but publish members only after READY.
## _announced prevents duplicate member events during recovery.
var _pending_added: Dictionary = {}
var _announced: Dictionary = {}
var _start_timeout := DEFAULT_START_TIMEOUT
var _startup_settled := false
var _start_watchdog: SceneTreeTimer = null
var _start_operation: SessionOperation = null
var _leave_operation: SessionOperation = null
var _reporting_simulation_failure := false
## Connection facts come from the plan and integration boundary.
var _connect_plan: RefCounted
var _connect_status := ""
## Reject lower revisions before caching a plan or advancing connection state.
var _connect_revision := 0
var _connected_emitted := false
var _authenticated_emitted := false
var _connected_peer: Variant = null
var _owns_clock := false
var _connection_started := false
var _world_ready := false
var _ready_session_id := ""
var _readiness_epoch := 0
var _recovering := false
var _stopping_sync := false
var _world_transfer_state := ""
## Runtime chat client. Created by [method start]; activates at READY and
## deactivates on suspension or leave.
var chat: ChatClient
var _preferences_sync: Node
## Optional interaction capability; enabled with interactions: true on both endpoints.
var interactions: InteractionClient
## Pod-local room client. Only set when the [code]room_scenes[/code] start option was
## given; otherwise null.
var rooms: RoomClient
## Matchmaking handle of [member rooms]; null when [member rooms] is null.
var matchmaking: RoomMatchmaking
var _sync_health_interval_seconds := DEFAULT_SYNC_HEALTH_INTERVAL_SECONDS
var _sync_stall_seconds := DEFAULT_SYNC_STALL_SECONDS
var _prediction_guard_distance := 0.0
var _prediction_guard_seconds := 0.0
var _prediction_dual_stall_seconds := 0.0
var _prediction_correction_distances := Vector3.ZERO
var _prediction_turn_stop_smoothing := false
var _prediction_history_seconds := 0.0
var _sync_health_next_ms := 0
var _sync_health_state := SYNC_HEALTH_UNKNOWN
var _sync_health_pause_reason := ""
var _sync_health_stall_reason := ""
var _sync_last_authority_tick := -1
var _sync_last_progress_ms := 0
var _sync_resume_until_ms := -1
var _sync_udp_recovering := false
var _sync_interrupted_at := -1


## Reuse the current session only for the same host and effective configuration.
## A conflicting start is rejected with last_start_error(). Startup continues on the next
## frame: connect [signal on_ready] and [signal on_failed] right after this call.
## Returns null when it cannot start; see [method last_start_error].
##
## [param options] keys:
## [code]player_scene[/code] ([PackedScene], required): the player's Character scene, the
## same scene the server uses. [code]supported_transports[/code]: capabilities, default native
## [code]udp,webrtc[/code], Web [code]webrtc[/code]. Explicit capability declarations
## retain their order; the selected runtime must provide the requested transport.
## [code]start_timeout[/code]: total seconds
## through READY; a managed World defaults to 150 ([constant DEFAULT_WORLD_START_TIMEOUT]),
## Match or injected entry to 30 ([constant DEFAULT_START_TIMEOUT]); an explicit value
## overrides, nonpositive disables. [code]grace_seconds[/code]: recovery window after READY
## loses its transport (default 30); nonpositive removes the deadline. [code]monitoring[/code]: see the class description.
## [code]entity_scenes[/code]: Dictionary of entity kind to [PackedScene] for server entities (an invalid
## value makes this call return null). [code]sync_health_interval_seconds[/code] (default 0.25) and
## [code]sync_stall_seconds[/code] (default 3.0) tune [method sync_health].
## [code]prediction_guard_distance[/code] optionally bounds stale owner
## presentation in world units. Zero preserves normal typed prediction.
## [code]prediction_guard_seconds[/code] limits free motion without progress.
## [code]prediction_dual_stall_seconds[/code] optionally holds presentation
## sooner when both owner State and outstanding input ACK stop progressing.
## [code]prediction_correction_distances[/code] sets ascending small, medium
## and hard position thresholds in world units ([Vector3], zero disables).
## [code]prediction_turn_stop_smoothing[/code] ([bool], default false) reduces
## pullback after a turn at the cost of slower visual alignment. Requires
## nonzero correction distances. Time and distance limits are optional.
## [code]prediction_history_seconds[/code] extends typed owner history by
## duration, up to 120 ticks. An explicit Netfox history setting wins.
## [code]preferences[/code] ([PlayerPreferences], optional): synchronize the loaded
## local settings with the admitted account after READY. The server must enable
## [code]preferences: true[/code]; unavailable Storage never blocks gameplay.
## [code]connection_notice_theme[/code] ([Theme], optional): style SDK connection notices.
## [code]suppress_connection_notice[/code] ([bool], default false): the game owns connection
## failure/recovery UI and terminal scene reentry. Live transport recovery and mandatory
## inactivity UI remain SDK-owned. Use [method has_failure_notice] in failure handlers.
## Do not pass World shard IDs, session IDs or credentials from game code.
static func start(host: Node, options: Dictionary = {}) -> GameSession:
	_last_start_error = ""
	if host == null or not is_instance_valid(host) or not host.is_inside_tree() or host.is_queued_for_deletion():
		_last_start_error = "INVALID_HOST"
		SdkLog.error("session", "[game_session] start(): host must be a live node in the scene tree")
		return null
	# A first autoload must not claim the singleton before Platform enters.
	var platform := host.get_node_or_null(^"/root/Platform")
	var preview := platform.get_node_or_null(^"PreviewGate") if platform != null else null
	if (preview != null and preview.blocks_entry()) or (platform == null and not GameWave._preview_ids().is_empty()):
		_last_start_error = "PREVIEW_NOT_RELEASED"
		return null
	var integration: Node = options.get("integration")
	if integration == null:
		integration = host.get_node_or_null(^"PlatformGameIntegration")
	var effective := options.duplicate(true)
	if not options.get("suppress_connection_notice", false) is bool:
		_last_start_error = "INVALID_SUPPRESS_CONNECTION_NOTICE"
		return null
	var notice_theme: Variant = options.get("connection_notice_theme")
	if notice_theme != null and not notice_theme is Theme:
		_last_start_error = "INVALID_CONNECTION_NOTICE_THEME"
		return null
	var guard: Variant = options.get("prediction_guard_distance", 0.0)
	if not (guard is int or guard is float) or not is_finite(float(guard)) or float(guard) < 0.0:
		_last_start_error = "INVALID_PREDICTION_GUARD_DISTANCE"
		return null
	var seconds: Variant = options.get("prediction_guard_seconds", 0.0)
	if not preload("../move_sync/owner_prediction_history.gd").valid(seconds):
		_last_start_error = "INVALID_PREDICTION_GUARD_SECONDS"
		return null
	var dual_seconds: Variant = options.get("prediction_dual_stall_seconds", 0.0)
	if not preload("../move_sync/owner_prediction_history.gd").valid(dual_seconds):
		_last_start_error = "INVALID_PREDICTION_DUAL_STALL_SECONDS"
		return null
	var bands: Variant = options.get("prediction_correction_distances", Vector3.ZERO)
	if not preload("../move_sync/owner_prediction_guard.gd").valid_bands(bands):
		_last_start_error = "INVALID_PREDICTION_CORRECTION_DISTANCES"
		return null
	var smooth: Variant = options.get("prediction_turn_stop_smoothing", false)
	if not preload("../move_sync/owner_prediction_guard.gd").valid_turn_stop_smoothing(smooth, bands):
		_last_start_error = "INVALID_PREDICTION_TURN_STOP_SMOOTHING"
		return null
	var history: Variant = options.get("prediction_history_seconds", 0.0)
	if not preload("../move_sync/owner_prediction_history.gd").valid(history):
		_last_start_error = "INVALID_PREDICTION_HISTORY_SECONDS"
		return null
	if options.has("room_scenes") and not options.has("world_transfer"):
		effective["world_transfer"] = true
	if integration == null:
		# An explicit assigned target takes precedence over project defaults.
		var default_shard := "" if not str(options.get("session_id", "")).strip_edges().is_empty() else str(ProjectSettings.get_setting("session/world_shard_id", ""))
		effective["world_shard_id"] = str(options.get("world_shard_id", default_shard))
	var config := config_snapshot(host, integration, effective)
	if _current != null and is_instance_valid(_current):
		if _current.matches(config):
			return _current
		_last_start_error = "ALREADY_ACTIVE"
		SdkLog.error("session", "[game_session] start(): a different session or configuration is already active")
		return null
	var session := GameSession.new()
	session.name = "GameSession"
	session._host = host
	ConnectionNotice.take_retry(host, session)
	session._integration = integration
	session._owns_integration = integration == null
	session._config = config
	session._entry_options = effective
	session._prediction_guard_distance = float(guard)
	session._prediction_guard_seconds = float(seconds)
	session._prediction_dual_stall_seconds = float(dual_seconds)
	session._prediction_correction_distances = bands
	session._prediction_turn_stop_smoothing = smooth
	session._prediction_history_seconds = float(history)
	session._player_scene = options.get("player_scene")
	if not options.get("entity_scenes", {}) is Dictionary:
		session.free()
		return null
	session._entity_scenes = options.get("entity_scenes", {}).duplicate()
	session._grace_seconds = float(options.get("grace_seconds", DEFAULT_GRACE_SECONDS))
	session._sync_health_interval_seconds = maxf(MIN_SYNC_HEALTH_INTERVAL_SECONDS,
		float(options.get("sync_health_interval_seconds", DEFAULT_SYNC_HEALTH_INTERVAL_SECONDS)))
	session._sync_stall_seconds = maxf(MIN_SYNC_STALL_SECONDS,
		float(options.get("sync_stall_seconds", DEFAULT_SYNC_STALL_SECONDS)))
	session._start_timeout = _effective_start_timeout(integration, effective)
	# Session telemetry is started by MoveSync, which this facade drives. Only an
	# explicit `{"monitoring": ...}` decides for this session; left unset, the
	# option stays unspecified so SessionMetrics reads the project setting.
	if options.has("monitoring"):
		session._monitoring_requested = bool(options["monitoring"])
	session.transport = SessionTransport._ensure(host, session)
	if session.transport == null:
		_last_start_error = "INVALID_HOST"
		session.free()
		return null
	session.transport._delivery_failed.connect(session._on_delivery_failed.bind(session.transport))
	_current = session
	session._start_operation = SessionOperation.create("start")
	host.add_child(session)
	if not session.is_inside_tree():
		# A live host can still reject mounting while it initializes its children.
		_last_start_error = "INVALID_HOST"
		session.close()
		session.free()
		return null
	platform = host.get_node_or_null("/root/Platform")
	if platform != null and platform.has_method("_register_native_gameplay"):
		platform.call("_register_native_gameplay", session, session._native_status, session._native_leave, 0)
	if not session._closed:
		session._bind_integration()
	session._inactivity = InactivityChannel.ensure(host)
	if session._inactivity == null:
		session._fail_from({"code": "INACTIVITY_RPC_PATH_OCCUPIED"})
		return session
	session._inactivity.bind_client(session)
	session._retry_policy = null
	# Drive the platform entry as part of starting this session.
	var room_channel := RoomChannel.ensure(host)
	if room_channel == null:
		session._fail_from({"error": {"code": "ROOM_RPC_PATH_OCCUPIED", "message": "The SDK room path is occupied"}})
		return session
	if options.has("room_scenes"):
		var scenes: Variant = options.room_scenes
		if not scenes is Dictionary:
			session._fail_from({"error": {"code": "ROOM_SCENES_INVALID", "message": "room_scenes must map content keys to PackedScene resources"}})
			return session
		session.rooms = RoomClient.new()
		session.add_child(session.rooms)
		if not session.rooms.setup(host, scenes):
			session._fail_from({"error": {"code": "ROOM_SCENES_INVALID", "message": "Invalid scene whitelist or an existing room owner"}})
			return session
		session.matchmaking = session.rooms.matchmaking
		session.rooms.failed.connect(session._rooms_failed)
	session.chat = ChatClient.new()
	session.add_child(session.chat)
	if not session.chat.setup(host):
		session._fail_from({"error": {"code": "CHAT_RPC_PATH_OCCUPIED", "message": "The SDK chat path is occupied"}})
		return session
	if PreferencesChannel.ensure(host) == null:
		session._fail_from({"code": "PREFERENCES_CONFIG_INVALID"})
		return session
	var preferences: Variant = options.get("preferences")
	if preferences != null:
		if not preferences is PlayerPreferences or not preferences._loaded:
			session._fail_from({"code": "PREFERENCES_CONFIG_INVALID"})
			return session
		session._preferences_sync = PreferencesClient.new()
		session.add_child(session._preferences_sync)
		if not session._preferences_sync.setup(host, preferences):
			session._fail_from({"code": "PREFERENCES_CONFIG_INVALID"})
			return session
	var interaction_channel := InteractionChannel.ensure(host)
	if interaction_channel == null or not options.get("interactions", false) is bool:
		session._fail_from({"code": "INTERACTION_CONFIG_INVALID"})
		return session
	if options.get("interactions", false):
		session.interactions = InteractionClient.new()
		session.add_child(session.interactions)
		if not session.interactions.setup(session):
			session._fail_from({"code": "INTERACTION_CONFIG_INVALID"})
			return session
	session._start_async()
	return session


var _entry_options: Dictionary = {}

static func _effective_start_timeout(integration: Node, options: Dictionary) -> float:
	if options.has("start_timeout"): return float(options.start_timeout)
	var target := str(options.get("session_id", ""))
	var ordinary_world := integration == null and (target.is_empty() or target.begins_with("world:"))
	return DEFAULT_WORLD_START_TIMEOUT if ordinary_world else DEFAULT_START_TIMEOUT


## Construct the optional platform entry only at the composition boundary. The
## gameplay addon can still run with an injected adapter without Platform SDK.
func _create_entry() -> void:
	var platform := get_node_or_null("/root/Platform")
	if platform == null:
		return
	if "--local-direct" in OS.get_cmdline_user_args():
		_integration = preload("res://addons/gamewave_sdk/session/local_session_entry.gd").new(platform)
	elif platform.has_method("create_session_entry"):
		var options := _entry_options.duplicate(true)
		options.erase("preferences")
		options.erase("connection_notice_theme")
		options.erase("suppress_connection_notice")
		options.erase("prediction_guard_distance")
		options.erase("prediction_guard_seconds")
		options.erase("prediction_dual_stall_seconds")
		options.erase("prediction_correction_distances")
		options.erase("prediction_turn_stop_smoothing")
		options.erase("prediction_history_seconds")
		options["_world_gameplay_snapshots_fresh"] = _can_preserve_world_gameplay
		options["_world_route_recovering"] = _world_route_recovering
		if not options.has("supported_transports"):
			options["supported_transports"] = ["webrtc"] if OS.has_feature("web") else ["udp", "webrtc"]
		if not options.has("transport_scripts"):
			options["transport_scripts"] = {
				"udp": preload("res://addons/gamewave_sdk/transport/enet_transport.gd"),
				"enet": preload("res://addons/gamewave_sdk/transport/enet_transport.gd"),
				"webrtc": preload("res://addons/gamewave_sdk/transport/webrtc_transport.gd"),
			}
		if not options.has("signaling_adapter_script"):
			options["signaling_adapter_script"] = preload("res://addons/gamewave_sdk/transport/signaling/lobby_webrtc_signaling_adapter.gd")
		if not options.has("transport_options") and options.signaling_adapter_script == preload("res://addons/gamewave_sdk/transport/signaling/lobby_webrtc_signaling_adapter.gd"):
			options["_use_lobby_grant_attach"] = true
		_integration = platform.create_session_entry(options)
	if is_instance_valid(_integration):
		_integration.name = "SessionEntry"
		add_child(_integration)
		_bind_integration()
		_presence = SessionPresence.ensure(_host)
		if _presence == null:
			_fail_from({"error": {"code": "SESSION_PRESENCE_PATH_OCCUPIED",
				"message": "The SDK presence RPC path is occupied"}})
		else:
			_presence.count_changed.connect(_on_online_count)
			_presence.member_joined.connect(_on_member_joined)
			_presence.member_left.connect(_on_member_left)


func _on_online_count(count: int) -> void:
	online_count_changed.emit(count)


func _on_member_joined(member: SessionMember) -> void:
	if not _closed and _state == STATE_READY:
		member_joined.emit(member.copy())


func _on_member_left(member: SessionMember) -> void:
	if not _closed and _state == STATE_READY:
		member_left.emit(member.copy())


func _deactivate_presence() -> void:
	if is_instance_valid(_presence):
		_presence.deactivate()


## Cancel local entry work before delivering a terminal result. Borrowed legacy
## adapters retain their ownership; adapters exposing cancel opt into retirement.
func _cancel_entry() -> void:
	if is_instance_valid(_integration) and _integration.has_method("cancel"):
		_integration.cancel()


func _dispose_entry() -> void:
	_cancel_entry()
	if is_instance_valid(_presence):
		_deactivate_presence()
		if _presence.count_changed.is_connected(_on_online_count):
			_presence.count_changed.disconnect(_on_online_count)
		if _presence.member_joined.is_connected(_on_member_joined):
			_presence.member_joined.disconnect(_on_member_joined)
		if _presence.member_left.is_connected(_on_member_left):
			_presence.member_left.disconnect(_on_member_left)
	_presence = null
	if _owns_integration and is_instance_valid(_integration):
		_integration.queue_free()
		_integration = null


## The startup operation is shared by repeated calls.
func start_operation() -> SessionOperation:
	return _start_operation


## Apply a structured, redacted connection plan. A null result is absent.
## admitted advances only to AUTH_OK; the world readiness event establishes READY.
## The RefCounted contract keeps the gameplay addon independent of platform_sdk.
func apply_connect_plan(result: RefCounted) -> void:
	if _closed or is_terminal() or result == null:
		return
	if not _is_contract(result, "SdkConnectPlanResult"):
		_fail_from({"error": {"code": "RESULT_INVALID", "message": "Expected SdkConnectPlanResult"}})
		return
	if not result.ok:
		if not _is_contract(result.error, "SdkError") or result.error.code.strip_edges().is_empty():
			_fail_from({"error": {"code": "RESULT_INVALID", "message": "Invalid ConnectPlan error"}})
			return
		_fail_from({"error": result.error.to_wire()})
		return
	var plan: RefCounted = result.data
	if not _is_contract(plan, "ConnectPlan") or not plan.is_valid():
		_fail_from({"error": {"code": "RESULT_INVALID", "message": "Expected a valid ConnectPlan"}})
		return
	var revision: int = plan.revision if plan.revision >= 0 else _connect_revision + 1
	if revision < _connect_revision:
		return
	_connect_plan = plan.copy()
	_apply_connect_status(plan.status, revision)


## Check class_name ancestry without importing the optional platform addon.
static func _is_contract(value: Variant, contract_name: String) -> bool:
	if not value is RefCounted: return false
	var script: Script = value.get_script()
	while script != null:
		if script.get_global_name() == contract_name: return true
		script = script.get_base_script()
	return false


## Connection state advances only here; platform handlers translate their events
## into the same connection inputs before calling this method.
func _apply_connect_status(status: String, revision: int) -> void:
	if _closed or is_terminal():
		return
	if revision < _connect_revision:
		# Ignore an out-of-order plan.
		return
	_connect_revision = revision
	_connect_status = status
	var next: String = CONNECT_STATUS_STATES.get(_connect_status, "")
	match next:
		"":
			return
		STATE_FAILED:
			_fail_from({"error": {"code": "CONNECT_" + _connect_status.to_upper(),
				"message": "the connection plan is " + _connect_status}})
		STATE_SUSPENDED:
			if _state != STATE_SUSPENDED:
				_suspended_at_ms = Time.get_ticks_msec()
				_recovering = true
				_readiness_epoch += 1
				_connection_started = false
				_world_ready = false
				_ready_session_id = ""
				_transition(STATE_SUSPENDED)
				_deactivate_presence()
				_stop_sync()
		STATE_CONNECTING:
			_enter_connecting()
		STATE_AUTH_OK:
			_enter_connecting()
			if not _closed and not is_terminal():
				_enter_authenticated()
		STATE_JOIN_REQUEST:
			if _state == STATE_IDLE:
				_transition(STATE_JOIN_REQUEST)
		STATE_AUTH_PENDING:
			if not _recovering:
				_transition(STATE_AUTH_PENDING)
		STATE_CLOSED:
			# Close through the actual cleanup path: stop sync, detach signals, settle operations and release current.
			close()
		_:
			return


## Detached connection diagnostics; gameplay decisions use state(). When the transport
## drops while READY, [member ConnectionStatus.status] becomes [code]reconnecting[/code] and
## the session waits for the [code]grace_seconds[/code] window; if it does not resume in time
## the session fails with [code]INSTANCE_LOST[/code]. The SDK adds no retry policy for a
## World: leave and start a new session explicitly.
func connection_status() -> ConnectionStatus:
	var projection := ConnectionStatus.new()
	projection.status = _connect_status
	projection.transport = _connect_plan.metadata.transport_kind if _connect_plan != null else ""
	projection.reconnectable = _connect_status in ["transport_ready", "admitted", "reconnecting"]
	projection.reason = str(_error.get("code", "")) if _state == STATE_FAILED else ""
	projection.trace_id = str(_context.get("trace_id", ""))
	projection.revision = _connect_revision
	return projection


## A detached structured plan, or null before any plan has been accepted.
func connection_plan() -> RefCounted:
	return _connect_plan.copy() if _connect_plan != null else null


# Internal observation reads the actual managed entry. ConnectPlan is optional
# for advanced adapters and is not populated by the ordinary World entry path.
func _entry_observation_source() -> Node:
	if _closed or is_terminal() or _current != self or not is_instance_valid(_integration):
		return null
	return _integration


## The current active session, or null if none exists.
static func instance() -> GameSession:
	return _current if _current != null and is_instance_valid(_current) else null


## Error code of the most recent [method start] call: [code]"INVALID_HOST"[/code],
## [code]"ALREADY_ACTIVE"[/code] (different host or configuration) or an empty string.
static func last_start_error() -> String:
	return _last_start_error


## Canonical configuration includes ownership, scene resource path and recovery window.
static func config_snapshot(host: Node, integration: Node, options: Dictionary) -> Dictionary:
	var scene: Variant = options.get("player_scene")
	var scene_path := ""
	if scene is PackedScene:
		scene_path = String(scene.resource_path)
	elif scene != null:
		scene_path = str(scene)
	return {
		"host": host.get_instance_id(),
		"integration": integration.get_instance_id() if is_instance_valid(integration) else 0,
		"player_scene": scene_path,
		"grace_seconds": float(options.get("grace_seconds", DEFAULT_GRACE_SECONDS)),
		"start_timeout": _effective_start_timeout(integration, options),
		"options": options.duplicate(true),
	}


## True if this session's host is alive and its configuration equals [param config]
## (as built by [method config_snapshot]). Used to make repeated [method start] calls idempotent.
func matches(config: Dictionary) -> bool:
	return is_instance_valid(_host) and _config == config


## Current gameplay state, one of the [code]STATE_*[/code] constants. This is the
## readiness authority; connection_status() is diagnostic only.
func state() -> String:
	return _state


## A typed event-context view, or null before any context has arrived.
## [member GameSessionContext.game_id] and [member GameSessionContext.session_id] identify
## the bound game and the current session. It is identity information, not readiness: wait
## for [signal on_ready] or [method is_ready].
func context() -> GameSessionContext:
	if _context.is_empty():
		return null
	return GameSessionContext.from_wire(_context)


## Last failure diagnostics, or null before failure. Later success retains history.
func error() -> SessionResult:
	if _error.is_empty():
		return null
	var details: Dictionary = _error.get("details", {}) if _error.get("details") is Dictionary else {}
	return SessionResult.failure(str(_error.get("code", "UNKNOWN")),
		str(_error.get("message", "")), bool(_error.get("retryable", false)), details)


## True when this session's terminal failure currently has SDK-owned UI. Call from
## [signal on_failed] before showing a custom panel; diagnostic signals are never suppressed.
## Includes the mandatory inactivity dialog, even after its ordinary leave cleanup.
func has_failure_notice() -> bool:
	if _state == STATE_FAILED and is_instance_valid(_connection_notice) and _connection_notice.visible:
		return true
	return is_instance_valid(_inactivity) and _inactivity.client == self \
		and _inactivity._notice == "expired" and is_instance_valid(_inactivity._notice_layer) \
		and _inactivity._notice_layer.visible


## True when [method state] is [constant STATE_READY].
func is_ready() -> bool:
	return _state == STATE_READY


func _playtime_instance() -> String:
	return rooms._run.id if rooms != null and rooms._run != null else _ready_session_id

func _playtime_team() -> int:
	return rooms._playtime_team if rooms != null and rooms._run != null else 0

func _room_playtime_changed(reason: String) -> void:
	if _current != self or _closed or not is_inside_tree() or not is_ready(): return
	var platform := get_node_or_null("/root/Platform")
	if platform != null and platform.has_method("_observe_room_playtime"):
		platform.call("_observe_room_playtime", self, reason)

# Passive evidence only. Never synthesize input, advance admission or allocate a
# Character for a session that doesn't use one. Recheck the same target at draw end.
func _playable_frame_target() -> Node:
	if rooms != null and rooms._waiting_for_play(): return null
	if _current != self or _closed or not is_ready() or _stopping_sync or _recovering \
			or not is_inside_tree() or is_queued_for_deletion() or not _sync_pause_reason().is_empty():
		return null
	if not _playable_frame_input_allowed.is_null() and (not _playable_frame_input_allowed.is_valid() \
			or not _playable_frame_input_allowed.call()):
		return null
	if not is_instance_valid(_sync):
		return self if _player_scene == null else null
	if not is_instance_valid(_sync.mine):
		return null
	var character: Node = _sync.mine
	return character if character.is_inside_tree() and character.is_node_ready() and not character.is_queued_for_deletion() else null


## Continuous sync-stream health, independent from is_ready(). UNKNOWN is used
## before READY, while sync is absent, or after leaving READY. PAUSED covers
## map/room transitions and reported background pauses. RECOVERING covers transport recovery.
func sync_health() -> String:
	# A failure handler can read health before the next sample. Mask the old
	# observation without emitting a reentrant health signal during teardown.
	return SYNC_HEALTH_UNKNOWN if is_terminal() else _sync_health_state

# The UDP route can rebind one frame before the first authoritative snapshot.
# Only the current transport or its pending post-bind sync can request time.
func _world_route_recovering() -> bool:
	if _closed or not is_ready() or not is_instance_valid(transport) or not _sync_pause_reason().is_empty():
		return false
	if transport._transport_recovering(1): return true
	var now := Time.get_ticks_msec()
	var bound := transport._transport_route_bound_ms(1)
	return bound >= 0 and bound <= now and now - bound < mini(1000, int(_sync_stall_seconds * 1000.0)) \
		and (_sync_udp_recovering or now < _sync_resume_until_ms)

func _can_preserve_world_gameplay() -> bool:
	if _closed or not is_ready() or not is_instance_valid(_sync) or not is_instance_valid(_sync._snapshot):
		return false
	# The entry already verified the connected peer. A local sync pause is
	# expected to outlast snapshots. World transfers own their own recovery.
	var pause := _sync_pause_reason()
	if not pause.is_empty():
		return pause in ["map_transfer", "background", "rooms_not_ready"]
	return _sync._snapshot._has_fresh_snapshot(_sync.current_map_epoch(), int(_sync_stall_seconds * 1000.0))

## Detached diagnostics for the current health sample. Contains no player data.
func sync_health_details() -> SessionSyncHealth:
	var details := SessionSyncHealth.new()
	details.state = sync_health()
	if is_instance_valid(_sync) and _sync.has_method("mode"):
		details.mode = str(_sync.call("mode"))
	details.authority_tick = _sync_last_authority_tick
	var now := Time.get_ticks_msec()
	details.progress_age_ms = maxi(0, now - _sync_last_progress_ms) if _sync_last_progress_ms > 0 else -1
	details.stall_reason = _sync_health_stall_reason if details.state == SYNC_HEALTH_STALLED else ""
	if is_ready() and _sync_health_state not in [SYNC_HEALTH_PAUSED, SYNC_HEALTH_RECOVERING, SYNC_HEALTH_UNKNOWN] \
			and is_instance_valid(_sync):
		if _sync.has_method("_input_progress_age"):
			details.input_progress_age_ms = int(_sync.call("_input_progress_age", now))
		if _prediction_dual_stall_seconds > 0.0 and _sync.has_method("_owner_dual_stall_held"):
			details.owner_dual_stall_held = bool(_sync.call("_owner_dual_stall_held"))
		if _sync.has_method("_prediction_exhausted"):
			details.prediction_exhausted = bool(_sync.call("_prediction_exhausted"))
	details.stall_seconds = _sync_stall_seconds
	details.ready = is_ready()
	details.recovering = not is_terminal() and (_recovering or (is_instance_valid(transport) and (transport._reliable_recovering(1) or transport._transport_recovering(1))))
	details.pause_reason = _sync_health_pause_reason if details.state == SYNC_HEALTH_PAUSED else ""
	return details


## Detached admitted-member snapshot, including self. Empty outside READY or
## before the initial roster arrives. No account IDs or credentials are exposed.
## Each call returns new records, so editing them cannot change SDK state. Order is
## unspecified. No network request is made.
func members() -> Array[SessionMember]:
	if _closed or _state != STATE_READY or not is_instance_valid(_presence):
		return []
	return _presence.members()


## FAILED, LEAVING and CLOSED reject late platform events.
func is_terminal() -> bool:
	return _state in [STATE_FAILED, STATE_LEAVING, STATE_CLOSED]


## Input requires READY and the local player's entity; between maps it returns
## ERR_UNAVAILABLE. Invalid input values return ERR_INVALID_DATA.
func set_input(values: Dictionary) -> Error:
	if _state != STATE_READY or (rooms != null and not rooms.can_input()):
		return ERR_UNAVAILABLE
	if is_instance_valid(_sync) and not is_instance_valid(_sync.mine):
		return ERR_UNAVAILABLE
	if not _input_is_valid(values):
		return ERR_INVALID_DATA
	MoveSync.set_input(values)
	return OK


## Replace continuous controls for the current admitted typed Character.
## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func set_controls(value: SimInput) -> Error:
	if not is_ready() or not is_instance_valid(_sync) or (rooms != null and not rooms.can_input()):
		return ERR_UNAVAILABLE
	return _sync.set_controls(value)


## Freeze a logical one-shot action; the SDK owns receipt and replay handling.
## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func queue_action(value: SimAction) -> Error:
	if not is_ready() or not is_instance_valid(_sync) or (rooms != null and not rooms.can_input()):
		return ERR_UNAVAILABLE
	return _sync.queue_action(value)


## Leave platform membership and return to IDLE without starting automatic recovery.
## Retires local input, sync and peer work, requests World leave when applicable, releases
## the active session and queues its owned nodes for removal before completing, so a new
## [method start] may run from the completion handler. A backend failure stays visible in
## the result although local resources are retired. Concurrent pending calls share one
## operation. If World enter is still pending, the result is [code]WORLD_LEAVE_UNCONFIRMED[/code]:
## departure could not be confirmed. Await [method SessionOperation.wait_for_result].
func leave() -> SessionOperation:
	var operation := SessionOperation.create("leave")
	if _closed:
		operation.reject("INVALID_STATE", "session is closed")
		return operation
	# Retiring the peer can synchronously call leave(). Reserve the handle now,
	# but keep FAILED and its epoch intact until the original error is delivered.
	if _reporting_simulation_failure:
		if _leave_operation == null: _leave_operation = operation
		return _leave_operation
	if _state == STATE_LEAVING or _state == STATE_IDLE:
		# Concurrent leave calls share the same pending operation.
		if _leave_operation != null and not _leave_operation.is_done():
			# Inactivity owns the cleanup receipt. Public callers may cancel
			# their shared wait without cancelling the terminal notification.
			if _inactivity_leaving:
				if _inactivity_waiter != null:
					if not _inactivity_waiter.is_done(): return _inactivity_waiter
					_leave_operation.completed.disconnect(_inactivity_waiter.complete)
				_inactivity_waiter = operation
				operation.accepted = true
				_leave_operation.completed.connect(operation.complete, CONNECT_ONE_SHOT)
				return operation
			return _leave_operation
		operation.accepted = true
		operation.complete(SessionResult.success())
		return operation
	return _begin_leave(operation)


func _begin_leave(operation: SessionOperation) -> SessionOperation:
	_leave_operation = operation
	_readiness_epoch += 1
	_recovering = false
	_transition(STATE_LEAVING)
	_settle_startup()
	_deactivate_presence()
	var lifetime := weakref(self)
	if is_instance_valid(transport) and transport.has_method("_freeze_for_departure"):
		transport._freeze_for_departure(get_instance_id())
	if lifetime.get_ref() == null: return operation
	_pause_sync_for_departure()
	if lifetime.get_ref() == null: return operation
	# Teardown observers may close the session and settle the stored handle.
	if not _closed:
		_leave_async(operation)
	return operation


func _can_leave_for_inactivity() -> bool:
	return not _inactivity_leaving and not _closed and _state in [STATE_READY, STATE_SUSPENDED]


func _leave_for_inactivity() -> void:
	if not _can_leave_for_inactivity(): return
	_inactivity_leaving = true
	var lifetime := weakref(self)
	var operation := leave()
	if lifetime.get_ref() == null: return
	if operation.is_done(): _inactivity_left(operation.result())
	else: operation.completed.connect(_inactivity_left, CONNECT_ONE_SHOT)


func _inactivity_left(result: SessionResult) -> void:
	# Reuse the established terminal notification so existing games clear their
	# session handle. Do not invoke _fail_from: normal leave already retired it.
	if not _closed: close()
	_failed_emitted = true
	_error = {"code": "INACTIVITY_TIMEOUT", "message": "Disconnected due to inactivity",
		"details": {"departure_confirmed": result.ok, "departure_code": result.code}}
	if is_instance_valid(_inactivity): _inactivity.departure_finished(self, result.ok)
	on_failed.emit(error())


func _leave_async(operation: SessionOperation) -> void:
	var result: RefCounted = null
	if is_instance_valid(_integration) and _integration.has_method("leave_session"):
		result = await _integration.leave_session()
	elif is_instance_valid(_integration) and _integration.has_method("return_to_lobby"):
		result = await _integration.return_to_lobby()
	if _closed:
		return
	_stop_sync()
	if is_instance_valid(transport) and transport.has_method("_unfreeze_for_departure"):
		transport._unfreeze_for_departure(get_instance_id())
	if _closed:
		return
	# Even if the caller cancelled its handle, reconcile local state with the actual result.
	_reset_for_next_operation()
	_transition(STATE_IDLE)
	# SDK-created entries are single-use. Release them and the singleton before
	# completing leave, so callers may immediately start a new session.
	if _owns_integration:
		# Keep close() from cancelling this leave, then retain its result for
		# the deferred window callback until this single-use session is freed.
		_leave_operation = null
		close()
		_leave_operation = operation
		queue_free()
	else:
		_complete_start(SessionResult.failure("CANCELLED", "The session left before gameplay readiness"))
	operation.accepted = true
	if result is SessionResult:
		operation.complete(result)
		return
	var payload: Dictionary = result.data if result != null and result.ok else {}
	if result != null and not result.ok:
		payload = {"error": result.error.to_wire()}
	if payload.has("error"):
		var error: Dictionary = payload["error"]
		operation.complete(SessionResult.failure(str(error.get("code", "LEAVE_FAILED")),
			str(error.get("message", "")), bool(error.get("retryable", false)), payload))
	elif payload.get("status") == "failed":
		operation.complete(SessionResult.failure(str(payload.get("code", "LEAVE_FAILED")),
			"", bool(payload.get("retryable", false)), payload))
	else:
		operation.complete(SessionResult.success(payload))


## Close the local session idempotently. Pending operations settle as CANCELLED;
## closing does not destroy the platform room. It never confirms World departure; use
## [method leave] for that. An IDLE or repeated call completes synchronously.
func close() -> SessionOperation:
	var operation := SessionOperation.create("close")
	if _closed:
		operation.accepted = true
		operation.complete(SessionResult.success())
		return operation
	_closed = true
	_transition(STATE_CLOSED)
	if _current == self:
		_current = null
	if is_instance_valid(interactions): interactions._retire()
	_stop_sync()
	_unbind_integration()
	_dispose_entry()
	if is_instance_valid(transport): transport._release(get_instance_id())
	_settle_startup()
	# Settle pending operations only after state converges. Reentrant callbacks then
	# observe a fully closed session, and already cancelled handles remain terminal.
	_settle_pending_operations()
	operation.accepted = true
	operation.complete(SessionResult.success())
	return operation


func _exit_tree() -> void:
	if not _closed:
		close()
	elif _current == self:
		_current = null


## Settle unfinished operations when the session closes or leaves the tree.
func _settle_pending_operations() -> void:
	for operation: SessionOperation in [_start_operation, _leave_operation]:
		if operation != null and not operation.is_done():
			operation.complete(SessionResult.failure("CANCELLED",
				"the session was closed before the operation finished"))


func _bind_integration() -> void:
	if not is_instance_valid(_integration):
		return
	for signal_name: String in INTEGRATION_SIGNALS:
		if _integration.has_signal(signal_name):
			var handler: Callable = Callable(self, INTEGRATION_SIGNALS[signal_name])
			if not _integration.is_connected(signal_name, handler):
				_integration.connect(signal_name, handler)


## Await platform entry, emit failure once and reject late terminal-state callbacks.
func _start_async() -> void:
	if _closed:
		return
	var assigned := str(_entry_options.get("session_id", ""))
	if not assigned.is_empty() and not assigned.begins_with("world:"):
		MoveSync._prepare_runtime_resources(_host)
	_transition(STATE_JOIN_REQUEST)
	# Defer events so callers can subscribe after start() returns.
	await get_tree().process_frame
	if _closed or is_terminal():
		return
	var runtime := get_node_or_null("/root/Platform")
	if is_instance_valid(runtime) and runtime.has_method("_client_relaunch_required") and runtime._client_relaunch_required():
		_fail_from({"code": "CLIENT_RELAUNCH_REQUIRED", "retryable": false}, true)
		return
	if _owns_integration:
		_create_entry()
	if _closed or is_terminal():
		return
	if not is_instance_valid(_integration) or not _integration.has_method("start_session"):
		_fail_from({"error": {"code": "PLATFORM_UNAVAILABLE",
			"message": "the platform integration exposes no start_session() entry"}})
		return
	if _start_timeout > 0.0:
		_start_watchdog = get_tree().create_timer(_start_timeout)
		_start_watchdog.timeout.connect(_on_start_timeout)
	var epoch := _readiness_epoch
	if assigned.is_empty() or assigned.begins_with("world:"):
		# Start entry first; collect SDK resources during its asynchronous wait.
		# Runtime mounting still belongs to the installed-peer callback.
		_prepare_world_runtime_resources.call_deferred(epoch)
	if OS.has_feature("web"):
		_prepare_character_visual.call_deferred(epoch)
	var result: Variant = await _integration.start_session()
	if _closed or is_terminal() or epoch != _readiness_epoch:
		return
	# An earlier authoritative world event established READY; a late entry result cannot undo it.
	if _state == STATE_READY:
		return
	# Entry success is a connection milestone. Keep one total watchdog until READY.
	if result == null:
		return
	if not result is SessionResult and not _is_contract(result, "SdkDataResult"):
		_fail_from({"error": {"code": "RESULT_INVALID", "message": "Invalid session entry result"}})
		return
	if not result.ok:
		_on_platform_result_failed(result)


func _prepare_character_visual(epoch: int) -> void:
	if not _can_prepare_character_visual(epoch):
		return
	var script := MoveSync._scene_root_script(_player_scene)
	while script != null:
		if script.get_global_name() == &"Player3D":
			await CharacterLoadingView._warmup(self, _can_prepare_character_visual.bind(epoch))
			return
		script = script.get_base_script()

func _can_prepare_character_visual(epoch: int) -> bool:
	return _current == self and not _closed and not is_terminal() and _state != STATE_READY \
		and epoch == _readiness_epoch and is_inside_tree() and not is_queued_for_deletion()


func _prepare_world_runtime_resources(epoch: int) -> void:
	if _closed or is_terminal() or _current != self or _player_scene == null \
			or epoch != _readiness_epoch or _start_operation == null or _start_operation.is_done() \
			or is_instance_valid(_sync) or not is_instance_valid(_host) \
			or is_queued_for_deletion() or _host.is_queued_for_deletion():
		return
	MoveSync._prepare_runtime_resources(_host)


## A terminal result or readiness event settles startup and cancels its watchdog.
func _settle_startup() -> void:
	_startup_settled = true
	if _start_watchdog != null and _start_watchdog.timeout.is_connected(_on_start_timeout):
		_start_watchdog.timeout.disconnect(_on_start_timeout)
	_start_watchdog = null


func _complete_start(value: SessionResult) -> void:
	if _start_operation == null or _start_operation.is_done():
		return
	_start_operation.accepted = true
	_start_operation.complete(value)


func _on_start_timeout() -> void:
	if _closed or is_terminal() or _startup_settled or _state == STATE_READY:
		return
	_fail_from({"error": {"code": "TIMEOUT",
		"message": "gameplay readiness was not established before the deadline"}})


func _unbind_integration() -> void:
	if not is_instance_valid(_integration):
		return
	for signal_name: String in INTEGRATION_SIGNALS:
		var handler := Callable(self, INTEGRATION_SIGNALS[signal_name])
		if _integration.has_signal(signal_name) and _integration.is_connected(signal_name, handler):
			_integration.disconnect(signal_name, handler)


func _on_platform_peer_installed(peer: MultiplayerPeer) -> void:
	if _closed or is_terminal() or _state == STATE_READY:
		return
	if is_instance_valid(_inactivity) and _inactivity.client == self: _inactivity.connection_changed()
	if _world_transfer_state in ["CONNECTING_TARGET", "RETURNING_SOURCE"]: _stop_sync()
	# Translate platform events into the single connection state input.
	if _state != STATE_SUSPENDED:
		_apply_connect_status("transport_connecting", _connect_revision + 1)
	_connected_peer = peer
	_start_sync()


## Enter CONNECTING and emit on_connected once per admission.
func _enter_connecting(peer: Variant = null) -> void:
	if _closed or is_terminal():
		return
	if not _recovering:
		_transition(STATE_CONNECTING)
	if _connected_emitted:
		return
	_connected_emitted = true
	on_connected.emit({"peer": _connected_peer if peer == null else peer})


## Enter AUTH_OK and emit on_authenticated once per admission.
func _enter_authenticated() -> void:
	if _closed or is_terminal():
		return
	if not _recovering:
		_transition(STATE_AUTH_OK)
	if _authenticated_emitted:
		return
	_authenticated_emitted = true
	on_authenticated.emit(GameSessionContext.from_wire(_context))


func _on_platform_game_started(value: Dictionary) -> void:
	# FAILED remains terminal until an explicit new operation; late events cannot revive it.
	if _closed or is_terminal():
		return
	if _state == STATE_READY:
		# Ignore duplicate readiness for this admission.
		return
	var started_context := GameSessionContext.from_wire(value)
	if started_context == null:
		_fail_from({"error": {"code": "RESULT_INVALID", "message": "Game session context has invalid typed fields"}})
		return
	var resumed := _recovering
	var replaced := _connection_started and _context_session_id(value) != _context_session_id(_context)
	_context = value.duplicate(true)
	_context["resumed"] = resumed
	_connection_started = true
	if replaced:
		# Latch the new scope before teardown observers can publish world evidence.
		_readiness_epoch += 1
		_world_ready = false
		_ready_session_id = ""
		var epoch := _readiness_epoch
		_stop_sync()
		if _closed or is_terminal() or epoch != _readiness_epoch:
			return
	if _current == self and is_instance_valid(_sync) and MoveSync.instance() == _sync and _sync.has_method("_set_diagnostic_tags"):
		_sync._set_diagnostic_tags(_diagnostic_tags(started_context))
	# This is a connection milestone. Admission was requested, not confirmed.
	if _state in [STATE_IDLE, STATE_JOIN_REQUEST]:
		_apply_connect_status("transport_connecting", _connect_revision + 1)
	if _connected_emitted == false:
		_enter_connecting()
	if _closed or is_terminal() or not _connection_started:
		return
	if not resumed and _state != STATE_READY:
		_transition(STATE_AUTH_PENDING)
	_try_enter_ready()


## Custom authoritative adapters may emit gameplay_ready only after admission
## and their initial world state. The event carries the active session ID;
## the adapter owns protocol validation and fencing of old transport callbacks.
func _on_platform_gameplay_ready(value: Dictionary) -> void:
	if _closed or is_terminal() or _state == STATE_READY:
		return
	var session_id := _context_session_id(value)
	if session_id.is_empty():
		return
	if _connection_started and session_id != _context_session_id(_context):
		return
	_world_ready = true
	_ready_session_id = session_id
	_try_enter_ready()


func _context_session_id(value: Dictionary) -> String:
	var session_id: Variant = value.get("game_session_id", value.get("session_id", ""))
	return session_id if session_id is String else ""


func _has_world_evidence() -> bool:
	if _world_ready and _ready_session_id == _context_session_id(_context):
		return true
	# Platform-owned Spawner admission gives the current local entity its authority,
	# including local debug admission. Standalone adapters own their ready evidence.
	# Re-read the runtime after callbacks; its owner may have stopped it.
	return is_instance_valid(_sync) and is_instance_valid(_sync.mine) and not _sync.mine.is_queued_for_deletion()


func _try_enter_ready() -> void:
	if _closed or is_terminal() or _state == STATE_READY or _stopping_sync or not _connection_started:
		return
	if not _has_world_evidence():
		return
	if is_instance_valid(_integration) and _integration.has_method("world_arrival_confirmed") and not _integration.call("world_arrival_confirmed"):
		_integration.call("confirm_world_scene_ready")
		return
	var epoch := _readiness_epoch
	var session_id := _context_session_id(_context)
	_apply_connect_status("admitted", _connect_revision + 1)
	# Public signal handlers may close, suspend, or recursively complete readiness.
	if _closed or is_terminal() or _state == STATE_READY or epoch != _readiness_epoch or not _connection_started or session_id != _context_session_id(_context) or not _has_world_evidence():
		return
	_recovering = false
	_transition(STATE_WORLD_SNAPSHOT)
	_transition(STATE_READY)
	if is_instance_valid(interactions): interactions.prepare()
	if is_instance_valid(rooms): rooms.activate()
	if is_instance_valid(chat): chat.activate()
	if is_instance_valid(_preferences_sync): _preferences_sync.activate()
	if is_instance_valid(_presence):
		_presence.activate()
	if _closed or _state != STATE_READY or epoch != _readiness_epoch:
		return
	# Readiness settles startup once and cancels its watchdog.
	_settle_startup()
	_complete_start(SessionResult.success({"resumed": bool(_context.get("resumed", false))}, _context_session_id(_context)))
	if _closed or _state != STATE_READY or epoch != _readiness_epoch:
		return
	# Emit readiness once; member events refer to live character instances.
	on_ready.emit(GameSessionContext.from_wire(_context))
	if not _closed and _state == STATE_READY and epoch == _readiness_epoch:
		_flush_members()

func _on_platform_startup_retrying(attempt: int, max_attempts: int, reason: String) -> void:
	if _closed or is_terminal() or _state == STATE_READY: return
	startup_retrying.emit(attempt, max_attempts, reason)

func _world_transfer_suspends_gameplay() -> bool:
	return _world_transfer_state in ["RECOVERING_ROOM_RUN", "CLOSING_SOURCE", "CONNECTING_TARGET", "RETURNING_SOURCE"]


func _on_platform_world_transfer_changed(state: String, reason: String) -> void:
	if _closed or is_terminal(): return
	var changed := state != _world_transfer_state
	_world_transfer_state = state
	if changed and _world_transfer_suspends_gameplay():
		_readiness_epoch += 1
		_connection_started = false
		_world_ready = false
		_ready_session_id = ""
		_connected_emitted = false
		_authenticated_emitted = false
		# The transfer owns its fixed recovery budget. Ordinary reconnect grace
		# does not replace it, and no healthy lobby/identity is torn down here.
		_recovering = false
		_transition(STATE_SUSPENDED)
		_deactivate_presence()
		# Retain RPC paths until the old connection is actually retired. Packets
		# already in flight cannot turn a suspended player back into gameplay.
		if is_instance_valid(_sync) and _sync.has_method("_freeze_for_close"):
			if _current == self and MoveSync.instance() == _sync and _sync.has_method("_finish_session_metrics"):
				# Capture before the old peer loses its counters or the platform
				# switches context. A final listener may close or replace us.
				var lifetime := weakref(self)
				var retiring := _sync
				var epoch := _readiness_epoch
				retiring._finish_session_metrics()
				if lifetime.get_ref() == null or _closed or _current != self or epoch != _readiness_epoch \
						or not is_instance_valid(retiring) or retiring != _sync or MoveSync.instance() != retiring:
					return
			_freeze_for_close()
		else:
			_stop_sync()
	world_transfer_changed.emit(state, reason)


func _on_host_exit_committed() -> void:
	# The platform has committed the negotiated exit for this integration.
	# Close locally, never issue an additional World departure command.
	close()


func _on_platform_result_failed(value: RefCounted) -> void:
	if value is SessionResult:
		_fail_from({"code": value.code, "message": value.message(),
			"retryable": value.retryable, "details": value.details.duplicate(true)})
	elif _is_contract(value, "SdkDataResult") and value.error != null:
		# HTTP envelopes can carry the status on the result only. Keep the
		# decoder's local decision separate from the public error dictionary.
		var issue: Dictionary = value.error.to_wire()
		if not issue.has("http_status"): issue.http_status = value.status_code
		_fail_from({"error": issue}, value.error._requires_client_relaunch())
	else:
		_fail_from({"code": "RESULT_INVALID", "message": "Session entry failed without a valid error"})


func _on_platform_failed(value: RefCounted) -> void:
	_fail_from({"error": value.to_wire()})


func _on_platform_returned_to_lobby(_value: RefCounted) -> void:
	if _closed:
		return
	# Lobby return ends recovery before removal observers can disconnect the adapter.
	_reset_for_next_operation()
	_context = {}
	_transition(STATE_IDLE)
	_stop_sync()


func _on_world_rejoin_waiting() -> void:
	if not _closed and _state == STATE_JOIN_REQUEST:
		_waiting_for_previous_visit = true
		_show_connection_notice(true)

func _entry_notice_code(code: String) -> String:
	# Use a structured conflict reason for display only. Never relabel the
	# failure reported to the game or infer a retry from arbitrary diagnostics.
	var details: Variant = _error.get("details", {})
	var detail_reason := str(details.get("reason", "")) if details is Dictionary else ""
	var http_reason := false
	if code in ["CONFLICT", "HTTP_ERROR"] and _error.get("http_status") == 409:
		var top_reason := str(_error.get("reason", ""))
		code = top_reason if not top_reason.is_empty() else detail_reason
		http_reason = code == "JOIN_ATTEMPT_IN_PROGRESS"
	elif code == "COMMAND_OUTCOME_UNKNOWN" and _notice_retry:
		return code
	if code == "JOIN_ATTEMPT_IN_PROGRESS" and _error.get("http_status") == 409:
		if details is Dictionary:
			var context: Variant = details.get("context")
			if details.get("outcome") == "REJECTED" and (_waiting_for_previous_visit \
					or (context is Dictionary and context.get("reason") == "JOIN_ATTEMPT_IN_PROGRESS")):
				return "WORLD_VISIT_CLOSING"
			if detail_reason == "JOIN_ATTEMPT_IN_PROGRESS" or http_reason:
				return "WORLD_VISIT_CLOSING"
		elif http_reason:
			return "WORLD_VISIT_CLOSING"
	return code if code in ["WORLD_VISIT_CLOSING", "WORLD_NOT_JOINABLE"] else ""

func _needs_reenter_leave() -> bool:
	if _closed or _state != STATE_FAILED or not _owns_integration:
		return false
	return is_instance_valid(_integration) and _integration.has_method("_needs_reenter_leave") \
		and bool(_integration._needs_reenter_leave())

static func _leave_before_reenter_static(session_ref: WeakRef) -> void:
	var session: GameSession = session_ref.get_ref()
	if not is_instance_valid(session) or not session._needs_reenter_leave() \
			or not session._integration.has_method("_leave_before_reenter"):
		return
	var integration: Node = session._integration
	var still_reentering := func() -> bool:
		var s: GameSession = session_ref.get_ref()
		return is_instance_valid(s) and not s._closed and s._state == STATE_FAILED \
			and is_instance_valid(s._connection_notice) and s._connection_notice._owns_action() \
			and s._connection_notice._action.disabled
	await integration._leave_before_reenter(still_reentering)

func _world_resume_still_eligible(policy: ConnectionNotice.Policy) -> bool:
	if _closed or _state != STATE_FAILED or not is_instance_valid(_inactivity) \
			or _inactivity.client != self or _inactivity.policy != policy \
			or not _inactivity.confirm_foreground() or not _can_resume_world():
		return false
	return not policy.expired and not policy.due(Time.get_ticks_msec())

func _show_connection_notice(active: bool, ended := false, entry_failure := "") -> void:
	if _entry_options.get("suppress_connection_notice", false): active = false
	if not active:
		if is_instance_valid(_connection_notice):
			_connection_notice.hide()
			if _state in [STATE_LEAVING, STATE_CLOSED]:
				_connection_notice.queue_free()
				_connection_notice = null
		return
	if _current != self or not is_inside_tree() or is_queued_for_deletion(): return
	if not is_instance_valid(_connection_notice):
		_connection_notice = ConnectionNotice.new()
		_connection_notice.name = "ConnectionNotice"
		_connection_notice.notice_theme = _entry_options.get("connection_notice_theme")
		add_child(_connection_notice)
	_connection_notice.present(ended, _notice_retry and OS.has_feature("web"), entry_failure)

func _map_transferring() -> bool:
	return is_instance_valid(_sync) and _sync.has_method("is_transferring") and bool(_sync.call("is_transferring"))


func _can_resume_world() -> bool:
	return _owns_integration and _context_session_id(_context).begins_with("world:") \
		and _world_transfer_state.is_empty() and not _map_transferring()


func _world_focus_changed(away: bool, missed: bool, now: int) -> void:
	if missed or (away and is_ready()):
		if not _can_resume_world():
			_resume_until = -1
			return
	elif _resume_until < 0:
		return
	_resume_until = 0 if away else now + _RESUME_WINDOW_MS


func _poll_world_resume(now: int) -> void:
	if _resume_until <= 0: return
	if now > _resume_until and not _recovering:
		_resume_until = -1
	elif _state == STATE_FAILED and not _queue_world_resume(now):
		_resume_until = -1


func _queue_world_resume(now: int) -> bool:
	if _current != self or _closed or not _can_resume_world(): return false
	if str(_error.get("code", "")) not in ConnectionNotice.RESUMABLE: return false
	var policy: ConnectionNotice.Policy = _inactivity.policy
	if policy.expired or policy.due(now): return false
	# Keep the existing deadline without disabling the manual action.
	if _inactivity.verifying_focus(): return true
	return is_instance_valid(_connection_notice) and _connection_notice.resume_world(policy)


func _consume_world_resume(policy: ConnectionNotice.Policy) -> bool:
	if _resume_until <= 0 or not is_instance_valid(_inactivity) or _inactivity.client != self \
			or _inactivity.policy != policy or not _inactivity.confirm_foreground(): return false
	var now := Time.get_ticks_msec()
	var in_window := now <= _resume_until or _recovering
	_resume_until = -1
	return in_window and _can_resume_world() and not policy.expired and not policy.due(now)


func _on_platform_transport_state(value: String) -> void:
	if is_instance_valid(_inactivity) and _inactivity.client == self and _inactivity.expire_if_due(): return
	if not _closed and not is_terminal() and value == "restarting_initial_transport" and _state != STATE_READY and not _connection_started:
		_connected_peer = null
		_stop_sync()
		return
	if _closed or _state != STATE_READY:
		return
	if value in ["disconnected", "transport_disconnected", "closed"]:
		# Translate transport loss into reconnecting through the same connection input.
		_apply_connect_status("reconnecting", _connect_revision + 1)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now >= _sync_health_next_ms:
		_sync_health_next_ms = now + int(_sync_health_interval_seconds * 1000.0)
		_refresh_sync_health(now)
	# Fail when the fixed recovery deadline expires; retries cannot extend it.
	if not _recovering or is_terminal() or _grace_seconds <= 0.0:
		return
	if float(now - _suspended_at_ms) / 1000.0 >= _grace_seconds:
		_fail_from({"error": {"code": "INSTANCE_LOST",
			"message": "the session did not resume within the grace window"}})


# A successful wake can fall between health samples. Capture the current
# frontier at submission so a pre-pause tick cannot satisfy the first update.
func _publication_resumed(now: int) -> void:
	if not is_ready() or not is_instance_valid(_sync) or not _sync.has_method("authority_tick"): return
	_sync_last_authority_tick = maxi(_sync_last_authority_tick, int(_sync.call("authority_tick")))
	_sync_last_progress_ms = now
	_sync_resume_until_ms = now + mini(1000, int(_sync_stall_seconds * 1000.0))
	if _sync.has_method("_reset_input_health"): _sync.call("_reset_input_health", now)


func _refresh_sync_health(now: int) -> void:
	# Terminal and pre-READY states always report UNKNOWN, even if a stale world
	# transfer marker or an early runtime transfer is still observable.
	if _closed or is_terminal():
		_set_sync_health(SYNC_HEALTH_UNKNOWN, "")
		return
	# A World transfer intentionally suspends the session. Only this explicit
	# SUSPENDED state is a PAUSED health state before READY.
	if _state == STATE_SUSPENDED and _world_transfer_suspends_gameplay():
		_set_sync_health(SYNC_HEALTH_PAUSED, "world_transfer")
		_sync_last_progress_ms = now
		return
	if not is_ready():
		_set_sync_health(SYNC_HEALTH_RECOVERING if _recovering else SYNC_HEALTH_UNKNOWN, "")
		return
	var pause_reason := _sync_pause_reason()
	if not pause_reason.is_empty():
		_sync_resume_until_ms = -1
		_sync_udp_recovering = false
		if is_instance_valid(_sync) and _sync.has_method("_reset_input_health"): _sync.call("_reset_input_health", now)
		_set_sync_health(SYNC_HEALTH_PAUSED, pause_reason)
		_sync_last_progress_ms = now
		return
	if _sync_health_state == SYNC_HEALTH_PAUSED and _sync_resume_until_ms < 0:
		# A legitimate pause does not consume the next stall window.
		_sync_last_progress_ms = now
	if is_instance_valid(transport) and transport._transport_recovering(1):
		_sync_udp_recovering = true
		_set_sync_health(SYNC_HEALTH_RECOVERING, "")
		_sync_last_progress_ms = now
		_sync_resume_until_ms = now + mini(1000, int(_sync_stall_seconds * 1000.0))
		if is_instance_valid(_sync):
			if _sync.has_method("authority_tick"):
				_sync_last_authority_tick = maxi(_sync_last_authority_tick, int(_sync.call("authority_tick")))
			if _sync.has_method("_reset_input_health"): _sync.call("_reset_input_health", now)
		return
	if _sync_udp_recovering:
		_sync_udp_recovering = false
		if is_instance_valid(transport) and transport.has_method("_transport_route_bound_ms") and transport._transport_route_bound_ms(1) < 0:
			_sync_resume_until_ms = -1
			_sync_last_progress_ms = maxi(1, now - int(_sync_stall_seconds * 1000.0))
	if is_instance_valid(transport) and transport._reliable_recovering(1):
		_set_sync_health(SYNC_HEALTH_RECOVERING, "")
		return
	if not is_instance_valid(_sync) or not _sync.has_method("authority_tick"):
		_set_sync_health(SYNC_HEALTH_UNKNOWN, "")
		return
	var authority_tick := int(_sync.call("authority_tick"))
	if now < _sync_resume_until_ms and authority_tick <= _sync_last_authority_tick:
		_set_sync_health(SYNC_HEALTH_RECOVERING, "")
		return
	_sync_resume_until_ms = -1
	if authority_tick > _sync_last_authority_tick:
		_sync_last_authority_tick = authority_tick
		_sync_last_progress_ms = now
	if _sync_last_progress_ms <= 0:
		_sync_last_progress_ms = now
	var stall_ms := int(_sync_stall_seconds * 1000.0)
	var input_age := int(_sync.call("_input_progress_age", now)) if _sync.has_method("_input_progress_age") else -1
	var authority_stalled := now - _sync_last_progress_ms >= stall_ms \
		or (_sync.has_method("_prediction_exhausted") and bool(_sync.call("_prediction_exhausted")))
	var input_stalled := input_age >= stall_ms
	if authority_stalled or input_stalled:
		var reason := "authority_and_input" if authority_stalled and input_stalled else ("authority" if authority_stalled else "input")
		_set_sync_health(SYNC_HEALTH_STALLED, "", reason)
	else:
		_set_sync_health(SYNC_HEALTH_HEALTHY, "")


func _on_delivery_failed(peer: int, _stream: String, code: StringName, scope: String, source: SessionTransport) -> void:
	if peer != 1 or _closed or is_terminal() or not is_instance_valid(source) or transport != source or not source._failure_current(peer, scope): return
	_fail_from({"error": {"code": String(code), "message": "Reliable delivery could not recover; re-enter the game", "retryable": true}})
	if transport == source and is_terminal(): _refresh_sync_health(Time.get_ticks_msec())


func _sync_pause_reason() -> String:
	if _closed or is_terminal():
		return ""
	if _map_transferring():
		return "map_transfer"
	if _world_transfer_suspends_gameplay():
		return "world_transfer"
	if rooms != null and not rooms.can_input():
		return "rooms_not_ready"
	if is_instance_valid(_inactivity) and _inactivity.client == self and not _inactivity._paused_token.is_empty():
		return "background"
	return ""


func _set_sync_health(next: String, pause_reason: String = "", stall_reason: String = "") -> void:
	# Preserve the existing signal contract: a changed cause alone is available
	# through details, without inventing another lifecycle/health transition.
	_sync_health_stall_reason = stall_reason if next == SYNC_HEALTH_STALLED else ""
	if next == _sync_health_state and pause_reason == _sync_health_pause_reason:
		return
	var previous := _sync_health_state
	_sync_health_state = next
	_sync_health_pause_reason = pause_reason
	if next in [SYNC_HEALTH_STALLED, SYNC_HEALTH_RECOVERING]:
		if _sync_interrupted_at < 0: _sync_interrupted_at = Time.get_ticks_msec()
	else:
		var since := _sync_interrupted_at
		_sync_interrupted_at = -1
		if next == SYNC_HEALTH_HEALTHY and since >= 0 and is_instance_valid(_integration) \
				and _integration.has_method("_notify_world_snapshot_recovered") \
				and _sync_pause_reason().is_empty() and _can_preserve_world_gameplay() \
				and _sync._snapshot._last_received_snapshot_ms >= since:
			_integration.call("_notify_world_snapshot_recovered")
	_record_sync_health(previous, next)
	sync_health_changed.emit(previous, next, sync_health_details())


func _record_sync_health(previous: String, current: String) -> void:
	if current != SYNC_HEALTH_STALLED and not (previous == SYNC_HEALTH_STALLED and current == SYNC_HEALTH_HEALTHY): return
	var metrics := SessionMetrics.instance()
	if metrics == null or not is_instance_valid(metrics.monitoring()): return
	var details := sync_health_details()
	var context := _transfer_log_context()
	var payload := context.to_wire() if context != null else {}
	payload.merge({"state": current, "reason": details.stall_reason,
		"mode": details.mode, "authority_tick": details.authority_tick,
		"progress_age_ms": details.progress_age_ms, "input_progress_age_ms": details.input_progress_age_ms})
	if is_instance_valid(_sync) and _sync.has_method("_input_diagnostics"):
		payload.merge(_sync.call("_input_diagnostics"))
	# The existing monitoring budget/debounce owns frequency and bounded upload.
	# Defer delivery so a diagnostic subscriber cannot reenter the health signal.
	metrics.monitoring().track.call_deferred("gamewave.sync_stalled" if current == SYNC_HEALTH_STALLED else "gamewave.sync_recovered", payload)


func _diagnostic_tags(identity: GameSessionContext) -> Dictionary:
	return {"game_id": identity.game_id, "session_id": identity.session_id,
		"world_shard_id": identity.world_shard_id, "runtime_id": identity.runtime_id}


func _start_sync() -> void:
	if _closed or is_terminal() or is_instance_valid(_sync) or _player_scene == null or not is_instance_valid(_host):
		return
	# NetworkEvents can start the clock after a deferred runtime startup fails.
	# Keep retirement responsibility on the session, not on that runtime's lifetime.
	_owns_clock = MoveSync.is_enabled()
	# Only an explicit session option is forwarded: leaving the key out keeps
	# SessionMetrics free to apply the project-level setting.
	var telemetry_options := {}
	if _monitoring_requested != null:
		telemetry_options["monitoring"] = _monitoring_requested
	telemetry_options["entity_scenes"] = _entity_scenes
	if _prediction_guard_distance > 0.0:
		telemetry_options["prediction_guard_distance"] = _prediction_guard_distance
	if _prediction_guard_seconds > 0.0:
		telemetry_options["prediction_guard_seconds"] = _prediction_guard_seconds
	if _prediction_dual_stall_seconds > 0.0:
		telemetry_options["prediction_dual_stall_seconds"] = _prediction_dual_stall_seconds
	if _prediction_correction_distances != Vector3.ZERO:
		telemetry_options["prediction_correction_distances"] = _prediction_correction_distances
	if _prediction_turn_stop_smoothing:
		telemetry_options["prediction_turn_stop_smoothing"] = true
	if _prediction_history_seconds > 0.0:
		telemetry_options["prediction_history_seconds"] = _prediction_history_seconds
	# Peer installation can precede game_started. The retained context belongs
	# to recovery until the new connection publishes its own identity.
	telemetry_options["diagnostic_tags"] = _diagnostic_tags(context() if _connection_started else GameSessionContext.new())
	var platform := _host.get_node_or_null("/root/Platform")
	var scope := {"game_session_id": str(_entry_options.get("session_id", ""))}
	var telemetry: Object = platform.get("telemetry") if platform != null else null
	var probe := _EntryProbe.new("client_sync_prepare", scope, telemetry)
	# The first draw belongs to the play scope, not each runtime generation.
	# Recovery still measures preparation, but cannot wait for a second draw.
	var playtime: Node = platform.get("_playtime") if platform != null else null
	var startup: _SyncStartupProbe
	if not (is_instance_valid(playtime) and playtime._first_playable_frame_observed()):
		startup = _SyncStartupProbe.new("client_sync_startup", scope, telemetry)
		telemetry_options["_startup_observer"] = startup.observe_runtime
	_sync_startup_probe = startup
	telemetry_options["_preparation_observer"] = func(stage: String) -> void:
		probe.mark(stage)
		if startup != null: startup.mark(stage)
	_sync = MoveSync.start(_host, _player_scene, telemetry_options)
	probe.finish("ok" if _sync != null else "failed", {} if _sync != null else {"error_code": "MOVE_SYNC_START_FAILED"})
	# MoveSync.start() only queues the runtime; the telemetry decision travels with
	# that pending runtime so it survives the deferred bootstrap, and a cancelled
	# start drops it with the node.
	if _sync == null:
		if startup != null: startup.finish("failed", {"error_code": "MOVE_SYNC_START_FAILED"})
		_fail_from({"error": {"code": "MOVE_SYNC_START_FAILED", "message": "MoveSync refused to start"}})
		return
	if startup != null: startup.mark("runtime_accepted")
	# MoveSync installs before entity replay. _flush_members publishes gameplay
	# membership only after READY.
	_sync.transfer_diagnostic_context = _transfer_log_context
	if rooms != null: _sync.gameplay_gate = rooms.can_input
	_sync.character_added.connect(_on_character_added.bind(_sync))
	_sync.character_removed.connect(_on_character_removed.bind(_sync))
	_sync.transfer_started.connect(_on_transfer_started.bind(_sync))
	_sync.transfer_completed.connect(_on_transfer_completed.bind(_sync))
	_sync.entity_event.connect(_on_entity_event.bind(_sync))
	_sync.entity_added.connect(_on_entity_added.bind(_sync))
	_sync.entity_removed.connect(_on_entity_removed.bind(_sync))
	_sync.schema_failed.connect(_on_sync_schema_failed.bind(_sync))
	_sync.typed_entity_added.connect(_on_typed_entity_added.bind(_sync))
	_sync.typed_entity_removed.connect(_on_typed_entity_removed.bind(_sync))
	_sync.action_rejected.connect(_on_action_rejected.bind(_sync))
	_sync.event_received.connect(_on_simulation_event.bind(_sync))
	_sync.simulation_failed.connect(_on_simulation_failed.bind(_sync))
	_sync.typed_client_ready = is_ready


# Called only by the existing current-owner, post-draw eligibility observer.
# It records evidence without granting readiness or changing the frame policy.
func _observe_first_playable_frame() -> void:
	if _closed or not is_ready() or _sync_startup_probe == null: return
	_sync_startup_probe.mark("first_playable_frame")
	_sync_startup_probe.finish("ok")


func _on_sync_schema_failed(issue: SdkError, source: Node) -> void:
	if source != _sync or _closed or is_terminal():
		return
	_fail_from({"error": issue.to_wire()})


func _on_typed_entity_added(reference: EntityRef, node: Node, source: Node) -> void:
	if source != _sync or _closed or is_terminal(): return
	var binding := EntitySync.find_on(node)
	if binding == null: return
	_typed_pending[reference._key()] = binding
	_flush_typed_entities()


func _flush_typed_entities() -> void:
	if not is_ready() or _stopping_sync: return
	var pending := _typed_pending
	_typed_pending = {}
	for key: String in pending:
		var binding := pending[key]
		if not is_instance_valid(binding) or binding.reference == null or _typed_announced.has(key): continue
		var reference := binding.reference
		var announcement := TypedAnnouncement.new()
		announcement.reference = reference
		announcement.kind = &"character" if int(binding.get_parent().get_meta(&"_gamewave_move_sync_peer", 0)) > 0 else StringName(binding._kind.kind_id)
		_typed_announced[key] = announcement
		entity_added.emit(reference.id, binding.get_parent(), announcement.kind)
		if not is_ready(): return


func _on_typed_entity_removed(reference: EntityRef, _reason: EntitySync.RemovalReason, source: Node) -> void:
	if source != _sync: return
	_typed_pending.erase(reference._key())
	var announcement: TypedAnnouncement = _typed_announced.get(reference._key())
	if announcement != null:
		_typed_announced.erase(reference._key())
		entity_removed.emit(reference.id, announcement.kind)


func _on_action_rejected(action: SimAction, result: SessionResult, source: Node) -> void:
	if source == _sync and not _closed: action_rejected.emit(action, result.copy())


func _on_simulation_event(event: SimEvent, source: Node) -> void:
	if source == _sync and is_ready(): event_received.emit(event)


func _on_simulation_failed(result: SessionResult, source: Node) -> void:
	if not is_instance_valid(source) or source != _sync or _closed or is_terminal(): return
	# Freeze clears the map epoch. A completed transfer also leaves its last
	# outcome visible. The entry checks the live transfer and Visit ownership.
	var depart := _current == self and _owns_integration and not _world_transfer_suspends_gameplay() \
		and _context_session_id(_context).begins_with("world:")
	var lifetime := weakref(self)
	_reporting_simulation_failure = depart
	_fail_from({"error": {"code": result.code, "message": result.message()}}, false, depart)
	if lifetime.get_ref() == null: return
	_reporting_simulation_failure = false
	if depart and not _closed and _leave_operation != null:
		_begin_leave(_leave_operation)


func _on_transfer_started(transfer: MapTransfer, source: Node) -> void:
	if source != _sync or _closed or is_terminal():
		return
	_sync_health_next_ms = 0
	if interactions != null: interactions._begin_transfer()
	if rooms != null and rooms.handle_transfer(transfer): return
	if transfer.scene_required and transfer_started.get_connections().is_empty():
		SdkLog.error("session", "[session] the server moved this player to map \"%s\", but nothing is "
			% transfer.map_name + "connected to GameSession.transfer_started to load it")
		transfer.fail("map_loader_missing")
		return
	transfer_started.emit(transfer)


func _on_transfer_completed(map_name: String, source: Node) -> void:
	if source != _sync or _closed or is_terminal():
		return
	_sync_health_next_ms = 0
	if interactions != null: interactions._end_transfer()
	if rooms != null: rooms.transfer_completed(map_name)
	transfer_completed.emit(map_name)
	# Typed target entities can exist before admission permits their first baseline.
	# Map completion must confirm that scene before waiting for gameplay/interaction.
	# Public completion callbacks may replace or retire this runtime synchronously.
	if source != _sync or _closed or is_terminal() or not _connection_started:
		return
	if is_instance_valid(_integration) and _integration.has_method("world_arrival_confirmed") and not _integration.call("world_arrival_confirmed"):
		_integration.call("confirm_world_scene_ready")
		return
	_try_enter_ready()


func _on_entity_event(player_id: int, event: StringName, payload: Dictionary, source: Node) -> void:
	if source != _sync or _closed or is_terminal():
		return
	entity_event.emit(player_id, event, payload)

## Match retains the session/RPC owner while the authority finalizes its result.
func _freeze_for_close() -> void:
	if _closed or _current != self: return
	_stop_owned_clock()
	if not _closed and _current == self and is_instance_valid(_sync) and MoveSync.instance() == _sync:
		_sync.call("_freeze_for_close")


func _stop_owned_clock() -> void:
	if not _owns_clock: return
	# Consume ownership before teardown callbacks. A retired session must not
	# stop the replacement session's clock, even if its runtime has disappeared.
	_owns_clock = false
	if _current != null and _current != self: return
	var clock := get_tree().root.get_node_or_null("NetworkTime")
	if clock != null: clock.call("stop")


func _transfer_log_context() -> MapTransferDiagnosticContext:
	var result := MapTransferDiagnosticContext.from_wire(_context)
	if result == null: return null
	if _connect_plan != null:
		if result.game_session_id.is_empty():
			result.game_session_id = _connect_plan.handle.game_session_id
		result.runtime_id = _connect_plan.handle.runtime_id
		var generation: String = _connect_plan.metadata.runtime_generation
		result.runtime_generation = generation
		if generation.is_valid_int(): result.runtime_epoch = generation.to_int()
	return result


func _stop_sync() -> void:
	var startup := _sync_startup_probe
	_sync_startup_probe = null
	if startup != null: startup.finish("cancelled")
	if is_instance_valid(_preferences_sync): _preferences_sync.deactivate()
	if interactions != null: interactions.deactivate()
	if chat != null: chat.deactivate()
	if rooms != null: rooms.deactivate()
	var had_sync := is_instance_valid(_sync)
	var retired_sync := _sync
	var enclosing_stop := _stopping_sync
	_stopping_sync = true
	var removed := _announced.keys()
	var typed_removed := _typed_announced.values()
	_typed_announced.clear()
	_typed_pending.clear()
	_sync = null
	_pending_added.clear()
	_announced.clear()
	# Revoke the runtime before stop emits synchronous entity-removal callbacks.
	_stop_owned_clock()
	if had_sync and MoveSync.instance() == retired_sync:
		MoveSync.stop()
	# Finish this retirement batch even when a handler closes or leaves. Nested
	# teardown sees an empty roster; fresh readiness waits until this batch ends.
	for announcement: TypedAnnouncement in typed_removed:
		entity_removed.emit(announcement.reference.id, announcement.kind)
	for player_id: int in removed:
		player_removed.emit(player_id)
	_stopping_sync = enclosing_stop
	if not _stopping_sync:
		_try_enter_ready()
		if not _closed and _state == STATE_READY:
			_flush_members()


func _pause_sync_for_departure() -> void:
	var lifetime := weakref(self)
	if is_instance_valid(_preferences_sync): _preferences_sync.deactivate()
	# Clearing preference status can synchronously free the entire game owner.
	if lifetime.get_ref() == null: return
	_stop_owned_clock()
	if lifetime.get_ref() == null or _closed or not is_instance_valid(_sync) or MoveSync.instance() != _sync:
		return
	# Native disconnect clears per-peer delivery counters. Finish this owned
	# collector while the peer and receive graph still expose the final values.
	SessionMetrics.stop()
	# A final-report listener can synchronously close or replace this session.
	if lifetime.get_ref() == null or _closed or not is_instance_valid(_sync) or MoveSync.instance() != _sync:
		return
	# Keep RPC receivers mounted while the transport negotiates departure, but
	# stop frame-driven probes and simulation producers immediately.
	for node: Node in [_sync] + _sync.find_children("*", "", true, false):
		node.set_process(false)
		node.set_physics_process(false)


func _on_character_added(player_id: int, character: Node, source: Node) -> void:
	if source != _sync or _closed or is_terminal():
		return
	if _sync_startup_probe != null and is_instance_valid(_host) and player_id == _host.multiplayer.get_unique_id():
		_sync_startup_probe.mark("local_character_spawned", {"peer_id": player_id})
	if _state == STATE_READY and not _stopping_sync:
		if _announced.has(player_id):
			return
		_announced[player_id] = true
		player_added.emit(player_id, character)
	else:
		_pending_added[player_id] = character
		_try_enter_ready()


func _on_character_removed(player_id: int, source: Node) -> void:
	if source != _sync:
		return
	_pending_added.erase(player_id)
	var announced: bool = _announced.erase(player_id)
	if announced:
		player_removed.emit(player_id)


## Publish buffered members after READY; previously announced members stay deduplicated.
func _flush_members() -> void:
	_flush_typed_entities()
	var epoch := _readiness_epoch
	for player_id: int in _pending_added.keys():
		if _closed or _state != STATE_READY or _stopping_sync or epoch != _readiness_epoch:
			return
		if _announced.has(player_id) or not _pending_added.has(player_id):
			continue
		var character = _pending_added[player_id]
		if not is_instance_valid(character):
			continue
		_announced[player_id] = true
		player_added.emit(player_id, character)
	_pending_added.clear()


func _input_is_valid(values: Dictionary) -> bool:
	for key: Variant in values:
		if not key is String:
			return false
		var value: Variant = values[key]
		if not (value is Vector2 or value is float or value is int or value is bool):
			return false
	return true


func _fail_from(value: Dictionary, confirmed_relaunch := false, simulation_departure := false) -> void:
	if _closed or _failed_emitted:
		return
	_error = value.get("error", value) if value is Dictionary else {"code": "UNKNOWN"}
	if not _error.has("code"):
		_error = {"code": str(_error) if not _error.is_empty() else "UNKNOWN"}
	if not confirmed_relaunch and _error.code == "CLIENT_RELAUNCH_REQUIRED":
		_error = _error.duplicate()
		_error.code = "MULTIPLAYER_RESPONSE_INVALID"
	_failed_emitted = true
	_transition(STATE_FAILED, confirmed_relaunch)
	_settle_startup()
	var epoch := _readiness_epoch
	_deactivate_presence()
	# A local simulation failure ends this World even when UDP cannot deliver
	# the disconnect. Submit departure before notifying a game that may restart.
	if simulation_departure and is_instance_valid(_integration) and _integration.has_method("_leave_after_simulation_failure"):
		_integration._leave_after_simulation_failure()
	else:
		_cancel_entry()
	_stop_sync()
	if _closed or _state != STATE_FAILED or epoch != _readiness_epoch:
		return
	_error = _error.duplicate(true)
	_complete_start(SessionResult.failure(str(_error.get("code", "UNKNOWN")),
		str(_error.get("message", "")), bool(_error.get("retryable", false)),
		_error.get("details", {}) if _error.get("details") is Dictionary else {}))
	if _closed or _state != STATE_FAILED or epoch != _readiness_epoch:
		return
	on_failed.emit(SessionResult.failure(str(_error.get("code", "UNKNOWN")),
		str(_error.get("message", "")), bool(_error.get("retryable", false)),
		_error.get("details", {}) if _error.get("details") is Dictionary else {}))


## Leaving ends the current admission. Reset its failure latch and context so the
## next operation can report its own first failure.
func _reset_for_next_operation() -> void:
	_readiness_epoch += 1
	_recovering = false
	_failed_emitted = false
	_error = {}
	_suspended_at_ms = 0
	_connected_emitted = false
	_authenticated_emitted = false
	_connect_status = ""
	_connect_plan = null
	_connect_revision = 0
	_connected_peer = null
	_connection_started = false
	_world_ready = false
	_ready_session_id = ""
	_world_transfer_state = ""


func _transition(next: String, confirmed_relaunch := false) -> void:
	# Revoke before callbacks and teardown can erase the transfer owner.
	if next in [STATE_LEAVING, STATE_CLOSED, STATE_IDLE] \
			or (next == STATE_FAILED and _error.get("code") == "CLIENT_RELAUNCH_REQUIRED") \
			or (next in [STATE_SUSPENDED, STATE_FAILED] and not _can_resume_world()):
		_resume_until = -1
		if is_instance_valid(_inactivity) and _inactivity.client == self: _inactivity.reset_gap()
	if _state == next:
		# A normal transfer can take over an existing network suspension.
		if next == STATE_SUSPENDED:
			_show_connection_notice(_recovering or _world_transfer_state == "RECOVERING_ROOM_RUN")
		return
	var previous := _state
	_state = next
	var startup := _sync_startup_probe
	if startup != null:
		if next == STATE_READY: startup.mark("sdk_ready")
		elif next == STATE_FAILED: startup.finish("failed", {"error_code": str(_error.get("code", ""))})
	if next == STATE_JOIN_REQUEST:
		_waiting_for_previous_visit = false
	if next == STATE_READY and is_instance_valid(_inactivity) and _inactivity.client == self:
		_inactivity.session_ready()
	var platform := get_node_or_null("/root/Platform") if is_inside_tree() else null
	if platform != null and platform.has_method("_observe_client_lifecycle"):
		var observation_reason := ("network" if _recovering else "transfer") if next == STATE_SUSPENDED else str(_error.get("code", ""))
		platform.call("_observe_client_lifecycle", self, previous, next, observation_reason, confirmed_relaunch)
	if next == STATE_READY and startup != null and startup == _sync_startup_probe and _state == STATE_READY:
		var playtime: Node = platform.get("_playtime") if is_instance_valid(platform) else null
		if not is_instance_valid(playtime) or not playtime._watching_first_playable_frame(self):
			startup.frame_unavailable()
	var level := SdkLog.Level.ERROR if next == STATE_FAILED else \
		SdkLog.Level.WARN if next == STATE_SUSPENDED else \
		SdkLog.Level.INFO if next in [STATE_READY, STATE_LEAVING, STATE_CLOSED] else SdkLog.Level.DEBUG
	var record := {"event": "gamewave.session_state", "state": next, "previous_state": previous}
	if next == STATE_FAILED:
		var code: Variant = _error.get("code", "")
		if code is String and not code.is_empty():
			record["error_code"] = _DiagnosticCodes.error_code(code)
	SdkLog.event(level, "session", record)
	if next == STATE_FAILED:
		var failure := str(_error.get("code", ""))
		var interrupted := failure in ConnectionNotice.INTERRUPTED \
			or (_notice_retry and failure in ConnectionNotice.RETRY_FAILURES)
		var entry_failure := _entry_notice_code(failure) if previous == STATE_JOIN_REQUEST else ""
		if failure == "CLIENT_RELAUNCH_REQUIRED":
			entry_failure = failure
		_show_connection_notice(interrupted or not entry_failure.is_empty(), true, entry_failure)
	elif next == STATE_SUSPENDED:
		_show_connection_notice(_recovering or _world_transfer_state == "RECOVERING_ROOM_RUN")
	elif next in [STATE_READY, STATE_LEAVING, STATE_CLOSED, STATE_IDLE]:
		_notice_retry = false
		_show_connection_notice(false)
	elif previous == STATE_JOIN_REQUEST:
		_show_connection_notice(false)
	if next == STATE_READY:
		_sync_last_authority_tick = -1
		_sync_resume_until_ms = -1
		_sync_udp_recovering = false
		_sync_last_progress_ms = Time.get_ticks_msec()
		_sync_health_next_ms = 0
	elif previous == STATE_READY:
		_sync_udp_recovering = false
		_sync_health_next_ms = 0
	if next in [STATE_FAILED, STATE_LEAVING, STATE_CLOSED, STATE_IDLE]:
		_world_transfer_state = ""
	if rooms != null and next != STATE_READY: rooms.deactivate()
	if chat != null and next != STATE_READY: chat.deactivate()

func _rooms_failed(result: RoomResult) -> void:
	_fail_from({"error": {"code": result.error.code, "message": result.error.message}})

func _native_status() -> String:
	return "running" if is_ready() else ("failed" if _state == STATE_FAILED else "connecting")

func _native_leave() -> SdkResult:
	# Borrowed integrations can start another visit on the same session.
	var reuse := _owns_integration and _closed and _leave_operation != null
	var operation := _leave_operation if reuse else leave()
	var result: SessionResult = await operation.wait_for_result()
	if result == null: return SdkResult.new(0, SdkError.new("OUTCOME_UNKNOWN", "Departure did not return a result"))
	return SdkResult.new() if result.ok else SdkResult.new(409, SdkError.new(result.code, result.message()))

## A currently announced synchronized body, or null while outside its view.
func entity(id: int) -> Node:
	return _sync.entity_node(id) if is_instance_valid(_sync) and not _closed else null


func _on_entity_added(id: int, node: Node, kind: StringName, source: Node) -> void:
	if source == _sync and not _closed and not is_terminal(): entity_added.emit(id, node, kind)


func _on_entity_removed(id: int, kind: StringName, source: Node) -> void:
	if source == _sync and not _closed: entity_removed.emit(id, kind)
