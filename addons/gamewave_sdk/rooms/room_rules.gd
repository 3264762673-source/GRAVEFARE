## Server-side policy for Pod-local rooms, passed as the [code]rooms[/code] start option of [SessionServer].
## Override only the game-specific decisions you need; see the rooms README.
##
## Rooms cannot be combined with [code]match_game[/code], [code]world_state[/code], [code]entry[/code], [code]world_entry[/code], [code]world_transfer_task_scope[/code] or [code]world_transfer_prepare[/code]; startup fails with [code]ROOM_ASSEMBLY_CONFLICT[/code]. The exception is DEDICATED rules together with a [code]world_prepare[/code] hook (not with [code]match_game[/code]). Room state, queues and results live only in this process and disappear with the Pod; save durable progress through Storage or player data. Room-enabled clients need a server with the room endpoint; there is no fallback to MPS Lobby.
class_name RoomRules
extends RefCounted

## Where a run executes. [code]LOCAL[/code]: in this server process. [code]DEDICATED[/code]: in a private runtime launched for the run (requires a managed World).
enum Execution { LOCAL, DEDICATED }
## Default execution mode, returned by [method execution_for].
var execution: Execution = Execution.LOCAL
## Time limit of a DEDICATED run, enforced by the platform; LOCAL runs ignore it and have no SDK time limit.
##
## Range 30 to 3600, default 900. Covers gameplay plus optional spectating; preparation has its own budget. When the platform ends a dedicated run, the child ends it with the outcome reason [code]remote_cancelled[/code] and returns the players.
var duration_seconds := 900
## Use EXTERNAL when custom player work may outlive this runtime process.
##
## Override [method close_player] only to stop and join custom player jobs. Unknown external work or writes stay blocked by the transfer cleanup; a timeout does not turn unknown persistence into success.
var transfer_task_scope := "RUNTIME_LOCAL"
## Game mode key that rooms must use; 1 to 64 characters.
var mode := ""
## Scene instantiated by [method create_game]; its root must be a [RoomGame].
var game_scene: PackedScene
## Minimum members to start a room when [member matchmaking] is [code]null[/code].
var min_players := 2
## Maximum members of a room and run when [member matchmaking] is [code]null[/code].
var max_players := 4
## Time budget for preparing a run, and for an individual return.
##
## Must be positive.
var prepare_seconds := 30.0
## Default grace period for a disconnected member when MPS does not advertise a seat window, in seconds.
const DEFAULT_RECONNECT_SECONDS := 120.0
## Longest local seat reservation accepted from game rules without an MPS-advertised window, in seconds.
const MAX_RECONNECT_SECONDS := 300.0
var _reconnect_seconds := DEFAULT_RECONNECT_SECONDS
var _reconnect_seconds_explicit := false
## Grace period for a disconnected member. When MPS advertises a seat window, rules left at the default follow the MPS window; explicitly configured rules take the earlier of the local value and the MPS window. Without an MPS window, values above [constant MAX_RECONNECT_SECONDS] clamp to that maximum. A room member offline longer is removed from
## its room. Expiry releases this member only; remaining participants keep playing.
##
## Must be positive. After a reconnect the player gets a new connection without replacing participants or restarting the game; a late callback cannot restart a retired run.
var reconnect_seconds: float:
	get: return _reconnect_seconds
	set(value):
		_reconnect_seconds = value
		_reconnect_seconds_explicit = true
## Maximum number of rooms in this runtime.
##
## Allowed range 1 to 128. Reaching it fails the command with [code]ROOM_CAPACITY[/code].
var max_rooms := 32
## Maximum number of simultaneous runs in this runtime.
##
## Allowed range 1 to 32. Reaching it fails the command with [code]ROOM_RUN_CAPACITY[/code]. For a dedicated run it bounds preparations kept in the lobby; the records retire after remote launch.
var max_runs := 8
## Use MultiplayerService's shared cross-Pod FIFO pool. V1 accepts solo source
## tickets and transfers matched players into the oldest ticket's World.
var global_matchmaking := false
## When set, team dimensions determine run size; min/max_players remain legacy defaults.
##
## Team dimensions and their product are positive and the product is at most 64. Use this or [member matchmaking_queues], never both.
var matchmaking: RoomMatchRules
## Optional named, isolated pools alongside manually started rooms.
## Keys and dimensions are captured at setup; do not mutate them while serving.
##
## At most 32 pools, mutually exclusive with [member matchmaking]; each pool's team product must fit [member max_players]. A matched room and [code]RoomRun.plan.data()[/code] carry [code]{"queue": selected_key}[/code], so [method can_start] can pick content from the key. Manual start remains governed by [method can_start]. All queues share the room and run limits.
var matchmaking_queues: Dictionary[String, RoomMatchRules] = {}
## Maximum time a matchmaking ticket waits before it is cancelled.
##
## Default 120, at most 3600; set it before server start. The server owns expiry; polling or reconnecting does not renew it. Expiry reopens a queued room and clears the ticket. Current clients also receive [signal RoomMatchmaking.ended] with [code]MATCH_QUEUE_TIMEOUT[/code] from servers reporting the reason. One member going offline cancels the group ticket. At most 128 group tickets are queued ([code]MATCH_QUEUE_FULL[/code]); commands are rate-limited per admitted connection. The pool covers this Pod only.
var queue_seconds := 120.0

## Creates rules for [param mode_key] using [param scene] as the game scene and the given player range.
func _init(mode_key := "", scene: PackedScene = null, minimum := 2, maximum := 4) -> void:
	mode = mode_key
	game_scene = scene
	min_players = minimum
	max_players = maximum

## Returns true if the configuration is consistent and within SDK limits. [method RoomService.setup] rejects invalid rules.
func valid() -> bool:
	if global_matchmaking and (matchmaking != null or not matchmaking_queues.is_empty() or execution != Execution.LOCAL): return false
	if matchmaking != null and not matchmaking_queues.is_empty(): return false
	if matchmaking_queues.size() > 32 or not is_finite(queue_seconds) or queue_seconds <= 0 or queue_seconds > 3600: return false
	for key: String in matchmaking_queues:
		var policy := matchmaking_queues[key]
		if key.is_empty() or key.length() > 64 or policy == null or not policy.valid() or policy.team_count * policy.team_size > max_players: return false
	var players_valid := matchmaking.valid() if matchmaking != null else min_players > 0 and max_players >= min_players and max_players <= 64
	return transfer_task_scope in ["RUNTIME_LOCAL", "EXTERNAL"] and execution in [Execution.LOCAL, Execution.DEDICATED] and duration_seconds >= 30 and duration_seconds <= 3600 and not mode.is_empty() and mode.length() <= 64 and game_scene != null and players_valid \
		and is_finite(prepare_seconds) and prepare_seconds > 0 \
		and is_finite(reconnect_seconds) and reconnect_seconds > 0 and max_rooms > 0 and max_rooms <= 128 \
		and max_runs > 0 and max_runs <= 32

## Server hook asked before a player creates or joins [param _room]. Return an [SdkResult] failure to refuse. Default allows.
func can_join(_player: GamePlayer, _room: RoomView) -> SdkResult:
	return SdkResult.new()

## Server hook asked before a room starts. The default requires enough members and that every member is online and ready, failing with [code]ROOM_NOT_READY[/code]. Return an [SdkResult] failure to refuse.
func can_start(room: RoomView) -> SdkResult:
	var minimum := int(room.data.get("minimum_players", min_players)) if global_matchmaking and room.data.get("global_match") == true else (matchmaking.team_count * matchmaking.team_size if matchmaking != null else min_players)
	if room.members.size() < minimum: return SdkResult.new(409, SdkError.new("ROOM_NOT_READY", "More players are required"))
	for member: RoomMember in room.members:
		if not member.online or not member.ready: return SdkResult.new(409, SdkError.new("ROOM_NOT_READY", "Every member must be online and ready"))
	return SdkResult.new()

## Select once from a detached candidate before committing membership or a run.
## Set execution = DEDICATED at setup to enable the dedicated coordinator;
## individual rooms may still select LOCAL. No implicit local fallback occurs.
##
## Typical use: return [code]DEDICATED[/code] for selected content (for example [code]room.data.kind == 2[/code]) and [code]LOCAL[/code] otherwise. The result is frozen once per manual or matchmade run. A dedicated choice without dedicated setup fails with [code]ROOM_EXECUTION_UNAVAILABLE[/code] and keeps membership and queue tickets; it never silently runs locally. DEDICATED needs a managed World ([code]ROOM_RUN_MANAGED_REQUIRED[/code] otherwise) and a release with [code]world.supports_transfer=true[/code]; the same startup code runs in the lobby and in the child runtime.
func execution_for(_room: RoomView) -> Execution:
	return execution

## Creates the [RoomGame] for [param _run] from [member game_scene]. Returns [code]null[/code] if the scene root is not a [RoomGame], which ends the run.
func create_game(_run: RoomRun) -> RoomGame:
	var game := game_scene.instantiate()
	if game is RoomGame: return game
	game.free()
	return null

## Freezes the origin entry for this player before launching a run. The default
## retains the current map and Character state, including position. Override
## only to choose a game-specific safe placement outside a physical entrance;
## return the same map and valid declared Character state. A null/invalid entry
## refuses the launch. SDK owns local return and durable dedicated checkpoints.
func return_entry(_player: GamePlayer, _room: RoomView, origin: MapEntry) -> MapEntry:
	return MapEntry.new(origin.map_name, origin.state)

## Join custom player jobs here. SDK closes its own input, saves and data handles.
func close_player(_player: GamePlayer, _context: WorldTransferCloseContext) -> SdkResult:
	return SdkResult.new()
