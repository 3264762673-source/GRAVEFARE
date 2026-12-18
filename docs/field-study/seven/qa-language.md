# Seven · English text audit

**Scope.** Source review on 14 December 2026. Line numbers refer to `6a9c076a`, before the English integration. The review followed the two Grey Line buttons through the shared HUD, journal, death screen and chapter reports. The original campaign and hidden classic menu use different paths. The follow-up used isolated headless checks. Rendering and export verification remain separate.

## Findings before the changes

| Risk | Source | What to check |
| --- | --- | --- |
| High · initial language | `localization/messages.json:3`, `client/session_root.gd:23–28`, `project.godot:42` | The baseline declares Chinese source text. The SDK uses each calling default before receiving a language and when the requested language equals the source. Godot's locale and font preparation do not change those defaults. Check a clean launch with no arguments, an explicit English launch, and Web before and after host context. See the [installed language contract](../../../addons/gamewave_sdk/docs/i18n.md#language-and-lifecycle). |
| High · loader and distribution | `tools/field/web_launcher.py:44–60`, `web/loading.html:139–142`, `tools/field/greyline_contents.py:3–8` | The launcher explicitly requests the Chinese loading page. Its terminal messages, the edition title and the chapter guide also use Chinese. The guide identifies the original audio as Mandarin. Check the extracted archive, including failure messages and the shortcut name. The query controls the shell and the host controls game language. |
| High · window and archive names | `project.godot:13`, `web/loading.html:6`, `tools/field/package_web.py:27,48–81,213–222`, `tools/field/package_macos.py:28–47` | The project name appears in the shell template. The Web packager rewrites the browser title and both packagers supply their own instructions. Inspect the native title and Web tab separately. Preserve access to the existing settings path in `game/hud/game_settings.gd:11` if changing the project name. |
| Medium · late language selection | `game/hud/pause_menu.gd:20–26,65–112,141–152`, `game/game_root.gd:511–526`, `game/v2/menu/v2_main_menu.gd:170–173,197–209`, `game/v2/menu/v2_mission_select.gd:135–141` | Pause and settings build once. Reopening settings syncs values only. Continue and Mission Select retain already translated mission names. A delayed change can leave old labels beside refreshed headings. Test an existing save and check the selected row, sliders and mission names after the change. |
| Medium · Foundry route warning | `game/d54/m2_foundry/foundry_cut_mission.gd:417–430`, `game/core/game_state.gd:135–136`, `game/hud/hud.gd:837–841` | The baseline lacks `d54.m2.route`. Closing the low valve and reaching the high valve without crossing the deck triggers the warning. The original campaign displays the notice. Grey Line filters the entire `d54.m2.` notice family and uses its own guidance. |
| Medium · original campaign only | `game/d54/m2_foundry/D54Foundry.tscn:1446,1454`, `game/d54/m2_foundry/coolant_valve.gd:11`, `game/d54/m2_foundry/foundry_cut_mission.gd:185–196` | The translated action and progress templates insert the valve's raw Chinese display name, including when paused. Grey Line already resolves both names with `rail.high` and `rail.low` in `game/greyline/foundry/field_foundry.gd:55–67`. |
| Low · separate legacy paths | `game/v2/cutscene/cutscene_player.gd:17,59,107`, `game/v2/cutscene/CutscenePlayer.tscn:45`, `game/game_root.gd:849–867` | The legacy movie prompt uses a bilingual constant during playback. The two Grey Line chapters use their own Skip control. |
| Low · hidden classic menu | `game/hud/menus.gd:43–80,282–285,297–305,395–400`, `game/hud/chapter_card.gd:30–34`, `game/level/key_token.gd:50–51`, `game/level/door.gd:93–97`, `game/level/objective_state.gd:52–54` | Classic chapter titles, descriptions, themes, ledger titles and key colours pass raw Chinese strings into the UI. The normal front menu hides classic mode. |

## Coverage in the two Grey Line chapters

- **Boot and menu.** The Chinese scene previews in `game/v2/menu/BootVeil.tscn:163,182` and `game/v2/menu/V2MainMenu.tscn:246–537` are replaced during setup. `boot_veil.gd:14–22` and `v2_main_menu.gd:77–78,197–218` refresh them on language changes. The first two buttons load the field scenes through `game/game_root.gd:52–53,603–617`.
- **Dialogue.** All 32 line IDs, three speakers, ten headings and five Foundry hints had English entries. The source strings in `game/induction/last_train_story.gd:23–98` flow through `game/induction/orders.gd:724–732,747–762` and `game/seven/dialogue/radio_strip.gd:139–156,313–315`. The live player and the replay both use the beat's stream at `orders.gd:808–810` and `radio_strip.gd:329–330`. Check the actual audio in both places after replacing recordings.
- **Gameplay.** Checked all 52 title, line, touch and desktop lesson keys, six action confirmations and 15 equipment labels. See `game/induction/orders.gd:25–45,260–277,531–581`, `game/induction/field_controls.gd:33–49,115–133` and `game/player/touch_controls.gd:182–185`. The two missions supply localized live objectives in `game/induction/field_mission.gd:189–210` and `game/greyline/foundry/field_foundry.gd:188–291`. The journal reads the current objective while paused in `game/seven/quest/quest_log.gd:137–236`.
- **Results.** The chapter report fills the title, totals, seed and buttons through `game/induction/epilogue/field_epilogue.gd:28–44`. Extras and death details use `game/hud/menus.gd:769–811,823–901`. The portrait caption updates at `game/seven/arrival/turn.gd:26–36`. No independent Chinese label assignment surfaced in those field report paths.

## Catalogue and font checks

The baseline contained **1,014 keys**. Of these, 925 had English strings and 89 lacked English. No existing English value contained Han characters. The local handoff `tmp/seven/english/missing.json` supplies the 89 missing strings. All named placeholders matched the other supplied languages. There were no plural records. The handoff leaves the source language, existing translations, dialogue, edition, fork and turn keys intact.

The call-site review identified another **66 keys** absent from the baseline. These include one Foundry warning, five older V2 messages and 60 keys in the separate M6–M9 scenes. The original campaign lists only five missions at `game/v2/campaign/campaign.tres:6–49`. The local files `absent.json` and `absent_zh.json` in the same folder pair English with the original calling defaults. Six M7 notices already pass translated strings into an outer notification. The handoff translates the inner keys once.

The combined candidate had 1,080 strings and 95 distinct printable characters. Both Noto Sans SC and Noto Serif SC mapped all 95 in their bundled font tables. Cormorant Garamond lacks the check mark. ZCOOL QingKe HuangYou lacks the middle dot, three arrows, diamond and check mark. `ui/ui_style.gd:20–27` declares the Noto fallbacks. All four font and OFL files matched the hashes in their respective `font.json` records. Both client include filters cover the catalogue and font licences in `export_presets.cfg:7,31`.

## Follow-up and evidence

The cutscene now resolves `v2.cutscene.skip` on setup, playback and a language change. The proposed English and Chinese texts are in `tmp/seven/english/extra.json`. Pickup notices, objectives and doors share the token colour lookup. Both valve prompts and active or interrupted progress lines resolve their names when displayed. The pause menu refreshes labels and quality options on the existing controls. The mission selector and hidden classic chapter descriptions remain separate from these changes.

An isolated Godot 4.7.2 headless fixture switched Chinese → English → Chinese → English. It exercised both key colours and both valves at 35%, including the paused state. It also checked the cutscene prompt, open settings page, keyboard focus, quality selection, field of view and checkbox state. The fixture used a temporary catalogue with the single new skip key. The project catalogue remained untouched by this review. The local logs are under `tmp/seven/english/language-check/`.

| Check | Result |
| --- | --- |
| Local fixture `probe.gd` | `SEVEN_LANGUAGE_REVIEW checks=107 failures=0` |
| `tests/localization_test.gd` | `TEMPLATE_I18N_RESULT checks=83 failures=0` |
| `tests/font_layout_test.gd` | `FONT_LAYOUT_TEST failures=0` |
| `tools/check_fonts.gd` with the English candidate and both skip strings | `FONT_CHECK missing=0 checked=34266` |

**Remaining evidence.** Run the [project localization and font checks](../../../README.md#language-and-fonts) on the integrated text. Inspect the first visible frame in each exported client, the narrowest menu and settings view, both valve orders, a checkpoint return, radio replay, a death and both chapter reports. Include the scrollable rows and portrait rotation prompt. Static coverage cannot establish clipping, line wrapping, audio language, text embedded in artwork or the contents of an exported pack.
