# Grey Line client-pack checks

The [RC4 delivery check](#rc4-delivery-check-on-december-14-2026) covers both current archives and both routes through the pump room. The [RC3 comparison](#last-contact-at-the-station) records the correction to the melee hint observed in RC2.

Run this check from an imported project with the same Godot build used to export. Use a new tag for every attempt. Evidence goes under `tmp/answer/packQA/<tag>/<client>/`. Point the release argument at the private release directory containing the manifest and both client packs. The checks write only to test homes. They do not export, publish or patch any client.

```sh
.venv/bin/python tools/field/greyline_pack_check.py source-full --source
.venv/bin/python tools/field/greyline_pack_check.py client-full --release "$RELEASE"
.venv/bin/python tools/field/greyline_pack_check.py client-existing --release "$RELEASE" \
    --cases play --profile legacy --lang en --order low_high --cuts skip
```

Each client starts inside an empty working directory with its own HOME. The launcher copies the transitive test-only GDScript dependencies beside it, adjusts the test profile guard to that private directory and rewrites only test-to-test imports. Game scripts and assets still load via the active game's resource namespace. The full walk checks for both the edition inventory and the absence of source-only files. Keep the report with the fixture hashes, pack SHA-256, per-process arguments, result and log. Both the process return code and a matching result marker must pass with clean diagnostics. A fresh engine process checks the save after the last stop.

A normal walk uses real menu taps, player movement and the two normal victory paths. There is no artificial health, enemy, position or mission-state change on that path. The separate checkpoint and recovery cases deliberately place the player at test locations, cause deaths and use the recovery menus. The controls fixtures also stage specific input and combat conditions. Keep these results separate from completion counts. The native runtime can validate Web PCK contents. Browser input, phone performance and hosted acceptance require separate visits.

## Interpretation

Use Python 3.11 or later and set `GODOT_BIN` or pass `--godot`. The default is an 844 by 390 Compatibility viewport with a private profile, Chinese captions, touch menu input, seed 54, the complete story and the high valve first. The English legacy run creates a synthetic unlocked profile in its own directory. It visits the original foundry before and after the new route, skips the story, opens the low valve first and retries at the second report. The two chapters use the existing scripts for player movement and action decisions. A launcher case can run against just one client via `--client web` or `--client macos`.

| Selection | Method |
| --- | --- |
| `play` | Observe real menu selection, first report, double tap into the second chapter, both checkpoint sequences and return to menu. Compare saved settings and unlocks after a process restart. Sample live hands and props, all four actor rigs, their active gestures, UI targets, sound events, active score tracks, caption glyphs and sighted carriage or hall assets. |
| `quay` | Tap both menu entries at the station symbols, retry with the real pause layer and check return visuals and focus. |
| `checkpoints` | In separate runs for both valve orders, step away from a wheel, resume it, force two deaths and take the checkpoint buttons. Check traversal and door timing. |
| `actions`, `gestures`, `buttons` | Exercise live controls with staged supplies or opponents. Specify `--cases gestures buttons` to check those gestures and buttons in both chapters. |
| `recovery` | Collect all 24 supply placements, cycle 12 inventory previews, then exercise the four deferred restores. |

The default walk uses a fixed 30 Hz render clock. Controls and recovery use a fixed 60 Hz render clock because the shortest input probe explicitly waits 20 physics steps for 16 preparatory draws. A 30 Hz fixture attempts to skip too early. Use `--realtime` to run the normal walk with a 30 fps ceiling. PNG readback and frequent state inspection still affect timing. Use the separate performance rig for frame metrics. Dummy audio permits observing streams, routing and cue timing. Listening requires rendered footage or a device. Headless runs are diagnostic only. A dummy material error during a passing headless result still invalidates that attempt.

## Delivery integrity

```sh
.venv/bin/python tools/field/greyline_pack_check.py delivery --release "$RELEASE" \
    --artifacts export --hashes-only
```

The archive-only invocation checks the release manifest and both client hashes, streams the app pack inside the native ZIP, checks the local app and inflates the Web archive's chunk sequence. A digest mismatch, trailing bytes, invalid chunk or missing component fails the check. To bind the same test to gameplay, supply `--artifacts export` without `--hashes-only`. Use `--name` to choose a non-default packaging prefix. A passing archive-only marker is evidence for byte identity and does not assert that a scene ran.

## Source rehearsal and controls

On December 14, the local `sourceF` run started at `affcd4ee927ba1511740cdccf5a3e429656e0b2b` with other artists working in the same checkout. It is a source rehearsal. Use immutable client-pack hashes to identify a shipped candidate. The rehearsal used the M2 Compatibility renderer, 844 × 390, Chinese UI, a fresh profile, all story cues and high first. Its local report is `tmp/answer/packQA/sourceF/report.json`, SHA-256 `825f7666944b14e179c3b4de85fda7094072cda70173025762091fbce414c7d0`.

- All eleven processes completed in 295.65 seconds, with 1,164 passing assertions. These include repeated checks and are not unique features. The story walk accounts for 350, the restart 4, the menu 214, the two checkpoint routes 88 and 91, the isolated action probe 50, recovery 181, the two gesture cases 36 each and held controls 57 each.
- The walk retained 98 frames and observed 30 voiced captions, 29 required resources, all four live actor rigs and both distinct mission identifiers. Six profile comparisons passed. Sixteen of the 28 environmental placements responded during that route. The probe recorded their count separately from the 13 available mechanism types.
- Earlier source diagnostics exposed a 30 Hz fixture timing error and a concurrent unresolved touch-control script. The 60 Hz targeted fixture and a subsequent uninterrupted full run passed. A headless walk reported a dummy renderer material error despite a success marker. The launcher rejected that run.
- The previous Night Watch macOS client was a useful negative control. Its PCK loaded the standalone action fixture and passed 50 checks in a private home, then the Grey Line preflight correctly rejected 13 missing resources in a separate launch. Its Web archive's 13 compressed chunks and both native copies reconstructed the prior release's hashes. Neither old-client result is acceptance for Grey Line.

## RC2 delivery check on December 14, 2026

Both runs used `export/greyline-rc2` World 0.1.0 with game revision `5da81c9d`. The test checkouts were `2c1040da` and `76e16258`. The only commits between the game and those test revisions changed browser checks or their documentation. Both runs read the same manifest and the same PCK bytes. The launchers did not export or write the release. Use the actual file hashes below when comparing a later build with the same version string.

```sh
.venv/bin/python tools/field/greyline_pack_check.py clientFull \
    --release export/greyline-rc2 --artifacts export
.venv/bin/python tools/field/greyline_pack_check.py clientLegacy \
    --release export/greyline-rc2 --artifacts export --cases play \
    --profile legacy --lang en --order low_high --cuts skip
```

| File | SHA-256 |
| --- | --- |
| Release manifest | `ddedeaef1d3c1189333927cf9df37762bc7067a4313150cab8e70d866158fe16` |
| Web PCK, 137,260,416 bytes | `d5c8b1920eeaad7004c6efcef84514e3115510cc3801073755c4e32a03924c15` |
| Web ZIP | `23a53eef67313a445e05a10d80887f3f7259aa2530eace604e244c296fa998c0` |
| macOS PCK, 152,547,148 bytes | `5e801081884b887ad0a8c8473d875f94e7239338f21c3c804c91fa52474a8781` |
| macOS ARM64 ZIP | `e2dfa0ea771379e50083f12f1776ba0f85539433b3794a507a0c03bc58099963` |
| `tmp/answer/packQA/clientFull/report.json` | `3d5659ebe20ee47f7f11918752f78e3c81c6b720790cceaf5db7355d81123e05` |
| `tmp/answer/packQA/clientLegacy/report.json` | `d28c246ddea307dba0b137d9d3462e31b11e993e6f2c80c498fd946b9c43a804` |

All 15 Web archive chunks passed their size and SHA checks. Inflating them in order produced the same hash as the tested Web PCK. The native archive's PCK and the PCK inside the local application each matched the tested macOS PCK. After both suites, a second pass over the 28 process logs and result files verified the report hashes, exact success markers, and absence of warnings, errors and leaks. Two seed-only processes were headless. The other 26 rendered under the native Godot 4.7.2 Compatibility renderer on Apple M2. See the [browser checks](field_greyline_web.md) for actual browser input.

| Suite | Checks per PCK | Both PCKs, elapsed | Evidence per PCK |
| --- | ---: | ---: | --- |
| `clientFull` | 1,186 passed | 527.82 s | 11 processes, 98 walk frames, 6 profile comparisons |
| `clientLegacy` | 353 passed | 132.74 s | 3 processes, 47 walk frames, 9 profile comparisons |

Each client completed both ordinary walks with no player deaths. The fresh Chinese run saw 13 station beats, foundry beats 20, 21, 23 and 24 and the expected 30 voiced captions. Both packs yielded 44 and 31 defeated enemies respectively. The English skip run saw 20, 22, 23 and 24, with 44 and 30 defeats. It replayed the second chapter and reopened the original foundry. After process restart the fresh profile still had one unlock, initial armour and no best times. The seeded profile retained three unlocks, armour tier and read tier three, training complete and the two original best times of 287.25 and 340.5 seconds.

The full suite's counts per client were 354 for the walk, 4 for restart, 228 for the quay, 88 and 91 for both staged checkpoint branches, 50 for actions, 181 for recovery and 37 plus 58 for each chapter's gesture and held-button cases. The legacy run had one seed check, 348 for its walk and four for restart. These are per-process assertions. The separate forced deaths exercised actual recovery controls. The ordinary walks used no teleport, invulnerability or simulated completion.

Each full walk resolved 33 edition resources. The live station and foundry tracked all four skeleton modifiers with multiple gestures and nonzero pose strength. The station route activated 16 of 28 placements, drawn from 13 available mechanism types. Under `clientFull/<web or macos>/`, inspect `actions/execute_prompt.png`, `actions/rail_scope.png`, `quay/dash1.png`, `quay/film2.png` and `quay/returned.png`. Both chapters show the dash cooldown in play. The cut, pause and menu checks confirm it is hidden there, with the ring restored on resuming live play.

Across both native PCK readbacks, the mean absolute RGB error divided by 255 was 0.0541% for the 98 matching full-story images and 0.1705% for the 47 matching skip-run images. The largest mean differences were 0.6705% on `final_contact.png` and 2.9393% on `leg_2_ground_north.png`, respectively. Inspection showed impact particle and light differences in those views. The paths, results and save checks agreed. One presentation issue remains in this revision. In both full-story `play/final_contact.png` frames, the lower hint describes a reload during a temporary melee swing. The hint logic tests the queued return weapon during the swing. The action and ammo tests passed, but the hint can precede the visible reload.

## RC3 delivery check on December 14, 2026

**Both clients passed both suites.** Revision `9caa3bd6` corrects the early reload hint. The checkout advanced to `e4fe0f17` for the English run, changing only the browser check documentation. Both suites verified identical release bytes.

```sh
.venv/bin/python tools/field/greyline_pack_check.py finalFull \
    --release export/greyline-rc3 --artifacts export
.venv/bin/python tools/field/greyline_pack_check.py finalLegacy \
    --release export/greyline-rc3 --artifacts export --cases play \
    --profile legacy --lang en --order low_high --cuts skip
```

| Suite | Web PCK | macOS PCK | Elapsed for both | Per walk |
| --- | ---: | ---: | ---: | --- |
| `finalFull`, Chinese, high valve first | 1,186/1,186 | 1,186/1,186 | 557.69 s | 7,543 render frames, 98 PNGs, 30 voiced captions, 6 profile comparisons |
| `finalLegacy`, English, low valve first | 353/353 | 353/353 | 135.73 s | 3,789 render frames, 47 PNGs, 8 voiced captions, 9 profile comparisons |

All four ordinary walks cleared both chapters without a player death. Each reached the bridge and relay checkpoints, then both valves in the selected order. The full walkthrough recorded 44 and 31 defeated enemies, the skip route 44 and 30. Each client resolved 33 edition resources. The full suite included 228 quay checks per client. Inspection of `quay/dash1.png`, `quay/film2.png` and `quay/returned.png` showed the cooldown ring during play and a clean film and menu. The separate action frames showed the nearby execution prompt and the scoped view.

On restart, the fresh profile had one unlock, tier one and no best times. The synthetic legacy profile kept three unlocks, tier three, completed training and its 287.25 and 340.5 second best times. All 28 process logs and result files matched their report digests. Every log contained one passing marker with no warning, error or leak. Only the two legacy seed processes ran headless. The other 26 used native Godot 4.7.2 Compatibility on Apple M2 at 844 × 390 with Dummy audio. See the separate [browser run](field_greyline_web.md) for Web input.

### Last contact at the station

Compare `tmp/answer/packQA/<tag>/<client>/play/final_contact.png` for each row. The two Chinese RC3 frames show the swing button, the next weapon, 78 armour, 100 health and the 9 m marker. Both omit the incorrect reload strip visible in RC2. The English run captured a later exit objective at 40 m with the same swing and no reload notice.

| Tag and client | PNG SHA-256 | Gold pixels in previous hint |
| --- | --- | ---: |
| `clientFull/web` (RC2) | `81880d4150427634dc9413a47fc1f5a732b24e42a0bd9bce3b4c57b07715c49a` | 229 |
| `clientFull/macos` (RC2) | `5a39bda64a685876ba0f6577478a2044ee19e9a744ab07a2640f49ddb4fa225d` | 231 |
| `finalFull/web` | `72acf60dee07267faf574bd342e2aef382a1e1dd003eeda149d4b39fbbc673a7` | 0 |
| `finalFull/macos` | `749566a644bb396acf6df165f5bacc10223fb39265ad925b8b58b7e702328de4` | 0 |
| `finalLegacy/web` | `d8d1625a0ee32ffc32286ed427e93625c8772819bfc8a8af5cb9d0f107f85e60` | 0 |
| `finalLegacy/macos` | `88bc5a536c48ce9f2deb4bcb3c1a3dc1470242e0cfa495c21a3d08762a323d51` | 0 |

For this frame check, use the top-left origin and count pixels in `[368,476) × [344,358)` where `R >= 210`, `G >= 165`, `B >= 76`, `R - G <= 75` and `G - B >= 12`. The 9 m readout at `[396,427) × [269,281)` had identical RGB bytes in all four Chinese captures. Impact particles vary between runs. The two clients' mean absolute RGB difference as a percentage of channel range was 0.0518% over the 98 full-story pairs and 0.0895% over the 47 English pairs.

### RC3 file identity

All 15 Web chunks reconstructed the tested Web PCK. The PCKs in the local macOS app and in the native ZIP matched the tested macOS PCK.

| File | SHA-256 |
| --- | --- |
| Release manifest | `f8059cdfedd5516cf0283519e8bfe6088ec41296d14e56bf7ca45c169192b1de` |
| Web PCK, 137,261,120 bytes | `899be80570b924f585eae5f655173ebb0d3820fa7eeb2d486e62407e0c27b744` |
| Web ZIP | `aeb0158b2298d682f1774c0cfc720b709007bfa6019b7ef3eb64700d8693434b` |
| macOS PCK, 152,547,260 bytes | `967a22f1af26c43ca7528bdbf844998e7bfa16da753501926663644c103931b2` |
| macOS ARM64 ZIP | `7088c23e87a432fb650e5bbf1cf3d81f860477c34dc729711c06fdb2c1becaf0` |
| `tmp/answer/packQA/finalFull/report.json` | `74c52f3e8f67b87b9d873ab676120425a6c189f411d5dd1a7ca8cf11a599bc22` |
| `tmp/answer/packQA/finalLegacy/report.json` | `4f7c3493d0cb7f0492045c0c2de3cd4d68dc5a9ce402f90dcba56e3babada5ac` |

## RC4 delivery check on December 14, 2026

**All four ordinary walks cleared both chapters without a player death.** The two suites passed 3,078 assertions across the two PCKs. Both read the RC4 game from `ae57d5a2` with encounter seed 54, station seed 5401 and foundry seed 5402. The launcher checkouts were `c467a8ef` and `be02e24a`. Both used the same pilot as RC3.

```sh
.venv/bin/python tools/field/greyline_pack_check.py railFull \
    --release export/greyline-rc4 --artifacts export
.venv/bin/python tools/field/greyline_pack_check.py railLegacy \
    --release export/greyline-rc4 --artifacts export --cases play \
    --profile legacy --lang en --order low_high --cuts skip
```

| Route | Web PCK | macOS PCK | Both clients, elapsed | Per walk |
| --- | ---: | ---: | ---: | --- |
| `railFull`, Chinese, high then low, watched | 1,186/1,186 | 1,186/1,186 | 558.08 s | 98 PNGs, 30 voiced captions, 6 profile comparisons |
| `railLegacy`, English, low then high, skipped | 353/353 | 353/353 | 136.33 s | 47 PNGs, 8 voiced captions, 9 profile comparisons |

Both clients recorded the bridge and relay checkpoints, the selected valve order and full closure of each wheel. The high-first route played beats 20, 21, 23 and 24. Low first substituted 22 for 21. The ordinary walks matched RC3 on checkpoint order, valve timing in game time, voice sequence, capture ticks and chapter results. Fresh and synthetic legacy profiles matched their initial state after restart. The separate high-first and low-first checkpoint cases passed 88 and 91 checks per PCK, including two forced deaths in each case.

### Pump room frames

Under `tmp/answer/packQA/<tag>/<client>/play/`, use the filenames below. The numbers are physics ticks from `result.json`. Every capture tick in this table matched across clients.

| Tag | Before low closure | After low closure | Visible objective on return |
| --- | --- | --- | --- |
| `railFull` | `leg_1_pump.png`, 12,080 | `leg_2_pump.png`, 13,204 | Leave the pumps for the central service door, 10 m |
| `railLegacy` | `leg_0_pump.png`, 5,393 | `leg_1_pump.png`, 5,823 | Take the side door to the service deck, 9 m |

Both English runs show the low wheel at 7 m, the lift in `cut_22.png` at tick 5,816 and bright blue return flow above the exit when control resumes. The Chinese captures show the central door route after both closures. Both routes reach `leg_2_core.png`. The sampled `cut_20.png` train frames are pixel-identical to the corresponding RC3 captures. The mean absolute RGB difference between clients was 0.0519% of channel range across the 98 full walk pairs and 0.0767% across the 47 skip pairs. The largest differences occurred in the station's impact particles in `final_contact.png`. The early reload hint remained absent during the swing.

The log and result digests for all 28 processes and the frame digests for the 290 walk PNGs passed a second check. Every process logged one passing marker without warnings, errors or leaks. The two legacy seeds ran headless. The other 26 processes used native Godot 4.7.2 Compatibility on Apple M2 at 844 × 390. The Dummy audio driver enabled cue checks only. Full-route contact accents varied by one per chapter across clients, 26 and 21 in Web versus 27 and 20 in macOS. Voice sequences agreed.

This fixed-step run with screenshot readbacks checks playability and visible state. It cannot measure the low valve's first-use stall or establish phone performance. See the [separate frame timing runs](../../docs/field-study/greyline/frame-time.md) for the covered draw and return intervals and the [browser checks](field_greyline_web.md) for Web execution.

### RC4 file identity

The 15 Web chunks reconstructed the tested Web PCK. The local macOS app and archived app each contained the tested macOS PCK.

| File | SHA-256 |
| --- | --- |
| Release manifest | `285477ff94006e01d54736ccab932e950bf301fc053d050600eebf565802c3ff` |
| Web PCK, 137,261,712 bytes | `54e0a02981bc02dac5c518a45429a6cead957bff937d87a12ada3f1c89433045` |
| Web ZIP | `9e5c1465eb3d18128abf8f036685045e1d18391c1bdfd64c74b417ebb10ab5f3` |
| macOS PCK, 152,547,836 bytes | `c10860802d087ddb915ce40f1346114d4203db768d8113ce71f8fda318f1ede1` |
| macOS ARM64 ZIP | `f0e498c53713e1e8315e77a026f3b4cf5f83ed05f9eca0e205dc5de6a33d373b` |
| `tmp/answer/packQA/railFull/report.json` | `a29cea9886f7e87cfc108b68d56d6ec91a29f177bdf1e2156327834d98e1fdab` |
| `tmp/answer/packQA/railLegacy/report.json` | `7bfc14ffa1e4c3dfe47237554d3564ce704ca85c83953c433710b583fc8a292e` |
