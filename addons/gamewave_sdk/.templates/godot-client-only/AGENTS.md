# Client-only game

Use `gamewave build local` for local builds and CLI help for target selection.
Select Web with `--targets web`; do not request a Server target for this template.
Keep game-specific preprocessing in the game repository, without an SDK recipe
runner. SDK updates preserve existing game-root scripts.

Keep `manifest.json` explicitly opted in to `runtime_kind: client_only`.
Keep `is_free` and `supports_party` as explicit top-level booleans; this template
declares free access and disables platform parties. Review the values before
publishing; follow [the release requirements](addons/gamewave_sdk/docs/integration.md#5-complete-the-hosted-connection).
Author ordinary single-player gameplay in the client scene. Read the installed
`addons/gamewave_sdk/docs/client-only.md` before changing cloud data or
leaderboards. Keep personal storage schemas compatible across releases. The SDK and
GameWave host manage request identity, credential rotation and write confirmation.
Check every write result before displaying a saved or ranked time. Use two
signed-in accounts in the same game and channel to verify the shared ranking.

## First playable frame

In `scenes/main.gd`, call `GameWave.set_play_state(GameWave.PlayState.WAITING)`
in `_enter_tree()` and repeat it at the start of `_ready()` before any await or
draw. Platform can initialize between these callbacks. Keep it through the title screen,
leaderboard, any required warmup or save restore, and failed entry attempts
including the wait for retry and the retry itself. Call
`GameWave.set_play_state(GameWave.PlayState.PLAYING)` only when the player can
control the courier. In this template, `_start()` starts the run and hides the
cover before that call. Personal best and ranking requests can finish in the
background and must never change play state.

Return to `WAITING` on the results screen until the next run. Restore the
default `PLAYING` in `_exit_tree()` so the next scene starts with a clean state.
These calls inform the SDK when to observe `first_playable_frame` and effective
playtime. Keep the game's own input checks. See
[playtime](addons/gamewave_sdk/docs/playtime.md).

Keep [host preview](addons/gamewave_sdk/docs/playtime.md#optional-host-preview)
in the main client scene. Register `GameWave.prepare_preview` after safe local
setup. Defer audio, cloud work and the first run until reveal. Leave the
ordinary title screen available without host arguments. Re-export the client
after changing its entry script.

## Performance monitoring

Keep `platform_sdk/mode="single"` for direct local launches. Hosted builds use
the runtime kind from the launch. The SDK starts frame monitoring automatically.
Do not add a multiplayer session or a second observer for performance reports.
See [client-only monitoring](addons/gamewave_sdk/docs/client-only.md#performance-monitoring).

## Other client features

For optional client analytics, follow the [client business event guide](addons/gamewave_sdk/docs/custom-metrics.md#record-a-client-observation).
Use `GameWave.record_biz_event()` once per observed action. Keep rewards and purchase confirmation independent of telemetry.

For a requested live shop, use `GameCommerce.for_client(self)` and follow
`addons/gamewave_sdk/docs/commerce.md`. Atomically persist asset changes, the
processed order ID and original report before confirming delivery. Use
`GameCommerce.for_mock()` only for explicit local rehearsal. The SDK owns private
initialization, HTTP and purchase-intent recovery. MPS payment checks funds
atomically; only an exact insufficient-funds response opens one Host cashier.
Checkpoint policy is independent and never gates purchase.

Read `addons/gamewave_sdk/docs/i18n.md` and [project font preparation](README.md#language-and-fonts),
and use `i18n.text(key, default_text, params)` with `res://localization/messages.json`
for player-facing text. The platform host owns runtime language selection and
in-game language switching: keep `res://localization/messages.json` languages
aligned with `manifest.json`'s `game.supported_languages`, treat
`i18n.language()` as read-only, refresh UI in place on the zero-argument
`i18n.language_changed` signal (disconnecting on exit), and preview locally with
`-- --language=<code>`. Do **not** add an in-game language switcher or Settings
language option, do **not** call `i18n.set_language()` (host-only), and do
**not** read `OS.get_locale()` or persist a local language preference.

Inspect project/system fonts yourself, verify glyphs and redistribution licenses,
then follow the README's local or catalog workflow (`bash tools/prepare_fonts.sh --locales ...`).
Keep `themes/ui_theme.tres`, `gamewave/ui_locale`, `.gamewave/fonts.json`,
licenses in `export_presets.cfg`'s `include_filter` (`assets/fonts/*.txt,assets/fonts/generated/*-OFL.txt`)
and bold resources consistent; never depend on system fonts or overwrite a local
plan with the catalog script. Decode cached and downloaded bold fonts on a
worker. Keep bundled 400 fonts when threads are unavailable. Only a live loader
may publish the complete chain. Verify final translated text after import with
`"$GODOT_BIN" --headless --path . --script res://tools/check_fonts.gd -- --text-file <absolute-utf8-path>`.

For requested trackpad camera controls, follow "Separate trackpad look and wheel
zoom" in `addons/gamewave_sdk/docs/character-controls.md`. Opt in deliberately,
use `PlayerCameraInput`, preserve GUI ownership and verify old-provider fallback.
Do not identify devices by scroll delta size or add JavaScript input probes.

For 3D games, use the SDK's `GameWaveShaderWarmup` (`addons/gamewave_sdk/assets/shader_warmup.gd`)
and read `addons/gamewave_sdk/assets/docs/shader-warmup.md`. Do **not** copy a private
`shader_warmup.gd` into game directories; keep using `GameWaveShaderWarmup` so
`gamewave sdk upgrade` applies first-frame yield and GPU-adaptive warmup updates uniformly.

## Game player identity

Preserve the manifest's `player_identity_protocol: "game-player-v1"` declaration.
Use SDK-authenticated player IDs as opaque values, including in legacy mode.
Read `addons/gamewave_sdk/docs/storage.md#game-scoped-player-identity` before
changing personal keys. Do not hash IDs, resolve account IDs, choose an identity
mode or add account-token fallback. Platform policy owns enrollment; a declaration
alone does not enable opaque players. Rebuild capable clients and servers together.

## Release listing

Before building or publishing, fill in the project’s `manifest.json`. Set `game.default_language` (for example, `en`) and list it in `game.supported_languages`. Include English (`en`), Simplified Chinese (`zh`) and Indonesian (`id`), plus any additional supported locales you declare. For every listed language, including the default, fill in both `game.translations.<language>.name` and `description`. Copy the default entry exactly into `game.name` and `game.description`. Supply real translations for this game, and review them whenever the source text changes.
