# Save player and shared game data

For a client-only game, see [personal cloud saves and shared integer leaderboards](client-only.md).

Use `GameStorage` for persistent progress, inventory, client loadouts or shared
game values across `client_only`, `match` and `world` releases:

| Entry point | Execution side | Key binding | Typical data |
| --- | --- | --- | --- |
| `GameStorage.for_client().get_store(name)` | Client (`client_only`, main menu, or `GameRoomService` before joining a server) | Implied current account (`user_<player_id>` in the standard runtime namespace) | Pre-match character showcase, equipped cosmetics/loadout, cloud preferences (0 server occupancy) |
| `GameStorage.for_player(player).get_store(name)` / `player.get_store(name)` | Authoritative `SessionServer` | Implied verified `GamePlayer` (`user_<player_id>`) | Currencies, inventory grants, match settlement, level/MMR progression |
| `GameStorage.for_server(server).get_store(name)` / `server.storage().get_store(name)` | Authoritative `SessionServer` | Explicit server-chosen key (`get_entry(key)`, `update(key, ...)`) | Global events, world state, guild or shared server records |

`GameStorage.for_client()` needs no `self` argument (it resolves `/root/Platform`
automatically; passing an optional `host` node remains supported).
`player.get_store(name)` and `server.storage().get_store(name)` are permanent
server shorthands and are **not** deprecated.

## Client access permissions (`manifest.json`) and server-authority rules

All releases (`client_only`, `match` and `world`) share the unified runtime
Storage namespace (default `""`) and `user_<player_id>` personal record format:

- **`client_only` releases**: Omit `storage` in `manifest.json`. Every personal
  store (excluding `world.*`) defaults to `"write"` (read + update).
- **`match` and `world` releases**: Every store defaults to **`none`
  (server-only; client calls receive HTTP `403`)**. Grant client access per
  store in `manifest.json` only when needed before or outside gameplay server
  admission:

```json
{
  "runtime_kind": "match",
  "storage": {
    "client_access": {
      "profile": "read",
      "loadout": "write"
    }
  }
}
```

Allowed values are `"read"` (read-only) and `"write"` (hierarchical: includes
both read and update). Each `client_access` section allows at most **64 total
entries** and at most **16 `"write"` entries**. Store names must match
`^[A-Za-z0-9_.-]{1,64}$` and cannot start with `world.` (`world.*` stores —
including `GameStorage.for_player(player).get_world_store(name)` — remain
strictly server-owned; never declare `world.*` or `session_players` in
`client_access`). Policies follow the **active published version** of the
current channel (`public` or `testing`) across the game and are materialized
into an indexed narrow policy table at publish/promotion time so runtime requests
never parse `manifest.json`. Client-direct rate limits and write-concurrency
slots are physically isolated from `SessionServer` so lobby client traffic
cannot consume in-match settlement quotas.

Client pre-room example with local Editor `F5` fallback (0 gameplay server occupancy):

```gdscript
var loadout := {"hat_id": "default_cap"}
var storage := GameStorage.for_client()
var loaded := await storage.get_store("loadout").get_entry() # "write" store
if loaded.ok and loaded.record.found and loaded.record.value is Dictionary:
    loadout.merge(loaded.record.value, true)
apply_character_preview(loadout)

var saved := await storage.get_store("loadout").update(func(record: SdkStorageRecord) -> Variant:
    var next: Dictionary = record.value.duplicate(true) if record.found and record.value is Dictionary else {}
    next["hat_id"] = "hat_02"
    return next
)
```

Always guard client reads with `if loaded.ok and loaded.record.found:` (do not
couple gameplay logic to a single error code): when pressing `F5` locally in the
Godot editor without a Host session, `get_entry()` safely fails on the same
frame (`SCOPE_DENIED` when `/root/Platform` is present, or `AUTH_CANCELLED` if
`/root/Platform` is absent) without blocking, letting the scene fall back to its
local default appearance.

Follow three server-authority rules when configuring `storage.client_access`:

1. **Keep settlement, currencies, purchased/granted inventory, XP, levels and
   MMR server-authoritative**: either leave those stores undeclared (server-only)
   or declare `"read"` if the main menu needs to display them before entering a
   room. Never grant `"write"` to settlement or asset stores.
2. **Never mix settlement assets and client-editable preferences in one
   `"write"` store**: `update()` replaces the entire JSON record of that store.
   Split server-settled inventory (`"profile": "read"`) from client-editable
   choices (`"loadout": "write"`).
3. **Always validate `"write"` choices on the server when entering gameplay**:
   treat client-writable stores as untrusted player intent. On `SessionServer`,
   read both `player.get_store("loadout")` and `player.get_store("profile")` and
   verify the player actually owns `hat_id` before applying it in combat or match
   simulation; fall back to default equipment if unowned. Inside `MatchGame.start(info)`
   and `MatchGame.save(info, outcome)`, resolve each player via `server.match_player(member.id)`
   (rather than `player_for_peer`, which returns `null` if the player disconnected with
   `peer_id == 0` before settlement):

   ```gdscript
   # Inside MatchGame.start(info) or MatchGame.save(info, outcome):
   var player := server.match_player(member.id)
   if player != null:
       var profile_res := await GameStorage.for_player(player).get_store("profile").get_entry()
       var loadout_res := await GameStorage.for_player(player).get_store("loadout").get_entry()
       var owned: Array = profile_res.record.value.get("owned_hats", ["default_cap"]) if profile_res.ok and profile_res.record.found and profile_res.record.value is Dictionary else ["default_cap"]
       var chosen: String = str(loadout_res.record.value.get("hat_id", "default_cap")) if loadout_res.ok and loadout_res.record.found and loadout_res.record.value is Dictionary else "default_cap"
       apply_authoritative_hat(member.id, chosen if chosen in owned else "default_cap")
   ```

   For **World** games (`"runtime_kind": "world"`, which has no `MatchGame` and
   no `player_joined` signal on `SessionServer`), run the same ownership check
   inside `SessionServer.start(self, {"world_entry": _on_player_entry, "save_player": _save_player})`
   (`"entry"` receives `(peer_id: int, saved: MapEntry)`, while `"world_entry"`
   receives `(player: GamePlayer, saved: MapEntry)`): `_on_player_entry` reads
   `GameStorage.for_player(player)` and returns `MapEntry.new("main", {"position": Vector2.ZERO})`,
   while `save_player` / `save` return `SdkResult.new()` on success or
   `SdkResult.new(res.status_code, res.error)` on failure. In scripts loaded by
   both client and server, type the parameter as `player: RefCounted` to keep
   client bundles free of server scripts.

## Removed legacy APIs and permanent backend compatibility

- **Removed from new SDK source packages**: The legacy client-only session
  wrapper and the legacy room public-leaderboard wrapper have been removed in
  favor of `GameStorage.for_client()`, `GameLeaderboards.for_client()` and
  `GameWave.reach_checkpoint()`. Migrate active source projects before
  upgrading to this SDK release.
- **Permanent backend compatibility**: Multiplayer Service permanently retains
  the `/v1/me/storage/stores/*`, `/v1/me/leaderboards/boards/*`, and
  `/v1/games/:game_id/public-leaderboards/:store` HTTP wire contracts so already
  published Web and Desktop games built with older SDKs continue running without
  code changes or republishing. Historical records and receipts written before
  the unified `user_<player_id>` cutover under the retired `:client_only`
  isolated namespace and legacy HMAC keys are intentionally not migrated.

When a managed World starts, the SDK can briefly hold early Storage calls while
the platform confirms the new server. Games can call Storage as usual. The SDK
allows up to ten seconds from listener readiness for this confirmation, then
sends the request and returns its ordinary Storage result.

**Before starting:** complete [Session integration](session.md).

## Setup

1. Reuse the project's backend address and bound game ID. Register/bind the game
   if needed; publishing a release is not required to test Storage.
2. For local saves, use the saved CLI login for that backend. Run
   `gamewave auth login --server URL` if it is missing; `auth status` provides
   nonsecret diagnostics. The SDK never searches `PATH`: it runs the file at
   `platform_sdk/gamewave_cli_path` (or `--gamewave-cli-path`), whose default is
   `~/.local/bin/gamewave_cli` (`gamewave_cli.exe` on Windows; `SDKConfig.default_gamewave_cli_path()`).
   These guides write the command as `gamewave`. If the executable is installed elsewhere or
   under another name (only `gamewave`, for example), set `gamewave_cli_path` to its absolute path.
   If the file at that path does not exist, every `server.storage()` call and every Player Store call
   fails with `INVALID_ARGUMENT` and the message "Unified launch configuration must select an
   absolute CLI executable path" (`platform/server/storage_auth.gd`,
   `configure_local_development`). The code does not mention the CLI by name: fix it by installing
   the CLI at the default path or setting `gamewave_cli_path` (or `--gamewave-cli-path`). An empty
   path reports `STORAGE_CONFIGURATION_MISSING` instead.
3. Start the Godot server normally. The SDK acquires and renews credentials;
   managed runtimes use the Host's configured authorization channel. Game code always uses the
   public Storage calls below, without an authentication mode selector.

Never export or copy tokens into game code, project files, logs or client RPCs.
Publisher environment/helper credentials do not establish the saved developer
login used by local Storage. A developer login authorizes access to the game;
it does not identify gameplay users. Hosted players use verified identity;
local fixtures need stable debug identities.

Missing configuration or login leaves Storage unavailable; show its Result
instead of treating it as an empty save. Optional local persistence need not
block gameplay, while required [World persistence](world-persistence.md) can
prevent admission or successful departure. Backend game permissions still apply.

An isolated Runtime Host must support the SDK's managed Storage proxy. The SDK
uses that Host's local process capability; upstream assignment and account
credentials stay outside the game process. Older Hosts or malformed proxy
contexts return `STORAGE_UNSUPPORTED` on Storage calls. Upgrade the compatible
Host rather than adding credentials, switching authentication modes or treating
the failure as a missing record. A Host/release namespace mismatch returns
`STORAGE_NAMESPACE_UNSUPPORTED`; the SDK never substitutes another save namespace.
Player and shared Store calls, receipts, close and retry rules remain the same.

## Check save capacity before adding content

Storage values have a **262,144-byte (256 KiB) inclusive limit** after canonical JSON
encoding in UTF-8, and emit a rate-limited soft warning above **131,072 bytes (128 KiB)**
so hot saves stay compact on slow connections. The SDK already rejects oversized candidates before sending
their mutation. A failed `update` can still have read the current record before
checking its transformed value. `VALUE_TOO_LARGE` includes `actual_bytes` and
`limit_bytes` in `error.details`; this is a permanent rejection of that candidate,
not an unknown write and not a reason to retry it unchanged. Keep records below
64 KiB if an older client release built against the previous SDK limit is still
live and reading the same store.

Use `SdkStorageSize.measure(value)` for local capacity diagnostics, including
Unicode, escaping and canonical number formatting. It performs no IO and needs
no session. A failed measurement exposes `error`; `actual_bytes` is still
available for `VALUE_TOO_LARGE` and is `-1` for invalid JSON. Null at the top
level is not storable; nested null remains valid.

Server-side example, inside the existing pure Player Store transform:

```gdscript
var saved := await player.get_store("progress").update(func(record: SdkStorageRecord) -> Variant:
    var candidate: Dictionary = record.value.duplicate(true) if record.found else {"coins": 0}
    candidate.coins += earned_coins # earned_coins was verified by server game rules.
    var size := SdkStorageSize.measure(candidate)
    if not size.ok: return null # Cancel; keep the pending reward in game-owned state.
    return candidate
)
if not saved.ok:
    report_save_error(saved.error)
elif saved.cancelled:
    show_pending_reward()
else:
    apply_confirmed_progress(saved.record.value)
```

The game supplies the three presentation functions. Preflight is optional:
ordinary `update` already returns the same capacity error. Measure when an
explicit UI warning or a content budget helps; do not encode every frame.
Measurement does not reserve backend space, authorize a write, or guarantee
that another coroutine will leave a mutable candidate unchanged.

For long-lived reward histories, see [bounded reward receipts](#bounded-reward-receipts).

## Personal save lifecycle

When an earlier connection is still finalizing the same account's progress,
World entry can return the retryable `WORLD_PREVIOUS_VISIT_PENDING` error.
An expired connection alone does not confirm saving. Once its game save and
SDK write receipts settle, cleanup permits reentry even if its terminal
diagnostic history has already been pruned. Games do not manage Visit history.

Save currency, items and rewards at their authoritative event, and await the
write result before granting the change. For remaining buffered tasks, register
`save_player` when starting the **server**. A departure timer is not a save
barrier: the SDK cannot wait for work it has not been told about.

In the existing server branch of `client/session_root.gd`, create a game-owned
save component and pass it alongside the template's existing state:

```gdscript
var saves := load("res://addons/gamewave_sdk/docs/examples/player_saves/session_saves.gd").new()
add_child(saves)
var server := load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {
    "player_scene": player_scene,
    "world_state": _storage,
    "save_player": saves.save_player,
})
```

The [complete server-only example](examples/player_saves/session_saves.gd)
buffers non-critical play time with `record_seconds(player, seconds)`. Adapt its
schema and task joining to the game. It retains data on failed/unknown saving
and uses a marker in the same update to avoid counting the same session twice.
The callback receives the original verified `GamePlayer` and returns `SdkResult`.
Stop this player's producers before the first await, join outstanding work,
and await actual write receipts. Retain final state before deleting a Character;
do not resolve a replacement player by peer ID inside the callback.

On a managed public or testing World, the SDK stops gameplay, starts closing,
awaits `save_player`, saves optional `world_state`, confirms SDK record writes,
and only then completes departure. If the same account rejoins and leaves
before the game calls `player_for_peer()`, the callback still receives a fresh
`GamePlayer` for that stay. Use the argument supplied to each callback.
An unfinished `update()` on this player's `user_<account>` key can block
confirmation even while it is queued or reading the initial record.
Await these tasks before returning from `save_player`.
When `world_state` and `save_player` are used together, a successful callback
can finish while the same Visit's activation or periodic checkpoint is still
writing. The server waits within the original save deadline, including checks
of an earlier receipt, reads and conflict retries. It then saves the final
snapshot. Waiting adds no fixed delay or extra request. A cancelled transform,
failed write or missing confirmation blocks departure. During a transfer,
this protection starts when the player is frozen for cleanup. Previously
confirmed transfer writes do not block it.
Failed, unknown, malformed or unfinished
results block successful departure/drain; the SDK does not blindly rerun game
callbacks. Confirm unknown writes using their original receipts as described
below. When the callback succeeds, the SDK stops accepting new updates
on that handle and waits for previously accepted Player Store and leaderboard
updates, including queued updates, within the same save budget. A rejection
during this wait blocks departure even if a later update succeeds. For a
remaining unknown Player write, the SDK tries to confirm the original operation
and attempt once without rerunning the transform. An unresolved result still
blocks departure. The game must join any work that has yet to submit its update
and check the results of its own saves before returning success.
Other players and shared services remain available. Transfers use the same
save obligation. The callback has at most 20 seconds, or an existing shorter
transfer/write deadline. Timeout returns `OUTCOME_UNKNOWN` and seals the captured
handle; a late success cannot confirm departure or reopen its writes. Failure
also seals that old handle. The callback is not replayed. Local direct callbacks
use the same bounded window; a newly admitted local handle retains its own scope.

In a managed World, a replacement connection waits up to five seconds for the
previous departing/preparing Visit of that account to release its save ownership (or the shorter
existing transfer deadline). If it cannot settle, admission fails with retryable
`WORLD_PREVIOUS_VISIT_PENDING`. The candidate never runs game preparation or
saving, and never enters as an unwritable player. Other accounts can still join.
Retry entry after the original save has been confirmed; repeatedly reconnecting
does not resolve an unknown write.
If the replacement itself loses ownership while waiting, it closes without
running your preparation or save callback. A later connection can enter with
fresh authorization. If a delayed admission can no longer be verified, the
SDK reports a retryable admission failure. Use the normal entry flow again.
Existing simultaneous live connections retain their account CAS behavior.

A backend `CLOSED` or `EXPIRED` response alone does not confirm saving. The SDK can release
a terminal local Visit only after its game save already succeeded and all SDK
record writes are independently confirmed, or if that candidate never started
game work. If the Visit ends during first entry, an empty, validated read
can still finish after the terminal report. With no personal save callback,
`WorldPersistence` can discard that untouched first entry before its first
write starts. Failed reads, existing records and started writes do not qualify.
A game that configured neither persistence nor a personal save
callback has no game-save obligation; its SDK record writes still must settle.
The checkpoint barrier includes both the main record and pending transfer
sidecar. In-flight or unknown writes keep blocking after expiry; the SDK only
queries their original receipts and never first-commits on an expired Visit.
This cleanup does not change `EXPIRED` to `CLOSED`. An unknown game
callback is retained for diagnosis and is never replayed automatically.

The callback is optional: it does not enable World persistence, change keys or
require a manifest declaration. Omitted options retain existing behavior;
the template's `WorldPersistence` already saves its own state. Assigned Matches
use `MatchGame.save`. Local direct departure invokes the callback for development,
but has no platform Visit or hosted completion receipt. Hard `stop()`, a window
close or a process kill is not graceful managed departure.
In local direct mode, final saving starts only when the account's last admitted
socket leaves. Another live socket of that account remains writable. A later
rejoin gets a fresh local handle/queue scope; unknown receipt material of the
departed connection is not reassigned or discarded.
The local offline/save-started state is committed before game notifications can
readmit the account. A newer connection fences old callbacks; a late completion
cannot seal or overwrite its new handle.

Ordinary departure continues pruning confirmed terminal observations under the
existing bounds. Actual transfer retirement retains its separate immutable
receipt journal. Pending/unknown requests still block completion and keep their
original operation/attempt IDs; the unresolved-write limit is unchanged.

`PLAYER_SAVE_INVALID` identifies an invalid/freed callback, unsupported runtime,
or Match assembly. `PLAYER_SAVE_RESULT_INVALID` means the callback did not return
`SdkResult`; `PLAYER_SAVE_UNCONFIRMED` means it returned success while writes
were queued or unknown. These errors never imply that data saved.
`PLAYER_SAVE_DATA_INVALID` is the example's unreadable-schema rejection. A
late-write warning diagnoses old timer-based integrations without changing
their return values or the backend's write-authority checks.
`WORLD_PERSISTENCE_ALREADY_ACTIVE` rejects rebinding after admission or during
drain; `WORLD_SESSION_RETIRED` rejects work whose World owner has retired.

## Read and update one player's progress

Put this in a server-side gameplay handler after validating the action that
advances a chapter. Here `server` is your running `SessionServer`, and the handler
is invoked by a client RPC. Do not accept the player's account key from the client.

```gdscript
var player := server.player_for_peer(multiplayer.get_remote_sender_id())
if player == null:
    return
var store := player.get_store("progress")
var loaded: SdkStorageResult = await store.get_entry()
if not loaded.ok:
    # Report loaded.error.code without credentials; do not overwrite on read failure.
    return
var saved: SdkStorageResult = await store.update(func(record: SdkStorageRecord) -> Variant:
    if record.found and (not record.value is Dictionary or not (typeof(record.value.get("chapter")) in [TYPE_INT, TYPE_FLOAT])):
        return null # Preserve unsupported data; surface a schema error to the game.
    var next: Dictionary = record.value.duplicate(true) if record.found else {}
    next["chapter"] = int(next.get("chapter", 0)) + 1
    return next
)
if not saved.ok:
    # OUTCOME_UNKNOWN requires result confirmation, not a new business write.
    return
if saved.cancelled:
    return # No write occurred; surface the game's schema/no-op decision.
var confirmed_value: Variant = saved.record.value
```

Player Store offers `get_entry()`, `update(transform)` and `resolve_write()`;
do not pass account keys or assume the shared Store's set/delete methods exist
on it. Reads and committed writes expose typed `result.record` with
`found`, `value`, `deleted`, `revision`. Revisions are strings.
Check `ok` and `cancelled` before treating a result as a committed write.
Values may be objects, arrays, strings, numbers or booleans; top-level null is
rejected, but nested null is allowed. A missing/deleted record has `found=false`
and `value=null`. JSON numbers come back as `float`, including numbers you stored as `int`: Godot's JSON
parser reads every number as a float and the SDK does not convert them. Accept both types when you
validate a stored number and convert with `int(value)` before using it as an `Array` index or a
`Dictionary` key (integers stay exact up to 9007199254740991). An update transform receives the complete Record, returns a
new value, or returns null to cancel. It must not await or have external side
effects because concurrent writes can cause the SDK to invoke it again. After
a confirmed revision conflict, the SDK reads the record again before running
the transform for the next attempt. The transform runs at most three times in
total. Transport retries resend the same write without running it again.
After the third conflict `update` returns `CONFLICT` and nothing was written. Updates
from this server to one player's Store (or one shared Store key) wait in a queue of at
most 16, so two increments in the same frame both land. Call `update()` once per game
event, not every frame: more than 60 update calls for one player and Store (or board)
within a minute log a warning, counting queued and rejected calls; results and limits
do not change; a conflict comes from another
server or process, or from this server's own `set_entry`/`delete` on the same key
(including a player's `user_<id>` key reached through the shared Store), which do not
wait in that queue.

For shared game-owned keys, use `server.storage().get_store("world_progress")`
when the service is available. That Store takes an explicit key for
`get_entry(key)`, `set_entry(key, value)`, `update(key, transform)` and
`delete(key)`; its retained transform receives a Dictionary Record. Do not mix
these signatures with Player Store. Keep arbitrary key access server-side.
Display names and peer IDs are not authenticated account identities.

## Confirm the result

A successful update makes `saved.record.value` the confirmed value to display or
send through your game RPC. Read again after reconnect/restart with the same
verified player and check the chapter persisted. Keep these cases distinct:

| Result | Game behavior |
| --- | --- |
| Read failed | Show unavailable; do not replace an unread save with defaults |
| Read succeeded, `record.found == false` | Initialize a new value according to your game rules |
| Update succeeded, `cancelled == true` | The transform cancelled; no write occurred |
| Update failed with `OUTCOME_UNKNOWN` | The write may have committed; confirm it before another update |

For a Player Store, confirm an unknown write on the same current handle with
`await store.resolve_write()`. If it remains unresolved, keep the action pending
rather than incrementing again. This confirmation is not recovery after process
loss. See [After an unknown write outcome](#after-an-unknown-write-outcome) for what
the SDK guarantees and [Results and failures](results.md) for result fields.

## After an unknown write outcome

Server side. `OUTCOME_UNKNOWN` means the request may or may not have committed. The SDK
keeps the original `operation_id`, `attempt_id` and request bytes in server memory (confirmable
for 24 hours) and offers these guarantees (`platform/server/storage_service.gd`,
`session/game_player.gd`):

- An explicit unknown response, including HTTP 503 after a Host loses its lease,
  preserves the original write. The SDK returns it without an automatic mutation
  retry; use the same handle's receipt confirmation below.
- **One attempt, never two.** An `update` sends a compare-and-set write that carries the
  revision it read (`expected_revision`) to the backend's compare-exchange endpoint, which
  applies it only while the record still has that revision. A late or repeated delivery of the
  same attempt after another write therefore ends as a `conflict`, not as an overwrite.
- **`resolve_write()` asks the backend for that attempt's receipt.** `committed` returns
  the record. `conflict` or `rejected` returns a failure whose `error.details.receipt.status`
  holds that value: the write did not happen. A receipt that is still `pending` or
  `unknown` makes the SDK send the same request again with the same IDs, not run your
  transform again. The result may still be `OUTCOME_UNKNOWN`, and you call it again later.
  The receipt shapes are listed under [Read a result](#read-a-result-after-an-unknown-write).
- **Player Store blocks the next write.** Every `update` on that Store name first
  confirms the pending write. While it is not terminal (committed, or a `conflict` or
  `rejected` receipt), `update` returns the pending `OUTCOME_UNKNOWN` and your transform does
  not run. `get_entry()` is not blocked.
- **A shared Store does not block.** Nothing stops a new `update(key, ...)`; it reads the
  current record and writes against that revision. Resolve the old write first when the new
  write depends on it, otherwise the new write can win and the old intent is lost.

### Which pending write does the player's handle see?

The pending-write slot of a Player Store is not a field of the `GamePlayer` object. The server
keeps it under the key (player scope `"session"`, data generation, **incarnation**, `store` or
`board`, Store name, account) (`session/game_player.gd`, function `_slot`; `session/session_server.gd`, `_player_write_slot`). The
incarnation is the player's World Visit ID on a managed World
(`platform/server/world_session.gd`, created only when the session ID starts with `world:`).
Local direct servers opting into `save_player` use an SDK-local connection token;
it is not a backend Visit or authorization material. Other legacy assemblies keep
an empty incarnation. So what a rejoin does depends on where the server runs:

- **Local server without `save_player`, or another legacy assembly without a Visit:** a disconnect only marks the handle offline
  (`online` becomes false). The same account resolves to the same handle again
  (`SessionServer.player_for_peer` and `player` return the cached handle while it is current), so the
  slot and its pending write survive the rejoin. `update` keeps returning the pending
  `OUTCOME_UNKNOWN` and `resolve_write()` still works.
- **Managed World with a new Visit, or local direct with `save_player`:** a rejoin has a new incarnation, so the SDK makes a new `GamePlayer`
  and retires the old one (`session/session_server.gd`, `_remember_player`). The new handle has an empty slot: its
  `update` is **not** blocked by the old unknown write and its `resolve_write()` returns
  `NO_PENDING_WRITE`. Every call on the old handle, `resolve_write()` included, returns
  `PLAYER_DATA_RETIRED`. While a Visit ends through the SDK's departure path the SDK tries once to
  confirm the pending write and, if it stays unknown, reports the departure as not confirmed
  (`session/session_server.gd`, `_prepare_world_transfer`). The old request stays in Storage's memory, but the
  Player Store's no-argument `resolve_write()` cannot reach it. The receipt-only
  `query_write(operation_id, attempt_id)` below can inspect it within current
  backend authority. If the earlier attempt reaches the backend late it
  ends as a `conflict` once another write has moved the record's revision (see "One attempt").
  So after a rejoin, treat the old unknown write like `REPLAY_UNAVAILABLE`: read the record and
  decide from a marker your own earlier update stored.
- A new Match gets new handles in the same way, and a change of the runtime's data context
  (`context_loaded`) clears every slot (`session/session_server.gd`, `_data_context_changed`).

A game that must not lose track of an unknown write therefore keeps its own per-player record of
it (the `operation_id` plus the intended business change) and resolves it before it lets the
player act again.

### Tell the earlier unknown from your own request's unknown

When a slot holds a pending write, `update` returns **the stored result of the earlier write**,
unchanged: its `error.details.operation_id`, `attempt_id` and `reason` are the earlier ones, not
those of the call you just made, and the transform did not run (`session/game_player.gd`, functions `_write` and `_confirm`). The result of a request that really was sent carries a fresh
`operation_id`. So:

1. When a write returns `OUTCOME_UNKNOWN`, store `error.details.operation_id` for that player.
2. On a later `OUTCOME_UNKNOWN` from `update`, compare. The same `operation_id` is the earlier
   write and your new action was **not** attempted; a different one belongs to the new request
   (this happens only when the slot was empty, which means the earlier write became terminal).
3. Simpler: keep a per-player "unknown" flag and call `await store.resolve_write()` before every
   `update` while it is set. Clear the flag on a `committed` result (the earlier change is in the
   record: do not apply it again) or on a failure whose `error.details.receipt.status` is `conflict`
   or `rejected` (it did not happen: the game may decide to run the action again as a new request).
   Only then call `update`.

Without step 3, `update` itself confirms the earlier write first: if it turns out committed, your
new transform then runs against the record that includes it, and the call returns the new
write's result, so you cannot tell from the return value alone that the earlier write was
confirmed.

### Read a result after an unknown write

| Result | Where the identifiers are |
| --- | --- |
| `OUTCOME_UNKNOWN` | `error.details`: `operation_id`, `attempt_id`, `reason`, `expires_at` (Unix seconds) and `write_outcome = "unknown"`. `reason` is `RESULT_UNCONFIRMED`, `PENDING_TIMEOUT`, `REQUEST_IN_FLIGHT`, `CONFIGURATION_RETIRED`, `PLAYER_DATA_RETIRED`, `TYPED_RESPONSE_INVALID` or `REPLAY_UNAVAILABLE` (the last has no `expires_at`) |
| Committed (`ok`) | `result.operation_id`, `result.attempt_id` and `result.record`; `result.data` is the backend receipt `{status = "committed", operation_id, attempt_id, record}` |
| Did not happen | `ok == false`, `error.code` is the receipt's `error_code` (for example `CONFLICT`), `error.details.receipt` = `{status = "conflict" or "rejected", operation_id, attempt_id, error_code, record}`. For `conflict`, `result.record` is the receipt's `record` (the SDK requires `record` only on a `conflict` receipt) |
| `OPERATION_EXPIRED` | After 24 hours: `error.details` has `operation_id`, `attempt_id` and `write_outcome = "expired_unknown"` |

A Player Store `resolve_write()` that cannot reach a terminal receipt returns the **original**
`OUTCOME_UNKNOWN` result of the pending write (the `reason` of that first failure), not a fresh
one. A shared Store returns a fresh `OUTCOME_UNKNOWN` with the current `reason`.

For a shared Store, `server.storage().get_store(name).resolve_write(key, operation_id, attempt_id)`
returns an `SdkStorageResult`. Pass the same `key` as the write and the two IDs from
`error.details`; both IDs are lower-case UUID strings, anything else is `INVALID_ARGUMENT`, and IDs
that do not belong to that Store and key are `INVALID_ARGUMENT` too
(`platform/server/storage_service.gd`, `_resolve_write`). A shared Store has no pending slot, so keep the three values
yourself, in memory and in your own journal.

`REPLAY_UNAVAILABLE` (`details.reason` of `OUTCOME_UNKNOWN`) means this process no longer
holds the request, for example after a restart. `resolve_write()` returns it without
asking the backend, so the write may have committed or not. "Never substitute a new
write" applies while the request is held: a second independent business write could race
the first and apply twice. Once `REPLAY_UNAVAILABLE` is returned there is nothing left to
replay. Use the receipt-only query below if the IDs were retained and current
authority still permits it. Otherwise the game decides from the stored record:
read it, look for a marker your own
earlier update stored with the change (a transfer ID, a sequence number), and write again,
with the same marker checked inside the transform, only if the marker is absent. This
works only while markers are kept: a deleted marker looks exactly like a write that never
happened. A Player Store handle keeps refusing updates while its pending write is not terminal,
and `REPLAY_UNAVAILABLE` is not terminal; the slot is in-memory state, is gone after a server
restart and belongs to one incarnation (see above). Keep that player's action pending and tell
the player; do not work around it with a second Store name for the same data.

### Inspect an old receipt without replay

On the **server**, re-resolve the current verified `GamePlayer` after rejoin and
use its normal Store. The game supplies operation and attempt IDs retained from
the original result, not an account ID, Visit or credential:

```gdscript
var receipt: SdkStorageReceiptResult = await player.get_store("progress").query_write(
    pending_operation_id, pending_attempt_id
)
if not receipt.ok:
    show_save_check_error(receipt.error)
elif receipt.receipt_status == "committed":
    # receipt.record is historical. Read current progress before rendering it.
    var current := await player.get_store("progress").get_entry()
    if current.ok:
        apply_confirmed_progress(current.record.value)
elif receipt.receipt_status in ["conflict", "rejected"]:
    show_rejected_save(receipt.error_code)
else:
    show_pending_reward() # pending/unknown is not proof that nothing happened.
```

The game supplies the presentation functions and retains the IDs with its
business intent. The query does not persist that intent for the game.
`ok` means the **query** succeeded; use `receipt_status` for the write's outcome.
`record` is present for committed/conflict, `error_code` for conflict/rejected,
and `terminal` is true for those three immutable outcomes. Malformed or
mismatched evidence returns `STORAGE_RESULT_INVALID`.
The backend may encode an absent `record` as JSON null for pending, unknown or
rejected receipts. These states accept only an absent or null `record`; even a
well-formed non-null record makes the entire receipt invalid. Committed/conflict
receipts require a valid record. Invalid state/record combinations and malformed
records return `STORAGE_RESULT_INVALID`, with no record or terminal outcome.

For a shared Store use
`await server.storage().get_store(name).query_write(key, operation_id, attempt_id)`.
Neither call needs the old process's in-memory request. Only receipt GETs are
sent: no transform, new mutation, replay, pending-slot removal or successful
departure/drain is produced. On a still-current pending handle, continue using
`resolve_write()` to settle its local gate.

Every query uses the current authenticated game, channel, namespace and
Store/key. Player Stores derive the account; World Player Stores include the
current verified Visit. Retired handles fail before publishing a result, and
late responses from an older Storage configuration are discarded.

This is **not unrestricted recovery across runtime epochs**. MPS binds operation
ownership to the originating runtime identity. A rejoin or Godot process restart
with the same authorized origin can inspect retained receipts; rotated
credentials, another World, or another epoch can return `FORBIDDEN`,
`UNAUTHENTICATED` or a fencing error. Preserve that failure and use the supported
operational recovery path. The existing 24-hour retention/expiry rules apply.
Unknown/absent receipts never authorize repeating a business operation. The
backend may finalize a fenced pending receipt under its existing rules; the
query does not change game records.

### Bounded reward receipts

Do not keep one new string marker for every reward forever in a single 256 KiB
record. Do not delete old markers by age or keep only the latest N either:
delayed duplicate delivery would then look like a new reward.

The [complete game-owned example](examples/storage/reward_ledger.gd) keeps a
contiguous `through` watermark and at most 64 out-of-order sequence numbers for
each of three fixed source streams. Currency and receipt advance together in
one Player Store `update`. After 10,000 ordered rewards the example still stores
one watermark. Old sequences remain rejected after compaction. A full gap
window cancels new out-of-order credits without deleting evidence; delivering
the missing prefix folds the window again.

Prerequisite: each authoritative source must issue durable, never-reused,
per-account sequence numbers, starting at 1, with immutable reward contents.
The same sequence always means the same reward. Do not derive sequences from a
process counter, current time, release version or a hash of arbitrary IDs.
Do not advance a watermark past an unprocessed gap or let the set of sources
grow without a bound. The sample cancels invalid/corrupt state, deleted ledgers,
duplicates, overflow and a full window; it never silently starts a fresh ledger.
Its `cancelled` result alone does not distinguish those game-specific reasons.

For example, in the existing authoritative reward handler:

```gdscript
var ledger := preload("res://addons/gamewave_sdk/docs/examples/storage/reward_ledger.gd")
var saved := await player.get_store("progress").update(
    func(record: SdkStorageRecord) -> Variant:
        return ledger.credit(record, "combat", reward_sequence, verified_coins)
)
```

The game supplies the durable `reward_sequence` and verified amount. Await and
handle this result like the capacity example above; `cancelled` is not a new
reward, and `OUTCOME_UNKNOWN` still needs confirmation.

For UUID-based chest/transfer IDs that cannot satisfy this ordering contract,
keep the existing journal. Partition it into bounded records and give any
compaction/retention scheme an explicit producer-finality guarantee before
discarding evidence. This example cannot safely migrate arbitrary historical
IDs or make cross-record updates atomic.

### Move items between two records without loss or duplication

A Player Store record and a shared Store record cannot change in one transaction. Keep a
journal entry with a unique transfer ID in the record you take from and a receipt in the
record you give to, and **never delete either**: they are the only evidence that tells a
finished step from one that never ran. The example moves `count` of an item from a player's
inventory (`player.get_store("inventory")`) to a shared chest
(`server.storage().get_store("world_chest")`, key chosen as described under "Choose the save
scope"). Server side; generate `tid` once per transfer (for example 16 random bytes from
`Crypto`, hex encoded).

1. **Debit with a journal entry** (Player Store). The transform returns `null` if
   `record.value.transfers` already holds `tid`, in any state (this is a repeat); otherwise
   it removes the items and adds `transfers[tid] = {item, count, state = "sent"}`. A single
   record changes atomically, so the items are either still in the inventory or in the
   journal, never both.
2. **Credit once** (shared Store). The transform returns `null` if `receipts` already holds
   `tid`; otherwise it adds the items and `receipts[tid] = true` in the same record.
3. **Settle** (Player Store). The transform sets `transfers[tid].state = "done"` when it is
   `"sent"` and returns `null` otherwise. Keep the entry.

Do the debit first and the credit second. Crediting first and then failing the debit
duplicates the items. Show the items as "in transit" while the entry is `"sent"`.

When a step returns `OUTCOME_UNKNOWN`, call `await store.resolve_write()` (Player Store) or
`resolve_write(key, operation_id, attempt_id)` with the IDs from the error (shared Store)
until it is terminal. If the result is still not conclusive, or after `REPLAY_UNAVAILABLE`
or a server restart, read the journal entry and continue from what it says:

- **No entry for `tid`:** step 1 did not happen. Only the code that still holds the player's
  request may repeat step 1 with the same `tid`; recovery never starts a transfer.
- **`"sent"`:** run step 2, then step 3. Step 2 skips the items when the receipt exists, so
  it is safe whether or not an earlier credit committed.
- **`"done"`:** the transfer is finished; do nothing.

After a restart, read the player's `transfers` when the player joins and finish each
`"sent"` entry. Two workers may finish the same entry at the same time: each step checks
the journal or receipt inside its own transform, and nothing is ever removed, so a delayed
repeat finds the evidence and changes nothing. Moving from the chest to a player works the
same way with the roles swapped: journal in the chest record, receipt in the inventory.

**A chest-to-player journal entry must record the receiving account**
(`{item, count, state = "sent", account}`, the verified account ID, kept server side). The credit
goes into that player's own Player Store, which the server can write only through that player's
current handle. If the server restarts or the player is away between steps 1 and 2, nothing else
can finish the transfer: on each player's entry, look through the chest journal for
`"sent"` entries whose `account` equals `player.id` and run steps 2 and 3 for them. Without the
account, recovery cannot tell whose items are in transit.

Limits:

- For a short time the items are in neither record; the journal entry says where they are.
- Every transfer leaves one small entry in each record for good. A record value is at most
  256 KiB, so an entry of about 70 bytes allows on the order of 3,600 transfers per record. Bound
  the number of transfers per record in your design, for example one chest record per chest
  with a limited lifetime, or use the sequence variant below. Do not delete or "prune" entries
  to save space: removing a journal entry or a receipt is exactly what lets a lost reply or a
  delayed repeat apply a step twice.
- A transfer without a journal entry in the source record cannot be made safe with these
  mechanisms.

### Bounded bookkeeping: per-source sequence numbers

Use this variant when the same records take part in an unbounded number of transfers. It keeps
exactly-once behavior and still deletes no evidence, because the evidence is a number that only
grows. The mechanism is a pair of counters instead of one entry per transfer.

Source record (the one items leave), per source:

- `next_seq`: the sequence number of the next transfer; starts at 1 and only increases.
- `inflight`: `null`, or the single transfer in progress `{seq, item, count, target}`. For a
  chest-to-player transfer include the receiving `account` as well (see above).

Target record (the one items enter):

- `applied[source_id] = last_seq`: the highest sequence number from that source that was
  credited. It only increases. One number per distinct source, kept for good.

Steps. The caller reads the source record and chooses `seq = next_seq`:

1. **Debit** (source). The transform returns `null` when `next_seq != seq` (`next_seq > seq`
   means this step already ran: a repeat) or when `inflight != null` (another transfer is
   running). Otherwise it removes the items and, in the same write, sets
   `inflight = {seq, item, count, target}` and `next_seq = seq + 1`. When `update` returns
   `cancelled`, read the returned record: `next_seq > seq` proves step 1 happened.
2. **Credit** (target). The transform returns `null` when `applied[source_id] >= seq`; otherwise it
   adds the items and sets `applied[source_id] = seq` in the same write.
3. **Settle** (source). The transform returns `null` unless `inflight != null and inflight.seq == seq`;
   then it sets `inflight = null`. It **does not touch `next_seq`**: that number is what keeps
   proving, for every earlier transfer, that step 1 ran. Settle only after step 2 is confirmed
   (committed, or skipped because `applied` is already at or past `seq`).

Constraints, exactly:

- **One transfer in flight per source.** Start a transfer only when `inflight` is `null`, and
  serialize the starting code per source in the server (a per-player or per-chest queue). Two
  callers that both read `next_seq = 5` would otherwise see each other's step 1 as a repeat. This
  also guarantees that credits from one source arrive in order, which is what makes a single
  high-water number sufficient. For a shared chest as source this serializes all withdrawals; keep
  one stream per receiving account (`streams[account] = {next_seq, inflight}` in the chest,
  `applied[chest_key]` in that account's inventory) if that is too slow. The chest then grows with
  the number of accounts, not transfers.
- **Size.** The source record gains `next_seq` and one `inflight` slot, a constant. The target
  record grows with the number of **distinct sources** that ever sent to it, one `applied` entry
  each (about 50 to 60 bytes with a 36-character ID), not with the number of transfers. It still
  has the 256 KiB record limit, so a target with an unbounded number of distinct sources needs
  a plan of its own.
- **Never lower, delete or reuse the counters.** `next_seq` and `applied[source_id]` must only
  increase. If a game ever resets or deletes a source record while its `applied` entry survives,
  the target skips the credit of every new transfer up to the old number and the items are lost.
  Give a re-created source a new `source_id` instead.
- Recovery still never starts a transfer. After a restart, read `inflight` of the source when its
  owner enters (a chest, at server start) and run steps 2 and 3 for it.

Why the evidence is still there, for the two failures that matter:

- **A committed step whose reply was lost.** Step 1 commits (`next_seq = 6`, `inflight.seq = 5`)
  and the reply is lost. The code that still holds the request repeats step 1 with `seq = 5`:
  `next_seq` is 6, so the transform returns `null` and nothing is removed twice. If the transfer
  had already been settled in the meantime (`inflight = null`), `next_seq` is still 6, so the repeat
  is recognized in the same way; a plain "is `inflight` empty" test could not tell it from a step that
  never ran. A lost reply on step 2 is repeated safely because `applied[source_id]` is already 5.
  A lost reply on step 3 is repeated safely because `inflight` is already `null`.
- **A delayed second recovery worker.** Worker A and worker B both read `inflight.seq = 5`. A
  credits, settles, and a new transfer runs (`next_seq = 7`, `inflight.seq = 6`, `applied = 6`).
  Now B performs its stale step 2 for seq 5: `applied[source_id] = 6 >= 5`, so it adds nothing.
  B's stale step 3 for seq 5 finds `inflight.seq == 6`, so it changes nothing. Had B run before the
  new transfer, `applied` would have been 5 and the same rule skips it.

Stored sequence numbers read back as `float` (see above); compare them as numbers and convert
with `int()` when you build the next value.

## Choose the save scope

| Need | Use |
| --- | --- |
| Account progress shared across this game | `player.get_store("progress")` |
| Shared game data with server-chosen keys | `server.storage().get_store("world_progress")` when available |
| Player position/state restored and checkpointed with lifecycle | [World persistence](world-persistence.md) |
| Progress isolated by a selected World, shared across its maps | [Map-routed Worlds](map-shards.md) |

**Save important data when it happens.** Currency, items, purchases and unlocks go to
a Player Store (or `get_world_store()` for values that belong to one World) with
`update()` in the handler of the event, and take effect for the player only when the
result is `ok` and not `cancelled`. WorldPersistence saves on a timer, so a server
crash rolls back what changed since its last checkpoint: keep only positions and
other frequently changing state there
([What to save here](world-persistence.md#what-to-save-here)).

Generic Storage uses the game, Store name and key. It does not automatically
separate saves by server, map, release or World. Changing keys changes which data
is read; preserve existing saves until you design an explicit migration. Keys
are literal strings, so do not rewrite slashes or percent characters.

**Keys for shared data that belongs to one World.** Server side, build the key from
`server.context().world_shard_id` (for example `shards/<world_shard_id>/chest`) in every
read and write of that record, and never fall back to a game-wide key, an empty prefix, the
release ID, a Pod name or a runtime epoch: a second public World would then share the
record. `context()` is `null` on a local server and `world_shard_id` is empty in a Match,
so a local run has no shard id. Use one fixed key outside the hosted prefix for it, for
example `local/chest`, and pick the key in one function that returns the `shards/...` key
when `context()` is non-null and its `world_shard_id` is not empty and the local key otherwise. Every local run on the same
backend and game shares that one local record, and the hosted keys never read it.

**Only the player's current server writes the player's save.** Player Store and
player-board keys have the form `user_<account>`; this prefix is reserved in every
Store and board. The platform accepts a write to such a key only from the server
the player is currently admitted to (a live World Visit, or a Match seat that has
not been taken over), and only one server holds a given account's saves at a time.
The `save_player` callback above runs while the departing World still has its
bounded save authority. After completed departure (not just transport disconnect),
a takeover or a World transfer, the earlier server's writes
fail with `PLAYER_OWNER_FENCED`; reads stay available. This applies to raw shared
Store calls with a `user_` key too, so do not use that prefix for anything else,
and do not save for a player who has left: give it to them through data their own
server reads when they return (for example a separate inbox record keyed by
the event).

Shared Store operations use explicit keys and Dictionary records, while Player
Store uses typed records and no key argument. For an unknown shared write, retain
the original operation/attempt IDs and use
`resolve_write(key, operation_id, attempt_id)` on the current handle. Do not
substitute a new write while that request is still held (see
[After an unknown write outcome](#after-an-unknown-write-outcome)). Never expose arbitrary shared keys or credentials to clients.

## Limits and result codes

Server side, in the handler that calls Storage. A value is canonical JSON of at
most 256 KiB UTF-8 (soft warning above 128 KiB), nested at most 16 levels, with integers within
+-9007199254740991. Store names are 1 to 64 characters of `A-Z a-z 0-9 _ . -`;
keys are 1 to 256 UTF-8 bytes. Updates for one account and Store name (shared
Store: one Store and key) queue at most 16 deep. A write whose outcome is unknown
uses in-process `resolve_write()` for confirmation/replay within 24 hours.
The independent `query_write()` can inspect retained receipts after memory loss
when current backend authority permits it; it does not settle the local gate.

Each Storage or Leaderboards service retains at most 128 uncertain/in-flight
requests. New operations return `CONCURRENCY_LIMITED` before dispatch when those
slots are full; confirming an existing request still uses its original IDs,
bytes, Visit and configuration. Uncertain requests are never evicted to admit
new writes. A separate cache retains the most recent 128 terminal outcomes.
An older, already terminal result can return the existing
`OUTCOME_UNKNOWN` / `REPLAY_UNAVAILABLE` when queried after cache eviction; this
never resends a mutation or reruns an update transform. Keep successful return
values that the game needs later. Pending unknown writes retain their normal
same-process confirmation and idempotent replay behavior.

Advanced `flush()` / `close()` summaries retain the `confirmed`, `failed` and
`unknown` arrays as bounded samples (up to eight items per category), with
complete `confirmed_count`, `failed_count` and `unknown_count` totals and a
`samples_truncated` flag. A failed outcome remains represented after terminal
cache eviction; an unknown outcome remains represented until confirmation.
Use the counts for totals and the arrays for diagnostics, not as an exhaustive
operation history. Ordinary game integration is unchanged.
Match close diagnostics likewise retain the complete `pending_count`; their
operation IDs are diagnostic samples rather than an exhaustive write journal.

The managed exit result keeps schema version 1 and the original outcome lists
and status for older hosts. An oversized caller-supplied result returns
`RUNTIME_RESULT_TOO_LARGE` before replacing the result file; the host's 1 MiB
UTF-8 byte limit is unchanged. This guard does not truncate business results,
turn failed/unknown saves into confirmed saves, or authorize a World drain.

Dictionary object keys may be `String` or `StringName` (including keys added by
Dictionary field syntax). Both encode to the same JSON string names and
canonical bytes. Other key types and `StringName` values are rejected. Use
ordinary JSON values for stored fields; normalization does not relax cycle,
depth, number or size checks.

A correlated CAS `CONFLICT` receipt proves that attempt did not mutate data.
It is returned to the caller, but does not count as an unconfirmed/failed write
in the final drain summary. The caller must still retry or fail its required
business save; a conflict is never a successful commit. A definite
`PLAYER_OWNER_FENCED` rejection caused by ownership transfer (`seat_inactive`,
`not_current_client`, `held_elsewhere`, or a correlated `rejected` receipt for
`PLAYER_OWNER_FENCED`) follows the same drain-summary rule: nothing was written
and another client or server now holds that account's save authority, so this
runtime cannot confirm that account at World drain. The rejection is still
returned to the caller and still fails an active departure or transfer save if
observed there. `PLAYER_OWNER_FENCED` with `owner_unavailable` (or without a
transfer reason or correlated rejected receipt), other failed writes and
unknown outcomes continue to block a successful World drain.

| Code | When | What the game does |
| --- | --- | --- |
| `WORLD_PERSISTENCE_UNCONFIRMED` | A managed World close still has failed/unknown saves, or its summary cannot be verified | Confirm the existing writes; do not force a drained result |
| `RUNTIME_RESULT_TOO_LARGE` | The managed exit result exceeds the unchanged 1 MiB UTF-8 limit | Reduce caller-supplied result data and retry finalization; no new result file was published |
| `VALUE_TOO_LARGE` | The encoded value exceeds 256 KiB; `error.details.actual_bytes` and `limit_bytes` give the local encoded size and bound | Store less per key; split the data across keys. Do not retry the same oversized candidate |
| `CONFLICT` | `update` lost the compare-and-set race three times in a row | Retry later, or reduce writers to that key |
| `CONCURRENCY_LIMITED` | More than 16 updates queued for one key, or a player/service already has 128 unconfirmed write outcomes | Serialize the game's writes; confirm outstanding unknown writes first |
| `OUTCOME_UNKNOWN` | A write may have committed; its `error.details` hold `operation_id`, `attempt_id` and `reason` | Call `resolve_write()` on the same handle. A Player Store refuses the next update until it is confirmed (and returns the earlier write's result: see [Tell the earlier unknown from your own request's unknown](#tell-the-earlier-unknown-from-your-own-requests-unknown)). Do not repeat the business write |
| `NO_PENDING_WRITE` | Player Store `resolve_write()` with no unknown write | Nothing to confirm; read the record |
| `REQUEST_IN_FLIGHT` | `resolve_write()` while that write is still running (a Player Store code; a shared Store reports it as the `reason` of `OUTCOME_UNKNOWN`) | Wait and call again |
| `REPLAY_UNAVAILABLE` | `reason` of `OUTCOME_UNKNOWN`: the process no longer holds the request, for example after a restart or terminal cache eviction | Inspect an authorized retained receipt with `query_write`; it never replays. Otherwise read the record and reconcile using the original business marker. See [After an unknown write outcome](#after-an-unknown-write-outcome) |
| `OPERATION_EXPIRED` | `resolve_write()` after the 24-hour confirmation window | Read the record; the original write can no longer be confirmed |
| `PLAYER_DATA_RETIRED` | The `GamePlayer` handle belongs to a session, World Visit or server that ended (after `stop()`, too) | Resolve the player again with `player_for_peer()`. A pending unknown write of the old handle is not carried over: see [Which pending write does the player's handle see?](#which-pending-write-does-the-players-handle-see) |
| `PLAYER_DATA_UNAVAILABLE` | The player has no verified account | Do not save for this player |
| `PLAYER_OWNER_FENCED` | This server does not hold the player's save authority: the player is not admitted here (`details.reason = "seat_inactive"`), another client took over (`"not_current_client"`), another server still holds it, for example during a World transfer (`"held_elsewhere"`), or the account has no enabled owner because none of its entries used the `game-client-owner-v1` protocol (`"owner_unavailable"`). A definite failure: nothing was written | Do not retry from this server. For `seat_inactive`, `not_current_client` and `held_elsewhere`, resolve the player again with `player_for_peer()`; the server the player is on now saves for them. `owner_unavailable` does not clear by resolving again: the player must enter through an entry path that sends the protocol (the current SDK client entry does; older clients and legacy lobby/server creation routes do not), and the game must be on that client release |
| `PLAYER_SAVE_MOVED` | The account's save moved to a newer World release | Stop writing it from this server |
| `PLAYER_DATA_CLOSED` | A Player Store write after game persistence closed (shutdown) | Stop writing; save before shutdown starts |
| `STORAGE_CLOSED` | A shared Store write after `close()` or the close deadline | Same: finish writes before shutdown |
| `NOT_SERVER` | Storage called in a process that is not the server | Move the call to server code |
| `INVALID_SORT` | `list_entries()` with an unknown `sort_by` or `order`, or `sort_by = "value"` without `value_type` number or string | Fix the options |

## Verify in your game

Use two distinct stable identities, save different values, restart and read both.
For the session template's native direct fixture, client arguments
`--local-user-id=1001` and `--local-user-id=1002` keep debug identities stable;
display names alone do not. These are development fixtures, not authenticated
users. Local and hosted calls to the same backend/game share data, so use a
development game for checks.

Also exercise an unavailable backend/login and confirm the game preserves unread
data and shows the failure. Keep save work outside movement rollback callbacks.
Use the template's save lifecycle or WorldPersistence for shutdown; ending a
local round must not close the session's Storage service.

**`SessionServer.stop()` does not run your `save` hook.** `stop()` is local cancellation: it
ends the server with `CONNECTION_CANCELLED`, closes player writes (`_player_writes_open = false`),
retires every `GamePlayer` handle and calls `MatchGame.stop()`, but nothing in that path calls
the `save` option of `SessionServer.start` or `MatchGame.save`
(`session/session_server.gd`, `stop` and `_retire`). The managed World's drain (`platform/server/server_runtime.gd`, `_close_world_persistence`) or the Match's close calls the hook.
Player Store calls after `stop()` return `PLAYER_DATA_RETIRED`. So when a local
run must persist, await your own writes (confirmed `ok` results) *before* you call `stop()`,
as the template's save-aware shutdown does.

To exercise unknown outcomes without a deployed backend, the session template's
`templates/godot-session/tests/storage_fixture.py` answers the receipt lookup that
`resolve_write()` calls (`GET .../entries/operations/<op>/attempts/<attempt>?key=<key>`), and
the fixture's `drop_next_write_reply(store)` commits the next compare-exchange write and then
drops every reply to that attempt (the SDK's three transport tries included), so the game sees
`OUTCOME_UNKNOWN` while `value()` shows the committed record. Call `stop_dropping()` to end it.
Default fixture behavior is unchanged.

For owner-side inspection and repair, use `gamewave storage --help`.

## Progress within one selected World

Use `player.get_world_store("progress")` on a public managed World. Its typed
methods are the same as Player Store: `get_entry()`, `update(transform)` and
`resolve_write()`. Put the game schema version inside the stored value. A World
Store follows the account across map shards and runtime/release replacement;
it isolates different selected Worlds. A missing World context is an error,
not a fallback to account-global storage.

The reserved `world.` Store namespace requires the current runtime assignment
and Visit. MPS validates the stable World/account key and rejects retired Visits,
even while their source Pod serves other players. Ordinary preparation reads;
normal gameplay writes after activation, and departure saves within its closing
deadline. Only SDK map-checkpoint preparation has its constrained admission write.
Raw shared Store access cannot bypass this authorization. Owner CLI inspection
continues to use developer authorization.

## Startup availability for shared scene restoration

| Stage | Available operations | Game responsibility |
| --- | --- | --- |
| `world_prepare(context)` | Use the supplied context; load assigned content and `server.open_map` | No `server.storage()`, `server.context()` or entity spawn yet |
| `server.listening` | `server.context()` (hosted only; `null` on a local server), Storage and entity spawn | Keep game simulation/actions frozen until shared data is read and validated |
| Normal play | Verified Player/shared data APIs | Server validates actions; unknown writes remain unresolved |
| `quiescing` then `save(budget_ms)` | Final confirmation of existing save work | Freeze synchronously, then flush within the closing budget |
| `closed` | Terminal result only | Discard handles and reject late read callbacks |

For shared crates or terrain, subscribe to `listening` before its deferred startup.
Start a game-owned async restore there with a captured server owner. After every
await, confirm that the same owner is still listening: `is_instance_valid(server)` and
`server.storage()` is still the Storage object you captured (it is `null` once the server
stops). Do not use `server.context()` for this check: it is non-null only on a hosted
server; a local server (no platform-assigned session) returns `null`. Then validate the record
schema, and only then enable that game's simulation and commands. A failed read must remain a visible failure; never seed defaults over
unread data. `listening` establishes SDK availability, not game-content readiness.
Use a separate game readiness gate; do not move Storage work into `world_prepare`
or set internal `_running` flags. Account/player actor restoration should continue
to use WorldPersistence rather than a second writer to the same record.

`world_prepare` returns `SessionResult`. On failure, `server.failed` retains
`WORLD_PREPARE_FAILED`, the hook's message/retryability and `details.cause` with
`code`, `message` and `retryable`. Arbitrary hook details are not forwarded.
Return only game-safe messages, never credentials or raw backend responses.
A deadline produces `WORLD_PREPARE_TIMEOUT`; a non-SessionResult return produces
`WORLD_PREPARE_RESULT_INVALID`. A stopped/replaced server cannot be revived by a
late hook reply. Retryability never authorizes replaying an unknown write.

For opt-in personal save handoff between incompatible releases, see
[player save upgrades](player-save-upgrades.md). Shared-store isolation and
reward settlement are separate from a whole-World release update.

### Native connection reuse

Dedicated servers automatically reuse up to four HTTP connections per Storage
service, with a 30-second idle lifetime. No game configuration or public API is
required. Request credentials, namespace and Visit headers remain independent;
CAS and uncertain-write reconciliation keep their existing semantics. A broken
reply is never automatically replayed by the connection pool. Web builds use
browser-managed HTTP connections. Connection reuse reduces repeated TCP/TLS work;
it does not remove backend processing or the first connection handshake.
During TLS handshakes, native connections send small writes without waiting to
combine them. Once connected, they restore the existing batching of save
payloads. This is automatic and does not change save confirmation or timeout
semantics.

## Game-scoped player identity

`GamePlayer.id` and the client's `GameSessionContext.player_id` identify the same
MPS-assigned player within this game. Legacy mode retains the account ID; opaque
mode supplies a stable game-scoped alias. Games never hash, decode or reverse-map
these values. They remain stable across devices, releases and Worlds while the
platform retains the binding. Do not compare player IDs across games.

Server caller (inside an authenticated game RPC):

```gdscript
var player := server.player_for_peer(multiplayer.get_remote_sender_id())
if player == null:
    return
var result := await player.get_store("progress").get_entry()
if not result.ok:
    return
# Apply the game's own schema to result.record.value when result.record.found.
```

The caller is identical in both modes. SDK player stores and leaderboards derive
`user_` plus the exposed ID; World stores retain the length-delimited World/player
key with the exposed player component. MPS resolves the alias and independently
checks the current holder, membership and Visit. Arbitrary game keys and JSON
values are never rewritten. Client-only `/me` stores remain self-only.

New registered templates declare `player_identity_protocol: "game-player-v1"` in
`manifest.json`; the SDK package advertises the same capability. This declares
support and cannot choose a platform mode. Capable launches and runtimes require
per-player `{protocol, mode, version, player_id}` metadata. The envelope has exactly
these four fields. An explicitly opaque ID must be `p1_`
followed by 43 unpadded base64url characters. Validation does not calculate an
alias or infer mode from its prefix; an explicit legacy envelope retains legacy
mode. Unknown envelope fields require a new negotiated protocol, not silent v1
extension. Mixed legacy/opaque members are supported. Contradictory or missing declared metadata fails before
admission or credential replacement. An opaque session never falls back to an
account token. The old SDK Heimdall exchange/renew entry also rejects a first
opaque response before publishing any principal or session credential. These
account-token requests retain their legacy wire shape and do not declare
game-player-v1; a local game setting is not a trusted game/release binding.
Trusted hosts negotiate the protocol for a bound game/release and deliver the
scoped session to the SDK. Older undeclared legacy integrations retain their existing path.
Rebuild both endpoints and use a compatible host/loader before platform opt-in.

The trusted platform owns guarded conversion after retiring old authority. Saves
may start empty after explicit conversion; the SDK neither migrates old UID keys
nor reads both namespaces. Historical UID-bearing data requires a separately
authorized operational plan before claiming whole-game privacy. No data is deleted
by the SDK. Re-resolve Player handles after connection or Visit replacement;
identity aliases do not weaken the existing late-callback or old-handle fences.

Advanced adapter diagnostics: invalid host self metadata returns
`AUTH_PRINCIPAL_INVALID` or `AUTH_RESPONSE_INVALID`; a changed renewal binding returns
`SESSION_BINDING_MISMATCH`; account-token delivery to a scoped identity returns
`AUTH_HOST_OWNED`. Invalid grants/admission return `ADMISSION_CONTEXT_INVALID` or
`INVALID_ADMISSION_RESPONSE` (or `WRONG_SESSION` for a ticket from another session); invalid frozen rosters return `GAME_CONTEXT_INVALID`
or `MATCH_CONTEXT_INVALID`. Invalid required control or RoomRun identities return
`WORLD_CONTROL_RESPONSE_INVALID` or `ROOM_RUN_CONTEXT_INVALID`. Restart through
the trusted host after a binding change; do not retry with an account credential.
