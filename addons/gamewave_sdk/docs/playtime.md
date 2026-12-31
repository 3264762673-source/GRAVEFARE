# Play state and client running time

The SDK automatically reports `gamewave.playtime` to the independent telemetry
collector on authenticated client launches. Games using the usual session
integration add no timer, heartbeat or report call. Single-player clients do not
need a multiplayer room, World or Session for this observation.

The measurement is `client_running`: foreground client execution, including
in-game menus, without input/AFK detection or proof of authoritative gameplay.
It is independent of World online-duration accounting.

## First playable frame

**Every client must report its initial play state**, including World, Match
and client-only games. The SDK checks session and input readiness but cannot
tell when your opening screen, shader warmup or required save restore ends.
Keep the state in the client entry root, even if there is no custom UI.

1. Call `GameWave.set_play_state(GameWave.PlayState.WAITING)` in
   `_enter_tree()` before the first draw and before any `await`. Platform
   retains a play state reported before `Platform._ready()` creates its
   observer, so a single call in `_enter_tree()` holds back
   `first_playable_frame` on cold launch. Repeating the same call at the
   start of `_ready()` remains safe and keeps templates compatible with
   older SDK versions.
2. Keep `WAITING` while loading, on entry failure or cancellation, while
   offering retry and throughout the next attempt. Ignore late completions
   from an old attempt. Restoring a viewport or receiving `on_ready` alone
   does not clear other input locks.
3. Call `GameWave.set_play_state(GameWave.PlayState.PLAYING)` when the current
   game is visible and accepts normal gameplay input. A game with no startup
   work can make both calls in the same frame. Do not wait for a click, an
   extra frame or a telemetry receipt.

On supported launches, `PLAYING` lets the SDK observe `first_playable_frame`
on the first complete draw that passes its checks before and after rendering.
The call itself sends no first-frame event and does not enable input. The
earlier `entered` milestone can occur while the game is still waiting.

In [the World template](session.md#report-the-first-playable-frame),
`client/session_root.gd` waits for the session, the local player and unblocked
input. With [Player3D](examples/first_3d/main.gd), check the current local
Character's `is_gameplay_ready()` even after session READY.
In [the single-player template](client-only.md#first-playable-frame),
`scenes/main.gd` waits until the courier can move. A background leaderboard
request does not lock movement. For [Match](match.md), wait for the Match
to reach `Match.State.PLAYING` and for the game's own input locks to clear.

For voluntary departure, **start departure before switching to waiting**.
Calling `session.leave()` first closes an active effective play interval as
`stopped`. Switching first would close it as `waiting`. Keep the entry screen
in `WAITING` after departure. On scene exit, restore the default `PLAYING`
after cleanup so the next scene can set its own state.

```gdscript
# Client Leave handler with an active GameSession. Inspect the result before rejoining.
var departure := session.leave()
GameWave.set_play_state(GameWave.PlayState.WAITING)
var result := await departure.wait_for_result()
if result == null or not result.ok:
    push_error("Departure unconfirmed")
```

## Optional host preview

For a client that can finish local setup before joining, register a single
main-scene method. Finish required local shader warmup before registering.
Keep the waiting canvas mounted. Do not start audio, global timers, cloud
reads, physics, or input handlers outside the suspended subtree. Children
with independent process modes and autoloads need their own guards.
Use ordinary launch if these conditions cannot be met.

```gdscript
# Client main scene, with a locally prepared course child.
func _enter_tree() -> void:
    GameWave.set_play_state(GameWave.PlayState.WAITING)

func _ready() -> void:
    GameWave.set_play_state(GameWave.PlayState.WAITING)
    if GameWave.prepare_preview(self, _start_course):
        return
    # Ordinary launch can also show a menu here.
    _start_course()

func _start_course() -> bool:
    $Course.start()
    GameWave.set_play_state(GameWave.PlayState.PLAYING)
    return true
```

The call returns false on ordinary launches. A true result means stop startup,
including on cancellation or invalid setup. The SDK disables inherited scene
processing and restores the original mode on release. The callback runs once,
synchronously, and returns false if startup failed. For asynchronous World
entry, return true after initiating the join and keep WAITING until the local
player is controllable. Premature `GameSession.start` returns null with
`PREVIEW_NOT_RELEASED`. Handle failures through the normal session lifecycle.
See the client-only template's `scenes/main.gd` and the World template's
`client/session_root.gd`. Remove any game-local preview handshake, rebuild
the package and verify both entry paths before enabling this option.

To prepare MoveSync scripts while waiting, follow the updated World template.
Pass a fourth argument to `GameWave.prepare_preview`, a synchronous method
on the same scene. Use `Signal()` for the third argument if entry cannot be
withdrawn. Existing calls still freeze and reveal normally and load MoveSync
at ordinary admission. Rebuild with the updated SDK and scene to opt in.

On eligible threaded clients the SDK prepares its UI catalog and calls the
method at most once after ready and another rendered frame. Keep strong
references to local scripts needed by reveal, including the HUD, font loader
and any shader warmup script. Return true only when ready. Do not mount UI,
start shaders or join here. This takes main-thread time while frozen. Reveal
can also happen before preparation, so keep the normal loading path.
If the method returns false or the preview is no longer waiting, no worker
starts. Editor launches that need the CLI input provider also skip prefetch
because the provider loads scripts on its first binding. While revealing, the worker pauses before claiming another script.
A read in progress cannot be interrupted and may contend with any cold
loads the game left in its synchronous callback. A direct runtime request can take priority even inside the
callback. Otherwise preparation resumes after an accepted start and reuses
completed work. After release, entry failure, scene
exit and session departure (leave, close or lobby return) stop further
preview loads even before MoveSync requests its runtime. Departure does
not change the release receipt or prevent a new join. If the host commits
to shutdown before or during local setup, the SDK stops further preview loads even
before a session exists. A refused exit leaves the released entry intact.
Godot must finish an already claimed load before the tree can shut down.

If the player can leave during local setup **before** creating a session,
pass a zero-argument signal owned by the scene as the optional third argument,
as in `GameWave.prepare_preview(self, _reveal_preview, _entry_cancelled)`.
Emit it when withdrawing the pending start. The World template does this
when cancelling shader preparation. Ignore late callbacks from the withdrawn
attempt. Games that create their session immediately keep the two-argument
call. Once a session exists, use its normal departure API.

### Host adapter

Use this option only for an explicitly adapted release. Bind the route,
account, game, release and engine instance outside the game. Keep the same
native host registered for the attempt, including on legacy bridges without
an app context. While a preview load is pending, the SDK checks registration
and capability generation on the main thread each frame. Once a change is
observed, the worker stops claiming further loads even without another host
command. A replacement host needs a fresh preview. Provide the
Godot user argument `--gw-preview=<attempt_id>/<instance_id>` after `--`
at boot. Use fresh opaque IDs, each 1 to 80 ASCII letters, digits, underscores
or hyphens. Never pass secrets. With no argument or on a dedicated server
there is no preview node. Missing support requires ordinary launch in a
fresh instance. Keep formal credentials and service admission under host
control throughout preparation.

1. On the game thread subscribe to `receipt(Dictionary)` on
   `/root/Platform/PreviewGate`, then read `snapshot()`. Check `attempt_id`,
   `instance_id`, `launch_id`, `status` and `error`. Drop stale callbacks.
   `ready` follows one complete pre/post draw of the registered waiting
   scene. Independently verify the hidden surface, target generation and
   eligibility before offering a countdown. Stopping the countdown leaves
   the scene ready for manual Play.
2. Share one claim between tap and timer. For early Play cancel preparation,
   await cleanup and start normally once. For a ready instance, revalidate
   ownership and expiry, obtain actual admission, bind the existing first
   playable observer to this launch and verify the target frame. Call
   `activate(attempt_id, instance_id, launch_id)`. The launch ID follows the
   same ID rules. The `activated` receipt still leaves the game frozen.
3. Unmask the surface, enable input, then call `reveal` with the same three
   arguments. A blocked viewport or host input check returns `output_blocked`.
   A gap in the lifecycle subscription or a Web session that has not caught
   up with the advertised revision returns `host_session_pending`. The SDK
   keeps the scene frozen and the claim `activated`. Once the subscription
   or matching snapshot is available, revalidate the surface and explicitly
   retry `reveal` with the same IDs. Recovery alone never starts gameplay.
   A rejected host session fails the handoff before game startup. A capability
   host's accepted `retired` or `exit_requested` state also ends the handoff,
   even when received while enabling the scene. Discard the failed instance.
   `starting` means entry began. `playing` follows the game's
   PLAYING declaration. The existing `first_playable_frame` still requires
   a complete eligible draw on a supported launch. Testing-channel telemetry
   remains excluded. Matching retries read the current status. Conflicting
   or out-of-order calls return `rejected` with an error. If enabling the scene
   pauses the tree or closes input, `reveal` returns `output_blocked` and
   freezes the scene again. The claim stays `activated`. After restoring
   input and revalidating the presentation, retry `reveal` with the same IDs.
4. On dismissal, background, expiry or loss of authorization before release,
   call `cancel(attempt_id, instance_id)`. Cancellation or failure before
   release prevents startup. The host owns admission rollback and disposal.
   After release use active exit. An asynchronous join failure reports
   `failed` but leaves ordinary game recovery and scene reload available.
   Neither path can replay the release. Treat a missing callback or scene, invalid
   binding, failed start or expired wait as a failed handoff. Never retry a
   speculative join while an earlier claim is unresolved.

A held preview has no playtime scope and sends no gameplay-entry notification.
Ordinary WAITING menus retain the existing foreground running-time policy.

## Prerequisites

The host must supply a valid identity, the bound game ID, the immutable loaded
client release and an independent telemetry destination. Existing host telemetry
bridges remain responsible for their credentials and permissions. Native
Android/iOS clients may use the account identity and the ordinary HTTP provider.
The observer uses the existing telemetry queue, retry policy and upload budget.
Explicit event allowlists must include `gamewave.playtime` on the independent
route. A missing identity, release or route skips collection.

Desktop protocol-2 hosts require the external Player's optional
`get_playtime_context()`, `submit_telemetry()` and `telemetry_received` interface.
The Rust host binds metadata to the verified loaded release and reads only the
currently cached account credential. The optional startup response metadata
leaves the existing five-field identity dictionary unchanged. Older hosts or
Players skip duration collection; distributing a new SDK alone cannot upgrade
those native executables. Native observations are bounded to 50 events and
64 KiB per request, with at most two requests in flight and a four-second HTTP
deadline. Congestion drops observations without resetting gameplay.

Web hosts preserve allowlisted channel/runtime metadata outside immutable
engine bundles. The trusted telemetry proxy also filters duration events from
testing launches, including mixed batches that retain other diagnostics.

See the [minimal session caller](session.md#minimal-lifecycle-caller) for
client and server startup, failure handling and departure.

### Advanced standalone single-player host

This section is for a platform/App host that already owns account login. Ordinary
games do not parse credentials or call Platform.

Bind `platform_sdk/game_id` to the published game, set
`platform_sdk/telemetry_base_url` to the independent collector base (for example,
`https://api-test.neon-arcade.ai/telemetry`), then deliver the host's identity and
loaded release through the existing host entry:

```gdscript
var result: SdkDataResult = await Platform.provide_identity(account_token, {
    "release_id": loaded_release_id,
    "runtime_kind": "client_only",
    "channel": "public",
})
```

No multiplayer initialization or single-player Session creation is required.
An explicit native host may instead bind the loaded artifact through
`platform_sdk/release_id` and `platform_sdk/mode="single"`. Keep account tokens
out of project settings and logs. Identity changes retire old observations.
Delivering an account before starting Match/World entry keeps the same
observation owner through initial multiplayer authentication and renewal.
Account replacement still retires old callbacks and queued observations.
Host-supplied sessions retain the session-generation fence, including when an
earlier account credential is still cached.

## Cadence and lifecycle

The SDK samples once per second and submits approximately five-second duration
increments while cumulative reported running time in the play session is under
30 seconds, then thirty-second increments thereafter. Pausing the SceneTree, moving the app to the background or stopping
the SDK flushes the remaining duration when possible. Resuming continues the
same play session. A timer gap above five seconds is discarded rather than counted
as sleep. Desktop focus alone does not suspend counting; Web document visibility
and mobile application pause/resume use the existing application adapter.
Testing-channel launches and dedicated-server processes are excluded.

Each chunk uses a random `play_session_id`, increasing `sequence`, and an
`event_id` of `play_session_id:sequence`. `duration_ms` is a delta, never a
cumulative session total. Retries preserve the original full envelope and
timestamp. Payload fields are `play_session_id`, `sequence`, `duration_ms`,
`runtime_kind` (`client_only`, `match`, `world`), `platform` (`android`, `ios`, `web`,
`macos`, `windows`, `linux`), `measurement` and `reason`.
Published releases with `runtime_kind=client_only` keep `client_only` in both
telemetry families (standalone legacy `local` metadata also normalizes to
`client_only`; older controlled Desktop hosts that explicitly send
`playtime_context.runtime_kind=local` receive `local` echoed for host-side
startup matching while Collector/ClickHouse normalize it to `client_only`).
They do not need a GameSession or multiplayer readiness callback.

Set `platform_sdk/playtime_enabled=false` to disable both duration observations.
This setting does not disable other diagnostics. No duration is sent to Loomix.
The host must not run another timer for the same launch.

## Effective play intervals

On supported public clients, the SDK also measures continuous playing time
after the first playable frame. Standard Room queues, room lobbies, transfers,
network recovery, background and SceneTree pause suspend measurement. A normal
exit queues the final positive duration under the existing shutdown budget, or
(when `cumulative_effective_ms` is enabled) emits one zero-duration
`reason="stopped"` terminal segment (`duration_ms=0`, `start_time==end_time`,
`interactive=false`) with the next `sequence` and the final
`cumulative_effective_ms` when no positive `stopped` span closed that exit (for
example when exiting while paused, waiting, in the background, after a gap
longer than five seconds, or with zero accumulated effective time after the
first playable frame). If a positive `stopped` segment already settled for the
session with no later active span, the SDK does not emit a second
zero-duration `stopped` marker; retries keep the original `sequence` and
`event_id`. Exits before the first playable frame do not emit
`gamewave.effective_playtime(reason="stopped")`.
A queue failure invalidates a draw in progress. The next complete, playable
world draw can establish the first frame without another enqueue. For a
player who was already playing, measurement resumes as soon as the queue and
lobby are gone and gameplay is available again. Each accepted room snapshot can close or
start an interval, even when multiple updates arrive in a single frame.
Crashes, force quit and network loss can leave missing data. Running time
keeps its original meaning.

The SDK tracks session and Match transitions. Keep the [initial play state](#first-playable-frame)
and later game-owned pauses and overlays in one client controller. Recompute
the state when any condition changes. Keep `loading` true until all entry
requirements are met, including during retries.

```gdscript
func sync_play_state(loading: bool, paused: bool, overlay_blocks_input: bool) -> void:
    if loading:
        GameWave.set_play_state(GameWave.PlayState.WAITING)
    elif paused:
        GameWave.set_play_state(GameWave.PlayState.PAUSED)
    elif overlay_blocks_input:
        GameWave.set_play_state(GameWave.PlayState.INPUT_BLOCKED)
    else:
        GameWave.set_play_state(GameWave.PlayState.PLAYING)
```

These calls only inform the observer. A blocking chat, menu or purchase
overlay delays the first frame. After that frame it keeps personal time
running with `interactive=false` while the game runs. An overlay that still
allows gameplay requires no change. Restore the state on scene replacement.

### Host and collector integration

Deploy support for `gamewave.effective_playtime` before enabling the capability.
Include the name on the independent route and any event allowlist. A telemetry
provider can advertise `effective_playtime=true` alongside its entry source in
`get_lifecycle_context()`. External players may declare it on the bound Host
or in the capability launch lifecycle context. Direct unmanaged HTTP builds
can explicitly opt in with `platform_sdk/effective_playtime_enabled=true`.
Keep this off for older collectors. The SDK checks support at observation
and dispatch, including after a provider change. Lifecycle and playtime
measurement must both be available to report the first frame and intervals.
If a duration-only destination gains support before the first playable draw,
that draw can start measurement under the same launch ID. Loading time and
earlier lifecycle events are not replayed.

A Host or telemetry provider may implement synchronous, cached
`is_gameplay_input_enabled() -> bool` and `get_server_time_ms() -> int`.
The first reports whether the game receives input through the container.
The second returns current Unix milliseconds calibrated to the server.
Neither callback should perform I/O. Without the first, the SDK cannot see
a native or browser overlay. Without the second, cross-device comparisons
depend on device clock accuracy.

When a desktop Host forwards input, its outer window can keep system focus.
The SDK checks the Host's application focus and pause state for the first
playable frame and the interaction flag. A Host input getter cannot override
an explicit focus loss or pause. Where the application snapshot is absent,
a bound Host that forwards input may substitute for embedded window focus.
Standalone desktop games still require window focus. A telemetry provider
alone cannot replace the focus check.

Desktop Players may also provide a synchronous, cached
`get_gameplay_input_changes(after_sequence)` alongside the input getter.
The SDK reads up to 32 transitions per sample, starting with cursor zero.
Each entry contains a positive launch-local integer `sequence`, a boolean
`enabled` and a nonnegative integer `age_ms` at read time. A complete pair of
block and restore transitions can split the current unsent interval even
when both arrive in one frame. The SDK labels the blocked part
`interactive=false`. It does not rewrite earlier reports or fill a pause.
When the input provider changes, its first read establishes a new cursor.
A compatible replacement keeps a completed interval awaiting settlement
for the same launch. A change of account or loss of support discards it.
A missing sequence discards the uncertain open interval. Players without
this method keep the snapshot behavior and may miss changes between samples.
Games need no additional calls or permissions.

The SDK consumes all valid transitions but submits at most two ordinary
input segments per frame, keeping the newest that fit the remaining allowance.
If the last change coincides with exit, the last positive segment is the
final report. It keeps its original sequence and timestamps. Input and other
nonperiodic boundaries share the ordinary queue. A retry of an input
segment also counts toward the two-segment limit.
Periodic reports (`interval`) can share a session upload with running time.
Lifecycle, running time and final `stopped` reports go first. If exit
follows a sampling gap longer than five seconds, the known
segment keeps its `gap` reason and ordinary priority. Web can retry admission
of that segment after a busy frame without counting the gap.
On exit the next available upload favors session events over ordinary
segments even after two session batches. If window closure waits for game
departure, new uploads wait until exit reports are queued or closure is
cancelled. An upload already in progress keeps its original deadline. Earlier session events keep
their place, so exit reports may need another batch and may be lost if
shutdown finishes first. Order segments by sequence. Missing sequence numbers
represent unknown time. Never extend a neighboring segment across a gap.

When the Web host commits to leaving the game, the SDK stops automatic
drawing. Frame processing continues for cleanup. Finish any required work
without waiting for another draw. Once game cleanup finishes, a shared
64 KiB direct-upload allowance lets the SDK send final reports immediately, including
during the usual upload interval. The configured burst cap still applies.
If a batch exceeds the remaining allowance, ordinary upload spacing
applies. Queued session/playtime reports, active critical requests, durable
host-handoff batches and retries after temporary session failures share the
original 12-second exit deadline with game cleanup, while best-effort
direct-HTTP background diagnostics are bounded to 2.5 seconds after cleanup. Successful delivery ends the
wait as soon as the queue is empty. A prolonged disconnect, exhausted
retries or a missed deadline can still leave gaps. Telemetry receipts do
not replace save confirmation.

Each event covers one half-open interval [start_time, end_time) in Unix
milliseconds. The first eligible sample anchors the clock once. Subsequent
boundaries use monotonic deltas. The SDK closes a segment approximately every
5 seconds while cumulative observed effective time in the play session is under
30 seconds, every 30 seconds thereafter, on input or instance changes, and
whenever counting stops.
Gaps above five seconds end at the last observed sample. When a Web host
reports a hide and return between two visible samples without exact times,
the SDK checks visibility before submitting each group of intervals, including
a pause or exit between polls. It excludes time after the last confirmed
visible sample and resumes from the new foreground observation. Hosts without a background counter continue to
use direct visibility notifications. The payload contains
`play_session_id`, `sequence`, `start_time`, `end_time`, `duration_ms`,
`interactive`, `clock_basis` (server or device), `reason`, `runtime_kind` and
`platform`. The current session or RoomRun supplies `instance_id` when known.
A positive RoomRun member tag supplies `team`. In a basic FIFO room the tag
represents a queue group and cannot establish faction membership.

### Cumulative effective time

Each effective interval includes `cumulative_effective_ms` by default.
Existing measurement and visibility rules still apply. No game code or
project configuration is required. To emit the legacy format, set
`platform_sdk/cumulative_effective_playtime_enabled=false` in `project.godot`.
The SDK reads the setting once at the start of each play session.

Before publishing this SDK, migrate the ingestion table and view, then
upgrade all collectors and downstream consumers to accept optional
`cumulative_effective_ms` and zero-duration `reason="stopped"` terminal
markers. Verify mixed batches on every destination including
fallback routes. Keep readers compatible with installed clients and delayed
retries even if new builds revert to the legacy format.

`cumulative_effective_ms` sums settled `duration_ms` values through this
sequence after visibility clipping, including noninteractive spans and
spans later dropped. Zero-duration `reason="stopped"` terminal markers always
carry the final `cumulative_effective_ms` (including `0` when the session
reached the first playable frame without accumulating positive effective time),
do not add an `exit_reason` field, and are omitted when
`platform_sdk/cumulative_effective_playtime_enabled=false`.
Waiting and unobserved time stay excluded. A new `play_session_id` starts at
zero, including on restart. Midnight, instance changes and retries do not reset
the total within a session. Ordinary running time is unchanged.

For a session total, isolate environment, subject, game, release and session,
deduplicate events and check totals in sequence order. Use the maximum valid
total, never add it to the increments. For older clients sum distinct interval
durations. A missing tail leaves a lower bound. No report means unknown.
A cumulative value cannot locate missing intervals or allocate them to a day.

### Interval analysis

Deduplicate by `event_id` (`play_session_id:play:sequence`) before summing
personal time. For offline co-play use only overlapping interactive intervals
from distinct real members of the same departure and compatible game instance.
Verify the required side or space from game records. Missing intervals are
unknown. A stage failure before automatic recovery does not settle an attempt.
Keep later matchmaking outcomes separate from the original launch.

## Normal exit on a native capability host

Game code needs no exit callback. The host can coordinate final telemetry
through the existing capability event channel. An ordinary room departure
does not end the SDK launch. A crash or process kill can prevent completion.

1. Advertise `lifecycle.exit_completed` with version `1` and direction
   `sdk_to_host` in the launch's `event_topics`. On this launch only, the
   SDK adds `exit_receipt_version: 1` to `gameplay.entered`. Hosts should
   retain their legacy exit path unless the SDK advertises support.
2. Before retiring the launch, publish a live `lifecycle.state` snapshot
   with `exit_requested: true` and `exit_deadline_ms`. Compute this absolute
   integer in the native bridge using Godot's `Time.get_ticks_msec()` plus
   the time left in the host's existing exit budget. Never pass wall time
   or the device's uptime. A missing or invalid deadline keeps legacy exit.
3. Keep processing frames, event notifications and authenticated uploads.
   Run independent host departure work concurrently. The SDK uses the
   earlier of this deadline and its existing 12-second limit. It can retry
   CPU-refused final lifecycle and duration observations for up to four
   processing turns in the existing eight-record buffer. On mobile, if
   a startup record fills the last slot, the SDK drains for space before
   spending a turn on the waiting exit records. Further admissions can
   refill that slot. A `stopped` effective segment still waiting for
   admission from an earlier game departure joins the receipt check under
   its original ID. All uploads still share the original exit deadline.
   The SDK never delays a successful drain to fill the budget. Ordinary
   queue wakes and explicit flushes cannot start a new batch at or after
   the deadline.
4. The SDK attempts one `lifecycle.exit_completed` notification on the
   same live launch. The host owns final teardown once other required
   departure work is complete. Stop waiting for telemetry on **any**
   receipt or when the host deadline expires, even if no event arrives.
   Ignore callbacks from another launch.

The payload is `{"status":"drained"}`, `{"status":"failed"}` or
`{"status":"timed_out"}`. Only launches that report client lifecycle events
owe a final `stopped` event. Testing launches, invitation hosts without a
playtime context and launches with lifecycle reporting disabled can drain
without generating that event. Losing a previously active route during
exit never waives delivery. A drained result still requires a successful
flush and full receipts for the batches carrying the required final
records with their original event IDs. Accepted and duplicate
counts must cover the entire batch with zero rejections. Invalid counts
cannot confirm delivery. Durable host handoff still counts. This is
a local result, independent of the game cleanup marker. It cannot prove
downstream ingestion. Missing support, a known loss during exit or a
failed flush can produce `failed`. If another exit already owns cleanup,
the SDK declines the overlapping request with `failed` and preserves the
first exit. An expired budget produces `timed_out`. Never recreate an
event from these results.

## Client lifecycle events

The SDK also submits `gamewave.client_lifecycle` through the same independent
collector. The SDK sends these events using the reported play state. Its envelope is
the ordinary telemetry envelope. Every payload includes these seven fields:

```json
{
  "play_session_id": "b520366045f64a51bda7fd285a0bcd82",
  "sequence": 2,
  "action": "entered",
  "runtime_kind": "world",
  "platform": "web",
  "entry_source": "invite",
  "reason": "gameplay_ready"
}
```

On Android and iOS, only `started` and `first_playable_frame` can add an
eighth field, `payload.selected_profile`. It reports the main package the
Host actually mounted for this launch. For example, a request for
`mobile-high` that fell back to `mobile-low` reports
`"selected_profile": "mobile-low"`. The only values are `mobile-low`, `mobile-mid` and
`mobile-high`. Games supply no extra data or calls.

The SDK reads the current Host separately at each milestone. An older Host,
a missing or invalid value, or a stale binding leaves the seven fields
unchanged. A profile may first appear at the playable frame. A retry keeps
the original value or omission. Other actions (including `entered`), Web and
desktop keep the seven-field format.

Deploy a Collector that accepts both formats before enabling updated clients.
Older Collectors reject the extra field. Count each entry attempt once using
the existing attempt and play session identifiers. Treat a missing profile
as unknown, separate from all three tiers. Never infer it from device ratings,
a requested tier or a previous launch.

`event_id` is `play_session_id:life:sequence`, distinct from duration chunk IDs.
The launch ID is shared with playtime; lifecycle has its own increasing sequence.
Retries retain the original event. At most 4096 lifecycle observations are
created per launch and identity. On Web, if a busy frame prevents a lifecycle
event, running-time report or final effective segment from entering the queue,
the SDK can hold up to eight observations in order for four more processing
frames. Only the unsent portion is tried again, with the original event IDs
and times. No new observation or additional game callback is needed.
This short buffer stays in memory. It expires on persistent overload or
a change of account, launch, channel or destination. Records admitted from
this buffer stay bound to the original destination through delivery. A late
reply from an old destination cannot forward them to its replacement.
The collector derives the top-level `subject` from the authenticated credential.

When an older host omits runtime metadata, managed World startup may resolve the
runtime kind after `GameSession.start()` has returned. This does not retire that
session's entry, failure or departure observations. Account/session ownership,
game and release remain fenced from the first eligible callback; the runtime
kind is also fixed after the first gameplay READY. Games add no setup or callback.
If sampling precedes managed initialization, resolving the provisional kind keeps
the launch ID, sequences and accumulated duration. Changing an already definitive
kind, including after READY, still retires the duration scope.
Local READY also samples immediately after fixing gameplay readiness, so a type
change before the next periodic sample cannot reuse a provisional launch.
Local entry still requires foreground execution and is emitted only once.

| Action | Observation |
| --- | --- |
| `started` | First SDK sample with an identity, loaded release and collector route. This excludes failures before SDK startup or identity delivery. |
| `entered` | First GameSession READY for multiplayer; first eligible foreground execution for standalone local games. The reason distinguishes `gameplay_ready` and `client_running`. |
| `first_playable_frame` | First completed draw meeting SDK input conditions, once per play session. Standalone local readiness is an estimate. |
| `entry_failed` | Entry or matching failed before the first playable frame, including after READY. A later retry can still succeed. The reason identifies the stage or cause. |
| `left` | Explicit leave, local session close or application exit request. |
| `kicked` | Explicit `CLIENT_REPLACED` observation, captured before retiring this client. |
| `disconnected` | A gameplay session failed after its first playable frame, without evidence of an explicit kick. |
| `reconnecting` / `reconnected` | Network suspension and subsequent gameplay readiness. |
| `transfer_started` / `transfer_completed` | World/RoomRun transfer suspension and subsequent readiness; separate from network recovery. |
| `background` / `foreground` | Existing application visibility or pause/resume transition. |
| `stopped` | SDK stop; distinct from confirmed platform departure. |

Leaving a game and requesting application exit can both trigger `left`.
The SDK keeps the reason from the first event the local telemetry queue
accepts for that game, even after the batch has been sent. If the queue
refuses it, a later notification can still report the departure. A native
exit waiting at the front of a full queue can recover in the same frame
when space and processing time become available. For example,
if space becomes available while `GameSession.leave()` is pending, closing
the session can record `closed` even when the app stays open. Reconnecting
or transferring within a game keeps the same record. Starting a new game
session or switching accounts allows a new one. A standalone game can
report an exit without a multiplayer session.

Queue acceptance does not confirm delivery. A forced quit or an expired
upload deadline can still lose the final batch. Keep using the normal
leave and exit calls. Games do not need to send their own `left` event.

For public launches with lifecycle reporting enabled, rebuild the game with
the SDK and the [client play-state calls](#first-playable-frame). An SDK
upgrade alone does not edit game-owned entry scripts. The SDK checks for
`GameWave.PlayState.PLAYING` and an active foreground, unpaused main scene
before and after a draw. In the GameWave desktop Player, application focus
comes from the host even when the embedded window lacks keyboard focus.
The running-time counter still uses the existing application pause and
resume events. World and Match also require READY, a local Character
when configured, no transfer and Room permission when enabled
(`reason=ready_input_drawn`). When using `Match.join()`, the handle must also
be in `PLAYING` at both checks. Waiting for the first server snapshot can
therefore add time after `entered`. A standalone local game uses scene readiness
(`reason=local_scene_drawn_estimate`). A game-owned menu, loading overlay,
countdown or cutscene may still prevent interaction. A Web host can also
intercept input outside the game while the embedded game keeps drawing.
The observation does not measure browser presentation or a player's first key or click.

Compare `monotonic_ms` on this action and `started` in the same play session.
Keep `entered` as the original readiness milestone. Missing samples, including
older SDKs and unsupported hosts, have unknown timing. Recovery and transfers
do not restart the measurement.

On Android and iOS, a temporary CPU or queue limit can prevent the SDK
from queuing `started` or `first_playable_frame`. The SDK keeps the original
observations in two dedicated memory slots. The launch goes first. Each
gets four quick retries on separate processing frames, then at most one
attempt every 250 ms while the temporary refusal continues. The SDK
keeps trying until the queue accepts the event, the original attribution
or route becomes invalid, reporting is disabled, or the launch ends.
A draw waiting behind the launch keeps its quick retries and its original
time, sequence and ID. Games need no callbacks or manual retries.

An eligible startup retry goes ahead of deferred duration reports within
the existing CPU budget. Between retries, duration reports can proceed.
A pause cannot accumulate missed retries. Negotiated host exit skips the
250 ms delay and uses only the existing cleanup window.

The SDK schedules `started` and `first_playable_frame` immediately after
each is admitted. Each travels alone through the existing telemetry batch
endpoint, including on retries. When both are pending, the SDK attempts
`started` first. Neither waits for `entered` or blocks the game on delivery.
On a cold launch ordinary automatic uploads, including `entered`, wait
for the normal interval. Neither first attempt waits for byte credit,
ordinary batch spacing or startup observation grace. Each request debits
its full cost, even when the balance is zero or negative. An occupied
upload slot, gameplay pressure or a destination cooldown can still delay
delivery. Retries need enough credit and use normal backoff. Hosts that read these events from telemetry still need
telemetry enabled and the lifecycle route available.

For example, a launch with `started` at 100 ms, `entered` at 115 ms and
`first_playable_frame` at 187 ms took 87 ms from SDK startup observation to
the eligible draw and 72 ms from entry. Neither interval includes time before
the SDK had a reportable launch. Use the same `play_session_id` for all three
samples even if reports arrive out of order. Exclude launches with missing
endpoints when calculating durations.

`entry_source` is `direct`, `invite`, `party` or `unknown`. The Client freezes
invitation/party launch intent before the game starts; entry is counted only when
the SDK observes the appropriate milestone. A received invitation alone is not
gameplay entry. Advanced App hosts can include an allowlisted `entry_source` in
their existing identity options. Standalone HTTP collection uses `unknown`
when the source is missing, including on Web. Hosted Web and native clients
require the host to advertise lifecycle support with a valid `entry_source`.
For compatibility, the initial Web port can use the launch declaration.
A replacement Web port must supply its own valid `entry_source` through
`get_lifecycle_context()` or be the provider bound to the active controlled
host. The declaration only indicates support. The original launch still
determines attribution. Older restricted hosts receive only duration events
from this observer. Switching destinations keeps the launch ID and elapsed time. The SDK checks
support before recording a lifecycle event and again before sending a batch.
A duration-only destination filters pending lifecycle events without losing
the other records in the batch. Compatible destinations keep queued records.
The same rules apply to Web Debug and Release builds. No invitation code or
inviter account is copied.

A server that only closes a socket does not deliver a kick reason. Such a close
cannot be classified as an explicit kick by this client observer. Startup,
readiness, foreground execution and authoritative gameplay remain different facts.

Set `platform_sdk/client_lifecycle_enabled=false` to disable this event family
without disabling duration collection. Explicit event allowlists and independent
route lists must include `gamewave.client_lifecycle` to collect it.

## Match timeout and SDK failures

Keep reporting `WAITING` through initial entry failures and retries.
The collector counts a received, valid
`started` as personal launch success. The first playable draw is an
independent observation. For example, a match can time out after startup
but before the first draw. The SDK keeps `entry_failed` with the timeout
reason and does not invent a frame or a second launch result. A new round
or reconnection in the same launch does not restart measurement.

For Host maintainers, enable `client_runtime_events=true` in the existing
lifecycle metadata only when the independent provider, collector allowlist
and storage all support both events below. The provider must attach the
verified launch context for this attempt when the SDK has no proof. Direct
HTTP requires a signed `entry_context` and explicit
`platform_sdk/client_runtime_events_enabled=true`. Disable this capability
before rolling back a collector. Use the same launch when refreshing credentials.

Once the collector and storage support ordinary attempt IDs, send the App's
ID once in `app_context.play_attempt_id` with the first nonempty App snapshot.
Use 1 to 128 ASCII characters. Start with a letter or digit and use only
letters, digits, underscores, periods, colons and hyphens. Leave the signed
payload unchanged.
The ID links events for analysis and grants no authority. For compatibility,
a valid `entry_context.payload.play_attempt_id` takes precedence. Only a
missing or empty signed ID allows the SDK to use the ordinary ID.

The Host can include `trigger_type` in that same snapshot, for example
`{"app_context":{"play_attempt_id":"tap-123","trigger_type":"manual","start_type":"solo"}}`.
Use `manual` for a deliberate start, `auto_attribution_popup` or
`auto_preview_countdown` for the respective expired countdown, `follow` for
a party follower, and `unknown` for uncertain starts. Keep the party role in
`start_type`. An omitted, invalid or unbound action is ignored. Preview and
cancellation before activation create no attempt. A user retry starts a new
attempt. Lifecycle, running time, effective intervals and their delivery
retries retain the original snapshot. A forwarding Host must also preserve
that snapshot when replaying offline records. Games need no additional calls.

- `common_app_gamestart_status` is a fallback for the last unresolved SDK
  failure at committed exit when `started` never entered the local queue.
  A filtered or refused start permits this fallback. A pending Web or mobile
  start can still enter the queue during host exit. When retries end or
  no retry window exists, the SDK discards the deferred start and attempts the fallback
  before telemetry closes. A forced close can still prevent upload.
  A start still being prepared cannot enter the queue after that fallback.
  Once the queue accepts `started`, the SDK suppresses a conflicting failure
  even if upload confirmation is lost.
  Missing delivery remains unknown. The fallback carries `final=true` and
  the original reason. A confirmed `MATCH_QUEUE_TIMEOUT` yields `timeout`.
  A retry, replacement owner or playable draw clears the cause while the
  launch is open. Starting a session during shutdown cannot clear it.
  A cancelled window close keeps the launch open.
  Ticket disappearance, group cancellation and
  recoverable interruptions alone cannot establish a terminal result.
- `common_app_gameplay_error` carries a post-draw SDK failure with its
  original code, SDK source and play session ID. This includes a later Match
  that fails before it can create a GameSession. Pauses, normal departures
  and successful recovery do not produce errors.
- `common_app_gameload_status` carries the game-load phase terminal outcome
  after `started` has entered the local queue and before `first_playable_frame`
  is observed. Enable `gameload_status=true` in the lifecycle metadata (or
  `platform_sdk/gameload_status_enabled=true` for direct unmanaged HTTP after
  upgrading the collector) only when the independent provider, collector
  allowlist and storage support both `common_app_gameload_status` and the
  optional `platform_loaded_at` field on `first_playable_frame`. On an upgraded
  destination, `first_playable_frame` attaches `platform_loaded_at` (Unix
  milliseconds of `started`) and is stripped automatically if the destination
  downgrades before dispatch; post-`started` pre-frame termination submits one
  final `common_app_gameload_status` (`cancel`, `blocked`, `fail`, `timeout` or
  `other`) with `final=true`, `error_source=sdk`, `play_session_id`, optional
  `platform_loaded_at`, and bounded `load_duration_ms` (`0` to `86,400,000` ms,
  falling back to monotonic elapsed time on backward wall-clock skew and
  omitted when exceeding 24 hours or on `other`). Client ownership replacement
  before the first playable frame settles as `blocked` with
  `fail_reason=CLIENT_REPLACED`.
  [Initialization](../assets/docs/startup.md#declare-actual-playable-content)
  and [required pack](../assets/docs/resource-packs.md#failure-telemetry)
  failures remain provisional until exit. Each retry clears only that
  initialization node or loader and pack ID. The latest unresolved cause
  supplies `fail_reason` and the failure time. A timeout retains its code and
  reports `timeout`. An admission block takes precedence. A first playable
  frame discards all pending causes. No extra exit wait is involved.
- Pre-frame loading heartbeats require `loading_heartbeat=true` in the
  lifecycle metadata (or `platform_sdk/loading_heartbeat_enabled=true` for
  direct unmanaged HTTP after upgrading the collector). Between `started` and
  `first_playable_frame`, the SDK periodically emits `gamewave.effective_playtime`
  with `duration_ms=0`, `start_time==end_time`, `interactive=false`, and
  `reason="loading"` at `platform_sdk/loading_heartbeat_interval_ms` (default
  10000 ms, clamped to 1000–60000 ms) without stamping `cumulative_effective_ms`,
  advancing cumulative playtime or inflating effective-playtime span
  diagnostics. During immediate host exit after a retryable server/transport
  backoff (such as HTTP 503), the SDK caps only its local retry floor to
  1000 ms for critical exit records while preserving auth backoff and any
  explicit server `Retry-After` deadline.

The existing launch envelope accepts ordinary `app_context` dimensions
including app session, device, platform, version, language, network, page,
game, release, project, version ID, attempt, batch, start times and source.
These observations never supply a verified identity or replace the signed
payload. A Host may supply these two parts in either order for the same game,
release, channel and identity. After an account switch, supply both parts for
the new account using its credential. Ordinary fields may arrive before
authentication finishes. They do not authorize a direct HTTP event. Refreshing
the same account preserves its launch and can fill missing ordinary fields.
Changing channels retires pending outcomes and queued runtime
events, even if the Host switches back to public before the next upload.
Each new fact gets a stable event ID retained across delivery retries.
Games do not need to forward telemetry to the Host.

## Delivery limits and statistics

The queue is bounded and memory-only. On all platforms a running-time timer
that runs out of CPU can use the same eight-record retry buffer as Web
lifecycle and exit observations. An effective-time timer refused for lack of
CPU or queue space has one separate slot behind that buffer. Each window
allows up to four more processing frames. The SDK preserves the original
event ID, timestamps and duration. Games should not resubmit these events.
If a departure arrives behind a running timer, it gets its own retry
window. The older timer still expires on schedule. The exit deadline
can end both windows early. Mobile startup retries share the existing host
exit deadline. A forced close, persistent pressure or a change of account,
launch or destination can still prevent delivery.

On native clients, leaving a game or switching to another game session
can close an effective `stopped` segment before the application exits.
If the frame budget runs out or the queue is full, the SDK can retry
that original segment for up to four more processing frames while the
same play session, account and destination remain valid. Shutdown keeps
the remaining attempts and the original deadline. New exit reports keep
their own retry window even when a running heartbeat follows the segment.
Games need no extra report or delay.

A short segment can end when input changes, the game pauses or the player
starts waiting. If the SDK cannot queue it because the frame ran out of CPU
or the queue was full, it can hold up to two such segments for the next
four frames. After fresh work it retries at most one short segment per frame.

With the game client's default [`count_limited_admission_enabled` setting](logging.md),
short segments and periodic effective reports can use a free
ordinary event slot after the time budget runs out. If all ordinary slots
are taken, the SDK can prepare one extra effective segment per frame.
First attempts and retries of periodic and short segments share this
opportunity during play. A game leaving before the app starts shutdown
can also use it for the positive segment it closes. Input changes keep
their ordinary limit. Near queue capacity (four or fewer free places or
at most 4 KiB free), periodic reports keep their usual time limit and
the SDK grants no extra attempt.
This lets a segment enter the queue even if the OS suspends processing
or the window closes before the next frame. This does not extend the
retry windows, use the session reserve or increase queue capacity.

On the immediate, unmetered ordinary
upload path, this mode also lets the first upload of an observed short
segment use ordinary timing. The same applies to first uploads of periodic
running-time and effective-time reports produced by the SDK. These can
share a session batch and still wait behind earlier session work. All
three need byte credit. Retries and final reports keep their existing
scheduling. During native game or window shutdown a fresh short segment
can still use ordinary timing and byte credit after the session batch.
It cannot spend the session exit allowance. The original ID, sequence and
time range stay the same. Reports can arrive out of order. Exit discards any of these
segments still waiting for admission without adding a send or a wait.

The SDK binds timers, short segments and pending mobile startup events to
their context when it creates each observation. With the default static context, the first read
can wait. Changing the session or its labels through `set_context()` retires
the pending report. Repeating the same values during shutdown preserves it.
A changed account, launch, channel or destination also retires the report.

An adapter using `configure_context_provider()` can return a different
session on every call. When the original attempt has time to read it, the
SDK can keep a bounded copy of the session labels and scalar tags. A draw
waiting behind a launch captures its own labels when the frame budget
allows it. A retry uses those values even if the adapter's data has
changed. If no read was possible or the values could not be saved
safely, the SDK drops the deferred event once. It cannot verify the
original session on a later frame.
Use `set_context()` for session changes that the adapter can publish directly.

Retries share the existing CPU and upload budgets. Mobile startup events
and running-time reports can use the session CPU reserve. Periodic
effective-time reports cannot. Exhaustion can still lose a report. Count a final drop once,
even if several preparation attempts ran out of time.
On host exit, a waiting periodic report alone does not delay queued uploads.
After game cleanup it can retry as soon as queue space is available, even
while another destination backs off. The original exit deadline still applies.
If a native shutdown runs out of queue space, the SDK can send already
queued records and retry the unadmitted tail within the same four turns
and deadline. An earlier upload failure still counts as a failure.

Queued periodic reports have 120 seconds of active lifetime by default.
Other reports keep the 30-second default. An explicit `max_event_age_seconds`
applies to both. When the SDK pauses uploads to protect game traffic, the
first playable frame and effective intervals keep their remaining lifetime.
They expire after one hour
from original admission even under continuous pressure. On recovery the
frame keeps its session priority. Delayed ordinary boundaries go ahead of bulk
detail on the next ordinary turn, after health reports. Retries keep the
original event IDs, timestamps and admission times. Upload pacing, capacity
limits and network failure can still delay or discard reports. Games need
no extra calls. Background/shutdown flushing and
the last chunk before an operating-system kill are best effort. A collector
acknowledgement does not prove ClickHouse persistence. This is not offline
history or a guarantee of recording every millisecond.

The publisher analytics endpoint supports `metric: "client_playtime"` after the
collector allowlist, playtime table/MV/read grant and MPS reader are deployed.
It deduplicates report IDs and returns aggregate players, play sessions, duration
and report counts. Time attribution uses the client-reported chunk end.
The same endpoint supports `metric: "client_lifecycle"` with the same owner,
release, source, time-window and budget checks. It returns `summary` and `groups`
by `action` and `entry_source`, each with `players`, `sessions` and `reports`.
Conflicting copies of a lifecycle event are excluded in the selected window.
For a mapped public release, the collector can add a top-level `project_id`
from the MPS-verified launch context. The game never supplies this value.
Retain `game_id` and `release_id` when combining launches across projects.
Existing packages that forward the context can gain attribution independently
of the SDK update needed to observe the first playable frame.
This is an authenticated client observation, not a server-verified kick or admission.
Games must upgrade/re-export with this SDK; installing the client alone does not
add collection to old game packages. Device and hosted acceptance are separate
from SDK source tests.

## Inspect local effective playtime diagnostics

On the client, read the existing monitor when investigating a missing span.
No additional event, identifier or duration field is sent.

```gdscript
var metrics := SessionMetrics.instance()
if metrics != null:
    var monitor := metrics.monitoring() as GameWaveMonitoring
    if monitor != null:
        var spans: Dictionary = monitor.logging_stats().get("effective_playtime", {})
        if spans.has("clock"):
            print(spans.clock, " generated=", spans.generated, " queued=", spans.queued)
```

This optional snapshot is available with the SDK telemetry sink. A disabled
monitor or another sink may have no such key. Query on demand. Each read
examines at most the shared 256 queued entries and the bounded admission FIFO.
The dictionary is detached. Do not forward it as an event.

- `clock` describes the latest observation. `no_scope`, `before_first_frame`,
  `disabled`, `unsupported` and `waiting_for_sample` indicate missing prerequisites.
  Background, pause, waiting, network recovery, transfer and stop can close a
  span. Both `interactive` and `noninteractive` are open clocks. `gap_resets`
  counts discontinuities in the current launch, including a backward sample.
- `generated` counts settled spans after visibility clipping, before the input
  history limit. `input_skipped` counts those removed by that limit.
  `refused_attempts` counts unsuccessful admission calls, including repeated
  attempts for one span. `cpu_refusals` is the subset explicitly attributed
  to the CPU or event budget. `awaiting_admission` is current retry work.
  `retry_expired` records exhausted short-span, periodic and gameplay-stop retry
  windows as well as spans dropped when a retry buffer is full.
  `retired_at_exit` records pending observations retired after the clock closes.
- `admitted` counts effective events committed to the SDK batch queues.
  `queued` and `in_flight` are current counts. `evicted` and `queue_expired`
  count removal for capacity and age. Queued `first_playable_frame` and
  effective-playtime spans deduct both gameplay pauses and OS background
  suspension from queue age up to the one-hour residence cap, and session
  replacement exhausts expendable detail before non-session spans.
  `closed_pending` counts queued or in-flight events still unresolved when
  telemetry closes.
- `send_errors` counts event attempts entering send retry or failure handling.
  `send_failed` counts those released without a further attempt. A lost
  receipt cannot establish whether a remote service received an event.
  `acknowledged` counts spans in validated ordinary batches with only accepts
  or duplicates. `host_persisted` records full acceptance for durable handoff.
  `provider_rejected` requires rejection of the entire batch. `ambiguous`
  includes partial rejection and mixed handoff outcomes. No count proves
  ingestion by the analytics store.

Compare snapshots from the same observer and telemetry service. Counters
other than `gap_resets` accumulate over their owner's lifetime, which can
span launches. Delivery counts include any matching batch event. They are
not a reconciliation ledger. Filters, route or identity changes, and
unfinished operations can also retire work. Process termination can prevent
another local read.
