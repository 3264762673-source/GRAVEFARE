# A return above the gauntlet

In the Foundry two-thumb cast the incident light appeared to be hidden by the pillar. The camera ray from approximately (22.34, 3.53, 43.61) actually reaches the lamp near (26.02, 0.34, 36.26). The lamp projects to (415, 315) in the 844 × 390 image. In the original low-tier run, hiding the first-person model and UI exposed 2,311 pixels at 18 ms. The real view exposed only 56. Looking down while keeping the model and UI exposed 1,855. The forearm is over the core.

The new reflection reaches higher on a continuous vertical face. The lamp and the hand stay where the simulation put them. Reuse the nearest hit from the four cardinal directions among the 24 existing spoke tests. Check the corners of the upper wash against the oriented collision box. A short block, overhanging edge, other shape or slope keeps the short patch. The wall uses the existing contact batch, depth test and 190 ms light fade. The upper reflection also follows the user's flash setting and the 0.25 halo multiplier during armour loss. No new light, collision query, mesh slot or gameplay event is needed.

## Repeat

Use [the overlap setup](day_cross.md#reproduce) in an imported project with the [isolated profile](day_switch.md#reproduction). Keep chapter 2, the 30 Hz cap, 844 × 390, encounter seed 54, English and Dummy audio. Select matching quality in the profile and the tier argument. Run one process at a time. Use `res://tests/seven/day_pier.gd` for the script. Require `DAY_PIER_RESULT` with positive checks, zero failures and a clean log. Compare the output with the following command.

```bash
.venv/bin/python tools/field/seven_pier_pixels.py "$CHECK_OUT"
```

The detector expects 108 frames. Each of six views brackets eight paired ages with two fully masked images. Only the extra wall response changes between each pair. The lamp, debris, fracture, clock, camera and random turn stay the same. This is a paused image study following a real cast. Use `day_cross.gd` without image readback for timing.

- `play` retains the original pose and HUD. `bare` removes the model and UI from that same camera. `aim` looks down from the same eye with both restored.
- `front`, `pillar` and `side` use sampled walkable ground at equal horizontal distance. Four rays check cover from the centre to 1.5 m above the source. The rear view must hit `Pillar_26_34` at every height.
- A changed pixel has at least one RGB channel that differs by 10 of 255 or more. For early play samples the extra reflection should recover more than 120 such pixels outside the covered core. Its maximum added channel value stays below 43. A direct leak behind the pillar, a drifting background, any residual difference above one step after 224 ms or a change above one step with flashes disabled fails the test.

## First trial

The initial image study used `arcLowView` and `arcMidView` under `tmp/seven/day24`. The first modified client, `arcRiseLow`, stopped without a result marker. Discard it. The early comparisons `pierLow`, `pierMedium` and `pierHigh` then passed the scene checks but failed the late image check. Changing the transform of the quad and shrinking it back in the shader left a few pixels that differed by up to 6 of 255. The accepted version keeps the original transform and raises only the upper vertices while the pulse is bright.

## Paired measurements

The four clients on Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility passed 162 scene checks each. Each image comparison passed with `DAY_PIER_PIXELS_RESULT frames=108 failures=0`. The data and matching pairs are in `tmp/seven/day24/<folder>/`. Each row compares the prior height with the taller wash in the same frame. The numbers measure the visible area of the pulse against its masked control, in pixels. Peak is the largest added channel difference in the normal play view at 18 ms. Rear dust is the area still visible around the edges of the pillar at 140 ms.

| Folder | Tier | Fracture order | Play 18 ms | Play 35 ms | Peak / 255 | Rear dust |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| `pierFinalLow` | Low | Before | 54 → 360 | 66 → 325 | 26 | 3,997 |
| `pierFinalMedium` | Medium | After | 56 → 365 | 65 → 337 | 30 | 3,882 |
| `pierFinalHigh` | High | Before | 57 → 363 | 67 → 334 | 26 | 4,428 |
| `pierFinalQuiet` | Low, flashes off | Before | 0 → 0 | 0 → 0 | 0 | 3,307 |

The added light stays above the forearm and is subtle during fracture. The original pulse centre remains occluded in play. Both early samples behind the pillar had zero visible pixels in every run. The later dust can travel around the flanks. Disabling flashes still leaves mechanics and later dust intact. The six views in each run matched their controls within one channel step from 224 ms on. The image study establishes visible area on the sampled desktop frames. Recognition during a moving fight on a phone still needs a device test.

## Existing scene checks

The same source also passed 748 checks in four separate fixed-step clients. Keep separate profiles under `tmp/seven/cinder/<folder>/home` for these cases. All four used the same seed, desktop resolution and Dummy driver as above. Use `--fixed-fps` in place of `--max-fps`. Require the script's own result line and a clean log.

| Folder | Script under `tests/seven/` | Step | Checks | Observation |
| --- | --- | ---: | ---: | --- |
| `pierStation` | `spanwatch_pulse.gd` with `low` | 30 | 121 | At most 22 positional lights over five views. The largest mean central plume change at 224 ms was 0.081 of 255 rounded up. |
| `pierArmor` | `cinder_priority.gd` | 30 | 365 | 48 scans from 48 releases. Both event orders, camera replacement and menu exit passed. |
| `pierOverlay` | `cinder_overlap.gd` with `tier=medium` | 60 | 156 | The directional mark and both loss numbers survived. The 16 sectors of the control rim remained visible. Six scans including pause and resume. |
| `pierCarry` | `cinder_chapters.gd` | 60 | 106 | Entered Belfry on low at full flash and Foundry on medium at 0.38. Left each plume at 400 ms. The previous slot did not carry over. |
