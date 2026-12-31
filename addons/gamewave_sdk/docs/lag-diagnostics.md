# Diagnose lag by client and stream

Session diagnostics are enabled by default. Clients upload
`gamewave.monitoring_snapshot` through the existing bounded telemetry queue;
servers emit independently queryable JSONL groups for runtime log ingestion.
The default interval is ten monotonic seconds, plus a final best-effort report.
`gamewave_sdk/monitoring=false` disables both sides. No gameplay probes, payloads,
input values or credentials are added to diagnostic events.

In server stdout records, read metric sections under `payload`. Each section appears once;
the top level retains event metadata and correlation tags. Client stdout keeps
its existing top-level metric aliases. Local report return values, event signals,
explicit local reports and custom event properties retain their complete representation.

### Automatic server log groups

No game integration change is required. A periodic server report emits at most
one health record and the due optional groups:

| Event name | Content | Output policy |
| --- | --- | --- |
| `gamewave.monitoring_snapshot` | Frame/tick health, backlog, clock and failure aggregates | Existing report cadence, normally 10 seconds |
| `gamewave.monitoring_network` | Connection aggregates, transport traffic, delivery credit and link-health details | First report, then every 30 seconds; pressure-state changes emit early |
| `gamewave.monitoring_performance` | Interval stage counts, totals, means, maxima and histogram quantile upper bounds; business work/gauges | First report, then every 60 seconds |
| `gamewave.monitoring_incident` | One bounded worst-frame or worst-tick record | As collected, with the existing 30-second cooldown; at most two per report |
| `gamewave.monitoring_diagnostic` | Selected channel, peer or pipeline rows | Opt-in diagnostic server builds only |

Each line is complete JSON with a unique `event_id`, common `snapshot_id`,
`monitoring_group.format=monitoring-groups-v1`, category, correlation headers
and its own payload. Consumers must select the appropriate event name;
network/performance sections no longer accompany every health stdout record.
An incident is still part of the same logical report and local handoff, but
its stdout record is independently queryable. The terminal report attempts to
flush the latest network/performance groups once, under the same quota and byte caps.

The network/performance output is downsampled, not a new long-period accumulator.
`monitoring_group.sampling=latest_source_window` and `skipped_reports` make this
loss explicit. Read each retained metric's source interval/sample timestamp;
do not label the latest ten-second histogram or one-second traffic sample as a
60-second aggregate. Histogram quantile upper bounds are not merged with the
different recent-sample windows in `execution.stages`. Health output omits that
repeated stage table; performance output uses interval histograms when available
and explicitly labels its recent-sample fallback otherwise.

Health keeps `execution.sim_wall_ratio`, `max_ticks_per_loop`,
`simulation_seconds` and `latest_local_tick` at the original report cadence.
Together with `backlog_ticks`, `tick_over_budget` and `loop_over_budget`, these
seven scalars reserve their projection budget before optional fields, in both
normal and diagnostic mode. Truncating diagnostic detail does not remove them;
the final line-size fallback also retains this execution fragment. Recent-sample
windows and other execution details can still be truncated under the hard cap.
Their values retain the execution observer's source meaning: unavailable clock
ratio is explicitly `null`, while an observed clock with no completed simulation
reports a measured zero. See [server execution evidence](server-work.md#measure-before-changing-code).

Every automatic line, including headers and newline, is at most **3 KiB**.
One normal report emits at most **8 KiB** total; diagnostic reports allow
**32 KiB**, and neither mode emits more than **24 lines**. These caps are below
Runtime Host's line-reader bound. Health reserves one full line before optional
records are admitted. `monitoring_group.truncated` identifies field projection;
health `monitoring_group.omitted_records` reports rows/groups refused by budget.
Performance output retains at most sixteen duration scopes from the producer's
bounded sixty-four-label family. `performance.report_omitted` adds omitted scopes
and their observation counts to any upstream omissions, and the group is marked
truncated. Local report values and their omission metadata are not modified.
All output passes the existing credential redaction. OFF emits nothing and does
not advance group deadlines. Serialization and printing remain synchronous.

Normal automatic reports build summaries directly: no full peer/channel table
or transport trace is constructed. Client-only unavailable owner-motion fields
collapse to `available=false`; measured zero and unknown/null remain distinct.
Automatic servers have no telemetry sink, so only these selected stdout records
are remotely persisted. Their local signal and any explicitly attached sink
receive the selected summary at the original cadence.

Set `gamewave_sdk/monitoring_stdout_full=true` only for a diagnostic build. It
restores complete periodic/final construction for local handoff, while automatic
stdout selects at most eight worst-per-peer channel rows from at most 64 rows,
four peer rows and one latest pipeline event per selected peer. Omitted rows are
counted. Only the flat channel representation is logged: nested stream tables
and the duplicate `delivery_traffic` table are not repeated. State-pipeline
capture is a separate opt-in setting, `gamewave_sdk/diagnostics/state_pipeline`,
off by default; enabling stdout details does not enable that trace.

### Explicit complete reports and offline reading

`SessionMetrics.report()` and the nonconsuming `SessionMetrics.snapshot()` retain
complete local representations. An explicit report's stdout keeps the existing
bounded summary/complete framing contract: full diagnostic JSON is limited to
7 KiB per line and 1 MiB per report, with zlib/base64 `snapshot_part` records
when necessary. This compatibility path is separate from automatic grouped logs.

`tools/read_monitoring_stdout.py` accepts raw Godot or Runtime Host JSONL. It
exports each semantic group independently and also reassembles legacy compressed
parts. Missing optional groups are not an incomplete semantic snapshot.
Legacy gaps/corruption and conflicting identities/Host context are rejected.
Both histories are bounded to 1,024 snapshots; semantic history retains at most
24 content hashes per snapshot. Identical replays are ignored after validating
Host context, and a rejected record cannot partially enrich retained attribution.
Rejected legacy parts also leave retained pieces, byte counts and pending
capacity unchanged, including failures while validating a final assembled report.
Client telemetry, explicit local values, report admission and business custom
events keep their existing contracts.

During World Transfer, the client attempts a final snapshot for the departing
World before retiring its peer. Subsequent snapshots use the destination
session and shard once its connection context arrives. A rollback binds the
returning connection the same way. Treat missing labels as unknown. In
particular, the managed client context can omit `runtime_id`. When a connection
explicitly clears a label, its snapshots omit that label even if the telemetry
context still supplies an older value. Other event types retain their usual
tag defaults. Games need no transfer listener to update monitoring.

Use `game_id`, `release_id`, `session_id`, `tags.world_shard_id`,
`tags.runtime_id`, `tags.map_epoch`, `tags.local_peer_id` and the unique
`tags.client_instance_id` to identify a client incarnation and correlate its
window with server events. Server runtime map epochs are not client visit epochs;
match the client epoch against its recipient stream epoch, not a server-global
map cursor. Typed connections additionally match `tags.sync_connection_id` to
`lag.streams.sdk_player:<peer>.connection_incarnation`. This is a one-way hash
of an ephemeral protocol scope, not the scope/nonce itself or an account ID;
it prevents reused peer IDs from joining unrelated connections in one window. Unmanaged/local sessions can lack platform identity;
do not join unrelated processes solely because their peer IDs match. Structured
runtime logs may add verified game/release/session attribution around the event.

| Payload | Meaning |
| --- | --- |
| `execution` | Completed clock ticks, local tick, actual executed simulation seconds / monotonic wall seconds, elapsed tick/loop summaries, over-budget ticks, maximum catch-up ticks per loop and currently due clock backlog |
| `performance_incidents` | At most one worst frame hitch and one worst slow tick, with bounded matching recorded stage costs; see [limits and timing scope](performance.md#small-automatic-performance-incidents) |
| `execution.stages` | Named elapsed spans such as engine processing, game combat, encoding and send-queue residence; these are not OS process CPU utilization |
| `lag.streams.sdk_player` | Client's latest accepted SDK authority tick, synchronized local tick, estimated tick age, progress silence and arrival intervals |
| `lag.streams.sdk_player:<peer>` | Server's local send acceptance/failure and accepted/rejected input age in ticks for that current recipient; send acceptance is not remote delivery |
| `lag.streams.world` | Optional game-owned stream: sequence, authority/local ticks, gaps, decode/apply elapsed time, progress silence and receipt-to-draw callback timing |
| `transport` | ENet RTT/variance and protocol loss estimate where available, per-route epochs and bounded server queue depth; unsupported native counters are explicitly unavailable |
| `presentation`, `owner_motion`, `connections` | Existing frame gaps, scheduling hitches, prediction/ACK/correction, interpolation starvation and RTT/jitter observations |

Automatic client reports use basic metric summaries every ten seconds and
diagnostic summaries every sixty seconds. Full timed/per-stream detail stays available through explicit local reports and snapshots. See [report tiers](../monitoring/README.md#basic-and-diagnostic-uploads)
for coverage, omission metadata and diagnostic-build configuration. Servers use
diagnostic summaries every report interval; full detail requires an explicit
local read or the full stdout diagnostic switch.

Numeric windows retain at most 120 samples. P50/P95/P99 are nearest-rank over the
retained samples; `observations` and `observed_max` cover all observations since
that window was cleared. Execution windows clear after a reserved diagnostic report; stream windows
clear after each reserved report, including basic reports that omit stream detail. Their last cursor and progress timestamp persist, so an empty
interval still exposes a stopped stream. An epoch replacement or explicit stream
retirement clears the baseline. At most 64 custom streams and 16 named execution
stages are retained; omitted streams are counted. Retire per-recipient streams on
disconnect to avoid combining reused IDs or exhausting that budget.

## Observe a custom authoritative stream

The SDK automatically observes player synchronization. A game with a separate
World snapshot records its own validated application and draw boundaries:

```gdscript
var metrics := SessionMetrics.instance()
if metrics != null:
    var monitor := metrics.monitoring()
    # The sequence belongs to this stream. Ticks share the SDK clock.
    monitor.record_stream_received("world", sequence, authority_tick,
        local_tick, tick_rate, map_epoch, decode_apply_ms)
    # At the draw callback that consumes this sequence:
    monitor.record_stream_presented("world", sequence, map_epoch)
```

On the server, call `record_stream_sent("world:<peer>", sequence,
authority_tick, map_epoch, status)` after the existing transport submission.
Record encode/queue/combat elapsed spans with `record_stage(name, elapsed_ms)`.
Observe the existing game simulation clock with
`record_simulation_progress("world_simulation", simulation_seconds, active)`;
this reports its own simulation/wall ratio separately from the SDK fixed-step
clock. Set `active=false` during intentional idle/pause. No clock is advanced by
the observer. Pass `applied=false` to `record_stream_received` for a decoded
snapshot the game rejected; it increments stale/rejected observations without
renewing progress, even after a diagnostic baseline reset.
Call `retire_stream("world:<peer>")` when that recipient leaves, and
`retire_stream("world")` when replacing the client's stream scope. This removes
ad-hoc JSON logging and manual rate limiting; the existing collector owns windows,
quotas, serialization and delivery. It does not alter game transport or timing.

## Interpret evidence conservatively

A large server tick span, overdue ticks or sustained simulation/wall deficit is
server-overload evidence. A local frame gap or expensive engine span is client
scheduling evidence; hidden tabs, suspension and OS scheduling can cause it too.
High RTT/variance or an ENet loss estimate supports transport degradation.
Correlate these with stream arrival gaps, draw delay and send failures in the
same game/release/session/map/time window. Multiple causes can coexist.

A missing sequence is an unobserved publication step, not a measured lost packet.
SDK tick jumps can also follow baseline, visibility or recovery changes. Tick
age uses the synchronized simulation clock and retains signed skew; it includes
clock error and simulation debt, so it is not one-way network latency. The
existing `snapshot_age_ms` remains unknown when its protocol has no valid age
measurement. Do not subtract monotonic clocks of different processes. Wall-clock
alignment is approximate and reports can be delayed/dropped by quotas, upload
failures or runtime log ingestion. Missing server coverage must remain unknown.
Draw callbacks are not GPU/display presentation proof. Backlog excludes time the
clock intentionally discards during recalibration/stall recovery. A variable-dt
game must separately verify fixed-step progress; simulation/wall alone is not a
capacity claim.


## Role-correct links and WebRTC diagnostic channel

SessionMetrics reads current SceneMultiplayer remote IDs for a direct ENet peer;
server ID 1 is never sampled as a remote client. An empty server reports an empty
peer map. MultiTransportPeer retains its route/epoch ownership and delegates
WebRTC observations to the connection-owned compatibility peer.

WebRTC reserves negotiated DataChannel ID 31 (`gamewave-link-v1`) for SDK link
observations when `gamewave_sdk/monitoring` is enabled (default). It is unordered,
with zero retransmissions, independent of the engine's game channels. Both ends
must use this SDK to answer. One 17-byte probe/second/direction plus replies is
sent; reply processing is capped at eight packets/poll and four replies/second.
At most four requests and 60 completed outcomes/RTT samples are retained. Local
send errors are counted separately from accepted probes. Monitoring opt-out
creates no diagnostic channel. Older peers can keep playing, but unacknowledged
probes do not establish network loss or remote monitoring capability.

Fields: `rtt_ms` is the latest local monotonic echo duration; `rtt_mean_ms` and
`rtt_variance_ms2` describe the bounded sample window; `rtt_jitter_ms` is mean
absolute consecutive RTT variation (not RTP jitter). `probe_timeout_ratio` is the
fraction of completed probes without a valid reply within 3000ms. It includes
endpoint scheduling stalls and both path directions; it is NOT SCTP/IP packet
loss. Pending probes and send errors are separate. `sample_age_ms`, sample count
and `max_poll_gap_ms` expose stale or unscheduled observations. Raw WebRTC packet
loss remains explicitly unavailable under Godot's public API. No browser source
evaluation, global constructor hooks, media/RTP counters or private engine APIs
are used. The console labels probe timeouts separately from ENet protocol loss.

The connection owns a random nonce and outstanding sequence set. Invalid,
duplicate and old-incarnation replies cannot sample RTT; close clears pending
work, stops sends and closes only the diagnostic channel. Replacement constructs
a fresh observer. It never modifies gameplay or drives reconnect/recovery.

Executable evidence: monitoring/transport_metrics_test.gd covers real ENet empty,
connected and final reports plus deterministic probe timeout/duplicate/lifecycle
cases. transport/webrtc_transport_test.gd covers actual native WebRTC probes in
both directions alongside all four game delivery classes and reconnect. Browser
and hosted acceptance remain separate from native and deterministic evidence.

### Physical WebRTC queues and authority frontiers

Each instrumented WebRTC peer reports `game_channels` under its transport link.
The channel ID/label is the physical engine DataChannel, not a registered SDK
application channel. Effective ordering, retransmit limit and packet lifetime
come from channel getters; -1 means that limit is not configured. `pending_packets` is the current local receive queue;
`buffered_bytes` is locally staged output. Connection-lifetime peaks are sampled
once at the existing peer poll, before the engine drains game channels (at most
32 channels, scalar getters only). These reads never consume packets or add polls.
An empty snapshot does not erase an earlier queue peak. Closed channels use -1
for unavailable current values; reconnect/reinitialize clears old observations.

Per-link transport `buffered_bytes` is the channel sum, labeled
`buffered_bytes_scope=local_channel_buffers`; the console calls it **channel
buffer**. It does not reveal a hidden SCTP queue. `native_send_queue` separately
reports connection-wide provider staging and SCTP pending/retry work, excluding
current flight, with availability, source, scope and nullable `pending_bytes`.
Both raw `net`, its summary and the live dashboard show native availability and
pending bytes. Unsupported or failed queries are not displayed as zero.

The existing once-per-second upload-pressure sample uses readable native pending
bytes first. Missing capability retains observed channel pressure; a supported
but unreadable query remains unknown. `link_health.buffered_bytes` is the maximum
known selected observation, with `buffered_bytes_scope=native_pending_or_channel_fallback`.
Its native record remains separate. Mixed available/unreadable native observations
cannot produce an aggregate empty-queue claim; known positive pressure can still
pause uploads. `link_health.availability` describes sample freshness, while
`native_send_queue.availability` describes counter readability. Reading the
cached report does not poll or query the connection again. No zero proves remote
delivery or an empty end-to-end path.
These counters do not expose SCTP retransmission queues, remote queues, packet
arrival timestamps, or proof of physical loss. Monitoring disabled retains no
channel observations. Ordinary games and registered templates need no new calls.

Typed health-transition diagnostics also report `owner_state_tick`,
`owner_state_age_ticks`, `lifecycle_tick` and `history_limit_ticks`. The existing
`authority_tick` may advance through lifecycle progress even while the owner's
State is delayed. Use the owner checkpoint and prediction health to assess
playability; a lifecycle watermark is not a usable movement checkpoint.


### Transport packet receipt diagnostics

When both endpoints support packet receipt reports, the registered transport automatically measures data attempts and ACK packets independently. No State/World-specific integration is needed. Read `delivery.peers.<peer>.packet_receipts` in telemetry or the unified `perf` / `sync` / `net` console; detailed output includes late, duplicate and unclassified packet counts. `rx` describes packets this endpoint received; `remote_rx` is the peer's report about this endpoint's sends. `report_age_ms` must accompany remote statistics. Unknown capability or a zero eligible denominator is unavailable, never zero loss. Native reliable packets, connection probes, reports themselves and traffic outside registered unreliable/window-ACK transport are excluded.

Each native-accepted transmission attempt receives a number: data repairs and repeated ACKs receive new numbers. Duplicate counts therefore mean repeated delivery of the same numbered packet, not semantic ACK repetition. ACK retransmission volume remains in the existing feedback counters. Failed local submissions do not consume sequence numbers. A cumulative report every second includes the sender's frontier, so a completely missing trailing packet can be observed even when no later data arrives. Reports are not ACKed and a lost report is covered by a later one.

A sequence gap is counted only after a 1000ms reorder grace from first evidence of that sequence. Late arrivals correct gaps still in the 4096-entry window. Retired gaps remain historical; arrivals older than the window and overflow without enough observation time are unclassified. These are connection-total delivery observations, not a rolling physical-network loss estimate. Transport queues, process scheduling and network loss can all produce gaps or late arrivals. Remote reports can themselves be stale or dishonest; they do not authorize gameplay or release delivery credit. The extension preserves scoped reconnect isolation and old peers continue using the preceding data envelope. It adds nine bytes per numbered packet and one 190-byte report per second per connected peer, excluding native framing; the packet budget reserves those nine bytes.


### Delivery traffic rates

`perf` shows per-peer data TX/RX in decimal Mbps and packets/s. `perf detail` adds ACK TX/RX rates. Telemetry reports the same values in `payload.delivery_traffic` rows keyed by `peer`, with `data_tx_mbps`, `data_rx_mbps`, `data_tx_packets_s`, `data_rx_packets_s` and equivalent `ack_` fields. `sample_ms` and `interval_ms` identify the monotonic sample end and actual elapsed interval.

Rates update once per second independently of console reads. Before the first interval, `available=false` and the console shows a dash; measured idle is zero. Reconnect resets the sampler. Data includes unreliable, WINDOW_ACK (including repairs), and native-reliable submitted frames; RX includes duplicates. Counts include Delivery framing but exclude native retransmissions, UDP/IP/DTLS/SCTP overhead, handshake, probes and receipt reports. They are SDK traffic rates, not physical NIC bandwidth.
