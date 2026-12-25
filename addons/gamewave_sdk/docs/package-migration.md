# One SDK package (0.11.0)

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
