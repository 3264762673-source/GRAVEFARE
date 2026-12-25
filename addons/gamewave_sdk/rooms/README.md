# Pod-local rooms

Rooms add reusable grouping and local matchmaking to a continuous GameSession.
Room state lives only in the current GameServer process. Games choose the UI,
physical entrances, rules and results. The SDK owns admission, membership,
commands, readiness, transfers, recovery and cleanup.

Use [groups, matchmaking and rounds](../docs/rooms-matchmaking.md) for assembly.
A project initialized from `godot-session` includes the complete lobby → group →
play → return example at project-relative `examples/rooms/README.md`. Ordinary continuous and
assigned-Match integrations keep their existing behavior.

## Client

```gdscript
var session := GameSession.start(self, {
    "player_scene": PLAYER_SCENE,
    "room_scenes": {"coop": ARENA_SCENE},
})
session.rooms.changed.connect(render_group)
session.rooms.run_changed.connect(render_run)
session.rooms.run_ready.connect(show_game)
session.rooms.return_completed.connect(show_return_result)
# Invoke from UI after session readiness; inspect every RoomResult.ok/error.
var created := await session.rooms.create(RoomSpec.new("coop", 4))
```

`room_scenes` is a content-key allowlist, not a map-ID parser or remote download.
The SDK mounts each run under a unique map ID. An unknown key fails loading.
The same channel and scene contract must be installed on both endpoints.

Room support negotiates for ten seconds after each session activation. Transport
admission can precede the server's asynchronous room bootstrap. The client retries
the same subscription identity every 500 ms until the first baseline, within the
original deadline. Success, retirement or expiry stops retries; an expired or
previous activation's response cannot establish a subscription. Established room
state continues after that initial deadline. Game callers keep the same API.

Client commands: `rooms.list({"offset": 0})`, `create(spec)`, `join(room_id)`,
`leave()`, `set_ready(bool)` and `request_start()`. Lists contain at most 32 public
summaries; private rooms can be joined by their opaque ID when policy permits.
`current` and `current_run` are detached typed views; `member_id` identifies this
client's verified public membership. Account IDs remain server-side.

A successful start reply means accepted, not playing. `run_ready` requires the
current authoritative RUNNING baseline, local map/entity arrival and server
permission for this member. It may fire again after a successful reconnect;
never award results from it. A result in ENDING is not arrival back in the lobby.
`return_completed(result)` succeeds only after this client's authoritative return.
The Room returns to OPEN when its other members return or conclusively depart.

`session.matchmaking.enqueue("coop")` queues this player, or the host's entire
ready group as an indivisible item. `cancel(ticket_id)` explicitly cancels the
server queue, unlike canceling a local operation observer. FIFO batches up to
configured capacity start once they meet the configured minimum. Capacity is
checked after accounting for the selected groups' source rooms. At a full room
limit the oldest reclaimable source group anchors the compatible batch, so older
solo tickets cannot prevent that group from replacing its own room. The pool covers
this Pod only. Member `team` is a queue-origin group tag (zero when unassigned);
games own actual faction/team rules. With RoomMatchRules enabled, team is instead
the authoritative assigned team ID described below. Leaving a group clears that tag. A cancel after matching reports MATCH_ALREADY_RESOLVED and the
current room snapshot identifies the formed group.

Set `RoomRules.global_matchmaking = true` on a transfer-enabled World server to
use MultiplayerService's shared FIFO pool. The local `enqueue()` API is unchanged
when `target_map_id` is omitted. A global caller that needs a specific release
map passes it explicitly:

```gdscript
var queued: RoomResult = await session.matchmaking.enqueue("coop", "forest")
```

The source Runtime renews its ticket while the admitted player remains online,
cancels it on roster departure, and receives scoped assignments through the
existing World control poll. The target map is sent as `target_map_id`; matching
forms an immutable roster and MultiplayerService launches one private RoomRun on
that map shard. An empty target map lets the target Runtime create a private
`room_<run_id>` map. MPS validates a non-empty map against the release's
map-routing configuration, so the client cannot select a map outside the release. Every roster member receives a server-created
transfer to the same RoomRun. Source Runtimes adopt those transfers through the
existing transfer machinery; there is no anchor World, no STAY assignment and no
source-created second transfer.
Arrivals join the private RoomRun and ordinary RoomRules readiness starts the
local run. The published release `min_players`/`max_players` carried by the
assignment are authoritative for global formation size; local `RoomRules`
values do not override them. Pools remain isolated by the existing World
Transfer compatibility domain (region, World instance, definition and maps).
Transfers are independent: one failure does not roll back players
already at the target. Global v1 accepts solo source tickets only.

## Configurable team matching

Opt in on the server; client enqueue/cancel calls stay unchanged:

```gdscript
var rules := RoomRules.new("pvp", GAME_SCENE)
rules.matchmaking = RoomMatchRules.new(2, 5)
var server := SessionServer.start(self, {"player_scene": PLAYER_SCENE, "rooms": rules})
```

Team count and team size are positive and their product is at most 64. They
determine the exact run size; legacy min_players/max_players apply only when
matchmaking is null. Configure dimensions before server start. Premade rooms
can have capacities from one to team_size, independently of the run size. Their
host queues all online/ready members; solos use the same queue. Parties never
split. Ten players in parties of 4+4+2 cannot form 5v5; two later solos can make
4+1 versus 4+1 while leaving the two-player party queued.

Subclass only the game-specific condition:

```gdscript
extends RoomMatchRules

func allows(teams: Array[Team]) -> bool:
    var smallest := 128
    var largest := 0
    for team: Team in teams:
        smallest = mini(smallest, team.parties.size())
        largest = maxi(largest, team.parties.size())
    return largest - smallest <= 1
```

Each Team has a one-based id, detached parties, and players() returning the
verified GamePlayers in that proposal. Each Party has players and server-owned
waiting_seconds. Use game-owned cached ratings/roles for other conditions;
fetching Storage or waiting inside allows is unsupported. The predicate is
synchronous, must stay fast, and must not change room authority. False retains
all reservations while another assignment is tried. Detached collections cannot
rewrite the committed plan. The SDK checks current tickets, admission, expiry,
source-room capacity and callback ownership again before committing. The usual
can_start hook is also checked before consuming tickets, including legacy FIFO.

The internal search resumes across ticks, with at most 256 search steps and four
complete proposals per tick and a soft 2ms dispatch budget. An 8192-step round
rotates its candidate order and restarts; new queue membership invalidates the
old search. Source groups are tried first at the room limit. This is bounded,
best-effort whole-party packing, not a global optimizer or a guarantee to find
every feasible combination before expiry. Arbitrary game callbacks cannot be
preempted. No extra tuning or queue-management APIs are required by games.

A successful plan creates one RoomRun with frozen team IDs 1..team_count.
RoomGame can call run.players(team) for current verified participants, then
server.character(player) to apply its own spawn/game rules (in rollback mode with a
movement-data teleport; see "Round state, spawns and disconnects" below). The lookup retires
with its run. Direct Start on an incomplete/unassigned premade reports
MATCH_TEAMS_REQUIRED. Normal completion retains the combined room and its teams,
so everyone can Ready and replay. Re-enqueuing that whole room requires it to fit
one team; otherwise MATCH_PARTY_TOO_LARGE asks players to leave/reform premades.
Cancel, expiry, disconnect and managed drain retain their existing semantics.

The initialized session project's `examples/team_match/README.md`
combines a three-player party, a two-player party and solos, with an additional
party-count balance condition. Other dimensions are covered by the executable
contracts. This capability stays inside the current Pod and does not allocate a
dedicated match Pod or introduce MPS Lobby calls. SDK 0.8 keeps RPC schema 1 and
the existing commands; both endpoints should use the documented team semantics.

## Server

```gdscript
var rules := RoomRules.new("coop", COOP_GAME_SCENE, 2, 4)
var server := SessionServer.start(self, {"player_scene": PLAYER_SCENE, "rooms": rules})
```

`RoomRules` defaults to online/ready participants and a PackedScene factory.
Override `can_join(GamePlayer, RoomView)`, `can_start(RoomView)` or
`create_game(RoomRun)` only for game-specific policy. Return checked SdkResult
values from policy hooks. Configure once before start. The server enforces
capacity, current verified identity, single occupancy and run ownership regardless
of those callbacks. Games do not implement room RPC handlers.

For a physical entrance, resolve its current player with `server.player_for_peer`,
check `server.character(player)` and `server.map_of(player)` against authoritative
geometry, then call `server.rooms.join(player, room_id)`. Server APIs also support
`create(player, spec)`, `remove(player)`, `set_ready(player, bool)`, `start(room_id)`
and `close(room_id)`. A close during a run returns its players and dissolves the
group; normal completion keeps the group and resets Ready.

An individual whose game attempt is resolved can return while others keep playing:

```gdscript
# Game-owned RPC: resolve the actual sender, require this run and a final outcome.
var accepted := server.rooms.return_player(player, run.id)
# This is acceptance only. The client waits for rooms.return_completed.
```

This server-only method does not let a client bypass a game's exit policy.
`run_id` fences delayed requests from an older round. Only RUNNING accepts a new
individual return; PREPARING rejects it, and ENDING already returns everyone.
The SDK retains membership until the origin-map transfer completes, then releases
that seat and room membership so the player can immediately join another group.
Released seats are terminal: old completion, disconnect/reconnect, deadlines and
callbacks cannot transfer or remove a player in a later run. A return failure or
timeout retires only that connection. Disconnect during an individual return
retires its seat rather than aborting the remaining players. The final released
seat ends and disposes the empty run. Frozen run members remain the original
participant snapshot, not a live list of players still watching.

One RoomGame owns only one run's rules. `prepare(run)` returns SessionResult,
`start(run)` starts rules, `stop()` freezes them, and `completed(RoomOutcome)` ends
them. The base prepare succeeds; base stop disables this node's processing.

After `completed`, the run enters ENDING with that outcome (sent to clients; RUN
chat closes) and `stop()` is called at once. The SDK then moves each remaining
player back to the map and Character state they had when the run was launched,
position included. A player not back within `RoomRules.prepare_seconds` is
disconnected with `ROOM_RETURN_TIMEOUT`. When everyone is back, the Room is OPEN
again, every Ready is cleared and the run map closes. Do not move players yourself.
Never call server.stop or finish_match to end a local run. Game-specific RPCs
still validate their actual sender and this run's current authoritative scope.
For a local run whose transfers are owned by RoomService:

```gdscript
var player := server.player_for_peer(multiplayer.get_remote_sender_id())
var current_run := run.view()
if player == null or current_run.phase != RoomRunView.Phase.RUNNING:
    return
if server.map_of(player) != current_run.map_id:
    return
# Apply the game's validated command to this run only.
```

Do not expose a generic client-requested `server.transfer` endpoint that can
bypass room membership. Account IDs, map names and run IDs supplied by a client
are not proof of participation.

### Round state, spawns and disconnects

This describes local execution (the default).

**Round state.** Scores, health and team lists are game messages, not movement. Send
them with a reliable RPC on a node that exists on both ends for the whole session (the
`team_match` example uses its root node) to the peers of `run.players()`; find a
player's peer with `server.player_for_peer()` over `multiplayer.get_peers()`. Include
`run.id`, and on the client drop a message unless `session.rooms.current_run` has that
id. Send on every change and again whenever a player gets a new Character (after a
reconnect): `examples/team_match/game.gd` resends its `team_baseline` this way.
The final result needs no RPC: clients receive `current_run.outcome` (its `reason`
and up to 8 KiB of `data`) from ENDING on, so put scores you want shown after the
round there.

**Spawn positions.** `start(run)` is called only after every seated member's
Character has arrived on the run map and its client has loaded it, so every
Character exists in `start()`. A disconnected member delays local start while its seat is held. The prepare
deadline still bounds game preparation and transfer/loading for connected members.
When only offline seats remain unready, their reconnect deadlines bound the wait.
A later reconnect brings a new Character without another `start()`, so also place
each new Character. `server.character(player)` returns the Character to place. In
rollback mode (the default) do not set its `position` from RoomGame; write a teleport
with `set_movement_data()` ([MoveSync guide](../move_sync/README.md#server-teleport-within-a-map)).
The `team_match` example sets `actor.position` directly only because it runs in
snapshot mode. For the composed typed Player, follow the
[Character guide](../docs/character.md) instead.

**A member disconnects.** RoomGame has no hook for it.

- While the member is offline, `run.players()` leaves them out; `run.view().members`
  keeps the frozen launch roster. Check `run.players()` from the game's own update, or
  connect `server.rooms.membership_changed`, which fires on every room, member or run
  change, including a member's connection.
- A member who reconnects within the active reconnect window (default 120 seconds, following MPS's advertised `room_seat_window_ms` when left at the default; explicit `RoomRules.reconnect_seconds` takes the earlier of the local value and MPS's window, or clamps to 300 seconds when offline) returns to
  the same run: the SDK moves them back into the run's map with a new Character,
  `run.players()` lists them again, and `start()` is not called again. Restore their
  round state from the game's own records.
- Expiry removes only the absent member. The remaining players continue the run.
  If no seats remain, the room retires the empty run. The disconnected account
  cannot restore an expired seat by retrying. Final saves use the normal Visit
  closing protocol while the room retains membership for a new admission.

`session.rooms.current_run` never shows FINISHED or ABORTED: it is cleared when the
client returns. (After a failed dedicated launch, `return_completed`'s `result.run`
is ABORTED with its reason.) Tell an abort from a game result by `outcome.reason`
(for example `prepare_timeout`, `map_transfer_failed` or
`outcome_invalid`, against the reasons your RoomGame emits). LOCAL runs have no time limit once running (`RoomRules.duration_seconds` applies to
dedicated runs only; `prepare_seconds` bounds preparation, `prepare_timeout`): a run
lasts until RoomGame emits `completed`, every member has left through
`return_player()` (`players_returned`), the room is closed, a member's transfer into the run map fails (`map_transfer_failed`),
preparation fails (`prepare_failed`, `map_open_failed`, `game_invalid`) or the
server stops.

Games can still decide their own win conditions, for example by checking
`run.players(team)` and emitting `completed` when a team is empty.

## Lifetime and limits

Local rooms, queues and results disappear with the Pod. Dedicated execution
keeps a bounded coordination record in MPS; it does not persist the waiting room
or promise game recovery. Idle empty rooms are removed.
One account has one group/queue occupancy. RoomRun roster and RoomLaunchPlan are
frozen at launch; reconnect resolves a new current connection without replacing
participants or starting the game again. A server-owned subscription generation
identifies each current binding even when a numeric peer ID is reused. Admission
departure retires that binding; replacement clears its arrival/load state and
invalidates pending transfer callbacks. Duplicate current subscriptions keep the
same generation. Successful prepare precedes all arrival dispatch; one run loop
owns transfers and readiness. Prepare/return and offline recovery have
finite budgets; late callbacks cannot restart a retired run.

Server defaults: 32 rooms, 8 concurrent runs, 4 players per room
(configured max_players is at most 64), 120-second queue expiry,
30-second prepare/return and 120-second reconnect budgets. The queue itself is capped at
128 group tickets. Room data is bounded to 8 KiB of plain values with bounded
nesting; objects/resources are rejected. Commands are rate-limited per admitted
connection. Sequence high-water marks prevent replay after receipt cache eviction.
A lost command response reports ROOM_OUTCOME_UNKNOWN; refresh authoritative state
before expressing a new intent. It does not mean the server canceled the command.

This release supports continuous local-room assemblies. Ordinary local rooms
reject assigned `match_game`, `world_state`, persistence entry hooks and
cross-World transfer hooks. Global matchmaking is the narrow transfer-enabled
exception. Account-bound data APIs remain available for explicit game-owned data,
without promising room recovery. Independently, set
`rules.execution = RoomRules.Execution.DEDICATED` to run each frozen group in a
private child World using the same release. See [dedicated rooms](../docs/dedicated-rooms.md)
for managed runtime requirements, return semantics and the optional close hook.
Dedicated grouping still occurs in the lobby Pod; `global_matchmaking` instead
forms the FIFO group across existing World Pods. Local execution remains default.

The additive room RPC schema is version 1. Use matching client/server SDKs;
older servers without this endpoint cannot serve room-enabled clients. Failure
is explicit; there is no fallback to MPS Lobby. New room formation stops when managed drain begins. Original platform entry,
authorization, signaling and World lifecycle still use their existing services.

## Room and run chat

Use [session.chat](../chat/README.md) with ChatScope.ROOM or ChatScope.RUN.
Membership is resolved by this RoomService, not by MPS Lobby. RUN chat retires
at ENDING; ROOM persists only while the same group remains. No manual channel
join or recipient list is required. `room_id_for(player)` / `run_id_for(player)`
return the current server-owned audience ID or an empty string.

### Several team pools with manual rooms

`RoomRules.matchmaking_queues: Dictionary[String, RoomMatchRules]` configures up
to 32 named, independent pools. It is mutually exclusive with `matchmaking`.
Each pool's product must fit `max_players`; the ordinary room capacity still
uses `min_players..max_players`. This lets a game retain manually started rooms
and offer map/mode-specific 1v1, 2v2, and other exact-team queues in one Pod.
Set `queue_seconds` before server startup (default 120, at most 3600 seconds).
The authority owns expiry and cancellation; polling or reconnect does not renew
it. All queues share the existing room/run limits and whole-party reservations.

```gdscript
var rules := RoomRules.new("fps", GAME, 1, 10)
rules.queue_seconds = 30.0
rules.matchmaking_queues["harbor_1v1"] = RoomMatchRules.new(2, 1)
rules.matchmaking_queues["harbor_2v2"] = RoomMatchRules.new(2, 2)
# Client: await session.matchmaking.enqueue("harbor_2v2")
```

Configure policies before setup: keys, dimensions and duration are captured;
the predicate object remains game-owned and reads cached conditions. The bounded
solver completes/rotates a search round before advancing to the next named pool.
A successful combined room and `run.plan.data()` carry `{"queue": selected_key}`.
Game `can_start` can dispatch its content/rules from this key. Direct manual
Start remains governed by game `can_start`; named pools do not impose a manual
faction model or let callers mutate SDK membership. All match callbacks still
precede atomic commit, with current tickets/deadlines rechecked afterwards.

On the server, `rooms.view_for(verified_player)` returns a detached current room
or null; `rooms.member_id_for(verified_player)` returns its public room member ID
or empty for an invalid binding. `rooms.public_rooms()` returns detached public room content for game-specific
directory labels and excludes private rooms. These projections let game-owned faction and
presentation policies use public IDs without exposing account mappings. They do
not authorize a new request from an old actor or cached peer. Resolve each sender
through `SessionServer.player_for_peer`, then check room phase/run/map as needed.

## Dedicated execution

Set `rules.execution = RoomRules.Execution.DEDICATED` for a private RoomRun shard.
See [integration, lifecycle, persistence and rollout](../docs/dedicated-rooms.md).
The default remains local; dedicated games require managed WorldTransfer support.
