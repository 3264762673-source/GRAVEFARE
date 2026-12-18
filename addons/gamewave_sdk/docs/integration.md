# Connect your game to GameWave

Use this path for new and existing games. For a runnable 3D starting point,
follow [First 3D game](first-3d-game.md) after initializing the World template.
One `gamewave_sdk` package includes Platform, assets and Netfox; ordinary game
code uses the public entries below, without a separate Platform integration.

## What you are connecting

A game has two running parts: a client for each player and an authoritative
server that decides game outcomes. GameWave can host the server and provide
platform identity, entry, persistent data and owner controls. The SDK connects
those services to your game; it does not create your map, combat or objectives.

| You supply | The SDK handles |
| --- | --- |
| Player scene, controls, maps and UI | Connection and synchronized player lifetime |
| Authoritative rules and permission checks for game actions | Verified player identity and admission |
| Save schema and when game values change | Storage requests and supported persistence lifecycle |
| A bound game and correctly built client/server release | Managed platform entry and departure |

For a fixed release, normal World entry may read its target metadata while the
initial lobby connection opens, after authentication and regional selection.
The SDK reuses this read once, validates the same target and waits for the lobby
before entering the World. Cancellation or identity, release or region changes
discard the speculative result; a failed read retains the normal demand path.
Games need no additional calls, and this does not mark gameplay ready earlier.

For standalone Native regional entry, the SDK measures offered WebRTC or UDP endpoints
and no longer falls back to HTTPS RTT pings. Missing or malformed unused HTTPS
metadata does not block UDP entry. If automatic selection has no supported probe
endpoints, entry fails with `NETWORK_REGION_UNAVAILABLE`; retain the normal retry
UI and check the platform's regional availability. A hosted authorized region
or a returning account's World region needs no SDK probe metadata. Keep using
`await session.start()` with the same failure handling; no new setting or game
probe code is required. Login and directory HTTPS requests are unchanged.

When no client release is supplied, initialization resolves the published release
once. World entry, retries and control recovery retain that client release even
if another release becomes public meanwhile, including control loss during the
first lobby handshake. A compatible server may run a
different release; its version does not replace the loaded client's binding.

After a lobby reconnect, the SDK makes lobby controls available as soon as it
confirms the restored state and live subscriptions. Recent chat history can
fill in afterward on servers that support this recovery path. The SDK retries
a transient history read failure once while the same channel is active.

For an ongoing World, `GameSession` is the client entry; enable gameplay at
`on_ready`. For an assigned Match, use `MatchEntry` and enable gameplay when its
`Match` reaches `PLAYING`; see [Assigned Match](match.md). Both use
`SessionServer` on the server and verified `GamePlayer` handles for player data.
A transport connection alone is not permission to play.

If the initial multiplayer-profile request fails, the lifecycle preserves the
upstream HTTP status and error code (for example, 403 `SCOPE_DENIED`). Resolve
the launch authorization with the host; retrying an unchanged credential does
not grant access.

## 1. Choose the starting point

Use the World template, `godot-session`, the only registered scaffold, for new
games. For an existing game, initialize a separate World project as the reference
for its required settings, dependencies and tools.

Local groups and repeated rounds within an ongoing World still use
`godot-session`; add [rooms and matchmaking](rooms-matchmaking.md) later.
The session template is a neutral scaffold: its default player has no movement,
map, camera or objective. A successful connection is its first milestone.

Use the installed CLI's `gamewave init --help` to initialize the selected template.
Use the generated project's README for its supported Godot version, imports,
autoloads and run commands. Keep `gamewave.lock.json` with the project so the
client, server and documentation use the intended SDK version.

Before exporting, follow [Client and server resources](server-resources.md) to
keep presentation assets in clients and preserve authoritative dependencies in
the server. The template's release builder checks the actual server pack.

## 2. Establish the project and platform binding

There are two distinct checks:

- **Local connection check:** the template's explicit native direct mode runs a
  local server and clients. It does not need a published game and does not verify
  platform login or hosted entry.
- **Platform connection:** the project needs a platform game you can access,
  the intended backend environment, and a compatible published release to enter.
  The host supplies player identity; the hosted server receives its runtime
  assignment. Game scripts do not copy or exchange tokens.

For platform use, register or select a game with the CLI's `games` commands
(`gamewave games --help`). Follow the template's binding instructions: the project
setting `platform_sdk/game_id` identifies the game and `platform_sdk/base_url`
selects its backend. Preserve the template's launch configuration and keep the
binding consistent across the project and release. A project game ID alone does
not create a hosted runtime or grant access to a game.

For optional local cloud saves, a game binding and saved developer login are
needed even in direct mode; see [Storage setup](storage.md#setup). Local client
identities are debug fixtures, not platform-authenticated players.

### Host capabilities

Host APIs ship with the installed Web or desktop application and the local CLI.
Their available operations change with that application or CLI release. Calling
an operation never downloads Host code, and games need no Host module, channel
selection or setup.

A compatible builder or CLI checks the `capabilities` array in
`res://addons/gamewave_sdk/package.json`. This SDK declares `pinned-input-v1`
for verified input selection at build or development time. The selected input
is sealed into the game package and stays pinned to that release, including
for Native games. The declaration requires a complete sealed input package.
Its plain ABI 1 JSON manifest identifies the environment, input target, source
commit, archive byte count and SHA-256. The builder or CLI verifies the manifest,
archive size, checksum and expected package structure; no cryptographic signature
or trusted input key is required. Missing or invalid sealed input fails the
build or launch. This capability does not select or load Host APIs.

Worker and CLI support the historical `dynamic-host-v1` declaration only as an
input compatibility marker for frozen SDKs. Frozen Native games declaring only
that marker retain bundled input when no sealed input is present; any sealed
input still requires verification. SDKs declaring neither marker keep
their bundled input without an input-channel lookup. Two SDK builds with the
same version string can declare different capabilities. A Web build using
`source-sdk-v1` packages the SDK uploaded with the game; previously published
releases keep their immutable bytes and release bindings.

Desktop games keep their existing SDK calls when upgrading. With a supporting
Player, personal profile and client-only Storage/leaderboard requests use the
same SDK HTTP transport and native stream interface as commerce. Platform data
uses a restricted Host-authenticated scope; commerce retains its dedicated
credential. Older desktops select the existing Host operations before dispatch.
A selected transport failure never retries a mutation through another carrier.
World admission/control and the game-pinned input package keep their existing
ownership. No new game method or project setting is required.

On a client, get the instance bridge with `await GameWave.host_bridge()`.
This works with Fixed and Official Web, the macOS and Windows Player, and
supported local previews. Inspect `bridge.version` for the protocol major and
minor, and `bridge.capabilities` for capability versions. Older hosts and
unmanaged editor runs omit the operations they cannot serve. Use
`PlayerControls.attach` and `PlayerControls.bind_action` for player input.

The two typed Host business operations are independent:

- `confirm_purchase(product_id, required_coins)` privately checks the Host wallet.
  A debt-free balance covering the quote requires explicit user confirmation;
  insufficient funds continue without opening UI. Its `eligible` result permits
  an attempt and never proves payment. Games normally use `GameCommerce.purchase`.
- `open_cashier(required_coins)` requests the application-owned coin funding UI
  with a nonnegative safe integer minimum. Its `eligible` result means the Host
  rechecked the actual wallet; it is never game payment authorization or a grant.
- `check_play_access()` sends only `{trigger: "checkpoint"}` and returns the
  current platform play-policy result without opening UI. Client-only games
  normally call `await GameWave.reach_checkpoint()` (which adds `/root/Platform`
  and `auth.generation` fencing around `check_play_access()`; deprecated
  `GameClientSession.reach_checkpoint` remains available only until
  `2026-12-22`).

All three return `status` and optional `reason`. Statuses are `eligible`, `cancelled`,
`pending`, `unavailable` and `failed`. Unexpected fields and obsolete ad completion
or payment material are rejected. The former entitlement and Host wallet helpers
are removed; there is no compatibility fallback.

`GameCommerce.purchase(quote)` first performs Host preflight. Cancellation or
failure prevents order creation; an eligible result permits creating and paying
the original order through SDK HTTP. Only its exact current payment response with `INSUFFICIENT_FUNDS` permits
one cashier and one subsequent payment sequence. The Host and Native Player must support the confirmation operation; missing
capabilities fail before creating an order. A cancelled cashier requests order cancellation
and reconciles the original attempt; only the actual server terminal result clears
its intent. Games do not repeat these steps, call checkpoint policy as a purchase
prerequisite, or receive account credentials. There is no game wallet-query API.
See [commerce](commerce.md) and
[client-only checkpoints](client-only.md#check-play-access-at-a-checkpoint).

A closed instance completes outstanding calls with `unavailable` and reason
`HOST_CLOSED`. Local mock outcomes test game branches and establish no actual
advertisement completion, membership, wallet balance or payment.

When client monitoring is enabled, the SDK offers its existing ENet or WebRTC
probe RTT for the active game connection to a host advertising
`telemetry.network`. Reporting stops on disconnect. A replacement connection
starts a new epoch. Clients with a separate measurement path can provide a
sample through `bridge.report_network(sample)` instead. Submit
`connection_epoch` (a monotonically increasing nonnegative integer per
replacement connection), `source` (`enet` or `webrtc_probe`), `rtt_ms` (a
finite number from 0 to 60000), and `sample_age_ms` (a nonnegative integer).
The bridge offers at most one valid sample per second per connection and drops
samples more than 10000 ms old.

#### Mobile App information

Android and iOS App clients can read the current Host snapshot with
`bridge.get_mobile_info()`. This synchronous SDK method calls the native
`GameWaveHost.get_mobile_info()` factory directly on a current capability-ABI
launch or a protocol 2 Host without `app_context`. Both must advertise
`get_mobile_info` version 1 and provide the native method. Protocol 2 reads
require the same current `GameWaveHost` singleton before and after dispatch;
capability-ABI reads additionally retain their launch-generation checks. An
invalid advertised ABI never falls back to protocol 2. It never invokes the historical
`game.get_info` operation or the generic Host dispatcher. Existing cashier and
checkpoint SDK methods likewise map to `commerce_open_cashier` and
`play_check_access` on these Hosts.

Subscribe to `game.info_changed` version 1 **before** the first read. The Host
notification has an empty object payload; read again to obtain the latest data.
The SDK does not cache snapshots, poll for mobile information or emit a second
change signal. Unsubscribe when the client scene exits:

```gdscript
extends Node

var _bridge: GameWaveHostBridge
var _info_subscription := 0
var mobile_info: Dictionary = {}

func _ready() -> void:
	_bridge = await GameWave.host_bridge()
	if not is_inside_tree():
		return
	_info_subscription = _bridge.subscribe("game.info_changed", _refresh_mobile_info)
	_refresh_mobile_info({})

func _refresh_mobile_info(_payload: Dictionary) -> void:
	var result := _bridge.get_mobile_info()
	if result.status == "ok":
		mobile_info = result.data
	else:
		push_warning("Mobile information unavailable: " + str(result.reason))

func _exit_tree() -> void:
	if _info_subscription != 0 and is_instance_valid(_bridge):
		_bridge.unsubscribe(_info_subscription)
```

Success returns `{status: "ok", data: snapshot}` with a detached copy of the
Host's raw JSON snapshot (at most 64 KiB). The snapshot has these App fields:

| Field | Host value |
| --- | --- |
| `version` | Snapshot version; currently `1`. |
| `safe_area` | `null` while unavailable, or an object containing integer `x`, `y`, `width`, `height`, `surface_width` and `surface_height`. Coordinates are physical pixels from the rendering Surface's top-left corner. |
| `device_performance.level` | One of `-500`, `-100`, `0`, `100`, `200`, `300`, `400`, `500`, in increasing performance order. |
| `device_performance.status` | `recognized`, `estimated` or `fallback`; fallback pairs with level `0`. |

This method preserves the Host fields without coordinate conversion or rating
normalization. A safe-area rectangle is not a Godot viewport `Rect2`; account
for the sampled Surface size, current window geometry, stretching and letterboxing
before applying it to game UI. Treat mismatching sample dimensions or unknown
snapshot fields as unavailable for layout. Keep the game's default quality until
a usable rating is available; `0 / recognized` differs from `0 / fallback`.

Failures return `{status: "unavailable", reason: ...}`. Web clients (including
mobile browsers) and desktop clients return `UNSUPPORTED_PLATFORM`. Mobile Hosts
without either supported contract, missing grants and missing native
methods return `UNSUPPORTED`. Closed or replaced launches, replacement during a
protocol 2 read and an empty protocol 2 snapshot return `HOST_CLOSED`. Protocol 2
has no launch-generation fence; compatibility does not add one. A non-object,
non-JSON or oversized Host reply returns status `failed` with
`HOST_ADAPTER_REPLY`. No successful fallback snapshot is fabricated on an
unsupported platform. A subscription ID of `0` means change notifications are
unavailable; the initial read can still succeed independently. Host replies are
optional presentation data, never server-side authorization.

#### Service-backed host operations

On a compatible Web or desktop launch, `bridge.list_host_operations()` queries
the host for its current operation names and versions. It returns an empty
dictionary when discovery is unavailable, including on older hosts. Choose a
version your client understands and invoke it through `bridge.call_host`.

Put this example in a client scene script to read a version 1 launch context
when the host advertises it, such as a supported local preview fixture. The
example also connects the generic event signal before invoking the operation.

```gdscript
extends Node

var launch_context: Dictionary = {}

func _ready() -> void:
	var bridge := await GameWave.host_bridge()
	var operations := await bridge.list_host_operations()
	if operations.get("host.context") != 1:
		return
	bridge.host_event.connect(_on_host_event)
	var result := await bridge.call_host("host.context")
	if result.status == "ok":
		launch_context = result.data

func _on_host_event(event_name: String, _payload: Dictionary) -> void:
	if event_name == "host.context_ready":
		print("Host launch context is ready")
```

The optional second argument is a JSON object and the third argument defaults
to version `1`. `call_host` returns a dictionary with status `ok` and an object
in `data`, or status `unavailable` or `failed` and a machine-readable `reason`.
The SDK emits associated events in order before returning a successful call.
Each event supplies its name and a detached JSON object. Keep game UI and
authoritative decisions independent of optional operation failures.

Older hosts return `UNSUPPORTED` and closed launches finish pending calls with
`HOST_CLOSED`. `INVALID_REQUEST`, `HOST_BUSY`, `HOST_TIMEOUT`, and
`HOST_ADAPTER_REPLY` identify invalid input, full request capacity, an elapsed
deadline, and an invalid host reply. The installed application or CLI owns the
operation catalog; service-backed operations retain their service authorization.
After updating the application or CLI, games can discover its available
operations using the same game build. Use the typed methods above for the
existing entitlement and RTT contracts.

#### Subscribe to host notifications

Compatible hosts expose a catalog of independent notifications through
`bridge.list_host_events()`. Discover events before registering a callback. The
operation returns an empty dictionary on older hosts. Subscribe using an event
name and version from the catalog. A positive subscription ID belongs to that
callback for the current launch. A return value of `0` means registration was
refused.

This client scene listens for `host.session_renewed` version 1 only when the
host advertises that notification, such as a local preview fixture. Its payload
is an empty dictionary. A host without notification producers advertises an
empty catalog; this example does not require it to produce renewal events.

```gdscript
extends Node

var _bridge: GameWaveHostBridge
var _renewal_subscription := 0

func _ready() -> void:
	_bridge = await GameWave.host_bridge()
	var events := await _bridge.list_host_events()
	if is_inside_tree() and events.get("host.session_renewed") == 1:
		_renewal_subscription = _bridge.subscribe("host.session_renewed", _on_session_renewed)

func _exit_tree() -> void:
	if _renewal_subscription != 0 and is_instance_valid(_bridge):
		_bridge.unsubscribe(_renewal_subscription)

func _on_session_renewed(_payload: Dictionary) -> void:
	print("Host session renewed")
```

The bridge polls for up to 16 distinct topics and supports up to 64 callbacks
per launch. All callbacks share one poll. Delivery is best effort, ordered within
the launch, and has no replay. Each callback receives its own payload object.
An unsubscribed callback stops immediately, and a new subscription receives
only notifications from polls started after registration. Operation-result
events continue to arrive through `host_event` before their call completes.

### Browser host origins

Official TEST browser entry (`https://api-test.neon-arcade.ai`, including Debug)
uses the default trusted origin. For another embedding page, set its exact
scheme, host and port in the **client's `project.godot`**, then export again:

```ini
[platform_sdk]
web_allowed_origins=PackedStringArray("http://localhost:3000")
```

Use the parent page's origin, without a path, not the CDN/API URL or a wildcard.
`localhost`, `127.0.0.1` and different ports are distinct. An explicit list replaces
the default; an empty list allows none. The legacy `web_allowed_origin` applies
only when the plural setting is absent. `web_trusted_host_origin` adds a trusted
origin and a handshake target when no referrer is available.

`GAMEWAVE_WEB_ORIGIN_NOT_ALLOWED` in the browser console identifies a rejected
host. Allowing an origin does not supply player identity; the authenticated host
is still required. Native editor and controlled host-v2 entry do not need this
postMessage setting. Changed defaults require an SDK upgrade and re-export.

### Host-managed replacement and permissions

Controlled Web host-v2 entry gives the game a credential limited to its published
game/release. The trusted host monitors account ownership, asks for takeover
confirmation, and retires the old game through normal engine shutdown. The SDK
does not duplicate that account-level polling or automatically probe the Game
Config editor with this credential. Runtime game parameters still synchronize
over the admitted game connection; editor access is a separate permission.

Ordinary games keep the same `GameSession.start(self)` caller, with no ownership
poll, takeover callback or permission override. A failed HTTP read is not proof
that another client replaced this one. Native and legacy host entry retain SDK
replacement monitoring. A denied, expired, retired or unsupported ownership
read stops for that credential revision and selected scope. A new credential or
selected scope starts a fresh observation. Network failures, rate limits and
server errors retry with delays of 4, 8, 16 and at most 30 seconds; a successful
read restores the normal two-second interval. The optional game-wide check has
its own retry state, so its denial does not stop a working legacy scope check.
Returning from the background does not reset a denied read's retry state.
Existing published clients need an SDK upgrade and
re-export to receive this behavior; changing the host alone cannot remove an
old game's polling.

### Player departure during WebRTC negotiation

A player leaving or switching Worlds can invalidate an in-flight negotiation.
The server SDK isolates failures that MPS identifies as belonging to a remote
player. Older MPS responses cannot distinguish every binding/authorization
failure, so those remain conservative server signaling failures. Deploy the
matching MPS update consistently and rebuild published games with the SDK for
complete target-scoped isolation. Server authority loss still stops new entry;
existing player data channels can survive until their departure. No game-level
retry loop or transport setting is required.

### Temporary World control outages

An admitted World keeps its healthy gameplay connection while the SDK restores
MPS control. Your GameSession caller needs no retry loop or new setting. Each
attempt shares up to eight seconds across the socket ticket, WebSocket hello
and World validation, capped by the remaining quick-recovery window. The SDK
tries up to six quick probes in 24 real seconds.
Afterward, a ready GameSession with a connected gameplay peer and fresh
authoritative snapshots from its current map keeps playing during low-rate
background probes (5, 10, 20, then 30 seconds, plus jitter). Retry-After remains
a minimum.
Ordinary platform operations remain paused until the same World, runtime epoch
and admitted membership are confirmed. No admission or unknown write is replayed.

Explicit authorization refusal, changed World/runtime/Visit, or loss of the
independent gameplay connection still uses the normal failure path. Server-side
leases and Visit reporting remain authoritative; client timers never extend them.
WORLD_CONTROL_REENTER_REQUIRED reports a terminal refusal, rather than exhaustion
of the client's fast retry budget. Same-page authorized re-entry gets a fresh
scope; repeated disconnects cannot restart an explicitly refused old scope.
Returning to the foreground after this terminal failure does not restart the
retired session. Keep the game's existing re-entry action: it creates a new
GameSession and calls `start()`. Ordinary live-session recovery remains SDK-owned.

Desktop owns recovery for controlled native games and needs a new App. Web games
need this SDK and a re-export. A frozen older native SDK may still close its own
adapter when a read exceeds its original RPC deadline; updating Desktop does not
remove that old caller behavior. Local/browser recovery evidence is separate
from hosted gameplay and account synchronization acceptance.

## 3. Wire your game through the public entries

In an initialized `godot-session` project, these are **project-relative paths**:

| File | What to change |
| --- | --- |
| `client/session_root.gd` | Existing client/server startup, ready/failure UI, input and leave wiring |
| `game/Player.tscn` and `game/player.gd` | Your synchronized player body and deterministic movement |
| `client/session_hud.gd` | Player-facing status, population and optional controls |
| `game/player_progress.gd` and `game/progress_adapter.gd` | Your save schema and player restoration, if needed |
| `manifest.json` | Publishing engine, game identity, World/maps and optional declared capabilities |

**New project:** keep the template's lifecycle wiring and replace its placeholder
content. Use the [Session guide](session.md) to understand its calls. Add input
only after readiness and match the input fields declared by your player scene.

**Existing game:** install a compatible `gamewave_sdk` using `gamewave sdk --help`,
apply the reference project's autoloads and configuration, and add one lifecycle
owner to your entry scene.
The [minimal Session caller](session.md#minimal-lifecycle-caller) supplies complete
callbacks. Do not also start the template entry node: one game needs one owner.
The neutral 2D World template retains its minimal [MoveSync callbacks](../move_sync/README.md).
New composed 3D Players use [Typed simulation with rollback prediction](simulation.md);
follow [First 3D game](first-3d-game.md) for the complete setup. The Typed API
remains experimental and requires explicit adoption; the template does not enable
it, and an SDK update does not migrate existing scenes or models.

A legacy player scene implements the MoveSync contract. A Typed Player binds a
game-owned model to EntitySync, with optional [3D Player components](character.md).
Installing the package alone does not synchronize an arbitrary existing player
controller. Read [synchronization choices](character.md#choose-synchronization)
before choosing or changing the scene's contract.

When designing client UI, consider the [optional SDK widgets](#optional-sdk-widgets),
including when replacing template UI or building a custom client.

Run game rules on the server. Resolve a requesting player with
`server.player_for_peer(multiplayer.get_remote_sender_id())` inside the server RPC
handler; then validate the action. A client-provided account ID is not authority.

Before adding custom personal data, follow the
[personal save lifecycle](storage.md#personal-save-lifecycle) and its complete
server-only example. The template already saves its `world_state`. Custom
buffered tasks use the optional `save_player` callback of `SessionServer.start`;
do not move final saving into a departure timer. Commit purchases and rewards
at their authoritative event, not only when the player leaves.

For replaceable world snapshots, the server can check
`server.peer_send_buffered_bytes(peer_id)` before sending. A positive value means
this connection has pending bytes on its observed WebRTC send path. With the
optional native provider, this covers connection-wide provider staging and SCTP
pending/retry work, excluding current flight and retained data with no transmit
work. Other providers use the sum of channel buffers and cannot reveal hidden
SCTP backlog. Skip that snapshot and try the next fresh one.

Zero means no pending bytes on the observed path; it does not confirm delivery
or an empty end-to-end path. A value of -1 means no counter is supported (for
example ENet); retain the game's normal pacing instead of assuming an empty
queue. A value of -2 means the connection is unadmitted, disconnected, not ready,
or a supported query is unavailable. Defer the snapshot; this result alone does
not establish a disconnect. Keep reliable gameplay events on their normal
delivery path. See the [delivery guide](delivery.md) for the optional
provider's installation boundary.

## 4. Verify the local integration

Import the project, then use the generated README's **Local wiring check** to run
one server and two native clients. For `godot-session`, the direct-mode launch
arguments are `--server --local-direct --port=7654` for the server and
`--local-direct --port=7654` for each client. These are passed after Godot's `--`.
Use the Godot executable supplied by your environment.

For browser testing, use a CLI that runs `gamewave dev` with Builder's controlled
Web runtime. The local host supplies the existing host-session contract and owns
session renewal; the game does not need browser JavaScript access. The SDK permits
local `ws` signaling for a trusted HTTP loopback client origin. HTTPS and unknown
controlled client origins continue to require `wss`. A browser's secure-context
flag alone does not identify HTTPS because HTTP loopback is also a secure context.

Success means:

1. The server reports listening, both clients become ready, and both show two
   admitted players. The default placeholder need not be visible or move.
2. With your player scene installed, each client controls only its own body and
   sees the other client's synchronized movement.
3. Leaving one client updates the remaining population. Rejoining works and
   connection failures produce a visible status rather than a permanent spinner.
4. If saves are enabled, restart and verify the same player's data is restored;
   a failed read must not create a replacement empty save.
5. If player settings are included, verify the entry is reachable, edits survive
   restart, and all gameplay input stays neutral while the panel blocks input.

Do not use this result as proof of browser or hosted behavior. Add capabilities
one at a time so a connection issue can be separated from a game-rule issue.

For a local game connection with real remote identity and platform APIs, use the
[local development workflow](local-development.md). Its acceptance scope is game
logic and synchronization; cloud allocation and World lifecycle remain separate.

## 5. Complete the hosted connection

Use the project's existing release workflow and the installed CLI help for
build/publish syntax. New Godot templates declare `"engine": "godot"` in the
project's `manifest.json`. The CLI also accepts existing Godot projects that
omit `engine`. Keep the template's runtime identifiers: `godot-web` for the
Web client and `godot-headless` for a dedicated PCK server. The client-only
template declares only the client runtime.

Every new release requires explicit top-level JSON booleans `is_free` and
`supports_party` in the project's root `manifest.json`, alongside `game` and
`schema_version`. They declare free access and permission for platform party
play independently. Review both values for your game: explicit `false` is valid
for publication; `true` does not override World, routing, public availability,
capacity or admission requirements. Missing or `null` declarations are rejected
with HTTP 400 / `INVALID_ARGUMENT` (`24040001`). Historical releases retain
their compatibility behavior, but an existing project's next new release needs
both fields. Updating the SDK does not rewrite the project's root manifest.

Before entering through the platform, confirm:

- Client and server artifacts contain compatible SDKs and the intended game content.
- The release is bound to the same game/environment as the project. For a World,
  `manifest.json` declares `runtime_kind="world"`, `world.definition_id`,
  `initial_map_id` and maps containing that initial map.
- The chosen template's required exports and transport configuration are present.
  A code merge or installed SDK version alone is not a published game release.

Launch the published game through its supported authenticated host. Confirm two
real players become ready, see each other, leave and rejoin. Test Web separately
when it is a delivery target. Confirm persistent data and owner-only controls
against the real backend if the game uses them. These are the hosted acceptance
checks; native direct-mode success does not establish them.

Add only the capabilities your game needs from the [guide index](README.md).

## Optional SDK widgets

Reuse an existing widget when it fits the game, including custom clients.
All are optional: decide from requirements and existing UI without a separate
confirmation step, and briefly report relevant choices at delivery. Reuse any
panel already supplied by the template or entry.

| When useful | Widget | Integration |
| --- | --- | --- |
| Audio or keyboard controls | `SettingsPanel` | Bind `PlayerPreferences`, add a reachable entry, and optionally group actions or add game-owned sections; see [player settings](../preferences/README.md). |
| Local diagnostics in exported clients | `GameConsole` | Current-game owner, maintainer or editor access is required in both builds; custom commands also require an internal build. See [client console](console.md). |
| GameSession multiplayer where text communication fits | `GameChatPanel` | Bind the existing `session.chat` and offer only the intended scopes; see [runtime chat](runtime-chat.md#use-the-sdk-panel). Solo games can omit it. |
| Managed assigned-Match entry and countdown | `MatchWaitingScreen` | `MatchEntry.show_waiting_screen` defaults to `true`; keep it or set it to `false` for a custom screen driven by `entry.status` and `entry.changed`. Cancel awaits `entry.leave()` and checks `result.ok`. |

For declared [Game Config](game-config.md), use **Game menu > Game configuration**
in the platform widget. Neither game HUDs nor SDK session entry should mount a
parameters launcher or a second editor. Games only declare and consume settings
with `GameParameters` and acknowledge server application.

Installing the SDK alone does not mount settings or chat panels. Keep selected
widgets connected when replacing template UI. While settings block input or chat
has focus, gate gameplay callbacks/polling and submit complete neutral input;
network and simulation keep running. Check opening, typing, closing and rejoining
without gameplay misfires, plus chat scope isolation and custom waiting UI.

`LobbyScreen` and `ChatOverlay` are advanced platform/lobby UI. Ordinary chat uses
the existing public `GameSession.chat`; do not inspect `Match` internals, start
another session or mount a second lobby overlay to obtain chat.

### Shared appearance

SDK widgets use `GameWaveTheme` by default. Set **GUI > Theme > Custom** in the
client's `project.godot` to apply your Theme, including to entry-owned panels.
Widgets combine it with SDK defaults at creation and keep project fonts.
Contiguous parent Controls' themes override the project Theme; an individual
widget's `theme` takes precedence. Set overrides before adding the widget:

```gdscript
var panel := SettingsPanel.new()
panel.theme = preload("res://themes/settings.tres")
add_child(panel)
```

`MatchWaitingScreen.theme` follows the same precedence. Use standard Godot theme
items or the variations `AccentButton`, `GameWaveHeading`, `GameWaveTitle`,
`GameWaveCaption` and `GameWaveBackdrop` / `GameWaveOverlay` (`panel` StyleBox).
Change resources rather than SDK children. Runtime replacement uses
`panel.theme = GameWaveTheme.create_theme(custom_theme)`; existing widgets do not
recompose automatically. Legacy lobby icons/metadata use `GameWaveUI` colors
`accent`, `info` and `muted`, separate from control StyleBoxes.

## When a step fails

For unknown SDK classes, check installation, Godot import and template autoloads.
For startup, readiness, saves or departure, use [Results and failures](results.md).
Report the failed step and error code without credentials. Projects using old
addon directories should first follow [package migration](package-migration.md).

## Controlled Web capabilities

SDK 1.3 Web exports support both the existing fixed host and the official Godot
engine with its external host. The SDK selects the runtime-provided
`GameWaveBridge` data/byte capability when present; otherwise it uses Godot's
standard JavaScript bridge. It does not require a custom engine singleton, injected
compatibility Autoload, browser object handles or a custom input ABI. Games keep
the same GameSession, resource pack and GameLocalSave calls. No new socket,
signaling service or other network path is added.

Create `var saves := GameLocalSave.new()`, then keep using `saves.status()` and
`await saves.flush()` on supported old and current hosts. An advertised capability
ABI uses the launch save state and its bounded flush task. Hosts without an advertised
ABI keep their existing Web save status, submission and completion-poll path.
An invalid advertised ABI or a refused/failed capability task remains an explicit
failure; the SDK never retries that write through a legacy adapter. Only a
confirmed `PERSISTED` result sets `persisted` to true. A retiring backend or
unconfirmed completion remains visible to the game.

When selecting official Godot, use the matching builder profile and export both
client and server. Existing published games keep their SDK and build artifacts.
New World projects select standard input (`gamewave/input/profile="legacy"` in
`project.godot`, the existing build-wire name). For an existing game that explicitly
requests `"unified-v1"`, keep the fixed runtime to preserve its input contract.
An SDK-only update retains its default camera Pan look and fractional wheel zoom,
as well as the historical native mapping, without changing game configuration.
A deliberate move to official Godot instead selects `"legacy"` and requires
control validation. Standard Web hosts use standard camera event mapping even
if an old profile setting remains. Explicit ORBIT/ZOOM modes remain optional.

Older SDK releases remain on a builder-selected compatibility profile. That code
belongs to the builder. SDK 1.3 chooses its host before dispatch and does not
retry denied, malformed or retired-host replies through another interface. An
incomplete existing bridge fails closed. Fixed hosts own their save sync tickets;
only an accepted standard-host flush requests the official filesystem sync. Host identity, cache
ownership and confirmed-save rules stay enforced.

The standard host parses JSON data before source execution; arbitrary JavaScript
source evaluation remains denied at the external import boundary. Optional browser-only frame,
resource timing, socket and error probes report unavailable until the platform
provides those capabilities. Godot frame, HTTP and connection measurements remain
available. The legacy `login_connection_warmup` setting is retained for config
compatibility but does not dispatch requests; login uses its ordinary route and
never waits for warmup. These changes do not disable gameplay or SDK error logs.

## Native server admission

Hosted player admission has a fifteen-second total HTTP budget: at most ten
seconds for the first request and at most five seconds for one recovery request.
After a network failure or timeout, the SDK uses a fresh connection and repeats
only the exact original admission operation. MPS returns the same committed
receipt; no new ticket, operation ID or Visit is created. Explicit HTTP refusals
and TLS certificate errors are not retried. A departed peer or retired runtime
cannot start recovery. Concurrent managed joins using the same credential are
rejected with `TICKET_REJECTED` (409) while the first admission remains pending.
Bot admission keeps its separate confirmation protocol.
Games keep the same public entry calls and do not implement network retries.
An unavailable authority can still prevent entry with `ADMISSION_UNAVAILABLE`; server failures retain a
bounded connection phase and dispatch status for diagnosis. Re-export both
client and server packages to adopt SDK changes in an existing game.

## Debug SDK versions

Games do not supply diagnostic version fields. The Web bridge reports only the
installed `gamewave_sdk/package.json`; internal platform modules share that
package and do not have a separately reported SDK version.

The dedicated server writes its own package version to its host-managed ready
marker. A compatible Runtime Host and MPS carry that optional value with the
validated assignment, release and runtime epoch to the client's connection
context and Debug panel. Client and server packages may differ. Older components
or missing/invalid metadata leave the server SDK unknown; diagnostics never
change readiness, admission, renewal, storage or departure. Re-exporting a game
is required to change its embedded SDK; a current catalog version is not evidence
of the version running in an older published server.


### Managed client Host capabilities

A compatible managed runtime registers `GameWaveHost` before SDK autoloads and
provides its read-only `app_context` property. The SDK selects `gw.capabilities/1` automatically; existing games keep their public
`GameSession.start()`, commerce, resource, input and save calls after upgrading the
SDK and rebuilding. No game script or project setting enables the capability ABI.
The earlier transitional launch singleton is no longer provided; games using that
transitional SDK must upgrade and rebuild. Historical SDKs using the original Host
methods remain supported during the additive rollout.
Legacy Host Bridge and Web session adapters are selected only when the Host does
not advertise the property; an invalid property never enables these adapters.
The same rule applies to entry observations and browser visibility: an invalid
property cannot enable legacy observation reads or signals, and visibility is unknown.
An invalid advertised app context fails with `HOST_ABI_INVALID`; an incompatible
published game must be rebuilt rather than requesting hidden Host operations.

SDK services own World selection, protocol messages, heartbeats, profile, player
storage, commerce HTTP and telemetry batching. The HTTP request API is shared.
Negotiated Native and Web request handles accept method, relative path, headers
and bytes without HTTP/1.1 stream envelopes. Older Native Hosts retain HTTPClient
over their controlled stream. The SDK selects the available path before sending;
a failed structured request is never replayed through the legacy stream.
Native and Web Hosts provide the fixed HTTP/WebSocket factories, authorized cache leases, independent input
bindings, versioned events, save persistence and two platform UI factories. Native
also retains its existing ENet binary channel. Existing WebRTC stays in the SDK.
Host-owned credentials remain private, including their existing fixed WebSocket
message fields; there is no new ticket or auth exchange for a game to implement.

`GameWave.host_bridge()` keeps its public operation names as SDK-local mappings
to `commerce_open_cashier` and `play_check_access`. Its catalogs list only granted
capabilities and event topics; unsupported extensions return `unavailable`.
Ordinary games cannot acquire the separately injected trusted preview port.
Standalone, server and historical Host integrations retain their existing paths.
Local contract tests do not establish hosted payment, deployment or OS acceptance.

### Platform menu in Web games

The platform can place its own menu above the game without changing the normal
`GameSession.start()` caller. The existing Web bridge automatically supports an
allowed parent's UI-only overlay channel. Once that host connects, Escape opens
its menu and releases pointer lock; no host means the game keeps its existing
Escape behavior. Opening the platform menu does not pause a multiplayer game.
Use the platform's fullscreen control to include both the game and its menu.
Older Web exports need an SDK upgrade and re-export for iframe keyboard support;
the platform's clickable/touch menu remains available. See the
[Web host bridge contract](../platform/README.md#web-host-menu-integration) for
advanced host integrations.

### Ready World connection preparation

Normal `GameSession` entry can use its confirmed Ready World snapshot to request
a connection grant without an extra Runtime status query. This changes no game
call or server authorization rule. A stale hint explicitly refused as not ready
returns to the existing observation path with the same issuance key and original
deadline. Unknown issuance outcomes are not automatically replayed. A selected
Ready World can combine authorization and RTC attachment on the existing lobby
connection while asserting the selected runtime epoch. Older services safely
retain status observation and separate authorization/attachment. Transfers,
native transports and advanced calls retain their existing protocol. Readiness remains a server decision, separate from
client transport connection and authoritative gameplay readiness.

Selected World entry still reports `WORLD_GENERATION_CHANGED` when its instance
is replaced. `RUNTIME_STATUS_INVALID` rejects malformed generation material; an
internal `RTC_GRANT_ATTACH_UNSUPPORTED` refusal retains the original fallback.
No game-side credential handling or additional API call is required.

Trusted-host context timing is optional diagnostic data supplied by the host.
Its rollout is controlled entirely by the host; the SDK has no diagnostic URL
switch, game allowlist or project setting. Without supported host timing data,
the bridge does not collect receipt timestamps or create/upload this observation.
Games need no new call. Omitting these data does not disable combined World
authorization, other logs or normal lifecycle behavior.


### Updating clock registration

Use a current GameWave CLI for SDK installation and updates. `sdk install` and
`sdk update` automatically select the SDK clock adapter for the standard Netfox
synchronizer registration and enable SDK editor setup. No separate registration
command or gameplay code change is required. New World projects already carry
the matching settings.

The installer preserves custom synchronizers and unrelated project settings.
Custom synchronizer subclasses must inherit the SDK adapter explicitly to use
its policy. Downgrading to an older SDK without the adapter restores the standard
vendor registration and removes the unavailable SDK editor plugin. Import and
export again after an SDK update. Published game packages retain their embedded
SDK until rebuilt and republished.

## Managed Match Host proxy

An approved TEST Match may start the server with the Host proxy v1 control
mode. Start managed matches through the existing session server entry point.
The SDK reads the runtime-owned startup context, gets the assigned listeners
from the local HTTP hello, and uses the local WebSocket for server signaling.
It sends the client's JoinTicket through the same runtime admission API used
by the game and retries temporary startup conflicts using the same request ID.
ENet and WebRTC continue to carry game traffic directly.

No game code needs to handle the Host bearer or MPS signaling credentials.
Publish opted-in server packs through the controlled build. Published packs
without the opt-in keep their existing startup and admission route. This
first mode supports managed Match startup, first admission and signaling.

A missing or malformed local context or an unsuccessful hello stops startup
with `LOCAL_CONTROL_HANDSHAKE_FAILED`. An unknown control mode stops startup
with `LOCAL_CONTROL_PROTOCOL_MISMATCH`. A malformed player credential can
return `MALFORMED_TICKET` before an admission request is sent.

Player IDs are MPS-assigned values scoped to the game. Follow
[game-scoped identity](storage.md#game-scoped-player-identity) for legacy/opaque
compatibility, rebuilding hosts and Storage keys; games add no identity wiring.
