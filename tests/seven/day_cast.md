# Seeing the signal leave Seven's hand

The pilot could press Relay and see Cancel before the lamp appeared. After release the fingers briefly covered the moving glass. At the most extended pose the closed end of the sleeve could come into view. These were three separate visual problems. The scan and the charge timer already worked.

## Pose and timing

[Seven's left hand](../../game/seven/impact/hand_off.gd) starts the preview with the rim just inside the lower edge. The extra lift fades before the earliest possible launch pose. The glass keeps its original 120 ms rise and the existing reduced-flash setting. The finger joints begin opening on the transfer tick. The heel of the hand clears the moving signal down and to the left, then the forearm follows through in depth and settles within the existing 180 ms motion.

The two scene controls are `preview_lift`, the initial fraction of the rise, and `palm_clearance`, the offset in camera space. Neither enters the world simulation. The camera kick, starting socket, charge, scan, bounce, contact sounds, English dialogue and inputs are unchanged. Read the [lamp check](day_lamp.md) for the separate world actor and deck reflection.

## Paired captures

Use an imported project and the [isolated switch setup](day_switch.md#reproduction) with `res://tests/seven/day_cast.gd`, seed 54, English, 844 × 390 and a different empty profile for each pass. Match the saved quality to `tier`. For example, use chapter 2, low and `--fixed-fps 30` for Foundry. Append `pixels quiet` to the user arguments. Repeat with `pixels quiet mask`. Require `DAY_CAST_RESULT` with zero failures and a clean log in both. Run one process at a time. Compare the two output folders in that order.

```bash
.venv/bin/python tools/field/seven_cast_pixels.py "$LIVE" "$MASK"
```

The [observer](day_cast.gd) starts at the chapter spawn, suspends mission progression and removes the opening enemies for a repeatable sightline. It aims at the same floor point and presses the real touch control. Only the held lamp and the travelling shell leave the camera layers in the second pass. The [comparison](../../tools/field/seven_cast_pixels.py) requires matching settings, projection, signals, callbacks and poses. It rejects changes of at least 25 RGB levels in any channel outside the lamp region. The region follows the projected centre with a 0.18 m allowance for the near rim, lens scaling and the angle to the edge. Count only changed pixels inside it. This measures visible signal area with the HUD, including the rim. It cannot prove readability by itself.

At 390 pixels high the first preview needs at least 381 changed pixels. For the first 1/15 second of flight, each sampled frame needs at least 229. Use the unrounded ratios of 0.0025 and 0.0015 times height squared. Fixed steps, image readback and comparisons never enter timing runs.

| Profile | Preview on draw zero | First flight draw | Minimum in early flight | Paired draws |
| --- | ---: | ---: | ---: | ---: |
| Belfry medium 60 Hz, 63° | 0 → 722 | 656 → 1,042 | 31 → 509 | 25 |
| Foundry low 30 Hz, 63°, steady light | 0 → 1,463 | 232 → 1,504 | 50 → 785 | 18 |
| Belfry high 90 Hz, 55° | 467 | 4,516 | 616 | 32 |
| Foundry low 24 Hz, 80°, steady light | 1,354 | 601 | 276 | 16 |

These measurements used an initial lift of 0.36. A later 15 Hz Foundry low check reached 2,396 pixels on the first preview and 785 on the first flight draw. At 120 Hz Belfry medium passed the pose checks but reached only 341 preview pixels, below the 381-pixel threshold. This is why the final lift is 0.38. Only the opening fraction of the wrist rise changes.

The original revision `f14d1bc6` failed the five same-tick finger checks in both chapters. The sleeve end entered the frame on three draws in Belfry and one in Foundry. The new checks use the centre of the end of the sleeve bounds as a conservative attachment reference. In the fixed images, the original forearm showed its end cap. The new sleeve continued off the bottom edge and the palm moved below the flying lamp.

A first trial changed the reach and finger timing alone. It left only 163 pixels at the weakest early moment in Belfry. The second trial also moved the heel of the palm and raised that minimum to 509. The integrated pass kept this clearance. The before and after captures show the same release, three bounce ticks and one scan 77 physics ticks after release. A separate headless socket comparison across 13 hold lengths from 0 to 250 ms at each of 55°, 63° and 80° produced the same 39 camera-relative transforms at printed precision.

### Final wrist rise

With `preview_lift` at 0.38 the 120 Hz pair cleared the same threshold. The original rise and the second trial converged before release. The last ten sampled flight counts and the entire event sequence stayed the same between 0.36 and 0.38 at each of the original three rates. Comparing the samples after those changes, only the first two, four and eight preview positions differed at 30, 60 and 120 Hz respectively. The follow-up changed one position at 15 and 24 Hz and six at 90 Hz. Each follow-up also retained all ten flight counts and identical release, bounce and pulse timing.

| Paired folders under `tmp/seven/day24` | First preview | First flight | Early flight minimum | Compared frames |
| --- | ---: | ---: | ---: | ---: |
| `rim30` and `rim30Mask` · Foundry low, quiet | 1,612 | 1,504 | 785 | 18 |
| `rim60` and `rim60Mask` · Belfry medium | 946 | 1,042 | 509 | 25 |
| `rim120` and `rim120Mask` · Belfry medium | 559 | 3,375 | 500 | 40 |
| `rim15` and `rim15Mask` · Foundry low, quiet | 2,403 | 785 | 785 | 14 |
| `rimWide` and `rimWideMask` · Foundry low, quiet, 24 Hz at 80° | 1,451 | 601 | 276 | 16 |
| `rimNarrow` and `rimNarrowMask` · Belfry high, 90 Hz at 55° | 699 | 4,516 | 616 | 32 |

The six pairs cover 145 matched images and 998 script checks. Use `pixels quiet` on the low preset and `pixels` otherwise. For the two lens extremes add `fov=80` or `fov=55` on both sides. Append `mask` on the second capture only. The flight minimum covers a short time window, just one draw at 15 Hz.

Inspect the first preview and the 33 ms release sample in `rim30/000.png` and `rim30/008.png`. For the faster display the equivalent images are `rim120/000.png` and `rim120/033.png`. The comparator also rejected a live pair with no mask and a pair from different chapters.

## Real time

This table records the 0.36 pass. Use a fresh profile with the same setup and replace the fixed cap with `--max-fps`. Remove `pixels`, `mask` and `quiet`. The observer records a second press after the actual charge returns. A missing draw or changed window size fails the run. The table shows first and second intervals in milliseconds, ending at the engine's post-draw callback. Each interval spans the frame containing the event. The measurements are desktop touch simulation on an Apple M2 with macOS 26.5.2, Godot 4.7.2 Compatibility and Dummy audio. They exclude physical touch, sound and display latency.

| Profile | Preview | Release | Pulse | Within render callbacks on pulse |
| --- | ---: | ---: | ---: | ---: |
| Belfry medium 60 Hz | 16.31 / 17.32 | 16.95 / 16.79 | 16.78 / 15.80 | 8.34 / 8.80 |
| Belfry low 30 Hz | 35.09 / 34.25 | 33.92 / 33.36 | 35.83 / 34.67 | 9.06 / 7.33 |
| Foundry medium 60 Hz | 18.52 / 16.75 | 16.99 / 18.60 | 23.78 / 17.99 | 10.34 / 5.84 |
| Foundry low 30 Hz | 33.52 / 33.59 | 34.64 / 34.96 | 34.16 / 33.91 | 4.82 / 4.80 |

A fresh Foundry medium 60 Hz process at the final 0.38 lift in `signalFinalMill60` recorded 14.37 / 13.34 ms for preview, 20.16 / 19.30 for release and 21.36 / 20.23 for the pulse. The first pulse was slower in both pairs. A single pair does not justify an additional opening draw or prove the earlier packaged-client hitch has gone away. Repeat the test with enemies and overlapping feedback on the final build.

## Local evidence

The run folders are under `tmp/seven/day24`. The original live frames in `castPriorF1` and `castPriorB1` match the earlier observer's `relayView30` and `relayView60` pixel for pixel. Their complementary samples are `relayMask30` and `relayMask60`. Use `reachA` with `reachMaskA` for the first motion trial and `reachB` with `reachMaskB` for the second. The socket probes are `socketBefore`, `socketAfter` and `socketRim`. The last one repeats the 39 positions after the final preview lift change.

The paired 0.36 studies used `castFieldLow`, `castFieldMid`, `castNarrow`, `castWide`, `cast15` and `cast120`. Each has a `pair.log`, including the rejected 120 Hz capture. The clock runs are `signalBell60`, `signalBell30`, `signalMill60` and `signalMill30`. The original cancellation, focus, handover and lighting tests are `finalRelayB`, `finalRelayF`, `finalRelayLampB` and `finalRelayLampF`. The touch replay `finalRelayTouch` includes 300 frames. Check frames 170, 225 and 243 for cancellation, hold and release.
