# Owner analytics metrics and business events

For individual actions, skip the catalog. Choose a
[client observation](#record-a-client-observation) for UI steps and single-player
activity or a [server event](#record-an-individual-business-event) for verified outcomes.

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

## Record a client observation

In a hosted single-player, World or Match client, call
`GameWave.record_biz_event` once at the point of interest. No gameplay server,
player argument or metric slot is required. For example, in the client scene
script, call this helper after a player serves an order.

```gdscript
func record_order(dish: String, elapsed_ms: int) -> SdkResult:
    return GameWave.record_biz_event("order_served", {
        "dish": dish, "elapsed_ms": elapsed_ms,
    }, {"category": "gameplay"})
```

Use stable names matching `[a-z][a-z0-9_]{0,63}`. Up to 16 flat properties
can use keys matching `[a-z][a-z0-9_]{0,31}`. Strings allow 128 UTF-8 bytes,
numbers must be finite with magnitude at most 1e12, booleans become the
strings `true` and `false`, and nulls are omitted. Never send credentials,
personal data or free-form text. The SDK drops sensitive keys and redacts
credential-like string values. Keep the encoded payload within 2048 UTF-8 bytes.

Optional fields are `category` (default `custom`, also `funnel`, `economy`,
`commerce`, `gameplay`), `result` (default `ok`, also `rejected`, `error`,
`cancel`, `timeout`), `reason_code` (empty by default, up to 64 ASCII letters,
digits, underscores, dots and hyphens) and `value` (default zero, same numeric
limit). The SDK binds the launch, release, channel and account. Client claims
must never authorize rewards, purchases or delivery.

Rebuild and publish to testing. Use a signed-in launch on a supported Host.
Trigger one order and check the returned `SdkResult.ok`. With analytics access,
look for `order_served` on the client source, testing channel and that release.
Keep client and server counts separate. Repeat on public after publishing.
The testing channel does not enable playtime reporting.

Success means locally queued. Delivery runs asynchronously in separate batches
of up to six. After a successful upload, the next batch can use the next
available turn within the shared telemetry budgets. The client allows two calls per second
with a burst of six and 128 distinct names per runtime. Queue pressure, exit
or a change of account, release, channel or destination can discard observations.
The SDK drops a failed business batch and delays the next business upload.
Playtime keeps its own retry and authentication state. Continue gameplay on
any failure and never retry in a loop.

- `BIZ_EVENT_SESSION_UNAVAILABLE` or `BIZ_EVENT_IDENTITY_UNAVAILABLE` indicates
  missing launch support, credentials or binding. Local preview and older
  Hosts may have no route. Upgrading a game alone cannot enable an old Host.
- `BIZ_EVENT_RATE_LIMITED`, `BIZ_EVENT_CARDINALITY_LIMITED` or
  `BIZ_EVENT_QUEUE_FULL` means to reduce frequency or reuse stable names.
- For `BIZ_EVENT_NAME_INVALID`, `BIZ_EVENT_OPTION_INVALID`,
  `BIZ_EVENT_PROPS_INVALID` or `BIZ_EVENT_TOO_LARGE`, correct the input.

Host maintainers must deploy Collector support before advertising
`client_biz_events=true` in the lifecycle context. Enable
`gamewave.biz_event_v1` on the separate destination and any explicit allowlist.
A negotiated Host proxy attaches the signed entry context. Standalone HTTP
integrations require a signed launch and explicit operator configuration
`platform_sdk/client_biz_events_enabled=true`.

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

For a managed World, pass the player received by your server's `save_player`
callback to record a session summary or the outcome of a final save.
For example, after awaiting your save, use
`server.record_biz_event("save_final_save", {"saved": result.ok}, player)`
and return the original save result regardless of event delivery. The SDK
uses the departing player's verified ID, platform and Bot flag. Passing
`null` instead records a server-wide event without player attribution.
The callback must still be running within its deadline and own that player's
departure. A disconnected handle outside this window is rejected with
`BIZ_EVENT_PLAYER_INVALID`. Do not defer the call or look up a replacement
player by account or connection ID.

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
