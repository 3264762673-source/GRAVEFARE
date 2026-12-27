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
plan with the catalog script. Verify final translated text after import with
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
