# Typed simulation API reference

> **Experimental:** the Typed API requires explicit setup. New composed 3D Players
> use Typed simulation with rollback prediction; the neutral 2D World template
> retains its minimal MoveSync callbacks. SDK upgrades do not migrate existing
> scenes or models. See [synchronization choices](character.md#choose-synchronization)
> and the [Typed setup](simulation.md).

The [quickstart](simulation.md) explains the common path. Types are ordinary
GDScript classes; fields are statically typed, not string-key records.

## Model and scene

| Type or callback | Contract |
| --- | --- |
| `SimState` | Replayable model state |
| `MotionState2D` | State with Vector2 position/velocity and float rotation |
| `MotionState3D` | State with Vector3 position/velocity and Quaternion orientation |
| `SimInput` | Continuous semantic controls, copied on acceptance |
| `SimCommand` | Typed server/model intent |
| `SimAction` | Command permitted as a controlled Character's one-shot input |
| `SimEvent` | Typed committed transient fact; readonly event_id, tick and source |
| `EntitySync` | One direct scene child with model, purpose policy and collision configuration |
| `EntitySync.reference` | Nullable detached entity identity |
| `EntitySync.presented_state()` | Nullable detached visual State; never authoritative mutation |
| `simulate(state, controls, step)` | One fixed entity step; controls-free models receive null |
| `apply_command(state, command, step) -> Error` | Validate and apply one intent; rejection discards its staged changes |
| `validate_controls(controls) -> Error` | Optional cross-field validation |
| `collision_enabled(state) -> bool` | Optional pure whole-entity query-collision rule |
| `collision_profile(state) -> int` | Pure selector required only with authored `collision_profiles` or `collision_profiles_2d` |
| `CollisionProfile2D` / `CollisionProfile3D` | Finite convex shape/local transform selected by restored State |
| `CollisionBackend2D` | Optional standalone map Node; typed 2D `trace`, `overlap`, `contents`, immutable `geometry` |
| `CollisionFrame2D` | Borrowed callback tick/delta/source and detached, scoped `colliders()` |
| `CollisionCollider2D` | A current projected dynamic `profile` and canonical `contact` |
| `CollisionBackend3D` | Optional standalone map Node; game-owned `trace`, `overlap`, `contents`, immutable `geometry` |
| `CollisionFrame3D` | Borrowed callback tick/delta/source and detached, scoped `colliders()` |
| `CollisionCollider3D` | A current projected dynamic `profile` and canonical `contact` |
| `command_types() -> Array[Script]` | Optional shared commands declared outside this model |

Declare model callbacks static. Typed inner State/Controls/commands/events keep
the smallest model in one file; they are discovered in the trusted catalog.
Built-in `@export_range` and enum hints are enforced at the decoding boundary.
Unsupported fields and missing required fields are rejected rather than silently
defaulted. Use null only for documented nullable references.

## Client entry

| Public call or signal | Meaning |
| --- | --- |
| `GameSession.set_controls(controls: SimInput) -> Error` | Replace current continuous controls after readiness |
| `GameSession.queue_action(action: SimAction) -> Error` | Snapshot a one-shot action for the current Character |
| `Match.set_controls(controls: SimInput) -> Error` | Same operation while an assigned Match is PLAYING |
| `Match.queue_action(action: SimAction) -> Error` | Same one-shot contract while PLAYING |
| `GameSession.entity_added(id, node, kind)` | Optional observation after the view baseline is usable |
| `GameSession.entity_removed(id, kind)` | Optional observation of view exit, destruction, map departure or retirement |
| `GameSession.action_rejected(action, result)` | Optional UI for an authoritative action refusal |
| `GameSession.event_received(event)` | Optional committed effect after its presentation frontier |

All business signals are optional. Readiness, synchronization, damage and cleanup
must not depend on an observer. Existing session startup/failure/leave handling
still applies. `sync_health()` remains an observation; STALLED alone neither
revokes input permission nor triggers a new session.

The entity lifecycle signals keep the existing signatures on both sync paths.
For typed sessions, explicitly submitted outstanding Controls also require an
advancing authority input ACK. Fresh downstream snapshots alone cannot clear an
upstream stall. Idle sessions without submitted Controls keep their normal
progress health; legitimate room/map transitions reset the watch window. The
existing `progress_age_ms` diagnostic still measures downstream authority age.
Native rollback sessions (untyped MoveSync in rollback mode) apply the same rule
to every sent input tick; see [recover from a sync stall](session.md#recover-from-a-sync-stall).

Optional diagnostics use the same detached `SessionSyncHealth` record:

| Field | Meaning |
| --- | --- |
| `input_progress_age_ms` | Age of outstanding explicitly submitted Controls (native rollback: sent input ticks) since the last advancing authority ACK; `-1` when no applicable watch is active, including snapshot mode |
| `stall_reason` | Last health sample's cause while STALLED: `authority`, `input`, or `authority_and_input`; otherwise empty |
| `prediction_exhausted` | The current typed owner reached its prediction limit and needs more authority; false during dependency waits, without a baseline, after retirement, or on the legacy path |

An exhausted prediction budget can precede the health timeout. It does not mean
the transport disconnected, change READY, or forbid recovery traffic. New
authority resumes prediction automatically. Health signal signatures and state
transitions are unchanged; a changed stall cause alone does not emit another
`sync_health_changed`. Read details on demand if displaying the cause. Games
need no new call or signal subscription, and keep any game-specific combat-state
freshness policy separate from the SDK's streams.

### Choose movement protection and visibility

Keep the default settings until a comparison with your game shows a benefit.
The prediction options below are off by default. The main map starts
with full visibility. Treat local prediction and server visibility as separate
decisions. A game may need either, both or neither.

1. **Identify the symptom.** Skip these controls for offline play and board
   games without real-time movement. For online games, distinguish local
   pullback after an outage from excessive traffic caused by distant entities.
   Check the installed SDK guides and public signatures after each upgrade.
   Use only supported options. Leave unsupported features off.
2. **Check the local Character.** The display controls require a predicted
   typed Character using the standard 2D or 3D motion state. Measure normal and
   peak speed in world units per second, Character width, typical correction
   distance and tolerable time without confirmation. Start with one option
   in the existing [client startup call](#limit-free-prediction-time-or-tune-position-corrections).
   Keep the SDK in charge of smoothing and the shared rollback settings.
3. **Check the camera and population.** Measure how many entities fall outside
   every required view. Consider server area of interest (AOI) for crowded maps
   with a following camera. Keep full visibility for a small arena, a free
   spectator camera or global targeting unless all needed entities stay visible.

| Game | First comparison | What could go wrong |
| --- | --- | --- |
| Social world | Limit drift relative to walking speed. Test AOI with pets in sparse and crowded areas. | A doorway can hide an interaction or leave a pet alone. |
| Party game | Compare a time limit with a distance limit across stops, boosts and reversals. | An early hold can obscure the start of a dash. |
| Competitive shooter | Check aim, hit timing and small corrections separately. Include distant threats and projectiles. | A smooth picture can disagree with collision or obscure a hit. |
| Fast vehicle | Size the distance limit for peak speed and braking distance. Include chase camera reach and fast approaches. | A walking-scale limit can freeze the car early or cause a large forward jump. |

**Select the smallest effective change.** For excessive drift, try
`prediction_guard_distance`. Speed times tolerable unconfirmed seconds gives
a starting distance. For a slow Character that keeps moving too long, try
`prediction_guard_seconds`. With both enabled the first applicable limit wins.
For visible corrections of the same simulated tick, try
`prediction_correction_distances`. A third threshold below routine errors
causes frequent snaps. Extend [owner history](#extend-the-local-prediction-window)
with `prediction_history_seconds` only when stalls exhaust it and the device
can afford the extra replay. The numbers below illustrate one scale.

**Decide whether to smooth stops after a turn.** Keep
`prediction_turn_stop_smoothing` off for existing games unless a test shows a
benefit. Try it for a walking or social game when an abrupt turn followed by
a stop pulls the local Character back under burst loss. Prefer the default
for aimed combat, precise platforming, racing or frequent reversals where
immediate alignment matters. Choose by observed movement and interaction
needs, even in a mixed-genre game. This option does not address a forward
jump on reconnect or a correction during continuous movement.

On the client, edit the existing `GameSession.start` call in
`client/session_root.gd` or the game's equivalent. Preserve the game's
other options. For example, a walking game using metres can compare these
settings with the last line omitted:

```gdscript
session = GameSession.start(self, {
    "player_scene": player_scene,
    "preferences": PlayerPreferences.acquire(),
    "prediction_correction_distances": Vector3(0.01, 0.10, 8.0),
    "prediction_turn_stop_smoothing": true,
})
```

Use the game's tested distances. The switch defaults to `false` and requires
nonzero correction bands when enabled. The example sets no stall deadline
or distance limit. Keep any existing limits unchanged for the comparison.
Turn smoothing alone cannot hold the Character during a long outage or
limit forward catch-up. Choose those protections separately.
A non-boolean value or missing bands for `true` make startup return `null` with
`GameSession.last_start_error()` equal to
`INVALID_PREDICTION_TURN_STOP_SMOOTHING`. Correct the options before retrying.
The choice is fixed at client session start and affects only local Typed
motion. It leaves inputs, collision, server simulation and remote views alone.

Compare the same route with the switch off and on. Include a quick restart
after 100–300 ms, a reversal, a doorway and contact with a wall. Check the
Character and camera separately. Keep it enabled only when pullback improves
and the extra time to align, restart travel and hit feedback remain acceptable.
Record that decision with the measurements. Do not add a second game smoother.

**Choose a visibility rule on the server.** Follow the installed
[map radius recipe](simulation-recipes.md#a-map-with-a-view-radius).
If it only covers separately opened maps, leave the main map unchanged.
Use main-map options and companion binding only when that recipe and the
installed `SessionServer` support them. For boundary flicker, test a small
entry margin. The radius minus the margin must still cover the camera,
interactions, collisions and entities approaching between updates. Bind a
pet to its current same-map Character at spawn. Check the result and rebind
on replacement. Do not hide players independently on a client or treat
leaving view as leaving the session.

**Verify on target devices.** Compare defaults, each candidate alone and the
combination on the same route and build. Repeat clean play, uplink loss,
downlink loss and two-way outages. Include abrupt stops, turns, walls, doors,
teleports and map changes. Record maximum pullback, largest single-frame
forward jump, first visible response, time to full recovery, replay work and
frame times. A downlink outage can leave the server moving ahead. Check
collision and hit results against authority and clear old offsets through
the SDK discontinuity and map lifecycle. For AOI, compare downstream bytes
with filtering off, partial coverage and full coverage. Verify both directions
of boundary crossings, companion visibility, targeting and interactions.
Keep defaults if gains are unclear or correctness regresses.

### Limit local movement during a stall

For a typed Character using the standard 2D or 3D motion state, pass
`"prediction_guard_distance": 3.0` in the options to `GameSession.start`
on the client. Choose a finite distance in your game's world units. Zero
(the default) disables the guard. Start around half a second of movement.

When the owner's own State or an outstanding input ACK stops progressing,
the guard limits how far the local presented position can move from its
last confirmation. The threshold is the larger of 350 ms and two RTTs,
capped at half the configured rollback history. If already farther away,
the excess fades over 180 ms to avoid an abrupt pullback on entry.
After progress returns below half the threshold, corrections within twice
the allowance blend out over 180 ms. Larger moves, teleports and new views
apply directly. Controls, simulation, velocity and collision stay unchanged.

During downlink-only loss the server may keep moving. A short allowance
can leave the picture behind and require a forward correction on recovery.
Check both directions of loss before enabling this for your movement speed.
This setting leaves the project rollback history and remote interpolation intact.

### Limit free prediction time or tune position corrections

Set only the options needed by this game. They default to zero or false (off).
For example, on the client:

```gdscript
var session := GameSession.start(self, {
    "prediction_guard_seconds": 0.5,
    "prediction_guard_distance": 3.0,
    "prediction_correction_distances": Vector3(0.3, 1.0, 3.0),
    "prediction_history_seconds": 3.2,
})
```

With a positive finite time limit, a stale owner State or a pending input
without ACK progress holds the last displayed position on the first render
at the deadline, even at low speed. Each timer measures time since progress.
A fixed lead over advancing server ticks does not consume the time limit.
With both limits an outstanding input
can hit the distance limit first. The time limit never expires rollback
history or stops sending controls. Restoration waits for an eligible
replay sample. A checkpoint matching unfinished replay work cannot release
the old display interval. If the server rejects a predicted action, an earlier
matching checkpoint cannot release a held position that still includes the
action. Long downlink gaps can still require a forward correction.

Optionally set `prediction_dual_stall_seconds` to hold the typed owner's
display earlier when both its State and outstanding input ACK have stopped
advancing. For example, 0.10 seconds is three ticks in a 30 Hz game. A delayed
State or ACK alone cannot enter this early hold. A single late message does
not release it while the other stream is still stalled. An absent input
watch counts as refreshed for recovery. The existing completed-pose gate
still applies. `GameSession.sync_health_details().owner_dual_stall_held`
reports this hold so a game can choose its normal neutral input.
Compare recovery as well as hold time before enabling a shorter duration.

The optional Vector3 contains three strictly increasing positive world
distances, independent of the scene axes. Pick them for your game's scale.
The position smoother compares the old and recomputed results at the same
completed tick. Ordinary lead over an older server position is not an error.
With this option, local presentation uses the last interval whose input has
already been sampled. Advancing the local clock while a Controls capture is
skipped does not grant another predicted interval; a newer authoritative
checkpoint remains a valid complete anchor. Fresh capture resumes prediction.
Changing Controls cannot rewrite a displayed interval
by replacing its assumed future input. To keep a prompt response, only the
first completed interval after a changed input receives a bounded interpolation
bias. Its allowance uses one observed display frame, capped at half the
interval, and scales with the change in actual motion. Small steering changes
receive less bias; steady motion keeps ordinary interpolation. Sampling remains
monotone and never passes the completed endpoint. The input send clock, model
step duration and server input policy are unchanged. Frame stalls, missing
authority and collision waits can still delay the response.
If a new authority checkpoint passes the last displayed tick, there may be no
same-tick replacement to compare. The next completed interval then bridges its
backward and sideways position difference from the last shown pose, using one
bounded frame of that interval's motion. If physics publishes more than once
before rendering, the bridge uses the latest completed pair's motion, not a
vector saved by the first publication. Its correction allowance excludes old
forward catch-up distance; forward catch-up keeps its existing pacing.
This one-shot view transition does not change prediction error measurements,
Controls or canonical State. It uses the existing correction budget without
extending an active deadline. Dependency waits, reset and hard rebase discard
unpublished transitions; held recovery and an already active release keep
their existing release policy and remaining budget.

During ordinary movement the correction uses at most half the distance
the character would have moved in that frame. Repeating a moving sample
consumes nothing. Up to the first distance, the full allowance is available.
Larger errors decay exponentially under the same limit. The time constant
varies smoothly with the direction of the displayed offset relative to
motion. It is 30 ms when directly ahead, 100 ms when sideways and 200 ms
when directly behind. Movement can take longer to settle at low speeds.
If the character stops with a residual from motion, its correction normally
uses up to 240 ms of rest. With `prediction_turn_stop_smoothing` enabled,
a turn can leave the display both ahead of the target and off to one side.
When both components exceed the second distance, the initial correction
can run at quarter speed.
That phase grows linearly from zero at 100 ms round trip to a maximum of
240 ms at a round trip of 240 ms or more. This gives
late checkpoints time to arrive and reduces visible pullback. A permanent
error can therefore take up to 420 ms of rest to correct. Straight stops,
small errors and recovery from a hold keep their normal timing.

With this option enabled, a rapid restart can leave very little time for
the next turn correction.
If the timer would pull the display back in one large step, the stationary
view can spread that step across the remaining motion tail. Resuming movement
hands the unshown part to the ordinary moving correction. Hard alignment and
a new hold take precedence.

With correction bands and a positive `prediction_guard_seconds` or
`prediction_dual_stall_seconds`, forward travel keeps the last completed
movement's speed budget across stationary updates. A late correction cannot release all
remaining forward distance in the timer's last frame. Visible catch-up can
therefore finish after the correction timer; it remains bounded by elapsed
frame time. Reset, dependency pause, hard alignment and entering a hold retire
the old movement budget. This works with turn smoothing on or off.

The first correction can also arrive just after a stop. During the 240 ms
after the last rendered moving sample, that correction can use the remaining
motion tail when it is longer than its ordinary rest budget. Repeated samples
do not renew this window. New corrections cannot refill the current budget. Hard
corrections and recovery from a hold keep their existing behavior.

For corrections starting at rest or on release from a hold, the budget
falls from 240 ms to 100 ms between the first two distances and stays at
100 ms through the third distance. New corrections combine with the remaining
offset without extending a running deadline. Budgets are sampled at render
boundaries. Above the third distance the position always aligns directly.
The bands replace default position correction and keep tick interpolation.
With a positive time guard and correction bands enabled, the local display
also paces forward motion when clock recovery advances extra ticks in a
render frame. When the newest completed interval is stationary, motion
from a crossed completed interval can still set that frame's budget.
Unshown distance finishes on later frames. Controls, the
simulation clock and remote interpolation keep their existing cadence.
Mark teleports and safety-critical relocations as
discontinuities. A new view or collision dependency wait drops the offset.

### Extend the local prediction window

Independently, pass `"prediction_history_seconds": 3.2` to the client startup
call. With no explicit Netfox limit, the typed owner retains at least the
native 64 ticks and rounds the duration up at the negotiated tick rate.
At 20 Hz this keeps 64 ticks, at 30 Hz it keeps 96, and at 60 Hz the
extension stops at 120 ticks to match the collision history horizon.
Zero or omission preserves the native window. An explicit
`netfox/rollback/history_limit` always wins, even if set to 64 or above 120.
The option accepts finite nonnegative values. It never changes server
history, global rollback settings or other synchronizers.

More history costs memory and may require more replay work. Replay still
yields between steps after the existing 8 ms budget. A single game step can
overrun it. The collision dependency checks and the input lease still apply.
Measure your actual movement model before choosing a longer window.

When the local player's prediction history expires, the SDK requests a fresh
authoritative baseline on the next input sample. It continues sending Controls
while waiting. The existing owner remains installed in the same visibility
period. A new period still requires its own initial baseline.
Prediction can resume when a usable complete State arrives
through regular delivery or recovery. No game callback is required.

With automatic monitoring enabled (the default), entering STALLED and recovering
to HEALTHY enqueue `gamewave.sync_stalled` and `gamewave.sync_recovered` through
the existing telemetry sink. No game callback is required. Records include health
ages, typed input/sent/ACK cursors (native rollback: local, sent and acknowledged
input ticks), the last send result and the current entity incarnation; they contain no Controls or State values. Existing custom-event
limits apply (normally ten seconds per event name and the shared event quota),
so these are best-effort observations, not an audit of every outage. Disabling
monitoring disables these client observations; stdout follows monitoring settings.

Typed servers sample unusual input rejections as WARN JSON
`gamewave.input_rejected`, at most once per current entity every five seconds.
Reasons are `clock_ahead`, `clock_behind`, `queue_full`, `simulation_gated` and
`invalid_controls`. The record includes scope, sequence, server/input ticks and
queued-control count, without the received input body. It also carries
`clock_reference_tick`, the server's own clock in ticks, and `clock_backlog_ticks`,
how far the executed `authority_tick` trails that clock. For `clock_ahead`, an
`input_tick` close to `clock_reference_tick` means the server tick fell behind its
clock; one close to `authority_tick` plus the gap means the client clock is wrong.
Typed `gamewave.sync_stalled` and `gamewave.sync_recovered` records carry the same
two fields for the client's clock, plus `clock_input_margin_ticks`, the newest
input arrival margin reported by the server. Duplicates, reordered
sequences, unknown entities and mismatched owners remain silent. Normal input
adds no logs or periodic reports. These diagnostic fields change no admission,
simulation or recovery rule, wire format or game-facing API.

Separately, the input arrival feedback that keeps typed clients admissible (see
[Advanced simulation](simulation-advanced.md)) is part of the wire protocol and
requires `state-set3`. Every three ticks it adds a small report to the regular
(unreliable, non-baseline) State already sent to each controller, and sends a
separate message only when no such State carries it. They
apply to packages built with this SDK; existing published packages are unchanged.
Native rollback servers emit the same record with `kind` `input` and reason
`clock_behind` when an input packet is older than the rollback history; that
packet is dropped before the rollback engine, which would reject it anyway.

The server also samples its executed tick against its own clock.
A frame shorter than the netfox stall threshold runs at most `max_ticks_per_frame`
ticks, so sustained overload leaves the tick behind without a stall or panic. The
server keeps executing fixed ticks; clients follow its executed tick (see
[clock and checkpoint ordering](simulation-advanced.md#clock-and-checkpoint-ordering)),
so the game slows down instead of rejecting all input. Optimize the server work
that the record reveals. A backlog episode starts when every sample of a
five-second window trails by at least 15 ticks; a single long frame that is caught
up again stays silent. The server prints WARN JSON `gamewave.clock_backlog` with
`phase` `started`, then `ongoing` at most once a minute, and INFO `recovered` after
a whole window stays below 15 ticks. Records carry `tick`, `clock_reference_tick`,
`clock_backlog_ticks`, `peak_backlog_ticks` (the interval, or the episode when
recovered), `duration_ms`, `interval_ms`, `interval_ticks`, `interval_frames`,
`longest_frame_ms`, `observed_tickrate`, `threshold_ticks`, `tickrate` and
`max_ticks_per_frame`. An hour of overload prints about 62 records. Clients do not
report backlog. The observation itself never changes the clock.

Use `EntitySync.find_on(node).reference` for a full typed identity. The integer
ID is a positive runtime-local current-view lookup key for `session.entity(id)`, not a command target
or persistent identity. A player's kind is `character`; other typed kinds come
from the generated catalog. `MoveSync.is_server_entity(id)` is a legacy
negative-ID helper; it does not classify typed observation IDs. Use the kind
for this presentation distinction and the complete reference for typed
operations. Removal retires lookup before the signal. Subscribe
to the binding's optional `removed(reference, reason)` only when a game needs
to observe the known local departure cause when available. Gameplay and
cleanup do not need any of these subscriptions. `RETIRED` means the local replica
or owner ended without a confirmed cause; native despawn may precede the reliable
lifecycle message. When publication resumes in the same map and visit, the
server sends confirmed destructions of previously visible entities in order.
Still-live bindings receive `DESTROYED` before the new inventory takes effect.
A visibility change alone does not imply destruction. Previously retired
bindings receive no second callback. Use authoritative State/events for death
or rewards. Ordinary
teardown also notifies each still-live binding after revoking the full batch.

## Server entry

| Public call or signal | Meaning |
| --- | --- |
| `spawn(map, scene, state) -> EntityOperation` | Schedule a registered scene with validated initial State |
| `despawn(reference) -> EntityOperation` | Schedule authority retirement |
| `command(reference, command) -> EntityOperation` | Schedule a typed target intent |
| `set_controls(reference, controls) -> Error` | Supply server-owned continuous controls |
| `entity_state(reference) -> SimState` | Detached canonical view or null |
| `SessionServer.lag_compensation` | Optional `LagCompensationPolicy`; null by default, configure before MoveSync starts |
| `players() -> Array[GamePlayer]` | New array of currently admitted verified Player handles; empty after owner retirement |
| `character(player) -> Node` | Current Character or null during entry/transfer/absence |
| `event_committed(event)` | Optional post-commit authoritative observation |

These calls belong to SessionServer. They are external operations; inside a
model use SimulationStep outputs. An EntityOperation's `wait_for_result()` yields
EntityResult: `ok`, `code`, `message()`, nullable `entity`, and `applied_tick`.
Success identifies the committed state boundary; failure never claims a tick.
Cancelling observation does not undo queued authority work. A copied result
retains its typed contract.

## SimulationStep

The borrowed context exposes fixed `tick`, `delta`, `is_authority`, a detached
`entity` reference and `physics`. Do not retain it beyond the callback.
Physics is lazy: self-contained prediction does not wait for remote collision
data it never reads. Entry, reset, map and own-baseline fences still apply. An
actual physics request with missing dependencies restores tentative State and
pauses the existing history; no game option or new callback is required.

| Operation | Result |
| --- | --- |
| `physics.move_2d(position, velocity, delta)` | Motion result or null on query failure |
| `physics.trace_2d(from, to, profile = -1)` | Registered-shape `PhysicsTrace2D`, or null |
| `physics.trace_box_2d(from, to, minimum, maximum)` | World-axis-aligned rectangle `PhysicsTrace2D`, or null |
| `physics.sweep_2d(from, to, radius)` | Ray/circle `SweepHit2D`, or null; positive-radius position is the swept center |
| `physics.overlap_2d(position, profile = -1)` | Selected-shape `PhysicsOverlap2D` contacts/contents/blocked, or null |
| `physics.overlap_box_2d(position, minimum, maximum)` | World-axis-aligned rectangle `PhysicsOverlap2D`, or null |
| `physics.contents_2d(position)` | Unsigned 32-bit game contents; -1 means failure |
| `physics.carrier_2d(reference)` | Current projection `PhysicsContact2D`, or null if absent |
| `physics.move_3d(position, velocity, delta)` | Position, velocity, grounded, or null |
| `physics.sweep_3d(from, to, radius)` | hit, position, normal, fraction, nullable entity; null means failure |
| `physics.trace_3d(from, to, profile = -1)` | Registered-shape `PhysicsTrace3D`, or null |
| `physics.trace_box_3d(from, to, minimum, maximum)` | Axis-aligned box `PhysicsTrace3D`, or null |
| `physics.overlap_3d(position, profile = -1)` | `PhysicsOverlap3D` contacts/contents/blocked, or null |
| `physics.overlap_box_3d(position, minimum, maximum)` | Box overlap, or null |
| `physics.contents_3d(position)` | Unsigned 32-bit game contents; -1 means failure |
| `physics.carrier(reference)` | Current projection contact motion, or null if absent |
| `command(target, command)` | Error from staging an intent; target acceptance resolves separately |
| `spawn(scene, state)` | Error from staging an authority spawn |
| `despawn(target)` | Error from staging authority retirement |
| `emit_event(event)` | Error; authority-only committed transient fact |
| `mark_discontinuity()` | Mark a state jump that must not be visually interpolated |
| `history.for_action(offset_seconds = 0.0)` | Borrowed `HistoricalQuery` for the current authoritative action; check `available` |

Custom queries, State-selected profiles and dynamic history are independent
opt-ins; see [custom collision](simulation-collision.md) for semantics and the
complete optional arena caller. A custom map backend automatically selects the
existing owner collision-history projection; it needs no extra history flag.
The generic motor needs none of these opt-ins.

[Authority hit history](simulation-hit-history.md) is independent of client
prediction collision history. It adds typed `LagCompensationPolicy`,
`SimulationHistory`, `HistoricalQuery` and `HistorySamples`; no new callback or
client action format. Query methods mirror the read-only trace/sweep/overlap/
contents calls above, with full-scope sample brackets for custom game hitboxes.
There is no historical movement method. Missing history rejects only that action;
invalid game scripts retain the existing simulation-failure contract.

Check every output return. Invalid model output or a hard safety-budget failure
aborts the staged tick, including its state, lifecycle and events. A valid
command rejected by its target is a normal isolated refusal.

## Entity identity

`EntityRef.equals(other)` compares complete immutable originating scope and
incarnation, returning false for null. Copies compare equal even after an entity
retires. Different runtime/map/incarnation references do not compare equal even
if their diagnostic ID matches. Do not use `==` or a reference object as a map
key when value identity is required. Equality is independent of lookup,
visibility, authority and liveness.
