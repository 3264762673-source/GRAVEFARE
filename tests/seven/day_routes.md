# Two chapters, two valve orders

[The pilot](../induction/field_budget_ride.gd) launches the real main menu,
uses touch events for the chapter buttons, Skip and the end panels, and feeds
the player's intent during combat. A second tap on the same point during
transfer must not bypass Foundry. The test follows the guide after choosing
one of the two first valves. It does not teleport, inject damage, force
victory or load a player's profile.

[The reader](day_routes.py) checks the actual launch options and the hashes
of the selected scenes, artwork and test sources. It compares each event in
the JSON to the engine log and to an independent expectation for the route.
It verifies the three clocks, 13 Belfry scenes, four Foundry scenes, both
reports, both sets of checkpoints, two completed valves, survival, mission
IDs, light counts, draw timings and five profile snapshots. It requires the
engine result marker and rejects logged errors. A separate matrix pass checks
that each scenario ran once and the two branches together covered all 32 IDs.

Each uninterrupted watch should start 30 lines. The upper valve first gives
**vent** and **down**, the lower first gives **steel** and **above**. A quick
skip should tap 17 times and catch eight starts. The bell toll delays
**listen** by 800 ms so the quick tap leaves before that voice starts.
The pilot records the first sighting of each playing line. These counts do
not measure duplicate playback within a line or completed audio.

## Reproduction

Use a prepared, imported checkout per [README](../../README.md), the project
Godot binary in `GODOT_BIN`, Python 3 and Bash. Run from the root in a visible
desktop session. Run one client at a time. Each invocation prints a new
absolute directory below `tmp/answer/budget`. The launcher uses a directory
lock across its invocations. Stop on a nonzero exit and retain the log.

```bash
set -e
for tier in low medium; do
    for order in low_high high_low; do
        bash tests/seven/day_routes.sh "$tier" skip "$order"
        mode=clean
        if [[ "$tier.$order" == medium.high_low || "$tier.$order" == low.low_high ]]; then
            mode=record
        fi
        bash tests/seven/day_routes.sh "$tier" watch "$order" "$mode"
    done
done
```

Use only the eight complete output directories from this run. Pass them
to `python3 -B tests/seven/day_routes.py --matrix`. Pass the two recordings
to `python3 -B tests/seven/day_dialogue.py --both --controls` with NumPy and SciPy
available. Expect `DAY_ROUTES_RESULT routes=8 distinct=32 failures=0` and
`DAY_DIALOGUE_RESULT matches=120 distinct=32 failures=0`. The launcher's
individual validation and the two final audits cover different checks.

## Audio measurements

[The recording pilot](day_dialogue.gd) inherits the same route. It attaches
two temporary capture effects to Voice and Master after the chapter's
limiter is in place. It records each chapter from entry to its report,
detaches the meters before transfer, and leaves the normal mix running.
The engine checks the actual English stream and bus for every onset.
It records the frame offsets independently on each bus and checks capture
drops, meter order and file sizes. The two floats per frame in each PCM file
are left and right. Both channels belong to the local Dummy mixer. Time
spent writing PCM is included in those runs.

[Waveform analysis](day_dialogue.py) checks both chapter boundaries, stereo
lengths, peak values and all expected stream hashes. It resamples each
chapter to 24 kHz and uses the existing [master matcher](master_track.py)
to search near each measured onset for the active samples of the original
English take. Within each bus, matches must stay in order without overlap,
with positive room at the end and absolute timing error below 250 ms.
The score must exceed 0.80 on Voice and reach at least 0.65 on Master.
On Voice the first 250 and last 100 ms of each active line are also
checked separately. A shift of up to 16 reference samples compensates for
resampling. Each section must reach correlation 0.65 with projected linear
gain of at least 0.20. With `--controls`, the reader mutes each end in
turn on private copies, reruns the search and rejects a muted take that
the whole-line check could still have accepted. The per-line results go
to `spoken.json`. This tests the actual
desktop mixer. Speaker quality, human intelligibility and phone latency
require separate evaluation.

## Campaign measurements on 16 December

The test machine used Godot 4.7.2 Compatibility on an Apple M2 with an
844 × 390 game window, vsync off, Low capped at 30 Hz and Medium at
60 Hz. All directories below are under `tmp/answer/budget`. This set
includes the two [installed hatch routes](day_latch.md#live-campaign).
The first three launch records hash 19 unique common inputs. The later
launcher also hashes supporting scripts, and the capture mode hashes all
32 English WAVs. The filenames in each record refer to this checkout.

Upper and Lower indicate which valve was turned first. Watch is full
playback. Record adds two PCM files to full playback. All paired values
give Belfry then Foundry. Lamps are candidate positional lights in the
gameplay view. A launch with recording should not be used as the control
for a clean timing comparison.

| Scenario | Evidence directory | Checks | Kills | Gameplay frames | Peak lamps |
| --- | --- | ---: | --- | --- | --- |
| Low Lower record | `fieldRoute.low.watch.low_high.oSFNJu` | 260 | 44 / 27 | 2003 / 934 | 30 / 22 |
| Low Lower skip | `fieldRoute.low.skip.low_high.wQnhZM` | 168 | 44 / 30 | 2009 / 1148 | 31 / 22 |
| Low Upper skip | `keystoneLow` | 168 | 44 / 31 | 2009 / 1206 | 31 / 21 |
| Low Upper watch | `fieldRoute.low.watch.high_low.HwxIvQ` | 217 | 44 / 29 | 2052 / 1136 | 30 / 23 |
| Medium Lower skip | `keystoneMed` | 168 | 44 / 29 | 4122 / 2235 | 31 / 22 |
| Medium Lower watch | `fieldRoute.medium.watch.low_high.FAXgok` | 217 | 44 / 28 | 4035 / 1981 | 31 / 23 |
| Medium Upper record | `fieldRoute.medium.watch.high_low.TsyAiC` | 260 | 44 / 29 | 4039 / 2139 | 31 / 22 |
| Medium Upper skip | `fieldRoute.medium.skip.high_low.7DS1cR` | 168 | 44 / 31 | 4094 / 2465 | 31 / 23 |

Wall intervals are in milliseconds. Each gameplay column gives the median,
P95, P99 and maximum. The last two columns show the largest covered title
intervals and the largest subsequent film intervals, kept separate from
gameplay. The bounds are measured at the engine draw callback.

| Scenario | Belfry gameplay | Foundry gameplay | Titles | Films |
| --- | --- | --- | --- | --- |
| Low Lower record | 33.37 / 36.25 / 39.85 / 70.78 | 33.36 / 35.88 / 37.97 / 68.32 | 1813.95 / 385.61 | 176.43 / 180.55 |
| Low Lower skip | 33.33 / 36.55 / 41.54 / 80.30 | 33.34 / 36.34 / 39.11 / 64.96 | 1774.06 / 379.60 | 96.70 / 62.42 |
| Low Upper skip | 33.38 / 36.30 / 39.48 / 79.19 | 33.37 / 36.36 / 38.99 / 70.83 | 1756.08 / 388.21 | 113.72 / 83.35 |
| Low Upper watch | 33.35 / 36.39 / 40.15 / 70.91 | 33.33 / 36.01 / 38.59 / 72.32 | 1786.36 / 413.90 | 168.44 / 213.68 |
| Medium Lower skip | 16.64 / 18.51 / 19.75 / 57.24 | 16.66 / 19.78 / 20.86 / 57.42 | 1850.08 / 397.33 | 92.44 / 48.25 |
| Medium Lower watch | 16.67 / 20.48 / 21.47 / 93.75 | 16.39 / 20.84 / 21.83 / 52.24 | 1849.17 / 386.15 | 175.61 / 203.42 |
| Medium Upper record | 16.64 / 18.52 / 20.18 / 44.79 | 16.61 / 20.49 / 21.45 / 69.75 | 1912.07 / 389.37 | 174.90 / 115.61 |
| Medium Upper skip | 16.64 / 20.76 / 22.05 / 59.96 | 16.76 / 21.17 / 22.14 / 46.64 | 1833.90 / 387.88 | 89.49 / 84.44 |

The eight campaigns passed 1,626 engine checks with zero deaths and
no changed profile snapshots. Each full watch included every expected
line in order. The quick skips returned to the same menu. The largest
gameplay interval across the clean runs was 93.75 ms, and even the clean
full watches had film intervals over 200 ms. Including the covered titles,
the largest interval reached 1,912.07 ms. The campaign checks do not
enforce a smooth frame budget or explain these stalls.

Seventeen negative controls in `tmp/seven/day24/rehearsal/rejections.log`
rejected missing result markers, mismatched options and inputs, engine
errors, bad branches and skip policies, changed timelines, profiles,
voices, door frames, lamp counts, deaths, valves, checkpoints and duplicate
or missing scenarios. The final matrix report is in `matrix.log` beside it.

### Speech in the live mix

The two real-time recordings used stereo float PCM at 44.1 kHz. Each
pair below gives Voice then Master unless marked otherwise. The largest
absolute offset uses the individual mixer sample counters at the first
playing observation. A wall-clock event timestamp is unsuitable here.
The Dummy mixer can fall behind wall time around a loading interval.

| Measure | Medium upper first | Low lower first |
| --- | ---: | ---: |
| Stereo frames per bus | 10,297,344 | 10,035,200 |
| Matched takes per bus | 30 / 30 | 30 / 30 |
| Lowest whole-line correlation | 0.9718 / 0.8294 | 0.9764 / 0.8198 |
| Largest absolute offset in ms | 102.83 / 100.79 | 114.67 / 112.62 |
| Sample peaks in dBFS | −2.84 / −2.50 | −2.81 / −2.50 |
| Shortest inter-line gap in ms | 407.96 / 407.96 | 354.75 / 354.75 |
| Lowest Voice head / tail correlation | 0.9531 / 0.8389 | 0.9354 / 0.8260 |
| Lowest Voice head / tail gain | 0.8388 / 0.7285 | 0.8233 / 0.7103 |

All 120 waveform matches passed, covering all 32 distinct English lines.
All 120 artificial cuts were rejected. A whole-line metric alone would
have passed 118 of them. The weakest Master correlation in both routes
was **listen**, the one that starts during the bell. The raw and mixed
measurements establish line identity and playback boundaries. They do
not establish whether a listener can distinguish the words on a phone.

### Independent score check

The [ten-exchange rehearsal](../induction/field_score_mix.gd) staged the
story on each map with no combat intervals, at 844 × 390 and 30 Hz in
English. It recorded Voice, Music, SFX and Master. The original engine
test passed 50 checks. [Score analysis](../../tools/field/grey_score_mix.py)
passed all ten exchanges. Integrated Voice loudness exceeded Music by
13.13–13.52 LU per exchange. Master ranged from −16.74 to −15.74 LUFS.
The highest true peak was −2.47 dBTP. Maximum music cursor drift from
the scene clock reached 170.7 ms on the real-time Dummy mixer.

[Voice identification](verify_audio.py) matched 32 of 32 takes with a
minimum correlation of 0.9708. The separate Master search found all 32
with a minimum of 0.7909. The largest absolute offset from the *Voice
waveform* on the final mix was 2.08 ms. The campaign comparison above
uses *playback observations* as its timing reference. The recordings,
command and analysis logs are under `tmp/seven/day24/rehearsal` in
`staged.XXPe3B` and `staged.sh`.

## Installed cab and operator

This matrix uses the same game inputs after `8dd4a830`. The first two
captures came from `ac9e4bfb` and the next six from `91a05b2e`. The
difference is documentation. The 38 common hashes include the coach,
glass shader, voice curves, director, scene lighting, field meshes,
campaign driver and dialogue catalog. Only the two recorded sessions
also captured the English take hashes. The full paths, marker logs and
waveform comparison are in `tmp/seven/day24/axle/finalMatrix.9R8NML`.

| Scenario | Directory suffix | Belfry gameplay | Foundry gameplay | Titles | Films |
| --- | --- | --- | --- | --- | --- |
| Low Lower record | `ZUJ7zM` | 33.31 / 39.13 / 41.39 / 69.06 | 33.37 / 36.96 / 42.37 / 77.73 | 1615.30 / 385.62 | 175.79 / 129.84 |
| Low Lower skip | `k4iMxR` | 33.38 / 36.37 / 39.94 / 80.54 | 33.38 / 35.50 / 38.41 / 68.89 | 1617.99 / 384.86 | 111.85 / 36.94 |
| Low Upper skip | `j6uZPy` | 33.38 / 36.46 / 40.53 / 68.07 | 33.37 / 36.25 / 39.17 / 74.44 | 1764.86 / 385.77 | 112.94 / 62.08 |
| Low Upper watch | `yb8913` | 33.39 / 36.63 / 39.37 / 71.39 | 33.39 / 36.01 / 39.93 / 68.47 | 1612.70 / 380.86 | 181.70 / 123.72 |
| Medium Lower skip | `1TWAmg` | 16.77 / 21.05 / 22.10 / 49.80 | 16.66 / 20.97 / 22.69 / 54.36 | 1680.62 / 383.37 | 90.04 / 50.73 |
| Medium Lower watch | `MAKT9O` | 16.65 / 20.64 / 21.53 / 47.58 | 16.73 / 21.37 / 22.92 / 59.71 | 1700.59 / 399.86 | 174.40 / 121.13 |
| Medium Upper record | `8gjOLi` | 16.62 / 21.00 / 22.00 / 48.15 | 16.66 / 20.64 / 22.17 / 53.28 | 1695.28 / 399.41 | 173.15 / 113.50 |
| Medium Upper skip | `Jm0Gsb` | 16.63 / 18.56 / 20.51 / 57.72 | 16.65 / 20.99 / 21.71 / 53.19 | 1698.81 / 389.48 | 92.99 / 88.14 |

Each gameplay cell gives P50 / P95 / P99 / max in ms. Title and film
cells give maxima in chapter order. The eight runs passed 1,626 engine
checks and all 120 waveform matches across 32 English lines. Peak visible
positional lights reached 31. A successful campaign can still exceed the
target frame budget. The P95 intervals exceed 33.33 ms on Low and 16.67 ms
on Medium, including in runs with recording disabled.

### Locating the longer draws

Pass the eight paths from the matrix to [day_stalls.py](day_stalls.py).
It first verifies the existing hashes, engine log and timing summaries
for each route. It then checks the late sample list against the chapter
timeline, branch, draw count, CPU range and quantiles. It counts an
interval as near spawn when the opening step is active and the camera
finishes within 0.5 m of the start on the floor plane. It reports all
others with their mission step and position. Coordinates are measured at
the end of the draw. They do not establish when an effect started.

```bash
files=()
while IFS= read -r path; do
    files+=("$path")
done < tmp/seven/day24/axle/finalMatrix.9R8NML/paths
python3 -B tests/seven/day_routes.py --matrix "${files[@]}"
python3 -B tests/seven/day_stalls.py "${files[@]}"
```

Of 37,706 gameplay draws, 31 intervals exceeded 50 ms. Thirteen were
near spawn, including all five Medium intervals above that threshold.
The 18 others were all on Low. Thirteen of those occurred during Belfry
clearance and exit, the remaining five in Foundry. None of the late
intervals away from spawn recorded a firing or melee event. The two Low
skips crossed the same three clearance locations within a centimetre
of each other, then reached the exit near X 29.74, Z 43.20. No gameplay
interval exceeded 100 ms. The title and film groups are counted separately.
These measurements cover desktop rendering with the local Dummy mixer.
