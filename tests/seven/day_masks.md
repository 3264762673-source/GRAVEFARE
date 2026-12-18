# Face hardware and backlit skin

The four [maintenance crews](spanwatch_creatures.md) share their new
fittings between standing and fallen poses wherever a fallen rig exists.
The sockets have a lip, a receiving wall and an inset seat. The lamp
and jaw still use the existing pressure and finish signals. A vertex
samples the room after its jaw has moved. Reflected light catches
exposed bevels while the glass retains its warning colour. Dimming a
spent lamp also removes its white glint.

| Fitting | Original triangles | Current triangles |
| --- | ---: | ---: |
| Crook | 638 | 998 |
| Siphon | 872 | 984 |
| Bellows | 896 | 992 |
| Lockjaw | 830 | 998 |

Each fitting stays on one surface. The total increases from 3,236 to
3,972 triangles. Use the rebuild command in the linked guide. The
generator checks closed edges and positive alignment between triangle
normals and the normals used for shading. The later cost figures below
supersede the earlier count for the four original fittings.

In Foundry, Bellows' forehead lost most of its folds against the dial.
Only this creature gets a second receiver for its imported body mesh.
It reuses the base texture and roughness, with a cool reflection that
varies by surface normal, room sample and paint. The quieter Belfry
setting avoids a broad highlight over the crown. Contact overlays and
the moving shell retain their original owners. No light nodes, new
textures or extra render passes are required.

## Reproduction

Use the root README to prepare the project. Extract only the five
reference resources from the pre-change commit under the ignored test
directory. The following profile uses macOS and a fresh output folder
per run. Each invocation visits both rooms.

```sh
d="$PWD/tmp/seven/day24"
mkdir -p "$d/rivetForge/base"
for r in game/induction/creatures/silt/salt_glass.gdshader assets/models/SpanwatchMasks/*.res
do
    git show "7cf7990d:$r" > "$d/rivetForge/base/${r##*/}" || exit 1
done

inspect_fittings() (
    set -eu
    export CHECK_OUT="$d/$1"
    mkdir "$CHECK_OUT"
    export HOME="$CHECK_OUT/home"
    profile="$HOME/Library/Application Support/Godot/app_userdata/脑腐清除计划 BRAINROT.EXE"
    mkdir -p "$profile"
    printf '[meta]\nversion=1\n\n[graphics]\nquality="%s"\n' "$2" > "$profile/brainrot_settings.cfg"
    "$GODOT_BIN" --path . --windowed --resolution 844x390 --disable-vsync \
        --audio-driver Dummy --quit-after 16000 --script res://tests/seven/day_masks.gd \
        "$4" "$5" -- --language=en --v2-seed=54 width=844 height=390 chapter=1 \
        tier="$2" "$3" > "$CHECK_OUT/run.log" 2>&1
    grep -E '^DAY_MASKS_RESULT checks=(196|210) failures=0$' "$CHECK_OUT/run.log"
    if grep -E 'ERROR:|WARNING:|leak|CHECK FAILED' "$CHECK_OUT/run.log"
    then
        exit 1
    fi
)

for quality in low medium high
do
    inspect_fittings "masks-$quality" "$quality" images --fixed-fps 60 || exit 1
    python3 tests/seven/day_masks.py "$d/masks-$quality" || exit 1
    inspect_fittings "budget-$quality" "$quality" timing --max-fps 0 || exit 1
done
```

Require clean logs and `DAY_MASKS_RESULT` with 196 checks for an image
run or 210 for timing. The Python check requires Pillow and NumPy and
prints `DAY_MASKS_PIXELS` with 70 checks per tier. Confirm zero failures
in each case. Avoid parallel render jobs.

## What the stills measure

The eight field views use the same paused rig, lens and hand pose across
each pair. HUD, glow, grade and camera feedback are disabled. Staged
poses use the real first-person view and level materials. Time-based
steam can drift outside the subject. The observer isolates each part
with two silhouette passes over the same vertices. Only pixels differing
by more than 200 in every channel are accepted. Fitting percentiles
also exclude pixels within six levels of the bare view in all channels.
The restored and live pixels agree exactly in these regions at all
three tiers.

The `old` to `cast` pair changes just the mesh. The `cast` to `new` pair
then changes just its finish. The `skin_before` and `skin_after` pair
holds the final mask in place and changes only the imported body finish.
Values are Rec.709 weighted 8-bit display RGB. P10 tracks shadow detail
and P99 tracks the bright end. Some individual channel peaks at 252
or above persist in the small lamps.

| Subject | Tier | P10 | Median | P99 |
| --- | --- | --- | --- | --- |
| Belfry Lockjaw | Medium | 19.8 → 30.9 | 49.1 → 70.6 | 200.2 → 205.6 |
| Foundry Lockjaw | Medium | 18.8 → 27.6 | 39.0 → 53.4 | 176.7 → 161.2 |
| Belfry Bellows body | Medium | 15.7 → 17.3 | 41.0 → 46.3 | 141.4 → 156.4 |
| Foundry Bellows body | Medium | 2.1 → 5.9 | 9.5 → 26.1 | 53.3 → 101.1 |
| Foundry Bellows body | Low | 0.9 → 3.2 | 5.7 → 23.1 | 50.3 → 98.2 |

The evidence is in `tmp/seven/day24/rivetFinal{Low,Med,High}`. Open
`Grey-Line-Crew.html` in the parent directory for the twelve matched
pairs including the wall covers and one close bench view.

## Frame cost

The uncaptured run holds the same pose. It alternates original, revised,
revised and original, including both the mesh and the surface changes.
Each block warms 18 frames before sampling 120 draw intervals. The eight
views and three tiers contribute 11,520 measurements. The table gives
the largest block value for each statistic in milliseconds, so peaks
may occur in different rooms. Draw counts stay constant. The renderer
submits exactly the additional triangles in the table above.

| Quality | Median before → current | P95 | P99 | Worst |
| --- | --- | --- | --- | --- |
| Low | 5.07 → 4.98 | 6.96 → 6.87 | 7.29 → 7.21 | 7.45 → 7.61 |
| Medium | 6.93 → 7.01 | 7.59 → 7.65 | 7.85 → 7.77 | 8.11 → 8.08 |
| High | 6.99 → 7.05 | 7.63 → 7.68 | 7.79 → 7.93 | 8.29 → 8.66 |

Results from `rivetBudget{Low,Med,High}` use Apple M2, Godot 4.7.2
Compatibility and an 844 × 390 desktop window. Low uses 0.75 scale.
Medium and High use 1.0. GPU timer values were unavailable. The small
differences in these short, paused trials give limited information about
moving crowds or sustained play on mobile hardware.
