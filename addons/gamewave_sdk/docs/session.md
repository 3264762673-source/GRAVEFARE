# Join, run and leave a game

For a complete runnable caller with a map, two 3D characters, default controls
and optional saves, start with [First 3D game](first-3d-game.md).
It is a documentation example, not another project template.

Use `GameSession` on the client and `SessionServer` on the authoritative server.
Both receive the same synchronized player scene. Use server-side `GamePlayer`
for verified identity and data; it is not the visible player body.

**Before starting:** follow the [platform integration guide](integration.md).
A matching template supplies SDK dependencies, autoloads and project settings.
A session spans a player's visit, including multiple local rounds; it is not
one round. Existing platform-assigned games use the [Match guide](match.md).
New projects start from the registered `godot-session` World template.
Sessions include [automatic inactivity departure](#inactivity-departure).

Resource preparation supports both threaded and single-threaded builds. The SDK
owns its cleanup across cancellation and departure; games need no extra loading
or worker-lifecycle code.

Default World entry automatically waits through a known pre-issuance readiness
race within its original startup budget. Games keep the same `GameSession.start`
call; no manual retry button or direct connection API is needed. An explicitly
selected server generation, identity change, cancellation, unknown request outcome
or post-issuance failure remains terminal.

When a synchronized player scene is configured, World entry also prepares its
SDK synchronization scripts during the pending entry operation. This creates no
player or network peer and does not advance readiness. Cancellation retires a
queued preparation; an already started resource load is collected by the scene
tree. Keep the same `GameSession.start` call and normal failure handling.

The SDK client entries load shared contracts without loading the dedicated
server implementation. The existing client and server entry calls are unchanged;
a dedicated server resolves its implementation before starting its existing
lifecycle. Player presentation bindings still receive verified player
profiles, and resident RPC names, arguments and authority checks are unchanged.
Re-export the game after upgrading the SDK to include this startup change.
Game-owned entry scripts must preserve this boundary too; upgrading the SDK does
not rewrite an existing game's source. Follow the matching template and the
client startup check below.

When MoveSync is enabled, the session also owns clock cleanup if synchronization
startup fails before the runtime finishes mounting. Closing or timing out that
session retires its clock before a fresh entry; game code needs no Netfox stop
call. Correct invalid startup configuration, close the failed session, then use
`GameSession.start` again. Repeated cleanup of the old session does not stop the
replacement session's clock.

## Start with the template

In an initialized `godot-session` project, `client/session_root.gd` already owns
client/server startup, ready/failure handling and departure. Keep that owner;
edit `game/Player.tscn` and `game/player.gd` for your content. Its optional UI is
in `client/session_hud.gd`. Do not add a second startup script beside it.
The HUD is added under the `HudLayer` `CanvasLayer` of `scenes/Main.tscn`, so a
`Camera2D` or `Camera3D` the game adds does not move it. Its Join, Leave and Settings
buttons use `focus_mode` none, so Space and Enter during play do not press them; keep
that on any button that stays visible while the player controls a Character. Server
rule nodes get the `SessionServer` that `session_root.gd` keeps from
`SessionServer.start()`, see [Server rules over live
Characters](../session/README.md#server-rules-over-live-characters).

The default player is an inert placeholder. Two ready clients and an admitted
population of two prove the initial connection; movement requires your player
implementation or [Character](character.md).

### Report the first playable frame

In the client branch of `client/session_root.gd`, keep
`GameWave.set_play_state(GameWave.PlayState.WAITING)` in `_enter_tree()` before
any `await`. Platform retains a cold-launch state reported before
`Platform._ready()` creates its observer; repeating it at the start of
`_ready()` remains safe for compatibility with older SDK versions. Both precede the first
draw, including in 2D. Stay in `WAITING` on failure, while offering
retry and throughout retry. The template reports `PLAYING` once the session and
local player are ready and `gameplay_input_blocked()` is false. Include your
opening curtain, required save restore or other input locks in that check.
Warmup and `on_ready` can finish in either order. A [Player3D](character.md#loading-and-scene-changes)
can still be waiting for activation after `on_ready`. If a panel later blocks
input, the template reports `INPUT_BLOCKED` until gameplay resumes.

Call `session.leave()` before returning to `WAITING` so the last effective
interval ends as `stopped`. See [PlayState and `first_playable_frame`](playtime.md#first-playable-frame)
for how the SDK checks a draw and how to handle scene exit.

### Keep client startup independent of server implementations

The shared entry keeps its server reference as `Node` and loads the public
SessionServer script only inside the dedicated-server branch. Keep concrete
server types, game save adapters and authoritative rule scripts in server-only
scripts. A top-level preload or type annotation in a shared script still parses
that dependency, even when its method is called only on the server. Do not move
the same unnecessary load to a later client callback.

In multi-system games, apply the same boundary to shared scenes (`Main.tscn` and
its subscenes) and shared autoloads:

- **Do not statically attach server-only rule scripts in shared scenes**: Godot
  parses and compiles every `[ext_resource]` script referenced by a scene when
  clients load it, even if the node never runs on clients. Keep only client
  nodes and minimal `@rpc` endpoints statically attached in shared scenes.
- **Mount server-only systems dynamically on the server branch**: Keep
  server-only rule scripts (scripts with no `@rpc` methods) as path entries and
  instantiate them with `load()` inside the dedicated-server branch before
  `SessionServer.start(...)`, symmetric to dynamically loading client-only UI
  scenes on clients:

```gdscript
const SERVER_SYSTEMS := [
    {"parent": "Systems/Combat", "script": "res://systems/combat/server/combat_server.gd"},
    {"parent": "Systems/Economy", "script": "res://systems/economy/server/economy_server.gd"},
]

func _mount_server_systems() -> void:
    for spec: Dictionary in SERVER_SYSTEMS:
        var parent := get_node(spec.parent)
        var script := load(spec.script) as Script
        var node: Node = script.new()
        node.name = "Server"
        parent.add_child(node)
```

  Because dynamically mounted server nodes enter the tree during the entry
  node's `_ready()`, their `_ready()` runs after static client/RPC children;
  client and RPC `_ready()` methods must not assume sibling server nodes exist
  at that point.
- **Keep `@rpc` endpoints lightweight and path-matched**: Nodes that declare
  `@rpc` methods must remain statically present on both client and server at
  identical scene-tree paths. Keep those scripts thin and isolate heavy
  authoritative rules, storage helpers and server-only utilities behind them in
  server-only scripts.
- **Keep shared autoloads and signal buses server-free**: Do not `preload()`
  scripts under `server/`, reference server-only helper classes, or annotate
  shared autoload properties/signals with `SessionServer` or `GamePlayer`. Place
  shared wire contracts and constants in a shared folder imported by both roles.

WorldPersistence keeps the same progress RPC node on both roles. The template
installs the game's save adapter only on the server; the client retains progress
requests, status signals and failure handling. Server binding still validates the
concrete authority before accessing it. Server functionality and exported source
files remain available; this is a startup-loading boundary.

After changing the entry scene, shared scripts, autoloads or player scene, run
`python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"` in the generated
project after import. The template release builder also checks the actual Web
and native PCKs before replacing a previous release. The check starts the real
main scene in a fresh native Godot process, observes its initial startup frames
and rejects cached dedicated authority implementations or scripts under `server/`.
It does not press Join, prove arbitrary later code paths, measure browser latency
or remove server files from the client download. Extend the game checks when
adding another deferred entry path. The template README owns export commands.

## Minimal lifecycle caller

For an existing game, after applying the template's configuration, the following
is a complete minimal entry script. Attach it to the root Node of your entry
scene. Assign its exported `player_scene` in the Inspector to your synchronized
PackedScene on both builds. It logs status rather than adding a UI or persistence.
The template's direct-mode arguments also work with this caller.

```gdscript
extends Node

@export var player_scene: PackedScene
var session: GameSession
var server: Node
var leaving := false
var playable := false
var server_mode := OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()

func _enter_tree() -> void:
    if not server_mode:
        GameWave.set_play_state(GameWave.PlayState.WAITING)

func _ready() -> void:
    if not server_mode:
        GameWave.set_play_state(GameWave.PlayState.WAITING)
    get_tree().auto_accept_quit = false
    if player_scene == null:
        push_error("Assign the synchronized player scene")
        get_tree().quit(1)
        return
    if server_mode:
        server = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {"player_scene": player_scene})
        if server == null:
            push_error("Server startup failed; inspect the SDK error log")
            get_tree().quit(1)
            return
        server.listening.connect(func() -> void: print("Server listening"))
        server.failed.connect(_show_failure)
    else:
        join_game()

func join_game() -> void:
    if is_instance_valid(session):
        return
    session = GameSession.start(self, {"player_scene": player_scene})
    if session == null:
        push_error(GameSession.last_start_error())
        return
    session.on_failed.connect(_show_failure)
    session.online_count_changed.connect(func(count: int) -> void:
        print("Players: ", count))

func _process(_delta: float) -> void:
    if leaving or not is_instance_valid(session) or not session.is_ready():
        return
    var player := MoveSync.mine()
    var ready_now := player != null
    if player is Player3D:
        ready_now = player.is_gameplay_ready() and not player.dead
    if playable == ready_now:
        return
    # This minimal game has no further loading or input lock.
    playable = ready_now
    GameWave.set_play_state(GameWave.PlayState.PLAYING if playable else GameWave.PlayState.WAITING)
    if playable:
        print("Ready; gameplay can begin")

func _show_failure(result: SessionResult) -> void:
    if not server_mode:
        playable = false
        GameWave.set_play_state(GameWave.PlayState.WAITING)
    push_error(result.code + ": " + result.message())

# Call from your input owner; fields must match the player scene's input schema.
func submit_input(values: Dictionary) -> Error:
    if not playable or not is_instance_valid(session) or not session.is_ready() or leaving:
        return ERR_UNAVAILABLE
    return session.set_input(values)

# Connect a Leave button to this method; await it before changing entry scenes.
func leave_game() -> void:
    if leaving or not is_instance_valid(session):
        return
    leaving = true
    playable = false
    var departure := session.leave()
    GameWave.set_play_state(GameWave.PlayState.WAITING)
    var ended: SessionResult = await departure.wait_for_result()
    if ended == null:
        push_error("Departure result unavailable")
    elif not ended.ok:
        _show_failure(ended)
    session = null
    leaving = false

func _notification(what: int) -> void:
    if what == NOTIFICATION_WM_CLOSE_REQUEST:
        if leaving:
            return
        if is_instance_valid(server):
            server.stop()
        else:
            await leave_game()
        get_tree().quit()

func _exit_tree() -> void:
    if is_instance_valid(session):
        session.close()
    if not server_mode:
        GameWave.set_play_state(GameWave.PlayState.PLAYING)
```

Expected result: the server prints `Server listening`; each client prints
`Ready; gameplay can begin` and population changes. `submit_input` refuses input
before readiness. Leave retires the local session and reports any departure
failure. Rejoin by calling `join_game()` after `leave_game()` has completed.
Replace log messages with visible status/retry controls in the actual game.
This caller omits saving: use the template's save-aware shutdown when adding
[World persistence](world-persistence.md).

Native window-close requests also reach the SDK's application lifecycle. It
waits for the registered gameplay departure before shutting down platform
services. If your close handler already called `leave()`, the SDK waits for
that operation or uses its result if it already finished. Calling `close()`
alone does not confirm departure. Repeated notifications do not restart
the twelve-second exit budget. A failed or timed-out departure stays
unconfirmed and the SDK records an unclean exit. Do not call
`quit()` or remove the entry scene before the awaited result. Programmatic
`get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)` follows
the same ordering. A replaced gameplay owner retires the old exit request.
The SDK captures that owner before notifying exit observers, so a replacement
created by an observer is not a target of the previous window-close request.
Browser tab destruction and forced process termination cannot provide this
native window-close guarantee.

When a negotiated native or embedded Host exit commits for the current
session, the SDK closes that local session without reporting a connection
failure or starting recovery. Continue to listen to `on_failed` for actual
session failures; do not filter `CONNECTION_CANCELLED` based on a pending
exit intent. A successor registered during the exit intent is not closed
by that old request, even before its default entry is created; its Web
render loop stays active if the old request is refused. No additional `leave()` call is needed for the Host-owned
World departure. An exit receipt of `drained` describes SDK cleanup and
delivery, not server-side departure or a save receipt. The original Host
deadline and refusal/timeout results still apply.

## Identify a player on the server

Inside a server RPC handler, resolve the actual sender before accessing data:

```gdscript
var player := server.player_for_peer(multiplayer.get_remote_sender_id())
if player == null:
    return
print(player.display_name)
```

Resolve again on each request: connections can end and peer IDs can be reused.
The returned player's `connection_id` identifies the admitted peer you just
resolved, including the first RPC after local ENet rejoin. An account handle can
be shared by multiple connections: resolve again after an await or another
connection's lookup before using its connection ID to reply. This guarantee does
not require a `save_player` callback or a later chat/inactivity update.
In a World, repeated account/peer lookups reuse the current `GamePlayer` without
copying the online roster. You do not need a game-owned player cache or a new
setting. `server.players()` remains an explicit detached roster listing.
Validate your game rules before granting a reward or changing a value. A supplied
account ID, display name or visible character is not authorization.
[Storage](storage.md) shows complete player-data read/write handling.

## Find the local Character on the client

`GameSession.player_added(player_id, character)` fires once per visible Character
after READY. The id it passes is the **peer ID** (the same id MoveSync's
`character_added(peer_id, node)` passes), not the account ID, although the
parameter is named `player_id`. `GameSessionContext.player_id` is a different value, the
game-scoped player identity string (stable across connections); never compare the two. The local Character is the one whose id equals
`multiplayer.get_unique_id()`; `MoveSync.mine()` returns it too, or `null` before
it has spawned. Client, in the script that owns `session`
(`client/session_root.gd` in `godot-session`), after `GameSession.start()`:

```gdscript
var local_character: Node

func _on_player_added(player_id: int, character: Node) -> void:
    if player_id == multiplayer.get_unique_id():
        local_character = character

# In join_game(): session.player_added.connect(_on_player_added)
```

## Handle connection and departure failures

A client/server schema mismatch reports non-retryable `SYNC_SCHEMA_MISMATCH`
through `on_failed` and a pending `start_operation()`. Load compatible builds
before retrying; reconnecting the same builds cannot repair their schema.
The existing `_show_failure` caller receives this typed `SessionResult`.
Its error names both schema fingerprints. A managed server prints one
`{"event":"gamewave.sync_schema_v1", ...}` line with its `game_id`, verified
`release_id` and legacy MoveSync `fingerprint` (`none` without movement data or
server entities) when it starts listening, independently of the log level, so a
client error's remote fingerprint traces to the server release. Typed sessions
have their own catalog handshake and print no such line.

World entry can also fail with `WORLD_CLIENT_RELEASE_MISMATCH` before gameplay.
Wait for the owner to finish updating the World, then refresh the client. A new
public client does not replace a running World automatically. The same `on_failed`
handler reports this failure; games need no version-comparison or retry code.

For platform-enabled multi-region releases, region selection and recovery are
automatic. If no region is reachable, entry fails; show the error and let the
player retry. Games do not configure probes or handle routing tokens.

The initial multiplayer credential request has a default 15-second timeout.
On both Web and native, separate multiplayer-profile and
region-list reads use the normal HTTP timeout (fifteen seconds per request by
default), without an additional shared regional limit. Native automatic selection
uses independent WebRTC probe connections when the platform offers them and the
project includes the template's native WebRTC dependency. Each point discards one
warm-up and measures one echo; a lost measured echo may retry once on that same
connection. Older services or projects without that dependency keep UDP
discovery, with the same one-warm-up/one-measurement sequence. The platform
currently offers at most two points per region; longer valid lists are accepted
by the SDK. Probe budgets remain subject to cancellation and the overall session
startup deadline. Games need no new calls or settings.

Directory proofs use the positive integral lifetime returned by the platform,
including the time spent obtaining them. Login hints and later renewals use the
same rule. A short lifetime renews proportionally earlier; an expired proof never
becomes fresh just because a delayed response arrived. The platform still decides
proof authorization and expiry. A proof exhausted before entry reports
`NETWORK_REGION_DIRECTORY_STALE`; show the failure and allow the player to retry.
Directory lookup failures keep `NETWORK_REGION_DIRECTORY_FAILED` (and `404` keeps
`NETWORK_REGION_PROTOCOL_UNSUPPORTED`) while preserving the observed HTTP status
and any `Retry-After` guidance for lifecycle retry decisions without exposing
credentials, headers or response bodies.

On Web, initial region selection waits while the game page is hidden. If the
browser records a background interruption during selection, the SDK can repeat
its initial reads once after returning to foreground. Games need no visibility
listener or timeout adjustment. The session's startup timeout still applies;
if it fails or closes, use the existing failure handler and start a fresh session.

Initial authentication also recovers once when a local frame-processing gap of
at least ten seconds exhausts the default HTTP budget. The SDK retires the old
request before requesting fresh initial credentials on the next frame. This
does not repeat World entry, gameplay or Storage commands. Explicit HTTP timeout
or deadline options retain their strict behavior, and the session's overall
startup deadline, cancellation and identity ownership remain authoritative.
Games keep the same `GameSession.start()` call and failure handler; no visibility
listener, timeout increase or game-owned authentication retry is required.
Cancellation (`REQUEST_CANCELLED`) or a replaced identity (`AUTH_CANCELLED`)
remains terminal for that initialization owner.

The SDK also owns control-command deadlines. Loading work before a command is
sent does not consume its response budget, including a heartbeat probe. Games
need no keepalive timer, timeout adjustment or copied SDK patch for long frames.

For an established World, the SDK retains gameplay during a brief control-service
restart and restores control from an authenticated snapshot of the same World,
release, runtime epoch and player Visit. If the fast retry window is exhausted,
healthy gameplay continues while low-rate background control probes run. Ordinary
platform commands stay paused until that snapshot is accepted. Only an explicit
authority/scope refusal or an independent gameplay failure ends the old session. Games need no reconnect handler or additional calls. This does not
promise recovery after the gameplay server or network itself becomes unavailable;
handle a reported failure with the existing session failure handler.

Enable gameplay only while `session.is_ready()` is true; a transport connection
alone is not readiness. During World transfer, the SDK acknowledges the mounted
scene before waiting for the first local entity. Continue using the existing
`transfer_started` loader and `on_ready` handler; no extra game confirmation is
required. Scene acknowledgement alone does not enable gameplay. A ready session
does not mean a Character's model
has loaded or that server combat rules permit participation. See
[appearance readiness and gameplay entry](character.md#appearance-readiness-and-gameplay-entry).
Use `session.online_count` for online population, not visible bodies or raw
connections; use authoritative game eligibility for combat/round counts.
On failure, stop input and keep your existing `on_failed` cleanup. The client
SDK shows connection notices automatically. Keep technical codes in diagnostics
and handle game-specific outcomes such as a full World separately.

- While the SDK restores gameplay, a localized banner leaves game controls
  alone. It disappears on recovery. Normal map changes and background recovery
  of the World control connection alone stay silent.
- If the session ends because the connection was interrupted, the SDK covers
  the game HUD with a **Re-enter game** action. The original failure code and
  details still reach the game once. Leave, close or a scene change retires
  this notice. A pending restart also yields to a scene queued for removal.
  A game that immediately closes its session owns the next UI.
- Pressing the button opens the project's main scene again. Its normal startup
  creates the next session. There is no hidden session, automatic page reload
  or additional game callback. A Web connection failure during this re-entry
  suggests refreshing the page. This includes a failed HTTP request for the
  socket ticket, a socket that closes during the lobby handshake, or an entry
  command whose outcome is unknown after that handshake drops. The SDK does
  not issue a new command from the notice. Initial startup keeps the game's
  normal handling for these failures. Standalone Web exports with page access offer
  **Refresh page**. Hosted games keep **Re-enter game** and ask the player to
  refresh manually. Reaching gameplay resets the suggestion.
- After leaving a World, start the next session normally even if the idle
  connection dropped. The SDK reconnects before entering. It restores any
  shared Lobby subscriptions first. Games do not need a separate retry loop.
- When the same client re-enters a World over the combined control connection,
  the SDK can wait for the previous connection or save to finish. A reconnecting
  banner stays visible during bounded retries. Waiting uses at most 30 seconds
  within the remaining entry budget, including any region refresh. Leaving,
  closing or changing identity stops the wait. When the player cancels or the
  wait expires, the SDK asks a supporting server to release just this pending
  reservation over the original connection. A disconnect or identity change
  leaves cleanup to the server. Keep the normal `GameSession.start` call and
  failure handler.
- If the conflict persists—or a fresh pinned-shard entry receives a confirmed
  server `409 JOIN_ATTEMPT_IN_PROGRESS` refusal—the SDK offers manual re-entry
  and reports the original failure once. Other first-entry failures and
  unavailable Worlds retain their normal guidance. The notice never confirms a
  save or chooses another World.

When the SDK's connection notice dialog reloads the main scene for a failed managed World
session (either when the player clicks **Re-enter game** or during automatic
foreground resume), the SDK disables the action with a localized **Re-entering…**
label before reloading. While a terminal notice modal is visible, the SDK shields
pointer, touch, and focused `ui_accept` input ahead of game `_input()` handlers so
projects that disable `emulate_mouse_from_touch` or consume touch events in `_input()`
cannot swallow the modal action or receive pass-through taps behind the dialog. If the entry still owns its un-departed World snapshot and
control binding, it performs one best-effort bounded departure request
(`world_leave`) before reloading, using the same ownership, snapshot, and socket
guards as explicit `leave()`. Automatic foreground resume re-verifies foreground
and inactivity eligibility after departure completes before reloading, restoring
the enabled **Re-enter game** action if eligibility was lost. This does
not guarantee or confirm departure or a save; if the departure fails or exceeds
its budget, the SDK cancels any temporary departure socket and still reloads on
manual re-entry. If your game needs an acknowledgement, explicitly leave before
changing scenes and check the result. Do not run a hidden retry loop.
If World control has already failed, call `await session.leave().wait_for_result()`
on the original session. The SDK can reconnect once to request departure from
that World. If a callback requests departure during control cleanup, the SDK
waits for cleanup to finish before reconnecting. If another connection has
already started on the same provider, the old session returns
`WORLD_LEAVE_UNCONFIRMED` without sending a request or closing that connection.
A failure or a missing reply leaves departure unconfirmed. If the session
is cancelled or replaced while waiting, a late reply cannot clear the
new session's World or turn the cancelled operation into a success. Check the
result before reporting success. The SDK never automatically replays the leave
request. Closing the session locally does not confirm departure or a save.

A terminal World control failure invalidates cached initialization. After the
old session leaves, an explicit new session reconnects control before issuing
World commands; authentication and the confirmed snapshot remain SDK-owned.
Terminal cleanup releases the failed recovery's command pause only after its
control socket is closed. A new session can therefore enter on the same page;
games do not need to reload the page or reset SDK internals.
The failure notice leaves the SDK ready for an explicit new entry, including
when the old gameplay connection has already been retired.
If gameplay disconnects first and only the World used control, a later
control disconnect retires the old connection. An explicit restart obtains
fresh connection material, even for a guest who cannot restore a Lobby.
If a room, party, chat channel or unacknowledged command still needs control,
the SDK reconnects to settle commands and restore subscriptions. During initial World entry with no
Lobby subscriptions, the SDK checks the loaded game and client release before
continuing. A real authorization refusal still reaches the game. Restoring
Lobby subscriptions or outstanding commands requires server support and
can return `LOBBY_RECOVERY_UNSUPPORTED` when that capability is absent.

### World UDP recovery

Automatic recovery starts after the server receives confirmation that the
client supports it. If the physical connection breaks before that confirmation,
the server runs normal departure and save handling. Use your existing
session failure handler to offer re-entry. No game code or extra timer is
required to acknowledge recovery. Rebuild the server to apply this rule and
the client to send the initial confirmation reliably.

On a supported native World connection, a short network change can briefly
pause movement. The SDK tries to restore the original session automatically
while the server still holds the Player. Keep the current scene and continue
using the same session. Recovery starts on an explicit disconnect or after
about three seconds without a heartbeat reply. When a heartbeat goes
unanswered, the SDK uses reliable delivery for the next scheduled check.
If local processing stalled past that check, the SDK first probes the existing
connection reliably for up to one additional second. A validated reply keeps
the original route. An explicit disconnect or failed probe still starts
replacement. UDP silence starts repair without ending the Player lifetime.
Update both game packages if they predate reliable heartbeat replies. A server
that already supports protected replies needs no update for the local-stall fix. Receiving
game updates alone cannot confirm that your inputs still reach the server.
A replacement socket gets four seconds for each of the first two attempts,
then six seconds per attempt, excluding the time to request a connection.

The server allows **five minutes without incoming traffic** on a negotiated
World UDP route. A valid heartbeat or gameplay packet on the current route
refreshes this window. A control WebSocket disconnect, lack of user input,
outgoing updates or a pending reconnect request cannot establish UDP loss
or restore contact. This covers a short outage or OS suspension even when
the app could not report going into the background. An authorization already
in progress can finish within its original ten-second deadline. A failed
or disconnected candidate loses its extra time. A successful switch allows
up to three more seconds for the client to confirm the new route.

The server checks once per second. It first processes packets already waiting
at the check, which can take several polls under load. Later traffic from
other players cannot extend that wait. If the same Player and connection are
still lost, the server starts ordinary departure and save processing without
waiting for anyone to join. Rooms keeps its own reentry rules. Treat an
unconfirmed save as a failure. The timeout starts cleanup and gives no
guarantee of when a remote write will complete. The separate 20-minute input
policy still applies to connected players. An exemption from that policy
does not hold an unreachable connection open.

Reliable queues stay bounded and delivery or resource failures may end
the session earlier. Pending reliable messages on a negotiated route have
a five-minute receipt limit outside reported background pauses.
The 30-second active service budget and queue limits still apply.
This preserves logical identity across a
one-minute pause when the session remains valid; the physical socket may need
replacement. While the route cannot service reliable delivery, the SDK retains
accepted messages in its bounded delivery queue and resumes submission after
validated contact. Both client and server packages need this behavior. An older
endpoint still applies its own 30-second limit. No new game call or setting is
required. Handle terminal failure through the usual session flow.

**Prerequisite for surviving background pauses:** Preserving logical identity
across a background pause assumes the server does **not** fill the peer's
bounded World UDP reliable replay suffix (**2048 frames** or **1 MiB** on SDK
`1.5.30+`; **256 frames** or **1 MiB** on earlier SDK versions) with
high-frequency raw `@rpc(..., "reliable")` calls while the client is silent.
`SessionTransport` channels pause reliable submission after 3 seconds of
heartbeat silence (retaining accepted originals in `SessionTransport`'s own
bounded queue) and send `WINDOW_ACK` / `UNRELIABLE` payloads over unreliable
datagrams. Raw engine `@rpc(..., "reliable")` calls do not receive that
3-second backpressure and append directly to the replay suffix. Overflow
rejects the new send (`ERR_OUT_OF_MEMORY`), disconnects the peer on the server
and closes the World Visit. If the server already received a graceful leave,
it delivers earlier queued actions before reporting the departure.
When the client later returns to the foreground and
attempts UDP renewal, renewal fails with an explicit membership-loss refusal
(for example HTTP `403` or `409` with `NOT_A_MEMBER` or `WORLD_VISIT_CLOSING`)
and recovery terminates immediately. On SDK `1.5.30+`, check server logs for the
`WARN` `native_enet` `udp_backlog_overflow` event (`backlog_packets`,
`retained_bytes`, `silence_ms`, `unreachable`); see
[Reliable delivery during World UDP route repair](delivery.md#reliable-delivery-during-world-udp-route-repair).

Choose the transport that matches each traffic pattern:

| Traffic pattern | Recommended transport | Why |
| --- | --- | --- |
| Discrete, non-overwritable events (rewards, purchases, chat, phase changes) | `SessionTransport` `RELIABLE` or `@rpc(..., "reliable")` | Must arrive in order and infrequently enough to stay within staging/replay limits; `SessionTransport` `RELIABLE` pauses submission after 3 seconds of heartbeat silence (returning `ERR_BUSY` locally if staging fills), whereas raw `@rpc(..., "reliable")` appends directly to the UDP replay suffix |
| Periodic overwritable state (positions, timers, HP/progress ticks, animations) | `@rpc(..., "unreliable_ordered")`, MoveSync, or client-side extrapolation | Unreliable datagrams never enter the UDP reliable replay suffix; stale ticks are superseded |
| Large snapshots or custom world views | `SessionTransport` (`WINDOW_ACK` or `UNRELIABLE`) | Sent over unreliable datagrams (never entering the UDP reliable replay suffix) with bounded fragmentation, compression, and (for `WINDOW_ACK`) selective repair and bounded flight credit |

### World control recovery and departure cleanup

If gameplay disconnects while World control is reconnecting, the SDK reports
the gameplay failure once. After closing the failed session, the next explicit
`GameSession.start()` opens a fresh control connection on the same page before
requesting entry. Closing a session does not confirm departure or a save.
Explicit departure during degraded control also retires cached initialization.
Healthy degraded gameplay keeps its initialization until departure; an
unconfirmed departure does not claim a server acknowledgement.

An in-progress World transfer owns control recovery even when it uses HTTP
status polling. The SDK retires the old World recovery reader and reconnects
within the existing transfer deadlines. Only transfer-bound read-only World
observations can pass the paused command gate; normal writes remain paused until
the current scene and authoritative arrival receipt are confirmed. A retired
source Visit is not reused as the destination's admission. Games keep the same
transfer loader and readiness/failure handlers; no extra recovery loop is needed.
Arrival is accepted only for the current connection and World scope. A sleeping
previous transfer cannot retire a later transfer's recovery. Changing the
session owner ends the old entry instead of recovering it through a new owner.
Leaving before a transfer arrives still ends the local World, releases that
scope's control pause and invalidates cached initialization. Cancellation that
encounters a replacement World cannot leave or clear the replacement; departure
stays `WORLD_LEAVE_UNCONFIRMED`. Start a new session through the normal entry path.

A fresh managed entry waits for a retired managed session's initialization
within its original startup deadline. A different pending initialization, such
as a legacy room or another connection profile, instead reports
`INITIALIZATION_IN_PROGRESS` (HTTP 409). Show the error, `close()` the failed
session and start a new one once the other initialization has finished.

After a long interval without frame processing, pending hosted World entry can
recover within its existing deadline. Keep waiting for readiness or a terminal
failure; do not add another reconnect owner.

During degraded World control, `leave()` still retires local input, peer and
World scope and stops background probes. A known-unsent departure returns
`WORLD_LEAVE_UNCONFIRMED` with `ok == false`: the player has left locally, but
server membership departure has not been acknowledged. Do not display a failed
control request as successful server departure or automatically replay it.
If the borrowed Platform was removed, repeated departure calls retain this
unconfirmed result after local cleanup.
Normal server disconnect/Visit processing finishes remote cleanup. If a native
read already owns the serial bridge slot, only the explicit user departure may
follow that bounded read; replacement operations stay blocked and the original
local result remains unconfirmed. The retired native adapter rejects replacement
operations with `TRANSPORT_CLOSED`. Start a new
session through the usual entry path rather than reviving the retired scope.

`leave()` performs departure and cleanup. `close()` is a local cleanup fallback
and cannot confirm remote departure. A failed departure remains a failure even
if the local game closes. See [Results and failures](results.md) for result types.

When the session removes a player for inactivity or failed reliable delivery,
or when the server's bounded reliable replay queue overflows while a negotiated
World ENet route is still unreachable, the server closes and saves the old
Visit as usual. For an active player outside Rooms, the server requests a
temporary seat on the first closing report if MPS advertised a seat window.
MPS controls the deadline and checks the next admission. This does not preserve
a party or reopen the old Visit. Silence alone never requests a second seat.
A live or recovered route, a received leave request or an explicit game removal
skips this fallback. Rooms keeps its own seat rules.

For native ENet, normal `leave()` uses an acknowledged, retransmitted disconnect.
SDK delivery sends and pumps are frozen first. Input and frame-driven sync probes
stop immediately; receive nodes remain mounted while the connection is closing.
Account preference synchronization also stops before transport departure. Pending
local edits remain available for the next session; games need no extra cleanup.
Final session metrics are sampled before native disconnect clears peer counters,
using the existing telemetry quota and sink policy.
The SDK waits up to five seconds, checked as
frame processing runs, before forcing local cleanup. Games keep the same
`await session.leave().wait_for_result()` call.

Local-direct and assigned-session departure can return
`TRANSPORT_LEAVE_UNCONFIRMED` with `ok == false` and
`details.local_left == true`: local resources were released, but the transport
did not finish its disconnect in time. Do not display that result as confirmed
server departure. Transport completion alone is not a Runtime roster, World
Visit or save receipt. Managed World departure still uses its authoritative
`world_leave` result; a successful World result can confirm that departure even
when transport closure timed out. Leaving during UDP recovery closes the
unconfirmed connection immediately. Pending actions on that route may never
arrive. Use the World result to check departure. A skipped World leave for a scope that was
not entered cannot hide an unconfirmed transport result.
Cancellation, `close()` and replacement keep
their immediate local cleanup behavior.

In local-direct debugging, an entry already retired by session failure has no
managed World membership to leave. Its first explicit `leave()` confirms only
that local cleanup, with `details.local_only` and `details.already_retired`.
This lets the usual first retry start a fresh session. An existing cancelled or
unconfirmed departure remains failed; managed World save/departure checks are
unchanged. This local result is not evidence of a hosted save receipt.

SDK resource prewarming is also SDK-owned. Entry failure, cancellation or host
removal requires no game-side resource cleanup. A completed script may be reused
by a later session; scene-tree shutdown collects any outstanding load.
Ending a local round uses the [Room API](rooms-matchmaking.md); stopping the
server ends the runtime for everyone.

## Inactivity departure

**Enabled for user sessions; no extra integration is needed.** Sessions leave after
20 minutes without user input. During the final minute, the SDK shows a centered
warning with a **Keep playing** button. The warning and buttons support all
13 SDK languages. Games do not need an inactivity timer or a retry button.

Keyboard, mouse, touch, UI input and deliberate controller input count, including
held controls while focused when the Player reports them. Some desktop
Players report only the initial press on an embedded window. A single
uninterrupted hold then counts once. When a trusted Host advertises the optional
`host.user_activity` v1 event topic (on `create_event_channel()` for native
Players or via `GameWave.host_bridge()` `bridge.events.poll` on Web), genuine
user interactions on Host-owned in-game overlays (such as native or browser chat
and menu panels) also reset the inactivity deadline and clear the countdown
warning while the game remains visible and unpaused, without granting canvas
focus or reviving paused or expired sessions. Animation, network traffic, repeated `set_input()`
calls and small controller drift do not. Timing starts at READY and continues
through connection interruptions; input after expiry cannot revive that session.

The timeout is fixed at 20 minutes, with a warning during the final minute.
Games cannot disable or change this policy. The former
`session/inactivity_timeout_seconds` and `session/inactivity_warning_seconds`
project settings are ignored; remove them when upgrading. Short-duration checks
use isolated SDK test fixtures, not game or release configuration.

### Switching away from a running game

Keep the normal `GameSession.start()` and `SessionServer` setup. The SDK
keeps synchronizing a visible game when the window or canvas loses focus.
Remote Characters continue to move in split-screen and multi-window use.
While unfocused, the game still receives updates at the ordinary rate, but
those updates cannot extend the inactivity deadline or start a World retry.

A hidden Web page, hidden or minimized standalone window, or OS suspension
pauses routine synchronization over the current connection. The server
stops typed State, periodic progress and transient effects for that Player.
Simulation continues for everyone. Visibility alone restores world updates
and outstanding reliable delivery, even before focus returns. Custom RPCs
outside SDK delivery remain the game's responsibility.

In the GameWave desktop Player, the host owns keyboard focus. The SDK uses
application focus notifications even when the embedded Godot window never
gets focus. A host that reports only blur on minimize keeps receiving updates
until it reports suspension. An explicit pause requires a resume. No new
host interface or game-side handler is required. Rebuild with the updated SDK.

Input activity and automatic re-entry still require a focused window.
Web also requires a visible page and focus on the game canvas. Web hosts
can report the optional boolean `canvas_focused` in `environment.status` or
`lifecycle.state`. This lets a fresh sample confirm return even if all focus
events were lost. Older hosts need a focus-in event or an observed window
focus transition after a canvas blur. A visibility or focus notification alone
cannot renew activity or spend the automatic re-entry attempt. If focus
changes before that attempt runs, the SDK waits for the next confirmed
return. While away, the SDK checks again periodically and on meaningful
input so a missed notification can recover. Standalone desktop and Web check focus on input,
on the warning dialog's Keep playing action and every 250 ms while playing, even if no blur event arrived. Standalone
Web exports with multiple canvases require one identifiable Emscripten
rendering surface. Ambiguous ownership blocks activity and automatic
re-entry while visible games continue to receive updates. The SDK checks
again on subsequent visible samples. Once the game canvas is identifiable
and focused, input and eligible retries can resume without a page reload.
Managed Web hosts with the optional
`read_canvas_focus` capability can answer without changing subscriptions.
Native apps wait for OS resume even when frames or input continue. This also
applies when a desktop session first binds during an OS pause.

If a map transfer is in progress when the connection is suspended, its
retry exclusion survives the loss of the synchronization runtime.

After six seconds without frames the SDK clears stale controls before
accepting new input. On standalone desktop and Web during the next second, a loss notification can be
delayed or the window can still appear focused after a real second blur.
The SDK submits genuine input immediately and checks the window and canvas
again on the next frame, every 250 ms and once at or after one second from
the ambiguous loss. A new press counts during this check, even immediately
before another pause. A held button alone resumes counting only after focus
remains stable. Automatic re-entry also waits for that final confirmation
within the existing retry window. Confirmed loss or OS pause clears the hold.

If the game becomes hidden again immediately, the SDK retries the resume,
reports fresh input, then pauses the same connection. While frames continue,
a failed submission stays pending. Six seconds without frames or a change
of connection or Player clears it. The server still enforces its deadline.

Switching windows, receiving packets and returning do not count as input.
The original 20-minute limit includes time away. A disconnected peer goes
through ordinary cleanup immediately. The server does not reserve the slot
or keep a disconnected session alive until the idle deadline. If suspension
prevents the notification, [delivery](delivery.md) allows a shorter recovery
window. An older server still applies its own timeouts.

If an already playable managed World loses gameplay transport while away or
just after return, the SDK first respects ongoing recovery. For an eligible
terminal interruption it tries the same main-scene re-entry once in the
foreground, preserving the local inactivity deadline. The normal entry flow
requests admission again and checks the previous World selection. Joining
can still fail, for example while the prior visit is closing. The retry never
reloads the page or confirms a save. Explicit leave, idle expiry, a control
refusal, a transfer, an injected adapter and Match entry do not start this
retry. Keep the existing failure and manual re-entry UI.

### Departure and reentry

The SDK leaves through the normal departure/save path while showing a disabled
localized **Leaving…** button label. After local cleanup,
it enables **Re-enter game** and reports non-retryable `INACTIVITY_TIMEOUT` through
`on_failed`; clicking **Re-enter game** switches the disabled button label to
localized **Re-entering…** until the main scene reloads or fails. Keep the existing terminal handler: stop game input, clear the
session reference and update any game-owned state. Do not automatically join.
Let the SDK handle reentry for this code. Keep game overlays below canvas
layer 111. The expired dialog covers game retry screens, shields pointer and
touch input ahead of game `_input()` handlers (including projects with
`emulate_mouse_from_touch = false`), and reports when the
server has not confirmed departure. The earlier countdown leaves the game
visible and only intercepts pointer/touch events that directly hit its action button. An ordinary disconnect keeps its own retry action
even if a late transport signal arrives after the idle deadline.

If you call `leave()` during inactivity cleanup, cancelling the shared wait
does not end cleanup or suppress the timeout notification. A later caller can
wait for the remaining cleanup. Starting a replacement session invalidates
any queued reentry click from the previous session.

If a synchronous preferences callback destroys the game owner during departure,
the destroyed session sends no terminal notification. The resident SDK dialog
still enables reentry after local cleanup. A replacement session started by that
callback owns its own dialog and is not changed by the old departure.

The SDK button reloads the project's main scene after leave cleanup. Games that
connect on startup enter again; games with a title/menu return to that entry
flow. This is a fresh entry, not a promise to restore the previous scene or World.

For departure diagnostics, `error.details.departure_confirmed` indicates whether
remote departure was confirmed; `error.details.departure_code` retains a failed
leave's code. Optional `inactivity_warning(seconds_left)` reports the countdown;
zero clears it. These diagnostics and the signal are optional; the SDK displays
the dialog.

### Limits and upgrades

- The server removes nonresponsive inactive players through normal cleanup;
  required saves still apply. Other players can keep using their World. An empty
  World follows the platform's grace and drain policy, so departure does not mean
  immediate instance reclamation.
- Activity is self-reported. A modified client can fabricate it; this is idle
  cleanup, not anti-cheat or an account resource quota.
- Upgrade and re-export **both client and server** with the same SDK. Mixed
  old/new inactivity endpoints are unsupported.
- `INACTIVITY_RPC_PATH_OCCUPIED` means another node occupies the SDK's reserved
  inactivity endpoint; remove that naming conflict before starting a session.

## Recover from a sync stall

A session can stay READY while its synchronization stops working. For example,
after a long browser-tab suspension the client's clock can fall so far behind
the server that the server rejects every input it sends: other players still
move, but the local Character never responds. `session.sync_health()` reports
this as `GameSession.SYNC_HEALTH_STALLED`, and `sync_health_changed` fires when
the state changes. `sync_health_details().stall_reason` names the cause:

| `stall_reason` | Meaning |
| --- | --- |
| `authority` | No authority progress for `sync_stall_seconds` (default 3), or a typed owner has exhausted its prediction history |
| `input` | Input sent by this client has not been acknowledged by the server for that long |
| `authority_and_input` | Both |

Typed sessions and native rollback sessions (untyped MoveSync in rollback mode)
measure input acknowledgement. Snapshot mode reports only `authority`. A map, room
or World transfer reports PAUSED and starts a fresh window. A reported
background pause also uses PAUSED, with `pause_reason` set to `background`.
After a successful wake, health can report RECOVERING until authority advances
or the shorter of one second and the configured stall threshold passes.
The first advancing tick restores normal checks, including exhausted owner
prediction. Losing focus while visible starts no such grace period.

Native rollback input ACKs use a private WebRTC stream when both endpoints
support it and confirm readiness. Otherwise they use the original unreliable
RPC on logical channel 0, including ENet and compatible default engine WebRTC
peers without extra channels. Games do not configure an ACK channel.

An advancing old packet does not recover a typed owner whose checkpoint is
outside the replay window. The SDK holds the last presentation, keeps sending
Controls, and resumes prediction when a usable checkpoint arrives. ACK and
packet-progress ages still describe actual arrivals; they are not state age.

STALLED alone neither revokes input nor reconnects. Automatic checkpoint recovery
cannot guarantee that a permanently congested connection will drain. A fresh
session replaces the connection, clock and entity incarnation. On
the client, extend the minimal lifecycle caller above: when one uninterrupted
STALLED period lasts long enough, show a status, leave, then rejoin.

```gdscript
# Client entry script. In join_game(), after starting the session:
#     session.sync_health_changed.connect(_on_sync_health_changed)
const STALL_REJOIN_SECONDS := 5.0
var health_changes := 0        # Every health change ends the previous stall.
var auto_rejoin_ready := true  # One automatic rejoin until a session is HEALTHY again.

func _on_sync_health_changed(_previous: String, current: String, _details: SessionSyncHealth) -> void:
    health_changes += 1
    if current == GameSession.SYNC_HEALTH_HEALTHY:
        auto_rejoin_ready = true
    if current != GameSession.SYNC_HEALTH_STALLED or not auto_rejoin_ready:
        return
    var stall := health_changes
    var stalled_session := session
    await get_tree().create_timer(STALL_REJOIN_SECONDS).timeout
    # Rejoin only for the same session in the same uninterrupted stall.
    if stall != health_changes or stalled_session != session or not auto_rejoin_ready:
        return
    auto_rejoin_ready = false
    print("Connection to the game server is not working; rejoining")
    await leave_game()
    join_game()
```

Expected result: a stall shorter than `STALL_REJOIN_SECONDS`, or one interrupted
by any health change, does nothing; a later stall starts its own full wait. After
an uninterrupted stall the client leaves and enters a new session with a new local
Character. It rejoins automatically at most once until a session reports HEALTHY
again: if the new session stalls before ever becoming HEALTHY, keep the status
visible with a manual Rejoin control instead of looping. The server removes the
old Character when the client leaves, exactly as for any departure, so restore
position or other player state through your normal join path, for example
[World persistence](world-persistence.md). In a [Match](match.md), `leave()` ends
this player's participation: show the status and let the player decide instead of
leaving automatically.

## Managed World publication updates

For custom final personal saves, register `save_player` at server startup as
shown in [Personal save lifecycle](storage.md#personal-save-lifecycle). The
template's `world_state` already participates. A client departure or rejoin does
not mean a game-owned timer may keep writing after the save authority has ended.

See [automatic World release updates](world-release-updates.md) for optional
shared-save and quiescing hooks, hosting prerequisites and failure behavior.

## Optional interaction entry

Enable `"interactions": true` in both client and server start options to use
`session.interactions` and `InteractionTarget3D`. The capability is null by
default. Follow [Interactions](interactions.md) for setup, synchronous game rules,
timeouts and transfer lifetime. It shares the existing SessionOperation/SessionResult
contract; a successful interaction is not a saved-progress receipt.

### Automatic World connection preparation

On supported services, ordinary Ready World entry reuses the current lobby
connection for connection authorization and signaling preparation together.
The game keeps the same `GameSession.start()` caller and readiness signals.
Older services and known pre-issuance refusals keep the original HTTP path;
unknown or partially completed requests are not automatically replayed.
Explicit server selections, transfers and UDP keep their existing paths.


### Interrupted initial startup reads

The SDK can restart initial published-release and World-target reads and socket-ticket acquisition once after a proven long local processing interruption. Ordinary network errors and explicit request budgets still fail normally. Before pre-admission World recovery, the SDK retires the suspended control socket so its old heartbeat cannot interrupt the recovered connection. Closing the session or changing its owner cancels recovery. The total startup timeout remains in force; games need no extra retry loop.

Initial regional reads also recognize a watchdog-proven long frame interruption
when the page remained visible. This does not turn ordinary network timeouts into
retries or renew an explicit caller deadline.

Initial World WebRTC negotiation can also restart once after a proven long local
processing interruption, before admission starts. The SDK retires the old peer
and synchronization state, renews signaling for the same authorization and
rechecks ownership. It does not replay admission or extend the session startup
timeout. An explicit grant timeout or a server refusal remains authoritative.
If the fixed recovery budget expires while fresh signaling is pending, startup
fails with `RECOVERY_DEADLINE_MISSED`. Handle it through the normal
`on_failed` signal; late signaling cannot revive the failed session.

The same one-time recovery also applies when an initial RTC command or attach
timeout, or stale negotiation response, arrives after an in-frame interruption
but before the next frame observer. Only the captured current peer may take this
path. Explicit budgets, admission already started, replaced owners and other
server refusals remain terminal; this does not add a second recovery attempt.

Before admission, recovering a lost World control connection establishes a new
pending reservation for the same frozen target. The SDK retires only that
reservation's generated grant operation key before cancellation observers run.
A new reservation cannot replay a grant canceled by the old socket's cleanup.
Ordinary retries keep their key, explicit caller keys remain explicit, and
unrelated World/transfer keys are retained. Existing ownership and generation
checks still authorize every replacement grant; admission is never replayed.

### Game-authorized connection removal (server)

After checking its own host/moderator rules, a game may end a currently admitted
connection with `server.remove_player(target, "GAME_REMOVED", "Removed by the host")`.
Resolve `target` with `server.player_for_peer(peer)` immediately before the call;
never use a client-supplied account or a handle retained across an await. Check the
returned `SessionResult`. `SESSION_PLAYER_NOT_CURRENT` rejects absent, retired,
foreign-server or replaced bindings. Codes are 1–64 characters, messages at most
256 characters (`SESSION_REMOVAL_INVALID` otherwise).

Success acknowledges dispatch through the SDK's ordinary departure path, including
existing World Visit and save barriers; it does not confirm that saving completed.
The game must not close a socket or erase a roster itself. This is not a persistent
account ban and does not implement `GameRoomService.kick` for platform directories.
A reconnect is subject to normal admission and the game's existing join gate.
