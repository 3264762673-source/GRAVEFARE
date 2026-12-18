# Belfry bridge and lever balcony

[FieldBelfry](../../game/induction/FieldBelfry.tscn) overrides the Mesh
children of twelve existing obstacles. The original campaign, static
bodies, navigation, layer masks, lever, bridge, signals, load order
and contact groups stay in place. The player sees cast iron near
the lever and dressed stone inside the existing iron braces.

| Part | Copies | Triangles per copy | Surface |
| --- | ---: | ---: | --- |
| Balcony rail | 1 | 990 | Pressed iron |
| Balcony upright | 3 | 414 | Crimson enamel |
| Long parapet | 4 | 812 | Ashlar |
| Abutment | 4 | 452 | Ashlar |

The twelve boxes originally accounted for 144 triangles. The new
meshes use 7,288 before distance simplification and have one surface
each. The lever has at least 515 mm of clearance along X through
its handle sweep. The posts retain the old 10 mm overlap with the
wall at both ends. Chamfered flutes, folded edges and diagonal ribs
keep the solid panel consistent with its blocking shape.

The five carved bays line up with the six existing iron uprights
on each bank. The fan panels stay at least 18.4 mm from the projected
diagonal braces. The inner 450 mm of each old wall box ran through
its abutment. Finish the stone 150 mm inside the pier, leaving the
collision and placement unchanged. Turn the two right-hand wall
meshes 180 degrees around local Y. The measured envelope of each
shortened end fits inside its abutment. The original bands, deck
hardware and lamp caps still cover the stone at the top.

## Build and verify

Use the imported project and the repository Python environment.
All generated meshes use Godot axes and OBJ face winding. The
generator needs NumPy. The image test also needs Pillow.

```bash
set -eu
tool=tools/field/belfry_rims
.venv/bin/python -B "$tool/check_balcony.py"
.venv/bin/python -B "$tool/check_span.py"
.venv/bin/python -B "$tool/bake.py"
bash tools/install_webrtc_native.sh
engine-cli check import --project "$PWD"
engine-cli check scripts --project "$PWD"
python3 tools/check_client_dependencies.py --godot "$GODOT_BIN"
```

Expect `RIMS_BAKE_RESULT meshes=4 placed=7288 failures=0`. Keep the
asset import settings with the meshes. For frame pairs and timing,
use the macOS `study_field` shell function from the
[valve comparison](day_valves.md#reproduction) with fresh tags.
The original boxes and their materials come directly from the
inherited scene. No frozen resources are required for this check.

```bash
for tier in medium low
do
    study_field "rims-$tier" day_rims "$tier" DAY_RIMS --fixed-fps 60 chapter=1 images
    .venv/bin/python -B tests/seven/day_rims.py "$work/rims-$tier"
done
for tier in low medium high
do
    study_field "rims-cost-$tier" day_rims "$tier" DAY_RIMS --max-fps 0 chapter=1
done
```

## Lighting and exposed geometry

Hold the actual player camera and scene still. Disable the HUD, glow,
grading and camera kick. At each view record the box, the new mesh with
the old finish and the finished mesh. Use unshaded black and white
passes to locate visible surfaces. Restore the finish and compare the
same pixels again. This excludes foreground hands, the lever housing
and overlapping braces. On the four bridge views sample below the
image centre because the far bank also appears in the upper half.
Require a change of more than five code values in at least one channel
when counting visible changes after the mesh swap.

The stone on the shaded north bank now has a cooler, lighter albedo.
The balcony uses less metallic iron and softer enamel. The south bank
retains the original finish. All parts use their existing colour, normal
and roughness maps with the original projection. The changes add no
emission, lights or post-processing.

| View | Low median, cast / finished | Medium median, cast / finished | Medium pixels changed by shape alone |
| --- | ---: | ---: | ---: |
| Lever view | 14.7 / 24.1 | 19.8 / 27.4 | 5,372 |
| Beside the lever | 13.4 / 24.8 | 18.6 / 28.0 | 13,317 |
| North wall | 16.5 / 23.8 | 20.9 / 27.0 | 10,605 |
| North pier | 15.5 / 20.9 | 19.8 / 24.7 | 3,852 |
| South wall | 53.7 / 53.7 | 54.1 / 54.1 | 15,361 |
| South pier | 44.2 / 44.2 | 45.4 / 45.4 | 8,580 |

Values are luma from encoded RGB, with weights 0.2126, 0.7152 and
0.0722. Both quality settings passed 238 engine and 28 image checks.
Every region returned to the same image within five code values.

## Render cost

Use Godot 4.7.2 Compatibility on an Apple M2 at 844 × 390, uncapped
with vertical sync off. With captures disabled, alternate the original,
finished, finished and original assemblies. Each block discards 18
warm draws and measures 120 draw intervals. The six camera positions
give 2,880 samples per quality setting. Each column gives the largest
block statistic in milliseconds for each assembly. These are desktop
wall times. Device thermals and GPU time require separate measurements.

| Quality | Median, original / finished | p95 | p99 | Longest interval |
| --- | ---: | ---: | ---: | ---: |
| Low | 4.35 / 4.64 | 6.42 / 6.46 | 6.92 / 6.94 | 7.30 / 9.58 |
| Medium | 6.11 / 6.32 | 6.90 / 7.05 | 7.54 / 7.58 | 8.10 / 8.00 |
| High | 6.42 / 6.60 | 7.21 / 7.23 | 7.53 / 7.73 | 7.98 / 7.92 |

The first High run failed the equal draw count check. At the south
wall the new assemblies submitted 600 draws in both blocks, down
from 601. Both blocks still showed the full increase of 3,720
primitives. The revised test requires a stable draw and primitive
count across repeats, no extra draws and the exact change in visible
geometry for each view. Expect 7,144 more primitives at west and stop,
5,904 at gate and 3,720 at north, south and return. The High rerun
passed 262 checks. Low and Medium passed the original 256 checks each.
An independent read of all 72 blocks confirmed the revised conditions
across all three settings. The worst Low interval rose by 2.28 ms.
This stationary test excludes first entry, combat and cut transitions.
