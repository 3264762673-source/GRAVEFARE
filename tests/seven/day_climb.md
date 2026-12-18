# The fourth arrival in Foundry

Three earlier upper-route runs slowed down at the same turn near (24.65, 2.0, 47.3). The first hit, the fourth arrival and the turn are close together. To separate them, the [opening check](day_climb.gd) follows the first three seconds of the [route pilot](../induction/field_foundry_matrix.gd). It records real combat events, the first draw after each arrival, camera rotation and centre points in the frustum. Meshes can enter the view before their centre points do. A centre count is only a clue.

## Run the check

Use the imported source project and run one visible window at a time. The script starts with an empty profile, selects low quality in the game, presses the on-screen chapter button, skips the opening after its covered preparation and follows the upper marker. It does not capture images or read back the frame buffer. The output directory must be new for every run.

```bash
mkdir -p tmp/seven/day24
out="$(mktemp -d "$PWD/tmp/seven/day24/opening.XXXXXX")"
mkdir "$out/home"
HOME="$out/home" CHECK_OUT="$out" "$GODOT_BIN" \
  --path . --windowed --resolution 844x390 --position 50,60 --audio-driver Dummy \
  --disable-vsync --max-fps 30 --quit-after 1400 \
  --script res://tests/seven/day_climb.gd -- \
  tier=low order=high_low cuts=skip guide=on shots=off seed=5403 --v2-seed=54 --language=en \
  >"$out/run.log" 2>&1
```

Require a clean log and a `DAY_CLIMB_RESULT` marker with positive checks and zero failures. In `result.json`, `data.arrivals[3]` and `data.arrivals[7]` index the opening scout and gallery windows in `data.rows`. Arrival numbers start at one. Draw indices start at zero on the first return to play. World time is in seconds. The interval between post-draw callbacks is `gap` in milliseconds. The pre-draw through post-draw portion is `draw`. These host callbacks do not measure GPU execution or physical display latency. Compare the peak across two draws either side as well as the draw itself. Some processes land on a different physics tick.

## Separating causes

Scratch experiments under `tmp/seven/day24` used the same menu, pilot and seeds. Each change was made in a separate test process. These are diagnostic samples.

| Folder | Probe | Observed interval |
| --- | --- | --- |
| `climbNormal` | Original run | 98.47 ms on arrival four. The first hit came one draw earlier. |
| `climbDelay` | Wait until 0.81 seconds to allow the pilot to fire | 99.52 ms at arrival four, before the first shot. |
| `climbView` | Keep the camera at the earlier pose during rendering, restoring it after each draw | 74.14 ms at arrival four with the view held. |
| `climbHide` | Hide the fourth live scout until 0.85 seconds while keeping its simulation | 33.35 ms at arrival four. The next angle still reached 90.53 ms two draws later. |
| `climbDim` | Hide the two offstage actors' personal lights at close range | 97.28 ms at arrival four. |
| `climbScout` | Move only the frozen scout outside the offstage key with its own lights off | 29.65 ms at arrival four. Arrival eight still reached 68.13 ms. |
| `climbEarly` | Also move the frozen spitter | 33.01 ms and 76.74 ms respectively. No repeatable benefit for the spitter. |

## First distance trial

The [Foundry scene](../../game/greyline/foundry/FieldFoundry.tscn) opts into a second viewing distance for an existing frozen scout. The [preparation script](../../game/greyline/foundry/foundry_warm.gd) reuses the short covered draw alongside the spitter corpse. It moves the scout beyond the key. The first trial hid its local light and the whole cue. The script restored all three values immediately after the draw. No additional viewport, actor, title interval, hit event or live enemy change. Belfry keeps the original sequence. Append `patrol=off` to the command above for a control run with the distance sample disabled on this one test instance.

These were fresh, serial desktop processes on Apple M2, macOS 26.5.2, Godot 4.7.2 Compatibility, Dummy audio. All six runs used 18 covered draws and had zero missed updates. The comparison uses the five-draw window centred on the fourth arrival. Rows A and C include matching positions before and after at 0.617 and 0.633 seconds respectively.

| Folder in `tmp/seven/day24` | Arrival four interval, ms | Inside draw, ms | Five-draw peak, ms | Sum of title intervals, ms | Eighth arrival window peak, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| `climbBaseA` | 79.42 | 51.13 | 79.42 | 5,977 | 74.11 |
| `climbBaseB` | 92.51 | 67.51 | 92.51 | 5,972 | 72.35 |
| `climbBaseC` | 93.59 | 67.61 | 93.59 | 5,868 | 74.91 |
| `climbDrawA` | 32.81 | 5.39 | 34.65 | 5,989 | 71.76 |
| `climbDrawB` | 34.73 | 7.42 | 35.66 | 5,978 | 67.08 |
| `climbDrawC` | 33.20 | 4.34 | 38.18 | 5,930 | 78.30 |

The median five-draw peak around the fourth arrival fell from 92.51 to 35.66 ms. The title sum rose from a median 5,972 to 5,978 ms. The title sums include display intervals and exclude the wait from the menu to the first title. They can vary with driver caches and host load. This does not establish an improvement on a phone. Keep the other peaks separate.

## The finisher marker

The next long draw often coincided with arrival eight, the first spitter. In `climbGallery` hiding that enemy left the peak at 84.20 ms. The instrumented hit at 1.233 seconds was actually on the third scout, 25.2 m away. The finisher cue shared the draw. Disabling this cue in a test process (`climbCue`) reduced the peak to 54.56 ms. A second diagnostic that held back the pilot's fire (`climbLater`) ended with only eight arrivals. It failed its check and is excluded.

Live cues stay intact. The final trial kept the marker visible on the *offstage* scout while hiding only the two local lights. The scratch runs `climbMarker` and `climbHalo` had 58.59 and 53.93 ms intervals at the distant hit, with the marker alone and with the ring also shown. The integrated check verifies that the marker stays visible, the two lights return and the original offstage position is near the key on the next draw.

| Final pass | Fourth arrival, ms | Fourth window peak, ms | Eighth window peak, ms | 1.97–2.14 s peak, ms | Covered intervals, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| `climbSealA` | 32.99 | 35.02 | 63.29 | 55.02 | 6,045 |
| `climbSealB` | 33.26 | 35.80 | 54.68 | 57.64 | 6,023 |
| `climbSealC` | 35.23 | 39.49 | 50.64 | 57.37 | 5,986 |
| `climbOff` with `patrol=off` | 91.16 | 91.16 | 77.13 | below 50 | 5,859 |

Against the three original processes, the final median five-draw peak around the fourth arrival fell from 92.51 to 35.80 ms. Around the eighth it fell from 74.11 to 54.68 ms. The later window remained similar at 58.06 and 57.37 ms. The eighth **covered title** interval rose from a median of 99 to 212 ms. This work moved to opaque cover, which still has 18 intervals. The median sum of all title intervals grew by about 52 ms. The original first return to play and the hits around 1.23 and 2.06 seconds still need work. None of the final processes lost a draw, registered a preparation proxy as a target or modified progression. Each passed 33 checks, with 27 checks in the interleaved control.

## Full route

The unmodified full route driver in `tools/field/greyline_routes.py` completed the English upper-first skip run in `tmp/answer/climbFinal/003_low_high_low_skip`. It reported 48 checks, no failures, 15 guidance turns, both valves, four story cuts, 31 kills and no deaths. The 1,247 playable intervals had a median of 33.42 ms, P95 of 39.37 ms and P99 of 41.63 ms. The largest was 76.35 ms at the first playable return. The only other playable interval above 50 ms occurred at 6.02 seconds. This single full route does not supersede the short samples. The opening frames of cuts 23 and 24 still reached 87.68 and 116.04 ms, and the end screen reached 243.61 ms.

## Contact ownership on the two late draws

The [health rim change](day_rim.md) applies to incoming damage. A review of `climbSealA`, `climbSealB` and `climbSealC` found no incoming receipts during this three-second pilot. Two fresh processes at `0868d2ee` repeated the low 30 Hz, 844 × 390 upper approach with the probe `tmp/seven/day24/rim_contacts.gd` in place of `day_climb.gd`. The probe adds the actor's arrival index and cue name, the target region and the distance to the event trace. The control disables only `prepare_damage_edge` before the first title step.

| Folder and argument | First return, ms | 1.250 s, ms | 2.083 s, ms |
| --- | ---: | ---: | ---: |
| `rimClimbOff` · `rim=off` | 77.50 | 53.96 | 58.00 |
| `rimClimbOn` · `rim=on` | 77.29 | 52.70 | 58.92 |

Each process passed 34 checks and captured 90 playable draws with no missed draws, nine arrivals, seven outgoing contacts and zero player damage events. Both pilots hit actor 3 at 25.2 m on the 1.217 s draw. Its finisher marker followed on the 1.250 s draw. Actor 8 at 15.6 m took the hit and offered a finisher on the same 2.083 s draw. These two peaks remain in both runs. Separate the first marker draws on these two actor types before considering changes to preparation. The clocks alone cannot identify which surface is responsible.
