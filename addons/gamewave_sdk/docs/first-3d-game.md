# First 3D game: connect, move, save and return

This is a **runnable documentation example**, not a new CLI template. It supplies
a floor, two visible Heimdall characters, cross-platform controls and Leave/Join buttons.
The gold marker grants one sample coin per player. Optional persistence saves
that coin to a Player Store when it is collected and restores it with the player's
3D position. Players collide with the floor but not one another, so the shared origin is safe.
It is deliberately not a finished game.

Start in a project initialized with the existing `godot-session` template and
this SDK version. Follow that template's README for Godot, import and local run
commands. No backend, login or downloaded model is required for the movement
example. It uses the template's autoloads and the rollback project setting written
by the setup tool. Exported clients read that configuration without changing
project settings at runtime.

## Create an editable 3D starting point

From a freshly initialized `godot-session` project, close the editor or save all
project settings, then run:

```bash
python3 addons/gamewave_sdk/tools/setup_first_3d.py --project .
```

This copies the example into `game/first_3d/`, selects its Main scene and sets
typed rollback prediction and enables its catalog plugin. It preserves autoloads, platform binding and unrelated settings;
the original `project.godot` is saved at `.gamewave/first-3d-project.godot.bak`.
Existing starter files or a previous backup cause a refusal without replacement.
For an existing game, use `--copy-only` to inspect the copied scenes before
choosing a different startup owner. Set the following in `project.godot` before
importing and exporting both client and server builds:

```ini
[platform_sdk]
move_sync/mode="rollback"
```

The ordinary setup command already writes this setting. The tool rejects assigned
Match projects.

Open `game/first_3d/Main.tscn` in the editor: the floor, light, environment, marker
and camera-test wall are editable scene nodes. `Player.tscn` and the matching 3D
progress schema/adapter are copied together. Persistence stays opt-in; no 2D save
record is converted or overwritten. Installed SDK files remain unchanged.

After import, run these in separate terminals (replace `godot` with your binary):

```bash
godot --path . --headless -- --server --local-direct --port=7654
godot --path . -- --local-direct --port=7654 --local-user-id=1001
godot --path . -- --local-direct --port=7654 --local-user-id=1002
```

For the save walkthrough below, add `--save-progress` to all three commands after
configuring Storage. Each process should use a separate custom `user://` directory
when running diagnostic/concurrency tests. Return to the old main scene by restoring
the changed startup/mode/plugin settings from the backup; do not overwrite later editor work.

## Run the example

Complete the template's import step before launching. Inspect its diagnostics,
not only its exit code: on a fresh cache Godot can report a font/theme load error
before importing the bundled font. After that import finishes, import again and
require clean output. Stop on persistent errors rather than treating exit code
zero as successful resource loading.

Use the editable setup above, which copies the game model and enables catalog
generation. Import in the editor, or run the SDK's headless catalog hook before
starting both endpoints:

```bash
godot --headless --path . --script res://addons/gamewave_sdk/simulation/editor/generate_catalog.gd
```

Use the three local launch commands above. WebRTC and managed hosting remain
separate acceptance checks. Do not run a hand-written scene that inherits a removed
Character class or mix typed Controls with legacy dictionary input.

Expected result:

1. The server logs `FIRST_3D_SERVER_READY`.
2. Both clients show Ready and `Players: 2` on the green floor.
3. WASD/arrows move, Shift runs, Space jumps, right-drag orbits, and wheel zooms.
   A controller uses the left stick, left-stick click, A and the right stick.
   On a touchscreen the SDK overlay adds a move pad, a look area and Jump/Run
   buttons; see [Cross-platform Character controls](character-controls.md).
   Each client sees the other moving. The third-person camera retracts before walls
   on physics layer 1. Walk near the
   camera-test wall and rotate behind it; zoom preference returns when the path clears.
4. Walk to the gold marker. The committed model sets that player’s coin count to one. The marker stays visible for other players; it is a shared landmark,
   not a synchronized pickup-removal example.
5. Leave, then Join. The session is reacquired and controls attach to the new
   Character. Without saving enabled, position and coin reset.

For optional swords, automatic appearance changes and a wider camera, add
`--equipment-demo` on the server and both clients; follow
[Character equipment](character-equipment.md). Without that flag, this example
keeps its fixed Heimdall appearance and cross-platform controls. The equipment
demo uses the keyboard camera preset in [wide_camera.gd](examples/first_3d/wide_camera.gd).

## Read or adapt these files

All paths below are relative to `addons/gamewave_sdk/docs/examples/first_3d/`.
Open the source directly; these are the files exercised by the example check.

| File | Runs where | Game-owned responsibility |
| --- | --- | --- |
| [Main.tscn](examples/first_3d/Main.tscn) | Both | One entry scene |
| [main.gd](examples/first_3d/main.gd) | Both, with explicit branches | Build map, start session/server, show status, leave and join |
| [Player.tscn](examples/first_3d/Player.tscn) | Both | Game-owned Node3D + EntitySync + optional Player3D |
| [player.gd](examples/first_3d/player.gd) | Both | Compose the lifecycle, restore progress through a server command, save a collected coin |
| [player_model.gd](examples/first_3d/player_model.gd) | Server and owner replay | Typed movement, collected and saved coins, restore and confirmation commands |
| [progress.gd](examples/first_3d/progress.gd) | Server | Versioned position schema (reads version 1 too), validate coordinates |
| [wallet.gd](examples/first_3d/wallet.gd) | Server | Coin record in a Player Store and its pure update transform |
| [wallet_sync.gd](examples/first_3d/wallet_sync.gd) | Server | Wallet reads, saves, version 1 coin move and retries, with their state table |
| [progress_adapter.gd](examples/first_3d/progress_adapter.gd) | Server | Capture/restore and pure save transforms |

Run installed files unchanged. For your own game, use the setup command above to
copy the complete example and select its Main scene. Keep installed SDK files intact so SDK updates
and integrity checks remain usable. Do not start this entry beside the template's
existing entry: choose one startup owner. With your own player scene, configure
rollback mode on both builds and adapt the map, schema and rules together.

## Follow the connection and appearance

```mermaid
sequenceDiagram
    participant C as Client game (main.gd)
    participant S as SDK session and server
    participant G as Game model (player_model.gd)
    C->>S: GameSession.start(player_scene)
    Note over S: Server already called SessionServer.start
    S->>G: Instantiate Player and bind optional lifecycle
    G->>S: Fixed Heimdall appearance from CharacterDefinition
    S-->>C: Character state and reliable appearance baseline
    S-->>C: on_ready
    C->>S: PlayerControls submits typed Controls
    S->>G: simulate(State, Controls, Step)
    S-->>C: Synchronized movement
```

The sample uses FIXED appearance: no Profile fetch. When selecting USER_PROFILE,
the server-side Player3D reads through its verified GamePlayer; clients receive
the appearance description over the game connection and load the visual. Clients
do not receive the server's profile credentials. See [Character](character.md)
for trusted asset hosts and appearance-load failures.

## Add saving explicitly

Complete [Storage setup](storage.md#setup) using a development game/backend first.
Then add `--save-progress` to the example's **server and both clients**. Reuse each
client's stable identity on rejoin. Do not turn the option on for only one side.

`main.gd` creates a WorldPersistence node named `Progress` on both endpoints and
installs its game adapter only on the server before passing it as `world_state`
to SessionServer. Its shared entry and Player retain the
[client startup boundary](session.md#keep-client-startup-independent-of-server-implementations):
the concrete authority is resolved only on the server, without removing any save
or gameplay behavior. It uses the Store
`guide_first_3d_v1` for the position only, separate from the neutral template's 2D
save schema. A restart or another process does not create a new save. A local run
keys the record by account; in a managed World on the platform the record belongs to
that World and account.

The coin is important data, so it is not in that record (see
[What to save here](world-persistence.md#what-to-save-here)). When the server sees
that a player collected it, `player.gd` calls
`player.get_store("guide_first_3d_wallet").update(Wallet.collect)` right away.
Every wallet read and save goes through `wallet_sync.gd`, whose header lists each
trigger, result and next step; `player.gd` only resolves the Store and publishes
confirmed counts. The
transform records the one sample coin and never awards a second one, so a retry or a
conflict cannot duplicate it. A result that is `ok` sends `CoinSaved`, which sets the
replicated `saved_coins` the HUD shows: either the update stored the coin, or it was
`cancelled` because the wallet already held it and the returned record is that stored
value. A failed result wrote nothing. An `OUTCOME_UNKNOWN` result may have committed:
the HUD keeps the last confirmed count, and after the current retry wait the next
update first confirms the earlier write through the SDK, then reports the stored coin. If the wallet
cannot be read on entry, the HUD shows `Coins: ?` instead of a confirmed 0 and the
server reads it again. After each failed read or save, including the first read on
entry, the retry waits 5, 10, 20, 40 and then 60 seconds, so a long
Storage outage does not cost a request from every player every few seconds; a
success starts again at 5 seconds. A version 1 save that still holds the coin
moves it to the wallet first ([World persistence](world-persistence.md#concrete-3d-example-a-position-here-the-coin-in-a-player-store)).
The wallet is account-wide, so the coin follows the player into other Worlds.

Walk to the gold marker and wait for `Coins: 1`, then Leave and Join. The coin and
position should restore. Repeat after a **graceful** server shutdown/restart;
force-killing keeps the coin but can lose the position since the last checkpoint.
The HUD reports the position save status and the confirmed coin count, not a
per-frame pickup animation. A pending or failed status is not a save receipt.

```mermaid
sequenceDiagram
    participant C as Client
    participant P as SDK WorldPersistence (server)
    participant A as Game adapter (server)
    participant D as Backend Storage
    C->>P: Enter with verified identity
    P->>D: Read/update player record
    D-->>P: Record or explicit failure
    P->>A: decode, then restore Character
    Note over A: Apply position at authoritative movement tick
    P->>A: capture and snapshot at checkpoint/departure
    A-->>P: Validated JSON values
    P->>D: Serialized write and result confirmation
    P-->>C: progress_changed(status)
```

The HUD takes the save status from `progress_changed` and the coin count from the
Character's replicated `saved_coins`. See [World persistence](world-persistence.md)
for the progress channel and adapter contract.

The adapter does not look up accounts, open connections or implement retries.
Its `enter`/`checkpoint` transforms are synchronous, repeatable and side-effect
free. Unsupported schemas return null; read failures never become empty saves.
In optional local Storage failure, play may continue without persistence; keep
that status visible. Hosted entry/save failures can instead prevent admission or
successful departure. See [World persistence](world-persistence.md) and
[Results and failures](results.md).

The example's single coin cannot exceed one. A real inventory needs its own
schema, reward rules and conflict policy; this example does not claim to merge
independent simultaneous play sessions safely.
