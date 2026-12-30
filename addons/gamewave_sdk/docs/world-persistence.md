# World persistence

Managed map handoffs retain the exact checkpoint JSON text while validating its
digest, so fractional positions survive Storage reads. Use matching game/SDK
bundles when upgrading or rolling back; older SDKs cannot read the new private
pending-candidate encoding. Ordinary capture/restore callbacks are unchanged.

Use this when a player's state should restore on entry and save at checkpoints
and departure. For an isolated inventory/progress value, start with [Storage](storage.md).

**Save scope.** In a managed World on the platform, each player's record belongs to
that World and account. When the same account enters another World of the game,
for example a server created from the platform's server list, it reads a different
record. Keep values that must follow the account everywhere, such as currency,
inventory and unlocks, in a Player Store (`player.get_store()`, see
[Choose the save scope](storage.md#choose-the-save-scope)); keep state that only
means something in this World, such as the position on its map, here. A local run
outside a managed World keys the record by account alone, so local tests and a
single default World cannot show this difference.

## Choose the game-level world policy

**Must players return to the same World to continue their progress?**

- **Yes: `true`.** Saved buildings, crops or World-specific player progress must
  survive server restarts and be available on return.
- **No: `false` (default).** Independent matches, such as tennis, can use another
  server; scores, currency and inventory follow the account through Player Storage.

Having account saves alone is not a reason to enable this policy. Declare
`game.world_persistence` in the project's `manifest.json`:

```json
{"game": {"key": "my-game", "name": "My Game", "version": "0.1.0", "world_persistence": true}}
```

This is a manifest fragment. Missing declarations default to `false`, including
existing games.

The CLI initializes this game-level setting when it first binds a newly created
game. After that, the server setting is authoritative across public and testing
releases. Change it explicitly with the CLI's `games world-persistence` command
(see `--help`) or the game's management settings. Later publication reports a
manifest mismatch without overwriting the setting or blocking publication.

When disabled, new entry does not restore a historical World choice. The player
server list hides empty instances, and updating chooses a current-version server.
Account Storage and departure/settlement safety remain active. Disabling does not
delete saved data, migrate World-scoped values, or turn off game-owned writes.
Changing the policy affects subsequent entry and update decisions; it does not
move connected players. Existing accepted maintenance still completes safely.

**Before enabling, implement saving and restoring the required World data.** The
flag does not save scenes or attach `WorldPersistence`; using that component does
not enable the policy either. The template keeps its sample position/visit-count
saves with the policy set to `false`.

## What to save here

WorldPersistence saves on a timer and when the player leaves, so a server crash
loses what changed since the last checkpoint. Save only state that may roll back
to that checkpoint: position, facing, movement state.

| Data | Example | Save it with | After a server crash |
| --- | --- | --- | --- |
| Important, account-wide | Currency, inventory, purchases, unlocks | `player.get_store(name).update(transform)` when the event happens | A confirmed update is kept. A failed one wrote nothing; an `OUTCOME_UNKNOWN` one may have committed, so the game grants or shows nothing until the next update or `resolve_write()` confirms it |
| Important, only in this World | Quest progress in this World (players come back to it only with the [world policy](#choose-the-game-level-world-policy) enabled) | `player.get_world_store(name).update(transform)`, the same way | Same |
| Changes all the time | Position, facing, movement | WorldPersistence checkpoints and departure | Back to the last successful checkpoint |

- Do not put currency, items or other values the player must not lose into the
  WorldPersistence snapshot.
- Show or grant the important change only after the update result is `ok` and not
  `cancelled`. A `cancelled` result wrote nothing; its `record` is the stored value,
  which the game may show as confirmed state. The transform is synchronous and pure, changes only the fields it
  owns and grants nothing itself: the SDK reruns it after a conflict.
- Call `update()` once per event, never every frame and never for positions. More than
  60 updates for one player and store within a minute log a warning
  ([Storage](storage.md#read-and-update-one-players-progress)).

A game that already keeps important values in this record moves them to a Player
Store with its own migration: read the old field in `decode`, write it to the Player
Store with an idempotent update, and keep saving the old field in this record until
that update is confirmed. The 3D example below does this for its coin.

## Start from the template

The initialized `godot-session` project already wires this capability in
`client/session_root.gd` and `server/session_storage.gd`. Edit
`game/player_progress.gd` for the data schema and `game/progress_adapter.gd` for
capture/restore behavior. Do not add a second persistence component.

The default adapter saves the placeholder player's 2D position and visit count.
The template's `progress_ready` flag on `game/player.gd` is the `ready` gate: it is
set only on the server, when the Character applies the loaded position, and is not
replicated. Gate server-side rules and `ready()` on it, but never client prediction
or code in `_move_tick` that both ends run; on a client it stays `false`.
Changing to a 3D body or another schema requires changing the adapter too.

## Add it to an existing game

Ordinary games enter with GameSession and start the authoritative server with
SessionServer. The published World manifest supplies the definition and maps;
SDK handles platform entry, departure and shutdown coordination. Games supply
their saved values and restoration behavior.

For actor restore/checkpoint behavior, provide one optional game-state adapter:

```gdscript
# Dedicated-server branch (load adapter and session_server.gd dynamically in a shared entry; see session.md)
var state := WorldPersistence.new()
state.name = "SessionProgress" # Same RPC path on client and server.
state.adapter = load("res://game/progress_adapter.gd").new()
add_child(state)
var server: Node = load("res://addons/gamewave_sdk/session/session_server.gd").start(self, {
    "player_scene": PLAYER_SCENE, "world_state": state})
```

Use the same named component on clients if displaying its progress channel.
The initialized `godot-session` project includes `game/progress_adapter.gd`,
which implements the complete contract. `decode` validates stored game values;
`enter` and `checkpoint` receive detached SdkStorageRecord values and return JSON
values through repeatable update callbacks without external side effects.
`snapshot`, `capture`, `restore`
and `ready` own game actor state and deterministic restoration. Optional
`display_value` supplies the existing sanitized integer progress view. The
`progress_changed(status, visits)` signal retains the parameter name `visits`,
but its second argument is the adapter's display value, not a fixed visit
counter. The 3D example does not use it; its HUD shows coins from the wallet Player
Store. This signal does not deliver
the complete saved record or replace gameplay-state synchronization.

The SDK restores state before allowing play and coordinates saves for the verified
player. Checkpoints run every 30 seconds (`checkpoint_interval_seconds` overrides it) and
when a player departs, so do not add your own save on disconnect. A server crash can lose
progress made since the last checkpoint; lower the interval for games that need it, at
the cost of more Storage writes. A periodic checkpoint is
skipped while `snapshot()` returns the same value as the last successful save, so an
idle player costs no Storage requests; return plain values (numbers, strings, arrays,
dictionaries) from `snapshot()`, because an object cannot be compared and is always
written. The unchanged snapshot optimization never skips departure, `flush()` or
a retry after a failed or unconfirmed save. A failed or unconfirmed save remains
visible. `flush()` attempts a local save within 5 seconds and returns
false if a save is still running, has an unknown outcome (it may have committed) or
failed; it does not confirm that the remote World has closed.
Games
without actor persistence omit `world_state`. Dynamic parameters use an independent
`parameters: true` opt-in. See [the session API](../session/README.md)
and [Storage](storage.md) for account-bound data outside actor restoration.

## Saved values outlive releases

A game has one default World. The backend names it in the release profile
(`default_world_shard_id`, read in `platform/protocol/clients/lobby_client.gd`)
and reuses it for every release, so publishing a new release does not start a
fresh World: players load what an earlier release saved. Storage does not
separate saves by release either. Therefore, in the adapter and any other
persisted schema:

- Keep stored values typed and versioned (`{"version": 1, ...}`), as the example
  below does.
- Make `decode` accept every version an earlier release wrote, and migrate old
  values to the current schema there; the SDK does not translate game schemas.
  `decode` runs on the record the join update returns: the stored record when
  `enter` returned `null` (nothing is written), or the value `enter` wrote
  (`world_persistence.gd` `_saved_progress`, `Storage` `update` returns the stored
  record for a cancelled transform). `enter` and `checkpoint` receive the raw stored
  record too, so call one shared parser from all three, as the template's
  `Progress.from_wire` does, instead of migrating in `decode` alone.
- If `decode` returns `null` the record counts as unreadable for that visit: the
  player's progress is unavailable (`unavailable` on the progress channel), no
  periodic, departure or `flush()` checkpoint is written for that player (a
  managed-World departure reports `SESSION_STORAGE_UNCONFIRMED`), `capture` is
  skipped, and `restore` still runs with a `null` state, so it must keep the
  Character's default. The SDK does not overwrite the stored data afterwards.
  Gameplay continues. Unreadable data is therefore never repaired by the SDK; a
  `null` from `decode` is for a value you cannot migrate, not a normal version
  bump. Note that an `enter` that returns a value writes it before `decode` runs,
  so return `null` from `enter` for a record it cannot read, as the template does.

## Check the result

Enter with a stable player identity, change a saved value, leave, then rejoin.
Confirm the value restores; repeat after a server restart. During a read/write
failure, preserve the existing data and show unavailable or pending status.
Use the template's save-aware shutdown instead of immediately quitting the
server after starting a save. Local fixtures do not verify hosted persistence.

## Concrete 3D example: a position here, the coin in a Player Store

[First 3D game](first-3d-game.md#add-saving-explicitly) includes the complete
schema, adapter and startup owner. Its WorldPersistence record holds only the position:

```json
{"version": 2, "position": [6.0, 0.0, -2.0]}
```

The coin is important data, so it is not in this record. When the player collects
it, the server calls `player.get_store("guide_first_3d_wallet").update(...)` at once
and shows the coin as saved only after that update is confirmed (`wallet.gd`,
`wallet_sync.gd` and `player.gd` in the example).

Earlier releases saved `{"version": 1, "coins": 1, "position": [...]}`. `decode` reads
that coin into `legacy_coins`, and while it is set `to_wire()` keeps writing version 1,
so neither entry nor a checkpoint drops it. On restore the server moves it to the
wallet with the same idempotent update; once that is confirmed it clears
`legacy_coins` and the next checkpoint writes version 2. A failed move is retried, and
the old record keeps the coin until then.

Read the adapter in this order:

| Callback | Question it answers in this example |
| --- | --- |
| `decode` | Is this a supported record (version 1 or 2) with a valid position on this map, and does it still hold a version 1 coin? |
| `enter` | Preserve existing data, or initialize a genuinely absent record |
| `restore` / `ready` | Has the server Character applied the loaded position and wallet coins? |
| `capture` / `snapshot` | What position should this checkpoint save? |
| `checkpoint` | Can that snapshot replace the current supported record? |

Use plain [Storage](storage.md) when you only need account values such as an
inventory. Add WorldPersistence when restoring the Character and coordinating
checkpoints/departure are part of the requirement. Do not wire two independent
writers to the same position/inventory record.

Managed public Worlds save in the selected World's player scope through Storage.
Preparation reads the record and stages the entry value in memory. If a new
player leaves before activation starts the first write, departure and `flush()`
skip the checkpoint for that untouched, missing record. This also applies
when the read confirms an empty record after a leave request or a disconnect
while loading the destination of a transfer. A failed read
or a deleted record cannot establish that the key never existed. The next
entry can create a missing record normally. Custom player saves still run
and require confirmation.

A departure while the first
activation write is pending retains that Visit's ownership and serializes the
departure checkpoint behind it. That checkpoint uses the activation's confirmed
value, including changes to the record since preparation. If the activation
outcome is unknown, confirmation uses the existing receipt before saving; it
supplies the baseline only when the Character has not yet restored/captured state.
It never replaces later captured movement. Runtime retirement and terminal Visits
still fence late transforms and activation results; unresolved or unreadable
activation receipts still block successful closure.
When recovering a map transfer, the SDK finishes any required saved-map promotion
before activating the player. Entry waits for both the saved checkpoint and its
completion marker; failed confirmation prevents readiness. Games keep the same
startup and restore callbacks, with no additional recovery wiring. Diagnostics
report `MAP_CHECKPOINT_PROMOTE_FAILED` for an unconfirmed promotion,
`MAP_CHECKPOINT_PROMOTE_RETIRED` when its SDK owner is unavailable, or
`WORLD_VISIT_RETIRED` when the preparing Visit loses ownership.

If an earlier cancelled transfer left pending map data, the SDK can confirm its
cleanup with the platform during ordinary entry. It discards that data only after
the current saved-map claim commits. An unavailable or older platform leaves the
pending data for a later entry without adding a new game callback or entry failure.

Position saves follow map
shards but remain separate from the SDK map checkpoint. A player's departure
confirms only that Visit's writes; it does not close other players' Storage.
The SDK's move from World KV to Storage starts fresh Worlds instead of importing old World KV saves. This is not a rule for your own data: records your game saved through Storage in an earlier release stay,
and your `decode` must still read them (see [Saved values outlive releases](#saved-values-outlive-releases)).
