# World game development rules

GameStudio builds the checkout directly. Keep the root Schema v2 `gamewave-resource-packs.json`, catalog fonts, streamed scenes and source reels together. After editing campaign assets, fonts, localization or startup scenes, regenerate with `python3 -B tools/field/stream_release.py --sync-root` and check with `--check-root`. Use the project's Godot 4.8 for both. Check that `gamewave packs check --project .` reports `PACKS_OK` (the CLI can exit zero when unconfigured). Exercise `tools/field/check_stream_delivery.py` against a direct root build and check the chapter 2 first video frame with `test_stream_foundry.py --direct`. Leave authored scenes and original fonts available for editing.

For chapter material or warmup changes, regenerate the path-only field_shaders.gd with the root inputs. Check dynamic scenes and first-use effects as well as map dependencies. Run the rendered tests/seven/shader_warm.gd with --chapter-plan and --all-layers separately on Compatibility and Metal. Verify each delivery with check_stream_delivery.py and run `python3 -B tools/field/test_stream_foundry.py "$low" "$out" --engine godot-agent --revisit` on a fresh mobile-low export. Keep chapter textures out of the program cache. See [G2-MEM](docs/execution/G2-MEM.md).

For streamed menu changes, check `--menu-only` and `--entry-only` with separate empty output directories. Keep the authored Marine subtree intact in the editor. Only the streamed entry defers its shared models until after the menu accepts input. Verify WebFixed and native pack sizes independently.

For transit CG tiers, keep `game/greyline/transit/cinema_tiers.gd` synchronized with the 24 bundled OGV files in `assets/client/greyline/cinema/`, including each file's dimensions, byte count and SHA-256.

Use the LAST TRAIN OUT artwork in `docs/covers/` for GameWave. Check the title in all five images before reusing a published set. A successful size check cannot detect older GRAVEFARE artwork.

Keep the actual OGV byte counts, frame dimensions and hashes in `game/greyline/transit/cinema.gd` synchronized with the chapter films. Recheck `tests/seven/transit_delivery.gd` and `tests/seven/transit_station.gd` when changing them.

Use the installed [SDK guides](addons/gamewave_sdk/docs/README.md) for the exact
package version. [README.md](README.md) owns this project's preparation, fonts,
run, export and verification commands. Read only the guides relevant to a change.
For API signatures, result codes and log messages of that version, use its online
reference (see "Online reference" in the SDK guides): start at
`https://skyagent-artifacts-test.tiangong.cn/playwave/test/godot-sdk/docs/<version>/llms.txt`
with `<version>` from `addons/gamewave_sdk/package.json`.
The installed 1.5.41 package also lists the version-matched
[production reference](https://static-s3.neon-arcade.ai/godot-pck-prod/gamewave-sdk/docs/1.5.41/llms.txt).

## Ownership and game structure

- Prepare native WebRTC with `bash tools/install_webrtc_native.sh` before import
  or export. It verifies and extracts the bundled archive without network access;
  preserve the matching `tools/webrtc-native.version` and `tools/third_party/`
  materials when updating the template. Never include build tools in game packs.
- Keep the default scaffold gameplay-neutral. Add lobby UI, ready checks, rounds,
  player-count barriers or finish-on-empty rules only in an explicitly selected
  game/demo. Optional [rooms](examples/rooms/README.md) demonstrate those rules;
  SDK owns admission, roster/Ready barriers and return cleanup.
- Use public GameSession, SessionServer and GamePlayer. Give each state one owner;
  games own rules, schemas and presentation, while SDK owns identity, transports,
  admission, synchronization and World lifecycle. Do not call Platform, inspect
  runtime internals, handle backend Visit states or duplicate SDK caches/adapters.
- For entry/input/leave changes, read [Session](addons/gamewave_sdk/docs/session.md).
  Wait for `on_ready` before input; transport connection is a separate milestone.
  Use admitted member signals/counts for notices and population, with no initial
  join replay or false remote departures on local teardown. Resolve each RPC's
  verified Player with `SessionServer.player_for_peer`; peer IDs are not accounts.
  Inspect `leave()` results; `close()` alone cannot confirm remote departure.
- Synchronized objects: the game Player owns its model and EntitySync. Character is
  optional appearance/animation; `GamePlayer` is the server identity handle.
  Existing session/persistence "character"/"actor" parameters name the player entity. NPCs, monsters, bots and
  moving drops use [server entities](addons/gamewave_sdk/docs/server-entities.md),
  never fake players or peers. Doors, chests, blocks and unsaved health/ammo/team
  are world state; account saves are player data. Read
  [synchronization choices](addons/gamewave_sdk/docs/character.md#choose-synchronization)
  before choosing or changing the Player contract. New composed 3D Players use
  [Typed simulation with rollback prediction](addons/gamewave_sdk/docs/simulation.md).
  For the default 2D scaffold and existing `_move_*` scenes, read the
  [MoveSync guide](addons/gamewave_sdk/move_sync/README.md) before changing movement,
  one-shot inputs or teleport behavior. Keep rollback callbacks deterministic and
  discrete gameplay messages outside them.
- Keep gameplay in `game/`, presentation/entry in `client/`, and game RPCs in
  game-owned nodes. Use the same player scene and SDK protocol on both endpoints.
  Listener capacity, ports, signaling and ICE belong to runtime/development tools.
  `--local-direct` is a native debug fixture, never an identity/error fallback.
  Server serving is single-use; restart with a fresh runtime incarnation.
- Keep scenes editable. Put static layout, lighting, environment, cameras and UI
  in `.tscn` files; give reusable players, enemies, pickups and props their own
  scenes. Instantiate those scenes during play instead of assembling them with
  `.new()`. Expose tuning with `@export`; do not overwrite scene values in
  `_ready()`. Read the existing scene before editing it.
- Keep fixed-schema game values typed, documentation/source comments in English,
  and scratch files or frozen project copies under `tmp/`. Create `tmp/.gdignore`
  before placing projects inside it so they stay out of imports and builds.

## Client startup dependency boundary

- Follow [the installed Session guide](addons/gamewave_sdk/docs/session.md#keep-client-startup-independent-of-server-implementations).
  Shared entry, autoloads, player scenes and UI must not preload, inherit from or
  name concrete server implementations in type annotations. A role check inside
  a method does not prevent the script parser from loading those dependencies.
- Keep authoritative game scripts and save adapters under `server/`; load them
  and the public SessionServer script only in the existing dedicated-server
  branch. Preserve that branch, public APIs, role/generation checks, RPCs, rules,
  logs and failure handling. Do not defer unused server work to later client play.
  Keep shared typed contracts and the matching persistence RPC node on both roles.
- After import, run `python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"`
  after entry/autoload/player changes. `tools/build_release.py` also runs this
  gate on source and actual exported client packs. Do not bypass it or remove
  guarded scripts to make a build pass. The initial-frame check does not prove
  every deferred gameplay path; add a real caller check for new paths.
- After an SDK upgrade, apply the matching reference's entry, tools and rules to
  the game without overwriting gameplay. SDK replacement alone does not migrate
  game-owned references. Server files remain available to server builds.
- Preserve the three [GRAVEFARE entry routes](docs/entry-1530.md). The World
  campaign and the client-only campaign use local preparation. Keep admission
  and purchases out of prefetch. For a 3D network entry use the installed
  [shader warmup coordinator](addons/gamewave_sdk/assets/docs/shader-warmup.md)
  with one session factory. The 2D session does not need a 3D pass. Recheck
  the shader plan revision after camera, effect or material changes.
- Validate the generated client-only project separately, including every
  delivered mobile profile. Keep release tests, private profiles, build
  tools and probes outside the packs. Verify the five playable chapters from
  isolated packs and test a real rendered caller after the initial cache gate.

## Read the owning guide before adding a capability

- UI: check [SDK widgets and styling](addons/gamewave_sdk/docs/integration.md#optional-sdk-widgets)
  before building an equivalent control, including in custom clients.
- Settings/input: follow [preferences](addons/gamewave_sdk/preferences/README.md).
  Register actions in `project.godot` before preferences load, extend
  `client/session_root.gd:neutral_input()` for new input fields and gate discrete
  callbacks on `SettingsPanel.blocks_gameplay_input`. The server owns no settings UI.
  When using optional PlayerControls, map its `*_action` options to those same
  InputMap names and suspend it while settings block input; do not translate
  preferences into physical-key arrays or rebuild the controller on rebind.
- Character entry: follow [Character loading](addons/gamewave_sdk/docs/character.md#loading-and-scene-changes).
  Gate enemy targeting, every damage path, pickups and round counts with
  `lifecycle.is_gameplay_ready()`; loading players are not defeated fighters.
  For asynchronous map content set `lifecycle.entry_requires_scene_ready` before adding the component to the tree
  and call `lifecycle.set_entry_scene_ready()` on the current local Player
  after its content and controls are usable. Do not duplicate SDK readiness RPCs.
- Persistence: follow [Storage](addons/gamewave_sdk/docs/storage.md) and
  [World persistence](addons/gamewave_sdk/docs/world-persistence.md). Games own
  versioned schemas and deterministic Character capture/restore; SDK owns keys,
  preparation, serialized writes, confirmation, departure and drain. Keep optional
  save failures visible and gameplay usable; unknown saves cannot confirm closure.
  On the platform WorldPersistence saves per selected World and account, so a
  player entering another World reads a different record. Keep account-wide
  progress (currency, inventory, unlocks) in a Player Store (`player.get_store()`).
  World KV and its compatibility API are retired: do not import old World KV saves
  or add KV fallbacks, dual writes or wrappers. Your own Storage records outlive
  releases, so keep them versioned and migrate older schemas in `decode`.
- Interactions: follow [optional interactions](addons/gamewave_sdk/docs/interactions.md).
  Keep input/UI and reward/consumption rules in the game; use one target entry
  and synchronous callbacks. Interaction success is not a save/travel receipt.
  The neutral scaffold leaves this capability disabled.
- Chat: follow [runtime chat](addons/gamewave_sdk/docs/runtime-chat.md). Render
  plain text, inspect results, never fall back from unavailable ROOM/RUN to SERVER,
  and block gameplay keyboard input while editing chat. Do not use Platform.chat.
- Internal console: follow [the installed guide](addons/gamewave_sdk/docs/console.md).
  The template installs it before client entry; combine its input block with
  settings/chat in `gameplay_input_blocked()`. Use the release builder's explicit
  `--internal-test` option for internal clients. Source export presets and normal
  releases must not contain `gamewave_internal_test`; never infer it from an API
  address or debug mode. Preserve final client/server pack channel checks.
- Owner parameters and metrics: follow [game parameters](addons/gamewave_sdk/docs/game-config.md)
  and [custom metrics](addons/gamewave_sdk/docs/custom-metrics.md). Declare only
  applied parameters and authoritative server observations in `manifest.json`;
  never infer a release ID from a session ID. The platform widget owns the Game
  Config editor. Do not add a parameters button, editor panel or ownership query
  to the game HUD; only declare, watch, apply and acknowledge gameplay values.
- Downloaded content: use [resource packs](addons/gamewave_sdk/assets/docs/resource-packs.md).
- Server exports: follow [client and server resources](addons/gamewave_sdk/docs/server-resources.md).
  Keep pure presentation in `assets/client/`, fonts in `assets/fonts/`, and UI
  themes in `themes/`; preserve gameplay, collision and navigation resources.
  Remove shared-entry references before excluding client-only resources, and
  keep the dedicated-server theme empty. Keep `export_presets.cfg` exclusions
  aligned with `tools/server_resources.json`. Run the actual-PCK gate through
  `tools/build_release.py`, or call `tools/check_server_pack.py` from a custom
  builder. Retain client assets, logs, game rules and failure handling.

## Language and fonts

- Before writing UI, read [i18n](addons/gamewave_sdk/docs/i18n.md) and
  [project font preparation](README.md#language-and-fonts). Choose the user's
  explicit language, then audience locale, then English; retain English fallback.
  Font preparation locales and platform language codes are separate contracts.
- Use `i18n.text(key, default_text, params)` and one game-owned
  `res://localization/messages.json` catalog (or its single project override).
  Translate dynamic status/results/errors as well as labels. The developer supplies
  translations; do not add automatic UI capture or remote translation services.
  Preserve one source default per key; leave logs, names and user content unchanged.
- Inspect project/system fonts yourself, verify glyphs and redistribution licenses,
  then follow the README's local or catalog workflow. Copy licensed local files;
  use the pinned catalog when local candidates are unsuitable. Download only
  missing fonts for selected languages. Keep theme, locale, font plan, licenses and
  bold resources consistent; never depend on system fonts or overwrite a local plan
  with the catalog script. Keep regular glyph coverage for dynamic player content,
  remote bold fallback nonblocking and required ICU data in exports.
- Use theme fonts and container-driven UI. Apply Arabic RTL to UI without mirroring
  gameplay. Keep raw state so `i18n.language_changed` can refresh text in place,
  preserving input and session state. The example catalog is English/French/Spanish.
  Export its JSON and test missing translations, placeholders, plurals and glyphs.

## Export import order

Keep `tools/godot_import.py` with the Web, native and release exporters. In the
private build copy, disable custom theme/font settings, import resources,
restore the original settings, import strictly again, then export. Never apply
these temporary changes to the creator's working project or suppress Godot
errors just because it exits zero. Keep unchanged fonts' `.import` settings when
rerunning `prepare_fonts.sh`; do not reuse records for replaced font bytes.

Keep platform addresses out of game logic. The release builder resolves the API
URL through `gamewave build config` or explicit `--base-url`, writes the private
build copy and checks the actual three PCKs. Missing addresses stop export;
loopback endpoints require `GAMEWAVE_ENV=local`. Never restore a template mock
default to make export pass. CLI `dev`/`play` inject startup addresses; direct
editor runs that use the platform require an explicit local service setting.

Keep telemetry destination selection in the release tools and CLI; follow
[the build rules](README.md#telemetry-destination). Missing collector settings or
an older CLI must fall back to MPS without blocking builds. Change only the
private build copy; never hardcode a test destination in game logic.

## Validate and update

Type variables explicitly: this project sets no GDScript warning overrides, and
Godot 4.7's default treats `var x := <Variant expression>` (for example
`var x := dict["key"]` or `dict.get(...)`) as a parse error. Write `var x: int = ...`.
`godot --script` exits 0 even when a script fails to parse, so a test counts only
if it printed its own result marker (such as `HUD_LAYOUT_RESULT checks=63 failures=0`);
a missing marker is a failure. Keep HUD controls under `HudLayer` and gameplay
HUD buttons at `focus_mode` none, so cameras and gameplay keys do not affect them.

Follow [project verification](README.md#verify-changes) after session changes,
including an initialized standalone project. Persistence/notices also require the
Storage fixture and relevant SDK formal projections; text changes require
localization/font tests and browser inspection. Verify affected Web/macOS/Server
exports through the provided builders, preserving preset names, licenses and
WebRTC exclusions. Local/model/build results do not establish hosted acceptance.

After an SDK update, compare `addons/gamewave_sdk/.templates/godot-session/` with
the game's `AGENTS.md`, `project.godot`, `export_presets.cfg` and relevant tools.
Apply required changes while preserving game work, then verify imports, exports
and multiplayer entry. The SDK update refreshes that reference, not game-root
files; use its matching guides and version, never a newer standalone template.

## Report platform problems proactively

Report concrete SDK, CLI, template or platform documentation problems after
collecting evidence, even when a workaround succeeds. Read `gamewave help feedback`
for the installed command, evidence and retry rules. Keep confirmed feedback IDs;
if submission fails, continue the original task and say it was not submitted.
Never include credentials or full transcripts.

## Game-owned Player and optional Character

The installed `character.md` guide uses a game-owned Player scene with EntitySync,
a game-owned Typed model, and optional Player3D for appearance/entry/actions.
New 3D integrations use Typed + rollback prediction and SDK-owned display smoothing.
The reference Player is game-owned, not a mandatory SDK base. PlayerMotion3D and
Player3D are optional 3D implementations; 2D/custom entities supply their
own models to EntitySync without these components.
Do not inherit the removed GWCharacter/GWTypedCharacter classes or add `_move_tick`
to an EntitySync scene. Keep this neutral template's 2D default unchanged when
updating the SDK; the editable first-3D setup creates the composed integration.
Generate the Typed catalog and update both endpoint builds after a schema/scene
change. Life/actions, IO and rewards remain outside replay.

Before changing EntitySync collision layers, masks or prediction queries, read
the installed [collision declaration and optimization guide](addons/gamewave_sdk/docs/simulation-collision.md#collision-declarations-and-automatic-prediction-optimization).
Declare the collision relationships gameplay requires first. The SDK automatically
determines whether historical projection can be reduced, without an additional
game setting. Preserve required collisions with players, NPCs and moving platforms.
Keep validation of both the static and dynamic query examples.
The neutral 2D placeholder has no EntitySync or collision queries and needs no
collision configuration for this optimization. Apply declarations to the actual
game-owned Typed Player; an SDK update alone does not migrate its scene or model.

## Opt-in account upgrades

Before reusing a campaign store across incompatible server schemas, read the
installed [player save upgrade guide](addons/gamewave_sdk/docs/player-save-upgrades.md).
Declare and match the frozen manifest/project storage namespace. Restore imported
accounts from their authoritative receipt before allowing gameplay; an unknown
import must not use the optional-storage fresh-character fallback. Keep old
shared state in its namespace, and persist source-scoped reward markers in the
same CAS as the account credit before confirming delivery. The default scaffold
has no import plan and keeps its existing behavior.

## Optional Character controls

For 3D Character players, read the installed
[controls guide](addons/gamewave_sdk/docs/character-controls.md). Prefer the SDK
cross-platform preset over duplicate keyboard, touch, controller and capture
handlers. Attach once per session, gate game-owned menus with set_suspended and
bind gameplay actions once. The neutral scaffold does not opt into a camera or
an aim model. Custom models use one input_submitter; never submit twice. Selecting
an aim model changes the input contract and requires matching client/server builds.
For fixed Web/embedded Native trackpad controls, use the guide's explicit
`input_devices/pointing/scroll_as_pan` policy. This new-project template explicitly
selects `gamewave/input/profile="unified-v1"` and
`input_devices/pointing/scroll_as_pan=true`. Do not guess the input device from
pixel wheel deltas or add game-side JavaScript evaluation. Consume standard Godot
pan/magnify events and preserve custom game bindings.

SDK updates must preserve the existing input profile and InputMap. Pan look and
continuous wheel magnitude require an explicit `gamewave/input/profile` value
of `"unified-v1"`; an absent setting retains legacy input behavior. Do not copy
the template's input defaults into an existing game as part of an SDK update.

## For GameStudio sub-agents on this project (BRAINROT.EXE)

- Gameplay is single-player and runs locally on the client (docs/plan.md D-09).
  Keep the template's dedicated-server branch in `client/session_root.gd`
  working; do not delete SDK, tools or the server branch.
- The combat event bus `CombatEvents` (`game/core/combat_events.gd`) and
  `HitInfo` (`game/core/hit_info.gd`) are frozen shared contracts. Presentation
  code (effects, audio, portrait, HUD, camera) only subscribes; it never writes
  gameplay state. Request contract changes from the lead agent.
- Directory ownership follows docs/plan.md "技术方案（v1）": gameplay `game/`,
  effects `effects/<card>/`, audio `audio/<card>/`, models
  `assets/models/<asset id>/`, portraits `assets/portraits/`.
- Renderer is `gl_compatibility`: `Decal` is unavailable; blood decals are
  surface-aligned meshes. Physics is Jolt.
- Commit only your own paths with the local Git identity "GameStudio Agent";
  never push.
- Known pitfalls in this project:
  - A game `class_name` must not shadow an SDK name. `Level` hid the SDK enum
    `GameWaveLog.Level` and broke every script; the level class is `GameLevel`.
    Search `addons/gamewave_sdk` before adding a new global class name.
  - Check scripts run through `engine-cli check run --script` compile before
    autoloads exist: reach `CombatEvents`, `GameState` and game classes with
    `load()` / `get_node("/root/...")`, not by name at parse time.
  - `engine-cli code` exists since 2026-11-29 (engine-cli 0.1.22), but its
    project build stage reports `incomplete`: the bundled
    `addons/webrtc_native` GDExtension has no API description. Legacy scripts
    were never formatted to gdck rules, so `fmt --write` on them rewrites the
    whole file and causes merge conflicts between parallel cards. Run
    `engine-cli code check --write` only on files your card creates; do not
    reformat existing files wholesale. `engine-cli check scripts` stays the
    compile gate; report the fast check as fmt/lint only, build incomplete.
    There are still no `studio_ast_*` tools.
  - A fresh worktree lacks the Git-ignored `addons/webrtc_native/`; run
    `bash tools/install_webrtc_native.sh` inside it before the first check.
  - `CombatRules.resolve()` writes `info.tier` after `receive_hit()` returns, so
    a target cannot read the tier inside `receive_hit`; defer tier-dependent
    work (corpse or gibs) to the end of the frame.
  - `apply_patch` resolves relative paths against the main checkout, not your
    worktree. When working in `tmp/wt/<card>/`, prefix every patched path with
    `tmp/wt/<card>/` and run `git status` in the worktree (and the main
    checkout) before each commit. Two cards wrote into the main checkout by
    mistake on 2026-11-06.
  - Start writing code once the card's named inputs are read; commit the first
    working step early. Two implementation cards spent about five hours
    reading and probing without a single commit on 2026-11-06.
  - Hit starbursts last two rendered frames; screenshot checks must capture
    right after the hit (see `tests/doom/m1_hit_frames.gd`), not after
    `physics_frame` waits.
  - Music timing tests are render-only. Running `tests/audio/aud02_music_check.gd`
    or `aud05_music_check.gd` with `--headless` produces false calm/duck timing
    failures; use a rendered `check run`.
  - Classic effect modules (`effects/weapons/weapon_fx.gd` and others) look up
    `get_first_node_in_group("effects_director")` in `_ready()`. The squad
    `Effects/FxQuality` node is in that group but has no `register_handler`.
    When swapping between classic and squad roots, remove the outgoing root
    from the tree (`parent.remove_child(root)`) before adding the incoming one;
    `queue_free()` alone leaves it in the group for the rest of the frame.
  - Squad map `.tscn` files are generated by `game/squad/maps/build_*.gd`.
    A rebuild overwrites hand edits to the whole scene. During parallel D-35
    work only the lead may run a map rebuild; cards edit the build script
    palette functions, `.tres` materials or shaders and ask for a rebuild.
  - Squad-mode tuning values live in `tuning/gameplay.json` and are read via
    `GameTuning.number_value(&"feel.x")`; check scripts reach the autoload with
    `get_node("/root/GameTuning")`.
    The generated `GameTuning` has no `has_key()` and returns 0 for undeclared
    keys; guard optional keys against the declared set (see
    `squad_hero.gd:_tuned()`), or a hero moves at 0 m/s.
  - Run `tests/squad/sq_run_check.gd` rendered. Headless, the threaded map load
    races the dummy renderer ("Parameter \"m\" is null", "unimplemented base
    type ... scene cull") and the run is reported as `error` even though the
    marker says `failures=0`.
  - After merging new textures, run `engine-cli check import` once before the
    suite. Parallel suite checks otherwise race on the first import and one of
    them fails with "Unable to open file: res://.godot/imported/<new>.ctex".
  - `tests/squad/sq_vfx2_check.gd` needs `--realtime` for its full 102 checks
    (101 without it); its flash and dissolve timers run on real time.
  - `gl_compatibility` draws at most 32 positional lights per view and silently
    drops the rest, including the ones next to the player. M2/M4 went near-black
    with ~110 lights (D40-LIGHT); raising ambient did nothing. Give level lights
    `distance_fade_enabled` (10–16 m) and fade spawned enemy glows beyond 20 m;
    check new or relit levels with `tests/v2/v2_light_probe.gd` (lights in view
    vs 32, grey values, cold first frame).
  - New V2 levels must reveal heavy set pieces (guns, terminals, pickups) one per
    frame after entry (see `game/v2/bastion/load_stager.gd`); without it the cold
    first frame is 700–1300 ms. Spotlights as key lights pushed M4 to 890 ms.
- `res://tuning/gameplay.json` 是 GameStudio 数值管理专用文件。禁止自行定义该文件的格式或直接写入。接入 GameStudio 数值管理时，必须通过 `studio_game_tuning` 读取和声明参数。该文件的配表要求仅适用于本次接入的参数。保留项目已有的配置系统和调试工具。未经用户要求，不要迁移或替换它们。
- 项目专属的持续维护不变量（如数值唯一真源、分包与贴图白名单边界、正式/测试环境绑定、自定义校验脚本及修完“改 A 坏 B”静默缺陷后的防回归规则）须及时精简补写到根目录 `AGENTS.md`；能脚本化的优先沉淀进 `tools/` 或 `tests/` 并在此留入口命令，易过时的版本号/数量指向配置真源不硬编码。
