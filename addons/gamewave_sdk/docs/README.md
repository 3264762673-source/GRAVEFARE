# Installed SDK capability guides

Start with [Connect your game to GameWave](integration.md), then read only the
capabilities your game needs. These guides ship with the installed SDK; internal
protocols and implementation documents are not required game integration steps.

## Online reference

Each published SDK version also has an online reference for the same version:
an API page for every public class (signatures there are authoritative), pages
for result codes and `[component]` log messages, and an index for coding agents.
Take `<version>` from `addons/gamewave_sdk/package.json`, or from the
`gamewave_sdk SDK_OK <version>` line of `gamewave sdk check`, which also verifies
that the installed files are unmodified, and start at
`https://static-s3.neon-arcade.ai/godot-pck-prod/gamewave-sdk/docs/<version>/llms.txt`.
Consult it when you hit an SDK error, before you use an SDK API you do not know,
and after a first fix attempt has failed. Its guides are these installed guides.
A 404 means that version has no published reference (versions before 0.15.5, or a
local SDK build with an unpublished version); use the installed guides instead of
trying another version.

## Start and verify

| Need | Guide |
| --- | --- |
| Connect a new or existing game to the platform | [Integration guide](integration.md) |
| Browse products, purchase and recover persistent fulfillment | [Commerce](commerce.md) |
| Keep presentation assets in clients and verify server exports | [Client and server resources](server-resources.md) |
| Debug local gameplay with remote platform APIs | [Local development](local-development.md) |
| Run game-owned multiplayer cases with loss, jitter and reordering | [Multiplayer testing](multiplayer-testing.md) |
| Run a complete small 3D example | [First 3D game](first-3d-game.md) |
| Diagnose setup, readiness and save failures | [Results and failures](results.md) |
| Understand approved native ENet runtime compatibility | [Native ENet backends](external-enet.md) |

## If you see ...

Symptoms without an error code, with the section that explains the cause:

- **Quick taps (jump, dash) are sometimes lost:** a one-shot press is sampled as a bool once per
  network tick. Use a counter input and a cursor: [one-shot inputs](../move_sync/README.md#movement-data-and-one-shot-inputs).
- **The camera follows another player:** the id passed to `player_added` is a peer ID, not an account ID,
  and the local Character is the one whose id equals `multiplayer.get_unique_id()`:
  [find the local Character](session.md#find-the-local-character-on-the-client).
- **Saved progress is gone after a release:** a new release reads what the old one saved, so the game must
  decode every earlier schema version and migrate it: [saved values outlive releases](world-persistence.md#saved-values-outlive-releases).
- **Characters freeze and then jump:** correlate server execution metrics with client and network
  evidence before assigning a cause. If the server shows sustained over-budget ticks or a growing
  backlog, measure and bound its work: [keep server ticks within budget](server-work.md).
- **Server CPU is high or each server hosts few players:** time the game's own server callbacks
  and remove work repeated for every player, map or frame before spreading it:
  [remove repeated work](server-work.md#remove-repeated-work).
- **Remote players stutter or spin the wrong way:** only `_move_state()` is interpolated, and a body that
  turns past half a circle needs `quaternion`, not `rotation`:
  [where a Character's values go](../move_sync/README.md#where-a-characters-values-go-and-what-_move_tick-may-do).
- **Mobile client disconnects immediately after returning from background within 1 minute, server silently removes the peer, or UDP renewal fails on membership loss (for example HTTP `403` / `409` `NOT_A_MEMBER` or `WORLD_VISIT_CLOSING`):**
  high-frequency raw `@rpc(..., "reliable")` calls sent while the client is suspended can fill the
  World UDP Resume reliable replay suffix (failing closed on the server and closing the Visit before
  renewal). On SDK `1.5.30+`, check server logs for the `WARN` `native_enet` `udp_backlog_overflow`
  event (`backlog_packets`, `retained_bytes`, `silence_ms`, `unreachable`):
  [World UDP recovery](session.md#world-udp-recovery) and
  [Reliable delivery during World UDP route repair](delivery.md#reliable-delivery-during-world-udp-route-repair).

## Gameplay

| Need | Guide |
| --- | --- |
| Enter a game, run its server and identify players | [Session and Player](session.md) |
| Chests, gathering, doors and other primary actions | [Interactions](interactions.md) |
| NPCs, monsters, bots and moving drops | [Server entities](server-entities.md) |
| Many NPCs, pathfinding, scans and settlement on the server | [Server work budget](server-work.md) |
| Player body, controls, camera and equipment | [Character](character.md), [equipment](character-equipment.md) |
| New composed 3D Players and game-owned Typed models | [Typed simulation](simulation.md), [Character composition](character.md) |
| Keep full delivery and test reduced rates on slower phones | [Mobile update modes](simulation.md#mobile-update-modes) |
| Default 2D scaffold and existing `_move_*` movement and inputs | [MoveSync](../move_sync/README.md) |
| Assess network stalls, local pullback and distance visibility | [Choose movement protection and visibility](simulation-api.md#choose-movement-protection-and-visibility) |
| EntitySync collision layers, masks and automatic prediction optimization | [Collision declarations](simulation-collision.md#collision-declarations-and-automatic-prediction-optimization) |
| Maps, portals and per-World progress | [Map shards](map-shards.md) |
| In-server maps, area of interest and admitted members | [Session reference](../session/README.md) |

New composed 3D Players use Typed synchronization with rollback prediction; the
neutral 2D World template retains its minimal MoveSync calls. The Typed API remains
experimental and requires explicit setup. Choose an entry point using the
[Character composition guide](character.md#choose-synchronization). SDK upgrades
do not automatically migrate existing game scenes, models or synchronization modes.

## Groups and player UI

| Need | Guide |
| --- | --- |
| Platform room browser and World creation | [GameRoomService](game-rooms.md) |
| Local groups, matchmaking and rounds | [Rooms and matchmaking](rooms-matchmaking.md) |
| Server, Room and Run text messages | [Runtime chat](runtime-chat.md) |
| Settings, chat and waiting panels with shared styling | [SDK widgets](integration.md#optional-sdk-widgets) |
| Audio and input preferences | [Player preferences](../preferences/README.md) |
| Game UI languages, parameters and plural forms | [Local translations](i18n.md) |

## Data and operations

| Need | Guide |
| --- | --- |
| Single-player Web saves and shared integer leaderboards | [Client-only games](client-only.md) |
| Persistent player and shared data, including setup | [Storage](storage.md) |
| World checkpoints and restoration | [World persistence](world-persistence.md) |
| Keep Worlds on the current game release | [Automatic World release updates](world-release-updates.md) |
| Persistent rankings | [Leaderboards](leaderboards.md) |
| Owner-adjustable gameplay values | [Game Config](game-config.md) |
| Server-emitted owner analytics | [Custom metrics](custom-metrics.md) |
| Capture funnel steps, currency changes and rejected actions | [Client observations](custom-metrics.md#record-a-client-observation) or [server business events](custom-metrics.md#record-an-individual-business-event) |
| Correlate client, server and custom World stream lag | [Lag diagnostics](lag-diagnostics.md) |
| Control diagnostic verbosity and read runtime logs | [Log levels](logging.md) |
| Inspect local logs and current client diagnostics | [Client console](console.md) |
| Set `GameWave.PlayState` for `first_playable_frame` and measure effective playtime and client running time, including single-player | [Play state and client running time](playtime.md) |
| Prepare a waiting scene for host preview | [Optional host preview](playtime.md#optional-host-preview) |
| Bound client objects, effects, caches and presentation work | [Client work and object budgets](client-work.md) |

## Optional and advanced paths

| Need | Guide |
| --- | --- |
| Existing platform-assigned Match integration | [Assigned Match](match.md) |
| Exact teams or private runtimes per round | [Advanced matchmaking](matchmaking-advanced.md), [dedicated rooms](dedicated-rooms.md) |
| Typed simulation contracts, custom queries and authoritative hit history | [Simulation limits](simulation-advanced.md), [collision queries](simulation-collision.md), [hit history](simulation-hit-history.md) |
| Download content on demand | [Resource packs](../assets/docs/resource-packs.md) |
| Prepare visual chunks across frames | [Content preparation](../assets/docs/startup.md) |
| Warm up 3D shaders and coordinate session entry | [Shader warmup](../assets/docs/shader-warmup.md) |
| Upgrade an existing game across SDK releases or from old separate packages | [Upgrade checklist and package migration](package-migration.md) |
| Choose the upgrade path: removed Character API or independent legacy MoveSync | [Movement synchronization update](movement-sync-update.md) |

## Versions and ownership

`addons/gamewave_sdk/package.json` identifies the package version;
`gamewave.lock.json` records the project's installation. Use compatible client
and server SDKs and read their installed guides. Updates and downgrades replace
the guides too; older packages may have none. Do not edit installed docs or copy
newer guides over an older SDK. Use `gamewave sdk --help` for version selection
and integrity checks.

Template setup and run commands live in the generated project's README. Backend
and host prerequisites still apply: having a guide locally does not mean the
chosen hosted environment supports that capability.

For opt-in personal save handoff between incompatible releases, see
[player save upgrades](player-save-upgrades.md). Storage namespace isolation and
reward settlement are separate from a whole-World release update.

Optional host-owned [World entry observations](entry-observation.md) preserve
existing GameSession calls and remain off without current-host context.

Custom snapshot delivery: [Unreliable and window-ACK streams](delivery.md).

- [Performance work attribution](performance.md): bounded work histograms and optional same-tick slow-work records.

Advanced deployment: [optional native server SCTP policy](webrtc-server-policy.md).
