# Simulation contracts and limits

> **Experimental:** the Typed API requires explicit setup. New composed 3D Players
> use Typed simulation with rollback prediction; the neutral 2D World template
> retains its minimal MoveSync callbacks. SDK upgrades do not migrate existing
> scenes or models. See [synchronization choices](character.md#choose-synchronization)
> and the [Typed setup](simulation.md).

Ordinary integration starts with [the example](simulation.md). This reference
explains boundaries useful for game design, debugging and advanced adapters.

## Authority and mixed policies

All typed entities share one authoritative tick and map-scoped entity registry.
Player movement predicts only the owning Character and corrects it from server
checkpoints. Observer motion interpolates; discrete state uses the same observer
presentation frontier. Server-controlled entities receive no fake Player or
peer. Continuous controls expire to neutral after their lease.

The first profile commits server ticks permanently. Late input may affect a
future eligible tick or be rejected; it cannot rewrite committed damage or
Storage effects. Client replay is not full combat rollback. Optional [historical typed collider queries](simulation-collision.md) restore
visible canonical proxies; they do not rewind arbitrary native rigid bodies.
Optional [authority hit history](simulation-hit-history.md) supplies bounded
server action-time queries and canonical sample brackets; it is separate from
client prediction and defaults off. Coupled lifetime/RNG rollback domains,
predicted projectile spawning, arbitrary camera AOI and parallel model callbacks
require separate capabilities and are not implied by this interface.

## Typed input lead

The project setting `platform_sdk/move_sync/adaptive_input_lead` defaults to
`false`. Typed clients read it once at startup; changing it during a session has
no effect. For an opt-in trial, add `move_sync/adaptive_input_lead=true` under
`[platform_sdk]` in the client project's `project.godot` before starting the
session. Leave it off for ordinary games: it is experimental, not yet default-on.
Servers, Snapshot clients and legacy native rollback clients do not use it.

When enabled, the SDK gradually moves the owning Character's input clock ahead
of the recovered server-time estimate. Inputs are scheduled earlier so that a
delivered press can reach the server before its predicted tick and execute at
that tick, rather than a later eligible tick. The SDK uses arrival feedback to
aim for one tick of headroom; no game-side timing calls are required. Warm-up
requires at least two seconds of feedback coverage. Lead grows by at most two
ticks/s and falls by at most 0.25 ticks/s after a five-second hold, subject to
clock stretch limits. Missing feedback holds the lead; resumption does not jump
over the missing interval. Soft regulation is disabled when maximum clock
stretch is at most one or tickrate is below 6 Hz.

With an installed timeline, remote presentation targets
lead-free presentation time minus the existing interpolation delay, rather than
the lead-bearing input clock. Changing or resetting input lead does not reset
the remote cursor: ordinary frames retain the 0.9-1.1x rate, and only accepted
authority can authorize forward recovery. Remote state and events share that
cursor, with lifecycle, scope and authority-based event expiry gates unchanged.
Without a timeline, or with the setting off, the existing target is preserved.

Lead is capped at **0.25 s** (7.5 ticks at 30 Hz), or less when server input
admission, prediction history or historical collision room is tighter. A capped
client may still execute presses late; the SDK does not widen those limits to
hide delay. Unavailable collision dependencies block growth. Safety tightening
runs every frame, even without feedback, and hard clock recovery retains priority.
Owner prediction, collision queries and action proposal ticks keep using the
input clock. This does not add reliable/redundant presses, game-level jump
buffering, server rollback or visual correction smoothing, and does not guarantee
on-time execution under arbitrary delay, loss or server load. Local ENet and
native WebRTC measurements do not establish hosted, browser/TURN or
owner-smoothness acceptance.

When enabled, internal clock diagnostics include reference `input_lead` (ticks),
realized `ell_r` (scheduler minus lead-free base, in ticks), `tracking_error_ticks`
(realized minus reference lead), `L_need`, `L_target`, `L_max`,
`input_lead_reason` and `input_lead_binding_budget`. `L_need` is the unclipped
need, `L_target` is its executable capped target, and `L_max` is the current cap.
Reasons distinguish `over_budget`, `reference_over_cap`,
`dependency_unavailable`, `capped` and
`within_budget`, as well as warm-up, feedback hold and disabled regulation.
Binding budgets identify time, admission, history, collision or unavailable
dependencies. The INFO line `[move_sync] input lead capped reason=... lead=...
realized=... cap=... need=... target=... budget=...` reports limiting/repair or
disabled-regulation reasons, not every frame; numeric lead values are in ticks.
Sync generation changes, panic and map departure clear lead and evidence;
controlled-entity changes clear send evidence and feedback windows. Controls
ACKs do not retire timing evidence.

## Replay and failure ownership

The SDK restores the complete declared State from an accepted authoritative
checkpoint, then calls the same model in tick order. Repeating a prediction pass
starts from that checkpoint again. A failed callback stops the remaining pass,
restores every declared State field and discards speculative history; prediction
never advances the server's Controls or action ACKs. An accepted complete
correction establishes a fresh baseline. A model-contract error is reported as a
sync failure and uses the existing session failure/reconnect lifecycle; games do
not retry an invalid callback themselves.

No additional game wiring is required. Put every value needed for replay in
State and use the supplied Controls and Step. Mutations of other game objects,
external I/O and game-owned mutable globals are outside State restoration.

When the complete Typed state exactly matches retained history at the same
authoritative tick, input and action plans are unchanged, and collision
declarations prove independence from other dynamic entities, the SDK retains the
prediction frontier and computes only new intervals. The comparison includes
every declared field; matching positions cannot substitute for matching internal
state. Action acknowledgements, late receipts and small clock rollbacks follow
the same conditions. Changes to input selection, pending action timing or internal
fields trigger replay from the earliest affected interval. Missing history,
pauses, resets and failure recovery still rebuild conservatively. Legacy property
adapters, incomplete State and history containing entity references retain their
existing paths; games need no additional calls. Models that violate the complete
state or collision projection contract still report `SYNC_MODEL_INVALID` through
the existing failure lifecycle. See [collision declarations](simulation-collision.md#collision-declarations-and-automatic-prediction-optimization)
for configuration and fallback conditions.
Normal `step.physics` query failures abort the SDK tick even if a model ignores the returned
null. Null is a failed observation, never evidence of clear space. Custom backend
geometry and deterministic game rules remain game responsibilities; the SDK
owns query time, scope, result validation and failure propagation. Native engine
geometry is an external dependency and is not a proven geometric oracle.
Optional historical weapon observations instead reject their originating action;
their missing-data/error contract is documented in the hit history guide.

## Atomic simulation

A tick freezes ingress and entity order, restores canonical State, applies
external commands/actions, then freezes query collision for simulation. Every
eligible entity simulates once. Derived commands, spawn/despawn and facts resolve
in bounded deterministic order. State, lifecycle and outbox publish together.
Reentrant observers run after outcomes are fixed and cannot rewrite the commit.

The SDK's query world uses validated scene shapes/masks and canonical poses.
The display transform never supplies canonical state. An external door-open
command affects the current simulation query phase; a command derived during
simulation changes the next tick's queries. A failed staged tick restores its
query projection and publishes no partial damage or event.

Internally, empty admitted ingress with no model collision rule can reuse the
unchanged query projection before simulation. Custom collision rules retain
their phase callbacks and error/retirement checks. Working State, frozen results
and Controls remain detached; games need no setup or option for this reuse.

The first query profile bounds candidates to 256 bodies. Hit fractions within
1e-6 use the scoped entity identity, or static scene path and shape identity, to
break ties. The 3D movement query permits at most four shallow-contact recovery
attempts, with total correction bounded to 0.05 world units. Deep or unresolved
initial penetration fails with `SYNC_PHYSICS_INITIAL_OVERLAP`; 2D movement rejects
initial penetration. A projectile sweep beginning inside a collider
reports a fraction-zero hit; its normal may be zero. Spawn characters clear of
solid geometry and handle hit normals accordingly.

## Trust and compatibility

The imported catalog is a project artifact, not a client-supplied list of paths.
It binds scene kinds to validated State/Controls/command/event fields, supported
constraints, purpose and collision configuration. Model dependency changes are
conservatively incompatible until their semantic compatibility is established.
Payload fields must be ordinary stored fields without setters. Copying and
decoding preserve each validated value exactly. Constructors and computed
getters must be pure: they may initialize defaults or derive values but must not
send signals, access Nodes/runtimes, or perform external side effects. The SDK
validates the resulting type and fields; constructors are not sandboxed.

Required wire fields are not replaced with constructor defaults. Network
malformations are rejected before authority simulation; they do not abort a
whole world as though game code emitted invalid output.

Entity identities retain exact signed 64-bit values in JSON through decimal
strings. Numeric protocol cursors are bounded to 2^53 - 1; exhausting a cursor
ends that scope explicitly rather than wrapping or silently rounding it. A fresh
scope is required to continue. The authority stops before committing a tick whose
120-tick event expiry would exceed that bound.

Use a standalone scene for each typed binding in this profile. Inherited
EntitySync bindings fail catalog generation explicitly; duplicate a standalone
scene when authoring a new kind. This restriction does not change existing
legacy scenes.

Keep client/server exports from the same validated project/catalog. A matching
public method name is not evidence of wire compatibility. Legacy-only scenes
retain the existing contracts and need no typed catalog. A typed scene cannot
also declare legacy movement callbacks. Missing/stale typed metadata is an
explicit startup/export failure; repair by importing and rebuilding the named
scene/model, not by bypassing validation.

The initial unpublished typed profile now uses bounded, compressed native data
frames and batches up to 32 State entries per recipient/delivery stream. This
requires rebuilding both typed exports; an earlier typed profile fails explicit
negotiation. Game-facing calls, records and signals are unchanged. Existing
legacy-only games retain their wire contracts, configuration and defaults.
Persistence continues to use the same named JSON codec and exact integer strings.
For advanced adapter source audits, the exact negotiated profile is declared in
`addons/gamewave_sdk/move_sync/move_sync_typed_channel.gd`. Ordinary games configure
none of these details.

Unreliable State batches, Controls and progress are automatically split into
bounded pieces, including when compression still exceeds the MTU. Only complete
messages publish; missing pieces expire and the next full State/Controls can
recover. Independent State batches can complete in either order, with existing
entity ticks, map/view identity and Control sequences deciding what applies.
Games add no fragmentation or retry code. Rebuild both typed exports for the new
negotiated framing profile; older profiles fail negotiation. Reliable baselines,
lifecycle, actions and events retain reliable delivery. Local success does not
establish WAN delivery or capacity.

An incompatible typed peer never becomes gameplay-ready. The SDK sends the
named schema failure before closing, retaining the original bounded negotiation
deadline so queued reliable diagnostics can arrive. Retrying a different catalog
on that refused connection cannot reopen admission; rebuild and reconnect.

## Actions, events and visibility

Controls are stateful held intent. Actions carry a scoped logical identity and
their own captured payload, so retries cannot fire twice. Typed catalog
protocol 3 sends Action fields in catalog order, including native integers
inside nested records and arrays. Both endpoints enforce the complete native
record's 16 KiB limit. An oversized record returns `ERR_INVALID_DATA` before it
receives a sequence or enters prediction. The SDK sends the same validated
payload on each retry. Replay executes the same historical action against restored State.
Retiring its controller clears old queued actions; reconnect does not revive them.

Events are transient committed observations. Audience and spatial anchor are
frozen at commit from admitted, ready observers in the current map/AOI. Receipt
does not mean presentation; the client waits until its presentation frontier
reaches the event. A despawned projectile can still provide an Impact event.
Visibility exit differs from destruction. Old view packets cannot resurrect an
entity or effect after permission loss or map retirement.

With finite AOI, the SDK never sends a hidden entity's collision state merely to
keep prediction running. When a replay actually requests `step.physics` and a
required collider lies outside the authorized view, the local Character
temporarily displays authoritative movement while controls
continue to reach the server. That query-dependent replay resumes when the complete required
collision view has arrived. The SDK pauses its existing bounded netfox history
instead of rebuilding it for every delayed lifecycle frame, and continues
recording local controls. A new own-view baseline, discontinuity, retired owner
or expired history still resets the appropriate history. This preserves
visibility permissions and prevents queries against an incomplete collision world.
Self-contained movement does not materialize physics or wait for unrelated
remote baselines/lifecycle progress. Own entry/reset/map fences still apply.

State and baseline requests include a fresh visibility-period identity. Reliable
lifecycle manifests carry the visible periods, entity retirements and collision
readiness for that same observer visit, in parts of at most 32 entries, bounded to
128 parts. At most 16 frames may await assembly; incomplete assembly expires
after five seconds. Presentation
and actual collision queries wait for their complete dependency manifest. Entry
and reset bind their own first-baseline milestone; later position snapshots do
not repeatedly move it. A native
spawn, stale baseline or AOI reentry cannot supply that permission by itself.

Events have bounded retention and queue capacity; overflow/expiry can drop visual
effects. They are not durable reward history or a substitute for replicated
health. Games that subscribe to no business signals still simulate and recover.

Event delivery retains its frozen-anchor permission until expiry, including
after receipt. AOI loss queues a reliable retirement before the corresponding
lifecycle frontier. If that enqueue fails, the SDK retries and withholds the
frontier until retirement is queued or the effect expires. The client retires
pending effects before invoking callbacks
and keeps a bounded tombstone so a late original or reentry cannot revive them.
The existing map-transfer epoch also scopes each event to the observer's current
visit. Returning to an already-open map on the same connection cannot revive an
effect from the earlier visit, even though its map instance still exists.

## Existing map checkpoint ownership

Typed map checkpoints use the existing session-owned checkpoint store, revision
claim, receipt confirmation and Visit fences. They do not create a second save
service or call World KV. The version-two record includes the registered kind,
State schema and every validated State field, including movement timers and
nullable EntityRef values. Serialization produces detached JSON-safe values;
mutating a returned State cannot edit a saved record.

The existing MapEntry state is a partial override during a map transfer. For a
typed Character, the SDK first captures its full canonical State, then applies
the validated overrides. Unmentioned health, movement timers and references
survive the transfer; an explicit null clears a nullable reference. A failed
destination reloads the complete captured origin State. The destination still
gets a fresh EntityRef incarnation. No additional capture callback or business
signal subscription is required for these typed fields.

The previous version-one decoder remains available for its declared legacy
fields. New typed fields may be initialized during an explicit legacy-record
upgrade or a genuinely new entry. A damaged or incompatible version-two record
is a read failure, not an absent save: missing fields, an unknown kind or a
different schema must not silently reset progress. Supply an explicit tested
game-data migration when changing a stored schema incompatibly.

A persisted EntityRef preserves its original scoped identity. Loading it does
not make an entity in a retired runtime alive or bind it to a replacement with
the same numeric ID. Gameplay still handles an unavailable target explicitly.

## Evidence boundaries

Godot tests establish the exercised engine paths. Lean proves its stated model
properties. TLA+ explores configured bounded interleavings under stated fairness
assumptions. None substitutes for real browser/native coexistence, public TURN,
managed admission or durable Storage acceptance. Keep those validation outcomes
separate when releasing a game or extending the simulation profile.


## Internal performance profile and compatibility

The revision 6 gameplay API and normal integration remain unchanged. Import and
export automatically specialize bounded built-in value fields through the same
trusted catalog. Games do not register codecs, generate an extra file manually
or change their model methods. Missing or stale generated accessors fail catalog
validation; reference-bearing and larger records retain the exact checked codec.
Stored record JSON remains unchanged.

`simulation/schema/` contains maintained SDK source for schema validation,
catalog construction and codecs; those files are not generated. The derived
catalog, manifest and field-access scripts live in the game's
`gamewave_generated/` directory. One helper script groups the bounded record
schemas declared by one model or standalone record script; each record keeps
its own nominal type and validation. These helpers are GDScript, not a C++ extension.
Internal references to native fields mean Godot built-in value types.

Catalog generation reads fresh scene resources without resetting rendering
resources already loaded by the editor. Saved MultiMeshes may keep their instance
data, colors and transforms; no game-side clearing or regeneration is required.
Scene and dependency edits still invalidate the affected catalog entries.
Newly assigned scene IDs remain stable across editor rebuilds of other models.

Generated GDScript accessors also validate and map local history directly, without
an intermediate positional Array. This preserves required keys, exact native
types, constraints and assignment/readback checks, including empty records.
An SDK update regenerates these private helpers during normal import/export;
do not copy generated helpers between SDK versions. This changes neither the
typed wire profile nor the gameplay API. State publication shares encoded fields
only within a single publication; each recipient still resolves its current
nonce, visibility period and map binding.
Internally, bounded native fields permit host lookup reuse between callback
boundaries. Sends and reference-bearing encoding end that segment and recheck
the live owner. This introduces no gameplay option, setup step or wire change.
Reference encoding may retire the owner or its view; the unfinished entry is
discarded before reading retired recipient metadata.

When the map disables distance AOI, motion still updates canonical subject
positions but does not recompute visibility pairs by distance. Registration,
departure, controller replacement and interest overrides retain their boundary
updates and fresh visibility periods. Finite AOI keeps movement-based updates.
This is internal to the existing relation owner; no game wiring changes.

A Step creates its physics context on first use. The query pose is captured at
callback entry, even if the model rotates State before its first query. Closing
the Step closes existing queries and prevents a late first access from reopening
one. State and controls exposed to model callbacks remain isolated from SDK
canonical state. Repeated controls still refresh their accepted sequence/lease.

The unpublished typed byte profile now negotiates `revision1` lifecycle
watermarks. It sends a full bounded manifest on entry or a visibility, retirement,
collision-eligibility or visit change. Unchanged revisions use a compact reliable
frontier. Current baselines are required even when a revision has not changed;
a missing baseline cannot be bypassed by a watermark. Permission retirements
remain ordered before that frontier. State carries authority progress; empty
views retain a separate heartbeat. No reliable permission ordering is inferred
from an unreliable state packet.

With the negotiated delivery profile, Typed MoveSync retains at most one
unencoded lifecycle frontier on each existing Peer before transport submission.
Its lifetime follows that connection object; reusing a numeric peer ID creates
a new owner without pending progress. Updates for
the same runtime, recipient, map epoch, Visit and manifest revision keep the
latest tick until the next process frame. A scope change or any other reliable
message on the native-reliable stream first flushes the pending frontier,
preserving barrier/event ordering. WINDOW_ACK recovery State keeps its independent
window and does not wait for this frontier; receive-side permission gates still
apply.
The existing transport queue and accepted payloads are never modified.

If reliable staging returns ERR_BUSY for progress, the typed producer retains
only its newest frontier and retries on a later process frame. Other send errors
remain explicit. A blocked frontier cannot be crossed by a barrier, action or
event: that send still reports failure. Disconnect, stop and peer replacement
retire the owning Peer. Submission completion checks that same object before
clearing progress or reporting a failure. This is bounded catch-up handling, not a
promise of recovery from unbounded overload. Ordinary reliable transport and
legacy raw-profile behavior are unchanged. Games and templates need no new calls
or settings, and wire formats remain unchanged.

Rebuild both typed client and server exports together for this profile. Earlier
typed profiles fail explicit negotiation. Existing `_move_*` APIs, defaults,
legacy RPCs, legacy serialization and persistence formats are unchanged. This
optimization does not add another simulation clock or rollback implementation.


Native 3D movement checks each returned travel endpoint against the frozen query
world. If a swept contact endpoint still penetrates geometry, at most 16 bounded
refinements keep the last checked free pose within that travel segment. Initial
deep-overlap rejection and its four-step/0.05-unit recovery budget are unchanged.
This does not provide deterministic whole-world rollback for arbitrary Godot
physics. The generated collision descriptor binds this rule to matching typed
exports; legacy `_move_*` physics is not changed.

## Capacity and atomic failure

The typed transaction has separate ingress and model-output budgets. They are
not interchangeable failure modes:

| Boundary | Current limit | Behavior |
| --- | --- | --- |
| Pending external spawn/command/despawn work | 256 per runtime | New work is refused with `SYNC_QUEUE_FULL`; accepted work remains queued |
| External operations admitted in one tick | 64 | Remaining work waits for a later tick |
| Model outputs in one tick | 1024 | Excess aborts the complete staged tick with `SYNC_OUTPUT_LIMIT` |
| Derived command waves in one tick | 4 | Excess aborts the complete staged tick with `SYNC_OUTPUT_LIMIT` |
| Reliable lifecycle parts for one recipient | 32 parts of at most 128 records | Overflow retires that recipient with `SYNC_LIFECYCLE_OVERFLOW` |

Check an EntityOperation's immediate failure or awaited EntityResult. Local
observation cancellation does not cancel accepted authority work. Runtime stop
settles pending operations with `SYNC_RETIRED`; completed work is not overwritten.
A queue refusal is not a global synchronization failure. An oversized model tick
is a terminal typed-model error: State, events and staged entity lifecycle changes
are discarded together. Do not treat it as a partially successful explosion.
The SDK does not silently split one atomic effect across ticks or drop outputs.

Keep game fan-out bounded. If an effect must affect thousands of targets as one
atomic rule, the current typed output budget does not satisfy that requirement;
measure and design the batch semantics before migrating it. If incremental
processing is part of the game's rules, the game may explicitly schedule that
work, but should not invent an input/history/retry mechanism to hide SDK errors.
The [hybrid 2D example](simulation-hybrid-2d.md) lets an existing game retain its
combat/grid/batch path while adopting typed Character movement first.


## Clock and checkpoint ordering

The SDK reanchors the network tick, elapsed clock and tick schedule together after
a long frame, clock panic, or a validated owner checkpoint ahead of its estimate.
A received checkpoint supplies a lower bound to the existing `NetworkTime`;
typed does not run another clock. The server accepts proposed input ticks up to
300 ticks ahead of its current tick (inclusive), and refuses larger offsets with
`clock_ahead`. At 30 Hz this is 10 seconds. An overloaded server that runs fewer
than its configured ticks per second, without a one-second stall, keeps every tick
and its fixed step, so its executed tick trails its own clock. The server reports
to each typed controller how early or late its Controls arrive. The client changes
nothing while that margin stays inside the SDK's admission and replay limits, and
uses repeated out-of-range feedback to correct its clock. If Controls arrive
late, the client advances only as far as a confirmed server tick ahead of both
its executed tick and its clock reference. Controls can spend time queued on
the uplink while both clocks continue to agree. The whole session runs slower until the server
catches up. Downlink delay only delays this report. A healthy session is unchanged.
Client and server must use the same SDK export (typed channel profile `state-set3`).
A client whose tick leads its synchronized reference by more than the stall
threshold, because the server runs slower than the minimum clock stretch can follow,
is reanchored back like a stall. A sudden backlog or a downlink delay longer than the
replay history can still stall or reject input briefly. `gamewave.clock_backlog`
reports the overload.
Games must not edit NetworkTime. Newly sampled held Controls
select the current uncommitted local interval, even if the next authority
checkpoint arrived before sampling. New intent supersedes speculative future
selections instead of queuing behind them. Frozen payloads, committed intervals,
raw historical records, wire timestamps and authority ACKs remain protected. The
retained scheduler serves the typed frontier without extending legacy callbacks.
Controls describe held intent. For each replay world interval the SDK selects
the latest eligible captured value, preserving its original lease. Older
unacknowledged selections do not each allocate another interval. An Action has
its own identity and is replayed once per restored pass at its first uncommitted
interval until authority confirms or rejects it. Games continue to use
`set_controls()` and `queue_action()` without time bookkeeping.

The local prediction frontier follows the clock **after** the network tick
increment, including the next completed interval used for display interpolation.
ACK arrival and queue length do not determine that frontier. Local prediction
can continue beyond six ticks without authority. It uses MoveSync's existing
`netfox/rollback/history_limit` for retained history and bounded replay work,
with no separate typed prediction budget. Its default is **64 ticks** (3.2 seconds
at 20 Hz). A project override applies to both paths.
The server's **300-tick future-input admission limit** is separate from replay
history. Admission preserves the proposed tick: future Controls and Actions
wait for their interval, and existing queue capacity and Action expiry still
apply. Optional hit history clamps accepted future Action time to first authority
receipt; it cannot query future State. This policy does not repair clock drift.
Wire negotiation is unchanged; older authorities retain their six-tick limit.
Neither limit is an RTT guarantee. The eight-tick Controls lease still
neutralizes old captured intent; fresh local sampling renews intent during a
network outage without pretending the server received it.

Receiver and prediction baselines are checked independently: native history
expiry between reception and rendering also permits newer confirmed display.
At the retained-history boundary prediction holds; after history expiry it waits
for a fresh complete checkpoint. Authority reception and normal input submission
continue. `session.sync_health_details()` optionally reports `prediction_exhausted`
and separates input ACK age from downstream progress. A short outage can report
STALLED while local prediction still moves. Health does not change READY or grant
input permission, and speculative movement is never proof of server acceptance.
A fresh checkpoint recovers prediction automatically; no game recovery handler
or new prediction-policy setting is required.

If replay history is exhausted while the same announced Character still receives
complete authorized State, its display can advance from that confirmed State.
The packet must be newer than the last displayed discrete endpoint and retain
the current permission period; older packets, an incomplete manifest, a retired
owner and a local clock jump cannot authorize this fallback. Motion and instrument
fields come from the same confirmed record. This does not enable prediction,
confirm baseline installation, clear input/authority health or dispatch gameplay
events. A usable fresh checkpoint resumes the existing prediction path. There is
no extra message, buffer, recovery callback or game setting.

Ordinary owner corrections keep rendering the last completed movement interval
while usable history lets the existing replay pass settle. Its interpolation continues to the
endpoint and then holds; a render between receipt and replay cannot expose bare
authority or unfinished discrete State. A checkpoint catching the previous frontier still replays newer held
intent before publication. Entry, discontinuity and hard rebase replace the view; real
collision-dependency waits deliberately show authority. No extra game hook or
game-owned pose cache is needed. Remote snapshot interpolation remains automatic. After an
extra display lag exceeding 500 ms beyond the normal buffered server target, accepted authority progress
allows the shared MoveSync presentation clock to recover forward. A local clock
correction alone cannot trigger that recovery, and queued events still wait for
their reliable lifecycle confirmation. No focus/reconnect callback is required.
Local `MotionState2D`/`MotionState3D` presentation uses MoveSync's existing
`TickInterpolator` and NetworkTime's frame fraction. The adapter samples a detached
view so interpolation cannot write canonical State. The adapter supplies the
last two states of the same completed replay. Reusing the previous timeline's
endpoint would collapse a moving interval when a correction exactly cancels
one predicted step. A correction to the same frontier updates the pair without
restarting phase. Position, velocity and rotation interpolate;
other fields retain the exact settled value. Position corrections are compensated
at the same retained tick and converge through the shared sampler using the
existing frame elapsed time. While a completed interval moves, correction
consumes at most half its actual frame displacement; a repeated phase holds.
This avoids a reverse step caused solely by late old-direction authority. A
stationary interval converges to the corrected position using the existing
exponential smoother (response rate 10 per second). Rendering performs no simulation and adds no history buffer,
network message or game callback. `presented_state()` and the Player
node expose this display view; canonical State remains exact.

The local display uses no remote RTT buffer and does not wait a whole additional
tick before beginning motion. As with legacy tick interpolation, its pose can
trail the latest predicted endpoint by up to one interval; this is not a promise
of zero display latency. A corrective display offset may temporarily add to
that difference; collision and simulation always use canonical State. Without
a correction, a stalled frontier reaches its endpoint once and holds,
including after a backward clock correction. The interpolator samples the completed replay pair; scratch checkpoint values
cannot become a display endpoint. Entry,
reset and hard rebase cannot blend old incarnations; dependency pauses retain
their exact-authority behavior. Measure first response, sustained motion, stops
and turns at the game's actual tick/frame rates. This is tick interpolation, not a promise to hide arbitrary authoritative
corrections or clock jumps. Missing same-tick overlap discards the visual error;
reset, rebase, retirement and dependency pause discard it with the old interval.
There is no separate error-decay clock or extrapolator.

Closing a map retires its entire typed epoch, including server-owned entities,
collision, retained history and pending operations, before releasing its nodes.
Accepted pending operations receive explicit failure. Active ticks/publication
and member/transfer leases defer release. Other maps continue normally; a reopened
name has a new epoch and cannot receive old commands. Keep using the existing
SessionServer map calls; games do not maintain a despawn list for this lifecycle.


## Automatic owner-motion telemetry

With normal session monitoring enabled, typed clients add `owner_motion` to the
existing `gamewave.monitoring_snapshot` payload. Games supply no callbacks and
must not read prediction internals. The existing telemetry sink uploads these
observations; CLI report retrieval uses that same event, without a new endpoint.

The SDK observes changed Controls acceptance, successful sampling, completed
prediction, authoritative ACKs and the final detached Character pose. It reports
input-to-sample/prediction/motion latency, sample refusals, local/requested/authority/
predicted ticks, typed replay work and CPU time, and correction distance measured
against retained State at the **same authority tick**. Missing same-tick history
produces no correction-distance sample. Repeated held submissions do not restart
feedback timing. Motion feedback is the first SDK pose displacement after the
changed input participates in replay; it is not a physical input-to-photon or
semantic action-success measurement. A non-motion change may produce no sample.

Display observations include displacement, speed, stationary frames with nonzero
model velocity, and stall candidates lasting at least 50 ms. `reverse_frames`
counts negative displacement projected along the current displayed model
velocity, and `reverse_distance` summarizes its magnitude in game units. It
does not infer player intent; for example, intentional knockback can qualify.
Idle/zero-velocity
motion, dependency pauses, focus loss, gaps over 250 ms, resets and retirement
break comparisons. A candidate is diagnostic evidence, not an automatic gameplay
failure: unusual model velocity or collision rules require interpretation.
`hold_reason` distinguishes advancing prediction, history exhaustion, dependency
wait, history expiry and model failure. Windows retain 120 numeric observations; the event trace
retains at most 16 redacted entries containing times, ticks, sequences and scalar
measurements. No Controls/State contents, player identities or full positions are
uploaded. Frame timing is counted once by the session observer. Legacy connection
metrics and remote interpolation observations remain distinct from typed owner
motion; an unused owner record has no samples.

`frame_budget` means owner replay yielded between complete model steps after its
8 ms soft budget. One atomic game callback and final restoration can exceed it;
this is not a whole-frame deadline. A newer completed prefix can be displayed
while the requested frontier remains pending. ACKs still come only from authority.
No timeout, history-retention or future-input admission threshold is enlarged.

`owner_motion.available` is false before the first typed owner replay and after
retirement. Current tick fields reset with the owner; bounded statistical windows
can still describe earlier observations from the same session.

### Clock measurement limitations

The standard SDK clock adapter owns sampling, numeric validation and restart
isolation. It installs monotonic elapsed clocks before game startup while
preserving the existing NetworkTime Autoload and public vendor clock classes.
Current SDK installation/update selects this adapter automatically for standard
registrations; no additional project option or registration command is needed.


Snapshot, Typed and native rollback use an SDK adapter to reanchor finite clock
origins after a stall or a clock panic. Snapshot and Typed also reanchor after an
accepted authoritative state ahead of the local tick.
The synchronizer measures probe endpoints with monotonic process time, separate
from its adjustable reference. Retained samples describe the raw-to-server time
mapping; each correction subtracts the current mapping so a past adjustment is
not applied again. Reciprocal RTT weighting reduces the influence of queued
probes. The scheduler also measures elapsed time monotonically, so operating
system wall-clock corrections do not create gameplay ticks. Existing clock class
raw-time methods retain their Unix-epoch semantics; SDK-owned instances use
internal monotonic implementations. Non-finite values and finite values outside
a 100-year numeric envelope are discarded. Remote probe endpoints must be
nonnegative and ordered; the raw-to-remote mapping and correction may be negative
because process clock origins differ. Valid large corrections still use panic
recovery after initialization. This
is an arithmetic safety limit, not a network-latency or input-tick allowance.
Only a fully validated correction publishes clock and RTT estimates. Stopping
sync clears probes and samples; late replies from a retired peer or probe cannot
publish measurements to the stopped or restarted synchronizer. Start and stop
reset the exposed offset, RTT and jitter to zero, meaning no current-generation
measurement yet. Initialization uses the existing numbered ping/pong probes and
retry loop; its first valid reply fully aligns the reference and emits initial
readiness once. Uncorrelated legacy initial replies are ignored by new clients.
The server still answers the legacy initial request for older clients; RPC
names, signatures and annotations remain unchanged.

No game setup, input method, RPC field, timeout or future-input tolerance changes.
The same relative server timestamps remain compatible with older peers. Updating
only the server does not repair an older client's local sampling algorithm;
that client needs the updated SDK in its game artifact.

Automatic session metrics still sample the exposed RTT each frame; they cannot
identify completed probes or reliably detect an old measurement from that value
alone. Measurements cannot determine one-way latency or eliminate sustained
asymmetric network delay. The adapter does not guarantee recovery from an
already non-finite reference. Graphical frame time, snapshot arrival spacing and
network RTT remain separate observations.

### Capture a retired Character for reconnect

An authoritative `EntitySync.state_retired(reference, state, reason)` delivers
one detached **complete, last committed** State after the old reference and
binding have been revoked. It also runs for server shutdown; clients receive
only the existing `removed` signal, even after their transport becomes offline.
Batch shutdown revokes every entity before the first notification. Reentrant
or repeated removal cannot deliver a second snapshot. Do not use presentation
State or poll once per frame to capture combat state: a final action may commit
between that poll and a disconnect.

The game owns retention duration, account/run membership and restoration policy.
For a temporary RoomRun, keep the snapshot on that run's offline seat and apply
a game-defined server-only restore command to its newly admitted Character.
Check the complete reference before accepting a late callback:

```gdscript
# Server, after resolving the admitted Character through SessionServer.character.
var binding := EntitySync.find_on(character)
seat.reference = binding.reference
binding.state_retired.connect(func(reference: EntityRef, final_state: SimState,
        _reason: EntitySync.RemovalReason) -> void:
    if seat.reference == null or not seat.reference.equals(reference): return
    seat.saved = final_state
    seat.reference = null)
```

This replaces a game's periodic shadow-state cache; it is not durable Storage,
a save acknowledgement, automatic respawn, or permission to revive a reference.
The callback cannot amend the committed result. A handler may close its owner;
subsequent notifications require their original binding to remain alive.

Game-owned typed Player models may reuse the state and controls supplied by
`PlayerMotion3D`, and delegate `simulate`, `validate_controls` and
`collision_enabled` to the helper. When using the optional `Player3D`, include
the helper's server-only entry and stop commands in `command_types()` and
forward them from `apply_command`. The complete example below shows the
subclasses and exact command list. Movement tuning belongs to the game's
State, not its appearance definition. See the complete
[Player model](examples/first_3d/player_model.gd) and
[composed scene](examples/first_3d/Player.tscn); regenerate the catalog for both
endpoints after changing the scene or schema. Character has no movement callback.


State/lifecycle observation is independent of gameplay input permission. During
a RoomRun reconnect the SDK first establishes the admitted Character and its
world baseline, then completes the room subscription/arrival barrier. Games
continue to submit controls/actions only when GameSession and room readiness
permit them. Receiving a baseline does not grant permission to shoot or receive
new gameplay events. No game-side readiness RPC or retry loop is required.

## Remote State precision

An optional State constant declares the grid for fields sent to remote
observers. For example, a shape-free player can opt in as follows.

```gdscript
class State extends MotionState2D:
	const REMOTE_PRECISION := {
		"position": [-128.0, 127.0, 0.01],
		"round_count": [0, 255],
	}
	var round_count: int = 0
```

Float and vector entries use a minimum, maximum and step in the field's units.
A vector uses the same grid on each component. Integer entries use inclusive
integer bounds and keep every value exact. A field's grid must fit in one or
two bytes per component. These declarations apply to native value-only State
layouts and become part of the generated catalog identity. Packets contain the
grid codes and the untouched fields. Each endpoint uses its own verified
catalog for the range, step, order and byte width.
The catalog generates packing and unpacking code for the declared layout.
The generated code retains the existing wire format and runtime value checks.
Changing only the observer precision declaration preserves the checkpoint
field fingerprint and restores previously saved exact State.

The observer path may fall back to exact values when packing would grow the
record, a value is outside the declared grid, or rounding would violate a
field constraint or its half-step error budget. Owner corrections and
collision participants use exact state. The metadata does not change the
server's simulation, Controls, history of committed authority, or checkpoint
values.

A model callback that mutates its borrowed command causes
`SYNC_COMMAND_MUTATED` and aborts the staged transaction.

The binary State, Controls and Action protocol uses native values, including inside
composite fields. Local prediction history uses detached immutable values.
Reimport and rebuild both endpoints after upgrading the Typed SDK. The
catalog handshake rejects incompatible binary layouts. Existing JSON storage
and map-checkpoint compatibility are maintained at their own boundary.
