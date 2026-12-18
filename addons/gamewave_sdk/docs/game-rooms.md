# Platform rooms before gameplay entry

To read or edit permitted personal cloud saves (such as character showcase or
loadout) and browse leaderboards before joining any room—with zero gameplay
server occupancy—declare `storage.client_access` / `leaderboards.client_access`
in `manifest.json` and call `GameStorage.for_client()` /
`GameLeaderboards.for_client()`; see [Storage](storage.md) and
[Leaderboards](leaderboards.md). (`GameRoomService.get_leaderboard` is
deprecated and scheduled for removal from new SDK packages after `2026-12-22`,
while its backend route remains permanently supported.)

## Server-verified creator identity

The server-only `SessionServer.room_creator_id` returns the creator account from
authenticated World metadata, available inside `room_settings`. Compare it with
the current verified `GamePlayer.id`, resolved through `player_for_peer` for every
management RPC. Client-supplied room data is not creator identity. Do not transmit
account IDs to clients; publish only the current host's connection ID and a
game-owned host generation for UI requests. The getter becomes empty after
assignment retirement. Legacy/admin Worlds and explicit local previews can have
no creator metadata; never silently grant hosted ownership to the first player.
Host succession and Bot permissions remain game rules, not SDK room membership.

Use GameRoomService for a game-owned room browser before joining any gameplay
server. It assembles existing platform Lobby and World entry with GameSession;
it leaves the process-local RoomService and session.rooms APIs unchanged.
This optional service is independent of process-local room grouping.

The platform-room deployment model is one room per World. Reuse the selected
World identity and directory row; there is no selectable subroom layer inside
a World. Existing preparation-Lobby support retains its compatibility lifecycle;
existing local RoomService grouping remains independent of the new World room
model.

## Client integration

Put this script on a persistent game entry node. Assign the same player scene
used by your server. The platform host supplies identity; ordinary game code does
not initialize Platform, parse credentials, allocate servers or manage retries.

```gdscript
extends Node

@export var player_scene: PackedScene
var rooms: GameRoomService

func _ready() -> void:
    rooms = GameRoomService.open(self, {"player_scene": player_scene})
    rooms.session_ready.connect(_play)
    rooms.changed.connect(_render_status)
    var page: GameRoomResult = await rooms.list()
    if not page.ok:
        push_warning(page.error.message)
        return
    for room: GameRoomInfo in page.items:
        print(room.name, " ", room.player_count, "/", room.capacity)

func create_room() -> void:
    var spec := GameRoomSpec.new()
    spec.data = {"map": "ice", "mode": "tdm"}
    var result: GameRoomResult = await rooms.create(spec)
    if not result.ok:
        push_warning(result.error.message)

func join_selected(selected: GameRoomInfo) -> void:
    var result: GameRoomResult = await rooms.join(selected)
    if not result.ok:
        push_warning(result.error.message)

func leave_room() -> void:
    var result: GameRoomResult = await rooms.leave()
    if not result.ok:
        push_warning(result.error.message)

func _play(session: GameSession) -> void:
    print("Gameplay ready: ", session.is_ready())

func _render_status() -> void:
    print(rooms.status)
    if rooms.error != null:
        print(rooms.error.message)
```

`open()` only creates a host-owned service. The first command establishes platform
control and reads published runtime policy; it does not enter a hidden World.
Browse does not require player_scene. Continuous create/join requires it before
sending creation/admission. Do not also call GameSession.start: the service owns
that session. An unrelated active session or room owner is rejected. Keep the host
alive across gameplay; remove it only when retiring this room-entry flow.

The first command uses the already selected host/SDK region without requiring
game initialization or region setup code. An unchanged selected region remains
valid while runtime policy is read. If the host, identity, endpoint or selected
region changes during that read, the command returns GAME_ROOM_CANCELLED rather
than accepting a response from the previous scope. Updating the SDK requires
rebuilding published game packs; an already published Web client retains its
packaged SDK until that release is replaced.

## Room selection after host placement

`GameRoomService.open(...)` is the integration choice for a game-owned browser;
no manifest flag or duplicated entry-mode declaration is needed. Opening and
listing do not join a gameplay room. A subsequent explicit `create` or `join`
uses the returned server target instead of the host's initial placement, within
the same authenticated game, release and selected region. Startup placement is
kept immutable. Ordinary `GameSession.start(...)` callers continue to honor the
host-selected target and reject conflicting options.

The SDK binds that room command to its current control owner and exact World,
runtime epoch, wake and routing tuple. Retired or replaced identity/client/
endpoint/region, mutated targets and malformed host selection fail before entry.
This does not bypass server admission, capacity or generation checks. Explicitly
leave the current room before choosing another; failed entry is not membership.
Existing hosts need no new capability or message to support this handoff.

## Commands and observations

- `list(query)` returns a GameRoomResult with detached items, next_cursor and
  has_more. GameRoomQuery defaults to the SDK/host-selected region. World supports
  cursors and 1..100 rows. Lobby currently supports its existing first-page read
  only: empty cursor and default limit 100. Refresh explicitly; lists are snapshots.
- `create(spec)` creates and joins. For Match releases, Lobby creation already
  joins the creator; no redundant join is sent. GameRoomSpec capacity zero uses
  published policy. For World releases, it creates a target then uses managed,
  epoch-fenced GameSession entry, waiting for READY before reporting success.
- `join(selected)` accepts a typed directory row, preserving its selected scope
  and generation. A stale/full/closed target fails; no fallback target is chosen.
- `leave()` retires the owned session and room membership. Await success before
  entering another room. A failed or unconfirmed departure retains visible error
  state; local cleanup alone is not proof of remote leave.
- `set_ready(value)` and `start()` apply only to preparation Lobby membership.
  Authority still checks phase, host and readiness. Other members observe the
  assignment and the SDK automatically enters their gameplay session.

current returns a detached GameRoomInfo, including GameRoomMember views. session
is the live SDK-owned GameSession. status/error and changed drive optional UI.
session_ready is gameplay READY, not merely transport connection; it may fire
again after recovery, so do not use it to grant once-only rewards. A World join
reports success at READY; a preparation-room join reports confirmed membership
before start and has no gameplay session yet. A known creation target on failure
is result.room, not current membership. Bind signals before commands.

## Existing backend limits

These limitations are explicit, not silently emulated:

| Request | Current behavior |
| --- | --- |
| Game-owned data in GameRoomSpec | World protocol 1 accepts bounded JSON after owner opt-in. An older service or preparation Match rejects nonempty settings before sending. |
| Read game settings from directory | data_available becomes true only for runtime-confirmed settings. Pending and legacy rows have no accepted data. |
| Name/capacity override on World | Unsupported. World uses its ID and published capacity. Match Lobby accepts existing name/capacity options. |
| Private visibility | Unsupported by this platform create contract. Existing local RoomService visibility is unchanged. |
| kick / close | Return GAME_ROOM_UNSUPPORTED. They do not pretend to remove a member, leave, cancel allocation or delete a World. |
| Host migration in running continuous rooms | No platform host role/migration is fabricated. Preparation Lobby retains its existing host semantics. |
| Region switching | Uses current signed host/SDK region; an explicit different query region fails instead of reusing the wrong proof. |
| Cross-release entry | Directory rows for another runtime release are not advertised as joinable by this client. Host-driven release refresh remains separate. |

Creation is not a distributed atomic transaction. Duplicate pending UI actions
return GAME_ROOM_BUSY instead of sending another create. A World retry after an
unknown create outcome reuses the same intent key on that service and parameters.
Do not change parameters while recovering it. A lost Lobby creation response
cannot currently be looked up by a caller-owned intent; GAME_ROOM_CREATION_UNCONFIRMED
blocks blind retry/leave rather than claiming absence. A known World target whose
join failed is returned for recovery. Only confirmed leave clears that creation
cycle; a previously created persistent World may remain listed as dormant.

The service's host lifetime fences late callbacks and retires local resources;
best-effort remote cleanup follows existing authority/expiry. Do not await a
coroutine on a node after freeing its owner. Explicitly await leave while the
persistent host is alive when you need confirmation.

## Failures

Every command returns ok/error. Existing backend errors, including WORLD_FULL,
WORLD_GENERATION_CHANGED, WORLD_NOT_JOINABLE and Lobby permission errors, retain
their code. Later gameplay failures also update error/status through changed.

- GAME_ROOM_PLATFORM_REQUIRED: platform control is unavailable.
- GAME_ROOM_IDENTITY_REQUIRED: the host has not supplied authenticated identity.
- GAME_ROOM_BUSY / GAME_ROOM_OCCUPIED / GAME_ROOM_SESSION_CONFLICT: another
  operation, room or gameplay owner is active; do not replace it implicitly.
- GAME_ROOM_QUERY_INVALID / GAME_ROOM_SPEC_INVALID / GAME_ROOM_TARGET_INVALID:
  fix the query/request or refresh the selected directory row.
- GAME_ROOM_RESPONSE_INVALID: malformed or out-of-scope backend response.
- GAME_ROOM_CANCELLED: host, identity or selected scope was retired/replaced.
- GAME_ROOM_PLAYER_SCENE_REQUIRED: configure the player scene before gameplay.
- GAME_ROOM_REQUIRED: join a room before preparation operations.
- GAME_ROOM_UNSUPPORTED: requested behavior is absent from the current contract.
- GAME_ROOM_CREATION_UNCONFIRMED: an accepted creation may exist; do not issue a
  new independent intent or claim that cleanup succeeded.

Existing low-level Platform interfaces are advanced compatibility APIs. Existing
local grouping remains documented in [rooms and matchmaking](rooms-matchmaking.md).
The optional service leaves local RoomService, the registered template's default
GameSession startup and transport configuration unchanged. Games opting into
World settings must configure the server callback below.


## World settings and ordinary player creation

Deploy the paired MPS room-data/player-room endpoints and migrate the database to
schema 107 first. On the current main schema 105, this applies room-data migration
106 followed by player-room policy migration 107; keep existing Node/Bot migrations
unchanged. Normal MPS startup migrates and then strictly checks its required
schema. For a separate migration/check deployment, use the matching MPS binary
and its full migration chain; do not select SQL by hand or relabel the ledger.
The game owner enables `player-room-policy` using existing management authority;
ordinary player credentials cannot enable it or use management creation. Policy
is disabled by default and bounds concurrent rooms per creator/game and new
intents per creator per minute. Existing management creation and legacy responses
remain supported. A negotiated profile advertises `room_data_protocol_version=1`
and `player_room_protocol_version=1`; older services remain browse/join compatible
and new World creation returns GAME_ROOM_UNSUPPORTED before sending a request.
Disabled policy returns PLAYER_ROOMS_DISABLED. Limits return PLAYER_ROOM_LIMIT
or PLAYER_ROOM_RATE_LIMIT. An idempotent accepted creation remains recoverable
after policy changes.

`spec.data` is game-owned plain JSON: maximum canonical 8 KiB, nesting depth 6,
32 keys per object, 64 items per array, 2048 UTF-8 bytes per string/key. Explicit
empty settings and unavailable settings differ. Keep fixed schemas typed inside
your game; use dictionaries only at this serialization boundary. World name,
mode and map can be game-owned data; they grant no permissions. Published player
capacity remains authoritative. The service never interprets a game mode.

An empty `spec.data` requests game-defined defaults. A generic Web caller can
use the same backend contract with `data: {}` without knowing the game's map or
rule fields. Your server callback must explicitly support that empty request.
Creation persists an unstarted World; first membership triggers startup, and
accepted directory data becomes available only after Runtime confirmation.
The SDK reads and confirms directly with MPS; Controller and Runtime Host do not
need a new allocation protocol. MPS API and worker instances must run the
updated service before this feature is enabled.

The server validates settings and prepares the selected map before listener
readiness. The SDK reads the requested record and confirms the callback's
normalized result using the current assignment. A replacement runtime receives
accepted settings and must reapply the same values before acknowledging its new
epoch. Until then no new grant is issued. Never confirm unvalidated client data.

```gdscript
# Server branch only; load the public SessionServer script here.
var server_script := load("res://addons/gamewave_sdk/session/session_server.gd")
var server: Node = server_script.start(self, {
    "player_scene": player_scene,
    "room_settings": _prepare_room,
    "join_gate": _can_join,
})

func _prepare_room(requested: Dictionary) -> SdkDataResult:
    # Validate against your game's schema, build its map, and return accepted data.
    var selected: Variant = requested.get("map", "ice")
    if selected not in ["ice", "sand"] or requested.get("mode", "tdm") != "tdm":
        return SdkDataResult.failure("MAP_NOT_ALLOWED", "Choose a supported map", 400)
    await prepare_map(selected)
    return SdkDataResult.success({"map": selected, "mode": "tdm"})

func _can_join() -> SdkResult:
    # Optional synchronous game rule before gameplay transport admission.
    if match_running and not allow_mid_match_join:
        return SdkResult.new(409, SdkError.new("MATCH_RUNNING", "Joining is closed"))
    return SdkResult.new()
```

`room_settings` may be asynchronous within the SessionServer startup timeout;
return SdkDataResult. Failures, invalid JSON, timeout, retirement or an invalid
acknowledgement stop startup. Existing games without this option retain their
startup behavior. `join_gate` is synchronous and returns SdkResult; it owns game
phase policy, not identity, capacity or reconnect authority. Rebuilding a
gameplay transport, including a reconnecting player's replacement connection,
passes through this gate again before admission. It is not limited to players
joining the room for the first time. If a phase policy closes admission, it can
also reject that replacement connection; choose the game's policy accordingly.
A READY server in the directory is an available runtime, not proof of a
live/waiting game phase.

For a data-configured World, bind `session_created` before create/join when your
client must prepare its map in `session.on_authenticated` before movement starts.
Read the detached accepted settings from `session.context().room_data` only when
`room_data_available` is true. This context is observation, never authority.
`session_created` is early assembly; only `session_ready` permits gameplay input.
Never start a second GameSession or a second transport alongside this service.

Additional failures are GAME_ROOM_DATA_INVALID, GAME_ROOM_DATA_UNAVAILABLE,
GAME_ROOM_DATA_UNCONFIRMED, GAME_ROOM_DATA_IMMUTABLE,
GAME_ROOM_SETTINGS_INVALID and GAME_ROOM_SETTINGS_TIMEOUT. Server game callback
errors preserve their game-defined codes. A rejected join retains the owned
session until confirmed leave; show its error and allow cleanup/retry.

`SESSION_JOIN_GATE_INVALID` rejects an invalid join-gate option or return type.
`CONNECTION_CONTEXT_INVALID` rejects malformed room-data fields in a connection
grant before transport use. `WORLD_CONTEXT_RETIRED` means the runtime assignment
changed while its settings request was in flight; retry requires a current owner.
