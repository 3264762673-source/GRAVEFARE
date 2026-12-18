# Optional browser lobby H2 gateway

Audience: the platform operator packaging a Web game. Ordinary game code keeps
using GameSession or its existing entry call; no game-side connection code is
added. Native clients and Dedicated Servers keep their original route.

## Prerequisites and project setting

Deploy an independent HTTPS gateway that implements RFC8441 Extended CONNECT,
forwards only `/healthz` and `/v1/ws` to the **same environment's MPS**, and
retains the original MPS ticket and Origin checks. A TLS-terminating ALB which
does not advertise this capability cannot remain in front of that gateway;
use an independent TCP pass-through entry and a valid certificate.

In the **client project's `project.godot`**, keep the original API setting and
add the operator-provided canonical HTTPS gateway origin:

```ini
[platform_sdk]
base_url="https://api-test.neon-arcade.ai/multiplayer"
login_connection_warmup=true
lobby_gateway_base_url="https://lobby.example.test"
```

Replace the example gateway with the deployed host. It must have no API path,
query, fragment or user credentials. Empty is the default and retains the
original route. The setting is read during SDK assembly; it is not accepted
from room input, URL query parameters or backend command payloads. Keep existing
game bindings and other project settings. Re-export the game after changing it.

The gateway certificate must match its host. MPS must allow the actual game
iframe Origin for both credential-mode CORS health requests and WebSocket
handshakes. This is the iframe's Origin, not the gateway's Origin. Do not weaken
Origin rules, certificate checks or one-shot ticket consumption to enable it.

## What the SDK does

SDK bootstrap owns two independent optional handles. Existing anonymous login
warming stays on the original API, with `credentials: omit`. The new handle
uses a read-only `/healthz` GET with `credentials: include` in the game's own
browser partition, matching native WebSocket's connection pool. It does not
authenticate, request a ticket, create a room or send application messages.

Each handle is bounded to one in-flight request, a two-second request deadline,
15-second cadence, at most 20 attempts and five minutes. It pauses while hidden.
Login does not wait for either handle. The lobby handle stops future scheduling
when the first player socket selects its route; an in-flight GET retains its
own deadline rather than being aborted by entry.

The first socket uses the gateway only if a successful health response has
already been observed within 30 seconds and within the owner's lifetime.
Otherwise it immediately uses the original route. That first choice is frozen:
a late success cannot switch an original-route retry to the gateway. Invalid
configuration or unavailable CORS/TLS/health also leaves the original route.

If a selected gateway socket fails or later disconnects, its handle is retired
and the original SDK retry/recovery owner uses the original endpoint. A
failure-driven local close, including heartbeat timeout without a transport
disconnect callback, retires it before notifying recovery. Intentional closes
retain the existing cancellation rules. Every new protocol attempt obtains a
fresh one-shot ticket through the existing
authentication path. The existing initial-create command identity is retained;
this feature does not replay a room mutation independently, reset retry limits,
change timeouts or bypass readiness. An outage can still consume the existing
connection/recovery budget. Reconfiguration, provider replacement, shutdown and
node exit close the old handle; late callbacks cannot reactivate it.

The original login HTTP endpoint, authentication, hello, room rules, capacity,
cancellation and gameplay transport remain unchanged. Custom transports do not
use this endpoint override. Native and server-ticket connections do not start
the browser warmup or select the gateway.

## Verify and disable

With the existing HTTP diagnostics enabled, the browser records
`lobby_connection_warmup` started/completed/fallback events. Existing lobby
control diagnostics additionally record `lobby_gateway_route` with the Boolean
`gateway_selected`, and `lobby_gateway_fallback` on retirement. These fields do
not include URLs, tickets, headers or credentials.

Gateway logs must confirm H2 and that the health GET and WebSocket CONNECT used
the same live peer/listener tuple in one Pod. A successful probe or HTTP
ResourceTiming `h2` field alone does not establish actual WebSocket reuse.
Compare the complete same-boundary SDK entry to the previous test release,
preserving all existing phase/frame logs. Keep resource loading and the
60-second countdown separate. Confirm cancel, same-room reconnect, changed
payload rejection and duplicate-create behavior before expanding a canary.

Disable by setting `lobby_gateway_base_url=""` and re-exporting, or restoring
the previous private test release. Keep the original API and ingress available
throughout. Initially enable only the selected private test game; merging SDK
source does not change already-published packages or opt other games in.
