# Run a round on a private server

After a game completes, the SDK confirms its outcome with the platform and then
observes return progress through read-only status requests. It retries the same
outcome only while confirmation is unknown, including after a lost response.
Confirmed RETURNING/CLOSED receipts stop finish submissions; player return still
requires the existing authoritative transfer and client return-completed signal.
No game-side retry loop or new setup is needed. Use the matching platform service
that compares repeated outcomes by canonical JSON value, including after a
PostgreSQL JSONB round trip; genuinely different outcomes remain conflicts.

Use this with [rooms and matchmaking](rooms-matchmaking.md) when a round needs a
private runtime or one lobby mixes local and remote games. Start from
`godot-session`, not an assigned whole-runtime Match. Players form groups and queue on the lobby server; the selected group then plays
on a private temporary server. This does not match players across lobby servers.

First run the session template's `examples/dedicated_rooms` with a compatible
hosted backend and entry flow. Its README supplies the complete game-owned
RoomGame and scenes. The snippets below show the configuration difference from
local rooms; COOP_GAME, PLAYER and ARENA are those game-owned PackedScenes.

Child startup confirmation keeps the platform-assigned startup deadline, including
while awaiting a ready response. Ending or return cleanup has its own time budget
and cannot extend startup. Expired or closed preparation reports
`ROOM_RUN_PREPARE_FAILED`; a retired runtime reports `ROOM_RUN_RETIRED`. Context
observation budget expiry is recorded as `ROOM_RUN_CONTEXT_TIMEOUT` and reports
a context startup failure. Handle the existing server startup failure rather
than adding a game-side retry loop. Transient confirmation errors can still
retry the same run within its original budget without preparing the game twice.

## Game assembly

Separate server/client excerpts, using game-owned PackedScenes:

```gdscript
# Server-only script (or load session_server.gd dynamically in a shared entry; see session.md).
var rules := RoomRules.new("coop", COOP_GAME, 2, 4)
rules.execution = RoomRules.Execution.DEDICATED
rules.duration_seconds = 900
var server: Node = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {"player_scene": PLAYER, "rooms": rules})
```

```gdscript
# Client: retain one GameSession across runtime changes.
var session := GameSession.start(self, {
    "player_scene": PLAYER, "room_scenes": {"coop": ARENA},
})
```

Check startup results and bind failure/readiness signals. Once ready, use the
normal create/join/Ready/start or matchmaking APIs from the room guide. Keep
gameplay disabled until `run_ready`; an accepted start request does not mean the arena is ready to play.

The manifest must use `runtime_kind="world"` and `world.supports_transfer=true`.
Dedicated runs do not themselves require `world.routing="map"`. If the public
World is map-routed, use [the combined assembly](map-shards.md#compose-with-dedicated-rooms):
retain its `world_prepare`, entry and close hooks rather than replacing that
bootstrap with the minimal room-only excerpt above.

For a mixture, enable DEDICATED at setup, then subclass RoomRules and override
`execution_for(room: RoomView) -> Execution` to choose LOCAL or DEDICATED per run.
The choice is evaluated before commit and frozen. Selecting DEDICATED without
setup support fails with `ROOM_EXECUTION_UNAVAILABLE`; it never falls back to
local execution. A local preview must explicitly select LOCAL.

Pass validated game settings in `RoomSpec.data`; consume their frozen copy via
`run.plan.data()` when creating the game. A remote child cannot read the parent
process's mutable settings or nodes. Use the same release, player scene,
RoomGame and scene-key contract on both sides.

## Launch, finish and return

The platform starts the private runtime and the SDK moves players into it.
Keep the same client GameSession, but resolve server-side players and Characters
again in the destination. Do not retain objects from the old runtime.

`RoomGame.prepare(run)` prepares the arena before source retirement.
The SDK first reads its assigned context, with bounded recovery from a lost
response or retryable service error. It then confirms preparation with the
platform, retrying the same ready operation within the assigned startup
deadline; it does not prepare the game again or allocate another run.
An authoritative rejection, invalid confirmation, retired runtime or expired
deadline fails startup. Games do not add a separate confirmation loop.
`start(run)` begins once all frozen seats have arrived and loaded. Game rules
own scores and spectator controls. For an allowed early exit, validate the
current sender/run and call `server.rooms.return_player(player, run.id)`.
Emit `completed(RoomOutcome)` to return remaining players and close the child;
do not call `finish_match()` or stop the lobby server.

Wait for `session.rooms.return_completed` before showing a usable lobby.
Remote results may have `run == null`; use `return_run_id` to identify the old
run. The former lobby Room is not restored: returned players form another group.
The parent may host new groups after the remote launch, independently of the
child. Old return/finish events must not affect a player's newer group.

For a map-routed World, return preserves the exact parent map shard. Legacy
non-routed Worlds may use a compatible public World of the same release if the
original parent cannot be used. Neither path treats a full/unavailable
destination as successful return.

### Return to the entrance

In a map-routed World with a `world_entry` hook, the SDK freezes each
participant's origin map and Character movement state at launch.
Dedicated departure writes that entry through the existing source
World/account checkpoint barrier, including Worlds without map-shard routing.
Fractional Character coordinates and typed State use the same canonical JSON as
Storage when preparing checkpoint handoffs.
On a platform-authorized RoomRun return, SDK
selects this checkpoint after the game's admission hook succeeds, including when
the parent runtime restarted. The game still loads its progress in `world_entry`;
it must apply the SDK Character's restored placement to any separate custom body.
Games using the SDK Character directly need no extra return save or retry loop.
An old World without a checkpoint retains the game's normal entry fallback.

For a separate custom body, override `RoomRules.return_entry` on the server and
return `MapEntry.new(origin.map_name, state)` with its current placement merged
into `origin.state`. The map must stay unchanged and the state must match the
Character schema, otherwise launch fails with `ROOM_RETURN_ENTRY_INVALID`.
Typed entries must contain the complete canonical State, including nullable references.
Return `null` to refuse the launch. Selection is synchronous,
validated before committing the run, and returns detached values. This hook
also applies to local runs. It does not replace game-owned durable rewards.

The registered session template uses the SDK Character and needs no adapter.

`duration_seconds` covers gameplay plus spectating (30–3600 seconds); preparation
has a separate budget. `max_runs` limits runs being prepared by the lobby, not all
ongoing private runs.
The backend separately limits active private runs. A private run can continue
while the lobby runtime sleeps. Crashed RoomGames do not resume, and this version does not support new spectator
invitations or cross-release transfers.

If the platform refuses the launch, the run ends ABORTED with the outcome reason
`launch_rejected` (`launch_cancelled` when the launch ends without starting,
including when the game closes the Room during the launch and the platform cancels it
before it starts; the Room is then not dissolved, and a launch that already started
completes normally): online members stay in the Room with Ready cleared, offline members are
removed, and `return_completed` carries `ROOM_LAUNCH_FAILED` with `result.run` in
phase ABORTED. The launch has a 180-second local deadline from the moment it starts.
If a launch or status request fails, or its reply cannot be read, after that
deadline, seated players still online are disconnected with `ROOM_RUN_OUTCOME_UNKNOWN`
and the run ends with `launch_unknown`. While requests keep succeeding, a launch the
platform still reports as preparing is polled until the platform starts or cancels it. When the platform ends
a running private run (for example at `duration_seconds`), it ends with
`remote_cancelled`, and the players return when the platform asks for it. What happens to players when a private runtime crashes is
decided by the platform.

## Persistence and closing

`server.context()` exposes `world_shard_id`, `shard_purpose`, `parent_shard_id`
and `room_run_id`. During child preparation, `run.plan.parent_shard_id` provides
provenance before listening. Parent linkage is not a storage namespace or ACL.
Private child World records are isolated; durable rewards need an explicit
game-owned save policy, not an ephemeral child prefix for all player progress.

Override `RoomRules.close_player(player, context) -> SdkResult` only to stop/join
custom player work and confirm its saves. SDK closes its own input/data handles.
Set `transfer_task_scope="EXTERNAL"` when custom work outlives the process.
Unknown writes or jobs remain a failure/isolation condition, not confirmed save.
For a map-routed public shard, SDK also calls the World close hook; the child
only runs RoomRules close and must not write overworld checkpoints.

## Availability and verification

Dedicated runs require a compatible hosted backend and host entry flow. If that
capability is unavailable, report the failure; do not silently substitute a local
run. Direct-mode room tests cannot prove managed shard allocation.

The initialized session template includes `examples/dedicated_rooms/README.md`.
Verify two concurrent runs, all-player start, early return then regroup,
completion, parent return and launch failure. Keep input disabled until the
current run is ready. Check that returning players can start another run and
that one run cannot see or modify another run's game state.

### Diagnosing a pending run

Managed servers emit `ROOM_RUN_HTTP` for each dedicated RoomRun HTTP attempt.
Use `action` to distinguish `context`, `create`, `ready`, `status`, `activate`,
`finish`, `return` and `cancel`. Successful status polls use the server DEBUG
log level. Other successes use INFO and failures use WARN. Match `request_id`
with MPS for one attempt and `run_id` across attempts. A retried create uses
the original run ID and frozen seats with a fresh request ID.

`role` identifies the requesting source or target, and `runtime_epoch` belongs
to that requester. Bootstrap can establish the role and run ID from its reply.
An unsuccessful first bootstrap can lack both. `run_state` is the last known
assignment state. `expected_seats` counts frozen seats, and `arrived_seats`
counts completed local arrivals at target dispatch. Validate client scene
readiness and MPS seat commitments separately.

`stage` distinguishes local preconditions, request start failure, transport
failure, HTTP rejection, invalid response envelopes and received responses.
Dispatched requests carry `request_id`, `timeout_ms` and `elapsed_ms`.
An HTTP rejection has an observed `http_status`. A `RESULT_TIMEOUT` with
no HTTP response leaves the operation outcome unknown. Use its request ID to
find the server decision before attributing it to allocation or seat arrival.

An injected runtime may supply its own result. When the adapter supplies no
native HTTP observation, `stage` is `unobserved`. Room and seat information
still reflects local dispatch. The SDK omits HTTP status and timing in that
case. A native result keeps the observation private to its own HTTP attempt.

## Resume after a runtime failure

With automatic recovery enabled in MPS, a failed private run can resume from
its last committed Storage values under the same run ID, frozen seats and seed.
The run keeps its original absolute deadline. Uncommitted progress may be lost;
Storage keys are committed independently. The game's existing preparation hook
must restore its own saved state and use the run ID for idempotent side effects.
A resumed runtime runs preparation and start hooks again; a start hook must not
issue a second reward merely because a process restarted.

The SDK retains the completed private transfer as the player's authenticated
recovery handle. When that runtime disconnects, GameSession suspends input and
observes recovery with server-directed backoff. It follows a new private
transfer only for the same account, client, realtime session, World and release,
then performs fresh admission and scene readiness before gameplay resumes.
Games keep using `GameSession.start()`; no polling or ticket handling belongs in
game code. `world_transfer_changed` reports `RECOVERING_ROOM_RUN` while waiting.

Recovery observation has a fixed fifteen-minute ceiling and is shortened by the
run's deadline. MPS owns the persisted 10/30/90-second delays and three-attempt
startup budget. Closing the session, changing authentication, or losing client
ownership ends recovery immediately and prevents late responses from reconnecting
it. Finished, cancelled, returning or expired runs remain terminal. External tasks or writes with unknown outcomes can require
operator cleanup instead of automatic admission. This behavior requires the
matching MPS recovery protocol; older clients keep their existing failure flow.

If a player disconnects while their child room is requesting a return, the
room can still save and retire that original Visit. Reopening the game uses
normal lobby admission once the platform has settled the transfer. An
unconfirmed save or write can still require isolation.
The room rejects a changed player or Visit with `ROOM_RUN_PLAYER_CHANGED`.
