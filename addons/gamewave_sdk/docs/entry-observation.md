# Optional World entry observations

The platform host can collect a World launch from the user's explicit intent
through the existing SDK readiness boundary. This observation is off unless a
current trusted Web, Desktop, Android or iOS host supplies an enabled, matching context.
Ordinary games keep their existing `GameSession.start()` and `on_ready` handling:
no new ready call, credentials, World Visit handling or game setting is required.

The SDK observes existing `GameSession` connected, authenticated, ready and
failed signals. It reuses the current pre-entry diagnostic ID as a child of the
host's launch attempt. The host owns the final client result and the independent
account-authenticated upload queue. These signals do not enter the SDK's older
monitoring/client-error telemetry batches.

## What readiness means

The SDK reports `world_admitted_initial_state` only after the existing
`GameSession.on_ready` boundary and a matching current managed entry, connection, runtime,
World generation and local member Visit are available. That boundary means the
client is admitted and its authoritative local entity and required initial map
scene exist. It does not promise that every object in the World has replayed or
that game rules have been exercised. Assignment, process startup, transport
connection and platform initialization are earlier milestones.

Missing or mismatched evidence produces a partial observation without a ready
basis. If the existing World snapshot later supplies Visit metadata, the observer
can supplement that ready observation only while the same GameSession remains
ready and its captured connection/runtime generation and account still match.
It only subscribes to existing snapshot events; it does not poll or fetch data.
A leave, account/client-instance change or replaced connection prevents late completion.
Signals use a separate 128-packet deferred queue, so host transport calls never
run inside a synchronous GameSession or snapshot callback. A host or older SDK without the capability continues its original launch
flow. Custom adapters that cannot provide the managed World tuple remain
partial. Match and its GameplayReady protocol are outside this observation.

The observer never starts or changes a timeout, retries a game operation, grants
admission, changes input readiness or saves game state. Only an existing SDK
failure can produce a fixed reason such as `deadline`; missing signals remain
unknown. Closing or replacing an identity retires its observation. Late callbacks
cannot revive a completed observation or be attributed to a replacement account.

The ordinary managed entry needs no optional ConnectPlan. The observer reads
the existing entry owner and freezes its entry instance, peer generation and
connection scope at readiness. Replacing the entry, peer, connection or account
prevents old readiness from using later metadata. An unsupported custom adapter
remains partial; it never becomes ready merely by emitting a ready signal.

The enabled observer can also receive an existing authenticated control socket's
World broadcasts. It keeps only the current player's tuple and revision in a
private observation candidate. The current decoded business snapshot supplies
an initial and continuously checked revision/self lower bound, including before
deferred delivery; it does not update the game's World cache or
send refresh/reconnect requests. An older revision is ignored. A conflicting
same-revision view, invalid current-World frame or replaced source stops that
observation. A newer missing self member or empty Visit removes the previous
candidate, including before deferred ready delivery. Other-player records are
not retained or exported. An unsupported control provider stays partial.

## Host adapter contract

This is an internal platform-host contract, not a game integration API. The host
supplies protocol `gw.entry-observation/v1`, version `1`, enabled `true`, the
frozen launch attempt and client generation, game/client release, channel,
platform (`web`, `desktop`, `android`, or `ios`), host build, attempt kind and
observation deadline (plus optional
`supports_failure_outcome: true` when the host accepts explicit SDK failure
outcomes). The deadline is metadata for observation maturity; it adds no SDK
timer. Credentials and error text must never be included.

A capability host (`gw.capabilities/1`, including Android, iOS, Desktop and
capability Web runtimes) supplies the frozen context under
`app_context.entry_observation` with its real platform name and declares the
event channel topic `entry.observation` (`SDK -> Host`, v1). The SDK delivers
each v1 observation packet through `create_event_channel().notify("entry.observation", packet)`.
Hosts that omit or disable `app_context.entry_observation`, or supply an
invalid capability context, receive no observation notifications and never fall
back to legacy native or Web bridge adapters.

A fixed Web host exposes the optional `entry.observation.context` and
`entry.observation.signal` operations through `GameWaveBridge.call_json`.
The SDK uses neither JavaScript evaluation nor a raw window message listener.
An older fixed runtime returning unavailable is a no-op. The host must freeze
observation context before engine startup; a successfully accepted host-session
revision can also supply the optional `entry_observation` value.

Desktop protocol 1 supplies `initialize.context.entry_observation`. The SDK sends
`{type: "entry_observation_signal", version: 1, payload: <signal>}` through the
existing private host channel. The controlled protocol 2 host never uses generic `send()`. A compatible host
may explicitly provide `GAMEWAVE_ENTRY_OBSERVATION_CONTEXT` and
`GAMEWAVE_ENTRY_OBSERVATION_PATH` for an already-created private scratch file.
The SDK queues JSONL `{pid, payload}` records and writes them on a deferred call:
4096 bytes per line, 128 events and 65536 total bytes. Missing context, unavailable
files, length changes, write errors or overflow stop this observation only. The
host independently validates process/root/generation, file inode and mode. No
new filesystem grant, process-control message or game retry is added. Without
this explicit side channel, controlled native stays host-only partial.
A compatible protocol 1 native adapter can alternatively
supply `{type: "entry_observation_context", version: 1, payload: <context>}`.
The native host must handle these optional frames independently: an unsupported
observation frame cannot become a game protocol failure. Hosts that provide no
context receive no observation frames.

Every signal contains only protocol/version/operation, launch attempt, client
generation, sequence, fixed stage/reason, and optional SDK/request/connection
IDs. Complete evidence contains session, concrete World shard, Visit, runtime,
epoch and server release. No account ID, ticket, token, endpoint, arbitrary URL
or original error message is exported. The host validates frame/process
ownership and generation; MPS separately verifies authoritative associations.

## Rollout and validation

Receivers and fixed host adapters must support the new family before enabling a
producer. The separate collector batch, compatible MPS authority association and
trusted release capability are required for complete analytics. Installing this
SDK alone does not enable collection or make old releases fully observed.

The local observation fixture checks default-off behavior, complete/partial
current evidence, account and connection-generation fencing, once-only ready,
existing timeout classification and the native frame shape. Existing session
readiness tests cover the underlying readiness owner. Formal projections model
only observation ownership and cannot prove a browser, hosted admission, log
delivery or gameplay. A controlled real browser, shipped Desktop process and
Android/iOS device hosts still require separate acceptance (alongside collector
and MPS platform support) before enabling collection.

## Older diagnostic upload receipts

### Passive SDK phase timings

The separate `sdk_entry_phase` diagnostics retain their existing bounded,
best-effort queue. When available, spans capture the existing `launch_id` and
`play_attempt_id` from the telemetry service's current launch attribution.
Missing identifiers remain absent; a process-local diagnostic trace does not
replace a Host launch ID. Proof, credentials and arbitrary launch payloads are
excluded from phase records. Before deferred sink handoff, the identity and
channel generations and both identifiers must still match, including absent
identifiers. These internal generations are never uploaded. Retired records keep
their original source-log identity and are not normalized under a replacement
launch or account.

`client_sync_prepare` keeps its existing boundary: it ends when
`MoveSync.start()` returns acceptance or refusal. The additional
`client_sync_startup` span continues through `runtime_accepted`,
`runtime_mount_started`, `runtime_mounted`, `runtime_start_started`,
`runtime_started`, `local_character_spawned` when applicable, `sdk_ready` and
`first_playable_frame`. It completes successfully only from the existing
current-owner, input-eligible post-draw observer. While that observer is
registered, input blocking and waiting keep the span open. If no observer is
registered at READY (for example, with `platform_sdk/client_lifecycle_enabled`
disabled), the span ends as `frame_unavailable` once initialization succeeds
and READY is known. The first-frame time stays absent. This outcome is excluded
from successful draw latency and cancellation counts. No extra Character
requirement is added.

A cancelled or destroyed pending runtime completes the startup span as cancelled;
a deferred startup error completes as failed. Terminal records are emitted once,
and old runtime cleanup cannot complete a replacement's span. Already-started
runtimes report `already_started`. A pending join marks `runtime_reused` and
shares the actual bootstrap result, including `runtime_mount_failed` or
`runtime_start_failed`. A retry before the first draw gets its own startup
span. Once that draw has been observed for the current play scope, reconnects
and map transfers measure preparation only. This observation adds no
second first-frame signal, input gate, network call or deadline. Disabled
telemetry preserves the same startup and cancellation behavior.

Phase production uses `monotonic_us` and `wall_time_unix_ms`. Deferred handoff
to the SDK telemetry sink additionally records `telemetry_enqueue_monotonic_us`
and `telemetry_enqueue_wall_time_unix_ms`. These latter values are SDK enqueue
times, not native Host receipt, HTTP delivery or business input-readiness times.
Correlate configuration, ticket, socket and admission spans with the existing
READY and first-playable lifecycle observations. The first playable frame remains
a drawn SDK/input estimate; game overlays and actual business interaction need
their own observation. No new game call, deadline, peer-install delay or native
Host operation is introduced.

### Local queue receipts

The older `sdk_entry_phase` path may log `diagnostic_upload_unavailable` with
`reason=telemetry_rejected`. For SDK-owned sinks it now also records
`submission_stage=enqueue` and a fixed `submission_reason`: `provider_unavailable`,
`sink_closed`, `event_filtered`, `event_not_enqueued` or `sink_rejected`. These
are local queue results, not HTTP status or server rejection. They contain no
credential, raw provider error or event body. Legacy Boolean sinks retain their
existing calls and use `sink_rejected` when they return false.

Player 2's controlled identity does not configure the older HTTP telemetry
provider; `provider_unavailable` identifies that unsupported path before any
network request. The host-owned World entry observation channel above is
independent. Do not pass host credentials to the Player or enable an arbitrary
HTTP fallback. A successful local enqueue also does not prove server acceptance
or visibility in a developer log query. Ordinary game integration is unchanged.
