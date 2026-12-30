# Typed multiplayer simulation

**Experimental:** The typed API remains versioned as experimental. Selecting it as
the mainline for a migrated game does not certify every collision/network profile.

> Typed prediction and rollback is the mainline for new composed 3D Players.
> Existing unrelated legacy MoveSync games are not migrated by an SDK install.
> The neutral 2D World template remains its own minimal caller.

Use this opt-in path when a game needs predicted player movement, replicated
server entities and discrete world state together. Existing `_move_*` callbacks,
`set_input(Dictionary)` and `set_movement_data()` remain supported. Updating the
SDK does not migrate an existing game automatically. The former SDK Character
inheritance API is removed; follow the [composition migration](character.md).

This path uses MoveSync's existing typed adapter and netfox clock/history
components. It requires no typed-specific netfox source patch or new Autoload. Enabling
the experimental editor plugin and adopting a game-owned typed Player are explicit setup steps. Controls, actions, prediction limits and recovery keep
the same contract when updating from the previous typed SDK.

For a locally controlled `MotionState2D` or `MotionState3D`, the SDK also smooths
completed predicted motion between network ticks. Keep writing only your model's
`simulate(State, Controls, Step)` and submitting Controls; no interpolation node,
signal subscription or extra game update loop is required. The displayed pose
does not change simulation State, collision queries or damage. See
[presentation timing and limits](simulation-advanced.md#clock-and-checkpoint-ordering).

Player is a game role, not a mandatory SDK base class. `EntitySync` accepts
game-owned 2D, 3D or custom State models; use the matching motion state when
spatial presentation is needed. The optional `PlayerMotion3D` and
`Player3D` components implement one 3D avatar composition, not the
common synchronization contract. See [the composition guide](character.md).

For an existing 2D game with its own combat loop or collision grid, start with
[typed movement and game-owned combat](simulation-hybrid-2d.md). It avoids physics
queries and keeps the default entry/lifecycle rather than migrating every entity.

Use Godot 4.7 or newer, matching the SDK package requirement.

The registered `godot-session` World template retains its normal MoveSync player,
input sampling, saves and build configuration. It does not enable the simulation
plugin or include a typed example by default. Do not change an existing game
merely because it upgraded the SDK.

To opt in deliberately, work in a separate game scene or evaluation project:

1. Keep the normal [GameSession/SessionServer entry](integration.md). Copy the
   needed model, bindings and scene dependencies from
   `addons/gamewave_sdk/docs/examples/simulation/` into a game-owned directory,
   for example `res://game/simulation/`. Do not edit installed addons.
2. Enable `addons/gamewave_sdk/simulation/plugin.cfg` in Project Settings >
   Plugins. Normal editor import/export then generates and validates the catalog;
   no runtime registration list is needed.
3. Pass the typed Character scene to both session entries. Replace the client's
   `set_input(Dictionary)` calls, including neutral/menu input, with
   `set_controls(SimInput)`. Keep readiness, failure and departure handling.
   Register every action named by the copied bindings in Project Settings >
   Input Map. The default template's saved-progress adapter is for its own
   Character; explicitly choose the evaluation game's save schema or omit that
   optional adapter.
4. Import and export client/server from the same project with matching models,
   scenes and SDK protocols. Local debug admission is not hosted acceptance.

The editor discovers saved simulation scenes automatically. After initial
discovery, it reuses unchanged scene/model results and checks edits against their
static dependencies. Starting the game or exporting performs a complete catalog
check, so no manual refresh call or scene registration list is needed. Keep
editing the game-owned models and scenes; the SDK maintains the derived catalog
and groups field-access helpers by declaring model in `gamewave_generated/`.
Discovery skips subdirectories containing `.gdignore` or `project.godot`,
including when starting the game or exporting.

Both all-resource and selected-resource exports include the catalog's and
selected entry resources' static dependency closure through Godot's exporter. Godot owns script conversion, imported texture
variants, the class cache and the UID cache; the SDK does not inject competing
copies. Export preparation leaves no additional runtime Autoload or source
project setting. Keep client and server exports from the same imported project.

## Evaluate the supplied model files

The package contains small model/scene examples, not an automatically installed
typed game template. The SDK repository keeps its runnable two-client example in
`examples/godot/tests/fixtures/typed_template/`. The acceptance runner
`tools/test_sdk_simulation_examples.py` initializes an unchanged World template
in a disposable project and explicitly applies that experimental fixture.
It does not modify the registered template or an existing game.

The fixture covers predicted movement, server bots, projectiles, discrete doors
and optional effects, including a zero-business-signal variant. Its passing
local checks are separate from browser, hosted and game-specific acceptance.

## Change three game files

| Copied game file | What belongs here |
| --- | --- |
| `player_model.gd` | Typed State, semantic Controls and deterministic movement/rules |
| `player_bindings.gd` | InputMap actions translated into named control fields |
| `Player.tscn` | Appearance, collision shape and the EntitySync model/purpose preset |

The complete maintained [player model](examples/simulation/player_model.gd) and
[bindings](examples/simulation/player_bindings.gd) ship with this SDK. Copy the selected files and their dependencies into the game before editing them.

The model's `State` extends `MotionState3D`: position, velocity and quaternion
orientation are already typed. Add every value needed to resume simulation, such
as `grounded`, `boost_remaining`, health or cooldowns. `Controls` extends
`SimInput`; it names `strafe`, `forward` and `gait` explicitly. The binding converts
Godot's vector axis order once, outside simulation.

For structured state, declare small `RefCounted` records and initialize required
record fields. Typed arrays declare their permitted length in the owning record's
`ARRAY_BOUNDS`: equal endpoints mean fixed length; different endpoints mean a
bounded collection. For example, in the game's model script on both roles:

```gdscript
class Wheel extends RefCounted:
    var compression: float = 0.0
    var local_pose: Transform3D = Transform3D.IDENTITY

class State extends MotionState3D:
    const ARRAY_BOUNDS = {
        "wheels": Vector2i(4, 4),
        "pending_forces": Vector2i(0, 8),
    }
    var wheels: Array[Wheel] = [Wheel.new(), Wheel.new(), Wheel.new(), Wheel.new()]
    var pending_forces: Array[Vector3] = []
    var chassis: Basis = Basis.IDENTITY
    var spare_wheel: Wheel = Wheel.new()
```

The SDK copies and restores all descendants, including array elements; games add
no capture, serialization or recovery callbacks. `Basis`, `Transform2D` and
`Transform3D` preserve all finite components, including scale and shear. A pure
orientation can continue using the existing normalized `Quaternion`.

Arrays require an explicit element type and bounds within 0–64. Record nesting
is acyclic and at most four records deep, including the outer record. The existing
per-record field limits remain; the expanded tree is also limited to 1,024 values
(each record/array container counts once, array capacity counts all possible
elements), and the complete encoded record to 16 KiB. State must fit both the
binary replication layout and the existing named checkpoint format. The SDK
checks that limit before accepting a State update. Nested records are required
and non-null; existing nullable entity references retain their behavior. Invalid types,
lengths, values or missing fields fail validation instead of being truncated or
filled from defaults. Dictionary, String, packed arrays, Node/Resource and
arbitrary Variant fields remain unsupported. Both exports must use the matching
rebuilt catalog; existing scalar schema fingerprints and wire values are unchanged.

`simulate(state, controls, step)` advances one entity by one fixed step. It runs
on the authoritative server and, for the local predicted Character, during
prediction and replay. Use `step.delta`, recorded State/Controls and
`step.physics`; do not read live Input, a camera, wall time or a displayed Node
transform from the model. `step.physics.move_3d()` returns the resulting position,
velocity and grounded state. A null query result aborts the staged tick.
Use `preload` for model helper scripts so the catalog can validate their complete
dependencies; runtime `load()` and ResourceLoader calls are not supported there.

For example, changing the model's walk speed from `5.0` to `6.0` needs no RPC,
history, input dictionary or client/server registry edit. Add movement-dependent
fields to State rather than a second local cache. Imported scene metadata and the
generated catalog bind the validated model to both exports.

## Input and readiness

Keep the existing GameSession/SessionServer startup, failure and departure
handling. An explicitly adapted client calls `set_controls(controls)` only
after readiness; the default template continues to use `set_input(Dictionary)`.
`queue_action(Jump.new())` captures a one-shot press. The SDK copies accepted
records and owns action identity, resend, ordering and replay. Do not create a
new press to retry a rejected action. The assigned-Match entry exposes the same
`set_controls()` and `queue_action()` methods while PLAYING.

Controls may arrive out of order on unreliable transports. The authority retains
unique, uncommitted Controls within its existing time and queue limits, and uses
the greatest eligible sequence at each tick. Checkpoints acknowledge committed
input, not merely received input. Missing or already-late Controls can still
cause prediction correction: the authority does not roll back committed ticks.
Keep submitting held Controls normally; no game-authored reordering or resend
workaround is needed.

Input methods return `Error`: handle non-OK returns. An unavailable session is
not a reason to queue input indefinitely. Keep startup/terminal failures visible and handle rejected local enqueues. Server rules may still reject a
well-formed action, such as jumping in the air; replicated authoritative State
corrects the prediction. An optional `action_rejected` subscription adds UI.

No business signal subscription is needed for movement, damage, entity cleanup,
or reconnect. Signals add presentation and observations; they do not drive the
SDK's simulation or lifecycle. Keep the template's normal startup/failure/leave
handling.

## Repair an authoring error

Call the supplied binding's `configuration_error()` before starting your
typed scene, and distinguish invalid records from a full action queue in UI. Use the
reported file, field or action to repair the game; do not bypass validation.

| Diagnostic | Ordinary repair |
| --- | --- |
| Missing input action | Restore the named action in Project Settings > Input Map, then Join/Play again |
| `ERR_INVALID_DATA` on input | Correct the typed field, enum or `@export_range` value; submit valid held Controls on the next frame |
| `ERR_OUT_OF_MEMORY` / input queue full | Wait for pending actions to resolve; the rejected press was not accepted, so do not create an automatic retry loop |
| Catalog reports an invalid callback or range | Fix the named model signature or closed range and run the normal project import/build again |
| `SYNC_MODEL_CALLBACK_FAILED` | Check the main-thread error logged during the synchronous model callback. The server discards the staged tick. Errors logged on background threads remain visible in the log and do not abort the tick. |
| Missing/stale generated catalog | Reimport and rebuild the game; keep the generated artifact with that exact source/export |
| `SYNC_SCHEMA_MISMATCH` | Rebuild both client and server from the same validated game project and reconnect; changing only one export is insufficient |

Typed movement negotiates its State delivery profile automatically. Recovery is
independent per entity: spawning a visual projectile does not restart the Player's
baseline recovery. After the first baseline, a newer complete State update can
also restore expired prediction history while a reliable recovery reply is in
flight. Movement waits for its owner and potential collision bodies;
unknown bodies remain blocking. Legal held Controls keep flowing while a local
prediction checkpoint is recovering. Games continue calling `session.set_controls`
and do not build batches, track AOI versions or request baselines themselves.

During authority catch-up, the SDK services transport acknowledgements between
completed typed ticks. Application packets still enter through the engine's
normal multiplayer dispatch; no game-side polling or ENet tuning is needed.

If the server carries unfinished steps from the previous frame, it uses each
remote Player's newest Controls already due by the server clock, including
direction changes and releases. A Player can therefore start or stop moving
on the next simulated step even while another Player is moving. If an
early release arrives together with a short press or a change of direction,
the server can apply the last new non-default sample for one step before
releasing it. A newer sample targeting the same or an earlier step cancels
that movement. The server then looks back for the last turn that could
still have taken effect. For example, if a release cancels a left turn
but an earlier right turn was valid, the Player moves right for one step
and stops. Repeating an already held direction cannot add another step.
Controls beyond the server clock remain queued. Discrete actions keep their original scheduling.
On correction, owner prediction never substitutes an older direction for
an acknowledged release.

When work is still pending from an earlier frame, the server paces the shared
simulation while a remote Player's effective Controls differ from their
constructor defaults. This keeps a brief press from driving an entire backlog.
Keep sending current Controls, including the release, through `set_controls()`.
Use idle values as the defaults. A field that stays away from its default,
including persistent aim, can extend recovery for every Player on that clock.
During a continuous hold the server can repay one extra step per 16 elapsed
tick intervals. Once all remote Controls return to defaults or expire, the
ordinary catch-up cap applies again. The fixed step, eight-tick expiry and
input acknowledgement rules stay the same.

Use the existing Netfox setting to bound server catch-up work per process frame:

```ini
[netfox]
time/max_ticks_per_frame=8
time/max_ticks_per_frame.dedicated_server=4
```

A dedicated-server export resolves its feature override when MoveSync binds
the SDK clock adapter. Other builds use the base value, which defaults to
eight when the setting is absent. A feature override also works when no
explicit base value is configured.
The effective value must be a positive integer. Zero, negative values and other
types (including floats, strings and booleans) emit a warning and fall back to
eight when the adapter binds, so invalid configuration cannot stop tick progress.
The cap leaves unfinished ticks pending and preserves the configured tick rate.
Choose it against measured tick cost, backlog, and snapshot age in your game.

Update and rebuild client and server exports together. The current `state-set3`
profile adds server input arrival feedback to the `state-set2` record and lifecycle
metadata; a `state-set2` or `state-set1` endpoint requires updating. The older pre-State-set matching-catalog profile remains
supported. The SDK rejects incompatible profiles during connection.

When duplicating a standalone Bot scene, normal import assigns the copy its own
identity while preserving the original. If an ambiguous duplicate is reported,
open and save the copied scene, then use **Project > Tools > Repair duplicated
simulation scene**. No game-maintained kind ID or registration list is needed.

## Choose the purpose

| EntitySync purpose | Typical object | Owner client | Other clients |
| --- | --- | --- | --- |
| Player movement | Controlled Character | Predict and reconcile | Interpolate |
| Server movement | Bot, projectile, moving pickup | No client authority | Interpolate |
| Discrete state | Door, chest, switch | No client authority | Apply committed state |

A scene has one direct EntitySync child and one model/preset. Do not combine it
with legacy `_move_*` callbacks on the same root. Server entities are not fake
players; they do not change the admitted player count.

## Mobile update modes

**Keep `full` for release builds** until tests on your target phones show
fewer long frames without a regression in movement, collisions or hit timing.
Use `auto` and fixed rates only in comparison builds until then.

New Typed games already use `full` by default. To select it explicitly,
including when replacing the legacy `adaptive_mobile_updates=true` setting,
put this in the game's `project.godot` on **both client and server**.

```ini
[platform_sdk/move_sync]
mobile_update_mode="full"
```

With the GameWave SDK setup plugin enabled, you can also choose **Platform SDK
→ Move Sync → Mobile Update Mode** in Godot Project Settings. After a change,
rebuild both exports with the updated SDK and start a new session.

### Choosing a mode

The table assumes the default 30 Hz network clock. Each fixed rate covers
eligible other Players and distant server motion. The server schedules
individual State records on network ticks. It does not cap rendering FPS,
change the simulation clock or reduce desktop delivery.

| Mode | Scheduled records per eligible Entity | When to try it |
| --- | --- | --- |
| `full` (default) | Every tick | Recommended for release and as the test baseline. |
| `auto` | Start at full rate. Other Players stay at 20 Hz or higher. Distant server motion can also drop to 15 or 10 Hz. | Mixed devices where faster phones should keep full delivery. |
| `fixed_25hz` | Five of every six ticks | Fast movement where a small reduction may suffice. |
| `fixed_20hz` | Two of every three ticks | Test whether busy scenes improve while turns stay responsive. |
| `fixed_15hz` | Every second tick | More savings with evenly spaced samples if 20 Hz still has long frames. |
| `fixed_10hz` | Every third tick | Slow, crowded scenes that tolerate 100 ms between samples. Check rapid turns carefully. |

Fixed mode applies immediately on an active foreground subscription, even
on fast phones. It skips FPS sampling and recovery probes. Fixed 10 Hz also
reduces eligible **other Players** to 10 Hz. Automatic mode keeps them at
20 Hz or above on the default clock. At 25 and 20 Hz the rate is an average
over a cycle. Gaps are one or two ticks (about 33 or 67 ms),
so 25 Hz does not give a uniform 40 ms interval.

### Testing a reduced rate

Record a `full` run first. In a separate test build, change only
`mobile_update_mode` to `"auto"` or a fixed rate such as `"fixed_20hz"`.
Keep the same simulation clock, interpolation minimum and game hit offsets.
Repeat the same camera path on the same phone with the same visible Players
and server entities. Compare p95 and p99 frame times, consecutive long
frames and recovery after a slowdown. Check rapid turns, collisions and hit
outcomes with a second player under normal and impaired network conditions.
Fewer State records alone do not establish a frame-time improvement.
If results are inconclusive, keep `full`. To roll back, select `full` and
rebuild both exports.

### Pair interpolation with game hit timing

Check which clock changed before tuning a 20 Hz game. The interpolation
minimum is measured in **simulation ticks**, even when phones receive fewer
updates. The SDK adds the measured round-trip time to this base
delay, subject to the buffer limits. The base alone does not predict the
delay seen on screen.

| Shared clock | Eligible mobile delivery | Minimum | Base delay |
| --- | --- | --- | --- |
| 30 Hz | Full or `fixed_20hz` | 6 ticks (default) | 200 ms |
| 30 Hz | `fixed_20hz` | 4 ticks | About 133 ms |
| 20 Hz | Full | 6 ticks | 300 ms |
| 20 Hz | Full | 4 ticks | 200 ms |

**Already running a 20 Hz simulation.** Keep full delivery. In the game's
`project.godot`, set the existing interpolation minimum to four ticks
to match the 200 ms base of a 30 Hz simulation with six ticks. This works
independently of mobile modes.

```ini
[platform_sdk/move_sync]
snapshot_min_delay_ticks=4
```

**Keeping the 30 Hz clock.** Use `full` and the default six ticks as the
baseline. To test a shorter delay separately, set `snapshot_min_delay_ticks=4`
under `[platform_sdk/move_sync]`. It affects **all clients**, including desktop. Selecting a
mobile mode never changes it automatically. Check the
[shared clock](server-work.md#what-not-to-change) before comparing builds.
`netfox/time/tickrate` defaults to 30. When `netfox/time/sync_to_physics`
is enabled, the physics tick rate takes precedence.

**Game hit timing.** Find where the game accounts for the presentation
minimum. Some games include it in a client estimate sent with the action.
Others use a fixed offset on the server. If the game already compensates
for six ticks, change that component to four ticks in the same build.
Apply it once and keep server validation and age limits in place.
For example, at tick 20 with zero network and
queue delay, a four-tick offset selects the position from tick 16.
Keeping the old offset selects the position from tick 14. The SDK does
not change a game's offset or its maximum history window. See
[matching the game offset](simulation-hit-history.md#matching-the-game-offset).
Games without such an offset need no new compensation.

Compare remote movement delay, position differences and hit outcomes for
both players. First verify the actual remote State counts over a steady
window. A 30 Hz simulation with fixed 20 Hz delivery schedules 40 regular
updates per eligible remote Player over 60 ticks, while protected Players
keep 60. Check CPU time and consecutive long frames on a target phone.
Repeat with jitter, packet loss, sudden turns and a desktop observer.
Shorter buffering leaves less time for late updates and can cause
visible pauses. If that happens, restore the previous minimum and matching
game offset together. Selecting `full` alone leaves both values unchanged.

### Requirements and fallback

The choice is read at session startup. The server owns the fixed schedule.
Use the same setting on both ends. The client requests reduced delivery and
can withdraw it for prediction safety. An explicit mode takes precedence
over the earlier `adaptive_mobile_updates=true` setting, which still selects
`auto` when the new key is absent. Unknown modes keep full delivery. Fixed
modes require a 30 Hz clock and warn before falling back to full on other
clocks. Automatic mode requires at least 30 Hz.

Both policies require the Typed State-set path and a client interpolation
minimum of at least three ticks (default six). They apply to Android and iOS,
including Web exports with the corresponding mobile feature tag.

### Automatic selection

Only `auto` measures foreground frame intervals. A pause over 250 ms or loss
of focus resets the sample. A deliberate low FPS cap also counts as slow
rendering.

At the default 30 Hz clock, the client starts at full delivery. Each
reduction requires **three consecutive one-second windows** below the
threshold. The lowest qualifying rate wins, so a severe slowdown can skip
intermediate steps. Only eligible remote motion is affected.

| Condition for reducing delivery | Other Players | Distant server motion |
| --- | ---: | ---: |
| Session start | 30 Hz | 30 Hz |
| Below 24 FPS | 20 Hz | 20 Hz |
| Below 20 FPS | 20 Hz | 15 Hz |
| Below 17 FPS | 20 Hz | 10 Hz |

For example, a phone sustaining 21 FPS receives two updates every three
ticks per eligible Entity. A desktop observer in the same match still gets
every tick. On faster supported clocks the same fractions apply to the
shared clock. The simulation and the phone's rendering rate remain uncapped
by this option.

The client holds a reduction for at least 30 seconds before attempting
recovery. A further reduction can occur during the hold. Recovery goes
**one step at a time** and requires five consecutive one-second windows
at or above 20 FPS for 10 to 15 Hz, 23 FPS for 15 to 20 Hz, and 27 FPS
for 20 to 30 Hz. The first two steps raise only distant server motion.
Other Players keep receiving two updates per three ticks until the final
step restores full rate. These windows can overlap the hold. After each upward
step, the client gathers fresh evidence for at least ten seconds before
raising the rate again. Returning to 24 FPS alone does not restore full rate.

If a reduction occurs within ten seconds of a raise, the next wait doubles
to 60, 120, 240 and finally 300 seconds. A later drop after a stable raise
starts at 30 seconds again. Losing focus clears the retry history. Foreground
hitches discard partial samples but keep the current hold. These delays govern
performance-based recovery only. Expired subscriptions and collision safety
can still restore full delivery sooner.

### Scope and staggering in both modes

Both modes limit only eligible other Players and distant server motion.
The server measures distance from the controlled Player only when both
States use the same SDK motion base, either 2D or 3D. Server motion within
20 world units in 3D or 512 units in 2D keeps full rate. The server also
keeps full rate when it cannot compare the two positions or the distance
is nonfinite. Review these distances against your map scale before opting in.

The server staggers updates per observer. For 25 and 20 Hz it distributes
the skipped ticks across Entities. For 15 and 10 Hz it distributes the ticks
that send State. For example, 100 eligible Players in a stable 20 Hz group
contribute 66 or 67 records per tick. Small groups can still have a tick
where every Entity is sent. No extra setting is required.
Changing visibility or rate can temporarily change the counts because the server keeps updates already due. Network delivery may
still combine several ticks in one rendered frame.

The SDK keeps owner Controls, prediction and corrections, discrete server
entities, movement prediction dependencies, marked teleports, initial State
and recovery at their usual cadence. The server respects the Player's declared
[exclusions from movement prediction](simulation-collision.md). A client that
also uses a full-mask prediction query requests full rate again and stops
requesting reductions for that predictor. Losing focus clears local FPS
history but leaves the last request on record. A full-mask query after
returning can still withdraw it once. As with every hint, the change can
take a network round trip or, under loss, the preference timeout. Remote
motion uses the existing timestamped interpolation buffer. A skipped motion
record includes all its State fields. Use events for
one-shot effects that must survive an omitted intermediate value. Test rapid
direction changes, moving server entities and sustained frame time on real
phones. This option can reduce received records and decoding work. It does
not lower rendering cost or guarantee higher FPS.

The server accepts a short-lived preference only for the reporting observer's
current subscription. Loss of refresh restores full rate within 6.5 seconds of
the last accepted hint. Compatible earlier peers that lack this feature keep
the existing schedule. A legacy non-Typed project needs no change.

## Continue by task

| Need | Guide |
| --- | --- |
| Actions, bots, projectiles, doors and effects | [Recipes](simulation-recipes.md) |
| Adopt movement in an existing 2D combat/grid game | [Hybrid 2D](simulation-hybrid-2d.md) |
| Custom motors, collision profiles and map backends | [Collision queries](simulation-collision.md) |
| Server-authoritative historical hitscan | [Hit history](simulation-hit-history.md) |
| Types, entry methods and SimulationStep | [API reference](simulation-api.md) |
| Authority, replay, capacity and timing limits | [Advanced contracts](simulation-advanced.md) |
| Bots and server systems that grow with player or NPC count | [Server work budget](server-work.md) |

Storage remains a separate [persistence capability](world-persistence.md).
Choose the game's save schema explicitly; these examples do not replace the
template's saved progress adapter.


### Unreliable recovery snapshots

Current typed peers send initial/recovery State through the same unordered,
unreliable transport family as regular State on both ENet and WebRTC. The SDK
uses a negotiated900-byte SceneMultiplayer packet budget, a bounded sender and
per-Character installation acknowledgements. Games keep their existing State,
Controls, EntitySync and GameSession integration; no game-authored retries or ACK
handling are needed. Matching client/server exports must be rebuilt after this
protocol update. The server retains the preceding negotiated profile for older
clients, which continues its original reliable-baseline behavior.

A new publication replaces only that Character's latest waiting recovery State.
One already-started recovery frame may finish within its1500ms deadline; each
recipient has a64KiB/s recovery budget and2700-byte burst cap. Initial and changed
visibility periods still require a complete authorized baseline. Normal State continues at the existing publication cadence, including during
recovery; other Characters never wait for an ACK. Recovery retries use a
500ms initial timeout, adapting to1.5times ACK turnaround plus4times its variation,
clamped to200–2000ms. Timeout doubles the retry interval (at most once per peer
interval); a higher recovery floor starts immediately. Exact-version ACK timing
is sampled once per batch, excluding same-version retransmissions. This feedback
includes queueing and client work and is not a network RTT measurement. Only the
latest pending version is submitted on retry; an idle latest copy can retry within
its source deadline. A receiver batches installed Character
cursors every50ms, repeats them at most every250ms for2seconds, and acknowledges
again when another recovery snapshot arrives. Lost/duplicate/late ACKs are safe;
old connection, World Visit, visibility period and below-recovery-floor ACKs do
not finish current recovery. ACK is application installation feedback, not proof
of packet departure or a measurement of packet loss.

Lifecycle/authorization and gameplay events retain their existing reliable
semantics. A game-owned World RPC is not automatically moved into this sender.
The packet budget does not include IP/UDP/DTLS headers, and cannot purge messages
already accepted by an underlying native transport. These mechanisms bound SDK
pending recovery work; they do not promise delivery under permanent loss or
prove that a WebRTC association cannot stall.

Custom World snapshots can use the same SDK-owned [delivery capability](delivery.md).
The current typed profile routes ordinary State and recovery through its bounded
window-ACK stream; installation confirmation remains a distinct lifecycle check.

### State recovery across permission updates

The SDK retains a bounded latest State per entity while a multipart visibility
manifest is incomplete, then revalidates it after completion. Games do not add
queues or recovery callbacks. Old Visit, visibility period, expired and retired
records cannot authorize prediction. Retention is capped at 64 records and
256 KiB, with a 1500 ms lifetime and at most 32 records drained per frame.
The controlled player has priority under pressure.

Input arrival feedback is consumed only inside its original subscription and
Visit. Standalone feedback uses a scoped State-set message with no State entries.
Old unscoped standalone feedback is ignored; use matching SDK builds on both
endpoints for complete clock feedback. Existing scoped piggyback feedback remains
compatible, and no new game API, project option or native library is required.

For a not-yet-installed period, a retained recovery baseline takes precedence over
ordinary updates. This preserves initial admission without inventing a baseline
for a newer tick; subsequent advancing States resume normal newest-tick selection.

Expired deferred State is never installed. Its bounded record remains until metadata
completion, so a same-period entity with an existing baseline still requests a fresh,
advancing recovery if newer State expired and no later packet arrives. Scope and
current membership are checked before that request. The 1500 ms TTL limits admission;
the 64-record/256-KiB caps and lifecycle timeout bound retained storage.

### Missing replicas after a receive overflow

Keep the normal `GameSession` startup/failure/leave handling. No additional game
recovery loop or setting is needed. If a complete entity inventory or its initial
State is missing, the client allows five seconds of network-frame service for
each outstanding inventory revision, starting when the gap is first observed.
Each new wait starts when the client sees it, even between network polls.
When several complete inventories overlap, the client can finish waiting for
an intermediate inventory as soon as its required initial States are ready.
Later arrivals cannot extend the wait for a missing entity. A suspended
browser gets processing time to recover after resuming.
State still requires the current entity generation, visibility period, map and
Visit. Partial replies, newer revisions and refused requests do not renew a wait.

With updated SDKs on both ends, the server can replace an incomplete inventory
with a newer one after verifying that the client has missed no visibility
withdrawal or destruction. Older peers retain same-revision replay. A client
that cannot safely recover still reports `SYNC_LIFECYCLE_TIMEOUT`.

Godot owns native replica creation. For an uninstalled server-owned entity
(`controller == 0`), or for an uninstalled remote Character (`controller > 0`
and `controller != peer`) on clients that announce remote-birth fence support
(`remote_birth_repair`) and remain unconfirmed after State-channel baseline
repair has had a turn (`>= 1000 ms` and `500 ms` after a baseline repair attempt,
or `1500 ms` fallback), the server can replay its native birth through a scoped
visibility refresh, preserving the entity ID and generation. Only the affected
observer is refreshed; local controlled Characters (`controller == peer`) and
authoritative game state are not respawned. The client still needs the current
authorized baseline before showing the entity. Each pending visibility period
permits at most one native birth replay (`500 ms` grace for server-owned
entities; baseline-first then one-shot replay for capable remote Characters).
Raising an entity's recovery `minimum_tick` (via native birth replay or client
recovery request) selectively cancels that entity's obsolete `sdk.recovery` and
`sdk.state` baselines so a compliant baseline can stage immediately. State
delivery and installation acknowledgement continue to retry after that replay; a
delayed acknowledgement cannot repeatedly recreate the replica or keep moving
its minimum accepted State tick. A new visibility period or observer scope
receives its own repair attempt. Unrelated entity joins or leaves within the
same map Visit preserve surviving single-entity `sdk.recovery` and `sdk.state`
baselines instead of cancelling them, while discarding superseded ordinary
multi-entity `sdk.state` snapshots. The handshake `PROFILE` is unchanged, so
older clients continue to negotiate normally without receiving remote-Character
visibility toggles that could prematurely clear their lifecycle fence.
If a newer complete inventory for the same map and Visit removes the entity
from view, the client stops waiting for that replica. Other visible replicas
still need their baselines within the original deadline.

When another player joins, an observer's own initial Character baseline stalls,
or a server-owned entity remains unconfirmed after its one-shot native birth
replay, ordinary movement updates alone cannot initialize that entity. If the
first requested baseline is still unconfirmed after 500 ms (or 500 ms after the
one-shot native birth replay for a server-owned entity), an updated server can
send an explicit baseline over the State channel while normal recovery
continues. This requires the existing windowed recovery profile. Clients using
that profile need no protocol update. The server offers at most one extra
unconfirmed entity per observer per tick, with at least 500 ms between attempts
for the same entity; already-confirmed periods (including established owner
history refreshes) continue using ordinary State without consuming a repair
slot, and owner baselines never use remote-grid projection. Until the next
transport poll, new publications
refresh the candidate without occupying a State slot. The server checks that
the candidate is still current and authorized before staging it at the poll.
If transmission stalls, ordinary snapshots that would evict the staged batch
can yield for up to 500 ms or the configured delivery lifetime, whichever is
shorter. Ordinary updates resume on submission, without waiting for confirmation.
The original deadline still applies. Updating the client alone does not enable
server-side repair.

While a resumable World UDP route is actively probing a poll gap or replacing
its physical socket (up to a bounded 30-second active recovery-pause cap), the
client pauses its five-second lifecycle wait and reports `SYNC_HEALTH_RECOVERING`.
On return to a bound route, service accounting re-anchors to the bind timestamp
(charging zero milliseconds for the paused tail), each still-pending uncredited
gap with fewer than 2500 ms remaining receives a single bounded 2500 ms
post-resume floor, and missing manifest or entity-baseline requests are sent
immediately before resuming normal retry pacing. Continuous recovery failures
past the pause cap resume expiry without granting any post-resume floor.

If repair cannot complete the inventory, the client emits a single bounded,
non-PII `gamewave.sync_health` WARN diagnostic record (`event_type=sync_lifecycle_timeout`,
preserving `level=WARN` / `log_level=WARN` across local logs and client
telemetry, carrying cause classification, revision/tick frontier, up to eight
unresolved entity summaries, client state rejection counts and all five
configured delivery stream counters including `sdk.installation` and reliable
`confirmed_sequence`) before `GameSession.on_failed` reports
`SYNC_LIFECYCLE_TIMEOUT` and the SDK offers manual re-entry. On a terminal
simulation failure in a managed World, the SDK requests departure once over
the current control connection, provided it still owns the Visit and no World
transfer is in progress. After arrival or rollback, the request applies to
the shard where play resumed. Calling `GameSession.leave()` from a disconnect
callback shares the departure result. The game still receives the original
failure once, without waiting for a reply, unless it closes the session.
If control is unavailable, the SDK skips the request. It never replays it
against a later session. Re-entry can still wait for the server to finish
the previous Visit and save. Use the normal entry path to retry.

The SDK does not fabricate nodes from State or replay gameplay side effects.
This bounds an incomplete live session; it does not prevent a browser freeze or
recover unsaved game data. Install and rebuild both client and server for full
inventory retry support. Peers sharing the same generated catalog and negotiated profile retain the healthy path; an old
server may ignore the new request, in which case the new client still has the
finite failure outcome. An old client does not gain the new watchdog.
