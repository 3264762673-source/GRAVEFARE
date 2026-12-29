# Client and server resources

Use this when building a release or adapting an existing game's export presets.
The game owns `project.godot`, its scenes and `export_presets.cfg`; updating the
SDK does not rewrite those files. New World projects use the registered
`godot-session` reference bundled with their SDK version.

## Decide by purpose, not file extension

| Resource | Where it belongs |
| --- | --- |
| Fonts, UI themes, music, sound effects and purely decorative images | Client packs |
| Collision shapes, navigation data, map rules, authoritative scripts and game data | Server pack and any client that needs them |
| Shared player/map scenes with both gameplay and presentation dependencies | Keep until their client references are separated and tested |
| Translations used for server messages | Keep on the server; translations do not require fonts |

Do not exclude all scenes, textures, meshes or `assets/`. A heightmap can drive
collision; a TileSet can contain navigation. If the server genuinely consumes
an asset for gameplay, keep it in a shared directory. Never substitute an empty
resource or silently suppress a loading error to make an export pass.

## Separate references before excluding files

1. Put presentation-only assets under `assets/client/`; fonts under
   `assets/fonts/`; UI themes under `themes/`. Keep authoritative/shared resources
   outside those directories. Existing games can use their own explicit paths.
2. In the shared entry, return through the server startup path before creating
   client UI or loading presentation resources. Use `load()` inside the client
   branch. A `preload()` is evaluated when the script loads, even when written
   inside a branch the server will never run. Also inspect autoloads, scene
   external resources and transitive script references.
3. Keep the client theme and add its dedicated-server override in
   `project.godot`:

   ```ini
   [gui]
   theme/custom="res://themes/ui_theme.tres"
   theme/custom.dedicated_server=""
   ```

4. Keep `dedicated_server=true`, the `dedicated_server` custom feature,
   `export_filter="customized"`, and `customized_files={"res://": "strip"}` in
   `Server Pack`. In Godot, `dedicated_server=true` alone does not strip
   textures, meshes, or audio when `export_filter="all_resources"`; placeholder
   stripping runs only under `export_filter="customized"` with `"strip"` rules.
   Mark specific shared resources `"keep"` in `customized_files` only when the
   authoritative server genuinely reads raw texture or mesh data (for example,
   a heightmap or navigation mesh). Add only the reviewed client-only
   directories to `exclude_filter`, preserving existing filters. Remove client
   font license includes from the server preset; keep fonts and their licenses
   in both Web and native client presets. Do not alter client glyph coverage or
   audio.
5. Update `tools/server_resources.json` to list the same client-only directories.
   The template's build checker validates the exported PCK, including imported
   payloads mapped by `.import` sidecars, rather than trusting filter text.

## SDK documentation in Server Pack

The registered World template excludes an explicit list of reviewed first-party
SDK Markdown files from **Server Pack only**. The source SDK archive still ships
those guides for developers. Web/native presets are unchanged. The list does not
exclude `addons/`, the whole SDK `docs/` directory or all `*.md` files: runnable
examples, third-party notices, font provenance, licenses, package metadata and
runtime catalog/schema code remain available.

This matters when a build includes all addon files (for example, the Worker adds
`addons/**` to the Server preset's include filter). A plain local export that
already omits Markdown may show no documentation size saving. Measure the actual
PCK and compressed artifact; source file totals are not transfer or memory savings.

Existing games keep their own export presets. To adopt this change after an SDK
update, compare the matching installed `.templates/godot-session/export_presets.cfg`
with the game's preset and merge only the reviewed SDK file entries into the
Linux dedicated-server preset's `exclude_filter`. Keep the game's other includes,
exclusions and shared resources. Check custom code that reads SDK files through
`FileAccess`, `load()` or constructed paths before adopting an entry. A version
number alone does not establish that a modified SDK has the same contents. Leave
unknown revisions unchanged until reviewed; a new guide stays included until its
path is reviewed and added explicitly.

Compare before/after PCK inventories under the same effective export settings,
including any Worker include additions. Require the reviewed paths to be absent
and protected resources to remain. Then run the actual-PCK startup check and the
game's dynamic-map/gameplay checks. A passing startup check does not cover every
dynamic read. If a custom game needs a listed file, remove that exact exclusion
and rebuild; do not remove the file from the installed SDK or silence load errors.

### Console font

Server Pack separately excludes the exact
`addons/gamewave_sdk/console/fonts/RobotoMono.ttf` resource. The SDK console
checks the server role before building its UI or loading that font. Keep the
console scripts, font provenance and `OFL.txt`; Web/native clients and the SDK
source archive retain the font. Do not generalize this to other fonts or the
whole console directory.

Adopt this entry independently from the Markdown entries. Check that a custom
server does not load the font and that the matching console still guards its UI
before loading it. Verify both the source path/import sidecar and the payload
named by that sidecar under `.godot/imported/` are absent in the final server
PCK; a missing raw `.ttf` alone is not proof of removal. Check client font loading
and console UI separately. If this check fails, remove only the font exclusion
and rebuild, preserving the independently validated documentation exclusions.

## Validate and build

Cloud-built Server PCKs run with Linux Runtime Host dependencies and do not
require Mac local startup acceptance. Do not download a cloud Server PCK to
run the template's local checker or `session_smoke.py --server-pack`. Cloud
artifact validation belongs in the hosted Linux build/deployment environment;
build success still requires separate hosted entry, gameplay and persistence
acceptance. Use `gamewave dev` for local source debugging. Docker is not a
prerequisite for local development or these template checks. Follow CLI help
for cloud build and publication commands.

For local export diagnostics, use `gamewave build local` with explicit `--targets`
and follow the generated project's README and CLI help. Select `server` for a
local Server PCK, or `web,server,macos-arm64,windows-x86_64` for all four targets.
The pinned Worker toolchain exports and validates artifacts in a disposable
copy, then writes a new output directory after all selected targets pass.
It uses the installed SDK without upgrading it.

The standalone `tools/check_server_pack.py` gate rejects client-only files,
rejects large server packs (>= 50 MiB) dominated by undeclared client media
(textures, fonts, audio, or shaders >= 15 MiB or >= 25% of payload, while
exempting shared resources explicitly marked `"keep"` in the matching Linux
dedicated-server preset's `customized_files` and their imported payloads; pass
`--preset "Server Pack"` when a project defines multiple Linux dedicated-server
presets), boots the **actual PCK** in a temporary directory using local ENet,
requires a public `SessionServer.listening` signal, and stops the listener. Local explicit
Server exports do not require the hosted Linux WebRTC dependency. Godot errors,
missing dependencies, non-server features, remaining project themes, absent
readiness and timeouts fail the check. The gate does not parse scripts: a
`preload` of a client-only file is caught only if that script loads during
server startup.

Local desktop output lives under `native/<target>/game.pck` and supplies no
publishable `client.native` descriptor or runtime proof. A publishable Windows
client requires the verified cloud build: Worker and MPS own controlled Player 2,
bridge protocol 2, UDP, runtime proof and the canonical
`client/native/windows-x86_64/game.pck` artifact. Local checks do not establish
Windows runtime execution, availability of a Player runtime or hosted multiplayer
acceptance.

Historical projects may retain a game-owned `tools/build_release.py` and its
repeated `--native-target` options. Follow that project's matching README for
its output layout and dependencies; new templates do not ship that builder.

For an already imported project and its locally exported server pack, run:

```bash
gamewave build local --targets server --out local-build --godot /path/to/godot
python3 tools/check_server_pack.py local-build/server/server.pck --godot /path/to/godot
```

This is a local ENet startup check, not a hosted login or network acceptance
test. It does not exercise every dynamically loaded map or prove client visual
equivalence. Add game-specific checks for those paths, play through joins,
leaves/rejoins and an empty World, and check client fonts, audio and rendering.
Compare actual client/server PCK contents and sizes. A package-size reduction
does not by itself establish a particular startup-time saving.

The checker reports `SERVER_PACK_ENVIRONMENT_MISMATCH` before server startup
when the pack registers the fixed Linux Runtime Host WebRTC dependency and the
selected Godot runs on another OS or cannot find that dependency. This is an
unsupported checking environment, not proof of a defective cloud artifact or
a passed startup check. Keep the cloud PCK unchanged and use hosted validation;
do not rewrite its paths, suppress extension errors, install Docker for this
check, or substitute a locally re-exported pack. Locally exported packs keep
their existing dependency setup and strict error checks.

## Existing games and rollback

After upgrading the SDK, compare the installed `.templates/godot-session`
reference with the game's own entry, themes, export presets and build tools.
Copy the resource checker and its policy together when adopting it; merge the
entry and export changes rather than overwriting game rules. Custom local export
pipelines must call the check on their own outputs. A direct Godot export or CLI upload
does not run this gate. SDK updates alone do not slim already published games.

When a check fails, restore the necessary shared resource/reference or finish
separating its client dependency, then rebuild. Keep the prior release available
for rollback. Do not publish an unchecked or partially rebuilt release.
