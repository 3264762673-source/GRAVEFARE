# Belfry machinery

The field test compares the previous mechanisms at `033cd41b` to the rebuilt
ones. It uses the same player, room, lighting, hand pose, camera and mechanism
state for both sides of each pair. It mutes camera shake, hides the canvas and
disables glow and grading. The route and interactions have separate
[behaviour checks](../induction/field_yard.md).

## What changed

Eleven meshes now have rolled rims, stepped collars, corner facets or rounded
links. The coating weight travels in vertex alpha. A bare bevel catches more
of the reflected arch and wet floor as it turns. The edge highlight breaks
up with the existing wear map. The fuse lens falls off toward its two end
caps while retaining the live blink. No added textures or point lights.

The 13 unique meshes grew from 7,638 to 27,840 triangles. The 25 solid
instances, including paper and excluding three puddles, went from 15,484 to
52,288 triangles. Each has one indexed surface. The crate retains its pallet
and 14 breakaway groups. The seven blades clear the wall pipes throughout
rotation. In rotor space their minimum depth increased from 123.5 to 227 mm.
The forward edge of the pipes is at 148 mm. The fixture checks the wall and
both meshes directly before taking a picture or timing a frame.

## Reproduction

Follow the root README through import. Materialize just the control
resources in the ignored test directory. Use a fresh output directory for
each run. The profile below assumes macOS.

```sh
d="$PWD/tmp/seven/day24"
mkdir -p "$d/yardOriginal/mesh"
for r in game/induction/yard/*.res game/induction/yard/yard.gdshader
do
    git show "033cd41b:$r" > "$d/yardOriginal/mesh/${r##*/}" || exit 1
done

field_study() (
    set -e
    export CHECK_OUT="$d/$1"
    mkdir "$CHECK_OUT"
    export HOME="$CHECK_OUT/home"
    profile="$HOME/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
    mkdir -p "$profile"
    tier="$2"
    script="$3"
    shift 3
    printf '[meta]\nversion=1\n\n[graphics]\nquality="%s"\n' "$tier" > "$profile/brainrot_settings.cfg"
    "$GODOT_BIN" --path . --windowed --resolution 844x390 --disable-vsync \
        --audio-driver Dummy --quit-after 9800 --script "res://tests/seven/$script.gd" \
        "$@" -- --language=en --v2-seed=54 width=844 height=390 chapter=1 tier="$tier"
)
field_study yardTimeLow low day_yard --max-fps 0
field_study yardTimeMed medium day_yard --max-fps 0
field_study yardTimeHigh high day_yard --max-fps 0
```

For stills use a fresh name and `--fixed-fps 60` in place of `--max-fps 0`
and append `images` after `tier="$tier"` in the Godot command.
Expect `DAY_YARD_RESULT` with 178 checks for timing or 112 for pictures,
zero failures and a clean engine log. The two picture runs were
`yardLightLow` and `yardLightMed`. A paired inspection page is available at
`tmp/seven/day24/Grey-Line-Machinery.html` on the study machine.

## Inspection light

The isolated 844 × 390 stills compare the original parts, new geometry
with original finish and final finish at the same frame. Coordinates are
left, top, width, height in pixels. Values are median Rec.709 weighted
8-bit display RGB. The floor patch is outside the crate silhouette.

| Subject | Rectangle | Original | Rebuilt | Finished |
| --- | --- | --- | --- | --- |
| Lamp lens | 404,48,20,67 | 130.6 | 127.4 | 110.4 |
| Lamp foot | 388,302,66,36 | 34.3 | 42.3 | 48.3 |
| Cargo left post | 306,157,10,63 | 24.3 | 24.3 | 30.6 |
| Cargo lid | 334,91,145,36 | 55.9 | 57.9 | 61.3 |
| Floor control | 50,145,100,62 | 67.4 | 67.4 | 67.4 |

The three sets are in `yardOriginal`, `yardTurned` and `yardBrushed`.
Each passed 222 isolated and 205 route checks. Use `stills/Lamp_still.png`
and `stills/Cargo_still.png` for these measurements.

## Render cost

Apple M2, Godot 4.7.2, Compatibility. Low uses scale 0.75 and the other
tiers use 1.0. For each of the sign, trunk, fuse, hook, dial and impeller
views the test runs original, current, current, original. Each block warms
18 frames and measures 120 with the game paused and uncapped. No image
readback occurs in these 8,640 timed intervals. The table gives the largest
individual block result across the six cameras in milliseconds for each
statistic. Different columns may peak on different blocks.

| Quality | Median before → current | P95 | P99 | Worst |
| --- | --- | --- | --- | --- |
| Low | 4.85 → 5.05 | 7.83 → 7.72 | 8.31 → 8.00 | 11.14 → 8.43 |
| Medium | 6.69 → 6.98 | 9.53 → 9.83 | 10.23 → 10.12 | 11.84 → 10.58 |
| High | 7.02 → 7.20 | 9.72 → 10.04 | 10.10 → 10.48 | 16.38 → 13.09 |

The number of draws stayed constant for every pair. The increase in visible
primitives ranges from 5,120 at the dial to 18,756 facing the hook. The
additional geometry has a measurable cost. A single run cannot establish a
change in rare stalls. The renderer returned no GPU timing samples. These
desktop measurements do not cover phone thermals or sustained combat.

## West gallery

A separate experiment held the new moving parts fixed and swapped only
`GlassHall/Ironwork/Conduit`. The eight bays now have mitred plates, ties
above and below each brass strip and closed shoulders on the ceramic
collars. Each overhead strip sits behind three guards. The two planes of
the fixture and the protective cage determine how much light is visible.
The existing shader and real lights are unchanged.

Use `tools/field/nave_iron.py` followed by
`tools/field/nave_pack.gd -- iron` to rebuild the three architectural
surfaces. This pass only installed the Subway stream. The temporary
instrument in `tmp/seven/day24/ironNew/view.gd` used the same observer
and checked the original arrays against the regenerated mesh before
enabling the candidate. Both have one surface and the same bounds.
The west rack increased from 4,596 to 12,828 triangles. Its maximum depth
at the rotor remains 148 mm. The pressed plates and lamp guards use the
existing material and wear channel.

The medium-quality stills in `yardIronB` passed 114 checks. In the
lifting hook view the 95th percentile luma of the overhead strip fell
from 250.1 to 162.6 at (202,41,45,12). Above the dial it fell from
250.7 to 162.7 at (715,7,38,27). The trunk view had no pixels changing
by more than 40 levels in any channel. The renderer submitted the full
additional 8,232 primitives even there. The three further uncaptured
runs passed 540 checks over 8,640 intervals. Draw counts held steady.
The measurements below use the same maximum per-block convention.

| Quality | Median before → current | P95 | P99 | Worst |
| --- | --- | --- | --- | --- |
| Low | 5.01 → 4.98 | 7.77 → 7.96 | 8.17 → 8.21 | 19.23 → 9.92 |
| Medium | 7.09 → 7.24 | 9.69 → 9.88 | 10.01 → 10.16 | 10.14 → 10.23 |
| High | 7.20 → 7.50 | 9.85 → 10.10 | 10.29 → 10.83 | 10.34 → 11.00 |

Retain the bevels for close inspection. Include the combined cost of both
changes in a sustained moving trial before judging the low tier.

### Service plates

The second pass changes the 24 pale posts along the west wall. Each iron
cover has an eight-sided shoulder, a 21 mm inset, brass lining and a
captive hexagonal stop. A plate grew from 44 to 84 triangles. The new
piece is closed, has no internal cap and keeps its original bounds.
The full rack now uses 13,788 triangles on one surface. The rotor clears
the wall by 79 mm. The generated vertex and index arrays match those
of the installed surface.

Compare the left edge of the two medium frames in
`rivetPlateShot/PierImpeller_{old,new}.png`. The six pairs passed 114
checks. In the two uncaptured runs, `rivetPlateCost` and `rivetPlateHigh`,
each of the six cameras submitted 960 additional primitives with
identical draw counts. Maximum block P95 changed from 7.87 to 7.82 ms
on Low and from 10.23 to 10.42 ms on High. These two runs cover 5,760
intervals under the same conditions as the earlier rack comparison.
