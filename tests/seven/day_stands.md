# Light reserve at the Belfry return

On the reverse trip past the bridge, the player can see the entrance through the open nave. The 60 Hz Medium pass reached 32 positional lamps at (29.008, 1.637, 29.002). Three were small floor lights under the entrance displays, now 12.09, 12.44 and 12.81 metres away. Each projection is unshaded and the recessed ring has its own emission. The pool below the display can fade sooner while the silhouette keeps moving.

Only the ten display pools in [FieldBelfry](../../game/induction/FieldBelfry.tscn) change. The three-metre transition starts at 8.75 m and ends at 11.75 m, previously 10 and 13 m. Each lamp retains its original 2.5 m reach, 0.44 energy, colour and local specular value. Health lights, the room key, encounter lights, projection animation and pickup collisions are unchanged. Several unrelated ceiling lights in both maps also use the node name `Glow`. A shared name filter would reach those fixtures.

## Reproduction

Use the [isolated macOS launcher](day_valves.md#reproduction) and its `study_field` function with new output folders. No external baseline files are needed. Run with one renderer, the imported project and English settings. The [observer](day_stands.gd) uses the body camera with the HUD, post grade, glow and camera impulse disabled. This isolates spill on the floor. For captures only, pause shader time and include a control with all ten pools off and a repeat of the original fade. The full campaigns below use the normal HUD and grading.

```sh
for tier in low medium
do
    study_field "stands-$tier" day_stands "$tier" DAY_STANDS --fixed-fps 60 chapter=1 images
    .venv/bin/python -B tests/seven/day_stands.py "$work/stands-$tier"
done
for tier in low medium high
do
    study_field "stands-cost-$tier" day_stands "$tier" DAY_STANDS --max-fps 0 chapter=1
done
```

For timings, leave the renderer uncapped and avoid image reads. At each position use the previous fade, the new fade twice and the previous fade again. Each block discards 18 warmup draws then samples 120 wall intervals. Retain the submitted primitive and draw counts. The fixture counts enabled pad lights within distance and intersecting the six camera planes by their range spheres. The route observer uses the same conservative measure on all scene lamps, including moving fills. This measures candidates for the lighting budget. It cannot confirm which lights the GPU uses on a particular surface.

## Floor readings

The three poses are the left stand, the central aisle and a turn back toward the entrance near the measured peak. The last pose reproduces the pilot's location to within 2 cm. It uses an explicit aim at the entrance. All captures are at 844 × 390 in Compatibility on an Apple M2 running Godot 4.7.2. Low renders the world at 0.75 scale and Medium at 1.0. `arcadeStillLow` and `arcadeStillMed` under `tmp/seven/day24` each passed 72 engine and 17 image checks. The initial `arcadeVisit` comparison included a moving scan line, so its numbers were discarded. With the shader clock held, each repeated original matched the first capture byte for byte in RGB.

[Pixel checks](day_stands.py) use Rec. 709 weights on captured 8-bit RGB. These luma values describe the displayed image. The region includes pixels with more than three luma steps of contribution from the original stand lamps. For the close view only, rows from 210 down exclude the distant displays. The last column is the count of pixels in the whole frame that got darker by more than two steps.

| Tier and pose | Stand lamps before → after | Region pixels | Mean contribution before → after | Darker pixels |
| --- | --- | ---: | --- | ---: |
| Low near | 3 → 3 | 15,989 | 8.183 → 8.183 | 285 |
| Medium near | 3 → 3 | 12,932 | 8.702 → 8.702 | 257 |
| Low aisle | 5 → 5 | 2,796 | 9.754 → 7.366 | 1,044 |
| Medium aisle | 5 → 5 | 2,270 | 9.205 → 6.696 | 939 |
| Low turn | 6 → 3 | 90 | 5.082 → 0.187 | 160 |
| Medium turn | 6 → 3 | 83 | 5.072 → 0.370 | 128 |

The near rows matched exactly on both tiers, including the projecting ring and the player's glove. The largest average change across a frame was a reduction of 0.023 luma steps on the Low aisle. All three distant lamps left the turn view. The room has other directions that still need more than 29 lights.

The negative controls replaced each of the two more distant candidates with its own original and the near lamp-off image with the lit original. Each substitution failed independently. The timing mode also rejects a fixed clock.

## Two-chapter checks

Follow the [route setup](../../docs/field-study/greyline/budget.md) with `res://tests/induction/field_budget_ride.gd`. Create a new absolute CHECK_OUT under `tmp/answer/budget` with a fresh HOME directly below it. Leave the profile empty. Set `--windowed --resolution 844x390 --disable-vsync --max-fps 30 --audio-driver Dummy` before the script. Pass `-- --language=en --v2-seed=54 width=844 height=390 tier=low seed=5402 cuts=skip order=high_low shots=off film_audio=on`. Use 60, medium and low_high together for the reverse itinerary. Leave the time and frame count unrestricted except for the stated cap.

All four runs returned to the menu with unchanged profile snapshots and 168 checks passed per process. Each played both missions, tapped Skip 17 times, recorded eight English voice starts and reached both reports without a death. Touch simulation covered navigation and menu actions. The scripted pilot controls travel and combat. The Dummy mix does not test physical audio output. The samples include the interval returning from each film as soon as control resumes. Frame times include display pacing and CPU work.

| Folder | Chapter | Draws | Lamps | Median / P95 / P99 / worst wall ms |
| --- | --- | ---: | ---: | --- |
| crankLow | Belfry | 2,009 | 31 | 33.34 / 39.72 / 41.47 / 81.01 |
| arcadeLow | Belfry | 2,009 | 31 | 33.32 / 36.23 / 39.71 / 81.07 |
| crankMed | Belfry | 4,017 | 32 | 16.65 / 18.50 / 21.29 / 206.13 |
| arcadeMed | Belfry | 4,123 | 31 | 16.63 / 18.56 / 19.80 / 52.53 |
| crankLow | Foundry | 1,206 | 21 | 33.36 / 35.93 / 37.86 / 72.42 |
| arcadeLow | Foundry | 1,206 | 21 | 33.36 / 35.76 / 41.79 / 76.74 |
| crankMed | Foundry | 2,233 | 22 | 16.66 / 18.65 / 20.78 / 71.53 |
| arcadeMed | Foundry | 2,235 | 22 | 16.63 / 18.59 / 19.95 / 54.93 |

The crank references use `7629ea45`. The arcade runs used the working scene now at `6530eb25`. The only changed hash in each pair's input list belongs to FieldBelfry. The 206.13 ms interval during the Medium hold was an isolated observation at (29.12, 1.65, 13.46). The run lengths and the melee counts in that chapter differed. The new fade frees light slots at the far end, with no evidence it removed that stall.

In every run the bridge guard involved 13 shot or melee events and peaked at 31 lamps. The active Low branch reached the upper valve first with 17 guidance records, the Medium branch the lower one first with 15. Each run recorded 44 Belfry kills, followed by 31 or 29 in Foundry. The hatch peaked at 18 or 19 lights respectively. No Foundry content changed.

| Folder | Peak covered draw, Belfry / Foundry ms | Longest film draw, Belfry / Foundry ms | Bridge guard P95 ms |
| --- | --- | --- | ---: |
| crankLow | 1,820.85 / 400.11 | 102.97 / 62.07 | 38.68 |
| arcadeLow | 1,779.84 / 397.18 | 114.87 / 62.15 | 35.93 |
| crankMed | 1,884.14 / 394.42 | 93.34 / 47.24 | 18.66 |
| arcadeMed | 1,854.42 / 397.05 | 84.61 / 48.86 | 18.64 |

The covered intervals include scene startup. None of these desktop processes establish phone frame times. The Low cut returns still exceeded two frame periods, and both Low runs paused briefly on the final approach at z = 45.49 and 44.99. Those two pauses occurred before the exit film.

## Fixed pose frame times

The three uncapped runs `arcadeCostLow`, `arcadeCostMed` and `arcadeCostHigh` passed 72 checks apiece and sampled 4,320 desktop intervals in total. Within a pose the submitted geometry and draw count remained the same. Each timing column summarizes six block P95 values for the given fade. Entries are in milliseconds.

| Tier | Near draws / primitives | Aisle draws / primitives | Turn draws / primitives | Median P95 before → after | Highest P95 before → after |
| --- | --- | --- | --- | --- | --- |
| Low | 538 / 122,253 | 193 / 80,732 | 256 / 88,557 | 5.680 → 5.576 | 6.467 → 6.447 |
| Medium | 796 / 122,949 | 233 / 80,986 | 321 / 88,713 | 5.934 → 5.868 | 7.220 → 7.245 |
| High | 922 / 123,765 | 240 / 80,986 | 331 / 88,713 | 6.070 → 5.687 | 7.648 → 7.421 |

The Medium high point rose by 0.025 ms. This change is retained for the extra space for dynamic lights at the bridge and the softer distant pools. The timing spread does not support a general speed claim.

## Clock check

This editor host consumes the fixed FPS argument before passing arguments to the test script. A probe showed an empty host flag list apart from the script path and a constant 0.01666666666667 s update. The stand timing path now checks for variation in the actual update intervals before it loads the map. Using the timing command with `--fixed-fps 60` should stop with exit 2 and no sample. A successful marker remains mandatory for a real run.
