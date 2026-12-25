# Client diagnostics console

Use the optional `GameConsole` to inspect local output and current diagnostics in
an exported public or internal-test client. It starts hidden; press the backtick key to
open it, then Escape or backtick to dismiss it. Ordinary editor runs,
unmarked exports and dedicated servers do not enable it. Connecting a test
backend or exporting in debug mode alone does not enable the console.

Only the current game's owner, maintainer and editor may use it, in either public
or internal builds. Permission comes from the authenticated platform response;
viewers, ordinary players and unknown permissions stay disabled. Public and
internal clients use the same ordinary capture and presentation after permission.
Internal builds also allow game-owned commands. Neither mode changes server authorization.

## Install in a stable client root

The console uses an opaque dark background so game visuals do not show through the text.

Call before `GameSession.start()`; the SDK starts capture once access is confirmed:

```gdscript
var console: GameConsole

func _ready() -> void:
    console = GameConsole.install(self)
    if console != null and OS.has_feature("gamewave_internal_test"):
        console.register_command("game.status", _game_status, "Show local game status")

func _game_status(arguments: String) -> String:
    if not arguments.is_empty():
        return "Usage: game.status"
    return "Scene: " + name
```

The registered World template already installs it. Repeated installation returns
the current instance. Unmarked exports and server processes return null.
Marked clients wait without a Logger, panel or shortcut until current-game access
is confirmed. Access reuses the existing game-configuration request; games do not
configure role lists or send additional console requests. Unknown permission,
logout, game/account changes and failed reads disable access; revocation closes
the panel, stops capture and clears retained diagnostics and command history.
Membership changes are discovered by existing configuration polling (normally
5 seconds for editable configuration, otherwise 30 seconds, plus request time).
Older backends without the permission field leave the console disabled. Deploy
the matching backend before updating clients. Do not construct it directly.
The stable host owns retirement; exiting removes the Logger and command table.

Host-v2 game sessions query a permission-only projection for the bound game and
release. They never gain configuration editing or receive configuration values.
This requires the MPS scoped-console read contract; an older server's denied
response leaves the console disabled. Scoped replies containing editor authority
or configuration data are rejected with `CONSOLE_PERMISSION_RESPONSE_INVALID`. Permission refreshes remain tied to the
current account/game/session scope, and role revocation clears the console.

## Build and verify the channel

New projects use `gamewave build local --targets` for local exports. The pinned
Worker toolchain adds `gamewave_console` to temporary Web and native client
presets, leaves servers disabled and checks the actual final packs with the
template's standalone validators. It does not edit source presets. This path
supports ordinary diagnostics only: source presets containing
`gamewave_internal_test` fail with `LOCAL_RELEASE_INTERNAL_TEST_UNSUPPORTED`
before import. Follow the project README and CLI help for prerequisites and
complete commands.

Historical projects may retain their game-owned `tools/build_release.py`. Its
`--internal-test` option belongs to that legacy builder and is not a CLI option.
Use the matching historical README and validators when maintaining those builds.
Both console channels use the ordinary permission refresh policy.

Custom builders must mark temporary client presets and validate final packs.
Public and internal clients use ordinary capture and presentation. Build features
select eligible clients and custom-command availability; project settings,
environment variables and URL parameters do not override missing features.
Servers and unmarked source runs stay disabled.

## Commands and local output

Live views show metrics and one compact control hint. Interpretation notes are
available in `<command> detail`, rather than repeated in the default view.

| Command | Behavior |
| --- | --- |
| `help` | List command names; `help detail` includes descriptions. |
| `log` | Read or change local capture; defaults to warnings and errors. |
| `clear` | Clear console history and pending console output, independently of telemetry. |
| `status` | Read current public session/sync state and available frame/RTT summaries; missing observations are unavailable. |
| `session` | Show game/session, World/shard, runtime and room-run IDs from the current public context, plus readiness and resume state. |
| `players` | List the current session's admitted public members, including self: peer ID, display name and join time. Sorted by peer ID; at most 64 entries, with explicit truncation. |
| `room` | Show the current room's ID, mode, phase, revision, host, occupancy/capacity and member Ready/online/team flags; current run phase/map and frozen participant count; whether this client is queued. |
| `net` | Connection status, transport, recovery eligibility, plan revision and support trace ID; observed RTT, input acknowledgement, packet/loss counters and throughput. |
| `sync` | Sync health, authority progress and pause/stall reasons; observed snapshot age/interval, tick lag, interpolation buffer, replay and correction summaries. |
| `perf` | Engine FPS, static allocation bytes, object/node counts; observed frame time, hitches and input-to-feedback summaries. |
| `build` | Installed SDK version, Godot version, OS, rendering method, internal/debug flags, SDK UI language and process uptime. |
| `chat` | Availability and locally cached message count for SERVER, ROOM, RUN, WORLD and MAP audiences. No message content or history request. |
| `interaction` | Current prompt action, enabled flag, block reason, label key and whether confirmation/recovery is pending. No interaction is sent. |

These commands require no game registration beyond `GameConsole.install(self)`.
Run `status`, `players` and `room` after joining to inspect the current client
snapshot. `status` also shows sync mode, last authority tick, progress age,
recovery, pause/stall reasons and input prediction diagnostics. Unknown ticks
and ages use the public snapshot's `-1` sentinel.

All inspection is synchronous and read-only: each invocation reads the current
SDK owners without sending a request or retaining a second roster. `players`
describes this session's visible roster, not every platform user. An empty
roster can mean its initial baseline is still pending. `room` describes only
this client's current room/run, including private rooms it already belongs to;
it does not fetch the public room directory or list other servers. A missing
room view is labeled "not joined or no current snapshot": public snapshots do
not distinguish those cases. No room capability, no session and a non-ready
session are reported explicitly.
Run participant counts are frozen at start, not current online counts. A queued
flag describes this client's current ticket observation, not total queue size.

`net`, `sync` and `perf` read existing monitoring snapshots; they never start
monitoring, call report, reset counters, send a probe or upload telemetry. If
monitoring is disabled or a sample window is empty, observations are unavailable.
Network/sync output is sorted by connection ID and limited to four observed
connections. These can include a disconnected connection retained until the next
monitoring report; they are not a roster. Counters cover the current reporting
interval; latency summaries retain their bounded sliding windows. They describe
only instrumentation that ran: zero recorded loss does not prove lossless
delivery. No packet capture or automatic packet-loss measurement is added.

`perf` FPS is the engine monitor value, not a new timing probe. Static memory is
Godot's tracked allocation count in bytes, not browser memory or total process
resident memory. Engine monitor support depends on the export platform. `build`
describes this client process, not the server's version or the latest catalog.
`chat` counts only already cached messages for currently available scopes; an
unavailable scope never displays stale history. `interaction` describes an offer,
not authorization or a successful game effect; busy can include unknown-outcome
recovery. Missing optional capabilities and non-ready sessions are explicit.

No parameter subscriptions, Storage/leaderboard reads or server-wide room/user
queries are created. Those require their own scope and request lifecycle and do
not belong to these synchronous snapshot commands.

Account IDs, credentials, raw context, game/player data, room data and outcomes
are omitted. Display names are redacted, limited to 128 characters and quoted
with escaped line breaks. Empty quoted IDs mean the public context has no value.
Game-owned health, score and rule state still require a registered `game.*`
command as above; the SDK cannot infer those schemas.

Diagnostic built-ins accept an optional `detail` or `raw` argument. Defaults use bounded summaries; `detail` expands every observation into aligned rows, while `raw` preserves original field names and numeric precision. `clear` rejects arguments; `help detail` lists descriptions. `log` accepts `warnings`, `all` or `off`, or reports its current level without arguments. Game commands use `game.` followed by a lowercase
identifier. Registration returns `ERR_UNAVAILABLE` in public builds, and dispatch
also refuses custom callbacks there. The callback receives the trimmed remainder as one String, with no
quote/escape parsing, and returns a String synchronously. Duplicate registrations,
invalid names and invalid callbacks return an Error without replacing a command.
Dispatch rejects missing/retired targets and non-String results. Keep callbacks
short; arbitrary script bugs, asynchronous tasks and business rollback are not
isolated by this console. Server-changing commands still need game-owned authority.

By default the console observes warnings, errors and stderr after installation.
Use `log all` to include ordinary output, `log warnings` to restore the default,
or `log off` to suppress captured logs. Filtering happens before queue admission
under the collector mutex; it does not change source logging or telemetry. A level
change applies to future observations, retaining already queued and displayed
records. Ordinary output has no type prefix; captured output includes a UTC timestamp. All captured text uses the
existing sensitive-text redaction rules. Source log thresholds still apply;
filtered or earlier output cannot be recovered. Plain text is displayed, with
500 retained records, 256 pending records, 512 characters per message and at most
64 drained records per frame in both client modes.
Overflow is counted. Nothing is written to disk or
uploaded by the console. The top-edge half-screen panel uses a plain `]` prompt. Up/Down browse the last
64 submitted commands and restore the draft on returning past the newest entry.
History is local, redacted, deduplicated for consecutive repeats and never saved.
Tab completes built-in and registered command names; ambiguous prefixes extend
to their common prefix and list candidates. Arguments are not completed.
PageUp/PageDown scroll output. IME composition keeps its editing keys. Search is
not implemented. Labels follow SDK localization in place; changing
language preserves the command draft and history.

## Gate every game input path

Combine `console.blocks_gameplay_input` (when non-null) with settings/chat and
other existing UI gates. It stays true through a neutral frame and until tracked
opening/closing inputs are released. Network and simulation continue running.
`PlayerControls` callers pass the combined condition to `set_suspended()`.
Custom polling sends complete neutral semantic input while blocked, and discrete
attack/skill/interaction callbacks must check the same condition. Preserve
one-shot action counters rather than resetting them to zero. See
[input preferences](../preferences/README.md) for the shared convention.

The template's `client/session_root.gd:gameplay_input_blocked()` is the integration
point for custom input. Keep one owner for mouse capture and aggregate all menus;
closing one panel must not undo another panel's input block. Closing or retiring
the console/host restores a surviving prior focus only while the console still
owns focus. A menu that takes focus keeps ownership, even if it subsequently
releases focus. The prior mouse mode is restored only while the console still
owns focus and the current mode remains the visible mode it set. On Web, re-entering mouse
capture can require another user click. The client InputMap action
`gamewave_console_toggle` gets a backtick default only when the game has not
already defined it; use the game's existing rebinding flow to customize it.

Verify both internal and production exported packs, typing and closing while
moving/firing, overlapping settings/chat, rejoin, host retirement and overflow.
Passing an editor or native-pack fixture alone is not browser/hosted acceptance.

Default inspection commands display aligned plain-text summaries. RTT and frame
times show the latest sample, P50 and P95 with units; bandwidth uses KiB/s and
static memory uses MiB. Missing or unsampled values remain unavailable, never
zero. At most two connections and eight players appear in summaries, with a
continuation hint. Use `<command> detail` for the expanded, aligned diagnostic view. Use `<command> raw` to retain the
original fields and numeric precision.

`help` groups commands by purpose; `help detail` aligns descriptions. Both list
game-registered commands and keyboard shortcuts. `log` shows the current capture
mode and its valid alternatives. Custom command result text is preserved rather
than parsed as SDK diagnostics. Errors identify the problem and next action.

### Performance timing scope

`perf` is local to the process running the console; it does not fetch server CPU.
`Frame interval` measures elapsed time between observed frame callbacks, including
pacing. `Process max` and `Physics max` are Godot 4.7.2's most recently published
approximately one-second maxima, not per-frame samples or CPU percentages. The
process span includes rendering submission/waits; engine subsystems overlap.

In `perf detail` / `perf raw`, `network_tick_elapsed_ms` times the interval between the observer's before/after network
tick callbacks. `tick_loop_elapsed_ms` covers all ticks in that catch-up loop. This
includes simulation and other tick subscribers, not just `simulate()`. Work in
later after-tick/after-loop subscribers is outside the respective span. Replay
uses the existing measured replay duration, exposed as `replay_elapsed_ms` in
`perf raw`; the historical sync field remains `replay_cpu_ms` for compatibility.
These monotonic elapsed spans can include scheduling/waits and must not be added
together or interpreted as operating-system CPU utilization.

Tick windows retain 120 samples, are owned by the session, detach on retirement,
and are read without resetting counters. They are console snapshot observations;
this change does not expand periodic telemetry payloads. Disabled monitoring or
an unavailable network clock produces unavailable spans. Optional OS process CPU
and GPU timing remain unavailable without a supported runtime capability; zero
is never fabricated. No JavaScript evaluation or external process polling is used.

`Render setup` reads the renderer CPU setup duration when supported and positive.
It is only rendering setup, not total render CPU or GPU work. Headless/unsupported
renderers show unavailable; the console does not enable costly GPU timestamp
collection or change viewport measurement ownership.

### Captured log timing

Captured engine logs include their observation time in UTC (`YYYY-MM-DDTHH:MM:SS.mmmZ`). Consecutive identical errors, warnings and stderr messages still waiting in the bounded queue are merged, displaying first/last observation times and the total occurrence count. Messages changed by credential redaction are not merged. Already displayed records are not rewritten; later occurrences start a new record. This is SDK callback time, not remote server event time. System clock adjustments can affect timestamps.

Queue overflow reports the first/last discarded observation times and discarded message count after older queued records; new messages remain discarded until the loss marker is drained. This counts logs, not network packets. `clear` and teardown reset pending records and loss accounting.

### Reading status and sync

`status` is a readiness/health overview with round-trip latency and frame interval, plus pause, stall, prediction exhaustion and error reasons. `sync` shows sampled state age, sampled tick lag, time since observed authority progress, and interval correction counts (including visible corrections) and sampled correction distance in game world units. Absolute authority ticks remain in `sync detail` and `raw`. The no-advance timer resets on legitimate pauses; it is not snapshot age or time spent in STALLED. The stall threshold in detail is configuration, not elapsed time.

Each diagnostic summary explains its observation scope. `unavailable` means not observed or not applicable, never a measured zero. P50/P95 describe collected samples, not a fixed two-minute window. Unknown state codes remain visible rather than being guessed healthy. HEALTHY means progress is observed; STALLED means a progress timeout; PAUSED is intentional; RECOVERING restores the connection; UNKNOWN is not yet observable. These states do not guarantee rendering quality.

### All summaries

Run `info` for one read-only view of status, network, synchronization, performance, session, players, room, chat, interaction, build and log-capture mode. Sections reuse the individual command summaries, including scope explanations and unavailable values. `info detail` expands all sections; `info raw` retains diagnostic fields. Values are gathered sequentially on command execution, not continuously refreshed or an atomic cross-system snapshot. No game commands or network requests are triggered.

### Typography

The console bundles Roboto Mono under the SIL Open Font License (see `console/fonts/OFL.txt`) and uses 13px text for output, command input and prompt. Diagnostic columns use padded labels with separate widths for summary and detail views. Non-Latin text may use engine fallback fonts; arbitrary player names are not guaranteed fixed-width.

### Live diagnostic views

With the console open, enter `perf`, `sync` or `net` to open a live summary.
The view reads the current local owners immediately and then once per second,
replacing the displayed summary in place. It performs no catch-up refresh burst
after a delayed frame and sends no network requests or monitoring reports.
Press `q` to stop refreshing and return to command input; the console stays open
and continues blocking gameplay. Holding `q` does not insert repeated characters
into the returned prompt. Other command editing is suspended while watching;
PageUp/PageDown still scroll the view. Escape/backtick hides the console but
keeps the command refreshing once per second in both enabled client modes.
While hidden, gameplay input resumes after the normal release fence,
and `q` remains a gameplay key. Only `q` in the open, focused console exits the
live command; console/host retirement also stops it. A menu taking focus keeps
ownership of its keys.

Captured logs continue entering the existing bounded history while the live
view is displayed. On exit, the latest view is retained once alongside that
history; intermediate refreshes never create history or command-history entries.
Missing, disconnected or replaced session owners are resolved afresh on each
refresh and remain explicit. `perf detail`, `perf raw` (and the corresponding
`sync`/`net` forms) remain one-shot diagnostics. Other commands, including `info`,
remain one-shot. Games require no installation or input-gating changes.


### Compact lag evidence in the live views

The same `perf`, `sync` and `net` commands refresh once per second, including
while hidden; `q` still exits only while the console is open. No new game calls,
network probes or telemetry reports are introduced by console reads; those reads
do not reset sampling intervals.

- `perf`: `Local work` names Process, Physics or Replay when measured elapsed
  work exceeds the configured `Engine.max_fps` frame budget or a known native VSync refresh budget. With a 60 FPS cap
  that budget is 16.7 ms; a 30 FPS cap uses 33.3 ms. A slow frame without matching
  work evidence says `CPU/GPU cause unknown`. Without a known rendering cap,
  measured simulation tick duration and backlog still reveal tick overload;
  the display does not infer a target from actual (possibly degraded) FPS. This is evidence of local work pressure, not proof of CPU
  saturation: engine elapsed spans can include waits. `Frame interval` and
  hitch counts expose frame scheduling problems. Tick/replay P95, local
  sim/wall, current/maximum tick backlog, local World sim/wall and World send
  queue P95 appear together. Named simulation/encoding stages remain in detail.
- `sync`: separate `sdk_player` and `world` rows show sequence, local/authority
  tick, no-update age, signed synchronized tick-age estimate, unobserved sequence
  steps, stale/duplicate count, apply P95 and receipt-to-draw P95. Draw wait over
  40 ms is highlighted as scheduling pressure, not GPU presentation delay.
  No update for 3 seconds is highlighted with `cause unknown`; this display
  threshold does not change session health or its configured timeout. Sequence
  gaps are not packet-loss proof. Input ACK wait is visible at the top; per-stream
  input age/rejection and send counters remain in detail/raw. Summaries show at
  most two known streams; detail/raw at most four, with truncation/omission counts.
- `net`: local composed-peer **inbound** queued packets/bytes, per-peer ENet RTT,
  RTT variance and protocol loss estimate accompany existing throughput counters.
  In a managed World, these estimates follow the Player's confirmed connection
  across network changes. While a replacement is pending, a Player without a
  confirmed connection has no transport estimates. Missing values do not mean
  zero latency or zero packet loss.
  RTT >=250 ms and estimated loss >=1% are evidence flags, not a root-cause
  classifier. Non-ENet transports can have unavailable native counters; never
  substitute zero. This inbound queue is not an ENet retransmission queue.

Remote server CPU/sim-wall is not sent to the client by these observations:
`perf` explicitly says `Remote server unavailable`. A low **local** sim/wall
cannot establish server overload. Compare server telemetry separately before
attributing remote update stalls to server execution versus network delivery.
Multiple problems can coexist. These displays add no automatic cause label,
CPU/GPU percentage claim, or remote telemetry RPC. Opening a console cannot
repair clock recovery; that is a separate SDK change.

### Missing values and collection coverage

Default views omit inapplicable CPU/GPU, remote-server and empty connection blocks.
A missing measurement is never zero. Generic traffic/loss fields in monitoring
snapshots are null until observed; an observed idle interval remains zero.
A zero loss count requires an explicit loss observation. Native ENet host UDP
throughput is sampled once per second by its owner, includes protocol overhead,
and is labeled separately from game-side packet observations. Console reads do
not consume or reset counters. A replaced host starts with no sample. ENet mesh mode has no ordinary host
counter; its host traffic is omitted while remote-peer metrics remain available.

WebRTC views show existing probe RTT, jitter, sample age and probe timeout rate
plus open-channel buffered bytes and native receive queue depth. Probe timeout
includes endpoint scheduling and is not native packet loss. Godot's public
WebRTC interface does not expose portable native byte/loss counters: those
unsupported values remain absent rather than showing zero. Tiny positive
durations are retained instead of rounding to zero. Stream receive-gap P95
helps compare player State and World delivery independently.

## Unified delivery dashboard

`perf`, `sync` and `net` are aliases for the same compact one-second live view.
The view combines local frame/work/tick pressure, RTT, measured loss when
available, typed profile/ready status and per-stream delivery observations.
Existing `detail` and `raw` commands retain their scoped diagnostic output.

`ready` is the live generic delivery handshake, while `typed` is the selected
State/Controls profile. Enabled connections wait for shared initialization and
never select a legacy profile because of a slow handshake. Profile 7 supports WINDOW_ACK State/recovery and unacknowledged
Controls. Only observed stream traffic/ACK counters establish actual use.
ACK tx/rx count accepted feedback entries, not UDP packets or gameplay saves.
Complete batch acknowledgements and selective feedback have separate telemetry
counters. Counts are connection-lifetime totals and disappear on peer retirement.
TX retry ratio is retransmitted data fragments / all successfully submitted data
fragments on this endpoint; no submissions means unknown. Receiver counts cannot
reveal remote retransmission rate. Retries, gaps, missing fragments and WebRTC
probe timeouts are not physical packet loss; unsupported loss stays unmeasured.
Snapshot size is the reassembled delivery payload size, after caller encoding or
compression, not raw gameplay objects or an IP packet. Channel idle is time since the last complete receipt; reassembly time excludes
transit before the first received fragment. Neither is end-to-end message age.
Telemetry adds the same payload-free `delivery.peers` records, including actual
ready/profile, stream mode, counts, pending age and message size. Opening the
console does not reset these counters or change packet sending.

Channel rows show first/retry packets and bytes, received packets/bytes and duplicate ratio, packet/byte retry ratios, confirmation, selective missing feedback, timeout/eviction ratios, and ACK RTT mean/P95/jitter. Custom channels use the same view. UNRELIABLE channels hide ACK-derived fields; absent measurements display `—`. Counters are connection totals, not per-second rates.

Native reliable channels display `RELIABLE` and native submission/receive counts. Their native retransmission and duplicate counts remain unknown; window confirmation, missing-fragment, expiry and ACK RTT fields are hidden.

### Prediction history health

The compact `perf` / `sync` / `net` dashboard includes the typed owner's live
prediction reason and remaining history in ticks and milliseconds. `STOPPED:
history expired` means local prediction has lost its usable baseline; it is not
merely a high network latency warning. `frame_budget` means replay work reached
its per-frame bound; `dependency` means prediction is paused on a dependency.

`sync_clock.prediction_health` carries the same observations in telemetry:
`history_limit_ticks`, `history_used_ticks`, `history_remaining_ticks`,
`history_remaining_ms`, `baseline`, `paused`, and `reason`. Usage includes the
requested prediction frontier, so a request for the next tick can exhaust the
window one tick before a local-tick-only calculation would suggest.

`history_expirations` counts expiry episodes for the current predictor owner.
`history_recovery_pending` and `history_stopped_ms` stay live without replay
callbacks. `history_last_recovery_ms` ends only when a successful replay publishes
a post-authority interval, not when a checkpoint merely arrives. These timings
use the local monotonic clock. Owner retirement resets them; missing timings are
null, not zero. Replay resumption does not prove visible movement: idle input,
collisions, and presentation remain separate owner-motion metrics.

### Trace State freshness across endpoints

For a diagnostic build, set the following in the game's `project.godot` before
starting both endpoints:

```ini
[gamewave_sdk]
diagnostics/state_pipeline=true
```

The default is off. Telemetry `delivery.peers[peer].state_pipeline` then contains
bounded per-connection observations for `generated`, `staged`, `submitted`,
`received`, `applied`, `prediction_installed`, and selected `rejected` reasons.
Each records the source tick, map epoch, endpoint-local tick and monotonic time.
`submitted` means all initial fragments were accepted by the native send API;
it is not a wire-transmission or remote-delivery timestamp. Its `queue_ms`
measures local SDK staging to this boundary. Submission tracing covers window
State/recovery streams; native reliable legacy sends are not represented.

Compare connection IDs and map epochs first. A SHA-256 fingerprint correlates
the encoded envelope at staging, native submission and complete reception without
changing the wire protocol or retaining an extra State payload. `applied` and
`prediction_installed` inherit this fingerprint only when the latest received
envelope has the same tick and epoch; deferred work may have no fingerprint.
`applied:history_window` means decoded State was too old to provide a usable owner
baseline. Receipt and application are therefore distinct from prediction recovery.
A fresh receipt without an installation observation requires inspection of the
manifest, recovery-floor and lifecycle/dependency gates; it does not by itself
prove a transport failure. The trace is diagnostic, not a complete packet audit.

At most 64 peers, 32 recent events per peer and 512 pending submission identities
are retained. Counters and last-stage observations survive ring eviction within
a connection; disconnect/reset clears them. `omitted` counts peer-cap omissions and pending-identity evictions; the event ring
is a sliding last-32 view.
Hashing runs only when enabled. Do not compare monotonic times across machines
or interpret SDK queue time as network RTT. No State contents or recipient nonce
are included. These observations use existing telemetry and add no console spam.

### Local processing pressure

The compact `perf`/`sync`/`net` view compares local work P95 against the target
frame budget and shows replay P95 time, replayed ticks and replay budget hits.
Replay hits use `owner_motion.prediction_reasons` since the last telemetry report;
they are not connection totals or a per-second rate. No observations display a
dash. Replay distributions retain their existing bounded metric windows.

`Local pressure` reports observed work exceeding the target frame budget,
simulation backlog, or replay budget hits. These are elapsed-time observations,
not OS process CPU accounting. Slow scheduling and old authority requiring long
replay can also trigger them. A history-expired prediction is not proof of CPU
saturation; compare State age and history remaining. Absence of a warning is not
a guarantee of healthy CPU or receive queues. Existing execution and owner-motion
telemetry supplies these values; games need no additional integration.

The default dashboard summarizes delivery bytes and the packet-weighted retry ratio across channels for the displayed peer. It retains prediction history and local pressure. Delivery rows use exact registered channel keys, without State/World categories or inferred business tick ages. Detail shows each channel's observed idle and reassembly times. Use `perf detail` (also `sync detail` or `net detail`) for per-channel counters. TX/RX totals are connection counters, not bandwidth rates; retry is not network loss. Unknown component counters leave totals unknown.

When experimental adaptive WINDOW_ACK feedback is enabled, `perf detail` adds a
single line for measured new-progress ACK wait, effective reorder wait and retry
wait. These are local scheduling/completion feedback measurements, not network
RTT. Missing ACK-wait samples display `—`; compact perf stays unchanged.


### Transport packet receipt diagnostics

When both endpoints support packet receipt reports, the registered transport automatically measures data attempts and ACK packets independently. No State/World-specific integration is needed. Read `delivery.peers.<peer>.packet_receipts` in telemetry or the unified `perf` / `sync` / `net` console; detailed output includes late, duplicate and unclassified packet counts. `rx` describes packets this endpoint received; `remote_rx` is the peer's report about this endpoint's sends. `report_age_ms` must accompany remote statistics. Unknown capability or a zero eligible denominator is unavailable, never zero loss. Native reliable packets, connection probes, reports themselves and traffic outside registered unreliable/window-ACK transport are excluded.

Each native-accepted transmission attempt receives a number: data repairs and repeated ACKs receive new numbers. Duplicate counts therefore mean repeated delivery of the same numbered packet, not semantic ACK repetition. ACK retransmission volume remains in the existing feedback counters. Failed local submissions do not consume sequence numbers. A cumulative report every second includes the sender's frontier, so a completely missing trailing packet can be observed even when no later data arrives. Reports are not ACKed and a lost report is covered by a later one.

A sequence gap is counted only after a 1000ms reorder grace from first evidence of that sequence. Late arrivals correct gaps still in the 4096-entry window. Retired gaps remain historical; arrivals older than the window and overflow without enough observation time are unclassified. These are connection-total delivery observations, not a rolling physical-network loss estimate. Transport queues, process scheduling and network loss can all produce gaps or late arrivals. Remote reports can themselves be stale or dishonest; they do not authorize gameplay or release delivery credit. The extension preserves scoped reconnect isolation and old peers continue using the preceding data envelope. It adds nine bytes per numbered packet and one 190-byte report per second per connected peer, excluding native framing; the packet budget reserves those nine bytes.


### Delivery traffic rates

`perf` shows per-peer data TX/RX in decimal Mbps and packets/s. `perf detail` adds ACK TX/RX rates. Telemetry reports the same values in `payload.delivery_traffic` rows keyed by `peer`, with `data_tx_mbps`, `data_rx_mbps`, `data_tx_packets_s`, `data_rx_packets_s` and equivalent `ack_` fields. `sample_ms` and `interval_ms` identify the monotonic sample end and actual elapsed interval.

Rates update once per second independently of console reads. Before the first interval, `available=false` and the console shows a dash; measured idle is zero. Reconnect resets the sampler. Data includes unreliable, WINDOW_ACK (including repairs), and native-reliable submitted frames; RX includes duplicates. Counts include Delivery framing but exclude native retransmissions, UDP/IP/DTLS/SCTP overhead, handshake, probes and receipt reports. They are SDK traffic rates, not physical NIC bandwidth.
