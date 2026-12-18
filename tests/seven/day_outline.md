# Foundry • The first distant finisher and the gallery strike

The two long intervals in the [opening pilot](day_climb.md#contact-ownership-on-the-two-late-draws) occurred when actors 3 and 8 first offered a finisher. The offers share a marker. The third arrival is a scout at about 25.2 m, beyond the strike receiver's reach. The eighth arrival is a spitter at about 15.6 m. On this hit the strike still owns the torso when the finisher arrives. The outline waits for the hit material to release it.

## Separating the two effects

All experiments used the same English upper-first approach, a fresh HOME, low quality and an 844 × 390 rendered desktop window capped at 30 Hz. The scratch folders below are in `tmp/seven/day24`. The first group ran before the new preparation. Layer and material changes in the isolation probes lasted only in those test processes.

| Probe | Interval on the named cue |
| --- | --- |
| `lanceBase` | 51.95 ms on actor 3 and 58.71 ms on actor 8 |
| `lanceM3`, `lanceM8` | Hiding just the overhead seal on the respective arrival left 51.98 and 57.75 ms |
| `lanceO3`, `lanceO8` | Withdrawing the outline on the respective actor gave 31.34 and 55.38 ms |
| `lanceBody` | Drawing the outline on the covered scout's torso gave 34.41 ms on actor 3, with all live highlights intact |
| `lanceSkin8` | Removing only the spitter's torso contact still gave 58.58 ms on actor 8 |
| `lanceChips8`, `lanceChipsB`, `lanceChipsC` | Hiding the small contact quad for actor 8 gave 34.89, 33.27 and 36.76 ms |
| `lanceStill` | Holding the camera at its earlier angle for rendering gave 56.26 ms on actor 8 |
| `lanceMove`, `lanceMoveSeat` | Moving the existing close sample at pre-draw gave 55.60 and 61.74 ms |
| `lanceLate` | Repeating the close sample during the ninth covered draw gave 56.46 ms |
| `lanceFull`, `lanceFullB`, `lanceFullC` | Keeping the close pass and repeating it beyond the local key gave 35.34, 34.56 and 37.06 ms |

The [Foundry scene](../../game/greyline/foundry/FieldFoundry.tscn) supplies the real outline and one additional camera-relative position. [The scout](../../game/greyline/foundry/foundry_warm.gd) samples the outline on its existing eighth draw while its eyes retain the hit flash. The prior torso material and lights return immediately after that draw. [The strike receiver](../../effects/seven_strike/rack.gd) uses the same quad and shader at 1.10 and 16.31 m on draws three and nine. It restores the hidden quad and releases the material each time. This preserves all three surface families, every live marker, the original receiver pool, the input window and the 18 covered draws. Belfry leaves the second position at zero.

## Repeat the comparison

Follow [the opening procedure](day_climb.md#run-the-check) with `--script res://tests/seven/day_outline.gd`. Use the same two seeds, cap, renderer, resolution, fresh profile and menu route. Append `outline=off filings=off` to the user arguments for the control. Disable either option individually to inspect the other one. With both on, use the default arguments. Require a clean log, a positive `DAY_OUTLINE_RESULT` check count, zero failures and `ok` in the JSON. The test observes the first two contacts of interest without reading back images. It also checks that preparation emits no hit or finisher, that the original material returns and that both live effects appear.

In `data.rows` find each `cue_3_finisher_ready` and `cue_8_finisher_ready` event. For each take the largest `gap` from two draws before through two draws after. Compare these peaks even when the pilot hits one physics tick earlier. The first playable interval begins at handoff. The sum of `data.title` excludes the wait from menu selection to the first title. These are desktop engine callback intervals, with no physical phone, touch latency or GPU timing claim.

## Results on 15 December

Fresh processes on Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility, Dummy audio. No driver cache was cleared. The run order was Both A, Prior A, Prior B, Both B, Body Only, Chips Only, Prior C, Both C, Both D, Prior D. The paired rows below are in milliseconds. The three actor columns are five-draw peaks. The last column is the maximum over the remaining playable draws after the initial handoff.

| Folder | Title | Title 8 + 9 | Handoff | Scout 2 | Scout 3 | Spitter 8 | After handoff |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `lancePriorA` | 5986.98 | 329.74 | 76.82 | 36.43 | 45.57 | 55.11 | 55.11 |
| `lanceBothA` | 6007.52 | 355.11 | 80.47 | 36.69 | 38.13 | 36.71 | 38.49 |
| `lancePriorB` | 5965.61 | 333.33 | 63.32 | 37.03 | 59.15 | 54.59 | 59.15 |
| `lanceBothB` | 6037.87 | 353.30 | 79.16 | 37.71 | 38.83 | 35.99 | 38.83 |
| `lancePriorC` | 6012.83 | 336.47 | 81.66 | 36.88 | 50.98 | 54.97 | 54.97 |
| `lanceBothC` | 6005.82 | 352.00 | 78.93 | 34.18 | 37.53 | 35.81 | 40.26 |
| `lancePriorD` | 5970.98 | 328.18 | 79.44 | 36.55 | 57.70 | 56.81 | 57.70 |
| `lanceBothD` | 6035.83 | 353.26 | 72.85 | 37.26 | 37.67 | 38.31 | 38.42 |
| `lanceBodyOnly` | 6011.56 | 340.28 | 79.78 | 37.42 | 38.86 | 55.11 | 55.11 |
| `lanceChipsOnly` | 5961.94 | 340.45 | 69.62 | 37.91 | 56.18 | 36.45 | 56.18 |

The four control medians were 54.34 ms at the distant scout and 55.04 ms at the spitter. The corresponding prepared medians were 37.90 and 36.35 ms. Each improvement survived disabling the other one. In Prior C the spitter hit came one draw before the offer. Using the offer alone would have reported just 8.54 ms and missed the 54.97 ms contact. The first scout stayed close to 37 ms.

The median sum of covered draws rose by 42.70 ms, including 21.75 ms across draws eight and nine. The median first playable return was 78.13 ms before and 79.05 ms after. This remains a separate handoff problem. The median of the highest remaining playable interval fell from 56.41 to 38.66 ms. Even with preparation several frames missed a 33.33 ms budget.

The ten runs passed 530 checks across 905 playable draws. Each had nine arrivals, seven contacts, no player damage, zero missed draws and the same live offers in order on actors 2, 3, 8 and 9. Both fully prepared and control cases preserved the player profile and returned to the menu.

### Full routes

The [full route driver](../../tools/field/greyline_routes.py) ran both English valve orders from the menu with watched and skipped scenes. Run it with the engine path, a new label and the flags `--seed 5402 --tiers low --film watch skip --language en`. Results are under `tmp/answer/lanceRoutes`. The watched pair uses pilot seed 5402, the skipped pair 5403. All four processes used encounter seed 54 and the same resolution and cap. Each passed 48 checks and reached the end without a death. The final five columns are engine intervals in milliseconds. The first four timings describe playable draws, including the handoff.

| Run | Turns | Kills | Draws | P50 | P95 | P99 | Peak | End peak |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `000_low_low_high_watch` | 14 | 28 | 1054 | 33.22 | 37.08 | 40.79 | 124.13 | 244.69 |
| `001_low_high_low_watch` | 14 | 31 | 1136 | 33.28 | 36.52 | 39.43 | 67.73 | 249.88 |
| `002_low_low_high_skip` | 15 | 30 | 1128 | 33.39 | 36.38 | 39.29 | 78.83 | 233.36 |
| `003_low_high_low_skip` | 15 | 30 | 1238 | 33.39 | 36.13 | 38.38 | 79.66 | 235.79 |

The low-first runs still produced a long playable interval near 3.03 s. At 22.30 s the watched low-first route reached 124.13 ms. The last screen took between 233.36 and 249.88 ms across the four runs. These costs fall outside the paired comparison. The short opening changes alone cannot establish pacing for the whole route.
