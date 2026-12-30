# Map-routed persistent Worlds

Use this when one persistent World has several maps and players travel between
them. Start with a working `godot-session` integration. The hosted platform and
entry UI must support map routing; local connection success does not establish
that support. Existing releases without `world.routing` keep their old behavior.
To send one player to a different World (a dungeon portal), see "Move a player
to another World".

## Choose your maps

Example: town and inn share one server runtime; cave uses another. All belong to
the same selected World, so a player's World progress can follow them. Add the
following World fields to the game's release manifest:

```json
{"runtime_kind":"world","world":{"definition_id":"adventure","initial_map_id":"town","routing":"map","supports_transfer":true,"maps":[{"id":"town","shard":"surface"},{"id":"inn","shard":"surface"},{"id":"cave"}]}}
```

Map IDs identify your game content. `maps[].shard` groups maps that should share
a runtime; when omitted, that map forms its own group. The platform selects or
wakes the runtime. Your game declares the catalog and requests travel.
A full destination refuses entry; this does not create an overflow copy with
separate saves. Keep map IDs and save compatibility stable across releases.

## Minimal assembly

These are separate server/client excerpts. `PLAYER` is a game-owned PackedScene;
the callbacks and map-path dictionary are supplied by the game:

```gdscript
# Server
server = SessionServer.start(self, {
    "player_scene": PLAYER,
    "world_prepare": prepare_maps,
    "world_entry": choose_entry,
    "world_transfer_task_scope": "RUNTIME_LOCAL",
    "world_transfer_prepare": close_player,
})
```

```gdscript
# Client
session = GameSession.start(self, {"player_scene": PLAYER, "world_transfer": true})
# Check start succeeded before binding signals.
session.transfer_started.connect(func(transfer: MapTransfer) -> void:
    if transfer.scene_required:
        if MAP_PATHS.has(transfer.map_name):
            transfer.ready(load(MAP_PATHS[transfer.map_name]).instantiate())
        else:
            transfer.fail("unknown_map"))
```

- `prepare_maps(context: GameSessionContext) -> SessionResult` runs before
  admission. Load only `context.assigned_maps` through lazy paths and
  `server.open_map(map_id, content)`. Return a failure on missing/invalid content;
  do not preload all scenes into the bootstrap.
- `choose_entry(player: GamePlayer, saved: MapEntry) -> MapEntry` loads compatible
  private progress and selects a spawn. Honor trusted `player.entry_context.map_id`
  when present; otherwise restore a compatible saved map from `assigned_maps`.
  Reuse a checkpoint only when its map matches the selected target. On an unread
  or incompatible save, fail entry instead of replacing the save.
- `close_player(player: GamePlayer, context: WorldTransferCloseContext) -> SdkResult`
  stops/joins game-owned player jobs and confirms inventory/quest saves. SDK owns
  the Character checkpoint and retirement barrier. Use `EXTERNAL` instead of
  `RUNTIME_LOCAL` when custom work can outlive the runtime. A timeout or unknown
  write is not a successful close.

Bind failure signals and wait for readiness before input. The client
`world_transfer` capability is required for routed admission and connection
replacement; loading a scene alone does not complete migration.

For shared-data startup, follow the [Storage availability table](storage.md#startup-availability-for-shared-scene-restoration).
Preparation failures retain the hook cause; timeouts and invalid return types have
distinct codes. Do not await Storage through `server.storage()` in `world_prepare`.

## Travel and save scopes

A server-authorized portal calls `server.travel(player, map_id)` and checks its
`SessionOperation` result. SDK uses local map transfer within the assigned subset;
otherwise it asks MPS to select/wake the destination and replaces the client
connection. `server.transfer()` alone is map-local. The SDK handles platform authorization for the transfer. An active RoomRun must return through
its Room API before ordinary map travel.

Use `player.get_world_store("progress")` for private progress shared across maps
of one selected World. It exposes the typed Storage `get_entry`, `update` and
`resolve_write` operations. The SDK binds the verified account and current Visit;
MPS derives and validates the stable World scope. Different selected Worlds keep
separate progress. Game/account-wide progress still uses `player.get_store()`.
Private RoomRun runtimes cannot access their parent's World Store.

The move from World KV to the World Store starts with fresh Worlds and saves. Old World KV and the
former `load_world_state` / `save_world_state` APIs are removed, and the SDK does not import old
World KV saves. This concerns World KV only: values your game saved through Storage in an earlier
release remain, and the game must keep reading every schema version it wrote (see
[Saved values outlive releases](world-persistence.md#saved-values-outlive-releases)). The matching MPS
World Store authorization is required.

The SDK saves the source checkpoint and confirms arrival; your close hook saves
additional game state. Selecting the same World later restores the committed
destination. If transfer is unresolved, show the failure and allow the supported
recovery path; do not create a new World as a workaround. In a map-routed World, a dedicated return
keeps its original parent map shard rather than selecting an arbitrary World.

## Move a player to another World

A town portal or dungeon door can send one player to a different World (another
shard of the same game and release) and back. This needs the assembly under
"Minimal assembly" (`world_entry`, `world_transfer_prepare`,
`world_transfer_task_scope` on the server, `"world_transfer": true` on the
client) and `world.supports_transfer=true` in the release manifest; the
`godot-session` template ships `supports_transfer` as `false`
(`templates/godot-session/manifest.json`). The SDK does not read
`supports_transfer`; the platform enforces it, so a release with `false` fails only
when the platform rejects the transfer. On a runtime that is not a ready managed World
(for example `--local-direct`), `SessionServer.start()` with
`world_transfer_task_scope` fails with `WORLD_TRANSFER_UNSUPPORTED` (or earlier with
`WORLD_CONTEXT_UNAVAILABLE` when `world_prepare` is set); without that
option `teleport_players()` returns `WORLD_TRANSFER_SOURCE_INVALID`. Test World
transfer on the hosted platform. `world.routing="map"` is only needed
for `travel()` between maps. The hooks must be bound when `SessionServer.start()`
runs: a task scope without a `world_transfer_prepare` hook fails startup with
`WORLD_TRANSFER_CONFIG_INVALID`, and an invalid scope with
`WORLD_TRANSFER_TASK_SCOPE_INVALID`.

Server, in a server-authorized portal handler (an RPC or an area trigger):

```gdscript
var player := server.player_for_peer(multiplayer.get_remote_sender_id())
if player == null or not game_allows_this_entrance(player):
    return # The game owns entrance checks; the SDK does not know your rules.
var target := WorldEntryTarget.new()
target.data = {"scene": "ruins"}  # Optional hint for the destination's world_entry
var players: Array[GamePlayer] = [player]
var result: SessionResult = await server.teleport_players(players, target).wait_for_result()
if not result.ok:
    push_warning(result.code + ": " + result.message()) # A refusal before closing keeps the player here; see "Close hook" for failures after it.
```

- **One player per call.** A larger array is rejected with
  `WORLD_TRANSFER_GROUP_UNSUPPORTED`; a source that is not a current admitted
  player (or a server without the assembly) with `WORLD_TRANSFER_SOURCE_INVALID`.
  A player already transferring gets `WORLD_TRANSFER_IN_PROGRESS`.
- **Target.** `null`, or a target with an empty `world_shard_id`, uses the
  existing transfer policy to reuse or create a public logical World where that
  policy is supported. A non-empty `world_shard_id` selects that existing
  authorized World; if it is full the transfer fails and does not create another.
  This logical-World target behavior is not MapShard scaling: Transfer never
  expands a MapShard by creating a Runtime replica. A `game_id` or `release_id`
  that differs from this server's fails with `WORLD_TRANSFER_RELEASE_MISMATCH`.
- **Hints for the destination.** `target.data` is a bounded JSON Dictionary of at
  most 4096 bytes (`WORLD_TRANSFER_DATA_INVALID` otherwise). The destination's
  `world_entry` reads it as `player.entry_context.data`, with
  `entry_context.kind` `transfer` (or `transfer_return` on the way back). Put
  scene or spawn hints there, never credentials, rewards or storage keys.
- **Close hook.** `world_transfer_prepare` (or the optional third argument of
  `teleport_players()`, which overrides it for that call) runs once per transfer
  with `remaining_ms()` of at most 30 seconds. If the player disconnects
  during the source hook and the transfer fails, cleanup waits for the
  original hook and saves. The SDK captures the source Character and its
  save owner together before the hook. While the original Visit remains
  writable, its checkpoint and player saves can finish even if another
  player takes over the connection ID. A rejected checkpoint prevents
  the subsequent saves and leaves retirement unconfirmed. The source
  still needs a writable Visit to save a player without a Character.
  If the source Visit closes or expires after saving but before retirement,
  neither the first report nor a retry can confirm that retirement. When the
  source was still writable at retirement, a later poll can confirm outstanding
  writes without repeating the saves.
  Cleanup does not emit `player_closing` again or
  replace a per-call hook with the default hook. `RUNTIME_LOCAL` and `EXTERNAL`
  are described above; `UNKNOWN` also exists and, like `EXTERNAL`, keeps the
  failed target isolated until the old tasks are conclusively retired. When the
  hook and the SDK's own departure saves finish, or the 30 seconds run out, the
  player leaves this World's roster and its Store handles are retired, whether or not
  the hook succeeded. A failed or late hook, a failed departure save, or an unknown
  write makes the close unconfirmed. If the runtime loses authority while
  `save_player` is pending, the SDK skips the subsequent World persistence
  callback and leaves the close unconfirmed. The same rule applies when
  a disconnected player's room return fails and normal departure resumes.
  Losing authority during persistence or the final close report also leaves
  departure unconfirmed. The platform then decides
  what happens next, for example a return to this World (`RETURNING_SOURCE`, with a
  fresh `GamePlayer`) or `WORLD_TRANSFER_NEEDS_REENTRY`.
- **Disconnect during destination loading.** If the transfer fails while the
  destination is still loading player data, the SDK waits for preparation to
  finish before starting cleanup on a subsequent platform check. A confirmed
  empty read still counts if the platform closed that Visit first. A
  Character spawned before activation is still an arrival. Cleanup runs
  the close hook without saving its placement as a source checkpoint. Keep the
  existing close hook. Repeated cleanup requests do not rerun it or the player
  save. Reentry can remain blocked while a save is unconfirmed.
- **Budget.** The whole transfer has a 180-second local budget. An unknown write
  is never treated as success.
- **Client.** The same `GameSession` continues. Input is frozen and the session is
  suspended while `world_transfer_changed(state, reason)` reports
  `CLOSING_SOURCE`, `CONNECTING_TARGET` or `RETURNING_SOURCE` (returning to the
  source after a failed attempt); `on_ready` fires again only after the scene,
  server activation and arrival are confirmed. A transfer the SDK cannot restore
  ends the session with a failure such as `WORLD_TRANSFER_NEEDS_REENTRY` or
  `WORLD_TRANSFER_OUTCOME_UNKNOWN` (`on_failed`): show it and let the player
  enter again with a new `GameSession`.

Dedicated rooms and an active RoomRun use their own return path; see "Compose
with dedicated rooms".

## Compose with dedicated rooms

Set `rules.execution = RoomRules.Execution.DEDICATED`, include it as
`"rooms": rules` in the server assembly above, and provide matching `room_scenes`
on the client. Read [dedicated rooms](dedicated-rooms.md) for the run lifecycle.
The `world_prepare` callback must branch on authenticated `shard_purpose`:

- `WORLD`: load only the assigned public maps; retain the World entry and save
  hooks. SDK combines the game close hook with `RoomRules.close_player`.
- `ROOM_RUN`: return success without opening overworld maps. SDK skips overworld
  entry/persistence and uses RoomRules to prepare the child game and close players.

LOCAL RoomRules with persistent entry hooks remain unsupported, and assigned
`match_game` is a separate assembly. Parent linkage grants no access to parent
World KV; do not save child arena coordinates as overworld checkpoints.


## Let MPS place players in the logical World pool

For automatic entry, ask MPS to choose a logical World instead of naming one.
MPS first follows the account's existing World ownership. For an account without
an owned World, it selects a compatible World with capacity or creates a new
logical World. After selecting that World, MPS resolves its authoritative
MapShard and starts or wakes that shard's Runtime. Each MapShard has at most one
Runtime per selected World; idle placement does not create interchangeable
Runtime replicas.

```gdscript
var world := PlatformWorldService.new(provider)
var entered: SdkWorldResult = await world.enter_placement("adventure", {
    "shard_policy": "idle",
    "client_request_id": "enter-adventure-1",
})
if not entered.ok:
    push_error("%s: %s" % [entered.error.code, entered.error.message])
```

`idle` is targetless: do not pass `world_id`, `world_shard_id` or
`expected_runtime_epoch`. MPS resolves the release's logical World pool, keeps
an owned account on its World even when that admission reports a capacity or
lifecycle error, and otherwise chooses capacity or creates a World. `fixed` is
the only placement policy that accepts explicit targets; it requires
`world_shard_id` and may include `world_id`. It fails instead of moving the
player when the explicit target is full. The SDK checks the resolved game,
release and any fixed shard before publishing a snapshot. A mismatched reply
returns `WORLD_RESPONSE_INVALID` and leaves the prior snapshot intact.
The `timeout_msec` budget starts before target resolution (minimum 1,000 ms,
default 300,000 ms). An in-flight provider call may return later. Its reply
cannot bind a World or start another poll after the deadline.

Polling is automatic. The service waits
`retry_after_ms` (capped at the operation deadline) and re-sends the same
`client_request_id`, so a lost response cannot create a second reservation. The
`placement_changed` signal exposes progress only when the request ID matches
and any reported policy and fixed shard agree with the request. A pending
receipt may omit the selected shard. A conflict stops polling and returns
`WORLD_RESPONSE_INVALID` without notifying progress listeners. Terminal receipts return
an error (`WORLD_FULL`, `WORLD_SHARD_POOL_FULL`, `WORLD_PLACEMENT_TIMEOUT`, or
the platform failure code) instead of a snapshot. `WORLD_SHARD_POOL_FULL` is the
retained wire name for exhaustion of the logical World limit; it does not mean
that MPS attempted to create a MapShard Runtime replica.

Requirements and limits:

- The server must advertise the `world_runtime_sharding_v1` capability. When it
  is off, a policy request fails with `WORLD_SHARD_POLICY_UNSUPPORTED`; never
  silently retry without the policy.
- `client_request_id` is 1-96 characters of `[A-Za-z0-9._:-]`. Generate it once
  per logical entry attempt and reuse it across polls and reconnects.
- Map-routed Worlds support `idle` placement. MPS first selects the logical World
  by account ownership and capacity. It then resolves the player's map group
  from that World's authoritative saved map locations, reserves the seat, and records
  the bound shard on the same entry. The effective
  `max_world_shards_per_map_shard` limit is `1`; neither idle placement nor
  Transfer creates an additional Runtime for a MapShard. `fixed` still rejects
  map-routed Worlds (`WORLD_PLACEMENT_MAP_ROUTING_UNSUPPORTED`) because a
  client-named shard would bypass that resolution.
- An `idle` request sends only the resolved `game_id`, `release_id`,
  `shard_policy` and `client_request_id`. Any explicit World, shard or runtime
  epoch target is invalid at the platform boundary. Use `fixed` for an explicit
  target in a non-map-routed World.
- A policy request never falls back to the legacy explicit-shard path: either a
  snapshot (bound) or a receipt (pending) is returned.

### Entry from a host launch context

Desktop and native hosts can pass the entry decision in the launch context
instead of calling `enter_placement` itself:

```json
{
  "game_id": "adventure",
  "release_id": "adventure-1",
  "map_routing": true,
  "shard_policy": "idle"
}
```

When `shard_policy` is `idle`, a host launch context must omit `world_id`,
`world_shard_id` and `expected_runtime_epoch`. The SDK routes the request through
placement with the resolved game/release and lets the platform select the root
and map group. Explicit targets are reserved for `fixed` placement, which
remains unsupported for map-routed Worlds. Passing `shard_policy` to
`GameSession.start` follows the same route. A host that only sets `map_routing`
without a placement policy keeps the selected-root `world_resume` behavior.

The first identity delivery preserves the host selection. A later identity
change drops it, because the selected instance belonged to the previous player.

## Read the sharded directory

Directory responses are observations, never reservations. Request the nested
protocol with `directory_protocol_version=3`; older requests keep the flat root
view.

```text
GET /v1/games/{game}/game-servers?release_id={release}&persistent=true&directory_protocol_version=3
```

Protocol v3 returns one `map_shards[]` entry per logical MapShard with aggregate
`occupied_slots`/`max_players`, and a `world_shards[]` list carrying
`world_shard_id`, `replica_sequence`, `revision`, `runtime_epoch` and
`runtime_lease_expires_at`. The replica-shaped fields are retained for historical
read compatibility with rows created by older deployments; current world-level
idle placement does not create new replica records (`replica_sequence > 0`), and
Transfer does not create them either. A current selected World has at most one
Runtime per MapShard. The directory reports observations after placement; it is
not a replica ranking or allocation input. `occupied_slots` includes live
placement reservations. Responses are `Cache-Control: no-store`; always display
`observed_at` and refresh before acting, and never treat directory capacity as a
seat guarantee.

## Examples and verification

Validate same-shard travel and two actual server processes for cross-shard
travel, exit/rejoin, persistence after a restart and private child isolation. Local tests do not
prove hosted cross-shard connectivity. All map shards reuse one release,
server PCK and entry point. Selective loading reduces live scene/physics/AI cost,
not download size or allocated server resources. Content delivery and server
capacity need their own configuration.
