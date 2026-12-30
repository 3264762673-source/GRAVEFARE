# World game development rules

Use the installed [SDK guides](addons/gamewave_sdk/docs/README.md) for the exact
package version. [README.md](README.md) owns this project's preparation, fonts,
run, export and verification commands. Read only the guides relevant to a change.
For API signatures, result codes and log messages of that version, use its online
reference (see "Online reference" in the SDK guides): start at
`https://static-s3.neon-arcade.ai/godot-pck-prod/gamewave-sdk/docs/<version>/llms.txt`
with `<version>` from `addons/gamewave_sdk/package.json`.

Use the full-body action IDs and GLB clip names in the [Character guide](addons/gamewave_sdk/docs/character.md#full-body-clip-names-for-avatar-exports) when adding or upgrading character animations.

For a requested shop, use `GameCommerce.for_client(self)` for SDK HTTP checkout and
`GameCommerce.for_player(player)` on the authoritative server. Read
`addons/gamewave_sdk/docs/commerce.md`; attach recovery handlers after restoring
game state and atomically persist grants, processed order IDs and original reports.
The SDK owns private initialization, purchase-intent recovery and HTTP. MPS payment
checks funds atomically; only an exact insufficient-funds response opens one Host
cashier. Checkpoint policy is independent and never gates purchase. Use `GameCommerce.for_mock()` only
for explicit local rehearsal.

## Release declarations

- For requested trackpad camera controls, read the installed
  `addons/gamewave_sdk/docs/character-controls.md` section "Separate trackpad look
  and wheel zoom". Enable `trackpad_orbit` and the project opt-in deliberately;
  keep existing scroll defaults otherwise. Use the public camera mapper rather
  than JavaScript probes or device guesses, and verify old-provider fallback.

- Keep `is_free` and `supports_party` as explicit top-level booleans in
  `manifest.json`. Review this template's free/party-enabled defaults before
  publishing; follow [the release requirements](addons/gamewave_sdk/docs/integration.md#5-complete-the-hosted-connection).
- `manifest.json` defaults `server.control_mode` to `"host_proxy_v1"` so World
  servers reuse Runtime Host's pooled control-plane connection. Keep this
  default unless explicitly diagnosing direct control mode.

## World persistence policy

- `manifest.json` declares `game.world_persistence: false` by default. This is a
  game-level platform routing/update policy, distinct from ordinary account saves
  and from the sample `WorldPersistence` component. Enable it explicitly for a
  game whose shared World or World-scoped player state must be revisited.
- New game binding initializes the policy. Subsequent publication keeps the
  service value; change it explicitly through the CLI or management UI. Read
  [World persistence](addons/gamewave_sdk/docs/world-persistence.md#choose-the-game-level-world-policy)
  for scope, defaults and the effect of changing it. Do not disable account saves
  or remove departure safeguards when changing the World policy.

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
  Keep the existing awaited window-close handler. SDK application shutdown joins
  its gameplay departure before retiring platform services; do not add another
  immediate quit/close handler to the same notification. Repeated close requests
  share the original bounded exit budget. Rebuild client packs after SDK updates.
- Keep [first playable frame reporting](addons/gamewave_sdk/docs/playtime.md#first-playable-frame)
  in the client branch of `client/session_root.gd` for both 2D and 3D.
  Call `GameWave.set_play_state(GameWave.PlayState.WAITING)` in `_enter_tree()`
  and repeat it at the start of `_ready()` before any await or draw. Platform
  can initialize between these callbacks. Keep `WAITING` through failure, the retry screen and
  the retry itself. Include any loading curtain or required save restore in
  `gameplay_input_blocked()` so `GameWave.set_play_state(GameWave.PlayState.PLAYING)`
  runs only when the session and local player are ready and gameplay accepts
  input. Keep the `Player3D.is_gameplay_ready()` check for 3D entry. Report
  `INPUT_BLOCKED` if a panel blocks input again. It can still delay
  `first_playable_frame` if the host has not enabled input yet. Start
  `session.leave()` before setting `WAITING` for reentry so the last interval
  ends as `stopped`. Restore the default `PLAYING` on scene exit.
- For [host preview](addons/gamewave_sdk/docs/playtime.md#optional-host-preview),
  keep `GameWave.prepare_preview` in the client branch before any automatic
  join. Complete required local warmup before registering. Defer all join
  paths, including shader callbacks, until reveal. Keep the scene's
  `_entry_cancelled` signal connected through the third argument. Emit it
  when withdrawing a pending start before creating a session, and ignore
  late callbacks from that attempt. Keep the fourth argument to prepare and
  retain reveal scripts before MoveSync prefetch. Do not start gameplay or
  mount UI there. If reveal still needs cold loads, return false to skip
  prefetch. Keep the normal loading path for early reveal. Use ordinary launch for
  games that depend on server authorization to build their waiting scene.
- [Inactivity departure](addons/gamewave_sdk/docs/session.md#inactivity-departure)
  is mandatory after 20 minutes without input. Games cannot disable or change it. SDK owns the centered localized dialog, Keep playing and
  Re-enter game buttons; do not duplicate them. The reentry button reloads the
  project main scene and follows normal startup. On `INACTIVITY_TIMEOUT`, clear
  the session reference and game-owned state without auto-rejoining. Use the
  guide for client/server upgrades; former inactivity project settings are ignored.
- Before showing game-owned failure UI, call `session.has_failure_notice()` in
  `on_failed` to avoid stacking it over SDK UI. Keep the template's inactivity
  cleanup first. Read [connection notices](addons/gamewave_sdk/docs/integration.md#style-or-replace-connection-notices)
  to style SDK connection UI or explicitly take it over. For
  `CLIENT_RELAUNCH_REQUIRED`, offer Exit through `GameWave.request_exit()` and
  hide Rejoin; another session cannot replace the loaded package.
- Synchronized objects: the game Player owns its model and EntitySync. Character is
  optional appearance/animation; `GamePlayer` is the server identity handle.
  Existing session/persistence "character"/"actor" parameters name the player entity. NPCs, monsters, bots and
  moving drops use [server entities](addons/gamewave_sdk/docs/server-entities.md),
  never fake players or peers. With an EntitySync Player they are EntitySync
  catalog scenes created by `SessionServer.spawn`; legacy `entity_scenes` only
  works with a `_move_*` Player and blocks typed startup. Doors, chests, blocks
  and unsaved health/ammo/team are world state; account saves are player data. Read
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
- For games using the standard 3D avatar, start with the
  [default avatar lighting guide](addons/gamewave_sdk/docs/character.md#light-the-default-avatar-in-a-3d-game).
  Compare light and dark outfits under the actual gameplay cameras before
  finalizing scene lighting.
- Keep fixed-schema game values typed, documentation/source comments in English,
  and scratch files or frozen project copies under the project root's `tmp/`.
  Create `tmp/.gdignore` before adding those files so Godot and cloud source
  packaging exclude them. Other scratch directories need their own `.gdignore`;
  `.gitignore` only controls Git. Keep required game resources outside these directories.

### Game-owned hot paths

- Follow the [executable performance patterns](addons/gamewave_sdk/docs/simulation-hybrid-2d.md#avoid-repeated-work-without-retaining-stale-values)
  after identifying repeated work. Cache only proven static base metadata as
  detached values; apply current buffs/modifiers at each use. Bound entries by
  known configuration and rebuild on accepted configuration changes. Preserve
  existing unknown-ID/error behavior; never cache a final dynamic speed.
- Reuse a detached EntityRef only within a reviewed callback-free part of one
  operation. Refresh after external calls, signals, awaits, rebinding or lifecycle
  changes; preserve identity/generation checks and detached State ownership.
  Do not cache verified Player bindings across requests or create SDK wrappers
  that merely hide the same work. The default scaffold remains gameplay-neutral.
- Compare process/thread CPU for equal completed work, using short alternating
  before/after batches and low-priority test processes on a shared computer.
  Check output equivalence and report dispersion. Separate local query savings
  from full multiplayer CPU, frame-time and user-experience acceptance.

### Bound client presentation

- Before tuning real-time movement or distance visibility, use the installed
  [movement and AOI decision guide](addons/gamewave_sdk/docs/simulation-api.md#choose-movement-protection-and-visibility).
  Check the public options available in this SDK. Compare defaults, individual
  options and combinations in the game. Keep protection off and full main-map
  visibility without a verified benefit. Do not add a second prediction
  smoother or change global rollback settings to tune one Character.
- Choose `prediction_turn_stop_smoothing` at client session start using the
  installed guide above. It requires correction bands only. Do not enable a
  time or distance limit just to smooth turns. Hold existing limits constant
  in both runs. Leave it off unless a same-route comparison shows
  less pullback after turning and stopping. Try it for walking and social
  games. For precise aiming, racing or frequent reversals, prioritize prompt
  alignment. Check rapid restarts, camera follow and collision feedback.
  Record the decision and evidence. Preserve unrelated options on upgrades.
- Keep the default shared network clock and recommend `full` for release.
  Use reduced [mobile update modes](addons/gamewave_sdk/docs/simulation.md#mobile-update-modes)
  only in comparison builds until tests on target phones confirm better frame
  stability without worse movement, collisions or hit timing.
  Leave this neutral 2D template unchanged.

- Before adding effects, chunks, UI or caches that grow during play, read
  [Client work and object budgets](addons/gamewave_sdk/docs/client-work.md).
- Give each object one owner. Bound active, idle and retiring nodes, pending
  entries/bytes and retained resource memory; queue_free does not release a slot
  until deletion completes. Bound creation and retirement work across the frame.
- Reject only optional visuals on overflow. Do not discard authoritative entities,
  collision, rewards or unconfirmed saves, or stop State/Controls processing.
- Pool only after measuring a benefit. Bound idle storage too, reset reused state
  and subscriptions, and fence late callbacks with the owner/reuse generation.
- Reuse the SDK preparation queue and resource-pack cache within their documented
  scopes. Verify repeated scene cycles and multiplayer progress; object-count
  limits alone do not prove frame-time or process/GPU memory improvements.

### Bound server work

- Before adding server work that scales with players, NPCs or map size, or when
  server CPU or tick time is high, read
  [Keep server ticks within budget](addons/gamewave_sdk/docs/server-work.md).
- Remove repeated work first: deep copies made to read one field, invariant work
  inside loops and per-recipient rebuilds of identical messages. Spreading work
  across frames shortens ticks but does not lower total CPU. Time the game's own
  `_process`/`_physics_process` server work as named stages; tick metrics omit it.
- The default 2D scaffold retains MoveSync and uses `SessionServer.spawn_entity`
  from [server entities](addons/gamewave_sdk/docs/server-entities.md). Copy the
  guide's Typed planner only into an already configured Typed session with
  compatible server-owned motion bots with State and Controls; do not migrate the Player or
  entities merely to use that example. Its settlement example also requires Typed.
- Keep replay callbacks deterministic and bounded: no wall-clock reads, awaits
  or partial application. Preserve all-or-nothing effects.
- Amortize deferrable work only when needed; small fixed loops need no queue.
  Bound admission, queue capacity and work per slice; reject stale results and
  cancel on stop. Apply results through the chosen integration's public APIs.
- Measure cumulative frame cost across all callbacks; a per-callback limit is
  not a frame budget. The planner's full-roster Controls refresh is outside its
  planning-unit limit; changing that refresh must preserve the Controls lease.
- Do not mask overload by changing NetworkTime, catch-up/history limits,
  transport policy, client prediction or Engine.time_scale.
- Changing the startup tick rate is an explicit gameplay/capacity tradeoff that
  needs regression and load tests; it does not replace bounding callbacks or queues.
- Verify equal completed work under a reproducible target load. Report server
  execution, completion and queue-age evidence; for CPU work also report process
  CPU, cumulative stage time and unchanged results. Mark load acceptance pending
  when no suitable runner exists.

## Personal save lifecycle

For long-lived save schemas, use the installed Storage guide's capacity and
bounded-receipt examples. `SdkStorageSize.measure` uses the write encoder;
`VALUE_TOO_LARGE` is a rejected candidate, not an unknown outcome to retry.
After losing a request's in-memory replay material, a current verified Player
Store may `query_write(operation_id, attempt_id)` for receipt-only inspection.
It does not replay, clear pending gates or bypass runtime/Visit authorization.
Keep business reward identity and safe ledger compaction in game-owned schemas.

Before adding currency, inventory, rewards or custom personal saves, read
[Storage](addons/gamewave_sdk/docs/storage.md#personal-save-lifecycle). Commit
important changes at their authoritative event, and await the receipt. The
scaffold's `world_state` already owns position checkpointing and departure.
For remaining buffered tasks use the `save_player` option of `SessionServer.start`
alongside `world_state`. Its callback takes the original verified GamePlayer,
stops its producers and awaits final saves before returning SdkResult. Follow
the installed runnable example and keep its module server-only. A departure
signal, roster polling or a timer must not own final saving. Failed/unknown
writes remain unconfirmed; do not bypass ownership errors or change keys to retry.
Verify delayed saving, dropped responses, disconnect/rejoin and another player
staying online. Re-export after SDK/integration updates; installing an SDK does
not change a published pack.

## SDK clock registration

Use a current GameWave CLI to install or update the SDK. Installation configures
the standard synchronizer Autoload and SDK editor plugin automatically; no
separate registration command is required. Keep those settings when reviewing
the updated reference, then import/export again. Do not patch bundled Netfox
sources or add game-owned clock corrections. Custom synchronizer subclasses must
inherit the SDK adapter explicitly; installation preserves their registration.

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
- Never statically attach server-only rule scripts (scripts without `@rpc`) onto
  nodes inside `Main.tscn` or shared subscenes, and keep shared autoloads and
  signal buses free of `server/` preloads, server-only helper classes, and
  `SessionServer` / `GamePlayer` type annotations. Keep only client nodes and
  lightweight `@rpc` endpoints statically mounted in shared scenes; mount
  server-only system scripts dynamically with `load()` inside the dedicated-server
  branch before starting `SessionServer`.
- After import, run `python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"`
  after entry/autoload/player changes. `gamewave build local --targets` runs this
  gate on source and actual exported client packs. Do not bypass it or remove
  guarded scripts to make a build pass. The initial-frame check does not prove
  every deferred gameplay path; add a real caller check for new paths.
- After an SDK upgrade, apply the matching reference's entry, tools and rules to
  the game without overwriting gameplay. SDK replacement alone does not migrate
  game-owned references. Server files remain available to server builds.

## Read the owning guide before adding a capability

- UI: check [SDK widgets and styling](addons/gamewave_sdk/docs/integration.md#optional-sdk-widgets)
  before building an equivalent control, including in custom clients.
- Settings/input: follow [preferences](addons/gamewave_sdk/preferences/README.md).
  Register actions in `project.godot` before preferences load, extend
  `client/session_root.gd:neutral_input()` for new input fields and gate discrete
  callbacks on `SettingsPanel.blocks_gameplay_input`. The server owns no settings UI.
  Add game-specific controls once with `SettingsPanel.add_custom_section()`;
  SDK owns deferred mounting. Initialize tree-dependent custom UI in its `_ready()`,
  and never access `_rows`. The game owns their values, local saving and defaults;
  optionally connect `defaults_restored` for the panel's successful global reset.
  Keep the template's `preferences` options on both Session endpoints: the client
  passes the loaded PlayerPreferences instance and the server enables the capability.
  SDK owns account selection, RPCs, local caching and Storage sync after entry;
  do not add a game-owned preference Store, account key or synchronization loop.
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
  Classify saved data ([What to save here](addons/gamewave_sdk/docs/world-persistence.md#what-to-save-here)):
  important values (currency, items, purchases, unlocks, quest steps) are written
  with `player.get_store(name).update(transform)` (or `get_world_store()`) in the
  server handler of the event, and take effect or show only after the result is
  `ok` and not `cancelled`. Never put them in the WorldPersistence snapshot, which
  saves on a timer and loses changes since the last checkpoint on a crash; it holds
  position and other frequently changing state only. Transforms are pure and grant
  nothing; call `update()` once per event, never per frame or for positions. More
  than 60 updates per player and store in a minute log a warning, and
  `tests/session_smoke.py --storage-fixture` fails when an account writes more often
  than entry, departure and the checkpoint interval allow.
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
- Client console: follow [the installed guide](addons/gamewave_sdk/docs/console.md).
  The template installs it before client entry; combine its input block with
  settings/chat in `gameplay_input_blocked()`. Use the release builder's explicit
  `--internal-test` option for internal custom commands. Public and internal clients
  use ordinary mode after platform-confirmed current-game owner, maintainer or editor access.
  Do not infer access from room ownership or client-supplied role labels. Keep both `gamewave_console` and
  `gamewave_internal_test` out of source export presets; the builder selects them
  in temporary client presets. Never infer the mode from an API
  address or debug mode. Preserve final client/server pack channel checks.
- Owner parameters and metrics: follow [game parameters](addons/gamewave_sdk/docs/game-config.md)
  and [custom metrics](addons/gamewave_sdk/docs/custom-metrics.md). Declare only
  applied parameters and authoritative server observations in `manifest.json`;
  never infer a release ID from a session ID. The platform widget owns the Game
  Config editor. Do not add a parameters button, editor panel or ownership query
  to the game HUD; only declare, watch, apply and acknowledge gameplay values.
- For optional client analytics, follow the [client business event guide](addons/gamewave_sdk/docs/custom-metrics.md#record-a-client-observation).
  Use `GameWave.record_biz_event()` once per observed action. Keep rewards and purchase confirmation independent of telemetry.
- Downloaded content: use [resource packs](addons/gamewave_sdk/assets/docs/resource-packs.md).
- 3D shader warmup: use the SDK's `GameWaveShaderWarmup` (`addons/gamewave_sdk/assets/shader_warmup.gd`)
  and read [shader warmup](addons/gamewave_sdk/assets/docs/shader-warmup.md).
  `client/session_root.gd` already wires `GameWaveShaderWarmup.prepare_shaders()` lazily on
  the client branch when 3D geometry is present (zero startup overhead for 2D scenes and
  dedicated servers), yielding one opening frame before cold compilation, handling offscreen
  rendering, scaling normalization, GLES3/RD async prewarm, Metal/Mali GPU-adaptive cold
  batching with gradual ramp-up and concurrent budget backoff, and starting the session at
  the SDK-confirmed `session_start_ready` safe point (deferring automatically when
  synchronous-fallback RD stalls on cold compilation). If game code checks non-blocking
  async warmup capability directly, use `GameWaveShaderWarmup.is_shader_async_prewarm_supported()`
  rather than `is_rd_backend()`. Restoring the viewport only removes the warmup input
  block. Keep the first-entry checks above even when the scene needs no warmup. Customize
  extra scenes, nodes, materials, shaders, environments, or a HostCore `plan_id` on the
  `PrepareRequest` in `_configure_shader_warmup()`. Do **not** copy a private
  `shader_warmup.gd` into game directories or fork SDK warmup orchestration; keep using
  `GameWaveShaderWarmup` so `gamewave sdk upgrade` applies warmup updates uniformly.
- Server exports: follow [client and server resources](addons/gamewave_sdk/docs/server-resources.md).
  Keep pure presentation in `assets/client/`, fonts in `assets/fonts/`, and UI
  themes in `themes/`; preserve gameplay, collision and navigation resources.
  Keep `export_filter="customized"` and `customized_files={"res://": "strip"}`
  on `Server Pack` so Godot strips visual and audio resources to lightweight
  placeholders instead of shipping full textures, meshes and audio under
  `all_resources`; mark shared server-read raw assets `"keep"` explicitly when
  required. Remove shared-entry references before excluding client-only resources, and
  keep the dedicated-server theme empty. Keep `export_presets.cfg` exclusions
  aligned with `tools/server_resources.json`. Preserve the separate explicit SDK
  Markdown exclusions in Server Pack; do not broaden them to all addon docs or
  file extensions. Keep source guides, runnable examples and third-party notices.
  Merge only reviewed paths from the matching installed reference into old games;
  check custom file reads and actual PCK contents before adopting them. Review
  the separate exact console-font exclusion independently; verify its imported
  payload is absent on the server and client console font loading still works.
  For local exports, run the
  actual-PCK gate through `gamewave build local --targets server`, or call
  `tools/check_server_pack.py` from a custom local builder. Cloud-built Server
  PCKs do not require Mac local startup acceptance: do not download them for
  this gate or `session_smoke.py --server-pack`. Validate cloud artifacts in
  the hosted Linux environment and keep hosted gameplay acceptance separate
  from build success. Use `gamewave dev` for local source debugging. Do not
  require Docker, rewrite cloud packs or re-export locally to claim cloud
  artifact acceptance. Retain client assets, logs, game rules and failure handling.
- Multiplayer tests: keep game cases under `tests/`; the CLI prepares a separate
  test project and the optional `gamewave_test_tools` package. Production entry,
  Autoloads and gameplay scripts must not reference test classes or controllers.
  Preserve the test-tool export exclusions and the final-PCK gate in
  `tools/check_test_isolation.py`, including custom exporters. Local release builds
  strip test material in their disposable copy before import and retain the
  existing isolated client/server startup checks. Migrate tools/presets from the
  matching installed template after SDK updates; updating addons alone does not
  update game-root release tools.

## Language and fonts

- Before writing UI, read [i18n](addons/gamewave_sdk/docs/i18n.md) and
  [project font preparation](README.md#language-and-fonts). Generate English
  (`en`), Simplified Chinese (`zh`) and Indonesian (`id`) for new game UI even
  when languages are omitted. Add other requested languages. Use English caller
  defaults unless another source language is requested. An omitted translation
  uses its caller default and may ship. The Chinese font locale is `zh_CN`.
- Use `i18n.text(key, default_text, params)` and one game-owned
  `res://localization/messages.json` catalog (or its single project override).
  Translate dynamic status/results/errors as well as labels. The platform host
  owns runtime language selection and in-game switching (native overlays read
  the game catalog and `manifest.json`'s `game.supported_languages`, so keep
  their language codes aligned). Do **not** add an in-game language switcher or
  Settings language option, do **not** call `i18n.set_language()` (host-only),
  and do **not** read `OS.get_locale()` or persist a local language preference.
  The developer supplies translations; do not add automatic UI capture or remote
  translation services. Preserve one source default per key; leave logs, names
  and user content unchanged. Preview languages locally with
  `-- --language=<code>`.
- Inspect project/system fonts yourself, verify glyphs and redistribution licenses,
  then follow the README's local or catalog workflow. Copy licensed local files;
  use the pinned catalog when local candidates are unsuitable. Download only
  missing fonts for selected languages. Keep theme, locale, font plan, licenses and
  bold resources consistent; never depend on system fonts or overwrite a local plan
  with the catalog script. Keep regular glyph coverage for dynamic player content,
  remote bold fallback nonblocking and required ICU data in exports. Decode
  both cached and downloaded fonts on a worker. Keep bundled 400 fonts when
  threads are unavailable. Only a live loader may publish the complete chain.
- Use theme fonts and container-driven UI. Apply Arabic RTL to UI without mirroring
  gameplay. Keep raw state so `i18n.language_changed` can refresh text in place,
  preserving input and session state. The example also includes French and Spanish.
  Export its JSON and test missing translations, placeholders, plurals and glyphs.

## Export import order

Keep `tools/godot_import.py` with the Web, native and release exporters. In the
private build copy, disable custom theme/font settings, import resources,
restore the original settings, import strictly again, then export. Never apply
these temporary changes to the creator's working project or suppress Godot
errors just because it exits zero. Keep unchanged fonts' `.import` settings when
rerunning `prepare_fonts.sh`; do not reuse records for replaced font bytes.

Keep platform addresses out of game logic. The CLI resolves the API URL through
its selected environment and `GAMEWAVE_SERVER`, writes the private build copy
and checks every selected PCK. Missing addresses stop export;
loopback endpoints require `GAMEWAVE_ENV=local`. Never restore a template mock
default to make export pass. CLI `dev`/`play` inject startup addresses; direct
editor runs that use the platform require an explicit local service setting.

Keep telemetry destination selection in the CLI; follow
[the build rules](README.md#telemetry-destination). Missing collector settings or
an older CLI must fall back to MPS without blocking builds. Change only the
private build copy; never hardcode a test destination in game logic.

Use `gamewave build local` for local builds. Select explicit export targets with
`--targets web,server,macos-arm64`; CLI help owns the full syntax. New projects do
not install a recipe runner. Keep game-specific preprocessing in this repository.
Retain the standalone startup-dependency, console, platform-address and
test-isolation validators: the CLI invokes them on the selected final packs.
Existing profile/default selections remain unchanged when `--targets` is omitted.
Preserve game SDK versions until an explicit upgrade is requested. SDK updates
do not overwrite root scripts; preserve historical builders and matching
dependencies in games that still use them. Local PCKs are validation artifacts,
not publication descriptors or runtime proof. Publish source through the cloud
Worker/MPS; local checks do not establish hosted or Windows runtime acceptance.

## Validate and update

Type variables explicitly: this project sets no GDScript warning overrides, and
Godot 4.7's default treats `var x := <Variant expression>` (for example
`var x := dict["key"]` or `dict.get(...)`) as a parse error. Write `var x: int = ...`.
`godot --script` exits 0 even when a script fails to parse, so a test counts only
if it printed its own result marker (such as `HUD_LAYOUT_RESULT checks=63 failures=0`);
a missing marker is a failure. Keep HUD controls under `HudLayer` and gameplay
HUD buttons at `focus_mode` none, so cameras and gameplay keys do not affect them.

Portable Typed test fixtures must resolve the matching packaged catalog/schema
after catalog generation. Do not preload a generated accessor's hashed filename
or revision suffix from another SDK/project; verify that the resolved schema
matches the game's record and that the intended generated path is exercised.

Follow [project verification](README.md#verify-changes) after session changes,
including an initialized standalone project. Persistence/notices also require the
Storage fixture and relevant SDK formal projections; text changes require
localization/font tests and browser inspection. Verify affected Web/macOS/Server
exports through the provided builders, preserving preset names, licenses and
WebRTC exclusions. Local/model/build results do not establish hosted acceptance.

After an SDK update, compare `addons/gamewave_sdk/.templates/godot-session/` with
the game's `AGENTS.md`, `.gitignore`, `project.godot`, `export_presets.cfg` and relevant tools.
Apply required changes while preserving game work, then verify imports, exports
and multiplayer entry. The SDK update refreshes that reference, not game-root
files; use its matching guides and version, never a newer standalone template.
Follow [offline WebRTC migration](README.md#preserve-the-offline-webrtc-dependency):
keep the installer, version file and actual archive together, merge the exact
archive exception without allowing other temporary ZIPs, and verify it is tracked.
Check offline installation and the first Server Pack export in a fresh checkout
without an extracted WebRTC dependency; an existing installation can mask a
missing archive. Preserve hash verification and missing/corrupt archive failures.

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
EntitySync projects replicated orientation onto the root Player3D `quaternion`
and Player3D does not reset child `character.rotation` or `character.transform`;
prefer simulation `state.orientation` for shared facing, and explicitly undo any
temporary client-only `character` local transform offset (restoring the scene's
normal baseline transform) when leaving that state or resuming travel (see
[root orientation vs. Character local transform](addons/gamewave_sdk/docs/character.md#root-orientation-vs-character-local-transform)).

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
[controls guide](addons/gamewave_sdk/docs/character-controls.md). Use PlayerControls to consume the Player's keyboard, touch, controller and
capture input. For a third-person lobby where A/D turns and W/S walks along
the new heading, use the [keyboard turning preset example](addons/gamewave_sdk/docs/character-controls.md#turn-with-ad-and-walk-with-ws).
Set `horizontal_mode = PlayerControlsConfig.HorizontalMode.ORBIT` on the
cross-platform options before attaching. The Player uses the configured turn speed to produce camera and movement
commands. PlayerControls applies yaw and submits movement. Keep the default game-owned touch presentation unless the
optional SDK reference overlay is explicitly useful. Attach once per session,
gate game-owned menus with set_suspended and bind gameplay actions once. The
neutral scaffold does not opt into a camera or an aim model. Custom models use
one input_submitter; never submit twice. Selecting
an aim model changes the input contract and requires matching client/server builds.
For camera scroll operations, use `PlayerControlsConfig.scroll_mode` with ORBIT
or ZOOM; these SDK modes accept Pan and Wheel in stock Godot and controlled
runtimes without rewriting global input settings. Custom cameras reuse
`PlayerCameraInput.new(get_window())` rather than duplicating conversion formulas.
This template selects standard mouse Y across scroll modes. Set
`mouse_look_y` on the controller to expose an inverted mouse preference.
Mouse look uses OS logical pixels regardless of viewport stretch or DPR. Keep
right-drag activation in `_unhandled_input`; handle an already owned drag in
`_input` and retire it on release, focus loss or suspension. Do not compensate
for Retina or window size by increasing mouse sensitivity. This new-project
template selects `gamewave/input/profile="legacy"` for standard Godot input
delivery and keeps `input_devices/pointing/scroll_as_pan=false` for ordinary
Wheel bindings. Do not guess hardware from pixel wheel deltas or add game-side
JavaScript evaluation. Preserve custom game bindings.

The optional [game-owned touch caller](examples/touch_controls/README.md) is a
complete reference: editable regions/icons/styles, analog movement, optional run,
jump, look and two InputMap actions shared across touch, keyboard and gamepad.
Keep its setup opt-in and preserve the neutral default entry. Use claim_touch and
owns_touch for each finger. Cancel through set_suspended before hiding/removing
held controls, preserve the caller-owned pause state, and only clear local state
in touch_canceled. A canceled action must never become a normal release. Run
`tests/touch_controls_smoke.py` after changing that caller. It prepares and runs a
temporary standalone copy, so manual setup is unnecessary and the source settings,
editor cache and existing setup backup remain unchanged. Client art remains
behind the client branch so dedicated exports can exclude it.

SDK updates preserve the existing input profile, InputMap and default EVENTS
camera behavior. Explicit SDK ORBIT/ZOOM modes are a separate game-owned choice.
Do not copy the template's runtime input defaults into an existing game during
an SDK update.

## Optional Host Bridge

Use `GameWave.host_bridge()` for client host capabilities. `open_cashier(required_coins)`
opens independent funding; `check_play_access()` checks checkpoint policy without UI.
Normal purchases use only `GameCommerce.purchase(quote)`; do not add a Host funds
precheck or membership gate. Legacy entitlement and wallet helpers are removed.
Generic `subscribe()` discovers supported events internally; no game discovery is required.
Unsubscribe when the game owner exits and let session entry continue when a
capability is unavailable. The [Host Bridge example](examples/host_bridge/Main.tscn)
shows the public calls and lifecycle. Keep gameplay authority on the game server.

## Experimental snapshot delivery

Keep `gamewave_sdk/delivery/enabled` unset by default. Opt in on both endpoints before constructing sessions/connections only for deliberate experiments; follow [delivery](addons/gamewave_sdk/docs/delivery.md) for windows, asynchronous ACKs, compatibility and costs. Recreate sessions to change this setting. Do not enable poll experiments or change native libraries as part of this option.

For explicit delivery experiments, `delivery/mtu` is a conservative IP budget rather than measured PMTU. `delivery/compression="zstd"` selects outgoing typed encoding only on the matching experimental profile; older/default profiles retain FastLZ. Configure before creating sessions and follow the shipped delivery guide.

Delivery parameter precedence is explicit API value > project setting > built-in default. Use `delivery.configure_transport(mtu, compression)` before the first capability offer for connection overrides; a new `DeliveryPolicy` inherits the same-named project fields before explicit assignments. Do not ignore configuration errors or mutate active settings. This does not bypass the default-off delivery switch.


For optional custom byte traffic, use `GameSession.transport` or
`SessionServer.transport` and register a named channel with a `DeliveryPolicy`.
Connect only that channel's `received(peer, bytes)` signal and unbind it when
replacing the receiver. SDK owns fragmentation, window ACK and retransmission;
the game keeps schema validation and admission. Existing delivery opt-in and
project defaults are unchanged. See the installed SDK delivery guide.
After session close or server restart, obtain the new transport and bind its
channels again. SDK lifecycle owners release the shared transport automatically;
do not retain handles from a retired owner or add a game-owned cleanup loop.

## Game player identity

Preserve the manifest's `player_identity_protocol: "game-player-v1"` declaration.
Use SDK-authenticated player IDs as opaque values, including in legacy mode.
Read `addons/gamewave_sdk/docs/storage.md#game-scoped-player-identity` before
changing personal keys. Do not hash IDs, resolve account IDs, choose an identity
mode or add account-token fallback. Platform policy owns enrollment; a declaration
alone does not enable opaque players. Rebuild capable clients and servers together.

## Release listing

Before building or publishing, fill in the project’s `manifest.json`. Set `game.default_language` (for example, `en`) and list it in `game.supported_languages`. Include English (`en`), Simplified Chinese (`zh`) and Indonesian (`id`), plus any additional supported locales you declare. For every listed language, including the default, fill in both `game.translations.<language>.name` and `description`. Copy the default entry exactly into `game.name` and `game.description`. Supply real translations for this game, and review them whenever the source text changes.
