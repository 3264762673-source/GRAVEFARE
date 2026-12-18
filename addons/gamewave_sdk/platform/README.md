# Godot Platform SDK advanced integration manual

Ordinary games use GameSession, SessionServer, GamePlayer and optional World
persistence through the [gameplay SDK](../README.md).
This manual documents advanced platform-host integration and existing low-level
compatibility APIs. Platform and runtime calls are not required gameplay wiring.
Optional source-design links are pinned maintainer references, outside the installed
package; ordinary integration starts with the package guides linked above.

Managed Match runtimes have separate first-admission, partial-roster and
empty-runtime deadlines.

Use `Platform`, `PlatformGameIntegration` and the public services in this manual.
The SDK owns identity exchange, lobby/room/party/chat state, connection grants,
managed transport setup, Runtime admission and application cleanup. GameWave
MoveSync and game-specific RPCs own gameplay synchronization; the game server
owns victory rules and authoritative results.

Native JSON Lobby recovery v1 restores control without restarting an eligible
identity or healthy gameplay transport. `Platform.lifecycle.lobby_control_ready`
means authorized control resources and subscriptions were restored, not gameplay
admission. Mutations pause during recovery; expired identity requires explicit
platform reauthentication.

For automatic recovery when frame processing resumes during a pending World
entry, see [World entry recovery](docs/world-entry-recovery.md). Ordinary games
keep their existing session caller and failure handling.

For World client/server release admission and host diagnostics, see
[client and server releases](docs/client-server-releases.md). Games need no
additional integration for this policy.

## 1. Project configuration

Enable the plugin and bind the game in `project.godot`:

```ini
[autoload]
PlatformStartup="*res://addons/gamewave_sdk/platform/core/lifecycle/server_startup.gd"
Platform="*res://addons/gamewave_sdk/platform/platform.gd"

[platform_sdk]
server_startup_wss_adopter="res://addons/gamewave_sdk/transport/signaling/startup_socket_profile.tres"
base_url="http://127.0.0.1:9900"
game_id="your-game-id"
auto_connect_transport=false
transport_connect_timeout=10.0
```

`platform_sdk/game_id` is authoritative. Runtime inputs only check consistency;
missing binding returns `GAME_ID_NOT_BOUND`, mismatch `GAME_ID_MISMATCH`.
The installer/templates register the small `PlatformStartup` entry automatically.
It overlaps eligible native managed-server WSS startup with loading; ordinary
gameplay APIs are unchanged. Existing releases need a rebuilt server PCK.
For Godot RPC, add `PlatformGameIntegration` and set:

```text
entry_mode = "auto"
connection_profile = "sdk_managed_multiplayer"
show_lobby = true
```

Choose implemented transport capabilities once in the project/template. The
native Godot game template declares `["udp", "webrtc"]`, maps ENet/WebRTC scripts
and supplies the lobby signaling adapter; its browser entry declares WebRTC only.
Capability `udp` maps to implementation kind `enet`. A server using Godot's
WebSocket multiplayer protocol can instead declare `["ws", "wss"]` and use the
built-in RPC adapter. That protocol is separate from raw WebSocket frames.
Platform SDK does not import optional GameWave transports; see
[transport configuration](transport/README.md) for custom adapters.

| Profile | Behavior |
| --- | --- |
| `sdk_managed_multiplayer` | Install engine peer, connect and dispatch Runtime admission |
| `sdk_managed_transport` (class default) | Connect raw bytes; no engine peer or automatic admission |
| `advanced_materials_only` | Prepare material for an advanced adapter; no `game_started` |

Use the raw default only with an independently defined peer protocol. Changing
the profile alone does not configure an RPC transport or compatible server.

`PlatformGameIntegration` starts the join flow on its own (once, from `_ready()`).
A wrapper that owns the session contract can call `entry.start_session()` to drive
the same flow explicitly: it is idempotent and returns the `initialize_game` result.
Repeated calls return a detached completed result, or `null` while the first
entry is pending; they do not open another join. The
GameSession facade uses it so `GameSession.start()` really starts the controlled
join instead of only subscribing to signals.

| `entry_mode` | Behavior |
| --- | --- |
| `auto` | Join a supplied room, show lobby otherwise; supplied Session prepares connection directly |
| `lobby` | Show lobby for player create/join actions |
| `room_create` | Create room and wait for readiness/host start |
| `room_join` | Join `room_id` and wait for start |
| `room` | Continue an already joined room or its Session |
| `room_auto` | Background room creation/join, automatic Ready and host start when full or after sixty seconds; preserves published minimum and readiness |
| `single` | Return `SINGLE_SESSION_UNSUPPORTED`; not the template's one-player room mode |

For continuous multiplayer games without lobby UI, use the GameWave
`GameSession.start(host, {"player_scene": player})` entry. Configure the game ID,
publish a World release, and provide host identity. SDK resolves that release,
enters its deterministic default world, and connects when the backend runtime is
ready. The template needs no WorldShard/session ID or server startup logic.
Explicitly assigned world/session targets remain advanced overrides. Default
world identity is pinned by the backend and survives publication changes. The
SDK retains the legacy release hash only for older backends without the profile
field. Generic Storage keys stay unchanged; games may opt into shard prefixes. Current backend capacity remains at most 64 players. See the
[minimal session template](../docs/integration.md).

## 2. Gameplay callbacks and readiness

```gdscript
@onready var entry: PlatformGameIntegration = $PlatformGameIntegration

func _ready() -> void:
    entry.game_started.connect(_on_game_started)
    entry.platform_failed.connect(_on_platform_failed)
    entry.returned_to_lobby.connect(_on_returned_to_lobby)

func _on_game_started(context: Dictionary) -> void:
    # Show a waiting screen; wait for authoritative admission/match messages.
    print("Connected session: ", context.get("game_session_id", ""))

func _on_platform_failed(error: SdkError) -> void:
    push_error("Platform failed: %s" % error.code)
    # Offer entry.retry() when error.retryable is true.

func finish_game() -> void:
    entry.return_to_lobby()

func _on_returned_to_lobby(result: SdkDataResult) -> void:
    if result.ok:
        # Finish resetting the gameplay scene.
        pass
```

Both managed profiles publish `game_started` on their connection-success path.
For multiplayer, the engine peer is connected and admission has been requested;
acceptance and match start may still be pending. Neither profile implies
gameplay readiness. `platform_failed` exposes redacted `code`, `message` and
`retryable`; branch on code, not message text.

`return_to_lobby()` returns `SdkDataResult`. When cleanup starts, `.ok` is `true`
and `.data.status` is `"cleanup_started"`; this immediate result does not confirm
cleanup completion. Check `.error.code` after an immediate failure. Repeated
requests coalesce. Stop gameplay sync before requesting return, and wait for
`returned_to_lobby(result: SdkDataResult)` before finishing the reset.

MoveSync/Spawner must initialize before handshake completion:

```gdscript
entry.multiplayer_peer_installed.connect(_on_peer_installed)

func _on_peer_installed(_peer: MultiplayerPeer) -> void:
    if MoveSync.start(self, preload("res://scenes/Player.tscn")) == null:
        push_error("MOVE_SYNC_START_FAILED")
```

Subscribe before connection starts. At this signal the engine owns the peer;
waiting for `game_started` can miss initial entity replay. The subscription, or
`require_peer_installed=true`, rejects custom transports lacking that signal.
Stale installation callbacks are fenced by connection ownership.

## 3. Host identity and initialization

The login host supplies identity, not ordinary gameplay:

```gdscript
var result: SdkDataResult = await Platform.provide_identity(heimdall_access_token, {
    "room_id": target_room_id,             # Optional.
    "game_session_id": target_session_id, # Optional.
})
if not result.ok:
    print(result.error.code)
```

An existing initialization request resumes after authentication. Before such a
request, identity delivery can return `data.status="identity_ready"`.
Only an advanced integration without the entry component calls
`Platform.initialize_game(options)` itself. Options include `entry_mode`, `mode`
(default `multiplayer`), `region` (default `local`), `room_id`, `room_name`,
`lobby_options`, `connection_profile` and `transport_connect_timeout` (0.05–60s).

Lobby WebSocket transport opening and the protocol `hello` share a 10-second
budget after socket-ticket issuance (the HTTP request has its own deadline).
Initial automatic entry retries transient WebSocket failures up to four times,
with delays of 0.5, 1 and 2 seconds. Each retry obtains a fresh one-shot ticket.
Authentication/ticket validation failures return immediately. Closing the SDK,
changing identity or replacing the lifecycle generation cancels further attempts;
the existing lobby recovery worker keeps its own four-attempt budget.
Advanced callers can still pass a connection timeout to the online provider.
`transport_connect_timeout` controls gameplay transport, not the lobby deadline.

The realtime protocol client sends an application `ping` every 15 seconds after
`hello`, awaiting a correlated `pong` within the command deadline (8 seconds by
default). This works in native and Web exports; browser WebSocket protocol
heartbeats alone cannot keep the lobby alive. Missing/invalid pong closes the
socket and enters the existing lifecycle recovery policy. Closing or replacing a
socket stops its timer and prevents late completions restarting it. Suspended
browser tabs may still require recovery because browsers can throttle timers.
Command deadlines use monotonic elapsed time. A long frame before dispatch does
not consume a newly sent command's budget; early engine timer callbacks only
re-arm the remaining original time. Expired replies cannot complete the command
successfully, and the existing recovery deadline is never extended.

The raw profile drives raw auto-connect; the multiplayer profile independently
owns its engine peer.

Managed WebRTC configuration supplies transport scripts and
`signaling_adapter_script`. The SDK binds the current grant capability and its
own lobby provider; caller token/provider substitutions fail closed.
Self-managed WebRTC uses its own signaling contract without an implicit managed
capability request. Gameplay does not read Auth, full grants, tickets or endpoints.

## 4. Public context and observable state

`game_started(context)` exposes public game/session/player/room IDs, `role` and
`transport`. It never exposes tokens, JoinTicket, ConnectionGrant or endpoints.
Use `get()` for optional fields and wait for authoritative game RPCs before input.

```gdscript
var room: Dictionary = Platform.lobby.current_room
var members: Array = room.get("members", [])
var party: Dictionary = Platform.party.current_party
var player_id := str(Platform.game.player_id)
var session_id := str(Platform.game.session_id)
var result: SdkDataResult = await Platform.session.context(session_id)
if result.ok:
    var session: Dictionary = result.data
```

Room snapshots commonly contain `room_id`, `revision`, phase/status,
`game_session_id`, members and metadata. Room and Party changes are available
through their service signals. Session connection preparation accepts
`CONNECTABLE` or `ACTIVE`; a successful query alone is not a game connection.

Advanced lifecycle observation uses `Platform.lifecycle_state_changed` and
`Platform.events.event_published`. The current lobby-loss deferral is specific
to the raw managed path with `net_session.state="transport_connected"`: keep the
game transport, coalesce duplicate loss notifications and queue lobby recovery
after transport completion. It is not a recovery promise for every profile.
WebRTC's preservation of established channels on signaling loss is a separate
transport contract. Events include `lobby_loss_deferred`,
`transport_finished_after_lobby_loss`, `lobby_reconnect_started` and
`lobby_reconnect_finished`.

## 5. Lobby, Party and Chat

These asynchronous methods return `SdkDataResult`. Check `.ok`, then read `.data`
or `.error.code` on failure. At an explicit JSON boundary, `.to_wire()` produces
envelopes such as:

```json
{"ok": true, "status_code": 200, "data": {}}
{"ok": false, "status_code": 409, "error": {"code": "ROOM_NOT_FOUND", "message": "Room unavailable"}}
```

```gdscript
var rooms := await Platform.lobby.list_rooms({
    "game_id": str(Platform.sdk_config.game_id), "region": "local",
})
var created := await Platform.lobby.create_room("My room", {"max_players": 4})
var joined := await Platform.lobby.join_room(room_id)
var ready := await Platform.lobby.set_ready(true)
var started := await Platform.lobby.start_game()
var left := await Platform.lobby.leave_room()
```

`list_rooms` returns `data.rooms`; create/join return `data.room`; start returns
room/session identifiers and room data. Starting does not await a ConnectionGrant;
GameLifecycle observes the room and prepares each member's connection. Leaving
with no current room returns a skipped result. Signals: `rooms_changed`,
`room_changed`, `presence_changed`, `state_changed`.

A room's capacity comes from the published release unless the caller asks for
one: `max_players` (or `max_size`) wins, `PlatformGameIntegration.lobby_options`
supplies it for the default lobby, and otherwise the lobby reads the release's
multiplayer profile and opens the room at the declared maximum. The control
plane accepts nothing outside the release's `min_players`/`max_players` range,
so a release that allows fewer players than four needs no extra configuration
and a request outside the range fails instead of silently resizing.
`Platform.lobby.published_min_players` and `published_max_players` expose the
learned range and stay `0` while it is unknown; the default lobby also uses the
learned minimum for its start button when a room snapshot does not carry the
range. When the service rejects a command and reports only its reason code, the
lobby renders a readable sentence with that code in parentheses, so
`INVALID_ARGUMENT` never reaches the player alone.

```gdscript
var created_party := await Platform.party.create_party(true, 4)
var joined_party := await Platform.party.join_party(party_id)
var left_party := await Platform.party.leave_party()
```

Party results use `data.party`; subscribe to `party_changed`. Leaving with no
party returns skipped. Leaving a room does not leave the party.

```gdscript
Platform.chat.set_game(str(Platform.sdk_config.game_id))
Platform.chat.set_room(str(Platform.lobby.current_room.get("room_id", "")))
await Platform.chat.join_chat()
var history := await Platform.chat.list_chat_history({"limit": 50})
var sent := await Platform.chat.send_chat({"text": "Hello"})
```

`join_lobby_chat(game_id)` selects lobby chat. Chat exposes
`chat_message_received` and `messages` (up to 256, deduplicated by message ID).
Room association normally follows GameLifecycle. Room-chat calls without a room
return `ROOM_NOT_READY`.

## 6. Raw transport (advanced adapters)

The raw profile sends bytes through `entry.send_reliable(packet)` and exposes
`raw_message_received(packet)` / `transport_ready(result)`. Data before raw transport connection is dropped, not buffered. Default raw WebSocket provides
reliable ordered bytes only; the adapter owns its protocol and admission.
`transport_ready` is not gameplay readiness. RPC/MoveSync games use their engine
peer and do not route gameplay through this interface.

Advanced connection preparation is `await Platform.game.prepare_connection(session_id)`.
Keep returned material in the adapter boundary; do not print, persist or forward
it to an untrusted UI. Compatibility `NetSession.send_input` / `fetch_snapshot`
without an injected gameplay transport return `GAMEPLAY_TRANSPORT_UNSUPPORTED`.

## 7. Dedicated Server

The public server entry is `Platform.runtime_server` (`Platform.server` remains
a compatibility alias). It is created for server processes and configured from
startup arguments. Client gameplay must not use server credentials or result files.

```gdscript
var runtime: PlatformServerRuntime = Platform.runtime_server
runtime.player_joined.connect(_on_player_joined)
runtime.player_left.connect(_on_player_left)
runtime.player_rejected.connect(_on_player_rejected)
runtime.roster_changed.connect(_on_roster_changed)
runtime.all_players_joined.connect(_on_all_players_joined)
```

| Type | Fields |
| --- | --- |
| `PlatformPlayer` | `peer_id`, `user_id`, `client_instance_id`, `display_name`, `joined_at_unix_ms` |
| `RosterStatus` | `expected_count`, `joined_count`, `all_arrived`, `expected_players`, `joined_players`, `missing_players` |
| `JoinRejection` | `peer_id`, `code`, `message`, `retryable` |

Use `is_peer_admitted(peer_id)` for input gates and `joined_players()` for a roster
snapshot when a consumer starts late. Subscribe to player events for subsequent
changes. Pending admission generations reject old HTTP results after peer-ID reuse.
Godot managed admission is automatic; gameplay must not redeem the ticket again
with `admit_player()` or trust a client's claimed user ID.

Startup adapters read `transport_listener_config().data.listeners` and, for
WebRTC, `server_signaling_capability().data`, after checking `ok`. The latter
consumes the single-use file and generates the WS/WSS URL from the control-plane
URL, retaining its path prefix and adding `/v1/ws`. Pass the capability to the
Runtime signaling adapter; do not read `runtime.context` in gameplay.
Wait for all listeners, then check `mark_ready_from_transport(server, details)`.
`mark_ready(details)` is the lower-level entry for a host that has independently
established readiness; calling it does not test listeners.

```gdscript
var finished := await runtime.finish_match({"winner_id": winner_id}, "completed")
```

This writes authoritative results and follows configured exit behavior. Client
Session settlement/drain compatibility APIs do not replace it.

## 8. Telemetry and events

```gdscript
monitoring.attach_event_sink(Platform.telemetry)
var result := await Platform.telemetry.emit("game.level_started", {"level_id": "forest-01"})
var local_events: Array = Platform.telemetry.drain_events()
var flushed := await Platform.telemetry.flush()
```

Authentication configures the HTTP batch provider. Set
`platform_sdk/telemetry_base_url` for a separate ingest service; empty means use
the platform `base_url`, not disable uploads. The SDK requests `telemetry:write`
during identity exchange. SDK-owned sessions can renew; host sessions and
host-supplied credentials remain the host's responsibility.

Credential preference depends on the host the batch goes to:

- Control plane (`telemetry_base_url` empty): explicit provider override, the
  session's dedicated ingest token, then the realtime token.
- A separate telemetry host (any `telemetry_base_url` other than `base_url`):
  explicit override, a host-injected ingest credential, then the **identity
  credential** the host supplied through `provide_identity`. A standalone
  telemetry service introspects that identity token at the account service and
  rejects the control-plane ingest token, which is only valid at the control
  plane's own endpoint. The credential belongs to the host, so a rejection
  retains the batch and never triggers a control-plane session renewal; if the
  host rejects it anyway (401), the next attempt falls back to the control-plane
  credentials. It survives a control-plane session invalidation — that is what
  keeps monitoring alive across control-plane restarts — and is dropped when the
  SDK closes, the identity changes, or authentication fails.

`separate_host_event_names` splits the two destinations instead of moving every
event: the listed names upload to the separate host, everything else keeps the
control plane. Keep the split for measurements (monitoring snapshots, client
errors) and leave session facts — `identity_established`, `sdk_state_changed`,
`room_*`, `game_stage_changed` — on the control plane: it resolves
game/session/release attribution against its own session store and marks the
result, while a standalone host only knows the client-reported values. The two
destinations have independent queues, retry backoff and auth handling, so a
stalled telemetry host cannot hold back control-plane events or the reverse.
The split is decided by the declared names, not by when they are declared: the
control plane stays the destination for every event that is not listed, and the
separate host is wired up from the first authentication so a module that lists
its names later (the monitoring snapshots when a session starts) begins routing
immediately. With no names listed yet, every event stays on the control plane —
the separate host is only ever sent the names it declares.

`emit()` first records a local event (`buffered_events`, default 128). Without a
provider it returns `TELEMETRY_UNSUPPORTED`. The upload queue is separate (default
256 events); batch size defaults to 50 and is clamped to 1–50. Missing credentials and HTTP 401 retain batches for renewal; transient errors
use bounded retries. Events capture context when submitted: the current provider
does not wait for missing session/release IDs before attempting upload. Supply
valid context before submitting events that require those identifiers.

`allowed_event_names` defaults to empty, meaning no local name filtering.
The ingest service still enforces its own accepted names. An explicit local list
filters events and returns `data.filtered`; `ok=true` with zero accepted events
is not an upload acknowledgment. Ordinary custom names are not automatically
unsupported in the HTTP provider. `gamewave.monitoring_snapshot` is the monitoring
sink's event; acceptance of other names depends on the deployed ingest contract.

Lifecycle/domain events also flow through Telemetry and
`Platform.events.event_published` with redacted context and increasing sequence.
Telemetry failure does not block gameplay. Background and shutdown flush within
a deadline. Keep credentials and player secrets out of event properties.

Platform SDK 0.3.3 adds automatic `lobby_control_diagnostic` events for sequence gaps, heartbeat
timeouts and socket closes. They capture control generations/sequences and the
current World/NetSession scope, including World entry before a NetSession is
prepared. The built-in WebSocket adapter reports only the numeric close code;
close text, URLs, frames and raw errors are excluded. No additional game wiring
is required.

Client launches also collect passive running-time increments through the same
independent telemetry queue. See [client running time](../docs/playtime.md) for
single-player hosts, lifecycle rules and delivery limits. No Loomix duration
report or game-owned timer is required.

## 9. Errors, return and shutdown

Check `ok` before `data`. Public `platform_failed` codes include `AUTH_REQUIRED`,
`AUTH_EXPIRED`, `ROOM_NOT_FOUND`, `JOIN_TICKET_EXPIRED`, `JOIN_TICKET_CONSUMED`,
`CONNECTION_CANCELLED`, `TRANSPORT_FAILED`, `TRANSPORT_UNSUPPORTED`,
`GAME_ID_MISMATCH`, `GAME_ID_NOT_BOUND` and `INTERNAL_UNAVAILABLE`. Direct service
results may retain more specific backend codes. Retry only when the public error
allows it; cancellation belongs to the lifecycle that replaced the operation.

`await Platform.shutdown(reason, timeout_seconds)` returns the committed close
result. `data.timed_out` distinguishes deadline expiry from completed cleanup.
Timeout or node removal during pending shutdown, before cleanup completes,
persists `clean_exit=false`; late cleanup, reattachment and freeing cannot
change that decision. Concurrent
cleanup and `exit_reason` use the first caller's reason. A subsequent SDK startup
reports `previous_run_detected`. A closed result alone does not prove clean exit.

## 10. Unsupported compatibility APIs

These methods return an unsupported Result; they are not alternative gameplay paths:

```text
Platform.launch.prepare()
Platform.asset.get_manifest() / prefetch()
Platform.matchmaking.enqueue() / watch()
Platform.session.create() / submit_input() / snapshot()
Platform.session.settle() / begin_drain()
Platform.benchmark.mark()
```

The integration's input/complete compatibility methods are also not
implemented gameplay protocols. Use MoveSync or game-specific RPCs for gameplay
and server `finish_match()` for results. Do not add forwarding wrappers to make
unsupported methods appear implemented.

## 11. World state and typed contracts

World games use `await Platform.world.enter(shard_id, options)`,
`refresh_snapshot()` and `leave()`. Enter and refresh return `SdkWorldResult.data: WorldSnapshot`; leave returns
`SdkDataResult` with extensible diagnostics. Platform SDK operation results extend
`SdkResult`: read `.ok`, `.status_code`, nullable `.error: SdkError`, and the
concrete subclass's `.data`. Check `.ok` before reading a successful payload.
Error fields are `.code`, `.message`, `.details`, `.retryable`, `.http_status`
and `.reason`. An unfinished operation has a `null` result, not an empty object.

| Result subclass | Concrete payload |
| --- | --- |
| `SdkDataResult` | `Dictionary` for JSON service bodies, options and diagnostics |
| `SdkConnectionResult` | `ConnectionContext` |
| `SdkAdmissionResult` | `AdmissionCredential` |
| `SdkWorldResult` | `WorldSnapshot` |
| `SdkConnectPlanResult` | `ConnectPlan` |

Use `SdkDataResult.success(data)` / `.failure(code, message)` for JSON results.
Domain results use their concrete `(payload, status_code, error)` constructor;
a successful domain result requires a payload. `copy()` retains the concrete
result type and detaches owned records and diagnostics. Serialize explicitly
with `to_wire()` only at a JSON or diagnostic boundary.

The optional GameWave `GameSession` facade uses independent local records:
`SessionOperation.completed`, `result()`, `GameSession.on_failed` and `error()`
expose `SessionResult`. Read `.ok`, flat `.code` and `.retryable`, and `message()`;
there is no `.error` or `.data` wrapper. Pending or cancelled operations have a
`null` result. `on_authenticated`, `on_ready` and `context()` expose
`GameSessionContext`; `context()` is `null` before any context arrives.
`connection_status()` returns `ConnectionStatus`. These records do not inherit
`SdkResult` or require the Platform addon. `PlatformGameIntegration.game_started`
still carries an extensible Dictionary, while its failure and cleanup signals
use `SdkError` and `SdkDataResult` as shown above.

Advanced `prepare_connect_plan()` returns `SdkConnectPlanResult` with a flat
`ConnectPlan` payload: `.status`, `.revision`, `.handle`, `.metadata`,
`.credentials`, `.network_capability`, and nullable `.fallback`. Handles,
metadata and credential summaries have typed named properties. Extensible
capability documents remain redacted JSON. Plan status is not repeated inside
the handle. Plan revision `-1` means no producer revision; GameSession rejects
older supplied revisions before replacing its cached plan and returns detached
views from `connection_plan()`.

This changes GDScript source contracts. Migrate callback parameters and result
access together: `.get("ok")` becomes `.ok`, error key chains become
`.error.code`, `.duplicate(true)` becomes `.copy()`, and
`plan_result.data.connect_plan` becomes `plan_result.data`. The terminal
`returned_to_lobby` signal carries `SdkDataResult`; its `.ok` indicates cleanup
success. `platform_failed` carries the redacted `SdkError`. Backend HTTP,
WebSocket, admission and game RPC wire formats are unchanged. Nested ticket
objects in raw grant JSON still use explicitly serialized envelopes.

Confirmed state and change notifications use `WorldSnapshot`:

Advanced platform integrations can use
`await Platform.world.enter_game(game_id, options)` to resolve and enter the
default published World. It returns `SdkWorldResult`, as does explicit
`Platform.world.enter(world_shard_id, options)`. Optional `release_id` pins the
release, and `world_shard_id` overrides the default ID after release validation;
missing publication, non-World metadata and invalid release metadata fail
visibly. The default ID is `default-` plus the SHA-256 hex digest of
`JSON.stringify([game_id, release_id])`. Membership and runtime startup still use
the existing backend World entry; no new backend command is required. This is a
client selection convention, not an allocation or load-balancing guarantee.

```gdscript
func _ready() -> void:
    Platform.world.snapshot_changed.connect(_on_world_snapshot)
    _on_world_snapshot(Platform.world.current_snapshot)

func _on_world_snapshot(snapshot: WorldSnapshot) -> void:
    if snapshot == null:
        return # No confirmed World membership.
    print(snapshot.world_shard_id, snapshot.revision, snapshot.runtime_ready)
    for member: WorldMember in snapshot.members.values():
        print(member.user_id, member.client_instance_id)
```

`current` is the same typed snapshot view. Getters and signals return detached
copies, including members and map lists. Mutating them does not alter SDK-owned
state. Leave publishes `null`; replace `.is_empty()` checks with `== null` and
Dictionary field reads with typed properties. `members` is a
`Dictionary[String, WorldMember]`; `maps` is `Array[String]`. The public projection
includes definition/release identity, allocation/runtime status, epoch/readiness,
operation/failure/outcome, observation and runtime-lease timestamps. It excludes
server assignment credentials and grants. Invalid responses retain confirmed
state and return `WORLD_RESPONSE_INVALID` without a snapshot event.

Managed server RPC admission owns World Visit registration and confirmed ACTIVE
before publishing `player_joined`. The runtime reporter renews nonterminal Visits
independently of client lobby connections. Disconnect/kick removes gameplay first,
then confirms CLOSING, game persistence and CLOSED. Late admissions are registered
and closed without admitting a departed/reused peer ID. `SessionServer.start()`
uses this automatically for both ENet and WebRTC; games do not send heartbeats.

A game with persistent state can install one optional pair of hooks before
admission. The continuous-session template does this inside its Storage binding:

```gdscript
var configured: SdkDataResult = Platform.runtime_server.configure_world_persistence(
    _prepare_player, _save_player)

func _prepare_player(player: PlatformPlayer, visit_id: String) -> SdkDataResult:
    # Load game state using the server-owned player identity before ACTIVE.
    return SdkDataResult.success()

func _save_player(player: PlatformPlayer, visit_id: String) -> SdkDataResult:
    # Persist the last captured game state after CLOSING; await actual receipts.
    return SdkDataResult.success()
```

These no-op bodies illustrate the signatures, not persistence implementation.
Callbacks may await, must return `SdkDataResult`, and must fence their own late
game mutations. Neither a freed callback nor failed/unknown persistence falls
back to success. With no hooks, there is no game-specific persistence obligation;
the runtime still seals/checks SDK record writes (the map checkpoint) and drains
SDK Storage/leaderboards.
Capture departing entity state in `player_left` before entity removal, retaining
it by Visit identity for the save callback. Reused peer IDs are not Visit keys.

World KV is removed from the SDK: `world_kv_get` / `world_kv_set` and their
public variants no longer exist; use Storage. `world_visit_id(peer_id)` returns an
admitted peer's Visit ID, which the map checkpoint binds its writes to. `remove_player(peer_id, code, message)`
ends an admission that gameplay refuses or abandons (a map entry that cannot
complete, a client that never reports readiness): it disconnects the peer and
then departs it through the ordinary path.

`world_drain_requested` and `current_world_drain()` expose detached `DrainCommand`
views for observation. The default owner stops admission/gameplay, waits for
pending admissions and all confirmed saves/closures, drains persistence, then
ACKs and writes `world_drained` with the matching operation ID/outcome before
`finish_match` exits. Unknown saves continue to block successful drain even after
backend Visit expiry. Result delivery, Host drained receipt and provider release
are Runtime Host/backend responsibilities; ACK alone is not completion.
`world_session_failed(SdkDataResult)` reports unsuccessful lifecycle work.

Advanced manual adapters may still use `register_world_visit`, transition/KV and
`acknowledge_world_drain` helpers; they must supply their own full owner and must
not duplicate the default RPC-driven lifecycle. `retire_transport()` / hard stop
is local cancellation, not confirmed remote departure or successful drain.

SDK-internal connection material uses `ConnectionContext`, `JoinTicket`,
`ConnectionEndpoint`, `RuntimeBinding` and `AdmissionCredential`. Local Visit
records use `WorldVisit`/`VisitReport`. Games using managed multiplayer do not
assemble these objects. Advanced adapters migrating internal access use typed
fields (`net_session.ticket.token`, `connection_context.connection_attempt_id`),
and test absent material with `== null`. World control/Visit/KV adapters now take
`RuntimeBinding` in `configure()`; JSON decoding must succeed before configuration.
A core binding needs session ID, runtime ID and a positive integer epoch; runtime
admission additionally requires the complete allocation and release binding.

| Previous source access | Typed access |
| --- | --- |
| `snapshot.get("world_shard_id")` | `snapshot.world_shard_id` after checking `snapshot != null` |
| `snapshot.is_empty()` | `snapshot == null` |
| `net_session.ticket.get("data", {}).get("token")` | `net_session.ticket.token` after a null check |
| `connection_context.get("connection_attempt_id")` | `connection_context.connection_attempt_id` |
| Flattened context endpoint/ticket aliases | `connection_context.client_endpoint` / `join_ticket` |
| Dictionary drain-command callback | `func _on_drain(command: DrainCommand)` |
| Dictionary World adapter binding | Decode with `RuntimeBinding.from_wire()`, reject `null`, then configure |

These are source API changes for consumers of those typed views/internal adapter
signatures. Migrate signal callbacks and re-import projects to register new types.
Ordinary `GameSession`/`PlatformGameIntegration`, RPC names and JSON field names
remain unchanged; the change requires no backend upgrade or new client/server
wire version. Records are serialized with `to_wire()` only at transport/HTTP/RPC
boundaries. Required identities, field types and integral generations are
validated there; malformed values are rejected instead of silently coerced.
Optional legacy endpoint/ticket aliases remain supported. Never serialize a
RefCounted object implicitly or forward internal credentials to gameplay/UI.

A context declaring a transport endpoint must include nonempty attempt/runtime
IDs, a positive runtime epoch, an explicit nonnegative lifecycle generation,
and matching positive context/JoinTicket generations. The lifecycle layer owns
its generation and validates ticket material before decoration. Missing fields,
fractional values or disagreeing ticket generations are rejected; a partial
context has no connection key. `client_endpoint` and its legacy `endpoint` alias
must describe the same decoded endpoint. `endpoints[]` may list separate
capabilities, but declarations within each descriptor must normalize to one kind.
WebRTC uses signaling, never a UDP/WS gameplay URL. Raw transport and managed
Godot peer setup revalidate the complete scope before using it. Bare token-only
custom `connect_session()` adapters remain separate from managed transport setup.
Serializing an uninitialized context yields an empty ticket descriptor and cannot
turn it into a valid managed grant.

## 12. Related documentation

- [Server-only cloud Storage](../docs/storage.md): generic game KV,
  asynchronous results, explicit recovery and bounded final saves. The unused
  client checkpoint prototype has been removed.

[Platform transport](transport/README.md) covers advanced adapters. Repository
documents and examples outside the addon are not part of the standalone addon archive;
read the template's own README/AGENTS when working from a template package.

## Explicit server initialization

New Match releases declare GameplayReady `1.0.0`. Once the initial scene,
rules and required state are ready, call
`Platform.runtime_server.mark_gameplay_ready()` and check `result.ok`.
Listening or admitted-player counts do not trigger this signal; it must work
with no players.

## Game Config owner panel and shared reads

GameWave hosts provide the owner editor in their platform widget. Neither
the advanced integration node nor the default `GameSession` entry mounts a
duplicate parameters launcher. An advanced standalone host without that widget can
explicitly bind the retained `GameConfigPanel`. `Platform.game_config` owns the editor draft,
permission and save operation. `Platform.runtime_server.game_config` loads and
watches authoritative values; games apply a typed `GameConfigSnapshot` and call
`mark_applied(revision)` at their chosen gameplay boundary. Both client and server
read runtime values with `Platform.game_config.get_value(key, default_value)`;
`snapshot()` and `values_changed` expose the detached complete read revision.
SDK replicates snapshots to admitted peers independently of owner permissions;
the getter never reads an unsaved editor draft. See
[Game Config](../docs/game-config.md) for the complete contract and example.

## Typed Storage views and Player composition

Storage stores return `SdkStorageResult` (extends `SdkDataResult`) with nullable
`SdkStorageRecord`, revision, value and receipt IDs. Existing `.data` consumers
and Dictionary update callbacks remain compatible. The optional GameWave
[GamePlayer](../docs/storage.md) composition provides verified account-bound
handles and admitted online state; Platform Storage still owns auth/HTTP/CAS.
Match persistence adds optional `MatchInfo.persistence_requested`, default false
on older wire views. Standard Runtime supports one `bind_match_save(callback)`
before initialization. The hook's error joins the final persistence summary;
it cannot rewrite the whole-game outcome or claim a durable result receipt.

Automatic Match room formation hands off only an assignment. Its sixty-second
formation wait is separate from the 180-second allocation wait for host/guests.
`await Platform.return_to_lobby_completed()` returns the final owned cleanup
result; return_to_lobby keeps its legacy kickoff semantics. Session match_result
returns typed MatchReceipt evidence that must bind to an observed MatchInfo
before runtime-bound publication.


### Local debug instance identity

The third optional argument of `Platform.runtime_client.request_admission(display_name, local_user_id, local_client_instance_id)` carries the launch generation of a debug client, for example `preview-client-42`. The SDK passes this field in the existing debug admission credential, and the authoritative `PlatformPlayer.client_instance_id` returns the original value. When it is omitted, the older per-peer assignment is kept. The player `user_id` stays the same; a restart uses a new instance identifier. The field is enabled only for debugging without formal credentials and is not an authentication identity or a credential of the production protocol. An older SDK ignores this debug field and cannot confirm room entry for a host that requires generation isolation, so the host must use a template and SDK that include this capability.

## Optional lobby connection acceleration

Operators can enable the [browser lobby H2 gateway](docs/lobby-h2-gateway.md)
after deploying an independent compatible TLS entry. It is disabled by default
and preserves the original API, authentication, readiness and recovery paths.

## Web host menu integration

The existing Web bridge automatically accepts a version 1 `gamewave:overlay-connect`
message from the exact parent Window and an allowed host origin. No game code or
new project settings are required. Its opaque `channel_id` scopes UI events to
that frame. It reports only `escape`, `focus` and a throttled top-left `reveal`
intent through `gamewave:overlay-event`; it never sends general keyboard input,
account credentials, chat messages or World authority. Once connected, Escape is
reserved for the platform menu and releases pointer lock. Without a connected
host it retains the game's existing Escape behavior. Reinstallation and teardown
remove all UI event listeners. This does not pause multiplayer simulation.

A platform must validate source Window, exact origin, version and channel before
handling these UI events. Existing exported games require an SDK upgrade and
re-export for Escape inside a cross-origin iframe; the platform's visible/touch
menu trigger remains usable with older builds. Browser-reserved Escape behavior
for fullscreen/pointer lock still applies; use the platform's fullscreen control
to keep its whole game surface and menus in the same fullscreen element.

The Window has one active bridge listener. Each installation owns a distinct
cleanup identity; destroying an older Node cannot remove a newer installation.
Retained callbacks from a retired installation become inert. This ownership
fence is resource management, not an identity or gameplay grant.

The legacy `gamewave:launch-context` envelope has no host-provided nonce or
expiry. It still requires the trusted parent and bound game, rejects duplicates
within a generation, and permits a trusted-parent relaunch after explicit reset.
Do not claim cryptographic replay protection for that compatibility envelope.
New `gamewave:init` requests retain consumed nonces across resets; launch-ticket
consumption and credential revocation remain server responsibilities.


### Advanced World lookup failures

Ordinary games continue to use GameSession; these codes describe retained
advanced host/provider contracts and may surface through its failure result:

- `WORLD_SELECTION_INVALID`: the host selection does not match its bound game,
  release or World. Correct the selection before launching; do not drop its scope.
- `WORLD_RELEASE_REQUIRED`: fix the missing release binding before World entry.
- `WORLD_ARGUMENT_INVALID`: supply the required World/release identifiers or
  supported values, rather than retrying the same malformed request.
- `ONLINE_PROVIDER_UNSUPPORTED`: the configured provider lacks the requested
  World operation. Use a supported provider without bypassing admission.
- `WORLD_REQUEST_CANCELLED`: the request owner retired. Discard its late result.
- `CONNECTION_TIMEOUT`: World lookup or grant readiness exceeded its bounded
  attempt. Retry from a fresh active attempt; never reuse an expired grant.


Retained custom providers may implement `send_world_command(operation, payload)`
for ordinary World snapshots, including control-channel recovery. The SDK keeps
that call shape. Placement opts into an alternate response shape and needs the
extended third `response_key` argument; an older provider returns
`ONLINE_PROVIDER_UNSUPPORTED` before dispatch rather than receiving an invalid
call or interpreting a placement receipt as a snapshot.
The runtime adapter forwards this capability check to its retained provider;
unsupported placement leaves the current World and pending request owner intact
without resolving a target or sending a command.
