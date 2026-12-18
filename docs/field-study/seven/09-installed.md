# Spanwatch • Installed models and combat, 16 December

The two-chapter game reached the final report and returned to the
menu on both valve routes. We also checked which models made it into
each package and how the animations of three types of swing differ
with camera shake off. The [build review](07-build.md) identifies the
candidate by digest. The [browser review](08-web.md) covers
Chromium, touch input and the Web Audio mix.

## What changed in the packages

The [geometry inventory](geometry.tsv) records the vertices and
triangles decoded from the previous and current client PCKs. It covers
all 35 mesh files added or changed in the build interval, plus eight
unchanged references. The two client formats agree on every decoded
array digest, bounding box and scene binding checked, both before
and after. We found 61 direct bindings in 38 candidate scenes and
44 in the 37 earlier scenes inspected. Each candidate mesh has one
surface with normals on every vertex. All indices were in range.
The reader found no zero-area triangles.

| Unique mesh resources | Previous triangles | Current triangles | What to look for |
| --- | ---: | ---: | --- |
| [Belfry yard](../../../tests/seven/day_yard.md), 13 meshes | 7,638 | 27,840 | The corners on the crate, rolled lamp rims and open links |
| West rack | 4,596 | 13,788 | Deeper supports behind the turning blades |
| Split and joined copper dials | 2,468 | 10,454 | Raised edges of the two alternate states |
| [Compass and vessel](../../../tests/seven/day_relic.md) | 1,812 | 2,356 | The shoulder below the cap and the recessed enamel |
| [Relay face](../../../tests/seven/day_valves.md) | 800 | 1,592 | Raised details around the reader |
| [Foundry wheels and valve housings](../../../tests/seven/day_valves.md) | 4,648 | 14,632 | Rims, joint flanges and the needle over raised ticks |
| [Pressure hatch](../../../tests/seven/day_latch.md) | 1,336 | 4,712 | Folded plates, recessed seams and two clasps |
| [Coach](../../../tests/seven/day_cab.md) | 16,332 | 23,316 | Window edge, gauges, operator and running gear |
| Train signal | 688 | 1,864 | Housing and signal rim |
| [Four creature fittings](../../../tests/seven/day_masks.md) | 3,236 | 3,972 | Recessed seats around the moving jaws and lamps |

The 26 revised resources grew from 43,104 to 104,076 triangles.
The same paths are used for this comparison. The [bridge lever](../../../tests/seven/day_crank.md)
also gained five imported meshes with 4,632 triangles. Its glass
adds 400 more in the assembled lever. Four new [rail and post meshes](../../../tests/seven/day_rims.md)
contain 2,668 triangles across their four unique shapes. The twelve
instances in the packaged level account for 7,288 triangles in place
of the former 144.

The inventory counts a shared mesh once and includes alternate states.
It cannot predict the triangles on any one frame. A blank previous
entry means the new asset path replaced scene primitives. The previous
edition still had a lever and a bridge. The separate coach study starts
at an intermediate revision, which explains its different starting count.

Seven's body mesh remains at 30,000 triangles and the helmet fitting
at 8,498. The torso, collar, harness and glove references were unchanged
as well. The case for the extra geometry is strongest at the silhouettes,
on the reflecting edges of handles and around the near dials. The cab
operator remains simpler than Seven. The [matched exposures](07-build.md#do-the-lighting-and-model-changes-survive-export)
and [browser views](08-web.md#paired-browser-views) show where the
lighting changed on screen.

## Running both routes from the Apple Silicon build

The extracted runtime used the candidate's native pack and external
test driver. We checked the pack against the ZIP and the unpacked app.
The runs used real time with a 30 fps cap, automatic quality, 844 × 390
and a fresh temporary home. They used scripted touch input and captured
screenshots. See the separate uncaptured runs below for timing.

| Run | Text | Valve route | Play time including startup | Screens | Play / restart checks |
| --- | --- | --- | ---: | ---: | ---: |
| day24NativeEN | English | Upper first | 268.973 s | 98 | 536 / 4 |
| day24NativeZH | Chinese | Lower first | 264.794 s | 99 | 536 / 4 |

Each run inspected 155 required resources and recorded both chapters,
both Belfry checkpoints, both Foundry checkpoints and the return to the
menu. Six snapshots agreed in each run, including the fresh launch after
restart. Of 28 fixtures across 13 categories in the yard, the two runs
triggered 16 and 17 distinct objects. This counts objects that recorded
an entry or strike during play. The other objects were outside this test.

Both routes observed 30 spoken cues each, with 32 distinct English
masters between them. These two runs used the dummy audio driver.
Waveform verification comes from the [film](07-build.md#film-and-sound)
and [browser audio](08-web.md#matching-english-speech-in-the-web-mix).

### The last Belfry line

The first screenshot of `terminus` was nearly dark in both languages.
The caption takes 160 ms to fade in. The cue-onset screenshot alone
could not show whether the entire line was readable. We therefore took
a second set of pictures near the middle of all 32 lines, including both
valve branches, in each language on both packs. These tests seek within
the film, separately from the continuous routes.

All 128 samples matched the expected localized text and the corresponding
English stream. The font covered every character. The whole line stayed
inside the viewport, centered within one logical pixel, with full caption
opacity. For example, compare `voice_terminus.png` in the continuous run
with `middle_terminus.png` in the corresponding caption check. This
also verifies the Chinese subtitle option on the Mac. The mounted Web
PCK tests pass language arguments to a native runtime. A hosted Web
language change remains unverified.

## Contact and recovery inside both packs

The [arm test](../../../tests/seven/day_motion.md) disables camera
reaction and flashes. It uses an isolated rig with the real motion
clock and supplies contact events, including a miss, a soft hit and a
plate hit. The numbers below are changes relative to the empty swing
at 33 ms after contact. The last column measures the distance between
the projected palm positions on a viewport 390 pixels high.

| Fixed rate and swing | Soft / plate wrist travel, mm | Soft / plate forearm turn | Palm separation, px |
| --- | ---: | ---: | ---: |
| 30 Hz rising | 4.89 / 16.62 | 2.62° / 6.27° | 7.65 |
| 30 Hz reverse | 16.55 / 25.94 | 2.55° / 6.06° | 4.89 |
| 60 Hz rising | 6.02 / 16.97 | 2.62° / 6.27° | 7.60 |
| 60 Hz reverse | 9.97 / 20.62 | 2.55° / 6.06° | 4.96 |

The resistance occupied two sampled poses at 30 Hz and three at
60 Hz. Repeated contacts in the same swing did not start a second
response. A cancellation cleared the contact weight. The extra elbow
motion settled below 0.2° by the first check at 100 ms. These results
describe the animation. They do not measure touchscreen latency.

The route observer saw the Bloater moving and swelling but never
recorded a surviving hit reaction on it. That observer samples every
fourth physics tick. To resolve the gap, the [controlled test](../../../tests/induction/field_threats.gd)
placed each creature in turn, triggered a nonlethal hit through the
game's combat rules and checked the direction of the response and
the transition to the finishing prompt. The recorded reaction weight
was 0.2178 for the Bloater and Elite and 0.3300 for the other two.
All four fell below 0.05 after the recovery wait.

The [rig tests](../../../tests/seven/spanwatch_creatures.md) also
sampled flinch, fold, rattle and rebound at 30 and 60 Hz. In the 30 Hz
comparison, the four wrist arcs reached 26.11° to 40.22° and the largest
measured attack origin drift was below 0.001 mm. The fittings each
cost one additional draw in both measured views. Their geometry
survived the transitions to the three supported fallen poses.

### Cross-checking pictures and scripts

Sixteen fixed-step runs across the two packs passed 54,430 checks.
Most are repeated measurements during the same motions. This set
includes [pressure and overlap](../../../tests/induction/field_deep.gd)
and the line checks above. Of the 294 pairs of captured PNGs, 243
matched byte for byte. These included all 128 paired creature rig
views, 44 pressure views, 64 caption views and seven of ten threat
views. All 48 pairs of isolated arm frames and three threat pairs
differed. The largest mean absolute RGB difference was 0.487 on a
0–255 scale, rounded up. The eight pairs of test reports agreed
on all measurements, including bone positions and timing, after
normalizing screenshot paths. Both packs ran on the same renderer.

## Drawing combat without recording a movie

We used the [rehearsal tool](../../../tools/field/seven_steady.py) on
the same Apple M2 with the same Godot executable. We changed the PCK
between runs. The order was previous Low, current Low, current Medium
and previous Medium. Each run used a fresh profile, the full effect
set, flash strength 1, camera response on and the Belfry carpet route
at 844 × 390. Low had a 30 fps cap and Medium a 60 fps cap. The
measured intervals run from one frame post-draw to the next within
each combat round. They exclude the resets between rounds.

Each of the 12 rounds per run includes seven timed attacks. The
[input measurement](../../../tests/seven/impact_ride.gd) starts when
the script injects the action and ends on the first post-draw after
the arm pose changes. It omits the touchscreen, display scanout and
screen response. We recorded no useful GPU timer.

All four rides passed 224 checks each. They produced 21,524 draws,
21,476 intervals and all 336 timed attacks. Every update had a draw
and all rounds ended able to draw, with the game window out of focus.
Recorded yaw drift after releasing the turn was zero. Host thermal
pressure stayed nominal at the sampling points.

| Tier and package | Intervals | P50, ms | P95, ms | P99, ms | Peak, ms | Over two target periods | Attack to post-draw P95, ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Low previous | 3,576 | 33.434 | 36.883 | 40.778 | 64.901 | 0 | 20.042 |
| Low current | 3,575 | 33.413 | 35.719 | 37.983 | 111.220 | 1 | 16.812 |
| Medium previous | 7,164 | 16.649 | 20.529 | 21.332 | 36.120 | 3 | 14.546 |
| Medium current | 7,161 | 16.654 | 18.242 | 19.163 | 89.099 | 1 | 16.147 |

Median draw calls changed from 751 to 750 on Low and 969 to 970 on
Medium. At the same time median submitted primitives rose from
194,830 to 236,166 and from 214,877 to 257,965. The new meshes carry
a cost even with nearly the same draw count. Both P95 draw intervals
exceed their nominal budgets. The Medium attack P95 also increased
by 1.601 ms in these samples. The capped desktop runs cannot establish
mobile headroom.

### First actions

Each entry below gives the longest of the three draw intervals at
a marker on the first pass, then the median of the equivalent peaks
on the other eleven passes. Both columns describe the current build.
An armour break can overlap the pulse, so both can contain the same
interval.

| Action | Low first / later, ms | Medium first / later, ms |
| --- | ---: | ---: |
| Melee sweep | 46.11 / 35.68 | 25.85 / 18.50 |
| Relay preview | 111.22 / 34.39 | 18.34 / 17.33 |
| First swap | 41.63 / 35.76 | 20.70 / 18.05 |
| Armour break | 36.71 / 35.46 | 89.10 / 17.58 |
| Pulse | 34.08 / 34.04 | 89.10 / 16.86 |
| Heavy swap | 36.03 / 35.88 | 21.31 / 17.83 |

The largest two candidate delays were in round one. The Low peak
coincided with starting the relay preview. The Medium peak coincided
with the pulse one interval after the armour broke. The viewport
reported CPU times of 84.13 and 81.56 ms six samples after these
markers. Those counters are asynchronous. We cannot assign either
reading to an individual frame or isolate the cause from this trace.

### Retesting the two delays

We repeated the first actions in six new processes with separate
profiles. Each ran twice through the same route. The three action
columns use the same first-pass definition as above. Rows ending in
`Ref` use the previous pack. The remaining rows use the current one.

| Follow-up run | Preview, ms | First swap, ms | Pulse, ms | Longest interval in two rounds, ms |
| --- | ---: | ---: | ---: | ---: |
| day24LowAgain | 37.29 | 38.86 | 36.99 | 44.363 |
| day24MediumAgain | 18.27 | 23.36 | 17.39 | 26.278 |
| day24MediumAgainRef | 17.39 | 21.07 | 16.88 | 41.665 |
| day24LowAgainRef | 35.32 | 37.32 | 44.68 | 63.356 |
| day24LowThird | 37.94 | 38.18 | 35.23 | 40.828 |
| day24MediumThird | 19.01 | 18.02 | 20.68 | 25.370 |

All 84 input traces and 5,370 intervals were present. The four
candidate rechecks stayed below two target periods. Neither large
first-round delay recurred, but the operating system's graphics caches
could persist across launches. Keep both outliers in the comparison.
This test cannot rule out a stall after installation on another device.

### How to recheck

From a prepared checkout, set `tag` to a new name for each run.
Use the extracted Apple Silicon runtime and the matching pack under
`Spanwatch.app/Contents`. Keep the machine free of other renders.

```sh
export GREYLINE_EDITION=seven
app="$PWD/export/Spanwatch/Spanwatch.app/Contents"
python3 tools/field/seven_steady.py "$app/MacOS/godot-runtime" "$tag" \
  --pack "$app/Resources/game.pck" --tier low --fps 30 --rounds 12 \
  --profile full --size 844x390 --place carpet --camera on --flash 1
```

Use `--tier medium --fps 60` to repeat the second setting. Inspect
the ride marker, post-draw coverage and input count before comparing
the two results.

Local native route captures are under `tmp/answer/packQA` in
`day24NativeEN/macos/play` and `day24NativeZH/macos/play`. Logs and
uncaptured counters are under `tmp/seven/steady/day24AB*`,
`tmp/seven/steady/day24Low*` and `tmp/seven/steady/day24Medium*`. The local review directory
`tmp/seven/day24/axle/inputs.7xxdpelx/checks10` contains the mesh
reader, pose captures, caption checks and timing summaries.
Its sibling `verify.7tfimL/evidence10.sha256` indexes the results.
