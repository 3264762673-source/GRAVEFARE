# Advanced matchmaking policies

First complete [the basic group and round flow](rooms-matchmaking.md).
This page adds exact teams or named queue pools; neither is needed for a simple
cooperative room. Matching remains local to the lobby runtime, including when
the resulting round runs on a dedicated server.

Choose **one** policy: `matchmaking` for one exact-team queue, or
`matchmaking_queues` for several independent pools. Keep the same readiness,
return and sender-validation rules from the basic guide.

## One exact-team queue

Require `room_match_rules.gd`, `RoomRules.matchmaking` and
`RoomRun.players(team)` in the selected package; basic Room support alone is
insufficient. This configuration uses the mode name as its queue key:

```gdscript
var rules := RoomRules.new("pvp", PVP_GAME)
rules.matchmaking = RoomMatchRules.new(2, 5)
var server := SessionServer.start(self, {"player_scene": PLAYER, "rooms": rules})
```

Client enqueue/cancel stays unchanged. Positive team_count × team_size (at most
64) defines the exact run size; legacy min/max apply to ordinary rooms when
`matchmaking` is null. Premade capacity is at most team_size, independently of
run size. Parties never
split: 4+4+2 players cannot form 5v5; adding two solos can form 4+1 vs 4+1 and
leave the pair queued.

Subclass `RoomMatchRules.allows(teams: Array[Team]) -> bool` only for extra game
conditions. Each Team has one-based `id`, `parties` and `players()`; a Party has
verified `players` and `waiting_seconds`. Use cached server ratings/roles. The
predicate is synchronous, fast and side-effect-free: no awaits, Storage reads
or room mutations. False keeps tickets queued while other assignments are tried.
The SDK revalidates tickets/participants and `can_start` before consuming them.
Packing is bounded and best-effort, not a global optimum or starvation guarantee.

Use `run.players(team_id)` for current verified team participants and
`server.character(player)` for game-owned spawns. In this single-policy mode,
direct Start on an incomplete or unassigned premade returns
`MATCH_TEAMS_REQUIRED`. Local completion retains the combined room/teams for
Ready-and-replay; requeueing a room larger than one team
returns `MATCH_PARTY_TOO_LARGE` and requires reforming premades. Start from the
installed `examples/team_match` and its tests when available.

## Named pools alongside manually started rooms

For independent map/mode queues and manual rooms, use
`RoomRules.matchmaking_queues` instead of `matchmaking`; the two are mutually
exclusive. Configure keys, dimensions and expiry before server startup:

```gdscript
var rules := RoomRules.new("fps", FPS_GAME, 1, 10)
rules.queue_seconds = 30.0
rules.matchmaking_queues["harbor_1v1"] = RoomMatchRules.new(2, 1)
rules.matchmaking_queues["harbor_2v2"] = RoomMatchRules.new(2, 2)
var server := SessionServer.start(self, {"player_scene": PLAYER, "rooms": rules})
# Client handler: await session.matchmaking.enqueue("harbor_2v2")
```

Up to 32 named pools are independent; each pool's exact player count must fit
`max_players`. Premades must fit one team of the selected pool. Ordinary room
limits retain min/max_players and manual Start uses game `can_start`; configuring
named pools does not impose the single-policy mode's manual-start team gate.
Each matching callback still runs before the SDK atomically consumes tickets.

All pools share room/run capacity and whole-party reservations. `queue_seconds`
is positive, defaults to 120 and is at most 3600; a 30-second timeout is a game
choice, not the default. Expiry is server-owned; polling/reconnect does not renew
it. An expired ticket is dropped without a failure result: `session.matchmaking.changed`
fires with an empty ticket ID (as after a match or a cancel; on expiry `current_run`
stays null and a queued Room is OPEN again). A member going
offline cancels its group's ticket at once. There is one queue occupancy per
account across the pools.

Matched Room data and `run.plan.data()` carry `{"queue": selected_key}` so game
`can_start`/RoomGame can select content. The run's scene key remains
`RoomRules.mode` (here `fps`), so client `room_scenes` uses that key, not the pool
name; select pool-specific content using the metadata. Server
`rooms.view_for(player)`, `member_id_for(player)` and
`public_rooms()` provide detached room/member projections for game-owned faction
and directory UI; public_rooms excludes private rooms. Re-resolve the actual
sender and validate current phase/run/map instead of trusting cached peer IDs.

## Verify the policy you selected

Check whole-party packing, rejected conditions, queue cancellation and reconnect.
For named pools, also check pool isolation and authoritative expiry. A successful
enqueue response does not mean the round is playable: wait for `run_ready`.
Use the session template's `examples/team_match` as the complete caller.
