# Platform SDK transports

Transport owns connections, bytes, timeouts and cancellation. Platform services
and protocol clients own identity, lobby commands and admission semantics.

| Implementation | Responsibility |
| --- | --- |
| `http/http_transport.gd` | HTTPRequest lifecycle, raw response bytes and status |
| `websocket/websocket_transport.gd` | Raw WS/WSS text and binary frames |
| `websocket/multiplayer_peer_transport.gd` | Built-in Godot WebSocket RPC peer for managed multiplayer |

## Managed Godot multiplayer

`PlatformGameIntegration.connection_profile="sdk_managed_multiplayer"` selects a
grant endpoint, installs the Godot peer and dispatches admission through
RuntimeClient. Gameplay observes `game_started`, `platform_failed` and
`returned_to_lobby`, plus `multiplayer_peer_installed` when it needs pre-handshake
Spawner initialization. It does not read tickets from `connection_ready`.

`supported_transports` declares release capabilities in preference order.
`["ws", "wss"]` selects the built-in Godot WebSocket multiplayer adapter and
requires a server speaking that protocol. `["udp", "webrtc"]` is the native
ENet/WebRTC template configuration; browser clients declare `["webrtc"]`.
ENet's capability is `udp`, implementation kind `enet`.
Platform SDK injects optional implementations rather than importing GameWave:

```gdscript
entry.transport_scripts = {
    "enet": preload("res://addons/gamewave_sdk/transport/enet_transport.gd"),
    "webrtc": preload("res://addons/gamewave_sdk/transport/webrtc_transport.gd"),
}
entry.signaling_adapter_script = preload(
    "res://addons/gamewave_sdk/transport/signaling/lobby_webrtc_signaling_adapter.gd"
)
entry.supported_transports.assign(["udp", "webrtc"])
```

Configure this before initialization. The shipped game template already does so
in its scene/entry adapter; ordinary gameplay need not repeat it.

A custom managed transport implements `connect_transport(options) -> Error`,
`disconnect_transport(reason)` and the signals `transport_connected(peer_id)`,
`connection_failed(code, error)` and `transport_disconnected(reason)`. It must
install its peer using the passed `engine_host` and `attach_to_engine` contract.
Historical three-signal implementations are accepted for consumers not requiring
an early handoff. Spawner consumers require `peer_installed(peer)` after engine
installation and before connection completion. `require_peer_installed=true` or
a `multiplayer_peer_installed` subscription rejects missing support.

Only managed multiplayer automatically resolves the grant-bound WebRTC signaling
capability. It injects the SDK-owned lobby provider and rejects mismatched caller
tokens/providers. Self-managed WebRTC keeps its explicit single-grant and
signaling contract. `game_started` means connection and admission dispatch, not
server acceptance or gameplay readiness. Server admission belongs to
`Platform.runtime_server`.

## HTTP injection

```gdscript
var client := PlatformClient.new(base_url)
add_child(client)
client.set_transport(host_transport)
```

The host transport implements:

```gdscript
request(method: int, url: String, headers: PackedStringArray,
        body: PackedByteArray, timeout: float, request_id: String) -> Dictionary
cancel_request(request_id: String) -> void
```

Success contains `ok`, `status_code`, `headers` and `body`; connection failure
contains `ok=false`, `status_code=0` and `error`. HTTP 4xx/5xx are received
responses, mapped to business Results by the protocol client.
Request IDs are unique within a client. Cancellation, replacement or node removal
completes SDK waiters and cancels only their requests. The host owns external
transport lifetime; SDK-created transport closes with the client. Closed clients
return `CLIENT_CLOSED`.

## Raw WebSocket

```gdscript
const Transport := preload("res://addons/gamewave_sdk/platform/transport/websocket/websocket_transport.gd")
var socket := Transport.new()
add_child(socket)
socket.message_received.connect(_on_message)
var error := socket.connect_transport({"url": endpoint, "connect_timeout": 10.0})
```

This adapter exchanges raw frames and does not create an engine RPC peer.
Connection emits `transport_connected(0)`: no player peer ID was negotiated.
`message_received(bytes, is_text)` retains frame type;
`packet_received(bytes, 1, &"reliable", 1)` preserves the packet interface.

- Binary `send_reliable` and text `send_text` require nonempty messages up to 64 KiB.
- Unreliable/ordered/unordered methods return `ERR_UNAVAILABLE`.
- Binary transmit hooks support drop, delay, rewrite and duplication; receive
  hooks observe incoming bytes. Text sends bypass the outgoing hook.
- Options include `subprotocols` and `require_secure_transport`; HTTPS pages
  require WSS. The node polls while the game is paused and closes on removal.
- It sends no automatic JoinTicket or ClientHello. Lobby hello/cid/authentication
  belong to `protocol/clients/realtime_client.gd`.

The legacy GameWave `websocket_transport.gd` delegates here. Platform SDK can be
installed without GameWave. The raw profile does not implement universal input,
snapshots or transparent gameplay reconnection; RPC games use the multiplayer
profile instead.
