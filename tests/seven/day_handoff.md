# Returning from the opening scene

The first playable interval includes the wait for an update, the end of the film, the work before rendering and the draw itself. In the skipped Foundry opening the last film frame to first gameplay frame took 76.48 ms in a low 30 Hz run. Only 11.62 ms fell inside the render callbacks. The stretch from the end of the film to the start of rendering took 31.93 ms. The first question was which controls were drawing in that stretch.

## Observation and change

The earlier HUD still supplies damage arcs, the hit marker, reload ring, prompts and other cues. It sets the classic panels to zero alpha in mission mode. Those panels continued to request text and icon draws at the exact moment that the field readouts and touch controls first appeared. A separate trace connected to CanvasItem draw signals also saw the old inventory bar and the badge, including its child controls. The signal time includes work between callbacks. It cannot be assigned to a single icon.

[The HUD](../../game/hud/hud.gd) now hides the floating group, status strip, key group, classic inventory strip and the old objective label and icon in the two field chapters. It applies the same rule when the chapter palette changes or either mode changes. The previous alpha guard still covers self-managed controls such as the temporary item card. The same HUD can return to the floating or status layout. No input, speech, camera, cue timing or active readout has been moved.

## Reproduction

Follow the [isolated switch setup](day_switch.md#reproduction) with `res://tests/seven/day_handoff.gd`, an English profile and seed 54. Use 844 × 390 with the corresponding saved tier and frame cap. Run one client at a time. Require `DAY_HANDOFF_RESULT checks=31 failures=0` and no engine warnings or errors. The script uses the ordinary touch preview and skips after 0.22 seconds of the opening. It never forces a draw or reads the picture. The ordinary journey test exercises the menu and longer path separately.

The [observer](day_handoff.gd) records four successive durations in milliseconds in `result.json`. The interval begins at the last post-draw callback. It splits at the process signal, the completion signal after the game has resumed, the pre-draw callback and the next post-draw. The last point measures the engine callback only. The first live image must have a current player camera, a visible damage layer and touch action, and populated health, armour, ammunition and objective labels. The draw count covers the six named roots through the first few playable updates. It excludes their descendants. After timing stops the test refreshes the alternate layout, checks both classic layouts and re-enters the field presentation in reverse setter order.

## Local comparisons

These are fresh Godot 4.7.2 Compatibility processes on macOS 26.5.2, Apple M2, Dummy sound and desktop touch simulation. Their separate homes do not clear system caches. The table gives individual readings in milliseconds, in order before, after and repeat. The interval before rendering starts at the completion signal. Absolute totals include the preceding frame wait.

| Chapter and preset | Classic root draws | Before rendering | Within render callbacks | Whole interval |
| --- | --- | --- | --- | --- |
| Foundry low 30 | 5 / 0 / 0 | 28.37 / 22.41 / 17.86 | 13.70 / 13.21 / 10.69 | 68.68 / 65.92 / 59.59 |
| Belfry low 30 | 6 / 0 / 0 | 32.10 / 27.73 / 24.80 | 17.80 / 14.86 / 13.79 | 80.56 / 74.69 / 67.80 |
| Foundry medium 60 | 5 / 0 / 0 | 33.65 / 21.03 / 89.44 | 12.29 / 15.50 / 13.53 | 54.08 / 39.01 / 112.04 |

The baseline at `59d4a0f1` failed ten assertions in each configuration, all for the transparent panels. All six integrated runs passed. Each low pair showed less work before rendering and a shorter total interval. None reached a one-frame return. The 112.04 ms medium outlier occurred with zero classic draws and remains in the results. The timing spread on that tier prevents a reliable speedup estimate.

Files are in `tmp/seven/day24`. Use `handoffBase`, `handoffAfter` and `handoffRepeat` with suffixes 1, 2 and 3 matching the table rows. The earlier independent clocks are in `liftMillLow`, `liftBellLow` and `liftMillMid`. The heavier draw-signal probes in `traceLow1`, `traceLowB` and `traceMid1` are for attribution only.

## Follow-up checks

Two further medium 60 Hz processes, `handoffMidA` and `handoffMidB`, showed 17.98 and 23.63 ms from completion to pre-draw. The full intervals were 44.59 and 52.15 ms. All 31 checks passed in each run. Neither process repeated the 112.04 ms delay. Its cause remains open.

The [rotation and selection checks](day_steel.md#turning-the-display) ran again after integration. `handoffPix`, `handoffQuiet` and `handoffBell` passed 172, 144 and 136 checks. Comparing the twelve fixed captures in `handoffPix` with `steelGuardPixb`, the eight Far Beacon and Last Light images were pixel-identical. The four Track Cutter images differed within columns 485–674 around the moving blade. All three first draws had zero model pixels in the measured centre and exposed 7,858, 17,147 and 8,220 pixels respectively.

The rendered English `tests/induction/field_hud_dusk.gd` check in `handoffHud` passed 78 checks, including real control prompts and field exit. `classicFinalHF` used `tests/doom/m1_level_hud.gd` headless for 32 layout and portrait checks. The negative control `noViewFinal` deliberately disabled rendering and stopped at step two with one failure and zero covered updates.

## First climb in a normal journey

Repeat sample 003 from the [Foundry matrix](day_steel.md#journey-with-the-integrated-sample) with the upper valve first, English, story skipped, pilot 5403, encounters 54, low at 30 Hz and 844 × 390. The two integrated runs completed with 31 enemies defeated, zero player deaths, 18 title steps, four story cuts and 48 successful checks each. Both used the menu touch and ordinary player camera. The intervals below are milliseconds.

| Folder in `tmp/answer` | First playable draw | At 0.63 s | Inside render at 0.63 s | Play P95 | Play P99 |
| --- | ---: | ---: | ---: | ---: | ---: |
| steelFrameRetry, before | 80.82 | 168.46 | 142.06 | 41.22 | 43.03 |
| handoffHighRetry | 64.23 | 85.68 | 60.12 | 34.46 | 41.43 |
| handoffHighSecond | 85.79 | 92.40 | 65.20 | 41.70 | 44.77 |

Both repeats still showed a slow frame at the same point (24.65, 2.0, 47.3), with four active enemies, exactly 18 draws after the first playable image. This repeatable delay is distinct from the return of the HUD. The journey samples do not establish a consistent total frame improvement. The end screen also took 240.13 and 233.86 ms on the two integrated runs. Keep those separate from live gameplay percentiles.
