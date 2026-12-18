# Spanwatch station and pressure hall lighting

The two field chapters keep their existing meshes, local material overrides,
light slots and render passes. The original campaign still enters its own map.

## Art controls

At the station the east window, paving and lightwell share `clear_span` in
`game/greyline/nave/daybreak.gdshaderinc`. The repeating clear band covers
one of three structural bays. Moving the east wall requires updating the
42 m origin in the projected rays. The warm glints use the actual 4.7 m
pendant plane, two rows separated by 9 m with five fixtures in each. The
roughness map and surveyed water line break up those reflections on wet stone.
The low tier leaves the lightwell hidden.

In the pressure hall both industrial surfaces share
`game/greyline/hall/kiln_light.gdshaderinc`. The two light bands follow the
15.9 m track glazing. A bounded integral approximates suspended dust between
the camera and the receiving geometry. The rising colour boundary follows
the existing quench progress between 4.14 m and 6.60 m. Water reflections
use the same projected aperture, moving noise and pause-aware clock as the
grate. Low quality omits the suspended dust and animated reflection sample.
It retains the hot and cold state colours.

## Reproduce the comparison

Use an imported checkout with the project engine and the reference commit
available locally. The reference files are read only by the test. The
renderer swaps in-memory shader resources on the paused scene and restores
them after each view. The game files remain in place.

```bash
mkdir -p tmp/seven/light/base
for file in game/greyline/nave/{canopy,ground,lightwell}.gdshader \
            game/greyline/hall/{cast,wet_iron}.gdshader
do
    git show "7c9e627e:$file" > "tmp/seven/light/base/${file##*/}"
done
for tier in high low
do
    export CHECK_OUT="$PWD/tmp/answer/dawngrade/spanwatch_$tier"
    mkdir -p "$CHECK_OUT/home"
    HOME="$CHECK_OUT/home" "$GODOT_BIN" --path . --resolution 844x390 \
        --audio-driver Dummy --disable-vsync --max-fps 60 \
        --script res://tests/seven/spanwatch_light.gd -- \
        --language=en --v2-seed=54 paired "$tier"
done
```

Require a clean engine log and the inherited `FIELD_GRADE_RESULT` marker
with zero failures. Each `result.json` contains the sampled exposure, visible
light count, draw and primitive counts and the previous shader measurements.
The five timing views alternate the order of six pairs. Each side discards
eight warmup frames and samples 24 uncapped intervals without readback.
The measurements describe this desktop viewport only. The Compatibility
renderer on this Mac does not report usable per-view GPU times.

## Desktop measurements

The 844 × 390 Apple M2 run used Godot 4.7.2 Compatibility. All 22 camera
positions on both tiers retained the previous draw and primitive counts.
The peak positional light count was 24 out of 32. Both logs were clean.

| Measurement | High | Low |
| --- | ---: | ---: |
| Checks passed | 286 | 271 |
| Station entry near-white area | 0.15% → 0.05% | 0.03% → 0.03% |
| Bell near-white area | 0.20% → 0.03% | 0.00% → 0.00% |
| Hot grate mean red minus blue | 15.74 → 17.00 | 14.87 → 14.30 |
| Cooled grate mean red minus blue | −23.15 → −28.69 | −24.15 → −25.63 |
| Mean interval between draws | 4.98 → 5.05 ms | 4.50 → 4.40 ms |
| Median paired interval change | −0.016 ms | −0.113 ms |
| Mean render CPU | 1.67 → 1.66 ms | 1.39 → 1.37 ms |

The small timing differences vary with system load. Inspect `m1_entry`
and `m1_bell` beside their `_before` frames. Compare `m2_core`,
`m2_core_mid` and `m2_core_cold` for the rising water boundary.
