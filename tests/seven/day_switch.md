# Seeing the next item on the first draw

The phone preview, the equipment change and the new grip all arrived together. The model could still be below the image. The original Far Beacon first appeared four frames after acceptance at fixed 60 Hz. Track Cutter appeared immediately, but covered the sight on the first draw. Changing the selection lock would not address either issue.

## Measuring the actual silhouette

[The test](day_switch.gd) enters the chapter through the game root, skips the opening after preparation and holds mission progress at the starting position. It sends synthetic taps through the touch layer with insets of 68, 0, 68 and 24. Two cycles follow Far Beacon, Track Cutter and Last Light in that order. The preview must match the new item, advance once and show Aim only for Far Beacon.

In the fixed pass, save the live draw with its HUD. Pause and draw the identical grip twice with the canvas off, hiding only the held model on the first draw. Check that the transform is unchanged. A model pixel changes at least one channel by 0.10 or more. An exposed pixel also matches the live image within 0.04 in every channel. Sample the right two thirds including the entire protected circle. Use 0.001 × height² exposed pixels to locate the first visible sample and require at least 0.01 × height² on draw zero. Count the blade inside 9% of image height from the centre even where the HUD would mask it. Check the first and third draws, continuing through draw eight if still hidden. Never use these readbacks to measure elapsed time.

The clock pass runs continuously without image reads. It records the press, acceptance signal, each subsequent render and wrist travel in camera coordinates. On the first cycle, a tap released while drawing each firearm must leave the magazine intact. On the second cycle, press after ten physics ticks and hold until the first shot, then release. Use a single tap for the blade. Check one matching action and the inventory difference. Frustum entry of a point on the model is a separate diagnostic.

## Reproduction

Use a prepared, imported project and the README engine. On macOS run this Bash example from the project root. Keep one renderer and a fresh profile per run.

```bash
mkdir -p tmp/seven/day24
export CHECK_OUT="$(mktemp -d "$PWD/tmp/seven/day24/switch.XXXXXX")"
export HOME="$CHECK_OUT/home"
profile="$HOME/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
mkdir -p "$profile"
printf '[meta]\nversion=1\n\n[graphics]\nquality="medium"\n' > "$profile/brainrot_settings.cfg"
"$GODOT_BIN" --path . --windowed --position 50,60 --resolution 844x390 --disable-vsync --audio-driver Dummy \
  --max-fps 60 --quit-after 3100 --script res://tests/seven/day_switch.gd \
  -- --language=en --v2-seed=54 width=844 height=390 chapter=1 tier=medium \
  > "$CHECK_OUT/run.log" 2>&1
grep -E 'DAY_SWITCH_RESULT|ERROR:|WARNING:|leak' "$CHECK_OUT/run.log"
```

Require the final marker with zero failures and a clean log. Inspect `result.json` in the same directory. For the fixed pass replace `--max-fps` with `--fixed-fps` and append `pixels save` to the user arguments. For Foundry change the chapter to 2, both quality choices to low and the cap to 30. The optional `quiet` flag turns off master sound, camera movement from feedback, flash and additional impact detail in the isolated profile. The optional `fov` argument uses the real settings control path.

### Draw coverage

An occluded window can continue processing taps and timers without producing a frame. One failed launch in `tmp/seven/day24/eyeBellLow` reached the first selection with zero title draws. The observer now checks for a post-draw between consecutive process callbacks while the chapter is loaded. The first missed draw ends the measurement with a failed result, even while another callback is waiting for a render. The requested landscape dimensions must hold throughout the selections. The separate [rotation check](day_steel.md#turning-the-display) changes dimensions only under the title.

For a negative control, add `--disable-render-loop` before `--script`. Expect a nonzero exit, a measurement failure, and no successful timings. The engine can report a drawable window even when the loop is disabled. Never accept or reject measurements solely on window focus.

## Fixed comparison

Godot 4.7.2 Compatibility on an Apple M2, 844 × 390, seed 54, vertical field of view 63°. The first number in each pair comes from the original presentation at `c95078b1`. The second uses a 21% starting dip and a grip 35% of the way from the ranged rest to the blade rest. The support hand catches up before the final 30% of the draw. The shoulder animation, sight rules, duration, attack timing and audio are unchanged. Only Belfry and Foundry take this path.

| First change | First exposed draw | Exposed pixels on draw zero | Model pixels in centre on draw zero | Wrist displacement in metres |
| --- | ---: | ---: | ---: | ---: |
| Belfry medium 60 · Far Beacon | 4 → 0 | 0 → 6,949 | 0 → 0 | 0.409 → 0.102 |
| Belfry medium 60 · Track Cutter | 0 → 0 | 8,452 → 16,004 | 1,517 → 0 | 0.377 → 0.213 |
| Belfry medium 60 · Last Light | 4 → 0 | 0 → 5,481 | 0 → 0 | 0.285 → 0.109 |
| Foundry low 30 · Far Beacon | 2 → 0 | 0 → 7,858 | 0 → 0 | 0.347 → 0.095 |
| Foundry low 30 · Track Cutter | 0 → 0 | 10,937 → 17,294 | 64 → 0 | 0.332 → 0.219 |
| Foundry low 30 · Last Light | 1 → 0 | 0 → 8,220 | 0 → 0 | 0.208 → 0.121 |

The before folders in `tmp/seven/day24` are `gripBefore` and `gripBeforeF`. Both failed six checks. An intermediate 28% dip and 50% grip (`gripA`, `gripAF`) also cleared the centre but left much of Last Light behind the tutorial banner. At 55° and 90 Hz only 1,449 pixels were exposed. The final pose exposed 3,586. The files are `gripSmallA` and `gripSmallB`. The paired 80° low tests at 640 × 360 and 24 Hz are `gripWideA` and `gripWideB`. Both extremes used quiet feedback. Every first and repeat selection in `gripB`, `gripBF`, `gripSmallB` and `gripWideB` had an exposed model immediately and zero measured centre overlap on draws zero and two.

## Clock comparison

The initial and repeat blade timings below run from the synthetic tap to the first post-draw callback. The signal column is the tap to the acceptance callback during the initial selection. All entries are milliseconds, original → revised. Each folder is a new process with an isolated saved tier. This measures the game on the desktop with dummy audio. It excludes physical touch sampling, speaker output and screen scanout.

| Folder pair | Chapter and cap | Feedback | First signal | First blade draw | Repeat blade draw |
| --- | --- | --- | ---: | ---: | ---: |
| switchLiveA → switchLiveB | Belfry medium 60 | Normal | 7.33 → 5.14 | 25.63 → 21.17 | 17.94 → 22.59 |
| switchLiveAQ → switchLiveBQ | Belfry medium 60 | Quiet | 8.37 → 8.63 | 23.64 → 24.00 | 17.31 → 17.92 |
| switchLiveAF → switchLiveBF | Foundry low 30 | Normal | 28.10 → 26.93 | 68.73 → 71.07 | 34.96 → 36.77 |
| switchLiveAFQ → switchLiveBFQ | Foundry low 30 | Quiet | 29.87 → 30.68 | 73.79 → 73.91 | 38.55 → 35.49 |

The repeated early presses produced one ranged response on tick 16 and one blade response on the next tick after its press. Selection consumed no ammunition. The four revised clock checks passed 76 checks each. The stricter fixed passes in `gripFinal` and `gripFinalF` each passed 104 checks. They include first-pose travel below 0.30 m and a check for the actual draw state.

Keep this change for its silhouette and hand motion. It leaves a separate cost on the low Foundry run. The first blade took 44.14 ms from signal to render versus 9.28 ms on repeat. Quiet feedback still took 43.23 ms on the initial draw. The delays predate the pose change.

## Standard three-round replay

Run [the standard driver](day_retap.md#standard-driver-after-integration) with the same tier, cap, dimensions and round count. `tmp/seven/steady/switchMedium` and `switchLow` at `8d5f2cb7` passed 62 checks apiece. Both retained 33 discharges, 44 contacts and 15 blade hits each. Medium covered 1,794 of 1,794 updates and low covered 897 of 897. All five pressure samples were nominal.

The earlier 41.269 ms interval in `reTapMid` at the final melee press plus two samples did not recur in this pass. At 60 Hz the three matching intervals were 18.780, 18.474 and 20.887 ms. That is one new three-round run. The earlier outlier remains unexplained.

The full-route P95 rose from 18.11 to 20.36 ms on medium and from 35.64 to 35.95 on low. The first three-draw Far Beacon peak rose from 21.40 to 23.05 ms on medium and 38.37 to 45.27 ms on low. The second Far Beacon peak on low fell from 36.15 to 34.80. Cold and sustained timing still warrant separate measurements.

## Separating the Foundry delay

With feedback enabled, `switchBellLow` took 36.99 ms on the first blade and 34.26 on repeat in Belfry at 30 Hz low. `switchMillMid` took 48.61 and 16.92 ms in Foundry at 60 Hz medium. Each passed 76 checks. Moving to Foundry reproduced the larger delay at both caps.

A local diagnostic in `tmp/seven/day24/held_visibility.gd` extends the clock pass. On the first blade acceptance only, it hides selected mesh children, then restores them immediately after draw three. Keep the same Foundry low profile, seed 54, 844 × 390 and 30 Hz cap. Replace the script path in the example with this diagnostic and add the indicated argument. These intentional omissions are unsuitable for appearance review.

| Folder | Argument | Tap to first draw, ms | Interval on draw four, ms |
| --- | --- | ---: | ---: |
| switchHideAll | delay=all | 40.73 | 65.30 |
| switchHideSteel | delay=tooth | 39.13 | 55.93 |
| switchHideBody | delay=body | 74.36 | 34.30 |

The extra delay followed the first draw of the small steel edge. The large body could appear four draws later without a comparable stall. All three diagnostics used the original selection and action timing. No parts are hidden in the game.

The separate local `tmp/seven/day24/held_cover.gd` experiment reuses the covered dial quad on title draw seven for one frame. It supplies an untextured material with z-clip scaling, metallic 0.85 and roughness 0.38. Under the same conditions, `mesh=quad` produced 47.99 ms on low and 28.55 ms on medium for the first blade (`switchCoverQuad`, `switchCoverMid`). Using the actual edge mesh scaled to 8% with the same test material took 44.78 ms on low (`mesh=teeth`, `switchCoverSteel`). Each passed 77 checks. Measure any added title time and repeat the comparisons before changing the opening. These experimental overrides are absent from the game.

## Slow catch

The 15 Hz pass through [the rig clock](edge_clock.gd) exposed two skipped catches. With a 228 or 236 ms raise, consecutive midpoint samples fell at 43.9% then 73.1%, or 42.4% then 70.6%. Both jumped over the 45–70% brace. The two Track Cutter changes in each of `grip15B0` and `grip15F0` reproduced that jump in the real rooms, although the preview and silhouette checks alone passed.

When a midpoint would go directly from draw to settle, [the hands](../../game/induction/arm_motion.gd) sample the existing catch peak at 64%, provided there is still a final interval to settle. This samples the shoulder and both grips together. A new accepted action still takes the hands immediately. The raise length, lock and action receipts do not change.

Repeat the fixed pass with `pixels save`, 15 Hz, low quality and the two chapters. Both `grip15B1` and `grip15F1` passed 116 checks. All twelve selections ran through draw, brace, settle and ready once each. Four blade catches had a 0.24 curl target, a 0.118 radian grip offset and 23.17 to 23.72 mm of camera-space wrist travel on the third sample. Across all 120 pose rows the wrist distances matched the controls, and the event sequences matched too. The blade occupied zero protected pixels in both sampled poses. The number of exposed blade pixels varied between launches, including on draw zero. Do not attribute those differences to the catch.

The regular fixed passes in `grip30B1` on medium and `grip60F1` on high passed 106 checks each. The separate rig results in `arcClockNew` passed 332, 451, 552, 1,007, 1,486 and 1,927 checks at 15, 24, 30, 60, 90 and 120 Hz. Fixed readbacks interrupt the physics clock with paused draws. Use the continuous run for input latency. No handset was involved.

### Continuous input with the catch in place

Four fresh desktop clients used the clock pass at 844 × 390 without screenshots or pauses. The cap is a target. The timings below measure engine callbacks with Dummy sound, and exclude physical touch sampling and panel latency.

| Folder | Room and tier | Cap | Covered updates | First blade, tap to draw in ms | Repeat, tap to draw in ms | First blade, acceptance to draw in ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| grip15BTempo | Belfry low | 15 | 129 | 80.32 | 70.73 | 21.98 |
| grip15FTempo | Foundry low | 15 | 131 | 81.23 | 68.37 | 18.06 |
| grip30FTempo | Foundry low | 30 | 229 | 51.46 | 35.80 | 19.29 |
| grip60BTempo | Belfry medium | 60 | 428 | 23.55 | 16.83 | 14.78 |

All four passed 78 checks each. Each first cycle included one brace and one settle per item. At 15 Hz, on the second cycle both early blade actions moved directly from the brace to wind-up on tick twelve after the change. At 30 Hz they went through settle and entered the strike wind-up on tick twelve. At 60 Hz the action began on tick eleven. All four responses occurred one physics tick after the action request, and each ranged response arrived at tick sixteen. These are separate launches and provide no evidence of an improvement in hardware latency. The initial selection still took longer than its repeat.
