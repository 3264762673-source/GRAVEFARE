# GameWave Transport

GameWave transports provide packet interfaces and a Godot engine-peer bridge.
ENet serves native clients; WebRTC serves native and browser clients. A mixed
server can use both for one authoritative RPC/MoveSync world. Platform identity,
lobby state and admission belong to Platform SDK, not these transports.

## Components

```text
PlatformTransport
├── ENetTransport
├── WebRTCTransport -> injected WebRTCSignalingAdapter
└── WebSocketTransport -> Platform SDK raw WebSocket compatibility adapter

MultiTransportServer
├── ENetTransport ────┐
├── WebRTCTransport ──┴─ MultiTransportPeer -> SceneMultiplayer -> RPC / MoveSync
└── raw packet mode (default)
```

| File | Responsibility |
| --- | --- |
| `session_transport.gd` / `transport_channel.gd` | Registered logical message channels, shared per-peer scheduling and delivery policies |
| `engine_packet_bridge.gd` | One raw SceneMultiplayer packet subscription and protocol routing; engine polling unchanged |
| `platform_transport.gd` | State, packet callbacks, target peer, size limits and engine handoff |
| `enet_transport.gd` | Native ENet client/server over UDP |
| `webrtc_transport.gd` | Peer, SDP, ICE, DataChannel and per-peer lifecycle |
| `webrtc_channel_peer.gd` | Internal channel-option spelling compatibility at the engine peer boundary |
| `multi_transport_server.gd` / `multi_transport_peer.gd` | Listener composition and one server engine peer |
| `websocket_transport.gd` | Legacy GameWave adapter delegating raw WS/WSS to Platform SDK |
| `signaling/signaling_adapter.gd` | Protocol-independent signaling contract |
| `signaling/websocket_signaling_adapter.gd` | WebSocket polling, heartbeat, decoding, limits and bounded attach retries |
| `signaling/flat_websocket_signaling_adapter.gd` | Flat WebSocket v1 dialect used by local fixtures |
| `signaling/lobby_webrtc_signaling_adapter.gd` | Platform RTC dialect over the SDK-owned lobby provider |
| `signaling/runtime_signaling_adapter.gd` | Platform RTC dialect over its own credentialed socket; used by the Dedicated Server template |

Platform SDK is required only for the raw WebSocket compatibility adapter or
platform-specific integrations. The standalone ENet/WebRTC packet layer does not
own platform business state.

Native ENet connections use a half-second RTT sampling window and faster throttle
recovery (acceleration 8/32, deceleration 2/32). A short scheduler stall should not
leave unreliable input/state suppressed for the library's previous five-second
window. ENet still enforces configured local/remote bandwidth limits. Games need
no extra setup; WebRTC, RPC channels and connection readiness are unchanged.

Browser DataChannels size their inbound ring when the channel object is
constructed. Godot's default is 64 KiB, and a full ring drops the newest
message. The adapter raises `network/limits/webrtc/max_channel_in_buffer_kb`
to at least 1024 before initialization and before every channel is created.
The floor applies to the current platform's effective value, including matching
feature overrides such as `.web`. Larger effective reservations and inactive
platform overrides are kept. Only process-local settings change; the adapter
never saves project configuration. Channels that are already open do not resize.

## Packet interface

```gdscript
connect_transport(options: Dictionary = {}) -> Error
disconnect_transport(reason: String = "local_request") -> void
disconnect_gracefully(reason: String = "session_leave", timeout_seconds: float = 5.0) -> Error
send_reliable(packet: PackedByteArray, peer_id: int = 0) -> Error
send_unreliable(packet: PackedByteArray, peer_id: int = 0) -> Error
send_ordered(packet: PackedByteArray, peer_id: int = 0) -> Error
send_unordered(packet: PackedByteArray, peer_id: int = 0) -> Error
on_packet(callback: Callable) -> Error
```

Use `connect_transport` / `disconnect_transport` rather than overriding Godot's
`Object.connect` / `Object.disconnect` signal APIs. Target `0` means server on a
client and broadcast on a server. Packets are `PackedByteArray`; the caller owns
serialization, versioning and authorization.

Normal client departure uses `await disconnect_gracefully()`. An owned, connected
ENet client retains its engine binding and polling while requesting a non-forced
disconnect. The first notification can be retransmitted. The wait is capped at
five seconds; `ERR_TIMEOUT` still releases local resources, `ERR_SKIP` means a
cancel or replacement superseded this waiter, and `ERR_BUSY` refuses a second
transport waiter. A borrowed peer is detached without being disconnected and
returns `ERR_UNAVAILABLE`. Invalid or non-positive deadlines return
`ERR_INVALID_PARAMETER` without changing the connection.

The base implementation and other transport kinds retain their local close
behavior. `OK` is not a Runtime roster or World save acknowledgement.
`disconnect_transport()` remains immediate for cancellation, failure and owner
replacement. Ordinary games continue to call `GameSession.leave()`.

## RTC configuration readback and send-backlog diagnostics

Transport diagnostics are disabled by default. They do not write logs or allocate
periodic snapshots until explicitly enabled for an RTC configuration or backlog
investigation:

```gdscript
transport.configure_diagnostics({"enabled": true, "interval_seconds": 5.0})
var snapshot: Dictionary = transport.diagnostics_snapshot()
```

When enabled, `diagnostic_snapshot_ready(snapshot)` emits snapshots at the
configured interval. Since enabling or calling `reset_diagnostics()`, the common
fields accumulate outbound packet/byte counts, send errors, deferred-queue
packet/byte counts and `pending_send_bytes`. WebRTC also returns the effective
DataChannel values read from each connection: `id`, `ready_state`, `ordered`,
`max_retransmits`, `max_packet_life_time`, `negotiated` and `buffered_bytes`,
alongside the SDK's logical channel contract. Credentials are never included.

The generic `outbound` counters cover raw packets sent through the SDK
transport's `send_*` methods. RPCs or `send_bytes` calls issued directly by
`SceneMultiplayer` are not counted a second time; use the WebRTC channels'
`buffered_bytes` to inspect engine-side backlog. `pending_send_bytes` is the
combined estimate of the SDK deferred queue and observed DataChannel buffers.
It does not include hidden SCTP pending work.

Each `transport_specific.peer_channels` row also exposes `native_send_queue`.
The native query is server-only. Clients never invoke it, including through
diagnostics and session monitoring, even if their provider has the method.
Client records use `availability: unsupported`, `reason: server_only` and
`pending_bytes: null`; their existing channel-buffer admission remains active.
The same record is included in instrumented session link snapshots. Its
`pending_bytes` is a connection-wide sample of provider staging and SCTP
pending/retry work, excluding current flight and retained data with no transmit
work. `source` identifies `get_sctp_pending_send_bytes`; `scope` labels this
boundary. `availability` is `available`, `unsupported` when the provider lacks
the capability, or `unavailable` when a supported query cannot return a sample.
The last two states carry `pending_bytes: null`, never a fabricated zero.

On the server, the native record uses the same provider reader as send backpressure, on the
connection's existing owner, once per connection per snapshot. A retired
connection cannot publish into its replacement's transport row. Channel and
native values describe overlapping layers and must not be added together or
multiplied by channel count. A channel-only zero cannot explain whether native
backpressure applies; inspect `native_send_queue` separately. Stock providers
and all clients retain their channel-buffer fallback, with native availability
reported as `unsupported`. Neither counter proves remote receipt or an empty
end-to-end path.

These values are diagnostic only. They do not change send behavior or replace
protocol-level backpressure and rate limiting.

| Method | Transfer mode | Logical channel | Typical data |
| --- | --- | ---: | --- |
| `send_reliable` | Reliable, ordered | 1 | Control events or full snapshots |
| `send_unreliable` | Unreliable, unordered | 2 | Sequenced/redundant input |
| `send_ordered` | Unreliable, ordered | 3 | High-frequency state deltas |
| `send_unordered` | Unreliable, unordered | 4 | Independent transient events |

ENet/WebRTC use these channels. Realtime methods default to a 1200-byte limit;
reliable packets to 64 KiB. Godot engine raw sends also consume a command-header
byte. Fragment larger messages in the game protocol and use HTTPS/CDN for assets.
Separate native channels do not imply latency isolation in the mixed receive FIFO.

Normal WINDOW_ACK submissions also use the existing per-peer estimate budget,
without waiting for overload entry. Already budgeted multipart first passes can
finish under hard credit; budget rejection yields to control traffic and preserves
the waiting data probe turn. See the [delivery guide](../docs/delivery.md#optional-webrtc-overload-protection)
for bounds and diagnostic limits. This does not change ACK timing or WebRTC
channel options.

### WebRTC channel lifetime compatibility

On native and Web clients and servers, the SDK corrects the engine's legacy
`maxPacketLifetime` option to the standard `maxPacketLifeTime` spelling before
the selected WebRTC implementation creates a channel. The SDK then maps the
unordered 1ms sentinel to zero retransmissions; its own delivery window controls
repair and expiration. Ordered channels and explicit non-sentinel lifetimes
retain their normalized options. Channel IDs, ordering, signaling and game tick
rate are preserved. Canonical spelling takes precedence over the legacy alias,
and the caller's options are never modified.

The internal compatibility peer owns one underlying connection and forwards its
operations, results, channel objects and signals. Closing it retires callbacks
before closing that connection; transport generation and connection-identity
guards still govern late negotiation. There is no game-facing option or recovery
step. Ordinary callers continue to use `GameSession.start()` and
`SessionServer.start()` without transport plumbing or native-library replacement.

MoveSync input acknowledgements use a separate unordered, zero-retransmission
WebRTC DataChannel once the client confirms readiness on that connection. Game
RPC channel numbers cannot select this DataChannel. Upgrading both the browser
or native client and the server enables it automatically. An older peer, ENet,
or an unavailable private channel uses the original unreliable channel 0 RPC.
This fallback also works with a compatible default engine peer that has no
additional logical channels.
The private stream still shares the connection's congestion control with game
traffic.

For an explicitly enabled advanced diagnostic, read actual channel lifetime and
retransmission getters on both ends. Browser `RTCDataChannel` limit properties
use `null` for an unset limit, while Godot's Web integer bridge can report that
as zero; the native extension reports unset limits as -1. A zero from the Web
bridge alone is not evidence of a zero-retransmission channel. An API send
success or a configured lifetime is not evidence of wire delivery or absence of
SCTP congestion. See the RTC diagnostics section above.

## Engine handoff

Single-transport options:

| Option | Default | Contract |
| --- | --- | --- |
| `attach_to_engine` | `false` | `true` installs the peer into the host's `SceneMultiplayer` |
| `engine_host` | SceneTree root when no valid host is set | Node providing the intended MultiplayerAPI |

Subscribe to `peer_installed(peer)` **before** `connect_transport()`. In hosted
mode the engine already owns the peer at that event, but the handshake need not
have completed. Initialize MoveSync/Spawner then; waiting for connection can miss
initial entity replay. Hosted clients publish `transport_connected` only after
Godot's `connected_to_server`, when RPC routes include server peer `1`.

In raw self-managed mode the transport polls and receives the peer. Do not let
SceneMultiplayer consume the same peer. In hosted mode SceneMultiplayer owns
polling and RPC; the transport retains signaling and its raw-send delay queue.
Raw engine `peer_packet` callbacks have delivery `unknown` and channel `-1`, since
Godot does not expose the original metadata there. RPC traffic does not pass
through transport packet hooks.

`attach_to_engine` is recomputed on every connect call; omitting it resets it to
`false`. `engine_host` retains a valid prior value when omitted. The GameWave
bridge accepts an offline placeholder, including a wrapper exposing `unwrap()`;
it rejects an existing live connection with `ENGINE_PEER_IN_USE`.
For RPC/MoveSync impairment, install the separate optional `gamewave_test_tools`
package through the SDK CLI. Its test driver wraps the engine peer before the
main scene connects. Raw transport hooks do not observe engine RPCs. The QA
package must be excluded from release exports; it is not a production dependency.

See [MoveSync](../move_sync/README.md) for synchronization startup and shutdown.

## One server world over ENet and WebRTC

`MultiTransportServer.start(listeners, owner, options)` starts one adapter per
kind. The owner must be inside the SceneTree. Its default raw mode emits
`packet_received(kind, packet, peer_id, delivery, channel)` with transport-local
identity. For one RPC world, explicitly set `attach_to_engine=true` and
`engine_host`; clients continue to use a single hosted ENet/WebRTC transport.

```gdscript
var server := MultiTransportServer.new()
add_child(server)
# Connect server.peer_installed to existing RPC/Spawner initialization first.
var error := server.start(listeners, self, {
    "attach_to_engine": true,
    "engine_host": get_tree().root,
    "transport_options": {
        "webrtc": {
            "signaling_adapter": signaling_adapter,
            "signaling_options": signaling_options,
        },
    },
})
```

Listeners use `capability="udp"` for ENet or `"webrtc"`, with `container_port`.
Implementation options use `enet` and `webrtc` keys. The composite keeps native
client IDs and server ID `1`; collisions reject the new connection without
replacing the existing one. It preserves target, transfer mode and channel,
including channel `0`, broadcast and exclusion sends. Adapters keep signaling;
the composite owns native polling, receiving and membership publication.

`get_multiplayer_peer()` returns the installed composite. `peer_installed` enables
pre-handshake initialization; `peer_rejected(kind, id, code)` reports rejection.
The composite's `CONNECTION_CONNECTED` means it can be installed, including when
it has no listeners; it is not a server-ready signal. Check the complete,
nonempty `listener_status()` and require every `ready=true` before Runtime Ready.
`start()` returning `OK` alone does not establish asynchronous WebRTC readiness.

For an authoritative kick:

```gdscript
server.get_multiplayer_peer().disconnect_peer(peer_id, true)
```

The composite retires the route, discards its queued packets and publishes one
leave for an announced connection, even if native force-close emits zero or
multiple callbacks. Same-poll membership changes are published after route
updates. A new incarnation with the same ID follows the old leave.
`SceneMultiplayer.disconnect_peer()` suppresses its own leave signal and cannot
replace this path when SDK roster and MoveSync cleanup depend on that notification.

A graceful composite `disconnect_peer(peer_id, false)` also retires its route
and buffered application packets immediately. Only the backend shutdown policy
remains graceful. This prevents data for an already rejected peer from reaching
the engine while waiting for a native disconnect callback; other peers' queued
data remains intact. Passive delivery diagnostics report unavailable after the
owner retires. SDK admission owns its notification/cleanup path, so ordinary
games continue using the public session and admission APIs.

All delivery modes share a bounded FIFO with no reliable priority: 4096 packets
or 8 MiB, with at most 256 packets drained per transport per poll. A full queue
pauses native draining; unreliable traffic can delay reliable control packets.
This contract does not bound latency or native buffering under sustained overload.

## Platform-managed startup (advanced adapter)

Eligible native managed servers automatically adopt the SDK's early WSS peer
after loading. The normal capability-file read/delete and hello/attach remain
required; advanced callers keep the same calls below. Non-default buffer or
heartbeat options use fresh fenced credentials before the original path. Game code
assembles no credentials and transfers no socket; the project or template settings
configure this startup path.

Ordinary gameplay enables capabilities through the project/template. The startup
adapter handles Runtime listener and signaling material. The current reference
implementation is `server/transport_host.gd` in the `godot-game` template.

1. Read `Platform.runtime_server.transport_listener_config()` and check `ok` before
   using `data.listeners`. The template also supports legacy single-WebRTC startup
   arguments when no explicit listener file is provided.
2. For a WebRTC listener, read `server_signaling_capability()` once and check `ok`.
   This consumes the credential file. Use `RuntimeSignalingAdapter`, passing
   `data` as `signaling_options`, plus its `ice_servers` and
   `public_candidate_mapping` as WebRTC transport options.
3. Subscribe to `peer_installed`, start the mixed server in hosted mode and handle
   synchronous errors and `transport_failed` signals.
4. Wait for every declared listener to be ready, with a startup deadline. Then
   call `runtime_server.mark_ready_from_transport(server, details)` and check `ok`.
   Stop the listeners on startup failure.

The SDK generates the platform signaling URL from the control-plane URL. A
listener's `signaling` descriptor does not create a socket or choose a signaling
adapter. A WS signaling address is not the gameplay DataChannel endpoint.

## WebRTC signaling and native configuration

WebRTC does not define a room/auth wire format. Inject a `WebRTCSignalingAdapter`
and put its protocol-specific values in `signaling_options`. Missing adapter
returns `INVALID_SIGNALING_ADAPTER`; no business dialect is guessed.

| Adapter | Use and ownership |
| --- | --- |
| Flat | Local/explicit flat v1 server; client supplies room ID, server may request assignment |
| Lobby | Managed client; borrows the SDK-owned provider and never closes or polls its socket |
| Runtime | Dedicated socket; server uses runtime `socket_ticket`, player uses realtime credential and grant |

Both platform dialects implement `rtc_*` signaling. The lobby adapter requires
attempt/grant IDs for both roles and runtime identity for a server. The runtime
adapter requires attempt/grant IDs for players, and a socket ticket for servers;
server configuration returned by Platform SDK may include additional binding
fields. These contracts must not be mixed. Managed clients obtain the current
grant-bound capability and provider inside the SDK; games configure scripts, not
tokens. Foreign caller tokens/providers fail closed. Self-managed adapters supply
their own signaling material and do not implicitly request a managed capability.

The Runtime adapter waits for the service hello and retries only configured
transient attach rejections with a bounded budget. Default retry interval is 5s
and limit is 6; WebRTC server connection timeout accounts for this attach budget.
These are retry contracts, not evidence of eventual control-plane availability.

Custom adapters implement `validate_options`, `start`, `poll`, `stop`,
`send_description` and `send_candidate`, and emit `session_ready`, `peer_available`,
`description_received`, `candidate_received`, `peer_removed`, `failed` and `closed`.
Validation performs no I/O; stop is idempotent and fences old callbacks. Server
peer is `1`; clients connect to that server. Transport only accepts SDP/ICE for
registered peers, bounds pending ICE to 64 per connection and remote peers to 64,
and applies connection/negotiation deadlines. Per-peer server failure emits
`peer_failed` and preserves other peers; loss of a client's sole server fails it.

Browsers use the exported engine's WebRTC. Native builds require `webrtc-native`
(or a compatible `native_extension_class`). `udp_port_range=[first, last]` is
server-only. `public_candidate_mapping` supplies `public_ip` and a contiguous
local `port_map`; the transport emits mapped UDP candidates. A single-port server
without TURN uses UDP mux so multiple players share that port. The bundled native
mux cannot gather TURN candidates, so a single-port range or mapping with TURN is
rejected with `WEBRTC_SINGLE_PORT_TURN_UNSUPPORTED` / `ERR_UNAVAILABLE`. Configured
ICE fails `connect_transport()` before signaling starts. ICE assigned by signaling
fails through `connection_failed` before `peer_installed` or listener readiness;
inline assignment also returns the startup error. No TURN URL or credential is
silently removed. Clients and supported multi-port server configurations retain
their full effective ICE list. With server TURN enabled, provide sufficient
ports/mappings; mux is disabled when the effective ICE list contains TURN.
This changes previously accepted single-port + TURN configurations into explicit
startup failures; method signatures and wire formats are unchanged.
The native libjuice path
does not support TURN TCP/TLS. The host owns public IPs, ports and credential
provisioning; the transport does not read platform environment variables.

### Signaling loss

On an assigned Runtime server, correlated `NEGOTIATION_STALE` and
`NOT_SESSION_MEMBER` replies retire only the addressed signaling route. With
new MPS `error.context.rtc_error_scope="target"`, `RTC_BINDING_STALE`,
`GRANT_INVALID` and `RTC_ROUTE_UNAVAILABLE` also isolate that route. Late scoped
replies cannot retire a replacement binding or negotiation. Explicit `self`,
invalid scope, client, attach, unknown and uncorrelated failures remain global.
Without the optional field, binding/grant failures remain conservative: an empty
server fails, while an occupied server preserves data channels and marks
signaling unavailable. New MPS sends an uncorrelated self error when a binding
lease or World authority is lost, including an idle server.

The opaque `cid` remains within 128 bytes and adds no request requirement.
Old SDKs ignore the context field and retain their failure behavior. Old relay
nodes may omit scope, so deploy MPS consistently before SDK adoption/rebuild.
Rollback is compatible but removes the corresponding isolation improvement.
Published games must adopt the SDK update for target-scoped isolation.

Established data channels can survive signaling loss. Removed connected-peer
bindings emit `signaling_error(SIGNALING_BINDING_REMOVED, ...)` and retain data
channels. Local binding removal or adapter `failed/closed` emits `signaling_lost`,
retains established peers and blocks new negotiation. The last peer leaving then
fails the transport with `SIGNALING_LOST`. With no established peers, signaling
loss remains a transport failure.

Detached peers' late ICE/SDP callbacks are discarded. A new binding for the same
ID can replace its old connection while signaling is still available; callbacks
from the old connection cannot affect the new one. After the signaling session
is lost, the transport does not reconnect that session automatically. Runtime
socket tickets are single use; continuing existing channels is not a gameplay
reconnection guarantee.

## Raw WebSocket and ENet

Raw `WebSocketTransport` delegates to Platform SDK's
`transport/websocket/websocket_transport.gd`. It connects the selected `ws/wss`
endpoint directly, sends no automatic ticket/handshake and supports reliable
ordered bytes only. Binary `send_reliable` and text `send_text` require a nonempty
message of at most 64 KiB; the other three modes return `ERR_UNAVAILABLE`.
`message_received(bytes, is_text)` preserves frame type. Packet callbacks use
peer `1`, reliable, channel `1`; no player ID is negotiated (`local_peer_id=0`).
Binary sends and receive callbacks use hooks; `send_text` bypasses the outgoing
hook. HTTPS pages require WSS. This is separate from Platform SDK's built-in
`WebSocketMultiplayerPeer` RPC adapter.

ENet options include client `address/port` and server `bind_ip/port/max_clients`.
It is native-only UDP and does not enable DTLS here. Connection is not admission;
a managed RPC client/server uses Platform's ticket admission path. Transport
security and public listener deployment remain explicit host contracts.

## Verification

From the repository root:

```bash
godot --headless --path . --script res://examples/godot/tests/transport/transport_test.gd
godot --headless --path . --script res://examples/godot/tests/transport/signaling_adapter_test.gd
godot --headless --path . --script res://examples/godot/tests/transport/flat_signaling_adapter_test.gd
python3 examples/godot/tests/transport/run_webrtc_transport_test.py --godot godot
```

The Python runner supplies a loopback signaling fixture and imports the project;
real native WebRTC still requires its extension and Python `websockets`.
`webrtc_transport_test.gd` can also use `GAMEWAVE_SIGNALING_URL` and
`GAMEWAVE_SIGNALING_ROOM`. Missing runtime/signaling may be a local skip, not a
pass. `CI`, `GITLAB_CI` or `GAMEWAVE_REQUIRE_WEBRTC` truthy values make those missing
dependencies fail; setting the last variable to `0` does not override CI.
Local tests do not establish production browser/Runtime Host/admission/TURN acceptance.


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
New clients set the high bit of the probe sequence to request server SCTP
counters. Legacy responders echo that sequence unchanged and continue to
provide RTT. A supporting server appends two little-endian unsigned 32-bit
values to the same echo when it can read its native SCTP path. Legacy clients
keep receiving the 17-byte reply.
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

With the native SCTP diagnostics build on a managed WebRTC server, the SDK
samples the association's primary send path. The client's `net` command
shows `cwnd` and `flight_size` in bytes, with
an age upper bound measured from the client's request. Samples age to `stale`
after three seconds. Older servers and stock native extensions return
`unavailable` while RTT continues. The server's own transport metrics can read
the same pair locally without waiting for a probe. The counters apply to the
connection shared by its DataChannels. Sustained flight near the window during
a stall supports send-side congestion. If probes get delayed or dropped during
that stall, check server metrics for the same peer and time.

The connection owns a random nonce and outstanding sequence set. Invalid,
duplicate and old-incarnation replies cannot sample RTT; close clears pending
work, stops sends and closes only the diagnostic channel. Replacement constructs
a fresh observer. It never modifies gameplay or drives reconnect/recovery.

Executable evidence: monitoring/transport_metrics_test.gd covers real ENet empty,
connected and final reports plus deterministic probe timeout/duplicate/lifecycle
cases. transport/webrtc_transport_test.gd covers actual native WebRTC probes in
both directions alongside all four game delivery classes and reconnect. Browser
and hosted acceptance remain separate from native and deterministic evidence.

Custom game snapshots use the public [session delivery guide](../docs/delivery.md).
The channel adapter normalizes legacy lifetime spelling first, then maps the
unordered 1ms engine sentinel to zero native retransmissions. SDK delivery owns
bounded repair and expiry. Explicit non-sentinel lifetimes remain unchanged.


## Optional browser connection statistics

Set `gamewave_sdk/connection_diagnostics=true` to include passive browser samples
in the existing `gamewave.webrtc_health` reports. Ordinary games and templates
add no calls. A compatible standard Web Host must supply its version-1
`webrtc.stats` data operation. Earlier Hosts and unmanaged exports report
`unsupported`; native candidate-pair statistics remain unsupported. Missing
observations never change gameplay readiness, queue policy or recovery decisions.

The Host captures the exact initialized connection during its verified create
import and returns data only. The SDK sends no JavaScript source and receives
no browser object. Samples include connection/ICE/signaling state, up to 16 state
events, selected candidate types/protocols, RTT and DataChannel byte/message
counters. They exclude addresses, SDP, URLs, labels and credentials. A nominated
pair alone does not establish the selected pair. These counters are not a packet
loss rate, and their age and availability must be retained when interpreting them.

Sampling waits at least five seconds per connection, with at most four requests
launched per second and four unresolved requests for the Host instance. The Host
retains at most 64 owners/connections, four selected pairs, 32 channel records and
256 scanned stats rows per result. Pending requests are best effort: a stalled
browser may delay or omit telemetry. Retiring a peer/owner removes listeners and
invalidates late results; reusing a peer ID cannot inherit its old sample. The
Host observes no unbound connection and leaves no persistent constructor hook.

New standard Web builds must include the matching Host collector before these
fields become available. Updating the SDK alone cannot add this Host capability
to an already published game. Fixed legacy Hosts remain explicitly unsupported
unless they implement the same operation. Connection diagnostics remain off by
default and do not enable the separate SCTP scheduling feature.
