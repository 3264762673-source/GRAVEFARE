# Daylight and pressure fog on the Grey Line

The [art direction](01-world.md) assigns warm light to the people still on the train and cyan to machinery. The glass roof should show its steel ribs against the morning sky. From the furnace entrance, the orange grate, both valve signs and the two reflected pools of light should stand out from the ironwork. The blue pipes in the service tunnel must remain visible without expensive reflections.

## Decisions

- In the station, use a less violet distance fog, move the filmic white point from 1.00 to 1.55 and trim saturation to 0.86. The east window holds more detail and the brass controls still stand out against the brick.
- In the works, use a slightly denser slate haze, white point 1.08 and saturation 1.02. A small reduction in contrast in the low passage protects the dark wall texture. The real light and material changes in the hall still drive the cooling sequence. The camera keeps one profile through the transition.
- The first sweep compared changing the fog, ambient fill, filmic shoulder, saturation, a correction ramp and two combinations on the same cameras. Ambient fill alone moved the average pump-room value by about 0.1 on an eight-bit scale. A dense blue fog at 0.019 erased too much separation between the two galleries. A second sweep refined the two spaces independently. The final densities are 0.009 and 0.011.

The [post stack](../../../effects/v2_post/v2_post_fx.gd) uses the inherited scene's filmic curve, depth fog and colour adjustments. It adds no screen copy, shader, canvas layer, light or texture. The existing vignette and hit layers are unchanged. The field profile writes the fog and white point only when its steady strength changes. A hit changes contrast without pulsing the fog. The stack restores the authored values on disable, zero intensity, menu return and campaign handoff.

## Fixed cameras

The [rendered test](../../../tests/induction/field_grade.gd) starts both real lessons. It records the opening and the live touch layout, then pauses the simulation and visits 19 fixed views. It advances both valves and the hatch through mission methods. This isolates the image comparison from combat. The [acceptance plan](acceptance.md) separately covers live play and touch journeys.

The same camera renders both profiles. The previous profile uses the authored fog and white point plus the previous steady contrast and saturation. Both keep the same grade quad. For each saved view, the probe samples display-space luma every three pixels on each axis. High means greater than 98% of white. Dim means below code value 12 of 255. R − B is the mean red channel minus blue, in eight-bit units. Read each pair as previous → current.

| Camera and metric | High | Medium | Low |
| --- | ---: | ---: | ---: |
| Station entry, high % | 1.61 → 0.14 | 1.61 → 0.15 | 0.09 → 0.02 |
| Bell, high % | 2.24 → 0.21 | 2.24 → 0.21 | 0.12 → 0.00 |
| East clock, dim % | 7.08 → 7.19 | 7.12 → 7.20 | 6.66 → 6.59 |
| Pump, dim % | 19.14 → 6.71 | 19.11 → 6.71 | 17.29 → 6.74 |
| Tunnel, dim % | 24.32 → 11.72 | 24.32 → 11.72 | 23.60 → 11.39 |
| Hot furnace, R − B | 29.53 → 15.65 | 29.53 → 15.65 | 29.20 → 14.86 |
| Cooling, R − B | 7.77 → -3.57 | 7.75 → -3.60 | 7.37 → -4.44 |
| Cold furnace, R − B | -13.65 → -23.11 | -13.65 → -23.13 | -14.20 → -24.12 |

At the east clock, dim coverage rose by 0.11 percentage points on High. The window ribs and the brass trim remain distinct. The profile trades some of the warm cast on the walls for a clearer orange grate against cooler machinery. The hot and cold states still have opposite channel dominance on all tiers. The separately captured `m1_film`, `m2_film`, `m1_play` and `m2_play` frames cover the opening captions, coach, character and touch controls.

## Cost

At every quality setting all 19 cameras kept the same draw and primitive counts. The maximum was 24 visible positional lights out of 32. The station entrance, bridge, furnace entrance, furnace grate and tunnel also run six alternating pairs per quality setting. Each side discards eight frames, then records 24 consecutive frames with the frame cap lifted. Values are in milliseconds. The means combine all 30 windows on each side. The median differences use the paired window means, current minus previous.

| Tier | Mean frame | Median change | Mean render CPU | Median change |
| --- | ---: | ---: | ---: | ---: |
| High | 4.74 → 4.75 | -0.035 | 1.66 → 1.62 | +0.001 |
| Medium | 4.41 → 4.48 | +0.002 | 1.55 → 1.55 | -0.004 |
| Low | 3.36 → 3.33 | -0.006 | 1.21 → 1.22 | +0.009 |

The local result folders under `tmp/answer/dawngrade/` are `pairHigh` (307 checks), `pairMedium` (307 checks), `pairLow` (307 checks).

The entry measurements split time spent inside the chapter start call from the delay until the first rendered frame afterward. They include any veil and resource staging. Chapter one entered from a fresh process after boot, chapter two after a return to the menu. Each cell shows milliseconds for the call followed by milliseconds to the next draw. The three runs are single observations.

| Tier | Station | Furnace |
| --- | ---: | ---: |
| High | 428.44 + 490.35 | 171.42 + 66.74 |
| Medium | 436.45 + 489.63 | 164.69 + 68.15 |
| Low | 433.41 + 498.97 | 165.61 + 69.63 |

The latency above is much larger than the steady frame times. The brightness changes leave loading and reveal scheduling to the existing chapter code.

The test runs on an Apple M2 in a real Godot 4.7.2 Compatibility window at 844 × 390. The low and medium tiers simulate the project's mobile settings on this Mac. The timing covers a paused camera and excludes image readback and file writes. Driver caches were retained. The GPU timer returned zero on this configuration, so the results only report wall time and the engine's CPU rendering counter. The game selected 1.0 render scale on High and Medium and 0.75 on Low. Device temperatures, mobile performance and active combat remain outside this comparison.

## Related checks

The existing D47 post check passed 152 checks, the menu return check passed 208 and the atrium check passed 5. The original hall check passed all 174 checks with `--fixed-fps 60`. Keep its result separate from the uncapped grade samples.

The same hall fixture under a live clock with a 60 fps cap reported seven failures. A diagnostic copy found the opening on draw 6 of 17 after the fixture's 45 physics ticks. Waiting for the opening to finish cleared the three checks concerning readiness and visibility. Four checks concerning fan rotation and gauge or valve travel still failed in that run. The hall updates these meshes during `_process`, while the fixture waits for physics ticks. A live-clock retest should wait for the visual updates explicitly. The original hall test was left intact. Local logs are in `hall`, `hallFixed` and `hallDiag` under the same temporary root.

## Repeat

After the standard project preparation, run from the project root with the native engine in `GODOT_BIN`. Each result folder gets its own temporary user profile.

```sh
set -eu
mkdir -p "$PWD/tmp/answer/dawngrade"
for quality in high medium low; do
    export CHECK_OUT="$(mktemp -d "$PWD/tmp/answer/dawngrade/grade-${quality}-XXXXXX")"
    export HOME="$CHECK_OUT/home"
    mkdir -p "$HOME"
    "$GODOT_BIN" --path . --resolution 844x390 --audio-driver Dummy \
        --disable-vsync --max-fps 60 --quit-after 5400 \
        --script res://tests/induction/field_grade.gd -- \
        --v2-seed=54 --language=zh "$quality" paired > "$CHECK_OUT/run.log" 2>&1
    grep -E '^FIELD_GRADE_RESULT checks=[0-9]+ failures=0$' "$CHECK_OUT/run.log"
    if grep -E 'ERROR:|CHECK FAILED|SCRIPT ERROR' "$CHECK_OUT/run.log"; then exit 1; fi
    printf '%s\n' "$CHECK_OUT"
done
```

Compare `m1_entry_before.png` with `m1_entry.png` and repeat for `m1_bell`, `m2_pump`, `m2_tunnel` and `m2_core_cold`. Each camera's `result.json` entry under `data.views` keeps the previous values under `before`. The five timed cameras also contain `pairs`. For a capped 90-frame sample at the current settings, replace `paired` with `timed`. Entries contain frame and CPU rendering intervals at P50, P95 and P99 in milliseconds.
