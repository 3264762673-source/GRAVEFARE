## Server-side entry point (the "GameServer") of a gameplay session. It assembles
## runtime admission, game transports and MoveSync, and exposes verified players,
## maps and shared game data. Started with [method start] by the game's dedicated
## server scene; clients use [GameSession].
##
## Optional match_game hooks add the assigned-roster barrier; continuous
## assemblies do not start or finish rounds from population changes.
## Maps start at `main`; open_map/transfer and the optional entry hook provide
## map-scoped movement and persistence (session/README.md, "Maps").
class_name SessionServer
extends Node

const _SERVER_RUNTIME_PATH := "res://addons/gamewave_sdk/platform/server/server_runtime.gd"
const _STORAGE_SERVICE_PATH := "res://addons/gamewave_sdk/platform/server/storage_service.gd"
const _LEADERBOARD_SERVICE_PATH := "res://addons/gamewave_sdk/platform/server/leaderboard_service.gd"
const _WORLD_SESSION_PATH := "res://addons/gamewave_sdk/platform/server/world_session.gd"
const _WORLD_PERSISTENCE_PATH := "res://addons/gamewave_sdk/session/world_persistence.gd"
const _PLAYER_3D_PATH := "res://addons/gamewave_sdk/player/player_3d.gd"
const _MULTI_TRANSPORT_PEER_PATH := "res://addons/gamewave_sdk/transport/multi_transport_peer.gd"
const _SERVER_PERF_PATH := "res://addons/gamewave_sdk/monitoring/server_performance.gd"
const _MOVE_SYNC_PATH := "res://addons/gamewave_sdk/move_sync/move_sync.gd"
const _MAPS_PATH := "res://addons/gamewave_sdk/move_sync/move_sync_maps.gd"
const _CODEC_PATH := "res://addons/gamewave_sdk/move_sync/move_sync_state_codec.gd"
const _RELATION_PATH := "res://addons/gamewave_sdk/move_sync/move_sync_aoi_relation.gd"
const _CHECKPOINTS_PATH := "res://addons/gamewave_sdk/session/map_checkpoints.gd"
const _ENTRY_PROBE_PATH := "res://addons/gamewave_sdk/platform/diagnostics/entry_phase_probe.gd"
const _MAIN_MAP := "main"

static var _deps: Dictionary[String, Resource] = {}
static var _server_perf_script: Script
static var _server_runtime_script: Script
static var _storage_script: Script
static var _leaderboards_script: Script
static var _world_session_script: Script

static func _dep(path: String) -> Resource:
	var cached: Resource = _deps.get(path)
	if cached == null:
		cached = load(path)
		if cached != null:
			_deps[path] = cached
	return cached

static func _server_perf() -> Script:
	if _server_perf_script == null:
		_server_perf_script = load(_SERVER_PERF_PATH) as Script
	return _server_perf_script

static func _is_script(value: Variant, path: String) -> bool:
	if not is_instance_valid(value):
		return false
	var script: Variant = (value as Object).get_script()
	while script is Script:
		if (script as Script).resource_path == path:
			return script == _dep(path)
		script = (script as Script).get_base_script()
	return false

static func _is_server_runtime(value: Variant) -> bool:
	if not is_instance_valid(value):
		return false
	var script: Variant = (value as Object).get_script()
	if _server_runtime_script != null and script == _server_runtime_script:
		return true
	while script is Script:
		if (script as Script).resource_path == _SERVER_RUNTIME_PATH:
			if _server_runtime_script == null:
				_server_runtime_script = _dep(_SERVER_RUNTIME_PATH) as Script
			return script == _server_runtime_script
		script = (script as Script).get_base_script()
	return false

static func _is_exact_server_runtime(value: Variant) -> bool:
	if not is_instance_valid(value):
		return false
	var script: Variant = (value as Object).get_script()
	if _server_runtime_script != null:
		return script == _server_runtime_script
	if script is Script and (script as Script).resource_path == _SERVER_RUNTIME_PATH:
		_server_runtime_script = _dep(_SERVER_RUNTIME_PATH) as Script
		return script == _server_runtime_script
	return false

static func _is_exact_storage(value: Variant) -> bool:
	if not is_instance_valid(value):
		return false
	var script: Variant = (value as Object).get_script()
	if _storage_script != null:
		return script == _storage_script
	if script is Script and (script as Script).resource_path == _STORAGE_SERVICE_PATH:
		_storage_script = _dep(_STORAGE_SERVICE_PATH) as Script
		return script == _storage_script
	return false

static func _is_exact_leaderboards(value: Variant) -> bool:
	if not is_instance_valid(value):
		return false
	var script: Variant = (value as Object).get_script()
	if _leaderboards_script != null:
		return script == _leaderboards_script
	if script is Script and (script as Script).resource_path == _LEADERBOARD_SERVICE_PATH:
		_leaderboards_script = _dep(_LEADERBOARD_SERVICE_PATH) as Script
		return script == _leaderboards_script
	return false

static func _is_exact_world_session(value: Variant) -> bool:
	if not is_instance_valid(value):
		return false
	var script: Variant = (value as Object).get_script()
	if _world_session_script != null:
		return script == _world_session_script
	if script is Script and (script as Script).resource_path == _WORLD_SESSION_PATH:
		_world_session_script = _dep(_WORLD_SESSION_PATH) as Script
		return script == _world_session_script
	return false

## Internal lazy accessor for [code]host_proxy_signaling_adapter.gd[/code].
static var HostProxySignaling: GDScript:
	get: return _dep("res://addons/gamewave_sdk/transport/signaling/host_proxy_signaling_adapter.gd") as GDScript
## Internal lazy accessor for [code]inactivity_channel.gd[/code].
static var InactivityChannel: GDScript:
	get: return _dep("res://addons/gamewave_sdk/session/inactivity_channel.gd") as GDScript
## Internal lazy accessor for [code]inactivity_service.gd[/code].
static var InactivityService: GDScript:
	get: return _dep("res://addons/gamewave_sdk/session/inactivity_service.gd") as GDScript
## Internal lazy accessor for [code]preferences_channel.gd[/code].
static var PreferencesChannel: GDScript:
	get: return _dep("res://addons/gamewave_sdk/preferences/preferences_channel.gd") as GDScript
## Internal lazy accessor for [code]preferences_service.gd[/code].
static var PreferencesService: GDScript:
	get: return _dep("res://addons/gamewave_sdk/preferences/preferences_service.gd") as GDScript
## Internal lazy accessor for [code]entry_phase_probe.gd[/code].
static var EntryProbe: GDScript:
	get: return _dep(_ENTRY_PROBE_PATH) as GDScript
## Internal lazy accessor for [code]server_performance.gd[/code].
static var ServerPerformance: GDScript:
	get: return _server_perf() as GDScript
## Internal lazy accessor for [code]multi_transport_server.gd[/code].
static var Transport: GDScript:
	get: return _dep("res://addons/gamewave_sdk/transport/multi_transport_server.gd") as GDScript
## Internal lazy accessor for [code]runtime_signaling_adapter.gd[/code].
static var Signaling: GDScript:
	get: return _dep("res://addons/gamewave_sdk/transport/signaling/runtime_signaling_adapter.gd") as GDScript
## Internal lazy accessor for [code]session_presence.gd[/code].
static var Presence: GDScript:
	get: return _dep("res://addons/gamewave_sdk/session/session_presence.gd") as GDScript
## Internal lazy accessor for [code]move_sync_maps.gd[/code].
static var Maps: GDScript:
	get: return _dep(_MAPS_PATH) as GDScript
## Internal lazy accessor for [code]move_sync_state_codec.gd[/code].
static var Codec: GDScript:
	get: return _dep(_CODEC_PATH) as GDScript
## Internal lazy accessor for [code]map_checkpoints.gd[/code].
static var Checkpoints: GDScript:
	get: return _dep(_CHECKPOINTS_PATH) as GDScript
## Internal lazy accessor for [code]move_sync_aoi_relation.gd[/code].
static var Relation: GDScript:
	get: return _dep(_RELATION_PATH) as GDScript

var _preferences_enabled := false
var _preferences_service: Node
var _inactivity_service: Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## Emitted when the runtime reports that the assigned match has started, after the
## [code]match_game[/code] hook [code]start[/code] has been called. [param info] is a
## detached copy. Only fires when a [code]match_game[/code] option was given; not emitted
## once the match is closing.
signal match_started(info: MatchInfo)
## Emitted when the runtime reports that the assigned match has finished.
## [param info] is a detached copy. Only fires with a [code]match_game[/code] option.
signal match_finished(info: MatchInfo)
## Emitted after every runtime update of the assigned match (for example roster or
## phase changes), with a detached copy in [param info]. The [code]match_game[/code]
## hook [code]players_changed[/code] runs first; a FINISHING, FINISHED or CANCELLED
## phase freezes further game callbacks. Only fires with a [code]match_game[/code] option.
signal match_changed(info: MatchInfo)
## Emitted once when startup has completed: the transport listeners and MoveSync
## are up and any match preparation or room runtime setup has finished. Not emitted
## if startup fails; see [signal failed] and [signal closed]. This is a bootstrap
## milestone: player admission and client gameplay readiness are separate. Managed
## World registration, activation, keepalive and departure need no game timers.
signal listening()
## Freeze game-owned simulation before the managed World captures departing players.
signal quiescing()
## Called once after the source close barrier; freeze game-owned tasks/input.
signal player_closing(player: GamePlayer, context: WorldTransferCloseContext)
## Compatibility/diagnostic failure event. For one terminal process decision,
## subscribe to closed and inspect its result; failure may also emit this event.
signal failed(result: SessionResult)
## One terminal result after local resource retirement. Inspect result.ok.
## Local resource retirement; neither delivery nor a durable result receipt.
## Successful managed World closure retires the gameplay assembly before peer and process
## teardown and emits one successful result. Unexpected listener or MoveSync loss emits a
## failed result. Drive process exit from this signal, not from both it and [signal failed].
signal closed(result: SessionResult)
## @experimental: Optional observation for the opt-in typed simulation API.
signal event_committed(event: SimEvent)

## SDK-owned configurable byte delivery. Configure streams before sending.
var delivery: SessionDelivery:
	get: return transport as SessionDelivery
## Shared transport message service. Register logical channels before sending.
var transport: SessionTransport

const Result := preload("./contracts/session_result.gd")

static var _current: SessionServer:
	get: return SessionServerOwner.current as SessionServer
	set(value): SessionServerOwner.current = value
var _match_game: MatchGame
## Runtime chat service of this server. Created during startup; use it after [signal listening].
var chat: ChatService
## Optional interaction authority. Null unless interactions: true was requested.
var interactions: InteractionService
var _interactions_enabled := false
## Pod-local room service. Only set when the [code]rooms[/code] start option
## ([RoomRules]) was given; otherwise null.
var rooms: RoomService
var _room_rules: RoomRules
var _config_issue: SessionResult
var _drain_listener_failure: SessionResult
var _close_result: SessionResult
var _completion_pending := false
var _completion_outcome: MatchOutcome
var _completion_reply: SdkDataResult
var _game_stopped := false
var _match_channel: Node
var _initializing_game := false
var _preparation_done := false
var _preparation_result: SessionResult
var _preparation_id := 0
var _match_closing := false
## Detached snapshot of the assigned match, or null when there is no
## [code]match_game[/code], the server is not running or its transport is retired.
var current_match: MatchInfo:
	get: return _match_snapshot() if _match_game != null and _running and _current == self and is_instance_valid(_runtime) and _owns_runtime and not _runtime.call("is_transport_retired") else null

var _runtime: Node
var _entity_scenes: Dictionary = {}
## Optional authority hit history; set immediately after start(), before listening.
## @experimental: Opt-in typed simulation; disabled on the default MoveSync path.
var lag_compensation: LagCompensationPolicy:
	get: return _lag_compensation
	set(value):
		if is_instance_valid(_sync):
			SdkLog.error("session", "lag_compensation must be configured before MoveSync starts")
			return
		_lag_compensation = value
var _lag_compensation: LagCompensationPolicy
var _player_scene: PackedScene
var _main_view_radius := INF
var _main_view_margin := 0.0
var _transport: Node
var _signaling_adapter: RefCounted
var _presence: Node
var _sync: Node
var _owns_runtime := false
var _running := false
var _listening := false
var _elapsed := 0.0
var _timeout := 25.0
var _entry_hook: Callable
var _transfer_timeout := 30.0
var _checkpoint_deadline := 60.0
var _checkpoints: Node
## One facade per map name (session/README.md, "Area of interest").
var _aois: Dictionary[String, MapAoi] = {}
var _player_writes_open := true
var _data_generation := 0
var _roster_revision := 0
var _players: Dictionary[String, GamePlayer] = {}
var _world_state: Node
var _read_parameters := false
var _data_scopes: Dictionary[String, String] = {}
var _data_versioned_scopes := false
var _data_storage: Node
var _data_leaderboards: Node
var _data_storage_generation := -1
var _data_leaderboards_generation := -1
var _player_slots: Dictionary[String, GamePlayer.WriteSlot] = {}
var _player_write_rates: Dictionary[String, GamePlayer.WriteRate] = {}
var _player_write_rates_pruned := 0
var _save_reply: SdkResult
var _save_pending := false
var _world_transfer_task_scope := ""
var _world_transfer_prepare: Callable
var _world_entry_hook: Callable
var _world_prepare: Callable
var _join_gate: Callable
var _room_settings: Callable
var _room_data_record: Dictionary = {}
var _room_creator_id := ""
var _room_creator_generation := -1
## Stable creator account from authenticated World room metadata. Server-only;
## available before room_settings runs. Empty for legacy/admin-created Worlds,
## local direct previews or a retired assignment. Never send it to other clients.
var room_creator_id: String:
	get:
		if _current != self or _close_result != null: return ""
		if _is_server_runtime(_runtime) and (_runtime._context_generation != _room_creator_generation or _runtime.is_transport_retired()): return ""
		return _room_creator_id
var _world_context: GameSessionContext
var _game_transfer_prepare: Callable
var _shared_save_retryable := false
var _shared_save: Callable
var _player_save: Callable
var _player_save_bound := false
var _local_player_incarnation := 0
var _shared_save_result: SdkResult
var _shared_save_pending := false
var _shared_save_completion: SharedSaveCompletion
const _BizEventQueue := preload("res://addons/gamewave_sdk/session/biz_event_queue.gd")
var _biz_queue: _BizEventQueue
var _biz_crypto: Crypto
var _biz_tokens: float = 400.0
var _biz_last_refill_ms: int = -1
var _biz_event_names: Dictionary[String, bool] = {}

const _BIZ_RATE_SUSTAINED := 200.0
const _BIZ_RATE_BURST := 400.0
const _BIZ_MAX_EVENT_NAMES := 128
const _BIZ_MAX_PROPS := 16
const _BIZ_MAX_PROP_VALUE_BYTES := 128
const _BIZ_CATEGORIES := {"funnel": true, "economy": true, "commerce": true, "gameplay": true, "custom": true}
const _BIZ_RESULTS := {"ok": true, "rejected": true, "error": true, "cancel": true, "timeout": true}
const _BIZ_PLATFORMS := {"web": true, "ios": true, "android": true, "macos": true, "windows": true, "linux": true, "desktop": true}

static var _biz_name_re: RegEx
static var _biz_key_re: RegEx
static var _biz_reason_re: RegEx
static var _biz_sensitive_key_re: RegEx
static var _biz_sensitive_val_re: RegEx

static func _ensure_biz_regexes() -> void:
	if _biz_name_re == null:
		_biz_name_re = RegEx.create_from_string("^[a-z][a-z0-9_]{0,63}\\z")
		_biz_key_re = RegEx.create_from_string("^[a-z][a-z0-9_]{0,31}\\z")
		_biz_reason_re = RegEx.create_from_string("^[A-Za-z0-9_.-]{0,64}\\z")
		_biz_sensitive_key_re = RegEx.create_from_string("(?i)(?:token|secret|password|passwd|authorization|cookie|credential|ticket|key|proof|email|phone|mobile|id_card)")
		_biz_sensitive_val_re = RegEx.create_from_string("(?i)(?:gwctx_|(?:^|[^a-z0-9_])bearer\\s+|eyJ[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,})")

static func _is_sensitive_biz_value(value: String) -> bool:
	return _biz_sensitive_val_re.search(value) != null

const _PLAYER_SAVE_BUDGET_MS := 20000

signal _player_save_tick()

class PlayerSaveCompletion extends RefCounted:
	var done := false
	var result: SdkResult
	var player: GamePlayer
	var world_write: RefCounted
	var deadline_msec := 0
	var generation := 0
	var runtime: Node

class SharedSaveCompletion extends RefCounted:
	var done := false
	var result: SdkResult

class PlayerCloseJob extends RefCounted:
	var player: GamePlayer
	var context: WorldTransferCloseContext
	var callback: Callable
	var result: SdkResult
	var retired := false
	var retirement_authorized := false
	var cleanup_result: SdkResult
	var save_result: SdkDataResult
	var map_name := ""
	var map_state: Dictionary = {}
	var checkpoint_owner: RefCounted
	var arrival_cleanup := false

var _player_close_jobs: Dictionary[String, PlayerCloseJob] = {}


## Create and start the authoritative server as the single child node [code]GameSessionServer[/code] of [param host].
## Returns null if [param host] is invalid or not in the scene tree, or if another
## server is already active. Otherwise it returns immediately and startup continues
## on the next frame: connect [signal listening], [signal failed] and [signal closed]
## right after this call. Invalid options do not return null; they surface as
## [signal failed] with a code such as [code]WORLD_STATE_CONFIG_INVALID[/code].
## [param options] keys: [code]player_scene[/code] ([PackedScene], required, shared with
## clients), [code]parameters[/code] (bool, read published game parameters),
## [code]preferences[/code] (bool, enable admitted-account settings Storage; default false),
## [code]world_state[/code] ([WorldPersistence]), [code]match_game[/code] ([MatchGame]),
## [code]rooms[/code] ([RoomRules]), [code]entry[/code] (map persistence hook),
## [code]main_view_radius[/code] (positive distance for the default map, default INF),
## [code]main_view_margin[/code] (nonnegative entry margin below the radius, default 0,
## must be 0 for INF; distance enters at radius minus margin and exits beyond radius),
## [code]startup_timeout_seconds[/code] (default 25), [code]transfer_timeout_seconds[/code]
## (default 30), [code]checkpoint_deadline_seconds[/code] (default 60), and advanced
## [code]runtime[/code], [code]world_prepare[/code], [code]world_entry[/code],
## [code]world_transfer_prepare[/code], [code]world_transfer_task_scope[/code].
## [code]join_gate[/code] (synchronous Callable returning SdkResult before a new
## network admission; game-owned phase policy, optional),
## [code]room_settings[/code] (Callable receiving requested public Dictionary and
## returning SdkDataResult with validated settings; awaited before Ready),
## [code]entity_scenes[/code] (Dictionary of entity kind to [PackedScene] for [method spawn_entity]; a non-Dictionary value makes this call return null) and
## [code]save[/code] (Callable awaited with a 20000 ms budget that must return an [SdkResult]; it saves shared World state while the managed World drains).
## [code]save_player[/code] is an optional Callable(GamePlayer) returning SdkResult.
## It freezes/joins game-owned work and awaits final personal saves before managed
## World departure, drain or transfer can retire that player's save authority.
## It composes with world_state; failed/unknown results never confirm departure.
## [code]world_state[/code] and [code]match_game[/code] cannot be combined, and [code]save[/code] cannot be combined with [code]match_game[/code].
static func start(host: Node, options: Dictionary = {}) -> SessionServer:
	if not is_instance_valid(host) or not host.is_inside_tree():
		return null
	if is_instance_valid(_current) and not _current.is_queued_for_deletion():
		return null
	var server := SessionServer.new()
	server.name = "GameSessionServer"
	server._player_scene = options.get("player_scene")
	var radius: Variant = options.get("main_view_radius", INF)
	var margin: Variant = options.get("main_view_margin", 0.0)
	if not _dep(_RELATION_PATH).call("valid_view", radius, margin):
		server._config_issue = Result.failure("SESSION_SERVER_CONFIG_INVALID", "Invalid main view radius or margin")
	else:
		server._main_view_radius = float(radius)
		server._main_view_margin = float(margin)
	if not options.get("join_gate", Callable()) is Callable: server._config_issue = Result.failure("SESSION_JOIN_GATE_INVALID", "join_gate must be callable")
	else: server._join_gate = options.get("join_gate", Callable())
	if not options.get("room_settings", Callable()) is Callable:
		server._config_issue = Result.failure("GAME_ROOM_SETTINGS_INVALID", "room_settings must be callable")
	else: server._room_settings = options.get("room_settings", Callable())
	var history_policy: Variant = options.get("lag_compensation")
	if history_policy != null and (not history_policy is LagCompensationPolicy or not history_policy.is_valid()):
		server._config_issue = Result.failure("SYNC_HISTORY_CONFIG_INVALID", "lag_compensation requires a valid bounded policy")
	else: server._lag_compensation = history_policy
	var shared_save: Variant = options.get("save", Callable())
	if not shared_save is Callable:
		server._config_issue = Result.failure("WORLD_SAVE_INVALID", "save must be callable")
	else: server._shared_save = shared_save
	if options.has("save_player"):
		var player_save: Variant = options.save_player
		if not player_save is Callable or not player_save.is_valid():
			server._config_issue = Result.failure("PLAYER_SAVE_INVALID", "save_player must be a valid callable")
		else:
			server._player_save = player_save
			server._player_save_bound = true
	var save_retryable: Variant = options.get("save_retryable", false)
	if not save_retryable is bool:
		server._config_issue = Result.failure("WORLD_SAVE_INVALID", "save_retryable must be boolean")
	else: server._shared_save_retryable = save_retryable
	if not options.get("entity_scenes", {}) is Dictionary:
		server.free()
		return null
	server._entity_scenes = options.get("entity_scenes", {}).duplicate()
	if not options.get("preferences", false) is bool:
		server._config_issue = Result.failure("PREFERENCES_CONFIG_INVALID", "preferences must be a boolean")
	else:
		server._preferences_enabled = options.get("preferences", false)

	if not options.get("interactions", false) is bool:
		server._config_issue = Result.failure("INTERACTION_CONFIG_INVALID", "interactions must be a boolean")
	else:
		server._interactions_enabled = options.get("interactions", false)
	var parameters: Variant = options.get("parameters", false)
	if not parameters is bool:
		server._config_issue = Result.failure("GAME_PARAMETERS_CONFIG_INVALID", "parameters must be a boolean")
	else:
		server._read_parameters = parameters
	var world_state: Variant = options.get("world_state")
	if world_state != null and not _is_script(world_state, _WORLD_PERSISTENCE_PATH):
		server._config_issue = Result.failure("WORLD_STATE_CONFIG_INVALID", "world_state must be WorldPersistence")
	else:
		server._world_state = world_state
	var game: Variant = options.get("match_game")
	if game != null and not game is MatchGame:
		server._config_issue = Result.failure("MATCH_GAME_CONTRACT_INVALID", "match_game must extend MatchGame")
	else:
		server._match_game = game
	if server._shared_save.is_valid() and server._match_game != null:
		server._config_issue = Result.failure("WORLD_SAVE_INVALID", "World save and assigned Match hooks are separate assemblies")
	if server._player_save_bound and server._match_game != null:
		server._config_issue = Result.failure("PLAYER_SAVE_INVALID", "Assigned Matches save through MatchGame.save")
	if server._world_state != null and server._match_game != null:
		server._config_issue = Result.failure("WORLD_STATE_CONFIG_INVALID", "World persistence and assigned Match hooks are separate assemblies")
	var room_rules: Variant = options.get("rooms")
	if room_rules != null and not room_rules is RoomRules:
		server._config_issue = Result.failure("ROOM_RULE_INVALID", "rooms must be RoomRules")
	else: server._room_rules = room_rules
	var room_conflict := false
	if room_rules is RoomRules:
		room_conflict = server._match_game != null
		if room_rules.global_matchmaking:
			room_conflict = room_conflict or server._world_state != null or options.has("entry") or options.has("world_entry")
		else:
			room_conflict = room_conflict or ((room_rules.execution != RoomRules.Execution.DEDICATED or not options.has("world_prepare")) and (server._world_state != null or options.has("entry") or options.has("world_entry") or options.has("world_transfer_task_scope") or options.has("world_transfer_prepare")))
	if room_conflict:
		server._config_issue = Result.failure("ROOM_ASSEMBLY_CONFLICT", "Pod-local rooms currently require a continuous session without persistence or cross-World entry hooks")
	if room_rules is RoomRules and room_rules.global_matchmaking and not options.has("world_transfer_task_scope"):
		server._config_issue = Result.failure("ROOM_GLOBAL_MATCHMAKING_TRANSFER_REQUIRED", "Global rooms require World transfer support")
	server._runtime = options.get("runtime")
	if server._runtime == null:
		var platform := host.get_node_or_null(^"/root/Platform")
		if platform != null:
			server._runtime = platform.get("runtime_server")
	server._timeout = float(options.get("startup_timeout_seconds", 25.0))
	var entry: Variant = options.get("entry")
	server._entry_hook = entry if entry is Callable else Callable()
	server._transfer_timeout = float(options.get("transfer_timeout_seconds", 30.0))
	server._checkpoint_deadline = float(options.get("checkpoint_deadline_seconds", 60.0))
	var prepare_world: Variant = options.get("world_prepare", Callable())
	if not prepare_world is Callable: server._config_issue = Result.failure("WORLD_PREPARE_INVALID", "world_prepare must be callable")
	else: server._world_prepare = prepare_world
	var world_entry: Variant = options.get("world_entry", Callable())
	var transfer_prepare: Variant = options.get("world_transfer_prepare", Callable())
	if not world_entry is Callable or not transfer_prepare is Callable:
		server._config_issue = Result.failure("WORLD_TRANSFER_CONFIG_INVALID", "World hooks must be callable")
	else:
		server._world_entry_hook = world_entry
		server._world_transfer_prepare = transfer_prepare
	if server._entry_hook.is_valid() and server._world_entry_hook.is_valid():
		server._config_issue = Result.failure("WORLD_TRANSFER_CONFIG_INVALID", "Choose legacy map entry or typed World entry")
	if options.has("world_transfer_task_scope"):
		var task_scope: Variant = options.world_transfer_task_scope
		if task_scope not in ["UNKNOWN", "RUNTIME_LOCAL", "EXTERNAL"]:
			server._config_issue = Result.failure("WORLD_TRANSFER_TASK_SCOPE_INVALID", "Declare the game's complete per-player task scope")
		else:
			server._world_transfer_task_scope = task_scope
			if not server._world_transfer_prepare.is_valid(): server._config_issue = Result.failure("WORLD_TRANSFER_CONFIG_INVALID", "Transfer-enabled games must bind per-player retirement for incoming failures")
	if room_rules is RoomRules and room_rules.execution == RoomRules.Execution.DEDICATED:
		if server._world_transfer_prepare.is_valid() and options.has("world_transfer_task_scope"):
			if server._world_transfer_task_scope == "UNKNOWN" or room_rules.transfer_task_scope == "UNKNOWN":
				server._world_transfer_task_scope = "UNKNOWN"
			elif server._world_transfer_task_scope == "EXTERNAL" or room_rules.transfer_task_scope == "EXTERNAL":
				server._world_transfer_task_scope = "EXTERNAL"
		else:
			server._world_transfer_task_scope = room_rules.transfer_task_scope
		if server._world_transfer_prepare.is_valid():
			server._game_transfer_prepare = server._world_transfer_prepare
			server._world_transfer_prepare = server._prepare_world_and_room
		else: server._world_transfer_prepare = room_rules.close_player

	server.transport = SessionTransport._ensure(host, server)
	if server.transport == null:
		server.free()
		return null
	server.transport._delivery_failed.connect(server._on_delivery_failed.bind(server.transport))
	_current = server
	host.add_child(server)
	if not server.is_inside_tree():
		server.stop()
		server.free()
		return null
	server._start.call_deferred()
	return server


## Stop the server locally. Idempotent. Retires transport and MoveSync, frees the
## active-server slot and emits [signal closed] with [code]CONNECTION_CANCELLED[/code].
## This is local cancellation; it does not confirm remote World departure or drain.
## Removing the node from the tree stops it too.
func stop() -> void:
	if _close_result != null: return
	var result := Result.failure("CONNECTION_CANCELLED", "Session server was stopped")
	_retire(result)


func _retire(result: SessionResult) -> void:
	if _close_result != null: return
	# Commit the terminal result before calling game/runtime code or observers.
	_close_result = result.copy()
	_player_writes_open = false
	if is_instance_valid(_runtime) and _runtime.has_signal("player_left") and _runtime.is_connected("player_left", _save_local_player):
		_runtime.disconnect("player_left", _save_local_player)
	if is_instance_valid(_preferences_service): _preferences_service.shutdown()
	if is_instance_valid(interactions): interactions.shutdown()
	if is_instance_valid(chat): chat.stop()
	if is_instance_valid(rooms): rooms.stop()
	_data_context_changed({})
	_limit_player_writes(Time.get_ticks_msec())
	_completion_pending = false
	_running = false
	_listening = false
	_preparation_id += 1
	set_process(false)
	_stop_game()
	if is_instance_valid(_match_channel): _match_channel.unbind_runtime()
	_match_channel = null
	if is_instance_valid(_match_game) and _match_game.completed.is_connected(_on_game_completed):
		_match_game.completed.disconnect(_on_game_completed)
	if is_instance_valid(_runtime):
		if _runtime.has_signal("world_quiescing") and _runtime.is_connected("world_quiescing", _world_quiescing):
			_runtime.disconnect("world_quiescing", _world_quiescing)
		var lost_authority := _world_authority_lost.bind(_runtime)
		if _runtime.has_signal("world_control_unavailable") and _runtime.is_connected("world_control_unavailable", lost_authority):
			_runtime.disconnect("world_control_unavailable", lost_authority)
		var finishing_callback := _runtime_finishing.bind(_runtime)
		if _runtime.has_signal("finishing") and _runtime.is_connected("finishing", finishing_callback):
			_runtime.disconnect("finishing", finishing_callback)
		if _runtime.has_signal("context_loaded") and _runtime.is_connected("context_loaded", _data_context_changed): _runtime.disconnect("context_loaded", _data_context_changed)
		if _runtime.has_signal("roster_changed") and _runtime.is_connected("roster_changed", _runtime_roster_changed):
			_runtime.disconnect("roster_changed", _runtime_roster_changed)
		for entry: Array in [["match_started", _on_match_started], ["match_finished", _on_match_finished], ["match_changed", _on_match_changed]]:
			if _runtime.has_signal(entry[0]) and _runtime.is_connected(entry[0], entry[1]): _runtime.disconnect(entry[0], entry[1])
	if is_instance_valid(_presence):
		_presence.unbind_runtime()
	_presence = null
	if _owns_runtime and is_instance_valid(_runtime):
		_owns_runtime = false
		_runtime.call("retire_transport")
	if is_instance_valid(_sync) and _dep(_MOVE_SYNC_PATH).call("instance") == _sync:
		_dep(_MOVE_SYNC_PATH).call("stop")
	_sync = null
	# _close_result already fences new events. Keep the writer available
	# through MoveSync's final automatic report, even if its queue is empty.
	if _biz_queue != null:
		_biz_queue.close()
	if is_instance_valid(_checkpoints):
		# Hand unresolved Visits to the runtime before the seal owner goes away.
		if _is_server_runtime(_runtime):
			_runtime._release_visit_writes_seal(_checkpoints.seal, _checkpoints.unresolved_visits())
			_runtime._world_checkpoint_promote = Callable()
		_checkpoints.queue_free()
	_checkpoints = null
	if is_instance_valid(_transport):
		_transport.stop("session_server_stop")
		_transport.queue_free()
	_transport = null
	_signaling_adapter = null
	if is_instance_valid(transport): transport._release(get_instance_id())
	if _current == self:
		_current = null
	# Resume departing owners while the node still exists, even on free().
	_player_save_tick.emit()
	closed.emit(_close_result.copy())


## Detached game/session identity while the current authoritative server listens.
## Local fixtures without a platform-assigned session have no global context.
## Null before [signal listening], after stop or runtime retirement, or when either identity
## is absent. Client-only fields are empty and [member GameSessionContext.resumed] is false.
## It authorizes nothing.
func context() -> GameSessionContext:
	var runtime := _runtime
	if not _context_owner_current(runtime):
		return null
	for method: String in ["game_id", "game_session_id"]:
		if not runtime.has_method(method):
			return null
	if runtime.call("is_transport_retired") or not _context_owner_current(runtime):
		return null
	var game_id: Variant = runtime.call("game_id")
	if not _context_owner_current(runtime):
		return null
	var session_id: Variant = runtime.call("game_session_id")
	if not _context_owner_current(runtime) or runtime.call("is_transport_retired") or not _context_owner_current(runtime):
		return null
	if not game_id is String or not session_id is String or game_id.strip_edges().is_empty() or session_id.strip_edges().is_empty():
		return null
	var value := _world_context.to_wire() if _world_context != null else {}
	value.merge({"game_id": game_id, "game_session_id": session_id}, true)
	if not _room_data_record.is_empty(): value["room_data"] = _room_data_record.duplicate(true)
	if rooms != null and rooms._dedicated != null:
		var assignment := rooms._dedicated._context
		if assignment != null:
			value.merge({"shard_purpose": assignment.purpose, "parent_shard_id": assignment.parent_shard_id, "room_run_id": assignment.run_id})
	return GameSessionContext.from_wire(value)


## Emit one authoritative game observation to the Runtime Host log stream.
## Success means the JSON line was written locally, not that SLS ingested it.
## Games choose the metric ID and value; the SDK supplies the current verified
## release identity, event ID and UTC timestamp. null is reserved for a declared
## median_non_null metric's eligible attempt that did not reach its target.
## Call it only from authoritative server rules, at the declared sampling moment, once per observation unit, and do not fail gameplay on an error: local and unmanaged sessions return an unavailable result. The SDK does not check the ID against the release catalog, so use the exact declared ID, and never hardcode a release ID or read runtime credentials. The value is a finite number with absolute value at most 1e12, or [code]null[/code]; for a [code]rate[/code] metric emit 0 or 1 for every eligible attempt.
## The metric is declared in the release [code]manifest.json[/code] as [code]custom_metrics[/code] ([code]schema_version[/code] 1, [code]title[/code], up to three [code]metrics[/code] with [code]id[/code], [code]label[/code], [code]aggregation[/code], [code]format[/code], [code]minimum_sample[/code]). IDs match [code]^[a-z][a-z0-9_]{0,63}$[/code] and are unique. Aggregations: [code]count[/code], [code]sum[/code], [code]average[/code], [code]median[/code], [code]rate[/code], [code]median_non_null[/code]; formats: [code]integer[/code], [code]number[/code], [code]percent[/code], [code]duration_seconds[/code]; [code]rate[/code] requires [code]percent[/code]. Define one stable observation unit and emission moment per metric; a change in meaning requires a new ID or release. For World releases the owner analytics page lists the declaration and the owner selects one to three entries; Match owners cannot configure the cards yet.
## The line written to the server log has [code]event:"gamewave.custom_metric_v1"[/code], [code]schema_version:1[/code], [code]source:"godot"[/code], a unique [code]event_id[/code], the bound [code]game_id[/code] and [code]release_id[/code], [code]metric_id[/code], a UTC [code]ts[/code] and the [code]value[/code]. Publishing a declaration does not produce events. Errors: [code]CUSTOM_METRIC_SESSION_UNAVAILABLE[/code] (no current managed server session), [code]CUSTOM_METRIC_ID_INVALID[/code], [code]CUSTOM_METRIC_VALUE_INVALID[/code], [code]CUSTOM_METRIC_IDENTITY_UNAVAILABLE[/code] (verified release identity missing).
func record_custom_metric(metric_id: String, value: Variant) -> SdkResult:
	var identity := context()
	var runtime: Node = _runtime if _is_server_runtime(_runtime) else null
	if identity == null or runtime == null or not runtime.is_managed() or runtime.is_transport_retired():
		return SdkResult.new(409, SdkError.new("CUSTOM_METRIC_SESSION_UNAVAILABLE", "A current managed server session is required"))
	if RegEx.create_from_string("^[a-z][a-z0-9_]{0,63}\\z").search(metric_id) == null:
		return SdkResult.new(400, SdkError.new("CUSTOM_METRIC_ID_INVALID", "Metric ID must match the custom metric ID format"))
	if value != null and (typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)) or absf(float(value)) > 1.0e12):
		return SdkResult.new(400, SdkError.new("CUSTOM_METRIC_VALUE_INVALID", "Metric value must be finite and within the supported numeric range"))
	var binding: Variant = runtime._world_binding_context()
	if not _context_owner_current(runtime) or runtime.is_transport_retired() or binding == null or not binding.is_complete() or \
			binding.game_session_id != identity.session_id or binding.release_id.is_empty() or \
			identity.game_id.to_utf8_buffer().size() > 128 or binding.release_id.to_utf8_buffer().size() > 128:
		return SdkResult.new(409, SdkError.new("CUSTOM_METRIC_IDENTITY_UNAVAILABLE", "Verified release identity is unavailable"))
	var event_id := Crypto.new().generate_random_bytes(16).hex_encode()
	var event := {"event": "gamewave.custom_metric_v1", "schema_version": 1, "source": "godot",
		"event_id": event_id, "game_id": identity.game_id, "release_id": binding.release_id,
		"metric_id": metric_id, "ts": Time.get_datetime_string_from_system(true) + "Z", "value": value}
	print(JSON.stringify(event))
	return SdkResult.new()


## Local business event counts. [code]pending[/code] includes the current write.
## [code]dropped[/code] counts full queues, worker startup failures and oversized
## lines dropped by the writer. Validation and rate limit failures are returned
## to the caller directly. These counters cannot measure downstream delivery.
func biz_event_stats() -> Dictionary:
	return _biz_queue.stats() if _biz_queue != null else {"pending": 0, "dropped": 0}


# A disconnected peer no longer owns admission. Only the original Visit can
# supply attribution while its save_player callback is still open.
func _departure_event_identity(player: GamePlayer) -> PlatformPlayer:
	if not player._departure_save_started or player._departure_sealed or player._retirement_started \
			or Time.get_ticks_msec() >= player._write_deadline or not _player_data_current(player):
		return null
	var visit := player._incarnation
	if visit.is_empty() or not _runtime._world_runtime_authorized() or _runtime.world_visit_state(visit) != "CLOSING" \
			or _runtime._admitted_peer_id(player.id) > 1:
		return null
	var identity: PlatformPlayer = _runtime.world_visit_identity(visit)
	if identity == null or identity.user_id != player.id or identity.peer_id != player._connection_id:
		return null
	return identity


## Queue one server-authoritative event ([code]gamewave.biz_event_v1[/code]).
## A managed World may pass the departing [GamePlayer] during its [code]save_player[/code]
## callback, including after an await while the save deadline and ownership remain valid.
## Success means the SDK accepted a snapshot. A background worker serializes
## and writes one line per event in order. Delivery is best effort. See
## [method biz_event_stats] for local drops. No await or manual flush is needed.
## Never throws; local/unmanaged sessions or guardrail violations return an explicit [SdkResult] error.
## Errors: [code]BIZ_EVENT_SESSION_UNAVAILABLE[/code] (no active managed server session),
## [code]BIZ_EVENT_IDENTITY_UNAVAILABLE[/code] (verified game/release binding missing),
## [code]BIZ_EVENT_RATE_LIMITED[/code] (token bucket exhausted before serialization),
## [code]BIZ_EVENT_NAME_INVALID[/code], [code]BIZ_EVENT_CARDINALITY_LIMITED[/code] (at most 128 distinct event names),
## [code]BIZ_EVENT_OPTION_INVALID[/code], [code]BIZ_EVENT_PLAYER_INVALID[/code],
## [code]BIZ_EVENT_PROPS_INVALID[/code] (at most 16 flat scalar properties, string values at most 128 UTF-8 bytes),
## [code]BIZ_EVENT_TOO_LARGE[/code] (input already exceeds the 2048-byte budget),
## [code]BIZ_EVENT_QUEUE_FULL[/code] (512 outstanding events),
## [code]BIZ_EVENT_WORKER_UNAVAILABLE[/code] (background writer could not start).
func record_biz_event(event_name: String, props: Dictionary = {}, player: GamePlayer = null, options: Dictionary = {}) -> SdkResult:
	var runtime: Node = _runtime if _is_server_runtime(_runtime) else null
	if _close_result != null or runtime == null or not _context_owner_current(runtime) or not runtime.is_managed() or runtime.is_transport_retired():
		return SdkResult.new(409, SdkError.new("BIZ_EVENT_SESSION_UNAVAILABLE", "A current managed server session is required"))
	var now_ticks := Time.get_ticks_msec()
	if _biz_last_refill_ms < 0:
		_biz_last_refill_ms = now_ticks
	elif now_ticks > _biz_last_refill_ms:
		_biz_tokens = minf(_BIZ_RATE_BURST, _biz_tokens + (float(now_ticks - _biz_last_refill_ms) / 1000.0) * _BIZ_RATE_SUSTAINED)
		_biz_last_refill_ms = now_ticks
	if _biz_tokens < 1.0:
		return SdkResult.new(429, SdkError.new("BIZ_EVENT_RATE_LIMITED", "Business event rate limit exceeded"))
	_biz_tokens -= 1.0
	var game_id := str(runtime.game_id())
	var session_id := str(runtime.game_session_id())
	if game_id.is_empty() or session_id.is_empty() or not _context_owner_current(runtime) or runtime.is_transport_retired():
		return SdkResult.new(409, SdkError.new("BIZ_EVENT_SESSION_UNAVAILABLE", "A current managed server session is required"))
	var binding: Variant = runtime._biz_event_binding
	if binding == null or binding.game_session_id != session_id or game_id.to_utf8_buffer().size() > 128:
		return SdkResult.new(409, SdkError.new("BIZ_EVENT_IDENTITY_UNAVAILABLE", "Verified release identity is unavailable"))
	var release_id: String = binding.release_id
	_ensure_biz_regexes()
	if _biz_name_re.search(event_name) == null:
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_NAME_INVALID", "Event name must match ^[a-z][a-z0-9_]{0,63}$"))
	if not _biz_event_names.has(event_name) and _biz_event_names.size() >= _BIZ_MAX_EVENT_NAMES:
		return SdkResult.new(429, SdkError.new("BIZ_EVENT_CARDINALITY_LIMITED", "Maximum distinct business event names per process exceeded"))
	var category_raw: Variant = options.get("category", "custom")
	var result_raw: Variant = options.get("result", "ok")
	var reason_raw: Variant = options.get("reason_code", "")
	var value_raw: Variant = options.get("value", 0.0)
	var opt_is_bot_raw: Variant = options.get("is_bot", false)
	if not (category_raw is String or category_raw is StringName):
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "Unsupported business event category"))
	var category: String = category_raw if category_raw is String else String(category_raw)
	if not _BIZ_CATEGORIES.has(category):
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "Unsupported business event category"))
	if not (result_raw is String or result_raw is StringName):
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "Unsupported business event result"))
	var result: String = result_raw if result_raw is String else String(result_raw)
	if not _BIZ_RESULTS.has(result):
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "Unsupported business event result"))
	if not (reason_raw is String or reason_raw is StringName):
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "Invalid business event reason_code"))
	var reason: String = reason_raw if reason_raw is String else String(reason_raw)
	if _biz_reason_re.search(reason) == null:
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "Invalid business event reason_code"))
	if typeof(value_raw) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value_raw)) or absf(float(value_raw)) > 1.0e12:
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "Business event value must be a finite number within +-1e12"))
	if typeof(opt_is_bot_raw) != TYPE_BOOL:
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_OPTION_INVALID", "is_bot option must be boolean"))
	var player_id := ""
	var platform := "unknown"
	var is_bot := bool(opt_is_bot_raw)
	if player != null:
		var owner_host: Node = player._host.get_ref() if player._host != null else null
		if owner_host != self or player.id.is_empty() or _players.get(player.id) != player \
				or player._retired or player._generation != _data_generation:
			return SdkResult.new(400, SdkError.new("BIZ_EVENT_PLAYER_INVALID", "Player must be a verified GamePlayer from this SessionServer"))
		player_id = player.id
		var departing: PlatformPlayer
		if player._identity == "session":
			var peer: int = runtime._admitted_peer_id(player_id, true)
			if peer <= 1 or player._incarnation != runtime.world_visit_id(peer):
				departing = _departure_event_identity(player)
				if departing == null:
					return SdkResult.new(400, SdkError.new("BIZ_EVENT_PLAYER_INVALID", "Player no longer owns this admission"))
		var resolved_platform := player.client_platform
		var resolved_bot := player.is_bot
		if departing != null:
			resolved_platform = departing.client_platform
			resolved_bot = departing.is_bot
		elif runtime.has_method("_admitted_player_meta"):
			var meta: Dictionary = runtime.call("_admitted_player_meta", player_id)
			if not meta.is_empty():
				resolved_platform = str(meta.get("client_platform", ""))
				resolved_bot = bool(meta.get("is_bot", false))
				player._client_platform = resolved_platform
				player._is_bot = resolved_bot
		var normalized_platform := resolved_platform.strip_edges().to_lower()
		platform = normalized_platform if _BIZ_PLATFORMS.has(normalized_platform) else "unknown"
		is_bot = is_bot or resolved_bot
	if props.size() > _BIZ_MAX_PROPS:
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_PROPS_INVALID", "Business event props exceed maximum key count"))
	var str_props: Dictionary = {}
	var num_props: Dictionary = {}
	var variable_chars := session_id.length() + player_id.length() + game_id.length() + release_id.length()
	for raw_key: Variant in props.keys():
		if not (raw_key is String or raw_key is StringName):
			return SdkResult.new(400, SdkError.new("BIZ_EVENT_PROPS_INVALID", "Property key must match ^[a-z][a-z0-9_]{0,31}$"))
		var key: String = raw_key if raw_key is String else String(raw_key)
		if _biz_key_re.search(key) == null:
			return SdkResult.new(400, SdkError.new("BIZ_EVENT_PROPS_INVALID", "Property key must match ^[a-z][a-z0-9_]{0,31}$"))
		var raw_val: Variant = props[raw_key]
		if raw_val == null:
			continue
		variable_chars += key.length()
		var sensitive_key := _biz_sensitive_key_re.search(key) != null
		match typeof(raw_val):
			TYPE_STRING, TYPE_STRING_NAME:
				var raw_text: String = raw_val if raw_val is String else String(raw_val)
				var text: String = "[redacted]" if (sensitive_key or _is_sensitive_biz_value(raw_text)) else raw_text
				if text.to_utf8_buffer().size() > _BIZ_MAX_PROP_VALUE_BYTES:
					return SdkResult.new(400, SdkError.new("BIZ_EVENT_PROPS_INVALID", "String property exceeds 128 UTF-8 bytes"))
				variable_chars += text.length()
				str_props[key] = text
			TYPE_BOOL:
				str_props[key] = "[redacted]" if sensitive_key else ("true" if bool(raw_val) else "false")
				variable_chars += str_props[key].length()
			TYPE_INT, TYPE_FLOAT:
				var num := float(raw_val)
				if not is_finite(num) or absf(num) > 1.0e12:
					return SdkResult.new(400, SdkError.new("BIZ_EVENT_PROPS_INVALID", "Numeric property must be finite within +-1e12"))
				if sensitive_key:
					str_props[key] = "[redacted]"
					variable_chars += 10
				else:
					num_props[key] = raw_val
			_:
				return SdkResult.new(400, SdkError.new("BIZ_EVENT_PROPS_INVALID", "Property values must be flat scalars"))
	if _biz_crypto == null:
		_biz_crypto = Crypto.new()
	var event_id := _biz_crypto.generate_random_bytes(16).hex_encode()
	var ts_ms := int(round(Time.get_unix_time_from_system() * 1000.0))
	var ts_iso := "%s.%03dZ" % [Time.get_datetime_string_from_unix_time(int(ts_ms / 1000)), posmod(ts_ms, 1000)]
	var event := {
		"event": "gamewave.biz_event_v1",
		"schema_version": 1,
		"source": "godot",
		"event_id": event_id,
		"ts": ts_iso,
		"ts_ms": ts_ms,
		"game_id": game_id,
		"release_id": release_id,
		"game_session_id": session_id,
		"player_id": player_id,
		"platform": platform,
		"is_bot": is_bot,
		"name": event_name,
		"category": category,
		"result": result,
		"reason_code": reason,
		"value": value_raw,
	}
	if not str_props.is_empty():
		event["s"] = str_props
	if not num_props.is_empty():
		event["n"] = num_props
	# Most events fit even allowing six bytes per variable character and
	# 768 bytes for the envelope and punctuation, plus 32 per numeric prop.
	var upper_bytes := 768 + 6 * variable_chars + 32 * num_props.size()
	if upper_bytes > _BizEventQueue.MAX_LINE_BYTES and _biz_wire_bytes(event) > _BizEventQueue.MAX_LINE_BYTES:
		return SdkResult.new(400, SdkError.new("BIZ_EVENT_TOO_LARGE", "Business event exceeds 2048 bytes"))
	if _biz_queue == null:
		_biz_queue = _BizEventQueue.new()
	var status := _biz_queue.enqueue(event)
	if status == ERR_BUSY:
		return SdkResult.new(429, SdkError.new("BIZ_EVENT_QUEUE_FULL", "Business event queue is full"))
	if status != OK:
		return SdkResult.new(503, SdkError.new("BIZ_EVENT_WORKER_UNAVAILABLE", "Business event writer is unavailable"))
	_biz_event_names[event_name] = true
	return SdkResult.new()


# Preflight only the validated flat maps and ASCII keys. Numeric formatting
# must match the engine at the boundary. The worker builds the complete line.
static func _biz_wire_bytes(fields: Dictionary) -> int:
	var size := 2 + maxi(0, fields.size() - 1)
	for key: String in fields:
		size += key.length() + 3
		var value: Variant = fields[key]
		match typeof(value):
			TYPE_DICTIONARY: size += _biz_wire_bytes(value)
			TYPE_STRING: size += value.json_escape().to_utf8_buffer().size() + 2
			TYPE_FLOAT: size += JSON.stringify(value).length()
			_: size += str(value).length()
		if size > _BizEventQueue.MAX_LINE_BYTES:
			break
	return size


## Managed server, when it starts listening: one stdout line maps the verified
## release to its legacy MoveSync schema fingerprint (`none` without movement data
## or server entities). A client's SYNC_SCHEMA_MISMATCH names the remote
## fingerprint, so mixed releases can be traced to the server build. Printed like
## custom metrics, independently of the log level; Typed sessions have their own
## catalog handshake and print nothing.
func _report_sync_schema() -> void:
	var identity := context()
	var runtime: Node = _runtime if _is_server_runtime(_runtime) else null
	if identity == null or runtime == null or not runtime.is_managed() or not is_instance_valid(_sync) \
			or _sync.get("_typed") != null:
		return
	var binding: Variant = runtime._world_binding_context()
	if binding == null or not binding.is_complete() or binding.release_id.is_empty() \
			or identity.game_id.to_utf8_buffer().size() > 128 or binding.release_id.to_utf8_buffer().size() > 128:
		return
	var fingerprint := str(_sync.call("schema_fingerprint")) if _sync.call("uses_extension") else "none"
	print(JSON.stringify({"event": "gamewave.sync_schema_v1", "schema_version": 1, "source": "godot",
		"game_id": identity.game_id, "release_id": binding.release_id, "fingerprint": fingerprint,
		"ts": Time.get_datetime_string_from_system(true) + "Z"}))


func _context_owner_current(runtime: Node) -> bool:
	return _current == self and _running and _listening and _owns_runtime and is_instance_valid(runtime) and _runtime == runtime


func _start() -> void:
	if _current != self or not is_inside_tree() or _close_result != null:
		return
	if _config_issue != null:
		_fail(_config_issue.code, _config_issue.message())
		return
	if not is_instance_valid(_runtime) or _player_scene == null or not is_finite(_timeout) or _timeout <= 0.0 \
			or not is_finite(_transfer_timeout) or _transfer_timeout <= 0.0 \
			or not is_finite(_checkpoint_deadline) or _checkpoint_deadline <= 0.0:
		_fail("SESSION_SERVER_CONFIG_INVALID", "A runtime, player scene and positive timeouts are required")
		return
	if is_finite(_main_view_radius) and not _dep(_MAPS_PATH).call("declares_position", _player_scene):
		_fail("SESSION_SERVER_CONFIG_INVALID", "main_view_radius requires a Vector2 or Vector3 character position")
		return
	for method: String in ["is_managed", "joined_players", "is_peer_admitted", "remove_player", "mark_ready_from_transport", "transport_listener_config", "server_signaling_capability", "retire_transport", "is_transport_retired"]:
		if not _runtime.has_method(method):
			_fail("SESSION_RUNTIME_CONTRACT_INVALID", "Runtime is missing " + method)
			return
	if not _runtime.has_signal("roster_changed"):
		_fail("SESSION_RUNTIME_CONTRACT_INVALID", "Runtime is missing roster_changed")
		return
	if _runtime.call("is_transport_retired"):
		_fail("RUNTIME_TRANSPORT_RETIRED", "A retired runtime incarnation cannot serve another transport")
		return
	var peer := multiplayer.multiplayer_peer
	if _dep(_MOVE_SYNC_PATH).call("instance") != null or (peer != null and not peer is OfflineMultiplayerPeer):
		_fail("SESSION_SERVER_ALREADY_ACTIVE", "An existing gameplay assembly owns the engine peer or MoveSync")
		return
	if _room_settings.is_valid():
		var configured: SessionResult = await _prepare_room_settings()
		if _current != self or _close_result != null: return
		if not configured.ok:
			_fail_result(configured)
			return
	if _world_prepare.is_valid():
		if not _is_server_runtime(_runtime):
			_fail("WORLD_CONTEXT_UNAVAILABLE", "Map routing requires a managed World")
			return
		var assigned: SdkDataResult = await _runtime.world_runtime_context()
		if _current != self or _close_result != null: return
		if not assigned.ok:
			_fail(assigned.error.code, assigned.error.message)
			return
		assigned.data["game_id"] = _runtime.game_id()
		if not _room_data_record.is_empty(): assigned.data["room_data"] = _room_data_record.duplicate(true)
		_world_context = GameSessionContext.from_wire(assigned.data)
		if _world_context == null or _world_context.session_id != _runtime.game_session_id() or _world_context.shard_purpose not in ["WORLD", "ROOM_RUN"]:
			_fail("WORLD_CONTEXT_INVALID", "Invalid assigned World content")
			return
		if _world_context.shard_purpose == "ROOM_RUN":
			_world_entry_hook = Callable()
			_entry_hook = Callable()
			_world_state = null
			if _room_rules != null: _world_transfer_prepare = _room_rules.close_player
		var prepared: SessionResult = await _prepare_world()
		if prepared == null: return # The startup owner was retired while awaiting the hook.
		if not prepared.ok:
			_fail_result(prepared)
			return
	var room_channel := RoomChannel.ensure(self)
	if room_channel == null:
		_fail("ROOM_RPC_PATH_OCCUPIED", "The SDK room path is occupied")
		return
	if _room_rules != null:
		rooms = RoomService.new()
		add_child(rooms)
		if not rooms.setup(self, _room_rules):
			_fail("ROOM_RULE_INVALID", "Invalid room rules or an existing room owner")
			return
	chat = ChatService.new()
	add_child(chat)
	if not chat.setup(self):
		_fail("CHAT_RPC_PATH_OCCUPIED", "The SDK chat path is occupied")
		return
	var inactivity: Node = _dep("res://addons/gamewave_sdk/session/inactivity_channel.gd").call("ensure", self)
	if inactivity == null:
		_fail("INACTIVITY_RPC_PATH_OCCUPIED", "The SDK inactivity path is occupied")
		return
	_inactivity_service = _dep("res://addons/gamewave_sdk/session/inactivity_service.gd").new()
	add_child(_inactivity_service)
	_inactivity_service.setup(self, inactivity, _runtime._enforces_inactivity_timeout if _is_server_runtime(_runtime) else Callable())
	if _dep("res://addons/gamewave_sdk/preferences/preferences_channel.gd").call("ensure", self) == null:
		_fail("PREFERENCES_CONFIG_INVALID", "The SDK preferences path is occupied")
		return
	if _preferences_enabled:
		_preferences_service = _dep("res://addons/gamewave_sdk/preferences/preferences_service.gd").new()
		add_child(_preferences_service)
		if not _preferences_service.setup(self):
			_fail("PREFERENCES_CONFIG_INVALID", "Another preferences owner is active")
			return
	if InteractionChannel.ensure(self) == null:
		_fail("INTERACTION_CONFIG_INVALID", "The interaction RPC path is occupied")
		return
	if _interactions_enabled:
		interactions = InteractionService.new()
		add_child(interactions)
		if not interactions.setup(self):
			_fail("INTERACTION_CONFIG_INVALID", "Another interaction owner is active")
			return
	_presence = _dep("res://addons/gamewave_sdk/session/session_presence.gd").call("ensure", self)
	if _presence == null:
		_fail("SESSION_PRESENCE_PATH_OCCUPIED", "The SDK presence RPC path is occupied")
		return
	# ensure() may have scheduled root installation from a scene _ready().
	if not _presence.is_inside_tree():
		await _presence.tree_entered
	if _current != self:
		return
	# Installation awaited a frame; direct assemblies may have taken ownership.
	if not is_instance_valid(_runtime) or _runtime.call("is_transport_retired"):
		_fail("RUNTIME_TRANSPORT_RETIRED", "The runtime retired before session startup")
		return
	peer = multiplayer.multiplayer_peer
	if _dep(_MOVE_SYNC_PATH).call("instance") != null or (peer != null and not peer is OfflineMultiplayerPeer):
		_fail("SESSION_SERVER_ALREADY_ACTIVE", "An existing gameplay assembly owns the engine peer or MoveSync")
		return
	if _match_game != null:
		for method: String in ["configure_match", "current_match", "complete_match", "match_initialized", "mark_gameplay_ready"]:
			if not _runtime.has_method(method):
				_fail("SESSION_RUNTIME_CONTRACT_INVALID", "Match runtime is missing " + method)
				return
		for event: String in ["match_started", "match_finished", "match_changed"]:
			if not _runtime.has_signal(event):
				_fail("SESSION_RUNTIME_CONTRACT_INVALID", "Match runtime is missing " + event)
				return
		var configured: Variant = _runtime.call("configure_match")
		if not configured is SdkResult:
			_fail("SESSION_RUNTIME_CONTRACT_INVALID", "Match configuration must return SdkResult")
			return
		if not configured.ok:
			_fail(configured.error.code, configured.error.message)
			return
		_match_channel = _dep("res://addons/gamewave_sdk/match/match_channel.gd").call("ensure", self)
		if _match_channel == null:
			_fail("MATCH_RPC_PATH_OCCUPIED", "The SDK match path is occupied")
			return
		if not _match_channel.is_inside_tree(): await _match_channel.tree_entered
		if _current != self or not is_inside_tree(): return
		if _match_game._has_save_override() and not _runtime.has_method("bind_match_save"):
			_fail("MATCH_SAVE_BINDING_INVALID", "Custom game saves require the runtime save binding")
			return
		if _runtime.has_method("bind_match_save"):
			var bound: Variant = _runtime.call("bind_match_save", _save_game)
			if not bound is SdkResult or not bound.ok:
				_fail("MATCH_SAVE_BINDING_INVALID", "Runtime rejected the game persistence hook")
				return
		_match_channel.bind_runtime(_runtime)
		_runtime.connect("match_started", _on_match_started)
		_runtime.connect("match_finished", _on_match_finished)
		_runtime.connect("match_changed", _on_match_changed)
		_match_game.completed.connect(_on_game_completed)
	if _read_parameters:
		var reader: Node = _runtime.get("game_config")
		if _runtime.call("is_managed"):
			if not is_instance_valid(reader):
				_fail("GAME_PARAMETERS_CONFIG_INVALID", "The runtime has no parameter reader")
				return
			var read := await _start_parameters(reader)
			if _current != self or _close_result != null or not is_inside_tree(): return
			if not read.ok:
				_fail(read.error.code, read.error.message)
				return
	if _world_state != null:
		if not is_instance_valid(_world_state) or not _world_state.is_inside_tree() or _world_state.adapter == null:
			_fail("WORLD_STATE_CONFIG_INVALID", "World state needs a live component and business adapter")
			return
		if not is_instance_valid(_runtime) or _runtime.call("is_transport_retired") or not is_instance_valid(_world_state) or not _world_state.is_inside_tree():
			_fail("WORLD_STATE_RETIRED", "World persistence owner retired during startup")
			return
		var bound: SdkResult = _world_state._bind_server(self)
		if not bound.ok:
			_fail(bound.error.code, bound.error.message)
			return
	if _player_save_bound:
		if not _is_server_runtime(_runtime):
			_fail("PLAYER_SAVE_INVALID", "save_player requires the SDK World runtime")
			return
		if _runtime.is_managed():
			var owner: Node = _runtime._ensure_world_session()
			var bound: SdkDataResult = owner.configure_player_save(_save_departing_player, _prepare_rejoined_player, _activate_save_owner) if owner != null else SdkDataResult.failure("PLAYER_SAVE_INVALID", "save_player requires a World")
			if not bound.ok:
				_fail(bound.error.code, bound.error.message)
				return
		else:
			# Local direct development has no remote Visit or drain authority.
			_runtime.player_left.connect(_save_local_player)
	_runtime.connect("roster_changed", _runtime_roster_changed)
	# Optional for legacy/custom runtimes. Assigned Matches retain their own close
	# coordinator and delivery tail; only the managed World path uses this signal.
	if _is_server_runtime(_runtime):
		_runtime.connect("finishing", _runtime_finishing.bind(_runtime))
		_runtime.world_quiescing.connect(_world_quiescing)
		_runtime.world_control_unavailable.connect(_world_authority_lost.bind(_runtime))
		_runtime.bind_world_shared_save(_save_shared_world)
		_runtime._enable_world_shared_save_resume(_save_shared_world)
	if _runtime.has_signal("context_loaded"):
		_runtime.connect("context_loaded", _data_context_changed)
	_presence.bind_runtime(_runtime)
	var listeners: Array = []
	var transport_options: Dictionary = {}
	if _runtime.call("is_managed"):
		if _runtime.has_method("_host_proxy_hello"):
			var hello: RefCounted = await _runtime.call("_host_proxy_hello")
			if _current != self or _close_result != null: return
			if not hello.ok:
				_fail(hello.error.code, hello.error.message)
				return
		var config: RefCounted = _runtime.call("transport_listener_config")
		if not config.ok:
			_fail(config.error.code, config.error.message)
			return
		listeners = config.data.listeners
		if _is_server_runtime(_runtime) and _runtime.game_session_id().begins_with("world:"):
			transport_options["enet"] = {"_authorize_udp": _runtime._authorize_udp_resume}
		for listener: Dictionary in listeners:
			if listener.get("capability") == "webrtc":
				var capability: RefCounted = _runtime.call("server_signaling_capability")
				if not capability.ok:
					_fail(capability.error.code, capability.error.message)
					return
				# Keep the gameplay listener while the assigned runtime renews signaling.
				var assigned_world := _runtime.has_method("game_session_id") and str(_runtime.call("game_session_id")).begins_with("world:")
				if not capability.data.has("proxy_bearer") and (_match_game != null or assigned_world) and _runtime.has_method("refresh_server_signaling_capability"):
					capability.data["refresh_capability"] = _refresh_signaling_capability
				var signaling: RefCounted = _dep("res://addons/gamewave_sdk/transport/signaling/host_proxy_signaling_adapter.gd").new() if capability.data.has("proxy_bearer") else _dep("res://addons/gamewave_sdk/transport/signaling/runtime_signaling_adapter.gd").new()
				_signaling_adapter = signaling
				transport_options["webrtc"] = {"signaling_adapter": signaling,
					"signaling_options": capability.data,
					"ice_servers": capability.data.get("ice_servers", []),
					"public_candidate_mapping": capability.data.get("public_candidate_mapping", {})}
	else:
		if not OS.is_debug_build() or "--local-direct" not in OS.get_cmdline_user_args():
			_fail("MANAGED_RUNTIME_REQUIRED", "Local runtime requires explicit --local-direct in a debug build")
			return
		var port := _argument("port", 7654)
		var max_clients := _argument("max-clients", 128)
		if port < 1 or port > 65535 or max_clients < 1 or max_clients > 4095:
			_fail("LOCAL_SERVER_CONFIG_INVALID", "Local port or listener capacity is invalid")
			return
		var preview_room := _string_argument("preview-room", "")
		if not preview_room.is_empty():
			var preview: Node = _dep("res://addons/gamewave_sdk/session/local_preview.gd").new(preview_room)
			add_child(preview)
			listening.connect(preview.ready_event)
			closed.connect(preview.free.unbind(1), CONNECT_ONE_SHOT)
			_runtime.connect("player_joined", preview.player_event.bind("joined"))
			_runtime.connect("player_left", preview.player_event.bind("left"))
		listeners = [{"capability": "udp", "container_port": port}]
		transport_options["enet"] = {"bind_ip": "127.0.0.1", "max_clients": max_clients}
		if "--local-webrtc" in OS.get_cmdline_user_args():
			listeners.append({"capability": "webrtc", "container_port": _argument("rtc-port", 7655)})
			transport_options["webrtc"] = {
				"signaling_adapter": _dep("res://addons/gamewave_sdk/transport/signaling/flat_websocket_signaling_adapter.gd").new(),
				"signaling_options": {"signaling_url": _string_argument("signaling-url", "ws://127.0.0.1:8765"), "room_id": _string_argument("room", "match-demo")},
				"ice_servers": [],
			}

	if _is_server_runtime(_runtime):
		_runtime._game_join_gate = _join_gate
		_runtime._rooms_manage_seats = _room_rules != null
	_transport = _dep("res://addons/gamewave_sdk/transport/multi_transport_server.gd").new()
	_transport.peer_installed.connect(_peer_installed)
	_transport.transport_failed.connect(_transport_failed)
	_transport.transport_disconnected.connect(_transport_disconnected)
	var transport := _transport
	_owns_runtime = true
	_running = true
	set_process(true)
	add_child(transport)
	if _current != self or not _running or not is_instance_valid(transport) or transport.is_queued_for_deletion():
		return
	var error: Error = transport.start(listeners, self, {"attach_to_engine": true,
		"engine_host": get_tree().root, "transport_options": transport_options})
	if error != OK and _running:
		_fail("TRANSPORT_START_FAILED", error_string(error))


func _peer_installed(_peer: MultiplayerPeer) -> void:
	if not _running or _match_closing:
		return
	var move_sync := _dep(_MOVE_SYNC_PATH)
	if move_sync.call("instance") != null:
		_fail("SESSION_SYNC_ALREADY_ACTIVE", "Another owner already started MoveSync")
		return
	var sync_options := {"entity_scenes": _entity_scenes}
	if is_finite(_main_view_radius):
		sync_options["main_view_radius"] = _main_view_radius
		sync_options["main_view_margin"] = _main_view_margin
	if _runtime != null and _runtime.has_method("game_session_id"):
		sync_options["diagnostic_tags"] = {"session_id": _runtime.game_session_id()}
		var identity := context()
		if identity != null:
			sync_options["diagnostic_tags"].merge({"world_shard_id": identity.world_shard_id, "runtime_id": identity.runtime_id})
		if _is_server_runtime(_runtime):
			var binding: Variant = _runtime._world_binding_context()
			if binding != null and binding.is_complete(): sync_options["diagnostic_tags"]["release_id"] = binding.release_id
	if _lag_compensation != null: sync_options["lag_compensation"] = _lag_compensation
	_sync = move_sync.call("start", self, _player_scene, sync_options)
	if _sync == null:
		_fail("SESSION_SERVER_SYNC_FAILED", "MoveSync could not start")
		return
	_sync.transfer_diagnostic_context = _transfer_log_context
	if rooms != null: _sync.gameplay_gate = rooms.can_input
	_sync.tree_exiting.connect(_sync_exiting)
	_sync.character_added.connect(_bind_character)
	_sync.event_committed.connect(_on_simulation_event.bind(_sync))
	_sync.simulation_failed.connect(_on_simulation_failure.bind(_sync))
	_sync.entity_entered_view.connect(_on_entity_entered_view)
	_sync.entity_left_view.connect(_on_entity_left_view)
	# Set before the deferred runtime start, which already admits players.
	_sync.transfer_timeout_seconds = _transfer_timeout
	if _entry_hook.is_valid() or _world_entry_hook.is_valid():
		_checkpoints = _dep(_CHECKPOINTS_PATH).new()
		_checkpoints.name = "MapCheckpoints"
		add_child(_checkpoints)
		_checkpoints.setup(_runtime, _checkpoint_deadline)
		_sync.persistence = _checkpoints
		if _is_server_runtime(_runtime):
			_runtime._visit_writes_seal = _checkpoints.seal
			_runtime._world_checkpoint_promote = _promote_world_transfer_checkpoint
		_sync.entry_resolver = _resolve_entry


func _transfer_log_context() -> MapTransferDiagnosticContext:
	if not is_instance_valid(_runtime): return null
	# Decode the existing runtime boundary before passing identity to the observer.
	return MapTransferDiagnosticContext.from_wire(_runtime.get("context"))


## Open a game map: `content`, an instance of the map scene without a parent,
## becomes the content of /root/Maps/<map_name>, a SubViewport with its own 2D
## and 3D worlds, and is owned by the SDK from then on. The game may connect
## server rules (doors, triggers) to it before or after. Names match
## ^[a-z0-9_]{1,32}$; `main` is the SDK's default map. Opening adds physics
## bodies, so it must not run inside a physics callback such as body_entered;
## defer it to the next frame there.
##
## `options` may hold `view_radius`, a positive distance in world units, which
## enables area of interest for the map (session/README.md, "Area of interest"): each player then
## receives only the entities within that horizontal distance. Without it the
## radius is INF and every member sees every entity, as before. A finite radius
## requires a typed Vector2/Vector3 State.position, or `position` in the legacy
## character's _move_state().
## `view_radius` is the only option; an unknown option or a value other than a
## positive number or INF fails (`open_map(): unknown option`,
## `open_map(): view_radius must be a positive number or INF`).
func open_map(map_name: String, content: Node, options: Dictionary = {}) -> Error:
	var maps := _dep(_MAPS_PATH)
	if _current != self or _close_result != null or content == null or content.get_parent() != null or map_name == _MAIN_MAP \
			or not maps.call("valid_name", map_name) or not is_inside_tree():
		return ERR_INVALID_PARAMETER
	for key: Variant in options:
		if key != "view_radius":
			SdkLog.error("session", "[session_server] open_map(): unknown option \"%s\"" % str(key))
			return ERR_INVALID_PARAMETER
	var radius: Variant = options.get("view_radius", INF)
	if not _dep(_RELATION_PATH).call("valid_radius", radius):
		SdkLog.error("session", "[session_server] open_map(): view_radius must be a positive number or INF")
		return ERR_INVALID_PARAMETER
	if is_finite(float(radius)) and not maps.call("declares_position", _player_scene):
		SdkLog.error("session", "[session_server] open_map(): a finite view_radius needs a typed Vector2/Vector3 "
			+ "State.position or \"position\" in the character's _move_state()")
		return ERR_INVALID_PARAMETER
	var registry: Node = maps.call("ensure", self)
	if registry == null:
		return ERR_CANT_CREATE
	if registry.open(map_name, content, float(radius)) == null:
		return ERR_ALREADY_EXISTS
	return OK


## The area of interest of an open map (`main` included), or null when the map
## is not open. The same object is returned for the same name.
func map_aoi(map_name: String) -> MapAoi:
	var registry: Node = _dep(_MAPS_PATH).call("find", self)
	if registry == null or registry.host(map_name) == null:
		return null
	if not _aois.has(map_name):
		_aois[map_name] = MapAoi.new(map_name, self)
	return _aois[map_name]


func _bind_character(peer_id: int, node: Node) -> void:
	if is_instance_valid(interactions) and node is Node3D and not node.is_queued_for_deletion() and _is_server_runtime(_runtime):
		var generation: int = _sync.entity_generation(node)
		if generation > 0:
			var token: String = _runtime._take_admission_option(peer_id, "interactions")
			if not token.is_empty(): interactions._prime(peer_id, token, generation)
	if _is_script(node, _PLAYER_3D_PATH) and not node.is_queued_for_deletion():
		var verified := player_for_peer(peer_id)
		if verified != null and node.get("_player") == verified: return
		node.call("bind_player", verified)

func _refresh_signaling_capability(timeout_seconds: float) -> Dictionary:
	if _current != self or _close_result != null or not is_instance_valid(_runtime) or _runtime.call("is_transport_retired"):
		return SdkDataResult.failure("RUNTIME_TRANSPORT_RETIRED", "session owner retired").to_wire()
	var runtime := _runtime
	var result: SdkDataResult = await runtime.call("refresh_server_signaling_capability", timeout_seconds)
	if _current != self or _close_result != null or runtime != _runtime or not is_instance_valid(runtime) or runtime.call("is_transport_retired"):
		return SdkDataResult.failure("RUNTIME_TRANSPORT_RETIRED", "session owner retired during signaling renewal").to_wire()
	return result.to_wire()


func _on_entity_entered_view(map_name: String, observer: int, entity: int) -> void:
	var aoi: MapAoi = _aois.get(map_name)
	if aoi != null:
		aoi.entity_entered_view.emit(observer, entity)


func _on_entity_left_view(map_name: String, observer: int, entity: int) -> void:
	var aoi: MapAoi = _aois.get(map_name)
	if aoi != null:
		aoi.entity_left_view.emit(observer, entity)


## Close a game map. It is freed once no member and no transfer holds it; new
## transfers to it are rejected meanwhile. `main` cannot be closed.
func close_map(map_name: String) -> Error:
	if is_instance_valid(_sync) and bool(_sync.call(&"_facade_is_started")):
		return _sync.close_map(map_name)
	var registry: Node = _dep(_MAPS_PATH).call("find", self)
	if map_name == _MAIN_MAP or registry == null or registry.host(map_name) == null:
		return ERR_INVALID_PARAMETER
	registry.remove(map_name)
	return OK


## Move a player to `map_name` with `initial_state` (keys among the character's
## declared movement state). The operation is rejected synchronously, or
## completes with ok on arrival; otherwise its code is MAP_TRANSFER_FAILED_REENTERED
## or MAP_TRANSFER_DEPARTED, with details.reason (design section 11).
##
## A transfer to the current map is a teleport without interpolation. The player
## has no Character while changing maps, so `set_input` returns ERR_UNAVAILABLE
## in that window; the session stays READY.
##
## `initial_state` is validated when this is called and an invalid state rejects
## the request. Keys must be state properties declared by the character's
## `_move_state()` or `_move_data()`; unknown keys reject and missing keys take
## the character scene's default. Every component must be finite; `position`,
## `global_position` and `velocity` components stay within +-1e6, quaternions
## are normalised within 1e-3, bases and transforms have a non-zero determinant.
##
## Results (the code is `MAP_TRANSFER_<RESULT>`, `details.reason` where noted):
## [codeblock]
## REJECTED          not admitted, unknown or closing target map, invalid
##                   initial_state or record, already transferring, draining;
##                   nothing changes
## COMPLETED         target spawned and client ready (the operation is ok)
## FAILED_REENTERED  client cannot load the target (load_failed), or the target
##                   write is proven not committed (checkpoint_rejected); the
##                   re-entry completed
## DEPARTED          re-entry failed to load, timed out or disconnected, or its
##                   origin write did not commit; also no transfer_ready within
##                   transfer_timeout_seconds (default 30), or a disconnect
##                   during the transfer (an unresolved write continues to an
##                   outcome)
##                   checkpoint_fenced: revision conflict
##                   visit_closed: Visit not writable
##                   checkpoint_unconfirmed: write unknown at the deadline; the
##                   Visit is blocked and an alert is raised
## [/codeblock]
## Entry claims that do not commit refuse the admission instead of producing an
## operation result.
func transfer(peer_id: int, map_name: String, initial_state: Dictionary = {}) -> SessionOperation:
	var operation := SessionOperation.create("map-transfer")
	if not _running or not is_instance_valid(_sync) or not bool(_sync.call(&"_facade_is_started")):
		_reject_transfer(operation, "not_admitted")
		return operation
	var reason: String = _sync.transfer(peer_id, map_name, initial_state,
		func(code: String, detail: String) -> void:
			if code == "COMPLETED":
				operation.complete(Result.success({"map": map_name}))
			else:
				operation.complete(Result.failure("MAP_TRANSFER_" + code, detail, false, {"reason": detail})))
	if not reason.is_empty():
		_reject_transfer(operation, reason)
	else:
		operation.accepted = true
	return operation


func _reject_transfer(operation: SessionOperation, reason: String) -> void:
	operation.immediate_error = Result.failure("MAP_TRANSFER_REJECTED", reason, false, {"reason": reason})
	operation.accepted = false
	operation.complete(operation.immediate_error)

## Travel to a published map. Maps assigned to this shard use local transfer;
## other maps use the existing authenticated World handoff and a new connection.
## The World entry hook chooses the destination spawn from entry_context.map_id.
## Call it from a server-side portal only, and check the player's position
## first. It returns a [SessionOperation] like [method transfer]. A player inside
## a room run cannot travel and is rejected with WORLD_MAP_ROUTING_REQUIRED.
## Requires a release that sets `world.routing="map"` and
## `world.supports_transfer=true`; a client needs `"world_transfer": true`.
func travel(player: GamePlayer, map_id: String) -> SessionOperation:
	var operation := SessionOperation.create("map-travel")
	if player == null or not _player_data_current(player) or player.entry_context == null or player.entry_context.world_instance_id.is_empty() or player.entry_context.assigned_maps.is_empty() or (rooms != null and not rooms.run_id_for(player).is_empty()):
		operation.reject("WORLD_MAP_ROUTING_REQUIRED", "Map travel requires a current routed World player")
		return operation
	if map_id in player.entry_context.assigned_maps:
		return transfer(player.connection_id, map_id)
	var target := WorldEntryTarget.new()
	target.source_map_id = map_of(player)
	target.target_map_id = map_id
	return teleport_players([player], target)

## Cross-World transfer. Single-player v1 uses an array so later group support
## does not change the call signature. Existing transfer() stays map-local.
##
## Exactly one player per call; a larger array is rejected with
## WORLD_TRANSFER_GROUP_UNSUPPORTED. The server must be started with
## `world_entry`, `world_transfer_prepare` and `world_transfer_task_scope`, and
## the release manifest sets `world.supports_transfer=true`. Resolve the player
## with [method player_for_peer] and check the entrance rules before calling.
## `target == null`, or a target with an empty `world_shard_id`, selects or
## creates a public target World; a nonempty ID selects an existing authorized
## World, and a full target does not silently create another. A group or a
## source that is not a current admitted player is rejected before any freeze.
## `prepare_callback` overrides the `world_transfer_prepare` hook for this call.
## The SDK owns old Visit retirement, write confirmation, grant, connection
## replacement and arrival. A failed target stays isolated until the old tasks
## and write outcomes are conclusively retired; an unknown write is never
## treated as success. The whole transfer has a 180-second local budget and the
## close callback gets at most 30 seconds ([method WorldTransferCloseContext.remaining_ms]).
## A consumed transfer Visit may update only its reserved
## `world.gamewave.map_checkpoint` Storage store during PREPARING.
func teleport_players(players: Array[GamePlayer], target: WorldEntryTarget = null, prepare_callback: Callable = Callable()) -> SessionOperation:
	var operation := SessionOperation.create("world-transfer")
	if players.size() != 1:
		operation.reject("WORLD_TRANSFER_GROUP_UNSUPPORTED", "World transfer v1 accepts exactly one player")
		return operation
	var player := players[0]
	if player == null or not _player_data_current(player) or not player.online or _world_transfer_task_scope.is_empty() or not _is_server_runtime(_runtime):
		operation.reject("WORLD_TRANSFER_SOURCE_INVALID", "A current admitted player and transfer-enabled World assembly are required")
		return operation
	var peer_id := 0
	for member: PlatformPlayer in _runtime.joined_players():
		if member.user_id == player.id and _runtime.world_visit_id(member.peer_id) == player._incarnation:
			peer_id = member.peer_id
			break
	if peer_id <= 1 or not _runtime.is_peer_admitted(peer_id) or _runtime._world_transfer == null:
		operation.reject("WORLD_TRANSFER_SOURCE_INVALID", "Player no longer owns this admitted Visit")
		return operation
	var immutable_target := target.copy() if target != null else null
	var prepare := func(context: WorldTransferCloseContext) -> WorldTransferRetirement:
		return await _prepare_world_transfer(player, peer_id, prepare_callback if prepare_callback.is_valid() else _world_transfer_prepare, context)
	var complete := func(reply: SdkDataResult) -> void:
		operation.complete(Result.success(reply.data) if reply.ok else Result.failure(reply.error.code, reply.error.message, reply.error.retryable, reply.error.details))
	var started: SdkResult = _runtime._world_transfer.start(peer_id, immutable_target, prepare, complete)
	if not started.ok:
		operation.reject(started.error.code, started.error.message, started.error.retryable)
	else:
		operation.accepted = true
	return operation

func _capture_return_close(player: GamePlayer) -> PlayerCloseJob:
	var job := PlayerCloseJob.new()
	job.player = player
	var peer := player.connection_id
	if player.entry_context != null and _checkpoints != null and is_instance_valid(_sync) and _sync.of(peer) != null:
		_capture_close_checkpoint(job, peer)
	return job

func _capture_close_checkpoint(job: PlayerCloseJob, peer: int) -> void:
	# A close hook may outlive this connection. Freeze the Visit and its
	# Storage key together with the Character, before publishing player_closing.
	job.checkpoint_owner = _checkpoints._capture_owner(peer)
	job.checkpoint_owner.return_visit = true
	job.map_name = _sync.member_map(peer)
	job.map_state = _sync.checkpoint_state(_sync.movement_state(peer)).duplicate(true)

func _adopt_room_transfer(player: GamePlayer, snapshot: WorldTransferSnapshot, elapsed_ms := 0, return_job: PlayerCloseJob = null) -> SessionOperation:
	var operation := SessionOperation.create("room-transfer")
	if player == null or not _player_data_current(player) or not _is_server_runtime(_runtime) or _runtime._world_transfer == null:
		operation.reject("ROOM_RUN_PLAYER_CHANGED", "The verified player is no longer current")
		return operation
	var peer := player.connection_id
	var prepare := func(context: WorldTransferCloseContext) -> WorldTransferRetirement:
		return await _prepare_world_transfer(player, peer, _world_transfer_prepare, context, return_job)
	var complete := func(result: SdkDataResult) -> void:
		operation.complete(Result.success(result.data) if result.ok else Result.failure(result.error.code, result.error.message))
	var accepted: SdkResult
	if return_job != null and _runtime.world_visit_id(peer) != snapshot.source.visit_id:
		if return_job.player != player or player._incarnation != snapshot.source.visit_id:
			operation.reject("ROOM_RUN_PLAYER_CHANGED", "The original return Visit changed")
			return operation
		accepted = _runtime._world_transfer._adopt_source(peer, snapshot, prepare, complete, elapsed_ms, true)
	else:
		accepted = _runtime._world_transfer.adopt(peer, snapshot, prepare, complete, elapsed_ms)
	if accepted.ok: operation.accepted = true
	else: operation.reject(accepted.error.code, accepted.error.message)
	return operation

func _prepare_world_transfer(player: GamePlayer, peer_id: int, callback: Callable, context: WorldTransferCloseContext, return_job: PlayerCloseJob = null) -> WorldTransferRetirement:
	var result := WorldTransferRetirement.new()
	var runtime: Node = _runtime if _is_server_runtime(_runtime) else null
	var visit_id := player._incarnation
	SdkLog.event(SdkLog.Level.INFO, "world", {"event": "world_player_exit", "stage": "transfer_prepare_started",
		"visit_id": visit_id, "transfer_id": context.transfer_id, "monotonic_us": Time.get_ticks_usec()})
	if runtime == null or not _player_data_current(player) or not runtime._world_runtime_authorized():
		result._failure_reason = "player_not_current"
		return result
	# The peer freeze can disappear on disconnect. Only the first close for
	# this Visit may set its deadline, emit player_closing and queue the hook.
	if _player_close_jobs.has(visit_id):
		result._failure_reason = "close_job_exists"
		return result
	# Resolve the seat while its connection is still admitted. Freezing below
	# intentionally makes player_for_peer unavailable to ordinary gameplay.
	var origin: MapEntry = rooms._dedicated_origin(player) if rooms != null else null
	var arrival_cleanup: bool = runtime._world_session != null and runtime._world_session._pending_transfer_arrival(visit_id, context.transfer_id)
	if not runtime.freeze_world_player(peer_id, visit_id):
		result._failure_reason = runtime._world_session._freeze_rejection_state(visit_id) if runtime._world_session != null else "session_absent"
		return result
	player._write_deadline = context._deadline_ticks_ms
	player._retirement_started = true
	if _checkpoints != null: _checkpoints.begin_transfer_close(visit_id)
	if is_instance_valid(_world_state): _world_state._limit_transfer_player(visit_id, context._deadline_ticks_ms)
	var job := return_job if return_job != null else PlayerCloseJob.new()
	job.player = player
	job.context = context.copy()
	job.callback = callback
	job.arrival_cleanup = arrival_cleanup
	# MoveSync can spawn a Character before activation. A failed arrival
	# must seal its writes without publishing that Character as a source.
	if not arrival_cleanup and runtime.world_visit_id(peer_id) == visit_id and player.entry_context != null \
			and _checkpoints != null and is_instance_valid(_sync) and _sync.of(peer_id) != null:
		_capture_close_checkpoint(job, peer_id)
		if origin != null:
			job.map_name = origin.map_name
			job.map_state = _sync.checkpoint_state(origin.state).duplicate(true)
	_player_close_jobs[visit_id] = job
	player_closing.emit(player, context.copy())
	_run_player_close.call_deferred(job)
	while job.result == null and _player_close_current(job):
		await get_tree().process_frame
	# The deadline is immutable and belongs to this one player. Shared services
	# remain open for everyone else; queued/late writes observe the local guard.
	player._write_deadline = Time.get_ticks_msec()
	_resolve_player_writes(player)
	while _player_slots_busy(player) and _player_close_current(job):
		await get_tree().process_frame
	var sealed: SdkDataResult = runtime._world_visit_writes_confirmed(visit_id)
	result.writes = player._retirement_writes()
	if _checkpoints != null: result.writes.append_array(_checkpoints.transfer_writes(visit_id))
	var slots_busy := _player_slots_busy(player)
	# A heartbeat may have closed the source after the save completed, while
	# this coordinator was still waiting for its next process frame.
	var current := _player_close_authorized(job)
	var expired := context.remaining_ms() <= 0
	result.confirmed = job.result != null and job.result.ok and sealed.ok and not slots_busy and current and not expired
	if not result.confirmed:
		if not current: result._failure_reason = "player_not_current"
		elif expired: result._failure_reason = "deadline_elapsed"
		elif job.result == null: result._failure_reason = "close_job_incomplete"
		elif not job.result.ok: result._failure_reason = "close_job_failed"
		elif not sealed.ok: result._failure_reason = "writes_unconfirmed"
		else: result._failure_reason = "write_in_progress"
	for write: WorldTransferWrite in result.writes:
		if write.outcome == "unknown":
			result.confirmed = false
			result._failure_reason = "write_unknown"
	job.retired = true
	job.context._cancelled = true
	player._retire_data()
	if is_instance_valid(_world_state): _world_state._seal_transfer_player(visit_id)
	if not runtime.retire_world_player(peer_id, visit_id):
		result.confirmed = false
		if result._failure_reason.is_empty(): result._failure_reason = "retire_rejected"
	else:
		# Local retirement itself marks the Visit CLOSED. Preserve authority
		# separately from the write seal, which can settle on a later poll.
		job.retirement_authorized = current
		if result.confirmed: result.checkpoint_protocol = context.checkpoint_protocol
	return result

func _player_close_current(job: PlayerCloseJob) -> bool:
	return not job.retired and not job.context.is_cancelled() and _player_close_authorized(job)

func _player_close_authorized(job: PlayerCloseJob) -> bool:
	if not _player_data_current(job.player) or not _runtime._world_runtime_authorized():
		return false
	if job.arrival_cleanup: return true
	# A source needs a writable Visit even without a Character or map.
	return _runtime.world_visit_state(job.player._incarnation) in ["ACTIVE", "CLOSING"] \
		and (job.checkpoint_owner == null or job.checkpoint_owner.visit == job.player._incarnation)

func _run_player_close(job: PlayerCloseJob) -> void:
	# player_closing can stop the server before this deferred callback runs.
	if not _player_close_current(job): return
	var reply: Variant = await job.callback.call(job.player, job.context.copy()) if job.callback.is_valid() else SdkResult.new()
	job.cleanup_result = reply.copy() if reply is SdkResult else SdkResult.new(502, SdkError.new("WORLD_TRANSFER_PREPARE_RESULT_INVALID", "Player close callback must return SdkResult"))
	if job.result != null or not _player_close_current(job): return
	if job.cleanup_result.ok and not job.map_name.is_empty():
		# A map receipt cannot stand in for the player save while it is pending.
		job.checkpoint_owner.current = _player_close_current.bind(job)
		job.checkpoint_owner.has_guard = true
		var map_result: SdkDataResult = await _checkpoints._save_captured(job.checkpoint_owner, job.map_name, job.map_state, _sync.state_types())
		job.checkpoint_owner.current = Callable()
		if not _player_close_current(job): return
		if not map_result.ok:
			job.result = map_result.copy()
			return
	if job.cleanup_result.ok and _is_server_runtime(_runtime) and _runtime._world_session != null:
		job.save_result = await _runtime._world_session.transfer_save(job.player._incarnation, _player_close_current.bind(job))
		if not _player_close_current(job): return
		if not job.save_result.ok:
			job.result = job.save_result.copy()
			return
	job.result = job.cleanup_result.copy()

func _resolve_player_writes(player: GamePlayer) -> void:
	var prefix := JSON.stringify([player._identity, player._generation, player._incarnation]).trim_suffix("]") + ","
	for key: String in _player_slots:
		var slot := _player_slots[key]
		if key.begins_with(prefix) and not slot.busy and slot.pending != null:
			slot.busy = true
			_confirm_player_slot.call_deferred(player, slot)

static func _confirm_player_slot(player: GamePlayer, slot: GamePlayer.WriteSlot) -> void:
	await player._confirm(slot)
	slot.busy = false
	if player._retired:
		player._prune_slot(slot)

func _world_transfer_quiescence(visit_id: String) -> WorldTransferRetirement:
	var result := WorldTransferRetirement.new()
	var job: PlayerCloseJob = _player_close_jobs.get(visit_id)
	if job == null or not job.retired or not job.retirement_authorized: return result
	if job.player._generation != _data_generation or not _is_server_runtime(_runtime) or not _runtime._world_runtime_authorized(): return result
	_resolve_player_writes(job.player)
	var sealed: SdkDataResult = _runtime._world_visit_writes_confirmed(visit_id)
	result.writes = job.player._retirement_writes()
	if _checkpoints != null:
		result.writes.append_array(_checkpoints.transfer_writes(visit_id))
		_checkpoints.confirm_transfer_writes(visit_id)
	result.confirmed = job.cleanup_result != null and job.cleanup_result.ok and sealed.ok and not _player_slots_busy(job.player)
	# A completed close hook alone cannot confirm the subsequent player save.
	if job.save_result == null or not job.save_result.ok: result.confirmed = false
	if _runtime._world_session != null and not _runtime._world_session.preparation_quiesced(visit_id): result.confirmed = false
	for write: WorldTransferWrite in result.writes:
		if write.outcome == "unknown": result.confirmed = false
	if result.confirmed:
		result.checkpoint_protocol = job.context.checkpoint_protocol
	return result


func _promote_world_transfer_checkpoint(peer_id: int, visit_id: String, transfer_id: String) -> SdkDataResult:
	if _checkpoints == null or not is_instance_valid(_runtime) or _runtime.world_visit_id(peer_id) != visit_id:
		return SdkDataResult.failure("MAP_CHECKPOINT_PROMOTE_RETIRED", "Checkpoint promotion no longer owns this Visit")
	var outcome: String = await _checkpoints.promote_pending(peer_id, transfer_id, _sync.state_types())
	return SdkDataResult.success() if outcome == "COMMITTED" else SdkDataResult.failure("MAP_CHECKPOINT_PROMOTE_FAILED", outcome)

func _world_transfer_retire_incoming(visit_id: String, context: WorldTransferCloseContext) -> WorldTransferRetirement:
	var result := WorldTransferRetirement.new()
	# Cleanup queries the original job through _world_transfer_quiescence.
	# Do not recreate a disconnected player's handle over a newer Visit.
	if not _is_server_runtime(_runtime) or _player_close_jobs.has(visit_id): return result
	var identity: PlatformPlayer = _runtime.world_visit_identity(visit_id)
	if identity == null: return result
	var player := _world_player(identity, visit_id)
	return await _prepare_world_transfer(player, identity.peer_id, _world_transfer_prepare, context)

# Bind before preparation can start account-key writes. A delayed close
# must never be able to replace the handle of a newer, already closed Visit.
func _prepare_rejoined_player(account: String, visit_id: String) -> void:
	var previous: GamePlayer = _players.get(account)
	if previous == null or previous._incarnation == visit_id or previous._incarnation.is_empty(): return
	if not _running or _current != self or _close_result != null or not is_instance_valid(_runtime) or not _runtime._world_runtime_authorized():
		return
	if _runtime.world_visit_identity(previous._incarnation) != null or _runtime._admitted_peer_id(account) > 1:
		return
	var identity: PlatformPlayer = _runtime.world_visit_identity(visit_id)
	if identity != null and identity.user_id == account and _runtime.world_visit_id(identity.peer_id) == visit_id:
		_world_player(identity, visit_id)

# ACTIVE ends the preparation deadline before player_joined can run game
# code or disconnect the peer. Never extend a departure or transfer close.
func _activate_save_owner(account: String, visit_id: String) -> void:
	var player: GamePlayer = _players.get(account)
	if player != null and player._incarnation == visit_id and not player._retired \
			and not player._departure_save_started and not player._retirement_started:
		player._write_deadline = 0

func _world_player(identity: PlatformPlayer, visit_id: String) -> GamePlayer:
	if _players.has(identity.user_id) and _players[identity.user_id]._incarnation == visit_id:
		var existing: GamePlayer = _players[identity.user_id]
		existing._client_platform = identity.client_platform
		existing._is_bot = identity.is_bot
		return existing
	var player := GamePlayer.new()
	player._host = weakref(self)
	player._runtime = weakref(_runtime)
	player._generation = _data_generation
	player._identity = "session"
	player._account = identity.user_id
	player._name = identity.display_name
	player._client_platform = identity.client_platform
	player._is_bot = identity.is_bot
	player._incarnation = visit_id
	player._connection_id = identity.peer_id
	player._entry_context = _runtime._entry_context_for_visit(visit_id)
	# Admission can precede this lazy handle; no later roster event is promised.
	# A retained arrival receipt bounds preparation, not the admitted game.
	if not _runtime.is_peer_admitted(identity.peer_id) or _runtime.world_visit_id(identity.peer_id) != visit_id:
		player._write_deadline = _runtime.world_transfer_deadline(visit_id)
	return _remember_player(player)

# A frame signal on the tree outlives a freed server. Relay it only while a
# save waits, sharing one connection across all departing players this frame.
func _next_player_save_tick() -> Signal:
	var tree := get_tree()
	if not tree.process_frame.is_connected(_wake_player_saves):
		tree.process_frame.connect(_wake_player_saves, CONNECT_ONE_SHOT)
	return _player_save_tick

func _wake_player_saves() -> void:
	_player_save_tick.emit()

func _save_departing_player(identity: PlatformPlayer, visit_id: String) -> SdkDataResult:
	var started := Time.get_ticks_msec()
	var completion := PlayerSaveCompletion.new()
	var result := await _attempt_player_save(identity, visit_id, completion)
	if not result.ok:
		var player := completion.player
		# Context retirement invalidates the registry before save waiters resume.
		var counts_available := player != null and completion.generation == _data_generation
		var record := {"event": "world_player_exit", "stage": "player_save_failed",
			"visit_id": visit_id, "code": result.error.code, "elapsed_ms": Time.get_ticks_msec() - started,
			"counts_available": counts_available}
		# Validation can reject a stale Visit while a new Player owns the account.
		# Only inspect the captured handle, never look up its replacement.
		if counts_available:
			var active := 0
			var queued := 0
			var pending := 0
			for slot: GamePlayer.WriteSlot in _departure_slots(player):
				active += int(slot.busy)
				queued += slot.queued
				pending += int(slot.pending != null)
			record.merge({"busy": active, "queued": queued, "pending": pending, "observed": player._observed_writes.size(),
				"write_error": player._departure_write_error.code if player._departure_write_error != null else ""})
		SdkLog.event(SdkLog.Level.WARN, "world", record)
	return result

func _attempt_player_save(identity: PlatformPlayer, visit_id: String, completion: PlayerSaveCompletion) -> SdkDataResult:
	if identity == null or identity.user_id.is_empty():
		return SdkDataResult.failure("PLAYER_SAVE_INVALID", "A verified player is required")
	if _close_result != null or not _running or _current != self or not is_instance_valid(_runtime) or _runtime.is_transport_retired():
		return SdkDataResult.failure("PLAYER_DATA_RETIRED", "Player save owner retired")
	if not _runtime.is_managed() and _runtime._admitted_peer_id(identity.user_id) > 1:
		return SdkDataResult.failure("PLAYER_DATA_RETIRED", "A newer local connection owns this account")
	var player: GamePlayer = _players.get(identity.user_id)
	if player != null and (player._incarnation != visit_id or player._connection_id != identity.peer_id or not _player_data_current(player)):
		return SdkDataResult.failure("PLAYER_DATA_RETIRED", "Player save belongs to an earlier connection")
	if player == null: player = _world_player(identity, visit_id)
	if not _player_data_current(player):
		return SdkDataResult.failure("PLAYER_DATA_RETIRED", "The save owner is retired")
	player._departure_save_started = true
	completion.player = player
	completion.runtime = _runtime
	completion.generation = _data_generation
	var started := Time.get_ticks_msec()
	completion.deadline_msec = started + _PLAYER_SAVE_BUDGET_MS
	if player._write_deadline > 0:
		completion.deadline_msec = mini(completion.deadline_msec, player._write_deadline)
	player._write_deadline = completion.deadline_msec
	# Capture before game code can yield and miss a failed or cancelled update.
	if is_instance_valid(_world_state):
		completion.world_write = _world_state._join_world_write(visit_id, player._account, completion.deadline_msec)
	_run_world_player_save(self, completion)
	while not completion.done and _player_save_current(completion) and Time.get_ticks_msec() < completion.deadline_msec:
		await _next_player_save_tick()
	var result := await _finish_player_save(completion)
	# Seal only the captured handle, including on timeout or owner replacement.
	player._write_deadline = Time.get_ticks_msec()
	return result

# Snapshot once after admission closes. Slot keys include the account even for
# local sessions, and a read preceding the first operation ID already owns a slot.
func _departure_slots(player: GamePlayer, first_only := false) -> Array[GamePlayer.WriteSlot]:
	var slots: Array[GamePlayer.WriteSlot] = []
	var prefix := JSON.stringify([player._identity, player._generation, player._incarnation]).trim_suffix("]") + ","
	var suffix := JSON.stringify(player._account) + "]"
	for key: String in _player_slots:
		if not key.begins_with(prefix) or not key.ends_with(suffix): continue
		var slot := _player_slots[key]
		if slot.busy or slot.queued > 0 or slot.pending != null:
			slots.append(slot)
			if first_only: break
	return slots

func _has_raw_player_update(player: GamePlayer) -> bool:
	for kind: String in player._write_observers:
		var service := player._write_observers[kind]
		if is_instance_valid(service) and service.has_method("_has_raw_update") \
				and service._has_raw_update("user_" + player._account, player._world_store_key if kind == "store" else Callable()):
			return true
	return false

# A transfer retains settled receipts for its journal. Only outstanding
# observations can block the wait, and a read may have no attempt ID yet.
func _can_wait_for_checkpoint(player: GamePlayer, join: RefCounted) -> bool:
	if player._departure_write_error != null or _has_raw_player_update(player): return false
	if not is_instance_valid(_world_state): return false
	var seen := false
	for write: GamePlayer.ObservedWrite in player._observed_writes.values():
		if write.outcome != "unknown": continue
		if seen or write.kind != "store" or not _world_state._owns_world_write(join, write.name, write.operation_id, write.attempt_id):
			return false
		seen = true
	return true

func _finish_player_save(completion: PlayerSaveCompletion) -> SdkDataResult:
	var player := completion.player
	var join := completion.world_write
	if completion.done and completion.result.ok:
		for slot: GamePlayer.WriteSlot in _departure_slots(player):
			var resolving := false
			while _player_save_current(completion) and Time.get_ticks_msec() < completion.deadline_msec:
				if not slot.busy and slot.queued == 0:
					if slot.pending == null: break
					if resolving:
						return SdkDataResult.failure("PLAYER_SAVE_UNCONFIRMED", "Original player write remains unknown")
					# The resolver may outlive this save. Never await it past our
					# deadline or submit another game transform to recover a receipt.
					resolving = true
					slot.busy = true
					_confirm_player_slot(player, slot)
					continue
				await _next_player_save_tick()
			if not _player_save_current(completion) or Time.get_ticks_msec() >= completion.deadline_msec: break
		if join != null and not join.done and _player_save_current(completion) and _can_wait_for_checkpoint(player, join):
			while not join.done and _player_save_current(completion) and Time.get_ticks_msec() < completion.deadline_msec:
				if not is_instance_valid(_world_state) or not _world_state._world_write_current(join): break
				await _next_player_save_tick()
	if not _player_save_current(completion):
		return SdkDataResult.failure("PLAYER_DATA_RETIRED", "The save owner retired before confirmation")
	if not completion.done or Time.get_ticks_msec() >= completion.deadline_msec:
		return SdkDataResult.failure("OUTCOME_UNKNOWN", "Player save exceeded its close budget")
	if completion.result.ok:
		if player._departure_write_error != null:
			return SdkDataResult.failure("PLAYER_SAVE_UNCONFIRMED", "An accepted player update failed")
		# Raw Store observations have no player resolver. They cannot be
		# acknowledged by an unrelated slot's successful receipt.
		if completion.runtime.is_managed() and _has_raw_player_update(player):
			return SdkDataResult.failure("PLAYER_SAVE_UNCONFIRMED", "Player save still has an unfinished update")
		if join != null and (not join.confirmed or not is_instance_valid(_world_state) or not _world_state._world_write_current(join)):
			return SdkDataResult.failure("PLAYER_SAVE_UNCONFIRMED", "World player write was not confirmed")
		for write: GamePlayer.ObservedWrite in player._observed_writes.values():
			if write.outcome == "unknown":
				return SdkDataResult.failure("PLAYER_SAVE_UNCONFIRMED", "Player save still has unknown writes")
	return SdkDataResult.new({}, completion.result.status_code, completion.result.error)

func _player_save_current(completion: PlayerSaveCompletion) -> bool:
	return _running and _current == self and _close_result == null and completion.runtime == _runtime and is_instance_valid(_runtime) and completion.generation == _data_generation and _players.get(completion.player.id) == completion.player and _player_data_current(completion.player)

static func _run_world_player_save(owner: SessionServer, completion: PlayerSaveCompletion) -> void:
	var callback := owner._player_save
	var result: Variant = await callback.call(completion.player) if callback.is_valid() else SdkResult.new(409, SdkError.new("PLAYER_SAVE_INVALID", "The player save callback owner was freed"))
	if not is_instance_valid(owner) or not owner._player_save_current(completion) or Time.get_ticks_msec() >= completion.deadline_msec: return
	completion.player._departure_sealed = true
	completion.result = result.copy() if result is SdkResult else SdkResult.new(502, SdkError.new("PLAYER_SAVE_RESULT_INVALID", "save_player must return SdkResult"))
	if not completion.result.ok: completion.player._write_deadline = Time.get_ticks_msec()
	completion.done = true

func _save_local_player(identity: PlatformPlayer) -> void:
	if _close_result != null or not _running or _current != self: return
	var player: GamePlayer = _players.get(identity.user_id)
	# Local account handles may span several admitted sockets. Only the last
	# socket leaving starts final saving; keep the remaining socket writable.
	var remaining: int = _runtime._admitted_peer_id(identity.user_id)
	if remaining > 1:
		if player != null: player._connection_id = remaining
		return
	if player != null and player._departure_save_started: return
	if player != null:
		# Commit the old view before game signals/callbacks can readmit. A later
		# roster publication must not make this save owner look newly online.
		player._departure_save_started = true
		player._set_online(false)
	var result := await _save_departing_player(identity, player._incarnation if player != null else "")
	if not result.ok:
		SdkLog.warn("session", "Local player save was not confirmed: " + result.error.code)

func _player_slots_busy(player: GamePlayer) -> bool:
	return not _departure_slots(player, true).is_empty()


static func _room_return_entry(context: WorldEntryContext, saved: MapEntry) -> bool:
	return context != null and context.kind == "transfer" and saved != null \
		and _dep("res://addons/gamewave_sdk/rooms/room_wire.gd").call("identifier", context.data.get("room_run_return"))

# Entry with map persistence: reconcile, run game admission, select placement,
# validate, and claim the record before spawning the Character.
func _resolve_entry(peer_id: int) -> Dictionary:
	var entry_probe := _dep(_ENTRY_PROBE_PATH)
	var diagnostic: RefCounted = entry_probe.new("world_map_entry", {"peer_id": peer_id})
	if _is_server_runtime(_runtime):
		var observed: WorldEntryContext = _runtime.world_entry_context(peer_id)
		diagnostic.bind({"game_session_id": _runtime.game_session_id(), "visit_id": _runtime.world_visit_id(peer_id),
			"transfer_id": observed.transfer_id if observed != null else ""})
	var types: Dictionary = _sync.state_types() if is_instance_valid(_sync) else {}
	# Retain this owner across both Storage and optional control-plane awaits.
	var pending_room_return := false
	var checkpoint_owner: RefCounted = _checkpoints._capture_owner(peer_id)
	diagnostic.mark("checkpoint_read_started")
	var read: Dictionary = await _checkpoints.read(peer_id, types, diagnostic)
	diagnostic.mark("checkpoint_read_returned")
	if not _checkpoints._owner_current(checkpoint_owner) or not bool(read.get("ok", false)):
		diagnostic.finish("checkpoint_rejected")
		return {"refuse": "checkpoint_rejected"}
	var record: Variant = read.get("record")
	var sidecar: Variant = read.get("sidecar")
	var entry_context: WorldEntryContext = _runtime.world_entry_context(peer_id) if _is_server_runtime(_runtime) else null
	var decision: Dictionary = _checkpoints._reconcile(record, sidecar, entry_context)
	if entry_context != null and entry_context.checkpoint_handoff != null \
			and entry_context.checkpoint_handoff.action == CheckpointHandoff.ACTION_DISCARD:
		_checkpoints.defer_discard(peer_id, entry_context.checkpoint_handoff.transfer_id)
	# Entry only carries the latest transfer hint. An older durable sidecar
	# requires its own current-Visit proof; PREPARE/PROMOTE remain authoritative.
	if decision.action != "reject" and entry_context != null and entry_context.checkpoint_protocol == 3 \
			and entry_context.checkpoint_handoff != null \
			and entry_context.checkpoint_handoff.action in [CheckpointHandoff.ACTION_NONE, CheckpointHandoff.ACTION_DISCARD] \
			and sidecar != null and sidecar.status == "PENDING" \
			and sidecar.transfer_id != entry_context.checkpoint_handoff.transfer_id:
		var historical_id: String = sidecar.transfer_id
		var authorized: bool = await _runtime._checkpoint_history_discard_authorized(peer_id, historical_id)
		if not _checkpoints._owner_current(checkpoint_owner):
			diagnostic.finish("entry_identity_retired")
			return {"refuse": "entry_identity_retired"}
		if authorized:
			_checkpoints.defer_discard(peer_id, historical_id)
	var pending_prepared := false
	if decision.action == "reject":
		diagnostic.finish("checkpoint_route_rejected")
		return {"refuse": "checkpoint_route_rejected"}
	if decision.action == "promote_pending":
		var promoted_id: String = sidecar.transfer_id
		diagnostic.mark("checkpoint_promotion_started")
		var outcome: String = await _checkpoints.promote_pending(peer_id, promoted_id)
		diagnostic.mark("checkpoint_promotion_returned", {"result": outcome})
		if outcome != "COMMITTED":
			diagnostic.finish("checkpoint_promote_failed")
			return {"refuse": "checkpoint_promote_failed"}
		record = _checkpoints._decode(_checkpoints._sidecar_candidate(sidecar), types)
	elif decision.action == "use_pending":
		pending_prepared = true
	var saved_map: String = record.map_name if record != null else ""
	var saved_state: Dictionary = record.state if record != null else {}
	var saved_epoch: int = int(record.transfer_epoch) if record != null else 0
	if pending_prepared:
		var pending_record: Variant = _checkpoints._decode(_checkpoints._sidecar_candidate(sidecar), types)
		if pending_record == null:
			diagnostic.finish("checkpoint_pending_invalid")
			return {"refuse": "checkpoint_pending_invalid"}
		saved_map = pending_record.map_name
		saved_state = pending_record.state
		saved_epoch = pending_record.transfer_epoch
	var saved: MapEntry = MapEntry.new(saved_map, saved_state) if record != null else null
	var chosen: Variant
	if _world_entry_hook.is_valid() and _is_server_runtime(_runtime):
		var identity: PlatformPlayer = _runtime.world_player_identity(peer_id)
		if identity == null:
			diagnostic.finish("entry_identity_retired")
			return {"refuse": "entry_identity_retired"}
		diagnostic.mark("game_entry_hook_started")
		chosen = await _world_entry_hook.call(_world_player(identity, _runtime.world_visit_id(peer_id)), saved)
	else:
		diagnostic.mark("game_entry_hook_started")
		chosen = await _entry_hook.call(peer_id, saved)
	diagnostic.mark("game_entry_hook_returned")
	if not _checkpoints._owner_current(checkpoint_owner):
		diagnostic.finish("entry_identity_retired")
		return {"refuse": "entry_identity_retired"}
	if not chosen is MapEntry:
		diagnostic.finish("invalid_state")
		return {"refuse": "invalid_state"}
	# The source checkpoint is World/account scoped and committed before the
	# dedicated handoff. Only a platform-authorized RoomRun return selects it;
	# the game entry hook still loads/validates its own progress first.
	if rooms != null and _room_return_entry(entry_context, saved):
		chosen = MapEntry.new(saved.map_name, saved.state)
	if _is_server_runtime(_runtime) and not _entry_map_allowed(entry_context, chosen.map_name):
		diagnostic.finish("entry_map_not_assigned")
		return {"refuse": "entry_map_not_assigned"}
	var host: Variant = _sync.map_host(chosen.map_name) if is_instance_valid(_sync) else null
	if host == null or host.closing:
		diagnostic.finish("entry_map_unavailable")
		return {"refuse": "entry_map_unavailable"}
	# The record holds state properties only; the game's entry state may also
	# set movement data.
	var initial_types: Dictionary = _sync.initial_state_types() if is_instance_valid(_sync) else types
	var entry_state: Dictionary = chosen.state
	if _sync.get("_typed") != null:
		# A saved typed record is complete. A game may override placement while
		# retaining timers and other fields that influence the next simulation.
		entry_state = saved_state.duplicate(true) if record != null else {}
		entry_state.merge(chosen.state, true)
		var value: SimState = _sync._typed.initial_state(entry_state)
		if value == null:
			diagnostic.finish("invalid_state")
			return {"refuse": "invalid_state"}
		entry_state = _sync._typed.native_values(value)
	elif not _dep(_CODEC_PATH).call("validate", chosen.state, initial_types).is_empty():
		diagnostic.finish("invalid_state")
		return {"refuse": "invalid_state"}
	var epoch := saved_epoch if pending_prepared else saved_epoch + 1
	diagnostic.finish("ok")
	var pending_transfer_id := ""
	var transfer_diagnostic: RefCounted
	if _is_server_runtime(_runtime):
		if entry_context != null and entry_context.checkpoint_protocol == 3 \
				and entry_context.checkpoint_handoff != null \
				and entry_context.checkpoint_handoff.action == CheckpointHandoff.ACTION_PREPARE:
			pending_transfer_id = entry_context.checkpoint_handoff.transfer_id
			transfer_diagnostic = entry_probe.new("world_map_transfer_entry", {
				"game_session_id": _runtime.game_session_id(), "visit_id": checkpoint_owner.visit,
				"transfer_id": pending_transfer_id, "transfer_epoch": epoch, "peer_id": peer_id})
	return {"map": chosen.map_name, "state": entry_state, "epoch": epoch,
		"pending_transfer_id": pending_transfer_id, "pending_prepared": pending_prepared,
		"transfer_diagnostic": transfer_diagnostic}


func _entry_map_allowed(context: WorldEntryContext, map_name: String) -> bool:
	if context == null or context.assigned_maps.is_empty():
		return true
	if not context.assigned_maps.has(map_name):
		return false
	return context.map_authority == "shard" or context.map_id.is_empty() or context.map_id == map_name




func _runtime_finishing(document: Dictionary, runtime: Node) -> void:
	# Listener readiness is not required: drain may arrive during owned bootstrap.
	if _match_game != null or _current != self or not _running or not _owns_runtime \
			or not is_instance_valid(runtime) or _runtime != runtime or not _is_server_runtime(runtime):
		return
	if not runtime.finished or not runtime.is_managed() or not runtime.game_session_id().begins_with("world:"):
		return
	for key: String in ["game_session_id", "runtime_id", "runtime_epoch", "assignment_digest"]:
		if not document.has(key) or document[key] != runtime.context.get(key):
			return
	_retire(Result.success({}, runtime.game_session_id()))

func _world_authority_lost(result: SdkDataResult, runtime: Node) -> void:
	if _current != self or _close_result != null or _match_game != null or _runtime != runtime:
		return
	if runtime.is_transport_retired() and runtime.is_managed() and runtime.game_session_id().begins_with("world:"):
		var code := result.error.reason if result.error.reason in ["FENCED", "RUNTIME_FENCED", "RUNTIME_AUTH_INVALID"] else result.error.code
		_fail(code, result.error.message)

func _world_quiescing() -> void:
	if _current == self and _running and _close_result == null:
		if _signaling_adapter != null and _signaling_adapter.has_method("_disable_recovery"):
			_signaling_adapter.call("_disable_recovery")
		if _current != self or not _running or _close_result != null:
			return
		if is_instance_valid(_sync) and _dep(_MOVE_SYNC_PATH).call("instance") == _sync:
			_sync.call("_freeze_for_close")
		quiescing.emit()

func _shared_save_owner_current(operation: int) -> bool:
	return _current == self and _running and _close_result == null and operation == _preparation_id \
		and (not _owns_runtime or (is_instance_valid(_runtime) and not _runtime.is_transport_retired()))

func _save_shared_world() -> SdkResult:
	var operation := _preparation_id
	if not _shared_save_owner_current(operation):
		return SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "World save owner retired"))
	if _shared_save_result != null:
		if _shared_save_result.ok or not _shared_save_result.error.retryable:
			return _shared_save_result.copy()
		# Only an explicit game-owned retry contract permits another invocation.
		# Unknown writes must still be resolved using their original identifiers.
		_shared_save_result = null
	if not _shared_save_pending:
		_shared_save_pending = true
		_shared_save_completion = SharedSaveCompletion.new()
		_run_shared_world_save(_shared_save_completion, operation)
	var completion := _shared_save_completion
	var deadline := Time.get_ticks_msec() + 20000
	while not completion.done and _shared_save_owner_current(operation) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not _shared_save_owner_current(operation):
		return SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "Late World save owner retired"))
	if not completion.done:
		# This is an observation deadline, not a completed game callback. Keep
		# tracking that one invocation instead of replaying it or inventing success.
		var issue := SdkError.new("OUTCOME_UNKNOWN", "Shared save exceeded drain budget")
		issue.retryable = true
		return SdkResult.new(0, issue)
	return completion.result.copy()

func _run_shared_world_save(completion: SharedSaveCompletion, operation: int) -> void:
	var saved: Variant
	if not _shared_save.is_null() and not _shared_save.is_valid():
		saved = SdkResult.new(409, SdkError.new("WORLD_SAVE_OWNER_RETIRED", "Shared save callback owner retired"))
	else:
		saved = await _shared_save.call(20000) if _shared_save.is_valid() else SdkResult.new()
	if not _shared_save_owner_current(operation) or completion != _shared_save_completion: return
	completion.result = saved.copy() if saved is SdkResult else SdkResult.new(502, SdkError.new("WORLD_SAVE_RESULT_INVALID", "save must return SdkResult"))
	# A retry hint cannot override an explicit authority/contract rejection.
	if not completion.result.ok and (not _shared_save_retryable or completion.result.error.code in ["CONFLICT", "RUNTIME_FENCED", "UNAUTHENTICATED", "FORBIDDEN", "CONNECTION_CANCELLED", "WORLD_SAVE_RESULT_INVALID", "WORLD_SAVE_OWNER_RETIRED", "OPERATION_EXPIRED"]):
		completion.result.error.retryable = false
	completion.done = true
	_shared_save_pending = false
	_shared_save_result = completion.result.copy()


func _sync_exiting() -> void:
	if _running and not _match_closing:
		_fail("SESSION_SERVER_SYNC_STOPPED", "MoveSync exited while the server was running")


func _transport_failed(_kind: String, code: StringName, error: Error) -> void:
	_listener_ended(str(code), error_string(error))


func _transport_disconnected(kind: String, reason: String) -> void:
	_listener_ended("SESSION_SERVER_LISTENER_CLOSED", "%s listener closed: %s" % [kind, reason])


func _world_owns_listener_shutdown() -> bool:
	return _current == self and _owns_runtime and _match_game == null and _is_server_runtime(_runtime) \
		and _runtime._world_session != null and _runtime._world_session._owns_listener_shutdown()


func _listener_ended(code: String, message: String) -> void:
	if not _running: return
	if _world_owns_listener_shutdown():
		if _drain_listener_failure == null:
			_drain_listener_failure = Result.failure(code, message)
			_runtime._world_session._drain_event("listener_closed_during_drain", null, {"listener_code": code})
		return
	_fail(code, message)


func _process(delta: float) -> void:
	if not _running or _match_closing:
		return
	if _drain_listener_failure != null:
		if not _world_owns_listener_shutdown(): _fail_result(_drain_listener_failure)
		return
	_elapsed += delta
	if not is_instance_valid(_sync) or _sync.is_queued_for_deletion():
		_fail("SESSION_SERVER_SYNC_FAILED", "MoveSync startup did not complete")
		return
	if _listening or _initializing_game:
		return
	var statuses: Array = _transport.listener_status()
	var ready := not statuses.is_empty() and _sync.is_inside_tree()
	for status: Dictionary in statuses:
		ready = ready and status.get("ready", false)
	if not ready:
		if _elapsed >= _timeout:
			_fail("TRANSPORT_LISTENERS_TIMEOUT", "Declared listeners did not become ready before the deadline")
		return
	var result: RefCounted = _runtime.call("mark_ready_from_transport", _transport)
	if not _running:
		return
	if not result.ok:
		_fail(result.error.code, result.error.message)
		return
	if _match_game != null:
		_initializing_game = true
		_preparation_id += 1
		_preparation_done = false
		_preparation_result = null
		var info := _match_snapshot()
		if info == null:
			_fail("MATCH_CONTEXT_INVALID", "Runtime has no assigned match")
			return
		_prepare_game(_preparation_id, info)
		var deadline := Time.get_ticks_msec() + int(_timeout * 1000.0)
		while not _preparation_done and _running and not _match_closing and _current == self and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		if not _running or _match_closing or _current != self: return
		var current := _match_snapshot()
		if current == null or current.id != info.id or current.runtime_id != info.runtime_id or current.runtime_epoch != info.runtime_epoch:
			_fail("CONNECTION_CANCELLED", "Game preparation outlived its runtime assignment")
			return
		if not _preparation_done:
			_fail("MATCH_PREPARATION_TIMEOUT", "Game initialization exceeded its startup budget")
			return
		var prepared := _preparation_result
		if prepared == null or not prepared.ok:
			_fail(prepared.code if prepared != null else "MATCH_GAME_CONTRACT_INVALID", prepared.message() if prepared != null else "Game prepare must return SessionResult")
			return
		var initialized: Variant = _runtime.call("mark_gameplay_ready")
		if not initialized is SdkDataResult:
			_fail("SESSION_RUNTIME_CONTRACT_INVALID", "Gameplay readiness must return SdkDataResult")
			return
		if not initialized.ok:
			_fail(initialized.error.code, initialized.error.message)
			return
		_initializing_game = false
		_runtime.call("match_initialized")
	if rooms != null and rooms._dedicated != null:
		_initializing_game = true
		var prepared := await rooms._dedicated.prepare_runtime()
		if not _running or _current != self: return
		_initializing_game = false
		if not prepared.ok:
			_fail(prepared.code, prepared.message())
			return
	_listening = true
	if not _world_transfer_task_scope.is_empty():
		var enabled: Variant = _runtime.call("enable_world_transfer", _world_transfer_task_scope, 3 if _checkpoints != null else 0)
		if not enabled is SdkResult or not enabled.ok:
			_fail("WORLD_TRANSFER_UNSUPPORTED", "Runtime could not enable the configured transfer capability")
			return
		_runtime._world_transfer.set_quiescence_query(_world_transfer_quiescence)
		_runtime._world_transfer.set_retirement_callback(_world_transfer_retire_incoming)
	if _room_rules != null and _room_rules.global_matchmaking:
		var matchmaking_enabled: Variant = _runtime.call("enable_global_matchmaking")
		if not matchmaking_enabled is SdkResult or not matchmaking_enabled.ok:
			_fail("MATCHMAKING_UNAVAILABLE", "Runtime could not enable global matchmaking")
			return
	SdkLog.event(SdkLog.Level.INFO, "server", {"event": "gamewave.server_state", "state": "listening"})
	_report_sync_schema()
	listening.emit()


func _fail(code: String, message: String) -> void:
	_fail_result(Result.failure(code, message))


func _fail_result(result: SessionResult) -> void:
	if _close_result != null: return
	result = result.copy()
	var diagnostic := {"event": "gamewave.server_state", "state": "failed", "code": result.code}
	if result.details.get("cause") is Dictionary:
		diagnostic["cause_code"] = str(result.details.cause.get("code", ""))
	SdkLog.event(SdkLog.Level.ERROR, "server", diagnostic)
	_retire(result)
	failed.emit(result.copy())


func _argument(key: String, fallback: int) -> int:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % key):
			var value := arg.trim_prefix("--%s=" % key)
			return int(value) if value.is_valid_int() else -1
	return fallback


func _exit_tree() -> void:
	stop()


## Finish the assigned match with the whole-game [param outcome] and close the server.
## Awaitable. Requires a [code]match_game[/code] option and a running match. Returns
## success once the runtime accepted the completion and the server retired (after a
## short reliable-delivery tail unless the transport is already retired). Failure
## codes include [code]MATCH_OUTCOME_INVALID[/code] (null outcome),
## [code]MATCH_OUTCOME_CONFLICT[/code] (a different outcome was already submitted),
## [code]MATCH_UNAVAILABLE[/code], [code]MATCH_NOT_RUNNING[/code],
## [code]MATCH_CLOSE_TIMEOUT[/code] (30 s) and [code]CONNECTION_CANCELLED[/code].
## Emitting [signal MatchGame.completed] calls this automatically.
func finish_match(outcome: MatchOutcome) -> SessionResult:
	if outcome == null: return Result.failure("MATCH_OUTCOME_INVALID", "A whole-game outcome is required")
	if _completion_outcome != null and outcome.to_wire() != _completion_outcome.to_wire():
		return Result.failure("MATCH_OUTCOME_CONFLICT", "The whole-game outcome is immutable")
	if _close_result != null: return _close_result.copy()
	if _completion_pending:
		await closed
		return _close_result.copy()
	if not _running or _match_game == null or not is_instance_valid(_runtime):
		return Result.failure("MATCH_UNAVAILABLE", "Server has no active match")
	var snapshot := _match_snapshot()
	if snapshot != null and snapshot.phase != MatchInfo.Phase.RUNNING:
		return Result.failure("MATCH_NOT_RUNNING", "The whole match has not started")
	_completion_pending = true
	_completion_outcome = outcome.copy()
	_freeze_match()
	var runtime := _runtime
	var operation_id := _preparation_id
	_complete_runtime(operation_id, runtime, outcome.copy())
	var deadline := Time.get_ticks_msec() + 30000
	while _completion_reply == null and _close_result == null and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if _close_result != null: return _close_result.copy()
	if _completion_reply == null:
		var expired := Result.failure("MATCH_CLOSE_TIMEOUT", "Match completion exceeded the local close budget")
		_retire(expired)
		return expired
	var result := _completion_reply
	if not _running or _runtime != runtime or _current != self or operation_id != _preparation_id:
		return Result.failure("CONNECTION_CANCELLED", "Match finalization outlived the server")
	var completed := Result.success(result.data) if result is SdkDataResult and result.ok else \
		Result.failure(result.error.code, result.error.message) if result is SdkDataResult else \
		Result.failure("SESSION_RUNTIME_CONTRACT_INVALID", "Match completion must return SdkDataResult")
	# Host drain already owns its callback deadline and peer retirement. The
	# ordinary/local path only needs a bounded reliable-delivery opportunity.
	if completed.ok and not runtime.call("is_transport_retired"):
		await get_tree().create_timer(0.75, true, false, true).timeout
	if _close_result != null: return _close_result.copy()
	if _current != self or _runtime != runtime or operation_id != _preparation_id:
		return Result.failure("CONNECTION_CANCELLED", "Late delivery tail was retired")
	_retire(completed)
	return completed.copy()

func _complete_runtime(operation_id: int, runtime: Node, outcome: MatchOutcome) -> void:
	var result: Variant = await runtime.call("complete_match", outcome)
	if _close_result != null or not _running or _current != self or _runtime != runtime or operation_id != _preparation_id: return
	_completion_reply = result.copy() if result is SdkDataResult else SdkDataResult.failure("SESSION_RUNTIME_CONTRACT_INVALID", "Match completion must return SdkDataResult")

func _on_game_completed(outcome: MatchOutcome) -> void:
	if _completion_pending or _close_result != null: return
	var result := await finish_match(outcome)
	if not result.ok and result.code != "CONNECTION_CANCELLED":
		failed.emit(result.copy())

func _stop_game() -> void:
	if _game_stopped or not is_instance_valid(_match_game): return
	_game_stopped = true
	_match_game.stop()

func _runtime_roster_changed(status: RosterStatus) -> void:
	var generation := _data_generation
	_roster_revision += 1
	var revision := _roster_revision
	var online: Dictionary[String, PlatformPlayer] = {}
	for member: PlatformPlayer in status.joined_players: online[member.user_id] = member
	for account: String in _players.keys():
		if generation != _data_generation or revision != _roster_revision or not _running or _current != self: return
		if _player_save_bound and not _runtime.call("is_managed") and online.has(account) and not _players[account].online and _players[account]._departure_save_started:
			# A local reconnect has no backend Visit token. Retire its preceding
			# save handle before publishing the newly admitted connection.
			_players[account]._retire_data()
			_players.erase(account)
			continue
		if online.has(account):
			var joined_member: PlatformPlayer = online[account]
			_players[account]._client_platform = joined_member.client_platform
			_players[account]._is_bot = joined_member.is_bot
		_players[account]._set_online(online.has(account))
		if online.has(account) and not _players[account]._retired and _players[account]._incarnation == _world_incarnation_for(account) and (not _player_save_bound or not (_players[account]._departure_save_started or _players[account]._retirement_started)):
			_players[account]._write_deadline = 0
			if is_instance_valid(_world_state): _world_state._activate_transfer_player(_players[account]._incarnation)
	# Cross-shard entry spawns before admission. Its character_added event cannot
	# resolve a public Player yet; the confirmed roster completes that binding.
	# Resolve the live Character and verified identity again, never retain a peer
	# callback that could outlive a Visit or bind a replacement incarnation.
	for member: PlatformPlayer in status.joined_players:
		if generation != _data_generation or revision != _roster_revision or not _running or _current != self: return
		if is_instance_valid(_sync):
			_bind_character(member.peer_id, _sync.of(member.peer_id))
	if _match_closing and is_instance_valid(_runtime) and _runtime.call("is_transport_retired"):
		_retire(Result.success() if _runtime.get("finished") == true else Result.failure("MATCH_CLOSE_UNCONFIRMED", "Runtime retired without local close confirmation"))

## Bind an opaque participant to the server-verified account, never a peer ID.
func match_player(participant_id: String) -> GamePlayer:
	var data := GamePlayer.new()
	data._host = weakref(self)
	data._runtime = weakref(_runtime) if is_instance_valid(_runtime) else null
	data._generation = _data_generation
	data._participant = participant_id
	var info := _match_snapshot()
	if info != null and is_instance_valid(_runtime) and _runtime.has_method("match_account_id"):
		data._identity = JSON.stringify([info.id, info.runtime_id, info.runtime_epoch])
		data._account = _runtime.call("match_account_id", participant_id)
		for player: MatchPlayer in info.players:
			if player.id == participant_id: data._name = player.display_name
		if not data._account.is_empty() and _runtime.has_method("_admitted_player_meta"):
			var meta: Dictionary = _runtime.call("_admitted_player_meta", data._account)
			data._client_platform = str(meta.get("client_platform", ""))
			data._is_bot = bool(meta.get("is_bot", false))
	return _remember_player(data)

func _remember_player(data: GamePlayer) -> GamePlayer:
	if data._account.is_empty(): return data
	if _players.has(data._account):
		if _player_data_current(_players[data._account]) and _players[data._account]._incarnation == data._incarnation:
			if not data._client_platform.is_empty() or data._is_bot:
				_players[data._account]._client_platform = data._client_platform
				_players[data._account]._is_bot = data._is_bot
			return _players[data._account]
		_players[data._account]._retire_data()
		_players[data._account]._set_online(false, false)
		_players.erase(data._account)
	_capture_data_scopes()
	if _player_save_bound and is_instance_valid(_runtime) and not _runtime.call("is_managed"):
		# Local direct has no backend Visit. A fresh SDK-only token keeps the
		# new connection's write slots separate from unresolved old receipts.
		_local_player_incarnation += 1
		data._incarnation = "local-save:%d" % _local_player_incarnation
	var online := false
	if _is_server_runtime(_runtime):
		online = _runtime._admitted_peer_id(data._account) > 1
	else:
		for member: PlatformPlayer in _runtime.call("joined_players"):
			if member.user_id == data._account: online = true
	data._set_online(online, false)
	_players[data._account] = data
	data._observe_writes()
	return data

# player_joined runs after admission but before roster_changed. A handle
# prepared for saving may already exist when game code first looks it up.
func _joined_world_player(data: GamePlayer) -> GamePlayer:
	if data.online or not _player_save_bound or data._departure_save_started or data._retirement_started:
		return data
	var peer := data._connection_id
	if not _runtime.is_peer_admitted(peer) or _runtime._admitted_account_id(peer) != data._account or _runtime.world_visit_id(peer) != data._incarnation:
		return data
	data._set_online(true)
	# A listener may freeze this peer without publishing a roster, or
	# change an unrelated connection while this one remains admitted.
	if _players.get(data._account) != data or not _player_data_current(data) \
			or not _runtime.is_peer_admitted(peer) or _runtime._admitted_account_id(peer) != data._account \
			or _runtime.world_visit_id(peer) != data._incarnation:
		return null
	return data

## Resolve an exposed game player ID only from server-verified membership.
func player(player_id: String) -> GamePlayer:
	var cached: GamePlayer = _players.get(player_id)
	if cached != null and _player_data_current(cached):
		var visit := _world_incarnation_for(player_id)
		if visit.is_empty(): return cached
		if cached._incarnation == visit:
			return _joined_world_player(cached) if _is_server_runtime(_runtime) else cached
	var info := _match_snapshot()
	if info != null and is_instance_valid(_runtime) and _runtime.has_method("match_account_id"):
		for member: MatchPlayer in info.players:
			if _runtime.call("match_account_id", member.id) == player_id and not player_id.is_empty(): return match_player(member.id)
	var data := GamePlayer.new()
	data._host = weakref(self)
	data._runtime = weakref(_runtime) if is_instance_valid(_runtime) else null
	data._generation = _data_generation
	if info == null and _is_server_runtime(_runtime):
		var peer: int = _runtime._admitted_peer_id(player_id)
		var member: PlatformPlayer = _runtime.world_player_identity(peer) if peer > 1 else null
		if member != null:
			data._account = member.user_id
			data._name = member.display_name
			data._client_platform = member.client_platform
			data._is_bot = member.is_bot
			data._identity = "session"
			data._incarnation = _runtime.world_visit_id(peer)
			data._connection_id = peer
			data._entry_context = _runtime._entry_context_for_visit(data._incarnation)
	elif info == null and is_instance_valid(_runtime) and _runtime.has_method("joined_players"):
		for member: PlatformPlayer in _runtime.call("joined_players"):
			if member.user_id == player_id and not player_id.is_empty():
				data._account = player_id
				data._name = member.display_name
				data._client_platform = member.client_platform
				data._is_bot = member.is_bot
				data._identity = "session"
				if _runtime.has_method("world_visit_id"): data._incarnation = _runtime.call("world_visit_id", member.peer_id)
				data._connection_id = member.peer_id
				if _runtime.has_method("world_entry_context"): data._entry_context = _runtime.call("world_entry_context", member.peer_id)
				break
	return _remember_player(data)

## Detached roster array of currently admitted, server-verified Player handles.
## A Player may have no Character during transfer; resolve it at each use.
## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func players() -> Array[GamePlayer]:
	var result: Array[GamePlayer] = []
	var source := _runtime
	var generation := _data_generation
	if not _running or _current != self or not is_inside_tree() \
			or not is_instance_valid(source) or source.call("is_transport_retired"):
		return result
	var seen: Dictionary[String, bool] = {}
	for member: PlatformPlayer in source.call("joined_players"):
		if not is_instance_valid(source) or source != _runtime or generation != _data_generation or not _running or _current != self or not is_inside_tree(): return []
		if member == null: continue
		var current := player_for_peer(member.peer_id)
		if not is_instance_valid(source) or source != _runtime or generation != _data_generation or not _running or _current != self or not is_inside_tree(): return []
		if current != null and not seen.has(current.id):
			seen[current.id] = true
			result.append(current)
	if not is_instance_valid(source): return []
	var retired: bool = source.call("is_transport_retired")
	if retired or source != _runtime or generation != _data_generation or not _running or _current != self or not is_inside_tree(): return []
	return result


## Bytes pending on the observed WebRTC send path for this admitted connection.
## The optional native provider reports connection-wide staging and SCTP pending/retry
## work, excluding current flight and retention with no transmit work. Other providers
## fall back to the sum of channel buffers, which cannot reveal hidden SCTP backlog.
## Returns -1 when no counter is supported; -2 when unadmitted, disconnected, not ready,
## or a supported query is unavailable. Zero means only that the observed path has no
## pending bytes; it does not establish delivery or an empty end-to-end path.
func peer_send_buffered_bytes(peer_id: int) -> int:
	if player_for_peer(peer_id) == null or not is_instance_valid(_transport): return -2
	var peer: Variant = _transport.get_multiplayer_peer()
	return int(peer.call("_send_buffered_bytes", peer_id)) if _is_script(peer, _MULTI_TRANSPORT_PEER_PATH) else -1


## Resolve an admitted connection to the existing verified Player. Peer IDs are
## connection-local; always resolve again after disconnect or peer-ID reuse.
func player_for_peer(peer_id: int) -> GamePlayer:
	var source := _runtime
	var generation := _data_generation
	var revision := _roster_revision
	if peer_id <= 1 or not _running or _current != self or not is_inside_tree() \
			or not is_instance_valid(_runtime) or _runtime.call("is_transport_retired") \
			or not _runtime.call("is_peer_admitted", peer_id):
		return null
	var account: String = ""
	if _runtime.has_method("_admitted_account_id"):
		account = _runtime.call("_admitted_account_id", peer_id)
	else:
		# Older injected runtimes retain their existing roster-only contract.
		for candidate: PlatformPlayer in _runtime.call("joined_players"):
			if candidate.peer_id == peer_id:
				account = candidate.user_id
				break
	if not account.is_empty():
		var cached: GamePlayer = _players.get(account)
		if _is_server_runtime(_runtime):
			var visit: String = _runtime.world_visit_id(peer_id)
			if not visit.is_empty():
				if cached != null and cached._connection_id == peer_id and cached._incarnation == visit and _player_data_current(cached):
					var joined := _joined_world_player(cached)
					return joined if joined != null and joined.online else null
				var identity: PlatformPlayer = _runtime.world_player_identity(peer_id)
				var verified := _world_player(identity, visit) if identity != null else null
				return verified if verified != null and _player_data_current(verified) and verified.online else null
		var data := cached
		if data == null or not _player_data_current(data):
			data = player(account)
			if not _player_data_current(data): return null
		# Local sessions have no Visit replacement. Select the queried peer on
		# both a retained handle and a newly resolved multi-socket account.
		# Injected providers may replace membership while validating data.
		if not data.online or not _running or _current != self or source != _runtime \
				or generation != _data_generation or revision != _roster_revision or _players.get(account) != data:
			return null
		data._connection_id = peer_id
		return data
	return null

func _data_context_changed(_context: Dictionary) -> void:
	if is_instance_valid(rooms) and _listening and not rooms._stopped:
		_fail("ROOM_RUNTIME_REPLACED", "The room authority context was replaced")
		return
	_data_generation += 1
	for data: GamePlayer in _players.values():
		data._set_online(false, false)
		data._disconnect_write_observers()
	_players.clear()
	_data_scopes.clear()
	_data_versioned_scopes = false
	_data_storage = null
	_data_leaderboards = null
	_player_slots.clear()
	for job: PlayerCloseJob in _player_close_jobs.values():
		job.player._disconnect_write_observers()
	_player_close_jobs.clear()

func _capture_data_scopes() -> void:
	if not _data_scopes.is_empty() or not is_instance_valid(_runtime): return
	for kind: String in ["storage", "leaderboards"]:
		var service: Node = _runtime.get(kind)
		var stamp: Variant = service.get("scope_id") if service != null else ""
		_data_scopes[kind] = stamp if stamp is String else ""
	# Only concrete SDK services have the audited scope_id = instance:generation contract.
	if not _is_exact_server_runtime(_runtime): return
	var runtime: Node = _runtime
	var storage: Node = runtime.storage
	var boards: Node = runtime.leaderboards
	if storage != null and (not is_instance_valid(storage) or not _is_exact_storage(storage)): return
	if boards != null and (not is_instance_valid(boards) or not _is_exact_leaderboards(boards)): return
	if _data_scopes.get("storage", "") != (storage.scope_id if storage != null else ""): return
	if _data_scopes.get("leaderboards", "") != (boards.scope_id if boards != null else ""): return
	if storage != null and storage._configuration_generation < 0: return
	if boards != null and boards._configuration_generation < 0: return
	_data_storage = storage
	_data_leaderboards = boards
	_data_storage_generation = storage._configuration_generation if storage != null else -1
	_data_leaderboards_generation = boards._configuration_generation if boards != null else -1
	_data_versioned_scopes = true

func _player_data_current(data: GamePlayer) -> bool:
	if data._retired or not _running or _current != self or not is_inside_tree() or data._generation != _data_generation or data._runtime == null or data._runtime.get_ref() != _runtime or not is_instance_valid(_runtime): return false
	if _data_versioned_scopes and _is_exact_server_runtime(_runtime):
		var runtime: Node = _runtime
		if runtime._transport_retired: return false
		if runtime.storage != _data_storage or runtime.leaderboards != _data_leaderboards: return false
		if _data_storage_generation != -1 and (not is_instance_valid(_data_storage) or not _is_exact_storage(_data_storage) or _data_storage._configuration_generation != _data_storage_generation): return false
		if _data_leaderboards_generation != -1 and (not is_instance_valid(_data_leaderboards) or not _is_exact_leaderboards(_data_leaderboards) or _data_leaderboards._configuration_generation != _data_leaderboards_generation): return false
		# A continuous runtime has no Match snapshot or account-slot provider to consult.
		if runtime._match_lifecycle == null:
			return data._identity == "session" and not data._account.is_empty() and _match_game == null
	if _runtime.call("is_transport_retired"): return false
	for kind: String in _data_scopes:
		var service: Node = _runtime.get(kind)
		if (service.get("scope_id") if service != null else "") != _data_scopes[kind]: return false
	var info := _match_snapshot()
	if info == null: return data._identity == "session" and not data._account.is_empty() and _match_game == null
	return info != null and data._identity == JSON.stringify([info.id, info.runtime_id, info.runtime_epoch]) and _runtime.has_method("match_account_id") and data._account == _runtime.call("match_account_id", data._participant)

func _world_incarnation_for(account: String) -> String:
	if not is_instance_valid(_runtime) or not _runtime.has_method("world_visit_id"): return ""
	if _is_server_runtime(_runtime):
		var peer: int = _runtime._admitted_peer_id(account)
		return _runtime.world_visit_id(peer) if peer > 1 else ""
	for member: PlatformPlayer in _runtime.call("joined_players"):
		if member.user_id == account: return _runtime.call("world_visit_id", member.peer_id)
	return ""

func _player_write_slot(key: String) -> GamePlayer.WriteSlot:
	if not _player_slots.has(key):
		var slot := GamePlayer.WriteSlot.new()
		slot._key = key
		_player_slots[key] = slot
	return _player_slots[key]

func _prune_player_write_slot(key: String) -> void:
	var slot: GamePlayer.WriteSlot = _player_slots.get(key)
	if slot != null and not slot.busy and slot.queued == 0 and slot.pending == null:
		_player_slots.erase(key)

## Update-rate history per account and store; entries idle for a whole window are dropped.
func _player_write_rate(key: String) -> GamePlayer.WriteRate:
	var now := Time.get_ticks_msec()
	if now - _player_write_rates_pruned >= GamePlayer.WRITE_RATE_WINDOW_MS:
		_player_write_rates_pruned = now
		for stale: String in _player_write_rates.keys():
			var rate := _player_write_rates[stale]
			if rate.recent.is_empty() or now - rate.recent[-1] >= GamePlayer.WRITE_RATE_WINDOW_MS:
				_player_write_rates.erase(stale)
	if not _player_write_rates.has(key): _player_write_rates[key] = GamePlayer.WriteRate.new()
	return _player_write_rates[key]

func _limit_player_writes(deadline: int) -> void:
	if _match_game == null or not _match_game._has_save_override() or not is_instance_valid(_runtime): return
	for property: String in ["storage", "leaderboards"]:
		var service: Node = _runtime.get(property)
		if service != null and service.has_method("limit_write_deadline"): service.call("limit_write_deadline", deadline)

func _save_game(info: MatchInfo, outcome: MatchOutcome, budget_ms: int) -> SdkResult:
	if _save_reply != null: return _save_reply.copy()
	if not _running or _close_result != null or not is_instance_valid(_match_game): return SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "Game save owner retired"))
	if _save_pending: return SdkResult.new(409, SdkError.new("MATCH_SAVE_IN_PROGRESS", "Runtime must share its save operation"))
	_save_pending = true
	var operation := _preparation_id
	var deadline := Time.get_ticks_msec() + clampi(budget_ms, 0, 10000)
	_limit_player_writes(deadline)
	_run_game_save(operation, info.copy(), outcome.copy())
	while _save_reply == null and _close_result == null and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_player_writes_open = false
	_limit_player_writes(Time.get_ticks_msec())
	if _close_result != null or operation != _preparation_id: return SdkResult.new(409, SdkError.new("CONNECTION_CANCELLED", "Game save owner retired"))
	if _save_reply == null: _save_reply = SdkResult.new(0, SdkError.new("OUTCOME_UNKNOWN", "Game save exceeded the remaining close budget"))
	_save_pending = false
	return _save_reply.copy()

func _run_game_save(operation: int, info: MatchInfo, outcome: MatchOutcome) -> void:
	var result: Variant = await _match_game.save(info, outcome)
	if _save_reply != null or _close_result != null or not _running or _current != self or operation != _preparation_id: return
	_save_reply = result.copy() if result is SdkResult else SdkResult.new(502, SdkError.new("MATCH_SAVE_RESULT_INVALID", "Game save must return SdkResult"))

## The runtime's Storage service for shared game data, or null when the server is not running.
## Use [code]storage().get_store(name)[/code] for server-owned shared keys; use
## [method GamePlayer.get_store] for per-player data. Games do not configure Storage or
## handle its credential; the server runtime does, from the launch settings
## [code]--control-plane-url[/code] / [code]platform_sdk/base_url[/code],
## [code]platform_sdk/game_id[/code] and [code]platform_sdk/gamewave_cli_path[/code]
## (absolute path, default [code]~/.local/bin/gamewave_cli[/code]). Configuration
## failures ([code]STORAGE_CONFIGURATION_MISSING[/code], [code]UNAUTHENTICATED[/code],
## [code]NOT_SERVER[/code], [code]STORAGE_UNSUPPORTED[/code]) do not stop server start;
## the first Storage call returns them. Local mode needs HTTPS or loopback HTTP and a
## saved CLI login ([code]Run gamewave_cli auth login for the configured platform[/code]).
## [br]Store handle methods: [code]get_entry(key)[/code], [code]set_entry(key, value)[/code],
## [code]update(key, transform)[/code], [code]delete(key)[/code],
## [code]resolve_write(key, operation_id, attempt_id)[/code] (IDs are in
## [code]error.details[/code]), receipt-only
## [code]query_write(key, operation_id, attempt_id)[/code],
## [code]list_entries(options)[/code]. The shared
## [code]update[/code] transform receives a Dictionary
## [code]{found, value, deleted, revision}[/code] and returns the new JSON value
## ([code]null[/code] cancels); it may run up to three times and must not await.
## Revision is a decimal string. [code]set_entry(key, null)[/code] returns
## [code]INVALID_ARGUMENT[/code]; use [code]delete[/code].
## [br]Values are canonical JSON of at most 256 KiB UTF-8 ([code]VALUE_TOO_LARGE[/code]),
## integers within +-9007199254740991, finite floats, nesting depth at most 16, string
## object keys. Store names are 1 to 64 characters of [code]A-Z a-z 0-9 _ . -[/code];
## keys are 1 to 256 UTF-8 bytes without control characters.
## [br][code]OUTCOME_UNKNOWN[/code] means a write may have committed; the SDK keeps the
## original IDs and bytes in memory and [code]resolve_write[/code] replays or queries
## them. A process crash loses replay material ([code]REPLAY_UNAVAILABLE[/code]);
## [code]query_write[/code] can still inspect a receipt within current backend
## authority, without replay or clearing a pending gate. The
## server idempotency window is 24 hours ([code]OPERATION_EXPIRED[/code]).
## [code]flush(timeout_ms = 20000)[/code] returns [code]confirmed[/code],
## [code]failed[/code] and [code]unknown[/code] lists; after [code]close()[/code] new
## writes return [code]STORAGE_CLOSED[/code].
## [br][code]list_entries(options)[/code] options: [code]prefix[/code] (literal, case
## sensitive), [code]value_type[/code] (number, string, object, array, boolean),
## [code]sort_by[/code] (key, value, updated_at), [code]order[/code] (asc, desc),
## [code]page_size[/code] (1 to 100), [code]include_values[/code], [code]cursor[/code]
## (pass [code]next_cursor[/code] with all other options unchanged). Defaults: key
## ascending, 50 entries, values omitted. Unknown options or wrong types return
## [code]INVALID_ARGUMENT[/code]; [code]sort_by = "value"[/code] needs value_type number
## or string ([code]INVALID_SORT[/code]). Pages are live, not a snapshot. The result's
## [code]data.to_relative_values(prefix)[/code] returns a detached flat Dictionary of
## that page, or null if a key does not match or values were omitted.
## [br]Storage addresses (game_id, store_name, key); no shard prefix is added.
## [code]context().world_shard_id[/code] is the persistent shard identity (empty in a
## Match, no context on an unassigned local server); to isolate saves per shard build
## keys such as [code]shards/<world_shard_id>/world[/code] in every read and write path,
## and never fall back to an empty prefix, release ID, Pod name or runtime epoch.
## Opting in does not migrate existing game-wide keys. [WorldPersistence] keeps its own
## keys and has no prefix option.
func storage() -> Node:
	return _runtime.get("storage") if _running and is_instance_valid(_runtime) else null
## The runtime's Leaderboards service for shared game data, or null when the server is not running.
## Use [method GamePlayer.get_board] for per-player scores; use
## [code]leaderboards().get_board(name)[/code] only for shared server-controlled keys or
## value filters. Raw board methods: [code]get_entry(key)[/code],
## [code]set_entry(key, integer, options = {})[/code],
## [code]update(key, transform, options = {})[/code], [code]delete(key)[/code],
## [code]resolve_write(key, operation_id, attempt_id)[/code] and
## [code]get_sorted(ascending = false, page_size = 20, min_value = null, max_value = null, cursor = "")[/code]
## (inclusive integer bounds). The only option is [code]display_name[/code], 1 to 256
## UTF-8 bytes: omit to keep the stored name, [code]null[/code] to clear it; a
## cancelled update keeps score and name. Names are snapshots, not used for ordering.
## Invalid scores, bounds, page size or options return [code]INVALID_ARGUMENT[/code].
## [code]record[/code] is populated for confirmed [code]CONFLICT[/code] results and null
## for other errors and page-only responses. At server finish the SDK flushes
## leaderboard writes within a 20-second budget shared with Storage; expiry does not
## prove a write failed. Replace the displayed page on refresh and fetch on an explicit
## action or bounded policy, not every frame.
func leaderboards() -> Node:
	return _runtime.get("leaderboards") if _running and is_instance_valid(_runtime) else null

func _start_parameters(reader: Node) -> SdkResult:
	var configured: SdkGameConfigResult = await reader.call("start")
	if configured.ok or configured.status_code == 404 and configured.error.code == "GAME_CONFIG_DISABLED":
		return SdkResult.new()
	return SdkResult.new(configured.status_code, configured.error)

## Receipt that game-owned parameter changes have been applied.
## It reports that the server applied the revision, not that every client did. Only a revision the server has received is accepted, never one older than an already applied revision ([code]GAME_CONFIG_REVISION_INVALID[/code]). [code]parameters[/code] must be a boolean or the server fails with [code]GAME_PARAMETERS_CONFIG_INVALID[/code]; the reader is independent of World persistence.
func parameters_applied(revision: String) -> void:
	if not _running or _current != self or not is_instance_valid(_runtime) or not _runtime.call("is_managed"): return
	var reader: Node = _runtime.get("game_config")
	if is_instance_valid(reader): reader.call("mark_applied", revision)

func _on_match_started(info: MatchInfo) -> void:
	if not _running: return
	_match_game.start(info.copy())
	if _running and not _match_closing: match_started.emit(info.copy())
func _on_match_finished(info: MatchInfo) -> void:
	if _running: match_finished.emit(info.copy())
func _on_match_changed(info: MatchInfo) -> void:
	if not _running: return
	if info.phase in [MatchInfo.Phase.FINISHING, MatchInfo.Phase.FINISHED, MatchInfo.Phase.CANCELLED]:
		_freeze_match()
	elif not _match_closing and is_instance_valid(_match_game):
		_match_game.players_changed(info.copy())
	if _running: match_changed.emit(info.copy())

func _freeze_match() -> void:
	if _match_closing: return
	_match_closing = true
	if is_instance_valid(_presence): _presence.unbind_runtime()
	_stop_game()
	if is_instance_valid(_runtime) and _runtime.has_method("freeze_match_admission"):
		_runtime.call("freeze_match_admission")
	if is_instance_valid(_sync) and _dep(_MOVE_SYNC_PATH).call("instance") == _sync:
		_sync.call("_freeze_for_close")


func _prepare_game(operation_id: int, info: MatchInfo) -> void:
	var result: Variant = await _match_game.prepare(info.copy())
	if not _running or _match_closing or _current != self or operation_id != _preparation_id: return
	_preparation_result = result.copy() if result is SessionResult else SessionResult.failure("MATCH_GAME_CONTRACT_INVALID", "Game prepare must return SessionResult")
	_preparation_done = true


func _string_argument(key: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--%s=" % key): return argument.trim_prefix("--%s=" % key)
	return fallback


func _match_snapshot() -> MatchInfo:
	if not is_instance_valid(_runtime) or not _runtime.has_method("current_match"): return null
	var value: Variant = _runtime.call("current_match")
	if not value is MatchInfo or value.id.is_empty() or value.runtime_id.is_empty() or value.runtime_epoch < 1 or value.revision < 1 or value.players.is_empty(): return null
	for player: MatchPlayer in value.players:
		if player == null or player.id.is_empty(): return null
	return value.copy()

## The current admitted actor/map for a verified Player, for authoritative game
## areas and rules. A transfer has no actor; account/peer claims are not accepted.
## Returns null when the player is offline, stale or in a transfer; resolve it again
## at every use instead of caching it across ticks.
func character(player: GamePlayer) -> Node:
	var peer := _player_peer(player)
	return _sync.of(peer) if peer > 1 and is_instance_valid(_sync) else null

## Write declared movement data (`_move_data()`) of the player's live Character,
## for example `{"locked": true}` on death. The SDK applies it inside the
## simulation, so rollback keeps it; it takes effect at the first simulated tick
## after the call, not immediately (move_sync/README.md, "When a server data
## write takes effect"). Call it outside the rollback loop. ERR_UNAVAILABLE on a client,
## inside the rollback loop or without a live Character (for example during a map
## transfer); ERR_INVALID_PARAMETER for an undeclared field or wrong type. OK means
## queued, not applied; a write still queued when the Character is replaced is discarded.
func set_movement_data(player: GamePlayer, values: Dictionary) -> Error:
	var peer := _player_peer(player)
	if peer <= 1 or not is_instance_valid(_sync):
		return ERR_UNAVAILABLE
	return _sync.set_data(peer, values)


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
## Pass a live same-map Character reference as [param visible_with] to share
## its audience for this spawn's lifetime. This grants no control authority.
func spawn(map_name: String, scene: PackedScene, state: SimState, visible_with: EntityRef = null) -> EntityOperation:
	if is_instance_valid(_sync):
		if visible_with == null: return _sync.spawn(map_name, scene, state)
		return _sync.spawn(map_name, scene, state, visible_with)
	return _unavailable_entity_operation("spawn")


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func despawn(reference: EntityRef) -> EntityOperation:
	if is_instance_valid(_sync): return _sync.despawn(reference)
	return _unavailable_entity_operation("despawn")


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func command(reference: EntityRef, value: SimCommand) -> EntityOperation:
	if is_instance_valid(_sync): return _sync.entity_command(reference, value)
	return _unavailable_entity_operation("command")


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func set_controls(reference: EntityRef, value: SimInput) -> Error:
	return _sync.set_controls(value, reference) if is_instance_valid(_sync) else ERR_UNAVAILABLE


## @experimental: Opt-in typed simulation; use the established MoveSync API by default.
func entity_state(reference: EntityRef) -> SimState:
	return _sync.entity_state(reference) if is_instance_valid(_sync) else null


func _unavailable_entity_operation(label: String) -> EntityOperation:
	var operation := EntityOperation.create(label)
	operation._reject("SYNC_UNAVAILABLE", "Typed simulation is not active")
	return operation


func _on_simulation_event(event: SimEvent, source: Node) -> void:
	if source == _sync and _running: event_committed.emit(event)


func _on_simulation_failure(result: SessionResult, source: Node) -> void:
	if source == _sync and _running: _fail(result.code, result.message())


## Name of the map the verified [param player] is currently in, or an empty string
## when the player is offline, stale or has no admitted entity (for example during a transfer).
func map_of(player: GamePlayer) -> String:
	var perf := _server_perf()
	var started: int = perf.begin()
	var peer := _player_peer(player)
	var result: String = _sync.member_map(peer) if peer > 1 and is_instance_valid(_sync) else ""
	perf.elapsed(&"map_of_ms", started)
	return result

func _player_peer(player: GamePlayer) -> int:
	if player == null or not player.online: return 0
	# Reuse only the concrete callback-free SDK lookup. Unknown providers retain
	# the original checked-getter fences, including a final check after lookup.
	var native: bool = _data_versioned_scopes and get_script() == SessionServer and _is_exact_server_runtime(_runtime)
	if native:
		var runtime: Node = _runtime
		native = runtime._match_lifecycle == null and (runtime._world_session == null or _is_exact_world_session(runtime._world_session))
	if native:
		var connection := player._connection_id
		if player_for_peer(connection) == player: return connection
	else:
		if not _player_data_current(player): return 0
		if player_for_peer(player.connection_id) == player: return player.connection_id
	if not is_instance_valid(_runtime): return 0
	if _is_server_runtime(_runtime):
		var peer: int = _runtime._admitted_peer_id(player.id, true)
		if peer > 1 and player_for_peer(peer) == player:
			player._connection_id = peer
			return peer
		return 0
	for member: PlatformPlayer in _runtime.joined_players():
		if member.user_id == player.id and player_for_peer(member.peer_id) == player:
			player._connection_id = member.peer_id
			return member.peer_id
	return 0

func _prepare_world_and_room(player: GamePlayer, context: WorldTransferCloseContext) -> SdkResult:
	var result: Variant = await _game_transfer_prepare.call(player, context)
	if not result is SdkResult or not result.ok: return result if result is SdkResult else SdkResult.new(502, SdkError.new("WORLD_PREPARE_RESULT_INVALID", "Close callback must return SdkResult"))
	return await _room_rules.close_player(player, context)

class WorldPreparation extends RefCounted:
	var done := false
	var result: Variant
	var deadline_msec := 0


func _prepare_world() -> SessionResult:
	var completion := WorldPreparation.new()
	completion.deadline_msec = Time.get_ticks_msec() + maxi(1, int(_timeout * 1000))
	_run_world_prepare(completion)
	while not completion.done and _current == self and _close_result == null and Time.get_ticks_msec() < completion.deadline_msec:
		await get_tree().process_frame
	if _current != self or _close_result != null: return null
	if not completion.done:
		return Result.failure("WORLD_PREPARE_TIMEOUT", "World preparation exceeded its startup deadline")
	if not completion.result is SessionResult:
		return Result.failure("WORLD_PREPARE_RESULT_INVALID", "world_prepare must return SessionResult")
	var prepared: SessionResult = completion.result
	if prepared.ok: return prepared.copy()
	# Preserve game-authored diagnostics without copying arbitrary hook details or credentials.
	return Result.failure("WORLD_PREPARE_FAILED", prepared.message(), prepared.retryable,
		{"cause": {"code": prepared.code, "message": prepared.message(), "retryable": prepared.retryable}})


func _run_world_prepare(completion: WorldPreparation) -> void:
	var result: Variant = await _world_prepare.call(GameSessionContext.from_wire(_world_context.to_wire()))
	if _current != self or _close_result != null or Time.get_ticks_msec() >= completion.deadline_msec: return
	completion.result = result.copy() if result is SessionResult else result
	completion.done = true


## Spawn a server-owned body. Returns 0 on invalid kind, state or closed map.
## A call inside a network tick becomes visible at the end of that tick loop.
func spawn_entity(map_name: String, kind: StringName, initial_state: Dictionary = {}) -> int:
	return _sync.spawn_entity(map_name, kind, initial_state) if _running and is_instance_valid(_sync) else 0


## Returns the server-owned body with [param id] returned by [method spawn_entity], or [code]null[/code] when it does not exist or the server is not running.
func entity(id: int) -> Node:
	return _sync.entity_node(id) if _running and is_instance_valid(_sync) else null


## Removes the server-owned body [param id]. Returns [constant OK] when removed (or when a still-pending spawn was cancelled), [constant ERR_DOES_NOT_EXIST] for an unknown ID, and [constant ERR_UNAVAILABLE] when the server is not running, for a non-server-entity ID, or when called on a client. Inside a network tick the removal becomes visible at the end of that tick loop.
func despawn_entity(id: int) -> Error:
	return _sync.despawn_entity(id) if _running and is_instance_valid(_sync) else ERR_UNAVAILABLE


## End this currently admitted Player's connection through ordinary departure.
## Game code owns moderation permission. Resolve the target again after awaits.
## Success acknowledges dispatch, not completion of departure saving. This does
## not ban an account or implement platform directory membership moderation.
func remove_player(player: GamePlayer, code: String = "GAME_REMOVED", message: String = "Removed by the game") -> SessionResult:
	if player == null or player_for_peer(player.connection_id) != player:
		return Result.failure("SESSION_PLAYER_NOT_CURRENT", "Player is not currently admitted by this server")
	if code.is_empty() or code.length() > 64 or message.length() > 256:
		return Result.failure("SESSION_REMOVAL_INVALID", "Removal diagnostics exceed their bounds")
	_runtime.call("remove_player", player.connection_id, code, message)
	return Result.success()


func _on_delivery_failed(peer: int, _stream: String, code: StringName, scope: String, source: SessionTransport) -> void:
	if _current != self or not _running or not is_instance_valid(source) or transport != source or not is_instance_valid(_runtime) or not source._failure_current(peer, scope): return
	if _runtime.has_method("remove_player"):
		if _is_server_runtime(_runtime): _runtime._prepare_session_timeout(peer)
		_runtime.call("remove_player", peer, String(code), "Reliable delivery could not recover; re-enter the game")


func _remove_inactive_player(player: GamePlayer, peer_id: int) -> void:
	if player_for_peer(peer_id) != player or not is_instance_valid(_runtime): return
	if _runtime.has_method("remove_player"):
		if _is_server_runtime(_runtime): _runtime._prepare_session_timeout(peer_id)
		_runtime.remove_player(peer_id, "INACTIVITY_TIMEOUT", "Player was inactive for the configured timeout")

func _prepare_room_settings() -> SessionResult:
	var runtime_owner := _runtime
	var runtime_generation: int = runtime_owner._context_generation if _is_server_runtime(runtime_owner) else -1
	var owner_current := func() -> bool:
		return _current == self and _close_result == null and is_instance_valid(runtime_owner) and _runtime == runtime_owner \
			and (not _is_server_runtime(runtime_owner) or runtime_owner._context_generation == runtime_generation and not runtime_owner.is_transport_retired())
	_room_creator_id = ""
	_room_creator_generation = runtime_generation
	var requested: Dictionary = {}
	var record: RefCounted
	var room_data := _dep("res://addons/gamewave_sdk/platform/contracts/game_room/room_data.gd")
	if _runtime.is_managed():
		if not _is_server_runtime(_runtime): return Result.failure("GAME_ROOM_DATA_UNAVAILABLE", "Managed room settings require platform runtime support")
		var response: SdkDataResult = await _runtime.room_data_read()
		if not owner_current.call(): return Result.failure("GAME_ROOM_CANCELLED", "Server owner was retired")
		if not response.ok: return Result.failure(response.error.code, response.error.message)
		if response.data.get("room_data_protocol_version") != 1 or not response.data.has("room_data"): return Result.failure("GAME_ROOM_DATA_INVALID", "Invalid room configuration protocol")
		if response.data.room_data != null:
			record = room_data.call("decode", response.data.room_data, true)
			if record == null: return Result.failure("GAME_ROOM_DATA_INVALID", "Invalid requested room configuration")
			_room_creator_id = record.creator_id
			requested = (record.data if record.status == "CONFIRMED" else record.requested).duplicate(true)
	var completion := WorldPreparation.new()
	completion.deadline_msec = Time.get_ticks_msec() + maxi(1, int(_timeout * 1000))
	_run_room_settings(completion, requested)
	while not completion.done and _current == self and _close_result == null and Time.get_ticks_msec() < completion.deadline_msec:
		await get_tree().process_frame
	if not owner_current.call(): return Result.failure("GAME_ROOM_CANCELLED", "Server owner was retired")
	if not completion.done: return Result.failure("GAME_ROOM_SETTINGS_TIMEOUT", "Room settings preparation exceeded its deadline")
	if not completion.result is SdkDataResult: return Result.failure("GAME_ROOM_SETTINGS_INVALID", "room_settings must return SdkDataResult")
	var prepared: SdkDataResult = completion.result
	if not prepared.ok: return Result.failure(prepared.error.code, prepared.error.message)
	var valid: SdkDataResult = room_data.call("validate", prepared.data)
	if not valid.ok: return Result.failure(valid.error.code, valid.error.message)
	if record != null:
		if record.status == "CONFIRMED" and not room_data.call("same", prepared.data, record.data): return Result.failure("GAME_ROOM_DATA_IMMUTABLE", "A new runtime must apply the same confirmed settings")
		var confirmed: SdkDataResult = await _runtime.room_data_confirm(record.revision, prepared.data)
		if not owner_current.call(): return Result.failure("GAME_ROOM_CANCELLED", "Server owner was retired")
		if not confirmed.ok: return Result.failure(confirmed.error.code, confirmed.error.message)
		var accepted: RefCounted = room_data.call("decode", confirmed.data)
		if accepted == null or accepted.status != "CONFIRMED" or not room_data.call("same", accepted.data, prepared.data): return Result.failure("GAME_ROOM_DATA_UNCONFIRMED", "Runtime configuration acknowledgement is invalid")
		_room_data_record = confirmed.data.duplicate(true)
	return Result.success()

func _run_room_settings(completion: WorldPreparation, requested: Dictionary) -> void:
	var result: Variant = await _room_settings.call(requested.duplicate(true))
	if _current != self or _close_result != null or Time.get_ticks_msec() >= completion.deadline_msec: return
	completion.result = result.copy() if result is SdkDataResult else result
	completion.done = true
