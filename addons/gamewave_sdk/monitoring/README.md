# GameWave Monitoring

`monitoring/` is a standalone Godot 4.x endpoint observation module.
Automatic server/client collection and custom World streams are described in the
[lag diagnostics guide](../docs/lag-diagnostics.md). It aggregates
metrics, exposes local snapshots and signals, and optionally mirrors JSONL to
stdout or submits to a bounded telemetry sink. It owns no HTTP endpoint,
authentication or storage service.

Game-owned phase costs and work counts use optional [performance work attribution](../docs/performance.md).

## What is collected

| Snapshot field | Main metrics | Meaning |
| --- | --- | --- |
| `connections.<connection_id>.network` | `rtt_ms` min/mean/p50/p95/jitter, packet loss rate, packets/bytes sent and received, throughput, out-of-order and rejected packet counts | Transport quality of one network connection |
| `connections.<connection_id>.network.input_ack_ms` | p50/p95 from sending an input to authoritative confirmation | Real control-path latency; closer to perceived input lag than a separate ping |
| `connections.<connection_id>.sync` | Snapshot age and arrival interval, client tick lag, interpolation buffer and starvation, extrapolation, correction distance/angle, rollback replay ticks, stale snapshot and authority mismatch counts | Synchronization quality and player-visible stability for one connection |
| `owner_motion` | Typed owner input/sample/prediction/motion/ACK timing, local and authority ticks, replay cost, same-tick correction and bounded stall diagnostics | SDK-owned collection; [field semantics and limits](../docs/simulation-advanced.md#automatic-owner-motion-telemetry) |
| `presentation` | real frame time p50/p95, hitch count/rate, interval maximum gap and bounded timed gaps, input-to-feedback p50/p95 | Local frame scheduling and feedback; not tied to any one network connection |
| `browser_frames` | rAF samples and timed gaps, visibility transitions, hidden duration and clock anchors | Web main-thread/visibility observations; explicitly unavailable on native |

The sliding window keeps the latest 120 numeric samples by default. `p50`/`p95` use
nearest-rank; `jitter` is the mean absolute difference between adjacent RTT samples.
The caller or the protocol layer records packet loss explicitly. It cannot be inferred
from out-of-order sequence numbers alone, because that would report reliable
retransmission or legitimate reordering as loss.

Client errors are collected independently of session metrics; see the
[automatic client error telemetry guide](../docs/logging.md#automatic-client-error-telemetry).

## Automatic session telemetry

For [client-only launches](../docs/client-only.md#performance-monitoring), the
SDK owns one observer across scene changes and ends it on shutdown.

For multiplayer, whichever entry point begins a session —
`GameSession.start()` or `MoveSync` when a game drives it directly — calls
`SessionMetrics.ensure(host)`, which creates the monitoring node, feeds frame
time, the RTT netfox measures and the synchronization observations of the active
mode: rollback replay range plus the local Character's correction when an
authoritative replay changes a tick it predicted (`correction_distance` of the
`default` connection), or Snapshot arrival/render-target samples. It emits
one snapshot per report interval plus a final one when the session stops.

Automatic sessions measure consecutive `Time.get_ticks_usec()` observations,
independently of scaled `_process(delta)`, including pauses and gaps longer than
10 seconds. The first callback establishes the clock baseline. Reports use real
elapsed time; resuming after suspension emits one due snapshot instead of a
burst of missed periodic reports. Final delivery remains best-effort under the
existing event quota and upload queue.

- Default on: `gamewave_sdk/monitoring=false` in the project settings or
  `{"monitoring": false}` for one session (`GameSession.start(host, {...})`).
- Automatic sessions do not print full snapshot JSON to client stdout by default.
  Set `gamewave_sdk/monitoring_stdout=true` in project settings when local JSONL
  logs are needed. This leaves collection and telemetry upload unchanged.
  See the [log-level guide](../docs/logging.md) for TRACE and explicit-switch
  precedence, including the OFF output threshold.
- Uploads go to `Platform.telemetry` when the platform autoload is registered.
  The SDK default for `platform_sdk/telemetry_base_url` is empty (MPS).
  Environment-aware builds set it only in the build copy: `GAMEWAVE_ENV=test`
  uses the test collector with a current CLI; `local` and `prod` use MPS when
  no collector is configured. An explicit build `--telemetry-url` overrides
  `GAMEWAVE_TELEMETRY_BASE_URL` and environment defaults. Old CLIs fall back to
  MPS, so missing telemetry configuration does not block builds. Games need no
  environment-selection code. The module
  declares its event names for the separate route, so monitoring goes to the
  selected collector while lifecycle events stay on MPS.
  Without a platform autoload, snapshots remain available through `snapshot()`
  and `report()`; enable stdout explicitly to retain them in local logs.
- `SessionMetrics.instance()` reaches the running observer; `report()` adds a
  snapshot (a match end, for example) and `snapshot()` reads the metrics without
  emitting one. A host that wants collection to start before the session (for
  example in the lobby) calls `SessionMetrics.ensure(root)` itself; the call is
  idempotent.

Manual wiring below stays supported for a host that wants a different lifetime
or a custom sink.

### Basic and diagnostic uploads

Automatic clients report health summaries every ten seconds. Every sixty seconds
one diagnostic summary replaces a health report. Both use only `count`, `last`,
`p95` and `max` for numeric windows, plus frame-time `mean` for the existing
performance-log display. Presentation also retains `interval_seconds`.
Canonical RTT/frame/tick-lag paths, missing
observations and explicit nulls remain compatible with the metrics readers.
Health reports also retain frame/hitch counts, maximum frame gap, synchronization
progress and clock status, including bounded prediction-failure information.

`link_health` reuses the existing at-most-once-per-second upload-pressure sample.
It carries observed RTT, protocol loss, probe timeouts and buffered bytes, with
availability, source coverage and sample age. Probe timeouts are not packet loss.
Unknown values stay null; a replaced peer or synchronization incarnation cannot
inherit an earlier observation. Stopped observers report stopped availability.
For WebRTC, the pressure value prefers readable `native_send_queue.pending_bytes`;
only unsupported providers retain the channel-buffer fallback. Supported query
failure stays unknown. Cached link health also retains native availability,
source, scope and nullable pending bytes. Its `buffered_bytes_scope` identifies
the selected native-or-channel observation; per-link transport `buffered_bytes`
remains channel-only. See the [queue interpretation guide](../docs/lag-diagnostics.md#physical-webrtc-queues-and-authority-frontiers)
for console labels and measurement limits.

Both periodic tiers can carry `performance_incidents` on the existing report,
no more than once per 30 seconds and at most 768 additional payload bytes.
Normal collection reuses two slots and bounded scratch stage maps; it does not
construct full tick records. Quota/pressure refusal and insufficient projection
room preserve pending incidents. This never opens another upload route or timer.

Both periodic tiers retain `delivery_credit.inflight_bytes`, `measured_peers`,
`unavailable_peers` and `omitted_peers`. A separate credit-only provider reads
peer feedback once per observed peer, without constructing stream statistics,
reliable-channel observations or state-pipeline traces. Summary reports omit
peer rows and record `omitted_peer_details`. A measured empty flight is zero;
unobserved/retired credit remains null. Explicit/full reports reuse their already
read delivery snapshot and retain peer details, without a second feedback scan.
HTTP compaction prioritizes and preserves the same credit/coverage summary.

Periodic diagnostic summaries add bounded execution, motion and stream-health
aggregates, canonical connection traffic, and game-supplied performance work,
gauges and duration histograms. Custom performance labels retain their original
names. Complete movement/frame/browser traces, noncanonical connection rows,
per-peer transport/delivery details and the full slow-tick ring are omitted by default.
A separate bounded incident projection retains the worst frame hitch and worst
slow tick with matching recorded stage costs; see [performance incidents](../docs/performance.md#small-automatic-performance-incidents).
`reporting.tier` identifies `basic` or `diagnostic`; `detail_level=summary`, the
omission list and counts make this reduction explicit. Performance slow-tick
omissions are counted under `performance.report_omitted`.

Collectors build these summaries directly. Basic reports do not construct full
motion/stream/frame snapshots, sort windows for omitted connections, compute
unused percentiles, or call per-peer diagnostic providers. Browser records remain
validated without allocating typed records for summary output. Consuming a
summary ends the same interval as a full report; retained latency samples,
pending probes and synchronization baselines survive. Except for the two retained worst performance incidents, omitted interval detail
is not buffered for a minute-long replay. Performance/execution windows wait
until diagnostics and keep their own interval scope.

On threaded clients the default session sends these detached intervals to
a worker for percentiles, performance projection and wire preparation. Frames
recorded after capture enter the next interval. The main thread checks queue
space and ownership again when the worker finishes. On session stop the
service retains a detached full report through node removal and applies the
same ownership and queue checks. Exit uses the existing shutdown deadline.
Explicit reports still return immediately. See [frame and memory budgets](../docs/logging.md#frame-and-memory-budgets)
for synchronous observers and admission counters.

Automatic servers build diagnostic summaries at each ten-second interval and
at final retirement. They skip full peer/channel/traffic rows, full connection
windows and traces. Execution retains at most sixteen named stages; aggregate
ENet traffic reads cached process-owned counters, without a per-peer scan.
Delivery credit uses the same bounded feedback-only provider as client summaries.
Their local signal and explicitly attached sinks receive summaries. Existing
small rate-limited incidents remain on the same event; no extra timer, event
type or concurrent uploader is introduced.

Local `snapshot()` remains complete and nonconsuming. Explicit `report()`,
client final reports and standalone client monitors retain full details
(`detail_level=full`). Server diagnostic builds can restore full periodic/final
construction with `gamewave_sdk/monitoring_stdout_full=true`; normal server
reports skip it even when the diagnostic interval is zero. The project
setting `gamewave_sdk/monitoring_diagnostics_interval_seconds=0.0` restores full
periodic client reports. Advanced `SessionMetrics.ensure()` callers can set
`diagnostic_interval_seconds`; ordinary games keep their existing session caller.
Automatic server stdout further separates health, network, performance and
opt-in diagnostic rows into independently queryable bounded records. Health uses
the existing cadence; network/performance output is downsampled to 30/60 seconds,
with source-window and omission metadata. This does not change local signal/sink
cadence or client HTTP records. Explicit `report()` stdout keeps its compatible
summary/full framing path. See [server log groups](../docs/lag-diagnostics.md#automatic-server-log-groups)
for the field policy, size limits and diagnostic switch. TRACE alone does not enable details.

All report modes share quota and upload-pressure admission. Measured gameplay
backlog can pause collection and new HTTP attempts for two seconds. On active
weak links the SDK continues collecting and queues snapshots for later upload; see the [upload policy](../docs/logging.md#gameplay-first-telemetry-delivery). Admission is checked before any
interval is consumed. Refusal preserves the windows and diagnostic deadline.
The HTTP budget may further compact reports (`detail_level=budget_summary`) or
reject them. Compaction retains core health and small performance aggregates
when the envelope fits; it labels discarded sections. Full local observations
do not guarantee complete remote detail delivery.
Each admitted report keeps its own place in the queue. Small configured
queues refuse collection before consuming an interval if they lack report space.

Business `SessionServer.record_custom_metric()` observations use the independent
`gamewave.custom_metric_v1` server-log channel. They never enter this snapshot
selection or HTTP budget. `track()` custom events also bypass snapshot selection,
while retaining their existing quota, sanitization and delivery limits.

## Installation and initialization

Install `gamewave_sdk` with the CLI (`gamewave sdk --help`). No monitoring
Autoload is required; attach a manually owned monitoring node to a stable session
root. Ordinary GameSession callers use the automatic integration above.

```gdscript
const GameWaveMonitoring = preload(
	"res://addons/gamewave_sdk/monitoring/gamewave_monitoring.gd"
)

var monitoring: GameWaveMonitoring

func _ready() -> void:
	monitoring = GameWaveMonitoring.new()
	add_child(monitoring)
	monitoring.configure({
		"report_interval_seconds": 15.0,
		"tags": {"game_id": "my-game", "session_id": session_id, "region": "ap-east"},
	})
```

Keep stdout output and add an optional Platform Telemetry sink:

```gdscript
monitoring.configure({
	"sink": Platform.telemetry,
	"tags": {"game_id": "my-game", "session_id": session_id},
})
```

The sink must provide `submit(events)` or legacy `record_event(name, properties)`.
Legacy sinks receive the whole envelope as properties. Unsupported sinks are
rejected by `attach_event_sink()` (`false`), or ignored with a warning by
`configure()`. Submit must enqueue without blocking the frame loop.

Each `report()` emits one `gamewave.monitoring_snapshot` JSONL envelope with
`event_id`, schema version, `source_role=client`, timestamps, tags, SDK and
component. Connections are grouped by stable ID in `connections` and
`payload.connections`. The returned payload matches the reported observation;
retrying uploads must preserve event IDs.

```gdscript
monitoring.attach_event_sink(Platform.telemetry)
```

This preserves stdout JSONL and queues events in Platform Telemetry. Authentication
configures its HTTP providers. MPS uploads prefer the dedicated ingest credential
over the realtime token; the separate collector uses the host's identity
credential or an explicitly supplied ingest credential. An empty
`telemetry_base_url` uses platform `base_url`. Match context is captured at
submission, not filled in later by waiting for session/release IDs. Local filtering is configurable; ingest
acceptance depends on the deployed service. See the packaged
[Platform Telemetry contract](../platform/README.md#8-telemetry-and-events)
when Platform SDK is installed.

## Output rate and cost control

Automatic sessions report every **10 seconds**; the standalone module defaults
to **15 seconds**. Stdout mirroring has its own switch. The event quota defaults
to at most **12 events per minute**, shared with business events.
A report takes one quota unit; when the
quota is insufficient the whole snapshot is skipped. A skipped report does not clear the
interval counters, so the next successful output carries the accumulated values for that
period.

Business events of the same name from `track()` have a default minimum interval of
**10 seconds**; they are not printed when the quota is insufficient or the interval has
not elapsed. Both limits can be configured at initialization for the game's expected
scale:

```gdscript
monitoring.configure({
	"report_interval_seconds": 15.0,          # 0 disables timed reports; call report() manually
	"max_events_per_minute": 12,              # 1 to 600; one full session snapshot uses 1
	"custom_event_min_interval_seconds": 10.0,
	"hitch_threshold_ms": 50.0,               # a 30 FPS game can usually use 67 ms
})
```

`logging_stats()` returns the number of events written and the number suppressed by rate or quota, to confirm the actual log volume.

```json
{"event_name":"gamewave.monitoring_snapshot","game_id":"my-game","connections":{"server":{"network":{"rtt_ms":{"p95":63.0},"packet_loss_rate":0.01},"sync":{"tick_lag":{"p95":2.0}}},"peer:102":{"network":{"rtt_ms":{"p95":81.0}},"sync":{"interpolation_underflows":1}}}}
```

## Network and transport integration

`attach_transport()` does not make `monitoring/` depend on the transport module. It
accepts the `PlatformTransport` from `addons/gamewave_sdk/transport/platform_transport.gd`
and also a custom transport with the same observation interface. A compatible object must
provide these signals and methods: `packet_received(packet, peer_id, delivery, channel)`,
`packet_rejected(peer_id, code)`, `peer_connected(peer_id)`, `peer_disconnected(peer_id)`,
`state_changed(previous, current)` and `connected_peer_ids()`. It does not set
`transmit_hook` or `receive_hook`, so it can be used together with `net_impairment`. An
object such as `NetSession`, which has members of the same names but incompatible
signatures, cannot be passed in. Each transport is bound to one stable `connection_id`,
and one monitor can bind several transports. When one server transport has several peers,
pass a resolver so each `peer_id` lands in its own snapshot entry. The SDK subscribes to
`peer_connected`/`peer_disconnected`: a disconnected connection is kept with
`"disconnected": true` until the next successful snapshot and then removed, so the last
interval before the disconnect is preserved. A custom connection that is not attached to a
transport can call `remove_connection(connection_id)` to clear it immediately.

```gdscript
monitoring.attach_transport(transport, "server")

var packet := encode_input(input)
var result := transport.send_unreliable(packet)
monitoring.record_transport_send(
	packet,
	&"unreliable",
	result,
	"server",
)

# Use the protocol's existing ping/pong or sync heartbeat; do not add a pointless probe packet.
monitoring.begin_rtt_probe(probe_id, -1, "server")
send_ping(probe_id)

func _on_pong(probe_id: int) -> void:
	monitoring.finish_rtt_probe(probe_id, -1, "server")
```

Server example with several peers:

```gdscript
monitoring.attach_transport(transport, "server", func(peer_id: int) -> String:
	return "peer:%d" % peer_id
)

# The outbound path has no source peer to infer, so pass the target's stable id.
monitoring.record_transport_send(packet, &"reliable", result, "peer:102")
```

If the protocol knows an unreliable sequence number was lost, call `record_packet_loss()`;
when it sees reordering, call `record_out_of_order_packet()`. When the lower layer already
provides RTT, call `record_rtt(milliseconds)` directly.

## Synchronization integration

The synchronization layer keeps ownership of the clock and the protocol and passes observations only at key boundaries:

```gdscript
func on_snapshot(snapshot: Dictionary, local_tick: int) -> void:
	monitoring.record_snapshot(
		int(snapshot.server_tick),
		local_tick,
		clock.estimated_snapshot_age_ms(snapshot.server_time_ms),
		"server",
	)

func render_remote(latest_tick: float, target_tick: float) -> void:
	monitoring.record_render_target(latest_tick, target_tick, "server")

func apply_authoritative_state(error_meters: float, error_degrees: float, replay_ticks: int, is_visible: bool) -> void:
	monitoring.record_correction(error_meters, error_degrees, "server", is_visible)
	monitoring.record_prediction_replay(replay_ticks, "server")
```

`record_snapshot()` rejects and counts server ticks that do not increase.
`record_render_target()` records an interpolation underflow when the render target is ahead
of the latest snapshot. Without a server timestamp, pass the default `-1.0`; only
`snapshot_age_ms` is then missing, and no value is invented.

### Input confirmation and perceived stutter

Do not treat RTT as stutter directly. The SDK separates the causes with these explainable metrics:

| Symptom | Metric | Typical explanation |
| --- | --- | --- |
| Slow key response, late ability effect | `connections.<id>.network.input_ack_ms.p95` | Any of input queuing, uplink, authoritative processing or confirmation downlink is slow; compare with `rtt_ms` to see whether it exceeds the base network latency |
| Local frame stutter | `presentation.hitch_rate`, `presentation.hitch_duration_ms.p95` | Local rendering, GC or resource loading drops frames; if the connection metrics are stable, the network is not the problem |
| Remote character judders or stops then catches up | `sync.snapshot_interval_ms.p95`, `render_starvation_rate` | Snapshot arrival jitter or delay exhausts the interpolation buffer, and the render target passes the available authoritative data |
| Remote position drifts or prediction overshoots | `sync.extrapolation_rate` | Share of time the game actually extrapolates; if the strategy only clamps to the latest snapshot, this stays 0 even when data starvation occurs |
| Teleporting, rubber-banding | `visible_correction_rate`, `correction_distance.p95`, `correction_rotation_degrees.p95` | Authoritative state often or strongly corrects the local or remote presentation. The game defines the `is_visible` threshold from its camera and unit scale |

`hitch_rate`, `render_starvation_rate` and `visible_correction_rate` are three independent
rates for "the player may feel stutter". They suit direct alerting or version comparison;
do not add them to RTT into a single score. Set an SLO by game type first, for example
`hitch_rate < 1%`, `render_starvation_rate < 0.5%` and `visible_correction_rate < 2%` over
a 15-second window, then calibrate with real match samples.

Integration points:

```gdscript
# Input protocol: keep a stable input_id when sending; finish the measurement on authoritative confirmation.
monitoring.begin_input_ack(input_id, -1, "server")
send_input(input_id, input)
func on_input_confirmed(input_id: int) -> void:
	monitoring.finish_input_ack(input_id, -1, "server")

# Presentation: finish the measurement when the local input finally affects a visible object.
monitoring.begin_input_feedback(input_id)
func show_local_input_feedback(input_id: int) -> void:
	monitoring.finish_input_feedback(input_id)

# Record only when extrapolation is used; still call record_render_target() for every frame's render target.
monitoring.record_extrapolation("server")

# The game decides is_visible, for example a position error above 0.5 m or a screen distance above 12 pixels.
# In `record_correction()` the third argument is connection_id and the fourth is is_visible.
monitoring.record_correction(position_error, rotation_error_degrees, "server", is_visible)

# When the call site has optional fields, prefer the options form to avoid misusing positional arguments.
monitoring.record_correction_with_options(position_error, {
	"rotation_error_degrees": rotation_error_degrees,
	"connection_id": "server",
	"is_visible": is_visible,
})
```

## Custom events and manual logs

`track(event_name, properties)` writes one JSON Lines business event to stdout after it
passes the minimum event interval and the global quota. `report()` writes a full session
snapshot immediately once it has reserved one log quota unit, and clears the **interval
counters**. The sliding latency windows are kept, so consecutive p50/p95 values are not
distorted by each report. To observe events in process, connect the
`event_ready(event_name, payload)` signal.

```gdscript
monitoring.track("match_started", {"map": map_id})
var report := monitoring.report()
```

## Local test

```bash
godot --headless --path . --script res://examples/godot/tests/monitoring/monitoring_test.gd
python3 examples/godot/tests/monitoring/run_monitoring_test.py --godot godot
```

The local `SessionMetrics.snapshot()` execution section contains bounded network
tick and catch-up-loop elapsed windows. These are observer spans, not OS CPU
accounting or pure simulate timings; they are not added to periodic reports.
Console timing scope and unavailable capabilities are described in
[the console guide](../docs/console.md#performance-timing-scope).


## Clock observations across synchronization drivers

Session snapshots include `payload.sync_clock` (schema version 1) automatically.
No game callbacks or extra configuration are required. At report time, the active
SDK runtime reads its current local tick and the latest received authority tick.
Typed and legacy Snapshot prediction also expose the matching owner's prediction
frontier. Rollback uses the same owner's latest retained state-history tick.
Snapshot without prediction leaves predicted tick absent. A closed gameplay gate
hides its requested cursor until simulation resumes. Typed requires its global rollback scheduler; native Rollback additionally
requires its synchronizer prediction switch. A disabled scheduler exposes no
prediction frontier. Source ticks are never
borrowed from another Character, map generation or a retired runtime.

The record contains `mode` (`typed`, `snapshot`, `rollback`, or `unknown`),
`prediction_enabled`, `tick_status`, `prediction_status`, nullable `local_tick`,
`authority_tick`, `predicted_tick` and `tick_rate`. `available` means the respective
observation exists; `no_authority`, `no_owner`, `not_ready`, `prediction_disabled`,
`no_runtime`, `server` and `stopped` explain unavailable measurements. A final
retired-session observation contains no live clocks.

Consumers compute signed `local_tick - authority_tick` and, when observed,
`predicted_tick - authority_tick`. These report-time differences are separate
from the existing nonnegative, arrival-time `connections.*.sync.tick_lag`
windows. The authority tick is the latest received/installed state, never the
server's live World clock. Observations measure SDK state, not trusted player
behavior. Existing `owner_motion` remains the Typed-specific motion diagnostics;
its fixed mode label does not describe the game's selected synchronization mode.
Older game packages need an SDK update and rebuild; missing historical clocks
cannot be reconstructed from aggregate lag values.


Upload authentication uses destination-local capped equal-jitter cooldowns.
It does not alter the ten-second collection interval or catch up missed reports.
See the [delivery behavior](../docs/logging.md#automatic-client-error-telemetry)
for queue limits, host-owned renewal and best-effort flush. The registered World
template needs no new calls or settings; rebuilt games receive the SDK policy.

Each admitted monitoring snapshot keeps its own samples, including during
retries. Multiple snapshots can travel in one HTTP request with separate event
IDs. Shared queue capacity, HTTP attempt limits, expiry and account retirement
still apply.
