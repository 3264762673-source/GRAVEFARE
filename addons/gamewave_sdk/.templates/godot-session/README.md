# World game template

A gameplay-neutral World where players join and leave independently. The default
scene includes entry, admitted-player counts, recent notices, chat, settings and
an optional progress example. Replace the stationary placeholder Character with
your own 2D or 3D game; the scaffold supplies no map, camera, objective or rounds.

This README owns project preparation, running and export. For gameplay APIs, use
the version-matched [SDK guides](addons/gamewave_sdk/docs/README.md), starting with
[game integration](addons/gamewave_sdk/docs/integration.md). Read [AGENTS.md](AGENTS.md)
before changing the game.

## Prepare a project

Use Godot 4.7.2, Python 3.10+ and the GameWave CLI. Initialize a new directory:

```bash
gamewave init --template godot-session /absolute/path/new-world
cd /absolute/path/new-world
gamewave sdk check
```

For SDK development, initialize with
`gamewave init --local /absolute/path/godot-sdk /absolute/path/new-world`.
The project installs one `addons/gamewave_sdk/` package and its configured
autoloads. Platform, assets and Netfox are internal parts of that package.

The template bundles Noto Sans for English and Indonesian and Noto Sans SC for Simplified Chinese.
For other languages, complete [language and fonts](#language-and-fonts) before
import. Set `GODOT_BIN` to the Godot executable, then run:

```bash
export GODOT_BIN=/absolute/path/to/godot
"$GODOT_BIN" --headless --path . --editor --import --quit
```

On a fresh cache, Godot can report a font/theme error before importing the
bundled font. Let that import finish, repeat it and require clean diagnostics;
exit code zero alone does not establish successful loading. Exports use the
[private-copy import helper](#cold-imports-during-export) instead.

Native WebRTC testing needs Bash, unzip and shasum. Install its pinned dependency
from the archive bundled under `tools/third_party/webrtc-native/` before importing
the project; this step works offline and verifies SHA-256 before extraction:

```bash
bash tools/install_webrtc_native.sh
```

The release builder performs this step automatically. A missing or corrupt archive
stops preparation; restore the matching SDK template tools before retrying.
Local ENet testing below
does not require WebRTC. For hosted setup, bind the game and follow
[platform integration](addons/gamewave_sdk/docs/integration.md); for local saves,
follow [Storage setup](addons/gamewave_sdk/docs/storage.md#setup).

## Run locally

在 GameStudio 打开项目后可直接启动本地多人试玩。模板的 `.gamewave/studio-preview.json` 声明服务端和客户端的启动参数，GameStudio 自动分配端口和玩家身份。新增实例会加入已有房间，停止并重新创建实例后仍可再次加入。

`gamewave dev` and `gamewave play` supply the platform URL at startup. The template
does not preconfigure a local mock endpoint. For direct editor runs that use the
platform, explicitly set `platform_sdk/base_url` to the running local service.
The `--local-direct` transport commands below do not require a platform service.

From the prepared project, run these commands in separate terminals:

```bash
"$GODOT_BIN" --headless --path . -- --server --local-direct --port=7654
"$GODOT_BIN" --path . -- --local-direct --port=7654 --local-user-id=1001 --local-name=Alice
"$GODOT_BIN" --path . -- --local-direct --port=7654 --local-user-id=1002 --local-name=Bob
```

Both clients should reach Ready and show two admitted players. Leave and rejoin
one client: the other sees its notice and the count recovers. The placeholder
does not move. This is an explicit native, loopback debug fixture with simulated
identities; it is never a fallback for failed managed entry. Optional
`--port` defaults to 7654 on both ends, and clients connect to 127.0.0.1. Local
mode works only in debug builds. Optional
`--max-clients=128` sets development listener capacity, not a game start barrier
or evidence of hosted capacity. Debug user IDs contain 1 to 20 decimal digits,
without a leading zero.

To start an editable 3D game instead, run:

```bash
python3 addons/gamewave_sdk/tools/setup_first_3d.py --project .
```

This copies the example into `game/first_3d/`, selects its main scene, enables
Typed synchronization with rollback prediction and saves the original project
settings. It refuses to replace an existing starter. Use `--copy-only` to copy
the starter without changing project settings. Updating the SDK alone does not
switch an existing game to 3D. Follow the [First 3D game guide](addons/gamewave_sdk/docs/first-3d-game.md)
for controls, the Typed catalog and the opt-in save adapter.
The [Typed simulation guide](addons/gamewave_sdk/docs/simulation.md) describes
the API's experimental status and supported integration.

For a third-person lobby with A/D turning and W/S walking, configure the existing
SDK controls as shown in the [keyboard turning example](addons/gamewave_sdk/docs/character-controls.md#turn-with-ad-and-walk-with-ws).

For SDK camera scroll modes in stock Godot, fixed Web and embedded Native, use the
[controls guide](addons/gamewave_sdk/docs/character-controls.md#trackpad-pan-and-pinch).
Select `PlayerControlsConfig.ScrollMode.ORBIT` or `ZOOM` on the controller's
configuration; the SDK handles both standard Pan and Wheel events. Camera mode
changes do not rewrite runtime settings. New projects select standard Godot input with
`gamewave/input/profile="legacy"` and keep `scroll_as_pan=false` so other
game bindings retain ordinary Wheel events. Existing SDK configurations keep
their historical event-based camera behavior by default.

Use the optional [standalone 3D gesture lab](examples/gestures/README.md) to
inspect pan, magnify and wheel events, camera values and SDK camera mode changes
without logging in or starting a server. Run its scene explicitly; the default
2D session entry remains unchanged.

Use the optional [game-owned touch example](examples/touch_controls/README.md)
for an editable joystick, jump/run icons, look dragging and two custom actions
shared with keyboard/gamepad. It demonstrates multi-touch ownership, safe areas,
suspension, cancellation and session re-entry. Its setup is explicit; the default
entry remains the neutral session scaffold.

`PlayerControls.attach()` in that example and the [3D starter](addons/gamewave_sdk/docs/first-3d-game.md)
uses the current Player-owned input binding on compatible Web and Native players.
The `legacy` profile selects standard Godot input events. Stock editor play uses
the project input provider installed by GameWave CLI.

Open [the Host Bridge example scene](examples/host_bridge/Main.tscn) and run it
with **Run Current Scene** to try the game-facing bridge. The example discovers
versioned operations and events, reads launch context on request with
`call_host()` and listens for `host.session_renewed` with `subscribe()`. In the
CLI-prepared editor, reading context also simulates a renewal notification after
the host receives subscription interest. Older hosts show the unavailable
capabilities. See the [Host Bridge guide](addons/gamewave_sdk/docs/integration.md#host-capabilities)
for integration and lifecycle details.

## Files to adapt

| File | Game-owned responsibility |
| --- | --- |
| `scenes/Main.tscn` | Entry scene |
| `client/session_root.gd` | Client/server startup and gameplay event wiring |
| `client/session_hud.gd` | Status, notices, settings and chat presentation |
| `game/Player.tscn`, `game/player.gd` | Replaceable Character and deterministic movement callbacks |
| `game/player_progress.gd`, `game/progress_adapter.gd` | Typed save schema, transforms and Character capture/restore |
| `server/session_storage.gd` | Optional WorldPersistence configured with the game adapter; owns its save lifecycle automatically |
| `localization/messages.json`, `themes/ui_theme.tres` | Game text and shared UI appearance |
| `project.godot`, `manifest.json`, `export_presets.cfg` | Project, World definition and export configuration |
| `tests/`, `tools/` | Local checks, fonts and release build |

Keep `runtime_kind="world"`, set the game's identity and World definition in
`manifest.json`, and keep `world.initial_map_id` in `world.maps`. `match.mode`
does not select World hosting, and the SDK does not read it; keep the template's
value. The CLI validates this metadata before publication.
Keep scratch files and project copies under `tmp/`.

Use the installed guide for each change:

| Change | Guide or runnable example |
| --- | --- |
| Entry, verified Player, input, departure | [Session](addons/gamewave_sdk/docs/session.md) |
| New composed 3D Players and game-owned Typed models | [First 3D game](addons/gamewave_sdk/docs/first-3d-game.md), [Typed simulation](addons/gamewave_sdk/docs/simulation.md) |
| Default 2D scaffold and existing `_move_*` movement and inputs | [MoveSync](addons/gamewave_sdk/move_sync/README.md) |
| Assess network stalls, choose turn-stop smoothing and test distance visibility | [Choose movement protection and visibility](addons/gamewave_sdk/docs/simulation-api.md#choose-movement-protection-and-visibility) |
| EntitySync collision layers, masks and automatic prediction optimization | [Collision declarations](addons/gamewave_sdk/docs/simulation-collision.md#collision-declarations-and-automatic-prediction-optimization) |
| NPCs, monsters and moving drops | [Server entities](addons/gamewave_sdk/docs/server-entities.md) |
| Save schema and restore behavior | [World persistence](addons/gamewave_sdk/docs/world-persistence.md) |
| Currency, inventory and final custom personal saves | [Personal save lifecycle](addons/gamewave_sdk/docs/storage.md#personal-save-lifecycle), including the server-only example |
| Settings, game-specific controls, input blocking and account sync after entry | [Player preferences](addons/gamewave_sdk/preferences/README.md) |
| Chat presentation | [Runtime chat](addons/gamewave_sdk/docs/runtime-chat.md) |
| Optional groups and rounds | [Rooms demo](examples/rooms/README.md), [team matching](examples/team_match/README.md), [dedicated rooms](examples/dedicated_rooms/README.md) |

The default Player has no EntitySync or collision queries. After adopting a Typed
Player, declare its required collision layers and masks in the game-owned scene;
reimport, regenerate the catalog and rebuild both client and server. When valid
declarations prove that native queries exclude all dynamic entity layers, the SDK
automatically reduces preparation for other entities. Custom backends or incomplete
declarations retain the full path. Preserve every collision required by gameplay.
Compare the bundled
[static map query scene](addons/gamewave_sdk/docs/examples/simulation/Player.tscn)
and [dynamic historical query scene](addons/gamewave_sdk/docs/examples/simulation/HistoryShooter.tscn)
using the collision guide; no additional optimization setting is needed.

The progress example stores visits and 2D coordinates. Adapt its schema and
capture/restore together for your actual map; default coordinates do not describe
a multi-map game. Keep Storage failure visible and gameplay usable. The
[World persistence guide](addons/gamewave_sdk/docs/world-persistence.md) owns the
save lifecycle and confirmation contract.

The manifest also includes optional owner parameters:

| Parameter | Default / range | Application |
| --- | --- | --- |
| `session_title` | "Continuous multiplayer session" | HUD title |
| `notice_history_limit` | 5 / 1..20 | Recent notices; reducing it discards older visible notices |
| `checkpoint_interval_seconds` | 30 / 1..60 seconds | Periodic saves; departures still save immediately |

Remove the entire `game_config` declaration if no owner-tunable gameplay values
are needed. The platform widget provides the editor; the game adds no parameter
launcher or editing panel. Add keys only with application code and update
`contract_version` when changing the definition.
See [Game parameters](addons/gamewave_sdk/docs/game-config.md). Local direct mode
uses manifest defaults and does not establish owner authorization.

## Language and fonts

New game UI defaults to English (`en`), Simplified Chinese (`zh`) and Indonesian
(`id`). The example also includes French and Spanish. Preview with
`godot --path . -- --language=id`, substituting `en` or `zh` to compare. The
platform host owns runtime language selection and in-game language switching;
do not add an in-game language menu or Settings language option, and do not
call `i18n.set_language()`. Preparing fonts does not translate text or add a
language menu. Follow the installed [i18n guide](addons/gamewave_sdk/docs/i18n.md)
for language codes, catalog rules and late language changes.

Write English caller defaults and add translations to `localization/messages.json`.
An omitted translation uses its caller default and does not block publication.
The bundled fonts cover the three default languages. For additional languages or
a custom typeface, check glyph coverage and redistribution rights before choosing
a preparation path:

- **Local fonts:** copy font files and original licenses to `assets/fonts/local/`.
  Create `ui_font.tres` there with the required fallbacks and set
  `themes/ui_theme.tres`'s `default_font` to it. Use project-relative `res://` paths,
  not system paths or symlinks. Preserve export filters and include the licenses.
  Set `gamewave/ui_locale` in `project.godot`; update `.gamewave/fonts.json` with
  its existing schema version, requested/resolved/default/fallback locales, local
  provenance, actual font/license paths and SHA-256 values. Remove stale entries
  and unrelated remote metadata, and update Heading/RichTextLabel bold references.
- **Catalog fonts:** if local fonts are unsuitable or unverified, run
  `bash tools/prepare_fonts.sh --locales en zh id ja` to add Japanese to the default set.
  It needs Bash, curl, jq and `sha256sum` or `shasum`. The pinned
  [catalog](tools/font_catalog.json) records source commits, HTTPS URLs and hashes;
  the script verifies downloads from the OSS/CDN mirror and keeps OFL licenses.
  It generates `assets/fonts/generated/`, `.gamewave/fonts.json` and the project
  locale. Point the theme to `res://assets/fonts/generated/ui_font.tres`; the
  script does not restore that reference after a local-font setup. Keep generated
  files unchanged. Running it replaces a local font plan.

Download only missing fonts for selected languages. Keep theme, locale setting
and font plan consistent; font preparation does not override the host's language.
Standard controls inherit the theme; custom drawing uses
`get_theme_font("font", "Label")`. Do not use runtime system fonts or
`ThemeDB.fallback_font`. For Arabic, use RTL text and container-driven UI without
mirroring gameplay coordinates or controls.

Catalog regular 400 WOFF2 fonts are bundled with full character coverage. The
generated bold resource initially uses those fonts; `client/dynamic_bold_font.gd`
downloads and caches matching 700 files. A worker verifies and decodes both
downloads and cache hits. The main thread updates the existing resource only
when all requested fonts are ready and the loader is still active. Clients
without thread support skip the download and keep the bundled 400 fonts.
Keep bold downloads out of the pack. Failure leaves regular text usable. Use
`Heading` for bold Labels/custom drawing and the RichTextLabel `bold_font` for
`[b]`; custom drawing must redraw when the resource changes. Web font downloads
need HTTPS and CORS, and work offline only after a valid cache exists.

After import, verify all final translated text with system fallback disabled:

```bash
"$GODOT_BIN" --headless --path . --script res://tools/check_fonts.gd -- --text-file /absolute/path/ui-text.txt
"$GODOT_BIN" --headless --path . --script res://tests/localization_test.gd
for language in en zh id ar; do
  echo "Checking font layout for $language"
  result=$("$GODOT_BIN" --headless --path . --script res://tests/font_layout_test.gd -- --language="$language") || exit 1
  printf '%s\n' "$result" | grep -Fx 'FONT_LAYOUT_TEST failures=0' || exit 1
done
```

The Arabic case expects an unsupported-language warning and verifies the SDK's
English fallback. It then sets the Godot locale to Arabic for RTL layout checks
only. It does not verify Arabic translations or glyph coverage.

Also inspect the exported browser UI for glyphs, Arabic shaping and mixed text.
Preserve character coverage for dynamic nicknames, room names and chat; do not
subset fonts from fixed UI strings or remove required ICU word/line-breaking
data. Measure the final pack before further compression or splitting.

### Cold imports during export

Web, Server Pack and native export run in a temporary project without the source
project's `.godot` cache. Their shared `tools/godot_import.py` first temporarily
disables `[gui] theme/custom` and `theme/custom_font`, imports resources, restores
the exact project configuration, then imports again with the theme enabled.
The order is **font source → imported font cache → theme → export**. Existing
`.import` settings travel into the private copy; the original project is never
modified. Errors (including Godot errors with exit code zero) stop the build,
and import/export diagnostics are printed even on success. Cancellation stops
the importer and restores the private copy's settings before cleanup.

Repeating `prepare_fonts.sh` preserves `.import` files and their parameters for
fonts whose SHA-256 is unchanged. Changed or removed fonts lose their obsolete
records; unchanged fonts keep their cache references. This does not replace the
first import of a new project.

Existing custom exporters must copy `godot_import.py` together with the matching
`export_web.py`, `export_native.py` and `prepare_fonts.sh`
from their installed SDK's template reference, preserving game-specific changes.
Updating the SDK alone does not replace these game-root scripts. A raw Godot
command bypasses this import-order helper.

## Build and publish

The root `manifest.json` declares `is_free: true` and `supports_party: true`.
Review both values for your game before publishing; see the
[release declaration requirements](addons/gamewave_sdk/docs/integration.md#5-complete-the-hosted-connection).

Cloud Builder owns publishable release exports; follow `gamewave help build`
and `gamewave help publish` for the current workflow. Cloud-built Server PCKs
run with Linux Runtime Host dependencies. They do not require Mac local startup
acceptance: do not download them to run `tools/check_server_pack.py` or
`tests/session_smoke.py --server-pack`. Validate those artifacts in the hosted
Linux environment, including real entry and gameplay; build success alone is
not hosted acceptance. Local development uses `gamewave dev` and does not
require Docker or a downloaded Server PCK.

### Local builds

Use the GameWave CLI for new local builds:

```sh
gamewave build local --project . --targets web,server,macos-arm64 --godot "$GODOT_BIN" --out export/local
```

Use a CLI whose local help lists `--targets`, Python 3.11 or newer, Godot 4.7.2
and matching Web export templates. Select only the targets needed for the check;
`--targets server` exports and checks the local Server Pack. The new output
directory contains `web/index.pck` and the Web runtime, `server/server.pck`,
and `native/macos-arm64/game.pck` for the selection above. These are local
validation artifacts, without publication descriptors or runtime proof.
Publish source through the cloud workflow.

The CLI owns the disposable source copy, cold imports, target export and report
generation. The template keeps its standalone client/server startup, console,
platform and test-isolation validators; the CLI invokes them on the selected
final packs. A failed check does not create a successful output directory.
Source files and existing successful output directories remain unchanged.
Game-specific preprocessing belongs in the game repository and runs before
the CLI. No recipe runner, implicit bake or `gamewave_build` installation is
required. Existing CLI profile selections and default targets remain unchanged.

### Historical project exporters

The following section describes tools retained by previously initialized games.
New templates no longer ship `tools/build_release.py`. SDK updates preserve
existing game-root scripts; they do not convert old commands or change their
parameters, output layout or runtime generation. Keep the original script and
its matching dependencies until that game deliberately migrates to the CLI.

The local export tools below remain available for diagnostics and compatible
legacy workflows. Their checks apply to their locally exported packs, not to
cloud artifacts. A local re-export cannot substitute for checking the actual
cloud release.

The local release builder removes `tests/`, the optional `gamewave_test_tools` package
and the legacy SDK weak-network directory only from its disposable build copy,
before import. Production scripts must not preload, inherit from or name test
classes. The exported Web, native and server PCKs are inspected for test files,
compiled/remapped scripts, imported payloads and test entry/Autoload settings;
failure preserves the previous release. Existing isolated client/server startup
checks still run. These build checks do not establish hosted admission.

After upgrading the SDK, migrate the matching standalone
`check_test_isolation.py` and export exclusions from the installed template
reference. SDK replacement does not update game-root tools or presets. Custom local
exporters must run the same artifact check on each final PCK, together with the
existing client/server startup checks:

```bash
python3 tools/check_test_isolation.py export/server/server.pck --godot "$GODOT_BIN"
```

New World projects enable threads in the first Web preset in `export_presets.cfg`.
Keep `variant/thread_support=true` in source control for threaded local and
cloud builds. Updating the installed SDK in an existing game preserves the
game's own export presets; opt in there explicitly. For a host that cannot
provide cross-origin isolation, set the option to `false` and re-export.

Serve threaded Web builds over HTTPS (or localhost). The host page needs
`Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp`.
A cross-origin game iframe also needs COEP and delegated `cross-origin-isolated`
permission. Check `window.crossOriginIsolated` and the availability of
`SharedArrayBuffer` inside the game iframe. For a local export, run
`python3 tests/serve_web.py 8000 export/web` and open http://127.0.0.1:8000/.

Install Godot 4.7.2 Web export templates and use a CLI supporting `web prepare`.
Bind the source game with `gamewave games bind` and query
`gamewave games next-version GAME_ID` before selecting a new release version.
Use CLI help for current binding and publishing syntax.

Optional font optimization needs `tools/export-requirements.txt` in a Python
virtual environment. Without it, export warns and produces a larger package:

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r tools/export-requirements.txt
.venv/bin/python tools/build_release.py --godot "$GODOT_BIN" --cli /absolute/path/to/gamewave --version 0.1.1
```

Without the optional dependencies, run the same builder with `python3`.
It prepares a temporary project, exports Web, runs CLI `web prepare`, installs
native WebRTC from the bundled archive, exports `Server Pack` and macOS ARM64,
then checks the artifacts.
Before replacing a previous release, it scans the actual server PCK for
client-only resources and starts the PCK in isolation to catch missing imports
and bootstrap failures. It also starts the actual client entry from source and
from each exported Web/native PCK in fresh native Godot processes, rejecting
dedicated authority implementations and game scripts under `server/` during
initial startup. Pack checks have no game source/import-cache fallback. This
does not remove server files from downloads or prove browser timings or arbitrary
later gameplay paths. Keep the shared-entry boundary described in the installed
[Session guide](addons/gamewave_sdk/docs/session.md#keep-client-startup-independent-of-server-implementations).

To check an imported project without exporting, or check an existing client PCK:

```bash
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN" --pack release/client/index.pck
```

The checks do not press Join or begin gameplay. A missing receipt, script error,
server-only feature tag, leaked implementation or timeout rejects the build and
preserves the previous release. The output layout is:

```text
release/
  manifest.json
  client/index.html, index.js, index.wasm, index.pck
  client/gamewave-web-pack/
  client/native/macos-arm64/game.pck
  server/server.pck
```

All targets use the same installed SDK. A failed stage preserves the source and
previous output. The builder performs no SDK update, upload or promotion; the
macOS artifacts are `gamewave-player-1` PCKs. `--out` selects the output directory
and an omitted `--version` uses the source manifest. Do not rebuild a release
whose upload is being resumed.

The default local build remains Web, Linux Server Pack and macOS ARM64. To include
Windows export validation in the same local build, select both native targets explicitly:

```bash
python3 tools/build_release.py --godot "$GODOT_BIN" --native-target macos-arm64 --native-target windows-x86_64
```

Repeat `--native-target` for each requested native target. Windows requires
`native-windows-x86_64-v1` in the installed
`addons/gamewave_sdk/package.json` capability array and a matching `Windows Native`
preset with platform `Windows Desktop`. A package without that capability keeps
its existing support; no version number implies Windows support. The builder
never upgrades the SDK. After an intentional SDK update, migrate the matching
reference's presets and tools without overwriting game code. The additional pack
is `validation/windows-x86_64/game.pck`; Web and the Linux server remain part of
the release. Windows validation bytes are never added to `client.native` and
cannot authorize a publishable Windows runtime descriptor. Local builds reject
an existing Windows descriptor rather than inventing Player 1 or Player 2
runtime metadata or proof. Publishable Windows artifacts use the canonical
`client/native/windows-x86_64/game.pck` path and require a verified cloud build;
the cloud Worker and MPS own controlled Player 2, bridge protocol 2, UDP and
runtime proof. Do not publish the local validation artifact as a Windows client.
Every selected native PCK passes the same startup, console, platform
configuration and test-isolation gates. These local checks do not establish
Windows runtime execution or hosted multiplayer acceptance.

Keep the `Web`, `Server Pack`, `macOS Native` and `Windows Native` preset names.
The release builder
reads `base_url` from `gamewave build config`, using the selected environment and
`GAMEWAVE_SERVER`. It writes the resolved platform URL only into the private
build copy and verifies it in the Web, native and server PCKs. It never inherits
an editor's local mock address. `--base-url` overrides this resolution for custom
endpoints or an older CLI without `base_url`; without either source, export stops.
Loopback addresses require `GAMEWAVE_ENV=local`. Production requires its confirmed
platform URL; the builder never guesses one.
An omitted `--web-origin` preserves project policy. Use `--skip-web-prepare` only
for an explicitly verified custom Web shell; it does not skip Web export.

The provided `web/loading.html` displays download progress and startup status.
Godot's Web runtime suppresses the browser context menu on the game canvas, so
right-click and right-drag reach the game; add a page-level `contextmenu` blocker
only for HTML outside the canvas.

For individual targets, use `tools/export_web.py --godot "$GODOT_BIN" --out export/web`
or `tools/export_native.py --godot "$GODOT_BIN" --release-dir release`, invoked
with the same Python environment. Native export defaults to `--target macos-arm64`.
To add an Intel Player 1 package to the same release, run
`python3 tools/export_native.py --godot "$GODOT_BIN" --release-dir release --target macos-x86_64`.
It exports using the selected architecture in a temporary project and preserves
any existing ARM descriptor and package. Publish the complete updated release
with a CLI and service that accept both native targets. Existing ARM-only
releases remain ARM-only; this option does not add Intel support to the
experimental fixed Player 2 toolchain. For Windows export validation, use
`python3 tools/export_native.py --godot "$GODOT_BIN" --release-dir release --target windows-x86_64`.
It requires the installed SDK capability and matching Windows preset described
above, writes `validation/windows-x86_64/game.pck` and leaves the manifest and
existing macOS descriptors unchanged. It does not create a Windows publication
descriptor or runtime proof. Use the verified cloud build for Windows publishing.
Web export optimizes fonts in a temporary copy
without altering source fonts, licenses or plans; direct Godot export bypasses
this step. Project-local `export/` and `release/` receive `.gdignore` markers so
Godot does not reimport generated resources. Add `--debug` to the Web exporter
only for debug fixtures such as local direct entry.

Studio supplies `GODOT_BIN` and `ENGINE_EXPORT_TEMPLATES_DIR` as a matching
engine/template pair. The Web exporter reads `<directory>/web/web[_dlink][_nothreads]_<debug|release>.zip`
from that directory according to the Web preset and `--debug`, and sets the
custom template only in the temporary export copy. It does not require copying
templates into Godot's version-specific user directory (including `editor_host`
builds). An explicit `custom_template/debug` or `custom_template/release` for the
requested mode takes precedence. Without the environment variable, ordinary
Godot template discovery is unchanged. Missing bundled variants report the exact
searched path; other versions or variants are never substituted. The directory
must belong to the selected engine: filenames alone do not prove version
compatibility, and Godot import/export diagnostics remain fatal. Source presets
and the previous successful export are preserved when template resolution fails.

The release builder enables the [local SDK console](addons/gamewave_sdk/docs/console.md)
in public Web/native clients in ordinary mode for the current game's owner,
maintainer and editor, using permission from the existing configuration request.
It starts hidden after authorization and opens with backtick. For internal game-owned commands, add `--internal-test` to
`tools/build_release.py`. Never save `gamewave_console` or
`gamewave_internal_test` in source presets: builds reject that residue.
The builder verifies the effective feature in every selected final pack and keeps
the server disabled. Use `client/session_root.gd:gameplay_input_blocked()` for
both continuous and discrete custom controls; closing one UI must not unblock another.

Keep native WebRTC binaries out of published packs. The client presets exclude
the addon; `Server Pack` retains its `.gdextension` descriptor but excludes
`addons/webrtc_native/lib/*`, which Runtime Host supplies. For testing a locally
exported server, use `--path "$PWD" --main-pack "$PWD/release/server/server.pck"`
with the server arguments so it can load the locally installed dependency.
All presets also exclude `tools/*`, including the dependency archive.

### Client and server resources

Follow [Client and server resources](addons/gamewave_sdk/docs/server-resources.md).
The default Server Pack excludes `assets/client/`, `assets/fonts/` and `themes/`;
Web and native clients retain fonts, licenses, audio and presentation assets.
Put gameplay, collision, navigation and shared map resources outside those
directories. The shared entry loads HUD/font scripts only on clients, and the
dedicated server uses an empty project theme. Do not delete assets by extension.

Server Pack also excludes explicitly reviewed first-party SDK Markdown paths.
The installed SDK retains its guides; third-party notices, licenses and runnable
examples remain available. Existing games adopt entries deliberately from their
matching installed template; SDK replacement alone does not change export rules.
Follow [SDK documentation in Server Pack](addons/gamewave_sdk/docs/server-resources.md#sdk-documentation-in-server-pack)
for custom file reads, Worker includes, before/after measurements and rollback.
The separate exact SDK console font exclusion also removes its imported server
payload; clients keep the font. Review [Console font](addons/gamewave_sdk/docs/server-resources.md#console-font)
before adopting or reverting that entry independently.

If a game uses different directory names, update both `export_presets.cfg` and
`tools/server_resources.json`. Custom local exporters must explicitly run
`tools/check_server_pack.py` on their own outputs. The local PCK gate checks raw/imported content
and boots the server without game source; game-specific dynamic maps and full
playthroughs still need their own tests. After a local export, run multiplayer
checks against that locally exported server:

```bash
python3 tests/session_smoke.py --godot "$GODOT_BIN" --server-pack release/server/server.pck
"$GODOT_BIN" --headless --path . --script res://tests/client_resource_test.gd
```

The smoke uses source clients with an isolated exported server. The resource
test checks the client theme, bundled font and HUD; inspect browser graphics
and game-specific audio separately. A successful build is not hosted acceptance.

For cloud publication, follow `gamewave help build` and `gamewave help publish`;
these local exports are not a substitute for Builder outputs. Verify hosted
browser/native entry and persistence in invited testing before explicitly
promoting the cloud release. CLI help owns permissions, retries and promotion rules.

### Telemetry destination

Build tools set `platform_sdk/telemetry_base_url` only in the private build copy.
With a current CLI, `GAMEWAVE_ENV=test` (default) selects its test collector;
`local` and `prod` use an empty URL (MPS) when unconfigured. Priority is
`--telemetry-url`, `GAMEWAVE_TELEMETRY_BASE_URL`, then CLI environment defaults.
An explicit empty value selects MPS in any environment. Older CLIs without
`build config` also fall back to MPS with a warning, so missing monitoring
configuration does not block builds. Explicit URLs still undergo validation.
The source project and previous successful release remain unchanged on failure.

## Verify changes

Run from the imported standalone project:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/entry_contract_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/hud_layout_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/character_registry_test.gd
python3 tests/session_smoke.py --godot "$GODOT_BIN"
"$GODOT_BIN" --headless --path . --script res://tests/connection_notice_test.gd -- --local-direct
```

The registry check requires `CHARACTER_REGISTRY_PASS` and a clean engine log;
its ten-second watchdog exits nonzero if an assertion or runtime error stops the
test before completion. Automated runners must also bound the process and reject
a missing marker or script errors (including parse errors before the watchdog starts).

After entry or input changes, also run
`python3 tests/session_smoke.py --godot "$GODOT_BIN" --rendered-entry` on a
desktop or Xvfb display. This starts an ENet server and a drawing client.
It checks that reopening settings on the frame host input returns suppresses
`first_playable_frame` until the panel closes, then emits exactly one event.

After persistence, notice or owner-parameter changes, also run:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/storage_notices_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/game_config_test.gd
python3 tests/session_smoke.py --godot "$GODOT_BIN" --storage-fixture --config-fixture
```

After settings changes, run `python3 tests/preferences_smoke.py --godot "$GODOT_BIN"`.
It uses the real template, ENet and loopback HTTP Storage to check account sync,
fresh client caches, account isolation and reset; require `PREFERENCES_SMOKE_OK`.
It needs no platform login and does not establish hosted Storage acceptance.

A Godot `--script` run exits 0 even when the script fails to parse, so read the
result line each test prints (`ENTRY_CONTRACT_RESULT`, `HUD_LAYOUT_RESULT`,
`STORAGE_NOTICES_RESULT`, `SESSION_GAME_CONFIG_RESULT`) and require `failures=0`;
no line means the test did not run. The Python smoke raises (non-zero exit) when
a waited-for log line does not appear or a process reports an error.

The smoke covers first/late joins, five concurrent players, admitted counts,
notices, leave/reentry, disconnect and reuse of an empty server over real ENet.
Storage/config fixtures exercise real SDK HTTP/CAS and replication against
isolated loopback services, without login. The Storage fixture also counts every
write request per account and fails when one exceeds its entries, departures and
periodic checkpoints for the configured interval, which catches per-frame saves.
They do not establish deployed
Storage, browser WebRTC, Runtime Host drain, public TURN or hosted capacity.
Run the language checks above after text changes and inspect affected exports;
build success is not hosted gameplay acceptance.

## After an SDK update

Compare the installed `addons/gamewave_sdk/.templates/godot-session/` reference
with your `AGENTS.md`, `.gitignore`, project settings, export presets and tools. Apply relevant
changes while preserving game-specific work, then repeat affected checks.
SDK updates refresh the reference, not customized game-root files. Use guides
and references from the installed SDK version.

### Preserve the offline WebRTC dependency

When migrating an older project, synchronize `tools/install_webrtc_native.sh`,
`tools/webrtc-native.version` and the archive named by `ARCHIVE_FILE` from the
same installed template reference. Keep their versions and SHA-256 together;
use the actual ZIP, not a Git LFS pointer or an archive from another SDK version.
Merge the reference's exact archive exception into the game's root `.gitignore`,
after any matching ignore rules, while preserving game-specific exclusions.
For the reference that pins WebRTC 1.2.1-stable, the rules are:

```gitignore
*.zip
!/tools/third_party/webrtc-native/godot-extension-webrtc_native-1.2.1-stable.zip
```

Keep other temporary archives and the extracted `/addons/webrtc_native/`
directory ignored. Do not replace `*.zip` with a blanket ZIP allowance. If a
parent directory is ignored by game-specific rules, reconcile that rule too:
Git cannot include a file inside an excluded directory.

After merging the rules, run from the game root in Bash:

```bash
source tools/webrtc-native.version
git add .gitignore tools/install_webrtc_native.sh tools/webrtc-native.version "$ARCHIVE_FILE"
git ls-files --error-unmatch -- "$ARCHIVE_FILE"
printf '%s  %s\n' "$ARCHIVE_SHA256" "$ARCHIVE_FILE" | shasum -a 256 -c -
```

Commit these files together. Verify a fresh checkout with no extracted WebRTC
dependency: run `bash tools/install_webrtc_native.sh` offline, then the local
release builder described above and require a successful first Server Pack
export. An existing matching `.archive-sha256` installation can hide a missing
ZIP, so a successful build in the old working directory is insufficient.
The missing/corrupt archive checks must still fail; do not bypass them with a
network download. Current CLI cloud source packaging does not use `.gitignore`;
these rules prevent losing the dependency during Git submission and checkout.

Report concrete SDK, CLI, template and documentation problems using
`gamewave help feedback`, following [AGENTS.md](AGENTS.md), even when a workaround
succeeds. Keep confirmed receipt IDs and omit credentials and full transcripts.

## Optional object interactions

For nearby chests, resources, doors or NPC actions, use the installed
[interaction guide](addons/gamewave_sdk/docs/interactions.md) and its shared pickup
example. The neutral template keeps interactions disabled; games enable it on
both endpoints and supply rules, presentation and InputMap actions.

SDK updates must preserve the existing input profile, InputMap and default
`PlayerControlsConfig.ScrollMode.EVENTS` behavior. Explicit SDK ORBIT/ZOOM modes
are game-owned choices and also work in stock Godot. Do not copy new-project
runtime defaults into an existing game as part of an SDK update.


For optional custom byte traffic, use `GameSession.transport` or
`SessionServer.transport` and register a named channel with a `DeliveryPolicy`.
Connect only that channel's `received(peer, bytes)` signal and unbind it when
replacing the receiver. SDK owns fragmentation, window ACK and retransmission;
the game keeps schema validation and admission. Existing delivery opt-in and
project defaults are unchanged. See the installed SDK delivery guide.
