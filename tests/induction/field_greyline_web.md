# Grey Line browser ride

Use this check on a local export of the first two chapters. It opens a fresh headless desktop Chrome context, enables mobile layout and touch emulation, and serves the client from an ephemeral loopback port. Keep the older [field lesson check](field_web.py) for its original release. The two menus and dial artwork differ.

## Final Web ZIP · RC4

On 2026-12-14, desktop Chrome 158.0.8127.108 on Apple silicon ran the ZIP from `ae57d5a2` in four fresh profiles, one at a time. Each run verified all 15 compressed chunks, loaded the same WebAssembly binary and reported no console errors. The three standard routes saved **91 PNGs and passed 145 checks**. A separate direct start of chapter 2 passed 19 checks and saved seven named screenshots plus 137 compositor samples.

| Artifact | SHA-256 |
| --- | --- |
| `export/灰线末班车-Web.zip` | `9e5c1465eb3d18128abf8f036685045e1d18391c1bdfd64c74b417ebb10ab5f3` |
| Manifest PCK | `54e0a02981bc02dac5c518a45429a6cead957bff937d87a12ada3f1c89433045` |

| Evidence under `tmp/answer/browserQA/` | Viewport and mode | Named PNGs | Checks | Review |
| --- | --- | ---: | ---: | --- |
| `zh04/report.json` | 844 × 390 extended | 47 | 68 | Both station icons worked. The dash arc measured 51 of 72 during the action, then zero on the menu, in the train and after rotation. |
| `en04/report.json` | 640 × 360 controls | 26 | 43 | English loader. The offline game retained Chinese captions and controls. |
| `in04/report.json` | 640 × 360 route with inset request | 18 | 34 | The HUD did not shift in response to the requested browser insets. |
| `direct04/report.json` | 844 × 390 direct start | 7 | 19 | The first input tapped station 2 at (45, 183). The title, train, Skip control and playable foundry appeared without a visible blue block. |

### Direct foundry start

The temporary local driver `tmp/answer/browserQA/cold_foundry.py` started Chrome's PNG screencast before touching station 2. It tapped outside Skip, checked the moving train scene and then tapped Skip. Inspect `direct04/observed/` with `direct04/cast.json` and `direct04/color-review.json`. The baseline menu and HUD contain intentional blue. To look for exposed coolant, the scan selected pixels with blue above 170, more than 42 above red and more than 15 above green.

The 18 samples from `f0028.png` through `f0045.png` contained no matching pixels across the whole image. The central 200 × 200 pixels stayed clear through `f0097.png`, the last sample before play. One near-black transition sample at `f0044.png` preceded the emblem in `f0045.png` and the carriage fade-in. Manual review showed the two lit valve signs, hot furnace and normal HUD in `f0098.png` and `direct_steady.png`. A second check of the standard routes found no cooldown arc in any menu or film. See `overlay-zh04-en04-in04.json`.

The screencast samples visible output and may omit engine frames. This check covers the arrival and initial HUD. It does not measure frame times when a valve opens. Desktop touch emulation leaves physical notch clearance, handset performance and audible mix unverified. The separate quick-melee sequence below was recorded on RC3.

## RC3 results

On 2026-12-14, three new Chrome profiles ran the delivered `export/灰线末班车-Web.zip` on Apple silicon. Desktop Chrome 158.0.8127.108, Python 3.13.15 and Playwright 1.64.1 were unchanged. Each local run fetched all 15 chunks. The three runs produced 91 PNGs and passed 145 checks with zero console errors. Their reports and the supplementary melee run all recorded the same identities.

| Artifact | SHA-256 |
| --- | --- |
| ZIP | `aeb0158b2298d682f1774c0cfc720b709007bfa6019b7ef3eb64700d8693434b` |
| Manifest PCK | `899be80570b924f585eae5f655173ebb0d3820fa7eeb2d486e62407e0c27b744` |

| Evidence under `tmp/answer/browserQA/` | Viewport and mode | PNGs | Checks | Observations |
| --- | --- | ---: | ---: | --- |
| `zh03/report.json` | 844 × 390 extended | 47 | 68 | Both station icons, chapter introductions, rotation, Skip, touch controls, loss of focus, pause and return to chapter 1 passed. |
| `en03/report.json` | 640 × 360 controls | 26 | 43 | The English loading shell worked. The offline menu, captions and controls remained Chinese. English in-game Web coverage remains open. |
| `in03/report.json` | 640 × 360 route with inset request | 18 | 34 | The requested 34 px side and 12 px bottom insets caused no measurable HUD shift. Physical cutout clearance remains unverified. |

In `zh03`, the active arc scored 51 of 72 in `dash.png`. The menus and films in all three runs scored zero. Manual review of `belfry_exit_menu.png`, `foundry_motion.png` and `foundry_film_landscape.png` showed no stray arc on the clock tower railing or train window. See `tmp/answer/browserQA/overlay-zh03-en03-in03.json`. These are desktop touch simulations. The audio observations establish a running Web Audio clock only.

### Quick melee after the final shot

The standard route exercises the movement lesson. A separate touch sequence reached the first fire lesson in the maintenance gallery to check the timing change. Its 25 PNGs and input log are under `tmp/answer/browserQA/strike03a/`, outside the totals above. The temporary local driver `tmp/answer/browserQA/strike.py` reused the ZIP runner and captured the strike for manual review. No save, gameplay state or scene was injected.

1. Enter chapter 1 and skip its opening. Tap fire 23 times at spawn with 231 ms waits. Confirm 1 / 216 in `before_gallery.png`.
2. Push the virtual stick forward briefly, then strafe left until the first fire lesson opens. Let go and tap Skip. In `gallery_fire.png` the firing prompt is visible and the remaining round is still available.
3. Tap fire at (765, 254) and quick melee at (679, 267). The two recorded taps began 51 ms apart. In `swing_00.png` through `swing_02.png` the blade is active and the reload prompt is absent. These frames were captured 206, 329 and 445 ms after the melee tap.
4. The first sampled reload prompt in `swing_03.png` coincides with the firearm HUD and 0 / 216 at 612 ms. `swing_04.png` and `swing_05.png` show the returning rifle and progressing bar. `after.png` shows 24 / 192 and the firing prompt restored. These are sampled wall times. The automated native fixture checks simulation timing.

## RC2 results

On 2026-12-14 three isolated runs of `export/灰线末班车-Web.zip` passed 145 checks with 91 saved screenshots and zero console errors. All three used desktop Chrome 158.0.8127.108 on Apple silicon, Python 3.13.15 and Playwright 1.64.1. Each downloaded all 15 compressed game chunks from the local handler. All three reports identify the same ZIP SHA-256 `23a53eef67313a445e05a10d80887f3f7259aa2530eace604e244c296fa998c0` and manifest PCK SHA-256 `d5c8b1920eeaad7004c6efcef84514e3115510cc3801073755c4e32a03924c15`.

| Local evidence folder | Viewport and mode | Frames | Checks | Manual review |
| --- | --- | ---: | ---: | --- |
| `tmp/answer/browserQA/zh02` | 844 × 390 extended | 47 | 68 | Both introductions showed readable dialogue and returned to the correct level after rotation and Skip. No stale arc. |
| `tmp/answer/browserQA/en02` | 640 × 360 controls | 26 | 43 | The requested English locale applied to the HTML loader only. The menu, subtitles and touch controls stayed Chinese. English in-game layout remains unverified in this offline Web run. |
| `tmp/answer/browserQA/in02` | 640 × 360 route with inset request | 18 | 34 | Both station symbols worked. The HUD stayed at its unpadded coordinates. This run gives no evidence of notch clearance on a physical device. |

Each folder contains the original PNGs and `report.json`. In `zh02`, the visible cooldown arc in `dash.png` scored 52 of 72 samples. The pause tap followed 0.658 seconds after the dash tap. The score dropped to zero in `belfry_exit_menu.png`, `foundry_caption.png`, `foundry_motion.png` and `foundry_film_landscape.png`. Visual review confirmed a clear clock tower railing and train window. Re-scoring all three sets of PNGs produced no menu or film hits. Local score summaries are `tmp/answer/browserQA/overlay-zh01-en01-in01.json` and `tmp/answer/browserQA/overlay-zh02-en02-in02.json`.

The same extended run showed 0 / 216 during automatic reload and 24 / 192 after refill. Two contacts moved the stick and fired. Releasing them stopped the shot count, and a separate camera swipe left it unchanged. The camera exited zoom after a verified tab focus change before the contact was cancelled. The Web Audio clock advanced across all three opening samples. These observations cover local emulated input and rendered chapter openings. They do not certify an audible mix, phone performance or a complete browser playthrough.

## Reproduce

Run from the checkout root with the local Python environment containing Playwright and Pillow. Set `WEB` to the candidate ZIP produced by [the packaging tool](../../tools/field/package_web.py). An extracted directory containing `client` or the client directory itself also works. The archive path adds checks on the packaged launcher and page title and records the ZIP hash.

```sh
export PYTHONDONTWRITEBYTECODE=1
.venv/bin/python tests/induction/field_greyline_web.py "$WEB" --mode route --tag zh-route
.venv/bin/python tests/induction/field_greyline_web.py "$WEB" --mode extended --tag zh-touch
.venv/bin/python tests/induction/field_greyline_web.py "$WEB" --mode controls --size 640x360 --language en --tag en-narrow
.venv/bin/python tests/induction/field_greyline_web.py "$WEB" --mode route --size 640x360 --notch --tag zh-insets
```

Choose a fresh tag for each repeat, or omit it for a timestamp. The default viewport is 844 × 390 CSS pixels at device scale 1. A 1280 × 720 viewport is also available. Pass `--chrome` for an alternate installed Chrome executable. A test invocation uses one temporary browser profile. Service workers and remote page requests are blocked. The ZIP reader streams only the client into a private directory. The launcher must match the checked-in handler, which supplies the WebAssembly MIME type and isolation headers.

## Evidence

Read `tmp/answer/browserQA/<tag>/report.json` alongside the named PNGs. Require a zero exit code, the `GREYLINE_WEB_RESULT` marker with `failures=0`, and review of the limitations list. A failed wait saves its last image. The report records browser and package identity, inputs, elapsed wall time, screen measurements, Web Audio observations and errors. The PCK hash comes from the manifest. The test checks each compressed chunk against its content address and checks delivery of the loader, chunks and WebAssembly. The release pack verifier owns decompression and validation of the full PCK.

| Mode | Observable checks |
| --- | --- |
| `route` | Localized shell, loading artwork, six labels, two station dots. Tap the dots for 1 → 2 → 1 with returns through the pause menu. Require a speaker line, heading and subtitle, moving picture, advancing amber time line and audio clock. Tap outside Skip, then use Skip early. Distinguish the blue station roof from the lit foundry and check the restored HUD and ammunition. |
| `controls` | Adds tap fire, next-weapon label changes, sniper aim control, held zoom and release, blade, return to the original loadout and pause with ammunition retained. |
| `extended` | Adds portrait holds in both films and in gameplay, a focus change during zoom, trigger-only automatic reload, pointer cancellation, simultaneous movement and fire, release, a camera swipe, dash feedback and keyboard pause followed by touch resume. |

The runner sends taps and keys via Playwright and held contacts via Chrome's input protocol. Screenshots supply game observations. It reads the document's loader, focus and isolation status and observes the browser audio graph. It never sets session flags, unlocks chapters, edits the canvas, injects game inputs through script, or opens a real player profile.

## Interpretation

- Desktop touch emulation can demonstrate that an exported game accepts browser contacts. It cannot establish phone performance, thermal behavior, vibration, native multi-touch latency, or audio quality. A running audio clock cannot establish non-silent samples, speech intelligibility or mix balance.
- The loading shell honors the requested URL language. The offline game can retain its source language without a trusted host. Inspect `six_rows.png`, `belfry_caption.png` and `foundry_entry.png` before describing in-game localization. A title-width hint is recorded for triage.
- The optional inset probe requests left and right 34 px and bottom 12 px through Chrome. The engine may receive zero insets. Credit shifted controls only when their recorded positions change. A retained-focus tab switch is reported separately. Neither limitation earns coverage.
- Review the screenshots for clipped glyphs, overlap, speaker identity and the intended next-weapon names. Pixel comparisons test localized changes and geometric cues. This route samples chapter openings and controls. The native pack walkthrough covers progression, endings and saved progress.

## Safe areas on Web

The [Godot 4.7 DisplayServer reference](https://docs.godotengine.org/en/4.7/classes/class_displayserver.html#class-displayserver-method-get-display-safe-area) describes native Android and iOS safe areas. In [4.7.2's base class](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/display/display_server.h#L281) the fallback uses `screen_get_usable_rect`. The [Web implementation](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/web/display_server_web.cpp#L1182-L1190) returns a rectangle starting at zero with [the canvas dimensions](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/web/js/libs/library_godot_display.js#L498-L501). This explains why a requested browser inset can leave the controls in place.

The shipped shell leaves `viewport-fit` at its default. [WebKit documents automatic insetting](https://webkit.org/blog/7929/designing-websites-for-iphone-x/) in Safari's ordinary browser view. Test the actual target browser and embed before adopting edge-to-edge rendering. The current [adaptive canvas policy](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/web/js/libs/library_godot_display.js#L294-L324) fills its window. An embedding page can reserve a safe rectangle for that entire window using [CSS environment variables](https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Values/env). Avoid assuming a fixed physical notch width.

## RC1 negative control

The initial 73 offline assertions used previous captures and tiny archive controls. During the first browser run, a visual defect survived the original automated checks. Keep the initial screenshots and reports unchanged. RC1 ZIP SHA-256 was `bdef060f31c3d1d89fb34175e8ad59b6ea6bcbe2a10344394a1679e978b57c90`.

| Local evidence folder | Frames | Original checks | Review on desktop Chrome 158.0.8127.108 |
| --- | ---: | ---: | --- |
| `zh01` | 47 | 67 | Rejected. The dash arc stayed on the station menu and the train film. |
| `en01` | 26 | 42 | English loader. The narrow game menu, captions and controls remained Chinese. |
| `in01` | 18 | 33 | The inset request was accepted. HUD positions remained unchanged. |

Reproduce with `--mode extended`. Dash, open pause while the cooldown is still active, return to the station selector and tap the second station symbol. Inspect the train window just below screen center. In the 844 × 390 run, the stale ring was centered at (422, 222). The added test counts 72 radial samples with local cyan contrast. It requires 33 hits during the dash and rejects 14 or more on menus or films. The verdict is delayed until the return to chapter 1 so a failure still records the complete transition.

Re-scoring the recorded PNGs gave 61 hits during the dash, 47 in `belfry_exit_menu.png` and 44 each in `foundry_caption.png`, `foundry_motion.png` and `foundry_film_landscape.png`. The other two runs skipped the dash and scored zero throughout menus and films. This isolates the regression from naturally blue scenery. The original reports predate the new assertion.
