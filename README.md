# GRAVEFARE | Last Train

Escort the last train through five chapters of a flooded industrial city. Fight through
the Belfry, shut the Foundry valves, escort the mail car, ride the Registry lift
and reach the departure platform at First Light.

## Play 0.1.7

Open **Releases → v0.1.7** for the Web client, Apple Silicon app and a 17-second
gameplay clip. The offline preview uses English voices with optional Chinese
subtitles. Its access prompts simulate the purchase flow without charging anyone.

* **Mac** — Extract the Mac ZIP and open Gravefare.app. This is a locally signed,
  unnotarized debug build for Apple Silicon.
* **Web** — Extract the Web ZIP, then run `python3 web_launcher.py --port 8128`
  inside the extracted folder. For phone hosting follow the included Web README.
* **Controls** — Push the left stick fully to run, drag on the right to aim and
  tap Dash to break contact. Only the sniper can zoom. Empty magazines reload
  automatically. Use the Fire button to execute a nearby staggered target.

See [Quick Start](docs/Quick-Start.txt) and [verification results](docs/Verification.txt).
Version 0.1.7 adds staggered patrols across all five chapters, steadier moving fire,
a directional dash and finer one-pixel corrections on phones.

## Developer setup

This checkout uses GameWave SDK 1.5.41. Check the
[upgrade verification](docs/execution/validation.md#gamewave-sdk-1541) before
publishing. The [1.5.39 streaming guide](docs/streaming-1539.md) documents
the earlier 89-pack layout. Direct exports of the editable project keep the
full offline asset set.

This source snapshot keeps the GameWave checkpoint integration. The offline
preview uses a separate build configuration. Use the bundled SDK and Godot 4.7.2.
Before the first editor import, run `bash tools/install_webrtc_native.sh`.
Use `GREYLINE_EDITION=seven` for the five-chapter QA and packaging tools.
The [1.5.30 entry and regression guide](docs/entry-1530.md) covers the
campaign, World session, paid client, pack checks and paired startup timings.
See the [measured before and after results](docs/entry-1530-results.md) and
[440 benchmark launches](docs/entry-1530.csv), plus [80 low and high mobile
pack launches](docs/entry-1530-mobile-tiers.csv) and their [reversed-order
replication](docs/entry-1530-mobile-feedback.csv).
The sections below describe the underlying World template and its build pipeline.

---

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

The bundled Noto Sans font covers the default English/French/Spanish example UI.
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
python3 addons/gamewave_sdk/tools/setup_first_3d.py --project . --mode rollback
```

New composed 3D Players use Typed synchronization with rollback prediction. This
setup explicitly adopts that path; updating the SDK alone does not replace the
neutral 2D placeholder or migrate an existing game's movement contract. See
[synchronization choices](addons/gamewave_sdk/docs/character.md#choose-synchronization)
for the supported paths and the Typed API's experimental status.

Pass `--mode rollback` when the local player needs immediate response and
`--mode snapshot` for simple synchronization. This copies the installed example
into `game/first_3d/` and selects its scene and that mode together, preserving a
settings backup. It refuses to replace an
existing starter. Use `--copy-only` to inspect it in an existing game, and follow
[First 3D game](addons/gamewave_sdk/docs/first-3d-game.md) for controls and its
matching opt-in save adapter.

For a trackpad camera mode in fixed Web and embedded Native runtimes, use the
[controls guide](addons/gamewave_sdk/docs/character-controls.md#trackpad-pan-and-pinch).
New projects explicitly select `gamewave/input/profile="unified-v1"` and
`input_devices/pointing/scroll_as_pan=true` in `project.godot`. Optional SDK camera
controls use pan look and pinch zoom through standard Godot input events without
JavaScript evaluation. The game can switch `scroll_as_pan` at runtime to select
wheel zoom instead of pan look.

## Files to adapt

| File | Game-owned responsibility |
| --- | --- |
| `scenes/Main.tscn` | Entry scene |
| `client/session_root.gd` | Client/server startup and gameplay event wiring |
| `client/session_hud.gd` | Status, notices, settings and chat presentation |
| `game/Player.tscn`, `game/player.gd` | Replaceable Character and deterministic movement callbacks |
| `game/player_progress.gd`, `game/progress_adapter.gd` | Typed save schema, transforms and Character capture/restore |
| `server/session_storage.gd` | Optional WorldPersistence configured with the game adapter |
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
| EntitySync collision layers, masks and automatic prediction optimization | [Collision declarations](addons/gamewave_sdk/docs/simulation-collision.md#collision-declarations-and-automatic-prediction-optimization) |
| NPCs, monsters and moving drops | [Server entities](addons/gamewave_sdk/docs/server-entities.md) |
| Save schema and restore behavior | [World persistence](addons/gamewave_sdk/docs/world-persistence.md) |
| Settings and input blocking | [Player preferences](addons/gamewave_sdk/preferences/README.md) |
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
| `checkpoint_interval_seconds` | 5 / 1..60 seconds | Periodic saves; departures still save immediately |

Remove the entire `game_config` declaration if no owner-tunable gameplay values
are needed. The platform widget provides the editor; the game adds no parameter
launcher or editing panel. Add keys only with application code and update
`contract_version` when changing the definition.
See [Game parameters](addons/gamewave_sdk/docs/game-config.md). Local direct mode
uses manifest defaults and does not establish owner authorization.

## Language and fonts

The example catalog supports English, French and Spanish. Preview with
`--language=fr` or `--language=es` after Godot's `--` separator. The host selects
runtime language; preparing fonts does not translate text or add a language menu.
Follow the installed [i18n guide](addons/gamewave_sdk/docs/i18n.md) for language
codes, catalog rules and late language changes.

Choose requested languages before writing UI, using the user's explicit choice,
then the audience locale, then English. Keep English as a fallback. The developer
first inspects project and system fonts for suitable glyph coverage and a license
permitting redistribution. Do not ask the user to locate fonts or infer coverage
from filenames. Choose one of these preparation paths:

- **Local fonts:** copy font files and original licenses to `assets/fonts/local/`.
  Create `ui_font.tres` there with the required fallbacks and set
  `themes/ui_theme.tres`'s `default_font` to it. Use project-relative `res://` paths,
  not system paths or symlinks. Preserve export filters and include the licenses.
  Set `gamewave/ui_locale` in `project.godot`; update `.gamewave/fonts.json` with
  its existing schema version, requested/resolved/default/fallback locales, local
  provenance, actual font/license paths and SHA-256 values. Remove stale entries
  and unrelated remote metadata, and update Heading/RichTextLabel bold references.
- **Catalog fonts:** if local fonts are unsuitable or unverified, run
  `bash tools/prepare_fonts.sh --locales ja en` for Japanese with English fallback.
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
downloads, verifies and caches matching 700 files in the background on clients.
Keep bold downloads out of the pack. Failure leaves regular text usable. Use
`Heading` for bold Labels/custom drawing and the RichTextLabel `bold_font` for
`[b]`; custom drawing must redraw when the resource changes. Web font downloads
need HTTPS and CORS, and work offline only after a valid cache exists.

After import, verify all final translated text with system fallback disabled:

```bash
"$GODOT_BIN" --headless --path . --script res://tools/check_fonts.gd -- --text-file /absolute/path/ui-text.txt
"$GODOT_BIN" --headless --path . --script res://tests/localization_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/font_layout_test.gd
```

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

Existing games must copy `godot_import.py` together with the matching
`export_web.py`, `export_native.py`, `build_release.py` and `prepare_fonts.sh`
from their installed SDK's template reference, preserving game-specific changes.
Updating the SDK alone does not replace these game-root scripts. A raw Godot
command bypasses this import-order helper.

## Build and publish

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
macOS artifact is a `gamewave-player-1` PCK. `--out` selects the output directory
and an omitted `--version` uses the source manifest. Do not rebuild a release
whose upload is being resumed.

Keep the `Web`, `Server Pack` and `macOS Native` preset names. The release builder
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
experimental fixed Player 2 toolchain. Web export optimizes fonts in a temporary copy
without altering source fonts, licenses or plans; direct Godot export bypasses
this step. Project-local `export/` and `release/` receive `.gdignore` markers so
Godot does not reimport generated resources. Add `--debug` to the Web exporter
only for debug fixtures such as local direct entry.

For an invited internal-test client, add `--internal-test` to
`tools/build_release.py`. This enables the [local SDK console](addons/gamewave_sdk/docs/console.md)
in temporary Web/native client presets; it starts hidden and opens with backtick.
Normal builds default to disabled, including ordinary debug exports. Never save
`gamewave_internal_test` in source presets: normal builds reject that residue.
The builder verifies the effective feature in all three final packs and keeps
the server disabled. Use `client/session_root.gd:gameplay_input_blocked()` for
both continuous and discrete custom controls; closing one UI must not unblock another.

Keep native WebRTC binaries out of published packs. The client presets exclude
the addon; `Server Pack` retains its `.gdextension` descriptor but excludes
`addons/webrtc_native/lib/*`, which Runtime Host supplies. For local testing of
an exported server, use `--path "$PWD" --main-pack "$PWD/release/server/server.pck"`
with the server arguments so it can load the locally installed dependency.
All presets also exclude `tools/*`, including the dependency archive.

### Client and server resources

Follow [Client and server resources](addons/gamewave_sdk/docs/server-resources.md).
The default Server Pack excludes `assets/client/`, `assets/fonts/` and `themes/`;
Web and native clients retain fonts, licenses, audio and presentation assets.
Put gameplay, collision, navigation and shared map resources outside those
directories. The shared entry loads HUD/font scripts only on clients, and the
dedicated server uses an empty project theme. Do not delete assets by extension.

If a game uses different directory names, update both `export_presets.cfg` and
`tools/server_resources.json`. Custom release builders must explicitly run
`tools/check_server_pack.py`. The default PCK gate checks raw/imported content
and boots the server without game source; game-specific dynamic maps and full
playthroughs still need their own tests. After building, run real multiplayer
checks against the exported server:

```bash
python3 tests/session_smoke.py --godot "$GODOT_BIN" --server-pack release/server/server.pck
"$GODOT_BIN" --headless --path . --script res://tests/client_resource_test.gd
```

The smoke uses source clients with an isolated exported server. The resource
test checks the client theme, bundled font and HUD; inspect browser graphics
and game-specific audio separately. A successful build is not hosted acceptance.

After local checks and export inspection, use `gamewave publish ./release`
(the first release also needs a cover). Verify hosted browser/native entry and
persistence in invited testing before explicitly promoting that release.
`gamewave help publish` owns current permissions, retries and promotion rules.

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
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"
"$GODOT_BIN" --headless --path . --script res://tests/entry_contract_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/hud_layout_test.gd
python3 tests/session_smoke.py --godot "$GODOT_BIN"
```

After persistence, notice or owner-parameter changes, also run:

```bash
"$GODOT_BIN" --headless --path . --script res://tests/storage_notices_test.gd
"$GODOT_BIN" --headless --path . --script res://tests/game_config_test.gd
python3 tests/session_smoke.py --godot "$GODOT_BIN" --storage-fixture --config-fixture
```

A Godot `--script` run exits 0 even when the script fails to parse, so read the
result line each test prints (`ENTRY_CONTRACT_RESULT`, `HUD_LAYOUT_RESULT`,
`STORAGE_NOTICES_RESULT`, `SESSION_GAME_CONFIG_RESULT`) and require `failures=0`;
no line means the test did not run. The Python smoke raises (non-zero exit) when
a waited-for log line does not appear or a process reports an error.

The smoke covers first/late joins, five concurrent players, admitted counts,
notices, leave/reentry, disconnect and reuse of an empty server over real ENet.
Storage/config fixtures exercise real SDK HTTP/CAS and replication against
isolated loopback services, without login. They do not establish deployed
Storage, browser WebRTC, Runtime Host drain, public TURN or hosted capacity.
Run the language checks above after text changes and inspect affected exports;
build success is not hosted gameplay acceptance.

## After an SDK update

Compare the installed `addons/gamewave_sdk/.templates/godot-session/` reference
with your `AGENTS.md`, project settings, export presets and tools. Apply relevant
changes while preserving game-specific work, then repeat affected checks.
SDK updates refresh the reference, not customized game-root files. Use guides
and references from the installed SDK version.

Report concrete SDK, CLI, template and documentation problems using
`gamewave help feedback`, following [AGENTS.md](AGENTS.md), even when a workaround
succeeds. Keep confirmed receipt IDs and omit credentials and full transcripts.

## Optional object interactions

For nearby chests, resources, doors or NPC actions, use the installed
[interaction guide](addons/gamewave_sdk/docs/interactions.md) and its shared pickup
example. The neutral template keeps interactions disabled; games enable it on
both endpoints and supply rules, presentation and InputMap actions.

SDK updates must preserve the existing input profile and InputMap. Pan look and
continuous wheel magnitude require an explicit `gamewave/input/profile` value
of `"unified-v1"`; an absent setting retains legacy input behavior. The new-project
template opts in explicitly; do not copy its input defaults into an existing game
as part of an SDK update.
