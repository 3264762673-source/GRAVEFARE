# Optional authoritative hit history

> **Experimental:** the Typed API requires explicit setup. New composed 3D Players
> use Typed simulation with rollback prediction; the neutral 2D World template
> retains its minimal MoveSync callbacks. SDK upgrades do not migrate existing
> scenes or models. See [synchronization choices](character.md#choose-synchronization)
> and the [Typed setup](simulation.md).

Use this capability for server-authoritative hitscan against past Character or
server entity positions. Ordinary movement, projectiles and current-time weapons
do not need it. It is disabled by default and adds no required signals.

This guide assumes the [normal session bootstrap](session.md) and
[typed simulation setup](simulation.md) already work on Godot 4.7. Keep both
roles on the same game catalog. SDK history owns time, retained canonical State,
identity and query retirement; the game owns weapons, interpolation rules,
hitboxes, occlusion, cooldowns and damage.

## Enable once on the server

In the game's server bootstrap, immediately after creating the server:

```gdscript
const SHOOTER := preload("res://examples/simulation/HistoryShooter.tscn")

func start_server() -> SessionServer:
    var server := SessionServer.start(self, {"player_scene": SHOOTER})
    if server != null:
        server.lag_compensation = LagCompensationPolicy.bounded(0.2)
    return server
```

The linked scene/model ship with the SDK examples; copy them explicitly into
the game. The repository's test fixture also retains them for regression checks. Use the existing session startup, failure and departure handling.
The example has simple horizontal movement and no HUD or collision-based motor;
it is a weapon integration reference, not the default practice Main scene.

`0.2` is the maximum rewind in seconds. Choose a bound appropriate to the game;
it includes accepted command age and time waiting for authority execution, not
only packet transit. `null` disables the capability. A nonfinite, zero, negative
or greater-than-one-second window is invalid; at the actual tick rate it must
also fit 120 ticks. Configure before MoveSync starts. Changing an active server's
policy is refused. The existing start options also accept this typed policy as
`"lag_compensation"` when all server configuration is assembled in one call.

The SDK automatically retains typed Character and server entity State, including
Bots without platform Player identities. Do not call a registration/recording
loop or keep a second game history. Only an enabled authority allocates this
retention; clients keep their existing prediction buffers unchanged.

## Keep the existing client action

In the client input script, capture aim on the fire press edge:

```gdscript
const Weapon := preload("res://examples/simulation/history_shooter_model.gd")

func fire(session: GameSession, aim: Vector3) -> Error:
    if not aim.is_finite() or aim.is_zero_approx():
        return ERR_INVALID_PARAMETER
    var intent := Weapon.Fire.new()
    intent.aim = aim.normalized()
    return session.queue_action(intent)
```

The SDK captures the existing logical action identity and proposed network tick.
Retries preserve both. The authority stamps first receipt itself; there is no
new client timestamp or client-reported hit. Ordinary action validation and
rejection handling still apply. Do not retry a refusal as a new physical press.

## Query inside the existing weapon callback

The complete game-owned caller is
[history_shooter_model.gd](examples/simulation/history_shooter_model.gd), bound by
[HistoryShooter.tscn](examples/simulation/HistoryShooter.tscn). Its `Fire` branch:

1. Checks current health, cooldown and captured aim.
2. On the authority, calls `step.history.for_action()`.
3. Reads the shooter's bracketing State to calculate its historical muzzle.
4. Calls `history.trace_box_3d()` using this example's small bullet box.
5. Uses the unchanged `step.command(target, Damage)` to update current health.

`simulate(State, Controls, Step)` and `apply_command(..., Step)` keep their
existing signatures. `step.physics` still means the normal Q0/Q1 projection.
Only an authority `SimAction` callback has an accepted action time; a continuous
`simulate()` call, a client replay or an arbitrary server command cannot invent
one. Current-time weapons may continue to use `step.physics` without enabling
or calling history.

Each historical query restores the current collision projection before it
returns. It does not move displayed Nodes, restore old health or replay past
damage. Damage and any events commit in the current authority transaction;
the existing action cursor prevents retries from applying them again.

## Typed view and custom game geometry

`HistoricalQuery` exposes `available` and `code`, plus readonly requested,
received, accepted, sampled and execution ticks. Seconds use that same network
timeline, not wall-clock/Unix time. `age_seconds` and `clamp_reason` explain the
selection. A bounded future clock lead is clamped to first receipt. Old actions
are rejected rather than silently moved to a newer pose. This is a bounded
server policy for an untrusted request, not proof of the physical keypress time.

`for_action(offset_seconds)` optionally applies a game-owned weapon adjustment,
such as `0.05` seconds. The SDK bounds it to the same receipt/maximum-age window;
nonfinite or out-of-policy offsets are invalid. The client action need not
contain this adjustment.

### Matching the game offset

If a game already subtracts the presentation minimum when choosing a
historical position, keep that part of its server rule aligned with
[the project's interpolation setting](simulation.md#pair-interpolation-with-game-hit-timing).
In the server action callback, this example replaces a six-tick offset
with a four-tick offset.

```gdscript
var history := step.history.for_action(-4.0 * step.delta)
if not history.available:
    return ERR_UNAVAILABLE
```

The negative offset is in seconds relative to the accepted action time.
Use the simulation step duration even if remote delivery is less frequent.
If the server already uses a validated game estimate that includes the
presentation minimum, update the estimate at its source and skip this
extra subtraction. Keep the zero-offset path for games that use the
accepted action time directly. The maximum rewind policy bounds total age, including action
transit and queue time. A request can be clamped or refused. Verify
`sample_tick` and `clamp_reason` under load before adopting this adjustment.

### Reading historical samples

`history.entities()` returns detached full references in the current authority
map scope, including the source and nonspatial typed entities. A known entity
that did not yet exist at the selected time is excluded. For a selected target,
`history.samples(reference)` returns `HistorySamples`:

| Property | Meaning |
| --- | --- |
| `entity` | Detached complete runtime/map/incarnation identity |
| `before` / `after` | Detached canonical `SimState`; cast to the game's State |
| `before_tick` / `after_tick` | Exact retained authority frame ticks |
| `before_seconds` / `after_seconds` | Those frame times on the network timeline |
| `sample_tick` / `sample_seconds` | Bounded selected query time |
| `weight` | Interpolation weight; zero for an exact retained frame |

Returned samples may be kept as detached data. The history capability and query
view are borrowed and stop working when their originating callback returns.
Games must not await inside model callbacks or expose historical State to clients
outside their normal authorization/AOI rules.

The query view offers the existing read-only 2D/3D `trace`, `trace_box`, `sweep`,
`overlap`, `overlap_box` and `contents` signatures. It offers no historical
movement or State mutation. Native queries and a registered
[game-owned collision backend](simulation-collision.md#optional-map-owned-collision-backend)
use the same selected dynamic projection. The backend frame tick is the lower
integer query tick; the projected colliders already contain selected poses.

Default motion projection interpolates declared MotionState position, velocity
and orientation/rotation. Other fields, enabled flags, profile selection and
`server_state` remain discrete. A selected crouch profile does not imply original
OpenArena interpolation of bounding-box heights. For that rule, the game uses
the two canonical samples to build its own interpolated hitbox and runs its BSP/
hit-test algorithm. SDK-supplied brackets replace game-owned history storage;
they do not replace game algorithms. Hitscan does not make projectiles historical.

## Failure and lifetime

Always check `available` and nullable observations. A failed historical read
rejects that action's staged State, commands and events even if the game ignores
the failure and returns `OK`. It does not turn into a measured miss or use current
poses. Other valid actions and ordinary world ticks continue. A script/model
contract error still follows the existing simulation-failure contract.

| Code | Meaning |
| --- | --- |
| `SYNC_HISTORY_DISABLED` | Authority history was not enabled |
| `SYNC_HISTORY_ACTION_REQUIRED` | There is no authoritative action context |
| `SYNC_HISTORY_TIME_INVALID` | Invalid clock relation or weapon offset |
| `SYNC_HISTORY_EXPIRED` | The accepted action is outside the execution window |
| `SYNC_HISTORY_UNAVAILABLE` | Complete bracketing authority data is unavailable |
| `SYNC_HISTORY_DISCONTINUITY` | A retained or staged teleport/reset crosses the query |
| `SYNC_HISTORY_ENTITY_UNAVAILABLE` | The requested entity is outside this view |
| `SYNC_HISTORY_ENTITY_RETIRED` | A historical blocker retired; it cannot silently disappear |
| `SYNC_HISTORY_RETIRED` | The callback, source, controller or map membership changed |
| `SYNC_HISTORY_CAPACITY` | The authority history entity capacity was exceeded |

Maximum retained frames are `ceil(window * tick_rate) + 2`, with at most 4,096
typed entities per frame. Query candidate/work limits and native/backend failure
codes remain those of [collision queries](simulation-collision.md). History does
not extrapolate beyond the last committed sample. Missing startup history can
refuse a shot; admission/readiness does not promise a full rewind window yet.
After transient entity-capacity overload, retention restarts from fresh complete
frames when the count fits again; it does not reconstruct the discarded window.

Use `step.mark_discontinuity()` for game teleports. Spawns, retirement, controller
replacement and complete runtime/map/incarnation identities fence old views.
Retired historical blockers and missing samples cause explicit refusal. All
moving geometry needed by historical queries must have declared typed State;
untracked native animation/rigid bodies are not automatically retained. Native
static map geometry must remain static; use the game backend for game geometry.

Default history remains off. Existing `_move_*`, signals, transport/RPC envelopes,
client action payloads and default templates retain their contracts. There is no
full-combat rollback, automatic weapon policy, Bot AI or required business signal.
