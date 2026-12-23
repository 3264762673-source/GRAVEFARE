# GRAVEFARE language selection

The project uses a **local SDK 1.5.12 variant**. The base is commit
`c019c96476f88de0ca9d489d556e579b9b29bd89`. Only the two localization
scripts in the locked SDK differ from that release. The native overlay
entry point follows the `i18n.set_language(code) -> bool` contract from
1.5.24. Its stock implementation cannot distinguish choosing the current
language from a passive update and cannot resume following the host.

- The native overlay calls `i18n.set_language`. The game picker calls
  `GameText.select`. Both update the SDK selection. The last choice wins.
- `i18n.selection_changed` reports explicit changes even if the host code
  is unchanged. `GameText` saves that choice and refreshes game UI once.
- Host context updates are retained during a manual override. Clearing
  the selection immediately follows the latest context. Only automatic
  Chinese maps to English. Studio's native `--language` pins the context.
- The catalog and manifest use `zh-hant`. Existing `zh-TW` saves still load.
  The local extension supports Romanian (`ro`), which the published
  1.5.24 host list omits. Check whether each target app lists it.

## Upgrade and verification

Keep these extensions or migrate to equivalent public events before
replacing the SDK. A stock SDK update would remove `selection`,
`select_language` and `selection_changed`. Verify the CLI lock after
any upgrade. Run `g2-test game_language` and `g2-test seven/p0_languages`
in fresh profiles. The latter also runs as a desktop Godot script with
`CHECK_OUT` pointing to a screenshot directory.

Native acceptance still requires an invited app build without a language
argument. Start with Chinese app language and no preference. Verify English,
then explicitly choose Simplified Chinese in the overlay. Choose Japanese
in settings, Korean in the overlay, and restart. Check Korean in both
places. While manual, change app language to Indonesian and verify that
returning to follow immediately displays Indonesian. Check the overlay
list and the active subtitle, settings and chapter menu on every switch.
