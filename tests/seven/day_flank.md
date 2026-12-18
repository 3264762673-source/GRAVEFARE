# Incoming directions while the right thumb is turning

The two [field chapters](../../docs/field-study/seven/24h.md) use an arc for an incoming hit and a split cyan stroke on the side that emptied the armour. The layout already reserves room for the resting stick and action buttons. A free-look gesture can cross the ring during a hit. In the original Foundry run the second arc was present in every draw through 200 ms, but the turning thumb hid all of its coloured pixels at 133, 167 and 200 ms.

## Setup

[The check](day_flank.gd) uses the [moving pair](day_wake.md) at the front face of the same pillar in each room. Each launch has both event orders, then two pillar controls. `first` breaks the armour before the pulse. `last` reverses that order. The primary hit is rear-left in `L` and rear-right in `R`. It removes 100 armour and four health. A second hit from the other side costs 19 health. The two incoming horizontal directions are about 137° apart and stay in world space. The test uses the player's damage method and the relay's pulse. It holds the mission and drives the two actors from the displayed effect time.

The left contact rests on the stick. The right contact starts 200 canvas units right of centre and 85 below, clear of the action buttons. An 80-unit horizontal stroke towards the first source reverses with the side. The right thumb rises after the first draw at or beyond 230 ms. The wider gesture starts at (270, 86) and travels 95 units. Canvas units are relative to a 720-unit short edge. The 844 × 390 desktop window reported a 1558 × 720 canvas.

Each run with the layer visible has an independent `clean` control. Only the damage direction layer is hidden. The [comparison](day_flank.py) rejects unmatched camera and hand trajectories, timing, relative bearings, losses, light weight, recoil, graphics and buttons. It rejects broken result markers and engine diagnostics. At the pixel centres it measures the mean absolute RGB difference between the two views. Keep pixels differing by at least 16 levels out of 255. Assign them to separate sectors within 49.5° of the two known headings. Estimate each full stroke's axis from the centroid of the changed pixels. A separate count uses coloured pixels only, with the same thresholds in every pass. For warm ink, red exceeds blue by over 30 and red is above 130. For cool ink, green exceeds red by over 30 and blue is above 128.

Subtract both 82-unit thumb discs using the existing diagnostic radius and the actual touch positions until lift. This yields an estimate of coloured pixels outside the hands. The code also checks the 18%-diameter sight, circular action faces and the empty tail after retirement. Neither a pixel count nor the disc model establishes what a player could recognise on a physical phone.

## Reproduction

Follow the [isolated desktop procedure](day_wake.md#repeat). Use `res://tests/seven/day_flank.gd` in the launch function. Keep English, seed 54, the given tier and one visible client at a time. The inherited marker is `DAY_WAKE_RESULT`. Launch once with `clean` and once without it for the original HUD in revision `424f14ed`. Use a fresh folder for the revision under test and repeat the visible pass. The test records the nominal position in each trace so the comparison can independently detect what was painted. For a fresh comparison with two visible versions use the same blank pass.

```bash
.venv/bin/python tests/seven/day_flank.py tmp/seven/day24/flankB0 tmp/seven/day24/flankBverify --candidate tmp/seven/day24/flankBfit
```

The real-clock check uses `timed` and `--max-fps`. This skips image readbacks and the two held pillar controls. Keep it separate from the image analysis.

## Choosing a treatment

The first two trials used only a smaller radius. The last trial also opened both ends of the same arc where the thumb reached the sight. None changed the heading, damage state, touch area or playback speed. The table reports right-side health pixels outside the hands during the left turn, loss first, in Foundry low at 30 Hz. The folders under `tmp/seven/day24` are named after the runs.

| Run | Treatment | 100 ms | 133 ms | 167 ms | 200 ms |
| --- | --- | ---: | ---: | ---: | ---: |
| flankB | Original | 25 | 0 | 0 | 0 |
| flankBt1 | Keep room for the complete inward motion | 220 | 89 | 0 | 0 |
| flankBt2 | Account for motion already played | 249 | 185 | 58 | 24 |
| flankBt3 | Protect the sight and expose both ends | 249 | 258 | 168 | 167 |

The same three trials at low 15 Hz in Belfry gave zero, 54 and 143 visible coloured pixels at 200 ms. The original also had zero. At the beginning of the mirrored right turn the third trial put 66 cool pixels of the split outside the thumb in each room. The original had 51 in Foundry and 54 in Belfry.

## Geometry

[FieldBearing](../../game/induction/field_bearing.gd) starts with the existing button and stick clearance, the current inward motion and the current world-relative heading. For each real contact, project the hand onto and across that ray. Allow 40 canvas units to either side for the tips of the split and 28 in front for the double point. Where the thumb overlaps this strip, its intersection with the ray gives the nearest available radius. Only pull inward if the new tip is farther from the hand. Allow 12 units between the protected sight and the arc centre for the inner stroke. Keep the limit for the rest of the same cue, so releasing the finger cannot launch the indicator outwards. A new receipt starts fresh.

In the tightest cases the tip can still be under the hand. Widen the outer ends progressively over the last 30 units of overlap. The half-length rises from 35 to at most 58 units. The original outline, red line, cyan split, duration and number of draw calls stay the same. No full-screen effects or new controls are involved. The [geometry test](day_disc.gd) covers 35,640 combinations of aspect, angle, radius and projection. The 1,081 checks passed. Of those combinations, 5,280 moved and 3,384 widened. These are deliberately sampled geometries and give no estimate of real player behaviour.

## Installed comparison

The original traces are in `tmp/seven/day24/flank` followed by the letter in the table. Add `0` for the hidden layer or `fit` for the revised layer in `f801abc3`. The first six original pairs used the local observer `flank_probe.gd`. The committed observer added explicit direction, lifetime, impulse and loss checks to the same frame data. B uses the direct replay `flankBverify`, which reproduced the original B trace. The initial `flankBcheck` ended during its third turn with no result marker. Its output is excluded. An unrelated texture import setting changed while the editor was open. It was not edited for this work.

Each sample in the table is one active right-side cue on one presented draw, through 200 ms. A low count means fewer than three coloured pixels remain outside the two thumb discs. A single source on the left has no right-side sample. The last column is the minimum number of visible coloured pixels in the revised right-side samples. This includes the two event orders. Use `gap=-1` for one hit, `gap=0.05` or `gap=0.1` for the delayed second hit, `quiet` for zero flash and camera response, and `span=270 line=86 sweep=95` for the wider swipe.

| Run | Chapter, quality, fixed rate | Gesture or loss | Right-side samples | Low count before | Low count after | Revised minimum |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| A | Foundry low 30 | Wider swipe | 24 | 0 | 0 | 124 |
| B | Foundry low 30 | Simultaneous | 24 | 6 | 0 | 139 |
| C | Belfry low 15 | Simultaneous | 12 | 2 | 0 | 143 |
| D | Belfry medium 60 | Simultaneous | 48 | 14 | 0 | 108 |
| E | Foundry low 30 | Quiet | 24 | 6 | 0 | 139 |
| F | Foundry high 60 | Second hit after 50 ms | 42 | 14 | 0 | 141 |
| G | Belfry low 30 | One hit | 12 | 0 | 0 | 172 |
| H | Foundry low 30 | Second hit after 100 ms | 18 | 6 | 0 | 140 |
| I | Foundry low 30 | One hit | 12 | 0 | 0 | 135 |

All 27 launches passed, with 14,318 checks across 416 matched draw times and 1,248 images. Of 216 right-side samples, 48 fell below the three-pixel threshold in the original and none in the revision. At 167 ms in B, the revision still had only 168 of the second cue's 346 coloured pixels outside the hand. The central point can remain occluded even when both ends of the arc are visible. On the mirrored first draw in B, the visible right split increased from 51 to 66 cool pixels. The ordinary health cue had no copied split.

The closest changed pixel centre was 67.84 canvas units from the sight centre. The protected radius was 64.8. No pixel over threshold entered a circular action button or the sight, and no arc signal remained after retirement. The largest angle between the full changed-pixel centroid and the intended heading through 170 ms increased from 1.40° to 2.55°. This estimate includes the heavier rear point and split outline, as well as variation in the scene under the stroke. The direction used to draw the marker remained the same on every matched frame.

The normal stroke moved the player view 21.83° and the wider stroke 26.10°. The primary hit, pulse and simultaneous or 50 ms second hit shared one camera response with a measured peak of 0.60°. H allowed a second response after 100 ms. With the camera and flash at zero the view still turned the same amount, with zero extra displacement. The actual losses were 100 armour and 23 health with both sources, or 100 armour and four health with only one. Releasing the right thumb left the final heading unchanged.

## Real clock and interruption checks

Four uncaptured replays, `flankBtime`, `flankDtime`, `flankEtime` and `flankFtime`, used the same scenarios with frame caps instead of a fixed time step. They passed 3,216 checks across 1,090 draws, counting only the four active turns per launch. Each of the 16 gestures turned 21.83° with no measured rebound after release. The quiet run had no additional camera offset. The other three had a peak of 0.60° each. The checks establish input and cue behaviour in these runs. They do not measure steady frame rate.

The [sight regressions](sight.md#reproduction) in `flankBellSight` and `flankMillSight` passed 280 checks each with 14 shots during each held turn. They include both cutout orientations, flash on and off, pause during a finisher, death, re-entry, sight arms, fire rim and the two loss readouts. The [direction regression](../induction/field_bearing.gd) in `flankCompass` passed 46 checks including 640 × 360, 844 × 390 and 1024 × 768. The [gesture regression](../induction/field_phone.gd) in `flankGesture` passed 36 checks on batching, small corrections, cancellation and the handoff between fingers.

### Narrow turn after entry

An additional pair, `flankSmall` and `flankSmall0`, repeated B after switching the window to 640 × 360. The local observer `tmp/seven/day24/flank_resize.gd` inherits the same driver, changes the window after entry, sets the safe inset override to (68, 0, 0, 24), refreshes the layout and checks a 1280 × 720 canvas. Run it at fixed 30 Hz in Foundry with and without `clean`. The pair passed 1,296 checks. All 24 right-side samples retained at least 116 coloured pixels outside the hands and the closest changed pixel was at 67.96 units.

This run also exposed a collision on the opposite side. In `first_R_002.png` and `last_R_002.png`, the 28 m route tag covers part of the left health indicator at 100 ms. The visible stroke centroid was 6.82° away from the heading. Only 88 coloured pixels remained, all outside the thumb disc. The tag still overlapped the stroke at 167 ms. The test checks the sight and buttons, so a passing result alone does not catch this collision. The [route comparison](day_way.md) isolates the two layers and repeats these turns after adjusting the ticket placement.

All results here are from desktop Godot 4.7.2 Compatibility on Apple M2 with Dummy audio and synthetic touch packets. No physical handset, display cutout, speaker, vibration motor or hosted client was measured.
