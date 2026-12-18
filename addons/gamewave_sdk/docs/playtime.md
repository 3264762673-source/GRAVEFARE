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
    "runtime_kind": "local",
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
`runtime_kind` (`local`, `match`, `world`), `platform` (`android`, `ios`, `web`,
`macos`, `windows`, `linux`), `measurement` and `reason`.
Published releases with `runtime_kind=client_only` use `local` in both telemetry
families. They do not need a GameSession or multiplayer readiness callback.

Set `platform_sdk/playtime_enabled=false` to disable this observation.
This setting does not disable other diagnostics. No duration is sent to Loomix.
The host must not run another timer for the same launch.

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
created per launch/identity scope, and the ordinary bounded upload budget applies.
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
| `entry_failed` | Gameplay entry failed before initial READY; reason contains a bounded technical code. |
| `left` | Explicit leave, local session close or application exit request. |
| `kicked` | Explicit `CLIENT_REPLACED` observation, captured before retiring this client. |
| `disconnected` | A gameplay session failed after entering, without evidence of an explicit kick. |
| `reconnecting` / `reconnected` | Network suspension and subsequent gameplay readiness. |
| `transfer_started` / `transfer_completed` | World/RoomRun transfer suspension and subsequent readiness; separate from network recovery. |
| `background` / `foreground` | Existing application visibility or pause/resume transition. |
| `stopped` | SDK stop; distinct from confirmed platform departure. |

For a public launch with lifecycle reporting enabled, existing games need
only a package rebuilt with the updated SDK. Existing GameSession startup and
client-only host setup stay unchanged. No input, game callback or explicit
report is required. The SDK checks an active foreground, unpaused main scene
before and after a draw. World and Match also require READY, a local Character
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
do not restart the measurement. This action joins queued lifecycle and playtime
events under the existing upload budget. It neither forces a flush nor waits for
another event. A lone observation may still be sent by the normal scheduler.
Upgrade all collectors before distributing updated games. An older collector
rejects the entire batch if it sees an unknown lifecycle action.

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

## Delivery limits and statistics

The queue is bounded and memory-only. Upload pacing, gameplay suspension and
network failure can delay or discard reports. Background/shutdown flushing and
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
