# Foundry pressure hatch

The last door now has seven pressed steel courses with clipped corners,
a pair of copper guides, two clasps, a folded diamond surrounded by
six raised wings and a machined bronze rim. Fourteen warning bars rest in
a steel shoe at the bottom of the moving panel. The central indicator
sits in its own rim. Its tint and the width of the glass change in this
casting only. The shared material still changes the warm arcs to cyan
as coolant reaches the chamber.

[The generator](../../tools/field/hall_foundry.py) uses the lathe profile
from the valve wheels and bakes the visibility at each seam. The scoured
lower plates return more light than the upper ones. Under the bevels the
baked contact term remains. No light, shader, controller, collision,
navigation, quality setting, camera, voice or entry sequence changed.
The moving mesh stays on the original Latch node of
[PressureHall](../../game/greyline/hall/PressureHall.tscn).

| Measurement | Previous | Current |
| --- | ---: | ---: |
| Vertices after merging identical corners | 2,154 | 6,424 |
| Triangles | 1,336 | 4,712 |
| Triangles on inclined edges, 0.08 < abs(normal.z) < 0.98 | 168 | 2,096 |
| Front area of both lock arcs together, m² | 0.15068 | 0.10566 |
| Front area of centre glass, m² | 0.009072 | 0.005546 |
| Native mesh bytes | 29,527 | 98,927 |
| Surfaces | 1 | 1 |

The extent remains 2.384 × 3.185 m with depth between 0.1425 and 0.399 m
from the local origin. The [mesh test](day_latch_mesh.py) checks winding,
rounded triangles, material codes and directed edges. All 168 open edges
are the six hidden bottom edges of each of 28 bolt heads embedded in
their seats. The folded crest has no open edges. Rebuilding the previous
intermediate matched it byte for byte. The two packed copies differed
in container bytes, so the comparison instead loaded and compared all
decoded surface arrays. They matched exactly. The same check matched
the final preview to the installed resource.

## Reproduction

The committed mesh is ready to load. To deliberately rebake this single
part, follow [the hall setup](../induction/field_hall.md#rebuilding-the-meshes)
with Python 3.13, NumPy and embreex. On the test Mac the local embreex
installation was in `tmp/answer/hall/tools`. Use the project Godot binary
after preparing native WebRTC. Run the commands from the checkout root.

```bash
.venv/bin/python -IB tests/seven/day_latch_mesh.py
PYTHONPATH=tmp/answer/hall/tools .venv/bin/python -B tools/field/hall_foundry.py --rays 12 Latch
"$GODOT_BIN" --headless --path . --script res://tools/field/hall_pack.gd -- Latch
```

Require `HALL_BAKE_RESULT surfaces=1 triangles=4712 failures=0` and a
clean log. For verification use the isolated Bash `study_field` function
in [the gauge check](day_valves.md#reproduction). Set `work` as shown
below. The comparison requires only the old mesh in the ignored scratch
tree. Use a fresh name for each output. Keep a single renderer active.

```bash
set -eu
work="$PWD/tmp/seven/day24"
mkdir -p "$work/keystone"
file="$work/keystone/Before.res"
if test -e "$file"
then
    git show 44a958f9:game/greyline/hall/Latch.res | cmp - "$file"
else
    git show 44a958f9:game/greyline/hall/Latch.res >"$file"
fi
for tier in low medium
do
    study_field "door-$tier" day_latch "$tier" DAY_LATCH --fixed-fps 60 chapter=2 images
    .venv/bin/python -B tests/seven/day_latch.py "$work/door-$tier"
done
for tier in low medium high
do
    study_field "door-cost-$tier" day_latch "$tier" DAY_LATCH --max-fps 0 chapter=2
    .venv/bin/python -B tests/seven/day_latch.py "$work/door-cost-$tier"
done
```

## Captures

[The observer](day_latch.gd) enters the second chapter, skips the
opening and holds the real body camera at six poses. HUD, grading, glow
and camera feedback are disabled for these comparisons. Capture each
pose with the old mesh, black and material masks, then the new mesh, its
masks and a repeated frame. Image pairs keep shader time still. The last
view is taken at the moment the mechanism switches from cooling to
opening. The fixture advances the actual valves and door, checks the
panel transform at eight points and records three more views through
to the open exit. The route checks use normal progression.

[The reader](day_latch.py) measures RGB changes in the union of the
two masks. The steel sample includes other non-emissive metal in the
base treatment. The brass comparison includes the small ceramic rim.
Luma uses Rec. 709 weights on displayed 8-bit values. White pixels here
have all three channels at least 247. The lower plate strip in the
close view covers rows 234–311 inclusive, with all unmasked pixels
excluded. It includes both faces and the contact seams between plates.

### Visual results

The first cut (`keystoneTry`) brought out the circular shoulder but left
154 nearly white pixels on the close indicator at Medium. The second
(`keystoneLock2`) gave the lamp a seat and a cooler tint. The third
(`keystoneLock3`) closed some of the gap between steel sheets and
lightened the lower courses. The final cut added a backing shoe and
bevels beneath the hazard stripe. It also added a sixth view aimed at
the bottom of the hatch.

The installed captures `keystoneFinalLow` and `keystoneFinalMed` matched
all 90 preview PNGs from `keystoneLock4Low` and `keystoneLock4` byte
for byte. Each process passed 145 engine checks. The figures below use
the installed 844 × 390 viewport on a desktop Apple M2 and Godot 4.7.2
Compatibility. Low renders the world at 75% and Medium at 100%. The
ambient, player pose, image grading and renderer stay fixed within
each comparison.

| Tier and pose | Changed by more than 6 in a channel | Steel median | Indicator median | Lit arc pixels |
| --- | ---: | --- | --- | --- |
| Low front | 74.6% | 60.7 → 63.9 | 252.3 → 220.0 | 608 → 420 |
| Low west | 70.5% | 63.9 → 63.7 | 251.8 → 218.1 | 2,380 → 1,632 |
| Low close | 73.9% | 58.3 → 61.5 | 252.4 → 222.1 | 5,028 → 3,470 |
| Low east | 71.6% | 64.2 → 63.9 | 250.7 → 220.3 | 1,077 → 745 |
| Low shoe | 77.4% | 39.2 → 50.8 | 251.6 → 217.9 | 2,296 → 1,577 |
| Low cooled | 73.7% | 74.7 → 78.7 | 247.3 → 223.1 | 608 → 420 |
| Medium front | 73.7% | 61.5 → 65.4 | 252.6 → 221.8 | 526 → 347 |
| Medium west | 70.1% | 64.9 → 65.0 | 251.6 → 220.9 | 2,237 → 1,474 |
| Medium close | 73.2% | 60.1 → 63.0 | 252.7 → 222.7 | 4,840 → 3,258 |
| Medium east | 72.5% | 66.5 → 65.2 | 251.9 → 221.7 | 987 → 644 |
| Medium shoe | 76.5% | 41.4 → 52.7 | 252.0 → 221.7 | 2,149 → 1,430 |
| Medium cooled | 73.2% | 75.6 → 80.4 | 247.5 → 224.6 | 526 → 347 |

In the lower strip the median rose from 34.05 to 50.34 on Low and from
36.94 to 52.98 on Medium. The 10th percentile decreased from 25.86 to
22.33 and from 30.05 to 26.16 respectively. The broad faces are lighter
and the recessed areas remain dark. The oblique views show smaller
changes in their overall steel medians. The lens lost all 144 and 154
nearly white pixels in the two close-ups. The maximum change outside the
door was one step on Low and zero on Medium. Every repeat matched.

Each installed set passed 51 independent checks. Six negative controls
replaced the new door with the old one, changed the repeat, froze a
travel frame, substituted the cold signal for the hot signal, restored
the white lamp and shifted a camera. Each one failed its intended
assertion. The full set of 12 comparisons is available in the local
standalone viewer `tmp/seven/day24/Grey-Line-Hatch.html`. Chrome passed
switch, drag, zoom, keyboard, aspect and width checks at 1160 × 740,
844 × 390, 390 × 844 and 700 × 350.

## Timing and entry

For each uncapped run, hold the same pose in the loaded room. On each
of six poses, render the previous, current, current and previous meshes.
Discard 18 draws per block and sample 120 without reading images.
Each row summarizes twelve block P95s per version in milliseconds.
The three runs sampled 8,640 wall intervals, passing 172 engine and 18
independent checks each. Draws are listed in the order front, west,
close, east, shoe and cooled. The five angles and cooled view all
submitted an additional 3,376 primitives with unchanged draw counts.

| Folder | Calls by view | Median block P95 before → after | Highest P95 before → after |
| --- | --- | --- | --- |
| keystoneCostLow | 96 / 64 / 68 / 50 / 42 / 86 | 5.842 → 5.778 | 6.344 → 6.186 |
| keystoneCostMed | 105 / 71 / 75 / 57 / 41 / 94 | 6.776 → 6.914 | 7.303 → 7.482 |
| keystoneCostHigh | 105 / 71 / 75 / 57 / 42 / 94 | 6.963 → 6.994 | 7.438 → 7.541 |

The Medium and High median increases were 0.139 and 0.031 ms. The Low
median decreased by 0.064 ms. This trade retains a clear lower edge,
a smaller luminous area and readable seams. It does not establish a
phone cost. No GPU timing was available from this renderer.

[The hall integration](../induction/field_hall_check.gd) returned 190
checks including the real door, lift, exit and two valve signals. Its
27 placements use 24 distinct meshes and total 141,107 triangles
against the existing 150,000 ceiling. The [Belfry comparison](day_stands.md)
also passed 72 engine and 17 image checks with the shared camera
fixture defaulting to the first chapter. For the hall run use the
[existing instructions](../induction/field_hall.md#rendered-comparison)
with the English language flag and 844 × 390 viewport.

## Live campaign

Use [the campaign commands](day_stands.md#two-chapter-checks) at 844 × 390.
Each `keystone` process repeated its `meridian` reference options byte for
byte. All common hashes were equal. The new hash list also records the
hatch, room, shader and Foundry scene. Comparing `098b817a` to `391c45a7`
shows that only the hatch changed in game resources. Low took the upper
valve first at a 30 Hz cap. Medium took the lower one first at 60 Hz.
Each process completed both chapters and returned to the menu with
unchanged profile snapshots. Each gained 168 checks, recorded the expected
eight English voice starts on its branch, skipped 17 scenes and finished
without a death. The controller uses simulated input and a scripted pilot.
The Dummy driver records playback state only.

Each cell gives the median, P95, P99 and longest wall interval in
milliseconds for the indicated state. Play includes the first frame
upon return from the film. The hatch group is a subset of Foundry.

| Folder under tmp/answer/budget | Belfry | Foundry | Hatch moving |
| --- | --- | --- | --- |
| meridianLow | 33.32 / 36.20 / 40.02 / 79.85 | 33.35 / 36.02 / 39.33 / 75.47 | 33.34 / 35.90 / 40.15 / 40.15 |
| keystoneLow | 33.38 / 36.30 / 39.48 / 79.19 | 33.37 / 36.36 / 38.99 / 70.83 | 33.21 / 36.58 / 38.18 / 38.18 |
| meridianMed2 | 16.65 / 18.53 / 19.90 / 59.41 | 16.65 / 20.81 / 22.58 / 51.12 | 16.71 / 18.00 / 18.71 / 19.04 |
| keystoneMed | 16.64 / 18.51 / 19.75 / 57.24 | 16.66 / 19.78 / 20.86 / 57.42 | 17.37 / 20.34 / 20.87 / 20.94 |

Both Low processes drew 2,009 and 1,206 playable frames including 61
draws of door travel and peaked at 31 and 21 candidate lamps. The two
Medium processes drew 4,122 and 2,235 including 121 moving door frames
and peaked at 31 and 22 lamps. Low had 44 and 31 kills. Medium had 44 and
29. The Medium hatch P95 rose by 2.34 ms, larger than the isolated 0.139 ms
difference. First return gaps and the Low hesitation around z = 45.49
and 44.99 in the first chapter persist.

| Process | Longest covered draw, Belfry / Foundry ms | Longest film draw, Belfry / Foundry ms |
| --- | --- | --- |
| keystoneLow | 1,756.08 / 388.21 | 113.72 / 83.35 |
| keystoneMed | 1,850.08 / 397.33 | 92.44 / 48.25 |

A second Medium pair with interval tracing enabled passed 170 route
checks and seven trace checks per run. With matching launch options,
moving door P95 went from 21.17 to 18.34 ms, reversing the first result.
Foundry play P95 went from 20.63 to 20.94 ms. Every interior interval
at or above its run's Foundry P95 was followed by one under 16 ms
(114 of 114 before and 112 of 112 after). These capped desktop runs
do not establish a consistent door slowdown or a handset frame budget.
