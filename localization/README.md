# GRAVEFARE language selection

## Editable World

The World uses SDK 1.5.33 with a local compatibility extension. The package
already supplies the current 29-language catalog and Romanian plural rules.
The local extension preserves the existing native overlay and 16-language
editor controls, including Romanian, plus the client-safe typed reader fix.
Review `tools/sdk_compat.py` before any SDK replacement.
Run the version-matched SDK check after applying the compatibility step.

- `selection.gd` handles manual preferences. The native overlay calls the
  host-only `i18n.set_language()` entry. The existing game picker calls
  `GameText.select()`, which delegates to the editable selection policy.
- An explicit choice wins over passive host updates, even when the code
  matches the current host language. A choice received before startup
  takes precedence over saved settings. Following the host again reveals
  the latest valid context. Native `--language` pins the host context.
- Automatic Chinese and unsupported game languages resolve to English.
  A manual Chinese choice in this edition remains explicit. The current
  Traditional Chinese code is `zh-hant`. A legacy `zh-TW` preference still
  loads. Existing unreadable settings are preserved on disk.

## Paid client

`tools/mercer/prepare_paid.py` stages an independent client-only project under
`tmp/`. It checks the 1.5.30 release and original upstream language scripts.
Use an upstream 1.5.30 cache or a client-only cache made with the matching
reader fix. An editable World cache with customized language APIs is rejected.

The generator substitutes complete, Host-only modules for language selection
and the local editor preview. The menu does not create a language picker,
the client follows the Host, and opening the game cannot read or save the
World's language preference. Automatic Chinese still uses the game's English
fallback. The paid manifest and all catalog items have the same 15 codes.
The transformer accepts either Traditional Chinese key and rejects conflicting
values before writing. It leaves the editable source untouched.

## Regression checks

Run `python3 tests/seven/paid_source_test.py` to check the real catalog,
both Traditional Chinese forms, mismatches and the separate checkpoint policy.
The following runtime checks require the project's imported private copy,
a fresh isolated profile for each invocation and a valid result marker.

```sh
"$GODOT_BIN" --headless --path "$WORLD" --script res://tests/game_language.gd
"$GODOT_BIN" --headless --path "$WORLD" --script res://tests/game_language.gd -- legacy-preference
"$GODOT_BIN" --headless --path "$WORLD" --script res://tests/game_language.gd -- early-overlay
"$GODOT_BIN" --headless --path "$PAID" --script "$WORLD/tests/seven/paid_language.gd" -- isolated-profile
```

Check `GAME_LANGUAGE_RESULT` and `PAID_LANGUAGE_RESULT` for zero failures. Run
the language and font commands in the root README, then the rendered
`tests/seven/p0_languages.gd` and `tests/seven/settings_locales.gd` checks for
the editable game. The paid check is external to the generated project and
must not ship in its pack.

Native acceptance requires an invited app build without a forced language.
On the editable World, begin with a Chinese context and no saved preference.
Verify English, then explicitly choose Simplified Chinese, Japanese in
settings and Korean in the overlay. After restart verify Korean in both
places. Change the context to Indonesian, return to following it and check
subtitles, pause settings and chapter labels. On the paid client, switch via
the host overlay and verify that no local selection or editor shortcut exists.
Local probes cannot establish hosted permissions or purchase outcomes.
