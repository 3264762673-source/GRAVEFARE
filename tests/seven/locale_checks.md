# Last Train Out language checks

The five-chapter campaign is English-first. The game owns [one catalog](../../localization/messages.json)
and [one lookup](../../game/core/game_text.gd). Use `GameText.text(key, english_source, params)`
with an identical source at every call site. Keep IDs, counters, key bindings and
interpolated objects as data. Rebuild visible strings on `GameText.language_changed`.
Refreshing a message must preserve its lifetime, a dialog's focus, typed digits,
access requests, audio playback and saved state. English recordings remain in
English when subtitles change.

Review the [terminology sheet](locale_glossary.md) before changing labels. Keep
the action, target, order of the valves, the scope of chapter access, numbers
and units intact. The melee control can finish an enemy. Fire still shoots.
In settings, show the current binding. Avoid translating internal action names.

## Routing

| Source | Effective language |
| --- | --- |
| Host `en`, `id`, `ja`, `ko`, `de`, `fr`, `es`, `pt`, `ru` | Matching language. The Portuguese locale is Brazilian. |
| Native `-- --language=pl-PL`, Web `?language=it_IT` | Polish, Italian |
| `zh`, `zh-TW`, `zh_CN`, `zh-Hant`, empty, `fil`, malformed or unsupported | English at launch and on later screens |
| Debug native `-- --preview-language=zh` or `-- --preview-language=zh-TW` | Chinese for inspection. Restart without the argument to return to automatic selection. |
| Missing language pack | English with a diagnostic |
| Missing or blank translation | English for that entry with a diagnostic. All other strings retain the chosen language. |

The game reads `i18n.language()` before showing its first screen. SDK 1.5.12
can discard a regional code, Italian or Polish before the game receives it.
Explicit native arguments and the Web launch query preserve these choices
when the SDK returns no language. A subsequent SDK language event clears the
launch hint. Live switching through an app that discards a language needs host
verification. Keep the SDK's own platform dialogs separate from game UI.

## Repeatable checks

Follow [project preparation and verification](../../README.md). Prepare WebRTC
and import in a disposable checkout using the project builders. Use the
4.7.2 editor for `GODOT_BIN` and fresh isolated user data. Keep the matrix
free of launch overrides so its SDK event fixture can change language.

```sh
python3 tests/seven/locale_catalog.py
python3 tools/build_loading_messages.py --check
python3 tests/seven/locale_launch.py --godot "$GODOT_BIN"
mkdir -p tmp/locale/normal tmp/locale/stress
CHECK_OUT="$PWD/tmp/locale/normal" "$GODOT_BIN" --path . --resolution 844x390 --fixed-fps 60 --audio-driver Dummy --script res://tests/seven/locale_matrix.gd -- --all-sizes
CHECK_OUT="$PWD/tmp/locale/stress" "$GODOT_BIN" --path . --resolution 844x390 --fixed-fps 60 --audio-driver Dummy --script res://tests/seven/locale_matrix.gd -- --stress --all-sizes
"$GODOT_BIN" --headless --path . --script res://tests/seven/locale_matrix.gd -- --probe --language=zh-Hant
```

Require all result markers with zero failures. Inspect script and engine errors
even when the process returns zero. Expect `GRAVEFARE_CATALOG_RESULT`,
`LOADING_I18N_RESULT`, `LOCALE_LAUNCH_RESULT`, two `GRAVEFARE_LOCALE_RESULT`
markers and `GRAVEFARE_PROBE en Play 01   Belfry`. The matrix deletes a
translation and a pack in memory, producing two intentional Indonesian
fallback warnings. Noncanonical language probes can produce a warning from
the SDK. No files are changed by those probes.

- The static check compares keys and placeholder multisets, markup, numeric
  effects and English defaults in code, mission data, scene prompts and enemy
  resources. After intentional changes, regenerate with
  `python3 tests/seven/locale_catalog.py --write-glossary` and
  `python3 tools/build_loading_messages.py`. Review the diff and rerun the checks.
- The native launch runner starts 24 fresh processes. The matrix switches
  through `id → zh-TW → ja → fil` with the menu and the checkpoint dialog
  open. It also checks the next page, transfer input, active messages, the
  call log, route hints and all five chapters' dialogue.
- Render 22 states at 640×360, 844×390, 780×360 and 800×360. The last two
  cover 19.5:9 and 20:9. The game letterboxes its 16:9 canvas. Touch controls
  also receive simulated left, top, right and bottom insets of 68, 0, 68 and
  24. PNGs use `{page}_{locale}_{window_width}.png`. The matrix exercises
  all 13 languages (1,144 cases), then English with 35% Godot expansion
  (88 cases). Omitting `--all-sizes` saves only the 844-wide captures.
- Check the default, heading, instrument and engraved fonts with system fallback
  disabled. Verify Korean glyphs in the actual combat view. Nested font
  variations can drop the fallback faces used by the default theme.
- The result screens use fixture values, including 12,345 damage and 987 kills,
  to exercise long strings. These figures are test data. The navigation and
  combat runners below supply separate gameplay evidence.

## Campaign and package review

Use an absolute, fresh `CHECK_OUT` directory for each runner. Give each
process a separate user profile. Append user arguments after `--`. For each
of English, Japanese, Korean and Indonesian use `--language=<code>`. Use
`--preview-language=zh` for the Simplified Chinese review.

| Route | Runner | What to check |
| --- | --- | --- |
| First chapter | `tests/induction/field_run.gd` | Render the menu, objectives, combat prompts and completion. |
| Foundry | `tests/induction/field_foundry_run.gd` | Exercise `order=high_low` and `order=low_high` across the runs. |
| Chapters 3–5 | `tests/seven/yard_pilot.gd`, `archive_pilot.gd`, `dawn_pilot.gd` | Use independent chapter runs. Keep their scores and branches separate. |
| Access | `tests/seven/through_ticket.gd` | Use an isolated authorization double. Check cancellation, retry, resume and re-entry. |
| Prompts and map | `tests/seven/quest_check.gd`, `field_compass.gd`, `gallery_ticket.gd` | Render the log, melee prompt, healing and navigation while turning. |
| Combat and results | `tests/seven/keeper.gd`, `keeper_print.gd`, `morning_check.gd` | Render boss names and touch clearance. Run the last check in real time for music continuity. |

Use the Web and native builders in the README. Check actual client PCKs
with `tools/check_client_dependencies.py`, server contents with the release
builder, and both clients with `tools/field/greyline_pack_check.py` in the
matching template runtime. For the ticket case use the intended distribution
channel. Test a supported locale and `--lang zh-TW` for English fallback.
Retain logs and the result and pack hashes. The strict pack runner accepts
SDK codes. The startup probes and Web query cover regional tags, Italian and Polish.

Serve the exported Web directory locally with the project launcher. In a
touch-capable browser at 844×390, inspect the loading page, document language,
window title, first action and the opening scene after tapping chapter one.
Use `?language=zh-TW`, `?language=id-ID`, `?language=ja`, `?language=ko`,
`?language=pl-PL`, `?language=it_IT`, `?language=pt-BR`, `?language=de`,
`?language=fr`, `?language=es` and `?language=ru`. Also exercise progress,
missing WebGL and script failure on small landscape screens.

## Separate release checks

Record the build, device, incoming and effective languages, window, screen,
steps, screenshots, defect, fix and same-case retest. Mark unrun items **unverified**.
Reserve native-speaker sign-off and physical-phone checks for actual reviewers
and devices. Run the hosted checkout in a sandbox, including currency, price,
entitlement, term, cancellation and retry. The game checks access at the
furnace after both valves and covers the rest of chapter 2 and chapters 3–5.
GameWave owns pricing and the transaction. Local authorization tests and
offline preview cannot confirm a charge. The five-chapter campaign has no
standalone equipment shop or three-way upgrade draft to validate.
