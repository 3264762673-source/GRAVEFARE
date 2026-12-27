# Client running time

The SDK automatically reports `gamewave.playtime` to the independent telemetry
collector on authenticated client launches. Games using the usual session
integration add no timer, heartbeat or report call. Single-player clients do not
need a multiplayer room, World or Session for this observation.

The measurement is `client_running`: foreground client execution, including
in-game menus, without input/AFK detection or proof of authoritative gameplay.
It is independent of World online-duration accounting.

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

The standard client caller is unchanged. For example, on a client entry root
with its synchronized `player_scene` assigned in the Inspector:

```gdscript
extends Node

@export var player_scene: PackedScene
var session: GameSession

func _ready() -> void:
    if player_scene == null:
        push_error("Assign the synchronized player scene")
        return
    session = GameSession.start(self, {"player_scene": player_scene})
    if session == null:
        push_error(GameSession.last_start_error())
        return
    session.on_ready.connect(func(_context: GameSessionContext) -> void:
        print("Ready; gameplay can begin"))
    session.on_failed.connect(func(result: SessionResult) -> void:
        push_error(result.code + ": " + result.message()))
```

Startup continues asynchronously; `start` returns the session immediately.
See [session integration](session.md) for the complete client/server caller and
departure handling.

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

The SDK samples once per second and submits approximately thirty-second duration
increments. Pausing the SceneTree, moving the app to the background or stopping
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
exit queues the final positive duration under the existing shutdown budget.
A queue failure invalidates a draw in progress. The next complete, playable
world draw can establish the first frame without another enqueue. For a
player who was already playing, measurement resumes as soon as the queue and
lobby are gone and gameplay is available again. Each accepted room snapshot can close or
start an interval, even when multiple updates arrive in a single frame.
Crashes, force quit and network loss can leave missing data. Running time
keeps its original meaning.

GameSession and Match handle the normal path automatically. For custom UI,
call the following from the client controller when its state changes. Set
the initial state before the first draw and restore it when the UI closes.
The game supplies its actual state instead of running timers or reporting events.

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
nonperiodic boundaries can be delayed or dropped when the queue is busy.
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
boundaries use monotonic deltas. The SDK closes a segment approximately
every 30 seconds, on input or instance changes, and whenever counting stops.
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

Deduplicate by `event_id` (`play_session_id:play:sequence`) before summing
personal time. For offline co-play use only overlapping interactive intervals
from distinct real members of the same departure and compatible game instance.
Verify the required side or space from game records. Missing intervals are
unknown. A stage failure before automatic recovery does not settle an attempt.
Keep later matchmaking outcomes separate from the original launch.

## Client lifecycle events

The SDK also submits `gamewave.client_lifecycle` through the same independent
collector. No game-side callbacks or report calls are required. Its envelope is
the ordinary telemetry envelope. The payload has exactly seven fields:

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
refuses it, a later notification can still report the departure. For example,
if space becomes available while `GameSession.leave()` is pending, closing
the session can record `closed` even when the app stays open. Reconnecting
or transferring within a game keeps the same record. Starting a new game
session or switching accounts allows a new one. A standalone game can
report an exit without a multiplayer session.

Queue acceptance does not confirm delivery. A forced quit or an expired
upload deadline can still lose the final batch. Keep using the normal
leave and exit calls. Games do not need to send their own `left` event.

For a public launch with lifecycle reporting enabled, existing games need
only a package rebuilt with the updated SDK. Existing GameSession startup and
client-only host setup stay unchanged. No input, game callback or explicit
report is required. The SDK checks an active foreground, unpaused main scene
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

Games keep the same GameSession and Match integration. Continue to use the
play-state calls above for custom waiting and pause screens. The collector counts a received, valid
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

- `common_app_gamestart_status` is a fallback for the last unresolved SDK
  failure at committed exit when `started` never entered the local queue.
  A filtered or refused start permits this fallback. A pending Web admission
  can still complete during host exit. When retries end or no retry window
  exists, the SDK discards the deferred start and attempts the fallback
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

The queue is bounded and memory-only. On all platforms the SDK can hold one
periodic report refused for lack of CPU or queue space. It retries admission
on up to four new frames with the original ID and endpoints, behind deferred
Web lifecycle work. A changed account, launch, channel or destination retires
the pending report. No extra gameplay CPU or upload credit is allocated.
On host exit, a waiting periodic report alone does not delay queued uploads.
After game cleanup it can retry as soon as queue space is available, even
while another destination backs off. The original exit deadline still applies.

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
