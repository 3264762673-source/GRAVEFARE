# Ordered chapter transitions

## Checkpoint

REPLAY owns the isolated APFS test copy at `tmp/checks/CG-TRANSIT-1226/cover-01`. The live project baseline is b7a9473e. Tests use the host engine-cli with bounded timeouts, individual labels and isolated user profiles. Each check exits via its own session. Stop only processes verified against this test root and remove only this copy after checking the retained evidence.

## Decoder

The pilot 20261226-043845-cover-wire02-c8ab sampled the actual 854 × 480 Godot Theora texture in real time. At 0.01983, 0.50711, 1.50374 and 1.97018 s the mean brightness peaks across x 650–689 moved between y 195, 194, 197 and 196. Eleven empty packets did not erase the wire's sway. No master was re-encoded.

The eight-stream [fixed-step sampling record](decode.json) is separate from the real-time measurements. [Unscaled phase strips](phases.png) show one row per film in order. Each row shows main F615 and F645 then tail F0, F15, F45 and F59. Rectangles are 236 × 106 centred at (281,244), (298,427), (670,198) and (404,427). Static controls start at (20,15). The 60 Hz check reads texture pixels after submission in each requested 30 Hz source interval. It records presentation time and wall time separately. Mean and peak absolute luminance differences are in 8-bit units. Both master and separate loop samples put the T34 peaks at y 194 and 197. The B/C cut differences exceed 26 on every pair. The four main-to-tail mean differences are 2.011, 1.334, 1.069 and 0.947. These measurements test selected samples, not every source frame.

## South Yard investigation

Native editor, 1280 × 720, Compatibility on Apple M2, fresh isolated profiles, imported resources available. Driver and OS cache warmth are unknown. Each run entered at the station, then took the actual post-victory route with an isolated policy double. The endpoints are exercised with test-only mission setup. There is no playthrough or account claim.

| Check | Change | Largest render gap | Largest main loop gap |
|---|---|---:|---:|
| [20261226-045012-cover-route01-4fcd](yard-before.csv) | Staged reads, full-depth first draw | 700.997 ms | 701.926 ms |
| [20261226-045123-cover-route02-329d](yard-depth.csv) | Apply the established 5 m covered near pass to the desktop crossing | 505.958 ms | 506.139 ms |
| [20261226-045334-cover-route03-f764](yard-actors.csv) | Start actor draws after the first static draw | 430.770 ms | 431.441 ms |

In the first trace, the main loop resumed at 2.435 s, the former map exited at 2.450 s and the instance entered the world at 2.462 s. The level-loaded callback returned at 2.473 s. The first draw arrived at 3.136 s. In the second trace, 453.631 ms of the long interval elapsed from pre_draw through post_draw. The third trace restores the 120 m lens before the actual full-depth stage gate, with all 15 actor-processing draws. These spans include render submission and possible synchronization. They are not measurements of shader compilation. The middle fixture takes the opposite valve and turnout order. No scene geometry, SDK plan revision or Web budget changed.

### Final scheduling comparison

The final change draws the yard first at 5 m, then at its authored 120 m, then enables the first actor. This only changes scheduling during an ordered transition. [Source measurements and first-three-draw breakdown](yard-comparison.json) use wall-clock post-draw gaps from the initiating press, with nearest-rank P95 and the sum of the complete intervals over 100 ms. Durations are in milliseconds. All runs below completed 15 actor-processing draws at the same final depth.

| Conditions | Max gap | P95 | Sum over 100 ms | Total wait |
|---|---:|---:|---:|---:|
| [Desktop, first actor with full view](yard-actors.csv) | 430.8 | 184.0 | 2179.1 | 4843.5 |
| [Desktop, separate full view](yard-split.csv) | 358.7 | 194.2 | 2273.0 | 4871.9 |
| [Desktop, repeat from launch](yard-split-repeat.csv) | 343.9 | 187.8 | 2262.9 | 4851.3 |
| [Phone layout, actor with full view](yard-mobile-actors.csv) | 528.0 | 253.1 | 2495.9 | 5238.5 |
| [Phone layout, separate full view](yard-mobile-split.csv) | 338.0 | 216.7 | 2016.5 | 4732.5 |
| [First yard load in retry fixture](yard-cold.csv) | 354.7 | 186.3 | 2246.1 | 4828.7 |
| [Same process, admitted scene held in cache](yard-cached.csv) | 47.5 | 27.8 | 0 | 354.4 |

The peak fell in both layouts. Desktop P95 rose about 4–10 ms, total long gaps increased about 84–94 ms and overall wait rose about 8–28 ms in this comparison. The phone layout improved on all four measures. In the repeated desktop trial the initial three draws took 343.9, 289.8 and 187.8 ms, including 294.7, 285.4 and 182.6 ms after pre_draw. Individual render submissions can still visibly interrupt playback. No continuous frame rate is claimed.

## Integrated route

A valid victory and an accepted Next request bind a single player to the existing FieldCover. The saved-wheel restore, late or declined ticket and direct entry retain their original paths. The new player presents the decoded picture before staged reads. Existing loading, scene and surface ownership determine when to lift the cover. The go-ahead requires a full-depth draw, finished actors, stage and warmups, active landscape input and no covering blocker. Only the admitted media is loaded. A skip ends projection and returns to progress. Releasing held actions before control returns also handles input polled outside the GUI. The English and translated amber tally reuses the exact underlying count with a warmup label. The localized percentage and underlying warmup counter measure different work.

The final native runs all used the existing windowed agent mode, actual Launch, mission callbacks, the game's victory and ticket UI, an isolated test admission policy and physical rendering. Each run started with an empty profile, no real account or purchase, and no project changes during execution. The phone cases use the native Android-loading and audio debug flags, safe inset overrides and touch controls. The compatibility driver ran on this Mac. Hardware phones, exported clients, the browser and production telemetry are outside these results.

- [Desktop 1280 × 720](game.png) ran 74 checks under `20261226-051617-cover-final-game-cbd0`.
- [Mobile 844 × 390](mobile.png) ran 86 checks under `20261226-051533-cover-final-mobile-1e33`. High wheel first and the opposite turnout order were used.
- [Narrow 640 × 360](wide.png) ran 86 checks under `20261226-051449-cover-final-wide-8b9a`. Low wheel first.
- The local Theme in Transit.tscn keeps the original panel, borders, margins, fonts and colors. No global theme changes. Earlier [long German labels](long.png) and [portrait rotation](portrait.png) exercise the same layout through serial native loading. Portrait is a window-size fixture.

[Final route results](routes.json) contain filtered journal rows with their original 100 ms units and per-destination measurements. CSVs named after each view and pair, e.g. [mobile-23.csv](mobile-23.csv), contain every covered frame. Times below are milliseconds from the press. Out is the old level exiting, add the new world child, mount the level-loaded callback, ready the first final stage draw and release the first subsequent unpaused process check. Loop is the maximum gap between process callbacks. Moving counts positive presentation-clock steps over covered draws. Actors counts draws when prewarm processing was active. Warm is the final displayed native preparation tally, including other surfaces, canvas and sky as applicable. These counts do not measure Web program links. W measures distance in metres from a fresh movement input after handoff.

| View | Pair | First | Out | Add | Mount | Ready | Release | Loop | Moving | Actors | Warm | W |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| game | T12 | 75.9 | 607.0 | 616.6 | 625.2 | 1699.6 | 1711.0 | 334.7 | 35/37 | 15 | — | 1.49 |
| game | T23 | 39.7 | 2508.6 | 2522.3 | 2532.1 | 4820.4 | 4831.1 | 348.8 | 115/117 | 15 | — | 1.49 |
| game | T34 | 52.8 | 1292.9 | 1305.0 | 1314.4 | 2386.4 | 2396.6 | 359.0 | 79/81 | 15 | — | 1.49 |
| game | T45 | 52.3 | 1859.8 | 1870.9 | 1884.7 | 4663.8 | 4675.1 | 351.4 | 104/106 | 17 | — | 1.49 |
| mobile | T12 | 79.0 | 587.5 | 595.1 | 602.1 | 1761.0 | 1793.0 | 345.7 | 33/35 | 15 | 24 | 1.51 |
| mobile | T23 | 74.8 | 2425.3 | 2436.5 | 2444.9 | 4682.4 | 4704.1 | 337.6 | 71/73 | 15 | 27 | 1.51 |
| mobile | T34 | 81.3 | 1272.5 | 1282.8 | 1290.3 | 2848.6 | 2880.9 | 351.4 | 62/64 | 15 | 25 | 1.64 |
| mobile | T45 | 74.8 | 1793.9 | 1804.7 | 1818.3 | 4420.0 | 4449.4 | 351.4 | 66/68 | 17 | 27 | 1.64 |
| wide | T12 | 81.2 | 584.7 | 592.4 | 599.5 | 1741.8 | 1775.9 | 327.7 | 33/35 | 15 | 24 | 1.51 |
| wide | T23 | 75.0 | 2447.3 | 2458.6 | 2466.7 | 4660.0 | 4683.0 | 333.7 | 72/74 | 15 | 27 | 1.51 |
| wide | T34 | 74.9 | 1228.9 | 1238.4 | 1245.9 | 2821.5 | 2850.5 | 348.1 | 61/63 | 15 | 25 | 1.51 |
| wide | T45 | 80.3 | 1790.8 | 1800.2 | 1811.8 | 4392.9 | 4421.5 | 328.7 | 66/68 | 17 | 27 | 1.51 |

## Failure, input and lifetime checks

The [branch measurements](branches.json) identify each fixture and check marker. They were collected during integration, before the final equivalent in-scene Theme packaging. All listed rendered runs returned zero failures and no engine error or exit diagnostic.

- `retry` (68) held the previous result and button focus during a wrong-type PackedScene read. It recorded one load_error and one failed projection, then the same [victory page](retry.png) led to a successful load. A failed mission and restart did not project. The later stage cache fixture retains only the previously admitted yard after the first visit.
- `branches` (144) exercised back, a bookmark change while choosing, cold restore without F06, explicit start, expired victory during authorization, rejection, another rejection and cancellation, followed by a new successful request. The separate F06 release lasted 1.36 s in both directions. The arrival radio alone never activated the next film.
- `inputs` (86, 1920 × 1080) skipped with T, touch, controller B and left mouse in chapter order. A held forward key, releases and extra triggers did not move, shoot or interact. The caller probes a subsequent movement, step and first action. The closing signal of an unrelated opening, ending or replay could not terminate the active projection.
- `slow` (33) deliberately held the real M4 stager. [Per-frame trace](ambient.csv) ends the main story once, uses three ambient cycles, then switches to plain progress at 30.306 s. Fifty-two submitted seam samples had a peak picture luminance of 0.913–0.916 without a sampled black flash. The first complete draw arrived at 31.285 s with control at 31.296 s.
- `fault` (79) used only copy-local changes, removing T12 and truncating T23 to four bytes. T34 stopped after a visible frame, T45 before the first frame. Both stalled streams yielded to [ordinary progress](progress.png) at the two-second watchdog, preserving the input hold. All four destinations became playable. The copy's media was restored and its nine hashes were compared with the project.
- `focus` (33) rotated the check window and delivered app, window and suspension notifications to the game-owned controls. Returning the app alone could not unlock a prepared scene while the window remained inactive.
- `handoff` (24) disposed of a real launch during projection while its successor was waiting to mount. Stale focus, state and close messages could not reset the new controller. The first movie recorded start, first and close. The new launch started a mission, and terminal quit suppressed late writes. No SDK internals were read.
- German serial preparation (86) tested long labels on the narrow window. [Campaign checks](checks.json) include the normal 212 and cold 223 checks, each with 15 movie records across the two original openings, ending, replay and T23. The seven and eight ready observations keep the original denominators. Metrics are local with no reporting destination. The changed observer SHA-256 is `5e1856bd822637cd52df7e5e8ba7cb3c93ecf3fdacbd91a85a9f8afa6a401119`.

## Verification and reproduction

Use the installed engine-cli in a private, imported copy with bundled WebRTC and isolated profiles. Run `check run --project <copy> --script <copy>/tests/seven/transit_cover.gd --realtime --resolution <width>x<height> --timeout 220 -- <args>`. The args in routes.json and branches.json identify the exact fixtures. For `case=fault` set up the two malformed inputs above only in an expendable copy. For the decoder use `tests/seven/transit_decode.gd` with `--fps 60 --resolution 854x480`. The independent wire pilot uses `--realtime -- --pilot`. The campaign tests use `tests/seven/campaign_metrics.gd` with `--realtime -- --language=zh`, optionally followed by `cold`.

- [Checks and hashes](checks.json) cover the final candidate and the separately projected diagnostic. The Godot 4.7.2 import passed. The engine compiled 1,936 scripts, including the syntax-only Web probe, without errors or project changes. An earlier probe attempted PackedFloat32Array.max(), which this engine lacks. A scalar scan fixed the error. The offline formatter and linter processed the three new game/test scripts, while offline API build remains incomplete because bundled WebRTC lacks extension metadata. No generated API substitute was used.
- The UI audit returned to its existing 364 errors and 174 warnings. The full 538-finding scan had no violation in the new scene or script. This does not clear legacy work.
- The new `transit.warmup` catalog key follows all 15 languages in `after.replay`. System fallback was disabled in the font probe. The 75 translated strings for five displayed keys had zero missing glyphs in 1,295 characters. Forcing an English override on the legacy multilingual fixtures initially produced 50 and 5 failures by pinning their language. Both passed without the override as specified by the README. The 103 localization checks and font layout printed zero failures. The legacy probes do not emit the CLI JSON envelope. The wrapper reports no_result, while the three corrected engine processes exited zero with their own successful markers. The locale fixtures also emitted existing unsupported-language fallback warnings.

## Web-only projection for the integration owner

[transit.gd.in](../../../../tools/field/benchmark/transit.gd.in) stays outside playable code. In a dedicated Web benchmark copy only, use a clean isolated browser profile, copy it to `res://bench_transit.gd` and append `TransitProjection="*res://bench_transit.gd"` to that copy's autoload list. Keep the normal main scene and do not install the other benchmark autoload or ticket substitute. No new startup argument is needed. The probe checks Web, node and configured path, individual sample times, texture sizes, moving luminance and wire rows, plus the free M1 result to M2 projection with actual loading and counter overlap. It distinguishes program and surface counters, stops after that transition and emits one line prefixed `WEB_PROJECTION_RESULT ` with JSON. The wall limit is 300 s while frames run. The two shipped button signals exercise game logic without browser gesture simulation. This diagnostic is syntax-checked here. Browser decoding, exported byte equivalence, actual input gestures, Web limits and removal of that separate private copy belong to the integration owner. Nothing was exported or published by this task.

## Retirement

All owned sessions ended. The source and test hashes, restored media and three retained captures and their twelve traces matched the isolated files. A path-scoped process check returned no live PID. The sole registered APFS copy `tmp/checks/CG-TRANSIT-1226/cover-01` was removed and its absence verified. The creator's preview, saves and global settings were not used or changed.
