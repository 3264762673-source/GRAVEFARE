# After Two Taps · replay checks

## Scope

The new entry is [AfterTwoTaps.tscn](../../../../game/induction/epilogue/AfterTwoTaps.tscn). Standalone use opens a poster with a single play action. A fifth Grey Line win exposes [ReplayButton.tscn](../../../../game/induction/epilogue/ReplayButton.tscn) on the existing report. [field_epilogue.gd](../../../../game/induction/epilogue/field_epilogue.gd) instantiates it directly before Retry and fixes the wrapping portrait hint on the same report. [menus.gd](../../../../game/hud/menus.gd) supplies the existing CampaignScore reference. [after_two_taps.gd](../../../../game/induction/epilogue/after_two_taps.gd) loads the OGV on activation only. The report, campaign, chapter progression, ticket and settings retain ownership of their own state. The source FieldEpilogue.tscn stays unchanged.

The approval applies to the local 849-frame print linked by [the media receipt](../replay-media.json). English and Chinese text and cue boundaries were checked against both original subtitles including line breaks. The 15 after.* catalog entries supply 225 values in 15 supported languages. Existing catalog entries match the baseline. The report and film use the installed language signal. No new language selection, saved state or gameplay parameters are introduced.

## Verification

The check launched the actual client in an isolated local profile. The existing night ticket fixture admitted chapter five. It invoked Mission._finish() and skipped Orders 53 through the chapter’s own skip path. Completion, the paused win report, drawing, input and audio playback all ran in the game. The zeroed combat figures reflect that fixture. Other win and loss cases used report payloads. This is a targeted integration check. Full combat traversal, hosted admission, loudspeaker sync, browser, device and export tests remain outside these results.

Final Godot import 20261226-014429-import-9b2c returned ok. Script check 20261226-014348-scripts-0ab8 loaded 1,914 scripts with no failures or changed files. The two new scripts passed offline formatting and lint. The project API stage remained incomplete because the pre-existing WebRTC extension supplies no class metadata. The UI scan stayed at 364 project-wide errors. Its 174 warnings include one new W3 for the existing Grey Line UiKit theme. This project has no addons/gamewave_ui kit. No replacement or SDK changes were made. A separate template session-language test can fetch remote bold fonts, so the offline check instead verified the actual controls and 225 translated strings with system glyph fallback disabled.

The clone used the local WebRTC archive and current renderer. All changes and both generated UIDs matched the working project by SHA-256. No command changed the creator preview or personal saves. Each rendered run used engine-cli check run, --realtime, the script linked below and a 1280×720 initial window. --phone resized the live window to 844×390 with emulated touch and safe insets. --missing used a disposable copy with only its OGV withheld. The source OGV remained in place. All runs below reported passed, no errors, no exit diagnostics, no changed project and no warning lines.

[Check script](../../../../tests/seven/transit_replay.gd) · [Terminal report](terminal-zh.png) · [English opening](opening-en.png) · [Hold](hold-zh.png) · [Glance](glance-zh.png) · [Phone return](return-phone.png)

### Engine log excerpts

```text
Godot Engine v4.7.2.stable.editor_host.custom_build - https://godotengine.org
OpenGL API 4.1 Metal - 90.5 - Compatibility - Using Device: Apple - Apple M2
20261226-014444-transit-replay-final-en-bd4e  TRANSIT_REPLAY_RESULT checks=169 failures=0
20261226-014541-transit-replay-final-zh-0944  TRANSIT_REPLAY_RESULT checks=169 failures=0
20261226-014639-transit-replay-final-phone-f449  TRANSIT_REPLAY_RESULT checks=169 failures=0
20261226-014754-transit-replay-final-missing-4deb  TRANSIT_REPLAY_RESULT checks=31 failures=0
```

Replay was opt-in with Retry focused and Next hidden only on the terminus. Chapters 1 through 4 retained Next. Death, failure, campaign results and unrelated wins had no entry. The same report kept its payload, pause, settings, chapter, score playback object and admission history. Keyboard, left mouse and screen touch skipped the film without activating Retry or Menu beneath it. Repeated activation and key echo were ignored. Switching language while playing updated the current cue in place. The widest replay label was German. All 15 localized action rows fit the safe area. Removal, natural end, menu replacement and simulated decoder stoppage released the stream. An already paused score stayed paused. Missing media hid the action and disabled standalone projection with a translated explanation.

### Picture and sound

The original file runs for 28.300 s. The 11 source intervals match both subtitle files exactly. Captions follow the player clock. The hold sample falls within frames 553–566 on the original 30 fps grid. A second image checks the turn. The last column records the wall-clock interval between activation and return in the test environment.

| Language and viewport | First image (s) | Hold (s) | Glance (s) | Closing image (s) | Elapsed (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| en (1280, 720) | 0.017 | 18.616 | 20.111 | 28.255 | 29.565 |
| zh (1280, 720) | 0.017 | 18.611 | 20.104 | 28.259 | 29.583 |
| zh (844, 390) | 0.017 | 18.610 | 20.104 | 28.255 | 29.554 |

All starts and clears below are in milliseconds. A zero cue means the prior caption cleared.

```text
en (1280, 720)  1@16 0@3444 2@3806 0@6336 3@6380 0@8203 4@8991 0@10790 5@10912 0@12200 6@12794 0@15585 7@15762 0@17587 8@18298 0@19769 9@19898 0@21934 10@22301 0@25184 11@26494 0@28300
zh (1280, 720)  1@16 0@3442 2@3802 0@6343 3@6384 0@8200 4@8993 0@10794 5@10913 0@12206 6@12802 0@15595 7@15756 0@17582 8@18293 0@19761 9@19904 0@21933 10@22304 0@25189 11@26495 0@28308
zh (844, 390)  1@16 0@3442 2@3805 0@6359 3@6392 0@8200 4@8991 0@10790 5@10904 0@12203 6@12798 0@15581 7@15756 0@17580 8@18292 0@19768 9@19890 0@21920 10@22311 0@25181 11@26486 0@28309
```

The test measured the Voice bus in memory without retaining audio. The four contact windows at 6.38, 7.39, 26.48 and 27.49 s all contained peaks on the mixer clock. No meter samples were dropped. In English the left-channel peak amplitudes were 0.571, 0.634, 0.539, 0.636. At player time 28.3 s the 44.1 kHz Dummy mixer had reached 26.657 s in that run. A hard wall-clock cutoff could lose the last response. The player therefore uses the native finished signal and holds the last picture while the device drains. An earlier diagnostic with the same player bytes, 20261226-014153-transit-replay-long03-8960, showed the closing hand still displayed at 28.808 s, after its subtitle cleared. The observed difference between the Dummy and video clocks prevents a claim of device-level synchronization.

### Handoff

Local scene card `cg-after-replay` was issued once as version `eed7b399-99dc-4a56-8018-44331102f2a5` with the verified 18.611 s Chinese frame. All check processes exited. The dedicated `tmp/checks/CG-TRANSIT-1226/replay-test` copy was removed and its absence verified.

### Matched SHA-256 digests

```text
378399d481a094c52b6bb1de3fc1cf4b71299c2f85253272c3a56221709c3fa6  game/induction/epilogue/after_two_taps.gd
74f1801d04fd5d05fb5afed783ca35de6d2ea0ca89d3c41a04cda575d460743f  game/induction/epilogue/field_epilogue.gd
36024d764e58a7bd6c784466b051dec994bc332c5103c5ec6e9937a87d0545ab  game/induction/epilogue/AfterTwoTaps.tscn
0e736ffd3866a11b6ec97c79df993362d0373cbfcf81ddcfd8135f1ff2a600d3  game/induction/epilogue/ReplayButton.tscn
cddab67ecf5c4dec236a2f6d575894c44e928e3d7a574cddf0e02bd9e1c85333  game/induction/epilogue/after_two_taps.gd.uid
a95bbb964a57ce31babd1ea33181ba442a5719d524475d7e72ffce645cc33c0c  game/hud/menus.gd
2102c3045a08309ad2ca2c9efb49a543d7c2730c1e3ebb0f51afb7dcd40bd42c  localization/messages.json
49f3313ff12da101730b53a72b4de0c31c06ce49f63a087ef8debbcbf4628c8d  tests/seven/transit_replay.gd
b07054208b4fb3bf1d9a9ccb091addcdde2e87851e1842bfc236e429c64fb609  tests/seven/transit_replay.gd.uid
7167135ab48e1a26870335119e4cb1f2bd1cb76630d60339a50da1d7fb2035a1  assets/client/greyline/cinema/after_two_taps.ogv
6c325c753927bf53531e9f541b2a4a1bf3c96a3876c83f8fdc11eef05c88db2c  game/induction/epilogue/FieldEpilogue.tscn
```
