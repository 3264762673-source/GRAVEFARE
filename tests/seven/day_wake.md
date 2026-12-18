# Reading the next step after an armour break

When two enemies converge on the relay, the lower part of the right actor can disappear behind the first-person model. Removing the remaining smoke made almost no difference at 600 ms. In the low Foundry trial at 15 Hz, the unobstructed parts of the left and right lower bodies measured 1,010 and 155 pixels respectively. The right actor's step was hard to follow even on the exposure without the cloud.

[The field rig](../../game/induction/arm_motion.gd) now moves both hands down and slightly out on a confirmed loss of the last armour point while holding a ranged item. The existing roll still conveys the side of the hit. The extra travel starts on the same receipt and builds to a 60 mm drop around 110 ms in view-model coordinates. The hands take some of that weight back, hold through the next step and return between 540 and 840 ms. A shot, reload, other active gesture, dodge, scope or switch takes the pose immediately. Pausing, losing focus and disabling detail clear the extra motion. A subsequent health hit cannot start it again. The same reaction applies to armour breaks away from the relay.

The new motion uses the existing arm bones, respects the rig's motion scale and reads the player's confirmed loss. It does not move the camera, consume input, change any timing in the simulation or add a light. Setting `fracture_drop` to zero restores the earlier pose. No changes were made to the enemy materials, smoke density, lighting or HUD to obtain the improvement below.

## Measurement

[The study](day_wake.gd) enters the English game with touch controls enabled. It stops mission progression and stages two real animated FieldXeno actors around the first east pier in Belfry and the pillar at (26, 34) in Foundry. It drives their approach and chase animation with the displayed age of the cloud. Both are within the scan. Their spacing narrows up to the 600 ms sample. This is a controlled sight-line test. The [encounter check](day_cross.md) covers live AI, walking and lamp flight.

Each client uses one loss before the scan and another after the explosion listener in separate trials. Both use the normal damage method and relay pulse. The injected loss removes 100 armour and 4 health. Each run includes a right-thumb drag out and back through the actual pad. The turn reached 0.103 radians. The direction indicator follows the turn. Checks cover both split strokes on the early samples, the inward point through the third sample, all four reticle arms, the primary control rim and expiry of the fracture and light.

The bracket labels mean the first presented cloud sample at or above the requested age. The first sample deliberately caps the visible glint at 18 ms. The next sample can land well beyond 35 ms.

| Fixed rate | First | ≥35 | ≥140 | ≥450 | ≥600 |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 15 | 18 | 133 | 200 | 467 | 600 |
| 30 | 18 | 67 | 167 | 467 | 600 |
| 60 | 17 | 50 | 150 | 450 | 600 |

A held bracket follows the live 600 ms image. The script records the same pose with plume, without plume, without either actor, then with everything restored. It checks that the camera and effect age do not advance. For each actor the region covers the lower 85 cm, extending 55 cm to each side. The count includes pixels whose mean absolute RGB difference from the empty room is at least 12 out of 255 without the plume. It excludes any areas already obscured by the foreground. The central strip spans 48 cm between the actors. Its score is the fraction of visible background pixels that change by less than 10 levels when the plume returns. This is a local contrast measure. It cannot establish that a player would identify a particular step.

The [comparison script](day_wake.py) rejects different camera poses, cloud angles, sample ages, event timing, light state, heading, indicator and comparison regions. It compares the live images within the central circle of diameter 18% of screen height and within 24 pixels of the projected incoming indicator. The maximum mean RGB change in the circle was one level and the indicator region was identical. The left actor kept its visible lower silhouette. The right actor is still partly covered, especially on the lower edge.

## Fixed-rate results

Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility, 844 × 390, Dummy audio. All run folders below are in `tmp/seven/day24`. The twelve processes passed 2,292 checks with 1,272 active draws. The two count columns show right lower-body pixels before → after. Quiet disables both flash and camera response while keeping impact detail enabled.

| Chapter | Tier and Hz | Control → live | Loss first | Pulse first | Central strip |
| --- | --- | --- | ---: | ---: | ---: |
| Foundry | Low 15 | wakeBrassBase → wakeBrass | 155 → 487 | 161 → 507 | 99.81% |
| Belfry | Low 30 | wakeSteel → wakeSteelLive | 291 → 622 | 317 → 631 | 98.80% |
| Foundry | Medium 60 | wakeMill60 → wakeMill60Live | 145 → 485 | 160 → 507 | 99.69% |
| Belfry | High 60 | wakeBell60 → wakeBell60Live | 250 → 578 | 280 → 588 | 96.63% |
| Foundry | Low 30 quiet | wakeMill30 → wakeMill30Live | 155 → 487 | 166 → 509 | 99.81% |
| Belfry | Low 15 quiet | wakeBell15 → wakeBell15Live | 291 → 622 | 318 → 633 | 98.80% |

The front and rear controls remove the actors and verify a clear or obstructed ray to the same release. The mean positive luminance change in a six-pixel radius at the front was 182.62–219.34 with flash, 9.81–12.23 without. Every rear sample measured zero. This checks the glint at that point. It does not cover every angle around the pillar.

For a quick visual review, compare `wakeMill60/first_0600.png` with `wakeMill60Live/first_0600.png`, then check `wakeBell60Live/first_0035.png`, `wakeMill30Live/last_0140.png` and the matching `back.png`. Earlier experiments `wakeTuckMill` and `wakeTuckHall` tested mostly vertical movement. The right lower body in Foundry reached 265 and 366 pixels. The more outward `wakeSpringMill` and `wakeSpringHall` trials reached 476 and 545 in Foundry. They used different amplitudes on the two receipts. The final comparison uses the same offset in both orders.

## Uncaptured clock runs

Four fresh processes passed 312 checks over 545 draws with matching process counts. These trials skip image reads, held brackets and the extra pillar shots. The observation continues through the end of the 1.5 second effect. The recovery finished between 850 and 867 ms on the live clients. All times below are host intervals in milliseconds. The peak includes the first draw. At these short sample counts P99 is the maximum.

| Folder | Loss first P50 / P95 / peak | Pulse first P50 / P95 / peak |
| --- | ---: | ---: |
| wakeRunMillBase · low 30 | 33.35 / 35.33 / 39.56 | 33.17 / 35.88 / 36.62 |
| wakeRunMill · low 30 | 33.53 / 36.33 / 40.51 | 33.22 / 35.83 / 36.45 |
| wakeRunBellBase · medium 60 | 16.71 / 17.60 / 22.09 | 16.63 / 18.18 / 19.40 |
| wakeRunBell · medium 60 | 16.66 / 18.09 / 19.58 | 16.66 / 18.04 / 19.41 |

The decision rests on visibility. The highest interval in the low Foundry run increased by 0.95 ms. These short runs cannot establish a speed gain or phone performance. The earlier `wakeTrial` incorrectly inferred the clock from an engine-consumed argument. Its timing is excluded. The final check requires the explicit `timed` user argument with a real cap for this path.

### Live approach

The four [first encounter runs](day_cross.md#reproduce) under `wakeCastMillFirst`, `wakeCastMillLast`, `wakeCastBellFirst` and `wakeCastBellLast` used the normal walk, release, lamp flight and enemies with an injected incoming hit. They passed 88 checks over 594 recorded draws. In Foundry low at 30 Hz the pulse frame took 40.28 ms with the loss first and 35.90 ms with the loss last. At 60 Hz in medium Belfry it took 20.06 and 23.99 ms. Every scan happened on tick 77. The lower frame rate displayed the event on tick 78. Each run had the shared 0.25 halo, one contact reflection and no persistent lamp. In Foundry one enemy out of eight was marked. In Belfry two were alive but neither was marked. The moving pair study above covers two marked targets in both rooms.

## Independent controls

The [manual rig test](day_brace.gd) shares the existing [weight fixture](weight.gd) and drives the actual skeleton with no camera response. The first attempt, `wakeGrip1`, had zero armour capacity in the bare fixture. Its fifteen failures remain in the log. Setting the isolated player's capacity to 100 before the first hit lets the test exercise an absorbed hit, exact depletion and the subsequent health-only hit separately.

The four `wakeRig` cases at 15, 30, 60 and 120 Hz passed 2,838 checks over 1,083 updates. The sampled right-arm drop peaked at 59.73–60.00 mm in view-model coordinates. At 600 ms it measured 45.96 mm at every rate. The first sample with no added movement was at 842–867 ms. The test also covers a new shot, equipment change, optical aim, blade selection, a relay preview, detail off and on, pause, focus loss and death. The `wakeWeight` and `wakeMotion` runs at 30 and 60 Hz passed 4,357 and 4,002 checks on the earlier movement and hit paths.

Two additional low, fixed 30 Hz desktop tests in `wakePlain1` and `wakePlain2` passed 228 checks with impact detail disabled. The local observer `tmp/seven/day24/wake_plain.gd` checks both orders with the same turn indicator location and player orientation. The ordinary indicator, reticle, button rim and confirmed loss remain. The optional split strokes, additional arm response and special pulse lamp stay absent. A quiet run in the main table still uses the detailed effect.

## Repeat

Follow the [project preparation](../../README.md) and use the editor host with the imported checkout. Run one visible window at a time. Choose a fresh folder for each launch. A fixed run saves images and uses held comparisons. An uncaptured interval run uses `--max-fps` together with `timed` after the argument separator. Keep the starting quality in the isolated profile identical to the requested tier.

```bash
function check_field_wake() {
    local label="$1" tier="$2" chapter="$3" rate="$4" cadence="$5"
    shift 5
    local output="$PWD/tmp/seven/day24/$label"
    mkdir "$output" || return 1
    local userdir="$output/home/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
    mkdir -p "$userdir"
    printf '[meta]\nversion=1\n\n[graphics]\nquality="%s"\n' "$tier" > "$userdir/brainrot_settings.cfg"
    CHECK_OUT="$output" HOME="$output/home" "$GODOT_BIN" --path . --windowed \
        --position 50,60 --resolution 844x390 --disable-vsync --audio-driver Dummy \
        "$cadence" "$rate" --script res://tests/seven/day_wake.gd -- \
        --language=en --v2-seed=54 width=844 height=390 chapter="$chapter" tier="$tier" \
        "$@" > "$output/run.log" 2>&1 || return 1
    grep -E '^DAY_WAKE_RESULT checks=[1-9][0-9]* failures=0$' "$output/run.log" &&
        ! grep -E 'ERROR:|WARNING:|CHECK FAILED|leak' "$output/run.log"
}

check_field_wake reviewBefore medium 2 60 --fixed-fps stock
check_field_wake reviewAfter medium 2 60 --fixed-fps
.venv/bin/python tests/seven/day_wake.py tmp/seven/day24/reviewBefore tmp/seven/day24/reviewAfter
check_field_wake reviewClock low 2 30 --max-fps timed
```

Use chapter 1 for Belfry. Append `quiet` on both sides for the no-flash comparison. The Python script uses NumPy and Pillow. For the manual skeleton test, follow the [motion rig procedure](day_motion.md#replay) with `res://tests/seven/day_brace.gd` and use the same rate for `MOTION_FPS` and `--fixed-fps`. Require a positive `DAY_BRACE_RESULT` count, zero failures and clean logs.

## Second draw at 15 Hz

A separate trial tested the jump from 18 to 133 ms. The diagnostic in `tmp/seven/day24/wake_roll.gd` uses the same player, touch path, animated targets, light, seed and low quality. It changes only the sheet on the second presented draw. `roll=bare` hides it to give a reference. `roll=stock` keeps the 133 ms sample. `roll=middle` substitutes the 86 ms image of the cloud while the actors and other effects stay at their original time. Use the same launch as above with the diagnostic script, 15 Hz and one of the three options. The resulting folders have the prefix `wakeRoll` followed by chapter number and option. Run `.venv/bin/python tmp/seven/day24/wake_delta.py` to compare both orders.

The earlier image shifted the lobes off the approaching actors but back towards the centre. Within the 18%-diameter circle, the normal frame had zero pixels with mean absolute RGB change of at least ten levels relative to the bare view. The earlier image had 2,179 in Foundry and 1,582–1,586 in Belfry. The change also increased the number of affected pixels in a 24-pixel radius around the direction indicator. Keep the actual timing.

A second diagnostic, `wake_roll_soft.gd` with `roll=soft`, reduced the sheet density multiplier to 0.72 on that draw alone. Across the eight diagnostic clients the 1,552 scene checks passed. In the first loss order, mean RGB difference from the bare view went from 31.06 to 23.35 in the left Foundry window and from 48.14 to 39.74 in the right Belfry window. The centre still had zero pixels over threshold in both rooms. The observation windows cover the approach lanes and contain background as well as the actors. A weaker cloud would also reduce this difference in an empty lane. This trial has no effect on the shipped scene. Use the actual actor masks and neighbouring frames to test any further proposal.
