# SDK log levels

SDK logs help diagnose local clients, Web clients and hosted servers. They are
separate from monitoring collection, telemetry delivery and owner analytics.

Native runtime HTTP consumes a fully framed response before retiring a connection
whose peer requests `Connection: close`. Completed HTTP rejections retain their
status; an incomplete body remains a transport failure. This does not retry a
request, extend its deadline or establish that a World transfer completed.

On native World servers, `connection_reused=true` can appear with a positive
`connect_attempts` and `connect_ms`. A new connection was still opening when
another request released a usable connection to the same server. Check
`request_dispatched` to see whether the SDK queued the request. The pending
connection can finish opening for later use. If a later request takes over
that handshake and it expires, `connect_attempts=2` counts the inherited
handshake and its replacement. The transport never replays a dispatched
request or extends its deadline.

HTTP protocol responses with invalid JSON or a non-object JSON body return a
typed `INVALID_RESPONSE` failure with the received HTTP status. HTML, plain-text
and empty error responses do not emit additional engine JSON parser errors.
Invalid UTF-8 and raw NUL bytes are rejected before string conversion, avoiding
Unicode decoding errors and replacement characters masquerading as JSON data.
Valid JSON service errors retain their error codes, trace IDs and details.

The default level is **INFO**: important lifecycle summaries, warnings and errors
are printed; detailed entry and map-transfer steps are quiet.

## Choose verbosity in the game's project

Edit the game's `project.godot` on both client and server builds:

```ini
[gamewave_sdk]
log_level="info"
log_modules={"entry": "debug", "map_transfer": "debug"}
```

If the section already exists, add only the settings. A component entry replaces
the global threshold for that component; omit `log_modules` to use the global
level everywhere. Values are case-insensitive strings. Invalid values emit one
warning per setting and fall back to INFO; an invalid module dictionary is
ignored. Project-setting changes are read on subsequent log calls. Editing a
source project's file does not change an already exported or hosted build.

| Level | Included output |
| --- | --- |
| `error` | Terminal failures and invalid SDK use |
| `warn` | ERROR plus recoverable failures, timeouts and degraded operation |
| `info` | WARN plus session ready/leave/close, server readiness and completed transfers |
| `debug` | INFO plus entry milestones, admission, RTC and map-transfer handshake stages |
| `trace` | DEBUG plus detailed HTTP observations and the automatic monitoring stdout mirror |
| `off` | No ordinary SDK output for this threshold; explicit component overrides still apply |

Components include `session`, `server`, `world`, `rooms`, `sync`, `transport`,
`admission`, `entry`, `map_transfer`, `http`, `monitoring`, `assets`,
`preferences`, `character`, `platform` and `net_impairment`.

Warnings and errors retain Godot's debugger behavior. Text lines carry
`[LEVEL] [gamewave/component]`; structured JSON records carry `level` and
`component` without replacing their event name or correlation IDs. `log_level`
also preserves the SDK severity if a Runtime Host flattens the event into an
envelope with its own `level`. A failed map mount is WARN, a terminal entity-entry
failure is ERROR, and stale/duplicate handshake observations stay DEBUG.
Completed entry spans with an HTTP error status or a failure reason (including
timeouts, startup failures, connection refusal and failed response decoding) are
WARN even when no HTTP response exists. Successful, cancelled, replaced and
retired spans without an error status remain DEBUG.

An initial authentication restart after a locally observed processing gap emits
one WARN HTTP record with `phase=initial_auth_retry`, `attempt=2`,
`reason=local_processing_gap` and `processing_gap_ms`. The value measures a wait
between watchdog frame checks; it does not identify CPU work, browser visibility
or server latency. A local deadline status of 504 does not prove that the server
returned HTTP 504. Use the opt-in HTTP diagnostics and a correlated browser
request ID to distinguish transport progress from SDK callback consumption.

This policy covers first-party SDK runtime logs. Game scripts, Godot engine
messages, editor/packaging command output and bundled third-party logs retain
their own controls. Netfox already has levels configured with
`netfox/logging/log_level` and its per-module settings.

Server monitoring snapshots emit bounded summaries by default, capped at 7 KiB
per line. Automatic servers persist only these summaries through Runtime Host.
Set `gamewave_sdk/monitoring_stdout_full=true` in a
diagnostic build to print a complete sanitized report (at most 1 MiB) and compress larger-than-line reports before using
`gamewave.monitoring_snapshot_part` records; see the
[lag diagnostics guide](lag-diagnostics.md)
for the framing fields, reassembly tool and explicit omission behavior. Ordinary
SDK logs keep their existing one-record format.

## Shader warmup

Each client call to `prepare_shaders()`, `run()` or `coordinate_entry()` emits
`shader_warmup_start` and `shader_warmup_end` at INFO in the `assets` component.
Keep the existing [warmup caller](../assets/docs/shader-warmup.md). Match the two
records by `request_id`, even when multiple requests share a scope. Use only
short, non-sensitive identifiers for `scope` and `plan_id`. Labels containing
unsupported characters or exceeding 180 characters are logged as empty strings.

Check `api`, `backend` and `mode` on the start record. The end includes `ok`,
`cancelled`, `timed_out`, `total_items`, `warmed_items` and `elapsed_ms` from
request to settlement. This duration includes time spent cancelling earlier
work, including synchronous completion callbacks. A headless run or
cache hit can succeed without compiling any shaders. For `prepare_shaders()`,
check `skipped_warmed` and `used_host_plan`. Legacy entry calls finish at the
foreground handoff. Check `deferred_total` and `background_pending` for work
that can continue after entry.

For `prepare_shaders()`, the separate `GAMEWAVE_SHADER_WARMUP` summary
and the `shader_warmup` records in monitoring snapshots carry the scan,
compile and drain timings. They describe the same request. Count only
`shader_warmup_end` when counting completions. URL and query-string scopes
are omitted from the summary as well.

Local output follows the SDK log level and repeats the labels on both lines.
Client telemetry independently submits the same two event names through the
existing queue, with the labels on the start and the outcome on the end. Delivery
depends on authentication, attribution, filters and queue capacity. A client
or identity change can discard pending events and late stage summaries.
Local logging continues through settlement. Warmup does not wait for upload
or retry a dropped event.

## Connection and visibility diagnostics

`gamewave.webrtc_health` and `gamewave.sync_health` are optional, bounded INFO
records. Collection is **off by default**. When enabled, it continues throughout
a session, including periods with no received snapshots.
Clients use the existing telemetry sink when available; dedicated servers write
stdout for their Runtime Host log collector. Entry-span record limits do not
stop these lifetime observations. No game callback or additional heartbeat is
required. To opt in for a test build, edit the game's `project.godot` before
exporting the client and server:

```ini
[gamewave_sdk]
connection_diagnostics=true
```

Omit this setting or set it to `false` for ordinary builds. The setting is read
when each transport or synchronization lifetime starts; changing a file does not
toggle an already running observer. Ordinary log levels control stdout independently of telemetry;
existing telemetry allow-lists, queue limits and upload policy still apply.
Both batch upload routes also cap the serialized request body at 1 MiB, including
the JSON wrapper, while preserving event order and the existing count limit.
Queued events continue in later batches. An individual event already over this
body limit is isolated so its rejection does not discard neighbouring events;
this does not make an oversized event acceptable to the receiver.
An older exported game must be rebuilt with the matching SDK to gain these logs.

For a locally deployed native/server PCK, Godot's standard
[`override.cfg`](https://docs.godotengine.org/en/stable/classes/class_projectsettings.html)
can enable the same setting without modifying the SDK or rebuilding the PCK.
When launching with `godot --headless --main-pack /srv/test/server.pck`, place
`override.cfg` beside that PCK, at `/srv/test/override.cfg`, with the same
`[gamewave_sdk]` section above, then restart that test process. Merge the setting
into an existing override file rather than replacing unrelated overrides. This
requires an engine/project that permits project-settings overrides. Setting it
to `false`, or removing only this setting when the packed project omits it,
restores the disabled behavior on the next start. A file on a developer's machine
does not configure a remote container; the test deployment must carry or mount it
at the PCK's actual directory. This server override does not enable browser
clients; rebuild those with the explicit project setting to collect both ends.

The 10-second report interval does not mean collection only runs every 10 seconds:
enabled Snapshot observers update counters at send/receive/application boundaries,
and browser `getStats()` requests are limited to one per five seconds per observed
connection, with at most one request in flight. Disabled observers skip browser
probe installation, statistics requests, entity inventories and lifetime output;
instrumented call sites still have call/argument overhead. No on/off performance
budget is implied by these bounds. Existing monitoring and entry diagnostics have
their own settings.

| Event | Observations and interpretation |
| --- | --- |
| `gamewave.webrtc_health` | Every 10 seconds, plus retirement: transport/peer incarnations, connection and channel state, queue depths, configured ICE policy and whether TURN was configured. Browser samples include ICE state, a bounded state-event history and asynchronous `getStats()` results. |
| `gamewave.sync_health` | Every 10 seconds, plus stop (when `connection_diagnostics=true`): Snapshot submissions per recipient, included entity IDs, decoded-frame accept/reject counts, last ticks, generation/view rejection and application counts, plus a bounded add/remove history and registered-entity inventory. Before a terminal client `SYNC_LIFECYCLE_TIMEOUT`, the SDK also emits a single WARN `gamewave.sync_health` record (`event_type=sync_lifecycle_timeout`, retaining `level=WARN`/`log_level=WARN` in both local logs and client telemetry) carrying non-PII cause classification (`assembly_incomplete`, `manifest_missing`, `entity_not_spawned`, `baseline_missing`, `period_mismatch`), revision/tick frontier, UDP/reliable recovery flags, up to 8 unresolved entity summaries, bounded client state rejection counts and all 5 configured delivery stream counters (including `sdk.installation` send/ack/expire and `sdk.reliable` `confirmed_sequence`). |

Browser selected-pair evidence follows the transport's `selectedCandidatePairId`;
the record keeps candidate **types** and protocols, not IP addresses, candidate
strings, TURN URLs or credentials. A configured TURN server or a gathered relay
candidate alone does not prove relay use. Browser DataChannel counters include
engine RPC traffic; unsupported statistics are explicitly unavailable. Native
Godot's public connection API has no candidate-pair or lifetime traffic counters;
its channel queue depths must not be interpreted as received packet totals.
Controlled browser exports using the host JavaScript bridge are not instrumented by this
observer and are explicitly unsupported; it does not bypass that bridge with
arbitrary evaluation or claim to have checked every bridge capability.

Browser stats are cached asynchronous observations: compare their sample time,
revision and age, not just the report time. Browser performance time and Godot
monotonic time are separate clocks. A retired connection's pending promise cannot
update its replacement, and retiring an observer does not close the connection.
The browser constructor hook is limited to synchronous SDK initialization and
is restored when its last observer retires.
In the validated Godot 4.7.2 Web engine, `WebRTCPeerConnection.initialize()`
destroys the previous JS handle and constructs a new JS peer. The transport's
capture scope surrounds that call after the Godot object is created, so it records
the configured connection carrying the game's DataChannels. The actual SDK
transport browser regression covers concurrent transports, initialization failure,
peer ID reuse and late statistics, separately from the direct probe fixture.

Snapshot `rpc_error=OK` means local submission, not remote delivery. Compare
outbound and inbound entity IDs/ticks, then application outcomes. Diagnostics keep
at most 64 peers/entities, 16 entity lifecycle events and 16 browser state changes;
omitted counts are explicit.
The counters are lifetime totals until their peer/entity observation retires.
`last_snapshot_pong_ms` advances only on an accepted Snapshot-protocol pong; it
does not establish freshness of netfox's separate cached RTT value.

The entity inventory describes SDK-registered nodes. Visibility flags and a 3D
camera's point-frustum test do not prove a mesh was drawn, account for every child
mesh, or diagnose custom game filtering, shaders and occlusion. Typed Character
packets have their own protocol; the Snapshot boundary counters do not claim to
measure that protocol. Correlate map/runtime, peer and incarnation in both ends
and retain a healthy peer as a control before assigning a cause.

## Local run-state files

Each process lifetime writes its own diagnostic snapshot under
`user://platform_sdk/runs/<pid>-<random-token>.json`. After the first successful
write, INFO output includes `[gamewave/platform] Run state file: <absolute path>`.
Subsequent stage changes update that file without repeating the path log. The
token prevents collisions after PID reuse and on Web, where the PID is zero.

Snapshots are staged before publication. On Windows, Godot deletes an existing
rename target before moving the replacement, so the SDK first preserves a
complete `.bak` snapshot and logs that recovery path as well. If the primary is
missing or malformed, the reader falls back to `.bak`; a failed backup commit
leaves the primary untouched. This is recoverable publication, not an atomic
Windows overwrite or a power-loss durability guarantee. Other platforms retain
temporary-file rename. Unreadable or malformed snapshots without a usable
backup are ignored. Files are retained for manual diagnosis, not player save data or a
Runtime Host handshake. A new process does not read other processes' files or
the old shared `platform_sdk/run_state.json`. Their exit status is unknown, so
they do not set `previous_run_unclean` or emit `previous_run_detected` in the new
process. Same-process SDK restarts retain their existing shutdown diagnostics.
No game-side setup is required. Old diagnostic files can be removed after the
corresponding processes have stopped; automatic retention is not added here.

## Monitoring and HTTP compatibility switches

`gamewave_sdk/monitoring_stdout=true` still explicitly enables monitoring
JSONL, even at INFO. A `stdout_enabled` option on direct
`SessionMetrics.ensure()` callers takes precedence over that setting. When
neither is set, the automatic session mirror follows TRACE for `monitoring`.
The resolved mirror policy is captured when the session starts. The standalone
monitoring module keeps its existing `stdout_enabled=true` default.

The existing `platform_sdk/http_diagnostics=true`,
`GAMEWAVE_HTTP_DIAGNOSTICS=1` and TRACE for `http` explicitly enable their
stream. The legacy page-local JavaScript override is no longer read. These explicit diagnostic mirrors bypass a
non-OFF threshold; `off` for their component suppresses their output too.

None of these output filters disable sampling, event budgets, local snapshot
APIs, signals, telemetry upload or failure handling. Server
`gamewave.custom_metric_v1` records and [business events](custom-metrics.md#record-an-individual-business-event)
remain enabled even at OFF.

While the business event writer is active, automatic server snapshots share
its background output. Only the latest waiting report is kept, so a final
report can replace a periodic one during a stall. The snapshot signal and
telemetry sink still receive the original reports.

Controlled Web engines do not expose arbitrary JavaScript evaluation. Optional
lobby socket browser observations are marked unavailable there; Godot frame,
poll and connection milestones continue. Missing browser observations never
reject or delay the underlying connection. No game-side option is required.

## Game delivery credit observations

Automatic monitoring reports include `payload.delivery_credit` for the game's
WINDOW_ACK delivery window on WebRTC or ENet. `inflight_bytes` is the sum of
observed per-peer credit: successfully submitted framed fragment bytes whose
credit has not yet been released by an ACK or expiry. Repeated transmissions do
not reserve that credit again. This is a current window gauge, not native
socket buffered bytes, physical packet loss or HTTP telemetry occupancy.

`delivery_credit.peers` contains one detached `{peer, inflight_bytes}` row per
observed peer, capped at 64 peers. Peer credit is shared across channels and is
never copied into `delivery_channels`. Use the summary once, or sum the peer
rows once; do not sum the summary with its rows. `measured_peers` counts known
gauges, `unavailable_peers` counts included peers without a measurement, and
`omitted_peers` includes both source omissions and the projection's peer cap.
The total covers only measured peers. No measurements means `null`; a measured
empty window is zero. Disconnected/reused peer IDs cannot retain retired credit.

Compacted uploads retain the total and all three coverage counts. They omit the
peer rows and add `omitted_peer_details` so the loss of detail is explicit.
Local snapshots use the same projection. Reading or reporting does not release
credit, send probes or change delivery scheduling. Existing GameSession callers
need no additional setup; games receive the fields after upgrading the SDK and
rebuilding their client/server packages.

## Gameplay-first telemetry delivery

After upgrading the SDK and rebuilding, games still call `await session.start()`.
The client schedules fresh ordinary events as soon as the destination, frame
budget and shared upload slot allow. A single event can go on its own. Events
already waiting for the same destination and identity can travel together.
The SDK adds no delay to fill a batch. Games need no timer, queue or retry loop.

During normal play these first attempts have no fixed gap, soft batch target
or sustained byte charge. Startup, lifecycle, playtime, health, retries,
congestion and host exit retain their own rules. Upload is best effort.
Faster scheduling can increase request count, traffic and battery use.
Servers continue writing structured stdout. Gameplay packets and session
authentication requests are unchanged.

The SDK-owned HTTP telemetry destinations share one upload slot and the following
application-level defaults. Metered attempts spend the same credit even on
failure or retry. Routing to another host cannot double the budget. SDK HTTP
telemetry requests zero redirects on its byte transport; native HTTP regressions
verify that redirected bodies are not replayed outside that credit. Browser
engine enforcement needs separate validation. Custom byte adapters retain their
own network contract, and counters describe SDK-initiated attempts.

| Bound | Default |
| --- | --- |
| Minimum gap between fresh ordinary attempts on a healthy link | None |
| Maximum events per batch | 50 |
| Maximum queued plus in-flight events | 256 |
| Sustained credit for metered attempts | 4 KiB/second |
| Initial credit for metered attempts | 4 KiB |
| Maximum saved credit | 1 MiB + 1 KiB request allowance |
| Preferred lifecycle/playtime batch body | 4 KiB, under the same credit and hard cap |
| Maximum batch JSON body, including envelope/UTF-8 | 1 MiB |
| Maximum normalized single-event payload (collector encoding) | 32 KiB |
| Estimated request allowance charged per attempt | 1 KiB |
| Pending envelope bytes, including in-flight events | 1 MiB |
| Event lifetime from original admission | 120 seconds for periodic effective playtime, 30 seconds otherwise, subject to gameplay suspension |

These numbers account for the JSON body plus an estimated request allowance,
not measured socket/TLS bytes or an operating-system bandwidth reservation.
Metered attempts must wait for sufficient credit, except for the two startup
observations described below. If the ordinary soft target is restored, routine
batches start at 1 KiB. After a successful response within 200 ms with no
rejections, the same destination may group up to 8 KiB for its next ordinary
upload within 15 seconds. Attempts consume this opportunity. Provider changes
clear it. An HTTP receipt applies only to the resolved host and path of that
request. Changing the provider URL, shared client address or endpoint cannot
carry the receipt over to a different destination. During observed gameplay, expansion also needs a fresh quiet sample
(within two seconds, positive RTT below 150 ms, measured loss below 2%, measured
outgoing traffic below 256 B/s, a measured empty queue and no known probe or simulation pressure).
Congestion, health reports and retries retain small grouping. A larger first
event can still travel alone after its full cost becomes available. Advanced
telemetry configuration can set `target_batch_bytes` to 1024..8192 for backlog,
subject to the hard body cap. An HTTP receipt does not guarantee that uplink bandwidth
will remain available. A large event may expire before sufficient credit accumulates.
HTTP retries spend credit. Every HTTP attempt includes the 1 KiB allowance in
the estimated traffic counters.
A browser/native HTTP request still shares the user's uplink with gameplay.
The SDK cannot guarantee zero impact on an arbitrarily slow or congested link.

### Optional delivery policy

The platform enables the options below except staged encoding when it assembles
the game client. Background work also requires platform support. Servers and
independently constructed services start with the options off. Advanced hosts can
change each Boolean through `Platform.telemetry.configure()` after assembly.
For example, `Platform.telemetry.configure({"immediate_upload_enabled": false})`
restores the ordinary five-second gap. Apply any overrides again if the host
rebuilds the service.

| Option | Effect when enabled |
| --- | --- |
| `immediate_upload_enabled` | Schedule fresh ordinary detail as soon as the shared slot and destination are available. Remove the five-second gap between these attempts. |
| `unbounded_batch_target_enabled` | Pack compatible ready detail up to the configured byte and event limits. The SDK does not wait to fill a batch. The default hard limits remain 50 events and 1 MiB. |
| `unmetered_upload_enabled` | Fresh ordinary detail need not wait for upload credit and creates no credit debt. The SDK still counts estimated traffic. |
| `background_encoding_enabled` | On supported clients, a low-priority worker encodes eligible events and assembles UTF-8 request bodies for the built-in HTTP provider. The main thread owns admission, scheduling and delivery. |
| `background_upload_enabled` | On supported native clients, move direct HTTP I/O and JSON response parsing to the low-priority worker. The SDK can reuse a connection to the same origin. |
| `deferred_admission_enabled` | Keep eligible small observations when preparation finishes late. The automatic sender can pick them up on the next frame. |
| `count_limited_admission_enabled` | Admit eligible events by count and prepare ordinary batches without the shared frame time cutoff. Enabled by default on game clients. |
| `staged_encoding_enabled` | Allow eligible events to queue before final encoding. Off by default, including on platform clients. |

With `staged_encoding_enabled`, small single events can enter the normal
queue before final JSON encoding. This includes ordinary observations,
validated business events, client errors and nonterminal WebRTC and sync
diagnostics. Each entry must already have its own data and exact byte count.
The limit for this option is 8192 UTF-8 bytes including the event envelope.
Larger nested records use synchronous encoding if the frame budget permits.
The existing background option retains its separate limits for flat records.
Queued ordinary records keep their original account and channel. A login
or an observed channel change invalidates records from the previous scope.
A success receipt still means local admission. The existing work budget
and queue limits can refuse new calls. With deferred admission enabled, a
single small capture can use real time remaining after a cost prediction
would have refused it. A fully exhausted frame still refuses the call.

On threadless Web, encoding can resume on a later frame. Eligible native
clients can use the existing worker. Signed launch and app context stay
on the main thread. The mobile log format uses synchronous sizing because
it nests an escaped JSON string. Legacy emitters retain their callback
contract. Launch, terminal timeouts and playtime keep their own deadlines,
reserved work and pending observations. No additional retry owner is created.
`stats().staged_encodings` counts cumulative admissions for deferred encoding.

The first three options apply to ordinary first attempts outside
congestion and host exit. Startup, session delivery, health reports and
retries keep their special handling. Input-history observations retain
session pacing even when selected in an ordinary turn. A request to an unavailable
destination waits for that destination. With immediate upload enabled,
retryable failures during play retain a destination cooldown of at least
five seconds, including when a new event arrives. A longer valid
`Retry-After` extends it. An idle queue causes no periodic requests.

During normal play, immediate upload can send a group of ready ordinary
records at the front of the queue while later records still need background
encoding. The SDK keeps the remaining records in order and checks identity,
expiry and delivery limits again on the next attempt. This can result in
more requests. Congestion, synchronous flush and exit keep their usual
batching rules. When frame time runs short, the SDK can also stop selection
early to leave time for the request.

For example, after startup a second event arriving half a second after
a successful ordinary upload can go immediately if all delivery checks
pass. A local acceptance does not confirm server receipt. The SDK can
still shed work, defer delivery or expire records.

### Native background uploads

The `background_upload_enabled` option works independently of event
encoding and scheduling. When both worker options are enabled, one worker
alternates between encoding and network jobs. The two destinations still
share one upload slot. The main thread selects credentials for each request,
applies receipts and decides whether to retry.

The upload option requires threads and the built-in native direct HTTP
transport. Web clients, managed host connections, custom transports and
early startup keep their existing paths. After the creation frame, automatic
background snapshots and direct HTTP during host exit can use the worker
even without an active playtime observer or first draw. During play, a busy worker leaves eligible
uploads queued. If the direct worker declines an offer, the SDK requeues
that unsent batch without spending upload credit, a pacing interval or a
retry. Only an accepted dispatch counts as an attempt. Once the worker
accepts the request, the SDK never resubmits that attempt through the
other transport. An ambiguous connection loss can still lead to a later
retry under the usual service policy.

The worker reuses a healthy connection only for the same scheme, host and
port, with less than 15 seconds of idle time. It follows no redirects and
limits each response body to 64 KiB. In `stats()`, `worker_http_requests`
counts requests handed to the worker. Check `server_uploaded_events` for
events the server reported as accepted.

### Batch receipts

Both destinations require a receipt that accounts for the selected events.
The built-in HTTP endpoint returns `accepted`, `rejected` and `duplicates`.
Custom batch providers must return `accepted` and may omit the other two
counts when zero. Each count must be a nonnegative integer and their sum
must equal the batch size. Providers that previously returned an empty
success object must supply counts.

Incomplete counts, unreadable JSON and a transfer interrupted after HTTP
success headers leave the events unconfirmed. During play the service retains
the original IDs for a bounded retry after backoff. Exhausting the retry
allowance, including a zero allowance, records a failure. Negotiated mobile
exit still reports a malformed host receipt as a failure without waiting
for an ordinary retry. A valid receipt
with explicit rejections settles the batch. A retired provider cannot
spend its replacement's retries.

### Startup and priority

The SDK schedules `started` and `first_playable_frame` immediately in
separate one-event requests. When both await their first attempt, the
launch goes first. Neither first attempt waits for ordinary spacing,
startup observation grace or byte credit. Each debits the full body and
request allowance even at zero or negative credit. Refill pays off the
shortfall before metered traffic can spend credit. Both share
the upload slot and keep an existing ordinary deadline intact. During the
five-second startup window, game clients can send fresh detail, business
events, monitoring snapshots and eligible SDK playtime intervals by default.
Turning off count-limited admission restores the startup
wait for automatic ordinary uploads.
Explicit flushes keep their deadlines. Retries stay separate and follow
normal backoff. A failed launch can delay the first draw request while
the destination cools down.

Other sparse lifecycle and playtime observations are selected before startup
logs and health snapshots. After two such batches, pending background work receives an
opportunity. Destination preference rotates across the shared upload slot.
When event or byte capacity is full, a session observation may atomically replace
queued background records. Periodic effective playtime follows the original
session FIFO in the same upload opportunity. If detail cannot free enough
space, higher-priority session and terminal reports can reclaim periodic
slots. Health snapshots, performance incidents and in-flight uploads remain
protected. A refusal leaves all queued
records intact; dropped background records increment the overflow counter.
Authentication/retry cooldowns remain destination-local; a pacing timer cannot
reserve every future opportunity for one destination. Each destination keeps at
most one scheduled drain. A cooldown refusal arms a reusable timer for the
selected destination's actual deadline; it performs no per-frame queue scan.
Ordinary appends normally reuse the scheduled wake. A fresh eligible event
can wake a route waiting solely for credit. Each SDK startup event and each
provider replacement invalidates stale wakes and rechecks the deadline.
Closure stops both timers. Timers ignore time scale.
This scheduling does not
guarantee delivery when credit, authentication, pressure or expiry prevents it.
An explicit flush retains the first terminal destination error while continuing
the other destination within the same deadline; one rejected background batch
does not cancel the collector's final delivery opportunity.
Unavailable providers are excluded from scheduling while another destination
is configured; their queued records remain bounded for provider replacement.

Telemetry is best effort and cannot initiate gameplay session renewal. A 401
retains the independent telemetry backoff; normal expiry refresh or the host
delivers credentials. Upload failure does not request game shutdown or recovery.

### Frame and memory budgets

Both destinations and explicit flush share at most eight dispatch turns per
process frame. This bounds repeated work when a provider replies synchronously.
The SDK accounts for elapsed work against a cooperative 2,000-microsecond
allowance per process frame, with at most 16 full ordinary admissions and a
separate 2,000-microsecond/four-event reserve for sparse session observations.
For eligible client events the ordinary admission limit is a count, so
total work can exceed 2 ms. CPU refusal leaves admitted records intact.
Large strings, containers and non-JSON values are
bounded before encoding; the normalized event cap is 64 KiB, identity fields
are at most 4,096 characters, and the shared queue is at most 256 events.
The SDK reuses prepared entries for HTTP retries in the same format.
With background encoding enabled, the SDK checks eligibility and exact
byte capacity before admission. An encoding job receives detached event data.
Collection and sending share the existing queue capacity, including in-flight
entries. Each event encoding job covers up to 16 events and 32 KiB of event data.
One HTTP batch can include several encoded groups. During play, the same
worker joins one selected batch and converts it to UTF-8 before dispatch.
This step also works with a managed host, which retains control of the
request. The SDK rechecks eligibility, identity and destination before
using the body. Priority arrivals may change the selection. Explicit
flushes and shutdown can proceed without waiting for this work.
`stats().batches_off_thread` counts worker-prepared bodies accepted for dispatch.
Single-threaded clients and records that require
synchronous sizing prepare events on the main thread. A pending background
job stays on the worker across slow frames. If a returned result cannot
be applied for two consecutive polls, the SDK can release the slot and
reschedule unfinished entries on the worker. A stopped worker or invalid
result retires that worker without disabling snapshot preparation or native
uploads. In `stats()`, `encoded_off_thread` counts applied worker results,
`encoder_failures` counts worker faults, and the legacy `encoder_fallbacks`
counter stays at zero.
The additional encoded cache is bounded
by the same admitted JSON-byte limit. The local observation buffer is capped at
64 KiB as well as its event-count limit.

The default client mode, `count_limited_admission_enabled`, keeps the ordinary
slot limit. It allows a monitoring report to start and finish after elapsed
time runs out. Ordinary detail, including the first submission and retries
of [short effective-play segments](playtime.md), and validated
business events can also finish in the same frame. The SDK can prepare
[one extra effective segment](playtime.md#delivery-limits-and-statistics)
per full frame during play. Late admissions still
share a next-frame wake. Once an ordinary sending turn starts, it can
select, encode and copy a batch even after the shared time runs out.
The SDK still measures that work. A large batch can delay a game frame.
Check frame times with the game's actual payloads. To restore the shared
time cutoff, use `Platform.telemetry.configure({"count_limited_admission_enabled": false})`.
Each frame allows up to eight dispatch turns. Worker results keep their own
limit of eight entries and 250 microseconds per publication turn. Queue,
payload and batch caps, business rate limits, error capture, session-only
work and shutdown deadlines still apply. When immediate and
unmetered ordinary uploads are both enabled, this mode also changes
automatic scheduling. Fresh detail and business events can leave during
the five-second startup window. On a healthy link, the first upload of
a monitoring snapshot, an SDK-observed short segment or an SDK periodic
running-time or effective-time report can also proceed without the five-second
spacing. These reports still spend byte credit and cannot extend the protected
interval for other records. Collection frequency does not change. A periodic
report still waits for earlier session work on its route. Retries and final
reports keep their existing deadlines.
Earlier uploads can increase request count and CPU use. A destination
waiting for credit or retry does not impose its own delay on another
ready destination. Pauses, congestion, identity checks, retry deadlines
and the single shared request slot still apply. Delivery can still fail
under sustained load or when a game exits quickly.

With count-limited admission off, ordinary event preparation has a cutoff at half of the configured
frame allowance (1,000 microseconds by default), or the actual remainder if less.
The remaining margin accommodates completion and later refusal receipts during a
storm. Session events and health snapshots retain their existing deadlines and
reserve. This is earlier best-effort shedding, not extra budget or a strict
wall-clock bound: an already running bounded engine primitive can overrun it.

After the first ordinary admission attempt in a frame, the SDK uses recent
cost to estimate whether another full attempt will fit. An expensive attempt can
block further full preparation until the next frame.

With background encoding and deferred admission enabled, the SDK can retain
one small header from a prepared ordinary event across frames, even after
the queue drains. This header holds fixed, sanitized fields. It excludes
the payload, event ID and timestamps. Each single call to `submit()` or
`record_event()` supplies a fresh observation. Reuse requires the same
event name, account, context, route and wire format, with known safe
scalar keys. Dynamic context providers, launch proofs, app metadata,
per-event overrides and special events use normal admission. A change of
provider or configuration, an encoder failure or shutdown retires the header.

The first staged record in a new frame consumes an ordinary event slot
and requires at least 150 microseconds left.
Up to 48 additional lightweight attempts share the same ordinary allowance.
Each needs at least 100 microseconds left. Each accepted snapshot owns its
payload, queue slot and exact byte charge immediately. A worker can finish
encoding the event after the call returns. An exhausted frame, a full
queue or sustained overload can still cause a refusal. Check each receipt.

With `deferred_admission_enabled`, a single ordinary observation can
use one remaining event slot when the estimate is pessimistic. This
requires at least 250 microseconds of ordinary time, or 150 microseconds
with a compatible prepared header. The SDK allows one such attempt per
frame, even if it fails. If a small observation finishes after the
preparation cutoff, the SDK can keep its complete snapshot. Both paths
require an encoded size of at most 8 KiB and use the normal queue capacity.
When background encoding is available, the SDK can finish a small scalar
payload in one operation between time checks. That path allows up to eight
fields and 256 characters across keys and text values. It keeps redaction
and byte checks. Nested values retain the normal traversal deadline.
The SDK never queues a partially sanitized value.

A retained observation counts as `accepted` immediately and increments
`stats().deferred_admissions`. Do not submit it again. Automatic upload can
wait for the next frame. An explicit flush already sees the record. The
original account, expiry and shutdown rules still apply. Receipt by the
server is separate from local acceptance. Exhausted CPU or event slots,
full queues and incomplete preparation can still cause rejection.

With count-limited admission off or the queue near capacity, periodic
effective playtime uses the remaining ordinary time and event slots
without the half-frame cutoff or the cost hint. In both modes it leaves
the session admission reserve available for running time and exit. See
[playtime delivery](playtime.md#delivery-limits-and-statistics) for bounded retries.
An isolated SDK timer with a flat, exactly measured standard envelope can
use the existing encoding worker. Pending uploads, extra app or entry data,
mobile envelopes and exit work keep the synchronous path. The queue charges
the original bytes and preserves session priority in either case.

The default threaded client prepares automatic periodic and final reports in
the background, including full periodic details when the diagnostics interval
is zero. The main thread samples live providers and hands off a
detached interval. A worker computes percentiles, projects performance and
incident records, sanitizes fields, applies wire limits and encodes the event.
The next available frame checks the owner, route and capacity before adding
the result to the queue. Other events can use the remaining space meanwhile.
Only shader records retained in an admitted snapshot advance the local cursor.
`stats().background_snapshots` counts these successful local admissions.
Explicit and final reports can supersede a pending summary without waiting.

On notification of host exit or window close, the SDK captures the full
report before invoking game exit callbacks. The worker prepares the report
while the game saves and leaves. In the default client configuration,
the exit notification still uses one ordinary event slot even when sampling
uses the remaining frame time. Only a confirmed shutdown can release the report
for upload after cleanup. Cancelling exit keeps collection active and
returns pending performance observations to the same session. A normal
session departure can still start a final report when monitoring stops.
The telemetry service owns the detached report and original shader receipt
even after the scene is freed. Returning to the lobby can clear the connection
labels while the worker runs. The final report keeps the original session and
release IDs. Switching to a new session, account or channel retires the old
result. A report captured after a channel switch uses the new channel.
The worker computes full window statistics, prepares delivery details and
encodes the event and its single-event request body. The service checks the
original account, channel, route and capacity again before admission.
`stats().background_final_snapshots` counts the final reports included in
`background_snapshots`. An exit flush drains ready records first and can use
the remaining idle window for a pending report. No game-side wait is needed.
Only a host with durable handoff can replay an accepted batch after restart.
The SDK adds no disk queue. A missed deadline or process termination before
handoff can still prevent delivery.

Explicit reports, stdout, local event listeners, custom sinks and single-threaded
runtimes keep synchronous reporting. Health snapshots bypass the ordinary cost
hint in both paths. With timed admission enabled, collection needs at least
1,000 microseconds of real ordinary time. Both policies preserve the session
reserve, event slots and queue limits.

One batch-provider `emit()` consumes one event slot; its local observation still
charges actual CPU time. Explicit legacy adapters receive detached properties
without silently changing accepted values, including a caller-provided
`event_name`. Their copied JSON-compatible properties are bounded to depth six,
128 dictionary fields, 64 array items, 2,048 visited values, 128-character keys,
4,096-character strings and a 64 KiB copy budget. Inputs exceeding these bounds
or the available copy time fail with `TELEMETRY_ADMISSION_REJECTED` before the
adapter is called. Local observations retain their redaction/truncation policy.

This is a cooperative admission cutoff, not an operating-system real-time
guarantee. An already running bounded engine primitive and ordinary call/return
overhead may finish after the cutoff. CPU refusal is visible in
`cpu_rejected_events`; `max_charged_work_usec` measures charged stages, not all
process CPU or frame time. Local native/browser stress comparisons establish
their stated measured limits; they do not certify every device or custom adapter.

### Ordinary game exit and window close

Games can keep their existing exit calls. After game cleanup, the SDK uses
the remaining shutdown time, capped at 250 ms, for both admission and upload.
When the frame budget prevents admission, the SDK can retry the unsent
session tail on up to four new frames with its original IDs and attribution.
Native shutdown also retains this tail when the queue is full. It can
send the admitted prefix to make space within the same deadline.
An accepted event stays in the upload queue and is never submitted again
by the observer. On Web, an accepted launch allows a waiting lifecycle
record to precede the final duration. A record waiting behind a launch
keeps its original session even if only the launch fits on the next frame.
A Web launch still awaiting admission, filtered out or refused permanently
blocks dependent exit records. Restoring the event allowlist does not
recreate the launch. A game that only reports duration can still
recover its final increment. Pending mobile startup records cannot extend
the four-frame limit for ordinary exit.
A changed session or attribution cancels stale retries.
The SDK can keep the original labels when cleanup clears the
connection. A dynamic context that could not be captured at observation
time cannot be recovered from a later frame.

The separate Collector route can send session batches during the usual
spacing delay, with a single allowance of up to 64 KiB across attempts,
capped by the configured burst and including 1 KiB per request. Reducing
the burst counts attempts already made, including requests in flight.
Increasing it cannot restore credit or extend the deadline. Ordinary
detail, business events and monitoring snapshots cannot spend this allowance.
During a native direct flush, an observed short segment can keep its
ordinary first-attempt timing and still pays its full byte cost.
If a session record cannot fit, smaller records behind it wait in order.
A primary upload waiting for its normal interval does not block a ready
Collector batch.
Cancelling a window close before cleanup grants no allowance. Upload pauses,
identity checks, destination cooldowns and the shared upload slot still apply.
Rebuild the game to pick up this change. A clean exit does not guarantee
delivery, especially if the process is killed or a request is still in flight.

### Host exit

With a rebuilt Web host and a compatible Client, normal platform exit keeps the
iframe and telemetry channel alive while the SDK samples the final duration
and records departure. Negotiated Web exit allows up to 12 seconds for SDK
cleanup. After game cleanup, both destinations share one final nonrenewable
direct-upload allowance of up to 64 KiB, capped by the configured burst. This
amount includes 1 KiB per attempt for request overhead. It lets queued reports
(including direct control-plane entry diagnostics that do not traverse the host
handoff bridge) send immediately during the usual five- or ten-second interval.
Session reports get the first turn. Each request still requires the current
identity, an available upload slot and an eligible destination. Authentication
and server retry delays still apply.

Both Web and native capability hosts can request this negotiated exit.
After game cleanup, fresh non-degraded direct exit routes start at 16 KiB
(`HOST_EXIT_DIRECT_INITIAL_TARGET_BYTES`, bounded by `max_batch_bytes`) so
typical control-plane diagnostic backlogs finish in one round-trip instead of
deadlocking at 1 KiB under high cross-region RTT. A recent successful receipt
can grow queued direct detail and health reports up to 32 KiB (bounded by
`max_batch_bytes`), including retries, using the observed body bytes and
response time (aiming for approximately 2.5 seconds per request without letting
a small non-degraded batch that completed within 2.5 seconds shrink below the
16 KiB initial target). Body rejections (`400`, `413`, `422`) pin that destination at 1 KiB for the
rest of `host_exit` (suppressing further receipt/fast-hint enlargement so
fast-RTT 413-capped endpoints cannot bounce back to larger bodies and drop
subsequent batches). Timeout (including `504` / `RECOVERY_DEADLINE_MISSED` /
`TELEMETRY_HOST_TIMEOUT`), slow failure (> 2.5 seconds), zero-accepted or
partial-rejected responses mark that destination degraded (sticky for the rest
of `host_exit`, with a 1 KiB fallback and 1 KiB receipt floor; cleared on
provider/URL change). Each `host_exit` receipt is single-use, expires after
fifteen seconds and belongs to its original provider and URL (pre-exit gameplay
receipts are not carried into `host_exit`). Session observations keep their
separate FIFO batches, host exit probes a configured separate Collector route
first so local durable handoff can arm before direct control-plane traffic, and
armed local host-handoff routes drain ahead of direct background traffic. The 50-event limit, configured hard body cap, shared 64 KiB terminal
allowance and per-attempt overhead still apply. With count-limited admission off, direct exit batches ship
any non-empty prefix prepared within the 2,000-microsecond frame budget instead
of discarding and re-preparing the same large body. In count-limited mode,
ordinary exit preparation also uses batch limits without a frame time cutoff.
The exit deadline and byte allowance stay the same. Event IDs, fields,
authentication, server retry deadlines and actual upload receipts are
unchanged. Ordinary uploads and cancellable window departure retain their
existing grouping. Existing hosts need no new capability; games must be rebuilt
with this SDK for the exit change to take effect.
It finishes when queued reports are settled. Critical session observations
(`gamewave.playtime`, `gamewave.effective_playtime`, `gamewave.client_lifecycle`,
`common_app_gamestart_status`, `common_app_gameplay_error`) and active durable
host-handoff routes can use the time left in the original 12 seconds, including
retry counts and delays. Best-effort direct-HTTP background diagnostics
(non-session records without durable host handoff) are bounded to at most
2,500 milliseconds after game cleanup (including per-request HTTP timeout
capping and skipping idle waits whose next retry or pacing wake exceeds that
cap) so slow or degraded diagnostic endpoints cannot stall game exit.
Game cleanup uses part of the same 12-second budget. Each retry uses the original event
IDs and consumes upload credit. Without an active upload or a queued report,
the SDK allows 250 milliseconds of idle waiting. Ordinary shutdown retains
its 250 millisecond telemetry window. The host preserves the final filesystem
synchronization window. Once the allowance runs out, remaining critical reports
use ordinary spacing while direct background diagnostics do not hold exit open
for five-second pacing waits. If the collector rejects a batch with HTTP 400, 413
or 422 during host exit, that batch consumes its allowance once. Later batches
can still send within their applicable deadline. Authentication and destination
failures keep their existing handling. Undelivered reports can be lost if the service
stays unavailable or the deadline expires.
Telemetry failure alone leaves completed game cleanup marked clean.
Account replacement and forced retirement still fence the old channel immediately.
Old hosts retain their existing exit behavior. An unresponsive SDK reaches
the host's bounded fallback. Browser tab closure, process termination and network
failure can still lose the final observations. Games add no exit handshake.

### Yielding to gameplay traffic

Client telemetry observes the current gameplay connection at most once per
second. The initial two-second warmup still protects entry. Only a measured
send queue of at least 1 KiB or two due simulation ticks starts another
two-second pause of collection and HTTP. Further backlog observations within
five seconds of the previous one cannot extend that pause. While backlog
continues the existing conservative upload policy applies. Disconnect or a
new physical peer clears the history.

High latency or loss alone never stops collection or suspends the whole queue.
The SDK has no direct measurement of spare bandwidth. On an active link (at least 256 B/s
outgoing), any of RTT ≥150 ms, loss ≥2% or probe timeouts ≥10% makes the
SDK queue snapshots and client errors
to avoid competing with gameplay. A recent successful response within 200 ms
from that destination during the busy period allows the next attempt. Session
events, playtime and business events remain eligible under their usual rules.
Already submitted requests cannot be recalled.

When traffic subsides, link quality recovers or the sample expires after two
seconds, deferred reports can upload on their original route. Retirement and
exit also release the hold without extending shutdown. Each admitted snapshot
keeps its own event ID, original timestamp and payload through deferral and
retry. A later sample never replaces an earlier sample. Its normal expiry clock excludes time
spent on a busy link, with at most one hour of busy-link retention including
the configured lifetime. Error events retain wall-clock expiry. All of these
reports still share the bounded queue. Closing the process, losing connectivity,
changing accounts or exceeding queue capacity can lose queued reports.

During an observed session, ordinary error admission leaves room below the queue high-water mark for the pending health/incident report. A newly attached observer also sheds
only queued excess errors to restore that headroom. Its candidates stay local and
unconsumed. When local submission explicitly rejects an incident snapshot,
the next eligible report can carry its worst samples again. This does not force
a flush. Local observers may see both attempts. Queued performance incident
records, the first playable frame and effective play intervals exclude gameplay
upload suspension since admission from their age. The frame and intervals
also expire after one hour of total elapsed time. Ordinary errors and other
lifecycle actions keep wall-clock expiry. Queue count/bytes, retry/auth policy and explicit close remain
authoritative. Suspension accrues no upload credit. Resume does not refund attempted bytes or
create extra credit. Recovery summaries retain cumulative `gameplay_paused_ms`
so an upload gap is distinguishable from no observation.
The fallback grouping policy keeps the 1 KiB target during active gameplay
unless a fresh quiet sample permits expansion. A single health/incident
event may use the configured hard body cap. Larger metered events must wait
for their full cost even when the body cap is high.

While measured gameplay backlog continues or the telemetry queue reaches
75% of its byte cap, credit accrues at most 256 bytes/second and attempts
are spaced by at least ten seconds. The initial pause accrues no credit.
A clear sample releases transport congestion. Unrefreshed transport pressure
expires after five seconds. These observations do not change movement,
retransmission or gameplay authority.

In conservative mode, consuming monitoring reports are refused until thirty
seconds after the last admitted snapshot. Refusal preserves pending frame/interval
observations rather than reporting zeros. Report admission also reserves enough
free queue bytes for one configured bounded report before consuming its interval;
an oversized identity or payload can still be rejected and counted. Each queued report
occupies its own slot and bytes, including during retries. A health snapshot is selected ahead of bulk error records, but still
spends the same credit. Expired observations are discarded before submission. A deferred local warning
summarizes expired event counts at most once per 30 seconds per owner. No event
data is logged and the warning is excluded from error capture. Network
recovery and explicit flush still respect active pacing and the shared
upload slot. Flush remains a deadline-bounded best-effort operation and may
return a timeout with unsent diagnostics.

A normal snapshot keeps its complete sanitized payload, including every existing
RTT/frame summary field (mean, P99 and other statistics), all bounded connections,
performance, execution, owner-motion and custom metric fields. There is no default
2 KiB snapshot target. The routine batch preference limits how many events share
one request; it never selects or deletes fields inside a fitting event. A larger
snapshot travels alone after its full byte cost becomes available.

Only a snapshot exceeding a real hard limit is compacted: the configured complete
HTTP body cap (1 MiB by default), or the independent 32 KiB collector payload cap.
Payload admission counts the collector's HTML-safe JSON escaping for `<`, `>`,
`&` and Unicode line separators. Hard-limit fallback can omit detailed metrics
and diagnostics; `payload.telemetry_delivery.compacted=true` identifies that
loss. It preserves the existing core RTT/frame/tick-lag summaries, synchronization
clock and peer-credit summary without reaggregating or rounding measured values.
Repeated diagnostics and optional tags can shrink further when necessary;
`details_omitted` and `omitted_tags` make those reductions explicit. Client and
routing identity are never truncated. A core that still exceeds a hard limit
is rejected and counted before queue admission. Full counters remain local.

Sampling still uses bounded rolling windows. Automatic client reports use the
basic/diagnostic tiers; explicit and final reports retain full detail. Reports in
the same HTTP batch retain their individual windows and percentiles. The body, burst, queue and sustained-rate defaults above replace the
earlier 2 KiB body / 4 KiB burst / 64 KiB queue / 512 bytes/second policy.
Health reports and retries keep their metered spacing. Fresh ordinary
attempts do not extend that protected window during normal play.
An identity envelope and required compact summaries that cannot fit the configured
limit are still rejected and counted in `oversize_events`; identities are never
truncated to reassign an observation. Arbitrary oversized events are dropped. Payload traversal visits
at most 8,192 values for a monitoring snapshot so full bounded performance
families can survive sanitization. Other events retain 2,048 visits by default;
an explicit diagnostic batch budget can raise them to at most 8,192. Field, depth
and array limits still apply. One submit normalizes at most fifty events.
Caller-owned data is never mutated. Error capture's existing redaction,
deduplication and captured identity scopes remain independent.

`payload.telemetry_delivery` and the existing local telemetry statistics expose
mode/reason, attempted JSON bytes, estimated upload bytes, retries, pending bytes,
CPU refusals (`cpu_rejected_events`), capacity refusals (`overflow_events`),
expired and oversized events, suppressed reports, compaction and
snapshot construction and per-submit admission time counters (including rejected
normalization work). The legacy `coalesced_events` field stays at zero.
These counters are cumulative for that telemetry owner and do not
claim remote acceptance. A later delivered snapshot includes loss counters when
its diagnostic projection fits; a tighter projection can retain only the explicit
omission markers, while full counters remain local. Missing uploads are not zero
lag or proof that a client stopped. Hard crashes can still
lose the final observations.

Advanced hosts using the existing telemetry configuration can tune
`upload_bytes_per_second` (128..65,536), `upload_burst_bytes` (up to 1 MiB +
1 KiB allowance), `max_batch_bytes` (1 KiB..1 MiB), `max_queue_bytes` (up to 1 MiB) and
`max_event_age_seconds` (1..120, overrides both lifetimes). The burst is never smaller than one legal batch
plus its allowance. Shrinking limits evicts pending excess; an already admitted
in-flight request retains only its original occupancy until completion, and the
requested smaller cap then applies. Explicitly setting `max_batch_bytes` also
selects the bounded diagnostic traversal allowance. Ordinary snapshots need no
opt-in to retain their full sanitized metrics.
Ordinary games need no direct Platform calls. Legacy custom
emit/flush providers retain their own transport/delivery contract; the SDK-owned
HTTP providers always use the bounded batch path. Detailed diagnostics should be
requested with an explicit host budget rather than assuming all fields survive
compaction on a constrained link. Existing exported games need rebuilding with
this SDK; deploying a metrics query service or using CLI watch does not change
their upload policy.

## Automatic client error telemetry

The client Platform autoload captures `push_error`, Godot engine/shader errors,
and GDScript runtime failures as `gamewave.client_error`. It starts when Platform
is configured, before gameplay entry, and stops on reconfiguration or shutdown.
Keep the ordinary `GameSession.start()` caller; games add no reporting calls.
SDK `GameWaveLog.error()` failures are captured even at `log_level="off"`.
Warnings and ordinary console output are excluded. Disabling frame monitoring
with `gamewave_sdk/monitoring=false` does not disable error reporting.

Web exports capture errors reported through Godot. Browser-only JavaScript
exceptions and unhandled Promise rejections are unavailable without a dedicated
[host capability](integration.md). Failures before SDK startup and hard process
crashes can escape capture.

Client errors wait in a bounded local buffer until a batch provider is ready.
An independent collector can receive them without a primary provider if its
route includes `gamewave.client_error`. With a separate
`platform_sdk/telemetry_base_url`, errors and monitoring snapshots go to that
collector by default. Otherwise, the primary provider receives errors when
configured. Explicit routing and allowed-event filters still apply.
Rebuild and publish a game with the updated SDK to enable this in deployed clients.

Missing, expired or rejected upload credentials retain events in the existing
bounded queue. Each destination independently backs off with equal jitter:
0.5–1, 1–2, 2–4, 4–8, 8–16, then 15–30 seconds between auth failures. Success
resets that destination. New events, explicit flush and provider reconfiguration
do not reset the cooldown. The SDK requests renewal at most once per pending
streak; host-owned credentials remain the host's responsibility. Authentication
waits do not spend the ordinary network-error retry budget, and queue overflow
can still drop reports. This bounds retry rate, not queue age or durable delivery.
A refreshed credential may wait for the current cooldown (at most 30 seconds)
before its next upload. Short flush deadlines can expire while reports remain
queued; shutdown stays best-effort. Games keep the same `GameSession.start()`
caller and add no retry or credential handling.

Replacing an upload provider cancels the active flush. Its cancelled worker
stops before another batch can be sent; retained events resume on the installed
provider through the normal scheduler, subject to the existing cooldown.
Closing also stops the active flush immediately instead of retrying remaining
batches until its deadline. Late receipts cannot restart a closed upload owner.

Advanced delivery diagnostics may report `TELEMETRY_RETRY_PENDING` (429) while
a destination cools down; its events remain queued for the scheduled retry.
`TELEMETRY_CLOSED` (409) means that delivery owner has shut down and will not
resume uploads. These internal outcomes add no game-facing recovery step.


Each error freezes the published game, release, session and tag context when
observed, including an explicit empty/unknown field. Leaving, reconnecting or
changing release before upload cannot reassign an earlier error; identical
messages from different scopes remain separate. Pre-auth records retain their
known game context, with unknown session/release/identity fields left empty.
They are never backfilled from a later login. Browser records keep their own
scope while waiting for the next Godot drain.

Platform lifecycle context changes publish snapshots immediately. Advanced
adapters using `Platform.telemetry.configure_context_provider()` are sampled on
main-thread configuration/context publication and before periodic drains, never
inside a worker Logger callback. Publish adapter-owned scope changes with
`set_context()` when they occur; a sample affects only subsequent observations.
Ordinary `GameSession` callers need no additional integration.

Payloads
include `origin`, `error_type`, `message`, `file`, `function`, `line`,
`occurrences`, `dropped_errors` and `log_level="ERROR"`. Repeated pending native
errors aggregate. Each collector retains at most 32 pending records and admits
at most 32 distinct records per ten seconds, across drains. Native overflow is
reported in `dropped_errors` on the next nonempty batch. Browser observation has
its own 32-record/ten-second cap before the shared native budget. Long messages
are truncated to 512 characters. Sensitive assignments (including Authorization, Cookie, passwords and API keys)
and bare Basic/Bearer schemes conservatively redact the remainder of the message,
including spaces, quotes, escapes, semicolons and newlines. Diagnostic text after
the sensitive value is discarded instead of guessing its boundary. JWT values,
URL credentials and queries/fragments are also redacted; local variables, request bodies and full
stacks are never captured. Error text should still avoid game-owned personal data.
Shutdown is best-effort: local capture does not prove remote acceptance, and a
stalled or terminated process cannot guarantee a final upload.

## Diagnose client stutter during a session

Client sessions automatically collect real elapsed frame intervals and report
them with the existing `gamewave.monitoring_snapshot`, normally every 10 seconds
and best-effort on stop. Automatic client reports contain basic metrics, with
diagnostic summaries every 60 seconds; explicit/final reports stay detailed before HTTP byte-budget projection. See the
[report tier contract](../monitoring/README.md#basic-and-diagnostic-uploads). Keep the existing `GameSession.start()` caller; no
additional timer, browser script or reporting call is needed. Set
`gamewave_sdk/monitoring=false` to disable collection; changing log verbosity
alone only changes output.

Compare the report's observations before assigning a cause:

- Detailed `presentation` records Godot monotonic frame intervals, the interval's maximum
  gap and up to 16 timed long-frame records. These include real pauses and long
  stalls, independently of game time scale. The recent 120-sample percentiles
  are not percentiles of the whole reporting interval.
- Detailed `browser_frames` records Web animation-frame gaps, visibility changes and
  hidden duration throughout the same session. Godot before/after timestamps
  bracket the browser performance sample so the timelines can be compared. Native or unavailable
  browser observations are explicitly labelled; missing data is not zero latency.
- Detailed `connections` and `owner_motion` retain snapshot arrival, input acknowledgement
  and replay observations in the same report. Compare their recorded time ranges
  with frame gaps. A cached RTT sample is not a new network measurement, and replay
  elapsed time is not process CPU utilization.

Background suspension, browser main-thread blocking, Godot frame stalls and late
network updates are distinct observations. A gap alone does not identify its
cause or establish network loss. Record buffers and sample windows are bounded; reports use
the existing telemetry queue and quota. See the [monitoring reference](../monitoring/README.md)
for fields and interval semantics. Enable the stdout mirror above when collecting
local evidence; no monitoring report changes gameplay or retries game actions.

Each monitoring observer creates a random `tags.client_instance_id`. Reports
from the same observer retain it; a new observer, window or process gets a new
value. It contains no account or device identifier and is only an observation
label, never authorization. Event IDs include it to avoid cross-client dedupe
collisions. The label reserves one slot in the existing 16-tag telemetry budget. No game integration change is required. Historical reports without
this tag cannot reliably distinguish simultaneous clients for the same account.

## Read local and hosted logs

For a separately configured Playwave Telemetry Collector, the SDK defaults to
`event_name`, `timestamp_ms` (Unix milliseconds) and the original `payload` in
its existing HTTP batch. Older Collectors keep accepting that envelope and
ignore its optional `runtime_versions` object. Keep the ordinary
`GameSession.start()` caller; games add no telemetry configuration or forwarding.
Event IDs, authentication, receipts, MPS uploads and the existing native Player 2
bridge retain their current contracts.

The SDK fills independent `game_version`, `gamewave_sdk_version` and
`godot_version` metadata from the game's `application/config/version` project
setting, installed SDK package and running Godot engine. Missing values are
omitted. Game-owned payload keys with these names retain their original values.
A compatible Collector writes `runtime_versions` separately as a JSON string
for downstream version queries. Older Collectors ignore it, leaving those new
query columns unknown without losing the original logs.

Advanced HTTP adapters may explicitly select `mobile_log=true` in
`configure_separate_http` after confirming the destination supports mobile input.
That format uses `event`, `event_timestamp` and JSON-string `game_runtime_info`.
An event whose game payload already owns a version name retains its legacy
envelope; other events in the same batch use mobile encoding. Independent
metadata accompanies both forms. The default legacy mode requires no synchronized
Collector rollout. All forms use the same bounded queue and retry policy, and
extra metadata counts toward the actual queue and upload-byte limits. The
independent 32 KiB game payload allowance measures the original sanitized
payload; optional version metadata does not consume that allowance.

When an advanced adapter changes the HTTP format, queued records retain their
event IDs and payloads. Preparation and retries remain subject to the same CPU
allowance, upload pacing, live identity and expiry checks. Games do not add a
flush, conversion or retry loop when the provider is reconfigured.


Native client output appears in the Godot Output panel or its launching terminal;
Web output appears in the browser Console. Local stdout is not automatically
uploaded. Telemetry remains independent and carries the SDK event's severity in
`payload.log_level` when it already has a structured payload, preserving it
through the ingest service's outer log envelope.

The matching CLI supports `games logs --level`; use its built-in help for syntax.
It defaults to INFO and filters returned rows locally. Its query limit applies
before filtering, so no matching rows does not prove an entire time window has
none. Use TRACE to inspect every returned row. Existing backend service logs keep
their own verbosity; rebuilding a game changes only that game's bundled SDK.

## Opt-in server performance summaries

For a diagnostic server build, set `gamewave_sdk/server_performance_stdout=true`
in `project.godot` and attach the optional collector before starting `SessionServer`:

```gdscript
const ServerPerformance = preload("res://addons/gamewave_sdk/monitoring/server_performance.gd")

func start_server() -> void:
    add_child(ServerPerformance.new())
    # Continue the game's existing SessionServer startup here.
```

Leave the setting absent for normal default behavior.
The collector owns one process-local window and prints `GW_SERVER_PERF` JSON once
per ten seconds; it sends no new network messages. Freeing it disables collection.
Games may time their rule handlers with `begin()` and `elapsed(name, start)`.

Metrics include wall-clock frame and poll intervals, simulation-loop and tick
spans, input-handler time, Snapshot capture/recipient/serialization/compression/
send spans, and composite queue depth. Spans overlap: do not sum all categories.
The loop span excludes later after-loop Snapshot publication. Engine monitor
values describe Godot's last reported process/physics work, not CPU utilization.
`composite_queue_wait_ms` measures enqueue-to-engine-dequeue inside the SDK bridge;
it does not measure the native socket queue or client-to-server transit time.
Native pending counts reflect only packets visible through the peer API.

The collector does not add performance instrumentation to the vendored
NetworkTime scheduler. It observes the existing tick-loop signals and reports
`network_tick_ms`, `simulation_loop_ms`, and `ticks_per_loop`; it does not report
internal clock preparation, callback, bookkeeping, or complete-loop spans. The
reviewed vendor boundary keeps the upstream stepping-clock scheduler and only
adds the read-only `diagnostic_backlog_ticks()` suffix.

`map_of_ms` measures the complete `SessionServer.map_of()` lookup. Its report
`count` is the number of calls in the ten-second window. It does not include a
player, account, peer, or map label and does not by itself identify which lookup
step is material.

Each metric retains at most 4096 recent samples, with at most 48 metric names.
Count, mean, maximum and `over_50` cover the full ten-second window; quantiles
cover retained samples and use nearest rank. Units follow the metric suffix:
`_ms` is milliseconds, other metrics are counts or indicator values. An input
handler sample counts one received RPC, and `input_accepted` distinguishes
accepted and rejected inputs; client send attempts are a separate measurement.
No peer/account identifiers or packet contents are logged by this collector.

HTTP traces and entry diagnostics share the visibility adapter. Controlled Web
reads `environment.status` through the platform bridge; missing or invalid
visibility is reported as `unknown`. These paths never evaluate JavaScript.

### Snapshot admission and redirect outcomes

Both HTTP destinations share the queue capacity. Each admitted monitoring
snapshot keeps its own event ID, timestamp, route, slot and byte charge across
retries. If a new snapshot cannot fit, earlier snapshots keep their places.
Expiry and explicit queue-policy shrink remain separate loss-accounted
transitions.

At the byte high-water mark, or when the event cap is full, report admission
refuses before taking metrics or quota, including the first health window. A
30-second link-pressure allowance does not bypass queue backpressure. A queued
event made too large by an explicit batch shrink is discarded by identity;
smaller queued events are still delivered.

SDK telemetry endpoints must return a final response. `TELEMETRY_REDIRECT_REJECTED`
is a terminal failure: no retry, implicit GET or second body upload occurs.
Native POST 307/308 already do not automatically follow; disabling redirects
also rejects 301/302/303/305 that could previously become GET requests. Such
batches count as failed/dropped, never accepted. Configure the final collector
URL instead of relying on redirects. This policy is specific to SDK telemetry;
other HTTP callers retain their redirect defaults. Advanced custom adapters own
their declared HTTP contract; native tests do not establish Web behavior.

## Player 2 native delivery

With a compatible Desktop host, Player 2 automatically submits client events
through its private host bridge. Ordinary games still use
`GameSession.start(self)`; no telemetry login, URL, bearer, timer or forwarding
code belongs in the game. The existing SDK event queue, byte budget, retry
backoff and shutdown rules apply to this provider too.

The trusted host can receive client errors as soon as the SDK validates the
launch binding, including in local games that never open a multiplayer session.
The SDK records the configured game ID when error capture starts. It does not
fill in unknown session IDs from a later login.

The bridge accepts monitoring snapshots, client errors and supported
[playtime and client lifecycle events](playtime.md). The host checks events
against its launch binding and uploads them to its fixed collector using its
current account credential. A slow upload does not occupy a World-control
request slot.

Public and playtest launches use the host's account credential for these uploads.
The host caches it per launch and requests current account identity again after
a collector 401. Telemetry does not request a new playtest launch grant, and an
upload/identity timeout or failure must not stop an otherwise valid game session.

Host-provider diagnostics describe telemetry delivery, not game readiness:

- `TELEMETRY_HOST_BUSY`: an upload is already pending; the SDK keeps its bounded retry policy.
- `TELEMETRY_HOST_UNAVAILABLE`: the bridge refused the submission.
- `TELEMETRY_HOST_TIMEOUT`: no matching host receipt arrived within six seconds.
- `TELEMETRY_HOST_UPLOAD_FAILED`: the host returned a non-success status, including auth or quota failure.
- `TELEMETRY_HOST_CLOSED`: the owning host/launch retired; late receipts cannot reopen it.

Games must not add a stop/relaunch loop for these diagnostics.

Both the SDK and Desktop executable must contain this bridge capability. An
older host without it retains its existing behavior and cannot upload Player 2
metrics; updating only the SDK does not add a method to an installed engine.
Rebuild/release the game with the new SDK and install the compatible Desktop
release. A local `TELEMETRY_UNSUPPORTED` is not an HTTP 501 from the collector.
## Automatic launch attribution

An updated GameWave Client/Host can deliver an optional MPS-issued source
context. The SDK attaches it to client telemetry envelopes automatically.
Ordinary game code needs no extra startup call, payload fields or flush loop.
This also works for local games when the host supplies identity and telemetry.

The context contains a source `trace_id`, a `launch_id` and bounded business
`payload`. These fields are outside each event's existing `payload`. The host
must supply an upstream request trace to identify a feed/recommendation request;
the default trace only identifies launch issuance. A client-supplied source
is observational metadata, even when MPS attests its delivery.

The original snapshot is detached from mutable host data. Same-launch token
refresh and reconnect retain it; ordinary host updates cannot replace it.
A new account retires the previous context, including when no event was produced
for the first account. When the host explicitly replaces its identity credential,
it can supply a fresh MPS-issued `entry_context` in that same identity delivery.
The SDK clears the old public owner and installs that new snapshot before
publishing the new credential. The source stays unbound until the new account
authenticates; late ordinary updates cannot replace it.
Authentication failure can clear the SDK's credential without removing its
source snapshot. A subsequent identity delivery still installs a different valid
MPS snapshot, whether it authenticates the same account or another account.
An absent, invalid or wire-identical context preserves the retained snapshot
during this recovery and on the first credential delivery.

A temporary missing identity does not attach a previously account-bound proof
to new events. Already queued events with that proof wait for the same account
to return. If the account or source changes, those old attributed events are
discarded and counted as dropped; their proof is never transferred to another
account or replaced with the new source. Both HTTP destinations and legacy
uploads apply this check, including events requeued after a late HTTP failure.
Events already physically submitted cannot be unsent.
A legacy adapter's `flush()` reports `TELEMETRY_FLUSH_TIMEOUT` while attributed
events are waiting for identity; they remain queued for a later flush.
When a legacy adapter and a batch provider share host exit, a flush covers
events handed to the adapter before that call. If more events reach the
adapter during the call, the SDK requests another flush within the original
deadline. It does not replay the earlier events.
Captured errors use the current live owner without selecting its account.
Old hosts omit this optional capability and continue sending ordinary telemetry.
If the host replaces a credential before any account has authenticated without
a different valid context, the SDK retires attribution whose account is still
unknown. The first credential delivery
and repeated delivery of that same credential retain the initial source unless
the first delivery explicitly supplies a different valid context.

Verification material is private to the upload envelope and is removed by the
Collector before logging. It is excluded from the public run journal. New
published games must include this SDK revision; an old game's SDK cannot acquire
this behavior without rebuilding. Native hosts also need the optional external
Player getter; no engine patch or runtime overlay is required.

## Host durable exit telemetry handoff

During negotiated `host_exit` after gameplay cleanup, save confirmation and
server departure have finished, a compatible Web or Desktop Host may durably
persist a validated telemetry batch to host-managed storage for background
retry upload and acknowledge that persistence with `"handoff": "persisted"` in
the normal batch receipt.

When the SDK receives that receipt with `accepted > 0` during `host_exit`, it
records host-persisted and direct server-uploaded counts separately
(`handed_off_batches`, `handed_off_events`, `server_uploaded_batches`,
`server_uploaded_events`) and drains remaining queued batches for that same
destination locally in up to 56 KiB / 50-event batches (leaving headroom below
desktop 64 KiB timing IPC framing limits) without waiting on gameplay network
pacing or congestion throttling. The receipt is single-use, scoped to the active
destination and provider generation, ignored during ordinary gameplay, and
revoked on any failure, timeout, provider replacement or non-persisted response.
Older Hosts and fallback paths that omit `"handoff": "persisted"` keep the
unchanged direct upload allowance, pacing, retries and exit deadline.
