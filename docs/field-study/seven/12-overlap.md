# Spanwatch • A moving swing during a pulse and armour break

A missed swing still shows the incoming damage and relay pulse.
It produces no outgoing hit, no surface light and no extra resistance
at the wrist. A hit on plate keeps the bright core visible longer
than a soft hit. Compare the hand and the area below the reticle
33.3 ms after the events coincide.

| View | Plate | Soft target | Miss |
| --- | --- | --- | --- |
| Belfry • Low | [![Plate in Belfry](sweeps/belfry-plate.png)](sweeps/belfry-plate.png) | [![Soft hit in Belfry](sweeps/belfry-soft.png)](sweeps/belfry-soft.png) | [![Miss in Belfry](sweeps/belfry-miss.png)](sweeps/belfry-miss.png) |
| Foundry • Medium | [![Plate in Foundry](sweeps/foundry-plate.png)](sweeps/foundry-plate.png) | [![Soft hit in Foundry](sweeps/foundry-soft.png)](sweeps/foundry-soft.png) | [![Miss in Foundry](sweeps/foundry-miss.png)](sweeps/foundry-miss.png) |

The six unedited Mac frames show the same input within each row.
The [test driver](../../../tests/seven/day_crush.gd) sets up the targets
and incoming events. It walks, presses Melee and drags to turn. The
game resolves the swing. The plated target survives and the soft target
dies, so these views include different enemies and outcomes. See the
[isolated swings](09-installed.md#contact-and-recovery-inside-both-packs)
for the separate test with camera reaction and flashes off.

## Results at the pictured instant

| Measurement | Belfry | Foundry |
| --- | ---: | ---: |
| Fixed steps per second | 30 | 60 |
| Armour loss relative to pulse on the same draw | Before | After |
| Paired draw / capture index, from zero | 4 / 5 | 9 / 11 |
| Plate to miss, wrist distance in mm | 16.97 | 16.74 |
| Soft to miss, wrist distance in mm | 10.89 | 9.60 |
| Plate to soft, wrist distance in mm | 8.49 | 8.16 |
| Bright pixels, plate / soft / miss | 976 / 96 / 97 | 1,139 / 282 / 291 |

The [reader](../../../tests/seven/day_crush.py) counts pixels with all
RGB channels at least 236, 221 and 185 respectively, in the lower
opening at x 284–511 and y 199–304. The counts include the environment
and incoming effects. A single bright frame cannot establish a hit.

The camera response matched the miss in each trio with a peak of 0.6°.
Each hit registered one contact and one light receiver. The configured
35 ms of resistance was sampled on two draws at 30 Hz and three at
60 Hz. The plate effect paused for one draw. The floor response lasted
three draws in Belfry and six in Foundry. At 100 ms the wrists for plate
and soft were 2.92 and 3.05 mm apart respectively.

## What was verified

The [three-way test](../../../tests/seven/day_crush.md) ran on each
[delivered client pack](delivery.sha256) in the Mac Compatibility
renderer, at 844 × 390 with seed 54, English, Dummy audio and separate
temporary profiles. All 2,588 checks across 12 runs passed. Both sets
of contact counts, poses at the reported instants, camera peaks and
six-frame bright pixel counts agreed. This sample covers one event
order per chapter. It does not measure a phone, browser or real-time
[frame pacing](10-sustained.md).

Only 4 of 129 PNG pairs were byte-identical. The largest mean absolute
RGB difference across a full frame was 1.004 or less on the 0–255
scale. The central 50 × 50 patch reached 15.261 in Foundry on the
soft hit at draw 12, where spray crossed the reticle differently.
The local logs, all 258 frames and per-frame measurements are under
`tmp/seven/day24/axle/inputs.7xxdpelx/inspect12`. Use `cuts.py` for
the run settings and `compare_cuts.py` and `cut_pixels.py` to check
the original files.
