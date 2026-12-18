# Spanwatch • Keeping the next step in view

At 600 ms after armour loss, lowering the hands exposed more of the
right creature’s leading leg. The left silhouette kept the same area.
The centre stayed clear in both rooms. Use the [frame viewer](field-review.html)
to inspect the original images and compare the same patch at higher scale.
Offline Chromium exercised each of the ten pairs at seven viewport sizes,
including 320 × 670 and 844 × 390. The checks covered both frame buttons,
touch and keyboard crop movement, image alignment and local file links.

## Two approaching enemies

| Room and event order | Right leg with drop off → on | Left leg in both | Gap clear with drop on |
| --- | ---: | ---: | ---: |
| Belfry • loss before pulse | 273 → 600 px | 1,163 px | 98.67% |
| Belfry • loss after pulse | 301 → 608 px | 1,164 px | 98.67% |
| Foundry • loss before pulse | 143 → 479 px | 1,036 px | 99.69% |
| Foundry • loss after pulse | 159 → 503 px | 1,036 px | 99.69% |

The [observation](../../../tests/seven/day_wake.md) positions two
animated creatures at a fixed opening and drags the real touch view
out and back. Armour loss and a relay pulse share one draw. Changing
only the 60 mm hand drop preserves the walk, turn, flash, camera and
enemy poses in each comparison. These are controlled animation samples.
The two rooms use different settings. Compare within a row.

Belfry runs on Low at a fixed 30 Hz with flashes and camera reaction off.
Foundry runs on Medium at a fixed 60 Hz with both on. The Mac and Web
data produced identical comparison results in the native renderer.
The eight runs passed 1,520 checks and recorded 144 original frames.

At 600 ms the observer holds the camera still. It hides the cloud and
then the actors, one step at a time. A mean absolute RGB difference
of at least 12 on a 0–255 scale identifies actor pixels in the projected
lower 0.85 m. The gap uses a separate patch between the actors.
The clear fraction counts how much background changes by less than
10 levels when the cloud returns. Both lower silhouettes also retained
all their counted pixels under that threshold. In the moving samples
the biggest measured change in the central sight was one level.
The direction-tip patch stayed identical. The primary button retained
all sixteen sampled rim sectors.

The [comparator](../../../tests/seven/day_wake.py) checks the timing
brackets, touch turn, right leg area and gap. A second reader repeated
the pixel counts from the three PNGs at each held pose, allowing for
floating-point rounding only at the exact thresholds. Controls,
directions, contact lights and the hand returned to rest.

## Behind the Foundry pillar


From the player’s position on Low, the wall above the arm picked up a
narrow amber edge on the first draw. At the back of the pillar the
bright centre was hidden. The [rear views at 18 ms](sightlines/pillar-18.png)
and [140 ms](sightlines/pillar-140.png) show the edge spreading along
the floor. The [open side at 18 ms](sightlines/open-18.png) shows the source.

| Condition | Loss relative to pulse | 18 ms, short → raised | 35 ms, short → raised | Largest channel change at 18 ms |
| --- | --- | ---: | ---: | ---: |
| Low | Before | 127 → 439 | 132 → 405 | 25 |
| Low | After | 127 → 436 | 138 → 414 | 25 |
| Medium | Before | 128 → 433 | 133 → 404 | 29 |
| Medium | After | 124 → 421 | 138 → 400 | 25 |
| Low, flashes off | Before | 0 → 0 | 0 → 0 | 0 |
| Medium, flashes off | After | 0 → 0 | 0 → 0 | 0 |

The [six-view observer](../../../tests/seven/day_pier.md) follows a
live throw with a held camera. It changes only the upper extent of the
wall reflection between each pair. The table counts pixels in the
play view differing from the hidden effect by at least ten levels on
one or more RGB channels. The last column compares the short and raised
patch directly. For example, the Low, loss-first pair has 296 such
pixels between patches inside x 379–406 and y 229–274. The number gained
against the hidden effect is 312 because that count compares both images
with a third reference. The covered centre stayed clear of the added light.

Both early views from behind cover matched the hidden effect exactly.
From 224 ms onward every short and raised pair matched at every pixel.
Both flash-off runs matched throughout. At 1,480 ms, 34 of the 36
current views matched the hidden reference exactly. One Low front
view differed by up to 2 levels and one Low side view by 1. Neither
reached the ten-level visibility threshold. The checks found no
persistent pulse light or stuck halo setting.

The [288 paired observations](wall.tsv) include the six angles and eight
sample ages in each of six runs. These runs passed 972 engine checks,
plus the [image gates](../../../tools/field/seven_pier_pixels.py) on
648 PNGs. Low used the Mac pack and Medium used the Web pack.
The throw landed up to about 6 cm from the first sample across processes.
Read each pair on its own. The simulation used a 30 fps cap before
pausing. Image readback excludes these runs from timing comparisons.

## Turning into the west window

The [Belfry survey](../../../tests/seven/sun_route.md) turns the
inspection camera toward the stained glass, returns to the first view
and samples the floor behind the pier. All three presets returned to
within 0.1 level of the starting frame. The glass changed the lit
runner and left the shaded runner and the patch behind the pier alone.

| Tier | Centre before / facing window / on return | Lit runner, closed → open | Shaded runner, both | Behind pier, both | Step riser / tread |
| --- | --- | --- | ---: | ---: | --- |
| Low | 56.0 / 52.5 / 55.9 | 31.54 → 108.89 | 43.90 | 17.90 | 22.00 / 60.74 |
| Medium | 64.3 / 68.1 / 64.3 | 34.96 → 116.98 | 45.68 | 22.17 | 25.52 / 59.60 |
| High | 64.1 / 68.1 / 64.1 | 34.95 → 116.99 | 45.74 | 22.17 | 25.67 / 59.72 |

In the [93 matched patches](window.tsv) the switch controls the
contribution from the window. Room fixtures and the installed material
response stay in both frames. This comparison establishes where the
window reaches. For changes between builds see the [browser samples](08-web.md#paired-browser-views).

Each stationary patch uses RGB weights 0.2126, 0.7152 and 0.0722 on
8-bit output. Floor and pier patches span 9 × 9 pixels, stair samples
3 × 3 and the three material references 37 × 37. The sweep uses the
existing survey’s 0.299, 0.587 and 0.114 weights on every second row
and column in the central half of each axis. Its 41 draws use fixed
exposure and a diagnostic camera. The walk follows each bank separately.
The HUD, grading, glow and particles are hidden during this survey.
Medium and High retain the light shaft. There is no reticle in this
view. See the moving combat samples above for the reticle.

The six paired runs re-entered Belfry, checked the receivers, restored
the default window and walked across the strip under player control.
Each tier matched all five recorded eye positions across the pair.
A seventh Low run substituted neutral materials on 396 surfaces. The
ledge sample read zero at 2 cm and one at 1.34 m. The lee, entrance
and west shadow stayed at zero at both heights. All 1,302 checks passed,
with 142 PNGs and 126 route JPEGs. A separate reader reproduced each
stationary patch from the PNGs within 0.001 level. Low and High used
the Mac pack. Medium used the Web pack.

### A second turn with the touch HUD

At the actual spawn the player looks [straight ahead](sightlines/sight-start.png),
turns [toward the window](sightlines/sight-window.png) and
[returns](sightlines/sight-return.png). These three frames are from
Medium. The same two drags ran on all presets. Each stroke spans 236
horizontal and 98 vertical canvas units over one third of a simulated
second. Input reaches the normal pad in four packets per draw.
The yaw change was 66.31°. The centre of the window projected to
(408.38, 187.31), close to the reticle at (422, 195). The camera
returned to within 0.000001 radian of its original direction.

The [existing HUD reader](../../../tests/seven/sight_check.gd)
checked all four arms of the reticle and the Fire button at every
sample. An independent reader measured the brightest luma within each
arm’s bounds and took the lowest of those four peaks. On Low this value
ranged from 202.81 to 215.10 and returned to 204.72. On Medium and High
it ranged from 204.88 to 223.03 and returned to 208.01. All sixteen
button rim sectors passed on all 121 frames. The three runs passed
381 checks. Low used fixed 30 Hz, Medium and High 60 Hz.

This test holds mission progression and protects the player. It measures
the HUD against changing backgrounds. It does not establish recognition
of an attacking enemy while turning on a phone. The external observer
is `recover_sight.gd` and the pixel check is `turn_read.py`. The
local tag `turnMill` names the Medium preset in Belfry.

## Seven’s glove in motion

The [moving hand check](../../../tests/seven/day_glove.md) used a fresh
process for each material. The held lamp stayed in the hand during a
left-stick walk and a cancelled release. The driver stopped the encounter
and protected the player. Guidance anchors remained valid. The objective
marker stayed outside the lamp on all 98 eligible Belfry draws and all
89 in Foundry for each variant. Both the hand and the preview retired on
cancellation without releasing a lamp.

The [106 sampled poses](hand.tsv) use the original character paint,
the installed material and both variants with the hand’s window closed.
A fifth recording isolates the visible finger pixels in green. The reader
excludes the outer pixel before measuring display luma. These ten runs
passed 1,314 checks and recorded 530 frames. The initial pose and every
sampled tick, hand position, socket and elapsed time matched within each
walk. Both walks used fixed 30 Hz. Belfry used the Mac pack on Low with
flashes off. Foundry used the Web pack on Medium with normal flashes.

| Chapter | Window response on original paint | On installed material | Strongest frame | Pixels responding / sampled | P95 of added luma |
| --- | ---: | ---: | --- | ---: | ---: |
| Belfry | 0 of 51 | 16 of 51 | 66 | 451 / 2,284 | 6.43 |
| Foundry | 0 of 55 | 49 of 55 | 122 | 758 / 2,314 | 9.51 |

An active frame needs at least 25 pixels gaining 1.95 levels from the
window. The strongest frame maximizes the 95th percentile of the gain.
The opening added no pixels above threshold at either entry or at the
far edge of the Belfry walk. The Foundry roof still lit the glove at
the last sample. The brightest parts of the lamp itself are outside
this mask.

## Separating paint from room light

The general character paint and the earlier room shader give different
answers. Compared with the character paint, median P10 increased from
30.72 to 31.60 on the Belfry glove. In Foundry it fell from 34.53 to
31.74. That comparison changes material, roughness and reflection together.
The original paint had no sustained response to the aperture.

To isolate the room change, the diagnostic put the earlier light
calculation from `5f952aa8` on the fingers in the issued scenes.
It used the same liner, vertex paint, lamp, camera, world material,
HUD and input track. A second pass supplied the issued calculation
through the same diagnostic. Each ran with the aperture open and
closed on the hand. The eight retained runs passed 1,488 checks,
including the assigned material and window flag at all 424 captures.

Each row uses the median of the per-frame 10th and 90th percentiles
of finger luma. The last column takes the largest per-frame P95 of
the aperture contribution, computed by subtracting the matched closed
sample at each pixel. The arrows run from the earlier room calculation
to the shipped one.

| Area and inset | P10 | P90 | P10 with aperture closed | Peak P95 from window |
| --- | --- | --- | --- | --- |
| Belfry • 1 px | 25.52 → 31.60 | 105.48 → 107.38 | 25.48 → 31.53 | 6.65 → 6.43 |
| Belfry • 4 px | 29.81 → 35.51 | 81.21 → 83.68 | 29.80 → 35.25 | 6.08 → 5.49 |
| Foundry • 1 px | 28.01 → 31.74 | 93.31 → 94.95 | 27.52 → 31.22 | 10.65 → 9.51 |
| Foundry • 4 px | 31.43 → 34.93 | 73.23 → 73.96 | 30.95 → 34.29 | 11.93 → 10.86 |

The dark end rose at all 106 poses in both masks. On the primary mask,
the 90th percentile also rose in 105 poses. The direct contribution
fell at its peak while the combined material got brighter. These
measurements isolate the indirect return from the aperture. They
cannot tell us how an individual OLED panel reproduces those levels.

The [per-pose results](return.tsv) keep the original one-pixel inset.
A second measurement excludes four pixels around the perimeter. This
checks sensitivity to the edge next to the lit lamp. On the first pass
through the diagnostic, a strict pixel equality check found 12 differences
among 129,313 open Foundry samples. They clustered near x 304–310 and
y 256–263. The first diagnostic also switched the aperture after
assigning its material. That reset the closed variant to the scene’s
material. We excluded the eight initial runs from the comparison.

The revised observer sets the aperture first and checks the assigned
material on every sample. Comparing the new same-shader controls with
the unmodified game, 27 of 490,776 primary mask pixels differed by up
to 9 channel levels. With the larger inset, two of 244,256 differed
by up to 2. The open controls reproduced both reported deciles at
every pose to three decimal places. The original pixel differences
remain in the table. The images are [Belfry earlier](sightlines/bell-before.png),
[Belfry current](sightlines/bell-room.png), [Foundry earlier](sightlines/mill-before.png)
and [Foundry current](sightlines/mill-room.png).

## Rechecking the captures

All game tests here used the [delivered files](delivery.sha256),
Godot 4.7.2 Compatibility on Apple M2, English, seed 54, separate private
homes and Dummy audio. Web data ran under the same Mac engine.
For actual browser behaviour use the [browser tests](08-web.md).
The synthetic touches and image readbacks do not establish mobile
recognition, speaker playback, performance or heat limits.

The local evidence directory is
`tmp/seven/day24/axle/inputs.7xxdpelx/inspect13`. Each game run has
a log, result, script hashes, launch arguments and original frames.
The window survey redirects test resources and the private output
directory. The turn observer extends the existing HUD reader. The isolated glove study also assigns
a test material. The installed client files stay unchanged.

| Question | Reader or runner | Data |
| --- | --- | --- |
| Is the step visible? | `sightlines.sh`, `validate.py` | [Belfry without drop](sightlines/bell-stock.png), [with drop](sightlines/bell-live.png), [Foundry without](sightlines/mill-stock.png), [with](sightlines/mill-live.png) |
| Does the pillar block the centre? | `groups.sh`, `wall_reader.py` | [Short patch](sightlines/wash-off.png), [raised patch](sightlines/wash-on.png), [all ages](wall.tsv) |
| Does the hand follow the room? | `hand_reader.py`, `probe_bound.py`, `read_bound.py` | [Finger mask results](hand.tsv), [room comparison](return.tsv) |
| Is the floor brighter everywhere? | `sun_driver.py`, `read_sun.py` | [Window closed](sightlines/runner-closed.png), [open](sightlines/runner-open.png), [all patches](window.tsv) |
