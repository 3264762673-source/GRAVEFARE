# Performance work attribution

Use this optional capability when a slow tick needs an explanation: which work
ran, how much work it processed, and whether repeated queries or long tasks grew.
Existing monitoring already measures tick/loop timing, backlog, network and client
presentation. This capability adds bounded work histograms and same-tick context.
It changes no simulation, transport, admission or publishing decision.

## Add game work to automatic session reports

Client or server, in the game-owned synchronous code being measured:

```gdscript
var observer := SessionMetrics.instance()
if observer != null:
    var monitor := observer.monitoring() as GameWaveMonitoring
    var started := Time.get_ticks_usec()
    # Run the game's existing synchronous queries here.
    monitor.performance.duration("navigation.query", Time.get_ticks_usec() - started, query_count)
    monitor.performance.add_work("navigation.candidates", candidate_count)
    monitor.performance.gauge("navigation.pending", pending_count)
    monitor.performance.maximum("navigation.longest_chunk_us", longest_chunk_us)
```

`query_count`, `candidate_count`, `pending_count` and `longest_chunk_us` come from
the game. Obtain the current observer at the use site; do not keep an old session's
monitor through departure/rejoin. Missing/disabled monitoring needs no fallback.
The SDK owns collection, reporting, quota and retirement; games add no upload,
flush timer or shutdown callback. These are diagnostic observations, independent
of the three owner-analytics outcome metrics in `custom_metrics`.

Automatic sessions already retain two small worst-scope incidents as described
below. For the separate full eight-record same-tick ring, enable it once on the
current monitor:

```gdscript
monitor.configure({"performance_tick_capture": true})
```

It defaults off. The existing network clock opens/closes the observation scope.
Existing `record_stage(name, elapsed_ms)` calls also contribute duration data;
do not record the same span through both APIs. Work recorded outside an active
tick still enters interval aggregates but is not assigned to an invented tick.
The observed tick ends at the existing after-tick observer callback; later
handlers, publication or rendering may lie outside it. This is not a claim to
measure every callback in a full frame. A report can split interval aggregates
mid-tick; its complete slow record belongs to the interval where the tick ends.

## Small automatic performance incidents

The ordinary `GameSession.start()` caller needs no additional setup. Automatic
monitoring passively retains one worst completed Godot frame hitch and one worst
completed network tick, ranked by absolute elapsed microseconds above the frame
hitch threshold or the tick's existing budget. A later mild incident cannot
replace a worse one. This does not enable the full tick-capture ring above.

`payload.performance_incidents` piggybacks on an existing admitted basic,
diagnostic or explicit report, at most once per 30 seconds per monitor, with at
most two records and 768 additional payload bytes. No separate incident event, timer, probe or upload route is created.
Batch partitioning and preserving an incident from coalescing can change actual
request counts, within the existing shared attempt and byte budget. Healthy samples do not emit an incident section. Pending
worst records survive intervening summary consumption, cooldown, quota/pressure
refusal and insufficient report room. Gameplay send/simulation backlog pauses
new HTTP attempts as well as collection. Queued actual incident evidence excludes
that gameplay-only suspension from its age; count/bytes, ordinary retry limits,
non-gameplay age and close still bound delivery. After a successful local projection they
are consumed once; downstream delivery is still best effort. Each session owns
its own slots and rate deadline.

Recording reuses two fixed record objects and at most eight distinct accepted
duration labels per active tick and per frame interval. It never allocates a
full record per normal tick, sorts stages or serializes JSON on the recording
path. Only an admitted, due report projects up to three largest recorded stages
per incident. The independent byte cap can trim more stage labels, then the less
severe record. `omitted_stage_labels`, `untracked_stage_observations` and
`omitted_records` distinguish stage capture limits, projection loss and incidents
not selected. These are selected worst samples, not a complete trace.

Each record contains `kind`, monotonic `end_us`, `duration_us`, `budget_us`,
`stage_us` and a tick ID for tick records. Stages come from accepted
`performance.duration()` and existing `record_stage()` calls. Tick stages belong
to that observed tick scope; frame stages are spans completed since the preceding
frame sample, including the existing engine process/physics samples. Nested or
cross-boundary spans can overlap. Engine counters are sampled observations, not
a profiler stack, GPU timing or proof that their sum explains the frame gap.
Uninstrumented game work cannot be inferred. Never add an invented attribution.

Local monitoring `snapshot()` also exposes pending worst incidents without
consuming them. An explicit full report cannot reconstruct already consumed
history. The stricter HTTP projection retains incidents before optional work
histograms, omits repeated fixed descriptors and zero omission counters, then trims
secondary stage detail. It preserves one recorded stage per retained incident
before dropping a less severe record; only an even smaller remaining envelope
can force the last stage/record out. Omission counts stay explicit, with absent
omission counters meaning zero. All trimming uses the exact batch envelope. Arbitrary metadata or a smaller configured
batch can still leave no room for an incident; core health and the shared upload
budget remain authoritative.

## Standalone game-owned reporting

For an existing batch/reporting loop, replace a private aggregation helper with
`GameWavePerformanceWindow`:

```gdscript
var profile := GameWavePerformanceWindow.new()

func record_batch(elapsed_us: int, queries: int, candidates: int) -> void:
    profile.duration("query", elapsed_us, queries)
    profile.add_work("candidates", candidates)

func report_batch() -> Dictionary:
    return profile.take()
```

For a game update that runs after the SDK clock observer, use its actual scope:

```gdscript
profile.begin_tick(game_tick)
# Run the existing world update and record its costs/work on profile.
profile.end_tick(game_tick, 1000000.0 / game_tick_rate)
```

Enable these calls only when detailed diagnostics are wanted. Only matched,
completed scopes enter slow records; no clock callback ordering is assumed.
Never call these methods on an automatic session monitor's window.

The game owns this standalone instance's reporting interval. Do not also attach
it to automatic reports or consume a session monitor's window from a game timer.
Worker threads return their measurements; merge them on the main thread after
joining. The collector is not thread safe and never reads Nodes from workers.

## Read the result

Local `snapshot()` and standalone `take()` keep complete bounded observations.
Automatic reports add `performance` only within the remaining default 32 KiB
ingest payload budget, preserving existing monitoring fields and allowing for
sink-added severity and Go JSON escaping/number formatting.

An oversized projection omits older slow-tick records first, then trailing
maxima, gauges, work labels and duration labels until it fits. `report_omitted`
counts omitted records/labels by family and omitted duration observations; it is
distinct from input refusal, ring overflow and total `duration_observations`.
Each retained duration histogram remains complete for that operation. Do not
infer complete work coverage when report omissions are nonzero.

If even the loss-accounted summary header cannot fit, the report omits
`performance` and preserves that window for a later report;
`logging_stats().performance_budget_deferrals` counts these deferrals. Quota
refusal also preserves the full window. A successful projection consumes the
interval once; downstream sink rejection remains best-effort delivery under
existing policy. This prevents added performance data from overflowing an
otherwise valid default payload, but does not repair legacy fields already over
that limit or receiver configurations with a lower limit. No new event type or
upload route is introduced.

- `duration_scopes`: count, total/max microseconds, item count, mean cost per item,
  complete histogram counts and explicitly named `percentile_upper_us`.
- `work`: summed interval increments; do not submit lifetime totals.
- `gauges`: latest observed values, distinct from interval `maxima`.
- `interval_start_us` / `interval_end_us`: process-local monotonic anchors.
- `duration_observations`, `rejected_samples`, `dropped_labels`: measurement
  coverage and refusal, not gameplay success/failure.
- `snapshot_build_us`: elapsed cost to build this snapshot, not all recording,
  serialization, sink or OS CPU cost. Benchmark those paths separately.
- With tick capture enabled: `completed_ticks`, `over_budget_ticks`,
  `incomplete_ticks`, `slow_ticks` and `slow_ticks_dropped`. Each retained slow
  record carries its tick, start/end, budget, duration sums, work and gauges.

Each metric family accepts at most 64 labels, each at most 64 characters using
lowercase ASCII letters, digits, dots and underscores. Names describe fixed
operations, never account/entity IDs, positions or unbounded error text.
Labels containing the existing telemetry redaction terms (authorization, cookie,
secret, ticket, token, password, credential or key) are refused rather than
accepted locally and silently removed by the sink.
Methods return false for invalid samples or label exhaustion. Durations and work
increments must be nonnegative; gauges must be finite. A zero item denominator
produces null cost-per-item, not a fabricated zero.

All accepted duration observations enter fixed histogram buckets; these are not
120-sample sliding-window quantiles. Merge bucket counts and totals across
compatible windows, then recompute quantile bounds. Never average P95 values.
The last bucket uses the observed maximum as its upper bound. Nested scopes and
parallel chunk durations overlap: do not sum them as total tick elapsed time.

At most eight recent completed over-budget ticks are retained. Overwrites and
incomplete/mismatched tick observations are explicit; ordinary ticks allocate no
per-tick record when capture is disabled. Retirement discards a pending partial
tick rather than fabricating a completion. Slow-tick contents have their own
label bounds even when the tick spans several reports.

## Instrument actual work

Useful game-supplied values include query candidates/contact pairs, cache rebuild
count/cost and invalidation reasons, batch dispatch/join/longest-chunk time,
encoding/filtering time, pending-message bytes/age and coalesced/dropped updates.
Record only values owned by the measured subsystem. The collector cannot infer
queue depth, main-thread CPU time or cache savings from elapsed time alone.

Keep host resources in the external load harness: per-process CPU/RSS, genuine
swap-in, background contention and platform availability. Elapsed time is not OS
CPU time; all-thread CPU totals cannot be treated as main-thread utilization.
Neither a local profile nor a microbenchmark certifies hosted player capacity.

Incident-bearing snapshots stay outside replaceable latest-health coalescing, so
a following ordinary health snapshot and a failed older incident retry cannot
erase queued evidence. They retain normal shared queue byte/event admission,
HTTP attempt limits, expiration and retirement; no reserved unlimited queue is
introduced. Ordinary health replacement remains atomic.
