# Turned metal and enamel in Belfry

The black base of each compass almost disappeared against the floor. The small white patches on the two sampled health vessels were nearly solid white. The revised mesh cuts both edges of the raised rings, seats the white bars in the barrel and gives the cap a shoulder, a separate lip and a stepped glass seat. The old controller still owns the pickups, the rotating projection, the collision shape and all rewards.

[The lathe profiles](../../tools/field/relics.py) use the original palette and object axes. The compass now has six turned profiles and the vessel has eight. The [local material](../../game/induction/relics/enamel.gdshader) uses the angle of each actual cut to vary roughness and returned light. The dark band under the lip is computed from the radii of the two inserts. The eight marks on the outer brass face fade with screen footprint. The vessel shares the same shader with a lower gain on its white and red enamel. Its base and the inside of the collar stay darker. No new scene lamp, transparent layer, texture, light cookie, post effect or interaction was added.

| Part | Triangles before → after | Closed pieces | Instances | Material surfaces per item |
| --- | --- | ---: | ---: | ---: |
| Meridian | 1,252 → 1,636 | 27 | 10 | 1 |
| Votive | 560 → 720 | 21 | 5 | 1 |

Total placed triangles change from 15,320 to 19,960. The two source meshes together use 2,356 of the generator's 2,400 triangle allowance. [The offline check](day_relic_mesh.py) compares each rebuilt OBJ byte for byte, checks closed volumes, face winding after rounding, unchanged bounds and palette codes. Each of the four white signs retains the old 197 × 62 mm front bars and the 4 mm step. Only the backs were extended into the curved body.

## Reproduce

Use the prepared checkout, Godot binary and the isolated Bash `study_field` launcher in [the valve checks](day_valves.md#reproduction). Use fresh output names for each pass. The test needs only the two previous imported meshes and the old shader. Build the following reference once on macOS in an empty fixture directory. The reference import uses the same engine binary and original OBJ settings. It produced byte-identical mesh files to the ones captured before the change.

```bash
set -eu
work="$PWD/tmp/seven/day24"
base="$work/relicBase"
PYTHONPATH=tmp/oath/lab .venv/bin/python -B tests/seven/day_relic_mesh.py
bash tools/install_webrtc_native.sh
mkdir -p "$work"
mkdir "$base"
(
    export HOME="$base/home"
    ref="$base/source"
    mkdir -p "$ref/assets/models/FieldRelics" "$HOME"
    printf 'config_version=5\n[application]\nconfig/name="Display Reference"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n' >"$ref/project.godot"
    for piece in Meridian Votive
    do
        for suffix in obj obj.import
        do
            file="assets/models/FieldRelics/$piece.$suffix"
            git show "d93ea254:$file" > "$ref/$file"
        done
    done
    git show d93ea254:game/induction/relics/enamel.gdshader > "$base/BeforeEnamel.gdshader"
    PYTHONPATH=tools .venv/bin/python -B -c 'from pathlib import Path;from godot_import import import_project;import sys;import_project(sys.argv[1],Path(sys.argv[2]))' "$GODOT_BIN" "$ref"
    for piece in Meridian Votive
    do
        cp "$ref/.godot/imported/$piece".obj-*.mesh "$base/Before$piece.mesh"
    done
)
for tier in low medium
do
    study_field "relic-$tier" day_relic "$tier" DAY_RELIC --fixed-fps 60 chapter=1 images
    .venv/bin/python -B tests/seven/day_relic.py "$work/relic-$tier"
done
for tier in low medium high
do
    study_field "relic-cost-$tier" day_relic "$tier" DAY_RELIC --max-fps 0 chapter=1
    .venv/bin/python -B tests/seven/day_relic.py "$work/relic-cost-$tier"
done
```

The machine used the project Python environment and the existing local Trimesh 4.7.4 and SciPy in `tmp/oath/lab`. For a deliberate asset rebuild from the project root, run `PYTHONPATH=tmp/oath/lab .venv/bin/python -B tools/field/relics.py` and reimport. The tests do not overwrite either installed mesh.

## Isolated shots

The [render test](day_relic.gd) uses the active player camera at five positions, 844 × 390, English, no HUD, kick, glow or colour grade. For the image pairs only the focused pickup changes. Shader time and pose are held through the original, geometry alone, complete finish, two masks and a repeated complete finish. Then the shader clock runs for eight samples 15 rendered updates apart, covering the two-second pulse at 60 Hz. The masks separate steel, brass, enamel and the lighter glass. The [reader](day_relic.py) checks for changes outside the surface and a stable original camera.

The first finish, `deckInlayMed`, lifted the side view steel median to 67.2 against an inlay median of 85.0. The next finish kept the recess darker and used a wider range of roughness across the cut. It reads at 41.4 against 89.7. The table gives the percentage of exposed pixels changing by more than four channel values with the geometry alone, followed by 10th percentile and median steel luma before and after the material change. These are 8-bit RGB values weighted with Rec. 709 coefficients on display captures.

| Tier and pose | Shape change | Steel P10 before → after | Steel median before → after |
| --- | ---: | --- | --- |
| Low entrance | 33.75% | 0.29 → 7.53 | 12.11 → 30.63 |
| Low side | 32.41% | 3.94 → 22.34 | 17.84 → 38.14 |
| Low east | 29.96% | 0.87 → 15.53 | 9.46 → 28.77 |
| Low bridge | 41.43% | 11.10 → 35.89 | 30.23 → 53.84 |
| Low gallery | 41.49% | 1.66 → 24.22 | 6.36 → 27.82 |
| Medium entrance | 25.82% | 3.15 → 12.67 | 17.32 → 33.11 |
| Medium side | 23.34% | 5.94 → 26.74 | 26.24 → 41.40 |
| Medium east | 23.11% | 5.59 → 18.61 | 14.46 → 31.46 |
| Medium bridge | 33.66% | 10.44 → 27.73 | 28.25 → 53.90 |
| Medium gallery | 33.11% | 5.07 → 27.27 | 11.93 → 30.92 |

`deckBandLow` and `deckBandMed` in `tmp/seven/day24` passed 270 engine checks and 39 image checks each. Low rendered at 0.75 scale and Medium at 1.0. In the gallery and bridge the old material on the revised white faces had 73.12–100% of pixels with all three channels at least 247. Across the eight samples at both positions and tiers, the corresponding fraction was zero. The lowest median signal luma was 184.62. The old and revised finishes on the same mesh did not change any pixel outside the focused mask by more than three steps. All ten repeated images matched exactly.

Four negative controls used private symlink copies of the Medium capture folder. Mapping side_old to side_cut failed the geometry check. Substituting bridge_cut for the second pulse sample failed the highlight limit. Repeating hall_phase_0 for the entire cycle failed the clock check. Replacing the left repeat with the original failed the repeat check. These controls leave the source captures untouched.

## Cost of a complete set

The clock test switches all 15 pickups together in the live map with the scene paused. At each camera position it compares original, revised, revised and original blocks without reading the viewport. Discard 18 draws per block, then measure 120 intervals. The timing fixture requires a varying update clock. The reference and production blocks must have the same draw count. Values below cover the full view including other geometry and the player's hands.

| Pose | Draws on Low / Medium / High | Extra primitives on all three tiers |
| --- | --- | ---: |
| Entrance | 488 / 746 / 875 | 2,560 |
| Side | 124 / 178 / 185 | 768 |
| East | 242 / 461 / 587 | 1,312 |
| Bridge | 354 / 468 / 482 | 1,632 |
| Gallery | 37 / 36 / 32 | 160 |

Those draw counts are from the first three runs. With the same camera the second Medium and High bridge runs drew 467 and 483 calls respectively, differing by one draw and 12 primitives between processes. Inside each comparison the draw count remained constant. The increase in submitted primitives remained the same for every position across both sets of runs. Low kept its 13 display batches.

Each row represents 2,400 uncapped desktop frames on an Apple M2, using Godot 4.7.2 Compatibility. Each result summarizes ten block P95 readings per version in milliseconds. Each of the six sessions passed 246 engine checks and 15 additional checks. In the first set median block P95 rose on all tiers. In the second set it declined. Pooling the 20 block readings for each version gave Low 5.669 → 5.605, Medium 7.438 → 7.479 and High 7.708 → 7.764. The small shifts did not reproduce in direction. The changes are retained for visible geometry and contrast. There is no sustained timing benefit established by these samples.

| Folder | Median P95 before → after | Highest P95 before → after |
| --- | --- | --- |
| deckBandCostLow | 5.522 → 5.723 | 7.149 → 7.157 |
| deckRepeatCostLow | 5.716 → 5.409 | 6.682 → 6.695 |
| deckBandCostMed | 7.438 → 7.525 | 9.209 → 9.618 |
| deckRepeatCostMed | 7.482 → 7.450 | 9.587 → 9.507 |
| deckBandCostHigh | 7.727 → 7.862 | 9.831 → 9.799 |
| deckRepeatCostHigh | 7.695 → 7.685 | 9.413 → 9.825 |

## Interaction and live routes

The rendered pickup fixture [field_relics](../induction/field_relics.gd) passed 72 checks on the revised stands and vessels. The [entry trace](../induction/field_entry.gd) passed 45. All 16 steps stayed covered. In the earlier Low process `crankWarmEntry` the first actor appeared after 7,630 ms and first control returned after 9,480 ms. In `deckOn` those readings were 7,448 and 9,293 ms. These are single observations and include startup.

Use the [same two route configurations](day_stands.md#two-chapter-checks) and the real grading, HUD and cut transitions. The Low pilot visits the upper valve first under a 30 fps cap. The Medium pilot visits the lower valve first under a 60 fps cap. Both use seed 5402. The previous routes are the arcade folders. The meridian folders use the art at `098b817a`. The timing table covers playable intervals, including the first interval after each cut. The setup and film draws are reported separately. Foundry uses neither revised asset.

| Run | Chapter | Frames | Peak lamp candidates | Median / P95 / P99 / worst wall ms |
| --- | --- | ---: | ---: | --- |
| arcadeLow | Belfry | 2,009 | 31 | 33.32 / 36.23 / 39.71 / 81.07 |
| meridianLow | Belfry | 2,009 | 31 | 33.32 / 36.20 / 40.02 / 79.85 |
| arcadeLow | Foundry | 1,206 | 21 | 33.36 / 35.76 / 41.79 / 76.74 |
| meridianLow | Foundry | 1,206 | 21 | 33.35 / 36.02 / 39.33 / 75.47 |
| arcadeMed | Belfry | 4,123 | 31 | 16.63 / 18.56 / 19.80 / 52.53 |
| meridianMed | Belfry | 4,122 | 31 | 16.63 / 19.10 / 21.84 / 61.19 |
| arcadeMed | Foundry | 2,235 | 22 | 16.63 / 18.59 / 19.95 / 54.93 |
| meridianMed | Foundry | 2,233 | 22 | 16.63 / 20.94 / 22.26 / 70.12 |
| meridianMed2 | Belfry | 4,122 | 31 | 16.65 / 18.53 / 19.90 / 59.41 |
| meridianMed2 | Foundry | 2,235 | 22 | 16.65 / 20.81 / 22.58 / 51.12 |

| Run | Peak covered draw, Belfry / Foundry ms | Longest film draw, Belfry / Foundry ms | Bridge guard P95 ms |
| --- | --- | --- | ---: |
| meridianLow | 1,697.96 / 404.13 | 113.28 / 65.09 | 35.96 |
| meridianMed | 1,855.52 / 387.39 | 92.16 / 53.21 | 20.96 |
| meridianMed2 | 1,835.79 / 390.55 | 86.58 / 49.21 | 18.46 |

All three revised runs returned through both reports with 168 checks, 17 skips, eight English voice starts, zero deaths and identical profile snapshots at launch and return. The Low branch reached the vent line and both Medium branches reached the steel line. The two revised Medium runs used identical launch options and input hashes. The bridge recorded 13 attack events each time. Low recorded 44 and 31 kills with 19 guard hits. Both Medium runs recorded 44 and 29 kills with 22 guard hits. Combat uses a pilot, menu navigation uses simulated touch, and a Dummy audio device exercises playback state. No physical device, speaker or human response was measured.

Both Medium passes exceeded 50 ms at the opening of each chapter. Their active frame P95 on Foundry was more than 2 ms above the earlier comparison. The unchanged chapter warrants investigation of pacing across both maps. On Low the two reverse approach draws near z = 45.49 and 44.99 remained late at 59.18 and 52.64 ms, even with fewer distant lamps. No cut timing or camera adjustment is included in this change.
