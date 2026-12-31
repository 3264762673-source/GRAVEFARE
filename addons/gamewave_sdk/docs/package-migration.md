# Upgrade checklist and package migration

Use the checklist below when upgrading an existing game across SDK releases,
especially for contract changes that do not produce compile errors. Legacy
projects still using the pre-`0.11.0` split addon directories should also
follow the [single-package path migration](#single-package-path-migration-0110)
section below.

## Behavior changes & upgrade checklist

Entries are ordered newest first. Scan every version between your previous
`gamewave.lock.json` version and the target SDK before exporting client and
server together.

### World UDP recovery on the server

Rebuild the server to handle a disconnect during the initial recovery
handshake as an ordinary departure. Older recovery clients can still confirm
with their existing heartbeat or reliable traffic. Rebuild the client to
protect the first heartbeat against loss and enable existing
[rollback input repair](movement-sync-update.md) on an active native World route.

The server also reclaims unreachable Players after the
[five-minute recovery window](session.md#world-udp-recovery). Clients already
negotiating World UDP recovery keep the same protocol. Existing server packages
keep their previous behavior until replaced. The SDK runs the existing departure
and save hooks. No game timer, new setting or client API is needed.

### `1.5.30`

- **World UDP Resume replay cap & overflow diagnostics:** the per-peer reliable
  replay suffix cap is raised from 256 to **2048 frames** (still capped at
  **1 MiB** framed bytes). Overflow now logs a `WARN` `native_enet`
  `udp_backlog_overflow` event (`backlog_packets`, `retained_bytes`,
  `silence_ms`, `unreachable`) and, when the route is unreachable on the server,
  requests an eligible temporary re-entry seat before retiring the peer. Still
  keep high-frequency periodic state off raw `@rpc(..., "reliable")`; see
  [World UDP recovery](session.md#world-udp-recovery) and
  [Reliable delivery during World UDP route repair](delivery.md#reliable-delivery-during-world-udp-route-repair).
- **Failure-notice departure & `409 JOIN_ATTEMPT_IN_PROGRESS`:** the SDK
  connection notice now performs one best-effort bounded `world_leave` before
  reloading the main scene on **Re-enter game** or automatic foreground resume,
  and displays a manual re-entry notice on a confirmed server `409`
  `JOIN_ATTEMPT_IN_PROGRESS` refusal for fresh pinned-shard entry. Keep your
  existing `on_failed` cleanup; see
  [Handle connection and departure failures](session.md#handle-connection-and-departure-failures).
- **Host bridge compatibility:** unified host capability guards remain active
  while preserving compatibility with older native hosts; no game-side bridge
  code changes are required when upgrading.

### `1.5.29`

- **Removed deprecated client storage, leaderboard, and checkpoint APIs (breaking):**
  the legacy GameClientSession wrapper and GameRoomService.get_leaderboard
  method have been removed. Replace client-side storage access, ranking access,
  and checkpoints with `GameStorage.for_client()`,
  `GameLeaderboards.for_client()`, and `GameWave.reach_checkpoint()`; see
  [Storage](storage.md), [Leaderboards](leaderboards.md), and
  [Client-only games](client-only.md).
- **Shader warmup coordinator & Mali batching:** replace any private copied
  `shader_warmup.gd` with the SDK's `GameWaveShaderWarmup` and compare
  `client/session_root.gd` against
  `addons/gamewave_sdk/.templates/godot-session/client/session_root.gd`; see
  [Shader warmup](../assets/docs/shader-warmup.md).

### `1.5.27`

- **Client startup dependency boundary:** shared entry scenes, shared autoloads,
  and scripts parsed by clients must not statically attach server-only rule
  scripts or preload/type-annotate `SessionServer` or `GamePlayer`. Load
  `session_server.gd` and server rule nodes dynamically inside the
  dedicated-server branch and verify with `tools/check_client_dependencies.py`;
  see [Keep client startup independent of server implementations](session.md#keep-client-startup-independent-of-server-implementations).

### `1.5.25` (and `1.5.19`)

- **World UDP Resume & raw reliable RPC constraint:** resumable native World
  ENet routes (`1.5.19`; session-owned lifetime in `1.5.25`) survive short
  network changes and one-minute pauses, and `SessionTransport` pauses reliable
  delivery after 3 seconds of silence. Raw engine `@rpc(..., "reliable")` calls
  bypass that pause and fail closed when they fill the replay suffix (256 frames
  or 1 MiB before `1.5.30`; 2048 frames or 1 MiB from `1.5.30`), causing silent
  server removal and terminal renewal failure on explicit membership loss (for
  example HTTP `403` or `409` with `NOT_A_MEMBER` or `WORLD_VISIT_CLOSING`) when
  the client resumes. Move
  overwritable periodic state to `@rpc(..., "unreliable_ordered")` or
  `SessionTransport` (`WINDOW_ACK` / `UNRELIABLE`).
- **Update both endpoints together:** an older endpoint still applies its
  30-second UDP route expiry cutoff and 90-second hard reliable receipt limit
  (the 30-second active-service receipt budget remains in force on both), and
  lacks 3-second route silence backpressure and protected heartbeat replies;
  see [World UDP recovery](session.md#world-udp-recovery).

### `1.5.23` (and `1.5.15`)

- **Platform host owns language switching:** remove any in-game language
  switcher or Settings language dropdown, stop calling `i18n.set_language()` or
  reading `OS.get_locale()`, and refresh labels in place on
  `i18n.language_changed`.
- **18 platform locales with `zh-hant`:** migrate Traditional Chinese entries to
  `zh-hant` (keep `zh` for Simplified Chinese) and align
  `res://localization/messages.json` with `manifest.json`'s
  `game.supported_languages`; see [Local translations](i18n.md).

### `1.5.21`

- **Prevent stacked failure dialogs with `has_failure_notice()`:** check
  `if session.has_failure_notice(): return` in `on_failed` before showing a
  game-owned error popup so it does not stack over SDK connection, update, or
  inactivity notices. Pass `connection_notice_theme` to style SDK notices, or
  `"suppress_connection_notice": true` only when replacing SDK presentation,
  and bind `CLIENT_RELAUNCH_REQUIRED` exit buttons to `GameWave.request_exit()`;
  see [Style or replace connection notices](integration.md#style-or-replace-connection-notices).

### `1.2.14` and earlier (`1.1.0`)

- **Byte delivery enabled by default (`1.2.14`):** `delivery/enabled`,
  `delivery/adaptive_feedback`, and `delivery/webrtc_overload_protection`
  default to `true` (with Zstd compression and an 8-channel connection limit, 5
  reserved when Typed MoveSync is enabled). Rebuild client and server exports
  together; see [Configurable byte delivery](delivery.md).
- **Fixed 20-minute inactivity departure (`1.1.0`):** `project.godot` keys
  `session/inactivity_timeout_seconds` and `session/inactivity_warning_seconds`
  are ignored—remove them, keep game overlays below canvas layer 111, and do not
  auto-rejoin on `INACTIVITY_TIMEOUT`; see
  [Inactivity departure](session.md#inactivity-departure).

## Single-package path migration (0.11.0)

Version 0.11.0 changes **resource paths**, not the gameplay API. Install one
`gamewave_sdk` package in `addons/gamewave_sdk/`. Platform services, resource-pack
loading and Netfox are included even when a game uses only one of them. Opt into
capabilities in game code; do not separately install the internal modules.

| Previous resource directory | New directory |
| --- | --- |
| `addons/gamewave_sdk/` | Unchanged |
| `addons/platform_sdk/` | `addons/gamewave_sdk/platform/` |
| `addons/gamewave_assets/` | `addons/gamewave_sdk/assets/` |
| `addons/netfox/` | `addons/gamewave_sdk/third_party/netfox/` |
| `addons/netfox.internals/` | `addons/gamewave_sdk/third_party/netfox.internals/` |

Global classes, Autoload **names**, `platform_sdk/*` and `netfox/*` project-setting
keys stay unchanged. Autoload **script paths**, editor plugin paths, preloads,
scenes and resources must use the new directories. Do not load both copies.
The root `package.json` is the only package descriptor and release version.
Internal plugin versions are implementation/upstream metadata, not installable
packages. [Netfox provenance](../third_party/README.md) records upgrade ownership.

## New projects

Initialize a current template with `gamewave init`. Its SDK directory, Autoloads,
editor plugins and export scripts already agree. Keep `gamewave.lock.json` in
source control. Read [integration](integration.md) for the ordinary public API.
The SDK support baseline is Godot 4.7. Templates and hosted exports use the exact
4.7 patch version stated in the generated project's README. Projects on older
engines must upgrade Godot before installing this package or retain their pinned
SDK. This explicitly selected engine baseline does not change the legacy
`_move_*` API, wire defaults or gameplay lifecycle on supported engines.

## Existing projects

This is a one-time source change in each internal game's own Git branch. The CLI
continues to install/check packages; it does not rewrite game source or provide
migration/recovery commands.

1. Save and commit current work. Create a separate branch or worktree so the
   original game remains runnable. Check existing locks and preserve any customized
   SDK patches before replacing files; do not hide changes by editing hashes.
2. Prepare the unified package in a disposable project with the normal installer.
   In the game branch, replace the old owned addon directories with that package.
   Keep unrelated plugins. Replace only the corresponding SDK entries in
   `gamewave.lock.json` with the installer's verified entry; retain unrelated locks.
3. Update resource paths using the table above: scripts, `.tscn`/`.tres`, Autoload
   script paths, editor plugin configuration, export/build scripts and template
   metadata (`sdk.path` becomes `addons/gamewave_sdk`). Preserve setting keys and
   Autoload names. Inspect UID-only references and preserve or remap source `.uid`
   identities. Convert binary scenes/resources to text when their references
   cannot be audited. Reconcile customized SDK code explicitly.
4. Review the complete Git diff and run the checks below before merging. On
   failure, keep the original branch and fix or discard only the isolated trial;
   preserve any new gameplay work before reverting. Do not clean an active game's
   old directories before preparing and checking its replacement.

Ordinary `sdk update --force` cannot perform this source migration. New projects
start with the unified template and need none of these steps. Historical immutable
packages remain available for games that are not ready to migrate.

Reimport with the supported Godot engine, run `sdk check`, export client/server,
and verify two players, departure/rejoin and any enabled save restoration. Godot's
`.godot/` import cache is generated, not source; let the editor rebuild it. If a
resource UID cache still points at removed paths, close Godot and regenerate the
cache. Preserve source `.uid` files. Local checks do not establish hosted login or
production networking.

## Updates after migration

Update only `gamewave_sdk`. The code, guides and internal modules advance together.
Historical Platform/Netfox/assets releases remain downloadable for existing locks;
they are not an alternative installation route for new projects.


## Template references supplied with SDK updates

Packages that include templates install their catalog-listed references at
`addons/gamewave_sdk/.templates/<id>/`. The current catalog lists World
(`godot-session`, default) and single-player client-only (`godot-client-only`),
and the first listed template is the default. The hidden references belong to
the SDK lock and are not part of the running game. Read them when updating the
SDK: compare `.gitignore`, `project.godot`, `export_presets.cfg`, build/loading/font tools and
`AGENTS.md` with the corresponding files in your game. Preserve the game's
identity, gameplay, export customizations and project-specific instructions.
Copy only changes relevant to the game; do not edit the reference directory.

For an older World project, follow the installed template README's
"Preserve the offline WebRTC dependency" section. Migrate its installer,
`tools/webrtc-native.version` and the actual ZIP named by `ARCHIVE_FILE` together,
including the exact root `.gitignore` exception. Keep other temporary archives
ignored. Verify the ZIP is tracked and matches its SHA-256, then check offline
installation and the first Server Pack export in a fresh checkout without an
extracted WebRTC dependency. A cached installation can hide an omitted archive.

Updating the SDK refreshes these references and the matching usage guides. It
never applies template changes to game-root files automatically. After adapting
project files, import and export the game and test its enabled features. Older
SDK packages may not contain references. CLI help describes version selection;
new-game initialization keeps the template and SDK on one selected release.

## Optional typed simulation

Adopting EntitySync is an explicit game change, not an automatic SDK migration.
Existing `_move_*`, `entity_scenes`, `spawn_entity`/`despawn_entity` and entity
signal callers retain their contracts while the Player stays a legacy `_move_*`
integration. A session uses one model: once the Player scene has an EntitySync
binding, a non-empty `entity_scenes` makes MoveSync refuse to start
(`ERR_INVALID_PARAMETER`) and the session does not become ready. Migrate server
entities to EntitySync catalog scenes in the same change as the Player; see
[server entities](server-entities.md). Typed authority uses `spawn`/`despawn`
with scoped EntityRef operations. Both paths use the same GameSession
`entity_added(id,node,kind)` and `entity_removed(id,kind)` signatures.

Typed observation IDs are positive runtime-local lookup keys, including for
NPCs. Do not apply the legacy negative-ID `MoveSync.is_server_entity()` helper
to them: use kind `character` for a player body, other catalog kinds for server
bodies, and `EntitySync.reference` for full identity. Ordinary games need no
extra lifecycle subscriptions. See [typed simulation](simulation.md).
