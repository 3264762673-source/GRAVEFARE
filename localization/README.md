# Last Train Out language selection

## World and paid client

Both builds use the SDK host language and change signal, including Simplified
Chinese (zh) and Traditional Chinese (zh-hant). They share the 15 languages
declared in the manifest. Neither reads nor overwrites old game_language.cfg
files. Use the host overlay to switch or launch with -- --language=ja for
local preview. Game code must never call i18n.set_language(). Only isolated
tests simulate the host with that entry point.

GameText forwards text requests to SDK i18n.text. English defaults come from
localization/messages.json for legacy dynamic calls. Keep English text at
call sites meaningful for missing resources. Preserve all named placeholders.
The menu and project theme prioritize bundled JP, TC, KR and Thai faces
according to the SDK language. The game leaves the global Godot locale
unchanged, including when the host changes languages during play.

`tools/mercer/prepare_paid.py` stages an independent client-only project under
`tmp/`. It checks the 1.5.30 release and original upstream language scripts.
Use an upstream 1.5.30 cache or a client-only cache made with the matching
reader fix. An editable World cache with customized language APIs is rejected.

The generator substitutes the local editor preview. The transformer accepts
either Traditional Chinese key and rejects conflicting values before writing.
It leaves the editable source untouched.

## Regression checks

Use an imported private copy and isolated player profile per run. Quick checks

```sh
python3 tests/seven/paid_source_test.py
engine-cli check run --project "$WORLD" --script "$WORLD/tests/game_language.gd" --headless --label game_language
engine-cli check run --project "$WORLD" --script "$WORLD/tests/game_language.gd" --headless --label game_language_old -- legacy-preference
engine-cli check run --project "$WORLD" --script "$WORLD/tests/localization_test.gd" --headless --label localization
```

Check GAME_LANGUAGE_RESULT and TEMPLATE_I18N_RESULT for zero failures.
Full rendered checks use tests/seven/p0_languages.gd, settings_locales.gd
and radio_matrix.gd. Run tests/seven/paid_language.gd externally against
the staged paid project with user argument isolated-profile. Do not include
the test in the pack.

Native acceptance requires an invited app build without a forced language.
Switch from zh to ja to ko and back with the overlay while settings,
subtitles and chapter labels are visible. Verify the active page and
progress remain intact. Check the paid build has no editor shortcut.
Local probes cannot establish hosted permissions or purchase outcomes.
