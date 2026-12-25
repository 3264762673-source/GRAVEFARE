# Groups, matchmaking and rounds

Use `godot-session` for a lobby that stays alive while players group, play
rounds and return. `GameSession` spans that whole visit; `Room` owns membership
and Ready, and `RoomRun` owns one frozen roster/launch. Games supply `RoomGame`
rules, scores, teams and presentation. This guide describes the default
`RoomRules.Execution.LOCAL`: several runs can coexist in one server runtime. For private
per-run shards or mixed execution, also read [dedicated rooms](dedicated-rooms.md).
Ending a run must not call `server.stop()`, `finish_match()` or complete a
`MatchGame`, which retire the assigned runtime rather than this local round.

Read the [installed Room API](../rooms/README.md). The initialized session
template also includes `examples/rooms/README.md` and `examples/team_match/README.md`.
For map routing and save scopes, read [map shards](map-shards.md). Backend and
host support must be verified separately from the installed SDK package.

## Start with the complete example

In the initialized `godot-session` project, follow `examples/rooms/README.md`
for the playable room flow, or `examples/team_match/README.md` for teams. Use
those examples' RoomGame and scene setup as the caller for the snippets below.
The local-room assembly does not use the neutral template's optional
WorldPersistence wiring; remove that wiring when choosing LOCAL rooms.

Expected result: players group, mark Ready, enter an isolated run and return to
the group for another round without leaving their GameSession.

## Who does what

```mermaid
sequenceDiagram
    participant UI as Client game UI
    participant Rooms as SDK on server
    participant Rules as Server RoomGame
    UI->>Rooms: create / join / set_ready / request_start
    Rooms->>Rules: prepare(run)
    Rules-->>Rooms: arena preparation result
    Rooms-->>UI: load arena and characters
    Rooms->>Rules: start(run)
    Rooms-->>UI: run_ready (enable play)
    Rules->>Rooms: completed(outcome)
    Rooms-->>UI: return_completed (show lobby)
```

The game writes its UI and RoomGame rules. SDK owns group membership, admission,
map readiness and return. Request acceptance alone must not enable gameplay.

## Minimal assembly

The following snippets are separate server/client paths, with game-supplied
PackedScenes. `COOP_GAME` extends RoomGame; `ARENA` is client map content.

```gdscript
# Server-only script (or load session_server.gd dynamically in a shared entry; see session.md)
var rules := RoomRules.new("coop", COOP_GAME, 2, 4)
var server: Node = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {"player_scene": PLAYER, "rooms": rules})
```

```gdscript
# Client
var session := GameSession.start(self, {
    "player_scene": PLAYER, "room_scenes": {"coop": ARENA},
})
# Check start returned a session, then connect UI/lifecycle signals.
# From a UI handler after session readiness:
var result: RoomResult = await session.rooms.create(RoomSpec.new("coop", 4))
if not result.ok:
    show_error(result.error.message)
```

Use `rooms.list()`, `join(room_id)`, `leave()`, `set_ready(bool)` and
`request_start()`. Render detached `rooms.current` / `current_run` snapshots;
observe `changed`, `run_changed`, `run_ready` and `return_completed`.
`room_scenes` maps content keys to scenes, not arbitrary client-supplied map IDs.
Ship the same content/channel contract on both endpoints.

Room support may become ready after the session transport. The SDK automatically
retries its initial subscription within the existing ten-second negotiation
budget; games do not need another subscription loop. Observe `rooms.failed` and
show its error if negotiation ends with `ROOMS_UNAVAILABLE`; do not enable room
controls from transport readiness alone. This retry does not repeat gameplay
commands or extend their deadlines.

For a reserved seat, the server checks when the returning player joins the
admitted roster. A return before the reconnect deadline keeps the seat even
if the next room update runs late. A return at or after the deadline cannot
restore an expired seat. Wait for room readiness again before enabling input.

Room clients retain the existing default of advertising cross-World transfer.
For rooms and maps that stay in the current server, explicitly opt out:

```gdscript
var session := GameSession.start(self, {
    "player_scene": PLAYER, "room_scenes": {"coop": ARENA},
    "world_transfer": false,
})
```

This keeps the room client and same-server map transfers. It does not support
private child-World runs or cross-World teleport; those require transfer support.
Controlled Player entry still rejects cross-World transfer and retains its fixed
UDP grant boundary. Omitting the option, or setting it to `true`, preserves the
existing room-client behavior. There is no wire or server rollout change.

A successful start reply means accepted. Enable gameplay at `run_ready`, which
requires the current authoritative run, local map/entity and member permission.
It can fire after reconnect; do not award results from it. ENDING is not arrival
back in the lobby. `return_completed(result)` confirms this client's return;
normal local completion keeps the Room and resets Ready for another round.
Dedicated returns do not restore the former lobby group.

For an individual whose attempt has ended, game-owned server code can call
`server.rooms.return_player(player, run.id)` after verifying the actual sender,
current run and game-specific exit permission. Only RUNNING accepts a new
individual return; a successful reply means accepted, so the client still waits
for `return_completed`. Arrival releases that player's seat and Room membership,
allowing another group while others keep playing. Failure/timeout retires only
that connection. Frozen run views retain historical participants;
`run.players(team)` resolves current verified players still owned by the run and
does not itself grant gameplay input permission.

`RoomGame.prepare(run)` returns SessionResult; `start(run)` begins rules,
`stop()` freezes them, and `completed(RoomOutcome)` ends this run. Resolve RPC
senders with `server.player_for_peer(multiplayer.get_remote_sender_id())`, then
check current run phase and `server.map_of(player)` before applying game commands.
For physical entrances, also validate `server.character(player)` against server
geometry before calling `server.rooms.join(player, room_id)`.

## Update room settings on the server

For a game-owned settings request, resolve the actual RPC sender and validate
the game's schema before calling `server.rooms.update_data`. For example, this
server helper runs inside the game's RPC handler; `valid_room_settings` is the
game's map/mode allowlist and value validation:

```gdscript
func apply_room_settings(settings: Dictionary, expected_revision: int) -> RoomResult:
    var player: Variant = server.player_for_peer(multiplayer.get_remote_sender_id())
    if not valid_room_settings(settings):
        return RoomResult.failure("GAME_SETTINGS_INVALID", "Unsupported room settings")
    return server.rooms.update_data(player, settings, expected_revision)
```

The game sends its current `session.rooms.current.revision` with that intent
and handles the returned result through its own request/reply channel. This
server-only method adds no RoomClient command or wire verb. It replaces the
complete data dictionary, accepts the current admitted host only, and requires
an OPEN room with no run. `ROOM_CHANGED` means the supplied revision is stale;
refresh the authoritative view before expressing a new intent. Invalid plain
data fails with `ROOM_DATA_INVALID`; a non-host fails with `ROOM_HOST_REQUIRED`.
An absent room, locked room, ongoing rule decision or retiring runtime fails
with `ROOM_GONE`, `ROOM_LOCKED`, `ROOM_BUSY` or `ROOM_DRAINING` respectively.
An invalid, replaced or offline Player fails with `ROOM_NOT_ADMITTED`.

A real change advances the room revision once and broadcasts through the
existing room snapshots. Identical content succeeds without a revision change
or broadcast. Every member keeps its Ready flag, including members already
ready before the change; game rules must decide whether the selected settings
can start. Input data and the returned room view are detached copies. Rejected
updates leave room data, membership, Ready and revisions unchanged. No registered
template change is needed for this optional server capability.

## Basic queue

```gdscript
var queued: RoomResult = await session.matchmaking.enqueue("coop")
# Check queued.ok; observe matchmaking.changed and matchmaking.ticket_id.
# A later explicit user cancellation uses the current ticket:
var cancelled: RoomResult = await session.matchmaking.cancel(session.matchmaking.ticket_id)
```

With no named pools, the queue key must match `RoomRules.mode`. A solo queues
alone; only a Room host queues its whole online/ready group as one indivisible
ticket. With neither matching policy configured, basic FIFO packs up to
max_players and starts at min_players. Its `RoomMember.team`
is a queue-origin tag, not a guaranteed balanced faction. Setting min=max=10
alone does not create 5v5. Cancel after matching can return
`MATCH_ALREADY_RESOLVED`; inspect authoritative Room state. A lost response
(`ROOM_OUTCOME_UNKNOWN`) is not cancellation and must not trigger blind retries.

The server starts the local queue deadline at enqueue. The default is 120
seconds, configurable through `RoomRules.queue_seconds`. To distinguish outcomes
on the client, connect to `session.matchmaking.ended` before enqueueing.
It supplies the previous ticket ID and one of `MATCH_QUEUE_TIMEOUT`,
`MATCH_QUEUE_CANCELLED`, `MATCH_QUEUE_DISCONNECTED`, `MATCH_QUEUE_CLOSED` or
`MATCH_QUEUE_FAILED`. A disconnected player may miss the report. Only a
matching, explicitly ended ticket produces the signal. Older servers still
clear the ticket through `changed`. An empty ticket alone never proves timeout.
A rejected enqueue without a ticket still returns its error in the command
result. It does not emit `ended`. The SDK records an explicit rejection once
before the first playable frame when lifecycle reporting is available. A
missing or uncertain response never establishes a queue timeout. See [client observations](playtime.md).

## When you need more

Keep the basic group flow above until it works. Then choose one extension:

| Game requirement | Read next |
| --- | --- |
| Scores, teams, spawns, and reconnecting to a reserved seat (120 seconds by default) | [Round state, spawns and disconnects](../rooms/README.md#round-state-spawns-and-disconnects) |
| Exactly two teams of five, without splitting friends | [Exact-team matching](matchmaking-advanced.md#one-exact-team-queue) |
| Independent 1v1 and 2v2 queues alongside manual rooms | [Named queue pools](matchmaking-advanced.md#named-pools-alongside-manually-started-rooms) |
| One private server per round | [Dedicated rooms](dedicated-rooms.md) |

## Boundaries and verification

Rooms and queues belong to the current lobby server; LOCAL runs execute there
too. DEDICATED runs move a group to a private server after matching in that lobby.
Neither local mode matches players across different lobby servers. The explicit
`RoomRules.global_matchmaking` exception uses MPS's shared FIFO pool across World
Pods. The enqueue request carries `target_map_id` from the client when one is supplied;
matching forms an immutable roster and MPS launches one private RoomRun on that
map shard. Omit it to let the target Runtime create a private `room_<run_id>` map.
MPS validates a non-empty map against the release's map-routing configuration. Each member adopts
the server-created transfer to that RoomRun; there is no anchor World or STAY
assignment.

A global ticket belongs to one queue and target map, including the default
empty map. Repeating the same request reuses the ticket and its FIFO position.
Within a subscription, identical retransmissions of a pending enqueue share
its outcome. Reusing the command ID with different contents is rejected with
`ROOM_COMMAND_EXPIRED`. After reconnect, a reply from an earlier subscription
cannot complete a new command. Check the current ticket before enqueueing again.
Changing either field returns `MATCHMAKING_CONFLICT` and keeps the original
ticket active. To change maps, explicitly cancel the current ticket first.
The server may still be releasing it when a new request arrives. On conflict,
check the current ticket and room state before retrying. A formed match cannot
be replaced by an enqueue.

Only one renewal per ticket can be in flight. Cancellation clears the local
queue view immediately. If a renewal overlaps cancellation, the SDK sends a
final cancellation for that ticket after the renewal returns, even on a lost
reply. This does not cancel a replacement ticket or an accepted transfer.

Stopping the room service clears its local queue immediately. An accepted
transfer still has to finish. The SDK acknowledges success or cancels the
original ticket on failure while the source Runtime and its binding remain
valid. Games do not need to keep the room node alive or resend the request.
If the Runtime goes away or delivery fails, the server lease can block a new
request until it expires. Check the current room and ticket before retrying.

`MatchEntry` and MPS Lobby are separate platform entry mechanisms, not local
queue replacements; manifest `supports_matchmaking` is not evidence of either
capability.

All Room assemblies reject assigned `match_game`. LOCAL RoomRules also reject
`world_state`, persistence entry and cross-World transfer hooks. Remove the
default template's WorldPersistence assembly when selecting that local path.
DEDICATED RoomRules may compose with World hooks when `world_prepare` is present;
follow [the map/room composition](map-shards.md#compose-with-dedicated-rooms)
instead of deleting World persistence from the public map runtime. Do not save
ephemeral run map IDs as overworld recovery targets. Explicit `GamePlayer` data
APIs remain available without promising room recovery. New formation stops on drain.

Verify concurrent-run isolation, Ready/start, explicit cancel, reconnect during
prepare, repeat rounds and actual return, including individual return followed
by another group. Use real ENet and
browser WebRTC for transport claims. Local tests do not establish hosted
entry or transfer between hosted servers. Ship compatible client/server Room APIs.
