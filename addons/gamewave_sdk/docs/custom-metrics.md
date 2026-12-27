# Owner analytics metrics and server business events

To capture individual actions, skip the metric catalog and go to
[Record an individual business event](#record-an-individual-business-event).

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

## Record an individual business event

Use a managed World or Match server running an SDK with
`SessionServer.record_biz_event`. After upgrading the SDK, rebuild and publish
the game to the testing channel. No feature flag, `custom_metrics` declaration
or owner metric slot is required. Events appear only when game code calls
the method. Local preview has no managed binding.

In the server script that resolves a steal attempt, call this helper once
after verifying the outcome. Pass the listening server and its current player.

```gdscript
func record_steal(server: SessionServer, player: GamePlayer, protected_nest: bool) -> SdkResult:
    return server.record_biz_event("steal_egg", {"area": "nest"}, player, {
        "category": "gameplay",
        "result": "rejected" if protected_nest else "ok",
        "reason_code": "TARGET_PROTECTED" if protected_nest else "",
    })
```

Use lowercase letters, digits and underscores for a name starting with a letter
(64 characters maximum). Omit the player for a server-wide event. The SDK adds
the release and session IDs, player attribution, event ID and timestamp. Use
`category` to group events as `funnel`, `economy`, `commerce`, `gameplay` or
`custom`. For a currency flow, put the amount in `value` and a stable source
or sink in the properties.

The SDK prepares the release binding when it loads the managed context and
when the listener becomes ready. Reporting uses that in-memory binding. If
it is missing or incomplete, the call returns `BIZ_EVENT_IDENTITY_UNAVAILABLE`
without reading a file or queuing an event.

The call validates and snapshots the event immediately. Success means queued.
One background writer serializes events in order and writes one JSON line per
event. Keep gameplay independent of analytics. Do not retry rejected events in
a loop or use the result as a purchase receipt.

Use up to 128 stable event names per server and 16 flat scalar properties per
event. Keep string values within 128 UTF-8 bytes and omit personal data and
credentials. The server allows 200 calls per second with a burst of 400.
An exhausted budget returns `BIZ_EVENT_RATE_LIMITED`. A full queue rejects the
new event with `BIZ_EVENT_QUEUE_FULL` at 512 outstanding events, including the
current write. Oversized input can return `BIZ_EVENT_TOO_LARGE` immediately.
The writer drops any final JSON line over 2048 UTF-8 bytes, including escapes.

`server.biz_event_stats()` reports outstanding work in `pending` and local
losses in `dropped` (queue full, writer startup failure or final size check).
Stopping the server closes admission and lets the writer finish in the
background. While a previous writer drains, a replacement can receive
`BIZ_EVENT_QUEUE_FULL`. Final engine shutdown waits for the writer, so a
stalled stdout reader can delay process exit. Forced exit can lose events.

To verify, trigger one success and one rejection in a newly published test
session. Check the returned `SdkResult` for each call. Look for two
`gamewave.biz_event_v1` records with `name=steal_egg` in the server logs.
With analytics access, confirm two distinct event IDs for the same game and
release in `gamewave.game_biz_events_v1` using `event_name = 'steal_egg'`.
Queue counters do not confirm ingestion. These events have no dashboard card.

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
