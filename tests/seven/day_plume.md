# When both creatures enter the relay plume

[The first study](day_wake.md) showed that the foreground grip had been covering the second step. Those hands now stay in place for both sides of the comparison. The next question concerns the earlier turn. At a fixed 15 Hz the first display shows an 18 ms glint and the next shows 133 ms of plume motion. By then a fold can cover a creature from the chest to the knees. The worse side switches between the two rooms.

## Measuring the actors

[The rendered check](day_plume.gd) inherits the two-actor approach, both damage orders, timed thumb drag and visible HUD from the earlier rig. Both actors advance with the actual displayed age. The mission is held for repeatability. Each client records every active display through one third of a second and retains the later 450 and 600 ms checks. Only presentation visibility changes on the sampled draw, after the event, motion and light updates. It is restored at post-draw. The four exposures use separate profiles.

| Suffix | Actors | Effect sheet | What remains visible |
| --- | --- | --- | --- |
| `_empty` | Hidden | Hidden | Room, HUD, light, contact batch and hands |
| `_dry` | Visible | Hidden | Both actors against that room |
| `_fog` | Hidden | Visible | The plume against the same background |
| `_live` | Visible | Visible | The player's full view |

The [comparison](day_plume.py) requires matching image size, graphics, flash, arm reaction, actor boxes, animation samples, camera, event order, draw index, angle, clock, halo, light and contact count. It rejects broken result markers, errors and missing frames. The crop starts at (126, 56) in an 844 × 390 frame and measures 592 × 238. The projected region for each actor extends 60 cm to each side and 1.89 m up from the floor. The lower region ends at 85 cm.

Subtract the empty view from the dry view at each pixel. Keep pixels in the actor region whose mean absolute RGB difference is at least 12 levels out of 255. Call that RGB vector **A**. Subtract the fog view from the live view to obtain **B**. Retained contrast is the projection of **B** onto **A**, divided by the length of **A**, clamped between zero and one. Equivalently, compute `clamp(dot(A, B) / dot(A, A), 0, 1)` and average across those pixels. This estimates how much of the original colour difference survives through the effect. The measure includes rendered actor edges and any local shading changes inside the box. It excludes hidden parts of the model, other parts of the room and low-contrast pixels. It cannot determine whether a player recognised the enemy.

The comparison also counts changes of at least ten RGB levels in the central circle of diameter 18% of screen height and on a lower-left patch of the travelling dust ring. It checks for unexpected visible changes before or at 90 ms, at or after 250 ms and whenever the halo is neutral.

## Selecting the fold weight

All three local shaders ran in the same fixed 15 Hz sequence with the original clock, early glint, light, dust and cinders. The run names use `Mill` for Foundry and `Hall` for Belfry. The two numbers in the last columns are the left Foundry actor at 200 ms and the right Belfry actor at 133 ms, loss first. These were the worst whole-actor observations in those original sequences.

| Trial | Treatment | Foundry | Belfry |
| --- | --- | ---: | ---: |
| `veil` | Original | 77.10% | 68.23% |
| `plumeA` | Reduce hot and cold opacity by separate amounts | 83.41% | 74.55% |
| `plumeB` | Give the broadest rolls the largest reduction | 83.5% | 73.2% |
| `plumeC` | Earlier opening of hot folds with a lighter reduction on smoke | 84.77% | 82.49% |

The twelve scratch trials passed 2,520 checks. The third trial also improved the right lower silhouette in Belfry from 65.04% to 79.47%. Some occlusion remained. Of the 611 lower pixels, 143 retained less than half their local contrast, down from 237. In both rooms at 133 and 200 ms, around 84–88% of the original count of affected pixels outside the central circle remained above threshold. A previous [attempt to delay the visible sample](day_wake.md#second-draw-at-15-hz) put light back in the sight and was discarded.

## Production change

The [shared vertex shader](../../effects/grey_blast/cinder/sheet.gdshaderinc) uses the existing overlap weight. The opening glint keeps its original intensity. Starting at 90 ms, hot rolls become more transparent than the rising smoke. The strongest separation lasts from 140 to 155 ms. By 250 ms the original opacity is restored. With the default overlap weight of 0.25, the minimum multipliers are 0.40 for hot folds and 0.685 for smoke. A neutral weight of 1 leaves both alone. The shader uses the same mesh, atlas, clock and draw. No extra fragment texture lookup, screen copy, light, actor lookup or event is needed. The early glint, dust ring, flying particles, ground reflection and lamp are in separate branches.

## Repeat

Use the [wake setup and isolated profiles](day_wake.md#repeat). Select `res://tests/seven/day_plume.gd` as the script in the launch function. Use a fixed display rate, encounter seed 54, English, 844 × 390, a visible window and Dummy audio. Keep the same machine and profile tier. The script uses the inherited `DAY_WAKE_RESULT` marker and writes extra crops for each event order. Run one client at a time.

For a single study, choose a fresh prefix and make four launches. Append `_empty`, `_dry`, `_fog` and `_live` to the prefix and pass `plate=empty`, `plate=dry`, `plate=fog` and `plate=live` respectively after the engine's argument separator. For a quiet study add `quiet` on all four. Keep impact detail enabled. The comparator uses NumPy and Pillow.

For a before-and-after check, the source at `2e34cb0b` has the test and original shader. Capture the four original exposures in an isolated checkout. With the revised shader use a new prefix and repeat the live and fog exposures. Only the sheet has changed. The comparator reuses the two original sheet-hidden views and rejects differences in the recorded poses and times.

```bash
.venv/bin/python tests/seven/day_plume.py tmp/seven/day24/veilGate
.venv/bin/python tests/seven/day_plume.py tmp/seven/day24/veilGate --candidate tmp/seven/day24/ventGate
```

The first command reports individual frames. The second also reports the revised values at the original weakest instants between 90 and 250 ms and the lowest change across all sampled instants in that interval. Regions with fewer than 80 foreground pixels are excluded from the minimum. An increase in a particular actor's contrast does not establish that all players could see both actors under every lighting condition.

## Matched desktop captures

The data under `tmp/seven/day24` use the prefixes `veil` for the original and `vent` for the installed change. Each pair uses four original exposures plus two new ones. In the first two studies the local driver `veil.gd` named the clip timestamp `finger`. The committed observer calls it `clip_time`. All six comparisons use the same calculations.

The table reports retained local contrast at the original weakest whole-actor instant. The last two columns give both orders at the same instant. Low, medium and high refer to the project tier, with the indicated fixed simulation rate.

| Study | Room and preset | Actor | Time in ms | Loss first | Pulse first |
| --- | --- | --- | ---: | ---: | ---: |
| Mill | Foundry low 15 | Left | 200 | 77.10 → 84.77% | 76.76 → 84.43% |
| Hall | Belfry low 15 | Right | 133 | 68.23 → 82.49% | 68.75 → 82.82% |
| Gate | Belfry medium 30 | Left | 200 | 89.79 → 92.90% | 89.79 → 92.90% |
| Forge | Foundry high 60 | Left | 167 | 67.62 → 83.90% | 67.80 → 84.04% |
| Ramp | Foundry low 30 | Left | 167 | 69.56 → 86.98% | 69.41 → 86.94% |
| Quiet | Belfry low 30, flash and camera response off | Right | 100 | 87.73 → 87.73% | 87.83 → 87.83% |

These six desktop studies passed 7,776 checks in 36 launches. They include 720 post-draw crops across 120 instants counting the two event orders separately. No valid left or right region, either full height or below 85 cm, lost mean contrast between 90 and 250 ms. The late and early controls passed. No change in the sampled dust-ring patch reached the ten-level threshold. The exposed pillar core gained 179.31–221.50 levels with full response and 9.80 with the quiet setting. All six rear controls gained zero.

At high quality in Foundry the plume still covered much of the sight early on. At 117 ms with loss first, 1,696 pixels of the 3,869-pixel centre changed by at least ten levels between revisions. Relative to the bare view, the count over threshold fell from 3,403 to 3,106 and the mean absolute difference from 30.06 to 21.32 levels. At 133 ms the count fell from three to zero. With pulse first the counts went from 3,404 to 3,105 and then from three to zero. Neither low 15 Hz view gained any central pixels over threshold at 133 or 200 ms. In the separate quiet study the complete live crops were identical. At the low and high settings a visual inspection confirmed the burning folds still travel past the shoulders, with the upper bodies easier to separate from the plume at the second step.

## Event and timing controls

At `42c6de81` the installed shader uses the third treatment. Import completed, all 1,444 scripts passed and the startup dependency gate passed nine checks without loading a server implementation. The headless clock and contact test passed 117 checks. [Priority](cinder_overlap.md#reproduction) passed 365 checks at each fixed rate of 15, 30, 60 and 120 Hz. This includes a second release, damage with armour left, health-only loss, a camera change, focus loss, slot reuse and retirement.

### Live approach

Using the [first encounter procedure](day_cross.md#reproduce), four separate launches passed 88 checks over 594 uncaptured draws. Only the incoming loss was injected. The pilot walked, held and released the real relay in each room. Both event orders produced one scan on tick 77, one loss, one pulse, a visible contact batch, the 0.25 weight and no residual bright slot. Low quality kept its lamp off and medium lit it. One of eight enemies was marked in Foundry. Neither of the two live enemies in Belfry was marked. The staged comparison above is the evidence for visibility of two approaching actors.

The files under `tmp/seven/day24` have the prefixes `wakeCast` [before](day_wake.md#live-approach) and `plumeCast` after. The first two measurements refer to the interval ending at the first draw showing the pulse. The last two give the largest interval among draws ending on physics ticks 83 through 92 after release, around the changing part of the plume. The sample clock is the desktop process clock. Physics ticks do not specify an exact displayed age.

| Suffix | Cap and tier | First draw before, ms | First draw after, ms | Later peak before, ms | Later peak after, ms |
| --- | --- | ---: | ---: | ---: | ---: |
| MillFirst | 30 low | 40.28 | 40.31 | 33.94 | 34.18 |
| MillLast | 30 low | 35.90 | 38.66 | 39.68 | 34.09 |
| BellFirst | 60 medium | 20.06 | 15.93 | 17.07 | 20.47 |
| BellLast | 60 medium | 23.99 | 22.59 | 21.18 | 18.72 |

The first and last suffixes indicate the order of the loss relative to the pulse. There is one launch per cell. In MillFirst the pilot stopped about eight centimetres from its earlier position. The other three matched their earlier positions. Intervals still exceed the nominal budget in both rooms. These measurements support the event and cleanup checks. They cannot establish a speed change, stable pacing or phone performance.

### Additional controls

Both rendered [overlap checks](cinder_overlap.md#reproduction) passed 199 assertions each, with reload enabled. The low 15 Hz and high 60 Hz profiles in `tmp/seven/cinder/plumeOver15` and `plumeOver60` each registered nine scans. At 0, 86 and 600 ms the rear core gave zero gain in both. At 15 Hz four physical steps elapsed before the first resumed presentation, which showed 66.7 ms on the effect clock. Restarting Belfry and entering Foundry released the old view hooks. Neither left stale brightness behind.

The fixed 30 Hz low-tier controls `plumePlain1` and `plumePlain2` repeated the [detail-off check](day_wake.md#independent-controls). All 228 checks passed. The two event orders kept the ordinary bearing, centre and button visible without a split stroke, new arm response or pulse lamp. The image comparison also rejected deliberate mismatches of display cadence, quality and exposure.

Two more high 60 Hz launches under `ventForgeRepeat` passed 464 checks. All 80 live and fog RGB crops matched the first revised pair exactly. Compared to the original, three early live crops still had small differences at 17 or 33 ms. The largest mean absolute difference at a pixel was 5.67 levels, below the ten-level threshold. The early fog crops matched. The difference is reproducible against this original capture. Its cause remains unresolved. Neither the opening formula nor the light intensity was retimed.
