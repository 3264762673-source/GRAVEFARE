# Owner analytics metrics

Use this to show aggregate outcomes to the game owner, such as run earnings or
win rate. Emit observations from authoritative server rules, not client claims.
The current owner analytics page supports these cards for World releases only.
Match releases may declare and emit the same events, but their owners cannot
configure or view the cards there yet.

## Declare what to measure

For each operational question, choose one stable observation unit and moment
in authoritative game rules. Examples: gold earned during a completed ten-minute
run, seconds to a target, or one win/loss value at the end of each eligible
attempt. Limit the release to three metrics and declare only IDs that game code
will emit.

Add a top-level `custom_metrics` catalog to `manifest.json`:

```json
"custom_metrics": {
  "schema_version": 1,
  "title": "Run outcomes",
  "metrics": [
    {"id":"gold_earned","label":"Gold earned","aggregation":"median","format":"integer","minimum_sample":10},
    {"id":"win_rate","label":"Win rate","aggregation":"rate","format":"percent","minimum_sample":10}
  ]
}
```

IDs are unique and match `^[a-z][a-z0-9_]{0,63}$`. The supported aggregations
are `count`, `sum`, `average`, `median`, `rate`, and `median_non_null`;
formats are `integer`, `number`, `percent`, and `duration_seconds`. `rate`
requires `percent` and one 0/1 observation for every eligible attempt. Only
`median_non_null` accepts `null` for an eligible attempt that did not reach
its target. Keep the catalog and the server-emitted observation consistent.

## Record an outcome

In the server handler for a completed eligible run, `server` is the running
SessionServer and `amount` is the server-verified earnings:

```gdscript
var result: SdkResult = server.record_custom_metric("gold_earned", amount)
if not result.ok:
    push_error(result.error.code)
```

Call once at the observation moment chosen above. The SDK supplies the verified
game and release IDs, event ID, and UTC timestamp. Check the returned `SdkResult`; local preview has no managed release
binding and emits no analytics event. Do not hardcode a release ID or emit an
invented JSON schema from game code. For World releases, the owner page can
select only IDs declared by the published release, and a selection has data
only after real server calls are ingested.

## Network observation coverage

Built-in network snapshots distinguish missing collection from measured zero.
Packet/byte totals and rates for a direction are null until its first valid
observation; `send_observed` and `receive_observed` identify that coverage.
Idle intervals after collection starts may report zero. `reset()` clears the
coverage for a new connection. Loss count is null without an explicit observation
in the current interval (`packet_loss_observed`); loss rate also requires a known
receive denominator. A negative loss count does not establish coverage.

Session snapshots additionally contain `transport.traffic.enet_udp` when native
ENet host counters are sampled. These UDP rates include protocol traffic and
are not per-player payload rates. Sampling owns ENet's destructive counter reads;
console and report consumers read the cached interval. WebRTC's public Godot API
lacks portable byte/loss counters, so unsupported values are absent. Existing
WebRTC probe RTT/jitter/age and probe timeouts remain separate from native loss.
Execution snapshots include a nullable `frame_budget_ms` and its source; they do
not infer a target from actual FPS. Final execution reports retain collected
timing after observer retirement.
