# Configurable byte delivery

Use `GameSession.transport` on clients and `SessionServer.transport` on servers for
custom snapshot bytes. SDK typed State uses this capability when both endpoints enable it; games keep
their existing State/Controls/simulate contract. ENet and WebRTC share the same
SDK protocol. No custom native library is required.

## Enabled by default before constructing sessions

Byte delivery, adaptive WINDOW_ACK feedback and WebRTC overload protection are
**enabled by default**. Client and server projects need no settings to enable them.
The equivalent explicit settings in `project.godot` are:

```ini
[gamewave_sdk]
delivery/enabled=true
delivery/adaptive_feedback=true
delivery/webrtc_overload_protection=true
; Optional: safe IP MTU budget, not an automatically discovered path MTU.
delivery/mtu=1200
; Optional typed State/Controls encoding on the negotiated new path.
delivery/compression="zstd"
```

`SessionTransport.is_enabled()` reports the local choice captured at construction.
Changing the setting does not switch a live endpoint; recreate the sessions and
connections. `configure()` returns `ERR_UNAVAILABLE` while disabled. `send()` also
returns `ERR_UNAVAILABLE` until the peer's scoped delivery handshake is ready;
use `is_ready(peer)` before sending window/unreliable traffic; native reliable channels only require the native connection.

With `delivery/enabled=false` explicitly set on both endpoints, typed State keeps the
preceding profile and its original transport. Unused delivery MTU/compression
settings do not participate in typed-channel startup validation while disabled. With the setting omitted or true, State and
custom World streams share SessionTransport connection initialization. The selected
mode is fixed by configuration: a slow handshake never selects the old path.
State still validates its catalog/schema and connection identity. The client starts its
10-second negotiation wait on the first successful connection of that
`MultiplayerPeer`, or at setup for an already connected peer. The server starts
its own wait at `wait_for_peer`. A valid Delivery echo on the same link before
the first deadline allows up to 20 seconds total on that side. At 10 seconds,
a server still waiting for READY can repeat its validated WELCOME once.
A full reliable queue returns `ERR_BUSY` without accepting the message.
The server waits 500 ms before trying again within the same deadline.
Retries never reset either clock. Disabled Delivery and missing confirmation
receive no extra time. Refusal blocks entry immediately and uses only the
remaining time in the current interval to deliver the error. Expiry reports `SYNC_NEGOTIATION_TIMEOUT`.
Transport connection failures and incompatible profile errors remain separate.
Rebuild and deploy matching client and server exports together.

Custom World snapshots remain game-owned. When enabled, use only `send()` on
this delivery owner; before `is_ready(peer)` it returns `ERR_UNAVAILABLE`. Skip
that stale snapshot and publish the next current one when ready. Do not fall back
to a different RPC while waiting. A game may retain its old RPC only for explicitly
disabled mode on both endpoints. ACKs remain asynchronous and never gate the next
snapshot publication. The scoped nonce and minimum packet budget checks are retained.

This option includes unreliable fragments, configurable windows, asynchronous
ACKs and selective repair. It does not enable the poll prototype, diagnostic
observers, a 300ms WebRTC lifetime, or the experimental tail-probe proposal.
Observed fast repair can increase traffic and CPU and has shown latency
regressions; enablement alone is not performance or weak-network acceptance.

## Project defaults and explicit API overrides

The precedence for each supported parameter is **explicit API value > project
setting > built-in default**. Connection settings and stream policies retain
their scopes; there is no new start-option dictionary or hidden global mutation.

```ini
[gamewave_sdk]
delivery/enabled=true
delivery/mtu=1200
delivery/compression="zstd"
delivery/time_window_ms=1500
delivery/batch_window=32
delivery/retry_ms=200
delivery/max_message_bytes=262144
```

Immediately after obtaining `GameSession.transport` or `SessionServer.transport`,
before registering channels or yielding to connection/handshake work, override connection defaults:

```gdscript
var transport := session.transport # On a server, use server.transport.
var status := transport.configure_transport(1400, "zstd")
if status != OK:
    push_error("Delivery transport configuration failed: %s" % status)
    return

var policy := DeliveryPolicy.new() # Captures project defaults for stream fields.
policy.batch_window = 16           # Explicit override; time/retry remain inherited.
policy.max_message_bytes = 262144
var world_channel := transport.register_channel("bloody.world", policy)
if world_channel == null:
    push_error("World channel registration failed: %s" % transport.registration_error)
    return
```

`configure_transport()` retains both captured defaults. Passing only an MTU
retains compression; `configure_transport(-1, "zstd")` changes only compression.
The sentinel `-1` means omitted MTU, and an empty string means omitted codec.
MTU `0` is invalid, not omitted. Invalid overrides fail atomically. Once the first
capability budget is offered, changed connection options return
`ERR_ALREADY_IN_USE`; an identical call is harmless. Create a fresh delivery owner for different connection options (for example,
reload the session host scene); reusing the same host keeps its frozen options. Parameter overrides do not
bypass `delivery/enabled=false`.

Every field in the policy table below reads its same-named
`gamewave_sdk/delivery/<field>` project setting when `DeliveryPolicy.new()` is
called. `mode` uses enum integers (`0` unreliable, `1` window ACK, `2` native reliable). Explicit field
assignments win, including `bytes_per_second=0` overriding a positive project
rate. `configure()` copies the resolved policy: changing the policy or project
settings later cannot mutate an active stream. Invalid policies do not partially
replace existing settings. Existing explicit game assignments still override
project defaults; remove an assignment when that field should inherit.

SDK State/recovery retain window ACK and Controls retain unreliable semantics.
Existing `delivery/state/time_window_ms` and `delivery/state/batch_window` keys
remain more-specific project defaults for those SDK streams; otherwise they use
the common policy defaults. SDK stream setup retains its existing retry interval
cap at the selected State time window. The connection codec API supplies the default for newly configured channels, including custom World bytes. Explicit policy compression overrides it. Previously registered channels retain their copied codec.

## Whole-message channel compression

All three modes share one SDK codec: application encoding -> message compression ->
fragmentation -> reassembly -> bounded decompression -> `received(peer, bytes)`.
`received` always supplies the original application bytes. Zstd is enabled by
default on delivery-enabled connections; the delivery mechanism itself remains
opt-in. `delivery/compression` accepts `"none"`, `"fastlz"` or `"zstd"`.

```gdscript
var policy := DeliveryPolicy.new()
policy.compression = DeliveryPolicy.Compression.ZSTD
var snapshots := session.transport.register_channel("game.world", policy)
# Application-encoded bytes; do not compress them again in game code.
var status := snapshots.send(peer, encoded_snapshot) if snapshots != null else ERR_UNAVAILABLE
```

`DeliveryPolicy.Compression.INHERIT` (the default policy value) resolves the transport default
at registration. Explicit `NONE`, `FASTLZ` and `ZSTD` override it. Policy copying
and same-name conflict checks include the resolved codec. Changing the project
setting or transport default does not mutate already registered channels.
Both endpoints can select different send codecs; each frame identifies its actual
codec and original byte length. All new endpoints decode all three codecs.

Messages smaller than 256 bytes and messages whose compressed payload is not
smaller use the raw codec. A fixed five-byte envelope records codec and original
length. Application capacity remains 256 KiB, exclusive of that envelope. Sender
checks the original size before compressing; receiver checks the declared size
before allocation and requires exact decoded length. Unknown codecs, malformed
lengths and expansion beyond the channel limit never reach business callbacks.
The 1 MiB shared flight credit and global staging/reassembly limits are unchanged;
actual framed bytes consume credit and memory. Compression is not a latency guarantee.

Typed messages on the enabled path now serialize once without an inner compressor.
Disabled legacy typed encoding is unchanged. Custom World encoders may remove
their own compression when adopting this API. Existing precompressed byte formats
remain valid opaque payloads; use `NONE` to avoid redundant compression work until
the application encoding and decoding are migrated together.

This is a new enabled delivery wire revision (`GWDM3`, `GWDH3`, `GWDR2`, typed
profile 10). Upgrade and rebuild both endpoints together. Old framing is rejected,
not passed through as application data; a mixed-version handshake cannot become
ready and may report the existing typed negotiation timeout. There is no automatic
fallback to a previous enabled protocol. Native reliable delivery still has no SDK
ACK/retry layer. Do not confuse transport ACK/reassembly with codec or business acceptance.

Delivery byte/message-size counters describe the encoded envelope and compressed
payload seen by the delivery engines, not the expanded application object. Retry
caches retain the encoded message, so repair does not recompress each fragment.

## Register a logical channel on both endpoints

**Connection channel budget:** One `SessionTransport` owner accepts at most
**8 logical channels** across the entire connection (names up to 48 UTF-8 bytes;
registering a 9th distinct channel fails with `ERR_OUT_OF_MEMORY`). When Typed
MoveSync (`EntitySync`) is enabled, the SDK reserves **5** of those channels
internally (`sdk.reliable`, `sdk.state`, `sdk.recovery`, `sdk.controls`, and
`sdk.installation`), leaving at most **3** logical channels for game-owned
streams. Legacy `_move_*` MoveSync does not register `SessionTransport`
channels, leaving all 8 available. Multiplex related game message types (for
example with a message-type header inside one channel) instead of allocating a
separate `SessionTransport` channel for every gameplay subsystem.

In client code after `GameSession.start`, use `session.transport`; in server code
following `SessionServer.start`, use `server.transport`. Both return the shared
`SessionTransport` for that engine multiplayer host. Register the same key and
policy on each endpoint before sending:

```gdscript
var world_channel: TransportChannel

func bind_world(transport: SessionTransport) -> void:
    if world_channel != null and world_channel.received.is_connected(_on_world):
        world_channel.received.disconnect(_on_world)
    var policy := DeliveryPolicy.new()
    policy.mode = DeliveryPolicy.Mode.WINDOW_ACK
    policy.time_window_ms = 1500
    policy.batch_window = 16
    world_channel = transport.register_channel("world.view", policy)
    if world_channel == null:
        push_error("Channel registration failed: %s" % transport.registration_error)
        return
    world_channel.received.connect(_on_world)

func _on_world(peer: int, bytes: PackedByteArray) -> void:
    if peer != 1: return # Client receiving authoritative World bytes.
    # Decode, validate and apply the game's schema here.
```

On the server, send an encoded snapshot to one admitted peer:

```gdscript
var status := world_channel.send(peer, encoded_snapshot)
if status != OK:
    push_warning("World publication was not staged: %s" % status)
```

A server receiving gameplay input still verifies `server.player_for_peer(peer)`.
Delivery readiness does not establish admission. `OK` means an owned copy was
staged, not delivered, installed or saved. Native reliable mode does not use the
SDK window ACK implementation.

Registration copies the policy. Repeating an identical registration returns the
same handle, while a conflicting policy returns null and `ERR_ALREADY_IN_USE`.
Names are existing wire keys, not native ENet/WebRTC channel numbers; endpoint
registration order does not matter. Handles retain connection sequence ownership.
Unbind `received` when a receiver retires or is replaced; do not unregister/reset
wire state to recycle a name. A disconnected connection rejects sends until ready.
The SDK retains this shared owner while a client session, authoritative server or
physical Typed Runtime uses it. Closing the last session, stopping the last
server/Runtime, or removing its host detaches routes and retires channel handles.
Another live lifecycle on the same engine API keeps its owner alive. Logical
receiver stop/restart preserves the physical Runtime's transport and wire state.
After session/server retirement, obtain its new `transport` and bind channels
again; handles from a retired owner reject sends. Games add no cleanup loop.
Configuration during scene readiness is supported; the SDK defers an internal
mount while the SceneTree root is still initializing its children. A private lifecycle
notification lets the metrics observer finish before transport counters clear,
including SceneTree shutdown; this does not depend on sibling exit order. Routing retains the original engine API even
when separate subtrees explicitly share it. Failed entry mounts release their
reserved singleton and transport user before returning null.
`cancel_pending(peer)` cancels only
window-mode work and preserves sequence numbers; native reliable messages cannot
be canceled this way. `submit` and `submitted` provide optional native-submission
correlation, not a remote receipt or installation acknowledgment.

The `delivery` property, `SessionDelivery` class and global received/send API remain
compatibility entries to this same owner. New integrations use registered channels;
there is no additional public pump, poll owner or physical channel to integrate.

## Choose a delivery mode

- `DeliveryPolicy.Mode.RELIABLE`: native ordered delivery. After both endpoints
  advertise receive-repair support, retain original fragments until cumulative
  ordered-byte receipt. Receive-side overflow can then retransmit the missing
  original sequence instead of blocking all subsequent messages. The unchanged
  peer limits include retained originals (1 MiB and 256 messages). After selection
  each stream works on its first 32 messages. A longer prefix already sent during
  fallback advances as receipts arrive. Repairs back off up to 4000 ms from an
  initial delay of at least 250 ms (adapted within 250–4000 ms from at most one
  un-retransmitted cumulative receipt sample per ACK on delivery time, retaining
  a backed-off floor across new messages until an unambiguous receipt arrives so
  high-RTT links and path jumps converge without bursts or announced pauses
  distorting pacing) and use at most two fragments per peer pump, within the
  existing 32-fragment total limit. Client receive-gap expiry pauses while a
  resumable World UDP route is probing or replacing its physical socket, and
  receives one bounded 2500 ms post-resume floor per gap.
  Legacy fallback frees admission capacity on native acceptance without requiring
  SDK receipts or retries. Neither mode skips missing sequences, evicts required
  staging or turns a transport receipt into a World
  departure, game effect, Storage save or typed State installation confirmation.
- `DeliveryPolicy.Mode.WINDOW_ACK`: cache outstanding batches, send asynchronous
  selective ACKs and repair only missing fragments. New batches do not wait for
  previous ACKs. The oldest cached batches are evicted when either the time or
  batch-count window is exceeded. Delivery after eviction is not guaranteed.
- `DeliveryPolicy.Mode.UNRELIABLE`: no ACKs or retransmission cache. Unsent staging
  and partial reassembly remain bounded. Submitted bytes are released immediately.

Messages are unordered in the window and unreliable modes. A transport ACK means complete reassembly,
not that the game accepted the message. Typed State keeps its separate scoped
installation confirmation. Lifecycle, authorization, business events and durable
writes retain their existing contracts; use neither mode for guaranteed events.

## Window and repair parameters

Configuration is copied; changing the caller's policy does not change a live
stream. `configure` returns `ERR_ALREADY_IN_USE` after a stream has acquired live
state. Use a new stream identifier or a new connection to change its protocol.

| Property | Default | Meaning |
| --- | --- | --- |
| `time_window_ms` | 1500 | Local outgoing age and incomplete incoming assembly deadline; 50–30000ms |
| `batch_window` | 32 | Latest N batch sequence numbers per peer/stream; 1–256 |
| `retry_ms` | 200 | Minimum no-feedback timeout; observed selective feedback can repair earlier |
| `reorder_grace_ms` | 50 | Delay before reporting an observed incomplete batch |
| `reorder_batches` | 3 | Reserved compatibility setting; unobserved sequence gaps do not trigger feedback |
| `max_message_bytes` | 262144 (256 KiB) | Maximum application payload before compression and after decoding; at most 262144 bytes |
| `bytes_per_second` | 0 | Optional fixed framed-byte rate; zero disables shaping. The smallest positive stream rate applies to the peer |
| `max_inflight_bytes` | 1048576 (1 MiB) | Shared unacknowledged byte credit across window-ACK streams |
| `native_buffer_bytes` | 2700 | Observable WebRTC buffer threshold; minimum configured stream limit applies |

On the server, the optional rebuilt native provider can expose a connection-wide pending-send
sample, including provider staging and SCTP retry work but excluding current
in-flight bytes. Delivery reads that association once before submission, on its
existing owner. A temporarily unavailable supported query pauses submission;
it is not treated as an empty queue. Clients always retain their original
channel-buffer observation, even when their local provider exposes the optional
query. Client diagnostics and telemetry do not invoke it either. Stock server
providers retain the same channel-buffer fallback. Upgrading only the SDK does not reveal a stock
native provider's hidden SCTP queue; the matching native artifact must be staged
through the Runtime Host/provider release process. Games need no new call.

The sample is conservative while transmit work exists. Data retained only for
gap-ACK revocation does not count as pending work once the stack has no transmit
work, even before cumulative ACK releases those bytes.

This is a submission threshold, not a hard memory cap or latency guarantee.
One accepted packet, transport control traffic, or flight becoming retry work
can exceed it. Busy work retains the existing staging, expiry and retry rules.

Batch windows count logical message sequence numbers, not individual fragments.
Intermediate ACKs never keep an obsolete older sequence alive. Names are at
most 48 UTF-8 bytes; the session owner accepts at most 8 logical channels (including SDK channels). Total cached payload
and reserved reassembly space is capped at 4MiB per peer. Fragment payload size is calculated from the negotiated packet budget minus the
70-byte connection header and actual encoded fragment header (including the
UTF-8 stream name and Variant padding). Final data and ACK packets are checked
against that budget; there is no fixed 600-byte fragment size.

Feedback is batched every 50ms. Changed feedback is sent promptly; unchanged
feedback is repeated no faster than 250ms or the estimated feedback interval. Complete batches receive selective ACKs;
incomplete batches report received-fragment bitmaps after the configured grace.
Fast bitmap repair covers only missing fragments below a positively acknowledged
later fragment. Unconfirmed trailing fragments may still be in transit and use
the bounded sender timeout instead. A suspended fast-repair pass cannot sweep
into that trailing region. Tail loss may therefore take longer to recover than
a positively observed middle gap, without blocking new batches.
A sequence gap alone never requests repair: batch IDs are assigned in staging,
and a skipped ID may belong to a batch that was never transmitted. An entirely
lost batch remains eligible for repair until its window expires, subject to
the typed State replacement rules below.
Later batches do not shorten the grace of an observed incomplete assembly.
Feedback timing includes ACK batching, endpoint scheduling and local queueing;
it is not a pure network RTT measurement. Retransmitted batches are excluded from
the timing estimator. Before a timing sample exists, repair uses a conservative
600ms estimate, bounded below by `retry_ms`.

Fixed per-second shaping is disabled by default, including its burst-token gate.
Set a positive `bytes_per_second` only when an explicit rate cap is wanted.
Zero does not disable unacknowledged-byte credit, native backpressure, bounded
message/reassembly memory, or the bounded work performed by each pump. It does
not promise unlimited network capacity or bypass ENet/WebRTC congestion handling.

Unacknowledged bytes share a per-peer credit window. Full credit keeps new
payloads in SDK staging instead of adding native packets; publication itself
never waits. Already charged missing pieces retain a repair opportunity.
Evicted payloads leave only bounded credit metadata until acknowledgement or
the local deadline.

A 1500ms cache window is not a 1500ms end-to-end delivery guarantee. Native
WebRTC buffered bytes are checked before submitting additional data; unknown
buffer metrics remain unknown, with SDK byte pacing and bounded caches still
active. SDK eviction cannot retract bytes already admitted by a native peer.
With delivery enabled before connection creation, Godot's unordered 1ms sentinel is mapped to zero native retransmissions, while
the SDK owns repair and expiry. Explicit non-sentinel lifetimes and ordered
channels retain their existing options.

## Typed State configuration

When both endpoints enable delivery and negotiate the new profile, ordinary State and
recovery payloads and installation results use WINDOW_ACK, while current Controls
and repair requests use UNRELIABLE. Before starting a session, set
`gamewave_sdk/delivery/state/time_window_ms` and
`gamewave_sdk/delivery/state/batch_window` in `project.godot` to override the
1500ms/32 defaults. Both values are validated. State application retains all
existing map, Visit, visibility-period, recovery-floor and tick checks.
State publishes fresh baselines until a scoped installation result is received.
Only the common delivery window caches and repairs their encoded bytes; normal
State publication does not wait for either transport or installation confirmation.

The new typed profile is selected only after bilateral delivery capability.
A server accepts preceding profiles only when delivery is explicitly disabled. A game switching custom World RPCs to this interface must update both
endpoints together.


### Shared credit default

`gamewave_sdk/delivery/max_inflight_bytes` in `project.godot` overrides the
initial `DeliveryPolicy.max_inflight_bytes` value for newly constructed policies,
including SDK State/recovery and game-created World policies. With the setting
unset the default is 1048576 bytes (1 MiB). Explicit per-policy assignments still win;
changing the setting never mutates an existing or configured policy. Normal
policy validation applies. The effective shared peer limit is the smallest
limit among configured window-ACK streams, so raising only a World policy
otherwise leaves a smaller SDK State/recovery limit in force.

This is a tuning control, not a universal recommended larger window. Larger
credit can admit more bytes into an opaque transport queue; it does not impose
an end-to-end packet deadline or solve WebRTC congestion by itself.

After the receiver's reorder grace, a partial bitmap that adds acknowledged
parts schedules repair of the remaining parts on the next pump. There is no
additional sender `retry_ms` wait. Duplicate/subset masks do not rearm it; new
progress during an existing repair coalesces for one ACK interval (50 ms).
Completing a transmission round consumes its pending hint. Completely unseen
batches and lost repairs without new bitmap progress still use the RTO path.

ACK feedback cooldown starts only after the native send API accepts the ACK.
A backpressure rejection leaves that feedback pending for the next ACK interval.
An accepted ACK packet can still be lost by the network and remains subject to
periodic feedback; this is not confirmation that gameplay installed a State.

The observable WebRTC buffered amount does not include every SCTP socket or
in-flight queue. A zero value cannot establish an empty end-to-end path. Local
time/count expiration cannot withdraw packets already accepted by the transport.


### Repair before initial fragmentation completes

An initial batch can fill the peer credit window before all its fragments have
been submitted. The SDK can repair already submitted, unconfirmed fragments
without waiting for full initial submission. A new partial bitmap identifies
holes below its highest confirmed fragment; absent evidence uses the existing
RTO and peer backoff. Repair reuses the original credit and shares the existing
32-accepted-fragment pump budget. Repeated feedback cannot resend the same
partial-flight fragment before its repair cooldown. Initial submission and full
ACK eligibility remain separate from repair progress.

Existing flight-credit retention and batch expiration remain unchanged. No
window, TTL, transport reliability or wire format is changed. A burst may still expire
when latency, loss or capacity leave insufficient time; this is bounded recovery,
not guaranteed delivery. A partial-flight repair invalidates RTT sampling for
that batch just as a repair after complete initial submission does.

A rejected partial-flight submission ends that pump immediately, as a rejected
ordinary submission does; it does not trigger another same-pump send attempt.

A partial-repair send callback cannot reenter data scheduling for the same peer
incarnation. Existing nested ACK feedback and other peers remain independent.

Timeout repair of a partially submitted batch also waits for each outstanding
piece to reach the current RTO since its first accepted submission. Later pieces
do not inherit the age of the first piece. Bitmap-backed hole repair keeps its
existing eligibility and retry cooldown; TTL and credit limits remain unchanged.

## Connection diagnostics

Set `gamewave_sdk/log_modules` to a dictionary with `typed_handshake` and
`delivery_handshake` set to `debug` to trace connection initialization. These
passive events include send results, receive stages, scope rejection categories,
local elapsed time and readiness. Connection identifiers are hashed; payloads
and raw nonces are excluded. Repeated stages are bounded to three records per
peer/reason, with a 256-key owner limit. Typed timeout records remain visible.
Input boundary diagnostics also distinguish malformed fields, unknown entities,
and controller mismatches under the same bounded debug policy. These are SDK
output logs, not an additional telemetry upload route.

Delivery readiness proves a scoped 72-byte unreliable hello exchange, not typed
admission or gameplay readiness. Opt-in typed profile 9 uses a 32-byte probe in compact reliable HELLO/WELCOME
messages. Disabled legacy profiles retain their 24,000-byte capacity probe. Typed
negotiation deadline expiry reports `SYNC_NEGOTIATION_TIMEOUT`. The server
identifies whether it still needed HELLO, Delivery confirmation or READY.
`SYNC_PROTOCOL_UNSUPPORTED` denotes an unsupported-profile refusal or a failed
confirmation send; inspect its stage and reason instead of assuming incompatible
versions. Published older packages can still report deadline expiry under the
previous `SYNC_PROTOCOL_UNSUPPORTED` code.

## One ACK owner per channel

Call `send(peer, channel, payload)` after configuring that channel. The protocol
handles fragmentation, selective/batched ACKs, cache release, retry backoff and
window eviction; callers do not implement ACK handlers or retry the same bytes.
A successful send means staged, not delivered. State and custom World snapshots
use the same implementation. State baseline installation remains an application
result on `sdk.installation`; it uses WINDOW_ACK like any other byte channel and
has no separate resend timer. Transport receipt alone never proves installation.
This change uses typed profile 10; rebuild matching client/server exports together.

Per-channel diagnostics expose first transmissions, retransmissions, received and
duplicate fragments, submitted/confirmed batches, selective missing observations,
unconfirmed expiration/eviction and unsent discard. `ack_rtt_ms` includes mean,
P95 and successive-sample jitter; retransmitted batches are excluded because
the acknowledged copy is ambiguous. RTT includes receiver scheduling, reassembly
and ACK batching. A missing fragment report can reflect reordering; a missing ACK
can reflect lost feedback. Neither is an unconditional network packet-loss rate.
Unreliable channels have no ACK RTT or confirmation ratio. Telemetry carries
shallow `delivery_channels` rows with `peer` and `channel` identifiers.

### Counter denominators

All channel counters are connection totals and reset when the peer is forgotten.
`first_sent`/`retry_sent` and `first_bytes`/`retry_bytes` count successful native
submission of data fragments. Bytes include the delivery fragment header, excluding
the outer connection scope and native transport headers. Retry ratios divide
retries by all transmitted data packets/bytes. `duplicate_ratio` divides duplicate
fragments by received data fragments. Confirmation divides completed ACKs by fully
submitted batches; live pending batches remain in the denominator. Expiration and
eviction ratios divide unconfirmed discarded batches by batches with at least one
submitted fragment, including partial sends. Unsent discard and explicit cancellation
are separate counters. Zero denominators are null; ACK-only metrics are null/empty
for UNRELIABLE channels. Selective missing observations can count a continuing hole
again as new bitmap progress arrives; they are feedback observations, not unique
packet loss. ACK RTT jitter is the mean absolute difference between successive
unambiguous samples in the most recent 120-sample window.

## Native reliable channels

Configure the same named channel on both endpoints before sending:

```gdscript
var policy := DeliveryPolicy.new()
policy.mode = DeliveryPolicy.Mode.RELIABLE
policy.max_message_bytes = 262144
var status := delivery.configure("session.events", policy)
if status != OK:
    return
status = delivery.send(peer, "session.events", payload)
```

RELIABLE uses ENet/WebRTC native reliable ordered channel zero. Logical channels
share that underlying channel and can experience head-of-line blocking; they are
not independent SCTP streams. See [delivery modes](#choose-a-delivery-mode) for
the staging limits and negotiated receipt rules. `max_message_bytes` and the
observable native buffer threshold apply. WINDOW_ACK lifetime, batch window,
retry and byte shaping are separate. Reliable delivery ends at disconnect.

`send()` may return `ERR_UNAVAILABLE` before native connection or after a terminal
reliable failure, `ERR_BUSY` when staging is full, or `ERR_INVALID_PARAMETER` for
invalid payload sizes. A rejected message has not been enqueued. Successful
enqueue is not an application receipt. Configure the channel on both endpoints
before sending; an unknown channel is rejected.

Enqueue is permitted once the native peer connects. First native submission waits
for the ordinary delivery HELLO and either repair capability or a 500 ms legacy
grace after HELLO confirmation. New peers normally select repair immediately;
old peers receive the same native payloads after the bounded grace.

With repair selected, missing cumulative receipts back off retransmission from
250 ms up to 4000 ms. Only an advancing receipt restores the initial interval;
duplicate receipts do not. Each original has a 30-second receipt budget from
its first complete native submission. On a live connection the session can
pause delivery when the admitted Player reports a hidden game or OS suspension.
A visible window or canvas keeps receiving updates even when it loses focus.
The separate [inactivity deadline](session.md) keeps running.

If the application stops before it can report, the sender uses the existing
two-second repair advertisements. After six seconds of silence, the remaining
gap stops consuming the 30-second budget. An unconfirmed original still fails
with `RELIABLE_ACK_TIMEOUT` after at most 90 seconds outside reported pauses,
or five minutes on a World UDP route that negotiated automatic recovery.
This limit starts at first submission. It does not extend the 30 seconds
of active service or the bounded staging capacity. Both endpoints must
use the updated SDK to protect pending messages in both directions.
Repeated gaps, retries and late receipts cannot restart either limit. The same
checks run before releasing an original, even before the first resumed frame.
The receiver's separate gap budget is described below.

While waiting for a silent receiver, the server holds back routine typed
publication. Missing advertisements alone never pause foreground client
input or recovery requests. Accepted reliable messages keep their queue limits.
Unrelated ordered work can still return `ERR_BUSY`. Native disconnects retire
the peer immediately. Legacy native-only connections retain their submission
and capacity behavior.

Ordinary typed lifecycle progress retains one latest unsubmitted frontier while
earlier `sdk.reliable` work awaits receipt. It cannot fill the shared reliable
queue merely because the client stopped processing. An entity lifecycle or
other ordered event still flushes preceding progress before that boundary;
genuine capacity rejection remains explicit. Games keep their existing calls.

An accepted typed event can still be waiting for presentation after the client
acknowledges its arrival. If the observer skips the event tick, its cursor needs
a newer ordered lifecycle watermark. During the event's 120-tick lifetime,
the server can send one such update every six authority ticks for the same map
epoch and Visit even while byte receipts are missing. One isolated event allows
at most 20 extra updates. At 32 outstanding `sdk.reliable` messages the server
coalesces further periodic updates until capacity returns. Existing permission,
revocation and expiry checks still apply. A full window, missing baselines or
downstream loss can still prevent timely presentation.

For 5000 ms from the first complete fallback submission on a connection, the
sender keeps submitted originals in unused staging space. They do not count as
pending work or cause retries during fallback. Timely capability selection
makes them eligible for ordinary receipt and repair, with one 250 ms interval
for receipts before replay. The deadline does not slide. If a new enqueue needs
the space, the sender releases the optional history first. Expired or reclaimed
originals cannot be reconstructed. A detected receive hole still follows the
failure policy below. Disconnect clears all history.
The wire framing, native reliability, compression and existing typed admission
checks are unchanged. Window lifetime, batch window and window byte shaping do
not apply to these reliable messages.

A forward message or fragment hole is different from an old duplicate. Duplicates
remain harmless. With negotiated repair, a known hole reports `RECOVERING` through
the owning GameSession while original fragments are retried. Advancing authority
State alone cannot clear this condition. The hole retains one 5000 ms frame-service
budget: each poll charges at most 250 ms across browser suspension, and later
packets, duplicates or partial fragments do not renew it. The receiver remembers
the highest rejected sequence, without buffering its payload. If message 3
arrives before 1, replaying 1 alone leaves the stream in recovery. Message 2
and a replay of 3 must also arrive in order. Each complete original advances
the cursor and gives the next known missing message its own 5000 ms allowance.
Recovery ends when the cursor passes the highest rejected sequence.
The budget is not a wall-clock promise while
the engine is paused, nor an inactivity timeout for otherwise idle channels.

The same budget permits a late opposite-direction capability advertisement.
At exhaustion, a hole without repair fails with `RELIABLE_STREAM_GAP`; a hole
with negotiated but unsuccessful repair fails with `RELIABLE_RECOVERY_TIMEOUT`. GameSession emits
its existing `on_failed` result and requires re-entry. SessionServer removes only
the affected peer through its ordinary departure path. Pending departure keeps
the fault scoped and defers its notification until delivery is unfrozen. There
is no silent sequence skip, accepted-message eviction or automatic infinite
reconnect loop. Old peers themselves do not gain these new checks, and pure
native `@rpc` payloads outside SessionTransport are not reconstructed.

On Web, an exact engine `Buffer full! Dropping data.` receive-ring error instead
fails the current client session with `WEBRTC_RECEIVE_OVERFLOW`. The existing
`on_failed` result requires a fresh entry; SDK byte replay cannot certify native
RPC state sharing the ring. This guard also operates without custom SDK byte
channels or telemetry uploads. It does not restore an old relative countdown or
confirm application side effects. Engine logging does not identify the channel,
so a custom Web host with multiple live client scopes conservatively invalidates
each active WebRTC client scope. Retired observers cannot fail a replacement.
The SDK send or receive that observes overflow stops even if a callback replaces
the connection. While departure is pending, observed overflow blocks SDK
delivery but defers notification until service resumes on that connection.
During `on_failed`, both health queries already report UNKNOWN.
The main-thread service consumes the error; already dispatched native callbacks
are not rolled back. Native ENet/WebRTC providers are not classified by this Web
engine error. Rebuild the Web client to obtain this guard, and update senders for
receipt backoff and progress pacing; neither change requires a new wire format.

Receive-repair counters describe SDK retransmissions, complete messages and
known recovery/failure state. Native retransmissions, native ACK latency and
application side effects remain outside this receipt. A reliable byte receipt
does not confirm a Storage save, World departure or game effect. Reconnects start
a fresh scope; this API does not persist messages across connections.

### Experimental adaptive feedback

Set `gamewave_sdk/delivery/adaptive_feedback=true` in project settings, or assign
`policy.adaptive_feedback = true` before `delivery.configure(channel, policy)`.
It is enabled by default and applies only to WINDOW_ACK. Set the project setting
or policy field to `false` to disable it. Configuration is copied;
explicit policy assignments override project defaults. No wire-format change is
required and either endpoint may enable it independently.

Completion or 4096 newly received bytes can advance ACK submission, with a 10 ms
minimum attempt gap and a 25 ms periodic opportunity. Engine frame scheduling and
native backpressure may delay acceptance. ACK packets retain the 16-entry and
negotiated byte caps; new data never waits for an ACK. Contiguous partial receipt
can release credit early. A partial bitmap exposing holes waits from each hole's
actual observation time, not the batch's first packet. Only holes filled before
missing feedback was successfully submitted train the reorder estimate. Its
smoothed delay plus four variations is bounded by the configured reorder grace
and 200 ms (or the configured grace if larger), and by the message lifetime.

This does not alter the 1 MiB default credit, message/batch lifetime, retry
backoff, native buffers, MTU, compression or transport/poll settings. Do not use
feedback delay as network RTT or classify expiry as link loss.

Telemetry adds per-stream `adaptive_feedback`, `effective_retry_ms`,
`reorder_grace_ms`, `reorder_samples`, `partial_feedback_deferred`, and
`ack_wait_mean_ms`/`ack_wait_max_ms`. Wait samples cover newly acknowledged progress
only, from pending progress/completion to native ACK acceptance; periodic repeats
do not inflate them. No samples means null. Peer `feedback` contains accepted ACK
packets/bytes (inner framing), rejected ACK submissions, pending feedback bytes
and current in-flight credit. Counters are scoped to the peer incarnation and
reset on retirement. The compact console is unchanged; `perf detail` shows the
adaptive wait estimates for enabled streams. These are diagnostic observations,
not guaranteed scheduling deadlines or network RTT measurements.


## ENet typed State under delayed feedback

Ordinary typed State uses the existing coverage key to coalesce pending
snapshots. A newer snapshot with identical coverage also suppresses routine
retries of an older completed submission. The original bytes still count
against credit until acknowledgement or expiry. A full credit window retains
its repair path. Initial fragments, required baselines, ordered messages and
custom World snapshots keep their delivery semantics.

Several snapshots can be in flight during a healthy round trip. With at
least three outstanding snapshots and no complete ACK progress for the
current retry interval, ENet normally spaces new starts by 50 ms. If
complete ACKs and independent unreliable traffic stopped together, the
return path may be impaired while the recipient can still receive State.
For up to two seconds after the last covered ACK, spacing can shorten to
30 ms while outstanding credit stays below both 128 KiB and one quarter
of the connection limit. The sender cannot tell simultaneous loss and
buffering apart from return-path loss during silence. The extra updates
can therefore take longer to clear if the downlink is also backed up.

When the return path recovers before State catches up, the sender can
space new starts by 100 ms to let queued packets clear. This trades fewer
updates during recovery for faster catch-up. Two signals can trigger it.

- After at least 200 ms of silence, unreliable messages have resumed for
  at least 100 ms while ACKs remain stalled. This requires prior State
  feedback and recent return traffic. The hint lasts at most 1.5 seconds
  from resumption and ends on complete ACK progress.
- After a gap, a very late complete ACK can still cover old State. This
  starts its own interval of up to 1.5 seconds. A fresh sample ends it
  early. During the first 100 ms of a return burst the sender keeps the
  ordinary 50 ms spacing so a brief rush of old ACKs can clear. The two
  intervals can run consecutively.

ACKs release credit as usual. Neither signal retracts packets already sent
or guarantees a faster first update. Existing flight, credit, packet and
per-pump limits apply.

Within the window pump, ACKs keep their independent budget. Pending short
unreliable messages (up to 512 framed bytes) get the first data turns before
bulk traffic, leaving an ordinary turn in the 32-packet budget. The native
reliable pump remains separate.

With an explicit per-peer byte rate, a short may wait for one fragment of an
already started batch. This covers initial progress after a partial ACK, even
before any retry, and due repairs both before and after the initial submission
finishes. The sender checks the actual fragment charge and available credit.
It does not hold back shorts for a fragment that even uninterrupted refill
cannot fund before expiry. When both fit, the short still goes first.

After a protected send a waiting short gets priority over further repairs.
A partial ACK can still protect the immediate continuation after a repair.
Only successful data submissions spend tokens. The default has no fixed
byte rate.

Games keep their existing State and Controls
calls. ENet requires no WebRTC provider setting or new wire negotiation.

## Optional WebRTC overload protection

Short responses share the connection's existing native queue limit. When that
queue is observable and a short unreliable message is waiting, bulk
WINDOW_ACK/unreliable data leaves enough headroom for the largest waiting short
packet's actual framing, up to 512 bytes, instead of
consuming the last space before short packets or feedback. A queue at its limit
still blocks every packet; an unavailable supported observation still stops
submission. An empty queue can admit one full packet even with a smaller
configured threshold. A native-busy stream yields to sibling streams once per
pump, including after a blocked partial repair; the existing data/probe turn is
retained. The reservation ends as soon as the last queued short packet is
accepted, so idle short channels do not reduce bulk capacity. Eligibility is
sampled once per pump from the current peer's bounded outgoing windows and
updated on staging, pruning, cancellation and short submissions. The 512-byte
classification includes padding, stream keys and the 79-byte numbered envelope
for stable eligibility across negotiation. Packets that fit only with the 70-byte
legacy envelope use the ordinary turn. Reservations use the actual frame size.
Admission reads at most 64 stream maxima without rescanning payloads or querying
the native queue again. Smaller short packets do not reserve the full 512-byte
eligibility limit. When the last
short submission releases headroom, blocked streams get one retry within the
same pump's remaining packet, rate and unique-credit budgets. Real full queues
still block; ready state fragments do not wait an extra pump merely because the
temporary reservation has ended. No message gains reliability or a longer expiry. Games keep their
existing channels and policies; rebuild the sending game export with this SDK.

Native pending observations can lag synchronous sends on the worker thread.
Only connections using the selected server SCTP pending-queue provider retain
a conservative submission floor while an eligible short packet waits. Within
that process frame it is raised by native observations and locally reserved
packets. Reliable data, unreliable data and feedback share it; a rejected
send refunds its unchanged reservation. Reentrant observation, release or
submission retains the newer conservative floor until release or the next frame,
so an old failed send cannot subtract from a newer budget. The next process frame starts from the current
native observation, so drained bytes do not become permanent debt. Unsupported
and failed queries retain their original behavior. Client and stock-provider
channel counters keep their previous admission behavior without frame reservations;
the association capability check does not take a second pending-byte sample.
On the selected server SCTP queue, eligible short packets get a first turn
before bulk data and partial repairs. The first pass visits each stream once
in rotating order and selects only its next packet under the existing stream
order. It uses the same rate, credit and native admission checks and can spend
at most 31 of the 32 accepted data slots, leaving a regular scheduling turn
for data or repair. Feedback and reliable traffic retain their existing turns.
When no short packet waits, bulk data also keeps the original native admission
behavior. Final short submission, cancellation or expiry releases the reservation;
actual observed full queues still block every mode.
This bounds a synchronous
burst under a soft pre-submit threshold; it does not bound externally queued
traffic or turn the native snapshot into an atomic queue capacity guarantee.
Handshake and receive-repair receipts keep their existing independent control
paths; the shared floor applies to SDK data and WINDOW_ACK feedback. A queue
observation that retires or replaces the connection, API or backend cannot submit
a packet or charge the replacement connection. Pending short eligibility is read
after observation, including cancellation or staging inside a callback.

Connection-wide overload protection is enabled by default. These are the
equivalent explicit settings in the game's `project.godot`:

```ini
[gamewave_sdk]
delivery/max_inflight_bytes=1048576
delivery/webrtc_overload_protection=true
```

The credit setting defaults to 1 MiB even when omitted. The protection switch
is **on by default**; set it to `false` to disable protection. Advanced callers may call
`SessionTransport.configure_webrtc_overload_protection(true)` before transport setup;
the project setting supplies its initial value. Live changes return `ERR_ALREADY_IN_USE`; same-value calls are idempotent. Ordinary games need no additional configuration, with no
additional channel callbacks or ACK handling.

Only WebRTC peers and WINDOW_ACK messages use this estimated-debt strategy. ENet peers on the
same mixed server, UNRELIABLE messages and native RELIABLE delivery do not consume
this estimate. Native libraries, reliability settings, buffers and poll
behavior are unchanged. The 1 MiB hard credit is independent of maximum message
size and the adaptive submission budget; it is not a bandwidth reservation.

Normal sending also observes the estimated submission budget before overload
entry. Its target floor is 4 KiB; protection retains its existing 8 KiB floor.
Fresh confirmations replenish normal allowance. Only a multipart first pass
started within normal budget may continue its next unsent pieces, within the
unchanged hard credit; repairs and probe-started messages cannot borrow this
allowance. Partial ACKs do not erase an unfinished first-pass witness. A blocked
data stream yields to other streams while retaining its next data probe turn.
ACK and non-WINDOW_ACK traffic remain independent of this estimate.

Protection requires old outstanding data
and a sustained shortfall of acknowledged bytes relative to actually submitted
unique fragments, after a two-second startup observation. Unsent producer demand
is diagnostic only. The age threshold adapts to application feedback; this cannot
distinguish physical network delay from delayed application polling.
Unconfirmed submission age survives payload expiry and sequence-window eviction,
so a fast producer cannot hide a stalled peer by replacing old batches. Timely
feedback still suppresses overload entry on healthy high-delay links.
New protection also requires current pending work or recent traffic. Retained
debt alone cannot turn an idle connection into overload. A new activity period
gets its own age bound, so one lost, expired message does not prematurely throttle
the next healthy message. Continuing publication and pending window credit keep
the same activity period even when sequence eviction removes older payloads.
Admission checks the pruned previous window and recent traffic before adding a
new message. An idle gap can therefore end the old activity period even if no
delivery pump ran during the gap; queuing first cannot hide the idle boundary.
Retained estimates and late-ACK proof remain available.

Generic channel messages remain independent during protection. Typed State and
recovery internally replace only not-yet-started messages with identical entity
coverage, observer view, map epoch, Visit, lifecycle revision and entity periods.
A pending recovery baseline remains owned by delivery until ACK or expiry, so
repeated simulation ticks do not churn its sequence number or submission proof.
Disjoint entities, installation receipts and custom channel messages never replace
one another merely because they share a stream. Replacing a waiting State keeps
its scheduling position. Submitted or partially submitted messages remain subject
to the existing time/batch windows. Sequence identifiers stay unique and a replaced
message never emits `submitted`. Games add no keys, retry loops or callbacks.

All protected channels share a connection submission budget. Selective ACKs
release only confirmed fragments; ACK traffic bypasses the data budget. Over-budget
probes are spaced at least 250 ms in normal/protection and 100 ms during recovery. Fresh
pending messages precede old completed-message repairs; partial initial messages
still finish coherently. The hard unique-fragment credit and observable native
buffer gate apply to every data submission. No active-message target can prevent
an otherwise eligible fresh probe.

A timely first-attempt ACK starts recovery; three distinct timely fresh batch
ACKs restore normal sending without waiting for historical debt to retire. Without
fresh ACK evidence, the conservative timed recovery path remains. Healthy confirmed
traffic gradually replenishes a lowered budget in normal mode. Expiration never
proves the native queue drained: historical submission debt and authenticated late
receipt handling are retained within bounded history. Each peer retains at most
4096 fragment records and 4096 duplicate-receipt keys; empty batch receipt records
are removed immediately. The estimated debt is capped at 4 MiB, and submission
records expire after ten seconds without another attempt, even if gradual
retirement has insufficient tokens. Capacity eviction, saturation and idle expiry
count as retired bytes, never confirmed delivery or released window credit. Late
ACKs release retained estimates; forgotten receipts cannot create confirmation
or timing evidence. An accepted copy of an already confirmed fragment can retain
an estimate after a reentrant send; its later duplicate ACK only releases that
estimate. It cannot refresh the no-progress clock or count confirmation twice,
including after the bounded deduplication key is evicted. First confirmation of
a repaired fragment still counts as progress. These bounds describe SDK bookkeeping, not the size or drain
state of the native SCTP queue. Native reliable messages retain their own bounded
staging and observable-buffer gate; they do not acquire the WINDOW_ACK controller.

The per-peer `webrtc_flow` snapshot contains debt, budget, feedback floor,
`confirmed_offered_ratio` (producer demand), `confirmed_submitted_ratio` (unique
submission feedback), entry threshold, replacements, transitions and retired bytes.
`active_limit` remains a compatibility recovery-stage indicator, not a hard fresh
message gate. The record is empty for unaffected peers. These byte ratios are
heuristics rather than packet-loss measurements; feedback timing includes receiver
scheduling and is not pure wire RTT.

For ordinary typed State on a WebRTC peer with overload protection enabled,
the SDK keeps publishing current snapshots locally. With three or more State
batches awaiting feedback, it coalesces unsent snapshots of the same coverage.
It can start another batch when a flight slot opens or 180 ms has elapsed since
the last accepted start. The remaining fragments can follow immediately within
the existing byte credit and native queue limits. A newer snapshot of the same
coverage suppresses routine retries of an older completed submission. Initial
baselines and recovery use their existing delivery policy. Games using typed
State get this behavior through their existing integration.

While this State window is full, the server coalesces same-revision lifecycle
progress. Once earlier reliable work is confirmed, it can flush the latest
tick if the 150 ms pacing interval has elapsed. The same timer applies to
the event updates allowed during missing byte receipts. A change of scope
or another ordered message flushes pending progress immediately before that
boundary. When State feedback opens a slot and no earlier reliable work is
pending, the next process frame can flush without waiting for the timer.

This option can reduce persistent overload but does not guarantee low latency
under severe loss. Transition latency can be worse than normal sending. Validate
with the game's traffic, message sizes and configured windows before enabling it.



When bilateral native receive repair is active, `receive_repair` identifies that
branch and retry counters measure SDK original-fragment repairs. They do not
measure hidden SCTP/ENet retries or physical packet loss. Cumulative byte receipts
remain separate from gameplay acceptance and durable save confirmation.

### Reliable delivery during World UDP route repair

When an admitted World UDP route has no bound socket, awaits confirmation or
has stopped receiving validated heartbeats for 3 seconds, `SessionTransport`
reliable delivery keeps accepted originals in its bounded queue and pauses
submission to the UDP route until validated contact returns, instead of filling
the UDP replay suffix with duplicates. `WINDOW_ACK` and `UNRELIABLE` channels
use unreliable datagrams and never enter the reliable replay suffix. Other peers
continue independently. This does not change receipt deadlines or
`SessionTransport` queue limits.

**Raw engine reliable RPC boundary:** World UDP Resume keeps a hard per-peer
unacknowledged reliable replay suffix capped at **2048 frames** (256 frames in
SDK versions before `1.5.30`) or **1 MiB** of framed bytes (including each
13-byte frame header). Raw engine `@rpc(..., "reliable")` calls bypass
`SessionTransport` and **do not receive its 3-second silence backpressure**:
continuing to send raw reliable RPCs while the peer is suspended in the
background appends every frame directly to that replay suffix. Overflowing
either limit fails closed (`ERR_OUT_OF_MEMORY`) and immediately retires and
disconnects the peer. On SDK `1.5.30+`, overflow emits a `WARN` `native_enet`
log event (`event="udp_backlog_overflow"`) with `role`, `peer_id`, `generation`,
`backlog_packets`, `retained_bytes`, `packet_bytes`, `silence_ms`,
`physical_bound`, `awaiting_confirmation`, `unreachable`, and `leaving`. On the
server, retiring the peer closes the Visit as usual, and when the route is
unreachable at overflow time the server also requests an eligible temporary
re-entry seat before retiring the peer (a live route skips that seat). Send
periodic overwritable state over `@rpc(..., "unreliable_ordered")` or
`SessionTransport` (`WINDOW_ACK` / `UNRELIABLE`), and keep raw
`@rpc(..., "reliable")` for low-frequency discrete events; see
[World UDP recovery](session.md#world-udp-recovery). Games keep their existing
calls.
