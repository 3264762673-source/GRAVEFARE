# Cloudline Courier

Carry a letter across an alpine viaduct to the ridge station. Take the gold
lower bridges for a steady route or jump up to the mint tailwind rails for
extra speed. Three signal lamps mark checkpoints. Falling returns the courier
to the last lamp while the clock keeps running.

| Action | Keyboard | Touch |
| --- | --- | --- |
| Start or run again | Enter | Start delivery / Run again |
| Move | Left / Right or A / D | ◀ / ▶ |
| Jump | Space, Up or Z | Jump |
| Dash in the air | Shift or X | Dash |

Hold jump for a higher arc and release early for a short hop. One dash is
available each time you leave the ground. The timer stops at the post station.
Finishing writes the signed-in player's best time to
`cloudline_personal_best_ms` and submits it to the shared
`cloudline_clear_time_ms` board. Times are positive integer milliseconds.
**Leaderboard** opens the shared ranking from the title screen.
**Next page** shows five more players. **Refresh** returns to the first page.

Create the game with Godot 4.7.2 and the GameWave CLI:

```bash
gamewave init --template godot-client-only /absolute/path/new-solo-game
cd /absolute/path/new-solo-game
gamewave sdk check
```

For SDK development, initialize with
`gamewave init --template godot-client-only --local /absolute/path/godot-sdk /absolute/path/new-solo-game`.
The template bundles Noto Sans for English and Indonesian and Noto Sans SC for
Simplified Chinese. For other languages, complete
[language and fonts](#language-and-fonts) before import. Import the project with
Godot 4.7.2 (`godot --headless --path . --editor --import --quit`) and run the
main scene (`res://scenes/Main.tscn`). On a fresh cache, Godot can report a
font/theme error before importing the bundled fonts; let that import finish,
repeat it and require clean diagnostics. The route is also playable offline.
Cloud saves and the leaderboard require a signed-in GameWave launch of a
published release with `"runtime_kind": "client_only"` in its manifest.

`scenes/course.gd` contains the route, movement and foreground drawing.
`scenes/main.gd` handles controls, interface and cloud results. The project
includes a Web export preset. Request desktop builds with the same CLI target
options used by multiplayer projects. See the installed
[client API guide](addons/gamewave_sdk/docs/client-only.md).

After import, run `godot --headless --path . --script res://tests/play_state_test.gd`
and check for `CLIENT_PLAY_STATE_RESULT failures=0`. This verifies the title,
leaderboard, run, results and scene exit without a signed-in account.

Use `gamewave build local --targets web --out export/local` for a local Web
build with matching Godot Web templates, or select desktop targets through CLI
help. New projects do not need `gamewave_build` or a recipe. This client-only
template has no Server target. Publish source through the cloud workflow;
local artifacts do not authorize a release.

The root `manifest.json` declares `is_free: true` and `supports_party: false`
for this single-player game. Review both values before publishing; see the
[release declaration requirements](addons/gamewave_sdk/docs/integration.md#5-complete-the-hosted-connection).

## Language and fonts

New game UI defaults to English (`en`), Simplified Chinese (`zh`) and Indonesian
(`id`). Preview with `godot --path . -- --language=id`, substituting `en` or `zh`
to compare. The platform host owns runtime language selection and in-game
language switching; do not add an in-game language menu or Settings language
option, and do not call `i18n.set_language()`. Preparing fonts does not translate
text or add a language menu. Follow the installed
[i18n guide](addons/gamewave_sdk/docs/i18n.md) for language codes, catalog rules
and late language changes.

Write English caller defaults and add translations to `localization/messages.json`.
An omitted translation uses its caller default and does not block publication.
The bundled fonts (`assets/fonts/generated/NotoSans-400.woff2` and
`NotoSansSC-400.woff2`, wired through `assets/fonts/generated/ui_font.tres` and
`themes/ui_theme.tres`) cover the three default languages. For additional
languages or a custom typeface, check glyph coverage and redistribution rights
before choosing a preparation path:

- **Local fonts:** copy font files and original licenses to `assets/fonts/local/`.
  Create `ui_font.tres` there with the required fallbacks and set
  `themes/ui_theme.tres`'s `default_font` to it. Use project-relative `res://`
  paths, not system paths or symlinks. Preserve export filters and include the
  licenses. Set `gamewave/ui_locale` in `project.godot`; update
  `.gamewave/fonts.json` with its existing schema version, requested/resolved/default/fallback
  locales, local provenance, actual font/license paths and SHA-256 values. Remove
  stale entries and unrelated remote metadata, and update `Heading`/`RichTextLabel`
  bold references.
- **Catalog fonts:** if local fonts are unsuitable or unverified, run
  `bash tools/prepare_fonts.sh --locales en zh id ja` (or add `ro`, `th`, `hi`,
  `bn`, `ta`, `te`, etc.). It needs Bash, curl, jq and `sha256sum` or `shasum`.
  The pinned [catalog](tools/font_catalog.json) records source commits, HTTPS
  URLs and hashes; the script verifies downloads and keeps OFL licenses. It
  generates `assets/fonts/generated/`, `.gamewave/fonts.json` and
  `gamewave/ui_locale` in `project.godot`. Point `themes/ui_theme.tres`'s
  `default_font` back to `res://assets/fonts/generated/ui_font.tres` and restore
  `Heading/fonts/font` and `RichTextLabel/fonts/bold_font` to
  `res://assets/fonts/generated/ui_font_bold.tres`; the script does not restore
  theme references after a local-font setup. Keep generated files unchanged.
  Running it replaces a local font plan.

Catalog regular 400 WOFF2 fonts are bundled with full character coverage. The
generated bold resource initially uses those fonts; `client/dynamic_bold_font.gd`
downloads and caches matching 700 files. A worker verifies and decodes both
downloads and cache hits. The main thread updates the existing resource only
when all requested fonts are ready and the loader is still active. Clients
without thread support skip the download and keep the bundled 400 fonts.
`client/ui_fonts.gd` disables OS system font fallback
on the project theme. Standard controls inherit `themes/ui_theme.tres`; custom
drawing uses `get_theme_font("font", "Label")`. Do not use runtime system fonts
or `ThemeDB.fallback_font`.

After import, verify all final translated text with system fallback disabled:

```bash
"$GODOT_BIN" --headless --path . --script res://tools/check_fonts.gd -- --text-file /absolute/path/ui-text.txt
```

Repeating `prepare_fonts.sh` preserves `.import` files and their parameters for
fonts whose SHA-256 is unchanged. Changed or removed fonts lose their obsolete
records. When exporting with variable TTF/OTF catalog fonts (such as Thai or
Indic scripts), `tools/optimize_export_fonts.py` is an optional helper you can
run on a temporary export copy after installing `pip install fonttools brotli`
(`python3 tools/optimize_export_fonts.py --project <temp-copy-dir>`) to convert
variable TTF/OTF fonts to WOFF2 while preserving full character coverage. Do not
run it directly on your source working tree; standard local builds
(`gamewave build local`) and cloud publishing (`gamewave publish`) do not invoke
it automatically.
