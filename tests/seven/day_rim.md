# First armour loss on a relay scan

The [overlap check](day_cross.md#after-the-taller-reflection) repeatedly found a long first draw when the pilot lost the last armour cells and seven health points during a real cast. The camera should already be following the player when the fracture appears. The red rim, both loss amounts and the directional split need to stay on that draw.

## Isolation

Six diagnostic processes ran the same Foundry approach with the desktop window at 844 × 390, low at 30 Hz, English, seed 54 and Dummy sound. All passed the 22 original checks. The probes recorded each component in `tmp/seven/day24/<folder>/result.json` under `data.cost`. Times below are milliseconds. The interval ends when the draw presenting the first pulse finishes. Draw is the time between the renderer's two callbacks. The damage call is the synchronous time spent calling the player method.

| Folder | One change from the overlapping case | Interval | Draw | Damage call |
| --- | --- | ---: | ---: | ---: |
| `splitAll` | None | 49.09 | 18.45 | 0.527 |
| `splitNoGrade` | Remove the temporary grade boost | 49.71 | 18.82 | 0.652 |
| `splitStill` | Set camera strength to zero | 51.01 | 19.86 | 0.632 |
| `splitRead` | Hide the loss amounts and bearing | 41.19 | 17.40 | 0.530 |
| `splitNoEdge` | Hide the health edge's canvas layer | 38.29 | 7.91 | 0.591 |
| `splitNone` | Cast alone | 34.45 | 7.38 | — |

Only the last case omitted damage. The five overlapping cases all kept the same 0.25 light budget, one target among eight and the 77-tick flight. The hidden rim still had strength 0.1483. The grade remained active at 0.4243 with that rim hidden. The older shot blur layer was invisible in all six samples. These changes to visibility and settings were diagnostic only.

The earlier title experiment had shown the child rectangle while its owning layer was suspended. `splitChild` confirmed the child had `visible` set but failed `is_visible_in_tree()`. Its first contact still took 50.18 ms. Allowing the parent to draw as well in `splitLayer` brought the interval to 36.75 ms. Lending the same material to the colour grade in `splitBorrow` gave 39.93 ms. The scene's own covered shade in `rimShadeMill` and `rimShadeMillLate` gave 37.99 and 38.31 ms against 50.90 ms with the default shade in `rimOffMill`. In Belfry the covered shade gave 17.27 ms for the late break. These samples locate a first-use cost. There is no compiler or GPU trace identifying its origin.

## Chosen change

On the fourth existing draw of the opening, [Orders](../../game/induction/orders.gd) temporarily assigns the live damage material to the full-size shade behind the opaque shutter. Its original material returns immediately after the draw. The original effects layer stays suspended. The game still determines all edge strength and timing. The covered draw is before the first spoken line. No extra title step, texture, camera, feedback event or health change is needed. All later cuts retain their previous handling.

## Repeat

Start with the [live overlap setup](day_cross.md#reproduce). Use the script `res://tests/seven/day_rim.gd` and require a clean console plus `DAY_RIM_RESULT` with positive checks and zero failures. Use one renderer and fresh profiles for each run. The field test sends simulated touches to the actual game controls on the desktop. Only the first incoming loss is staged. Run both `break=before` and `break=after`, and repeat each with `unprimed` to turn off the material substitution before draw four. The control argument changes only that one setting. The player damage method, relay, enemies, grade and halo rules run normally.

- `capture` saves the third, fourth and fifth title draws and the first impact. Compare corresponding title PNGs at identical chapter, viewport and quality.
- `turn` attempts a swap and skip on the covered draw, then holds portrait for four draws. Check the return to landscape and subsequent cast.
- `quiet` disables flash and camera motion. `break=alone` keeps the normal pulse and omits the damage.
- Use only uncaptured runs without rotation for pacing. `data.cover` records the title, `data.edge` the first live rim and `data.rows` the cast. Keep the first title interval separate because it can include loading the level.

## Paired timing

The sixteen client runs on Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility passed 1,360 checks. Each pair used fresh profiles with the same encounter seed, English lines, screen size and cap. Foundry ran on low at 30 Hz, Belfry on medium at 60 Hz. Each row lists the control followed by the normal client. The control folder adds `Off` to the name under `tmp/seven/day24/`. In Foundry pairs 1 and 4 ran normal first. Pairs 2 and 3 ran control first. Belfry reversed those orders. The five-draw peak includes two draws either side of the pulse. The final column is the inside-draw duration of the fourth covered title frame. All times are milliseconds.

| Pair | Loss order | Pulse interval | Inside draw | Five-draw peak | Title draw four |
| --- | --- | ---: | ---: | ---: | ---: |
| `rimF1` | Before | 49.85 → 39.75 | 19.08 → 8.03 | 49.85 → 39.75 | 115.28 → 119.33 |
| `rimF2` | After | 49.68 → 39.54 | 19.16 → 8.67 | 49.68 → 39.54 | 113.64 → 119.34 |
| `rimF3` | Before | 51.34 → 37.67 | 19.50 → 8.12 | 51.34 → 37.67 | 113.66 → 121.25 |
| `rimF4` | After | 51.08 → 40.67 | 20.32 → 8.44 | 51.08 → 40.67 | 113.49 → 119.26 |
| Foundry median | Both | 50.465 → 39.645 | 19.330 → 8.280 | 50.465 → 39.645 | 113.650 → 119.335 |
| `rimB1` | Before | 23.94 → 19.71 | 12.60 → 8.15 | 23.94 → 19.71 | 233.68 → 233.30 |
| `rimB2` | After | 24.25 → 18.99 | 11.77 → 8.37 | 24.25 → 18.99 | 229.31 → 238.71 |
| `rimB3` | Before | 24.11 → 20.49 | 12.87 → 8.67 | 24.11 → 20.49 | 230.39 → 232.38 |
| `rimB4` | After | 25.86 → 20.67 | 14.47 → 8.14 | 25.86 → 20.67 | 227.60 → 238.52 |
| Belfry median | Both | 24.180 → 20.100 | 12.735 → 8.260 | 24.180 → 20.100 | 229.850 → 235.910 |

The scan followed release by 77 physics ticks and the shared halo stayed at 0.25. The first visible health edge retained 0.1483 strength at 30 Hz and 0.1727 at 60 Hz. The eight Foundry clients scanned one target among eight enemies. All eight Belfry clients had two enemies outside the scan. The title still used 18 and 16 draws respectively. The median sum of time inside those draws went from 6,055 to 6,038 ms in Foundry and 6,142 to 6,144 ms in Belfry. Startup varied between clients. The fourth draw itself cost about 6 ms more in each room. All eight overlap pairs improved. Both medians still exceed one interval at the requested cap.

## Title and input controls

`rimTurnF` and `rimTurnB` passed 110 and 104 checks including the covered swap, skip attempt and four-draw portrait hold. The normal shade was already restored under the turn prompt. Both returned to the same item and successfully cast.

The four `capture` clients in `rimShotF`, `rimShotFOff`, `rimShotB` and `rimShotBOff` passed 356 checks. Across all six pairs of title images the largest absolute RGB difference was zero. The seal and English text remained visible. The live frame in each room showed the left split, the five empty armour cell dividers, both numbers and the gripped item. The moving actors and camera can differ between processes in the impact frame. Only the title pairs are exact image comparisons. The capture and turn clients are excluded from the pacing table.

The four uncaptured controls passed 344 checks. `rimAloneF` and `rimAloneB` took 34.72 and 20.28 ms to present the pulse. `rimQuietF` and `rimQuietB` took 41.19 and 19.70 ms with the damage in place and both camera motion and flash disabled. The edge stayed hidden at zero strength in all four. These single samples check the preference and event paths. The isolated Belfry run also took 6,585 ms inside the title draws, longer than the paired runs. Timings can vary between processes.

[Testing both thumbs](day_suspend.md) covers focus notifications and the real pause menu before the first release, before the first switch and during the flight.

## Re-entry and other covered surfaces

The two [sight checks](sight.md) at fixed 60 Hz on low passed 560 checks in total. `rimSightBell` used 844 × 390 and `rimSightMill` used 640 × 360. Both cutout sides, held turning, the low-health warning, a paused finisher, death and re-entry passed. The subsequent [equipment checks](day_steel.md#reproducing-the-integration-check) in `rimSteel` and `rimSteelB` passed 144 and 118 checks across 233 and 428 updates. Foundry included the four-draw portrait hold on draw seven and quiet feedback. Both chapters accepted exactly two full three-item cycles after title preparation.
