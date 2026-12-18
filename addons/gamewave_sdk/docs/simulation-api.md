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
