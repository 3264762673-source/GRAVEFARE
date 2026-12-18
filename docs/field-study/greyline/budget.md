# Greyline A10 · Geometry and positional light budget

The scope is the independent station and foundry in [the acceptance matrix](acceptance.md). Their shared [FieldQuality scene](../../../game/induction/quality/FieldQuality.tscn) owns the change. The original campaign never instantiates it.

## What changed

The station's ten rotating projections used 135 mesh surfaces. All shared an opaque unshaded material based on world height and the surface normal. On Low, each multi-part projection now draws as one local mesh beneath its existing rotating mount. The one-piece projection stays untouched. The same pass combines the boards in each of four pews. Each case in the foundry retains its two original materials. Each wheel retains its own turning pivot and the gauge remains independent. A trial that also combined the support flanges failed the close-up image check and was removed.

The [display batcher](../../../game/greyline/quality/display_batches.gd) runs once when Low is first requested. The authored meshes remain available for Medium and High. The originals retain their groups, and the stand still owns its trigger and the lifetime of the display. The existing masonry batches and the authored reveal order are unchanged.

During the return to the bridge the first Low pilot reached **33 positional lights** in one view. At the same crossing another sample showed four enemy fills and two player fills. The first lighting trial dimmed the distant arch. Three comparisons led to an adjustment that preserves the original near pools and fade duration. The final fades end at 18.5 m for chandeliers, 16 m for window and pier lights, 13 m for the balcony wash, and 12 m for candles and pit lights on every tier. The player, enemies, cues, pickups, interactive fixtures and combat flashes keep their original light settings.

## Measurement scope

Godot 4.7.2 editor host on Apple M2, Compatibility, 844 × 390 desktop window, Chinese, seed 54. The revision was `15e2a78a` with the route test later committed in `bc0a5f0f` and concurrent post-processing work present in the checkout. The five runs share the same recorded quality and test file hashes. Each ran in a new process with a separate user directory. Driver caches were left intact. This is a local desktop result. Mobile hardware, Web builds and hosted performance remain unmeasured here.

The **Control** uses Low graphics with display batching disabled. It retains the new light fades and the earlier masonry optimization. Median, P95 and P99 use sorted frame intervals including the 30 fps limiter during actual play. The diagnostic callback itself took at most 0.47 ms. The GPU timing counter returned zero throughout the camera test, so the CPU column is the measured viewport render time only.

## Route results

Each of the four route processes reached both reports, returned to the menu and passed 152 checks. Each produced 177 firing or melee events. All three tiers peaked at 31 positional lights in the station and 24 in the foundry. The peak in the station includes the player's two lights, a flash and four enemy fills. This leaves one light of headroom in this sample. The count estimates visible light spheres in the active viewport after distance fading. Different routes can expose different sets of lights.

**The 33.3 ms target is still open.** Low station draw calls at P95 fell from 635 to 530 and the peak fell from 787 to 665. Low foundry P95 fell from 188 to 178. With a single run per setting, the station frame interval at P95 changed by only 0.23 ms and foundry P95 stayed at 40.11 ms. The longest intervals recur near station step 10 and foundry step 23, both with batching enabled and disabled. See `data.over_50_ms` and the [separate warning investigation](frame-time.md) for further diagnosis.

### Live gameplay

| Tier | Segment | Frames | Peak lights | Calls P50 / P95 / P99 | Max calls | Frame ms P50 / P95 / P99 | Max ms |
| --- | --- | ---: | ---: | --- | ---: | --- | ---: |
| Control | Station | 2009 | 31 | 316 / 635 / 744 | 787 | 33.35 / 39.16 / 50.76 | 140.65 |
| Control | Foundry | 1248 | 24 | 124 / 188 / 202 | 222 | 33.32 / 40.11 / 43.39 | 147.96 |
| Low | Station | 2008 | 31 | 286 / 530 / 636 | 665 | 33.36 / 38.93 / 45.69 | 135.14 |
| Low | Foundry | 1248 | 24 | 115 / 178 / 192 | 212 | 33.32 / 40.11 / 43.99 | 148.89 |
| Medium | Station | 2008 | 31 | 356 / 750 / 846 | 909 | 33.36 / 37.61 / 48.32 | 138.42 |
| Medium | Foundry | 1248 | 24 | 127 / 219 / 230 | 250 | 33.36 / 38.89 / 44.62 | 149.05 |
| High | Station | 2009 | 31 | 367 / 852 / 1007 | 1096 | 33.43 / 36.44 / 47.53 | 140.68 |
| High | Foundry | 1249 | 24 | 129 / 241 / 260 | 284 | 33.36 / 36.4 / 44.5 | 146.39 |

### Bridge guard and opening hatch

There were 11 fire or melee events during the guard segment of every pass. The hatch segment covers the moving door itself, after both valves.

| Tier | Segment | Frames | Peak lights | Calls P50 / P95 / P99 | Max calls | Frame ms P50 / P95 / P99 | Max ms |
| --- | --- | ---: | ---: | --- | ---: | --- | ---: |
| Control | Bridge | 171 | 31 | 403 / 616 / 655 | 673 | 33.39 / 39.52 / 56.44 | 99.38 |
| Control | Hatch | 62 | 20 | 197 / 215 / 222 | 222 | 33.41 / 35.65 / 45.41 | 45.41 |
| Low | Bridge | 171 | 31 | 346 / 520 / 548 | 562 | 33.41 / 39.13 / 53.59 | 99.91 |
| Low | Hatch | 63 | 20 | 186 / 207 / 212 | 212 | 33.31 / 35.34 / 46.79 | 46.79 |
| Medium | Bridge | 171 | 31 | 475 / 730 / 750 | 769 | 33.43 / 37.96 / 55.54 | 97.39 |
| Medium | Hatch | 62 | 20 | 220 / 243 / 250 | 250 | 33.38 / 35.85 / 47.28 | 47.28 |
| High | Bridge | 171 | 31 | 488 / 819 / 863 | 879 | 33.46 / 37.28 / 54.29 | 99.84 |
| High | Hatch | 62 | 20 | 251 / 275 / 284 | 284 | 33.33 / 35.58 / 41.78 | 41.78 |

### Cold process and title staging

Boot measures the interval from the test starting the main scene to menu readiness. Each first-frame cell gives the observed interval in milliseconds, visible draw calls and positional lights. The first foundry frame occurs under the cover with no 3D submissions. The title samples include the staggered reveal and shader preparation, spanning 17 frames for the station and 16 for the foundry. P95 and P99 coincide with the maximum on these short sequences.

| Tier | Boot ms | Station first | Foundry first | Station title P50 / P95 / P99 ms | Foundry title P50 / P95 / P99 ms |
| --- | ---: | --- | --- | --- | --- |
| Control | 14474.64 | 1101.09 / 69 / 8 | 332.90 / 0 / 1 | 205.87 / 1101.09 / 1101.09 | 120.88 / 377.32 / 377.32 |
| Low | 14527.31 | 1114.84 / 69 / 8 | 292.89 / 0 / 1 | 204.98 / 1114.84 / 1114.84 | 121.49 / 377.78 / 377.78 |
| Medium | 14490.42 | 1188.49 / 77 / 9 | 293.21 / 0 / 1 | 206.22 / 1188.49 / 1188.49 | 122.27 / 387.85 / 387.85 |
| High | 14464.7 | 1212.52 / 78 / 9 | 284.64 / 0 / 1 | 203.89 / 1212.52 / 1212.52 | 125.55 / 378.32 / 378.32 |

## Matched cameras

The camera test passed 216 checks with eight settling frames and 120 uncapped samples per condition. Static light counts include level lights only. The live route above also covers player and event lights. Each row gives median visible calls, then the number of level lamps for Low, Medium and High, then median render CPU time in milliseconds from Control to Low.

| Chapter | View | Control | Low | Medium | High | Lamps L / M / H | CPU ms |
| --- | --- | ---: | ---: | ---: | ---: | --- | --- |
| Station | station | 829 | 671 | 916 | 1082 | 19 / 20 / 20 | 2.56 → 2.17 |
| Station | platform | 602 | 511 | 698 | 794 | 24 / 24 / 24 | 1.90 → 1.90 |
| Station | aisle | 505 | 447 | 576 | 687 | 9 / 10 / 10 | 1.76 → 1.63 |
| Station | winch | 635 | 562 | 765 | 879 | 14 / 14 / 14 | 1.96 → 1.79 |
| Station | bell | 268 | 232 | 322 | 320 | 15 / 16 / 16 | 1.15 → 1.30 |
| Station | relay | 665 | 548 | 783 | 788 | 16 / 17 / 17 | 2.10 → 2.04 |
| Station | bridge | 459 | 395 | 596 | 598 | 21 / 21 / 21 | 1.74 → 1.79 |
| Foundry | works | 142 | 129 | 144 | 145 | 13 / 13 / 13 | 0.78 → 0.75 |
| Foundry | furnace | 103 | 96 | 105 | 106 | 11 / 11 / 11 | 0.81 → 0.81 |
| Foundry | tunnel | 50 | 45 | 51 | 51 | 7 / 7 / 7 | 0.55 → 0.53 |
| Foundry | pump | 118 | 108 | 119 | 120 | 12 / 12 / 12 | 0.72 → 0.70 |
| Foundry | gallery | 136 | 126 | 138 | 139 | 10 / 10 / 10 | 0.77 → 0.76 |
| Foundry | deck | 61 | 56 | 63 | 64 | 10 / 10 / 10 | 0.62 → 0.58 |
| Foundry | door | 94 | 88 | 95 | 96 | 12 / 12 / 12 | 0.71 → 0.66 |

Across the seven station views the sum of median calls fell 15.06%. The equivalent sum fell 7.95% in the foundry. The larger per-prop bounds increased visible primitives by 0.44% and 0.01% respectively. The largest single-view increase was 2.27% at the relay. Some individual views had a higher measured CPU time, including the bell.

The geometry comparison also covered five close-ups. Its largest mean absolute luminance difference was 0.00038, at the valve, with 0.090% of samples above a 0.08 change. The separate comparison of light fades alone showed the greatest difference at the Low platform view, where the right candle reflection is fainter. Mean absolute luminance change there was 0.00260 and 0.781% of samples exceeded 0.08. At station entry the mean change was 0.00177, down from 0.00718 in the first lighting trial.

Local evidence lives under `tmp/answer/budget/`. The camera pass is `controlled`, and the live passes are `routeLow`, `routeMedium`, `routeHigh` and `withoutDisplays`. Each includes `result.json`, the engine `log`, a checkout `state`, revision `head` and SHA-256 `inputs`. The initial over-budget pilot is kept separately in `pilot`. The image trials in `pairB` through `pairE` informed the decision to retain the original valve support and rebalance the lighting.

## Reproduction

Use the repository's prepared Godot project and run from its root. The tests require a rendered window, an isolated user directory and a fresh output directory. Keep the test window visible. The route uses the Dummy audio driver with the gameplay mix enabled. Leave the timer on the wall clock.

```bash
run_greyline_budget() {
    local output script
    output="$(mktemp -d "$PWD/tmp/answer/budget/run.XXXXXX")" || return 1
    mkdir -p "$output/home" || return 1
    script="$1"
    shift
    HOME="$output/home" CHECK_OUT="$output" "$GODOT_BIN" --path . \
        --resolution 844x390 --disable-vsync --audio-driver Dummy \
        --script "res://tests/induction/$script.gd" "$@" >"$output/log" 2>&1
    grep -E 'ERROR|FIELD_BUDGET.*RESULT' "$output/log"
    printf '%s\n' "$output"
}
mkdir -p tmp/answer/budget
run_greyline_budget field_budget -- --language=zh --v2-seed=54 frames=120 tier=all compare=on
for quality in low high medium; do
    run_greyline_budget field_budget_ride --max-fps 30 -- --language=zh --v2-seed=54 \
        tier="$quality" cuts=skip shots=off film_audio=on
done
run_greyline_budget field_budget_ride --max-fps 30 -- --language=zh --v2-seed=54 \
    tier=low cuts=skip shots=off film_audio=on displays=off
```

The [camera test](../../../tests/induction/field_budget.gd) freezes the simulation, explicitly sets the bridge and hatch poses and compares the same camera before and after batching. It checks world-space triangles by active material, draw layer and shadow mode. Adjacent frames are compared at every second pixel on both axes, with mean absolute luminance error below 0.002 and fewer than 0.3% of sampled pixels changing by more than 0.08. The separate lamp comparison restores the original decorative fade distances for one frame. Add `audit=on` for mesh inventories.

The [route test](../../../tests/induction/field_budget_ride.gd) uses the existing scripted player pilot, taps the real menu and skip controls, and collects frame intervals without screenshot readbacks. It requires both reports and a return to the menu. Bridge samples cover the period when the bridge is down and the north guard is active. Hatch samples require the physical door to be moving. Add `displays=off` for the Low control with identical light fades. Each invocation needs its own result marker with zero failures and a clean engine log.
