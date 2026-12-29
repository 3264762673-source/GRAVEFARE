# Keep server ticks within budget

The server advances every map in fixed network ticks (30 per second by default,
about 33 ms each). When the work done for one tick takes longer than that, the
server falls behind: it runs several ticks in one frame to catch up and sends
state late. Client clock recovery can soften what players see, but it cannot
create server capacity. Bound the server's work instead of changing timing or
prediction settings to hide overload.

During catch-up the server can combine several unsent updates for the same
visible entities. The newest update keeps eligible input timing feedback so
the client can adjust its clock. Games keep sending controls through the
existing session API. Sustained overload can still cause visible stalls.

This guide covers game code that runs on the server and grows with the number of
players, NPCs or map size: NPC and bot decisions, pathfinding, scans over many
entities, spawning and periodic settlement. The SDK owns the tick clock,
synchronization, prediction and transport (see [What not to change](#what-not-to-change)).

Two problems share these measurements but not their fixes. A tick that finishes
late is a latency problem: keeping each tick short is the goal, and spreading
deferrable work across frames helps. A server process that uses too much CPU is a
capacity problem: spreading work moves its cost to later frames without reducing
it. In both cases, first [remove repeated work](#remove-repeated-work), then spread
what remains only when one frame cannot afford it.

## Measure before changing code

A character that freezes and then jumps can also come from the network or the
client. Correlate server, client and network evidence before assigning a cause
([Diagnose lag](lag-diagnostics.md#interpret-evidence-conservatively)).

On the server:

- **Execution metrics.** With monitoring enabled (the default), the server
  attempts a `gamewave.monitoring_snapshot` event to stdout every ten monotonic
  seconds by default, subject to the event quota. Its
  `payload.execution` object reports `network_tick_elapsed_ms`,
  `tick_loop_elapsed_ms`, `tick_over_budget`, `loop_over_budget`,
  `max_ticks_per_loop`, `backlog_ticks`, `sim_wall_ratio`, `simulation_seconds`
  and `latest_local_tick`. These scalar execution observations stay in each
  automatic health record; they do not wait for a network or performance group.
  All seven scalars reserve projection space before optional detail. The two
  elapsed-time windows and other optional execution fields may be omitted when
  `monitoring_group.truncated=true`; see the [log budgets](lag-diagnostics.md#automatic-server-log-groups).
  During steady active simulation, sustained over-budget ticks together with
  growing backlog or a simulation/wall-time ratio below 1 are evidence that the server is falling
  behind. A low ratio alone does not identify the cause; startup, pauses and time
  spent outside the measured callbacks also affect it. An unavailable clock is
  not a zero-load observation: the ratio is `null` and backlog can be `null`
  (or `-1` in a complete legacy snapshot).

  `tick_over_budget` counts measured tick spans longer than one tick period.
  `loop_over_budget` compares a loop with the combined period of all ticks in
  that loop, not with one host-frame budget: eight individually cheap ticks can
  still make one long frame without increasing that counter. These spans are
  elapsed time, not process CPU, and end when the observer's completion handler
  runs; later handlers and work outside the spans are not included. Correlate
  them with frame timing and named stages rather than treating them as total
  server cost.
- **Your own stages.** Time one game system on the server and record it as a
  named stage. Complete local reports expose `payload.execution.stages`.
  Automatic stdout puts interval stage summaries in
  `gamewave.monitoring_performance` under `payload.performance.duration_scopes`,
  normally every sixty seconds; see [automatic log groups](lag-diagnostics.md#automatic-server-log-groups):

  ```gdscript
  # Server only, around one game system's work.
  var started := Time.get_ticks_usec()
  _run_bot_planning()
  var metrics := SessionMetrics.instance()
  if metrics != null:
      metrics.monitoring().record_stage("bot_planning",
          float(Time.get_ticks_usec() - started) / 1000.0)
  ```

  The collector keeps at most 16 distinct stage names, shared with the SDK's own
  stages; further names are ignored. Use a small fixed set of system names, never
  entity IDs.
- **Game-owned callbacks.** The execution metrics measure the SDK's network-tick
  spans, from `NetworkTime.before_tick` to `after_tick`. Handlers connected to
  `on_tick`, and `before_tick` handlers that run after the observer's, are inside
  those spans. A node's own `_process()` and `_physics_process()` and ordinary
  `Timer` callbacks run outside them, so the tick metrics can look healthy while
  these callbacks use most of the CPU. Time each such system as a named stage as
  shown above.
- **Process CPU.** When the problem is CPU usage rather than late ticks, compare
  the server process's CPU time from the host (for example the container's CPU
  metric) together with the cumulative time of your stages over the same
  completed work. Elapsed tick spans are not process CPU. Several `Performance`
  monitors report values only in debug builds; a zero from a release server is
  not evidence of zero load.

  A headless server does not busy-loop by default: Godot 4.7 waits between
  main-loop frames when the display cannot draw, by default about 6.9 ms
  (`application/run/low_processor_mode_sleep_usec`), so an idle server still runs
  its main loop at roughly 144 frames per second, not at the network tick rate.
  That small idle cost is expected and is not a leak. High CPU on an idle or lightly
  loaded server therefore points at game or SDK work first. Do not add
  `OS.delay_usec(0)` or other sleeps to every frame (on Windows a delay below one
  millisecond sleeps a whole millisecond), and do not use `--fixed-fps` (it
  decouples game time from real time) or `--frame-delay` as a frame limit.
  `Engine.max_fps` limits main-loop frames, not physics ticks, and lengthens the
  idle wait only when its frame interval is longer than that sleep; recommend a value only
  with process CPU, tick latency and completed work measured under the target load.
- **Diagnostic summaries.** A diagnostic server build can also emit
  [server performance summaries](logging.md#opt-in-server-performance-summaries):
  set `gamewave_sdk/server_performance_stdout=true` and attach the collector
  before starting `SessionServer`.

The console `perf detail` command reports the process running the console; on a
client it describes the client, not the server
([Console](console.md#performance-timing-scope)).

When stage timing points at a system but not at the code inside it, profile that
system before rewriting it.

## Remove repeated work

Before making work incremental or spreading it across frames, look for work that
produces the same result more than once. Count how often each step of a
per-frame or per-tick path runs for each player and each map, not only how long
one call takes: a cheap call repeated for every player, every map and every frame
is often the largest cost on the server.

- **Copies made to read one field.** A deep copy (`duplicate(true)`) of a profile,
  inventory or world state costs the size of that state on every call. Inside a
  per-frame loop, read the field through a narrow accessor on the server object
  that owns the data. Keep copies where data crosses an ownership boundary: before
  sending it, saving it or passing it to code that may modify it.
- **Work that runs more often than its result is used.** `_physics_process()` runs
  at `physics/common/physics_ticks_per_second` (60 by default), `_process()` once
  per main-loop frame and network ticks at the SDK tick rate (30 by default); none
  of these counts matches another. Compute a value at the rate it is consumed: a
  count used only by a message sent ten times per second does not need computing
  on every physics tick, and a value that changes only on events can be updated
  by those events.
- **Invariant work inside loops.** Compute values that do not change during a loop
  once, before the loop: a key derived from the player and character, a hash, the
  `Array` returned by `Dictionary.values()`, the list of living players.
- **Derived values recomputed every frame.** Recompute a count or summary when its
  source changes, keyed by a revision or generation that the owner already
  updates. Cache only when every change path updates that key; if you cannot list
  them all, make the computation cheap instead of caching it.
- **The same message built for each recipient.** When the game sends its own view
  of a map to players, build the part that is the same for everyone on that map
  once per send, then add each player's own fields. Do not serialize or compress
  identical content separately for each player, and send large personal data only
  when its revision changes. Treat the shared part as read-only once built. This
  applies to game-owned RPCs; SDK synchronization is not tuned from game code
  ([What not to change](#what-not-to-change)).
- **Searches that fail every frame.** When a lookup such as "nearest target in
  range" finds nothing, wait a short interval before searching again instead of
  repeating the same empty search on every frame.
- **State kept after players leave.** Release per-player and per-account server
  state once the player has left and any required write is confirmed. Never drop
  an unconfirmed save or reward to free memory: keep it in a bounded pending set,
  and let periodic retries iterate that set rather than every account the process
  has served.
- **Maps with no players.** Where the game's rules allow, advance an empty map
  less often or only on events, and keep rules that must continue (respawn
  timers, a persistent world clock) correct when a player returns.

For example, a server that deep-copies a whole profile for every player, every
map and every frame only to read the character ID (`profiles` is the game's own
server object that owns profiles; `actor_key()` is a game function):

```gdscript
# Server only. Before: one full profile copy per map, per player, per frame.
func _actor(player: GamePlayer) -> String:
    var profile: Dictionary = profiles.value(player) # returns duplicate(true)
    return actor_key(player.id, str(profile.get("character", {}).get("id", "")))

func _pending_rewards(player: GamePlayer) -> Array:
    var result: Array = []
    for map: String in maps:
        result.append_array(rewards[map].get(_actor(player), []))
    return result
```

```gdscript
# Server only. After: read the field in place and derive the key once per call.
func _actor(player: GamePlayer) -> String:
    return actor_key(player.id, profiles.character_id(player)) # no copy

func _pending_rewards(player: GamePlayer) -> Array:
    var actor: String = _actor(player)
    var result: Array = []
    for map: String in maps:
        result.append_array(rewards[map].get(actor, []))
    return result
```

Such a change must not alter results. Run the same fixed workload (fixed seeds,
players and frame count) before and after, and compare a digest of the resulting
state and of the messages sent.

## Keep atomic work atomic

Never stop these part-way:

- a model's `simulate()` or `apply_command()`, and a MoveSync `_move_tick()`;
- applying the inputs already admitted for a tick;
- an effect that must happen all at once: a charge and its reward, damage to every
  target of one explosion, a trade.

Model callbacks must give the same result from the same State, input and Step;
they must not read wall time, `await` or skip entities to meet a time cutoff.
The local predicted Character's simulation and pending Actions can run again
during client replay. Typed server ticks commit permanently: replay does not
rewind committed damage or Storage. Keep external I/O and game-object side
effects outside model callbacks. See [authority and replay](simulation-advanced.md#authority-and-mixed-policies).

Make atomic work cheap rather than interruptible: keep each callback's work
bounded, and bound the inputs of an atomic effect (for example the number of
explosion targets considered) instead of processing whatever part fits in the
time available. Separate `server.command()` calls are not an all-or-nothing
business transaction: one target can reject its command while another accepts.
Respect the [typed ingress and output limits](simulation-advanced.md#capacity-and-atomic-failure)
when choosing how to represent an effect.

## Spread deferrable work across frames

Deciding *what* an NPC should do next can usually finish a few frames later
without changing anything already committed. Planning, pathfinding, target
selection, spawn-point selection and computing a settlement are such work. Spread
it only when it grows with players, NPCs or map size; a small loop with a fixed
bound needs no queue.

Run deferrable work on the server as a queue of small units, outside `simulate()`,
`apply_command()` and `_move_tick()`. The queue must keep these rules:

- **Start and stop explicitly.** Start it with the current `SessionServer`. On
  stop, disable processing, reject new requests and invalidate outstanding
  results before clearing state. A result computed by an earlier run, or for an
  older request about the same entity, is never applied.
- **Bound everything per callback.** Bound admission, queue capacity, the work of
  each unit (for example the number of search expansions or candidates checked)
  and every pass the callback makes. A limit on planning units does not bound a
  separate pass that refreshes Controls for every NPC: state the largest roster
  you support and count that refresh too.
- **Bound units before adding time cutoffs.** Cap both unit size and the number
  of units per invocation. Outside model callbacks, an optional elapsed-time
  cutoff may yield between bounded units, but cannot preempt a long unit or
  guarantee a host-frame budget. Physics callbacks and network ticks are
  different schedules; several callbacks or catch-up ticks can run in one host
  frame, so a per-callback count alone is not a shared frame budget. Measure
  elapsed time and total frame cost. The example below bounds work per physics
  callback and does not provide an SDK task scheduler or a hard time limit.
- **Compare entities by value.** SDK calls can return different entity reference
  objects for the same entity. Compare queued references with their `equals()`
  method ([entity identity](simulation-api.md#entity-identity)); do not use a
  reference object as a Dictionary key, and do not replace a complete reference
  with its numeric ID. Keep a reference as an
  identity handle across frames, but never cache that the entity is alive or
  allowed: check again through the public API before each use.
- **Expect stale results.** The world changes between frames. Re-read committed
  state before using a result; `server.entity_state()` returns `null` when no
  current state of that model is available.
- **Apply results only through public calls.** In Typed simulation, intent goes
  through `server.set_controls()` and an atomic change through `server.command()`,
  validated by the model when it executes. A command returns an operation, not
  proof of application: await `operation.wait_for_result()` and check `result.ok`
  and `result.code`, including rejection when the queue is full or the
  entity/session retires. Legacy MoveSync games use the public calls in
  [Server entities](server-entities.md). Never write State directly.
- **Refresh held Controls.** For server-owned Typed entities with a Controls
  schema, a successful `set_controls()` renews a lease. At a simulation tick 8 or
  more ticks after that submission, the entity simulates with a new Controls
  record's defaults. This is network tick age, not eight physics callbacks or a
  wall-time deadline; defaults only stop movement if the model defines them that
  way. Refresh the current plan regularly while it remains valid.
  `ERR_UNAVAILABLE` means the submission cannot be accepted now and does not name
  a cause; handle `ERR_UNAUTHORIZED`, `ERR_INVALID_DATA` and other errors
  explicitly instead of retrying them forever.

### Choose the integration before copying an example

The scheduling rules above apply to both MoveSync and Typed games. The default
2D World scaffold uses MoveSync: keep its existing integration and use
`server.spawn_entity()` as described in [Server entities](server-entities.md).
Do not copy the Typed planner below into that scaffold, or migrate its Player
and entities merely to use this scheduling example.

### Typed bot planner

[`bot_planner.gd`](examples/server_work/bot_planner.gd) is a complete server-only
caller for a Typed game. For bots of the
[Typed simulation bot](simulation-recipes.md#a-bot-without-a-fake-player), it picks
the waypoint nearest to where each bot was when its search began, examining a few
waypoints per unit. Every call it re-reads each bot's committed State and submits
fresh Controls toward that waypoint, holding still on arrival. To use it in a game:

1. **Verify the prerequisite before copying:** the session already uses Typed
   simulation with a matching EntitySync Player and registered server-owned bot
   scenes using the Server movement preset (`SERVER_MOTION`). Each bot must
   expose the model's State and Controls, including the
   3D `position` and `orientation` and the local `strafe`/`forward` axes used by
   `_steer()`. A State-only model or a legacy integer entity ID is not compatible.
   Follow the [Typed setup](simulation.md) for a game that has independently
   chosen that integration; this planner does not enable or detect it.
2. Copy it into the game's server code, for example `res://server/bot_planner.gd`,
   and set its `Model` preload to that compatible bot model. Adapt `_steer()` too
   if the game's movement fields or axis semantics differ.
3. In the server rules, add it as a child node and call `start(server, waypoints)`
   after the `SessionServer` is ready; a missing server or an empty waypoint set
   returns `ERR_INVALID_PARAMETER`. The waypoint set is copied and fixed for the
   run; to change it, call `stop()` and start again.
4. Call `request_plan(bot)` with the entity reference from a successful Typed
   spawn when a bot needs a destination. Handle `ERR_OUT_OF_MEMORY` (roster full)
   and `ERR_UNAVAILABLE` (planner stopped). `OK` only means the request was queued,
   not that the bot was validated or moved. Repeated `ERR_UNAVAILABLE` from Controls
   submission does not prove a temporary problem: once `MAX_UNAVAILABLE_CALLS`
   consecutive refreshes (one per physics callback) are unavailable, the planner
   drops the plan with a warning, which frees the roster slot. Verify the integration and model prerequisites before
   requesting a plan for that bot again.
5. Call `stop()` before the session ends.

Its limits (`MAX_BOTS`, `MAX_WAYPOINTS`, `UNITS_PER_CALL`, `WAYPOINTS_PER_UNIT`,
`MAX_UNAVAILABLE_CALLS`) are demonstration values; replace the waypoint scan with
the game's own bounded unit of work. `UNITS_PER_CALL` limits only planning: each unit reads State and
examines up to `WAYPOINTS_PER_UNIT` waypoints. Every callback also traverses the
entire roster and performs up to `MAX_BOTS` additional State reads and Controls
submissions for bots with destinations. That refresh is outside `UNITS_PER_CALL`.
Do not raise `MAX_BOTS` to the game's population without measuring both passes
and total frame cost under that load. A different refresh schedule must still
renew each active bot's Controls before its 8-network-tick lease expires; simply
spreading refreshes over more callbacks can make movement lapse.

### Compute a settlement in batches, commit it once

A payout over many records can be computed across frames, but its effect must
still happen all at once. [`settlement.gd`](examples/server_work/settlement.gd)
sums a fixed number of entries per call and, only when the total is known, sends
one `Settle` command to a server-owned Treasury entity
([`treasury_model.gd`](examples/server_work/treasury_model.gd),
[`Treasury.tscn`](examples/server_work/Treasury.tscn)).

This example also requires an existing Typed session and registered Treasury
model; it is not a settlement integration for the default MoveSync scaffold.

- Nothing reaches the Treasury while the total is being computed.
- `start()` refuses a missing server or Treasury reference with
  `ERR_INVALID_PARAMETER`.
- Entries are non-negative amounts. `begin()` refuses an empty list (treated as a
  caller error) or a negative entry with `ERR_INVALID_PARAMETER`. Entries that
  total zero are a valid settlement: the balance is unchanged, but the commit
  still consumes a settlement number. A total beyond the Treasury's limit abandons
  the settlement with `failed`. The model validates before changing anything,
  so a refused command leaves the balance and settlement number as they were.
- Within one Treasury entity's lifetime, a settlement number is applied at most
  once: submitting the same command again adds nothing. The example assumes one
  settlement producer. `begin()` is not a retry API: it derives a candidate number
  from the Treasury's committed state. After a successful settlement, another
  `begin()` is a separate payout; after `stop()`, an outstanding command may still
  consume the same candidate number. Deduplication does not survive replacing or
  resetting the Treasury; a payout that must never repeat across restarts needs a
  stable payout ID kept by the game.
- `begin()` validates and copies at most `MAX_ENTRIES` entries synchronously;
  each physics callback sums at most `ENTRIES_PER_CALL`. It returns `ERR_BUSY`
  while a settlement is computing or being submitted, and `ERR_OUT_OF_MEMORY` above
  its entry limit. Stopping during computation
  submits nothing; stopping during submission does not withdraw the command, which
  may still apply, but its result is ignored.
- The commit changes one entity's in-memory State. It does not save that State to
  Storage or atomically update other entities or external accounts. Durable
  payouts need a game-defined persistence and recovery policy, including the
  stable payout identity.

Use the same shape for other all-or-nothing results: compute in bounded batches,
then commit through one validated operation that rejects a repeat of the same
operation.

### When a queue is not needed

Work with a small fixed bound can run in full every time. Four capture points
checked against a bounded roster need no queue:

```gdscript
# Server only. Four fixed points; the roster is bounded by the game's rules.
const CAPTURE_POINTS: Array[Vector3] = [
    Vector3(0.0, 0.0, 20.0), Vector3(20.0, 0.0, 0.0),
    Vector3(0.0, 0.0, -20.0), Vector3(-20.0, 0.0, 0.0)]
const CAPTURE_RADIUS := 4.0

func capture_counts(positions: Array[Vector3]) -> Array[int]:
    var counts: Array[int] = [0, 0, 0, 0]
    for point_index in CAPTURE_POINTS.size():
        for position in positions:
            if position.distance_to(CAPTURE_POINTS[point_index]) <= CAPTURE_RADIUS:
                counts[point_index] += 1
    return counts
```

Queue work only when its cost grows with players, NPCs or map size beyond what one
frame can afford.

## Common expensive work

- **Repeated copies and per-recipient messages.** See
  [Remove repeated work](#remove-repeated-work).
- **Pathfinding.** Do not request a new path every frame. Replan when the target
  moved beyond a distance threshold, the navigation map changed or the agent left
  its path. Stagger agents so they do not all replan together, and keep avoidance
  neighbour counts small. Godot's
  [navigation performance guide](https://docs.godotengine.org/en/4.7/tutorials/navigation/navigation_optimizing_performance.html)
  describes the engine-side costs.
- **NPC decisions.** Decide less often than the network tick, at an offset per
  NPC; keep movement itself in the model, every tick. Reduce or pause decisions
  for NPCs far from every player.
- **Scans over many entities.** Avoid comparing every entity with every other one;
  use a spatial grid for game queries such as "enemies near this point". A map's
  finite `view_radius` ([Session reference](../session/README.md)) limits what each
  player receives. For `main`, opt in with `main_view_radius` at server startup.
  The server still simulates every entity,
  so this does not reduce the cost of game-side AI or searches.
- **Saving.** Save at authoritative events
  ([Storage](storage.md#personal-save-lifecycle)); do not serialize the whole
  world every tick.
- **Logging.** Do not build per-entity strings or JSON every tick; record named
  stages instead.

## What not to change

Do not work around overload by mutating SDK-owned timing or transport policy from
game code. These changes can break synchronization assumptions without reducing
the game's work:

- `NetworkTime` (tick rate at run time, tick counters, catch-up limits) and
  rollback history limits;
- the native transport (ENet throttle, bandwidth, channels) or its peers;
- client time or prediction settings, to make freezes less visible;
- `Engine.time_scale` or physics speed on the server.

Choosing a supported tick rate at project startup is a separate game-design and
capacity decision. A lower rate is not a substitute for bounding overloaded
callbacks or draining growing queues, and does not by itself establish that
overload has been fixed. Treat a rate change as an explicit gameplay and capacity
tradeoff, not an automatic step in this guide. Configure it consistently for
client and server through
`netfox/time/tickrate` (default 30); when `netfox/time/sync_to_physics` is true,
the physics tick rate is used instead. Revalidate movement, collision and input
under load after changing it. Keep `full` for release until you validate
[mobile update modes](simulation.md#mobile-update-modes) on target phones
with the same simulation clock. The server still simulates and encodes canonical
State each tick. Within Typed State publication the server distributes
eligible records before batching. Per participating observer it retains
up to six phase counters in fixed mode or eight in automatic mode and at most one phase
reference per known visible Entity. Selection compares at most six counters
per record and uses the existing visibility cleanup. Server work budgets
are unchanged.

## Verify a change

Use a reproducible load case with declared player and NPC counts and request
rates, and compare equal completed work on the same hardware. Report:

- server `tick_over_budget`, `loop_over_budget`, `backlog_ticks`,
  `sim_wall_ratio` and your stages, before and after;
- completed and rejected work, queue depth and the age of the oldest request;
- that accepted work completes or is explicitly cancelled after producers stop;
- when the goal is lower CPU usage, process CPU and the cumulative time of your
  stages for the same completed work, and evidence that results are unchanged.

Shorter ticks alone do not prove an improvement: a queue that never drains also
keeps ticks short, and work spread across frames lowers tick time without
lowering total CPU. If no suitable load runner exists for the game, say that load
acceptance is pending rather than claiming it.
