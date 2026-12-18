# The driver's reply

Seven raises a hand to the radio while the driver reports a flooded platform.
In the former close-up the raised hand was visible, but Seven stood directly
in front of the driver. The camera already cuts in at 54% of the line. Use
the same cut to place Seven in the left window, leaving the speaking driver
and the rain-swept glass in the right window. The approach, lens, animation,
jaw curve, subtitle and playback time stay the same. At narrower aspect
ratios move Seven in slightly so the hand remains inside the frame.

## Reproduction

Use the prepared project and the Bash function `run_shot` in
[the lighting check](day_exposure.md#repeat-the-checks). Use a new
`base` folder each time. Compare only runs at the same settings.

```bash
for tier in low medium; do
    run_shot "cab$tier" tests/seven/day_cab.gd SEVEN_GRADE_RESULT "$tier" --fixed-fps 60
    .venv/bin/python -B tests/seven/day_cab.py "$base/cab$tier"
done
run_shot coach tests/induction/field_driver.gd FIELD_DRIVER_RESULT "" --fixed-fps 60
.venv/bin/python -B tests/seven/day_coach.py "$base/coach"
```

For the earlier framing, use the same test on the pre-cut project at
`8ac06f4b` with the two `day_cab` scripts copied into the isolated test
copy. Pass its folder as `--baseline "$old/cab$tier"` to the reader.
For the optional lamp comparison, `day_coach.py --baseline` expects
the original 844 × 390 `field_driver.gd` output from before `9298ca14`.
The two controls deliberately measure different changes.

## What the framing check measures

[The scene test](day_cab.gd) opens the chapters, holds the first radio
call at 42, 53, 54, 62, 69, 81, 90 and 95%, then seeks back to 42% and
forward to 81%. At each stop the actor and lights settle for two process
frames before a visible and a hidden-actor draw at the same instant.
Seeking checks the lens, pose and reflected jaw. Each pass requires
223 engine checks and 40 pairs at four landscape sizes.

[The image reader](day_cab.py) centers a disk of radius 7.8% of the
frame height at the projected face. This is a conservative proxy that
also includes some glass and headset. Count pixels where any RGB channel
changes by more than ten codes with Seven hidden. The wiper belongs to
the cab and still crosses the pane. A clear disk alone could also mean
Seven disappeared. Check foreground area, horizontal centroid and cyan
glass in the same frame. The previous framing fails at the first close
shot. The tested frames have zero foreground changes inside the disk.

| Viewport | Previous Low coverage | Previous Medium coverage | New Low and Medium |
| --- | ---: | ---: | ---: |
| 844 × 390 | 86.3–95.7% | 85.1–95.2% | 0% |
| 960 × 540 | 95.2–99.0% | 95.3–99.0% | 0% |
| 800 × 600 | 97.7–99.3% | 97.4–99.5% | 0% |
| 960 × 400 | 60.9–89.0% | 60.1–88.2% | 0% |

## Wheel and skirt close-ups

The two visible leading wheels now each use a continuous profile from
tread to bearing, ten tapered spokes, a central cap and ten seated studs.
The nearer wheel uses 26 angular steps and the next uses 20. All other
wheels retain the previous geometry. The two sloping bolted covers follow
the angle of the skirt. The reflected light from the flooded deck follows
the wheel normals and fades toward the rail. The wet reflection still
shares the mesh, material logic and animation clock with the coach.

| Part | Triangles before | Triangles after |
| --- | ---: | ---: |
| Leading wheel, camera side | 364 | 1,520 |
| Second wheel, camera side | 364 | 1,304 |
| Two new skirt plates | 0 | 400 |
| Complete coach | 18,576 | 21,072 |

After the wheel pass, the driver fixture peaked at 17 draws and 74,982
visible primitives including the reflection. That coach used 246,766 bytes
and one surface. [The geometry tests](day_coach.py) verify winding, nonzero
area, paired half-edges, axle tags and a rolling radius of 0.605 m.
In the first wheel sample at 42% of rising water, 18,568 of 34,521
pixels were below 12 luma codes. The updated count is 3,977. The
median rose from 10.74 to 28.18 while the contact strip retained a
median of 12.59. The second wheel median rose from 27.29 to 38.00.
The plate's P10–P90 interval widened from 17.81–20.60 to 22.60–56.97.

## Wheel cost on this desktop

The `axle` folder under `tmp/seven/day24` contains the paired timing
trial. The trial holds the actual 48% rising-water pose at 844 × 390.
One hundred startup draws let the stage settle. Then the script switches
between original (A), geometry alone (B) and geometry with the return
(C) in the order A B C C B A C A B B A C. Each block warms for 64 draws
then records 120 consecutive intervals without image readback. This
avoids the extra preliminary draw in the earlier short pilot. Every block
checks the camera, actor and draw count. Both tiers passed 84 assertions
apiece. Each number below is the median of four block percentiles in ms.

| Tier | Condition | Draws | Primitives | P50 | P95 | P99 | Largest single interval |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Low | A | 30 | 128,701 | 3.382 | 6.238 | 6.332 | 6.496 |
| Low | B | 30 | 133,693 | 3.451 | 6.280 | 6.434 | 6.586 |
| Low | C | 30 | 133,693 | 3.477 | 6.336 | 6.607 | 7.021 |
| Medium | A | 29 | 128,739 | 2.622 | 4.637 | 6.194 | 6.657 |
| Medium | B | 29 | 133,731 | 2.706 | 4.884 | 6.572 | 6.720 |
| Medium | C | 29 | 133,731 | 2.640 | 4.565 | 6.524 | 6.785 |

These are warm draw intervals on an Apple M2 in Godot 4.7.2 Compatibility.
The 0.098 ms increase in Low P95 and the variation between blocks warrant
checking on hardware. No measurements here establish sustained handset
performance or physical touch latency.

For the actor adjustment alone, the 81% flood pose kept 27 draws on Low
and changed from 26 to 27 on Medium. The two clients drew the same peak
primitive count per tier (127,855 and 127,893). P95 moved from 4.852 to
4.874 ms on Low and 4.803 to 4.847 ms on Medium. Both used the original
wheels. We kept the extra Medium draw for the unobstructed performance.
The paired geometry checks above hold this revised framing constant.

## Windscreen, scales and driver

The reference for this pass is the wheel build at `b428e028`. The camera,
English takes, jaw curves, actors' timing and blade pivots stay fixed.
The driver now holds a radio with a bevel around its case. Four curled
fingers grip the grille and the thumb reaches the switch. A turned,
convex lens sits inside each goggle rim. Window reflections follow the
driver's head. The open mouth uses the original jaw envelope. The badge
and three layers on the cap help distinguish the cap from the visor.

Each window has a hollow, closed section with 12 rings and eight clipped
corners per ring. The pressure scales sit behind their brass seats, with
seven ink marks and a moving hand per dial. The warm backlight falls off
under the shade and at the window channels. The cool return on the driver's
shadow side uses the surface normal. The changes share the existing draw
and its reflection.

| Measure | Before | Installed |
| --- | ---: | ---: |
| Coach vertices | 38,604 | 43,192 |
| Coach triangles | 21,072 | 23,316 |
| Packed Coach.res bytes | 246,766 | 282,326 |
| Isolated driver fixture draws | 17 | 17 |
| Isolated fixture visible primitives | 74,982 | 79,470 |
| Side window sample, median | 186.4 | 127.8 |
| Goggle region, P10 / median / P90 | 15.3 / 39.5 / 105.6 | 24.8 / 63.5 / 118.4 |
| Goggle region below 16 codes | 306 | 17 |

The last three rows use the 69% radio frame in the driver fixture. The
window sample covers columns 438–478 and rows 128–202. The goggles sample
covers columns 520–578 and rows 145–166, including the rim and a little
skin. Luma uses the displayed RGB codes. The three dial annuli have 68,
46 and 43 dark pixels. Before adding the markings, those counts were 8,
4 and 5. The gauge check rejected both the old frame and the pilot with
only the new operator.

The mesh generator emits 6,196 triangles for the cab including the driver.
The reader checks the cab for collapsed faces, winding, crossed motion
tags, depth of both lenses and jaw travel. It checks the standalone
surround for a watertight shell with 576 paired half-edges and 80 inclined
triangles. A 120 Hz numerical sweep of the shader pivots at 1,741 instants
covers both extremes of the jaw. Minimum clearance is 8.51 mm from cap
and face to pane, 27.43 mm from hand and arm to pane, and 20.84 mm under
the header. The sweep checks vertex bounds against these three planes.
It does not test every possible contact between moving parts.

### Paired radio timing

See `axle/tunic/overall.gd`, `wallFinallow.YeT8mH` and
`wallFinalmedium.dEzdKj`. The capture compares the wheel build, the
revised cab and the final cab with the detailed coat, handset and
directional return. Each tier passed 96 checks. In each block the camera
stops at 54, 69, 90 and 81% of the same call. The 81% pose stays fixed
for 64 warm draws followed by 120 measured intervals. The sequence and
aggregation follow the wheel trial above. Both tiers held 27 draws.

| Tier | Model | Primitives | P50 | P95 | P99 | Longest interval, ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Low | Wheel build | 132,847 | 3.496 | 6.314 | 6.539 | 7.135 |
| Low | Revised cab | 136,559 | 3.480 | 6.278 | 6.422 | 6.963 |
| Low | Final | 137,335 | 3.226 | 6.022 | 6.462 | 7.746 |
| Medium | Wheel build | 132,885 | 2.661 | 4.842 | 6.218 | 6.665 |
| Medium | Revised cab | 136,597 | 2.689 | 4.748 | 6.148 | 6.698 |
| Medium | Final | 137,373 | 2.707 | 4.916 | 6.666 | 6.909 |

Medium median block P95 increased by 0.074 ms across the revision. Low block P95 varied from 4.808 to 7.142 ms on the
final model. This variation is too large to infer a speedup. The installed
driver fixture reproduced all 32 pilot frames byte for byte. The change
adds 35,560 bytes for the mesh and no new material pass.


## External client checks

The optional `closeups` case stages the two GDScript drivers and their
common test utility outside the client. Run it with a Python environment
that includes NumPy and Pillow, using fresh tags. The external script
resolves the actual scene, coach, signal, materials and autoloads through
the selected client. The client pack is checked for changes after the run.

```bash
.venv/bin/python -B tools/field/greyline_pack_check.py cabSource --source --lang en --cases closeups
.venv/bin/python -B tools/field/greyline_pack_check.py cabRelease --release "$RELEASE" --client both --lang en --cases closeups
```

Each client starts at 844 × 390 and uses two private profiles. The first
driver compares the Low settings for six shots. The second checks the
Medium cab shot at four aspect ratios. Inspect `engine.log`, `pixels.log`
and `frames.json` in each case folder under `tmp/answer/packQA`. A source
pass or native loading of the Web PCK does not cover browser execution.
