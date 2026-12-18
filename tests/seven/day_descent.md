# The first turn into the Foundry tunnel

The earlier [full runs](day_outline.md#full-routes) slowed down about 3.03 seconds into play on the low valve route. Looking back over the ramp also brings the small pieces of brass from the previous exchange back into view. A delayed frame can occur well after the shot. The test therefore follows the whole change of direction, including the next turn towards the tunnel mouth.

## Isolation

The pilot pressed the chapter button, skipped the opening after the covered title, then followed the existing HUD markers. It made ten attacks on the way to the corner. Shots one, four through eight and ten hit actors. Two early impacts and the one near 3 seconds hit the level. The last actor was the fifth arrival, at 23.18 m. The seven targets by arrival number were 3, 4, 3, 1, 1, 4, 5. No enemy contact occurred between the third wall mark and the last hit.

Diagnostics under `tmp/seven/day24` used the same route, without image readback. The table reports the longest interval between display callbacks from 2.88 through 3.54 seconds. This was the initial comparison window. Each folder contains a launch log and the complete timeline in `result.json`. The visual omissions applied only to the indicated scratch scripts.

| Change in the diagnostic | Folders | Peak intervals in ms |
| --- | --- | --- |
| Original presentation | forgeStepA, forgeStepB, forgeLive, forgeLive2 | 56.21, 56.29, 58.61, 51.87 |
| Hide wall impact meshes | forgeSurface | 50.81 |
| Mask just the visible brass mesh layers | forgeShell, forgeShell2, forgeShell3 | 40.60, 36.89, 35.80 |
| Sample the finish near the film camera on draw five | forgeNear | 61.89 |
| Sample it beyond the local light on draw ten | forgeFar | 36.17 |
| Reuse the edge quad at 1.3 m on draw eight | forgeEdgeNear | 56.35 |
| Reuse the same quad at 18 m on draw eight | forgeEdgeFar, forgeEdgeFar2, forgeEdgeFar3 | 37.65, 37.78, 36.94 |

The [Foundry scene](../../game/greyline/foundry/FieldFoundry.tscn) now supplies the existing brass finish to [FieldEdge](../../effects/seven_edge/field_edge.gd). The distant preview uses the existing offstage quad and camera during the scout preview on draw eight. The quad releases its mesh and material at post-draw. No additional title step, physics body, sound, gameplay signal or visible overlay is involved. The live effects still have their original positions, materials and lifetime. Belfry receives no additional sample.

## Reproduction

Run the [opening check procedure](day_climb.md#run-the-check) with `--script res://tests/seven/day_descent.gd`, `order=low_high`, `cuts=skip`, `guide=on`, `shots=off`, `seed=5403`, `--v2-seed=54` and `--language=en`. Keep the real 30 Hz cap, low quality, 844 × 390 and an empty HOME on every launch. Use `variant=off` to clear only the optional finish before the eighth draw or `variant=live` to retain the scene setting. Require a positive `DAY_DESCENT_RESULT` count with zero failures, clean logs and a successful JSON result. The [test](day_descent.gd) follows 3.7 seconds of play and checks the title, all nine arrivals, surface hits, victim order, the last finisher offer and restoration of the pool. Mesh centres in the frustum establish camera direction. They cannot establish pixel visibility behind a wall.

### Integrated comparison

The first integrated control peaked at 3.550 seconds, just outside the original window. Report both the maximum from 2.75 seconds to the end of every run and the maximum over **all** gameplay after the initial handoff. The handoff is the first playable draw. The title column sums the 18 covered intervals and excludes the earlier wait from pressing the menu button. Times are in milliseconds on the desktop Apple M2, Godot 4.7.2 Compatibility, Dummy audio. These are host callbacks with shared driver caches. They do not measure GPU execution or phone latency.

The run order was On A, Off A, Off B, On B, Off C, On C, On D, Off D. Each pair uses the same guide, pilot seed, encounter seed, settings and route. The number of loose pieces in the frustum varies across launches. The camera observed at least eight in every pass. A change of one physics tick can also move an impact between adjacent draws.

| Folder | Title | Eighth draw | Handoff | Initial window | From 2.75 s | Peak after handoff |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| forgeOffA | 5902.84 | 219.57 | 73.14 | 38.68 | 58.70 | 58.70 |
| forgeOnA | 5912.22 | 231.60 | 83.25 | 35.95 | 35.95 | 38.75 |
| forgeOffB | 5920.38 | 228.81 | 79.27 | 60.45 | 60.45 | 60.45 |
| forgeOnB | 5915.77 | 233.15 | 80.47 | 35.97 | 35.97 | 37.34 |
| forgeOffC | 5944.11 | 228.94 | 82.21 | 60.71 | 60.71 | 60.71 |
| forgeOnC | 5929.06 | 233.22 | 79.84 | 37.37 | 37.37 | 37.87 |
| forgeOffD | 5908.35 | 219.88 | 78.51 | 50.71 | 50.71 | 50.71 |
| forgeOnD | 5905.15 | 233.28 | 82.92 | 36.46 | 36.46 | 39.25 |

All eight processes passed 360 checks over 890 playable draws. Each kept the same three wall marks, seven targets and finisher offers on actors 3, 4, 1 and 5, with zero missing draws. The median of the four peaks from 2.75 seconds fell from 59.58 to 36.22 ms. The initial window alone gave 55.58 and 36.22 ms. Across all gameplay after handoff, the median of the peaks fell from 59.58 to 38.31 ms.

This moves work into the title. Median draw eight rose from 224.35 to 233.19 ms. Overall title medians were 5914.36 and 5914.00 ms. The handoff median rose from 78.89 to 81.69 ms. Keep the sample for the repeated improvement during movement. The first playable draw and the long wait under the title remain unresolved.

### Other openings and an interruption

The existing [upper route test](day_outline.md) in `forgeUpper` passed 55 checks in 91 playable draws. The scout and spitter still offered finishers. The two strike samples retained their distances of 1.10 and 16.31 m. The initial handoff took 82.45 ms and the highest subsequent interval was 44.10 ms.

[The separate edge runs](edge.md) in `tmp/seven/edge/forgeEntryB`, `forgeEntryF` and `forgeEntryH` passed 212, 207 and 215 checks. Use the `timing` option on all three, adding `slow_cover` on the two 60 Hz clients. Medium Belfry at fixed 60 Hz retained five samples. Low Foundry at 30 Hz and high Foundry at 60 Hz each had six. In every case the staging camera saw the sample while the play view excluded it and the shutter was opaque.

A separate [rotation check](day_steel.md#turning-the-display) at 30 Hz low used `tmp/seven/day24/descent_hold.gd` with `rotate interrupt quiet` in Foundry. The staging camera continued during a four-draw portrait hold after title step seven. The single brass sample occurred on staging step eight, with the title still on seven and the game paused. The mesh and finish were cleared. Normal play resumed at 844 × 390 with all six selections intact. The `forgeTurn` run passed 150 checks over 233 updates. This rotated a desktop window. It did not exercise a physical device sensor.

### Full routes

Use the [same route driver and seeds](day_outline.md#full-routes) with the output label `descentRoutes`, encounter seed 54, English, 844 × 390, real 30 Hz cap and low quality. The four separate processes in `tmp/answer/descentRoutes` passed 192 checks over 4,468 playable draws. All four closed both valves in order, retained the 18 covered draws and completed without a death. Every game log had the 48-check marker and no reported failure, error, warning or leak. The table gives display intervals in milliseconds. The handoff is included in the play distribution.

| Run | Turns | Kills | Draws | P50 | P95 | P99 | Play peak | Handoff | End peak |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `000_low_low_high_watch` | 14 | 29 | 992 | 33.38 | 36.45 | 39.96 | 79.07 | 79.07 | 249.27 |
| `001_low_high_low_watch` | 14 | 31 | 1138 | 33.31 | 40.02 | 43.02 | 79.09 | 79.09 | 241.39 |
| `002_low_low_high_skip` | 15 | 30 | 1120 | 33.33 | 36.33 | 39.93 | 81.84 | 78.19 | 242.95 |
| `003_low_high_low_skip` | 17 | 31 | 1218 | 33.32 | 37.28 | 41.62 | 64.26 | 64.26 | 241.12 |

Neither low-first route had a playable interval above 50 ms between the first draw and the high gallery. The previous pair reached 54.47 and 55.29 ms near 3.03 s. The route log only retains individual slow samples above 50 ms. Use the short pilots above for exact turn timings.

The gallery remains expensive. The watched low-first pass reached 76.71 ms at 21.43 s and 60.84 ms at 22.62 s. The skipped pass took 81.84 ms near (33.2, 5, 17) at 20.70 s, compared with 76.47 ms there at 20.69 s previously. It also took 54.64 ms at 21.09 s. Higher-first P99 rose from 39.43 to 43.02 ms watched and from 38.38 to 41.62 ms skipped. The last cut peaked at 125.91–130.23 ms, followed by end screens above 240 ms. Kills and turns differed between some launches. These whole-route checks support completion and removal of the early slow sample. They cannot establish an overall speedup or identify the cause of later costs.

### Gallery observation

The scratch observer `tmp/seven/day24/gallery_watch.gd` inherits the route matrix. It assigns the observed combat signals to the following display callback without image readback. Repeat the skipped low-first command above with the observer as the script, pilot 5403, a new HOME and a separate CHECK_OUT. Keep the same encounter seed, guide and graphics. The `galleryIntro` run passed all 48 checks with the same valve sequence and no death. It recorded 556 playable intervals between 13 and 31.5 seconds. At 20.687 s and 21.070 s, draws 663 and 674 took 81.97 and 58.17 ms. The portions from pre-draw to post-draw took 53.50 and 30.57 ms.

The camera rotated from facing down the gallery to looking behind the player. Neither slow draw had a new shot, hit, state change, damage signal, finisher offer, pickup, blast or reload step. The preceding spitter had offered a finisher at 20.387 s, followed by another shot at 20.520 s. The next spitter offered one at 20.837 s. This leaves ongoing or newly revealed effects and environmental surfaces as candidates. Timing alone cannot distinguish them.

A second diagnostic in `galleryOmit` ran `gallery_omit.gd` with the same settings. The script set the 40 pooled brass meshes to layer zero after 16 seconds for that process only. All 48 checks passed. The peaks in 20.30–20.90 and 20.90–21.35 s were 40.60 and 34.89 ms. A separate interval reached 55.78 ms at 18.37 s. The contact sequence diverged. The second pilot hit one spitter at 2.43 m before a xeno telegraph, compared with two spitter contacts and an intervening kill in the first. Discard this pair for causal attribution. Match camera vectors and victim order as well as the random seed before testing any other finish in production.
