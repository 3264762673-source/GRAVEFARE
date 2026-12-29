# Native ENet backends

Games continue to use GameSession/SessionServer. They do not choose MTUs, load
libraries, create native peers or change platform identity.

An approved external runtime supplies `gw.enet/1` through the public
MultiplayerPeerExtension ABI. Controlled desktop uses the existing GameWaveHost
factory and generation-fenced socket. A refusal never opens an independent UDP
socket. Historical protocol-1 hosts retain the built-in path. On an explicitly
stock server image (the normal Host build), Host verifies the engine/adapter pair and supplies its
descriptor. A configured extension failure fails the connection closed.
Without a runtime capability, the built-in Godot ENet backend is unchanged.
The SDK prefers the Client's `create_enet_peer()`. If absent, it can use the
historical `create_multiplayer_peer()` with its fixed-1200 behavior. The original
macOS 1.1.3 custom engine remains supported through its verified Player executable
SHA-256, exact private-FD bootstrap and inherited, generation-fenced socket. Unknown factory-free hosts are rejected.
A present factory's refusal is terminal: it never selects another factory or an
independent UDP socket. Historical peers do not acquire dynamic MTU or new fragment
metadata from this compatibility path. Games keep their existing GameSession
calls. Install the updated SDK and rebuild the game package to deliver compatibility;
an existing published PCK is unchanged.

On a direct built-in ENet client, the SDK samples valid server packets
delivered to the transport. With engine polling, only raw packets delivered
through SceneMultiplayer.peer_packet count. RPCs alone cannot trigger a
probe. With manual polling, the SDK samples packets it reads from the peer.

After a gap of at least one second between samples, the returning packet
can trigger one native ping. This gives ENet a chance to receive a fresh
acknowledgement while an older reliable command is backing off. A quiet
game or a stalled frame can also trigger this probe. Another gap can trigger
a ping only after ENet updates its acknowledgement sampling window. Normal
timeout and departure handling still apply. External peers without a native
packet peer keep their own policy, as does
[World UDP recovery](session.md#world-udp-recovery).
No game code or server protocol change is needed.

`ENET_BACKEND_UNAVAILABLE` reports an unavailable configured external backend.
`NATIVE_ENET_OPTIONS_UNSUPPORTED` rejects a controlled role/endpoint/options
outside its contract; `HOST_PEER_UNAVAILABLE` reports that no controlled peer
could be accepted. One bounded `native_enet_peer_unavailable` warning identifies
its `route` (`modern_factory`, `historical_factory`, `historical_fd`) and `reason`:
`missing_factory`, `factory_refused`, `invalid_peer`, `unverified_player` or
`enet_create_failed`. A missing factory is distinct from an existing factory's
refusal; no identity, path, endpoint or game payload enters this record.
`ENET_INSTALL_FAILED` reports failure to install the selected peer. These are
connection failures, not authorization or gameplay readiness acknowledgements.

External peers participate in typed negotiation, native packet budgets and
single-owner traffic sampling. Counter generations prevent a same-object
reconnect from exposing a previous link's rate. IDs, channels and delivery
streams are retained. RTT/loss are protocol estimates, not gameplay loss counts.

The standard ENet unreliable-fragment command loses its unsequenced flag. For
the SDK's logical unordered channels 2 and 4 only, an explicit native fragment
observation restores that logical delivery classification before validation.
Unfragmented wrong-mode packets and reliable wrong-mode packets remain rejected;
raw RPC channels and native peer metadata are not reclassified. As with ENet's
unreliable fragmentation generally, loss or supersession may discard a message.

External ENet retains a versioned MTU patch: 576-byte bootstrap/fragments,
directional validation up to 1392 UDP payload bytes, shrink and upward recovery.
Godot is unmodified; this does not mean zero ENet patches or full RFC 8899/DF.
External Host currently supports IPv4 client/server, without mesh/DTLS. Legacy
capabilities remain; an IPv6-only release must keep its supported runtime.

New SDKs consume the corresponding Client factory without new overlays. Frozen
historical overlays, game packages, runtime binding and save ownership remain
frozen. Old SDKs do not acquire this backend from a service update, and old
sending endpoints do not acquire discovery through new-peer interoperability.

The normal Host image packages an unpatched upstream release template
and external ENet. Its explicit `legacy` target only unpacks the frozen
historical engine. Old SDKs/releases retain their existing runtime binding;
they must not be moved to stock simply because their PCK loads. No historical
game rebuild or SDK upgrade is required to keep its original supported runtime.
GAMEWAVE-735 is source delivery; GAMEWAVE-725 owns stock artifact admission.
Merge, publication, runtime selection, native/browser/managed acceptance and
deployment are separate. WebRTC/SCTP are unchanged.
