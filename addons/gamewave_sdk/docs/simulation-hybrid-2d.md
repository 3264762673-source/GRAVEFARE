# Typed 2D movement with game-owned combat

> **Experimental:** the Typed API requires explicit setup. New composed 3D Players
> use Typed simulation with rollback prediction; the neutral 2D World template
> retains its minimal MoveSync callbacks. SDK upgrades do not migrate existing
> scenes or models. See [synchronization choices](character.md#choose-synchronization)
> and the [Typed setup](simulation.md).

Use this example to migrate a Character's movement to typed State/Controls while
keeping an existing combat loop, AI, inventory and collision rules in the game.
It needs no custom Godot physics queries or gameplay signal subscriptions.
Use Godot 4.7 and the matching SDK/catalog on client and server. Follow the chosen
template's import and font prerequisites first.

The default World template remains on MoveSync. For an explicit experiment,
copy the linked 2D model/scene files into a game-owned directory and follow the
[typed setup steps](simulation.md). The repository's optional `TopDown.tscn`
regression fixture is configured only in disposable acceptance projects.

## Files and ownership

| Game file | Responsibility |
| --- | --- |
| [top_down_model.gd](examples/simulation/top_down_model.gd) | Replayable position, velocity, active/speed rules, aim and held fire intent; pure `simulate` |
| [TopDownPlayer.tscn](examples/simulation/TopDownPlayer.tscn) | Character with one EntitySync; no collision body or query profile |
| Game-owned client entry | Existing client bootstrap plus named InputMap axes/fire and `set_controls` |
| [top_down_combat.gd](examples/simulation/top_down_combat.gd) | Server-only 30 Hz fire cooldown and game geometry; public canonical State reads and damage operations |
| [top_down_target.gd](examples/simulation/top_down_target.gd) | Server-state health, typed Damage validation and death/removal |
| [TopDownTarget.tscn](examples/simulation/TopDownTarget.tscn) | Replicated target with the discrete `server_state` policy |
| [top_down_view.gd](examples/simulation/top_down_view.gd) | Draw from presented State; never supply simulation inputs |
| [static_metadata_example.gd](examples/simulation/static_metadata_example.gd) | Optional self-running example of game-owned base metadata, current modifiers and atomic configuration replacement |

WASD moves and aims; hold F to fire along the last movement direction. The game
uses a segment/circle hit test against a target at `(320, 150)`, applies four
25-point damage commands, and replaces the dead target. Replace that geometry
with your own grid query when needed. MoveSync neither computes this hit test
nor chooses damage or cooldown rules. Physics helpers are independent opt-ins.

## The combat loop's public integration

The shipped combat script reads current admitted Players without subscribing to
roster events or maintaining a second roster:

```gdscript
for player: GamePlayer in server.players():
    var character := server.character(player)
    var binding := EntitySync.find_on(character) if character != null else null
    var state := server.entity_state(binding.reference) as Model.State if binding != null else null
    if state == null:
        continue
    # Apply the game's cooldown and geometry rules to this canonical sample.
```

This runs on the **server**; `server` is the SessionServer supplied by the template
and `Model` is this game's `top_down_model.gd`. `players()` returns a new array of
verified GamePlayer handles, not a writable membership list. Resolve Character
and State at each use: a Player may be admitted without a Character during entry
or transfer. The game keys fire cooldowns by account and resets them for a new
EntityRef incarnation. It removes absent accounts' cooldowns, but does not own
admission, disconnect cleanup, input leases or prediction history.

After a game hit, `server.command(reference, Target.Damage.new())` schedules an
ordinary typed authority operation. Await its EntityResult before counting a
confirmed hit. A disappeared target can return `SYNC_ENTITY_STALE`; queue refusal
and other errors remain explicit. The example also handles stop during an awaited
spawn, so a late successful result cannot resurrect a stopped practice target.
These are game-owned asynchronous creation/cooldown lifetimes, not a second SDK
connection lifecycle.

## Avoid repeated work without retaining stale values

The combat example reads a detached EntityRef for the State lookup, then reads
a fresh one **after** that call for the clock update. State construction/copying
can invoke game code. Within the following callback-free comparison/assignment,
the clock update reuses one local reference, including when creating a ShotClock.
It does not retain the earlier lookup's reference across that boundary. Keep all
existing absence, identity and generation checks. Read again after an external
call, signal, await, rebind or lifecycle change; never turn a public detached
reference or State into a shared mutable owner record. Other callers can have
different callback boundaries and need their own review.

For expensive game-owned content lookups, the optional
[static metadata example](examples/simulation/static_metadata_example.gd) caches
only configured base speeds as copied scalars. Its caller passes the **current**
buff multiplier on every query. Buff expiry and weapon changes therefore do not
require invalidating a cached final speed. An accepted configuration change
explicitly rebuilds the bounded cache; invalid or duplicate definitions leave
the old snapshot intact. Unknown kinds do not create entries and return `NAN`,
as do invalid/overflowing modifiers; check `is_finite` before consuming a result.
Adapt those error semantics to the game's existing contract. Do not introduce
guessed defaults or change gameplay rules while adding a cache.

This is an optional game pattern, not a global SDK weapon catalog or an SDK
runtime cache. Keep model rules deterministic: pass authoritative dynamic values
through State/commands when replay needs them, rather than reading mutable
inventory or this cache from `simulate`. Profile first: a direct constant lookup
may already be cheaper than maintaining a cache. Compare CPU for equal completed
work in short interleaved trials; a large query-level reduction does not establish
whole-game CPU, frame-time or network gains. These examples and template rules
guide new game code; they do not rewrite existing games on an SDK upgrade.

From an initialized game's root, run the shipped example:

```sh
godot --headless --path . --script res://addons/gamewave_sdk/docs/examples/simulation/static_metadata_example.gd
```

Require `STATIC_METADATA_RESULT` with `failures=0`. It checks buff activation and
expiry, weapon selection, detached/bounded snapshots, invalid input and complete
configuration replacement; it is a correctness check, not a CPU benchmark.

The combat loop reads the latest **committed** movement State. A queued command
becomes effective at a later SDK commit; it does not mutate State immediately or
make the combat and network clocks identical. The SDK input lease replaces expired
Controls with neutral values; the game keeps no copy of the input history.

## Held intent is different from a one-shot action

`fire_held` deliberately means "continue firing". It is not an ordered record of
button presses. A quick press/release can occur between authority samples; use
`queue_action` and `apply_command` for one-shot Jump, Reload or weapon changes.
Do not poll a boolean to recover every one-shot action, and do not call an external
combat World or Storage from a replayable `simulate` callback. Keep one-shot model
rules in the model's command handler and expose any required durable outcome in
State. Optional committed events can drive effects; gameplay must not require
their signal subscribers.

## What stays outside typed State

Dynamic inventory, skill definitions and persistence records stay in game-owned
data/Player Storage. Put only the fixed, replayable values needed by movement
(such as active, speed or an ability timer) in State. Publish rule changes through
server commands rather than reading mutable external inventory during replay.

Migrating the Character does not require migrating a game's high-volume monster
or projectile batch protocol. Keep existing batch encoding/region reuse where it
serves the game; measure a separate entity migration under the game's real load.
Typed integration does not reduce AI/collision work or introduce parallelism.
If you choose native Godot occupancy checks, the independent
[2D collision helpers](simulation-collision.md#optional-2d-occupancy) provide
`overlap_2d` and `overlap_box_2d` inside a Step. This example continues to use
game-owned geometry; it requires no new collision or history configuration.
See [capacity and atomic failure](simulation-advanced.md#capacity-and-atomic-failure)
before moving large fan-out effects into model outputs.

## Local verification

From the SDK checkout, after the template prerequisites:

```sh
python3 tools/test_sdk_simulation_examples.py --godot GODOT --hybrid-2d --output build/validation/hybrid-2d
```

This initializes an independent World project and runs two real native
ENet clients: predicted/canonical movement, server-owned combat, damage, target
removal/replacement, forced disconnect, survivor continuity and rejoin. No entity,
event, action-rejected or sync-health business signal is connected. Existing
bootstrap/readiness signals remain in the scaffold. This is local debug admission;
it does not establish WebRTC/browser, managed admission, persistence or game-scale
performance acceptance.
