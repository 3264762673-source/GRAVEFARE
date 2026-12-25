# Gameplay session API

`GameSession` coordinates entry, authoritative gameplay readiness and client
MoveSync. `SessionServer` assembles the authoritative runtime, game transports
and server MoveSync. Games supply their player scene and gameplay behavior. SessionServer is the
GameServer class; World is a continuous model, not a second required object.
Gameplay calls are separate from the retained advanced adapters, which the advanced
sections below describe. A player's synchronized
body in a map is its Character; NPCs, bots and other objects are not players
(see "Synchronized objects" in the MoveSync README).

## Client

```gdscript
var session := GameSession.start(self, {"player_scene": PLAYER_SCENE})
session.on_ready.connect(_on_ready)
session.on_failed.connect(_on_failed)
session.online_count_changed.connect(_show_online_count)

# Input is accepted only in READY, while the player has a Character.
session.set_input({"move": direction})

# READY does not imply that authoritative state is still advancing. Observe the
# separate sync-health stream; do not change is_ready() semantics in the game.
session.sync_health_changed.connect(func(previous: String, current: String, details: SessionSyncHealth) -> void:
	if current == GameSession.SYNC_HEALTH_STALLED:
		show_reconnecting_hint()
)

# Maps: the server sends the player to a map, including on first entry.
session.transfer_started.connect(func(transfer: MapTransfer) -> void:
	if transfer.scene_required:
		transfer.ready(load_map_scene(transfer.map_name)))   # or transfer.fail(reason)
session.transfer_completed.connect(_on_map_entered)
```

Every entry, first or after a reconnect, and every map change is a transfer.
`transfer_started` fires before `on_ready` on first entry. For the default map `main` and for a
teleport inside the current map there is nothing to load: `scene_required` is
false and the SDK has answered. Otherwise load the map and call
`transfer.ready(scene)`, which mounts it at `/root/Maps/<map_name>`, or
`transfer.fail(reason)`. A session that never connects `transfer_started` fails a
transfer that needs a scene with `map_loader_missing`. A client that answers
neither `ready` nor `fail` within the server's `transfer_timeout_seconds` (default 30)
is disconnected, and the server operation ends `MAP_TRANSFER_DEPARTED`
(`ready_timeout`). Between maps the player
has no Character and `set_input` returns `ERR_UNAVAILABLE`; the session stays READY.

`player_added(player_id, character)` passes the **peer ID** despite its parameter name, while
`GameSessionContext.player_id` is the game-scoped identity string (a legacy account ID or an opaque alias). They are different values (see [Find the local Character](../docs/session.md#find-the-local-character-on-the-client)).
In a map the server opened with a view radius (area of interest), `player_added`
and `player_removed` follow what this player sees: another player appears when it
comes into range, with its current position, and disappears when it leaves. Leaving
frees that player's node on this client; coming back spawns a new node and fires
`player_added` again, so drop references in `player_removed`.
`entity_event(player_id, event, payload)` delivers the server's one-off events
about a player (a hit, an effect) while this client sees that player; each event
arrives at most once.

`session.context()` returns a detached `GameSessionContext`, or `null` before a
connection context arrives. Read `context.game_id` and `context.session_id` for
the bound game and current session; readiness still requires `on_ready` or
`is_ready()`. Custom legacy adapters that omit game identity leave `game_id` empty;
a supplied non-string game identity fails entry with `RESULT_INVALID` before
authentication/readiness events, instead of coercing it or publishing a null view.
Context views retain the existing client diagnostic lifetime after failure/close;
they do not authorize input or storage access.

`sync_health()` returns `UNKNOWN`, `HEALTHY`, `STALLED`, `PAUSED` or
`RECOVERING`. It is independent of `is_ready()`: a READY session whose transport
stays connected but whose authoritative tick stops advancing becomes `STALLED`.
Map transfers, World transfers and an inactive room gate report `PAUSED`;
transport recovery and known reliable byte-channel holes report `RECOVERING`. A
known reliable hole cannot be cleared by authority tick progress alone. A hole
that cannot be repaired fails through `on_failed` with `RELIABLE_STREAM_GAP` or
`RELIABLE_RECOVERY_TIMEOUT`; re-enter after handling the failed session. `sync_health_changed` carries a detached typed `SessionSyncHealth` with the mode,
authority tick, progress age and pause reason. Ordinary authority/input stalls remain advisory and do not start an infinite
reconnect loop; the game decides whether
to warn, pause input or recover. A session that has a `rooms` owner reports
`PAUSED (rooms_not_ready)` whenever no run currently accepts input; lobby/run
lifecycle should be read from the room API, not interpreted as a synchronization
stall.

Default managed World entry resolves the bound game's published release after
host identity is available; game code supplies neither a shard/session ID nor
credentials. Invalid publication/configuration fails explicitly. World selection,
entry adapters and their implementation contracts are described in the advanced
section below, not additional ordinary game steps.

If a retired managed session leaves identity/lobby initialization in flight, the
next managed entry waits for that operation and then continues automatically.
It does not replace pending options or reset the total startup deadline. Games
need no `INITIALIZATION_IN_PROGRESS` retry loop. Cancellation and identity
replacement prevent late completion from preparing a connection. An incompatible
legacy room/raw-transport initialization still fails explicitly instead of being
silently adopted.

If control is lost before admission, the SDK restores control and re-establishes
the same World reservation before continuing connection preparation. Recovery is
bounded by SDK and session deadlines; cancellation, identity changes and invalid
selection remain terminal. Games do not add a re-entry or heartbeat callback.

Options remain an extensible setup dictionary. Ordinary games use:

| Option | Meaning |
| --- | --- |
| `player_scene` | The player's Character scene, shared with the server |
| `supported_transports` | Capabilities; default native `udp,webrtc`, Web `webrtc` |
| `start_timeout` | Total seconds through READY; ordinary managed World defaults to 150, Match/injected entry to 30; explicit values override and nonpositive disables |
| `grace_seconds` | Existing post-readiness recovery deadline; default 30 |
| `sync_stall_seconds` | Seconds without authoritative tick progress before `sync_health()` becomes STALLED; default 3 |
| `sync_health_interval_seconds` | Health sampling interval; default 0.25 |

Custom integrations may still supply `integration`. This advanced contract exposes
`start_session`, `leave_session` (or legacy `return_to_lobby`) and the documented
platform signals. Injected nodes are borrowed. Managed transport scripts/signaling
are runtime setup options; ordinary gameplay does not manipulate them or tickets.
GameWave uses Platform structurally and does not require it for injected adapters.
Platform SDK does not import GameWave or its transports.

## Milestones and lifetime

`on_connected` means transport setup. `game_started` at the integration boundary
means transport connection plus admission-request dispatch. `on_ready` requires
current authoritative local entity evidence or a validated custom-adapter
`gameplay_ready` event; it does not promise that the entire world has replayed.
`start_operation()` succeeds only at that READY boundary. Entry success alone
keeps its operation pending and its single total deadline armed.

When Platform is present, its runtime admits players before MoveSync spawns their
entities in both managed and local debug modes. A transport connection or rejected
identity cannot produce the local entity used as readiness evidence. Standalone
MoveSync without Platform retains its explicit peer-based compatibility contract.

`SessionOperation.cancel()` cancels observation: it suppresses that handle's result
and completion callback. It does not retire the session, suppress `on_failed`,
disable the readiness deadline or undo remote work. Use session leave/close for
lifecycle retirement.

```gdscript
var departure := session.leave()
if not departure.is_done():
    await departure.completed
var result: SessionResult = departure.result()
```

Default SDK-owned entry: leave retires local input/sync/peer work, requests World
leave when applicable, releases the active session and queues its owned nodes for
removal before completing. A new `start()` may run from the completion handler.
Backend failure remains visible even though local resources are retired. Pending
World enter may produce `WORLD_LEAVE_UNCONFIRMED`; local cancellation is not proof
of backend departure. Repeated pending leave callers share one operation.

Borrowed integration: leave retains the historical IDLE session and borrowed node;
call `close()` when finished. `close()` is idempotent local cleanup for either path.
It settles pending operations as canceled and never confirms World departure.
Configuration-equivalent repeated start calls share the active session; different
hosts/configurations are rejected through `last_start_error()`.

## Optional World persistence and parameters

Ordinary game code does not call Platform or runtime internals. `GameParameters`
provides detached `get_value`/`changed` views whose subscriptions follow a host
node's lifetime. Set `parameters: true` in server start options to read/watch
published rules before listening, independently of World persistence.
`GameParameters.watch` may precede host tree entry or SDK service initialization;
it binds automatically, supplies detached fallbacks meanwhile and removes its
temporary observer after binding. Host exit or explicit close cancels pending
binding permanently. No game-side initialization polling is required.
`SessionServer.parameters_applied(revision)` reports server rule application; it does not acknowledge every client's delivery.

Pass a live `WorldPersistence` node as `world_state` to `SessionServer.start()` to
add optional player-state preparation and checkpoints. It needs a game-owned
`WorldStateAdapter`; SDK owns the account/Visit binding, locks, receipts and drain.
The default store is `session_players`; `store_name` selects another store. Match
hooks and World persistence are separate assemblies. Invalid or already-bound
components fail startup explicitly. Injected runtimes must provide usable Storage
when opting into world_state; absence returns WORLD_STATE_CONFIG_INVALID without
partial binding. An optional checkpoint interval comes from that bound runtime,
with a five-second default when its parameter reader is absent.
Existing starts without this option retain
their behavior. The component's RPC path must match on client/server.

See the [shipped integration example](../README.md) for adapter responsibilities
and read-only parameters. Raw runtime injection and existing Platform APIs remain advanced compatibility
contracts. New World persistence runtime binding is internal to the SDK.

## Authoritative server

```gdscript
var server := SessionServer.start(self, {"player_scene": PLAYER_SCENE})
server.listening.connect(_on_listening)
server.failed.connect(_on_failed) # SessionResult
```

### Maps

```gdscript
var server := SessionServer.start(self, {
	"player_scene": PLAYER_SCENE,
	"entry": func(peer_id: int, saved: MapEntry) -> MapEntry:   # optional
		return saved if saved != null else MapEntry.new("town", {"position": SPAWN}),
})
server.open_map("town", TOWN_SCENE.instantiate())
var operation := server.transfer(peer_id, "town", {"position": door_exit})
```

Every player starts in the default map `main`, a plain node in the main scene
tree's world, so a single-map game needs none of this. `open_map(name, content)`
mounts a game map at `/root/Maps/<name>` as a SubViewport with its own 2D and 3D
worlds; names match `^[a-z0-9_]{1,32}$`. The game may connect server rules
(doors, triggers) to `content` before handing it over; opening adds physics bodies,
so defer it out of physics callbacks. `close_map(name)` frees the map once no
member and no transfer holds it, and rejects new transfers meanwhile.

`transfer(peer_id, map_name, initial_state)` destroys the player's entity and
spawns a new one, with a new generation, in the target map after the client has
loaded it. For a typed Character, `initial_state` contains optional overrides of
declared State fields. The SDK merges them into the complete canonical State,
so health, cooldowns and other movement-dependent fields survive transfer without
another capture callback. Typed map checkpoints validate and preserve that full
State; malformed version-two records cannot silently reset it. For a legacy
Character, keys remain its `_move_state()` properties and `_move_data()` fields,
and map checkpoints keep the state properties only.
The returned `SessionOperation` is rejected synchronously
(`MAP_TRANSFER_REJECTED`, `details.reason`) or completes with `ok`,
`MAP_TRANSFER_FAILED_REENTERED` (the client could not load the map and returned
to its origin) or `MAP_TRANSFER_DEPARTED`. A transfer to the current map is a
teleport without interpolation. Options `transfer_timeout_seconds` (default 30)
and `checkpoint_deadline_seconds` (default 60) are positive seconds.

`set_movement_data(player, values)` writes declared `_move_data()` fields of the
player's live Character, for example `{"locked": true}` on death. The SDK applies
the write inside the simulation, so rollback keeps it. Call it outside the
rollback loop (for example from an `after_tick_loop` handler). It returns
`ERR_UNAVAILABLE` inside the rollback loop or without a live Character (for
example during a transfer) and `ERR_INVALID_PARAMETER` for an undeclared field or
a value of the wrong type.

### Server rules over live Characters

A server rule that reacts to where players are (a hazard zone, a knockback, a
capture point) runs on the **server**, in game code you own such as
`game/hazard_zone.gd`. To find the admitted players and their Characters:

| Call | Use | Status in code |
| --- | --- | --- |
| `MoveSync.all()` | New `Dictionary` peer id (`int`) to live Character `Node`, every map; server entities (`spawn_entity`) are not in it | public |
| `server.player_for_peer(peer_id)` | Verified `GamePlayer` of an admitted peer, else `null` | public |
| `server.character(player)` | The player's current Character, `null` when offline or during a transfer | public |
| `server.map_of(player)` | Name of the player's map, `""` when offline, stale or in a transfer | public |
| `server.players()` | New array of admitted `GamePlayer` handles | marked `@experimental` ("opt-in typed simulation"); the code does not mark the other four |

Iterating `MoveSync.all()` and resolving each peer with `player_for_peer()` uses only
the unmarked calls. Skip a peer whose `player_for_peer()` is `null`: it is leaving,
or it is peer 1, the server's own Character, which MoveSync spawns only on a server
without the `Platform` autoload (templates always have it). Resolve Player, map and Character
again at every use; none may be cached across ticks.

A Character is not a child of its map's scene: it sits under a plain `Characters` node
next to it, so its `position` equals `global_position` and the map scene's own root
transform does not apply to it. Read points placed in a map scene (zone centers, spawn
markers) with `global_position` to compare them with a Character. All maps share one origin,
so positions in different maps overlap numerically: filter by `map_of()` before
comparing them with a point or with each other.

In rollback mode a Character's `position` between ticks is a display value, so read it
in a `NetworkTime.after_tick_loop` handler connected before Characters spawn (for
example in the node's `_ready()`), not in `_process`. netfox runs the tick's simulation
in its own `after_tick_loop` handler, connected at startup, and each Character's
interpolator restores the display value in a handler connected when it spawns; a
handler connected in between reads that tick's simulated results.

The rule node gets the `SessionServer` from the node that started it. The SDK has no
public accessor for the running server (`SessionServer.start()` returns it, and returns
`null` while another one is alive), so keep the return value and hand it over, as the
template's `client/session_root.gd` keeps `_server` (its inline `_ready()` branch plays
the role of `_start_server()` below):

```gdscript
# Server entry script (template: client/session_root.gd, server branch)
const HazardZone := preload("res://game/hazard_zone.gd")

func _start_server() -> void:
    _server = SessionServer.start(self, {"player_scene": player_scene})
    if _server == null:
        get_tree().quit(1)
        return
    var zone := HazardZone.new()
    zone.name = "HazardZone"
    zone.server = _server          # set before add_child so _ready() can use it
    add_child(zone)

# game/hazard_zone.gd, server only
var server: SessionServer

func _ready() -> void:
    NetworkTime.after_tick_loop.connect(_after_tick_loop)

func _after_tick_loop() -> void:
    if not is_instance_valid(server):
        return
    for peer_id: int in MoveSync.all():
        var player := server.player_for_peer(peer_id)
        if player == null or server.map_of(player) != "field":
            continue
        var character: Node = server.character(player)
        if character != null and character.position.distance_to(ZONE_CENTER) < ZONE_RADIUS:
            _knock(player)   # set_movement_data with a serial; see the MoveSync guide
```

Apply the result with `set_movement_data()` (described under Maps above) and a serial the Character
consumes once; the [MoveSync guide](../move_sync/README.md#when-a-server-data-write-takes-effect)
explains when that write lands.

### Area of interest

```gdscript
server.open_map("field", FIELD_SCENE.instantiate(), {"view_radius": 40.0})
var aoi := server.map_aoi("field")
aoi.set_interest(member, leader, MapAoi.ALWAYS)   # or MapAoi.NEVER; clear_interest()
aoi.publish(attacker, &"hit", {"damage": 12})     # outside the rollback loop
```

`view_radius` in `open_map()` options turns on area of interest for that map: each member receives only the entities
within that horizontal distance of its own entity (XZ in 3D, XY in 2D). Without it
the radius is INF and every member sees every entity. For the automatically
opened `main`, set `main_view_radius` in `SessionServer.start()` instead.
The optional `main_view_margin` narrows entry while retaining the radius
as a hard distance limit. See [the server recipe](../docs/simulation-recipes.md#a-map-with-a-view-radius).
A finite radius needs a `Vector2`/`Vector3` `position` field in the game's typed State (including
`MotionState2D`/`MotionState3D`), or `position` in the legacy character's
`_move_state()`. The generated typed catalog must be valid. Pick the
radius from the camera range and the largest interaction distance; this AOI
centres on the player, so it does not suit a camera that pans away from it.

`map_aoi(name)` returns the map's `MapAoi`. The relation changes only at tick
boundaries. `set_interest()` forces a directed pair to always or never be visible,
regardless of distance; the own entity is always visible. `publish(entity, event,
payload)` sends a one-off event to the members that see `entity` at the next
boundary; it is refused inside a rollback loop (publish from logic that reads
confirmed state), for an entity not in this map, and for a payload with anything
but plain values. `observers_of()`, `visible_to()` and the
`entity_entered_view` / `entity_left_view` signals report the relation.

The `entry` option enables map persistence: the SDK keeps each player's map and
initial state in the Visit-authorized Storage record of the SDK-reserved
store `world.gamewave.map_checkpoint` (per selected World; an in-memory store outside a
managed World), and asks the hook where a joining or
returning player enters. `saved` is null when there is no record. A result naming
a map that is not open refuses the admission. Without `entry`, every entry goes to
`main` and nothing is stored. The record is written when the player enters a map and
on every transfer to another map, with the state the player entered it with, and
when the player leaves a map-routed World for another World, with its state at
departure (only if the close hook succeeds); never at logout or periodically. Restore an in-map position with
WorldPersistence. The SDK
server does not read the manifest's `initial_map_id`: with no record, your hook
chooses the map.

After `listening`, `server.context()` returns a detached `GameSessionContext`
with `game_id` and the platform-assigned `session_id`. It returns `null` before
listening, after stop/runtime retirement, or when either identity is absent.
Client-only fields remain empty and `resumed` is false; `raw` contains only the
two identity keys, without credentials, paths or runtime internals. The game ID
comes from the canonical project binding; the session ID comes from runtime
assignment. Advanced injected runtimes may optionally supply `game_id()` and
`game_session_id()`; lacking these methods does not change their startup contract.
This identity projection does not provide an authorization capability.

Internally, the SDK runtime owns admitted membership. Runtime Host supplies listeners
and signaling through its public runtime contracts. The assembler starts MoveSync
when the engine peer is installed and reports listener readiness only after all
listeners and synchronization are ready. Failure/stop retires only owned resources.
An existing MoveSync owner or live engine peer is rejected before startup.
`stop()` releases the active server slot, retires the runtime's transport/admission
scope and clears its admitted roster; scene removal stops it automatically.
A retired runtime cannot be restarted. Supply a fresh runtime for a new server
assembly instead of reusing stale admission state.

Managed World RPC admission automatically registers a Visit, prepares optional
game state and confirms ACTIVE before publishing the admitted player. Visit
heartbeats are independent of lobby control connections. Departure confirms
CLOSING, game persistence and CLOSED. Both ENet and WebRTC use the same platform
owner. The session template supplies its WorldStateAdapter; SDK binds persistence automatically; games do not
supply heartbeat or drain code. Unknown saves cannot produce successful drain,
even after Visit expiry. The owner ACKs only after all admissions/saves/closures
and SDK persistence finish, then publishes the matching `world_drained` result.
Before closing the peer or exiting the process, SDK retires SessionServer and
MoveSync and emits one successful `server.closed` result. Games need no drain
callback or error filtering. Unexpected listener/MoveSync loss still emits a
failed terminal result. This ordering also applies when managed automatic exit
is disabled; the platform retains ownership of the eventual process decision.
Assigned Match completion keeps its existing close coordinator and delivery tail;
Runtime Host/backend still own delivery, drained receipt and provider release.
For custom personal saves, use the optional `save_player` Callable(GamePlayer)
in `SessionServer.start` and follow the
[personal save lifecycle](../docs/storage.md#personal-save-lifecycle). It composes
with `world_state` and participates in departure, transfer and managed drain;
await actual write results before returning SdkResult. It is separate from
the shared World `save` callback and from assigned MatchGame saving.
See [the platform contract](../platform/README.md) for optional
`configure_world_persistence(prepare, save)` hooks and advanced manual helpers.
The backend World admission response must include string player/Visit identifiers,
Visit state and an integer Visit sequence; malformed material fails before gameplay.
No game RPC wire format or listener declaration changes are needed. Hard `stop()`
is local cancellation and does not establish successful remote drain.

Changing or empty membership does not start or finish a round. Managed drain,
admission/capacity and host lifetime remain backend/runtime policy. The template
cannot override them. Advanced fixture injection may supply `runtime`; listener
startup deadline is `startup_timeout_seconds` (default 25, positive).

Explicit native debug mode uses `--local-direct` on both endpoints, in debug builds
only (otherwise the server fails with `MANAGED_RUNTIME_REQUIRED`). Development
options `--port` (default 7654 on both ends; clients connect to 127.0.0.1) and
`--max-clients` (default 128) belong to this adapter, not game rules. Release
or Web clients reject local mode. Managed errors never select local mode.
Optional `--local-user-id` is a development identity of 1 to 20 decimal digits
without a leading zero. The server rejects invalid values and disconnects that
peer; client startup fails through the existing transport-failure path
(`ENGINE_SERVER_DISCONNECTED` on native ENet). This is not production authentication. Omitting the option uses a peer-derived debug identity.
Local clients expose the bound `game_id` and the historical development label
`local-session`. This label is not a global session assignment; an ordinary local
server therefore returns `null` from `context()` rather than inventing one.

MoveSync owns its signal subscriptions and retires them during tree exit as well
as explicit departure. Stopping an already detached runtime is safe and
idempotent; direct process teardown does not confirm remote World departure.

## Population and compatibility

Read-only `online_count` and `online_count_changed` count admitted clients in the
current authoritative session, including self. Server peer/entity ID 1 and other
shards are excluded. MoveSync visibility and entity count do not define population.
The server reads the existing runtime roster and stores request subscriptions.
The client retains a detached public member projection, never admission authority.

`member_joined(member: SessionMember)` and `member_left(member: SessionMember)`
carry `peer_id`, `display_name` and `joined_at_unix_ms`; credentials and account IDs
are excluded. Subscribe once after `start()`. The first snapshot is a silent
baseline. Subsequent current revisions announce changes once; local teardown
clears the projection without announcing that every remote player left. A reused
peer ID with a changed join timestamp emits departure followed by arrival.
Timestamps are descriptive, not cryptographically unique incarnation IDs.

`members() -> Array[SessionMember]` reads the current snapshot, including the
silent initial baseline and this client. It returns an empty array outside
READY or before the first roster arrives. Each call returns a new array and
new member records; editing or retaining them cannot change SDK state. Order
is unspecified. No network request or additional roster cache is created.
Refresh nameplates on `online_count_changed`, which follows each accepted
roster revision even when its count is unchanged. Also refresh when an actor
becomes visible; membership and actor visibility have independent lifetimes.

```gdscript
func refresh_names(_count: int = 0) -> void:
    for member: SessionMember in session.members():
        if member.peer_id != multiplayer.get_unique_id():
            show_name_for_visible_actor(member.peer_id, member.display_name)
```

The game owns label creation/removal and hides its own name. The SDK supplies
public names, not authoritative account handles. The new read method is
additive; RPC signatures and membership signal semantics are unchanged.

SDK presence protocol v2 reserves `/root/GameSessionPresence`. Both endpoints
must use matching SDK versions/path/RPC signatures:

- Reliable admitted-client request `_request_roster(token: String)`.
- Authority-only reliable response `_receive_roster(token: String, revision: int, records: Array)`.

The older count handlers remain for existing SDK tests/custom integrations, but
adding RPC methods changes Godot's script contract. This is **not** mixed-version
wire compatibility: upgrade the server and clients together.

READY activates a fresh request token; suspension/leave/failure/close invalidates
it and clears the visible count. Replies must match that activation and have a
strictly newer nonnegative revision. New entries request a snapshot. Token freshness
uses a random 128-bit value. RPC authority and reliable in-connection ordering
remain Godot contract assumptions.

Local fixtures may supply `--local-name=Alice` to exercise display names; this
debug argument does not override managed authenticated identity.

This additive wire protocol is not compatible with the former new-template
`Main/Presence` protocol or older peers lacking this SDK node. Deploy matching
client/server builds. Existing room templates do not automatically enable it.
The `start_operation()` success milestone and observer-cancel/deadline semantics
are source behavior changes despite unchanged method signatures; callers that
used startup success as connection-only completion must use `on_connected` instead.

## Validation limits

The bundled netfox dependency carries a narrow rollback subscription lifecycle
fix: teardown before time synchronization is safe, and component-owned deferred
work belongs to its current tree incarnation. Rollback algorithms and wire formats
are unchanged.

Formal projections kept in the SDK repository
prove their explicit safety properties, not GDScript, filesystem, backend membership,
Godot RPC agreement or delivery. Real native ENet/WebRTC checks establish their
local transport paths, not browser, public TURN, production Runtime Host or capacity.

## Verified Player game data

`server.player(player_id)` returns a server-only `GamePlayer` from verified
session membership. When starting from a Godot connection, use
`server.player_for_peer(peer_id)`; absent/disconnected peers and retired servers
return null. Resolve an RPC sender from `multiplayer.get_remote_sender_id()`,
never from a request's claimed account/peer ID. A reused peer ID is resolved from
the new authoritative membership. Existing account and Match lookups are unchanged.
`server.player(player_id)` and the peer lookup return the same current Player.
In a Match, use `server.match_player(member.id)` for its
opaque slot. Read `id`, `display_name`, `online`; connect `online_changed(bool)`
for the last admitted connection leaving/returning. Names are snapshots, not
storage keys. Use `get_store(name)` / `get_board(name)` without account key
arguments. See [Player API and save hook](../docs/storage.md) for typed
records, game isolation, unknown-result recovery and MatchGame.save.

## Advanced entry adapters and SDK implementation

The default path resolves the `Platform` Autoload and constructs an SDK-owned
UI-independent entry. After authenticated identity is available, Platform resolves
the project's bound game and published World release, reads that game's default
World from the release's multiplayer profile and enters it through the existing
backend contract.
Game code does not need a WorldShard or session ID. Host identity remains supplied
through Platform; missing publication or invalid World metadata fails explicitly.

Advanced hosts may supply `world_shard_id` or `session_id`, or use the legacy
`session/world_shard_id` project setting. A launch-assigned session bypasses default
World resolution. An explicit shard overrides launch defaults, and two explicit
targets fail. `release_id` pins World metadata resolution; otherwise an authenticated
launch release is used when available, then the catalog selects the current release.
An explicit shard is entered with the bound
game and validated release rather than implicit backend defaults.

Custom online providers supporting managed World entry must implement typed
`resolve_world_entry(game_id, release_id) -> SdkWorldEntryResult` as well as
`send_world_command`. This also applies to an explicit shard: it now resolves
published metadata before entry, instead of relying on backend game/release
defaults. Assigned-session entry and injected gameplay integrations keep their
existing contracts. Backend HTTP/World command formats are unchanged.

The backend owns the default World identity: one logical World per game, reused
across releases (`default_world_shard_id` in the multiplayer profile). A running
World keeps its server release; see
[client and server releases](../platform/docs/client-server-releases.md). Only a
backend whose profile omits that field falls back to the legacy per-release ID
derived by the SDK. Backend
and SDK runtime capacity limits, including the current 64-player World limit,
remain deployment constraints; the template adds no gameplay roster barrier.

A managed session entry started while another managed session initialization is
pending waits for it and then continues (see above). Only a pending initialization
of a different kind, such as a legacy room/raw-transport initialization or another
connection profile, makes the entry fail with `INITIALIZATION_IN_PROGRESS` (409). It
does not cancel or take over that operation. After that initialization finishes,
close the failed GameSession and start a fresh one. Identity waiting within the
entry itself and already completed initialization remain supported.

## Chat capability

Every session owns `chat`; it activates at READY and retires on suspension/leave.
Capability errors are reported through `chat.failed`, independently of gameplay.
See [runtime chat](../chat/README.md) for SERVER/ROOM/RUN and the optional UI.

Inactivity policy negotiation uses a bounded raw-packet greeting. Older servers
can ignore it without resolving an unavailable RPC node. The client keeps its
local inactivity deadline until an authoritative policy reply arrives. Existing
clients retain the original RPC greeting compatibility path on newer servers.
